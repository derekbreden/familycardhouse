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

use futures_util::{SinkExt, StreamExt};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpStream;
use tokio::sync::{mpsc, watch, Mutex};
use tokio_tungstenite::tungstenite::client::IntoClientRequest;
use tokio_tungstenite::tungstenite::http::header::{HeaderValue, USER_AGENT};
use tokio_tungstenite::tungstenite::Message;

/// Fixed 5-byte binary frame header length (`[cid: u32 BE][kind: u8]`).
pub const FRAME_HEADER_LEN: usize = 5;

pub const KIND_OPEN: u8 = 1;
pub const KIND_DATA: u8 = 2;
pub const KIND_CLOSE: u8 = 3;
pub const KIND_PING: u8 = 4;
pub const KIND_PONG: u8 = 5;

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
            KIND_OPEN | KIND_DATA | KIND_CLOSE | KIND_PING | KIND_PONG => Ok(Self {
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

/// Events emitted when [`RelayClient::spawn_with_events`] is used.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum RelayEvent {
    Connected,
    Disconnected,
    Open { cid: u32, payload: Vec<u8> },
    Data { cid: u32, payload: Vec<u8> },
    Close { cid: u32, code: Option<u16> },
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

fn extract_open_path(payload: &[u8], default_path: &str) -> String {
    if let Ok(text) = std::str::from_utf8(payload) {
        let trimmed = text.trim();
        if trimmed.starts_with('/') {
            return trimmed.to_string();
        }
        if trimmed.starts_with('{')
            && let Ok(val) = serde_json::from_str::<serde_json::Value>(trimmed)
            && let Some(path) = val.get("path").and_then(|v| v.as_str())
            && path.starts_with('/')
        {
            return path.to_string();
        }
    }
    default_path.to_string()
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
        let local_url = format!("ws://127.0.0.1:{local_port}{path}");
        let ws = match tokio_tungstenite::connect_async(&local_url).await {
            Ok((stream, _)) => stream,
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
}
