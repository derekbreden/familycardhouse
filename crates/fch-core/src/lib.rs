//! Core domain model for Family Card House.
//!
//! Separates durable house state (saved rules, seats, match history, portable
//! backup/hand-down bundles) from ephemeral invites, personal player display
//! preferences, and active game state.

pub mod cards;
pub mod engine;
pub mod house;
pub mod prefs;
pub mod protocol;

pub use cards::{Card, CardId, DeckSpec, JokerKind, Rank, Suit, Tile, TileId};
pub use engine::{
    ActionError, ActionResult, GameEngine, GameKind, GameMetadata, GameRulesConfig, SeatView,
};
pub use house::{
    player_name_em_width, sanitize_player_name, AdmissionRequest, AdmissionStatus, ExportBundle,
    House, HouseError, HouseRole, HouseStore, InviteLink, JoinOutcome, MatchRecord, Seat, SeatId,
    MAX_PLAYER_NAME_LEN, PLAYER_NAME_BACKEND_MAX_EM, PLAYER_NAME_MAX_EM, PLAYER_NAME_TIER1_MAX_EM,
};
pub use prefs::{CardSortPref, Handedness, IndexSize, PersonalPrefs, VideoLayoutPref};
pub use protocol::{ClientMessage, ConnectionMode, ServerMessage, SignalPayload, TelemetrySnapshot};
