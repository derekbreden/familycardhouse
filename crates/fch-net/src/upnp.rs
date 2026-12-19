//! UPnP Internet Gateway Device (IGD) discovery and port mapping client.
//!
//! Uses SSDP `M-SEARCH` (multicast `239.255.255.250:1900` plus optional unicast
//! gateway fallback), parses the router's device description XML for a
//! `WANIPConnection` or `WANPPPConnection` control URL, and manages finite-lease
//! port mappings via SOAP with automatic cleanup on shutdown or drop.

use std::collections::HashSet;
use std::fmt;
use std::net::{IpAddr, Ipv4Addr, SocketAddr, SocketAddrV4, UdpSocket as StdUdpSocket};
use std::time::{Duration, Instant};

use serde::{Deserialize, Serialize};
use tokio::net::UdpSocket;

/// Standard SSDP multicast destination (`239.255.255.250:1900`).
pub const SSDP_MULTICAST_ADDR: SocketAddrV4 =
    SocketAddrV4::new(Ipv4Addr::new(239, 255, 255, 250), 1900);

/// Default SSDP discovery wait window.
pub const DEFAULT_DISCOVERY_TIMEOUT: Duration = Duration::from_secs(2);

/// Default finite port-mapping lease duration (1 hour).
pub const DEFAULT_LEASE_SECONDS: u32 = 3600;

/// Human-readable router mapping label.
pub const DEFAULT_MAPPING_DESCRIPTION: &str = "Family Card House";

const SEARCH_TARGETS: &[&str] = &[
    "urn:schemas-upnp-org:device:InternetGatewayDevice:1",
    "urn:schemas-upnp-org:device:InternetGatewayDevice:2",
    "urn:schemas-upnp-org:service:WANIPConnection:1",
    "urn:schemas-upnp-org:service:WANPPPConnection:1",
];

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "UPPERCASE")]
pub enum Protocol {
    Tcp,
    Udp,
}

impl Protocol {
    pub const fn as_str(self) -> &'static str {
        match self {
            Protocol::Tcp => "TCP",
            Protocol::Udp => "UDP",
        }
    }
}

#[derive(Debug)]
pub enum UpnpError {
    Io(std::io::Error),
    Http(reqwest::Error),
    NoGatewayFound,
    ControlUrlNotFound,
    SoapFault { status: u16, message: String },
    InvalidResponse(String),
}

impl fmt::Display for UpnpError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            UpnpError::Io(err) => write!(f, "UPnP I/O error: {err}"),
            UpnpError::Http(err) => write!(f, "UPnP HTTP error: {err}"),
            UpnpError::NoGatewayFound => write!(f, "no UPnP IGD gateway discovered"),
            UpnpError::ControlUrlNotFound => {
                write!(f, "no WANIPConnection/WANPPPConnection control URL in device XML")
            }
            UpnpError::SoapFault { status, message } => {
                write!(f, "UPnP SOAP error (HTTP {status}): {message}")
            }
            UpnpError::InvalidResponse(msg) => write!(f, "invalid UPnP response: {msg}"),
        }
    }
}

impl std::error::Error for UpnpError {}

impl From<std::io::Error> for UpnpError {
    fn from(value: std::io::Error) -> Self {
        UpnpError::Io(value)
    }
}

impl From<reqwest::Error> for UpnpError {
    fn from(value: reqwest::Error) -> Self {
        UpnpError::Http(value)
    }
}

/// Parsed fields from a single SSDP `M-SEARCH` response datagram.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SsdpResponse {
    pub location: String,
    pub server: Option<String>,
    pub st: Option<String>,
    pub usn: Option<String>,
}

/// A discovered UPnP IGD gateway ready for SOAP actions.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct IgdGateway {
    pub location_url: String,
    pub control_url: String,
    pub service_type: String,
    pub local_ip: Ipv4Addr,
}

/// Active UPnP port mapping details.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct UpnpMapping {
    pub external_ip: Ipv4Addr,
    pub external_port: u16,
    pub internal_ip: Ipv4Addr,
    pub internal_port: u16,
    pub protocol: Protocol,
    pub lease_seconds: u32,
    pub description: String,
    pub control_url: String,
    pub service_type: String,
}

/// RAII lease guard that deletes its UPnP mapping on explicit [`release`](Self::release)
/// or best-effort on [`Drop`].
#[derive(Debug)]
pub struct UpnpLeaseGuard {
    mapping: Option<UpnpMapping>,
    client: reqwest::Client,
}

