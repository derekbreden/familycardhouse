use super::{allowed_action, parse_card, parse_cards, parse_u32_vec};
use fch_core::cards::CardFace;
use fch_core::{Card, CardId, JokerKind, Rank, SeatView, Suit};
use serde_json::{Value, json};
use std::collections::{HashMap, HashSet};

pub(crate) fn choose(view: &SeatView) -> Option<Value> {
    let seat = view.seat.as_deref()?;
    let state = &view.state;
    let rules = &state["rules"];
    let hand = parse_cards(&state["your_hand"]);
    let mode = rules
        .get("points_mode")
        .and_then(Value::as_str)
        .unwrap_or("thirteen")
        .to_ascii_lowercase();
    let award_game_point = rules
        .get("award_game_point")
        .and_then(Value::as_bool)
        .unwrap_or(mode == "three");
    let first_joker_high = rules
        .get("first_joker_high")
        .and_then(Value::as_bool)
        .unwrap_or(true);
    let low_to_captor = rules
        .get("low_to_captor")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let allow_call_joker_rule = rules
        .get("allow_call_joker")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let call_partner = rules
        .get("call_partner")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let trump_only = rules
        .get("trump_only")
        .and_then(Value::as_bool)
        .unwrap_or(mode != "three");
    let effective_trump_only = trump_only && mode != "three";
    let six_player_teams = rules
        .get("six_player_teams")
        .and_then(Value::as_str)
        .unwrap_or("3v3");
    let keep_cards = rules
        .get("keep_cards")
        .and_then(Value::as_u64)
        .unwrap_or(6) as usize;
    let rules_min_bid = rules.get("min_bid").and_then(Value::as_i64).unwrap_or(5);
    let seats: Vec<String> = state
        .get("seats")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(|v| v.as_str().map(str::to_owned))
                .collect()
        })
        .unwrap_or_default();
    let stock_count = state
        .get("stock_count")
        .and_then(Value::as_u64)
        .unwrap_or(0) as usize;

    match view.phase.as_str() {
        "cut" => {
            let can_decline = allowed_action(view, "decline").is_some();
            let can_cut = allowed_action(view, "cut").is_some();
            let hand_number = state
                .get("hand_number")
                .and_then(Value::as_u64)
                .unwrap_or(1);
            if can_decline && can_cut {
                if hand_number % 2 == 0 {
                    return Some(json!({ "action": "cut", "top_half_toward_dealer": true }));
                }
                return Some(json!({ "action": "decline" }));
            }
            if can_decline {
                return Some(json!({ "action": "decline" }));
            }
            if can_cut {
                return Some(json!({ "action": "cut", "top_half_toward_dealer": true }));
            }
            None
        }

        "auction" => {
            let can_pass = allowed_action(view, "pass").is_some();
            let bid_act = allowed_action(view, "bid");
            let legal_min_bid = bid_act
                .and_then(|b| b.get("min_amount"))
                .and_then(Value::as_i64);
            let legal_max_bid = bid_act
                .and_then(|b| b.get("max_amount"))
                .and_then(Value::as_i64);
            let high_bid_is_none = state
                .get("auction")
                .and_then(|a| a.get("high_bid"))
                .is_none_or(Value::is_null);

            let (_, best_score) =
                evaluate_best_suit(&hand, &mode, award_game_point, first_joker_high);

            let target_bid: i64 = if mode == "three" {
                let max_mode_bid: i64 = if award_game_point { 4 } else { 3 };
                if best_score >= 7.8 {
                    max_mode_bid
                } else if best_score >= 6.2 {
                    3
                } else if best_score >= 4.3 {
                    2
                } else {
                    0
                }
            } else {
                // Adjust expectations when there is no kitty pickup (6-player 9-each)
                // or a smaller kitty / 2v2v2 table.
                let is_six_handed = seats.len() == 6;
                let is_three_pairs = is_six_handed && six_player_teams == "2v2v2";
                let kitty_penalty = if stock_count == 0 {
                    if is_three_pairs { 2.4 } else { 1.8 }
                } else if stock_count < 9 {
                    if is_three_pairs { 1.2 } else { 0.6 }
                } else {
                    0.0
                };
                let effective_score = best_score - kitty_penalty;
                let opening_min = legal_min_bid.unwrap_or(rules_min_bid);

                if mode == "ten" {
                    // Scale thresholds for 10 available points and honor legal min_bid (e.g. 4 in 6p 2v2v2).
                    if effective_score >= 13.5 {
                        7
                    } else if effective_score >= 10.8 {
                        6
                    } else if effective_score >= 7.5 {
                        5
                    } else if effective_score >= 5.5 && high_bid_is_none {
                        if opening_min <= 4 || effective_score >= 6.5 {
                            opening_min
                        } else {
                            0
                        }
                    } else {
                        0
                    }
                } else {
                    // 13-point Pitch: bidder picks up stock cards + partner, so ~7+ warrants 6-9.
                    if effective_score >= 13.5 {
                        9
                    } else if effective_score >= 11.0 {
                        8
                    } else if effective_score >= 9.0 {
                        7
                    } else if effective_score >= 7.0 {
                        6
                    } else if effective_score >= 5.5 && high_bid_is_none {
                        if opening_min <= 5 || effective_score >= opening_min as f64 {
                            opening_min
                        } else {
                            0
                        }
                    } else {
                        0
                    }
                }
            };

            if let (Some(min_b), Some(max_b)) = (legal_min_bid, legal_max_bid) {
                if !can_pass {
                    return Some(json!({ "action": "bid", "amount": min_b }));
                }
                if target_bid >= min_b {
                    return Some(json!({ "action": "bid", "amount": target_bid.min(max_b) }));
                }
            }
            if can_pass {
                return Some(json!({ "action": "pass" }));
            }
            legal_min_bid.map(|min_b| json!({ "action": "bid", "amount": min_b }))
        }

        "choose_trump_and_partner" => {
            let choose_act = allowed_action(view, "choose_trump")?;
            let (best_suit, _) =
                evaluate_best_suit(&hand, &mode, award_game_point, first_joker_high);
            let call_partner_required = choose_act
                .get("call_partner")
                .and_then(Value::as_bool)
                .unwrap_or(false);
            if call_partner_required {
                let eff_first_joker = choose_act
                    .get("first_joker_high")
                    .and_then(Value::as_bool)
                    .unwrap_or(first_joker_high);
                let eff_allow_call_joker = choose_act
                    .get("allow_call_joker")
                    .and_then(Value::as_bool)
                    .unwrap_or(allow_call_joker_rule);
                let partner_rank = choose_best_partner_call(
                    &hand,
                    best_suit,
                    &mode,
                    eff_first_joker,
                    eff_allow_call_joker,
                );
                return Some(json!({
                    "action": "choose_trump",
                    "suit": suit_wire(best_suit),
                    "call_partner_rank": partner_rank,
                }));
            }
            Some(json!({
                "action": "choose_trump",
                "suit": suit_wire(best_suit),
            }))
        }

        "kitty" => {
            let pass_act = allowed_action(view, "kitty_pass");
            let draw_act = allowed_action(view, "kitty_draw");
            let done_act = allowed_action(view, "kitty_done");

            if let Some(pass_info) = pass_act {
                let targets = parse_kitty_targets(pass_info);
                let partner_hand_count = pass_info
                    .get("partner_hand_count")
                    .and_then(Value::as_u64)
                    .unwrap_or(0) as usize;

                // 1. Pass first to whichever teammate still needs cards to reach keep_cards.
                if let Some(needy) = targets
                    .iter()
                    .filter(|t| t.hand_count < keep_cards)
                    .min_by_key(|t| t.hand_count)
                {
                    return Some(json!({ "action": "kitty_pass", "to": needy.seat }));
                }
                if targets.is_empty() && partner_hand_count < keep_cards {
                    return Some(json!({ "action": "kitty_pass" }));
                }

                // 2. Offer the pack back once to an original sender after auto-filling or
                //    turning at least one card. A second handoff means they want us to finish.
                let passes = parse_kitty_passes(&state["exchange_log"]);
                if let Some(last) = passes.last()
                    && last.to == seat
                    && stock_count < last.kitty_remaining
                {
                    if let Some(sender) = targets.iter().find(|t| {
                        passes.iter().any(|p| p.from == t.seat)
                            && !passes.iter().any(|p| p.to == t.seat)
                    }) {
                        return Some(json!({ "action": "kitty_pass", "to": sender.seat }));
                    }
                }
            }

            if draw_act.is_some() {
                return Some(json!({ "action": "kitty_draw" }));
            }
            if let Some(pass_info) = pass_act {
                let targets = parse_kitty_targets(pass_info);
                if let Some(first) = targets.first() {
                    return Some(json!({ "action": "kitty_pass", "to": first.seat }));
                }
                return Some(json!({ "action": "kitty_pass" }));
            }
            if done_act.is_some() {
                return Some(json!({ "action": "kitty_done" }));
            }
            None
        }

        "exchange" => {
            let disc_act = allowed_action(view, "discard")?;
            let trump = parse_suit(state.get("trump")).unwrap_or(Suit::Hearts);
            let min_discard = disc_act
                .get("min_cards")
                .and_then(Value::as_u64)
                .unwrap_or(0) as usize;
            let max_discard = disc_act
                .get("max_cards")
                .and_then(Value::as_u64)
                .map(|n| n as usize)
                .unwrap_or(min_discard);
            let stock_available = disc_act
                .get("stock_available")
                .and_then(Value::as_u64)
                .unwrap_or(0) as usize;
            let discardable: HashSet<CardId> =
                parse_u32_vec(disc_act.get("discardable_card_ids"))
                    .into_iter()
                    .collect();
            let mandatory: HashSet<CardId> =
                parse_u32_vec(disc_act.get("mandatory_discard_card_ids"))
                    .into_iter()
                    .collect();

            let mut candidates: Vec<Card> = hand
                .iter()
                .copied()
                .filter(|c| discardable.contains(&c.id))
                .collect();

            // Strictly obey Rust validate_discard hierarchy:
            // mandatory -> bucket 0 (non-trump) -> bucket 1 (non-point trump) -> bucket 2 (point trump)
            candidates.sort_by_key(|c| {
                let mand = if mandatory.contains(&c.id) { 0 } else { 1 };
                let bucket = discard_bucket(*c, trump, &mode);
                let pts = point_value(*c, trump, &mode);
                let keep = card_keep_score(*c, trump, &mode);
                (mand, bucket, pts, keep, c.id)
            });

            let non_trump_count = candidates
                .iter()
                .filter(|c| !is_trump(**c, trump, &mode))
                .count();
            let desired_count = if effective_trump_only {
                min_discard
            } else if stock_available > 0 {
                non_trump_count.max(min_discard).min(max_discard)
            } else {
                min_discard
            };
            let clamped = desired_count.max(min_discard).min(candidates.len());
            let chosen_ids: Vec<CardId> = candidates.iter().take(clamped).map(|c| c.id).collect();
            Some(json!({ "action": "discard", "card_ids": chosen_ids }))
        }

        "play" => {
            if allowed_action(view, "announce_out").is_some() {
                return Some(json!({ "action": "announce_out" }));
            }
            let play_act = allowed_action(view, "play_card")?;
            let playable_ids = parse_u32_vec(play_act.get("playable_card_ids"));
            if playable_ids.is_empty() {
                return None;
            }
            let trump = parse_suit(state.get("trump")).unwrap_or(Suit::Hearts);
            let playable_set: HashSet<CardId> = playable_ids.iter().copied().collect();
            let legal_cards: Vec<Card> = hand
                .iter()
                .copied()
                .filter(|c| playable_set.contains(&c.id))
                .collect();
            if legal_cards.is_empty() {
                return Some(json!({ "action": "play_card", "card_id": playable_ids[0] }));
            }

            let chosen = choose_play_card(
                seat,
                &legal_cards,
                state,
                &seats,
                trump,
                &mode,
                first_joker_high,
                low_to_captor,
                call_partner,
                six_player_teams,
            );
            Some(json!({ "action": "play_card", "card_id": chosen.id }))
        }

        "hand_summary" => {
            if allowed_action(view, "next_hand").is_some() {
                return Some(json!({ "action": "next_hand" }));
            }
            None
        }

        _ => None,
    }
}

