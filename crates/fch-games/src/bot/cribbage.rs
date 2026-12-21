use super::{parse_card, parse_cards, parse_u32_vec, stable_hash_str};
use fch_core::{Card, CardId, Rank, SeatView};
use serde_json::{Value, json};
use std::collections::HashSet;

pub(crate) fn choose(view: &SeatView) -> Option<Value> {
    let seat = view.seat.as_deref()?;
    let state = &view.state;
    let legal = &view.legal_actions;

    match view.phase.as_str() {
        "cut_for_dealer" => {
            if !legal
                .get("can_cut_for_dealer")
                .and_then(Value::as_bool)
                .unwrap_or(false)
            {
                return None;
            }
            let deck_count = state
                .get("deck_count")
                .and_then(Value::as_u64)
                .unwrap_or(52) as usize;
            let max_idx = deck_count.saturating_sub(1).max(1);
            let raw = ((view
                .version
                .wrapping_mul(11)
                .wrapping_add(stable_hash_str(seat))
                .wrapping_add(7))
                % 40) as usize
                + 4;
            let idx = raw.min(max_idx);
            Some(json!({ "action": "cut_for_dealer", "index": idx }))
        }

        "discard_to_crib" => {
            let can_discard = legal
                .get("can_discard")
                .and_then(Value::as_bool)
                .unwrap_or(false);
            let required = legal
                .get("required_discards")
                .and_then(Value::as_u64)
                .unwrap_or(0) as usize;
            if !can_discard || required == 0 {
                return None;
            }

            let hand = parse_cards(&state["my_hand"]);
            if hand.len() < required {
                return None;
            }

            let dealer = state.get("dealer").and_then(Value::as_str);
            let is_friendly_crib = match dealer {
                Some(d) if d == seat => true,
                Some(d) => state
                    .get("tracks")
                    .and_then(Value::as_array)
                    .and_then(|tracks| {
                        tracks.iter().find(|t| {
                            t.get("members")
                                .and_then(Value::as_array)
                                .is_some_and(|m| m.iter().any(|v| v.as_str() == Some(seat)))
                        })
                    })
                    .and_then(|track| track.get("members").and_then(Value::as_array))
                    .is_some_and(|members| members.iter().any(|v| v.as_str() == Some(d))),
                None => false,
            };

            let discard_ids = choose_best_discards(&hand, required, is_friendly_crib);
            Some(json!({ "action": "discard_to_crib", "card_ids": discard_ids }))
        }

        "cut_starter" => {
            if !legal
                .get("can_cut_starter")
                .and_then(Value::as_bool)
                .unwrap_or(false)
            {
                return None;
            }
            let deck_count = state
                .get("deck_count")
                .and_then(Value::as_u64)
                .unwrap_or(40) as usize;
            let max_idx = deck_count.saturating_sub(1).max(1);
            let idx = (deck_count / 2).clamp(1, max_idx);
            Some(json!({ "action": "cut_starter", "index": idx }))
        }

        "pegging" => {
            let playable_ids = parse_u32_vec(legal.get("playable_card_ids"));
            if playable_ids.is_empty() {
                return if legal.get("can_go").and_then(Value::as_bool).unwrap_or(false) {
                    Some(json!({ "action": "go" }))
                } else {
                    None
                };
            }
            let hand = parse_cards(&state["my_hand"]);
            let playable_set: HashSet<CardId> = playable_ids.iter().copied().collect();
            let playable_cards: Vec<Card> = hand
                .iter()
                .copied()
                .filter(|c| playable_set.contains(&c.id))
                .collect();
            if playable_cards.is_empty() {
                return Some(json!({ "action": "play_card", "card_id": playable_ids[0] }));
            }

            let running_count = state
                .get("running_count")
                .and_then(Value::as_u64)
                .unwrap_or(0) as u8;
            let pegging_pile: Vec<Card> = state
                .get("pegging_pile")
                .and_then(Value::as_array)
                .map(|arr| {
                    arr.iter()
                        .filter_map(|p| p.get("card").and_then(parse_card))
                        .collect()
                })
                .unwrap_or_default();

            let best = choose_best_peg_card(&playable_cards, running_count, &pegging_pile);
            Some(json!({ "action": "play_card", "card_id": best.id }))
        }

        "show" => {
            if legal
                .get("can_advance_show")
                .and_then(Value::as_bool)
                .unwrap_or(false)
            {
                return Some(json!({ "action": "advance_show" }));
            }

            let current_show = state.get("current_show").filter(|v| v.is_object());
            let starter = state.get("starter").and_then(parse_card);
            let exact_score = || -> Option<i32> {
                let s = starter?;
                let show_cards = current_show
                    .and_then(|cs| cs.get("cards"))
                    .map(parse_cards)
                    .filter(|c| c.len() == 4)
                    .unwrap_or_else(|| parse_cards(&state["my_hand"]));
                if show_cards.len() != 4
                    || s.rank().is_none()
                    || show_cards.iter().any(|c| c.rank().is_none())
                {
                    return None;
                }
                let hand4: [Card; 4] = [show_cards[0], show_cards[1], show_cards[2], show_cards[3]];
                let is_crib = current_show
                    .and_then(|cs| cs.get("is_crib"))
                    .and_then(Value::as_bool)
                    .unwrap_or(false);
                Some(crate::cribbage::score_cribbage_hand(&hand4, s, is_crib).total)
            };

            if legal
                .get("can_claim_count")
                .and_then(Value::as_bool)
                .unwrap_or(false)
            {
                let pts = exact_score().unwrap_or(0);
                return Some(json!({ "action": "claim_count", "points": pts }));
            }

            if legal
                .get("can_muggins")
                .and_then(Value::as_bool)
                .unwrap_or(false)
                && let Some(claimed) = current_show
                    .and_then(|cs| cs.get("claimed_points"))
                    .and_then(Value::as_i64)
                && let Some(exact) = exact_score()
                && claimed as i32 != exact
            {
                return Some(json!({ "action": "muggins" }));
            }

            if legal
                .get("can_accept_count")
                .and_then(Value::as_bool)
                .unwrap_or(false)
            {
                return Some(json!({ "action": "accept_count" }));
            }

            None
        }

        "hand_summary" => {
            if legal
                .get("can_next_hand")
                .and_then(Value::as_bool)
                .unwrap_or(false)
            {
                return Some(json!({ "action": "next_hand" }));
            }
            None
        }

        _ => None,
    }
}

