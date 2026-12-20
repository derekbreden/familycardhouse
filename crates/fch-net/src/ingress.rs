//! Direct-first internet ingress orchestration and automatic Cloudflare relay fallback.
//!
//! Attempts UPnP IGD / NAT-PMP / PCP router mapping, IP certificate verification, and
//! an independent outside `/v1/probe` check within a snappy timeout. If direct HTTPS
//! is unreachable (CGNAT, restrictive router, or disabled), silently falls back to the
//! blind WebSocket [`RelayClient`] and exposes the invite URL and ICE servers.
//!
//! When `offline_services` (zero-external-contact mode) is enabled, zero external endpoints are
//! ever contacted.

use std::fmt;
use std::net::{IpAddr, Ipv4Addr};
use std::path::PathBuf;
use std::time::{Duration, Instant};

use fch_core::{ConnectionMode, TelemetrySnapshot};
use serde::{Deserialize, Serialize};

use crate::acme::{
    unix_now_secs, AcmeAccountKey, AcmeClient, Http01ChallengeStore, StoredCertBundle,
    LETS_ENCRYPT_PRODUCTION,
};
use crate::natpmp::{NatLeaseGuard, NatPmpClient, DEFAULT_LEASE_SECONDS as NATPMP_LEASE_SECS};
use crate::probe::{ProbeRegistry, ReachabilityVerifier};
use crate::relay_client::{RelayClient, RelayClientConfig, RelayClientHandle, RelayError, RelayTarget};
use crate::upnp::{
    detect_default_gateway_ipv4, detect_lan_ipv4, IgdGateway, Protocol as UpnpProtocol,
    UpnpLeaseGuard, DEFAULT_LEASE_SECONDS as UPNP_LEASE_SECS, DEFAULT_MAPPING_DESCRIPTION,
};

/// Default Cloudflare Worker relay & probe base URL.
pub const DEFAULT_RELAY_BASE_URL: &str = "https://relay.familycardhouse.com";

/// Default budget for direct-first port mapping + outside HTTPS probe.
pub const DEFAULT_DIRECT_TIMEOUT: Duration = Duration::from_secs(4);

/// Default timeout for `GET /v1/ice`.
pub const DEFAULT_ICE_TIMEOUT: Duration = Duration::from_secs(2);

#[derive(Debug)]
pub enum IngressError {
    Relay(RelayError),
    InvalidConfig(String),
}

impl fmt::Display for IngressError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            IngressError::Relay(e) => write!(f, "relay startup error: {e}"),
            IngressError::InvalidConfig(msg) => write!(f, "invalid ingress configuration: {msg}"),
        }
    }
}

impl std::error::Error for IngressError {}

impl From<RelayError> for IngressError {
    fn from(value: RelayError) -> Self {
        IngressError::Relay(value)
    }
}

/// Primary configuration for [`IngressManager::start`].
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct IngressConfig {
    pub local_port: u16,
    pub house_id: String,
    pub relay_auth: String,
    pub relay_base_url: String,
    /// Offline-services mode: bind local/LAN only and contact zero external company endpoints.
    pub offline_services: bool,
    /// Attempt direct HTTPS hosting before falling back to the blind relay (default `true`).
    pub prefer_direct: bool,
}

impl Default for IngressConfig {
    fn default() -> Self {
        Self {
            local_port: 0,
            house_id: String::new(),
            relay_auth: String::new(),
            relay_base_url: DEFAULT_RELAY_BASE_URL.to_string(),
            offline_services: false,
            prefer_direct: true,
        }
    }
}

impl IngressConfig {
    pub fn new(
        local_port: u16,
        house_id: impl Into<String>,
        relay_auth: impl Into<String>,
    ) -> Self {
        Self {
            local_port,
            house_id: house_id.into(),
            relay_auth: relay_auth.into(),
            ..Self::default()
        }
    }
}