struct KittyTarget {
    seat: String,
    hand_count: usize,
}

struct KittyPassRecord {
    from: String,
    to: String,
    kitty_remaining: usize,
}

fn parse_kitty_targets(pass_info: &Value) -> Vec<KittyTarget> {
    if let Some(arr) = pass_info.get("targets").and_then(Value::as_array)
        && !arr.is_empty()
    {
        return arr
            .iter()
            .filter_map(|entry| {
                let seat = entry.get("seat").and_then(Value::as_str)?.to_owned();
                let hand_count = entry
                    .get("hand_count")
                    .and_then(Value::as_u64)
                    .unwrap_or(0) as usize;
                Some(KittyTarget { seat, hand_count })
            })
            .collect();
    }
    if let Some(seat) = pass_info.get("to").and_then(Value::as_str) {
        let hand_count = pass_info
            .get("partner_hand_count")
            .and_then(Value::as_u64)
            .unwrap_or(0) as usize;
        return vec![KittyTarget {
            seat: seat.to_owned(),
            hand_count,
        }];
    }
    Vec::new()
}

fn parse_kitty_passes(exchange_log: &Value) -> Vec<KittyPassRecord> {
    exchange_log
        .as_array()
        .map(|arr| {
            arr.iter()
                .filter_map(|entry| {
                    if entry.get("kind").and_then(Value::as_str) != Some("kitty_pass") {
                        return None;
                    }
                    let from = entry.get("from").and_then(Value::as_str)?.to_owned();
                    let to = entry.get("to").and_then(Value::as_str)?.to_owned();
                    let kitty_remaining = entry
                        .get("kitty_remaining")
                        .and_then(Value::as_u64)? as usize;
                    Some(KittyPassRecord {
                        from,
                        to,
                        kitty_remaining,
                    })
                })
                .collect()
        })
        .unwrap_or_default()
}