fn choose_best_discards(hand: &[Card], required: usize, is_friendly_crib: bool) -> Vec<CardId> {
    if hand.len() <= required {
        return hand.iter().take(required).map(|c| c.id).collect();
    }
    let n = hand.len();
    let mut best_score = f64::NEG_INFINITY;
    let mut best_indices: Vec<usize> = (0..required).collect();

    if required == 2 {
        for i in 0..n {
            for j in (i + 1)..n {
                let kept: Vec<Card> = (0..n)
                    .filter(|&k| k != i && k != j)
                    .map(|k| hand[k])
                    .collect();
                let tossed = [hand[i], hand[j]];
                let eval = evaluate_keep(&kept, &tossed, is_friendly_crib);
                if eval > best_score {
                    best_score = eval;
                    best_indices = vec![i, j];
                }
            }
        }
    } else if required == 1 {
        for i in 0..n {
            let kept: Vec<Card> = (0..n).filter(|&k| k != i).map(|k| hand[k]).collect();
            let tossed = [hand[i]];
            let eval = evaluate_keep(&kept, &tossed, is_friendly_crib);
            if eval > best_score {
                best_score = eval;
                best_indices = vec![i];
            }
        }
    }

    best_indices.into_iter().map(|idx| hand[idx].id).collect()
}

fn evaluate_keep(kept: &[Card], tossed: &[Card], is_friendly_crib: bool) -> f64 {
    let mut score = f64::from(score_four_cards(kept));
    let mut crib_value = 0.0_f64;
    for &card in tossed {
        if card.rank() == Some(Rank::Five) {
            crib_value += 2.2;
        }
        if card.rank() == Some(Rank::Jack) {
            crib_value += 0.4;
        }
    }
    if tossed.len() == 2 {
        let p0 = tossed[0].rank().map(Rank::pip_value_ace_low).unwrap_or(0);
        let p1 = tossed[1].rank().map(Rank::pip_value_ace_low).unwrap_or(0);
        if p0 + p1 == 15 {
            crib_value += 2.0;
        }
        if tossed[0].rank() == tossed[1].rank() {
            crib_value += 2.0;
        }
        let o0 = tossed[0].rank().map(Rank::order_ace_low).unwrap_or(0) as i32;
        let o1 = tossed[1].rank().map(Rank::order_ace_low).unwrap_or(0) as i32;
        if (o0 - o1).abs() == 1 {
            crib_value += 1.1;
        }
        if tossed[0].suit() == tossed[1].suit() {
            crib_value += 0.3;
        }
    }
    score += if is_friendly_crib {
        crib_value * 0.75
    } else {
        -crib_value * 0.85
    };
    score
}