/// Optional advanced hooks for [`IngressManager::start_with_options`].
#[derive(Clone, Debug)]
pub struct IngressOptions {
    /// Total time budget for the direct-first attempt (default 4s).
    pub direct_timeout: Duration,
    /// External TCP port to request/probe (defaults to `config.local_port`).
    pub external_port: Option<u16>,
    /// Shared [`ProbeRegistry`] mounted on the host's HTTP/HTTPS server.
    pub probe_registry: ProbeRegistry,
    /// Optional HTTP-01 challenge store mounted on port 80 for automatic IP cert issuance.
    pub http01_store: Option<Http01ChallengeStore>,
    /// Optional directory for persisting ACME account key and IP certificate bundle.
    pub cert_dir: Option<PathBuf>,
    /// ACME directory URL (defaults to [`LETS_ENCRYPT_PRODUCTION`]).
    pub acme_directory_url: String,
    /// Whether to attempt UPnP IGD / NAT-PMP / PCP router port mapping (default `true`).
    pub enable_router_mapping: bool,
    /// Optional explicit LAN IP override (skips OS route lookup when set).
    pub lan_ip_override: Option<Option<IpAddr>>,
    /// Optional override for how [`RelayClient`] bridges multiplexed clients locally.
    pub relay_target: Option<RelayTarget>,
}

impl Default for IngressOptions {
    fn default() -> Self {
        Self {
            direct_timeout: DEFAULT_DIRECT_TIMEOUT,
            external_port: None,
            probe_registry: ProbeRegistry::new(),
            http01_store: None,
            cert_dir: None,
            acme_directory_url: LETS_ENCRYPT_PRODUCTION.to_string(),
            enable_router_mapping: true,
            lan_ip_override: None,
            relay_target: None,
        }
    }
}

/// Snapshot of the active ingress route, invite links, and ICE servers.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct IngressStatus {
    pub mode: ConnectionMode,
    pub public_url: Option<String>,
    pub lan_url: String,
    pub direct_attempt_summary: String,
    pub ice_servers: Vec<serde_json::Value>,
    pub offline_services: bool,
}

#[derive(Debug)]
enum RouterLease {
    Upnp(UpnpLeaseGuard),
    NatPmp(NatLeaseGuard),
}

impl RouterLease {
    fn external_ip(&self) -> Option<IpAddr> {
        match self {
            RouterLease::Upnp(g) => g
                .mapping()
                .map(|m| m.external_ip)
                .filter(|ip| !ip.is_unspecified())
                .map(IpAddr::V4),
            RouterLease::NatPmp(g) => g
                .mapping()
                .map(|m| m.external_ip)
                .filter(|ip| !ip.is_unspecified()),
        }
    }

    fn external_port(&self) -> Option<u16> {
        match self {
            RouterLease::Upnp(g) => g.mapping().map(|m| m.external_port),
            RouterLease::NatPmp(g) => g.mapping().map(|m| m.external_port),
        }
    }

    async fn release(&mut self) {
        match self {
            RouterLease::Upnp(g) => {
                let _ = g.release().await;
            }
            RouterLease::NatPmp(g) => {
                let _ = g.release().await;
            }
        }
    }
}

/// Manages active direct-first ingress, router port mappings, and relay fallback.
#[derive(Debug)]
pub struct IngressManager {
    status: IngressStatus,
    probe_registry: ProbeRegistry,
    router_lease: Option<RouterLease>,
    relay: Option<RelayClientHandle>,
    cert_bundle: Option<StoredCertBundle>,
}

impl IngressManager {
    /// Starts ingress orchestration with default options.
    pub async fn start(config: IngressConfig) -> Result<Self, IngressError> {
        Self::start_with_options(config, IngressOptions::default()).await
    }