fn parse_suit(value: Option<&Value>) -> Option<Suit> {
    match value?.as_str()? {
        "clubs" => Some(Suit::Clubs),
        "diamonds" => Some(Suit::Diamonds),
        "hearts" => Some(Suit::Hearts),
        "spades" => Some(Suit::Spades),
        _ => None,
    }
}

fn suit_wire(suit: Suit) -> &'static str {
    match suit {
        Suit::Clubs => "clubs",
        Suit::Diamonds => "diamonds",
        Suit::Hearts => "hearts",
        Suit::Spades => "spades",
    }
}

fn is_trump(card: Card, trump: Suit, mode: &str) -> bool {
    match card.face {
        CardFace::Joker { .. } => mode != "three",
        CardFace::Standard { suit, rank } => {
            if suit == trump {
                return true;
            }
            if suit == trump.same_color_partner() {
                if rank == Rank::Jack && mode != "three" {
                    return true;
                }
                if rank == Rank::Three && mode == "thirteen" {
                    return true;
                }
            }
            false
        }
    }
}

fn point_value(card: Card, trump: Suit, mode: &str) -> i32 {
    match card.face {
        CardFace::Joker { .. } => {
            if mode == "three" {
                0
            } else {
                1
            }
        }
        CardFace::Standard { suit, rank } if suit == trump => match rank {
            Rank::Three => {
                if mode == "three" {
                    0
                } else {
                    3
                }
            }
            Rank::Ace | Rank::Jack | Rank::Two => 1,
            Rank::Ten => {
                if mode == "three" {
                    0
                } else {
                    1
                }
            }
            _ => 0,
        },
        CardFace::Standard { suit, rank } if suit == trump.same_color_partner() => {
            if rank == Rank::Jack && mode != "three" {
                1
            } else if rank == Rank::Three && mode == "thirteen" {
                3
            } else {
                0
            }
        }
        _ => 0,
    }
}

