//! Family Card House authoritative HTTP + WebSocket host server.
//!
//! Serves the embedded multi-game web UI, handles preview-crawler-safe invites,
//! host admission/revocation, durable `.fchhouse` persistence & portable backup/
//! hand-down export/import, real-time WebSocket game sync across all 6 games,
//! and peer-to-peer WebRTC signaling.

use axum::{
    Json, Router,
    extract::{
        ConnectInfo, DefaultBodyLimit, FromRequestParts, Path, Query, State,
        ws::{Message, WebSocket, WebSocketUpgrade},
    },
    http::{HeaderMap, StatusCode, header, request::Parts},
    middleware::{self, Next},
    response::{Html, IntoResponse, Response},
    routing::{get, post, put},
};
use fch_core::{
    AdmissionStatus, ClientMessage, ConnectionMode, ExportBundle, GameEngine, GameKind, House,
    HouseStore, JoinOutcome, SeatId, SeatView, ServerMessage, TelemetrySnapshot, house,
};
use fch_games::{
    catalog, create_game, default_rules,
    invitation::{player_view, public_saved_rules, rules_for_deal},
    restore_game,
};
use futures_util::{SinkExt, StreamExt};
use serde::Deserialize;
use serde_json::{Value, json};
use std::{
    collections::{HashMap, HashSet},
    net::SocketAddr,
    path::PathBuf,
    sync::{Arc, Mutex},
};
use tokio::sync::mpsc;

pub struct HostConfig {
    pub house_path: PathBuf,
    pub house_name: String,
    pub host_name: String,
    pub desktop_token: Option<String>,
    pub initial_mode: ConnectionMode,
    pub public_base_url: Option<String>,
    pub network_detail: String,
    pub ice_servers: Vec<Value>,
}

impl Default for HostConfig {
    fn default() -> Self {
        Self {
            house_path: PathBuf::from("family.fchhouse"),
            house_name: "Family Card House".to_string(),
            host_name: "Host".to_string(),
            desktop_token: None,
            initial_mode: ConnectionMode::LanLocal,
            public_base_url: None,
            network_detail: "Local house server running.".to_string(),
            ice_servers: vec![json!({
                "urls": ["stun:stun.cloudflare.com:3478", "stun:stun.l.google.com:19302"]
            })],
        }
    }
}

struct PeerHandle {
    seat_id: SeatId,
    tx: mpsc::UnboundedSender<String>,
    // Dropping a seat on kick, takeover or restore also shuts down its reader.
    _disconnect: tokio::sync::oneshot::Sender<()>,
}

pub struct HostRuntime {
    store: HouseStore,
    desktop_token: Option<String>,
    inner: Mutex<RuntimeInner>,
}

struct RuntimeInner {
    house: House,
    active_engine: Option<Box<dyn GameEngine>>,
    active_started_ms: u64,
    connection_mode: ConnectionMode,
    public_base_url: Option<String>,
    network_detail: String,
    ice_servers: Vec<Value>,
    probe_nonce: Option<String>,
    next_conn_id: u64,
    peers: HashMap<u64, PeerHandle>,
    last_telemetry: HashMap<SeatId, TelemetrySnapshot>,
}

pub type SharedHost = Arc<HostRuntime>;

impl HostRuntime {
    pub fn open(config: HostConfig) -> Result<SharedHost, String> {
        let store = HouseStore::new(&config.house_path);
        let mut house = store
            .load_or_create(&config.house_name, &config.host_name)
            .map_err(|e| e.to_string())?;
        // Ensure every game has saved defaults ready on first run.
        let mut changed = false;
        for kind in GameKind::ALL {
            if !house.saved_rules.contains_key(&kind) {
                house.saved_rules.insert(kind, default_rules(kind));
                changed = true;
            }
        }
        let active_engine = house
            .active_game
            .as_ref()
            .map(|snap| restore_game(snap.game, snap.state.clone()))
            .transpose()
            .map_err(|_| "Could not restore the saved hand.".to_string())?;
        changed |=
            house.restore_game_scope(active_engine.as_ref().is_some_and(|g| g.is_finished()));
        if changed {
            store.save(&house).map_err(|e| e.to_string())?;
        }
        let active_started_ms = house
            .active_game
            .as_ref()
            .map(|s| s.started_at_ms)
            .unwrap_or(0);

        Ok(Arc::new(Self {
            store,
            desktop_token: config.desktop_token,
            inner: Mutex::new(RuntimeInner {
                house,
                active_engine,
                active_started_ms,
                connection_mode: config.initial_mode,
                public_base_url: config.public_base_url,
                network_detail: config.network_detail,
                ice_servers: config.ice_servers,
                probe_nonce: None,
                next_conn_id: 1,
                peers: HashMap::new(),
                last_telemetry: HashMap::new(),
            }),
        }))
    }

    pub fn set_network_state(
        &self,
        mode: ConnectionMode,
        public_base_url: Option<String>,
        detail: String,
        ice_servers: Option<Vec<Value>>,
    ) {
        let mut g = self.inner.lock().unwrap();
        g.connection_mode = mode;
        g.public_base_url = public_base_url;
        g.network_detail = detail;
        if let Some(ice) = ice_servers {
            g.ice_servers = ice;
        }
    }

    pub fn set_probe_nonce(&self, nonce: Option<String>) {
        let mut g = self.inner.lock().unwrap();
        g.probe_nonce = nonce;
    }

    pub fn house_summary(&self) -> (String, String, String, String, String) {
        let g = self.inner.lock().unwrap();
        let invite_code = g
            .house
            .invites
            .iter()
            .rev()
            .find(|i| g.house.game_id.is_some() && i.is_usable(house::now_epoch_ms()))
            .map(|i| i.code.clone())
            .unwrap_or_default();
        let host_token = g
            .house
            .host_seat()
            .map(|s| s.session_token.clone())
            .unwrap_or_default();
        (
            g.house.id.clone(),
            g.house.name.clone(),
            g.house.relay_auth.clone(),
            host_token,
            invite_code,
        )
    }

    fn persist_locked(&self, inner: &mut RuntimeInner) {
        if let Some(engine) = &inner.active_engine {
            let game = engine.kind();
            let snapshot = engine.snapshot();
            let rules = snapshot.get("rules").cloned().unwrap_or_else(|| default_rules(game));
            inner.house.active_game = Some(fch_core::house::ActiveGameSnapshot {
                game,
                started_at_ms: inner.active_started_ms,
                seat_ids: engine.seats().to_vec(),
                rules,
                state: snapshot,
            });
        } else {
            inner.house.active_game = None;
        }
        let _ = self.store.save(&inner.house);
    }

    fn online_seats(inner: &RuntimeInner) -> Vec<SeatId> {
        let mut ids: Vec<SeatId> = inner.peers.values().map(|p| p.seat_id.clone()).collect();
        ids.sort();
        ids.dedup();
        ids
    }

    fn online_seat_names(inner: &RuntimeInner) -> Vec<String> {
        let online: HashSet<&str> = inner
            .peers
            .values()
            .map(|p| p.seat_id.as_str())
            .collect();
        inner
            .house
            .seats
            .iter()
            .filter(|s| s.active && online.contains(s.id.as_str()))
            .map(|s| s.name.clone())
            .collect()
    }

    fn player_view(inner: &RuntimeInner, id: &str) -> Option<SeatView> {
        inner
            .active_engine
            .as_deref()
            .and_then(|engine| player_view(engine, id))
    }

    fn broadcast_game_views(inner: &RuntimeInner) {
        for peer in inner.peers.values() {
            let Some(view) = Self::player_view(inner, &peer.seat_id) else {
                continue;
            };
            if let Ok(text) = serde_json::to_string(&ServerMessage::GameView(view)) {
                let _ = peer.tx.send(text);
            }
        }
    }

    fn broadcast_presence(inner: &RuntimeInner) {
        let msg = ServerMessage::PeerPresence {
            online_seat_ids: Self::online_seats(inner),
        };
        if let Ok(text) = serde_json::to_string(&msg) {
            for peer in inner.peers.values() {
                let _ = peer.tx.send(text.clone());
            }
        }
    }

    fn send_house_state(inner: &RuntimeInner, peer: &PeerHandle) {
        let msg = ServerMessage::HouseState {
            house_id: inner.house.id.clone(),
            house_name: inner.house.name.clone(),
            your_seat_id: Some(peer.seat_id.clone()),
            connection_mode: inner.connection_mode,
            seats: inner.house.public_seats(),
            online_seat_ids: Self::online_seats(inner),
            default_game: inner.house.default_game,
            game_id: inner.house.game_id.clone(),
            playing_seat_ids: inner.house.playing_seat_ids.clone(),
            invitation_plan: inner.house.invitation_plan.clone(),
            invitation: invitation(inner),
            saved_rules: public_saved_rules(&inner.house),
            active_game: Self::player_view(inner, &peer.seat_id),
            ice_servers: inner.ice_servers.clone(),
        };
        if let Ok(text) = serde_json::to_string(&msg) {
            let _ = peer.tx.send(text);
        }
    }

    fn broadcast_house_state(inner: &RuntimeInner) {
        for peer in inner.peers.values() {
            Self::send_house_state(inner, peer);
        }
    }

