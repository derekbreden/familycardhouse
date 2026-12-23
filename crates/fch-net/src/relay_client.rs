//! Blind WebSocket relay client with 5-byte binary multiplexing.
//!
//! Connects outbound to `<relay_ws_url>/v1/host/<house_id>?auth=<relay_auth>` and
//! multiplexes remote guests using `[cid: u32 BE][kind: u8][payload]` frames across
//! local TCP or WebSocket endpoints on `127.0.0.1:<local_port>`.

use std::collections::HashMap;
use std::fmt;
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use base64::Engine as _;
use futures_util::{SinkExt, StreamExt};
use serde::{Deserialize, Serialize};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpStream;
use tokio::sync::{mpsc, watch, Mutex};
use tokio_tungstenite::tungstenite::client::IntoClientRequest;
use tokio_tungstenite::tungstenite::http::header::{HeaderName, HeaderValue, USER_AGENT};
use tokio_tungstenite::tungstenite::Message;

/// Fixed 5-byte binary frame header length (`[cid: u32 BE][kind: u8]`).
pub const FRAME_HEADER_LEN: usize = 5;

pub const KIND_OPEN: u8 = 1;
pub const KIND_DATA: u8 = 2;
pub const KIND_CLOSE: u8 = 3;
pub const KIND_PING: u8 = 4;
pub const KIND_PONG: u8 = 5;
pub const KIND_HTTP_REQ: u8 = 6;
pub const KIND_HTTP_RES: u8 = 7;

const MAX_OPEN_PATH_LEN: usize = 2048;
const MAX_TUNNEL_HTTP_REQ_BODY: usize = 256 * 1024;
const MAX_TUNNEL_HTTP_RES_BODY: usize = 512 * 1024;
const MAX_RELAY_PAYLOAD_BYTES: usize = 1024 * 1024 - FRAME_HEADER_LEN;
const CLOSE_REVOKED: u16 = 4001;

pub const DEFAULT_PING_INTERVAL: Duration = Duration::from_secs(20);
pub const DEFAULT_INITIAL_BACKOFF: Duration = Duration::from_millis(500);
pub const DEFAULT_MAX_BACKOFF: Duration = Duration::from_secs(30);

#[derive(Debug)]
pub enum RelayError {
    InvalidUrl(String),
    FrameTooShort(usize),
    UnknownFrameKind(u8),
    Disconnected,
    Io(std::io::Error),
}

impl fmt::Display for RelayError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            RelayError::InvalidUrl(msg) => write!(f, "invalid relay URL: {msg}"),
            RelayError::FrameTooShort(n) => {
                write!(f, "relay frame shorter than {FRAME_HEADER_LEN} bytes ({n})")
            }
            RelayError::UnknownFrameKind(k) => write!(f, "unknown relay frame kind: {k}"),
            RelayError::Disconnected => write!(f, "relay client is not running"),
            RelayError::Io(e) => write!(f, "relay I/O error: {e}"),
        }
    }
}

impl std::error::Error for RelayError {}

impl From<std::io::Error> for RelayError {
    fn from(value: std::io::Error) -> Self {
        RelayError::Io(value)
    }
}

/// Binary multiplexed relay frame: `[cid: u32 BE][kind: u8][payload]`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RelayFrame {
    pub cid: u32,
    pub kind: u8,
    pub payload: Vec<u8>,
}

impl RelayFrame {
    pub fn open(cid: u32, payload: Vec<u8>) -> Self {
        Self {
            cid,
            kind: KIND_OPEN,
            payload,
        }
    }

    pub fn data(cid: u32, payload: Vec<u8>) -> Self {
        Self {
            cid,
            kind: KIND_DATA,
            payload,
        }
    }

    pub fn close(cid: u32, code: Option<u16>) -> Self {
        let payload = code.map(|c| c.to_be_bytes().to_vec()).unwrap_or_default();
        Self {
            cid,
            kind: KIND_CLOSE,
            payload,
        }
    }

    pub fn ping(payload: Vec<u8>) -> Self {
        Self {
            cid: 0,
            kind: KIND_PING,
            payload,
        }
    }

    pub fn pong(payload: Vec<u8>) -> Self {
        Self {
            cid: 0,
            kind: KIND_PONG,
            payload,
        }
    }

    pub fn http_req(req_id: u32, payload: Vec<u8>) -> Self {
        Self {
            cid: req_id,
            kind: KIND_HTTP_REQ,
            payload,
        }
    }

    pub fn http_res(req_id: u32, payload: Vec<u8>) -> Self {
        Self {
            cid: req_id,
            kind: KIND_HTTP_RES,
            payload,
        }
    }

    /// Parses the optional 2-byte big-endian close status code from a `KIND_CLOSE` payload.
    pub fn close_code(&self) -> Option<u16> {
        if self.kind == KIND_CLOSE && self.payload.len() >= 2 {
            Some(u16::from_be_bytes([self.payload[0], self.payload[1]]))
        } else {
            None
        }
    }

    /// Encodes the frame into `[cid: u32 BE][kind: u8][payload]`.
    pub fn encode(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(FRAME_HEADER_LEN + self.payload.len());
        out.extend_from_slice(&self.cid.to_be_bytes());
        out.push(self.kind);
        out.extend_from_slice(&self.payload);
        out
    }

    /// Decodes a binary frame buffer into a [`RelayFrame`].
    pub fn decode(bytes: &[u8]) -> Result<Self, RelayError> {
        if bytes.len() < FRAME_HEADER_LEN {
            return Err(RelayError::FrameTooShort(bytes.len()));
        }
        let cid = u32::from_be_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]);
        let kind = bytes[4];
        match kind {
            KIND_OPEN
            | KIND_DATA
            | KIND_CLOSE
            | KIND_PING
            | KIND_PONG
            | KIND_HTTP_REQ
            | KIND_HTTP_RES => Ok(Self {
                cid,
                kind,
                payload: bytes[FRAME_HEADER_LEN..].to_vec(),
            }),
            other => Err(RelayError::UnknownFrameKind(other)),
        }
    }
}

/// Converts an HTTP(S) or WS(S) relay base URL into `<ws_url>/v1/host/<house_id>?auth=<relay_auth>`.
pub fn build_host_relay_url(
    relay_base_url: &str,
    house_id: &str,
    relay_auth: &str,
) -> Result<String, RelayError> {
    let trimmed = relay_base_url.trim().trim_end_matches('/');
    let ws_base = if let Some(rest) = trimmed.strip_prefix("https://") {
        format!("wss://{rest}")
    } else if let Some(rest) = trimmed.strip_prefix("http://") {
        format!("ws://{rest}")
    } else if trimmed.starts_with("wss://") || trimmed.starts_with("ws://") {
        trimmed.to_string()
    } else {
        return Err(RelayError::InvalidUrl(format!(
            "expected http(s):// or ws(s):// scheme: {relay_base_url}"
        )));
    };

    let mut url = reqwest::Url::parse(&ws_base)
        .map_err(|e| RelayError::InvalidUrl(format!("{ws_base}: {e}")))?;
    {
        let mut segs = url
            .path_segments_mut()
            .map_err(|_| RelayError::InvalidUrl("URL cannot be a base".into()))?;
        segs.pop_if_empty();
        segs.push("v1");
        segs.push("host");
        segs.push(house_id);
    }
    url.query_pairs_mut().append_pair("auth", relay_auth);
    Ok(url.to_string())
}

/// Local bridging strategy for each multiplexed remote client `cid`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum RelayTarget {
    /// Opens a raw local TCP connection to `127.0.0.1:<local_port>` per remote `cid`.
    LocalTcp { local_port: u16 },
    /// Opens a local WebSocket connection to `ws://127.0.0.1:<local_port><path>` per remote `cid`.
    LocalWebSocket {
        local_port: u16,
        default_path: String,
    },
    /// Delivers incoming frames via [`RelayEvent`] without opening local sockets.
    InProcess,
}

/// JSON payload carried inside `KIND_HTTP_REQ` frames from the relay to the desktop host.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct TunneledHttpRequest {
    pub method: String,
    pub path: String,
    #[serde(default)]
    pub headers: HashMap<String, String>,
    #[serde(default)]
    pub body: Option<String>,
    #[serde(default)]
    pub body_base64: Option<String>,
}