fn is_named_point_card(card: Card, trump: Suit, mode: &str) -> bool {
    point_value(card, trump, mode) > 0
}

fn trump_strength(card: Card, trump: Suit, mode: &str, first_joker_high: bool) -> Option<i32> {
    if !is_trump(card, trump, mode) {
        return None;
    }
    match card.face {
        CardFace::Joker {
            joker: JokerKind::High,
        } => Some(if first_joker_high { 11 } else { 12 }),
        CardFace::Joker {
            joker: JokerKind::Low,
        } => Some(11),
        CardFace::Standard { suit, rank } if suit == trump => Some(match rank {
            Rank::Ace => 17,
            Rank::King => 16,
            Rank::Queen => 15,
            Rank::Jack => 14,
            Rank::Ten => 10,
            Rank::Nine => 9,
            Rank::Eight => 8,
            Rank::Seven => 7,
            Rank::Six => 6,
            Rank::Five => 5,
            Rank::Four => 4,
            Rank::Three => 3,
            Rank::Two => 1,
        }),
        CardFace::Standard { suit, rank } if suit == trump.same_color_partner() => match rank {
            Rank::Jack => Some(13),
            Rank::Three => Some(2),
            _ => None,
        },
        _ => None,
    }
}

fn effective_suit(card: Card, trump: Suit, mode: &str) -> Suit {
    if is_trump(card, trump, mode) {
        trump
    } else {
        card.suit().unwrap_or(trump)
    }
}