    fn notify_admins(inner: &RuntimeInner) {
        for peer in inner.peers.values() {
            if inner
                .house
                .seats
                .iter()
                .any(|s| s.id == peer.seat_id && s.active && s.role.can_manage_house())
            {
                let _ = peer.tx.send(r#"{"type":"admin_changed"}"#.into());
            }
        }
    }

    fn extract_bearer(headers: &HeaderMap) -> Option<String> {
        headers
            .get(header::AUTHORIZATION)
            .and_then(|v| v.to_str().ok())
            .and_then(|s| s.strip_prefix("Bearer "))
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(ToOwned::to_owned)
    }

    fn resolve_seat_or_admin(
        inner: &RuntimeInner,
        token: &str,
    ) -> Result<(Option<SeatId>, bool), StatusCode> {
        if let Some(seat) = inner.house.seat_by_token(token) {
            return Ok((Some(seat.id.clone()), seat.role.can_manage_house()));
        }
        if inner.house.is_admin_token(token) {
            let host_id = inner.house.host_seat().map(|s| s.id.clone());
            return Ok((host_id, true));
        }
        Err(StatusCode::UNAUTHORIZED)
    }
}

async fn security_headers(req: axum::extract::Request, next: Next) -> Response {
    let mut res = next.run(req).await;
    for (k, v) in [
        ("cache-control", "no-store"),
        ("referrer-policy", "no-referrer"),
        ("x-content-type-options", "nosniff"),
        (
            "content-security-policy",
            "default-src 'self'; connect-src 'self' ws: wss: https: ipc: http://ipc.localhost; media-src 'self' blob:; img-src 'self' data: blob:; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; object-src 'none'",
        ),
    ] {
        res.headers_mut().insert(k, v.parse().unwrap());
    }
    res
}

pub fn router(host: SharedHost) -> Router {
    Router::new()
        .route("/", get(serve_index))
        .route("/join/{code}", get(serve_index))
        .route("/app.css", get(|| asset("text/css", include_str!("../../../web/app.css"))))
        .route("/styles/tokens.css", get(|| asset("text/css", include_str!("../../../web/styles/tokens.css"))))
        .route("/styles/chrome.css", get(|| asset("text/css", include_str!("../../../web/styles/chrome.css"))))
        .route("/styles/sheets.css", get(|| asset("text/css", include_str!("../../../web/styles/sheets.css"))))
        .route("/styles/cards.css", get(|| asset("text/css", include_str!("../../../web/styles/cards.css"))))
        .route("/styles/pitch.css", get(|| asset("text/css", include_str!("../../../web/styles/pitch.css"))))
        .route("/styles/medallion.css", get(|| asset("text/css", include_str!("../../../web/styles/medallion.css"))))
        .route("/styles/games.css", get(|| asset("text/css", include_str!("../../../web/styles/games.css"))))
        .route("/styles/between.css", get(|| asset("text/css", include_str!("../../../web/styles/between.css"))))
        .route("/styles/responsive.css", get(|| asset("text/css", include_str!("../../../web/styles/responsive.css"))))
        .route("/sunday.css", get(|| asset("text/css", include_str!("../../../web/sunday.css"))))
        .route("/valley.svg", get(|| asset("image/svg+xml", include_str!("../../../site/illustrations/valley.svg"))))
        .route("/porch-night.svg", get(|| asset("image/svg+xml", include_str!("../../../site/illustrations/porch-night.svg"))))
        .route("/house-closed.svg", get(|| asset("image/svg+xml", include_str!("../../../site/illustrations/house-closed.svg"))))
        .route("/front-door.svg", get(|| asset("image/svg+xml", include_str!("../../../site/illustrations/front-door.svg"))))
        .route("/parlor-lamp.svg", get(|| asset("image/svg+xml", include_str!("../../../site/illustrations/parlor-lamp.svg"))))
        .route("/apple-touch-icon.png", get(|| async {
            ([(header::CONTENT_TYPE, "image/png")], &include_bytes!("../../../site/apple-touch-icon.png")[..])
        }))
        .route("/games/prints.js", get(|| asset("text/javascript", include_str!("../../../web/games/prints.js"))))
        .route("/app.js", get(|| asset("text/javascript", include_str!("../../../web/app.js"))))
        .route("/auth.js", get(|| asset("text/javascript", include_str!("../../../web/auth.js"))))
        .route("/player-name.js", get(|| asset("text/javascript", include_str!("../../../web/player-name.js"))))
        .route("/settings.js", get(|| asset("text/javascript", include_str!("../../../web/settings.js"))))
        .route("/qr.js", get(|| asset("text/javascript", include_str!("../../../web/qr.js"))))
        .route("/rules-ui.js", get(|| asset("text/javascript", include_str!("../../../web/rules-ui.js"))))
        .route("/video.js", get(|| asset("text/javascript", include_str!("../../../web/video.js"))))
        .route("/icon.svg", get(|| asset("image/svg+xml", include_str!("../../../site/icon.svg"))))
        .route("/games/common.js", get(|| asset("text/javascript", include_str!("../../../web/games/common.js"))))
        .route("/games/cards.js", get(|| asset("text/javascript", include_str!("../../../web/games/cards.js"))))
        .route("/games/hand.js", get(|| asset("text/javascript", include_str!("../../../web/games/hand.js"))))
        .route("/games/scorepad.js", get(|| asset("text/javascript", include_str!("../../../web/games/scorepad.js"))))
        .route("/games/table.js", get(|| asset("text/javascript", include_str!("../../../web/games/table.js"))))
        .route("/games/between.js", get(|| asset("text/javascript", include_str!("../../../web/games/between.js"))))
        .route("/games/medallion.js", get(|| asset("text/javascript", include_str!("../../../web/games/medallion.js"))))
        .route("/games/pitch.js", get(|| asset("text/javascript", include_str!("../../../web/games/pitch.js"))))
        .route("/games/pitch-deck.js", get(|| asset("text/javascript", include_str!("../../../web/games/pitch-deck.js"))))
        .route("/games/pitch-table.js", get(|| asset("text/javascript", include_str!("../../../web/games/pitch-table.js"))))
        .route("/games/tiles.js", get(|| asset("text/javascript", include_str!("../../../web/games/tiles.js"))))
        .route("/games/nerts.js", get(|| asset("text/javascript", include_str!("../../../web/games/nerts.js"))))
        .route("/games/rolling_green.js", get(|| asset("text/javascript", include_str!("../../../web/games/rolling_green.js"))))
        .route("/games/cribbage.js", get(|| asset("text/javascript", include_str!("../../../web/games/cribbage.js"))))
        .route("/games/bridge.js", get(|| asset("text/javascript", include_str!("../../../web/games/bridge.js"))))
        .route("/.well-known/fch-probe/{nonce}", get(handle_probe))
        .route("/status", get(api_status))
        .route("/api/status", get(api_status))
        .route("/api/bootstrap", get(api_bootstrap))
        .route("/api/invite-info", get(api_invite_info))
        .route("/api/join", post(api_join))
        .route("/api/admission", get(api_admission))
        .route("/api/house", get(api_house))
        .route("/api/seat/name", post(api_seat_name))
        .route("/api/admin/admission", put(api_admin_admission))
        .route("/api/admin/invitation", put(api_admin_invitation))
        .route("/api/game/join", post(api_game_join))
        .route("/api/game/end", post(api_game_end))
        .route("/api/game/start", post(api_game_start))
        .route("/api/game/action", post(api_game_action))
        .route("/api/admin/rules/{game}", put(api_admin_save_rules))
        .route("/api/admin/invite", post(api_admin_create_invite))
        .route("/api/admin/invites/reset", post(api_admin_reset_invites))
        .route("/api/admin/admit/{id}", post(api_admin_admit))
        .route("/api/admin/deny/{id}", post(api_admin_deny))
        .route("/api/admin/kick/{seat_id}", post(api_admin_kick))
        .route("/api/admin/takeover/{seat_id}", post(api_admin_takeover))
        .route("/api/admin/hand-down/{seat_id}", post(api_admin_hand_down))
        .route("/api/admin/export", get(api_admin_export))
        .route("/api/admin/import", post(api_admin_import))
        .route("/ws", get(ws_upgrade))
        .layer(DefaultBodyLimit::max(4 * 1024 * 1024))
        .layer(middleware::from_fn(security_headers))
        .with_state(host)
}

async fn serve_index() -> Html<&'static str> {
    Html(include_str!("../../../web/index.html"))
}

async fn asset(content_type: &'static str, body: &'static str) -> impl IntoResponse {
    ([(header::CONTENT_TYPE, content_type)], body)
}

async fn handle_probe(
    State(host): State<SharedHost>,
    Path(nonce): Path<String>,
) -> Result<Json<Value>, StatusCode> {
    let g = host.inner.lock().unwrap();
    if g.probe_nonce
        .as_deref()
        .is_some_and(|expected| house::constant_time_eq(expected, &nonce))
    {
        Ok(Json(json!({
            "service": "family-card-house",
            "nonce": nonce,
            "version": env!("CARGO_PKG_VERSION"),
        })))
    } else {
        Err(StatusCode::NOT_FOUND)
    }
}

async fn api_status(State(host): State<SharedHost>) -> Json<Value> {
    let g = host.inner.lock().unwrap();
    let active_game = g
        .active_engine
        .as_ref()
        .filter(|e| !e.is_finished())
        .map(|e| e.kind());
    let seated_names = HostRuntime::online_seat_names(&g);
    Json(json!({
        "ok": true,
        "online": true,
        "service": "family-card-house",
        "version": env!("CARGO_PKG_VERSION"),
        "house_id": g.house.id,
        "house_name": g.house.name,
        "connection_mode": g.connection_mode,
        "seats": g.house.public_seats().len(),
        "active_game": active_game,
        "seated_names": seated_names,
    }))
}

struct OptionalPeerAddr(Option<SocketAddr>);

impl<S: Send + Sync> FromRequestParts<S> for OptionalPeerAddr {
    type Rejection = std::convert::Infallible;

    async fn from_request_parts(parts: &mut Parts, _state: &S) -> Result<Self, Self::Rejection> {
        Ok(Self(
            parts
                .extensions
                .get::<ConnectInfo<SocketAddr>>()
                .map(|c| c.0),
        ))
    }
}

