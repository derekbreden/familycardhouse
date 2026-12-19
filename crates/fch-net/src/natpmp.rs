//! NAT-PMP (RFC 6886) and Port Control Protocol / PCP (RFC 6887) UDP client.
//!
//! Communicates with the default gateway on UDP port `5351` to query the external
//! IPv4 address, request timed TCP/UDP port mappings, and release mappings cleanly
//! (`lifetime = 0`) on shutdown or drop.

use std::fmt;
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr, SocketAddrV4};
use std::time::Duration;

use rand::RngCore;
use serde::{Deserialize, Serialize};
use tokio::net::UdpSocket;

/// Standard NAT-PMP and PCP server UDP port (RFC 6886 / RFC 6887).
pub const NATPMP_PCP_PORT: u16 = 5351;

/// Default UDP request timeout.
pub const DEFAULT_TIMEOUT: Duration = Duration::from_secs(2);

/// Default requested mapping lifetime (1 hour).
pub const DEFAULT_LEASE_SECONDS: u32 = 3600;

pub const NATPMP_VERSION: u8 = 0;
pub const NATPMP_OP_EXTERNAL_ADDR: u8 = 0;
pub const NATPMP_OP_MAP_UDP: u8 = 1;
pub const NATPMP_OP_MAP_TCP: u8 = 2;

pub const PCP_VERSION: u8 = 2;
pub const PCP_OP_MAP: u8 = 1;
pub const PCP_RESULT_SUCCESS: u8 = 0;
pub const PCP_RESULT_UNSUPP_VERSION: u8 = 1;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "UPPERCASE")]
pub enum NatProtocol {
    Tcp,
    Udp,
}

impl NatProtocol {
    pub const fn natpmp_opcode(self) -> u8 {
        match self {
            NatProtocol::Udp => NATPMP_OP_MAP_UDP,
            NatProtocol::Tcp => NATPMP_OP_MAP_TCP,
        }
    }

    pub const fn iana_number(self) -> u8 {
        match self {
            NatProtocol::Tcp => 6,
            NatProtocol::Udp => 17,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MappingKind {
    NatPmp,
    Pcp,
}

#[derive(Debug)]
pub enum NatPmpError {
    Io(std::io::Error),
    Timeout,
    MalformedPacket(String),
    ProtocolError { code: u16, protocol: MappingKind },
    NonceMismatch,
}

impl fmt::Display for NatPmpError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            NatPmpError::Io(err) => write!(f, "NAT-PMP/PCP I/O error: {err}"),
            NatPmpError::Timeout => write!(f, "NAT-PMP/PCP gateway request timed out"),
            NatPmpError::MalformedPacket(msg) => write!(f, "malformed NAT-PMP/PCP packet: {msg}"),
            NatPmpError::ProtocolError { code, protocol } => {
                write!(f, "{protocol:?} gateway rejected request with code {code}")
            }
            NatPmpError::NonceMismatch => write!(f, "PCP response mapping nonce mismatch"),
        }
    }
}

impl std::error::Error for NatPmpError {}

impl From<std::io::Error> for NatPmpError {
    fn from(value: std::io::Error) -> Self {
        NatPmpError::Io(value)
    }
}

/// Decoded NAT-PMP mapping response (RFC 6886 §3.3).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct NatPmpMappingResponse {
    pub epoch_secs: u32,
    pub internal_port: u16,
    pub external_port: u16,
    pub lifetime_secs: u32,
}

/// Decoded PCP MAP response (RFC 6887 §11.1).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct PcpMapResponse {
    pub epoch_secs: u32,
    pub lifetime_secs: u32,
    pub nonce: [u8; 12],
    pub protocol: u8,
    pub internal_port: u16,
    pub external_port: u16,
    pub external_ip: IpAddr,
}

/// Active NAT-PMP or PCP mapping record.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct NatMapping {
    pub kind: MappingKind,
    pub gateway_addr: SocketAddr,
    pub client_ip: IpAddr,
    pub external_ip: IpAddr,
    pub internal_port: u16,
    pub external_port: u16,
    pub protocol: NatProtocol,
    pub lifetime_secs: u32,
    /// PCP 96-bit mapping nonce (`None` for NAT-PMP).
    pub pcp_nonce: Option<[u8; 12]>,
}

