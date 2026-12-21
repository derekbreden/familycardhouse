//! Shared WebSocket & signaling protocol between host and web/mobile clients.

use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::engine::{GameKind, SeatView};
use crate::house::{InvitationPlan, PublicSeat, SeatId};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ConnectionMode {
    DirectHttps,
    LanLocal,
    AssistedRelay,
    ManagedCloud,
    OfflineLoopback,
}

/// WebRTC peer signaling payloads relayed through the house room.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(tag = "signal", rename_all = "snake_case")]
pub enum SignalPayload {
    Offer { sdp: String },
    Answer { sdp: String },
    IceCandidate { candidate: Value },
    MediaState {
        audio_enabled: bool,
        video_enabled: bool,
        in_external_call: bool,
        sharing_moment: bool,
    },
}

/// Privacy-safe local telemetry counters (bytes & route only; never media/hands).
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct TelemetrySnapshot {
    pub direct_video_streams: u32,
    pub relayed_video_streams: u32,
    pub estimated_tx_kbps: f32,
    pub estimated_rx_kbps: f32,
    pub relayed_bytes_session: u64,
    pub direct_bytes_session: u64,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum ClientMessage {
    Ping { ts: u64 },
    StartGame {
        #[serde(default)]
        game_id: String,
        game: GameKind,
        #[serde(default)]
        rules: Option<Value>,
        #[serde(default)]
        seat_ids: Option<Vec<SeatId>>,
    },
    GameAction {
        #[serde(default)]
        game_id: String,
        action_id: Option<String>,
        expected_version: Option<u64>,
        action: Value,
    },
    Signal {
        to_seat: SeatId,
        payload: SignalPayload,
    },
    UpdateMediaState {
        audio_enabled: bool,
        video_enabled: bool,
        in_external_call: bool,
    },
    ChatNote { text: String },
    ReportTelemetry(TelemetrySnapshot),
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum ServerMessage {
    Pong { ts: u64 },
    HouseState {
        house_id: String,
        house_name: String,
        your_seat_id: Option<SeatId>,
        connection_mode: ConnectionMode,
        seats: Vec<PublicSeat>,
        online_seat_ids: Vec<SeatId>,
        default_game: GameKind,
        game_id: Option<String>,
        playing_seat_ids: Vec<SeatId>,
        invitation_plan: Option<InvitationPlan>,
        invitation: Option<Value>,
        saved_rules: std::collections::BTreeMap<GameKind, Value>,
        active_game: Option<SeatView>,
        ice_servers: Vec<Value>,
    },
    GameView(SeatView),
    ActionRejected {
        code: String,
        message: String,
    },
    Signal {
        from_seat: SeatId,
        payload: SignalPayload,
    },
    PeerPresence {
        online_seat_ids: Vec<SeatId>,
    },
    ChatNote {
        from_seat: SeatId,
        from_name: String,
        text: String,
        ts: u64,
    },
}
