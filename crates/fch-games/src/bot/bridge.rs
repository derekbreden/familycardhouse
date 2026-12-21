use super::{allowed_action, parse_card, parse_cards, parse_u32_vec};
use fch_core::{Card, CardId, Rank, SeatView, Suit};
use serde_json::{Value, json};
use std::collections::{BTreeMap, HashSet};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Strain {
    Clubs,
    Diamonds,
    Hearts,
    Spades,
    NoTrump,
}

impl Strain {
    fn parse(s: &str) -> Option<Self> {
        match s {
            "clubs" => Some(Self::Clubs),
            "diamonds" => Some(Self::Diamonds),
            "hearts" => Some(Self::Hearts),
            "spades" => Some(Self::Spades),
            "notrump" => Some(Self::NoTrump),
            _ => None,
        }
    }

    fn from_suit(suit: Suit) -> Self {
        match suit {
            Suit::Clubs => Self::Clubs,
            Suit::Diamonds => Self::Diamonds,
            Suit::Hearts => Self::Hearts,
            Suit::Spades => Self::Spades,
        }
    }

    fn as_str(self) -> &'static str {
        match self {
            Self::Clubs => "clubs",
            Self::Diamonds => "diamonds",
            Self::Hearts => "hearts",
            Self::Spades => "spades",
            Self::NoTrump => "notrump",
        }
    }

    fn trump_suit(self) -> Option<Suit> {
        match self {
            Self::Clubs => Some(Suit::Clubs),
            Self::Diamonds => Some(Suit::Diamonds),
            Self::Hearts => Some(Suit::Hearts),
            Self::Spades => Some(Suit::Spades),
            Self::NoTrump => None,
        }
    }

    fn is_major(self) -> bool {
        matches!(self, Self::Hearts | Self::Spades)
    }

    fn is_minor(self) -> bool {
        matches!(self, Self::Clubs | Self::Diamonds)
    }
}

pub(crate) fn choose(view: &SeatView) -> Option<Value> {
    let seat = view.seat.as_deref()?;
    let state = &view.state;

    match view.phase.as_str() {
        "auction" => choose_auction(seat, view, state),

        "play" => {
            if let Some(claim) = state.get("pending_claim").filter(|v| v.is_object()) {
                let can_accept = allowed_action(view, "accept_claim").is_some();
                let can_reject = allowed_action(view, "reject_claim").is_some();
                if can_accept || can_reject {
                    if should_accept_claim(seat, state, claim) {
                        if can_accept {
                            return Some(json!({ "action": "accept_claim" }));
                        }
                    } else if can_reject {
                        return Some(json!({ "action": "reject_claim" }));
                    }
                    return can_accept.then(|| json!({ "action": "accept_claim" }));
                }
            }

            let play_act = allowed_action(view, "play_card")?;
            let playable_ids = parse_u32_vec(play_act.get("playable_card_ids"));
            if playable_ids.is_empty() {
                return None;
            }
            let from_seat = play_act
                .get("from_seat")
                .and_then(Value::as_str)
                .unwrap_or(seat);

            let your_hand = parse_cards(&state["your_hand"]);
            let dummy_hand = parse_cards(&state["dummy_hand"]);
            let playable_set: HashSet<CardId> = playable_ids.iter().copied().collect();

            let primary_pool = if from_seat == seat {
                &your_hand
            } else {
                &dummy_hand
            };
            let mut legal_cards: Vec<Card> = primary_pool
                .iter()
                .copied()
                .filter(|c| playable_set.contains(&c.id))
                .collect();
            if legal_cards.is_empty() {
                legal_cards = your_hand
                    .iter()
                    .chain(dummy_hand.iter())
                    .copied()
                    .filter(|c| playable_set.contains(&c.id))
                    .collect();
            }
            if legal_cards.is_empty() {
                return Some(json!({ "action": "play_card", "card_id": playable_ids[0] }));
            }

            let chosen = choose_play_card(from_seat, &legal_cards, state);
            Some(json!({ "action": "play_card", "card_id": chosen.id }))
        }

        "hand_summary" => {
            if allowed_action(view, "next_hand").is_some() {
                return Some(json!({ "action": "next_hand" }));
            }
            if allowed_action(view, "next_deal").is_some() {
                return Some(json!({ "action": "next_deal" }));
            }
            None
        }

        _ => None,
    }
}