async fn api_bootstrap(
    State(host): State<SharedHost>,
    headers: HeaderMap,
    OptionalPeerAddr(peer): OptionalPeerAddr,
) -> Result<Json<Value>, StatusCode> {
    if headers.contains_key("x-forwarded-for")
        || headers.contains_key("forwarded")
        || headers.contains_key("cf-connecting-ip")
    {
        return Err(StatusCode::FORBIDDEN);
    }
    let peer_ok = peer.map(|a| a.ip().is_loopback()).unwrap_or(true);
    let host_ok = headers
        .get(header::HOST)
        .and_then(|h| h.to_str().ok())
        .is_some_and(|h| {
            h == "127.0.0.1"
                || h.starts_with("127.0.0.1:")
                || h == "localhost"
                || h.starts_with("localhost:")
                || h == "[::1]"
                || h.starts_with("[::1]:")
        });
    if !peer_ok || !host_ok {
        return Err(StatusCode::FORBIDDEN);
    }
    if let Some(expected) = &host.desktop_token {
        let supplied = headers
            .get("x-desktop-token")
            .and_then(|v| v.to_str().ok())
            .unwrap_or("");
        if !house::constant_time_eq(expected, supplied) {
            return Err(StatusCode::UNAUTHORIZED);
        }
    }
    let g = host.inner.lock().unwrap();
    let host_seat = g.house.host_seat().ok_or(StatusCode::INTERNAL_SERVER_ERROR)?;
    Ok(Json(json!({
        "seat_id": host_seat.id,
        "seat_token": host_seat.session_token,
        "admin_token": g.house.host_admin_token,
    })))
}

#[derive(Deserialize)]
struct CodeQuery {
    code: Option<String>,
}

async fn api_invite_info(
    State(host): State<SharedHost>,
    Query(q): Query<CodeQuery>,
) -> Json<Value> {
    let g = host.inner.lock().unwrap();
    let now = house::now_epoch_ms();
    let code = q.code.unwrap_or_default();
    let inv = g.house.invites.iter().find(|i| {
        g.house.game_id.is_some() && house::constant_time_eq(&i.code, &code) && i.is_usable(now)
    });
    Json(json!({
        "house_name": if inv.is_some() { &g.house.name } else { "" },
        "usable": inv.is_some(),
        "require_host_admission": inv.is_some_and(|i| i.require_host_admission),
        "invitation": inv.and_then(|_| invitation(&g)),
    }))
}

fn invitation(g: &RuntimeInner) -> Option<Value> {
    let in_progress = g.active_engine.as_ref().is_some_and(|e| !e.is_finished());
    fch_games::invitation::details(&g.house, in_progress)
}

async fn api_admin_invitation(
    State(host): State<SharedHost>,
    headers: HeaderMap,
    Json(body): Json<house::InvitationUpdate>,
) -> Result<Json<Value>, StatusCode> {
    let mut g = host.inner.lock().unwrap();
    let id = require_admin(&g, &headers)?;
    let plan = body
        .plan()
        .map_err(|_| StatusCode::BAD_REQUEST)?
        .ok_or(StatusCode::BAD_REQUEST)?;
    g.house
        .open_game(&id, plan)
        .map_err(|_| StatusCode::CONFLICT)?;
    g.active_engine = None;
    g.active_started_ms = 0;
    host.persist_locked(&mut g);
    HostRuntime::broadcast_house_state(&g);
    HostRuntime::notify_admins(&g);
    Ok(Json(json!({
        "game_id": g.house.game_id,
        "playing_seat_ids": g.house.playing_seat_ids,
        "invitation_plan": g.house.invitation_plan,
        "invitation": invitation(&g),
    })))
}

#[derive(Deserialize)]
struct JoinBody {
    code: String,
    playing: Option<bool>,
    guest_name: String,
}

async fn api_join(
    State(host): State<SharedHost>,
    Json(body): Json<JoinBody>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    let mut g = host.inner.lock().unwrap();
    match g
        .house
        .join_with_invite(&body.code, body.guest_name, body.playing.unwrap_or(true))
    {
        Ok(JoinOutcome::Seated(seat)) => {
            host.persist_locked(&mut g);
            HostRuntime::broadcast_house_state(&g);
            Ok(Json(json!({ "outcome": "seated", "seat": seat })))
        }
        Ok(JoinOutcome::Pending(req)) => {
            host.persist_locked(&mut g);
            HostRuntime::notify_admins(&g);
            Ok(Json(json!({
                "outcome": "pending",
                "admission_id": req.id,
                "claim_token": req.claim_token,
            })))
        }
        Err(e) => Err((StatusCode::FORBIDDEN, Json(json!({ "error": e.to_string() })))),
    }
}

#[derive(Deserialize)]
struct AdmissionQuery {
    id: String,
    claim: String,
}

async fn api_admission(
    State(host): State<SharedHost>,
    Query(q): Query<AdmissionQuery>,
) -> Result<Json<Value>, StatusCode> {
    let g = host.inner.lock().unwrap();
    let req = g
        .house
        .pending_admissions
        .iter()
        .find(|r| r.id == q.id && house::constant_time_eq(&r.claim_token, &q.claim))
        .ok_or(StatusCode::NOT_FOUND)?;
    if req.status == AdmissionStatus::Pending && !g.house.waiting_at_door(req, house::now_epoch_ms()) {
        return Err(StatusCode::NOT_FOUND);
    }
    let session_token = if req.status == AdmissionStatus::Admitted {
        req.seat_id.as_ref().and_then(|sid| {
            g.house
                .seats
                .iter()
                .find(|s| s.active && &s.id == sid)
                .map(|s| s.session_token.clone())
        })
    } else {
        None
    };
    Ok(Json(json!({
        "status": req.status,
        "session_token": session_token,
    })))
}

async fn api_house(
    State(host): State<SharedHost>,
    headers: HeaderMap,
) -> Result<Json<Value>, StatusCode> {
    let token = HostRuntime::extract_bearer(&headers).ok_or(StatusCode::UNAUTHORIZED)?;
    let g = host.inner.lock().unwrap();
    let (seat_id, is_admin) = HostRuntime::resolve_seat_or_admin(&g, &token)?;
    let active_game = seat_id
        .as_ref()
        .and_then(|id| HostRuntime::player_view(&g, id));

    let now = house::now_epoch_ms();
    let invite = g
        .house
        .invites
        .iter()
        .rev()
        .find(|i| is_admin && g.house.game_id.is_some() && i.is_usable(now));
    let invite_url = invite.map(|i| {
        let code = &i.code;
        let base = g
            .public_base_url
            .clone()
            .or_else(|| {
                headers
                    .get(header::HOST)
                    .and_then(|h| h.to_str().ok())
                    .map(|h| format!("http://{h}"))
            })
            .unwrap_or_default();
        let trimmed = base.trim_end_matches('/');
        if trimmed.contains("/join/") {
            format!("{trimmed}?invite={code}")
        } else {
            format!("{trimmed}/join/{code}")
        }
    });

    let pending_admissions: Vec<Value> = if is_admin {
        g.house
            .pending_admissions
            .iter()
            .filter(|r| g.house.waiting_at_door(r, now))
            .map(|r| json!({ "id": r.id, "guest_name": r.guest_name }))
            .collect()
    } else {
        vec![]
    };

    Ok(Json(json!({
        "house_id": g.house.id,
        "house_name": g.house.name,
        "your_seat_id": seat_id,
        "is_admin": is_admin,
        "connection_mode": g.connection_mode,
        "network_detail": g.network_detail,
        "invite_url": invite_url,
        "game_id": g.house.game_id,
        "playing_seat_ids": g.house.playing_seat_ids,
        "invitation": invitation(&g),
        "invitation_plan": g.house.invitation_plan,
        "require_host_admission": g.house.admission_required(),
        "seats": g.house.public_seats(),
        "online_seat_ids": HostRuntime::online_seats(&g),
        "pending_admissions": pending_admissions,
        "default_game": g.house.default_game,
        "saved_rules": public_saved_rules(&g.house),
        "catalog": catalog(),
        "active_game": active_game,
        "ice_servers": g.ice_servers,
        "history": g.house.history,
    })))
}

#[derive(Deserialize)]
struct SeatName {
    name: String,
}

async fn api_seat_name(
    State(host): State<SharedHost>,
    headers: HeaderMap,
    Json(body): Json<SeatName>,
) -> Result<Json<Value>, StatusCode> {
    let token = HostRuntime::extract_bearer(&headers).ok_or(StatusCode::UNAUTHORIZED)?;
    let mut g = host.inner.lock().unwrap();
    let (id, _) = HostRuntime::resolve_seat_or_admin(&g, &token)?;
    let raw = body.name.trim();
    if raw.is_empty() || raw.chars().any(char::is_control) {
        return Err(StatusCode::BAD_REQUEST);
    }
    let name = fch_core::sanitize_player_name(raw);
    if name.is_empty() {
        return Err(StatusCode::BAD_REQUEST);
    }
    let seat = g
        .house
        .seats
        .iter_mut()
        .find(|s| Some(&s.id) == id.as_ref())
        .ok_or(StatusCode::NOT_FOUND)?;
    seat.name = name.clone();
    g.house.updated_at_ms = house::now_epoch_ms();
    host.persist_locked(&mut g);
    HostRuntime::broadcast_house_state(&g);
    Ok(Json(json!({ "name": name })))
}

#[derive(Deserialize)]
struct AdmissionSetting {
    require_host_admission: bool,
}

async fn api_admin_admission(
    State(host): State<SharedHost>,
    headers: HeaderMap,
    Json(body): Json<AdmissionSetting>,
) -> Result<Json<Value>, StatusCode> {
    let mut g = host.inner.lock().unwrap();
    require_admin(&g, &headers)?;
    g.house.set_admission_required(body.require_host_admission);
    host.persist_locked(&mut g);
    HostRuntime::notify_admins(&g);
    Ok(Json(
        json!({ "require_host_admission": body.require_host_admission }),
    ))
}

type GameError = (StatusCode, String);

fn api_error((status, message): GameError) -> (StatusCode, Json<Value>) {
    (status, Json(json!({ "message": message })))
}

fn conflict(message: impl ToString) -> GameError {
    (StatusCode::CONFLICT, message.to_string())
}