fn discard_bucket(card: Card, trump: Suit, mode: &str) -> i32 {
    if !is_trump(card, trump, mode) {
        0
    } else if !is_named_point_card(card, trump, mode) {
        1
    } else {
        2
    }
}

fn card_keep_score(card: Card, trump: Suit, mode: &str) -> i32 {
    if let Some(str_val) = trump_strength(card, trump, mode, true) {
        let point_bonus = if is_named_point_card(card, trump, mode) {
            20
        } else {
            0
        };
        100 + point_bonus + str_val
    } else {
        card.rank().map(|r| r as i32).unwrap_or(0)
    }
}

fn evaluate_best_suit(
    hand: &[Card],
    mode: &str,
    award_game_point: bool,
    first_joker_high: bool,
) -> (Suit, f64) {
    let mut best_suit = Suit::Hearts;
    let mut best_score = -1.0_f64;

    if mode == "three" {
        for suit in Suit::ALL {
            let mut score = 0.0_f64;
            let mut trump_count = 0usize;
            for &card in hand {
                let CardFace::Standard {
                    suit: card_suit,
                    rank,
                } = card.face
                else {
                    continue;
                };
                if card_suit == suit {
                    trump_count += 1;
                    score += match rank {
                        Rank::Ace => 2.2,
                        Rank::King => 1.6,
                        Rank::Queen => 1.1,
                        Rank::Jack => 1.4,
                        Rank::Ten => {
                            if award_game_point {
                                1.1
                            } else {
                                0.7
                            }
                        }
                        Rank::Two => 1.2,
                        Rank::Nine | Rank::Eight | Rank::Seven => 0.55,
                        // 3 of trump is worth 0 points in 4-point Pitch.
                        Rank::Six | Rank::Five | Rank::Four | Rank::Three => 0.50,
                    };
                } else {
                    score += match rank {
                        Rank::Ace => {
                            if award_game_point {
                                0.60
                            } else {
                                0.35
                            }
                        }
                        Rank::King => {
                            if award_game_point {
                                0.25
                            } else {
                                0.15
                            }
                        }
                        Rank::Ten => {
                            if award_game_point {
                                0.15
                            } else {
                                0.0
                            }
                        }
                        _ => 0.0,
                    };
                }
            }
            if trump_count >= 3 {
                score += 0.6 + (trump_count - 3) as f64;
            }
            if score > best_score {
                best_score = score;
                best_suit = suit;
            }
        }
        return (best_suit, best_score);
    }

    for suit in Suit::ALL {
        let mut score = 0.0_f64;
        let mut trump_count = 0usize;
        for &card in hand {
            if let Some(str_val) = trump_strength(card, suit, mode, first_joker_high) {
                trump_count += 1;
                score += match str_val {
                    17 => 2.6, // Ace
                    16 => 2.0, // King
                    15 => 1.4, // Queen
                    14 => 1.7, // Jack (+1)
                    13 => 1.5, // Off-Jack (+1)
                    12 => 2.0, // High Joker (+1)
                    11 => 1.7, // Low/Equal Joker (+1)
                    10 => 1.2, // 10 (+1 + game)
                    3 => 1.3,  // 3 (+3)
                    2 => 1.1,  // Off-3 (+3)
                    1 => 0.9,  // 2 (Low)
                    _ => 0.65,
                };
            } else if card.rank() == Some(Rank::Ace) {
                score += 0.35;
            }
        }
        if trump_count >= 4 {
            score += (trump_count - 3) as f64 * 0.9;
        }
        if score > best_score {
            best_score = score;
            best_suit = suit;
        }
    }
    (best_suit, best_score)
}