/// RAII lease guard that releases a NAT-PMP or PCP mapping (`lifetime = 0`) on
/// [`release`](Self::release) or best-effort on [`Drop`].
#[derive(Debug)]
pub struct NatLeaseGuard {
    mapping: Option<NatMapping>,
    timeout: Duration,
}

impl NatLeaseGuard {
    pub fn new(mapping: NatMapping, timeout: Duration) -> Self {
        Self {
            mapping: Some(mapping),
            timeout,
        }
    }

    pub fn mapping(&self) -> Option<&NatMapping> {
        self.mapping.as_ref()
    }

    /// Sends a `lifetime = 0` delete request to release the router mapping.
    pub async fn release(&mut self) -> Result<(), NatPmpError> {
        let Some(mapping) = self.mapping.take() else {
            return Ok(());
        };
        let client = NatPmpClient::new(mapping.gateway_addr, self.timeout);
        match mapping.kind {
            MappingKind::NatPmp => {
                client
                    .natpmp_delete_mapping(mapping.protocol, mapping.internal_port)
                    .await
            }
            MappingKind::Pcp => client.pcp_delete_mapping(&mapping).await,
        }
    }
}

impl Drop for NatLeaseGuard {
    fn drop(&mut self) {
        if let Some(mapping) = self.mapping.take() {
            let timeout = self.timeout;
            if let Ok(handle) = tokio::runtime::Handle::try_current() {
                handle.spawn(async move {
                    let client = NatPmpClient::new(mapping.gateway_addr, timeout);
                    let _ = match mapping.kind {
                        MappingKind::NatPmp => {
                            client
                                .natpmp_delete_mapping(mapping.protocol, mapping.internal_port)
                                .await
                        }
                        MappingKind::Pcp => client.pcp_delete_mapping(&mapping).await,
                    };
                });
            }
        }
    }
}

/// Encodes a 2-byte NAT-PMP external address request (RFC 6886 §3.2).
pub const fn encode_natpmp_external_ip_request() -> [u8; 2] {
    [NATPMP_VERSION, NATPMP_OP_EXTERNAL_ADDR]
}

/// Decodes a 12-byte NAT-PMP external address response (RFC 6886 §3.2).
pub fn decode_natpmp_external_ip_response(buf: &[u8]) -> Result<(Ipv4Addr, u32), NatPmpError> {
    if buf.len() < 12 {
        return Err(NatPmpError::MalformedPacket(format!(
            "NAT-PMP external IP response too short: {} bytes",
            buf.len()
        )));
    }
    if buf[0] != NATPMP_VERSION || buf[1] != (NATPMP_OP_EXTERNAL_ADDR + 128) {
        return Err(NatPmpError::MalformedPacket(format!(
            "unexpected NAT-PMP header: ver={} op={}",
            buf[0], buf[1]
        )));
    }
    let result_code = u16::from_be_bytes([buf[2], buf[3]]);
    if result_code != 0 {
        return Err(NatPmpError::ProtocolError {
            code: result_code,
            protocol: MappingKind::NatPmp,
        });
    }
    let epoch = u32::from_be_bytes([buf[4], buf[5], buf[6], buf[7]]);
    let ip = Ipv4Addr::new(buf[8], buf[9], buf[10], buf[11]);
    Ok((ip, epoch))
}

/// Encodes a 12-byte NAT-PMP port mapping request (RFC 6886 §3.3 / §3.4).
///
/// Per RFC 6886 §3.4, a delete request (`lifetime_secs == 0`) zeroes `external_port`.
pub fn encode_natpmp_mapping_request(
    proto: NatProtocol,
    internal_port: u16,
    suggested_external_port: u16,
    lifetime_secs: u32,
) -> [u8; 12] {
    let ext_port = if lifetime_secs == 0 {
        0
    } else {
        suggested_external_port
    };
    let mut pkt = [0u8; 12];
    pkt[0] = NATPMP_VERSION;
    pkt[1] = proto.natpmp_opcode();
    pkt[4..6].copy_from_slice(&internal_port.to_be_bytes());
    pkt[6..8].copy_from_slice(&ext_port.to_be_bytes());
    pkt[8..12].copy_from_slice(&lifetime_secs.to_be_bytes());
    pkt
}