fn score_four_cards(cards: &[Card]) -> i32 {
    let mut pts = 0i32;
    let count = cards.len();
    // Fifteens
    for mask in 1..(1usize << count) {
        let mut sum = 0u8;
        let mut bits = 0u8;
        for (idx, card) in cards.iter().enumerate() {
            if (mask & (1 << idx)) != 0 {
                sum += card.rank().map(Rank::pip_value_ace_low).unwrap_or(0);
                bits += 1;
            }
        }
        if bits >= 2 && sum == 15 {
            pts += 2;
        }
    }
    // Pairs
    for i in 0..count {
        for j in (i + 1)..count {
            if cards[i].rank() == cards[j].rank() {
                pts += 2;
            }
        }
    }
    // Runs (3 or 4)
    let mut counts = [0i32; 14];
    for card in cards {
        if let Some(r) = card.rank() {
            counts[r.order_ace_low() as usize] += 1;
        }
    }
    let mut r = 1usize;
    while r <= 13 {
        if counts[r] > 0 {
            let mut end = r;
            let mut mult = 1i32;
            while end <= 13 && counts[end] > 0 {
                mult *= counts[end];
                end += 1;
            }
            let run_len = (end - r) as i32;
            if run_len >= 3 {
                pts += run_len * mult;
            }
            r = end;
        } else {
            r += 1;
        }
    }
    // 4-card flush
    if count == 4
        && let Some(first_suit) = cards[0].suit()
        && cards.iter().all(|c| c.suit() == Some(first_suit))
    {
        pts += 4;
    }
    pts
}

fn choose_best_peg_card(playable: &[Card], running_count: u8, pile: &[Card]) -> Card {
    let mut best_card = playable[0];
    let mut best_value = f64::NEG_INFINITY;

    for &card in playable {
        let pip = card.rank().map(Rank::pip_value_ace_low).unwrap_or(0);
        let new_count = running_count + pip;
        let mut score = f64::from(immediate_peg_points(card, new_count, pile)) * 10.0;

        // Tactical avoidance: avoid leading 5 or leaving count at 5 / 21.
        if new_count == 5 || new_count == 21 {
            score -= 4.5;
        } else if running_count == 0 && pip <= 4 {
            score += 1.5;
        } else if new_count == 10 || new_count == 11 {
            score -= 1.0;
        }
        // Prefer saving small cards (A, 2, 3, 4) for late 31s when no immediate points.
        score += f64::from(pip) * 0.1;

        if score > best_value {
            best_value = score;
            best_card = card;
        }
    }
    best_card
}

fn immediate_peg_points(card: Card, new_count: u8, pile: &[Card]) -> i32 {
    let mut pts = 0i32;
    if new_count == 15 || new_count == 31 {
        pts += 2;
    }

    let mut combined = Vec::with_capacity(pile.len() + 1);
    combined.extend_from_slice(pile);
    combined.push(card);
    let n = combined.len();

    if n >= 2
        && let Some(last_rank) = card.rank()
    {
        let mut same = 1usize;
        for c in combined[..n - 1].iter().rev() {
            if c.rank() == Some(last_rank) {
                same += 1;
            } else {
                break;
            }
        }
        match same {
            2 => pts += 2,
            3 => pts += 6,
            4.. => pts += 12,
            _ => {}
        }
    }

    if n >= 3 {
        for len in (3..=n).rev() {
            let mut suffix: Vec<u8> = combined[n - len..]
                .iter()
                .filter_map(|c| c.rank().map(Rank::order_ace_low))
                .collect();
            if suffix.len() != len {
                continue;
            }
            suffix.sort_unstable();
            let distinct = suffix.windows(2).all(|w| w[0] != w[1]);
            if distinct && (suffix[len - 1] - suffix[0] + 1) as usize == len {
                pts += len as i32;
                break;
            }
        }
    }

    pts
}