/// JSON payload carried inside `KIND_HTTP_RES` frames from the desktop host back to the relay.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct TunneledHttpResponse {
    pub status: u16,
    #[serde(default)]
    pub headers: HashMap<String, String>,
    #[serde(default)]
    pub body: Option<String>,
    #[serde(default)]
    pub body_base64: Option<String>,
}

/// Events emitted when [`RelayClient::spawn_with_events`] is used.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum RelayEvent {
    Connected,
    Disconnected,
    Open { cid: u32, payload: Vec<u8> },
    Data { cid: u32, payload: Vec<u8> },
    Close { cid: u32, code: Option<u16> },
    HttpRequest { req_id: u32, payload: Vec<u8> },
}

/// Configuration for [`RelayClient`].
#[derive(Clone, Debug)]
pub struct RelayClientConfig {
    pub relay_base_url: String,
    pub house_id: String,
    pub relay_auth: String,
    pub target: RelayTarget,
    pub ping_interval: Duration,
    pub initial_backoff: Duration,
    pub max_backoff: Duration,
}

impl RelayClientConfig {
    pub fn local_tcp(
        relay_base_url: impl Into<String>,
        house_id: impl Into<String>,
        relay_auth: impl Into<String>,
        local_port: u16,
    ) -> Self {
        Self {
            relay_base_url: relay_base_url.into(),
            house_id: house_id.into(),
            relay_auth: relay_auth.into(),
            target: RelayTarget::LocalTcp { local_port },
            ping_interval: DEFAULT_PING_INTERVAL,
            initial_backoff: DEFAULT_INITIAL_BACKOFF,
            max_backoff: DEFAULT_MAX_BACKOFF,
        }
    }

    pub fn local_ws(
        relay_base_url: impl Into<String>,
        house_id: impl Into<String>,
        relay_auth: impl Into<String>,
        local_port: u16,
        default_path: impl Into<String>,
    ) -> Self {
        Self {
            relay_base_url: relay_base_url.into(),
            house_id: house_id.into(),
            relay_auth: relay_auth.into(),
            target: RelayTarget::LocalWebSocket {
                local_port,
                default_path: default_path.into(),
            },
            ping_interval: DEFAULT_PING_INTERVAL,
            initial_backoff: DEFAULT_INITIAL_BACKOFF,
            max_backoff: DEFAULT_MAX_BACKOFF,
        }
    }
}

enum ClientCommand {
    SendData { cid: u32, payload: Vec<u8> },
    CloseClient { cid: u32, code: u16 },
    SendHttpResponse { req_id: u32, payload: Vec<u8> },
}

/// Running handle to a background [`RelayClient`] session.
#[derive(Debug)]
pub struct RelayClientHandle {
    ws_url: String,
    cmd_tx: mpsc::UnboundedSender<ClientCommand>,
    shutdown_tx: watch::Sender<bool>,
    connected_rx: watch::Receiver<bool>,
    connected_flag: Arc<AtomicBool>,
    active_clients: Arc<AtomicUsize>,
    relayed_bytes: Arc<AtomicU64>,
    task: Mutex<Option<tokio::task::JoinHandle<()>>>,
}

impl RelayClientHandle {
    pub fn ws_url(&self) -> &str {
        &self.ws_url
    }

    pub fn is_connected(&self) -> bool {
        self.connected_flag.load(Ordering::SeqCst)
    }

    pub fn active_clients(&self) -> usize {
        self.active_clients.load(Ordering::SeqCst)
    }

    pub fn relayed_bytes(&self) -> u64 {
        self.relayed_bytes.load(Ordering::SeqCst)
    }

    /// Waits up to `timeout` for the outbound relay WebSocket to become connected.
    pub async fn wait_connected(&self, timeout: Duration) -> bool {
        let mut rx = self.connected_rx.clone();
        if *rx.borrow() {
            return true;
        }
        tokio::time::timeout(timeout, async move {
            while rx.changed().await.is_ok() {
                if *rx.borrow() {
                    return true;
                }
            }
            false
        })
        .await
        .unwrap_or(false)
    }

    /// Sends a `KIND_DATA` frame for multiplexed client `cid`.
    pub async fn send_data(&self, cid: u32, payload: Vec<u8>) -> Result<(), RelayError> {
        self.cmd_tx
            .send(ClientCommand::SendData { cid, payload })
            .map_err(|_| RelayError::Disconnected)
    }

    /// Closes multiplexed client `cid` locally and emits `KIND_CLOSE` with `code`.
    pub async fn close_client(&self, cid: u32, code: u16) -> Result<(), RelayError> {
        self.cmd_tx
            .send(ClientCommand::CloseClient { cid, code })
            .map_err(|_| RelayError::Disconnected)
    }

    /// Sends a `KIND_HTTP_RES` frame for tunneled HTTP request `req_id`.
    pub async fn send_http_response(
        &self,
        req_id: u32,
        payload: Vec<u8>,
    ) -> Result<(), RelayError> {
        self.cmd_tx
            .send(ClientCommand::SendHttpResponse { req_id, payload })
            .map_err(|_| RelayError::Disconnected)
    }

    /// Stops reconnects, closes all active bridged streams, and closes the relay WebSocket cleanly.
    pub async fn shutdown(&self) {
        let _ = self.shutdown_tx.send(true);
        if let Some(handle) = self.task.lock().await.take() {
            let _ = tokio::time::timeout(Duration::from_secs(3), handle).await;
        }
    }
}

/// Entrypoint for spawning a blind WebSocket relay client.
pub struct RelayClient;

impl RelayClient {
    /// Spawns the relay client with automatic reconnect and heartbeat pings.
    pub fn spawn(config: RelayClientConfig) -> Result<RelayClientHandle, RelayError> {
        let (handle, _rx) = Self::spawn_inner(config, None)?;
        Ok(handle)
    }

    /// Spawns the relay client and returns an event stream for observability or `InProcess` handling.
    pub fn spawn_with_events(
        config: RelayClientConfig,
    ) -> Result<(RelayClientHandle, mpsc::UnboundedReceiver<RelayEvent>), RelayError> {
        let (ev_tx, ev_rx) = mpsc::unbounded_channel();
        let (handle, _) = Self::spawn_inner(config, Some(ev_tx))?;
        Ok((handle, ev_rx))
    }

    fn spawn_inner(
        config: RelayClientConfig,
        events_tx: Option<mpsc::UnboundedSender<RelayEvent>>,
    ) -> Result<(RelayClientHandle, ()), RelayError> {
        let ws_url = build_host_relay_url(
            &config.relay_base_url,
            &config.house_id,
            &config.relay_auth,
        )?;
        let (cmd_tx, cmd_rx) = mpsc::unbounded_channel();
        let (shutdown_tx, shutdown_rx) = watch::channel(false);
        let (connected_tx, connected_rx) = watch::channel(false);
        let connected_flag = Arc::new(AtomicBool::new(false));
        let active_clients = Arc::new(AtomicUsize::new(0));
        let relayed_bytes = Arc::new(AtomicU64::new(0));

        let worker_url = ws_url.clone();
        let worker_connected = Arc::clone(&connected_flag);
        let worker_active = Arc::clone(&active_clients);
        let worker_bytes = Arc::clone(&relayed_bytes);

        let task = tokio::spawn(async move {
            run_relay_loop(
                worker_url,
                config,
                cmd_rx,
                shutdown_rx,
                connected_tx,
                worker_connected,
                worker_active,
                worker_bytes,
                events_tx,
            )
            .await;
        });

        Ok((
            RelayClientHandle {
                ws_url,
                cmd_tx,
                shutdown_tx,
                connected_rx,
                connected_flag,
                active_clients,
                relayed_bytes,
                task: Mutex::new(Some(task)),
            },
            (),
        ))
    }
}