    /// Starts ingress orchestration using a shared [`ProbeRegistry`] and custom options.
    pub async fn start_with_options(
        config: IngressConfig,
        options: IngressOptions,
    ) -> Result<Self, IngressError> {
        let lan_ip = match options.lan_ip_override {
            Some(explicit) => explicit,
            None => detect_lan_ipv4().map(IpAddr::V4),
        };
        let lan_url = match lan_ip {
            Some(ip) => format_http_url("http", &ip.to_string(), config.local_port),
            None => format!("http://127.0.0.1:{}", config.local_port),
        };

        // Offline-services mode: strict zero-external-contact local/LAN operation.
        if config.offline_services {
            let mode = if lan_ip.is_some() {
                ConnectionMode::LanLocal
            } else {
                ConnectionMode::OfflineLoopback
            };
            return Ok(Self {
                status: IngressStatus {
                    mode,
                    public_url: None,
                    lan_url,
                    direct_attempt_summary:
                        "Offline services mode enabled; local/LAN only (zero external contact)."
                            .to_string(),
                    ice_servers: Vec::new(),
                    offline_services: true,
                },
                probe_registry: options.probe_registry,
                router_lease: None,
                relay: None,
                cert_bundle: None,
            });
        }

        let probe_registry = options.probe_registry.clone();
        let external_port = options.external_port.unwrap_or(config.local_port);

        // Attempt direct-first HTTPS hosting if preferred.
        let direct_summary = if config.prefer_direct {
            match tokio::time::timeout(
                options.direct_timeout,
                try_direct_ingress(&config, &options, external_port, lan_ip),
            )
            .await
            {
                Ok(DirectOutcome::Reachable(reached)) => {
                    let DirectReachable {
                        public_url,
                        summary,
                        router_lease,
                        cert_bundle,
                    } = *reached;
                    let ice_servers =
                        fetch_ice_servers(&config.relay_base_url, DEFAULT_ICE_TIMEOUT).await;
                    return Ok(Self {
                        status: IngressStatus {
                            mode: ConnectionMode::DirectHttps,
                            public_url: Some(public_url),
                            lan_url,
                            direct_attempt_summary: summary,
                            ice_servers,
                            offline_services: false,
                        },
                        probe_registry,
                        router_lease,
                        relay: None,
                        cert_bundle,
                    });
                }
                Ok(DirectOutcome::Unreachable(summary)) => summary,
                Err(_) => format!(
                    "Direct reachability check timed out after {}ms; fell back to assisted relay.",
                    options.direct_timeout.as_millis()
                ),
            }
        } else {
            "Direct hosting disabled by configuration; using assisted relay.".to_string()
        };

        // Automatic silent fallback to blind WebSocket relay.
        let target = options.relay_target.unwrap_or(RelayTarget::LocalTcp {
            local_port: config.local_port,
        });
        let relay_cfg = RelayClientConfig {
            relay_base_url: config.relay_base_url.clone(),
            house_id: config.house_id.clone(),
            relay_auth: config.relay_auth.clone(),
            target,
            ping_interval: crate::relay_client::DEFAULT_PING_INTERVAL,
            initial_backoff: crate::relay_client::DEFAULT_INITIAL_BACKOFF,
            max_backoff: crate::relay_client::DEFAULT_MAX_BACKOFF,
        };
        let relay = RelayClient::spawn(relay_cfg)?;
        let public_url = build_relay_invite_url(&config.relay_base_url, &config.house_id);
        let ice_servers = fetch_ice_servers(&config.relay_base_url, DEFAULT_ICE_TIMEOUT).await;

        Ok(Self {
            status: IngressStatus {
                mode: ConnectionMode::AssistedRelay,
                public_url: Some(public_url),
                lan_url,
                direct_attempt_summary: direct_summary,
                ice_servers,
                offline_services: false,
            },
            probe_registry,
            router_lease: None,
            relay: Some(relay),
            cert_bundle: None,
        })
    }

    pub fn status(&self) -> &IngressStatus {
        &self.status
    }

    pub fn probe_registry(&self) -> &ProbeRegistry {
        &self.probe_registry
    }

    pub fn relay_handle(&self) -> Option<&RelayClientHandle> {
        self.relay.as_ref()
    }

    pub fn cert_bundle(&self) -> Option<&StoredCertBundle> {
        self.cert_bundle.as_ref()
    }

    /// Returns privacy-safe session byte telemetry compatible with `fch-core`.
    pub fn telemetry_snapshot(&self) -> TelemetrySnapshot {
        TelemetrySnapshot {
            relayed_bytes_session: self.relay.as_ref().map(|r| r.relayed_bytes()).unwrap_or(0),
            ..TelemetrySnapshot::default()
        }
    }

