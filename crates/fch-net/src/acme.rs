//! ACME v2 Let's Encrypt IP-address certificate client and Rustls TLS helpers.
//!
//! Implements RFC 8555 (ACME v2), RFC 7515 / RFC 7638 (ES256 JWS & JWK thumbprints),
//! RFC 8738 (IP identifier certificates), HTTP-01 & TLS-ALPN-01 (`acme-tls/1`)
//! challenge generation, 160-hour IP certificate renewal tracking (renewing when
//! `< 48h` remain so weekly Sunday launches refresh cleanly), and LAN dev certs.

use std::collections::HashMap;
use std::fmt;
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr};
use std::path::Path;
use std::sync::{Arc, Mutex, RwLock};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use base64::engine::general_purpose::{STANDARD as B64_STANDARD, URL_SAFE_NO_PAD as B64_URL};
use base64::Engine;
use p256::ecdsa::signature::Signer;
use p256::ecdsa::{Signature, SigningKey, VerifyingKey};
use p256::pkcs8::{DecodePrivateKey, EncodePrivateKey, LineEnding};
use p256::SecretKey;
use rand::RngCore;
use rcgen::{
    CertificateParams, CustomExtension, DistinguishedName, DnType, ExtendedKeyUsagePurpose,
    KeyPair, SanType,
};
use rustls::pki_types::{CertificateDer, PrivateKeyDer, PrivatePkcs1KeyDer, PrivatePkcs8KeyDer, PrivateSec1KeyDer};
use rustls::ServerConfig;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use tokio_rustls::TlsAcceptor;

/// Let's Encrypt production ACME v2 directory URL.
pub const LETS_ENCRYPT_PRODUCTION: &str = "https://acme-v02.api.letsencrypt.org/directory";

/// Let's Encrypt staging ACME v2 directory URL (for testing & dry runs).
pub const LETS_ENCRYPT_STAGING: &str = "https://acme-staging-v02.api.letsencrypt.org/directory";

/// Let's Encrypt short-lived IP certificate lifetime (160 hours).
pub const IP_CERT_LIFETIME_SECS: u64 = 160 * 3600;

/// Renewal threshold: renew whenever fewer than 48 hours remain.
pub const IP_CERT_RENEWAL_WINDOW_SECS: u64 = 48 * 3600;

/// HTTP-01 well-known challenge URL prefix.
pub const HTTP01_CHALLENGE_PREFIX: &str = "/.well-known/acme-challenge/";

/// TLS-ALPN-01 protocol identifier (RFC 8737).
pub const ACME_TLS_ALPN_PROTOCOL: &[u8] = b"acme-tls/1";

#[derive(Debug)]
pub enum AcmeError {
    Io(std::io::Error),
    Http(reqwest::Error),
    Json(serde_json::Error),
    Crypto(String),
    Certificate(String),
    Protocol(String),
    ChallengeFailed(String),
    Tls(String),
}

impl fmt::Display for AcmeError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            AcmeError::Io(e) => write!(f, "ACME I/O error: {e}"),
            AcmeError::Http(e) => write!(f, "ACME HTTP error: {e}"),
            AcmeError::Json(e) => write!(f, "ACME JSON error: {e}"),
            AcmeError::Crypto(msg) => write!(f, "ACME crypto error: {msg}"),
            AcmeError::Certificate(msg) => write!(f, "ACME certificate error: {msg}"),
            AcmeError::Protocol(msg) => write!(f, "ACME protocol error: {msg}"),
            AcmeError::ChallengeFailed(msg) => write!(f, "ACME challenge failed: {msg}"),
            AcmeError::Tls(msg) => write!(f, "TLS configuration error: {msg}"),
        }
    }
}

impl std::error::Error for AcmeError {}

impl From<std::io::Error> for AcmeError {
    fn from(value: std::io::Error) -> Self {
        AcmeError::Io(value)
    }
}

impl From<reqwest::Error> for AcmeError {
    fn from(value: reqwest::Error) -> Self {
        AcmeError::Http(value)
    }
}

impl From<serde_json::Error> for AcmeError {
    fn from(value: serde_json::Error) -> Self {
        AcmeError::Json(value)
    }
}

/// Returns current Unix timestamp in whole seconds.
pub fn unix_now_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

/// Returns `true` when an IP certificate has fewer than 48 hours remaining before
/// expiration (including already expired certificates), ensuring weekly Sunday
/// launches always renew automatically.
pub const fn cert_needs_renewal(expires_at_epoch_s: u64, now_s: u64) -> bool {
    expires_at_epoch_s.saturating_sub(now_s) < IP_CERT_RENEWAL_WINDOW_SECS
}

/// PEM-encoded certificate chain and private key pair.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CertKeyPairPem {
    pub cert_chain_pem: String,
    pub private_key_pem: String,
}

/// Persisted IP certificate bundle with lifetime metadata.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct StoredCertBundle {
    pub ip: IpAddr,
    pub cert_chain_pem: String,
    pub private_key_pem: String,
    pub issued_at_epoch_s: u64,
    pub expires_at_epoch_s: u64,
}

#[derive(Serialize, Deserialize)]
struct StoredCertMeta {
    ip: IpAddr,
    issued_at_epoch_s: u64,
    expires_at_epoch_s: u64,
}

impl StoredCertBundle {
    pub fn needs_renewal(&self, now_s: u64) -> bool {
        cert_needs_renewal(self.expires_at_epoch_s, now_s)
    }

    pub fn save_to_dir(&self, dir: &Path) -> Result<(), AcmeError> {
        std::fs::create_dir_all(dir)?;
        let cert_path = dir.join("cert.pem");
        let key_path = dir.join("key.pem");
        let meta_path = dir.join("meta.json");

        std::fs::write(&cert_path, &self.cert_chain_pem)?;
        write_private_file(&key_path, self.private_key_pem.as_bytes())?;
        let meta = StoredCertMeta {
            ip: self.ip,
            issued_at_epoch_s: self.issued_at_epoch_s,
            expires_at_epoch_s: self.expires_at_epoch_s,
        };
        std::fs::write(&meta_path, serde_json::to_vec_pretty(&meta)?)?;
        Ok(())
    }

    pub fn load_from_dir(dir: &Path) -> Result<Self, AcmeError> {
        let cert_chain_pem = std::fs::read_to_string(dir.join("cert.pem"))?;
        let private_key_pem = std::fs::read_to_string(dir.join("key.pem"))?;
        let meta_raw = std::fs::read_to_string(dir.join("meta.json"))?;
        let meta: StoredCertMeta = serde_json::from_str(&meta_raw)?;
        Ok(Self {
            ip: meta.ip,
            cert_chain_pem,
            private_key_pem,
            issued_at_epoch_s: meta.issued_at_epoch_s,
            expires_at_epoch_s: meta.expires_at_epoch_s,
        })
    }