#[allow(clippy::too_many_arguments)]
async fn run_relay_loop(
    ws_url: String,
    config: RelayClientConfig,
    mut cmd_rx: mpsc::UnboundedReceiver<ClientCommand>,
    mut shutdown_rx: watch::Receiver<bool>,
    connected_tx: watch::Sender<bool>,
    connected_flag: Arc<AtomicBool>,
    active_clients: Arc<AtomicUsize>,
    relayed_bytes: Arc<AtomicU64>,
    events_tx: Option<mpsc::UnboundedSender<RelayEvent>>,
) {
    let mut backoff = config.initial_backoff.max(Duration::from_millis(50));
    let max_backoff = config.max_backoff.max(backoff);

    #[allow(deprecated)]
    let _ = rustls::crypto::ring::default_provider().install_default();

    let local_http_client = reqwest::Client::builder()
        .timeout(Duration::from_secs(8))
        .redirect(reqwest::redirect::Policy::none())
        .no_proxy()
        .build()
        .ok();

    while !*shutdown_rx.borrow() {
        let ws_request = match ws_url.as_str().into_client_request() {
            Ok(mut req) => {
                req.headers_mut().insert(
                    USER_AGENT,
                    HeaderValue::from_static(concat!(
                        "FamilyCardHouse/",
                        env!("CARGO_PKG_VERSION")
                    )),
                );
                if matches!(
                    config.target,
                    RelayTarget::LocalTcp { .. } | RelayTarget::LocalWebSocket { .. }
                ) {
                    req.headers_mut().insert(
                        HeaderName::from_static("x-fch-http-tunnel"),
                        HeaderValue::from_static("1"),
                    );
                }
                req
            }
            Err(_) => break,
        };
        let connect_result = tokio::select! {
            res = tokio_tungstenite::connect_async(ws_request) => res,
            _ = shutdown_rx.changed() => break,
        };

        let (ws_stream, _resp) = match connect_result {
            Ok(pair) => {
                backoff = config.initial_backoff.max(Duration::from_millis(50));
                pair
            }
            Err(_) => {
                tokio::select! {
                    _ = tokio::time::sleep(backoff) => {}
                    _ = shutdown_rx.changed() => break,
                }
                backoff = (backoff * 2).min(max_backoff);
                continue;
            }
        };

        connected_flag.store(true, Ordering::SeqCst);
        let _ = connected_tx.send(true);
        if let Some(tx) = &events_tx {
            let _ = tx.send(RelayEvent::Connected);
        }

        let (mut ws_tx, mut ws_rx) = ws_stream.split();
        let (out_tx, mut out_rx) = mpsc::unbounded_channel::<RelayFrame>();
        let mut clients: HashMap<u32, mpsc::UnboundedSender<Vec<u8>>> = HashMap::new();
        let mut ping_interval = tokio::time::interval(config.ping_interval);
        ping_interval.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
        // Consume the immediate initial tick so first ping fires after `ping_interval`.
        ping_interval.tick().await;

        let mut shutdown_requested = false;

        loop {
            tokio::select! {
                _ = shutdown_rx.changed() => {
                    if *shutdown_rx.borrow() {
                        shutdown_requested = true;
                        break;
                    }
                }
                Some(frame) = out_rx.recv() => {
                    let encoded = frame.encode();
                    relayed_bytes.fetch_add(encoded.len() as u64, Ordering::Relaxed);
                    if ws_tx.send(Message::Binary(encoded.into())).await.is_err() {
                        break;
                    }
                }
                Some(cmd) = cmd_rx.recv() => {
                    match cmd {
                        ClientCommand::SendData { cid, payload } => {
                            let encoded = RelayFrame::data(cid, payload).encode();
                            relayed_bytes.fetch_add(encoded.len() as u64, Ordering::Relaxed);
                            if ws_tx.send(Message::Binary(encoded.into())).await.is_err() {
                                break;
                            }
                        }
                        ClientCommand::CloseClient { cid, code } => {
                            if clients.remove(&cid).is_some() {
                                active_clients.store(clients.len(), Ordering::SeqCst);
                            }
                            let encoded = RelayFrame::close(cid, Some(code)).encode();
                            relayed_bytes.fetch_add(encoded.len() as u64, Ordering::Relaxed);
                            if ws_tx.send(Message::Binary(encoded.into())).await.is_err() {
                                break;
                            }
                        }
                        ClientCommand::SendHttpResponse { req_id, payload } => {
                            let encoded = RelayFrame::http_res(req_id, payload).encode();
                            relayed_bytes.fetch_add(encoded.len() as u64, Ordering::Relaxed);
                            if ws_tx.send(Message::Binary(encoded.into())).await.is_err() {
                                break;
                            }
                        }
                    }
                }
                _ = ping_interval.tick() => {
                    let now_ms = SystemTime::now()
                        .duration_since(UNIX_EPOCH)
                        .map(|d| d.as_millis() as u64)
                        .unwrap_or(0);
                    let encoded = RelayFrame::ping(now_ms.to_be_bytes().to_vec()).encode();
                    if ws_tx.send(Message::Binary(encoded.into())).await.is_err() {
                        break;
                    }
                }
                incoming = ws_rx.next() => {
                    match incoming {
                        Some(Ok(Message::Binary(bytes))) => {
                            relayed_bytes.fetch_add(bytes.len() as u64, Ordering::Relaxed);
                            let Ok(frame) = RelayFrame::decode(bytes.as_ref()) else {
                                continue;
                            };
                            match frame.kind {
                                KIND_PING => {
                                    let pong = RelayFrame::pong(frame.payload).encode();
                                    if ws_tx.send(Message::Binary(pong.into())).await.is_err() {
                                        break;
                                    }
                                }
                                KIND_PONG => {}
                                KIND_OPEN => {
                                    if let Some(tx) = &events_tx {
                                        let _ = tx.send(RelayEvent::Open {
                                            cid: frame.cid,
                                            payload: frame.payload.clone(),
                                        });
                                    }
                                    match &config.target {
                                        RelayTarget::LocalTcp { local_port } => {
                                            let bridge_tx = spawn_local_tcp_bridge(
                                                frame.cid,
                                                *local_port,
                                                out_tx.clone(),
                                            );
                                            clients.insert(frame.cid, bridge_tx);
                                            active_clients.store(clients.len(), Ordering::SeqCst);
                                        }
                                        RelayTarget::LocalWebSocket {
                                            local_port,
                                            default_path,
                                        } => {
                                            let path = extract_open_path(&frame.payload, default_path);
                                            let bridge_tx = spawn_local_ws_bridge(
                                                frame.cid,
                                                *local_port,
                                                path,
                                                out_tx.clone(),
                                            );
                                            clients.insert(frame.cid, bridge_tx);
                                            active_clients.store(clients.len(), Ordering::SeqCst);
                                        }
                                        RelayTarget::InProcess => {
                                            let (tx, _rx) = mpsc::unbounded_channel();
                                            clients.insert(frame.cid, tx);
                                            active_clients.store(clients.len(), Ordering::SeqCst);
                                        }
                                    }
                                }
                                KIND_DATA => {
                                    if let Some(tx) = &events_tx {
                                        let _ = tx.send(RelayEvent::Data {
                                            cid: frame.cid,
                                            payload: frame.payload.clone(),
                                        });
                                    }
                                    if let Some(client_tx) = clients.get(&frame.cid)
                                        && client_tx.send(frame.payload).is_err()
                                    {
                                        clients.remove(&frame.cid);
                                        active_clients.store(clients.len(), Ordering::SeqCst);
                                    }
                                }
                                KIND_CLOSE => {
                                    let code = frame.close_code();
                                    clients.remove(&frame.cid);
                                    active_clients.store(clients.len(), Ordering::SeqCst);
                                    if let Some(tx) = &events_tx {
                                        let _ = tx.send(RelayEvent::Close {
                                            cid: frame.cid,
                                            code,
                                        });
                                    }
                                }
                                KIND_HTTP_REQ => {
                                    if let Some(tx) = &events_tx {
                                        let _ = tx.send(RelayEvent::HttpRequest {
                                            req_id: frame.cid,
                                            payload: frame.payload.clone(),
                                        });
                                    }
                                    match &config.target {
                                        RelayTarget::LocalTcp { local_port }
                                        | RelayTarget::LocalWebSocket { local_port, .. } => {
                                            spawn_local_http_tunnel(
                                                frame.cid,
                                                *local_port,
                                                frame.payload,
                                                local_http_client.clone(),
                                                out_tx.clone(),
                                            );
                                        }
                                        RelayTarget::InProcess => {}
                                    }
                                }
                                _ => {}
                            }
                        }
                        Some(Ok(Message::Ping(p))) => {
                            if ws_tx.send(Message::Pong(p)).await.is_err() {
                                break;
                            }
                        }
                        Some(Ok(Message::Close(_))) | Some(Err(_)) | None => break,
                        Some(Ok(_)) => {}
                    }
                }
            }
        }

        // Notify relay of closing clients on graceful shutdown.
        if shutdown_requested {
            for cid in clients.keys().copied() {
                let close_bytes = RelayFrame::close(cid, Some(1001)).encode();
                let _ = ws_tx.send(Message::Binary(close_bytes.into())).await;
            }
            let _ = ws_tx.send(Message::Close(None)).await;
        }

        clients.clear();
        active_clients.store(0, Ordering::SeqCst);
        connected_flag.store(false, Ordering::SeqCst);
        let _ = connected_tx.send(false);
        if let Some(tx) = &events_tx {
            let _ = tx.send(RelayEvent::Disconnected);
        }

        if shutdown_requested {
            break;
        }

        tokio::select! {
            _ = tokio::time::sleep(backoff) => {}
            _ = shutdown_rx.changed() => break,
        }
        backoff = (backoff * 2).min(max_backoff);
    }
}