    /// Releases any active router port mappings and shuts down the relay cleanly.
    pub async fn shutdown(mut self) {
        if let Some(mut lease) = self.router_lease.take() {
            lease.release().await;
        }
        if let Some(relay) = self.relay.take() {
            relay.shutdown().await;
        }
    }
}

enum DirectOutcome {
    Reachable(Box<DirectReachable>),
    Unreachable(String),
}

struct DirectReachable {
    public_url: String,
    summary: String,
    router_lease: Option<RouterLease>,
    cert_bundle: Option<StoredCertBundle>,
}

async fn try_direct_ingress(
    config: &IngressConfig,
    options: &IngressOptions,
    requested_external_port: u16,
    lan_ip: Option<IpAddr>,
) -> DirectOutcome {
    let started = Instant::now();
    let mut notes = Vec::new();
    let mut router_lease: Option<RouterLease> = None;

    // Step 1: Best-effort router mapping (UPnP IGD first, then PCP/NAT-PMP).
    if options.enable_router_mapping {
        let map_budget = options.direct_timeout / 2;
        if let Some((lease, desc)) = attempt_router_mapping(
            config.local_port,
            requested_external_port,
            lan_ip,
            map_budget,
        )
        .await
        {
            notes.push(desc);
            router_lease = Some(lease);
        } else {
            notes.push("no automatic router mapping".to_string());
        }
    } else {
        notes.push("router mapping skipped".to_string());
    }

    let mapped_port = router_lease
        .as_ref()
        .and_then(RouterLease::external_port)
        .unwrap_or(requested_external_port);
    let mapped_ip = router_lease.as_ref().and_then(RouterLease::external_ip);

    // Step 2: Load or refresh IP certificate if a cert directory is configured.
    let mut cert_bundle: Option<StoredCertBundle> = None;
    if let Some(cert_dir) = &options.cert_dir {
        let now = unix_now_secs();
        if let Ok(existing) = StoredCertBundle::load_from_dir(cert_dir) {
            let ip_matches = mapped_ip.is_none_or(|ip| ip == existing.ip);
            if ip_matches && !existing.needs_renewal(now) {
                notes.push(format!("reused valid IP cert for {}", existing.ip));
                cert_bundle = Some(existing);
            }
        }
        if cert_bundle.is_none()
            && let (Some(ip), Some(http01_store)) = (mapped_ip, &options.http01_store)
        {
            let account_path = cert_dir.join("acme-account.pem");
            if let Ok(account_key) = AcmeAccountKey::load_or_create(&account_path)
                && let Ok(acme) = AcmeClient::new(&options.acme_directory_url, account_key)
            {
                match acme
                    .order_ip_certificate_http01(ip, http01_store, Some("shortlived"))
                    .await
                {
                    Ok(bundle) => {
                        let _ = bundle.save_to_dir(cert_dir);
                        notes.push(format!("issued fresh 160h IP cert for {ip}"));
                        cert_bundle = Some(bundle);
                    }
                    Err(err) => {
                        notes.push(format!("IP cert issuance skipped/failed ({err})"));
                    }
                }
            }
        }
    }

    // Step 3: Independent outside HTTPS reachability check via /v1/probe.
    let remaining = options
        .direct_timeout
        .saturating_sub(started.elapsed())
        .max(Duration::from_millis(500));

    let verifier = match ReachabilityVerifier::new(&config.relay_base_url, remaining) {
        Ok(v) => v,
        Err(err) => {
            if let Some(mut lease) = router_lease {
                lease.release().await;
            }
            notes.push(format!("probe client error: {err}"));
            return DirectOutcome::Unreachable(format!(
                "Direct attempt failed ({}); fell back to assisted relay.",
                notes.join("; ")
            ));
        }
    };

    match verifier.verify(&options.probe_registry, mapped_port).await {
        Ok(resp) if resp.reachable => {
            let host = resp
                .observed_ip
                .filter(|s| !s.trim().is_empty())
                .or_else(|| mapped_ip.map(|ip| ip.to_string()));
            let Some(host_ip) = host else {
                if let Some(mut lease) = router_lease {
                    lease.release().await;
                }
                notes.push("probe succeeded without observed_ip".to_string());
                return DirectOutcome::Unreachable(format!(
                    "Direct attempt inconclusive ({}); fell back to assisted relay.",
                    notes.join("; ")
                ));
            };

            let public_url = format_http_url("https", &host_ip, mapped_port);
            if let Some(ms) = resp.latency_ms {
                notes.push(format!("outside HTTPS verified in {ms}ms"));
            } else {
                notes.push("outside HTTPS verified".to_string());
            }
            DirectOutcome::Reachable(Box::new(DirectReachable {
                public_url,
                summary: format!("Direct HTTPS active ({}).", notes.join("; ")),
                router_lease,
                cert_bundle,
            }))
        }
        Ok(resp) => {
            if let Some(mut lease) = router_lease {
                lease.release().await;
            }
            let reason = resp.reason.unwrap_or_else(|| "unreachable".to_string());
            notes.push(format!("outside probe failed ({reason})"));
            DirectOutcome::Unreachable(format!(
                "Direct HTTPS unreachable ({}); fell back to assisted relay.",
                notes.join("; ")
            ))
        }
        Err(err) => {
            if let Some(mut lease) = router_lease {
                lease.release().await;
            }
            notes.push(format!("outside probe error ({err})"));
            DirectOutcome::Unreachable(format!(
                "Direct HTTPS check failed ({}); fell back to assisted relay.",
                notes.join("; ")
            ))
        }
    }
}