fn choose_best_partner_call(
    hand: &[Card],
    trump: Suit,
    mode: &str,
    first_joker_high: bool,
    allow_call_joker: bool,
) -> &'static str {
    let off_suit = trump.same_color_partner();
    let has_std = |s: Suit, r: Rank| {
        hand.iter()
            .any(|c| c.suit() == Some(s) && c.rank() == Some(r))
    };
    let has_joker = |j: JokerKind| hand.iter().any(|c| c.joker() == Some(j));
    let joker_count = hand.iter().filter(|c| c.joker().is_some()).count();

    if !has_std(trump, Rank::Ace) {
        return "ace";
    }
    if !has_std(trump, Rank::King) {
        return "king";
    }
    if !has_std(trump, Rank::Queen) {
        return "queen";
    }
    if !has_std(trump, Rank::Jack) {
        return "jack";
    }
    if mode != "three" && !has_std(off_suit, Rank::Jack) {
        return "off_jack";
    }
    if mode != "three" && allow_call_joker {
        if first_joker_high {
            if joker_count < 2 {
                return "joker";
            }
        } else {
            if !has_joker(JokerKind::High) {
                return "high_joker";
            }
            if !has_joker(JokerKind::Low) {
                return "low_joker";
            }
        }
    }
    if !has_std(trump, Rank::Ten) {
        return "ten";
    }
    if !has_std(trump, Rank::Three) {
        return "three";
    }
    if mode == "thirteen" && !has_std(off_suit, Rank::Three) {
        return "off_three";
    }
    if !has_std(trump, Rank::Two) {
        return "two";
    }
    for (rank, key) in [
        (Rank::Nine, "nine"),
        (Rank::Eight, "eight"),
        (Rank::Seven, "seven"),
        (Rank::Six, "six"),
        (Rank::Five, "five"),
        (Rank::Four, "four"),
    ] {
        if !has_std(trump, rank) {
            return key;
        }
    }
    "alone"
}

fn pitch_beats(
    candidate: Card,
    current_best: Card,
    led_suit: Suit,
    trump: Suit,
    mode: &str,
    first_joker_high: bool,
) -> bool {
    let cand_t = trump_strength(candidate, trump, mode, first_joker_high);
    let best_t = trump_strength(current_best, trump, mode, first_joker_high);
    match (best_t, cand_t) {
        (Some(b), Some(c)) => c > b,
        (None, Some(_)) => true,
        (Some(_), None) => false,
        (None, None) => {
            let cand_suit = effective_suit(candidate, trump, mode);
            let best_suit = effective_suit(current_best, trump, mode);
            if cand_suit == led_suit && best_suit != led_suit {
                true
            } else if cand_suit == led_suit && best_suit == led_suit {
                candidate.rank().map(|r| r as i32).unwrap_or(0)
                    > current_best.rank().map(|r| r as i32).unwrap_or(0)
            } else {
                false
            }
        }
    }
}

