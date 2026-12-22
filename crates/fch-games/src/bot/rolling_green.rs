use super::{parse_card, parse_cards, stable_hash_str};
use crate::rolling_green::{
    card_penalty, is_wild, normalize_angle, seat_bearing, validate_group,
};
use fch_core::{Card, CardId, SeatView};
use serde_json::{Value, json};
use std::collections::HashMap;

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
            if wash_energy < 60 && flag("push_wash") {
                let deg = (view
                    .version
                    .wrapping_mul(53)
                    .wrapping_add(stable_hash_str(seat)))
                    % 360;
                let angle = (deg as f32) * std::f32::consts::PI / 180.0;
                return Some(json!({
                    "action": "push_wash",
                    "angle": normalize_angle(angle),
                    "delta_angle": 0.36,
                    "delta_radius": 0.10,
                    "radius": 0.65,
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
            if flag("knock") {
                return Some(json!({ "action": "knock" }));
            }

            let round_rank = state
                .get("round_rank")
                .and_then(Value::as_u64)
                .unwrap_or(3) as u8;
            let hand = parse_cards(&state["your_hand"]);
            let is_last_turn = state
                .get("is_last_turn")
                .and_then(Value::as_bool)
                .unwrap_or(false);
            let can_lay = flag("lay_down") || flag("play_meld");
            let can_discard = flag("discard");

            // 1. Lay down a valid group when knocking (emptying hand) or on a post-knock last turn.
            if can_lay {
                let planned = plan_hand(&hand, round_rank, can_discard);
                if let Some(first_group) = planned.plays.first()
                    && (is_last_turn || planned.left.is_empty())
                {
                    let ids: Vec<CardId> = first_group.iter().map(|c| c.id).collect();
                    return Some(json!({
                        "action": "lay_down",
                        "card_ids": ids,
                    }));
                }
            }

            // 2. Draw: take top face-up discard if it forms part of a better partition, otherwise pick a specific nearby ring card.
            let knocker = state.get("knocker").and_then(Value::as_str);
            let is_knocker_extra_draw = knocker == Some(seat);
            if flag("draw_from_discard")
                && !is_knocker_extra_draw
                && let Some(top) = state.get("discard_top").and_then(parse_card)
            {
                let before = plan_hand(&hand, round_rank, false);
                let mut with_top = hand.clone();
                with_top.push(top);
                let after = plan_hand(&with_top, round_rank, true);
                let uses_top = after
                    .plays
                    .iter()
                    .any(|g| g.iter().any(|c| c.id == top.id));
                if uses_top && (after.penalty <= before.penalty || is_last_turn) {
                    return Some(json!({ "action": "draw_from_discard" }));
                }
            }

            if flag("draw_from_circle") {
                let chosen_id = pick_ring_card_near_seat(seat, view);
                return Some(json!({
                    "action": "draw_from_circle",
                    "card_id": chosen_id,
                }));
            }
            if flag("draw_from_discard") {
                return Some(json!({ "action": "draw_from_discard" }));
            }

            // 3. Discard: drop highest-penalty unmelded card (or lowest-synergy card before a knock).
            if can_discard && !hand.is_empty() {
                let candidates: Vec<Card> = if !is_last_turn {
                    let planned = plan_hand(&hand, round_rank, true);
                    if !planned.left.is_empty() {
                        planned.left
                    } else {
                        hand.clone()
                    }
                } else {
                    hand.clone()
                };

                let chosen = if is_last_turn {
                    candidates
                        .into_iter()
                        .max_by_key(|&c| (card_penalty(c, round_rank), c.id))
                } else {
                    candidates
                        .into_iter()
                        .max_by_key(|&c| (discard_score(c, &hand, round_rank), c.id))
                };

                if let Some(card) = chosen {
                    return Some(json!({
                        "action": "discard",
                        "card_id": card.id,
                    }));
                }
            }

            None
        }

        "round_summary" => {
            if flag("next_wash") {
                return Some(json!({ "action": "next_wash" }));
            }
            if flag("finish_session") {
                return Some(json!({ "action": "finish_session" }));
            }
            None
        }

        _ => None,
    }
}

fn pick_ring_card_near_seat(seat: &str, view: &SeatView) -> Option<CardId> {
    let players = view.state.get("players").and_then(Value::as_array)?;
    let seat_count = players.len().max(1);
    let seat_idx = players
        .iter()
        .position(|p| p.get("seat_id").and_then(Value::as_str) == Some(seat))
        .unwrap_or(0);
    let my_bearing = seat_bearing(seat_idx, seat_count);

    let circle = view.state.get("circle").and_then(Value::as_array)?;
    if circle.is_empty() {
        return None;
    }

    let mut ranked: Vec<(f32, CardId)> = circle
        .iter()
        .filter_map(|item| {
            let id = item.get("id").and_then(Value::as_u64)? as CardId;
            let a = item
                .get("ring_angle")
                .and_then(Value::as_f64)
                .map(|v| v as f32)
                .unwrap_or(0.0);
            let dist = normalize_angle(a - my_bearing).abs();
            Some((dist, id))
        })
        .collect();
    if ranked.is_empty() {
        return None;
    }
    ranked.sort_by(|a, b| a.0.total_cmp(&b.0).then_with(|| a.1.cmp(&b.1)));
    let pool = ranked.len().min(13);
    let pick_idx = (view
        .version
        .wrapping_mul(31)
        .wrapping_add(stable_hash_str(seat)) as usize)
        % pool;
    Some(ranked[pick_idx].1)
}

fn discard_score(card: Card, hand: &[Card], round_rank: u8) -> i32 {
    let base = card_penalty(card, round_rank);
    let wild_keep = if is_wild(card, round_rank) { -60 } else { 0 };
    let synergy = hand
        .iter()
        .filter(|&&other| {
            other.id != card.id
                && match (card.rank(), other.rank()) {
                    (Some(r1), Some(r2)) => {
                        r1 == r2
                            || (card.suit() == other.suit()
                                && (crate::rolling_green::rank_number(r1) as i32
                                    - crate::rolling_green::rank_number(r2) as i32)
                                    .abs()
                                    <= 2)
                    }
                    _ => false,
                }
        })
        .count() as i32
        * 8;
    base + wild_keep - synergy
}

struct HandPlan {
    plays: Vec<Vec<Card>>,
    left: Vec<Card>,
    penalty: i32,
}

/// Exact bitmask DP solver matching Brand's `round.mjs` `plan(hand, n, reserve)` for hands up to 14 cards.
fn plan_hand(hand: &[Card], round_rank: u8, reserve_discard: bool) -> HandPlan {
    let n = hand.len();
    if n == 0 {
        return HandPlan {
            plays: Vec::new(),
            left: Vec::new(),
            penalty: 0,
        };
    }
    if n > 14 {
        return greedy_plan(hand, round_rank, reserve_discard);
    }

    let limit = (1u32 << n) - 1;
    let mut choices: Vec<Vec<(u32, Vec<Card>)>> = vec![Vec::new(); n];
    let mut subset = Vec::with_capacity(n);

    for mask in 7..=limit {
        if mask.count_ones() < 3 {
            continue;
        }
        subset.clear();
        for (i, &c) in hand.iter().enumerate() {
            if (mask & (1u32 << i)) != 0 {
                subset.push(c);
            }
        }
        if let Some((_, ordered)) = validate_group(&subset, round_rank) {
            let lowest_bit = mask.trailing_zeros() as usize;
            choices[lowest_bit].push((mask, ordered));
        }
    }
    for row in &mut choices {
        row.sort_by(|a, b| b.1.len().cmp(&a.1.len()));
    }

    #[derive(Clone)]
    struct MemoEntry {
        plays: Vec<Vec<Card>>,
        left: Vec<Card>,
        penalty: i32,
    }

    fn solve(
        mask: u32,
        keep: bool,
        hand: &[Card],
        round_rank: u8,
        choices: &[Vec<(u32, Vec<Card>)>],
        memo: &mut HashMap<(u32, bool), MemoEntry>,
    ) -> MemoEntry {
        if mask == 0 {
            return MemoEntry {
                plays: Vec::new(),
                left: Vec::new(),
                penalty: 0,
            };
        }
        if let Some(hit) = memo.get(&(mask, keep)) {
            return hit.clone();
        }
        let i = mask.trailing_zeros() as usize;
        let mut best: Option<MemoEntry> = None;

        for (g_mask, g_cards) in &choices[i] {
            if (*g_mask & mask) != *g_mask || (keep && mask == *g_mask) {
                continue;
            }
            let rest = solve(mask ^ *g_mask, keep, hand, round_rank, choices, memo);
            let replace = best
                .as_ref()
                .is_none_or(|cur| rest.penalty < cur.penalty);
            if replace {
                let mut plays = Vec::with_capacity(rest.plays.len() + 1);
                plays.push(g_cards.clone());
                plays.extend(rest.plays);
                best = Some(MemoEntry {
                    plays,
                    left: rest.left,
                    penalty: rest.penalty,
                });
                if best.as_ref().unwrap().penalty == 0 {
                    break;
                }
            }
        }

        if best.as_ref().is_none_or(|cur| cur.penalty > 0) {
            let next = solve(mask ^ (1u32 << i), false, hand, round_rank, choices, memo);
            let p = next.penalty + card_penalty(hand[i], round_rank);
            if best.as_ref().is_none_or(|cur| p < cur.penalty) {
                let mut left = Vec::with_capacity(next.left.len() + 1);
                left.push(hand[i]);
                left.extend(next.left);
                best = Some(MemoEntry {
                    plays: next.plays,
                    left,
                    penalty: p,
                });
            }
        }

        let res = best.unwrap();
        memo.insert((mask, keep), res.clone());
        res
    }

    let mut memo = HashMap::new();
    let solved = solve(limit, reserve_discard, hand, round_rank, &choices, &mut memo);
    HandPlan {
        plays: solved.plays,
        left: solved.left,
        penalty: solved.penalty,
    }
}

fn greedy_plan(hand: &[Card], round_rank: u8, reserve_discard: bool) -> HandPlan {
    let mut remaining = hand.to_vec();
    let mut plays = Vec::new();
    let min_left = usize::from(reserve_discard);

    while remaining.len() >= 3 + min_left {
        let mut found: Option<Vec<Card>> = None;
        'outer: for i in 0..remaining.len() {
            for j in (i + 1)..remaining.len() {
                for k in (j + 1)..remaining.len() {
                    let trio = [remaining[i], remaining[j], remaining[k]];
                    if let Some((_, ordered)) = validate_group(&trio, round_rank) {
                        found = Some(ordered);
                        break 'outer;
                    }
                }
            }
        }
        let Some(group) = found else { break };
        let ids: Vec<CardId> = group.iter().map(|c| c.id).collect();
        remaining.retain(|c| !ids.contains(&c.id));
        plays.push(group);
    }

    let penalty = remaining
        .iter()
        .map(|&c| card_penalty(c, round_rank))
        .sum();
    HandPlan {
        plays,
        left: remaining,
        penalty,
    }
}