    pub fn to_server_config(&self) -> Result<ServerConfig, AcmeError> {
        load_rustls_server_config(&self.cert_chain_pem, &self.private_key_pem)
    }
}

/// Flattened JWS JSON payload per RFC 8555 §6.2.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct JwsBody {
    pub protected: String,
    pub payload: String,
    pub signature: String,
}

/// ES256 (P-256) ACME account signing key with PKCS#8 persistence and JWS signing.
#[derive(Clone)]
pub struct AcmeAccountKey {
    signing_key: SigningKey,
}

impl fmt::Debug for AcmeAccountKey {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("AcmeAccountKey")
            .field("thumbprint", &self.thumbprint())
            .finish()
    }
}

impl AcmeAccountKey {
    /// Generates a fresh P-256 signing key.
    pub fn generate() -> Self {
        let mut rng = rand::rng();
        loop {
            let mut bytes = [0u8; 32];
            rng.fill_bytes(&mut bytes);
            if let Ok(signing_key) = SigningKey::from_bytes((&bytes).into()) {
                return Self { signing_key };
            }
        }
    }

    /// Serializes the account private key to PKCS#8 PEM format.
    pub fn to_pkcs8_pem(&self) -> Result<String, AcmeError> {
        let secret = SecretKey::from_bytes(&self.signing_key.to_bytes())
            .map_err(|e| AcmeError::Crypto(format!("failed building P-256 secret key: {e}")))?;
        let pem = secret
            .to_pkcs8_pem(LineEnding::LF)
            .map_err(|e| AcmeError::Crypto(format!("failed encoding PKCS#8 PEM: {e}")))?;
        Ok(pem.to_string())
    }

    /// Parses a PKCS#8 PEM-encoded P-256 private key.
    pub fn from_pkcs8_pem(pem: &str) -> Result<Self, AcmeError> {
        let secret = SecretKey::from_pkcs8_pem(pem)
            .map_err(|e| AcmeError::Crypto(format!("invalid P-256 PKCS#8 PEM: {e}")))?;
        Ok(Self {
            signing_key: SigningKey::from(secret),
        })
    }

    /// Loads an existing account key from `path`, or generates and persists a new one.
    pub fn load_or_create(path: &Path) -> Result<Self, AcmeError> {
        if path.exists() {
            let pem = std::fs::read_to_string(path)?;
            return Self::from_pkcs8_pem(&pem);
        }
        if let Some(parent) = path.parent() {
            std::fs::create_dir_all(parent)?;
        }
        let key = Self::generate();
        let pem = key.to_pkcs8_pem()?;
        write_private_file(path, pem.as_bytes())?;
        Ok(key)
    }

    /// Returns the P-256 public verifying key.
    pub fn verifying_key(&self) -> VerifyingKey {
        *self.signing_key.verifying_key()
    }

    /// Returns the public key coordinates `(x_b64url, y_b64url)`.
    pub fn jwk_coords(&self) -> (String, String) {
        let point = self.signing_key.verifying_key().to_encoded_point(false);
        let x = B64_URL.encode(point.x().expect("uncompressed point x"));
        let y = B64_URL.encode(point.y().expect("uncompressed point y"));
        (x, y)
    }

    /// Returns the RFC 7517 EC JWK JSON object.
    pub fn jwk(&self) -> serde_json::Value {
        let (x, y) = self.jwk_coords();
        serde_json::json!({
            "crv": "P-256",
            "kty": "EC",
            "x": x,
            "y": y
        })
    }

    /// Computes the RFC 7638 SHA-256 JWK thumbprint (base64url without padding).
    pub fn thumbprint(&self) -> String {
        let (x, y) = self.jwk_coords();
        let canonical = format!(r#"{{"crv":"P-256","kty":"EC","x":"{x}","y":"{y}"}}"#);
        let digest = Sha256::digest(canonical.as_bytes());
        B64_URL.encode(digest)
    }

    /// Computes the ACME key authorization string `<token>.<thumbprint>` (RFC 8555 §8.1).
    pub fn key_authorization(&self, token: &str) -> String {
        format!("{token}.{}", self.thumbprint())
    }

    /// Signs a flattened JWS request body using ES256 (`r || s` raw 64-byte signature).
    ///
    /// Pass `payload = None` for ACME POST-as-GET requests (empty string payload).
    pub fn sign_jws(
        &self,
        url: &str,
        nonce: &str,
        kid: Option<&str>,
        payload: Option<&[u8]>,
    ) -> Result<JwsBody, AcmeError> {
        let protected_json = match kid {
            Some(account_url) => serde_json::json!({
                "alg": "ES256",
                "kid": account_url,
                "nonce": nonce,
                "url": url,
            }),
            None => serde_json::json!({
                "alg": "ES256",
                "jwk": self.jwk(),
                "nonce": nonce,
                "url": url,
            }),
        };

        let protected = B64_URL.encode(serde_json::to_vec(&protected_json)?);
        let payload_b64 = match payload {
            Some(bytes) => B64_URL.encode(bytes),
            None => String::new(),
        };

        let signing_input = format!("{protected}.{payload_b64}");
        let sig: Signature = self.signing_key.sign(signing_input.as_bytes());
        let signature = B64_URL.encode(sig.to_bytes());

        Ok(JwsBody {
            protected,
            payload: payload_b64,
            signature,
        })
    }
}

/// Thread-safe store of active HTTP-01 challenge tokens for `/.well-known/acme-challenge/<token>`.
#[derive(Clone, Default, Debug)]
pub struct Http01ChallengeStore {
    tokens: Arc<RwLock<HashMap<String, String>>>,
}

impl Http01ChallengeStore {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn register(&self, token: impl Into<String>, key_authorization: impl Into<String>) {
        if let Ok(mut map) = self.tokens.write() {
            map.insert(token.into(), key_authorization.into());
        }
    }

    pub fn lookup(&self, token: &str) -> Option<String> {
        self.tokens.read().ok()?.get(token).cloned()
    }

    /// Resolves a request path like `/.well-known/acme-challenge/<token>` to its key authorization.
    pub fn handle_path(&self, path: &str) -> Option<String> {
        let clean = path.split('?').next().unwrap_or(path);
        let token = clean.strip_prefix(HTTP01_CHALLENGE_PREFIX)?;
        if token.is_empty() || token.contains('/') {
            return None;
        }
        self.lookup(token)
    }