impl UpnpLeaseGuard {
    pub fn new(mapping: UpnpMapping, client: reqwest::Client) -> Self {
        Self {
            mapping: Some(mapping),
            client,
        }
    }

    pub fn mapping(&self) -> Option<&UpnpMapping> {
        self.mapping.as_ref()
    }

    /// Explicitly removes the router port mapping and disarms the drop cleanup.
    pub async fn release(&mut self) -> Result<(), UpnpError> {
        let Some(mapping) = self.mapping.take() else {
            return Ok(());
        };
        delete_port_mapping_at(
            &self.client,
            &mapping.control_url,
            &mapping.service_type,
            mapping.external_port,
            mapping.protocol,
        )
        .await
    }
}

impl Drop for UpnpLeaseGuard {
    fn drop(&mut self) {
        if let Some(mapping) = self.mapping.take()
            && let Ok(handle) = tokio::runtime::Handle::try_current()
        {
            let client = self.client.clone();
            handle.spawn(async move {
                let _ = delete_port_mapping_at(
                    &client,
                    &mapping.control_url,
                    &mapping.service_type,
                    mapping.external_port,
                    mapping.protocol,
                )
                .await;
            });
        }
    }
}

/// Builds an SSDP `M-SEARCH` datagram payload.
pub fn build_msearch_packet(search_target: &str, mx_secs: u8) -> String {
    format!(
        "M-SEARCH * HTTP/1.1\r\n\
         HOST: 239.255.255.250:1900\r\n\
         MAN: \"ssdp:discover\"\r\n\
         MX: {mx_secs}\r\n\
         ST: {search_target}\r\n\
         \r\n"
    )
}

/// Parses an SSDP HTTP response packet into an [`SsdpResponse`].
pub fn parse_ssdp_response(raw: &str) -> Option<SsdpResponse> {
    let mut lines = raw.lines();
    let status_line = lines.next()?.trim();
    if !(status_line.starts_with("HTTP/1.1 200") || status_line.starts_with("HTTP/1.0 200")) {
        return None;
    }

    let mut location = None;
    let mut server = None;
    let mut st = None;
    let mut usn = None;

    for line in lines {
        let trimmed = line.trim();
        if trimmed.is_empty() {
            break;
        }
        let Some((name, value)) = trimmed.split_once(':') else {
            continue;
        };
        let value = value.trim();
        if value.is_empty() {
            continue;
        }
        match name.trim().to_ascii_lowercase().as_str() {
            "location" => location = Some(value.to_string()),
            "server" => server = Some(value.to_string()),
            "st" => st = Some(value.to_string()),
            "usn" => usn = Some(value.to_string()),
            _ => {}
        }
    }

    Some(SsdpResponse {
        location: location?,
        server,
        st,
        usn,
    })
}

/// Extracts the preferred `(service_type, resolved_control_url)` from a UPnP device
/// description XML document.
pub fn extract_control_url(xml: &str, location_url: &str) -> Option<(String, String)> {
    let url_base = extract_xml_tag_value(xml, "URLBase")
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| location_url.to_string());

    let mut best: Option<(u8, String, String)> = None;

    for block in iter_xml_blocks(xml, "service") {
        let Some(service_type) = extract_xml_tag_value(block, "serviceType") else {
            continue;
        };
        let Some(control_url) = extract_xml_tag_value(block, "controlURL") else {
            continue;
        };

        let service_type = service_type.trim();
        let control_url = control_url.trim();
        if control_url.is_empty() {
            continue;
        }

        let priority = if service_type.contains("WANIPConnection:2") {
            3
        } else if service_type.contains("WANIPConnection") {
            2
        } else if service_type.contains("WANPPPConnection") {
            1
        } else {
            continue;
        };

        let resolved = resolve_url(&url_base, control_url)?;
        if best.as_ref().is_none_or(|(p, _, _)| priority > *p) {
            best = Some((priority, service_type.to_string(), resolved));
        }
    }

    best.map(|(_, st, url)| (st, url))
}

/// Builds the SOAP envelope for `GetExternalIPAddress`.
pub fn build_get_external_ip_envelope(service_type: &str) -> String {
    let st = xml_escape(service_type);
    format!(
        "<?xml version=\"1.0\" encoding=\"utf-8\"?>\
         <s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" \
         s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\">\
         <s:Body>\
         <u:GetExternalIPAddress xmlns:u=\"{st}\"/>\
         </s:Body>\
         </s:Envelope>"
    )
}