fn bridge_partners(state: &Value, seat_a: &str, seat_b: &str) -> bool {
    if seat_a == seat_b {
        return true;
    }
    if let Some(partnerships) = state.get("partnerships").and_then(Value::as_object) {
        let in_pair = |key: &str| {
            partnerships
                .get(key)
                .and_then(Value::as_array)
                .is_some_and(|arr| {
                    let has_a = arr.iter().any(|v| v.as_str() == Some(seat_a));
                    let has_b = arr.iter().any(|v| v.as_str() == Some(seat_b));
                    has_a && has_b
                })
        };
        if partnerships.contains_key("NS") && partnerships.contains_key("EW") {
            return in_pair("NS") || in_pair("EW");
        }
    }
    if let Some(seats) = state.get("seats").and_then(Value::as_array) {
        let ia = seats.iter().position(|v| v.as_str() == Some(seat_a));
        let ib = seats.iter().position(|v| v.as_str() == Some(seat_b));
        if let (Some(a), Some(b)) = (ia, ib) {
            return a % 2 == b % 2;
        }
    }
    false
}

fn hcp_of(rank: Rank) -> i32 {
    match rank {
        Rank::Ace => 4,
        Rank::King => 3,
        Rank::Queen => 2,
        Rank::Jack => 1,
        _ => 0,
    }
}

fn suit_priority(suit: Suit) -> u8 {
    match suit {
        Suit::Clubs => 0,
        Suit::Diamonds => 1,
        Suit::Hearts => 2,
        Suit::Spades => 3,
    }
}