async fn attempt_router_mapping(
    local_port: u16,
    external_port: u16,
    lan_ip: Option<IpAddr>,
    budget: Duration,
) -> Option<(RouterLease, String)> {
    let upnp_timeout = budget.min(Duration::from_millis(1200));
    if let Ok(gw) = IgdGateway::discover(upnp_timeout, None).await
        && let Ok(client) = reqwest::Client::builder().timeout(upnp_timeout).build()
        && let Ok(guard) = gw
            .add_port_mapping(
                &client,
                external_port,
                local_port,
                UpnpProtocol::Tcp,
                UPNP_LEASE_SECS,
                DEFAULT_MAPPING_DESCRIPTION,
            )
            .await
    {
        let summary = if let Some(m) = guard.mapping() {
            format!(
                "UPnP IGD mapped TCP {}:{} -> {}:{}",
                m.external_ip, m.external_port, m.internal_ip, m.internal_port
            )
        } else {
            "UPnP IGD mapping active".to_string()
        };
        return Some((RouterLease::Upnp(guard), summary));
    }

    let gw_ip = detect_default_gateway_ipv4()?;
    let local_v4 = match lan_ip {
        Some(IpAddr::V4(v4)) => v4,
        _ => detect_lan_ipv4().unwrap_or(Ipv4Addr::LOCALHOST),
    };
    let nat_timeout = budget.min(Duration::from_millis(800));
    let nat_client = NatPmpClient::for_gateway_ipv4(gw_ip, nat_timeout);
    if let Ok(guard) = nat_client
        .map_tcp_pcp_or_natpmp(local_v4, local_port, external_port, NATPMP_LEASE_SECS)
        .await
    {
        let summary = if let Some(m) = guard.mapping() {
            format!(
                "{:?} mapped TCP {}:{} -> {}",
                m.kind, m.external_ip, m.external_port, m.internal_port
            )
        } else {
            "NAT-PMP/PCP mapping active".to_string()
        };
        return Some((RouterLease::NatPmp(guard), summary));
    }

    None
}

/// Returns free public STUN fallback ICE servers used whenever `/v1/ice` is unreachable.
pub fn default_fallback_ice_servers() -> Vec<serde_json::Value> {
    vec![serde_json::json!({
        "urls": [
            "stun:stun.cloudflare.com:3478",
            "stun:stun.l.google.com:19302"
        ]
    })]
}