    pub fn remove(&self, token: &str) {
        if let Ok(mut map) = self.tokens.write() {
            map.remove(token);
        }
    }
}

/// Generates a DER-encoded CSR with an IP-address SAN (and empty CN per CA/B Forum rules)
/// along with its freshly generated PKCS#8 PEM private key.
pub fn generate_ip_csr(ip: IpAddr) -> Result<(Vec<u8>, String), AcmeError> {
    let mut params = CertificateParams::default();
    params.distinguished_name = DistinguishedName::new();
    params.subject_alt_names = vec![SanType::IpAddress(ip)];
    params.extended_key_usages = vec![ExtendedKeyUsagePurpose::ServerAuth];

    let key_pair = KeyPair::generate()
        .map_err(|e| AcmeError::Certificate(format!("failed generating CSR key pair: {e}")))?;
    let csr = params
        .serialize_request(&key_pair)
        .map_err(|e| AcmeError::Certificate(format!("failed serializing IP CSR: {e}")))?;

    Ok((csr.der().as_ref().to_vec(), key_pair.serialize_pem()))
}

/// Generates a TLS-ALPN-01 (`acme-tls/1`) self-signed validation certificate for `ip`
/// carrying the critical `id-pe-acmeIdentifier` extension containing `SHA-256(key_auth)`.
pub fn build_tls_alpn_01_cert(
    ip: IpAddr,
    key_authorization: &str,
) -> Result<CertKeyPairPem, AcmeError> {
    let digest = Sha256::digest(key_authorization.as_bytes());
    let mut params = CertificateParams::default();
    params.distinguished_name = DistinguishedName::new();
    params.subject_alt_names = vec![SanType::IpAddress(ip)];
    params
        .custom_extensions
        .push(CustomExtension::new_acme_identifier(&digest));

    let key_pair = KeyPair::generate()
        .map_err(|e| AcmeError::Certificate(format!("failed generating ALPN key pair: {e}")))?;
    let cert = params
        .self_signed(&key_pair)
        .map_err(|e| AcmeError::Certificate(format!("failed signing ALPN cert: {e}")))?;

    Ok(CertKeyPairPem {
        cert_chain_pem: cert.pem(),
        private_key_pem: key_pair.serialize_pem(),
    })
}

/// Builds a [`rustls::ServerConfig`] configured specifically for ACME TLS-ALPN-01
/// validation (`alpn_protocols = [b"acme-tls/1"]`).
///
/// Uses a direct [`rustls::server::ResolvesServerCert`] implementation because RFC 8737
/// marks `id-pe-acmeIdentifier` as a critical X.509 extension, which `with_single_cert`'s
/// general-purpose WebPKI check rejects.
pub fn build_tls_alpn_01_server_config(
    ip: IpAddr,
    key_authorization: &str,
) -> Result<(ServerConfig, CertKeyPairPem), AcmeError> {
    let pem = build_tls_alpn_01_cert(ip, key_authorization)?;
    let certs = parse_pem_certificates(&pem.cert_chain_pem)?;
    let key = parse_pem_private_key(&pem.private_key_pem)?;

    let provider = default_crypto_provider();
    let signing_key = provider
        .key_provider
        .load_private_key(key)
        .map_err(|e| AcmeError::Tls(format!("invalid TLS-ALPN-01 private key: {e}")))?;
    let certified_key = Arc::new(rustls::sign::CertifiedKey::new(certs, signing_key));

    let mut cfg = ServerConfig::builder_with_provider(provider)
        .with_safe_default_protocol_versions()
        .map_err(|e| AcmeError::Tls(format!("invalid TLS protocol versions: {e}")))?
        .with_no_client_auth()
        .with_cert_resolver(Arc::new(StaticCertResolver(certified_key)));
    cfg.alpn_protocols = vec![ACME_TLS_ALPN_PROTOCOL.to_vec()];
    Ok((cfg, pem))
}

#[derive(Debug)]
struct StaticCertResolver(Arc<rustls::sign::CertifiedKey>);

impl rustls::server::ResolvesServerCert for StaticCertResolver {
    fn resolve(
        &self,
        _client_hello: rustls::server::ClientHello<'_>,
    ) -> Option<Arc<rustls::sign::CertifiedKey>> {
        Some(Arc::clone(&self.0))
    }
}

fn default_crypto_provider() -> Arc<rustls::crypto::CryptoProvider> {
    if let Some(existing) = rustls::crypto::CryptoProvider::get_default() {
        return Arc::clone(existing);
    }
    #[allow(deprecated)]
    Arc::new(rustls::crypto::ring::default_provider())
}

/// Generates a self-signed development certificate for localhost and optional LAN IPs.
pub fn generate_lan_dev_cert(lan_ips: &[IpAddr]) -> Result<CertKeyPairPem, AcmeError> {
    let mut params = CertificateParams::default();
    let mut dn = DistinguishedName::new();
    dn.push(DnType::CommonName, "Family Card House Local");
    params.distinguished_name = dn;
    params.extended_key_usages = vec![ExtendedKeyUsagePurpose::ServerAuth];

    let mut sans = vec![
        SanType::DnsName(
            "localhost"
                .try_into()
                .map_err(|e| AcmeError::Certificate(format!("invalid DNS SAN: {e}")))?,
        ),
        SanType::IpAddress(IpAddr::V4(Ipv4Addr::LOCALHOST)),
        SanType::IpAddress(IpAddr::V6(Ipv6Addr::LOCALHOST)),
    ];
    for &ip in lan_ips {
        let san = SanType::IpAddress(ip);
        if !sans.contains(&san) {
            sans.push(san);
        }
    }
    params.subject_alt_names = sans;

    let key_pair = KeyPair::generate()
        .map_err(|e| AcmeError::Certificate(format!("failed generating LAN dev key pair: {e}")))?;
    let cert = params
        .self_signed(&key_pair)
        .map_err(|e| AcmeError::Certificate(format!("failed signing LAN dev cert: {e}")))?;

    Ok(CertKeyPairPem {
        cert_chain_pem: cert.pem(),
        private_key_pem: key_pair.serialize_pem(),
    })
}

/// Loads a PEM certificate chain and private key into a [`rustls::ServerConfig`].
pub fn load_rustls_server_config(
    cert_chain_pem: &str,
    private_key_pem: &str,
) -> Result<ServerConfig, AcmeError> {
    let certs = parse_pem_certificates(cert_chain_pem)?;
    if certs.is_empty() {
        return Err(AcmeError::Tls("no PEM CERTIFICATE blocks found".into()));
    }
    let key = parse_pem_private_key(private_key_pem)?;

    let provider = default_crypto_provider();
    let mut config = ServerConfig::builder_with_provider(provider)
        .with_safe_default_protocol_versions()
        .map_err(|e| AcmeError::Tls(format!("invalid TLS protocol versions: {e}")))?
        .with_no_client_auth()
        .with_single_cert(certs, key)
        .map_err(|e| AcmeError::Tls(format!("invalid certificate/key pair: {e}")))?;

    config.alpn_protocols = vec![b"h2".to_vec(), b"http/1.1".to_vec()];
    Ok(config)
}

/// Convenience wrapper producing a [`tokio_rustls::TlsAcceptor`] from PEM inputs.
pub fn load_tls_acceptor(
    cert_chain_pem: &str,
    private_key_pem: &str,
) -> Result<TlsAcceptor, AcmeError> {
    let config = load_rustls_server_config(cert_chain_pem, private_key_pem)?;
    Ok(TlsAcceptor::from(Arc::new(config)))
}

#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AcmeDirectory {
    pub new_nonce: String,
    pub new_account: String,
    pub new_order: String,
}

