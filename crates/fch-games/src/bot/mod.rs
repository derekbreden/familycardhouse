//! Single authoritative, deterministic, family-safe Solo AI engine for all six
//! Family Card House games (Pitch, Bridge, Cribbage, Nerts, Rolling Green Shuffle,
//! and Tiles).
//!
//! Every bot decision reads ONLY the acting seat's strictly seat-filtered
//! [`SeatView`] (plus optional per-session [`BotMemory`] for stateful Nerts
//! idle-flip / anti-bounce tracking and Tiles exchange-streak capping). Zero
//! private cards from other seats are ever inspected and zero global mutable
//! state is used.

mod bridge;
mod cribbage;
mod nerts;
mod pitch;
mod rolling_green;
mod tiles;

#[cfg(test)]
mod tests;

use fch_core::cards::CardFace;
use fch_core::{Card, CardId, GameEngine, GameKind, SeatView};
use serde::Deserialize;
use serde_json::Value;
use std::collections::HashMap;

/// Per-session bot memory for stateful table tracking (Nerts idle-flip /
/// work-column anti-bounce and Tiles consecutive-exchange capping).
///
/// Always scoped to a single table session — never stored in global static
/// mutable state.
#[derive(Default, Debug, Clone)]
pub struct BotMemory {
    pub(crate) nerts: HashMap<String, nerts::NertsSeatMemory>,
    pub(crate) tiles_exchange_streak: HashMap<String, (u64, u32)>,
}

impl BotMemory {
    pub fn new() -> Self {
        Self::default()
    }

    /// Clear all per-seat bot state (call when dealing a fresh match or replaying).
    pub fn reset(&mut self) {
        self.nerts.clear();
        self.tiles_exchange_streak.clear();
    }
}

/// Choose a legal, deterministic AI action for the seat represented by `view`.
///
/// Returns `None` when the game is finished or no legal/productive action is
/// available for the viewing seat.
pub fn choose_action(kind: GameKind, view: &SeatView, memory: &mut BotMemory) -> Option<Value> {
    if view.finished {
        return None;
    }
    match kind {
        GameKind::Pitch => pitch::choose(view),
        GameKind::Bridge => bridge::choose(view),
        GameKind::Cribbage => cribbage::choose(view),
        GameKind::Nerts => nerts::choose(view, memory),
        GameKind::RollingGreen => rolling_green::choose(view),
        GameKind::Tiles => tiles::choose(view, memory),
    }
}

/// Convenience helper that builds the strictly seat-filtered view for `seat`
/// from `engine` and chooses an AI action using `memory`.
pub fn choose_action_for_engine(
    engine: &dyn GameEngine,
    seat: &str,
    memory: &mut BotMemory,
) -> Option<Value> {
    let view = engine.view_for(Some(seat.to_owned()));
    choose_action(engine.kind(), &view, memory)
}

/// Family-safe word filter used by the Tiles Solo AI (strict superset of
/// [`crate::tiles::is_family_safe_bot_word`]). Human dictionary lookups remain
/// governed by [`crate::tiles::is_valid_word`].
pub fn is_family_safe_bot_word(word: &str) -> bool {
    tiles::is_family_safe(word)
}

/// Tolerant wire card deserializer matching `fch_core::Card` (allows omitted
/// `deck_index` in minimal synthetic test fixtures).
#[derive(Clone, Copy, Debug, Deserialize)]
pub(crate) struct WireCard {
    pub id: CardId,
    #[serde(default)]
    pub deck_index: u8,
    pub face: CardFace,
}

impl WireCard {
    pub fn into_card(self) -> Card {
        Card {
            id: self.id,
            deck_index: self.deck_index,
            face: self.face,
        }
    }
}

pub(crate) fn parse_card(value: &Value) -> Option<Card> {
    serde_json::from_value::<WireCard>(value.clone())
        .ok()
        .map(WireCard::into_card)
}

pub(crate) fn parse_cards(value: &Value) -> Vec<Card> {
    value
        .as_array()
        .map(|arr| arr.iter().filter_map(parse_card).collect())
        .unwrap_or_default()
}

pub(crate) fn allowed_action<'a>(view: &'a SeatView, action_name: &str) -> Option<&'a Value> {
    view.legal_actions
        .get("allowed")
        .and_then(Value::as_array)?
        .iter()
        .find(|entry| entry.get("action").and_then(Value::as_str) == Some(action_name))
}

pub(crate) fn parse_u32_vec(value: Option<&Value>) -> Vec<u32> {
    value
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(|v| v.as_u64().and_then(|n| u32::try_from(n).ok()))
                .collect()
        })
        .unwrap_or_default()
}

/// Deterministic FNV-1a 64-bit string hash (avoids `RandomState` nondeterminism).
pub(crate) fn stable_hash_str(s: &str) -> u64 {
    let mut hash: u64 = 0xcbf2_9ce4_8422_2325;
    for &byte in s.as_bytes() {
        hash ^= u64::from(byte);
        hash = hash.wrapping_mul(0x0100_0000_01b3);
    }
    hash
}