/// Fetches ICE servers from `GET <relay_base_url>/v1/ice`, falling back to free STUN
/// servers if the endpoint is unreachable or returns an invalid payload.
pub async fn fetch_ice_servers(
    relay_base_url: &str,
    timeout: Duration,
) -> Vec<serde_json::Value> {
    let Ok(client) = reqwest::Client::builder()
        .user_agent(concat!("FamilyCardHouse/", env!("CARGO_PKG_VERSION")))
        .timeout(timeout)
        .build()
    else {
        return default_fallback_ice_servers();
    };
    let url = format!("{}/v1/ice", relay_base_url.trim_end_matches('/'));
    let Ok(resp) = client.get(&url).send().await else {
        return default_fallback_ice_servers();
    };
    if !resp.status().is_success() {
        return default_fallback_ice_servers();
    }
    let Ok(val) = resp.json::<serde_json::Value>().await else {
        return default_fallback_ice_servers();
    };

    let extracted = val
        .get("iceServers")
        .and_then(|v| v.as_array())
        .or_else(|| val.get("ice_servers").and_then(|v| v.as_array()))
        .or_else(|| val.as_array())
        .cloned()
        .unwrap_or_default();

    if extracted.is_empty() {
        default_fallback_ice_servers()
    } else {
        extracted
    }
}

/// Normalizes a house identifier into a valid lowercase DNS subdomain label.
fn house_subdomain_label(house_id: &str) -> Option<String> {
    let mut out = String::with_capacity(house_id.len());
    for ch in house_id.trim().chars() {
        if ch.is_ascii_alphanumeric() {
            out.push(ch.to_ascii_lowercase());
        } else if ch == '_' || ch == '-' {
            out.push('-');
        }
    }
    let trimmed = out.trim_matches('-').to_string();
    if trimmed.is_empty() || trimmed.len() > 63 {
        return None;
    }
    if matches!(
        trimmed.as_str(),
        "www" | "relay" | "api" | "status" | "mail" | "docs" | "cdn" | "demo" | "downloads"
    ) {
        return None;
    }
    Some(trimmed)
}

/// Builds the browser-facing invite URL for a house served through the relay.
///
/// When pointing at the production `familycardhouse.com` relay, returns a clean
/// per-house wildcard origin (`https://<house>.familycardhouse.com`) so each
/// family house gets isolated browser storage, camera/mic permissions, and
/// human-readable `/join/<code>` links. For local tests or custom relay hosts,
/// falls back to `<relay_base_url>/join/<house_id>`.
pub fn build_relay_invite_url(relay_base_url: &str, house_id: &str) -> String {
    let base = relay_base_url.trim().trim_end_matches('/');
    if let Ok(parsed) = reqwest::Url::parse(base)
        && let Some(host) = parsed.host_str()
    {
        let host_lower = host.to_ascii_lowercase();
        if (host_lower == "relay.familycardhouse.com"
            || host_lower == "familycardhouse.com")
            && let Some(label) = house_subdomain_label(house_id)
        {
            return format!("https://{label}.familycardhouse.com");
        }
    }
    format!("{base}/join/{house_id}")
}