/// Decodes a 16-byte NAT-PMP mapping response (RFC 6886 §3.3).
pub fn decode_natpmp_mapping_response(
    buf: &[u8],
    expected_proto: NatProtocol,
) -> Result<NatPmpMappingResponse, NatPmpError> {
    if buf.len() < 16 {
        return Err(NatPmpError::MalformedPacket(format!(
            "NAT-PMP mapping response too short: {} bytes",
            buf.len()
        )));
    }
    let expected_op = expected_proto.natpmp_opcode() + 128;
    if buf[0] != NATPMP_VERSION || buf[1] != expected_op {
        return Err(NatPmpError::MalformedPacket(format!(
            "unexpected NAT-PMP mapping header: ver={} op={} (expected {})",
            buf[0], buf[1], expected_op
        )));
    }
    let result_code = u16::from_be_bytes([buf[2], buf[3]]);
    if result_code != 0 {
        return Err(NatPmpError::ProtocolError {
            code: result_code,
            protocol: MappingKind::NatPmp,
        });
    }
    Ok(NatPmpMappingResponse {
        epoch_secs: u32::from_be_bytes([buf[4], buf[5], buf[6], buf[7]]),
        internal_port: u16::from_be_bytes([buf[8], buf[9]]),
        external_port: u16::from_be_bytes([buf[10], buf[11]]),
        lifetime_secs: u32::from_be_bytes([buf[12], buf[13], buf[14], buf[15]]),
    })
}

/// Encodes an [`IpAddr`] into RFC 6887's 16-byte IPv6 / IPv4-mapped IPv6 format.
pub fn encode_pcp_ip(ip: IpAddr) -> [u8; 16] {
    match ip {
        IpAddr::V4(v4) => v4.to_ipv6_mapped().octets(),
        IpAddr::V6(v6) => v6.octets(),
    }
}

/// Decodes RFC 6887's 16-byte IP address field back to IPv4 (when IPv4-mapped) or IPv6.
pub fn decode_pcp_ip(bytes: [u8; 16]) -> IpAddr {
    let v6 = Ipv6Addr::from(bytes);
    if let Some(v4) = v6.to_ipv4_mapped() {
        IpAddr::V4(v4)
    } else {
        IpAddr::V6(v6)
    }
}

/// Encodes a 60-byte PCP v2 MAP request (RFC 6887 §11.1).
pub fn encode_pcp_map_request(
    client_ip: IpAddr,
    nonce: [u8; 12],
    proto: NatProtocol,
    internal_port: u16,
    suggested_external_port: u16,
    suggested_external_ip: IpAddr,
    lifetime_secs: u32,
) -> [u8; 60] {
    let mut pkt = [0u8; 60];
    pkt[0] = PCP_VERSION;
    pkt[1] = PCP_OP_MAP; // R=0 | MAP(1)
    pkt[4..8].copy_from_slice(&lifetime_secs.to_be_bytes());
    pkt[8..24].copy_from_slice(&encode_pcp_ip(client_ip));
    pkt[24..36].copy_from_slice(&nonce);
    pkt[36] = proto.iana_number();
    pkt[40..42].copy_from_slice(&internal_port.to_be_bytes());
    pkt[42..44].copy_from_slice(&suggested_external_port.to_be_bytes());
    pkt[44..60].copy_from_slice(&encode_pcp_ip(suggested_external_ip));
    pkt
}