fn choose_auction(seat: &str, view: &SeatView, state: &Value) -> Option<Value> {
    let can_pass = allowed_action(view, "pass").is_some();
    let pass_val = || can_pass.then(|| json!({ "action": "pass" }));

    let Some(bid_act) = allowed_action(view, "bid") else {
        return pass_val();
    };
    let options: Vec<(u8, Strain)> = bid_act
        .get("options")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(|o| {
                    let level = o.get("level").and_then(Value::as_u64)? as u8;
                    let strain = Strain::parse(o.get("strain").and_then(Value::as_str)?)?;
                    Some((level, strain))
                })
                .collect()
        })
        .unwrap_or_default();

    let legal_bid = |level: u8, strain: Strain| -> Option<Value> {
        options
            .contains(&(level, strain))
            .then(|| json!({ "action": "bid", "level": level, "strain": strain.as_str() }))
    };

    let cheapest_bid = |strain: Strain, max_level: u8| -> Option<Value> {
        options
            .iter()
            .filter(|&&(lvl, st)| st == strain && lvl <= max_level)
            .min_by_key(|&&(lvl, _)| lvl)
            .map(|&(lvl, st)| json!({ "action": "bid", "level": lvl, "strain": st.as_str() }))
    };

    let hand = parse_cards(&state["your_hand"]);
    let hcp: i32 = hand.iter().filter_map(|c| c.rank()).map(hcp_of).sum();

    let mut suit_len = [0usize; 4];
    let mut suit_hcp = [0i32; 4];
    for card in &hand {
        if let (Some(suit), Some(rank)) = (card.suit(), card.rank()) {
            let idx = suit_priority(suit) as usize;
            suit_len[idx] += 1;
            suit_hcp[idx] += hcp_of(rank);
        }
    }
    let len_of = |s: Suit| suit_len[suit_priority(s) as usize];
    let hcp_of_suit = |s: Suit| suit_hcp[suit_priority(s) as usize];

    let mut sorted_lens = suit_len;
    sorted_lens.sort_unstable();
    let is_balanced = sorted_lens[0] >= 2 && sorted_lens.iter().filter(|&&l| l == 2).count() <= 1;
    let has_shortness = sorted_lens[0] <= 1;

    let longest_suit = Suit::ALL
        .into_iter()
        .max_by(|&a, &b| {
            len_of(a)
                .cmp(&len_of(b))
                .then_with(|| hcp_of_suit(a).cmp(&hcp_of_suit(b)))
                .then_with(|| suit_priority(a).cmp(&suit_priority(b)))
        })
        .unwrap_or(Suit::Spades);
    let longest_strain = Strain::from_suit(longest_suit);

    let auction = &state["auction"];
    let high_bid = auction.get("high_bid").filter(|v| v.is_object());

    // 1. Opening bid
    let Some(hb) = high_bid else {
        if is_balanced
            && (20..=21).contains(&hcp)
            && let Some(b) = legal_bid(2, Strain::NoTrump)
        {
            return Some(b);
        }
        if is_balanced
            && (15..=17).contains(&hcp)
            && len_of(longest_suit) <= 5
            && let Some(b) = legal_bid(1, Strain::NoTrump)
        {
            return Some(b);
        }
        if hcp >= 12 {
            if len_of(Suit::Spades) >= 5
                && let Some(b) = legal_bid(1, Strain::Spades)
            {
                return Some(b);
            }
            if len_of(Suit::Hearts) >= 5
                && let Some(b) = legal_bid(1, Strain::Hearts)
            {
                return Some(b);
            }
            if let Some(b) = legal_bid(1, longest_strain) {
                return Some(b);
            }
        }
        return pass_val();
    };

    let hb_seat = hb.get("seat").and_then(Value::as_str).unwrap_or("");
    let hb_level = hb.get("level").and_then(Value::as_u64).unwrap_or(1) as u8;
    let Some(hb_strain) = hb
        .get("strain")
        .and_then(Value::as_str)
        .and_then(Strain::parse)
    else {
        return pass_val();
    };

    let my_bid_count = auction
        .get("history")
        .and_then(Value::as_array)
        .map(|hist| {
            hist.iter()
                .filter(|entry| {
                    entry.get("seat").and_then(Value::as_str) == Some(seat)
                        && entry
                            .get("call")
                            .and_then(|c| c.get("call"))
                            .and_then(Value::as_str)
                            == Some("bid")
                })
                .count()
        })
        .unwrap_or(0);

    let partner_leads = hb_seat != seat && bridge_partners(state, hb_seat, seat);

    // 2. Responding / raising partner's bid (capped at 1 rebid so auctions never ping-pong)
    if partner_leads {
        if my_bid_count > 1 {
            return pass_val();
        }
        if hb_strain == Strain::NoTrump {
            if hb_level == 1 {
                if hcp >= 10
                    && len_of(longest_suit) >= 6
                    && longest_strain.is_major()
                    && let Some(b) = legal_bid(4, longest_strain)
                {
                    return Some(b);
                }
                if hcp >= 10
                    && let Some(b) = legal_bid(3, Strain::NoTrump)
                {
                    return Some(b);
                }
                if hcp >= 8
                    && let Some(b) = legal_bid(2, Strain::NoTrump)
                {
                    return Some(b);
                }
            } else if hb_level == 2
                && hcp >= 16
                && let Some(b) = legal_bid(3, Strain::NoTrump)
            {
                return Some(b);
            }
            return pass_val();
        }

        if hb_level == 1 {
            if hb_strain.is_major()
                && let Some(trump_suit) = hb_strain.trump_suit()
                && len_of(trump_suit) >= 3
            {
                if hcp >= 13
                    && let Some(b) = legal_bid(4, hb_strain)
                {
                    return Some(b);
                }
                if hcp >= 10
                    && let Some(b) = legal_bid(3, hb_strain)
                {
                    return Some(b);
                }
                if hcp >= 6
                    && let Some(b) = legal_bid(2, hb_strain)
                {
                    return Some(b);
                }
            }
            if hb_strain.is_minor()
                && let Some(trump_suit) = hb_strain.trump_suit()
            {
                let trump_len = len_of(trump_suit);
                if hcp >= 13
                    && (is_balanced || (!has_shortness && trump_len < 6))
                    && let Some(b) = legal_bid(3, Strain::NoTrump)
                {
                    return Some(b);
                }
                if ((trump_len >= 6 && hcp >= 13)
                    || (trump_len >= 5 && has_shortness && hcp >= 15))
                    && let Some(b) = legal_bid(5, hb_strain)
                {
                    return Some(b);
                }
                if trump_len >= 4 {
                    if hcp >= 10
                        && let Some(b) = legal_bid(3, hb_strain)
                    {
                        return Some(b);
                    }
                    if hcp >= 6
                        && let Some(b) = legal_bid(2, hb_strain)
                    {
                        return Some(b);
                    }
                }
            }
            if hcp >= 13
                && is_balanced
                && let Some(b) = legal_bid(3, Strain::NoTrump)
            {
                return Some(b);
            }
            if hcp >= 6 {
                let best_other = Suit::ALL
                    .into_iter()
                    .filter(|&s| Some(s) != hb_strain.trump_suit() && len_of(s) >= 4)
                    .max_by(|&a, &b| {
                        len_of(a)
                            .cmp(&len_of(b))
                            .then_with(|| hcp_of_suit(a).cmp(&hcp_of_suit(b)))
                            .then_with(|| suit_priority(a).cmp(&suit_priority(b)))
                    });
                if let Some(other) = best_other {
                    let max_lvl = if len_of(other) >= 5 && hcp >= 10 { 2 } else { 1 };
                    if let Some(b) = cheapest_bid(Strain::from_suit(other), max_lvl) {
                        return Some(b);
                    }
                }
                if hcp >= 11
                    && is_balanced
                    && let Some(b) = legal_bid(2, Strain::NoTrump)
                {
                    return Some(b);
                }
                if hcp <= 10
                    && let Some(b) = legal_bid(1, Strain::NoTrump)
                {
                    return Some(b);
                }
            }
            return pass_val();
        }

        if hb_level == 2 && hcp >= 13 {
            if hb_strain.is_major()
                && let Some(trump_suit) = hb_strain.trump_suit()
                && len_of(trump_suit) >= 3
                && let Some(b) = legal_bid(4, hb_strain)
            {
                return Some(b);
            }
            if hb_strain.is_minor()
                && let Some(trump_suit) = hb_strain.trump_suit()
            {
                let trump_len = len_of(trump_suit);
                let strong_distributional =
                    trump_len >= 6 || (trump_len >= 5 && has_shortness && hcp >= 15);
                if strong_distributional
                    && let Some(b) = legal_bid(5, hb_strain)
                {
                    return Some(b);
                }
                if (is_balanced || !has_shortness)
                    && let Some(b) = legal_bid(3, Strain::NoTrump)
                {
                    return Some(b);
                }
                if trump_len >= 4
                    && let Some(b) = legal_bid(3, hb_strain)
                {
                    return Some(b);
                }
            }
            if (is_balanced || !has_shortness)
                && let Some(b) = legal_bid(3, Strain::NoTrump)
            {
                return Some(b);
            }
        }

        if hb_level == 3
            && hb_strain.is_major()
            && hcp >= 15
            && let Some(trump_suit) = hb_strain.trump_suit()
            && len_of(trump_suit) >= 3
            && let Some(b) = legal_bid(4, hb_strain)
        {
            return Some(b);
        }

        return pass_val();
    }

    // 3. Competing / overcalling against opponent's bid
    if hb_seat != seat && my_bid_count == 0 {
        if hb_level == 1
            && is_balanced
            && (15..=18).contains(&hcp)
            && hb_strain
                .trump_suit()
                .is_some_and(|s| hcp_of_suit(s) >= 3)
            && let Some(b) = legal_bid(1, Strain::NoTrump)
        {
            return Some(b);
        }
        let overcall_suit = Suit::ALL
            .into_iter()
            .filter(|&s| {
                Some(s) != hb_strain.trump_suit() && len_of(s) >= 5 && hcp_of_suit(s) >= 3
            })
            .max_by(|&a, &b| {
                len_of(a)
                    .cmp(&len_of(b))
                    .then_with(|| hcp_of_suit(a).cmp(&hcp_of_suit(b)))
                    .then_with(|| suit_priority(a).cmp(&suit_priority(b)))
            });
        if let Some(oc_suit) = overcall_suit {
            let max_lvl = if hcp >= 13 { 2 } else { 1 };
            let oc_strain = Strain::from_suit(oc_suit);
            if let Some(&(lvl, _)) = options
                .iter()
                .filter(|&&(l, st)| st == oc_strain && l <= max_lvl)
                .min_by_key(|&&(l, _)| l)
                && ((lvl == 1 && hcp >= 10) || (lvl == 2 && hcp >= 13))
            {
                return Some(json!({
                    "action": "bid",
                    "level": lvl,
                    "strain": oc_strain.as_str(),
                }));
            }
        }
        if hcp >= 16
            && hb_level >= 3
            && allowed_action(view, "double").is_some()
            && hb_strain
                .trump_suit()
                .is_some_and(|s| len_of(s) >= 3 && hcp_of_suit(s) >= 4)
        {
            return Some(json!({ "action": "double" }));
        }
    }

    pass_val()
}

