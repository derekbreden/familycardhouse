use super::BotMemory;
use fch_core::{CardId, SeatView};
use serde_json::{Value, json};
use std::collections::HashSet;

#[derive(Default, Debug, Clone)]
pub(crate) struct NertsSeatMemory {
    pub round: u32,
    pub last_foundation_seq: u64,
    pub last_version: u64,
    pub idle_flips: u32,
    pub moved_work_card_ids: HashSet<CardId>,
}

impl NertsSeatMemory {
    fn reset_progress(&mut self) {
        self.idle_flips = 0;
        self.moved_work_card_ids.clear();
    }
}

pub(crate) fn choose(view: &SeatView, memory: &mut BotMemory) -> Option<Value> {
    let seat = view.seat.as_deref()?;
    let state = &view.state;
    let legal = &view.legal_actions;

    if view.phase == "round_summary" {
        memory.nerts.remove(seat);
        return if legal
            .get("next_round")
            .and_then(Value::as_bool)
            .unwrap_or(false)
        {
            Some(json!({ "action": "next_round" }))
        } else {
            None
        };
    }

    let round = state.get("round").and_then(Value::as_u64).unwrap_or(1) as u32;
    let foundation_seq = state
        .get("last_foundation_play")
        .and_then(|v| v.get("seq"))
        .and_then(Value::as_u64)
        .unwrap_or(0);

    let entry = memory.nerts.entry(seat.to_owned()).or_default();
    if entry.round != round || view.version < entry.last_version {
        entry.round = round;
        entry.last_foundation_seq = foundation_seq;
        entry.last_version = view.version;
        entry.reset_progress();
    } else {
        if entry.last_foundation_seq != foundation_seq {
            entry.last_foundation_seq = foundation_seq;
            entry.idle_flips = 0;
        }
        entry.last_version = view.version;
    }

    // 1. Immediately call Nerts whenever our Nerts pile hits 0.
    if legal
        .get("can_call_nerts")
        .and_then(Value::as_bool)
        .unwrap_or(false)
    {
        entry.reset_progress();
        return Some(json!({ "action": "call_nerts" }));
    }

    // 2. Always play to a shared foundation first — prioritize Nerts pile, then Aces, then work, then waste.
    if let Some(plays) = legal.get("foundation_plays").and_then(Value::as_array)
        && !plays.is_empty()
    {
        entry.reset_progress();
        let best = plays
            .iter()
            .min_by_key(|p| foundation_priority(p))
            .expect("non-empty foundation_plays");
        return Some(json!({
            "action": "play_to_foundation",
            "source": best.get("source").cloned().unwrap_or(Value::Null),
            "foundation_index": best.get("foundation_index").cloned().unwrap_or(Value::Null),
        }));
    }

    let players = state
        .get("players")
        .and_then(Value::as_array)
        .map(Vec::as_slice)
        .unwrap_or(&[]);
    let my_board = players
        .iter()
        .find(|p| p.get("seat_id").and_then(Value::as_str) == Some(seat));
    let already_voted_stuck = my_board
        .and_then(|b| b.get("stuck_voted"))
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let can_vote_stuck = legal
        .get("can_vote_stuck")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let can_flip_stock = legal
        .get("can_flip_stock")
        .and_then(Value::as_bool)
        .unwrap_or(false);

    // 3. If another player already voted stuck and we have no foundation play, agree and
    //    hold our stuck vote without undoing it via work moves or stock flips.
    let someone_else_voted_stuck = players.iter().any(|p| {
        p.get("seat_id").and_then(Value::as_str) != Some(seat)
            && p.get("stuck_voted")
                .and_then(Value::as_bool)
                .unwrap_or(false)
    });
    if someone_else_voted_stuck {
        if can_vote_stuck {
            entry.idle_flips = 0;
            return Some(json!({ "action": "vote_stuck" }));
        }
        if already_voted_stuck {
            return None;
        }
    }

    let work_moves = legal
        .get("work_moves")
        .and_then(Value::as_array)
        .map(Vec::as_slice)
        .unwrap_or(&[]);

    // 4. Move cards from Nerts pile to work piles to uncover the next Nerts card.
    if let Some(m) = work_moves
        .iter()
        .find(|m| m.get("source").and_then(Value::as_str) == Some("nerts"))
    {
        entry.reset_progress();
        return Some(work_move_json(m));
    }

    // 5. Move waste top to a work column if helpful.
    if let Some(m) = work_moves
        .iter()
        .find(|m| m.get("source").and_then(Value::as_str) == Some("waste"))
    {
        entry.reset_progress();
        return Some(work_move_json(m));
    }

    // 6. Free an empty work column by moving a full work column onto a non-empty work column,
    //    tracking moved top-card IDs so columns never bounce back and forth infinitely.
    if let Some(board) = my_board {
        let nerts_count = board
            .get("nerts_count")
            .and_then(Value::as_u64)
            .unwrap_or(0);
        if nerts_count > 0
            && let Some(work_piles) = board.get("work_piles").and_then(Value::as_array)
        {
            for m in work_moves {
                let Some(src_obj) = m.get("source").and_then(Value::as_object) else {
                    continue;
                };
                let Some(src_col) = src_obj.get("work").and_then(Value::as_u64).map(|n| n as usize)
                else {
                    continue;
                };
                let Some(count) = src_obj
                    .get("count")
                    .and_then(Value::as_u64)
                    .map(|n| n as usize)
                else {
                    continue;
                };
                let Some(dest_col) = m.get("dest_col").and_then(Value::as_u64).map(|n| n as usize)
                else {
                    continue;
                };
                let Some(src_pile) = work_piles.get(src_col).and_then(Value::as_array) else {
                    continue;
                };
                let Some(dst_pile) = work_piles.get(dest_col).and_then(Value::as_array) else {
                    continue;
                };
                if dst_pile.is_empty() || count != src_pile.len() {
                    continue;
                }
                let Some(top_card_id) = src_pile
                    .first()
                    .and_then(|c| c.get("id"))
                    .and_then(Value::as_u64)
                    .and_then(|n| u32::try_from(n).ok())
                else {
                    continue;
                };
                if entry.moved_work_card_ids.contains(&top_card_id) {
                    continue;
                }
                entry.moved_work_card_ids.insert(top_card_id);
                entry.idle_flips = 0;
                return Some(work_move_json(m));
            }
        }
    }

    // 7. Never cancel our own stuck vote by falling through to flip_stock!
    if already_voted_stuck {
        return None;
    }

    // 8. Vote stuck if we cannot flip stock OR we have cycled through our stock/waste
    //    with zero board or foundation progress.
    let stock_count = my_board
        .and_then(|b| b.get("stock_count"))
        .and_then(Value::as_u64)
        .unwrap_or(0);
    let waste_count = my_board
        .and_then(|b| b.get("waste_count"))
        .and_then(Value::as_u64)
        .unwrap_or(0);
    let flip_count = state
        .get("rules")
        .and_then(|r| r.get("flip_count"))
        .and_then(Value::as_u64)
        .unwrap_or(3)
        .max(1);
    let deck_cards = stock_count + waste_count;
    let ceil_flips = deck_cards.div_ceil(flip_count);
    let cycle_threshold = (ceil_flips + 1).max(4) as u32;

    if can_vote_stuck && (!can_flip_stock || entry.idle_flips >= cycle_threshold) {
        entry.idle_flips = 0;
        return Some(json!({ "action": "vote_stuck" }));
    }

    // 9. Flip stock to expose fresh waste cards.
    if can_flip_stock {
        entry.idle_flips = entry.idle_flips.saturating_add(1);
        return Some(json!({ "action": "flip_stock" }));
    }

    None
}

fn foundation_priority(play: &Value) -> i32 {
    let mut score = match play.get("source") {
        Some(Value::String(s)) if s == "nerts" => 0,
        Some(Value::Object(_)) => 10, // work column
        Some(Value::String(s)) if s == "waste" => 20,
        _ => 30,
    };
    if play
        .get("foundation_index")
        .is_none_or(Value::is_null)
    {
        score -= 5; // Aces start new rivers immediately
    }
    score
}

fn work_move_json(m: &Value) -> Value {
    json!({
        "action": "move_work",
        "source": m.get("source").cloned().unwrap_or(Value::Null),
        "dest_col": m.get("dest_col").cloned().unwrap_or(Value::Null),
    })
}