/// Builds the SOAP envelope for `AddPortMapping`.
pub fn build_add_port_mapping_envelope(
    service_type: &str,
    external_port: u16,
    protocol: Protocol,
    internal_port: u16,
    internal_ip: Ipv4Addr,
    description: &str,
    lease_seconds: u32,
) -> String {
    let st = xml_escape(service_type);
    let desc = xml_escape(description);
    let proto = protocol.as_str();
    format!(
        "<?xml version=\"1.0\" encoding=\"utf-8\"?>\
         <s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" \
         s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\">\
         <s:Body>\
         <u:AddPortMapping xmlns:u=\"{st}\">\
         <NewRemoteHost></NewRemoteHost>\
         <NewExternalPort>{external_port}</NewExternalPort>\
         <NewProtocol>{proto}</NewProtocol>\
         <NewInternalPort>{internal_port}</NewInternalPort>\
         <NewInternalClient>{internal_ip}</NewInternalClient>\
         <NewEnabled>1</NewEnabled>\
         <NewPortMappingDescription>{desc}</NewPortMappingDescription>\
         <NewLeaseDuration>{lease_seconds}</NewLeaseDuration>\
         </u:AddPortMapping>\
         </s:Body>\
         </s:Envelope>"
    )
}

/// Builds the SOAP envelope for `DeletePortMapping`.
pub fn build_delete_port_mapping_envelope(
    service_type: &str,
    external_port: u16,
    protocol: Protocol,
) -> String {
    let st = xml_escape(service_type);
    let proto = protocol.as_str();
    format!(
        "<?xml version=\"1.0\" encoding=\"utf-8\"?>\
         <s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" \
         s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\">\
         <s:Body>\
         <u:DeletePortMapping xmlns:u=\"{st}\">\
         <NewRemoteHost></NewRemoteHost>\
         <NewExternalPort>{external_port}</NewExternalPort>\
         <NewProtocol>{proto}</NewProtocol>\
         </u:DeletePortMapping>\
         </s:Body>\
         </s:Envelope>"
    )
}

/// Extracts the external IPv4 address from a `GetExternalIPAddressResponse` SOAP body.
pub fn parse_external_ip_response(xml: &str) -> Result<Ipv4Addr, UpnpError> {
    let raw = extract_xml_tag_value(xml, "NewExternalIPAddress")
        .ok_or_else(|| UpnpError::InvalidResponse("missing NewExternalIPAddress tag".into()))?;
    raw.trim()
        .parse::<Ipv4Addr>()
        .map_err(|_| UpnpError::InvalidResponse(format!("invalid external IPv4: {}", raw.trim())))
}

/// Extracts a human-readable SOAP fault string if present in an XML error body.
pub fn parse_soap_fault(xml: &str) -> Option<String> {
    let code = extract_xml_tag_value(xml, "errorCode").map(|s| s.trim().to_string());
    let desc = extract_xml_tag_value(xml, "errorDescription")
        .or_else(|| extract_xml_tag_value(xml, "faultstring"))
        .map(|s| s.trim().to_string());
    match (code, desc) {
        (Some(c), Some(d)) => Some(format!("{c}: {d}")),
        (None, Some(d)) => Some(d),
        (Some(c), None) => Some(format!("errorCode {c}")),
        (None, None) => None,
    }
}