#[derive(Clone, Debug, Deserialize)]
struct AcmeOrderResponse {
    status: String,
    #[serde(default)]
    authorizations: Vec<String>,
    finalize: String,
    #[serde(default)]
    certificate: Option<String>,
}

#[derive(Clone, Debug, Deserialize)]
struct AcmeAuthzResponse {
    status: String,
    #[serde(default)]
    challenges: Vec<AcmeChallenge>,
}

#[derive(Clone, Debug, Deserialize)]
struct AcmeChallenge {
    #[serde(rename = "type")]
    kind: String,
    url: String,
    token: String,
    status: String,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ChallengeKind {
    Http01,
    TlsAlpn01,
}

impl ChallengeKind {
    const fn acme_type(self) -> &'static str {
        match self {
            ChallengeKind::Http01 => "http-01",
            ChallengeKind::TlsAlpn01 => "tls-alpn-01",
        }
    }
}

/// ACME v2 client capable of issuing IP-address certificates via HTTP-01 or TLS-ALPN-01.
#[derive(Clone, Debug)]
pub struct AcmeClient {
    directory_url: String,
    account_key: AcmeAccountKey,
    http: reqwest::Client,
    cached_nonce: Arc<Mutex<Option<String>>>,
    poll_interval: Duration,
    max_polls: usize,
}

impl AcmeClient {
    pub fn new(directory_url: impl Into<String>, account_key: AcmeAccountKey) -> Result<Self, AcmeError> {
        let http = reqwest::Client::builder()
            .timeout(Duration::from_secs(15))
            .build()?;
        Ok(Self::with_http_client(directory_url, account_key, http))
    }

    pub fn with_http_client(
        directory_url: impl Into<String>,
        account_key: AcmeAccountKey,
        http: reqwest::Client,
    ) -> Self {
        Self {
            directory_url: directory_url.into(),
            account_key,
            http,
            cached_nonce: Arc::new(Mutex::new(None)),
            poll_interval: Duration::from_secs(1),
            max_polls: 30,
        }
    }

    pub fn with_poll_timing(mut self, poll_interval: Duration, max_polls: usize) -> Self {
        self.poll_interval = poll_interval;
        self.max_polls = max_polls.max(1);
        self
    }

    pub fn account_key(&self) -> &AcmeAccountKey {
        &self.account_key
    }

    /// Fetches the ACME v2 directory JSON (`newNonce`, `newAccount`, `newOrder`).
    pub async fn fetch_directory(&self) -> Result<AcmeDirectory, AcmeError> {
        let resp = self.http.get(&self.directory_url).send().await?;
        self.capture_nonce(resp.headers());
        let status = resp.status();
        let text = resp.text().await?;
        if !status.is_success() {
            return Err(AcmeError::Protocol(format!(
                "ACME directory HTTP {status}: {text}"
            )));
        }
        Ok(serde_json::from_str(&text)?)
    }

    /// Obtains a fresh `Replay-Nonce` via `HEAD newNonce`.
    pub async fn fetch_nonce(&self, new_nonce_url: &str) -> Result<String, AcmeError> {
        let resp = self.http.head(new_nonce_url).send().await?;
        let nonce = extract_replay_nonce(resp.headers())
            .ok_or_else(|| AcmeError::Protocol("missing Replay-Nonce header from newNonce".into()))?;
        Ok(nonce)
    }

    fn capture_nonce(&self, headers: &reqwest::header::HeaderMap) {
        if let Some(nonce) = extract_replay_nonce(headers)
            && let Ok(mut guard) = self.cached_nonce.lock()
        {
            *guard = Some(nonce);
        }
    }

    async fn take_or_fetch_nonce(&self, new_nonce_url: &str) -> Result<String, AcmeError> {
        let cached = self
            .cached_nonce
            .lock()
            .ok()
            .and_then(|mut guard| guard.take());
        match cached {
            Some(nonce) => Ok(nonce),
            None => self.fetch_nonce(new_nonce_url).await,
        }
    }

    async fn signed_post(
        &self,
        url: &str,
        new_nonce_url: &str,
        kid: Option<&str>,
        payload: Option<&[u8]>,
        accept: Option<&str>,
    ) -> Result<(u16, Option<String>, String), AcmeError> {
        for attempt in 0..3 {
            let nonce = self.take_or_fetch_nonce(new_nonce_url).await?;
            let jws = self.account_key.sign_jws(url, &nonce, kid, payload)?;
            let mut req = self
                .http
                .post(url)
                .header("Content-Type", "application/jose+json")
                .json(&jws);
            if let Some(accept_hdr) = accept {
                req = req.header("Accept", accept_hdr);
            }

            let resp = req.send().await?;
            self.capture_nonce(resp.headers());
            let status = resp.status().as_u16();
            let location = resp
                .headers()
                .get("location")
                .and_then(|v| v.to_str().ok())
                .map(|s| s.to_string());
            let body = resp.text().await?;

            if status == 400 && is_bad_nonce(&body) && attempt < 2 {
                // Retry with fresh Replay-Nonce (already captured from error header or refetched).
                continue;
            }
            return Ok((status, location, body));
        }
        Err(AcmeError::Protocol(
            "ACME server rejected Replay-Nonce after 3 attempts".into(),
        ))
    }

