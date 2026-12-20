//! One local table per browser tab. Inputs and seat views use the house wire format.
use fch_core::{Card, GameEngine, GameKind, SeatId};
use fch_games::{create_game, cribbage, restore_game, tiles};
use serde::Deserialize;
use serde_json::{Value, json};
use std::cell::RefCell;

#[cfg(target_arch = "wasm32")]
#[link(wasm_import_module = "env")]
unsafe extern "C" {
    fn random_bytes(dest: *mut u8, len: usize);
}

/// # Safety
/// getrandom supplies a writable buffer of `len` bytes. The browser fills it synchronously.
#[cfg(target_arch = "wasm32")]
#[unsafe(no_mangle)]
pub unsafe extern "Rust" fn __getrandom_v03_custom(
    dest: *mut u8,
    len: usize,
) -> Result<(), getrandom::Error> {
    unsafe { random_bytes(dest, len) }
    Ok(())
}

#[derive(Deserialize)]
#[serde(untagged)]
enum Request {
    Deal {
        kind: GameKind,
        seats: Vec<SeatId>,
        #[serde(default)]
        rules: serde_json::Map<String, Value>,
    },
    Move {
        seat: SeatId,
        version: u64,
        action: Value,
    },
    Look {
        viewer: SeatId,
    },
    Replay {
        replay: GameKind,
    },
    Words {
        max_len: usize,
    },
    CheckWords {
        check_words: Vec<String>,
    },
    Count {
        hand: [Card; 4],
        starter: Card,
        is_crib: bool,
    },
}

thread_local! {
    static GAME: RefCell<Option<Box<dyn GameEngine>>> = const { RefCell::new(None) };
    static START: RefCell<Option<Value>> = const { RefCell::new(None) };
    static BUFFER: RefCell<Vec<u8>> = const { RefCell::new(Vec::new()) };
}

fn answer(request: Request) -> Result<Value, String> {
    GAME.with_borrow_mut(|slot| {
        let mut viewer = "You".to_owned();
        let mut save_deal = false;
        match request {
            Request::Deal { kind, seats, rules } => {
                save_deal = matches!(kind, GameKind::Pitch | GameKind::Bridge);
                *slot = Some(create_game(kind, seats, Some(Value::Object(rules))).map_err(|e| e.to_string())?);
            }
            Request::Move {
                seat,
                version,
                action,
            } => {
                save_deal = action["action"] == "next_hand";
                let result = slot
                    .as_mut()
                    .ok_or("No deal")?
                    .apply_action(seat, Some(version), action)
                    .map_err(|e| e.to_string())?;
                save_deal |= result.event == "all_passed_redealt";
            }
            Request::Replay { replay } => {
                let snapshot = START
                    .with_borrow(|saved| saved.clone())
                    .ok_or("No saved deal")?;
                *slot = Some(restore_game(replay, snapshot).map_err(|e| e.to_string())?);
            }
            Request::Look { viewer: seat } => viewer = seat,
            Request::Words { max_len } => {
                let words: Vec<_> = tiles::dictionary()
                    .iter()
                    .filter(|w| w.len() <= max_len && tiles::is_family_safe_bot_word(w))
                    .collect();
                return Ok(json!(words));
            }
            Request::CheckWords { check_words } => {
                return Ok(json!(
                    check_words.iter().all(|w| tiles::is_valid_word(w, &[]))
                ));
            }
            Request::Count {
                hand,
                starter,
                is_crib,
            } => {
                if starter.rank().is_none() || hand.iter().any(|card| card.rank().is_none()) {
                    return Err("Only standard cards can be counted.".into());
                }
                return Ok(json!(
                    cribbage::score_cribbage_hand(&hand, starter, is_crib).total
                ));
            }
        }
        let game = slot.as_ref().ok_or("No deal")?;
        if save_deal && matches!(game.kind(), GameKind::Pitch | GameKind::Bridge) {
            START.with_borrow_mut(|saved| *saved = Some(game.snapshot()));
        }
        Ok(json!(game.view_for(Some(viewer))))
    })
}

// The same buffer holds a single JSON request, then its result. Only offsets
// cross the Wasm boundary, and memory can grow between calls.
#[unsafe(no_mangle)]
pub extern "C" fn reserve(size: usize) -> *mut u8 {
    BUFFER.with_borrow_mut(|bytes| {
        bytes.resize(size, 0);
        bytes.as_mut_ptr()
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn run() -> usize {
    BUFFER.with_borrow_mut(|bytes| {
        let result = serde_json::from_slice(bytes)
            .map_err(|e| e.to_string())
            .and_then(answer)
            .unwrap_or_else(|error| json!({ "error": error }));
        *bytes = serde_json::to_vec(&result).unwrap();
        bytes.len()
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn response() -> *const u8 {
    BUFFER.with_borrow(|bytes| bytes.as_ptr())
}

fn main() {}