impl IgdGateway {
    /// Discovers a UPnP IGD gateway via SSDP multicast (`239.255.255.250:1900`) and
    /// an optional unicast gateway fallback.
    pub async fn discover(
        timeout: Duration,
        unicast_gateway: Option<Ipv4Addr>,
    ) -> Result<Self, UpnpError> {
        let socket = UdpSocket::bind(SocketAddrV4::new(Ipv4Addr::UNSPECIFIED, 0)).await?;
        let mx_secs = timeout.as_secs().clamp(1, 5) as u8;

        let mut targets = vec![SocketAddr::V4(SSDP_MULTICAST_ADDR)];
        if let Some(gw) = unicast_gateway.or_else(detect_default_gateway_ipv4) {
            targets.push(SocketAddr::V4(SocketAddrV4::new(gw, 1900)));
        }

        for st in SEARCH_TARGETS {
            let packet = build_msearch_packet(st, mx_secs);
            for target in &targets {
                let _ = socket.send_to(packet.as_bytes(), target).await;
            }
        }

        let deadline = Instant::now() + timeout;
        let mut seen_locations = HashSet::new();
        let mut candidates = Vec::new();
        let mut buf = [0u8; 4096];

        while let Some(remaining) = deadline.checked_duration_since(Instant::now()) {
            if remaining.is_zero() {
                break;
            }
            match tokio::time::timeout(remaining, socket.recv_from(&mut buf)).await {
                Ok(Ok((n, src))) => {
                    if let Ok(text) = std::str::from_utf8(&buf[..n])
                        && let Some(resp) = parse_ssdp_response(text)
                        && seen_locations.insert(resp.location.clone())
                    {
                        candidates.push((resp.location, src.ip()));
                    }
                }
                Ok(Err(_)) | Err(_) => break,
            }
        }

        if candidates.is_empty() {
            return Err(UpnpError::NoGatewayFound);
        }

        let client = reqwest::Client::builder()
            .timeout(timeout.max(Duration::from_secs(2)))
            .build()?;

        for (location, src_ip) in candidates {
            let local_ip = match src_ip {
                IpAddr::V4(gw_ip) => detect_local_ipv4_for(gw_ip),
                IpAddr::V6(_) => None,
            }
            .or_else(detect_lan_ipv4)
            .unwrap_or(Ipv4Addr::LOCALHOST);

            if let Ok(gw) = Self::from_location(&client, &location, local_ip).await {
                return Ok(gw);
            }
        }

        Err(UpnpError::ControlUrlNotFound)
    }

    /// Fetches and parses the UPnP device description XML at `location_url`.
    pub async fn from_location(
        client: &reqwest::Client,
        location_url: &str,
        local_ip: Ipv4Addr,
    ) -> Result<Self, UpnpError> {
        let resp = client.get(location_url).send().await?;
        let status = resp.status();
        let xml = resp.text().await?;
        if !status.is_success() {
            return Err(UpnpError::SoapFault {
                status: status.as_u16(),
                message: format!("failed fetching device description at {location_url}"),
            });
        }
        let (service_type, control_url) =
            extract_control_url(&xml, location_url).ok_or(UpnpError::ControlUrlNotFound)?;
        Ok(Self {
            location_url: location_url.to_string(),
            control_url,
            service_type,
            local_ip,
        })
    }

    /// Queries the router's external WAN IPv4 address via `GetExternalIPAddress`.
    pub async fn get_external_ip(&self, client: &reqwest::Client) -> Result<Ipv4Addr, UpnpError> {
        let envelope = build_get_external_ip_envelope(&self.service_type);
        let body = soap_post(
            client,
            &self.control_url,
            &self.service_type,
            "GetExternalIPAddress",
            envelope,
        )
        .await?;
        parse_external_ip_response(&body)
    }

    /// Requests a finite-lease port mapping and returns an RAII [`UpnpLeaseGuard`].
    pub async fn add_port_mapping(
        &self,
        client: &reqwest::Client,
        external_port: u16,
        internal_port: u16,
        protocol: Protocol,
        lease_seconds: u32,
        description: &str,
    ) -> Result<UpnpLeaseGuard, UpnpError> {
        let lease_seconds = if lease_seconds == 0 {
            DEFAULT_LEASE_SECONDS
        } else {
            lease_seconds
        };
        let description = if description.trim().is_empty() {
            DEFAULT_MAPPING_DESCRIPTION
        } else {
            description
        };
        let envelope = build_add_port_mapping_envelope(
            &self.service_type,
            external_port,
            protocol,
            internal_port,
            self.local_ip,
            description,
            lease_seconds,
        );
        soap_post(
            client,
            &self.control_url,
            &self.service_type,
            "AddPortMapping",
            envelope,
        )
        .await?;

        let external_ip = self
            .get_external_ip(client)
            .await
            .unwrap_or(Ipv4Addr::UNSPECIFIED);

        Ok(UpnpLeaseGuard::new(
            UpnpMapping {
                external_ip,
                external_port,
                internal_ip: self.local_ip,
                internal_port,
                protocol,
                lease_seconds,
                description: description.to_string(),
                control_url: self.control_url.clone(),
                service_type: self.service_type.clone(),
            },
            client.clone(),
        ))
    }

    /// Deletes an existing port mapping via `DeletePortMapping`.
    pub async fn delete_port_mapping(
        &self,
        client: &reqwest::Client,
        external_port: u16,
        protocol: Protocol,
    ) -> Result<(), UpnpError> {
        delete_port_mapping_at(
            client,
            &self.control_url,
            &self.service_type,
            external_port,
            protocol,
        )
        .await
    }
}