fn sanitize_default_ws_path(default_path: &str) -> String {
    sanitize_ws_path_and_query(default_path.trim()).unwrap_or_else(|| "/ws".to_string())
}

fn sanitize_ws_path_and_query(raw: &str) -> Option<String> {
    if raw.is_empty() || raw.len() > MAX_OPEN_PATH_LEN {
        return None;
    }
    if raw
        .chars()
        .any(|c| c.is_control() || c.is_whitespace() || c == '#' || c == '\\')
    {
        return None;
    }
    let (path_part, query_part) = match raw.split_once('?') {
        Some((p, q)) => (p, Some(q)),
        None => (raw, None),
    };
    if path_part != "/ws" {
        let rest = path_part.strip_prefix("/ws/")?;
        if rest.is_empty() || rest.contains("//") {
            return None;
        }
        for seg in rest.split('/') {
            if seg.is_empty()
                || seg == "."
                || seg == ".."
                || !seg
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.'))
            {
                return None;
            }
        }
    }
    Some(match query_part {
        Some(q) if !q.is_empty() => format!("{path_part}?{q}"),
        _ => path_part.to_string(),
    })
}

fn extract_open_path(payload: &[u8], default_path: &str) -> String {
    let fallback = sanitize_default_ws_path(default_path);
    let Ok(text) = std::str::from_utf8(payload) else {
        return fallback;
    };
    let trimmed = text.trim();
    if trimmed.is_empty() || trimmed.len() > MAX_OPEN_PATH_LEN {
        return fallback;
    }
    let candidate = if trimmed.starts_with('{') {
        match serde_json::from_str::<serde_json::Value>(trimmed) {
            Ok(val) => match val.get("path").and_then(|v| v.as_str()) {
                Some(path) => path.trim().to_string(),
                None => return fallback,
            },
            Err(_) => return fallback,
        }
    } else {
        trimmed.to_string()
    };
    sanitize_ws_path_and_query(&candidate).unwrap_or(fallback)
}

fn build_local_ws_url(local_port: u16, path_and_query: &str) -> String {
    let clean = sanitize_ws_path_and_query(path_and_query).unwrap_or_else(|| "/ws".to_string());
    let candidate = format!("ws://127.0.0.1:{local_port}{clean}");
    if let Ok(parsed) = reqwest::Url::parse(&candidate)
        && parsed.scheme() == "ws"
        && parsed.host_str() == Some("127.0.0.1")
        && parsed.port() == Some(local_port)
        && (parsed.path() == "/ws" || parsed.path().starts_with("/ws/"))
    {
        return parsed.to_string();
    }
    format!("ws://127.0.0.1:{local_port}/ws")
}