fn actor(g: &RuntimeInner, headers: &HeaderMap) -> Result<(SeatId, bool), StatusCode> {
    let token = HostRuntime::extract_bearer(headers).ok_or(StatusCode::UNAUTHORIZED)?;
    let (id, is_admin) = HostRuntime::resolve_seat_or_admin(g, &token)?;
    Ok((id.ok_or(StatusCode::UNAUTHORIZED)?, is_admin))
}

fn require_admin(g: &RuntimeInner, headers: &HeaderMap) -> Result<SeatId, StatusCode> {
    let (id, is_admin) = actor(g, headers)?;
    if !is_admin {
        return Err(StatusCode::FORBIDDEN);
    }
    Ok(id)
}

#[derive(Deserialize)]
struct GameJoinBody {
    game_id: String,
    playing: bool,
}

async fn api_game_join(
    State(host): State<SharedHost>,
    headers: HeaderMap,
    Json(body): Json<GameJoinBody>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    let mut g = host.inner.lock().unwrap();
    let (id, _) = actor(&g, &headers)
        .map_err(|status| api_error((status, "Return to your chair first.".into())))?;
    g.house
        .set_playing(&id, &body.game_id, body.playing)
        .map_err(|message| api_error(conflict(message)))?;
    host.persist_locked(&mut g);
    HostRuntime::broadcast_house_state(&g);
    Ok(Json(json!({ "ok": true })))
}

#[derive(Deserialize)]
struct EndGameBody {
    game_id: String,
}

async fn api_game_end(
    State(host): State<SharedHost>,
    headers: HeaderMap,
    Json(body): Json<EndGameBody>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    let mut g = host.inner.lock().unwrap();
    require_admin(&g, &headers)
        .map_err(|status| api_error((status, "Only the host can end a game.".into())))?;
    g.house
        .end_game(&body.game_id)
        .map_err(|message| api_error(conflict(message)))?;
    g.active_engine = None;
    g.active_started_ms = 0;
    host.persist_locked(&mut g);
    HostRuntime::broadcast_house_state(&g);
    HostRuntime::notify_admins(&g);
    Ok(Json(json!({ "ok": true })))
}

#[derive(Deserialize)]
struct StartGameBody {
    game_id: String,
    game: GameKind,
    rules: Option<Value>,
    seat_ids: Option<Vec<SeatId>>,
}

async fn api_game_start(
    State(host): State<SharedHost>,
    headers: HeaderMap,
    Json(body): Json<StartGameBody>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    let mut g = host.inner.lock().unwrap();
    let by = require_admin(&g, &headers)
        .map_err(|status| api_error((status, "Only the host can deal.".into())))?;
    start_game_locked(&host, &mut g, body).map_err(api_error)?;
    Ok(Json(json!({ "view": HostRuntime::player_view(&g, &by) })))
}

fn start_game_locked(
    host: &SharedHost,
    g: &mut RuntimeInner,
    body: StartGameBody,
) -> Result<(), GameError> {
    let online = HostRuntime::online_seats(g);
    let seats = g
        .house
        .deal_seats(&body.game_id, body.game, body.seat_ids, &online)
        .map_err(conflict)?;
    let rules = body
        .rules
        .or_else(|| g.house.saved_rules.get(&body.game).cloned());
    let deal_rules = rules_for_deal(body.game, seats.len(), rules.clone());
    let engine = create_game(body.game, seats, deal_rules)
        .map_err(|e| (StatusCode::BAD_REQUEST, e.to_string()))?;

    if let Some(r) = rules {
        g.house.save_rules(body.game, r);
    }
    g.house.playing_seat_ids = engine.seats().to_vec();
    g.active_engine = Some(engine);
    g.active_started_ms = house::now_epoch_ms();
    host.persist_locked(g);
    HostRuntime::broadcast_house_state(g);
    Ok(())
}

#[derive(Deserialize)]
struct GameActionBody {
    game_id: String,
    action_id: Option<String>,
    expected_version: Option<u64>,
    action: Value,
}

async fn api_game_action(
    State(host): State<SharedHost>,
    headers: HeaderMap,
    Json(body): Json<GameActionBody>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    let mut g = host.inner.lock().unwrap();
    let (id, _) = actor(&g, &headers)
        .map_err(|status| api_error((status, "Return to your chair first.".into())))?;
    let view = apply_game_action_locked(&host, &mut g, id, body).map_err(api_error)?;
    Ok(Json(json!({ "view": view })))
}

fn apply_game_action_locked(
    host: &SharedHost,
    g: &mut RuntimeInner,
    seat_id: SeatId,
    body: GameActionBody,
) -> Result<SeatView, GameError> {
    g.house.check_game(&body.game_id).map_err(conflict)?;
    let engine = g
        .active_engine
        .as_mut()
        .ok_or_else(|| conflict("The game hasn't started."))?;
    let forbidden = || {
        (
            StatusCode::FORBIDDEN,
            "Wait for the next game to play.".into(),
        )
    };
    if !engine.seats().contains(&seat_id) {
        return Err(forbidden());
    }
    if body
        .action_id
        .as_ref()
        .is_some_and(|key| g.house.recent_action_ids.contains(key))
    {
        return player_view(engine.as_ref(), &seat_id).ok_or_else(forbidden);
    }
    let result = engine
        .apply_action(seat_id.clone(), body.expected_version, body.action)
        .map_err(conflict)?;
    if let Some(key) = body.action_id {
        g.house.record_action_id(&key);
    }
    let view = player_view(engine.as_ref(), &seat_id).ok_or_else(forbidden)?;
    g.house
        .record_match(engine.as_ref(), g.active_started_ms, result);
    host.persist_locked(g);
    if view.finished {
        HostRuntime::broadcast_house_state(g);
        HostRuntime::notify_admins(g);
    } else {
        HostRuntime::broadcast_game_views(g);
    }
    Ok(view)
}

async fn api_admin_save_rules(
    State(host): State<SharedHost>,
    headers: HeaderMap,
    Path(game): Path<GameKind>,
    Json(rules): Json<Value>,
) -> Result<Json<Value>, StatusCode> {
    let mut g = host.inner.lock().unwrap();
    require_admin(&g, &headers)?;
    g.house.save_rules(game, rules);
    host.persist_locked(&mut g);
    HostRuntime::broadcast_house_state(&g);
    Ok(Json(json!({ "ok": true })))
}

#[derive(Deserialize)]
struct CreateInviteBody {
    #[serde(default)]
    label: Option<String>,
    #[serde(default)]
    require_host_admission: bool,
    #[serde(default)]
    expires_in_ms: Option<u64>,
    #[serde(default)]
    max_uses: Option<u32>,
}

async fn api_admin_create_invite(
    State(host): State<SharedHost>,
    headers: HeaderMap,
    Json(body): Json<CreateInviteBody>,
) -> Result<Json<Value>, StatusCode> {
    let mut g = host.inner.lock().unwrap();
    require_admin(&g, &headers)?;
    if g.house.game_id.is_none() {
        return Err(StatusCode::CONFLICT);
    }
    let invite = g.house.create_invite(
        body.label.unwrap_or_else(|| "Family invite".to_string()),
        body.require_host_admission,
        body.expires_in_ms,
        body.max_uses,
    );
    host.persist_locked(&mut g);
    HostRuntime::notify_admins(&g);
    Ok(Json(json!({ "invite": invite })))
}

async fn api_admin_reset_invites(
    State(host): State<SharedHost>,
    headers: HeaderMap,
) -> Result<Json<Value>, StatusCode> {
    let mut g = host.inner.lock().unwrap();
    require_admin(&g, &headers)?;
    if g.house.game_id.is_none() {
        return Err(StatusCode::CONFLICT);
    }
    let invite = g.house.reset_all_invites();
    host.persist_locked(&mut g);
    HostRuntime::notify_admins(&g);
    Ok(Json(json!({ "invite": invite })))
}