/// Sends a SOAP `DeletePortMapping` request directly to a known `control_url`.
pub async fn delete_port_mapping_at(
    client: &reqwest::Client,
    control_url: &str,
    service_type: &str,
    external_port: u16,
    protocol: Protocol,
) -> Result<(), UpnpError> {
    let envelope = build_delete_port_mapping_envelope(service_type, external_port, protocol);
    soap_post(
        client,
        control_url,
        service_type,
        "DeletePortMapping",
        envelope,
    )
    .await?;
    Ok(())
}

async fn soap_post(
    client: &reqwest::Client,
    control_url: &str,
    service_type: &str,
    action: &str,
    envelope: String,
) -> Result<String, UpnpError> {
    let soap_action = format!("\"{service_type}#{action}\"");
    let resp = client
        .post(control_url)
        .header("Content-Type", "text/xml; charset=\"utf-8\"")
        .header("SOAPAction", soap_action)
        .body(envelope)
        .send()
        .await?;
    let status = resp.status();
    let text = resp.text().await?;
    if !status.is_success() {
        let message = parse_soap_fault(&text)
            .unwrap_or_else(|| format!("SOAP {action} rejected with status {status}"));
        return Err(UpnpError::SoapFault {
            status: status.as_u16(),
            message,
        });
    }
    Ok(text)
}

/// Determines the local IPv4 address used to reach `target` using an OS routing
/// table lookup (no packets are transmitted by UDP `connect`).
pub fn detect_local_ipv4_for(target: Ipv4Addr) -> Option<Ipv4Addr> {
    let sock = StdUdpSocket::bind(SocketAddrV4::new(Ipv4Addr::UNSPECIFIED, 0)).ok()?;
    sock.connect(SocketAddrV4::new(target, 80)).ok()?;
    match sock.local_addr().ok()?.ip() {
        IpAddr::V4(ip) if !ip.is_unspecified() => Some(ip),
        _ => None,
    }
}

/// Detects the machine's primary non-loopback LAN IPv4 address without transmitting
/// any network packets.
pub fn detect_lan_ipv4() -> Option<Ipv4Addr> {
    // Non-routable RFC 1918 / documentation probes trigger only a local routing-table lookup.
    for target in [
        Ipv4Addr::new(192, 168, 0, 1),
        Ipv4Addr::new(10, 255, 255, 254),
        Ipv4Addr::new(172, 16, 0, 1),
        Ipv4Addr::new(192, 0, 2, 1),
    ] {
        if let Some(ip) = detect_local_ipv4_for(target)
            && !ip.is_loopback()
            && !ip.is_link_local()
            && !ip.is_unspecified()
        {
            return Some(ip);
        }
    }
    None
}

/// Best-effort default gateway IPv4 detection (reads `/proc/net/route` on Linux,
/// otherwise infers `.1` on the local `/24` LAN subnet).
pub fn detect_default_gateway_ipv4() -> Option<Ipv4Addr> {
    if let Ok(route_table) = std::fs::read_to_string("/proc/net/route") {
        for line in route_table.lines().skip(1) {
            let cols: Vec<&str> = line.split_whitespace().collect();
            if cols.len() >= 3
                && cols[1] == "00000000"
                && let Ok(gw_le) = u32::from_str_radix(cols[2], 16)
            {
                let ip = Ipv4Addr::from(gw_le.to_le_bytes());
                if !ip.is_unspecified() {
                    return Some(ip);
                }
            }
        }
    }

    let lan = detect_lan_ipv4()?;
    let [a, b, c, d] = lan.octets();
    if d == 1 {
        None
    } else {
        Some(Ipv4Addr::new(a, b, c, 1))
    }
}

fn xml_escape(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for ch in input.chars() {
        match ch {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&apos;"),
            other => out.push(other),
        }
    }
    out
}

fn resolve_url(base_url: &str, relative: &str) -> Option<String> {
    let rel = relative.trim();
    if rel.starts_with("http://") || rel.starts_with("https://") {
        return Some(rel.to_string());
    }
    let parsed = reqwest::Url::parse(base_url).ok()?;
    parsed.join(rel).ok().map(|u| u.to_string())
}