fn should_accept_claim(seat: &str, state: &Value, claim: &Value) -> bool {
    let remaining = claim
        .get("remaining_tricks")
        .and_then(Value::as_i64)
        .unwrap_or(0);
    let claimed = claim
        .get("tricks_claimed")
        .and_then(Value::as_i64)
        .unwrap_or(0);
    if claimed < 0 || claimed > remaining {
        return false;
    }
    if claimed == 0 {
        return true;
    }
    let offered_to_us = (remaining - claimed) as usize;
    let defensive_tricks = estimate_defensive_tricks(seat, state);
    defensive_tricks <= offered_to_us
}

struct BridgeTrickPlay {
    seat: String,
    card: Card,
}

fn parse_trick(state: &Value) -> Vec<BridgeTrickPlay> {
    state
        .get("current_trick")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(|p| {
                    let seat = p.get("seat").and_then(Value::as_str)?.to_owned();
                    let card = parse_card(p.get("card")?)?;
                    Some(BridgeTrickPlay { seat, card })
                })
                .collect()
        })
        .unwrap_or_default()
}

fn contract_trump(state: &Value) -> Option<Suit> {
    state
        .get("contract")
        .and_then(|c| c.get("strain"))
        .and_then(Value::as_str)
        .and_then(Strain::parse)
        .and_then(Strain::trump_suit)
}

