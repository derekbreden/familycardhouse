//! Independent outside HTTPS reachability verification.
//!
//! Registers a short-lived random nonce served at `/.well-known/fch-probe/<nonce>`,
//! asks the relay's `/v1/probe` endpoint to verify that an external browser can reach
//! this host over HTTPS on the expected port, and immediately revokes the nonce.

use std::collections::HashMap;
use std::fmt;
use std::sync::{Arc, RwLock};
use std::time::{Duration, Instant};

use rand::RngCore;
use serde::{Deserialize, Serialize};

/// Well-known probe HTTP path prefix.
pub const PROBE_PATH_PREFIX: &str = "/.well-known/fch-probe/";

/// Expected `service` identifier returned by the probe handler.
pub const PROBE_SERVICE_NAME: &str = "family-card-house";

/// Package version advertised in probe responses.
pub const PROBE_VERSION: &str = env!("CARGO_PKG_VERSION");

/// Default lifetime of a registered probe nonce.
pub const DEFAULT_PROBE_TTL: Duration = Duration::from_secs(30);

/// Default timeout for the outside `/v1/probe` verification round-trip.
pub const DEFAULT_PROBE_TIMEOUT: Duration = Duration::from_secs(4);

#[derive(Debug)]
pub enum ProbeError {
    Http(reqwest::Error),
    InvalidStatus { status: u16, body: String },
    InvalidPayload(String),
}

impl fmt::Display for ProbeError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ProbeError::Http(e) => write!(f, "reachability probe HTTP error: {e}"),
            ProbeError::InvalidStatus { status, body } => {
                write!(f, "reachability probe failed (HTTP {status}): {body}")
            }
            ProbeError::InvalidPayload(msg) => {
                write!(f, "invalid reachability probe response: {msg}")
            }
        }
    }
}

impl std::error::Error for ProbeError {}

impl From<reqwest::Error> for ProbeError {
    fn from(value: reqwest::Error) -> Self {
        ProbeError::Http(value)
    }
}

/// JSON payload returned by `GET /.well-known/fch-probe/<nonce>`.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ProbePayload {
    pub service: String,
    pub nonce: String,
    pub version: String,
}

/// JSON request body POSTed to `<relay_url>/v1/probe`.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ProbeRequest {
    pub port: u16,
    pub nonce: String,
}

/// JSON response parsed from `<relay_url>/v1/probe`.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ProbeResponse {
    pub reachable: bool,
    #[serde(default)]
    pub observed_ip: Option<String>,
    #[serde(default)]
    pub latency_ms: Option<u64>,
    #[serde(default)]
    pub reason: Option<String>,
}

/// Thread-safe registry of active short-lived probe nonces.
#[derive(Clone, Default, Debug)]
pub struct ProbeRegistry {
    nonces: Arc<RwLock<HashMap<String, Instant>>>,
}

impl ProbeRegistry {
    pub fn new() -> Self {
        Self::default()
    }

    /// Generates and registers a fresh 128-bit hex nonce valid for `ttl`.
    pub fn register_nonce(&self, ttl: Duration) -> String {
        let mut bytes = [0u8; 16];
        rand::rng().fill_bytes(&mut bytes);
        let nonce = hex::encode(bytes);
        let now = Instant::now();
        let expires_at = now + ttl;

        if let Ok(mut map) = self.nonces.write() {
            map.retain(|_, exp| *exp > now);
            map.insert(nonce.clone(), expires_at);
        }
        nonce
    }

    /// Checks whether `nonce` is registered and unexpired, returning the JSON payload if valid.
    pub fn verify_and_payload(&self, nonce: &str) -> Option<ProbePayload> {
        let now = Instant::now();
        let valid = self
            .nonces
            .read()
            .ok()?
            .get(nonce)
            .is_some_and(|exp| *exp > now);
        if !valid {
            return None;
        }
        Some(ProbePayload {
            service: PROBE_SERVICE_NAME.to_string(),
            nonce: nonce.to_string(),
            version: PROBE_VERSION.to_string(),
        })
    }

    /// Resolves an HTTP request path like `/.well-known/fch-probe/<nonce>`.
    pub fn handle_path(&self, path: &str) -> Option<ProbePayload> {
        let clean = path.split('?').next().unwrap_or(path);
        let nonce = clean.strip_prefix(PROBE_PATH_PREFIX)?;
        if nonce.is_empty() || nonce.contains('/') {
            return None;
        }
        self.verify_and_payload(nonce)
    }

    /// Revokes a previously issued nonce immediately.
    pub fn revoke(&self, nonce: &str) {
        if let Ok(mut map) = self.nonces.write() {
            map.remove(nonce);
        }
    }

    /// Returns the number of currently unexpired nonces.
    pub fn active_count(&self) -> usize {
        let now = Instant::now();
        self.nonces
            .read()
            .map(|map| map.values().filter(|exp| **exp > now).count())
            .unwrap_or(0)
    }
}

/// Outside HTTPS reachability verifier calling `<relay_base_url>/v1/probe`.
#[derive(Clone, Debug)]
pub struct ReachabilityVerifier {
    probe_url: String,
    http: reqwest::Client,
    nonce_ttl: Duration,
}