/// Decodes a 60-byte PCP v2 MAP response (RFC 6887 §11.1).
pub fn decode_pcp_map_response(
    buf: &[u8],
    expected_nonce: &[u8; 12],
) -> Result<PcpMapResponse, NatPmpError> {
    if buf.len() < 24 {
        return Err(NatPmpError::MalformedPacket(format!(
            "PCP response shorter than 24-byte header: {} bytes",
            buf.len()
        )));
    }
    if buf[0] != PCP_VERSION {
        return Err(NatPmpError::ProtocolError {
            code: PCP_RESULT_UNSUPP_VERSION as u16,
            protocol: MappingKind::Pcp,
        });
    }
    if buf[1] != (0x80 | PCP_OP_MAP) {
        return Err(NatPmpError::MalformedPacket(format!(
            "unexpected PCP response opcode: 0x{:02x}",
            buf[1]
        )));
    }
    let result_code = buf[3];
    if result_code != PCP_RESULT_SUCCESS {
        return Err(NatPmpError::ProtocolError {
            code: result_code as u16,
            protocol: MappingKind::Pcp,
        });
    }
    if buf.len() < 60 {
        return Err(NatPmpError::MalformedPacket(format!(
            "PCP MAP success response too short: {} bytes",
            buf.len()
        )));
    }
    let mut nonce = [0u8; 12];
    nonce.copy_from_slice(&buf[24..36]);
    if &nonce != expected_nonce {
        return Err(NatPmpError::NonceMismatch);
    }
    let mut ip_bytes = [0u8; 16];
    ip_bytes.copy_from_slice(&buf[44..60]);

    Ok(PcpMapResponse {
        lifetime_secs: u32::from_be_bytes([buf[4], buf[5], buf[6], buf[7]]),
        epoch_secs: u32::from_be_bytes([buf[8], buf[9], buf[10], buf[11]]),
        nonce,
        protocol: buf[36],
        internal_port: u16::from_be_bytes([buf[40], buf[41]]),
        external_port: u16::from_be_bytes([buf[42], buf[43]]),
        external_ip: decode_pcp_ip(ip_bytes),
    })
}

/// Async UDP client for NAT-PMP (RFC 6886) and PCP (RFC 6887).
#[derive(Clone, Debug)]
pub struct NatPmpClient {
    gateway_addr: SocketAddr,
    timeout: Duration,
}

impl NatPmpClient {
    pub fn new(gateway_addr: SocketAddr, timeout: Duration) -> Self {
        Self {
            gateway_addr,
            timeout,
        }
    }

    pub fn for_gateway_ipv4(gateway_ip: Ipv4Addr, timeout: Duration) -> Self {
        Self::new(
            SocketAddr::V4(SocketAddrV4::new(gateway_ip, NATPMP_PCP_PORT)),
            timeout,
        )
    }

    pub fn gateway_addr(&self) -> SocketAddr {
        self.gateway_addr
    }

    async fn exchange(&self, req: &[u8]) -> Result<Vec<u8>, NatPmpError> {
        let bind_addr: SocketAddr = match self.gateway_addr {
            SocketAddr::V4(_) => SocketAddr::V4(SocketAddrV4::new(Ipv4Addr::UNSPECIFIED, 0)),
            SocketAddr::V6(_) => SocketAddr::new(IpAddr::V6(Ipv6Addr::UNSPECIFIED), 0),
        };
        let sock = UdpSocket::bind(bind_addr).await?;
        sock.connect(self.gateway_addr).await?;
        sock.send(req).await?;

        let mut buf = [0u8; 1280];
        let n = tokio::time::timeout(self.timeout, sock.recv(&mut buf))
            .await
            .map_err(|_| NatPmpError::Timeout)??;
        Ok(buf[..n].to_vec())
    }

    /// Queries the gateway's external IPv4 address via NAT-PMP (opcode 0).
    pub async fn natpmp_external_ip(&self) -> Result<Ipv4Addr, NatPmpError> {
        let req = encode_natpmp_external_ip_request();
        let resp = self.exchange(&req).await?;
        let (ip, _epoch) = decode_natpmp_external_ip_response(&resp)?;
        Ok(ip)
    }