    /// Registers or looks up the ACME account and returns its `kid` account URL.
    pub async fn ensure_account(
        &self,
        dir: &AcmeDirectory,
        contact_email: Option<&str>,
    ) -> Result<String, AcmeError> {
        let payload_json = match contact_email {
            Some(email) if !email.trim().is_empty() => serde_json::json!({
                "termsOfServiceAgreed": true,
                "contact": [format!("mailto:{}", email.trim())],
            }),
            _ => serde_json::json!({
                "termsOfServiceAgreed": true,
            }),
        };
        let payload = serde_json::to_vec(&payload_json)?;
        let (status, location, body) = self
            .signed_post(&dir.new_account, &dir.new_nonce, None, Some(&payload), None)
            .await?;

        if !(200..300).contains(&status) {
            return Err(AcmeError::Protocol(format!(
                "newAccount failed (HTTP {status}): {body}"
            )));
        }
        location.ok_or_else(|| AcmeError::Protocol("newAccount response missing Location header".into()))
    }

    /// Orders an IP-address certificate using HTTP-01 challenge validation.
    pub async fn order_ip_certificate_http01(
        &self,
        ip: IpAddr,
        store: &Http01ChallengeStore,
        profile: Option<&str>,
    ) -> Result<StoredCertBundle, AcmeError> {
        let mut active_tokens: Vec<String> = Vec::new();
        let result = self
            .order_ip_certificate_inner(ip, ChallengeKind::Http01, profile, |token, key_auth| {
                store.register(token.to_string(), key_auth.to_string());
                active_tokens.push(token.to_string());
                Ok(())
            })
            .await;
        for token in active_tokens {
            store.remove(&token);
        }
        result
    }

    /// Orders an IP-address certificate using TLS-ALPN-01 (`acme-tls/1`) validation.
    ///
    /// Invokes `install_alpn_config` with the validation [`ServerConfig`] before signaling
    /// readiness to the ACME server.
    pub async fn order_ip_certificate_tls_alpn01<F>(
        &self,
        ip: IpAddr,
        profile: Option<&str>,
        mut install_alpn_config: F,
    ) -> Result<StoredCertBundle, AcmeError>
    where
        F: FnMut(ServerConfig, CertKeyPairPem) -> Result<(), AcmeError>,
    {
        self.order_ip_certificate_inner(ip, ChallengeKind::TlsAlpn01, profile, |_token, key_auth| {
            let (cfg, pem) = build_tls_alpn_01_server_config(ip, key_auth)?;
            install_alpn_config(cfg, pem)
        })
        .await
    }

    async fn order_ip_certificate_inner<F>(
        &self,
        ip: IpAddr,
        challenge_kind: ChallengeKind,
        profile: Option<&str>,
        mut on_challenge: F,
    ) -> Result<StoredCertBundle, AcmeError>
    where
        F: FnMut(&str, &str) -> Result<(), AcmeError>,
    {
        let dir = self.fetch_directory().await?;
        let kid = self.ensure_account(&dir, None).await?;

        let mut order_req = serde_json::json!({
            "identifiers": [
                {
                    "type": "ip",
                    "value": ip.to_string()
                }
            ]
        });
        if let Some(prof) = profile {
            order_req["profile"] = serde_json::Value::String(prof.to_string());
        }
        let order_bytes = serde_json::to_vec(&order_req)?;

        let (status, order_url_opt, body) = self
            .signed_post(
                &dir.new_order,
                &dir.new_nonce,
                Some(&kid),
                Some(&order_bytes),
                None,
            )
            .await?;
        if !(200..300).contains(&status) {
            return Err(AcmeError::Protocol(format!(
                "newOrder failed (HTTP {status}): {body}"
            )));
        }
        let order_url = order_url_opt
            .ok_or_else(|| AcmeError::Protocol("newOrder response missing Location header".into()))?;
        let mut order: AcmeOrderResponse = serde_json::from_str(&body)?;

        // Complete authorizations.
        for authz_url in &order.authorizations {
            let (astatus, _, abody) = self
                .signed_post(authz_url, &dir.new_nonce, Some(&kid), None, None)
                .await?;
            if !(200..300).contains(&astatus) {
                return Err(AcmeError::Protocol(format!(
                    "authorization fetch failed (HTTP {astatus}): {abody}"
                )));
            }
            let authz: AcmeAuthzResponse = serde_json::from_str(&abody)?;
            if authz.status == "valid" {
                continue;
            }
            if authz.status == "invalid" {
                return Err(AcmeError::ChallengeFailed(format!(
                    "authorization already invalid: {abody}"
                )));
            }

            let challenge = authz
                .challenges
                .iter()
                .find(|c| c.kind == challenge_kind.acme_type())
                .ok_or_else(|| {
                    AcmeError::ChallengeFailed(format!(
                        "ACME server did not offer {} challenge",
                        challenge_kind.acme_type()
                    ))
                })?;

            if challenge.status != "valid" {
                let key_auth = self.account_key.key_authorization(&challenge.token);
                on_challenge(&challenge.token, &key_auth)?;

                let (cstatus, _, cbody) = self
                    .signed_post(
                        &challenge.url,
                        &dir.new_nonce,
                        Some(&kid),
                        Some(b"{}"),
                        None,
                    )
                    .await?;
                if !(200..300).contains(&cstatus) {
                    return Err(AcmeError::ChallengeFailed(format!(
                        "challenge trigger failed (HTTP {cstatus}): {cbody}"
                    )));
                }

                // Poll authorization until valid.
                let mut validated = false;
                for _ in 0..self.max_polls {
                    let (pstatus, _, pbody) = self
                        .signed_post(authz_url, &dir.new_nonce, Some(&kid), None, None)
                        .await?;
                    if !(200..300).contains(&pstatus) {
                        return Err(AcmeError::Protocol(format!(
                            "authorization poll failed (HTTP {pstatus}): {pbody}"
                        )));
                    }
                    let polled: AcmeAuthzResponse = serde_json::from_str(&pbody)?;
                    match polled.status.as_str() {
                        "valid" => {
                            validated = true;
                            break;
                        }
                        "invalid" => {
                            return Err(AcmeError::ChallengeFailed(format!(
                                "authorization failed validation: {pbody}"
                            )));
                        }
                        _ => tokio::time::sleep(self.poll_interval).await,
                    }
                }
                if !validated {
                    return Err(AcmeError::ChallengeFailed(
                        "timed out waiting for ACME authorization to validate".into(),
                    ));
                }
            }
        }

        // Generate IP SAN CSR and finalize order.
        let (csr_der, private_key_pem) = generate_ip_csr(ip)?;
        let finalize_payload = serde_json::to_vec(&serde_json::json!({
            "csr": B64_URL.encode(&csr_der),
        }))?;
        let (fstatus, _, fbody) = self
            .signed_post(
                &order.finalize,
                &dir.new_nonce,
                Some(&kid),
                Some(&finalize_payload),
                None,
            )
            .await?;
        if !(200..300).contains(&fstatus) {
            return Err(AcmeError::Protocol(format!(
                "order finalize failed (HTTP {fstatus}): {fbody}"
            )));
        }
        order = serde_json::from_str(&fbody)?;

        // Poll order until certificate URL is ready.
        for _ in 0..self.max_polls {
            if order.status == "valid" && order.certificate.is_some() {
                break;
            }
            if order.status == "invalid" {
                return Err(AcmeError::Protocol("ACME order transitioned to invalid".into()));
            }
            tokio::time::sleep(self.poll_interval).await;
            let (ostatus, _, obody) = self
                .signed_post(&order_url, &dir.new_nonce, Some(&kid), None, None)
                .await?;
            if !(200..300).contains(&ostatus) {
                return Err(AcmeError::Protocol(format!(
                    "order poll failed (HTTP {ostatus}): {obody}"
                )));
            }
            order = serde_json::from_str(&obody)?;
        }

        let cert_url = order.certificate.ok_or_else(|| {
            AcmeError::Protocol("ACME order did not yield a certificate URL".into())
        })?;

        let (dstatus, _, cert_chain_pem) = self
            .signed_post(
                &cert_url,
                &dir.new_nonce,
                Some(&kid),
                None,
                Some("application/pem-certificate-chain"),
            )
            .await?;
        if !(200..300).contains(&dstatus) {
            return Err(AcmeError::Protocol(format!(
                "certificate download failed (HTTP {dstatus}): {cert_chain_pem}"
            )));
        }

        let issued_at = unix_now_secs();
        Ok(StoredCertBundle {
            ip,
            cert_chain_pem,
            private_key_pem,
            issued_at_epoch_s: issued_at,
            expires_at_epoch_s: issued_at + IP_CERT_LIFETIME_SECS,
        })
    }
}