fn estimate_defensive_tricks(seat: &str, state: &Value) -> usize {
    let trump_suit = contract_trump(state);
    let dummy_exposed = state
        .get("dummy_exposed")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let dummy_cards: Option<Vec<Card>> = if dummy_exposed && state["dummy_hand"].is_array() {
        Some(parse_cards(&state["dummy_hand"]))
    } else {
        None
    };
    let dummy_trump_count = trump_suit
        .and_then(|t| {
            dummy_cards
                .as_ref()
                .map(|cards| cards.iter().filter(|c| c.suit() == Some(t)).count())
        })
        .unwrap_or(0);

    let hand = parse_cards(&state["your_hand"]);
    let trick = parse_trick(state);
    let mut tricks = 0usize;
    let mut consumed_trick_card_id: Option<CardId> = None;

    // 1. In-progress trick: count if our side is already locked into winning it,
    //    or we play 4th and can beat the current winner.
    if let Some(first_play) = trick.first() {
        let led_suit = first_play.card.suit();
        let mut winning_play = first_play;
        for play in trick.iter().skip(1) {
            if bridge_beats(play.card, winning_play.card, led_suit, trump_suit) {
                winning_play = play;
            }
        }
        if bridge_partners(state, seat, &winning_play.seat) {
            let is_locked = (trump_suit.is_some()
                && winning_play.card.suit() == trump_suit
                && winning_play.card.rank() == Some(Rank::Ace))
                || (trump_suit.is_none()
                    && winning_play.card.suit() == led_suit
                    && winning_play.card.rank() == Some(Rank::Ace))
                || trick.len() == 4
                || (trump_suit.is_some()
                    && winning_play.card.suit() == trump_suit
                    && trick.len() >= 3);
            if is_locked {
                tricks += 1;
            }
        } else if trick.len() == 3 && !trick.iter().any(|p| p.seat == seat) {
            let followers: Vec<Card> = hand
                .iter()
                .copied()
                .filter(|c| c.suit() == led_suit)
                .collect();
            let candidates = if followers.is_empty() {
                &hand
            } else {
                &followers
            };
            let cheap_winner = candidates
                .iter()
                .copied()
                .filter(|&c| bridge_beats(c, winning_play.card, led_suit, trump_suit))
                .min_by_key(|c| (c.rank().map(|r| r as u8).unwrap_or(0), c.id));
            if let Some(winner) = cheap_winner {
                tricks += 1;
                consumed_trick_card_id = Some(winner.id);
            }
        }
    }

    let mut by_suit: BTreeMap<Suit, Vec<Rank>> = BTreeMap::new();
    for card in &hand {
        if Some(card.id) == consumed_trick_card_id {
            continue;
        }
        if let (Some(suit), Some(rank)) = (card.suit(), card.rank()) {
            by_suit.entry(suit).or_default().push(rank);
        }
    }

    // 2. Trump winners and live trump stoppers.
    if let Some(trump) = trump_suit
        && let Some(ranks) = by_suit.get(&trump)
        && !ranks.is_empty()
    {
        let rank_set: HashSet<Rank> = ranks.iter().copied().collect();
        let top_order = [Rank::Ace, Rank::King, Rank::Queen, Rank::Jack, Rank::Ten];
        let mut contiguous_top = 0usize;
        for r in top_order {
            if rank_set.contains(&r) {
                contiguous_top += 1;
            } else {
                break;
            }
        }
        let mut trump_tricks = contiguous_top;
        if !rank_set.contains(&Rank::Ace) && rank_set.contains(&Rank::King) && ranks.len() >= 2 {
            trump_tricks += 1;
        }
        if !rank_set.contains(&Rank::Ace)
            && !rank_set.contains(&Rank::King)
            && rank_set.contains(&Rank::Queen)
            && ranks.len() >= 3
        {
            trump_tricks += 1;
        }
        if !rank_set.contains(&Rank::Ace)
            && rank_set.contains(&Rank::King)
            && rank_set.contains(&Rank::Queen)
            && rank_set.contains(&Rank::Jack)
            && ranks.len() >= 4
        {
            trump_tricks = trump_tricks.max(2);
        }
        tricks += trump_tricks;
    }

    // 3. High-card winners and stoppers in non-trump suits (or all 4 suits in No-Trump).
    for suit in Suit::ALL {
        if Some(suit) == trump_suit {
            continue;
        }
        let Some(ranks) = by_suit.get(&suit) else {
            continue;
        };
        if ranks.is_empty() {
            continue;
        }
        let rank_set: HashSet<Rank> = ranks.iter().copied().collect();
        let dummy_suit_count = dummy_cards
            .as_ref()
            .map(|cards| cards.iter().filter(|c| c.suit() == Some(suit)).count());
        let dummy_can_ruff_first =
            trump_suit.is_some() && dummy_suit_count == Some(0) && dummy_trump_count > 0;

        if !dummy_can_ruff_first {
            if rank_set.contains(&Rank::Ace) {
                tricks += 1;
                let dummy_can_ruff_second = trump_suit.is_some()
                    && dummy_suit_count.unwrap_or(2) <= 1
                    && dummy_trump_count > 0;
                if rank_set.contains(&Rank::King) && !dummy_can_ruff_second {
                    tricks += 1;
                    let dummy_can_ruff_third = trump_suit.is_some()
                        && dummy_suit_count.unwrap_or(3) <= 2
                        && dummy_trump_count > 0;
                    if rank_set.contains(&Rank::Queen) && !dummy_can_ruff_third {
                        tricks += 1;
                    }
                }
            } else if rank_set.contains(&Rank::King) && ranks.len() >= 2 {
                let dummy_has_ace = dummy_cards.as_ref().is_some_and(|cards| {
                    cards
                        .iter()
                        .any(|c| c.suit() == Some(suit) && c.rank() == Some(Rank::Ace))
                });
                if !dummy_has_ace && (trump_suit.is_none() || rank_set.contains(&Rank::Queen)) {
                    tricks += 1;
                }
            }
        }
    }

    let max_possible = hand.len() + usize::from(!trick.is_empty());
    tricks.min(max_possible)
}