fn is_valid_join_path(path: &str) -> bool {
    let Some(code) = path.strip_prefix("/join/") else {
        return false;
    };
    !code.is_empty()
        && code.len() <= 128
        && code
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

fn is_allowed_tunnel_http_route(method: &str, path_only: &str) -> bool {
    match (method, path_only) {
        ("GET" | "HEAD", "/status" | "/api/status") => true,
        ("GET", "/api/invite-info" | "/api/admission" | "/api/house") => true,
        (
            "POST",
            "/api/join" | "/api/seat/name" | "/api/game/join" | "/api/game/end"
            | "/api/game/start" | "/api/game/action",
        ) => true,
        (
            "GET" | "HEAD",
            "/"
            | "/app.css"
            | "/styles/tokens.css"
            | "/styles/chrome.css"
            | "/styles/sheets.css"
            | "/styles/cards.css"
            | "/styles/pitch.css"
            | "/styles/medallion.css"
            | "/styles/games.css"
            | "/styles/between.css"
            | "/styles/responsive.css"
            | "/sunday.css"
            | "/valley.svg"
            | "/porch-night.svg"
            | "/house-closed.svg"
            | "/front-door.svg"
            | "/parlor-lamp.svg"
            | "/apple-touch-icon.png"
            | "/games/prints.js"
            | "/app.js"
            | "/auth.js"
            | "/player-name.js"
            | "/rules-ui.js"
            | "/settings.js"
            | "/qr.js"
            | "/video.js"
            | "/icon.svg"
            | "/games/common.js"
            | "/games/cards.js"
            | "/games/hand.js"
            | "/games/scorepad.js"
            | "/games/table.js"
            | "/games/between.js"
            | "/games/medallion.js"
            | "/games/pitch.js"
            | "/games/pitch-deck.js"
            | "/games/pitch-table.js"
            | "/games/tiles.js"
            | "/games/nerts.js"
            | "/games/rolling_green.js"
            | "/games/cribbage.js"
            | "/games/bridge.js",
        ) => true,
        ("GET" | "HEAD", p) if is_valid_join_path(p) => true,
        _ => false,
    }
}

fn sanitize_tunnel_http_path_and_query(method: &str, raw: &str) -> Option<(String, String)> {
    let trimmed = raw.trim();
    if trimmed.is_empty() || trimmed.len() > MAX_OPEN_PATH_LEN || !trimmed.starts_with('/') {
        return None;
    }
    if trimmed
        .chars()
        .any(|c| c.is_control() || c.is_whitespace() || c == '#' || c == '\\')
    {
        return None;
    }
    let (path_only, query_opt) = match trimmed.split_once('?') {
        Some((p, q)) => (p, Some(q)),
        None => (trimmed, None),
    };
    if path_only.contains("..") || path_only.contains("//") {
        return None;
    }
    if !is_allowed_tunnel_http_route(method, path_only) {
        return None;
    }
    let full = match query_opt {
        Some(q) if !q.is_empty() => format!("{path_only}?{q}"),
        _ => path_only.to_string(),
    };
    Some((path_only.to_string(), full))
}

fn json_error_http_res(status: u16, error: &str) -> TunneledHttpResponse {
    let mut headers = HashMap::new();
    headers.insert(
        "content-type".to_string(),
        "application/json; charset=utf-8".to_string(),
    );
    TunneledHttpResponse {
        status,
        headers,
        body: Some(serde_json::json!({ "ok": false, "error": error }).to_string()),
        body_base64: None,
    }
}

fn spawn_local_http_tunnel(
    req_id: u32,
    local_port: u16,
    payload: Vec<u8>,
    http_client: Option<reqwest::Client>,
    out_tx: mpsc::UnboundedSender<RelayFrame>,
) {
    tokio::spawn(async move {
        let response = execute_local_http_tunnel(local_port, &payload, http_client).await;
        if let Ok(bytes) = serde_json::to_vec(&response) {
            if bytes.len() <= MAX_RELAY_PAYLOAD_BYTES {
                let _ = out_tx.send(RelayFrame::http_res(req_id, bytes));
            } else if let Ok(err_bytes) =
                serde_json::to_vec(&json_error_http_res(502, "response_too_large"))
            {
                let _ = out_tx.send(RelayFrame::http_res(req_id, err_bytes));
            }
        }
    });
}

async fn execute_local_http_tunnel(
    local_port: u16,
    payload: &[u8],
    http_client: Option<reqwest::Client>,
) -> TunneledHttpResponse {
    let Ok(req) = serde_json::from_slice::<TunneledHttpRequest>(payload) else {
        return json_error_http_res(400, "invalid_tunnel_request");
    };
    let method_upper = req.method.trim().to_ascii_uppercase();
    let Some((path_only, clean_path_and_query)) =
        sanitize_tunnel_http_path_and_query(&method_upper, &req.path)
    else {
        return json_error_http_res(403, "route_forbidden");
    };

    let candidate_url = format!("http://127.0.0.1:{local_port}{clean_path_and_query}");
    let Ok(parsed_url) = reqwest::Url::parse(&candidate_url) else {
        return json_error_http_res(400, "invalid_url");
    };
    if parsed_url.scheme() != "http"
        || parsed_url.host_str() != Some("127.0.0.1")
        || parsed_url.port() != Some(local_port)
        || parsed_url.path() != path_only
    {
        return json_error_http_res(403, "route_forbidden");
    }

    let req_body: Option<Vec<u8>> = if let Some(b64) = req.body_base64 {
        match base64::engine::general_purpose::STANDARD.decode(b64.as_bytes()) {
            Ok(bytes) if bytes.len() <= MAX_TUNNEL_HTTP_REQ_BODY => Some(bytes),
            Ok(_) => return json_error_http_res(413, "payload_too_large"),
            Err(_) => return json_error_http_res(400, "invalid_body_base64"),
        }
    } else if let Some(text) = req.body {
        let bytes = text.into_bytes();
        if bytes.len() > MAX_TUNNEL_HTTP_REQ_BODY {
            return json_error_http_res(413, "payload_too_large");
        }
        Some(bytes)
    } else {
        None
    };

    let client = match http_client {
        Some(c) => c,
        None => match reqwest::Client::builder()
            .timeout(Duration::from_secs(8))
            .redirect(reqwest::redirect::Policy::none())
            .no_proxy()
            .build()
        {
            Ok(c) => c,
            Err(_) => return json_error_http_res(502, "local_http_client_failed"),
        },
    };

    let method = match method_upper.as_str() {
        "GET" => reqwest::Method::GET,
        "HEAD" => reqwest::Method::HEAD,
        "POST" => reqwest::Method::POST,
        _ => return json_error_http_res(405, "method_not_allowed"),
    };

    let mut builder = client
        .request(method, parsed_url)
        // Defense in depth: always mark tunneled requests as forwarded so local-only
        // routes like `/api/bootstrap` reject them even if ever reached.
        .header("x-forwarded-for", "relay");

    for (raw_name, raw_val) in req.headers {
        let lower = raw_name.trim().to_ascii_lowercase();
        if matches!(
            lower.as_str(),
            "authorization" | "content-type" | "accept" | "if-none-match"
        ) && !raw_val.chars().any(|c| c == '\r' || c == '\n' || c == '\0')
        {
            builder = builder.header(lower, raw_val);
        }
    }

    if let Some(body_bytes) = req_body
        && method_upper == "POST"
    {
        builder = builder.body(body_bytes);
    }

    let resp = match builder.send().await {
        Ok(r) => r,
        Err(_) => return json_error_http_res(502, "local_host_unreachable"),
    };

    let status = resp.status().as_u16();
    let mut out_headers = HashMap::new();
    for key in [
        "content-type",
        "cache-control",
        "referrer-policy",
        "x-content-type-options",
        "content-security-policy",
        "etag",
    ] {
        if let Some(val) = resp.headers().get(key)
            && let Ok(s) = val.to_str()
        {
            out_headers.insert(key.to_string(), s.to_string());
        }
    }

    let bytes = match resp.bytes().await {
        Ok(b) => b,
        Err(_) => return json_error_http_res(502, "local_response_read_failed"),
    };
    if bytes.len() > MAX_TUNNEL_HTTP_RES_BODY {
        return json_error_http_res(502, "response_too_large");
    }

    let (body, body_base64) = if bytes.is_empty() {
        (None, None)
    } else {
        match String::from_utf8(bytes.to_vec()) {
            Ok(text) => (Some(text), None),
            Err(err) => (
                None,
                Some(base64::engine::general_purpose::STANDARD.encode(err.into_bytes())),
            ),
        }
    };

    TunneledHttpResponse {
        status,
        headers: out_headers,
        body,
        body_base64,
    }
}

fn spawn_local_tcp_bridge(
    cid: u32,
    local_port: u16,
    out_tx: mpsc::UnboundedSender<RelayFrame>,
) -> mpsc::UnboundedSender<Vec<u8>> {
    let (in_tx, mut in_rx) = mpsc::unbounded_channel::<Vec<u8>>();
    tokio::spawn(async move {
        let stream = match TcpStream::connect(("127.0.0.1", local_port)).await {
            Ok(s) => s,
            Err(_) => {
                let _ = out_tx.send(RelayFrame::close(cid, Some(1011)));
                return;
            }
        };
        let (mut reader, mut writer) = stream.into_split();

        let write_task = tokio::spawn(async move {
            while let Some(chunk) = in_rx.recv().await {
                if writer.write_all(&chunk).await.is_err() {
                    break;
                }
            }
            let _ = writer.shutdown().await;
        });

        let mut buf = vec![0u8; 16384];
        loop {
            match reader.read(&mut buf).await {
                Ok(0) => {
                    let _ = out_tx.send(RelayFrame::close(cid, Some(1000)));
                    break;
                }
                Ok(n) => {
                    if out_tx
                        .send(RelayFrame::data(cid, buf[..n].to_vec()))
                        .is_err()
                    {
                        break;
                    }
                }
                Err(_) => {
                    let _ = out_tx.send(RelayFrame::close(cid, Some(1011)));
                    break;
                }
            }
        }
        write_task.abort();
    });
    in_tx
}

fn spawn_local_ws_bridge(
    cid: u32,
    local_port: u16,
    path: String,
    out_tx: mpsc::UnboundedSender<RelayFrame>,
) -> mpsc::UnboundedSender<Vec<u8>> {
    let (in_tx, mut in_rx) = mpsc::unbounded_channel::<Vec<u8>>();
    tokio::spawn(async move {
        let local_url = build_local_ws_url(local_port, &path);
        let ws = match tokio_tungstenite::connect_async(&local_url).await {
            Ok((stream, _)) => stream,
            Err(tokio_tungstenite::tungstenite::Error::Http(resp))
                if matches!(resp.status().as_u16(), 401 | 403) =>
            {
                let _ = out_tx.send(RelayFrame::close(cid, Some(CLOSE_REVOKED)));
                return;
            }
            Err(_) => {
                let _ = out_tx.send(RelayFrame::close(cid, Some(1011)));
                return;
            }
        };
        let (mut ws_tx, mut ws_rx) = ws.split();

        loop {
            tokio::select! {
                incoming = in_rx.recv() => {
                    match incoming {
                        Some(payload) => {
                            let msg = match String::from_utf8(payload) {
                                Ok(text) => Message::Text(text.into()),
                                Err(err) => Message::Binary(err.into_bytes().into()),
                            };
                            if ws_tx.send(msg).await.is_err() {
                                let _ = out_tx.send(RelayFrame::close(cid, Some(1011)));
                                break;
                            }
                        }
                        None => {
                            let _ = ws_tx.send(Message::Close(None)).await;
                            break;
                        }
                    }
                }
                local_msg = ws_rx.next() => {
                    match local_msg {
                        Some(Ok(Message::Text(text))) => {
                            if out_tx.send(RelayFrame::data(cid, text.as_bytes().to_vec())).is_err() {
                                break;
                            }
                        }
                        Some(Ok(Message::Binary(bin))) => {
                            if out_tx.send(RelayFrame::data(cid, bin.to_vec())).is_err() {
                                break;
                            }
                        }
                        Some(Ok(Message::Close(cf))) => {
                            let code = cf.map(|f| u16::from(f.code)).or(Some(1000));
                            let _ = out_tx.send(RelayFrame::close(cid, code));
                            break;
                        }
                        Some(Ok(Message::Ping(p))) => {
                            let _ = ws_tx.send(Message::Pong(p)).await;
                        }
                        Some(Ok(_)) => {}
                        Some(Err(_)) | None => {
                            let _ = out_tx.send(RelayFrame::close(cid, Some(1006)));
                            break;
                        }
                    }
                }
            }
        }
    });
    in_tx
}

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::net::TcpListener;
    use tokio_tungstenite::accept_hdr_async;
    use tokio_tungstenite::tungstenite::handshake::server::{Request, Response};

    #[test]
    fn relay_frame_roundtrip_and_errors() {
        let frames = [
            RelayFrame::open(7, b"/ws?seat=north".to_vec()),
            RelayFrame::data(42, b"{\"type\":\"ping\",\"ts\":1}".to_vec()),
            RelayFrame::close(42, Some(1000)),
            RelayFrame::close(43, None),
            RelayFrame::ping(b"hb-1".to_vec()),
            RelayFrame::pong(b"hb-1".to_vec()),
            RelayFrame::http_req(101, br#"{"method":"GET","path":"/status"}"#.to_vec()),
            RelayFrame::http_res(101, br#"{"status":200,"body":"{\"online\":true}"}"#.to_vec()),
        ];

        for frame in frames {
            let encoded = frame.encode();
            assert_eq!(encoded.len(), FRAME_HEADER_LEN + frame.payload.len());
            assert_eq!(u32::from_be_bytes([encoded[0], encoded[1], encoded[2], encoded[3]]), frame.cid);
            assert_eq!(encoded[4], frame.kind);
            let decoded = RelayFrame::decode(&encoded).unwrap();
            assert_eq!(decoded, frame);
        }

        assert_eq!(RelayFrame::close(9, Some(4001)).close_code(), Some(4001));
        assert_eq!(RelayFrame::close(9, None).close_code(), None);
        assert!(matches!(RelayFrame::decode(&[0, 0, 0, 1]), Err(RelayError::FrameTooShort(4))));
        assert!(matches!(RelayFrame::decode(&[0, 0, 0, 1, 99]), Err(RelayError::UnknownFrameKind(99))));
    }

    #[test]
    fn builds_ws_relay_url_from_https_and_http() {
        let wss = build_host_relay_url(
            "https://fch-relay.derekbreden.workers.dev/",
            "house-42",
            "secret-token",
        )
        .unwrap();
        assert_eq!(
            wss,
            "wss://fch-relay.derekbreden.workers.dev/v1/host/house-42?auth=secret-token"
        );

        let ws = build_host_relay_url("http://127.0.0.1:8787", "h1", "a+b").unwrap();
        assert_eq!(ws, "ws://127.0.0.1:8787/v1/host/h1?auth=a%2Bb");
    }

    #[tokio::test]
    async fn end_to_end_tcp_multiplexing_against_mock_ws_relay() {
        // 1. Local backend TCP server echoing each received message with "echo:" prefix.
        let backend_listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let backend_port = backend_listener.local_addr().unwrap().port();
        let backend = tokio::spawn(async move {
            loop {
                let Ok((mut stream, _)) = backend_listener.accept().await else {
                    break;
                };
                tokio::spawn(async move {
                    let mut buf = [0u8; 4096];
                    while let Ok(n) = stream.read(&mut buf).await {
                        if n == 0 {
                            break;
                        }
                        let mut reply = b"echo:".to_vec();
                        reply.extend_from_slice(&buf[..n]);
                        if stream.write_all(&reply).await.is_err() {
                            break;
                        }
                    }
                });
            }
        });

        // 2. Local mock WS relay server verifying path/auth and multiplexing cid 1 & cid 2.
        let relay_listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let relay_addr = relay_listener.local_addr().unwrap();
        let (done_tx, done_rx) = tokio::sync::oneshot::channel::<(Vec<RelayFrame>, String)>();

        let relay_server = tokio::spawn(async move {
            let (tcp, _) = relay_listener.accept().await.unwrap();
            let mut captured_uri = String::new();
            let ws = accept_hdr_async(tcp, |req: &Request, resp: Response| {
                captured_uri = req.uri().to_string();
                Ok(resp)
            })
            .await
            .unwrap();
            let (mut tx, mut rx) = ws.split();

            // Open two concurrent multiplexed clients and send interleaved data + ping.
            tx.send(Message::Binary(RelayFrame::open(1, Vec::new()).encode().into()))
                .await
                .unwrap();
            tx.send(Message::Binary(RelayFrame::open(2, Vec::new()).encode().into()))
                .await
                .unwrap();
            tx.send(Message::Binary(RelayFrame::ping(b"check".to_vec()).encode().into()))
                .await
                .unwrap();
            tx.send(Message::Binary(RelayFrame::data(1, b"alice".to_vec()).encode().into()))
                .await
                .unwrap();
            tx.send(Message::Binary(RelayFrame::data(2, b"bob".to_vec()).encode().into()))
                .await
                .unwrap();

            let mut received = Vec::new();
            while let Some(Ok(msg)) = rx.next().await {
                if let Message::Binary(bin) = msg {
                    let f = RelayFrame::decode(bin.as_ref()).unwrap();
                    let is_close_1 = f.kind == KIND_CLOSE && f.cid == 1;
                    received.push(f);
                    if is_close_1 {
                        break;
                    }
                }
            }
            let _ = done_tx.send((received, captured_uri));
        });

        // 3. Connect RelayClient.
        let cfg = RelayClientConfig::local_tcp(
            format!("http://{relay_addr}"),
            "sunday-house",
            "tok-999",
            backend_port,
        );
        let handle = RelayClient::spawn(cfg).unwrap();
        assert!(handle.wait_connected(Duration::from_secs(3)).await);

        // Give the two multiplexed echoes a brief moment, then explicitly close cid 1 with code 1000.
        tokio::time::sleep(Duration::from_millis(120)).await;
        handle.close_client(1, 1000).await.unwrap();

        let (frames, uri) = tokio::time::timeout(Duration::from_secs(3), done_rx)
            .await
            .expect("relay server completed")
            .unwrap();

        assert_eq!(uri, "/v1/host/sunday-house?auth=tok-999");
        assert!(frames
            .iter()
            .any(|f| f.kind == KIND_PONG && f.payload == b"check"));
        assert!(frames
            .iter()
            .any(|f| f.kind == KIND_DATA && f.cid == 1 && f.payload == b"echo:alice"));
        assert!(frames
            .iter()
            .any(|f| f.kind == KIND_DATA && f.cid == 2 && f.payload == b"echo:bob"));
        assert!(frames
            .iter()
            .any(|f| f.kind == KIND_CLOSE && f.cid == 1 && f.close_code() == Some(1000)));
        assert!(handle.relayed_bytes() > 0);

        handle.shutdown().await;
        backend.abort();
        relay_server.abort();
    }

    #[tokio::test]
    async fn end_to_end_local_ws_multiplexing_against_mock_ws_relay() {
        // Local WS host backend echoing JSON frames.
        let host_listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let host_port = host_listener.local_addr().unwrap().port();
        let host_task = tokio::spawn(async move {
            let Ok((tcp, _)) = host_listener.accept().await else {
                return;
            };
            let ws = tokio_tungstenite::accept_async(tcp).await.unwrap();
            let (mut tx, mut rx) = ws.split();
            while let Some(Ok(Message::Text(text))) = rx.next().await {
                let reply = format!("ws-ack:{text}");
                if tx.send(Message::Text(reply.into())).await.is_err() {
                    break;
                }
            }
        });

        let relay_listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let relay_addr = relay_listener.local_addr().unwrap();
        let (done_tx, done_rx) = tokio::sync::oneshot::channel::<RelayFrame>();

        let relay_task = tokio::spawn(async move {
            let (tcp, _) = relay_listener.accept().await.unwrap();
            let ws = tokio_tungstenite::accept_async(tcp).await.unwrap();
            let (mut tx, mut rx) = ws.split();

            tx.send(Message::Binary(
                RelayFrame::open(11, b"/ws?seat=west".to_vec()).encode().into(),
            ))
            .await
            .unwrap();
            tx.send(Message::Binary(
                RelayFrame::data(11, br#"{"type":"ping","ts":7}"#.to_vec()).encode().into(),
            ))
            .await
            .unwrap();

            while let Some(Ok(Message::Binary(bin))) = rx.next().await {
                let frame = RelayFrame::decode(bin.as_ref()).unwrap();
                if frame.kind == KIND_DATA && frame.cid == 11 {
                    let _ = done_tx.send(frame);
                    break;
                }
            }
        });

        let cfg = RelayClientConfig::local_ws(
            format!("http://{relay_addr}"),
            "ws-house",
            "auth123",
            host_port,
            "/ws",
        );
        let handle = RelayClient::spawn(cfg).unwrap();
        assert!(handle.wait_connected(Duration::from_secs(3)).await);

        let reply = tokio::time::timeout(Duration::from_secs(3), done_rx)
            .await
            .expect("WS multiplexed reply")
            .unwrap();
        assert_eq!(reply.cid, 11);
        assert_eq!(reply.payload, br#"ws-ack:{"type":"ping","ts":7}"#);

        handle.shutdown().await;
        host_task.abort();
        relay_task.abort();
    }

    #[tokio::test]
    async fn relay_client_reconnects_after_server_disconnect() {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let connections = Arc::new(AtomicUsize::new(0));
        let conn_srv = Arc::clone(&connections);

        let server = tokio::spawn(async move {
            // First connection: accept then immediately close.
            if let Ok((tcp, _)) = listener.accept().await {
                conn_srv.fetch_add(1, Ordering::SeqCst);
                if let Ok(mut ws) = tokio_tungstenite::accept_async(tcp).await {
                    let _ = ws.close(None).await;
                }
            }
            // Second connection: stay open and answer a ping.
            if let Ok((tcp, _)) = listener.accept().await {
                conn_srv.fetch_add(1, Ordering::SeqCst);
                if let Ok(mut ws) = tokio_tungstenite::accept_async(tcp).await {
                    let _ = ws
                        .send(Message::Binary(
                            RelayFrame::ping(b"reconnected".to_vec()).encode().into(),
                        ))
                        .await;
                    tokio::time::sleep(Duration::from_secs(2)).await;
                }
            }
        });

        let mut cfg =
            RelayClientConfig::local_tcp(format!("http://{addr}"), "reconn", "auth", 1);
        cfg.target = RelayTarget::InProcess;
        cfg.initial_backoff = Duration::from_millis(50);
        cfg.max_backoff = Duration::from_millis(200);

        let (handle, mut events) = RelayClient::spawn_with_events(cfg).unwrap();
        let mut connected_count = 0usize;
        let deadline = tokio::time::Instant::now() + Duration::from_secs(3);
        while connected_count < 2 && tokio::time::Instant::now() < deadline {
            if let Ok(Some(ev)) =
                tokio::time::timeout(Duration::from_millis(500), events.recv()).await
                && ev == RelayEvent::Connected
            {
                connected_count += 1;
            }
        }
        assert_eq!(connected_count, 2);
        assert_eq!(connections.load(Ordering::SeqCst), 2);

        handle.shutdown().await;
        server.abort();
    }

    #[test]
    fn a_relayed_seat_can_answer_a_game_invitation_without_opening_admin_routes() {
        for path in ["/api/game/join", "/api/game/end"] {
            assert!(is_allowed_tunnel_http_route("POST", path));
            assert!(!is_allowed_tunnel_http_route("GET", path));
        }
        assert!(!is_allowed_tunnel_http_route("PUT", "/api/admin/invitation"));
    }

    #[test]
    fn open_path_sanitization_enforces_ws_prefix_and_strips_untrusted_prefixes() {
        assert_eq!(extract_open_path(b"/ws?token=abc123", "/ws"), "/ws?token=abc123");
        assert_eq!(extract_open_path(b"/ws", "/ws"), "/ws");
        assert_eq!(
            extract_open_path(br#"{"path":"/ws?token=xyz"}"#, "/ws"),
            "/ws?token=xyz"
        );
        assert_eq!(extract_open_path(b"", "/ws"), "/ws");

        for untrusted in [
            b"/api/bootstrap".as_slice(),
            b"/api/admin/export",
            b"/ws/../api/bootstrap",
            b"/ws/%2e%2e/api/bootstrap",
            b"//evil.com/ws?token=1",
            b"https://evil.com/ws?token=1",
            b"@evil.com/ws?token=1",
            b"/ws?token=a\r\nX-Injected: 1",
            b"/ws\\..\\admin",
            b"/ws#frag",
        ] {
            assert_eq!(
                extract_open_path(untrusted, "/ws"),
                "/ws",
                "untrusted payload must fall back to /ws: {:?}",
                String::from_utf8_lossy(untrusted)
            );
            assert_eq!(
                build_local_ws_url(8443, &String::from_utf8_lossy(untrusted)),
                "ws://127.0.0.1:8443/ws"
            );
        }
        assert_eq!(
            build_local_ws_url(8443, "/ws?token=seat-42"),
            "ws://127.0.0.1:8443/ws?token=seat-42"
        );
    }

    #[tokio::test]
    async fn local_ws_bridge_forwards_exact_open_path_and_query_string() {
        let host_listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let host_port = host_listener.local_addr().unwrap().port();
        let (uri_tx, uri_rx) = tokio::sync::oneshot::channel::<String>();
        let host_task = tokio::spawn(async move {
            let Ok((tcp, _)) = host_listener.accept().await else {
                return;
            };
            let mut seen_uri = String::new();
            let ws = accept_hdr_async(tcp, |req: &Request, resp: Response| {
                seen_uri = req.uri().to_string();
                Ok(resp)
            })
            .await
            .unwrap();
            let _ = uri_tx.send(seen_uri);
            let (mut tx, mut rx) = ws.split();
            let _ = tx
                .send(Message::Text(r#"{"type":"house_state","ok":true}"#.into()))
                .await;
            while let Some(Ok(_)) = rx.next().await {}
        });

        let relay_listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let relay_addr = relay_listener.local_addr().unwrap();
        let (reply_tx, reply_rx) = tokio::sync::oneshot::channel::<RelayFrame>();
        let relay_task = tokio::spawn(async move {
            let (tcp, _) = relay_listener.accept().await.unwrap();
            let ws = tokio_tungstenite::accept_async(tcp).await.unwrap();
            let (mut tx, mut rx) = ws.split();
            tx.send(Message::Binary(
                RelayFrame::open(21, b"/ws?token=seat-secret-42".to_vec())
                    .encode()
                    .into(),
            ))
            .await
            .unwrap();
            while let Some(Ok(Message::Binary(bin))) = rx.next().await {
                let frame = RelayFrame::decode(bin.as_ref()).unwrap();
                if frame.kind == KIND_DATA && frame.cid == 21 {
                    let _ = reply_tx.send(frame);
                    break;
                }
            }
        });

        let cfg = RelayClientConfig::local_ws(
            format!("http://{relay_addr}"),
            "ws-query-house",
            "auth456",
            host_port,
            "/ws",
        );
        let handle = RelayClient::spawn(cfg).unwrap();
        assert!(handle.wait_connected(Duration::from_secs(3)).await);

        let seen_uri = tokio::time::timeout(Duration::from_secs(3), uri_rx)
            .await
            .expect("host saw WS connect")
            .unwrap();
        assert_eq!(seen_uri, "/ws?token=seat-secret-42");

        let reply = tokio::time::timeout(Duration::from_secs(3), reply_rx)
            .await
            .expect("initial house_state frame")
            .unwrap();
        assert_eq!(reply.payload, br#"{"type":"house_state","ok":true}"#);

        handle.shutdown().await;
        host_task.abort();
        relay_task.abort();
    }

    #[tokio::test]
    async fn end_to_end_http_tunneling_proxies_guest_api_and_blocks_admin_routes() {
        // Local mock HTTP host server verifying method, path, headers, and body.
        let host_listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let host_port = host_listener.local_addr().unwrap().port();
        let local_hits = Arc::new(AtomicUsize::new(0));
        let hits_srv = Arc::clone(&local_hits);
        let host_task = tokio::spawn(async move {
            loop {
                let Ok((mut stream, _)) = host_listener.accept().await else {
                    break;
                };
                let hits_inner = Arc::clone(&hits_srv);
                tokio::spawn(async move {
                    let mut buf = vec![0u8; 8192];
                    let n = stream.read(&mut buf).await.unwrap_or(0);
                    if n == 0 {
                        return;
                    }
                    hits_inner.fetch_add(1, Ordering::SeqCst);
                    let raw = String::from_utf8_lossy(&buf[..n]).to_string();
                    let (head, body) = raw.split_once("\r\n\r\n").unwrap_or((&raw, ""));
                    let first = head.lines().next().unwrap_or("");
                    let lower_head = head.to_ascii_lowercase();
                    let has_xff = lower_head.contains("x-forwarded-for: relay");
                    let has_desktop_tok = lower_head.contains("x-desktop-token:");
                    let has_bearer = lower_head.contains("authorization: bearer seat_tok_1");

                    let (status_line, resp_body) = if first.starts_with("GET /status ") {
                        (
                            "200 OK",
                            serde_json::json!({
                                "ok": true,
                                "online": true,
                                "house_name": "Sunday Table",
                                "active_game": "pitch",
                                "seated_names": ["Grandpa", "May"],
                                "xff": has_xff,
                            })
                            .to_string(),
                        )
                    } else if first.starts_with("POST /api/join ") {
                        (
                            "200 OK",
                            serde_json::json!({
                                "outcome": "seated",
                                "echo_body": body,
                                "xff": has_xff,
                                "had_desktop_token": has_desktop_tok,
                            })
                            .to_string(),
                        )
                    } else if first.starts_with("GET /api/house ") {
                        (
                            "200 OK",
                            serde_json::json!({
                                "house_name": "Sunday Table",
                                "authed": has_bearer,
                            })
                            .to_string(),
                        )
                    } else {
                        ("404 Not Found", r#"{"error":"not_found"}"#.to_string())
                    };
                    let resp = format!(
                        "HTTP/1.1 {status_line}\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{resp_body}",
                        resp_body.len()
                    );
                    let _ = stream.write_all(resp.as_bytes()).await;
                });
            }
        });

        // Mock relay server that verifies X-FCH-HTTP-Tunnel header and sends allowed + forbidden HTTP reqs.
        let relay_listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let relay_addr = relay_listener.local_addr().unwrap();
        let (done_tx, done_rx) =
            tokio::sync::oneshot::channel::<(bool, HashMap<u32, TunneledHttpResponse>)>();

        let relay_task = tokio::spawn(async move {
            let (tcp, _) = relay_listener.accept().await.unwrap();
            let mut advertised_tunnel = false;
            let ws = accept_hdr_async(tcp, |req: &Request, resp: Response| {
                advertised_tunnel = req
                    .headers()
                    .get("x-fch-http-tunnel")
                    .and_then(|v| v.to_str().ok())
                    == Some("1");
                Ok(resp)
            })
            .await
            .unwrap();
            let (mut tx, mut rx) = ws.split();

            let requests: Vec<(u32, TunneledHttpRequest)> = vec![
                (
                    1,
                    TunneledHttpRequest {
                        method: "GET".into(),
                        path: "/status".into(),
                        headers: HashMap::new(),
                        body: None,
                        body_base64: None,
                    },
                ),
                (
                    2,
                    TunneledHttpRequest {
                        method: "POST".into(),
                        path: "/api/join".into(),
                        headers: HashMap::from([
                            ("content-type".into(), "application/json".into()),
                            ("x-desktop-token".into(), "must-be-stripped".into()),
                        ]),
                        body: Some(r#"{"code":"abc","guest_name":"May"}"#.into()),
                        body_base64: None,
                    },
                ),
                (
                    3,
                    TunneledHttpRequest {
                        method: "GET".into(),
                        path: "/api/house".into(),
                        headers: HashMap::from([(
                            "authorization".into(),
                            "Bearer seat_tok_1".into(),
                        )]),
                        body: None,
                        body_base64: None,
                    },
                ),
                // Must be blocked without hitting local host:
                (
                    4,
                    TunneledHttpRequest {
                        method: "GET".into(),
                        path: "/api/bootstrap".into(),
                        headers: HashMap::new(),
                        body: None,
                        body_base64: None,
                    },
                ),
                (
                    5,
                    TunneledHttpRequest {
                        method: "GET".into(),
                        path: "/api/admin/export".into(),
                        headers: HashMap::new(),
                        body: None,
                        body_base64: None,
                    },
                ),
            ];

            for (id, req) in &requests {
                let bytes = serde_json::to_vec(req).unwrap();
                tx.send(Message::Binary(RelayFrame::http_req(*id, bytes).encode().into()))
                    .await
                    .unwrap();
            }

            let mut results = HashMap::new();
            while results.len() < requests.len() {
                if let Some(Ok(Message::Binary(bin))) = rx.next().await {
                    let frame = RelayFrame::decode(bin.as_ref()).unwrap();
                    if frame.kind == KIND_HTTP_RES {
                        let parsed: TunneledHttpResponse =
                            serde_json::from_slice(&frame.payload).unwrap();
                        results.insert(frame.cid, parsed);
                    }
                } else {
                    break;
                }
            }
            let _ = done_tx.send((advertised_tunnel, results));
        });

        let cfg = RelayClientConfig::local_ws(
            format!("http://{relay_addr}"),
            "http-tunnel-house",
            "auth789",
            host_port,
            "/ws",
        );
        let handle = RelayClient::spawn(cfg).unwrap();
        assert!(handle.wait_connected(Duration::from_secs(3)).await);

        let (advertised, results) = tokio::time::timeout(Duration::from_secs(3), done_rx)
            .await
            .expect("HTTP tunnel responses received")
            .unwrap();
        assert!(advertised, "host must advertise x-fch-http-tunnel: 1");

        // 1: GET /status
        let r1 = &results[&1];
        assert_eq!(r1.status, 200);
        let v1: serde_json::Value = serde_json::from_str(r1.body.as_deref().unwrap()).unwrap();
        assert_eq!(v1["online"], true);
        assert_eq!(v1["active_game"], "pitch");
        assert_eq!(v1["seated_names"], serde_json::json!(["Grandpa", "May"]));
        assert_eq!(v1["xff"], true);

        // 2: POST /api/join (desktop token stripped, xff injected)
        let r2 = &results[&2];
        assert_eq!(r2.status, 200);
        let v2: serde_json::Value = serde_json::from_str(r2.body.as_deref().unwrap()).unwrap();
        assert_eq!(v2["outcome"], "seated");
        assert_eq!(v2["echo_body"], r#"{"code":"abc","guest_name":"May"}"#);
        assert_eq!(v2["xff"], true);
        assert_eq!(v2["had_desktop_token"], false);

        // 3: GET /api/house (Authorization forwarded)
        let r3 = &results[&3];
        assert_eq!(r3.status, 200);
        let v3: serde_json::Value = serde_json::from_str(r3.body.as_deref().unwrap()).unwrap();
        assert_eq!(v3["authed"], true);

        // 4 & 5: /api/bootstrap and /api/admin/export blocked with 403, local host hit ONLY 3 times!
        assert_eq!(results[&4].status, 403);
        assert_eq!(results[&5].status, 403);
        assert_eq!(local_hits.load(Ordering::SeqCst), 3);

        handle.shutdown().await;
        host_task.abort();
        relay_task.abort();
    }

    #[tokio::test]
    async fn local_ws_bridge_maps_401_to_close_4001_revoked() {
        let host_listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let host_port = host_listener.local_addr().unwrap().port();
        let host_task = tokio::spawn(async move {
            if let Ok((mut stream, _)) = host_listener.accept().await {
                let mut buf = [0u8; 2048];
                let _ = stream.read(&mut buf).await;
                let _ = stream
                    .write_all(b"HTTP/1.1 401 Unauthorized\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
                    .await;
            }
        });

        let relay_listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let relay_addr = relay_listener.local_addr().unwrap();
        let (close_tx, close_rx) = tokio::sync::oneshot::channel::<RelayFrame>();
        let relay_task = tokio::spawn(async move {
            let (tcp, _) = relay_listener.accept().await.unwrap();
            let ws = tokio_tungstenite::accept_async(tcp).await.unwrap();
            let (mut tx, mut rx) = ws.split();
            tx.send(Message::Binary(
                RelayFrame::open(33, b"/ws?token=revoked".to_vec())
                    .encode()
                    .into(),
            ))
            .await
            .unwrap();
            while let Some(Ok(Message::Binary(bin))) = rx.next().await {
                let frame = RelayFrame::decode(bin.as_ref()).unwrap();
                if frame.kind == KIND_CLOSE && frame.cid == 33 {
                    let _ = close_tx.send(frame);
                    break;
                }
            }
        });

        let cfg = RelayClientConfig::local_ws(
            format!("http://{relay_addr}"),
            "revoked-house",
            "auth999",
            host_port,
            "/ws",
        );
        let handle = RelayClient::spawn(cfg).unwrap();
        assert!(handle.wait_connected(Duration::from_secs(3)).await);

        let closed = tokio::time::timeout(Duration::from_secs(3), close_rx)
            .await
            .expect("revoked close frame")
            .unwrap();
        assert_eq!(closed.close_code(), Some(4001));

        handle.shutdown().await;
        host_task.abort();
        relay_task.abort();
    }
}
