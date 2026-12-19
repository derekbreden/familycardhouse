//! All six authoritative game engines for Family Card House:
//! Pitch, Tiles, Nerts, Rolling Green Shuffle, Cribbage, and Bridge.

pub mod bridge;
pub mod cribbage;
pub mod nerts;
pub mod pitch;
pub mod rolling_green;
pub mod tiles;

use fch_core::{ActionError, GameEngine, GameKind, GameMetadata, SeatId};
use serde_json::Value;

pub fn catalog() -> Vec<GameMetadata> {
    vec![
        GameMetadata {
            kind: GameKind::Pitch,
            name: "Pitch".to_string(),
            tagline: "Five-handed 13-point 54-card Pitch (plus 4/6-player and 10/3-point rules)."
                .to_string(),
            min_players: 4,
            max_players: 6,
            realtime: false,
        },
        GameMetadata {
            kind: GameKind::Tiles,
            name: "Tiles".to_string(),
            tagline: "Crossword tile game with free challenges, shared dictionary lookup, and optional extra Q/Z/X tiles."
                .to_string(),
            min_players: 2,
            max_players: 4,
            realtime: false,
        },
        GameMetadata {
            kind: GameKind::Nerts,
            name: "Nerts".to_string(),
            tagline: "Real-time multiplayer solitaire — own deck per player, shared Ace rivers."
                .to_string(),
            min_players: 2,
            max_players: 8,
            realtime: true,
        },
        GameMetadata {
            kind: GameKind::RollingGreen,
            name: "Rolling Green Shuffle".to_string(),
            tagline: "Four or more decks face down in a circle — push the wash together between hands."
                .to_string(),
            min_players: 2,
            max_players: 8,
            realtime: true,
        },
        GameMetadata {
            kind: GameKind::Cribbage,
            name: "Cribbage".to_string(),
            tagline: "Cut, discard to the crib, peg around a phone-readable track, count aloud or verify."
                .to_string(),
            min_players: 2,
            max_players: 4,
            realtime: false,
        },
        GameMetadata {
            kind: GameKind::Bridge,
            name: "Bridge".to_string(),
            tagline: "Four-player partnerships with auction, exposed dummy, and Rubber or Chicago scoring."
                .to_string(),
            min_players: 4,
            max_players: 4,
            realtime: false,
        },
    ]
}

pub fn default_rules(kind: GameKind) -> Value {
    match kind {
        GameKind::Pitch => pitch::default_rules(),
        GameKind::Tiles => tiles::default_rules(),
        GameKind::Nerts => nerts::default_rules(),
        GameKind::RollingGreen => rolling_green::default_rules(),
        GameKind::Cribbage => cribbage::default_rules(),
        GameKind::Bridge => bridge::default_rules(),
    }
}

pub fn create_game(
    kind: GameKind,
    seats: Vec<SeatId>,
    rules: Option<Value>,
) -> Result<Box<dyn GameEngine>, ActionError> {
    let rules = rules.unwrap_or_else(|| default_rules(kind));
    match kind {
        GameKind::Pitch => pitch::create(seats, rules),
        GameKind::Tiles => tiles::create(seats, rules),
        GameKind::Nerts => nerts::create(seats, rules),
        GameKind::RollingGreen => rolling_green::create(seats, rules),
        GameKind::Cribbage => cribbage::create(seats, rules),
        GameKind::Bridge => bridge::create(seats, rules),
    }
}

pub fn restore_game(kind: GameKind, snapshot: Value) -> Result<Box<dyn GameEngine>, ActionError> {
    match kind {
        GameKind::Pitch => pitch::restore(snapshot),
        GameKind::Tiles => tiles::restore(snapshot),
        GameKind::Nerts => nerts::restore(snapshot),
        GameKind::RollingGreen => rolling_green::restore(snapshot),
        GameKind::Cribbage => cribbage::restore(snapshot),
        GameKind::Bridge => bridge::restore(snapshot),
    }
}