fn extract_replay_nonce(headers: &reqwest::header::HeaderMap) -> Option<String> {
    headers
        .get("replay-nonce")
        .and_then(|v| v.to_str().ok())
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
}

fn is_bad_nonce(body: &str) -> bool {
    if let Ok(val) = serde_json::from_str::<serde_json::Value>(body)
        && val.get("type").and_then(|t| t.as_str()) == Some("urn:ietf:params:acme:error:badNonce")
    {
        return true;
    }
    body.contains("urn:ietf:params:acme:error:badNonce")
}

fn parse_pem_blocks(pem: &str) -> Result<Vec<(String, Vec<u8>)>, AcmeError> {
    let mut blocks = Vec::new();
    let mut current_label: Option<String> = None;
    let mut current_b64 = String::new();

    for raw_line in pem.lines() {
        let line = raw_line.trim();
        if let Some(rest) = line.strip_prefix("-----BEGIN ")
            && let Some(label) = rest.strip_suffix("-----")
        {
            current_label = Some(label.trim().to_string());
            current_b64.clear();
            continue;
        }
        if let Some(rest) = line.strip_prefix("-----END ")
            && let Some(label) = rest.strip_suffix("-----")
            && current_label.as_deref() == Some(label.trim())
        {
            let der = B64_STANDARD
                .decode(current_b64.as_bytes())
                .map_err(|e| AcmeError::Tls(format!("invalid PEM base64: {e}")))?;
            blocks.push((label.trim().to_string(), der));
            current_label = None;
            current_b64.clear();
            continue;
        }
        if current_label.is_some() && !line.is_empty() {
            current_b64.push_str(line);
        }
    }

    Ok(blocks)
}

fn parse_pem_certificates(pem: &str) -> Result<Vec<CertificateDer<'static>>, AcmeError> {
    let blocks = parse_pem_blocks(pem)?;
    Ok(blocks
        .into_iter()
        .filter(|(label, _)| label == "CERTIFICATE")
        .map(|(_, der)| CertificateDer::from(der))
        .collect())
}

fn parse_pem_private_key(pem: &str) -> Result<PrivateKeyDer<'static>, AcmeError> {
    let blocks = parse_pem_blocks(pem)?;
    for (label, der) in blocks {
        match label.as_str() {
            "PRIVATE KEY" => return Ok(PrivateKeyDer::Pkcs8(PrivatePkcs8KeyDer::from(der))),
            "EC PRIVATE KEY" => return Ok(PrivateKeyDer::Sec1(PrivateSec1KeyDer::from(der))),
            "RSA PRIVATE KEY" => return Ok(PrivateKeyDer::Pkcs1(PrivatePkcs1KeyDer::from(der))),
            _ => {}
        }
    }
    Err(AcmeError::Tls("no PEM private key block found".into()))
}

