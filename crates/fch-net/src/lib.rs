//! Direct-first internet hosting (UPnP IGD, NAT-PMP/PCP, Let's Encrypt IP certs,
//! outside HTTPS reachability verification) and automatic Cloudflare blind relay fallback.

pub mod acme;
pub mod ingress;
pub mod natpmp;
pub mod probe;
pub mod relay_client;
pub mod upnp;

pub use acme::{
    build_tls_alpn_01_cert, build_tls_alpn_01_server_config, cert_needs_renewal, generate_ip_csr,
    generate_lan_dev_cert, load_rustls_server_config, load_tls_acceptor, AcmeAccountKey,
    AcmeClient, AcmeError, CertKeyPairPem, Http01ChallengeStore, StoredCertBundle,
    IP_CERT_LIFETIME_SECS, IP_CERT_RENEWAL_WINDOW_SECS, LETS_ENCRYPT_PRODUCTION,
    LETS_ENCRYPT_STAGING,
};
pub use ingress::{
    build_relay_invite_url, default_fallback_ice_servers, fetch_ice_servers, IngressConfig,
    IngressError, IngressManager, IngressOptions, IngressStatus, DEFAULT_DIRECT_TIMEOUT,
    DEFAULT_RELAY_BASE_URL,
};
pub use natpmp::{
    MappingKind, NatLeaseGuard, NatMapping, NatPmpClient, NatPmpError, NatProtocol,
    NATPMP_PCP_PORT,
};
pub use probe::{
    ProbeError, ProbePayload, ProbeRegistry, ProbeRequest, ProbeResponse, ReachabilityVerifier,
    PROBE_PATH_PREFIX,
};
pub use relay_client::{
    build_host_relay_url, RelayClient, RelayClientConfig, RelayClientHandle, RelayError,
    RelayEvent, RelayFrame, RelayTarget, TunneledHttpRequest, TunneledHttpResponse,
    FRAME_HEADER_LEN, KIND_CLOSE, KIND_DATA, KIND_HTTP_REQ, KIND_HTTP_RES, KIND_OPEN, KIND_PING,
    KIND_PONG,
};
pub use upnp::{
    detect_default_gateway_ipv4, detect_lan_ipv4, IgdGateway, Protocol as UpnpProtocol,
    SsdpResponse, UpnpError, UpnpLeaseGuard, UpnpMapping, DEFAULT_MAPPING_DESCRIPTION,
    SSDP_MULTICAST_ADDR,
};

pub fn crate_ready() -> bool {
    true
}