fn extract_xml_tag_value<'a>(xml: &'a str, tag: &str) -> Option<&'a str> {
    let lower = xml.to_ascii_lowercase();
    let tag_lower = tag.to_ascii_lowercase();
    let mut search_from = 0usize;

    while let Some(rel_open) = lower[search_from..].find('<') {
        let open_pos = search_from + rel_open;
        let Some(rel_gt) = lower[open_pos..].find('>') else {
            break;
        };
        let gt_pos = open_pos + rel_gt;
        let header = lower[open_pos + 1..gt_pos].trim();

        if !header.starts_with('/') && !header.starts_with('?') && !header.starts_with('!') {
            let self_closing = header.ends_with('/');
            let name_token = header
                .trim_end_matches('/')
                .split_whitespace()
                .next()
                .unwrap_or("");
            let local_name = name_token
                .rsplit_once(':')
                .map(|(_, n)| n)
                .unwrap_or(name_token);

            if local_name == tag_lower {
                if self_closing {
                    return Some("");
                }
                let content_start = gt_pos + 1;
                if let Some(close_start) = find_closing_tag(&lower, content_start, &tag_lower) {
                    return Some(&xml[content_start..close_start]);
                }
            }
        }
        search_from = gt_pos + 1;
    }

    None
}

fn iter_xml_blocks<'a>(xml: &'a str, tag: &str) -> Vec<&'a str> {
    let lower = xml.to_ascii_lowercase();
    let tag_lower = tag.to_ascii_lowercase();
    let mut out = Vec::new();
    let mut search_from = 0usize;

    while let Some(rel_open) = lower[search_from..].find('<') {
        let open_pos = search_from + rel_open;
        let Some(rel_gt) = lower[open_pos..].find('>') else {
            break;
        };
        let gt_pos = open_pos + rel_gt;
        let header = lower[open_pos + 1..gt_pos].trim();
        let name_token = header
            .trim_end_matches('/')
            .split_whitespace()
            .next()
            .unwrap_or("");
        let local_name = name_token
            .rsplit_once(':')
            .map(|(_, n)| n)
            .unwrap_or(name_token);

        if !header.starts_with('/') && local_name == tag_lower && !header.ends_with('/') {
            let content_start = gt_pos + 1;
            if let Some(close_start) = find_closing_tag(&lower, content_start, &tag_lower) {
                out.push(&xml[content_start..close_start]);
                search_from = close_start + 2;
                continue;
            }
        }
        search_from = gt_pos + 1;
    }

    out
}