async fn api_admin_admit(
    State(host): State<SharedHost>,
    headers: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>, StatusCode> {
    let mut g = host.inner.lock().unwrap();
    require_admin(&g, &headers)?;
    let seat = g.house.admit_guest(&id).map_err(|_| StatusCode::NOT_FOUND)?;
    host.persist_locked(&mut g);
    HostRuntime::broadcast_house_state(&g);
    HostRuntime::notify_admins(&g);
    Ok(Json(json!({ "seat_id": seat.id, "name": seat.name })))
}

async fn api_admin_deny(
    State(host): State<SharedHost>,
    headers: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>, StatusCode> {
    let mut g = host.inner.lock().unwrap();
    require_admin(&g, &headers)?;
    g.house.deny_guest(&id);
    host.persist_locked(&mut g);
    HostRuntime::notify_admins(&g);
    Ok(Json(json!({ "ok": true })))
}

async fn api_admin_kick(
    State(host): State<SharedHost>,
    headers: HeaderMap,
    Path(seat_id): Path<String>,
) -> Result<Json<Value>, StatusCode> {
    let mut g = host.inner.lock().unwrap();
    require_admin(&g, &headers)?;
    g.house
        .kick_seat(&seat_id)
        .map_err(|_| StatusCode::BAD_REQUEST)?;
    g.house
        .pending_admissions
        .retain(|r| r.seat_id.as_ref() != Some(&seat_id));
    g.peers.retain(|_, p| p.seat_id != seat_id);
    host.persist_locked(&mut g);
    HostRuntime::broadcast_house_state(&g);
    Ok(Json(json!({ "ok": true })))
}

async fn api_admin_takeover(
    State(host): State<SharedHost>,
    headers: HeaderMap,
    Path(seat_id): Path<String>,
) -> Result<Json<Value>, StatusCode> {
    let mut g = host.inner.lock().unwrap();
    require_admin(&g, &headers)?;
    if g.house.host_seat().is_some_and(|s| s.id == seat_id) {
        return Err(StatusCode::FORBIDDEN);
    }
    let seat = g
        .house
        .take_over_seat(&seat_id)
        .map_err(|_| StatusCode::NOT_FOUND)?;
    g.house
        .pending_admissions
        .retain(|r| r.seat_id.as_ref() != Some(&seat_id));
    g.peers.retain(|_, p| p.seat_id != seat_id);
    host.persist_locked(&mut g);
    HostRuntime::broadcast_presence(&g);
    Ok(Json(json!({ "seat": seat })))
}

async fn api_admin_hand_down(
    State(host): State<SharedHost>,
    headers: HeaderMap,
    Path(seat_id): Path<String>,
) -> Result<Json<Value>, StatusCode> {
    let mut g = host.inner.lock().unwrap();
    require_admin(&g, &headers)?;
    g.house
        .hand_down_host(&seat_id)
        .map_err(|_| StatusCode::NOT_FOUND)?;
    host.persist_locked(&mut g);
    HostRuntime::broadcast_house_state(&g);
    HostRuntime::notify_admins(&g);
    Ok(Json(json!({ "ok": true, "new_host_seat_id": seat_id })))
}

async fn api_admin_export(
    State(host): State<SharedHost>,
    headers: HeaderMap,
) -> Result<impl IntoResponse, StatusCode> {
    let g = host.inner.lock().unwrap();
    require_admin(&g, &headers)?;
    let bundle = g
        .house
        .export_bundle(false)
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;
    let body = serde_json::to_string_pretty(&bundle).map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;
    Ok((
        [
            (header::CONTENT_TYPE, "application/json; charset=utf-8"),
            (
                header::CONTENT_DISPOSITION,
                "attachment; filename=\"family-card-house.fchhouse\"",
            ),
        ],
        body,
    ))
}

fn is_stale_relay_base_url(mode: ConnectionMode, url: &str, old_house_id: &str) -> bool {
    if mode == ConnectionMode::AssistedRelay {
        return true;
    }
    if old_house_id.is_empty() {
        return false;
    }
    let lower = url.to_ascii_lowercase();
    let old_lower = old_house_id.to_ascii_lowercase();
    let old_slug: String = old_lower
        .chars()
        .map(|c| if c == '_' { '-' } else { c })
        .collect();
    lower.contains(&old_lower) || (!old_slug.is_empty() && lower.contains(&old_slug))
}

async fn api_admin_import(
    State(host): State<SharedHost>,
    headers: HeaderMap,
    Json(bundle): Json<ExportBundle>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    let mut g = host.inner.lock().unwrap();
    require_admin(&g, &headers).map_err(|s| (s, Json(json!({"error": "unauthorized"}))))?;
    let mut imported = House::import_bundle(bundle).map_err(|e| {
        (
            StatusCode::BAD_REQUEST,
            Json(json!({"error": e.to_string()})),
        )
    })?;
    let engine = imported
        .active_game
        .as_ref()
        .map(|snap| restore_game(snap.game, snap.state.clone()))
        .transpose()
        .map_err(|_| {
            (
                StatusCode::BAD_REQUEST,
                Json(json!({"error": "Could not restore the saved hand."})),
            )
        })?;
    imported.restore_game_scope(engine.as_ref().is_some_and(|e| e.is_finished()));
    if imported.host_seat().is_none() {
        return Err((
            StatusCode::BAD_REQUEST,
            Json(json!({"error": "Missing host seat."})),
        ));
    }
    let old_house_id = g.house.id.clone();
    let identity_changed =
        imported.id != old_house_id || imported.relay_auth != g.house.relay_auth;
    g.active_started_ms = imported
        .active_game
        .as_ref()
        .map_or(0, |snap| snap.started_at_ms);
    g.house = imported;
    g.active_engine = engine;
    g.peers.clear();
    if identity_changed {
        let stale_public_url = g
            .public_base_url
            .as_deref()
            .is_some_and(|url| is_stale_relay_base_url(g.connection_mode, url, &old_house_id));
        if stale_public_url || g.connection_mode == ConnectionMode::AssistedRelay {
            g.public_base_url = None;
            if g.connection_mode == ConnectionMode::AssistedRelay {
                g.connection_mode = ConnectionMode::LanLocal;
            }
            g.network_detail =
                "Imported a different house; restart the app to reconnect remote invites."
                    .to_string();
            eprintln!(
                "House import replaced relay identity ({old_house_id} -> {}); cleared stale public invite URL.",
                g.house.id
            );
        }
    }
    host.persist_locked(&mut g);
    Ok(Json(json!({ "ok": true, "house_name": g.house.name })))
}

#[derive(Deserialize)]
struct WsQuery {
    #[serde(default)]
    token: Option<String>,
}

async fn ws_upgrade(
    State(host): State<SharedHost>,
    headers: HeaderMap,
    Query(q): Query<WsQuery>,
    ws: WebSocketUpgrade,
) -> Result<Response, StatusCode> {
    let token = q
        .token
        .map(|t| t.trim().to_string())
        .filter(|t| !t.is_empty())
        .or_else(|| HostRuntime::extract_bearer(&headers))
        .ok_or(StatusCode::UNAUTHORIZED)?;
    {
        let g = host.inner.lock().unwrap();
        let (seat, _) = HostRuntime::resolve_seat_or_admin(&g, &token)?;
        seat.ok_or(StatusCode::UNAUTHORIZED)?;
    }
    Ok(ws.on_upgrade(move |socket| handle_ws(host, token, socket)))
}

async fn handle_ws(host: SharedHost, token: String, socket: WebSocket) {
    let (mut sink, mut stream) = socket.split();
    let (tx, mut rx) = mpsc::unbounded_channel::<String>();
    let (disconnect, mut disconnected) = tokio::sync::oneshot::channel();

    let (conn_id, seat_id) = {
        let mut g = host.inner.lock().unwrap();
        // A device transfer can land during the HTTP upgrade.
        let Ok((Some(seat_id), _)) = HostRuntime::resolve_seat_or_admin(&g, &token) else {
            return;
        };
        let cid = g.next_conn_id;
        g.next_conn_id += 1;
        g.peers.insert(
            cid,
            PeerHandle {
                seat_id: seat_id.clone(),
                tx: tx.clone(),
                _disconnect: disconnect,
            },
        );
        HostRuntime::send_house_state(&g, &g.peers[&cid]);
        HostRuntime::broadcast_presence(&g);
        (cid, seat_id)
    };

    let writer = tokio::spawn(async move {
        while let Some(msg) = rx.recv().await {
            if sink.send(Message::Text(msg.into())).await.is_err() {
                break;
            }
        }
    });

    loop {
        let msg = tokio::select! {
            biased;
            _ = &mut disconnected => break,
            next = stream.next() => match next {
                Some(Ok(msg)) => msg,
                _ => break,
            },
        };
        let text = match msg {
            Message::Text(t) => t.to_string(),
            Message::Binary(b) => match String::from_utf8(b.to_vec()) {
                Ok(s) => s,
                Err(_) => continue,
            },
            Message::Close(_) => break,
            _ => continue,
        };
        let Ok(client_msg) = serde_json::from_str::<ClientMessage>(&text) else {
            continue;
        };
        match client_msg {
            ClientMessage::Ping { ts } => {
                if let Ok(out) = serde_json::to_string(&ServerMessage::Pong { ts }) {
                    let _ = tx.send(out);
                }
            }
            ClientMessage::StartGame {
                game_id,
                game,
                rules,
                seat_ids,
            } => {
                let mut g = host.inner.lock().unwrap();
                if !g.peers.contains_key(&conn_id) { break; }
                if !g.house.seats.iter().any(|s| s.id == seat_id && s.active && s.role.can_manage_house()) {
                    let _ = tx.send(json!({
                        "type": "action_rejected", "code": "host_only", "message": "Only the host can deal."
                    }).to_string());
                    continue;
                }
                let body = StartGameBody {
                    game_id,
                    game,
                    rules,
                    seat_ids,
                };
                if let Err((_, message)) = start_game_locked(&host, &mut g, body) {
                    let _ = tx.send(
                        json!({
                            "type": "action_rejected", "code": "start_failed", "message": message
                        })
                        .to_string(),
                    );
                }
            }
            ClientMessage::GameAction {
                game_id,
                action_id,
                expected_version,
                action,
            } => {
                let mut g = host.inner.lock().unwrap();
                if !g.peers.contains_key(&conn_id) {
                    break;
                }
                let body = GameActionBody {
                    game_id,
                    action_id,
                    expected_version,
                    action,
                };
                if let Err((_, message)) =
                    apply_game_action_locked(&host, &mut g, seat_id.clone(), body)
                {
                    let _ = tx.send(
                        json!({
                            "type": "action_rejected", "code": "illegal_move", "message": message
                        })
                        .to_string(),
                    );
                }
            }
            ClientMessage::Signal { to_seat, payload } => {
                let g = host.inner.lock().unwrap();
                let out = serde_json::to_string(&ServerMessage::Signal {
                    from_seat: seat_id.clone(),
                    payload,
                })
                .unwrap_or_default();
                for peer in g.peers.values() {
                    if peer.seat_id == to_seat {
                        let _ = peer.tx.send(out.clone());
                    }
                }
            }
            ClientMessage::UpdateMediaState {
                audio_enabled,
                video_enabled,
                in_external_call,
            } => {
                let g = host.inner.lock().unwrap();
                let out = serde_json::to_string(&ServerMessage::Signal {
                    from_seat: seat_id.clone(),
                    payload: fch_core::SignalPayload::MediaState {
                        audio_enabled,
                        video_enabled,
                        in_external_call,
                        sharing_moment: false,
                    },
                })
                .unwrap_or_default();
                for peer in g.peers.values() {
                    if peer.seat_id != seat_id {
                        let _ = peer.tx.send(out.clone());
                    }
                }
            }
            ClientMessage::ChatNote { text } => {
                let g = host.inner.lock().unwrap();
                let from_name = g
                    .house
                    .seats
                    .iter()
                    .find(|s| s.id == seat_id)
                    .map(|s| s.name.clone())
                    .unwrap_or_else(|| "Family".into());
                let trimmed: String = text.trim().chars().take(400).collect();
                if trimmed.is_empty() {
                    continue;
                }
                let out = serde_json::to_string(&ServerMessage::ChatNote {
                    from_seat: seat_id.clone(),
                    from_name,
                    text: trimmed,
                    ts: house::now_epoch_ms(),
                })
                .unwrap_or_default();
                for peer in g.peers.values() {
                    let _ = peer.tx.send(out.clone());
                }
            }
            ClientMessage::ReportTelemetry(snap) => {
                let mut g = host.inner.lock().unwrap();
                g.last_telemetry.insert(seat_id.clone(), snap);
            }
        }
    }

    writer.abort();
    {
        let mut g = host.inner.lock().unwrap();
        g.peers.remove(&conn_id);
        HostRuntime::broadcast_presence(&g);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::{TcpListener, TcpStream};

    async fn http_request(
        addr: SocketAddr,
        method: &str,
        path: &str,
        headers: &[(&str, &str)],
        body: Option<&str>,
    ) -> (u16, String) {
        let mut stream = TcpStream::connect(addr).await.unwrap();
        let body_bytes = body.unwrap_or("").as_bytes();
        let mut req = format!("{method} {path} HTTP/1.1\r\nHost: 127.0.0.1:{}\r\nConnection: close\r\n", addr.port());
        for (k, v) in headers {
            req.push_str(&format!("{k}: {v}\r\n"));
        }
        if body.is_some() {
            req.push_str("Content-Type: application/json\r\n");
            req.push_str(&format!("Content-Length: {}\r\n", body_bytes.len()));
        }
        req.push_str("\r\n");
        stream.write_all(req.as_bytes()).await.unwrap();
        if !body_bytes.is_empty() {
            stream.write_all(body_bytes).await.unwrap();
        }
        let mut raw = Vec::new();
        stream.read_to_end(&mut raw).await.unwrap();
        let text = String::from_utf8_lossy(&raw).to_string();
        let (head, body_part) = text.split_once("\r\n\r\n").unwrap_or((&text, ""));
        let status = head
            .lines()
            .next()
            .and_then(|l| l.split_whitespace().nth(1))
            .and_then(|s| s.parse::<u16>().ok())
            .unwrap_or(0);
        (status, body_part.to_string())
    }

    async fn ws_handshake(
        addr: SocketAddr,
        path: &str,
        extra_headers: &[(&str, &str)],
    ) -> (u16, TcpStream) {
        let mut stream = TcpStream::connect(addr).await.unwrap();
        let mut req = format!(
            "GET {path} HTTP/1.1\r\n\
             Host: 127.0.0.1:{}\r\n\
             Upgrade: websocket\r\n\
             Connection: Upgrade\r\n\
             Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n\
             Sec-WebSocket-Version: 13\r\n",
            addr.port()
        );
        for (k, v) in extra_headers {
            req.push_str(&format!("{k}: {v}\r\n"));
        }
        req.push_str("\r\n");
        stream.write_all(req.as_bytes()).await.unwrap();
        let mut buf = Vec::new();
        let mut tmp = [0u8; 1024];
        loop {
            let n = stream.read(&mut tmp).await.unwrap();
            assert!(n > 0, "socket closed before HTTP response headers");
            buf.extend_from_slice(&tmp[..n]);
            if buf.windows(4).any(|w| w == b"\r\n\r\n") {
                break;
            }
        }
        let head = String::from_utf8_lossy(&buf);
        let status = head
            .lines()
            .next()
            .and_then(|l| l.split_whitespace().nth(1))
            .and_then(|s| s.parse::<u16>().ok())
            .unwrap_or(0);
        (status, stream)
    }

    #[test]
    fn pitch_deals_follow_the_seats_without_restoring_retired_options() {
        let mut saved = default_rules(GameKind::Pitch);
        saved["allow_call_joker"] = json!(true);
        saved["enable_cut_ritual"] = json!(true);
        for players in [5, 4, 6, 5] {
            for setup in [None, Some(saved.clone())] {
                let rules = rules_for_deal(GameKind::Pitch, players, setup).unwrap();
                assert_eq!(rules["call_partner"], players == 5);
                assert_eq!(rules["allow_call_joker"], false);
                assert_eq!(rules["enable_cut_ritual"], false);
                assert_eq!(rules["deal_cards"], 9);
            }
        }
        // 8 each + 6 kitty applies to 6-handed and restores 9 each for 4/5-handed.
        let mut six_kitty = default_rules(GameKind::Pitch);
        six_kitty["deal_cards"] = json!(8);
        six_kitty["six_player_teams"] = json!("2v2v2");
        assert_eq!(
            rules_for_deal(GameKind::Pitch, 6, Some(six_kitty.clone())).unwrap()["deal_cards"],
            8
        );
        assert_eq!(
            rules_for_deal(GameKind::Pitch, 5, Some(six_kitty.clone())).unwrap()["deal_cards"],
            9
        );
        // 4-point (52-card deck) always deals 6 each even with 6 seats.
        let mut four_pt = default_rules(GameKind::Pitch);
        four_pt["points_mode"] = json!("three");
        four_pt["deal_cards"] = json!(9);
        assert_eq!(
            rules_for_deal(GameKind::Pitch, 6, Some(four_pt)).unwrap()["deal_cards"],
            6
        );
    }

    fn auth(token: &str) -> HeaderMap {
        let mut headers = HeaderMap::new();
        headers.insert(
            header::AUTHORIZATION,
            format!("Bearer {token}").parse().unwrap(),
        );
        headers
    }

    async fn open_game(host: &SharedHost, token: &str, game: GameKind) -> String {
        let Json(result) = api_admin_invitation(
            State(host.clone()),
            auth(token),
            Json(house::InvitationUpdate {
                game: Some(game),
                expected_players: None,
                title: None,
            }),
        )
        .await
        .unwrap();
        result["game_id"].as_str().unwrap().to_string()
    }

    #[tokio::test]
    async fn a_new_deal_and_a_renamed_seat_leave_last_sundays_scores_intact() {
        let path = std::env::temp_dir().join(format!(
            "fch-history-{}.fchhouse",
            house::random_token_hex(8)
        ));
        let open = || {
            HostRuntime::open(HostConfig {
                house_path: path.clone(),
                host_name: "Jo".into(),
                ..HostConfig::default()
            })
            .unwrap()
        };
        let host = open();
        let token = host.house_summary().3;
        let game_id = open_game(&host, &token, GameKind::RollingGreen).await;
        let code = host.house_summary().4;
        let Json(guest) = api_join(
            State(host.clone()),
            Json(JoinBody {
                playing: Some(true),
                code,
                guest_name: "Sam".into(),
            }),
        )
        .await
        .unwrap();
        let sam = guest["seat"]["id"].as_str().unwrap();
        let jo = host
            .inner
            .lock()
            .unwrap()
            .house
            .host_seat()
            .unwrap()
            .id
            .clone();
        let rules = default_rules(GameKind::RollingGreen);
        let _ = api_game_start(
            State(host.clone()),
            auth(&token),
            Json(StartGameBody {
                game_id: game_id.clone(),
                game: GameKind::RollingGreen,
                seat_ids: Some(vec![sam.into(), jo.clone()]),
                rules: Some(rules),
            }),
        )
        .await
        .unwrap();
        for action in [
            json!({"action": "quick_wash"}),
            json!({"action": "start_deal"}),
            json!({"action": "end_round", "round_scores": {(sam): 26, (jo.clone()): 8}}),
            json!({"action": "finish_session"}),
        ] {
            let _ = api_game_action(
                State(host.clone()),
                auth(&token),
                Json(GameActionBody {
                    game_id: game_id.clone(),
                    action_id: None,
                    expected_version: None,
                    action,
                }),
            )
            .await
            .unwrap();
        }
        let host = open();
        let Json(final_state) = api_house(State(host.clone()), auth(&token)).await.unwrap();
        assert!(final_state["game_id"].is_null());
        assert!(final_state["invite_url"].is_null());
        assert!(final_state["invitation"].is_null());
        assert_eq!(final_state["active_game"]["finished"], true);
        assert_eq!(final_state["playing_seat_ids"], json!([]));

        let _ = api_seat_name(
            State(host.clone()),
            auth(&token),
            Json(SeatName {
                name: "Josephine".into(),
            }),
        )
        .await
        .unwrap();
        let id = open_game(&host, &token, GameKind::Tiles).await;
        let Json(forming) = api_house(State(host.clone()), auth(&token)).await.unwrap();
        assert!(forming["active_game"].is_null());
        assert_eq!(forming["playing_seat_ids"], json!([jo]));
        let _ = api_game_join(
            State(host.clone()),
            auth(guest["seat"]["session_token"].as_str().unwrap()),
            Json(GameJoinBody {
                game_id: id.clone(),
                playing: true,
            }),
        )
        .await
        .unwrap();
        let _ = api_game_start(
            State(host),
            auth(&token),
            Json(StartGameBody {
                game_id: id,
                game: GameKind::Tiles,
                seat_ids: None,
                rules: None,
            }),
        )
        .await
        .unwrap();
        let Json(next) = api_house(State(open()), auth(&token)).await.unwrap();
        assert_eq!(next["active_game"]["kind"], "tiles");
        assert_eq!(next["seats"][0]["name"], "Josephine");
        assert_eq!(next["history"].as_array().unwrap().len(), 1);
        assert_eq!(
            next["history"][0]["results"],
            json!([
                {"names": ["Sam"], "score": 26, "won": false},
                {"names": ["Jo"], "score": 8, "won": true},
            ])
        );
        let _ = std::fs::remove_file(path);
    }

    #[tokio::test]
    async fn an_invitation_follows_the_saved_plan_then_the_actual_deal() {
        let path = std::env::temp_dir().join(format!(
            "fch-invitation-{}.fchhouse",
            house::random_token_hex(8)
        ));
        let open = || {
            HostRuntime::open(HostConfig {
                house_path: path.clone(),
                house_name: "A private house".into(),
                ..HostConfig::default()
            })
            .unwrap()
        };
        let host = open();
        let token = host.house_summary().3;
        let Json(first) = api_house(State(host.clone()), auth(&token)).await.unwrap();
        assert!(first["game_id"].is_null());
        assert!(first["invite_url"].is_null());
        assert!(first["invitation"].is_null());
        let plan = |count| {
            Json(house::InvitationUpdate {
                game: Some(GameKind::Pitch),
                expected_players: Some(count),
                title: Some("  Sunday Pitch  ".into()),
            })
        };
        assert_eq!(
            api_admin_invitation(State(host.clone()), HeaderMap::new(), plan(5))
                .await
                .unwrap_err(),
            StatusCode::UNAUTHORIZED
        );
        assert_eq!(
            api_admin_invitation(State(host.clone()), auth(&token), plan(9))
                .await
                .unwrap_err(),
            StatusCode::BAD_REQUEST
        );
        let Json(saved) = api_admin_invitation(State(host.clone()), auth(&token), plan(5))
            .await
            .unwrap();
        let code = host.house_summary().4;
        let check = || {
            Query(CodeQuery {
                code: Some(code.clone()),
            })
        };
        assert_eq!(saved["invitation"]["game_id"], saved["game_id"]);
        assert_eq!(saved["invitation"]["title"], "Sunday Pitch");
        assert_eq!(saved["invitation"]["expected_players"], 5);
        assert_eq!(saved["invitation"]["rules"]["call_partner"], true);
        assert_eq!(saved["invitation"]["in_progress"], false);
        let _ = api_admin_save_rules(
            State(host.clone()),
            auth(&token),
            Path(GameKind::Pitch),
            Json(json!({"target_score": 42, "seed": 7, "extra": "private"})),
        )
        .await
        .unwrap();
        let host = open();
        let Json(details) = api_invite_info(State(host.clone()), check()).await;
        let planned = &details["invitation"];
        assert_eq!(planned["rules"]["target_score"], 42);
        assert!(planned["rules"].get("seed").is_none());
        assert!(planned["rules"].get("extra").is_none());
        assert_eq!(host.inner.lock().unwrap().house.invites[0].uses, 0);

        let mut last = None;
        for name in ["Jo", "May", "Frank"] {
            let Json(arrival) = api_join(
                State(host.clone()),
                Json(JoinBody {
                    playing: Some(true),
                    code: code.clone(),
                    guest_name: name.into(),
                }),
            )
            .await
            .unwrap();
            last = arrival["seat"]["session_token"].as_str().map(String::from);
        }
        let id = saved["game_id"].as_str().unwrap();
        let _ = api_game_start(
            State(host.clone()),
            auth(&token),
            Json(StartGameBody {
                game_id: id.into(),
                game: GameKind::Pitch,
                rules: None,
                seat_ids: None,
            }),
        )
        .await
        .unwrap();
        let _ = api_admin_save_rules(
            State(host.clone()),
            auth(&token),
            Path(GameKind::Pitch),
            Json(json!({"target_score": 52})),
        )
        .await
        .unwrap();
        let Json(live) = api_invite_info(State(open()), check()).await;
        assert_eq!(live["invitation"]["in_progress"], true);
        assert_eq!(live["invitation"]["expected_players"], 4);
        assert_eq!(live["invitation"]["rules"]["call_partner"], false);
        assert_eq!(live["invitation"]["rules"]["target_score"], 42);
        for secret in [&token, &code, "seed", "seat_", "Frank", "scores", "hand\":"] {
            assert!(!live.to_string().contains(secret));
        }
        let err = api_game_start(
            State(host.clone()),
            auth(&token),
            Json(StartGameBody {
                game_id: id.into(),
                game: GameKind::Tiles,
                rules: None,
                seat_ids: None,
            }),
        )
        .await
        .unwrap_err();
        assert_eq!(err.0, StatusCode::CONFLICT);
        assert_eq!(
            api_admin_invitation(State(host.clone()), auth(&token), plan(5))
                .await
                .unwrap_err(),
            StatusCode::CONFLICT
        );
        let _ = api_game_end(
            State(host.clone()),
            auth(&token),
            Json(EndGameBody { game_id: id.into() }),
        )
        .await
        .unwrap();
        let Json(ended) = api_house(State(open()), auth(&token)).await.unwrap();
        assert!(ended["active_game"].is_null());
        assert!(ended["game_id"].is_null());
        assert_eq!(ended["history"], json!([]));

        let new_id = open_game(&host, &token, GameKind::Tiles).await;
        let Json(old_link) = api_invite_info(State(open()), check()).await;
        assert_eq!(old_link["usable"], false);
        let _ = api_game_join(
            State(host.clone()),
            auth(&last.unwrap()),
            Json(GameJoinBody {
                game_id: new_id.clone(),
                playing: true,
            }),
        )
        .await
        .unwrap();
        let _ = api_game_start(
            State(host.clone()),
            auth(&token),
            Json(StartGameBody {
                game_id: new_id,
                game: GameKind::Tiles,
                rules: Some(json!({"allow_custom_house_words":["private"]})),
                seat_ids: None,
            }),
        )
        .await
        .unwrap();
        let current = host.house_summary().4;
        let check_tiles = || {
            Query(CodeQuery {
                code: Some(current.clone()),
            })
        };
        let Json(switched) = api_invite_info(State(open()), check_tiles()).await;
        assert_eq!(switched["invitation"]["game"], "tiles");
        assert!(switched["invitation"]["title"].is_null());
        assert!(
            switched["invitation"]["rules"]
                .get("allow_custom_house_words")
                .is_none()
        );
        let _ = api_admin_reset_invites(State(host.clone()), auth(&token))
            .await
            .unwrap();
        let Json(replaced) = api_invite_info(State(host), check_tiles()).await;
        assert_eq!(replaced["usable"], false);
        assert_eq!(replaced["house_name"], "");
        assert!(replaced["invitation"].is_null());
        let _ = std::fs::remove_file(path);
    }

    #[tokio::test]
    async fn setting_the_door_guard_preserves_links_and_transfers_private_seats() {
        let path =
            std::env::temp_dir().join(format!("fch-door-{}.fchhouse", house::random_token_hex(8)));
        let host = HostRuntime::open(HostConfig {
            house_path: path.clone(),
            ..HostConfig::default()
        })
        .unwrap();
        let token = host.house_summary().3;
        let game_id = open_game(&host, &token, GameKind::Cribbage).await;
        let code = host.house_summary().4;
        let _ = api_admin_admission(
            State(host.clone()),
            auth(&token),
            Json(AdmissionSetting {
                require_host_admission: true,
            }),
        )
        .await
        .unwrap();
        let Json(knock) = api_join(
            State(host.clone()),
            Json(JoinBody {
                playing: Some(true),
                code,
                guest_name: "Jo".into(),
            }),
        )
        .await
        .unwrap();
        assert_eq!(knock["outcome"], "pending");
        let claim = || {
            Query(AdmissionQuery {
                id: knock["admission_id"].as_str().unwrap().into(),
                claim: knock["claim_token"].as_str().unwrap().into(),
            })
        };
        let Json(admitted) =
            api_admin_admit(State(host.clone()), auth(&token), Path(claim().id.clone()))
                .await
                .unwrap();
        let Json(seat) = api_admission(State(host.clone()), claim()).await.unwrap();
        let guest = auth(seat["session_token"].as_str().unwrap());
        let Json(renamed) = api_seat_name(
            State(host.clone()),
            guest.clone(),
            Json(SeatName {
                name: " Jo Lee ".into(),
            }),
        )
        .await
        .unwrap();
        assert_eq!(renamed["name"], "Jo Lee");
        let Json(clamped) = api_seat_name(
            State(host.clone()),
            guest.clone(),
            Json(SeatName {
                name: "Grandma Margaret Rose".into(),
            }),
        )
        .await
        .unwrap();
        let clamped_name = clamped["name"].as_str().unwrap();
        assert_eq!(clamped_name, fch_core::sanitize_player_name("Grandma Margaret Rose"));
        assert!(clamped_name.chars().count() < 16);
        assert!(fch_core::player_name_em_width(clamped_name) <= fch_core::PLAYER_NAME_BACKEND_MAX_EM + 1e-6);
        let Json(edge) = api_seat_name(
            State(host.clone()),
            guest.clone(),
            Json(SeatName {
                name: "Bredenstein".into(),
            }),
        )
        .await
        .unwrap();
        assert_eq!(edge["name"], "Bredenstein");
        let Json(restored) = api_seat_name(
            State(host.clone()),
            guest.clone(),
            Json(SeatName {
                name: "Jo Lee".into(),
            }),
        )
        .await
        .unwrap();
        assert_eq!(restored["name"], "Jo Lee");
        let (error, _) = api_game_start(
            State(host.clone()),
            guest.clone(),
            Json(StartGameBody {
                game_id,
                game: GameKind::Cribbage,
                seat_ids: None,
                rules: None,
            }),
        )
        .await
        .unwrap_err();
        assert_eq!(error, StatusCode::FORBIDDEN);

        let Json(moved) = api_admin_takeover(
            State(host.clone()),
            auth(&token),
            Path(admitted["seat_id"].as_str().unwrap().into()),
        )
        .await
        .unwrap();
        assert_eq!(moved["seat"]["name"], "Jo Lee");
        assert_eq!(
            api_house(State(host.clone()), guest).await.unwrap_err(),
            StatusCode::UNAUTHORIZED
        );
        assert_eq!(
            api_admission(State(host.clone()), claim())
                .await
                .unwrap_err(),
            StatusCode::NOT_FOUND
        );
        let Json(reset) = api_admin_reset_invites(State(host), auth(&token))
            .await
            .unwrap();
        assert_eq!(reset["invite"]["require_host_admission"], true);
        let _ = std::fs::remove_file(path);
    }

    #[tokio::test]
    async fn status_alias_reports_live_presence_active_game_and_ws_auth() {
        let tmp_path = std::env::temp_dir().join(format!(
            "fch-host-status-{}.fchhouse",
            house::random_token_hex(8)
        ));
        let runtime = HostRuntime::open(HostConfig {
            house_path: tmp_path.clone(),
            house_name: "Sunday Table".to_string(),
            host_name: "Grandpa".to_string(),
            ..HostConfig::default()
        })
        .unwrap();
        let (house_id, _, _, host_token, _) = runtime.house_summary();
        let game_id = open_game(&runtime, &host_token, GameKind::Cribbage).await;
        let invite_code = runtime.house_summary().4;

        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let app = router(runtime).into_make_service_with_connect_info::<SocketAddr>();
        let server = tokio::spawn(async move {
            let _ = axum::serve(listener, app).await;
        });

        // 1. Both /status and /api/status return identical rich JSON with backwards-compatible fields.
        let (st1, body1) = http_request(addr, "GET", "/status", &[], None).await;
        let (st2, body2) = http_request(addr, "GET", "/api/status", &[], None).await;
        assert_eq!(st1, 200);
        assert_eq!(st2, 200);
        let v1: Value = serde_json::from_str(&body1).unwrap();
        let v2: Value = serde_json::from_str(&body2).unwrap();
        assert_eq!(v1, v2);
        assert_eq!(v1["ok"], true);
        assert_eq!(v1["online"], true);
        assert_eq!(v1["service"], "family-card-house");
        assert_eq!(v1["house_id"], house_id);
        assert_eq!(v1["house_name"], "Sunday Table");
        assert_eq!(v1["seats"], 1);
        assert!(v1["active_game"].is_null());
        assert_eq!(v1["seated_names"], json!([]));

        // 2. Join May and Frank via POST /api/join.
        let (jst, jbody) = http_request(
            addr,
            "POST",
            "/api/join",
            &[],
            Some(&json!({"code": invite_code, "guest_name": "May"}).to_string()),
        )
        .await;
        assert_eq!(jst, 200);
        let may_token = serde_json::from_str::<Value>(&jbody).unwrap()["seat"]["session_token"]
            .as_str()
            .unwrap()
            .to_string();

        let (jst2, jbody2) = http_request(
            addr,
            "POST",
            "/api/join",
            &[],
            Some(&json!({"code": invite_code, "guest_name": "Frank"}).to_string()),
        )
        .await;
        assert_eq!(jst2, 200);
        let frank_token = serde_json::from_str::<Value>(&jbody2).unwrap()["seat"]["session_token"]
            .as_str()
            .unwrap()
            .to_string();

        // 3. Unauthorized /ws upgrade fails with 401; valid ?token= and Bearer header both succeed.
        let (bad_ws, _) = ws_handshake(addr, "/ws", &[]).await;
        assert_eq!(bad_ws, 401);

        let (ws_grandpa_1, _sock_g1) =
            ws_handshake(addr, &format!("/ws?token={host_token}"), &[]).await;
        assert_eq!(ws_grandpa_1, 101);
        let (ws_grandpa_2, _sock_g2) =
            ws_handshake(addr, "/ws", &[("Authorization", &format!("Bearer {host_token}"))]).await;
        assert_eq!(ws_grandpa_2, 101);
        let (ws_may, sock_may) =
            ws_handshake(addr, &format!("/ws?token={may_token}"), &[]).await;
        assert_eq!(ws_may, 101);
        let (ws_frank, _sock_frank) =
            ws_handshake(addr, &format!("/ws?token={frank_token}"), &[]).await;
        assert_eq!(ws_frank, 101);

        // Give handle_ws tasks a brief moment to register peers.
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;

        let (_, live_body) = http_request(addr, "GET", "/status", &[], None).await;
        let live: Value = serde_json::from_str(&live_body).unwrap();
        assert_eq!(live["online"], true);
        assert_eq!(live["seats"], 3);
        // Deduplicated and in table order: Grandpa, May, Frank.
        assert_eq!(live["seated_names"], json!(["Grandpa", "May", "Frank"]));

        // 4. Start a game and confirm active_game appears in /status.
        let (gst, _) = http_request(
            addr,
            "POST",
            "/api/game/start",
            &[("Authorization", &format!("Bearer {host_token}"))],
            Some(&json!({"game": "cribbage", "game_id": game_id}).to_string()),
        )
        .await;
        assert_eq!(gst, 200);
        let (_, game_body) = http_request(addr, "GET", "/status", &[], None).await;
        let game_status: Value = serde_json::from_str(&game_body).unwrap();
        assert_eq!(game_status["active_game"], "cribbage");

        // 5. Disconnecting May removes her from seated_names.
        drop(sock_may);
        tokio::time::sleep(std::time::Duration::from_millis(80)).await;
        let (_, after_drop_body) = http_request(addr, "GET", "/status", &[], None).await;
        let after_drop: Value = serde_json::from_str(&after_drop_body).unwrap();
        assert_eq!(after_drop["seated_names"], json!(["Grandpa", "Frank"]));

        // 6. Bootstrap remains strictly forbidden whenever forwarded from relay.
        let (boot_fwd_st, _) = http_request(
            addr,
            "GET",
            "/api/bootstrap",
            &[("X-Forwarded-For", "relay")],
            None,
        )
        .await;
        assert_eq!(boot_fwd_st, 403);

        server.abort();
        let _ = std::fs::remove_file(&tmp_path);
    }

    #[tokio::test]
    async fn bootstrap_rejects_lookalike_localhost_host_headers() {
        let tmp_path = std::env::temp_dir().join(format!(
            "fch-host-boot-{}.fchhouse",
            house::random_token_hex(8)
        ));
        let runtime = HostRuntime::open(HostConfig {
            house_path: tmp_path.clone(),
            ..HostConfig::default()
        })
        .unwrap();

        for allowed_host in [
            "localhost",
            "localhost:8080",
            "127.0.0.1",
            "127.0.0.1:8080",
            "[::1]",
            "[::1]:8080",
        ] {
            let mut headers = HeaderMap::new();
            headers.insert(header::HOST, allowed_host.parse().unwrap());
            let res = api_bootstrap(State(runtime.clone()), headers, OptionalPeerAddr(None)).await;
            assert!(res.is_ok(), "expected Host `{allowed_host}` to pass bootstrap");
        }

        for rejected_host in [
            "localhost.evil.com",
            "localhost.evil.com:8080",
            "127.0.0.1.evil.com",
            "[::1].evil.com",
            "example.com",
        ] {
            let mut headers = HeaderMap::new();
            headers.insert(header::HOST, rejected_host.parse().unwrap());
            let err = api_bootstrap(State(runtime.clone()), headers, OptionalPeerAddr(None))
                .await
                .unwrap_err();
            assert_eq!(
                err,
                StatusCode::FORBIDDEN,
                "expected Host `{rejected_host}` to be rejected"
            );
        }

        let _ = std::fs::remove_file(&tmp_path);
    }

    #[tokio::test]
    async fn importing_different_house_clears_stale_relay_public_base_url() {
        let path_a = std::env::temp_dir().join(format!(
            "fch-import-a-{}.fchhouse",
            house::random_token_hex(8)
        ));
        let path_b = std::env::temp_dir().join(format!(
            "fch-import-b-{}.fchhouse",
            house::random_token_hex(8)
        ));

        let host_a = HostRuntime::open(HostConfig {
            house_path: path_a.clone(),
            house_name: "House A".into(),
            host_name: "Alice".into(),
            ..HostConfig::default()
        })
        .unwrap();
        let (id_a, _, _, token_a, _) = host_a.house_summary();
        let old_relay_url = format!("https://relay.familycardhouse.com/join/{id_a}");
        host_a.set_network_state(
            ConnectionMode::AssistedRelay,
            Some(old_relay_url.clone()),
            "Connected via relay.".into(),
            None,
        );
        let _ = open_game(&host_a, &token_a, GameKind::Pitch).await;

        // Re-importing the SAME house preserves its active relay URL.
        let same_bundle = host_a.inner.lock().unwrap().house.export_bundle(false).unwrap();
        let _ = api_admin_import(State(host_a.clone()), auth(&token_a), Json(same_bundle))
            .await
            .unwrap();
        assert_eq!(
            host_a.inner.lock().unwrap().public_base_url.as_deref(),
            Some(old_relay_url.as_str())
        );

        // Importing a DIFFERENT house (new house ID & relay auth) clears the stale relay URL.
        let host_b = HostRuntime::open(HostConfig {
            house_path: path_b.clone(),
            house_name: "House B".into(),
            host_name: "Bob".into(),
            ..HostConfig::default()
        })
        .unwrap();
        let (_, _, _, token_b, _) = host_b.house_summary();
        let _ = open_game(&host_b, &token_b, GameKind::Pitch).await;
        let bundle_b = host_b.inner.lock().unwrap().house.export_bundle(false).unwrap();

        let _ = api_admin_import(State(host_a.clone()), auth(&token_a), Json(bundle_b))
            .await
            .unwrap();

        {
            let g = host_a.inner.lock().unwrap();
            assert_eq!(g.public_base_url, None);
            assert_eq!(g.connection_mode, ConnectionMode::LanLocal);
        }

        let mut headers = auth(&token_b);
        headers.insert(header::HOST, "127.0.0.1:41234".parse().unwrap());
        let Json(state) = api_house(State(host_a), headers).await.unwrap();
        let invite_url = state["invite_url"].as_str().unwrap();
        assert!(
            invite_url.starts_with("http://127.0.0.1:41234/join/"),
            "expected local fallback invite URL, got {invite_url}"
        );
        assert!(!invite_url.contains(&id_a));

        let _ = std::fs::remove_file(&path_a);
        let _ = std::fs::remove_file(&path_b);
    }
}