fn format_http_url(scheme: &str, host: &str, port: u16) -> String {
    let formatted_host = if host.contains(':') && !host.starts_with('[') {
        format!("[{host}]")
    } else {
        host.to_string()
    };
    let is_default_port =
        (scheme == "https" && port == 443) || (scheme == "http" && port == 80);
    if is_default_port {
        format!("{scheme}://{formatted_host}")
    } else {
        format!("{scheme}://{formatted_host}:{port}")
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicUsize, Ordering};
    use std::sync::Arc;
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    #[tokio::test]
    async fn offline_services_mode_makes_zero_external_requests() {
        let canary_listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let canary_addr = canary_listener.local_addr().unwrap();
        let hits = Arc::new(AtomicUsize::new(0));
        let hits_srv = Arc::clone(&hits);

        let canary = tokio::spawn(async move {
            loop {
                if canary_listener.accept().await.is_ok() {
                    hits_srv.fetch_add(1, Ordering::SeqCst);
                }
            }
        });

        // 1. With LAN IP -> LanLocal
        let cfg = IngressConfig {
            local_port: 8443,
            house_id: "offline-house".into(),
            relay_auth: "unused".into(),
            relay_base_url: format!("http://{canary_addr}"),
            offline_services: true,
            prefer_direct: true,
        };
        let opts = IngressOptions {
            lan_ip_override: Some(Some(IpAddr::V4(Ipv4Addr::new(192, 168, 1, 77)))),
            ..IngressOptions::default()
        };
        let mgr = IngressManager::start_with_options(cfg.clone(), opts)
            .await
            .unwrap();
        assert_eq!(mgr.status().mode, ConnectionMode::LanLocal);
        assert_eq!(mgr.status().lan_url, "http://192.168.1.77:8443");
        assert!(mgr.status().public_url.is_none());
        assert!(mgr.status().ice_servers.is_empty());
        assert!(mgr.status().offline_services);
        assert!(mgr.relay_handle().is_none());
        mgr.shutdown().await;

        // 2. Without LAN IP -> OfflineLoopback
        let opts_loopback = IngressOptions {
            lan_ip_override: Some(None),
            ..IngressOptions::default()
        };
        let mgr2 = IngressManager::start_with_options(cfg, opts_loopback)
            .await
            .unwrap();
        assert_eq!(mgr2.status().mode, ConnectionMode::OfflineLoopback);
        assert_eq!(mgr2.status().lan_url, "http://127.0.0.1:8443");
        mgr2.shutdown().await;

        assert_eq!(
            hits.load(Ordering::SeqCst),
            0,
            "offline-services mode must contact ZERO external endpoints"
        );
        canary.abort();
    }

    #[tokio::test]
    async fn direct_first_succeeds_when_outside_probe_confirms_reachability() {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();

        let server = tokio::spawn(async move {
            loop {
                let Ok((mut stream, _)) = listener.accept().await else {
                    break;
                };
                tokio::spawn(async move {
                    let mut buf = vec![0u8; 8192];
                    let n = stream.read(&mut buf).await.unwrap_or(0);
                    if n == 0 {
                        return;
                    }
                    let req = String::from_utf8_lossy(&buf[..n]).to_string();
                    let first = req.lines().next().unwrap_or("");
                    let (status, body) = if first.starts_with("POST /v1/probe") {
                        (
                            "200 OK",
                            serde_json::json!({
                                "reachable": true,
                                "observed_ip": "203.0.113.42",
                                "latency_ms": 29,
                                "reason": null
                            })
                            .to_string(),
                        )
                    } else if first.starts_with("GET /v1/ice") {
                        (
                            "200 OK",
                            serde_json::json!({
                                "iceServers": [
                                    { "urls": ["stun:stun.cloudflare.com:3478"] },
                                    { "urls": ["turn:turn.cloudflare.com:3478"], "username": "u", "credential": "c" }
                                ]
                            })
                            .to_string(),
                        )
                    } else {
                        ("404 Not Found", "{}".to_string())
                    };
                    let resp = format!(
                        "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                        body.len()
                    );
                    let _ = stream.write_all(resp.as_bytes()).await;
                });
            }
        });

        let cfg = IngressConfig {
            local_port: 8443,
            house_id: "direct-house".into(),
            relay_auth: "tok".into(),
            relay_base_url: format!("http://{addr}"),
            offline_services: false,
            prefer_direct: true,
        };
        let opts = IngressOptions {
            enable_router_mapping: false,
            lan_ip_override: Some(Some(IpAddr::V4(Ipv4Addr::new(192, 168, 1, 10)))),
            ..IngressOptions::default()
        };

        let mgr = IngressManager::start_with_options(cfg, opts).await.unwrap();
        assert_eq!(mgr.status().mode, ConnectionMode::DirectHttps);
        assert_eq!(
            mgr.status().public_url.as_deref(),
            Some("https://203.0.113.42:8443")
        );
        assert_eq!(mgr.status().ice_servers.len(), 2);
        assert!(mgr.relay_handle().is_none());
        assert!(mgr.status().direct_attempt_summary.contains("29ms"));

        mgr.shutdown().await;
        server.abort();
    }

    #[tokio::test]
    async fn direct_failure_automatically_falls_back_to_relay_and_free_stun() {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let ws_connected = Arc::new(AtomicUsize::new(0));
        let ws_flag = Arc::clone(&ws_connected);

        let server = tokio::spawn(async move {
            loop {
                let Ok((mut stream, _)) = listener.accept().await else {
                    break;
                };
                let ws_c = Arc::clone(&ws_flag);
                tokio::spawn(async move {
                    let mut peek = [0u8; 256];
                    let n = stream.peek(&mut peek).await.unwrap_or(0);
                    let head = String::from_utf8_lossy(&peek[..n]);
                    if head.starts_with("GET /v1/host/") {
                        if let Ok(_ws) = tokio_tungstenite::accept_async(stream).await {
                            ws_c.fetch_add(1, Ordering::SeqCst);
                            tokio::time::sleep(Duration::from_secs(5)).await;
                        }
                        return;
                    }

                    let mut buf = vec![0u8; 8192];
                    let n = stream.read(&mut buf).await.unwrap_or(0);
                    if n == 0 {
                        return;
                    }
                    let req = String::from_utf8_lossy(&buf[..n]).to_string();
                    let first = req.lines().next().unwrap_or("");
                    let (status, body) = if first.starts_with("POST /v1/probe") {
                        (
                            "200 OK",
                            serde_json::json!({
                                "reachable": false,
                                "observed_ip": "198.51.100.9",
                                "latency_ms": 3000,
                                "reason": "cgnat_blocked"
                            })
                            .to_string(),
                        )
                    } else if first.starts_with("GET /v1/ice") {
                        // Force ICE failure to verify free STUN fallback.
                        ("503 Service Unavailable", "unavailable".to_string())
                    } else {
                        ("404 Not Found", "{}".to_string())
                    };
                    let resp = format!(
                        "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                        body.len()
                    );
                    let _ = stream.write_all(resp.as_bytes()).await;
                });
            }
        });

        let cfg = IngressConfig {
            local_port: 8443,
            house_id: "cgnat-house".into(),
            relay_auth: "secret".into(),
            relay_base_url: format!("http://{addr}"),
            offline_services: false,
            prefer_direct: true,
        };
        let opts = IngressOptions {
            enable_router_mapping: false,
            direct_timeout: Duration::from_secs(2),
            lan_ip_override: Some(Some(IpAddr::V4(Ipv4Addr::new(192, 168, 1, 10)))),
            ..IngressOptions::default()
        };

        let mgr = IngressManager::start_with_options(cfg, opts).await.unwrap();
        assert_eq!(mgr.status().mode, ConnectionMode::AssistedRelay);
        assert_eq!(
            mgr.status().public_url.as_deref(),
            Some(format!("http://{addr}/join/cgnat-house").as_str())
        );
        assert!(mgr.status().direct_attempt_summary.contains("cgnat_blocked"));
        // Free STUN fallback should be populated.
        assert_eq!(mgr.status().ice_servers, default_fallback_ice_servers());

        let relay = mgr.relay_handle().expect("relay handle must be active");
        assert!(relay.wait_connected(Duration::from_secs(2)).await);
        assert!(ws_connected.load(Ordering::SeqCst) >= 1);

        mgr.shutdown().await;
        server.abort();
    }

    #[test]
    fn wildcard_subdomain_invite_urls_use_dns_safe_house_labels() {
        assert_eq!(
            build_relay_invite_url("https://relay.familycardhouse.com", "fch_abc12345"),
            "https://fch-abc12345.familycardhouse.com"
        );
        assert_eq!(
            build_relay_invite_url("https://relay.familycardhouse.com/", "Oak-Table"),
            "https://oak-table.familycardhouse.com"
        );
        // Reserved subdomains and non-production relays fall back safely to /join/<house_id>.
        assert_eq!(
            build_relay_invite_url("https://relay.familycardhouse.com", "demo"),
            "https://relay.familycardhouse.com/join/demo"
        );
        assert_eq!(
            build_relay_invite_url("http://127.0.0.1:8787", "fch_abc12345"),
            "http://127.0.0.1:8787/join/fch_abc12345"
        );
    }
}