    /// Requests a timed NAT-PMP port mapping (`AddMapping`).
    pub async fn natpmp_add_mapping(
        &self,
        client_ip: Ipv4Addr,
        proto: NatProtocol,
        internal_port: u16,
        suggested_external_port: u16,
        lifetime_secs: u32,
    ) -> Result<NatMapping, NatPmpError> {
        let lifetime = if lifetime_secs == 0 {
            DEFAULT_LEASE_SECONDS
        } else {
            lifetime_secs
        };
        let external_ip = self.natpmp_external_ip().await?;
        let req = encode_natpmp_mapping_request(
            proto,
            internal_port,
            suggested_external_port,
            lifetime,
        );
        let resp = self.exchange(&req).await?;
        let parsed = decode_natpmp_mapping_response(&resp, proto)?;

        Ok(NatMapping {
            kind: MappingKind::NatPmp,
            gateway_addr: self.gateway_addr,
            client_ip: IpAddr::V4(client_ip),
            external_ip: IpAddr::V4(external_ip),
            internal_port: parsed.internal_port,
            external_port: parsed.external_port,
            protocol: proto,
            lifetime_secs: parsed.lifetime_secs,
            pcp_nonce: None,
        })
    }

    /// Releases a NAT-PMP mapping by sending `lifetime = 0`.
    pub async fn natpmp_delete_mapping(
        &self,
        proto: NatProtocol,
        internal_port: u16,
    ) -> Result<(), NatPmpError> {
        let req = encode_natpmp_mapping_request(proto, internal_port, 0, 0);
        let resp = self.exchange(&req).await?;
        let parsed = decode_natpmp_mapping_response(&resp, proto)?;
        if parsed.lifetime_secs != 0 {
            return Err(NatPmpError::MalformedPacket(format!(
                "expected lifetime 0 on NAT-PMP delete, got {}",
                parsed.lifetime_secs
            )));
        }
        Ok(())
    }

    /// Requests a timed PCP v2 MAP mapping.
    pub async fn pcp_add_mapping(
        &self,
        client_ip: IpAddr,
        proto: NatProtocol,
        internal_port: u16,
        suggested_external_port: u16,
        lifetime_secs: u32,
    ) -> Result<NatMapping, NatPmpError> {
        let lifetime = if lifetime_secs == 0 {
            DEFAULT_LEASE_SECONDS
        } else {
            lifetime_secs
        };
        let mut nonce = [0u8; 12];
        rand::rng().fill_bytes(&mut nonce);

        let suggested_ip = match client_ip {
            IpAddr::V4(_) => IpAddr::V4(Ipv4Addr::UNSPECIFIED),
            IpAddr::V6(_) => IpAddr::V6(Ipv6Addr::UNSPECIFIED),
        };
        let req = encode_pcp_map_request(
            client_ip,
            nonce,
            proto,
            internal_port,
            suggested_external_port,
            suggested_ip,
            lifetime,
        );
        let resp = self.exchange(&req).await?;
        let parsed = decode_pcp_map_response(&resp, &nonce)?;

        Ok(NatMapping {
            kind: MappingKind::Pcp,
            gateway_addr: self.gateway_addr,
            client_ip,
            external_ip: parsed.external_ip,
            internal_port: parsed.internal_port,
            external_port: parsed.external_port,
            protocol: proto,
            lifetime_secs: parsed.lifetime_secs,
            pcp_nonce: Some(nonce),
        })
    }

    /// Releases an existing PCP v2 mapping by sending `lifetime = 0` with its original nonce.
    pub async fn pcp_delete_mapping(&self, mapping: &NatMapping) -> Result<(), NatPmpError> {
        let nonce = mapping.pcp_nonce.ok_or_else(|| {
            NatPmpError::MalformedPacket("missing PCP nonce for delete request".into())
        })?;
        let req = encode_pcp_map_request(
            mapping.client_ip,
            nonce,
            mapping.protocol,
            mapping.internal_port,
            0,
            IpAddr::V4(Ipv4Addr::UNSPECIFIED),
            0,
        );
        let resp = self.exchange(&req).await?;
        let parsed = decode_pcp_map_response(&resp, &nonce)?;
        if parsed.lifetime_secs != 0 {
            return Err(NatPmpError::MalformedPacket(format!(
                "expected lifetime 0 on PCP delete, got {}",
                parsed.lifetime_secs
            )));
        }
        Ok(())
    }