fn choose_play_card(playing_seat: &str, legal_cards: &[Card], state: &Value) -> Card {
    let trump_suit = contract_trump(state);
    let trick = parse_trick(state);

    let mut ordered_low = legal_cards.to_vec();
    ordered_low.sort_by_key(|c| {
        let is_trump = u8::from(trump_suit.is_some() && c.suit() == trump_suit);
        (is_trump, c.rank().map(|r| r as u8).unwrap_or(0), c.id)
    });

    // Fresh trick / opening lead: prefer side-suit Aces, touching K-Q, or 4th-best from longest non-trump suit.
    let Some(first_play) = trick.first() else {
        let non_trumps: Vec<Card> = legal_cards
            .iter()
            .copied()
            .filter(|c| trump_suit.is_none() || c.suit() != trump_suit)
            .collect();
        let pool = if non_trumps.is_empty() {
            legal_cards
        } else {
            &non_trumps
        };

        let mut by_suit: BTreeMap<Suit, Vec<Card>> = BTreeMap::new();
        for &c in pool {
            if let Some(s) = c.suit() {
                by_suit.entry(s).or_default().push(c);
            }
        }

        // Cash an Ace or top of a touching K-Q sequence in a side suit.
        for cards in by_suit.values_mut() {
            cards.sort_by_key(|c| (c.rank().map(|r| r as u8).unwrap_or(0), c.id));
            if let Some(&top) = cards.last() {
                if top.rank() == Some(Rank::Ace) {
                    return top;
                }
                if cards.len() >= 2
                    && top.rank() == Some(Rank::King)
                    && cards[cards.len() - 2].rank() == Some(Rank::Queen)
                {
                    return top;
                }
            }
        }

        // Lead 4th-highest (or low card) from longest non-trump suit.
        if let Some((_, mut longest)) = by_suit.into_iter().max_by(|(sa, la), (sb, lb)| {
            la.len()
                .cmp(&lb.len())
                .then_with(|| suit_priority(*sa).cmp(&suit_priority(*sb)))
        }) {
            longest.sort_by(|a, b| {
                b.rank()
                    .map(|r| r as u8)
                    .unwrap_or(0)
                    .cmp(&a.rank().map(|r| r as u8).unwrap_or(0))
                    .then_with(|| a.id.cmp(&b.id))
            });
            return if longest.len() >= 4 {
                longest[3]
            } else {
                *longest.last().unwrap()
            };
        }
        return ordered_low[0];
    };

    let led_suit = first_play.card.suit();
    let mut winning_play = first_play;
    for play in trick.iter().skip(1) {
        if bridge_beats(play.card, winning_play.card, led_suit, trump_suit) {
            winning_play = play;
        }
    }

    // Duck cheaply if partner already holds the trick.
    if bridge_partners(state, playing_seat, &winning_play.seat) {
        return ordered_low[0];
    }

    // Try cheapest winning card (prefer non-trump over ruffing, lowest rank).
    let mut winners: Vec<Card> = legal_cards
        .iter()
        .copied()
        .filter(|&c| bridge_beats(c, winning_play.card, led_suit, trump_suit))
        .collect();
    winners.sort_by_key(|c| {
        let is_trump = u8::from(trump_suit.is_some() && c.suit() == trump_suit);
        (is_trump, c.rank().map(|r| r as u8).unwrap_or(0), c.id)
    });
    if let Some(&cheapest_win) = winners.first() {
        return cheapest_win;
    }

    ordered_low[0]
}

fn bridge_beats(candidate: Card, best: Card, led_suit: Option<Suit>, trump: Option<Suit>) -> bool {
    let cand_trump = trump.is_some() && candidate.suit() == trump;
    let best_trump = trump.is_some() && best.suit() == trump;
    if cand_trump && !best_trump {
        return true;
    }
    if !cand_trump && best_trump {
        return false;
    }
    if cand_trump && best_trump {
        return candidate.rank().map(|r| r as u8).unwrap_or(0)
            > best.rank().map(|r| r as u8).unwrap_or(0);
    }
    let cand_follow = candidate.suit() == led_suit;
    let best_follow = best.suit() == led_suit;
    if cand_follow && !best_follow {
        return true;
    }
    if cand_follow && best_follow {
        return candidate.rank().map(|r| r as u8).unwrap_or(0)
            > best.rank().map(|r| r as u8).unwrap_or(0);
    }
    false
}