impl ReachabilityVerifier {
    pub fn new(relay_base_url: impl AsRef<str>, timeout: Duration) -> Result<Self, ProbeError> {
        let http = reqwest::Client::builder()
            .user_agent(concat!("FamilyCardHouse/", env!("CARGO_PKG_VERSION")))
            .timeout(timeout)
            .build()?;
        let base = relay_base_url.as_ref().trim_end_matches('/');
        Ok(Self {
            probe_url: format!("{base}/v1/probe"),
            http,
            nonce_ttl: DEFAULT_PROBE_TTL,
        })
    }

    pub fn probe_url(&self) -> &str {
        &self.probe_url
    }

    /// Registers a temporary nonce, asks `/v1/probe` to check `external_port`, and revokes
    /// the nonce as soon as verification completes.
    pub async fn verify(
        &self,
        registry: &ProbeRegistry,
        external_port: u16,
    ) -> Result<ProbeResponse, ProbeError> {
        let nonce = registry.register_nonce(self.nonce_ttl);
        let req_body = ProbeRequest {
            port: external_port,
            nonce: nonce.clone(),
        };

        let result = self.http.post(&self.probe_url).json(&req_body).send().await;
        registry.revoke(&nonce);

        let resp = result?;
        let status = resp.status();
        let text = resp.text().await?;
        if !status.is_success() {
            return Err(ProbeError::InvalidStatus {
                status: status.as_u16(),
                body: text,
            });
        }
        serde_json::from_str::<ProbeResponse>(&text)
            .map_err(|e| ProbeError::InvalidPayload(format!("{e}: {text}")))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    #[test]
    fn registry_issues_serves_expires_and_revokes_nonces() {
        let reg = ProbeRegistry::new();
        let nonce = reg.register_nonce(Duration::from_secs(10));
        assert_eq!(nonce.len(), 32); // 16 random bytes hex-encoded
        assert_eq!(reg.active_count(), 1);

        let payload = reg
            .handle_path(&format!("/.well-known/fch-probe/{nonce}?cache=0"))
            .expect("registered nonce should match");
        assert_eq!(payload.service, "family-card-house");
        assert_eq!(payload.nonce, nonce);
        assert_eq!(payload.version, env!("CARGO_PKG_VERSION"));

        let json = serde_json::to_value(&payload).unwrap();
        assert_eq!(json["service"], "family-card-house");
        assert_eq!(json["version"], env!("CARGO_PKG_VERSION"));

        assert!(reg.handle_path("/.well-known/fch-probe/unknown").is_none());
        assert!(reg.handle_path("/other/path").is_none());

        reg.revoke(&nonce);
        assert!(reg.verify_and_payload(&nonce).is_none());
        assert_eq!(reg.active_count(), 0);
    }

    #[tokio::test]
    async fn verifier_posts_port_and_nonce_and_parses_probe_response() {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let registry = ProbeRegistry::new();
        let reg_srv = registry.clone();

        let server = tokio::spawn(async move {
            loop {
                let Ok((mut stream, _)) = listener.accept().await else {
                    break;
                };
                let reg = reg_srv.clone();
                tokio::spawn(async move {
                    let mut buf = vec![0u8; 8192];
                    let n = stream.read(&mut buf).await.unwrap_or(0);
                    if n == 0 {
                        return;
                    }
                    let req = String::from_utf8_lossy(&buf[..n]).to_string();
                    let body = req.split_once("\r\n\r\n").map(|(_, b)| b).unwrap_or("");
                    let parsed: ProbeRequest = serde_json::from_str(body).unwrap();

                    // Simulate the outside verifier fetching /.well-known/fch-probe/<nonce>.
                    let checked = reg.handle_path(&format!("/.well-known/fch-probe/{}", parsed.nonce));
                    let resp_json = if parsed.port == 8443 && checked.is_some() {
                        serde_json::json!({
                            "reachable": true,
                            "observed_ip": "203.0.113.55",
                            "latency_ms": 37,
                            "reason": null
                        })
                    } else {
                        serde_json::json!({
                            "reachable": false,
                            "observed_ip": "203.0.113.55",
                            "latency_ms": 4000,
                            "reason": "timeout"
                        })
                    };
                    let body_out = resp_json.to_string();
                    let resp = format!(
                        "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body_out}",
                        body_out.len()
                    );
                    let _ = stream.write_all(resp.as_bytes()).await;
                });
            }
        });

        let verifier = ReachabilityVerifier::new(format!("http://{addr}"), DEFAULT_PROBE_TIMEOUT).unwrap();
        let ok = verifier.verify(&registry, 8443).await.unwrap();
        assert!(ok.reachable);
        assert_eq!(ok.observed_ip.as_deref(), Some("203.0.113.55"));
        assert_eq!(ok.latency_ms, Some(37));
        assert_eq!(registry.active_count(), 0); // auto-revoked!

        let blocked = verifier.verify(&registry, 9999).await.unwrap();
        assert!(!blocked.reachable);
        assert_eq!(blocked.reason.as_deref(), Some("timeout"));

        server.abort();
    }
}