fn write_private_file(path: &Path, data: &[u8]) -> Result<(), AcmeError> {
    std::fs::write(path, data)?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o600));
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use p256::ecdsa::signature::Verifier;
    use std::sync::atomic::{AtomicUsize, Ordering};
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    #[test]
    fn jws_es256_signing_and_key_auth_thumbprint() {
        let key = AcmeAccountKey::generate();
        let pem = key.to_pkcs8_pem().expect("pkcs8 export");
        let reloaded = AcmeAccountKey::from_pkcs8_pem(&pem).expect("pkcs8 reload");
        assert_eq!(key.thumbprint(), reloaded.thumbprint());

        let token = "evaGxfADs6pSRb2LAv9IZf17Dt3juxGJ-PCt92wr-oA";
        let key_auth = key.key_authorization(token);
        assert_eq!(key_auth, format!("{token}.{}", key.thumbprint()));

        // Verify RFC 7638 thumbprint determinism against canonical JSON.
        let (x, y) = key.jwk_coords();
        let expected_canonical = format!(r#"{{"crv":"P-256","kty":"EC","x":"{x}","y":"{y}"}}"#);
        let expected_tp = B64_URL.encode(Sha256::digest(expected_canonical.as_bytes()));
        assert_eq!(key.thumbprint(), expected_tp);

        // Sign with JWK header + JSON payload and verify raw ES256 signature.
        let jws = key
            .sign_jws(
                "https://acme.example/new-account",
                "nonce-123",
                None,
                Some(br#"{"termsOfServiceAgreed":true}"#),
            )
            .unwrap();
        let signing_input = format!("{}.{}", jws.protected, jws.payload);
        let sig_bytes = B64_URL.decode(&jws.signature).unwrap();
        assert_eq!(sig_bytes.len(), 64);
        let sig = Signature::from_slice(&sig_bytes).unwrap();
        key.verifying_key()
            .verify(signing_input.as_bytes(), &sig)
            .expect("ES256 signature must verify");

        // Verify POST-as-GET empty payload + kid header.
        let post_as_get = key
            .sign_jws(
                "https://acme.example/order/1",
                "nonce-456",
                Some("https://acme.example/acct/1"),
                None,
            )
            .unwrap();
        assert_eq!(post_as_get.payload, "");
        let protected_decoded: serde_json::Value =
            serde_json::from_slice(&B64_URL.decode(&post_as_get.protected).unwrap()).unwrap();
        assert_eq!(protected_decoded["alg"], "ES256");
        assert_eq!(protected_decoded["kid"], "https://acme.example/acct/1");
        assert!(protected_decoded.get("jwk").is_none());
    }

    #[test]
    fn ip_cert_160h_renewal_threshold_math() {
        let issued = 1_700_000_000u64;
        let expires = issued + IP_CERT_LIFETIME_SECS; // +160h

        // Freshly issued: 160h left -> no renewal.
        assert!(!cert_needs_renewal(expires, issued));
        // 48h + 1s left -> no renewal yet.
        assert!(!cert_needs_renewal(expires, expires - IP_CERT_RENEWAL_WINDOW_SECS - 1));
        // Exactly 48h left -> no renewal yet (< 48h triggers).
        assert!(!cert_needs_renewal(expires, expires - IP_CERT_RENEWAL_WINDOW_SECS));
        // 48h - 1s left -> renew!
        assert!(cert_needs_renewal(expires, expires - IP_CERT_RENEWAL_WINDOW_SECS + 1));
        // Weekly Sunday launch (168h later = 8h past expiry) -> renew!
        assert!(cert_needs_renewal(expires, issued + 168 * 3600));
    }

    #[test]
    fn ip_san_csr_and_tls_alpn_01_and_rustls_server_config() {
        let ipv4 = IpAddr::V4(Ipv4Addr::new(203, 0, 113, 42));
        let (csr_der, csr_key_pem) = generate_ip_csr(ipv4).expect("IPv4 CSR");
        assert!(!csr_der.is_empty());
        assert!(csr_key_pem.contains("BEGIN PRIVATE KEY"));

        let ipv6 = IpAddr::V6("2001:db8::42".parse().unwrap());
        let (csr6_der, _) = generate_ip_csr(ipv6).expect("IPv6 CSR");
        assert!(!csr6_der.is_empty());

        // TLS-ALPN-01 config carries `acme-tls/1`.
        let (alpn_cfg, alpn_pem) =
            build_tls_alpn_01_server_config(ipv4, "tok.thumbprint").expect("ALPN config");
        assert_eq!(alpn_cfg.alpn_protocols, vec![ACME_TLS_ALPN_PROTOCOL.to_vec()]);
        assert!(alpn_pem.cert_chain_pem.contains("BEGIN CERTIFICATE"));

        // LAN dev cert loads into Rustls ServerConfig and tokio-rustls TlsAcceptor.
        let lan_pem =
            generate_lan_dev_cert(&[IpAddr::V4(Ipv4Addr::new(192, 168, 1, 55))]).unwrap();
        let server_cfg = load_rustls_server_config(&lan_pem.cert_chain_pem, &lan_pem.private_key_pem)
            .expect("rustls ServerConfig");
        assert_eq!(
            server_cfg.alpn_protocols,
            vec![b"h2".to_vec(), b"http/1.1".to_vec()]
        );
        let _acceptor =
            load_tls_acceptor(&lan_pem.cert_chain_pem, &lan_pem.private_key_pem).unwrap();
    }

    #[tokio::test]
    async fn mock_local_acme_v2_ip_order_flow_with_bad_nonce_retry() {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let base = format!("http://{addr}");

        let target_ip = IpAddr::V4(Ipv4Addr::new(198, 51, 100, 44));
        let issued_dev_cert = generate_lan_dev_cert(&[target_ip]).unwrap();
        let issued_chain_pem = issued_dev_cert.cert_chain_pem.clone();

        let store = Http01ChallengeStore::new();
        let store_for_server = store.clone();
        let nonce_counter = Arc::new(AtomicUsize::new(1));
        let forced_bad_nonce_done = Arc::new(AtomicUsize::new(0));
        let authz_validated = Arc::new(AtomicUsize::new(0));
        let finalized = Arc::new(AtomicUsize::new(0));
        let token = "mock-http01-token-xyz";

        let base_srv = base.clone();
        let server = tokio::spawn(async move {
            loop {
                let Ok((mut stream, _)) = listener.accept().await else {
                    break;
                };
                let base_url = base_srv.clone();
                let store_srv = store_for_server.clone();
                let nonce_c = Arc::clone(&nonce_counter);
                let bad_nonce_flag = Arc::clone(&forced_bad_nonce_done);
                let authz_flag = Arc::clone(&authz_validated);
                let fin_flag = Arc::clone(&finalized);
                let chain_pem = issued_chain_pem.clone();

                tokio::spawn(async move {
                    let mut buf = vec![0u8; 32768];
                    let n = stream.read(&mut buf).await.unwrap_or(0);
                    if n == 0 {
                        return;
                    }
                    let req = String::from_utf8_lossy(&buf[..n]).to_string();
                    let first_line = req.lines().next().unwrap_or("");
                    let mut parts = first_line.split_whitespace();
                    let method = parts.next().unwrap_or("");
                    let path = parts.next().unwrap_or("");
                    let body_str = req.split_once("\r\n\r\n").map(|(_, b)| b).unwrap_or("");

                    let next_nonce = format!("nonce-{}", nonce_c.fetch_add(1, Ordering::SeqCst));
                    let mut extra_headers = format!("Replay-Nonce: {next_nonce}\r\n");

                    let (status, content_type, body) = match (method, path) {
                        ("GET", "/directory") => (
                            "200 OK",
                            "application/json",
                            serde_json::json!({
                                "newNonce": format!("{base_url}/new-nonce"),
                                "newAccount": format!("{base_url}/new-account"),
                                "newOrder": format!("{base_url}/new-order"),
                            })
                            .to_string(),
                        ),
                        ("HEAD", "/new-nonce") => ("200 OK", "text/plain", String::new()),
                        ("POST", "/new-account") => {
                            if bad_nonce_flag.fetch_add(1, Ordering::SeqCst) == 0 {
                                (
                                    "400 Bad Request",
                                    "application/problem+json",
                                    serde_json::json!({
                                        "type": "urn:ietf:params:acme:error:badNonce",
                                        "detail": "stale nonce"
                                    })
                                    .to_string(),
                                )
                            } else {
                                extra_headers.push_str(&format!(
                                    "Location: {base_url}/acct/1\r\n"
                                ));
                                (
                                    "201 Created",
                                    "application/json",
                                    serde_json::json!({"status": "valid"}).to_string(),
                                )
                            }
                        }
                        ("POST", "/new-order") => {
                            // Verify the JWS payload asks for an IP identifier.
                            let jws: JwsBody = serde_json::from_str(body_str).unwrap();
                            let payload: serde_json::Value =
                                serde_json::from_slice(&B64_URL.decode(&jws.payload).unwrap())
                                    .unwrap();
                            assert_eq!(payload["identifiers"][0]["type"], "ip");
                            assert_eq!(payload["identifiers"][0]["value"], target_ip.to_string());

                            extra_headers.push_str(&format!(
                                "Location: {base_url}/order/1\r\n"
                            ));
                            (
                                "201 Created",
                                "application/json",
                                serde_json::json!({
                                    "status": "pending",
                                    "authorizations": [format!("{base_url}/authz/1")],
                                    "finalize": format!("{base_url}/order/1/finalize"),
                                })
                                .to_string(),
                            )
                        }
                        ("POST", "/authz/1") => {
                            let st = if authz_flag.load(Ordering::SeqCst) > 0 {
                                "valid"
                            } else {
                                "pending"
                            };
                            (
                                "200 OK",
                                "application/json",
                                serde_json::json!({
                                    "status": st,
                                    "challenges": [{
                                        "type": "http-01",
                                        "url": format!("{base_url}/chall/1"),
                                        "token": token,
                                        "status": st
                                    }]
                                })
                                .to_string(),
                            )
                        }
                        ("POST", "/chall/1") => {
                            // Simulate ACME CA validating HTTP-01 store entry!
                            let served = store_srv
                                .handle_path(&format!("/.well-known/acme-challenge/{token}"));
                            assert!(served.is_some(), "HTTP-01 token must be registered before challenge POST");
                            authz_flag.store(1, Ordering::SeqCst);
                            (
                                "200 OK",
                                "application/json",
                                serde_json::json!({"status": "valid"}).to_string(),
                            )
                        }
                        ("POST", "/order/1/finalize") => {
                            let jws: JwsBody = serde_json::from_str(body_str).unwrap();
                            let payload: serde_json::Value =
                                serde_json::from_slice(&B64_URL.decode(&jws.payload).unwrap())
                                    .unwrap();
                            let csr_b64 = payload["csr"].as_str().unwrap();
                            assert!(!B64_URL.decode(csr_b64).unwrap().is_empty());
                            fin_flag.store(1, Ordering::SeqCst);
                            (
                                "200 OK",
                                "application/json",
                                serde_json::json!({
                                    "status": "valid",
                                    "authorizations": [format!("{base_url}/authz/1")],
                                    "finalize": format!("{base_url}/order/1/finalize"),
                                    "certificate": format!("{base_url}/cert/1")
                                })
                                .to_string(),
                            )
                        }
                        ("POST", "/cert/1") => (
                            "200 OK",
                            "application/pem-certificate-chain",
                            chain_pem,
                        ),
                        _ => ("404 Not Found", "text/plain", "not found".to_string()),
                    };

                    let resp = if method == "HEAD" {
                        format!(
                            "HTTP/1.1 {status}\r\n{extra_headers}Content-Length: 0\r\nConnection: close\r\n\r\n"
                        )
                    } else {
                        format!(
                            "HTTP/1.1 {status}\r\n{extra_headers}Content-Type: {content_type}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                            body.len()
                        )
                    };
                    let _ = stream.write_all(resp.as_bytes()).await;
                });
            }
        });

        let account_key = AcmeAccountKey::generate();
        let client = AcmeClient::new(format!("{base}/directory"), account_key)
            .unwrap()
            .with_poll_timing(Duration::from_millis(10), 10);

        let bundle = client
            .order_ip_certificate_http01(target_ip, &store, Some("shortlived"))
            .await
            .expect("mock ACME IP cert order should succeed");

        assert_eq!(bundle.ip, target_ip);
        assert!(bundle.cert_chain_pem.contains("BEGIN CERTIFICATE"));
        assert!(bundle.private_key_pem.contains("BEGIN PRIVATE KEY"));
        assert_eq!(
            bundle.expires_at_epoch_s - bundle.issued_at_epoch_s,
            IP_CERT_LIFETIME_SECS
        );
        assert!(!bundle.needs_renewal(bundle.issued_at_epoch_s));
        // Token must have been cleaned up after order completion.
        assert!(store.lookup(token).is_none());

        server.abort();
    }

    #[test]
    fn account_key_and_cert_bundle_persist_roundtrip() {
        let mut nonce = [0u8; 8];
        rand::rng().fill_bytes(&mut nonce);
        let dir = std::env::temp_dir().join(format!("fch-net-acme-test-{}", hex::encode(nonce)));

        let acct_path = dir.join("account.pem");
        let k1 = AcmeAccountKey::load_or_create(&acct_path).unwrap();
        let k2 = AcmeAccountKey::load_or_create(&acct_path).unwrap();
        assert_eq!(k1.thumbprint(), k2.thumbprint());

        let ip = IpAddr::V4(Ipv4Addr::new(192, 168, 1, 90));
        let pem = generate_lan_dev_cert(&[ip]).unwrap();
        let now = unix_now_secs();
        let bundle = StoredCertBundle {
            ip,
            cert_chain_pem: pem.cert_chain_pem,
            private_key_pem: pem.private_key_pem,
            issued_at_epoch_s: now,
            expires_at_epoch_s: now + IP_CERT_LIFETIME_SECS,
        };
        bundle.save_to_dir(&dir).unwrap();
        let reloaded = StoredCertBundle::load_from_dir(&dir).unwrap();
        assert_eq!(reloaded, bundle);
        let _cfg = reloaded.to_server_config().unwrap();

        let _ = std::fs::remove_dir_all(&dir);
    }
}
