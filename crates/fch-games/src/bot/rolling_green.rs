use super::{parse_cards, stable_hash_str};
use fch_core::{Card, CardId, Rank, SeatView, Suit};
use serde_json::{Value, json};
use std::collections::BTreeMap;

pub(crate) fn choose(view: &SeatView) -> Option<Value> {
    let seat = view.seat.as_deref()?;
    let state = &view.state;
    let legal = &view.legal_actions;
    let flag = |key: &str| legal.get(key).and_then(Value::as_bool).unwrap_or(false);

    match view.phase.as_str() {
        "wash" => {
            let wash_energy = state
                .get("wash_energy")
                .and_then(Value::as_u64)
                .unwrap_or(0);
            let target = state
                .get("wash_energy_target")
                .and_then(Value::as_u64)
                .unwrap_or(100);
            if wash_energy < target && flag("push_wash") {
                let deg = (view
                    .version
                    .wrapping_mul(53)
                    .wrapping_add(stable_hash_str(seat)))
                    % 360;
                let angle = (deg as f64) * std::f64::consts::PI / 180.0;
                let x = angle.cos() * 0.35;
                let y = angle.sin() * 0.35;
                let dx = -angle.sin() * 0.28;
                let dy = angle.cos() * 0.28;
                return Some(json!({
                    "action": "push_wash",
                    "x": x,
                    "y": y,
                    "dx": dx,
                    "dy": dy,
                    "radius": 0.38,
                }));
            }
            if flag("start_deal") {
                return Some(json!({ "action": "start_deal" }));
            }
            if flag("quick_wash") {
                return Some(json!({ "action": "quick_wash" }));
            }
            None
        }

        "play" => {
            let hand = parse_cards(&state["your_hand"]);
            let center_len = state
                .get("center_cards")
                .and_then(Value::as_array)
                .map_or(0, Vec::len);

            if hand.len() < 4 && flag("draw_from_circle") {
                return Some(json!({ "action": "draw_from_circle", "card_id": Value::Null }));
            }

            if flag("play_meld")
                && let Some(meld_ids) = find_meld(&hand)
            {
                return Some(json!({
                    "action": "play_meld",
                    "card_ids": meld_ids,
                    "shared": false,
                }));
            }

            if center_len >= 4 && flag("claim_center") {
                return Some(json!({ "action": "claim_center" }));
            }

            if flag("play_to_center")
                && center_len < 4
                && let Some(card) = hand.first()
            {
                return Some(json!({ "action": "play_to_center", "card_id": card.id }));
            }

            if flag("discard")
                && let Some(card) = hand.last()
            {
                return Some(json!({ "action": "discard", "card_id": card.id }));
            }

            if flag("draw_from_circle") {
                return Some(json!({ "action": "draw_from_circle", "card_id": Value::Null }));
            }
            if flag("draw_from_discard") {
                return Some(json!({ "action": "draw_from_discard" }));
            }
            if flag("end_round") {
                return Some(json!({ "action": "end_round" }));
            }
            None
        }

        "round_summary" => {
            if flag("next_wash") {
                return Some(json!({ "action": "next_wash" }));
            }
            if flag("next_round") {
                return Some(json!({ "action": "next_round" }));
            }
            None
        }

        _ => None,
    }
}

fn find_meld(hand: &[Card]) -> Option<Vec<CardId>> {
    // 1. Prefer 3-of-a-kind sets of standard cards.
    let mut by_rank: BTreeMap<Rank, Vec<CardId>> = BTreeMap::new();
    for &card in hand {
        if let Some(rank) = card.rank() {
            by_rank.entry(rank).or_default().push(card.id);
        }
    }
    for rank in Rank::ALL {
        if let Some(ids) = by_rank.get(&rank)
            && ids.len() >= 3
        {
            return Some(ids[..3].to_vec());
        }
    }

    // 2. Check 3-card same-suit runs supporting BOTH Ace-low (A-2-3) and Ace-high (Q-K-A),
    //    never wrap-around (K-A-2).
    let mut by_suit: BTreeMap<Suit, Vec<(u8, CardId)>> = BTreeMap::new();
    for &card in hand {
        if let (Some(suit), Some(rank)) = (card.suit(), card.rank()) {
            let entry = by_suit.entry(suit).or_default();
            if rank == Rank::Ace {
                entry.push((1, card.id));
                entry.push((14, card.id));
            } else {
                entry.push((rank as u8, card.id));
            }
        }
    }
    for suit in Suit::ALL {
        let Some(cards) = by_suit.get_mut(&suit) else {
            continue;
        };
        if cards.len() < 3 {
            continue;
        }
        cards.sort_by_key(|&(ord, id)| (ord, id));
        let mut run: Vec<(u8, CardId)> = Vec::new();
        for &(ord, id) in cards.iter() {
            if let Some(&(last_ord, _)) = run.last() {
                if ord == last_ord {
                    continue;
                }
                if ord == last_ord + 1 {
                    run.push((ord, id));
                } else {
                    run.clear();
                    run.push((ord, id));
                }
            } else {
                run.push((ord, id));
            }
            if run.len() >= 3 {
                return Some(run.iter().map(|&(_, cid)| cid).collect());
            }
        }
    }

    None
}