    /// Attempts PCP v2 first (RFC 6887 §9), falling back to NAT-PMP v0 if PCP is
    /// unsupported, and wraps the granted mapping in an auto-releasing [`NatLeaseGuard`].
    pub async fn map_tcp_pcp_or_natpmp(
        &self,
        client_ip: Ipv4Addr,
        internal_port: u16,
        suggested_external_port: u16,
        lifetime_secs: u32,
    ) -> Result<NatLeaseGuard, NatPmpError> {
        match self
            .pcp_add_mapping(
                IpAddr::V4(client_ip),
                NatProtocol::Tcp,
                internal_port,
                suggested_external_port,
                lifetime_secs,
            )
            .await
        {
            Ok(mapping) => Ok(NatLeaseGuard::new(mapping, self.timeout)),
            Err(_) => {
                let mapping = self
                    .natpmp_add_mapping(
                        client_ip,
                        NatProtocol::Tcp,
                        internal_port,
                        suggested_external_port,
                        lifetime_secs,
                    )
                    .await?;
                Ok(NatLeaseGuard::new(mapping, self.timeout))
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::{Arc, Mutex};

    #[test]
    fn natpmp_packet_encode_decode_roundtrip() {
        assert_eq!(encode_natpmp_external_ip_request(), [0, 0]);

        let ext_resp = [
            0, 128, // ver=0, op=128
            0, 0, // result=0
            0, 0, 0x01, 0x00, // epoch=256
            203, 0, 113, 9, // 203.0.113.9
        ];
        let (ip, epoch) = decode_natpmp_external_ip_response(&ext_resp).unwrap();
        assert_eq!(ip, Ipv4Addr::new(203, 0, 113, 9));
        assert_eq!(epoch, 256);

        let map_req = encode_natpmp_mapping_request(NatProtocol::Tcp, 8443, 8443, 3600);
        assert_eq!(map_req[0], 0);
        assert_eq!(map_req[1], 2);
        assert_eq!(u16::from_be_bytes([map_req[4], map_req[5]]), 8443);
        assert_eq!(u16::from_be_bytes([map_req[6], map_req[7]]), 8443);
        assert_eq!(
            u32::from_be_bytes([map_req[8], map_req[9], map_req[10], map_req[11]]),
            3600
        );

        let del_req = encode_natpmp_mapping_request(NatProtocol::Tcp, 8443, 9999, 0);
        assert_eq!(u16::from_be_bytes([del_req[6], del_req[7]]), 0);
        assert_eq!(
            u32::from_be_bytes([del_req[8], del_req[9], del_req[10], del_req[11]]),
            0
        );
    }

    #[test]
    fn pcp_packet_encode_decode_and_nonce_validation() {
        let nonce = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12];
        let req = encode_pcp_map_request(
            IpAddr::V4(Ipv4Addr::new(192, 168, 1, 50)),
            nonce,
            NatProtocol::Tcp,
            8443,
            8443,
            IpAddr::V4(Ipv4Addr::UNSPECIFIED),
            3600,
        );
        assert_eq!(req[0], 2);
        assert_eq!(req[1], 1);
        assert_eq!(&req[24..36], &nonce);
        assert_eq!(req[36], 6);

        let mut resp = [0u8; 60];
        resp[0] = PCP_VERSION;
        resp[1] = 0x80 | PCP_OP_MAP;
        resp[3] = PCP_RESULT_SUCCESS;
        resp[4..8].copy_from_slice(&3600u32.to_be_bytes());
        resp[8..12].copy_from_slice(&42u32.to_be_bytes());
        resp[24..36].copy_from_slice(&nonce);
        resp[36] = 6;
        resp[40..42].copy_from_slice(&8443u16.to_be_bytes());
        resp[42..44].copy_from_slice(&9443u16.to_be_bytes());
        resp[44..60].copy_from_slice(&encode_pcp_ip(IpAddr::V4(Ipv4Addr::new(198, 51, 100, 5))));

        let decoded = decode_pcp_map_response(&resp, &nonce).unwrap();
        assert_eq!(decoded.external_ip, IpAddr::V4(Ipv4Addr::new(198, 51, 100, 5)));
        assert_eq!(decoded.external_port, 9443);
        assert_eq!(decoded.lifetime_secs, 3600);

        let wrong_nonce = [0u8; 12];
        assert!(matches!(
            decode_pcp_map_response(&resp, &wrong_nonce),
            Err(NatPmpError::NonceMismatch)
        ));
    }

    async fn spawn_mock_gateway(support_pcp: bool) -> (SocketAddr, Arc<Mutex<Vec<String>>>, tokio::task::JoinHandle<()>) {
        let sock = UdpSocket::bind("127.0.0.1:0").await.unwrap();
        let addr = sock.local_addr().unwrap();
        let log: Arc<Mutex<Vec<String>>> = Arc::new(Mutex::new(Vec::new()));
        let log_task = Arc::clone(&log);

        let handle = tokio::spawn(async move {
            let mut buf = [0u8; 1024];
            loop {
                let Ok((n, peer)) = sock.recv_from(&mut buf).await else {
                    break;
                };
                if n < 2 {
                    continue;
                }
                match buf[0] {
                    NATPMP_VERSION => {
                        let op = buf[1];
                        if op == NATPMP_OP_EXTERNAL_ADDR {
                            log_task.lock().unwrap().push("natpmp:ext_ip".into());
                            let mut resp = [0u8; 12];
                            resp[0] = 0;
                            resp[1] = 128;
                            resp[4..8].copy_from_slice(&1000u32.to_be_bytes());
                            resp[8..12].copy_from_slice(&[203, 0, 113, 21]);
                            let _ = sock.send_to(&resp, peer).await;
                        } else if (op == NATPMP_OP_MAP_TCP || op == NATPMP_OP_MAP_UDP) && n >= 12 {
                            let int_port = u16::from_be_bytes([buf[4], buf[5]]);
                            let ext_port = u16::from_be_bytes([buf[6], buf[7]]);
                            let lifetime = u32::from_be_bytes([buf[8], buf[9], buf[10], buf[11]]);
                            log_task
                                .lock()
                                .unwrap()
                                .push(format!("natpmp:map:{int_port}:{ext_port}:{lifetime}"));
                            let granted_ext = if lifetime == 0 { 0 } else if ext_port == 0 { int_port } else { ext_port };
                            let mut resp = [0u8; 16];
                            resp[0] = 0;
                            resp[1] = op + 128;
                            resp[4..8].copy_from_slice(&1001u32.to_be_bytes());
                            resp[8..10].copy_from_slice(&int_port.to_be_bytes());
                            resp[10..12].copy_from_slice(&granted_ext.to_be_bytes());
                            resp[12..16].copy_from_slice(&lifetime.to_be_bytes());
                            let _ = sock.send_to(&resp, peer).await;
                        }
                    }
                    PCP_VERSION => {
                        if !support_pcp {
                            log_task.lock().unwrap().push("pcp:unsupp".into());
                            let mut resp = [0u8; 24];
                            resp[0] = PCP_VERSION;
                            resp[1] = 0x80 | buf[1];
                            resp[3] = PCP_RESULT_UNSUPP_VERSION;
                            let _ = sock.send_to(&resp, peer).await;
                        } else if buf[1] == PCP_OP_MAP && n >= 60 {
                            let lifetime = u32::from_be_bytes([buf[4], buf[5], buf[6], buf[7]]);
                            let int_port = u16::from_be_bytes([buf[40], buf[41]]);
                            let ext_port = u16::from_be_bytes([buf[42], buf[43]]);
                            log_task
                                .lock()
                                .unwrap()
                                .push(format!("pcp:map:{int_port}:{ext_port}:{lifetime}"));
                            let mut resp = [0u8; 60];
                            resp[0] = PCP_VERSION;
                            resp[1] = 0x80 | PCP_OP_MAP;
                            resp[3] = PCP_RESULT_SUCCESS;
                            resp[4..8].copy_from_slice(&lifetime.to_be_bytes());
                            resp[8..12].copy_from_slice(&2000u32.to_be_bytes());
                            resp[24..36].copy_from_slice(&buf[24..36]); // echo nonce
                            resp[36] = buf[36];
                            resp[40..42].copy_from_slice(&int_port.to_be_bytes());
                            let assigned_ext = if lifetime == 0 { 0 } else if ext_port == 0 { int_port } else { ext_port };
                            resp[42..44].copy_from_slice(&assigned_ext.to_be_bytes());
                            resp[44..60].copy_from_slice(&encode_pcp_ip(IpAddr::V4(Ipv4Addr::new(
                                198, 51, 100, 88,
                            ))));
                            let _ = sock.send_to(&resp, peer).await;
                        }
                    }
                    _ => {}
                }
            }
        });

        (addr, log, handle)
    }

    #[tokio::test]
    async fn natpmp_and_pcp_roundtrip_against_local_udp_mock() {
        let (addr, log, server) = spawn_mock_gateway(true).await;
        let client = NatPmpClient::new(addr, Duration::from_secs(2));
        let local_ip = Ipv4Addr::new(192, 168, 1, 20);

        // 1. NAT-PMP external IP + add + delete
        assert_eq!(
            client.natpmp_external_ip().await.unwrap(),
            Ipv4Addr::new(203, 0, 113, 21)
        );
        let nat_map = client
            .natpmp_add_mapping(local_ip, NatProtocol::Tcp, 8443, 8443, 3600)
            .await
            .unwrap();
        assert_eq!(nat_map.external_ip, IpAddr::V4(Ipv4Addr::new(203, 0, 113, 21)));
        assert_eq!(nat_map.external_port, 8443);
        assert_eq!(nat_map.lifetime_secs, 3600);
        client
            .natpmp_delete_mapping(NatProtocol::Tcp, 8443)
            .await
            .unwrap();

        // 2. PCP add + lease guard release (lifetime = 0)
        let mut guard = client
            .map_tcp_pcp_or_natpmp(local_ip, 9443, 9443, 1800)
            .await
            .unwrap();
        let pcp_map = guard.mapping().unwrap();
        assert_eq!(pcp_map.kind, MappingKind::Pcp);
        assert_eq!(pcp_map.external_ip, IpAddr::V4(Ipv4Addr::new(198, 51, 100, 88)));
        assert_eq!(pcp_map.external_port, 9443);
        assert!(pcp_map.pcp_nonce.is_some());
        guard.release().await.unwrap();

        let entries = log.lock().unwrap();
        assert!(entries.iter().any(|e| e == "natpmp:map:8443:8443:3600"));
        assert!(entries.iter().any(|e| e == "natpmp:map:8443:0:0"));
        assert!(entries.iter().any(|e| e == "pcp:map:9443:9443:1800"));
        assert!(entries.iter().any(|e| e == "pcp:map:9443:0:0"));
        server.abort();
    }

    #[tokio::test]
    async fn pcp_falls_back_to_natpmp_when_gateway_returns_unsupp_version() {
        let (addr, log, server) = spawn_mock_gateway(false).await;
        let client = NatPmpClient::new(addr, Duration::from_secs(2));
        let mut guard = client
            .map_tcp_pcp_or_natpmp(Ipv4Addr::new(192, 168, 1, 20), 7443, 7443, 3600)
            .await
            .unwrap();
        assert_eq!(guard.mapping().unwrap().kind, MappingKind::NatPmp);
        assert_eq!(
            guard.mapping().unwrap().external_ip,
            IpAddr::V4(Ipv4Addr::new(203, 0, 113, 21))
        );
        guard.release().await.unwrap();

        let entries = log.lock().unwrap();
        assert!(entries.iter().any(|e| e == "pcp:unsupp"));
        assert!(entries.iter().any(|e| e == "natpmp:map:7443:7443:3600"));
        assert!(entries.iter().any(|e| e == "natpmp:map:7443:0:0"));
        server.abort();
    }
}