struct TrickPlay {
    seat: String,
    card: Card,
}

#[allow(clippy::too_many_arguments)]
fn choose_play_card(
    seat: &str,
    legal_cards: &[Card],
    state: &Value,
    seats: &[String],
    trump: Suit,
    mode: &str,
    first_joker_high: bool,
    low_to_captor: bool,
    call_partner: bool,
    six_player_teams: &str,
) -> Card {
    let mut ordered_high = legal_cards.to_vec();
    ordered_high.sort_by(|a, b| {
        card_keep_score(*b, trump, mode)
            .cmp(&card_keep_score(*a, trump, mode))
            .then_with(|| a.id.cmp(&b.id))
    });
    let mut ordered_low = legal_cards.to_vec();
    ordered_low.sort_by(|a, b| {
        card_keep_score(*a, trump, mode)
            .cmp(&card_keep_score(*b, trump, mode))
            .then_with(|| a.id.cmp(&b.id))
    });

    let trick: Vec<TrickPlay> = state
        .get("current_trick")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(|p| {
                    let s = p.get("seat").and_then(Value::as_str)?.to_owned();
                    let c = parse_card(p.get("card")?)?;
                    Some(TrickPlay { seat: s, card: c })
                })
                .collect()
        })
        .unwrap_or_default();

    let high_bidder = state
        .get("auction")
        .and_then(|a| a.get("high_bidder"))
        .and_then(Value::as_str);
    let you_are_partner = state
        .get("you_are_partner")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let partner_revealed = state
        .get("partner_revealed")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let partner_seat = state.get("partner_seat").and_then(Value::as_str);

    // Leading a fresh trick.
    let Some(first_play) = trick.first() else {
        let is_bidding_side = high_bidder == Some(seat) || you_are_partner;
        if is_bidding_side
            && let Some(&top) = ordered_high.first()
            && trump_strength(top, trump, mode, first_joker_high).is_some()
        {
            return top;
        }
        if let Some(&safe_lead) = ordered_high
            .iter()
            .find(|c| !is_named_point_card(**c, trump, mode))
        {
            return safe_lead;
        }
        return ordered_high[0];
    };

    let led_suit = effective_suit(first_play.card, trump, mode);
    let mut winning_play = first_play;
    for play in trick.iter().skip(1) {
        if pitch_beats(
            play.card,
            winning_play.card,
            led_suit,
            trump,
            mode,
            first_joker_high,
        ) {
            winning_play = play;
        }
    }

    // Check if our partner/teammate is currently winning (respects 4p 2v2, 5p called partner,
    // 6p 3v3, and 6p 2v2v2 where the two defending pairs are opponents to each other).
    let fixed_teams = !call_partner && (seats.len() == 4 || seats.len() == 6);
    let partner_is_winning = if fixed_teams {
        let my_idx = seats.iter().position(|s| s == seat);
        let win_idx = seats.iter().position(|s| s == &winning_play.seat);
        match (my_idx, win_idx) {
            (Some(mi), Some(wi)) => {
                let modulus = if seats.len() == 6 && six_player_teams == "2v2v2" {
                    3
                } else {
                    2
                };
                winning_play.seat != seat && (mi % modulus == wi % modulus)
            }
            _ => false,
        }
    } else if you_are_partner && high_bidder == Some(winning_play.seat.as_str()) {
        true
    } else if high_bidder == Some(seat)
        && partner_revealed
        && partner_seat == Some(winning_play.seat.as_str())
    {
        true
    } else if high_bidder != Some(seat) && !you_are_partner && partner_revealed {
        high_bidder != Some(winning_play.seat.as_str())
            && partner_seat != Some(winning_play.seat.as_str())
    } else {
        false
    };

    if partner_is_winning {
        // Account for seats that are out of trump / skipped (hand_counts == 0).
        let already_played: HashSet<&str> = trick.iter().map(|p| p.seat.as_str()).collect();
        let hand_counts: HashMap<&str, u64> = state
            .get("hand_counts")
            .and_then(Value::as_object)
            .map(|obj| {
                obj.iter()
                    .filter_map(|(k, v)| Some((k.as_str(), v.as_u64()?)))
                    .collect()
            })
            .unwrap_or_default();
        let is_playing_last = !seats.iter().any(|s| {
            s != seat
                && !already_played.contains(s.as_str())
                && hand_counts.get(s.as_str()).copied().unwrap_or(0) > 0
        });
        let partner_holds_boss_ace =
            winning_play.card.suit() == Some(trump) && winning_play.card.rank() == Some(Rank::Ace);

        if is_playing_last || partner_holds_boss_ace {
            let best_feed = legal_cards
                .iter()
                .filter_map(|&card| {
                    let prio = feed_priority(card, trump, mode, low_to_captor)?;
                    Some((card, prio))
                })
                .max_by(|(ca, pa), (cb, pb)| {
                    pa.cmp(pb)
                        .then_with(|| {
                            card_keep_score(*cb, trump, mode).cmp(&card_keep_score(*ca, trump, mode))
                        })
                        .then_with(|| cb.id.cmp(&ca.id))
                });
            if let Some((card, _)) = best_feed {
                return card;
            }
        }

        if let Some(&low_non_point) = ordered_low
            .iter()
            .find(|c| !is_named_point_card(**c, trump, mode))
        {
            return low_non_point;
        }
        return ordered_low[0];
    }

    // Opponent is winning: win with cheapest beating card if available.
    let mut winners: Vec<Card> = legal_cards
        .iter()
        .copied()
        .filter(|&c| {
            pitch_beats(
                c,
                winning_play.card,
                led_suit,
                trump,
                mode,
                first_joker_high,
            )
        })
        .collect();
    winners.sort_by(|a, b| {
        card_keep_score(*a, trump, mode)
            .cmp(&card_keep_score(*b, trump, mode))
            .then_with(|| a.id.cmp(&b.id))
    });
    if let Some(&cheapest_winner) = winners.first() {
        return cheapest_winner;
    }

    // Cannot beat: when "two takes itself" (!low_to_captor), sloughing the 2 of trump keeps its point!
    if !low_to_captor
        && let Some(&deuce) = legal_cards
            .iter()
            .find(|c| c.suit() == Some(trump) && c.rank() == Some(Rank::Two))
    {
        return deuce;
    }
    if let Some(&cheap_dump) = ordered_low
        .iter()
        .find(|c| !is_named_point_card(**c, trump, mode))
    {
        return cheap_dump;
    }
    ordered_low[0]
}