fn find_closing_tag(lower_xml: &str, start: usize, tag_lower: &str) -> Option<usize> {
    let mut pos = start;
    while let Some(rel) = lower_xml[pos..].find("</") {
        let close_pos = pos + rel;
        let after = close_pos + 2;
        let rel_gt = lower_xml[after..].find('>')?;
        let name = lower_xml[after..after + rel_gt].trim();
        let local_name = name.rsplit_once(':').map(|(_, n)| n).unwrap_or(name);
        if local_name == tag_lower {
            return Some(close_pos);
        }
        pos = after + rel_gt + 1;
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::{Arc, Mutex};
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    #[test]
    fn parses_ssdp_response_case_insensitively() {
        let raw = "\
HTTP/1.1 200 OK\r\n\
CACHE-CONTROL: max-age=1800\r\n\
location: http://192.168.1.1:5000/rootDesc.xml\r\n\
ST: urn:schemas-upnp-org:device:InternetGatewayDevice:1\r\n\
USN: uuid:1234-5678::urn:schemas-upnp-org:device:InternetGatewayDevice:1\r\n\
Server: MiniUPnPd/2.3.1\r\n\
\r\n";

        let parsed = parse_ssdp_response(raw).expect("valid SSDP response");
        assert_eq!(parsed.location, "http://192.168.1.1:5000/rootDesc.xml");
        assert_eq!(
            parsed.st.as_deref(),
            Some("urn:schemas-upnp-org:device:InternetGatewayDevice:1")
        );
        assert_eq!(parsed.server.as_deref(), Some("MiniUPnPd/2.3.1"));
        assert!(parsed.usn.as_deref().unwrap().contains("uuid:1234-5678"));

        assert!(parse_ssdp_response("NOTIFY * HTTP/1.1\r\nLOCATION: http://x\r\n\r\n").is_none());
        assert!(parse_ssdp_response("HTTP/1.1 200 OK\r\nST: foo\r\n\r\n").is_none());
    }

    #[test]
    fn extracts_wan_ip_and_ppp_control_urls() {
        let xml_ip = r#"
        <root xmlns="urn:schemas-upnp-org:device-1-0">
          <device>
            <serviceList>
              <service>
                <serviceType>urn:schemas-upnp-org:service:Layer3Forwarding:1</serviceType>
                <controlURL>/ctl/L3F</controlURL>
              </service>
              <service>
                <serviceType>urn:schemas-upnp-org:service:WANPPPConnection:1</serviceType>
                <controlURL>/ctl/PPP</controlURL>
              </service>
              <service>
                <serviceType>urn:schemas-upnp-org:service:WANIPConnection:1</serviceType>
                <controlURL>/ctl/IPConn</controlURL>
              </service>
            </serviceList>
          </device>
        </root>"#;

        let (st, url) =
            extract_control_url(xml_ip, "http://192.168.1.1:5000/rootDesc.xml").unwrap();
        assert_eq!(st, "urn:schemas-upnp-org:service:WANIPConnection:1");
        assert_eq!(url, "http://192.168.1.1:5000/ctl/IPConn");

        let xml_ppp = r#"
        <root>
          <URLBase>http://192.168.1.1:49152/igd/</URLBase>
          <device>
            <serviceList>
              <service>
                <serviceType>urn:schemas-upnp-org:service:WANPPPConnection:1</serviceType>
                <controlURL>upnp/control/WANPPPConn1</controlURL>
              </service>
            </serviceList>
          </device>
        </root>"#;

        let (st2, url2) =
            extract_control_url(xml_ppp, "http://192.168.1.1:5000/desc.xml").unwrap();
        assert_eq!(st2, "urn:schemas-upnp-org:service:WANPPPConnection:1");
        assert_eq!(url2, "http://192.168.1.1:49152/igd/upnp/control/WANPPPConn1");
    }

    #[test]
    fn builds_valid_soap_envelopes_with_xml_escaping() {
        let st = "urn:schemas-upnp-org:service:WANIPConnection:1";
        let add = build_add_port_mapping_envelope(
            st,
            8443,
            Protocol::Tcp,
            8443,
            Ipv4Addr::new(192, 168, 1, 42),
            "Family Card House <Host & Friends>",
            DEFAULT_LEASE_SECONDS,
        );
        assert!(add.contains("<u:AddPortMapping xmlns:u=\"urn:schemas-upnp-org:service:WANIPConnection:1\">"));
        assert!(add.contains("<NewExternalPort>8443</NewExternalPort>"));
        assert!(add.contains("<NewProtocol>TCP</NewProtocol>"));
        assert!(add.contains("<NewInternalClient>192.168.1.42</NewInternalClient>"));
        assert!(add.contains("<NewLeaseDuration>3600</NewLeaseDuration>"));
        assert!(add.contains("Family Card House &lt;Host &amp; Friends&gt;"));

        let del = build_delete_port_mapping_envelope(st, 8443, Protocol::Tcp);
        assert!(del.contains("<u:DeletePortMapping"));
        assert!(del.contains("<NewExternalPort>8443</NewExternalPort>"));

        let ext = build_get_external_ip_envelope(st);
        assert!(ext.contains("<u:GetExternalIPAddress"));
    }

    #[tokio::test]
    async fn mock_soap_server_add_get_ip_and_delete_roundtrip() {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let recorded_actions: Arc<Mutex<Vec<(String, String)>>> = Arc::new(Mutex::new(Vec::new()));
        let actions_server = Arc::clone(&recorded_actions);

        let server = tokio::spawn(async move {
            loop {
                let Ok((mut stream, _)) = listener.accept().await else {
                    break;
                };
                let actions = Arc::clone(&actions_server);
                tokio::spawn(async move {
                    let mut buf = vec![0u8; 16384];
                    let n = stream.read(&mut buf).await.unwrap_or(0);
                    if n == 0 {
                        return;
                    }
                    let req = String::from_utf8_lossy(&buf[..n]).to_string();
                    let first_line = req.lines().next().unwrap_or("");

                    let (status, body) = if first_line.starts_with("GET /rootDesc.xml") {
                        (
                            "200 OK",
                            r#"<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:WANIPConnection:1</serviceType>
        <controlURL>/ctl/IPConn</controlURL>
      </service>
    </serviceList>
  </device>
</root>"#
                                .to_string(),
                        )
                    } else if first_line.starts_with("POST /ctl/IPConn") {
                        let soap_action = req
                            .lines()
                            .find(|l| l.to_ascii_lowercase().starts_with("soapaction:"))
                            .map(|l| l.split_once(':').unwrap().1.trim().to_string())
                            .unwrap_or_default();
                        let body_part = req
                            .split_once("\r\n\r\n")
                            .map(|(_, b)| b.to_string())
                            .unwrap_or_default();
                        actions
                            .lock()
                            .unwrap()
                            .push((soap_action.clone(), body_part));

                        if soap_action.contains("GetExternalIPAddress") {
                            (
                                "200 OK",
                                r#"<?xml version="1.0"?>
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">
  <s:Body>
    <u:GetExternalIPAddressResponse xmlns:u="urn:schemas-upnp-org:service:WANIPConnection:1">
      <NewExternalIPAddress>198.51.100.77</NewExternalIPAddress>
    </u:GetExternalIPAddressResponse>
  </s:Body>
</s:Envelope>"#
                                    .to_string(),
                            )
                        } else if soap_action.contains("AddPortMapping") {
                            (
                                "200 OK",
                                r#"<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><u:AddPortMappingResponse xmlns:u="urn:schemas-upnp-org:service:WANIPConnection:1"/></s:Body></s:Envelope>"#
                                    .to_string(),
                            )
                        } else if soap_action.contains("DeletePortMapping") {
                            (
                                "200 OK",
                                r#"<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><u:DeletePortMappingResponse xmlns:u="urn:schemas-upnp-org:service:WANIPConnection:1"/></s:Body></s:Envelope>"#
                                    .to_string(),
                            )
                        } else {
                            ("500 Internal Server Error", "<errorCode>401</errorCode>".to_string())
                        }
                    } else {
                        ("404 Not Found", "not found".to_string())
                    };

                    let resp = format!(
                        "HTTP/1.1 {status}\r\nContent-Type: text/xml; charset=\"utf-8\"\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                        body.len()
                    );
                    let _ = stream.write_all(resp.as_bytes()).await;
                });
            }
        });

        let client = reqwest::Client::builder()
            .timeout(Duration::from_secs(3))
            .build()
            .unwrap();
        let location = format!("http://{addr}/rootDesc.xml");
        let gw = IgdGateway::from_location(&client, &location, Ipv4Addr::new(192, 168, 1, 25))
            .await
            .expect("discovered mock IGD");

        let ext_ip = gw.get_external_ip(&client).await.unwrap();
        assert_eq!(ext_ip, Ipv4Addr::new(198, 51, 100, 77));

        let mut lease = gw
            .add_port_mapping(
                &client,
                9443,
                9443,
                Protocol::Tcp,
                DEFAULT_LEASE_SECONDS,
                DEFAULT_MAPPING_DESCRIPTION,
            )
            .await
            .expect("add mapping");

        let m = lease.mapping().unwrap();
        assert_eq!(m.external_ip, Ipv4Addr::new(198, 51, 100, 77));
        assert_eq!(m.external_port, 9443);
        assert_eq!(m.internal_port, 9443);
        assert_eq!(m.lease_seconds, DEFAULT_LEASE_SECONDS);
        assert_eq!(m.description, DEFAULT_MAPPING_DESCRIPTION);

        lease.release().await.expect("delete mapping");
        assert!(lease.mapping().is_none());

        {
            let log = recorded_actions.lock().unwrap();
            assert!(log.iter().any(|(a, b)| {
                a.contains("AddPortMapping")
                    && b.contains("<NewPortMappingDescription>Family Card House</NewPortMappingDescription>")
                    && b.contains("<NewLeaseDuration>3600</NewLeaseDuration>")
            }));
            assert!(log
                .iter()
                .any(|(a, b)| a.contains("DeletePortMapping") && b.contains("<NewExternalPort>9443</NewExternalPort>")));
        }

        // Verify Drop auto-cleanup dispatches DeletePortMapping when dropped without release().
        {
            let _auto_drop_lease = gw
                .add_port_mapping(
                    &client,
                    9444,
                    9444,
                    Protocol::Tcp,
                    DEFAULT_LEASE_SECONDS,
                    DEFAULT_MAPPING_DESCRIPTION,
                )
                .await
                .expect("second mapping");
        }
        for _ in 0..20 {
            if recorded_actions
                .lock()
                .unwrap()
                .iter()
                .any(|(a, b)| a.contains("DeletePortMapping") && b.contains("<NewExternalPort>9444</NewExternalPort>"))
            {
                break;
            }
            tokio::time::sleep(Duration::from_millis(25)).await;
        }
        assert!(recorded_actions.lock().unwrap().iter().any(|(a, b)| {
            a.contains("DeletePortMapping") && b.contains("<NewExternalPort>9444</NewExternalPort>")
        }));

        server.abort();
    }
}
