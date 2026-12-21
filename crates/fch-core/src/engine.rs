//! Unified GameEngine trait supporting both turn-based and simultaneous real-time games.

use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::BTreeMap;

use crate::house::SeatId;

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum GameKind {
    Pitch,
    Tiles,
    Nerts,
    RollingGreen,
    Cribbage,
    Bridge,
}

impl GameKind {
    pub const ALL: [GameKind; 6] = [
        GameKind::Pitch,
        GameKind::Tiles,
        GameKind::Nerts,
        GameKind::RollingGreen,
        GameKind::Cribbage,
        GameKind::Bridge,
    ];

    pub fn display_name(self) -> &'static str {
        match self {
            GameKind::Pitch => "Pitch",
            GameKind::Tiles => "Tiles",
            GameKind::Nerts => "Nerts",
            GameKind::RollingGreen => "Rolling Green Shuffle",
            GameKind::Cribbage => "Cribbage",
            GameKind::Bridge => "Bridge",
        }
    }

    pub fn slug(self) -> &'static str {
        match self {
            GameKind::Pitch => "pitch",
            GameKind::Tiles => "tiles",
            GameKind::Nerts => "nerts",
            GameKind::RollingGreen => "rolling_green",
            GameKind::Cribbage => "cribbage",
            GameKind::Bridge => "bridge",
        }
    }

    pub fn min_players(self) -> usize {
        match self {
            GameKind::Pitch => 4,
            GameKind::Tiles => 2,
            GameKind::Nerts => 2,
            GameKind::RollingGreen => 2,
            GameKind::Cribbage => 2,
            GameKind::Bridge => 4,
        }
    }

    pub fn max_players(self) -> usize {
        match self {
            GameKind::Pitch => 6,
            GameKind::Tiles => 4,
            GameKind::Nerts => 8,
            GameKind::RollingGreen => 8,
            GameKind::Cribbage => 4,
            GameKind::Bridge => 4,
        }
    }

    pub fn is_realtime(self) -> bool {
        matches!(self, GameKind::Nerts | GameKind::RollingGreen)
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct GameMetadata {
    pub kind: GameKind,
    pub name: String,
    pub tagline: String,
    pub min_players: usize,
    pub max_players: usize,
    pub realtime: bool,
}

/// Arbitrary per-game house rules saved inside a House bundle.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct GameRulesConfig {
    pub kind: Option<GameKind>,
    pub settings: Value,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "code", content = "message", rename_all = "snake_case")]
pub enum ActionError {
    StaleVersion(String),
    NotYourTurn(String),
    Unauthorized(String),
    IllegalMove(String),
    InvalidPayload(String),
    GameOver(String),
}

impl std::fmt::Display for ActionError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::StaleVersion(m)
            | Self::NotYourTurn(m)
            | Self::Unauthorized(m)
            | Self::IllegalMove(m)
            | Self::InvalidPayload(m)
            | Self::GameOver(m) => write!(f, "{m}"),
        }
    }
}

impl std::error::Error for ActionError {}

/// Strictly filtered view delivered to one seat (or spectator when `seat` is None).
/// Hidden hands, racks, and undealt decks MUST NEVER appear in another seat's view.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct SeatView {
    pub kind: GameKind,
    pub version: u64,
    pub seat: Option<SeatId>,
    pub phase: String,
    pub active_seats: Vec<SeatId>,
    pub finished: bool,
    pub scores: BTreeMap<String, i32>,
    pub state: Value,
    pub legal_actions: Value,
    pub summary: String,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ActionResult {
    pub version: u64,
    pub event: String,
    pub finished: bool,
    pub final_scores: Option<BTreeMap<String, i32>>,
}

/// A player or permanent partnership sharing one line on the final score sheet.
pub struct ScoringSide<'a> {
    pub seats: Vec<&'a SeatId>,
    pub score: i32,
    pub won: Option<bool>,
}

/// Authoritative server-side game instance.
///
/// Every implementation must:
/// - Reject illegal actions atomically (state unchanged on error).
/// - Preserve card/tile conservation across all zones.
/// - Never leak another seat's private hand/rack/undealt deck in `view_for`.
/// - Support full serialization (`snapshot`) and recovery across restarts/sleep.
pub trait GameEngine: Send + Sync {
    fn kind(&self) -> GameKind;
    fn version(&self) -> u64;
    fn seats(&self) -> &[SeatId];
    fn is_finished(&self) -> bool;

    /// Only the game knows who could win. In Pitch a defender can finish ahead.
    fn standings(&self) -> Vec<ScoringSide<'_>> {
        Vec::new()
    }

    /// Apply a player action. For real-time games (`Nerts`, `RollingGreen`),
    /// `expected_version` may be `None` so concurrent plays arbitrate cleanly.
    fn apply_action(
        &mut self,
        seat: SeatId,
        expected_version: Option<u64>,
        action: Value,
    ) -> Result<ActionResult, ActionError>;

    /// Build a strictly seat-filtered view. `None` returns a spectator view
    /// containing zero hidden cards or racks.
    fn view_for(&self, seat: Option<SeatId>) -> SeatView;

    /// Full authoritative snapshot for durable local persistence / migration.
    fn snapshot(&self) -> Value;
}