fn feed_priority(card: Card, trump: Suit, mode: &str, low_to_captor: bool) -> Option<i32> {
    // Never feed the boss Ace of trump onto partner's already-winning trick.
    if card.suit() == Some(trump) && card.rank() == Some(Rank::Ace) {
        return None;
    }
    if mode == "three" {
        if card.rank() == Some(Rank::Ten) {
            return Some(30);
        }
        if card.suit() == Some(trump) && card.rank() == Some(Rank::Jack) {
            return Some(25);
        }
        if low_to_captor && card.suit() == Some(trump) && card.rank() == Some(Rank::Two) {
            return Some(20);
        }
        return None;
    }
    let pts = point_value(card, trump, mode);
    if pts >= 3 {
        return Some(40);
    }
    if card.suit() == Some(trump) && card.rank() == Some(Rank::Ten) {
        return Some(30);
    }
    if pts <= 0 {
        return None;
    }
    if card.suit() == Some(trump) && card.rank() == Some(Rank::Two) {
        return Some(if low_to_captor { 28 } else { 10 });
    }
    if card.suit() == Some(trump.same_color_partner()) && card.rank() == Some(Rank::Jack) {
        return Some(22);
    }
    if card.suit() == Some(trump) && card.rank() == Some(Rank::Jack) {
        return Some(18);
    }
    if card.joker().is_some() {
        return Some(15);
    }
    Some(12)
}
