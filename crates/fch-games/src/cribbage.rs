//! Authoritative Cribbage engine (2, 3, or 4 players) for Family Card House.
//!
//! Features:
//! - Full 2-player, 3-player, and 4-player partnership (seats 0+2 vs 1+3) support.
//! - Configurable target score (121 standard, 61 short), scoring mode
//!   (`verified_auto` or `count_aloud` with Muggins), and Skunk / Double Skunk tracking.
//! - Exact 52-card physical conservation across deck, hands, pegging pile, crib,
//!   starter, and cut cards at every step.
//! - Full 6-phase lifecycle: `CutForDealer` -> `DiscardToCrib` -> `CutStarter`
//!   (with His Heels) -> `Pegging` (15, 31, pairs/trips/quads, out-of-order runs,
//!   Go/Last Card, front/back pegs, sudden-death 121 check) -> `Show` (strict
//!   non-dealer-first order with exact breakdown and sudden-death 121 check) ->
//!   `HandSummary` -> `next_hand`.

use fch_core::{
    ActionError, ActionResult, Card, CardId, DeckSpec, GameEngine, GameKind, Rank, SeatId,
    SeatView,
};
use rand::seq::SliceRandom;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::collections::{BTreeMap, HashSet};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ScoringMode {
    VerifiedAuto,
    CountAloud,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct CribbageRules {
    pub target_score: i32,
    pub scoring_mode: ScoringMode,
    pub enable_skunk_tracking: bool,
}

impl Default for CribbageRules {
    fn default() -> Self {
        Self {
            target_score: 121,
            scoring_mode: ScoringMode::VerifiedAuto,
            enable_skunk_tracking: true,
        }
    }
}

impl CribbageRules {
    fn validate(&self) -> Result<(), ActionError> {
        if self.target_score < 10 || self.target_score > 500 {
            return Err(ActionError::InvalidPayload(
                "target_score must be between 10 and 500".into(),
            ));
        }
        Ok(())
    }

    pub fn skunk_threshold(&self) -> i32 {
        if self.target_score >= 91 {
            self.target_score - 30
        } else {
            self.target_score / 2
        }
    }

    pub fn double_skunk_threshold(&self) -> i32 {
        if self.target_score >= 91 {
            self.target_score - 60
        } else {
            self.target_score / 4
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SkunkStatus {
    None,
    Skunk,
    DoubleSkunk,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct PegTrack {
    pub team_id: String,
    pub members: Vec<SeatId>,
    pub front_peg: i32,
    pub back_peg: i32,
    pub skunk_status: SkunkStatus,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ScoreItem {
    pub category: String,
    pub points: i32,
    pub label: String,
    pub card_ids: Vec<CardId>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct HandScore {
    pub total: i32,
    pub items: Vec<ScoreItem>,
    pub breakdown: Vec<String>,
}

/// Exact authoritative Cribbage scorer for a 4-card hand (or crib) plus starter card.
pub fn score_cribbage_hand(hand: &[Card], starter: Card, is_crib: bool) -> HandScore {
    assert_eq!(hand.len(), 4, "Cribbage hand/crib must have exactly 4 cards");
    let all: [Card; 5] = [hand[0], hand[1], hand[2], hand[3], starter];
    let mut items = Vec::new();

    // 1. Fifteens: every subset of the 5 cards whose Ace-low pip sum equals 15 (+2 each).
    for mask in 1u8..32u8 {
        if mask.count_ones() < 2 {
            continue;
        }
        let mut subset = Vec::new();
        let mut sum: u16 = 0;
        for (idx, &card) in all.iter().enumerate() {
            if (mask & (1u8 << idx)) != 0 {
                let rank = card.rank().expect("standard 52-card Cribbage card");
                sum += rank.pip_value_ace_low() as u16;
                subset.push(card);
            }
        }
        if sum == 15 {
            subset.sort_by_key(|c| (c.rank().unwrap().order_ace_low(), c.suit().unwrap()));
            let labels: Vec<String> = subset.iter().map(Card::short_label).collect();
            let ids: Vec<CardId> = subset.iter().map(|c| c.id).collect();
            items.push(ScoreItem {
                category: "fifteen".into(),
                points: 2,
                label: format!("15 ({}) +2", labels.join("+")),
                card_ids: ids,
            });
        }
    }

    // 2. Pairs: every unordered pair of cards with equal rank (+2 each).
    for i in 0..5 {
        for j in (i + 1)..5 {
            if all[i].rank() == all[j].rank() {
                items.push(ScoreItem {
                    category: "pair".into(),
                    points: 2,
                    label: format!("Pair ({}+{}) +2", all[i].short_label(), all[j].short_label()),
                    card_ids: vec![all[i].id, all[j].id],
                });
            }
        }
    }

    // 3. Maximal runs of length 3, 4, or 5 with full double/triple/double-double multiplicity.
    let mut by_order: [Vec<Card>; 14] = std::array::from_fn(|_| Vec::new());
    for &card in &all {
        let ord = card.rank().unwrap().order_ace_low() as usize;
        by_order[ord].push(card);
    }
    let mut r = 1usize;
    while r <= 13 {
        if by_order[r].is_empty() {
            r += 1;
            continue;
        }
        let start = r;
        while r <= 13 && !by_order[r].is_empty() {
            r += 1;
        }
        let end = r - 1;
        let len = end - start + 1;
        if len >= 3 {
            let mut combos: Vec<Vec<Card>> = vec![Vec::with_capacity(len)];
            for ord in start..=end {
                let mut next_combos = Vec::new();
                for prefix in &combos {
                    for &card in &by_order[ord] {
                        let mut extended = prefix.clone();
                        extended.push(card);
                        next_combos.push(extended);
                    }
                }
                combos = next_combos;
            }
            for run in combos {
                let labels: Vec<String> = run.iter().map(Card::short_label).collect();
                let ids: Vec<CardId> = run.iter().map(|c| c.id).collect();
                items.push(ScoreItem {
                    category: "run".into(),
                    points: len as i32,
                    label: format!("Run of {len} ({}) +{len}", labels.join("-")),
                    card_ids: ids,
                });
            }
        }
    }

    // 4. Flush: 4 in hand = +4 (hand only), 5 with starter = +5 (hand and crib).
    let hand_suit = hand[0].suit().unwrap();
    if hand.iter().all(|c| c.suit() == Some(hand_suit)) {
        if starter.suit() == Some(hand_suit) {
            let mut ids: Vec<CardId> = hand.iter().map(|c| c.id).collect();
            ids.push(starter.id);
            items.push(ScoreItem {
                category: "flush".into(),
                points: 5,
                label: format!("Flush of 5 ({}) +5", hand_suit.symbol()),
                card_ids: ids,
            });
        } else if !is_crib {
            let ids: Vec<CardId> = hand.iter().map(|c| c.id).collect();
            items.push(ScoreItem {
                category: "flush".into(),
                points: 4,
                label: format!("Flush of 4 ({}) +4", hand_suit.symbol()),
                card_ids: ids,
            });
        }
    }

    // 5. His Nobs: Jack in hand matching starter's suit (+1).
    let starter_suit = starter.suit().unwrap();
    for &card in hand {
        if card.rank() == Some(Rank::Jack) && card.suit() == Some(starter_suit) {
            items.push(ScoreItem {
                category: "nobs".into(),
                points: 1,
                label: format!("His Nobs ({}) +1", card.short_label()),
                card_ids: vec![card.id],
            });
        }
    }

    let total: i32 = items.iter().map(|i| i.points).sum();
    let breakdown: Vec<String> = items.iter().map(|i| i.label.clone()).collect();
    HandScore {
        total,
        items,
        breakdown,
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Phase {
    CutForDealer,
    DiscardToCrib,
    CutStarter,
    Pegging,
    Show,
    HandSummary,
    Finished,
}

impl Phase {
    fn as_str(self) -> &'static str {
        match self {
            Phase::CutForDealer => "cut_for_dealer",
            Phase::DiscardToCrib => "discard_to_crib",
            Phase::CutStarter => "cut_starter",
            Phase::Pegging => "pegging",
            Phase::Show => "show",
            Phase::HandSummary => "hand_summary",
            Phase::Finished => "finished",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct PegPlayRecord {
    pub seat: SeatId,
    pub card: Card,
    pub running_count: u8,
    pub points_scored: i32,
    pub reasons: Vec<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct PegEvent {
    pub team_id: String,
    pub seat: SeatId,
    pub points: i32,
    pub from_score: i32,
    pub to_score: i32,
    pub reason: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CutCardRecord {
    pub seat: SeatId,
    pub card: Card,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct PegPileCard {
    pub seat: SeatId,
    pub card: Card,
}

/// Connected table residue holding the just-completed pegging sequence (31, Go, or Last Card)
/// so players can still see the cards that ended the run before the next sequence moves on.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct LastPeggingSequence {
    pub plays: Vec<PegPileCard>,
    pub count: u8,
    pub winner_seat: SeatId,
    pub points: i32,
    pub reasons: Vec<String>,
}

/// Connected table residue holding a turned Jack starter (His Heels) until pegging moves on.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct HisHeelsEvent {
    pub dealer: SeatId,
    pub starter: Card,
    pub points: i32,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
struct ShowSlot {
    owner_index: usize,
    is_crib: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
struct PendingCountClaim {
    claimed_points: i32,
    accepted_team_indices: Vec<usize>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ScoredShowEntry {
    pub owner: SeatId,
    pub is_crib: bool,
    pub cards: Vec<Card>,
    pub starter: Card,
    pub score: HandScore,
    pub awarded_points: i32,
    pub claimed_points: Option<i32>,
    pub muggins_by: Option<SeatId>,
    pub muggins_points: i32,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(tag = "action", rename_all = "snake_case")]
enum CribbageAction {
    CutForDealer {
        #[serde(default)]
        index: Option<usize>,
    },
    DiscardToCrib {
        card_ids: Vec<CardId>,
    },
    CutStarter {
        #[serde(default)]
        index: Option<usize>,
    },
    PlayCard {
        card_id: CardId,
    },
    Go,
    AdvanceShow,
    ClaimCount {
        points: i32,
    },
    #[serde(alias = "accept")]
    AcceptCount,
    Muggins,
    NextHand,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CribbageEngine {
    version: u64,
    rules: CribbageRules,
    seats: Vec<SeatId>,
    tracks: Vec<PegTrack>,
    phase: Phase,
    hand_number: u32,
    dealer_index: usize,
    deck: Vec<Card>,
    hands: Vec<Vec<Card>>,
    crib: Vec<Card>,
    starter: Option<Card>,
    // Cut-for-dealer state
    cut_candidates: Vec<usize>,
    cut_cards: BTreeMap<usize, Card>,
    last_cut_result: Vec<CutCardRecord>,
    // Discard state
    discarded: Vec<bool>,
    // Pegging state
    current_turn: usize,
    pegging_pile: Vec<(usize, Card)>,
    pegging_history: Vec<(usize, Card)>,
    pegging_log: Vec<PegPlayRecord>,
    running_count: u8,
    passed_go: Vec<bool>,
    last_played_seat: Option<usize>,
    #[serde(default)]
    last_pegging_sequence: Option<LastPeggingSequence>,
    #[serde(default)]
    his_heels_event: Option<HisHeelsEvent>,
    // Show state
    show_queue: Vec<ShowSlot>,
    show_cursor: usize,
    pending_claim: Option<PendingCountClaim>,
    scored_shows: Vec<ScoredShowEntry>,
    // History & finish
    recent_peg_events: Vec<PegEvent>,
    winner_team: Option<usize>,
    finished: bool,
    last_summary: String,
}

pub fn default_rules() -> Value {
    serde_json::to_value(CribbageRules::default()).expect("CribbageRules serializes")
}

pub fn create(seats: Vec<SeatId>, rules: Value) -> Result<Box<dyn GameEngine>, ActionError> {
    let parsed: CribbageRules = serde_json::from_value(rules)
        .map_err(|e| ActionError::InvalidPayload(format!("invalid cribbage rules: {e}")))?;
    let engine = CribbageEngine::new(seats, parsed)?;
    Ok(Box::new(engine))
}

pub fn restore(snapshot: Value) -> Result<Box<dyn GameEngine>, ActionError> {
    let engine: CribbageEngine = serde_json::from_value(snapshot)
        .map_err(|e| ActionError::InvalidPayload(format!("invalid cribbage snapshot: {e}")))?;
    engine.validate_integrity()?;
    Ok(Box::new(engine))
}

impl CribbageEngine {
    pub fn new(seats: Vec<SeatId>, rules: CribbageRules) -> Result<Self, ActionError> {
        rules.validate()?;
        if seats.len() < 2 || seats.len() > 4 {
            return Err(ActionError::InvalidPayload(
                "Cribbage supports 2, 3, or 4 players".into(),
            ));
        }
        let unique: HashSet<&SeatId> = seats.iter().collect();
        if unique.len() != seats.len() {
            return Err(ActionError::InvalidPayload(
                "duplicate seat IDs are not allowed".into(),
            ));
        }

        let tracks = build_tracks(&seats);
        let mut rng = rand::rng();
        let deck = DeckSpec::STANDARD_52.build_shuffled(&mut rng);
        let n = seats.len();

        Ok(Self {
            version: 1,
            rules,
            seats,
            tracks,
            phase: Phase::CutForDealer,
            hand_number: 0,
            dealer_index: 0,
            deck,
            hands: vec![Vec::new(); n],
            crib: Vec::new(),
            starter: None,
            cut_candidates: (0..n).collect(),
            cut_cards: BTreeMap::new(),
            last_cut_result: Vec::new(),
            discarded: vec![false; n],
            current_turn: 0,
            pegging_pile: Vec::new(),
            pegging_history: Vec::new(),
            pegging_log: Vec::new(),
            running_count: 0,
            passed_go: vec![false; n],
            last_played_seat: None,
            last_pegging_sequence: None,
            his_heels_event: None,
            show_queue: Vec::new(),
            show_cursor: 0,
            pending_claim: None,
            scored_shows: Vec::new(),
            recent_peg_events: Vec::new(),
            winner_team: None,
            finished: false,
            last_summary: "Cut the deck for first dealer (lowest card deals, Ace is low).".into(),
        })
    }

    pub fn validate_integrity(&self) -> Result<(), ActionError> {
        let mut seen = HashSet::with_capacity(52);
        let mut check_card = |c: &Card, zone: &str| -> Result<(), ActionError> {
            if c.rank().is_none() || c.suit().is_none() {
                return Err(ActionError::InvalidPayload(format!(
                    "non-standard card {} in {zone}",
                    c.id
                )));
            }
            if !seen.insert(c.id) {
                return Err(ActionError::InvalidPayload(format!(
                    "duplicate card id {} found in {zone}",
                    c.id
                )));
            }
            Ok(())
        };

        for c in &self.deck {
            check_card(c, "deck")?;
        }
        for hand in &self.hands {
            for c in hand {
                check_card(c, "hands")?;
            }
        }
        for c in &self.crib {
            check_card(c, "crib")?;
        }
        if let Some(s) = &self.starter {
            check_card(s, "starter")?;
        }
        for c in self.cut_cards.values() {
            check_card(c, "cut_cards")?;
        }
        for (_, c) in &self.pegging_history {
            check_card(c, "pegging_history")?;
        }

        if seen.len() != 52 {
            return Err(ActionError::InvalidPayload(format!(
                "card conservation violated: found {} unique cards, expected 52",
                seen.len()
            )));
        }
        Ok(())
    }

    fn seat_index(&self, seat: &str) -> Result<usize, ActionError> {
        self.seats
            .iter()
            .position(|s| s == seat)
            .ok_or_else(|| ActionError::Unauthorized(format!("seat {seat} is not in this game")))
    }

    fn team_index_for_seat(&self, seat_idx: usize) -> usize {
        if self.seats.len() == 4 {
            seat_idx % 2
        } else {
            seat_idx
        }
    }

    fn required_discards(&self) -> usize {
        if self.seats.len() == 2 { 2 } else { 1 }
    }

    fn seat_scores_map(&self) -> BTreeMap<String, i32> {
        let mut out = BTreeMap::new();
        for (idx, seat) in self.seats.iter().enumerate() {
            let t = self.team_index_for_seat(idx);
            out.insert(seat.clone(), self.tracks[t].front_peg);
        }
        out
    }

    fn award_points(&mut self, seat_idx: usize, points: i32, reason: impl Into<String>) -> bool {
        if points <= 0 || self.finished {
            return self.finished;
        }
        let team_idx = self.team_index_for_seat(seat_idx);
        let old = self.tracks[team_idx].front_peg;
        let new = (old + points).min(self.rules.target_score);
        self.tracks[team_idx].back_peg = old;
        self.tracks[team_idx].front_peg = new;

        let reason_str = reason.into();
        self.recent_peg_events.push(PegEvent {
            team_id: self.tracks[team_idx].team_id.clone(),
            seat: self.seats[seat_idx].clone(),
            points,
            from_score: old,
            to_score: new,
            reason: reason_str,
        });
        if self.recent_peg_events.len() > 64 {
            let drain = self.recent_peg_events.len() - 64;
            self.recent_peg_events.drain(0..drain);
        }

        if new >= self.rules.target_score {
            self.finished = true;
            self.phase = Phase::Finished;
            self.winner_team = Some(team_idx);
            if self.rules.enable_skunk_tracking {
                let skunk_cut = self.rules.skunk_threshold();
                let dbl_cut = self.rules.double_skunk_threshold();
                for (t_idx, track) in self.tracks.iter_mut().enumerate() {
                    if t_idx == team_idx {
                        track.skunk_status = SkunkStatus::None;
                    } else if track.front_peg < dbl_cut {
                        track.skunk_status = SkunkStatus::DoubleSkunk;
                    } else if track.front_peg < skunk_cut {
                        track.skunk_status = SkunkStatus::Skunk;
                    } else {
                        track.skunk_status = SkunkStatus::None;
                    }
                }
            }
            let winner_names = self.tracks[team_idx].members.join(" & ");
            self.last_summary = format!(
                "{winner_names} reached {} and won the game!",
                self.rules.target_score
            );
            return true;
        }
        false
    }

    fn collect_and_deal_new_hand(&mut self) {
        for hand in &mut self.hands {
            self.deck.extend(hand.drain(..));
        }
        self.deck.extend(self.crib.drain(..));
        if let Some(s) = self.starter.take() {
            self.deck.push(s);
        }
        for (_, c) in self.pegging_history.drain(..) {
            self.deck.push(c);
        }
        self.pegging_pile.clear();
        self.pegging_log.clear();
        for (_, c) in std::mem::take(&mut self.cut_cards) {
            self.deck.push(c);
        }

        let mut rng = rand::rng();
        self.deck.shuffle(&mut rng);

        self.hand_number += 1;
        let n = self.seats.len();
        let deal_each = if n == 2 { 6 } else { 5 };
        for _ in 0..deal_each {
            for offset in 1..=n {
                let target = (self.dealer_index + offset) % n;
                if let Some(card) = self.deck.pop() {
                    self.hands[target].push(card);
                }
            }
        }
        for hand in &mut self.hands {
            sort_hand(hand);
        }
        // In 3-player Cribbage, 1 card is dealt directly face-down to the crib.
        if n == 3 {
            if let Some(card) = self.deck.pop() {
                self.crib.push(card);
            }
        }

        self.discarded = vec![false; n];
        self.passed_go = vec![false; n];
        self.running_count = 0;
        self.last_played_seat = None;
        self.last_pegging_sequence = None;
        self.his_heels_event = None;
        self.show_queue.clear();
        self.show_cursor = 0;
        self.pending_claim = None;
        self.scored_shows.clear();
        self.phase = Phase::DiscardToCrib;
        self.current_turn = (self.dealer_index + 1) % n;
    }

    fn handle_cut_for_dealer(
        &mut self,
        seat_idx: usize,
        index: Option<usize>,
    ) -> Result<ActionResult, ActionError> {
        if self.phase != Phase::CutForDealer {
            return Err(ActionError::IllegalMove(
                "Not currently cutting for dealer.".into(),
            ));
        }
        if !self.cut_candidates.contains(&seat_idx) {
            return Err(ActionError::IllegalMove(
                "You are not part of the tie-breaker cut.".into(),
            ));
        }
        if self.cut_cards.contains_key(&seat_idx) {
            return Err(ActionError::IllegalMove(
                "You have already cut a card.".into(),
            ));
        }

        let cut_pos = match index {
            Some(i) if i < self.deck.len() => i,
            Some(_) => {
                return Err(ActionError::InvalidPayload(
                    "Cut index out of range.".into(),
                ));
            }
            None => self.deck.len() - 1,
        };
        let card = self.deck.remove(cut_pos);
        self.cut_cards.insert(seat_idx, card);

        let all_cut = self
            .cut_candidates
            .iter()
            .all(|idx| self.cut_cards.contains_key(idx));

        if !all_cut {
            self.version += 1;
            self.last_summary = format!(
                "{} cut {}. Waiting for remaining players to cut.",
                self.seats[seat_idx],
                card.short_label()
            );
            return Ok(ActionResult {
                version: self.version,
                event: "dealer_cut_drawn".into(),
                finished: false,
                final_scores: None,
            });
        }

        // All candidates have cut: record visible result and evaluate lowest rank (Ace low).
        self.last_cut_result = self
            .cut_candidates
            .iter()
            .map(|&idx| CutCardRecord {
                seat: self.seats[idx].clone(),
                card: self.cut_cards[&idx],
            })
            .collect();

        let min_order = self
            .cut_candidates
            .iter()
            .map(|&idx| self.cut_cards[&idx].rank().unwrap().order_ace_low())
            .min()
            .unwrap();
        let tied: Vec<usize> = self
            .cut_candidates
            .iter()
            .copied()
            .filter(|&idx| self.cut_cards[&idx].rank().unwrap().order_ace_low() == min_order)
            .collect();

        if tied.len() == 1 {
            self.dealer_index = tied[0];
            let dealer_name = self.seats[self.dealer_index].clone();
            let winning_card = self.cut_cards[&self.dealer_index].short_label();
            self.collect_and_deal_new_hand();
            self.version += 1;
            self.last_summary = format!(
                "{dealer_name} cut lowest ({winning_card}) and deals first. Discard to {dealer_name}'s crib."
            );
            Ok(ActionResult {
                version: self.version,
                event: "dealer_decided".into(),
                finished: false,
                final_scores: None,
            })
        } else {
            // Tie for lowest: return cut cards to deck, reshuffle, and only tied seats recut.
            for (_, c) in std::mem::take(&mut self.cut_cards) {
                self.deck.push(c);
            }
            let mut rng = rand::rng();
            self.deck.shuffle(&mut rng);
            self.cut_candidates = tied.clone();
            let tied_names: Vec<&str> = tied.iter().map(|&i| self.seats[i].as_str()).collect();
            self.version += 1;
            self.last_summary = format!(
                "Tie for lowest cut between {} — cut again!",
                tied_names.join(" & ")
            );
            Ok(ActionResult {
                version: self.version,
                event: "dealer_cut_tied".into(),
                finished: false,
                final_scores: None,
            })
        }
    }

    fn handle_discard_to_crib(
        &mut self,
        seat_idx: usize,
        card_ids: Vec<CardId>,
    ) -> Result<ActionResult, ActionError> {
        if self.phase != Phase::DiscardToCrib {
            return Err(ActionError::IllegalMove(
                "Not currently discarding to the crib.".into(),
            ));
        }
        if self.discarded[seat_idx] {
            return Err(ActionError::IllegalMove(
                "You have already discarded to the crib.".into(),
            ));
        }
        let need = self.required_discards();
        if card_ids.len() != need {
            return Err(ActionError::InvalidPayload(format!(
                "Must discard exactly {need} card{} to the crib.",
                if need == 1 { "" } else { "s" }
            )));
        }
        let unique: HashSet<CardId> = card_ids.iter().copied().collect();
        if unique.len() != need {
            return Err(ActionError::InvalidPayload(
                "Duplicate card IDs in discard.".into(),
            ));
        }
        for id in &card_ids {
            if !self.hands[seat_idx].iter().any(|c| c.id == *id) {
                return Err(ActionError::IllegalMove(format!(
                    "Card {id} is not in your hand."
                )));
            }
        }

        for id in card_ids {
            let pos = self.hands[seat_idx]
                .iter()
                .position(|c| c.id == id)
                .unwrap();
            let card = self.hands[seat_idx].remove(pos);
            self.crib.push(card);
        }
        self.discarded[seat_idx] = true;

        if self.discarded.iter().all(|&d| d) {
            self.phase = Phase::CutStarter;
            self.current_turn = (self.dealer_index + 1) % self.seats.len();
            self.version += 1;
            self.last_summary = format!(
                "All discards are in the crib. {} cuts the starter card.",
                self.seats[self.current_turn]
            );
            return Ok(ActionResult {
                version: self.version,
                event: "crib_ready_for_cut".into(),
                finished: false,
                final_scores: None,
            });
        }

        self.version += 1;
        self.last_summary = format!(
            "{} discarded to the crib.",
            self.seats[seat_idx]
        );
        Ok(ActionResult {
            version: self.version,
            event: "discarded_to_crib".into(),
            finished: false,
            final_scores: None,
        })
    }

    fn handle_cut_starter(
        &mut self,
        seat_idx: usize,
        index: Option<usize>,
    ) -> Result<ActionResult, ActionError> {
        if self.phase != Phase::CutStarter {
            return Err(ActionError::IllegalMove(
                "Not currently cutting the starter card.".into(),
            ));
        }
        if seat_idx != self.current_turn {
            return Err(ActionError::NotYourTurn(format!(
                "Only {} (left of dealer) cuts the starter card.",
                self.seats[self.current_turn]
            )));
        }

        let pos = match index {
            Some(i) if i < self.deck.len() => i,
            Some(_) => {
                return Err(ActionError::InvalidPayload(
                    "Starter cut index out of range.".into(),
                ));
            }
            None => self.deck.len() - 1,
        };
        let starter = self.deck.remove(pos);
        self.starter = Some(starter);

        let mut summary = format!(
            "{} cut starter {}.",
            self.seats[seat_idx],
            starter.short_label()
        );

        // His Heels: starter is a Jack -> +2 points to dealer immediately!
        self.his_heels_event = None;
        if starter.rank() == Some(Rank::Jack) {
            let dealer_name = self.seats[self.dealer_index].clone();
            self.his_heels_event = Some(HisHeelsEvent {
                dealer: dealer_name.clone(),
                starter,
                points: 2,
            });
            let won = self.award_points(
                self.dealer_index,
                2,
                format!("His Heels ({}) +2", starter.short_label()),
            );
            if won {
                self.version += 1;
                return Ok(ActionResult {
                    version: self.version,
                    event: "his_heels_win".into(),
                    finished: true,
                    final_scores: Some(self.seat_scores_map()),
                });
            }
            summary.push_str(&format!(" His Heels! {dealer_name} pegs 2."));
        }

        self.phase = Phase::Pegging;
        self.current_turn = (self.dealer_index + 1) % self.seats.len();
        self.running_count = 0;
        self.pegging_pile.clear();
        self.pegging_history.clear();
        self.pegging_log.clear();
        self.last_pegging_sequence = None;
        self.passed_go = vec![false; self.seats.len()];
        self.last_played_seat = None;
        self.version += 1;
        summary.push_str(&format!(" {} leads the pegging.", self.seats[self.current_turn]));
        self.last_summary = summary;

        Ok(ActionResult {
            version: self.version,
            event: "starter_cut".into(),
            finished: false,
            final_scores: None,
        })
    }

    fn has_playable_card(&self, seat_idx: usize) -> bool {
        self.hands[seat_idx]
            .iter()
            .any(|c| self.running_count + c.rank().unwrap().pip_value_ace_low() <= 31)
    }

    fn first_seat_with_cards_after(&self, seat_idx: usize) -> Option<usize> {
        let n = self.seats.len();
        for offset in 1..=n {
            let cand = (seat_idx + offset) % n;
            if !self.hands[cand].is_empty() {
                return Some(cand);
            }
        }
        None
    }

    fn snapshot_pegging_residue(&self, winner_idx: usize, points: i32, reasons: Vec<String>) -> Option<LastPeggingSequence> {
        if self.pegging_pile.is_empty() {
            return None;
        }
        Some(LastPeggingSequence {
            plays: self
                .pegging_pile
                .iter()
                .map(|(idx, card)| PegPileCard {
                    seat: self.seats[*idx].clone(),
                    card: *card,
                })
                .collect(),
            count: self.running_count,
            winner_seat: self.seats[winner_idx].clone(),
            points,
            reasons,
        })
    }

    fn reset_pegging_sequence(&mut self, after_seat: usize) {
        self.pegging_pile.clear();
        self.running_count = 0;
        self.passed_go = vec![false; self.seats.len()];
        self.last_played_seat = None;
        if let Some(next) = self.first_seat_with_cards_after(after_seat) {
            self.current_turn = next;
        }
    }

    fn transition_to_show(&mut self) {
        // Restore each player's 4 cards from pegging_history back into hands[seat_idx].
        for (seat_idx, card) in self.pegging_history.drain(..) {
            self.hands[seat_idx].push(card);
        }
        for hand in &mut self.hands {
            sort_hand(hand);
        }
        self.pegging_pile.clear();
        self.running_count = 0;
        self.last_played_seat = None;

        let n = self.seats.len();
        let mut queue = Vec::with_capacity(n + 1);
        // Non-dealer(s) in clockwise order first, then dealer's hand, then dealer's crib.
        for offset in 1..n {
            queue.push(ShowSlot {
                owner_index: (self.dealer_index + offset) % n,
                is_crib: false,
            });
        }
        queue.push(ShowSlot {
            owner_index: self.dealer_index,
            is_crib: false,
        });
        queue.push(ShowSlot {
            owner_index: self.dealer_index,
            is_crib: true,
        });

        self.show_queue = queue;
        self.show_cursor = 0;
        self.pending_claim = None;
        self.scored_shows.clear();
        self.phase = Phase::Show;
    }

    fn handle_play_card(
        &mut self,
        seat_idx: usize,
        card_id: CardId,
    ) -> Result<ActionResult, ActionError> {
        if self.phase != Phase::Pegging {
            return Err(ActionError::IllegalMove("Not in the Pegging phase.".into()));
        }
        if seat_idx != self.current_turn {
            return Err(ActionError::NotYourTurn(format!(
                "It is {}'s turn to peg.",
                self.seats[self.current_turn]
            )));
        }
        let pos = self.hands[seat_idx]
            .iter()
            .position(|c| c.id == card_id)
            .ok_or_else(|| ActionError::IllegalMove(format!("Card {card_id} is not in your hand.")))?;
        let card = self.hands[seat_idx][pos];
        let pip = card.rank().unwrap().pip_value_ace_low();
        if self.running_count + pip > 31 {
            return Err(ActionError::IllegalMove(format!(
                "Playing {} would push the count to {} (over 31).",
                card.short_label(),
                self.running_count + pip
            )));
        }

        // Commit card onto pegging pile (starting a fresh play naturally clears prior residue).
        self.last_pegging_sequence = None;
        self.his_heels_event = None;
        self.hands[seat_idx].remove(pos);
        self.running_count += pip;
        self.pegging_pile.push((seat_idx, card));
        self.pegging_history.push((seat_idx, card));
        self.last_played_seat = Some(seat_idx);

        // Score the play immediately.
        let (play_points, reasons) = score_pegging_play(&self.pegging_pile, self.running_count);
        let mut total_scored_this_turn = play_points;
        let mut all_reasons = reasons.clone();

        if play_points > 0 {
            let won = self.award_points(seat_idx, play_points, reasons.join(", "));
            if won {
                self.pegging_log.push(PegPlayRecord {
                    seat: self.seats[seat_idx].clone(),
                    card,
                    running_count: self.running_count,
                    points_scored: play_points,
                    reasons,
                });
                self.version += 1;
                return Ok(ActionResult {
                    version: self.version,
                    event: "pegging_win".into(),
                    finished: true,
                    final_scores: Some(self.seat_scores_map()),
                });
            }
        }

        // Check if every player's pegging hand is now empty (Last Card!).
        let all_hands_empty = self.hands.iter().all(Vec::is_empty);
        if all_hands_empty {
            if self.running_count < 31 {
                total_scored_this_turn += 1;
                all_reasons.push("Last Card +1".into());
                let won = self.award_points(seat_idx, 1, "Last Card +1");
                if won {
                    self.pegging_log.push(PegPlayRecord {
                        seat: self.seats[seat_idx].clone(),
                        card,
                        running_count: self.running_count,
                        points_scored: total_scored_this_turn,
                        reasons: all_reasons,
                    });
                    self.version += 1;
                    return Ok(ActionResult {
                        version: self.version,
                        event: "pegging_last_card_win".into(),
                        finished: true,
                        final_scores: Some(self.seat_scores_map()),
                    });
                }
            }
            self.last_pegging_sequence = self.snapshot_pegging_residue(
                seat_idx,
                total_scored_this_turn,
                all_reasons.clone(),
            );
            self.pegging_log.push(PegPlayRecord {
                seat: self.seats[seat_idx].clone(),
                card,
                running_count: self.running_count,
                points_scored: total_scored_this_turn,
                reasons: all_reasons,
            });
            self.transition_to_show();
            let first_show_owner = self.seats[self.show_queue[0].owner_index].clone();
            self.version += 1;
            self.last_summary = format!(
                "{} played {} (count {}). Pegging complete — {} shows first.",
                self.seats[seat_idx],
                card.short_label(),
                self.pegging_log.last().unwrap().running_count,
                first_show_owner
            );
            return Ok(ActionResult {
                version: self.version,
                event: "pegging_complete".into(),
                finished: false,
                final_scores: None,
            });
        }

        // Exact 31 resets sequence (already scored +2 above).
        if self.running_count == 31 {
            self.last_pegging_sequence = self.snapshot_pegging_residue(
                seat_idx,
                total_scored_this_turn,
                all_reasons.clone(),
            );
            self.pegging_log.push(PegPlayRecord {
                seat: self.seats[seat_idx].clone(),
                card,
                running_count: 31,
                points_scored: total_scored_this_turn,
                reasons: all_reasons.clone(),
            });
            self.reset_pegging_sequence(seat_idx);
            self.version += 1;
            self.last_summary = format!(
                "{} played {} for 31 ({}). Count resets; {} leads.",
                self.seats[seat_idx],
                card.short_label(),
                all_reasons.join(", "),
                self.seats[self.current_turn]
            );
            return Ok(ActionResult {
                version: self.version,
                event: "card_pegged_31".into(),
                finished: false,
                final_scores: None,
            });
        }

        // Count < 31 and some hands still have cards.
        // Mark any empty hands as already passed for this 31-sequence.
        for i in 0..self.seats.len() {
            if self.hands[i].is_empty() {
                self.passed_go[i] = true;
            }
        }

        let n = self.seats.len();
        let next_candidate = (1..=n)
            .map(|off| (seat_idx + off) % n)
            .find(|&cand| !self.passed_go[cand] && !self.hands[cand].is_empty());

        match next_candidate {
            Some(next) if next != seat_idx => {
                self.pegging_log.push(PegPlayRecord {
                    seat: self.seats[seat_idx].clone(),
                    card,
                    running_count: self.running_count,
                    points_scored: total_scored_this_turn,
                    reasons: all_reasons.clone(),
                });
                self.current_turn = next;
                self.version += 1;
                self.last_summary = if total_scored_this_turn > 0 {
                    format!(
                        "{} played {} (count {}, {}). {}'s turn.",
                        self.seats[seat_idx],
                        card.short_label(),
                        self.running_count,
                        all_reasons.join(", "),
                        self.seats[next]
                    )
                } else {
                    format!(
                        "{} played {} (count {}). {}'s turn.",
                        self.seats[seat_idx],
                        card.short_label(),
                        self.running_count,
                        self.seats[next]
                    )
                };
            }
            Some(_) if self.has_playable_card(seat_idx) => {
                // Everyone else already said Go (or is out of cards), and current player can play again!
                self.pegging_log.push(PegPlayRecord {
                    seat: self.seats[seat_idx].clone(),
                    card,
                    running_count: self.running_count,
                    points_scored: total_scored_this_turn,
                    reasons: all_reasons.clone(),
                });
                self.current_turn = seat_idx;
                self.version += 1;
                self.last_summary = format!(
                    "{} played {} (count {}) and may continue playing under 31.",
                    self.seats[seat_idx],
                    card.short_label(),
                    self.running_count
                );
            }
            _ => {
                // Everyone else said Go (or is out of cards) AND current player cannot play again -> +1 for Go!
                total_scored_this_turn += 1;
                all_reasons.push("Go +1".into());
                let count_before_reset = self.running_count;
                let won = self.award_points(seat_idx, 1, "Go +1");
                self.last_pegging_sequence = self.snapshot_pegging_residue(
                    seat_idx,
                    total_scored_this_turn,
                    all_reasons.clone(),
                );
                self.pegging_log.push(PegPlayRecord {
                    seat: self.seats[seat_idx].clone(),
                    card,
                    running_count: count_before_reset,
                    points_scored: total_scored_this_turn,
                    reasons: all_reasons,
                });
                if won {
                    self.version += 1;
                    return Ok(ActionResult {
                        version: self.version,
                        event: "pegging_go_win".into(),
                        finished: true,
                        final_scores: Some(self.seat_scores_map()),
                    });
                }
                self.reset_pegging_sequence(seat_idx);
                self.version += 1;
                self.last_summary = format!(
                    "{} played {} (count {}) and pegged 1 for Go. Count resets; {} leads.",
                    self.seats[seat_idx],
                    card.short_label(),
                    count_before_reset,
                    self.seats[self.current_turn]
                );
            }
        }

        Ok(ActionResult {
            version: self.version,
            event: "card_pegged".into(),
            finished: false,
            final_scores: None,
        })
    }

    fn handle_go(&mut self, seat_idx: usize) -> Result<ActionResult, ActionError> {
        if self.phase != Phase::Pegging {
            return Err(ActionError::IllegalMove("Not in the Pegging phase.".into()));
        }
        if seat_idx != self.current_turn {
            return Err(ActionError::NotYourTurn(format!(
                "It is {}'s turn.",
                self.seats[self.current_turn]
            )));
        }
        if self.has_playable_card(seat_idx) {
            return Err(ActionError::IllegalMove(
                "You hold a playable card at or under 31 and cannot say Go.".into(),
            ));
        }

        self.passed_go[seat_idx] = true;
        for i in 0..self.seats.len() {
            if self.hands[i].is_empty() {
                self.passed_go[i] = true;
            }
        }

        let n = self.seats.len();
        let last_seat = self
            .last_played_seat
            .ok_or_else(|| ActionError::IllegalMove("Cannot say Go on an empty count.".into()))?;

        let next_candidate = (1..=n)
            .map(|off| (seat_idx + off) % n)
            .find(|&cand| !self.passed_go[cand] && !self.hands[cand].is_empty());

        match next_candidate {
            Some(next) if next != last_seat => {
                self.current_turn = next;
                self.version += 1;
                self.last_summary = format!(
                    "{} said Go (count {}). {}'s turn.",
                    self.seats[seat_idx], self.running_count, self.seats[next]
                );
                Ok(ActionResult {
                    version: self.version,
                    event: "pegging_go".into(),
                    finished: false,
                    final_scores: None,
                })
            }
            Some(next) if next == last_seat && self.has_playable_card(last_seat) => {
                self.current_turn = last_seat;
                self.version += 1;
                self.last_summary = format!(
                    "{} said Go (count {}). {} may continue playing under 31.",
                    self.seats[seat_idx], self.running_count, self.seats[last_seat]
                );
                Ok(ActionResult {
                    version: self.version,
                    event: "pegging_go".into(),
                    finished: false,
                    final_scores: None,
                })
            }
            _ => {
                // Nobody else can play -> last_seat pegs 1 for Go and count resets!
                self.last_pegging_sequence = self.snapshot_pegging_residue(
                    last_seat,
                    1,
                    vec!["Go +1".into()],
                );
                let won = self.award_points(last_seat, 1, "Go +1");
                if won {
                    self.version += 1;
                    return Ok(ActionResult {
                        version: self.version,
                        event: "pegging_go_win".into(),
                        finished: true,
                        final_scores: Some(self.seat_scores_map()),
                    });
                }
                self.reset_pegging_sequence(last_seat);
                self.version += 1;
                self.last_summary = format!(
                    "{} said Go — {} pegs 1 for Go! Count resets; {} leads.",
                    self.seats[seat_idx],
                    self.seats[last_seat],
                    self.seats[self.current_turn]
                );
                Ok(ActionResult {
                    version: self.version,
                    event: "pegging_go_scored".into(),
                    finished: false,
                    final_scores: None,
                })
            }
        }
    }

    fn cards_for_slot(&self, slot: &ShowSlot) -> Vec<Card> {
        if slot.is_crib {
            let mut c = self.crib.clone();
            sort_hand(&mut c);
            c
        } else {
            self.hands[slot.owner_index].clone()
        }
    }

    fn finish_show_slot(&mut self) {
        self.pending_claim = None;
        self.show_cursor += 1;
        if self.show_cursor >= self.show_queue.len() {
            self.phase = Phase::HandSummary;
        }
    }

    fn handle_advance_show(&mut self) -> Result<ActionResult, ActionError> {
        if self.phase != Phase::Show {
            return Err(ActionError::IllegalMove("Not in the Show phase.".into()));
        }
        if self.rules.scoring_mode != ScoringMode::VerifiedAuto {
            return Err(ActionError::IllegalMove(
                "In count_aloud mode, use claim_count, accept_count, and muggins.".into(),
            ));
        }

        let slot = self.show_queue[self.show_cursor].clone();
        let starter = self.starter.expect("starter set before Show");
        let cards = self.cards_for_slot(&slot);
        let score = score_cribbage_hand(&cards, starter, slot.is_crib);
        let owner_name = self.seats[slot.owner_index].clone();
        let kind_label = if slot.is_crib { "crib" } else { "hand" };

        self.scored_shows.push(ScoredShowEntry {
            owner: owner_name.clone(),
            is_crib: slot.is_crib,
            cards,
            starter,
            score: score.clone(),
            awarded_points: score.total,
            claimed_points: None,
            muggins_by: None,
            muggins_points: 0,
        });

        let won = self.award_points(
            slot.owner_index,
            score.total,
            format!("{owner_name}'s {kind_label} (+{})", score.total),
        );
        if won {
            self.version += 1;
            return Ok(ActionResult {
                version: self.version,
                event: "show_win".into(),
                finished: true,
                final_scores: Some(self.seat_scores_map()),
            });
        }

        self.finish_show_slot();
        self.version += 1;
        self.last_summary = format!(
            "{owner_name}'s {kind_label} scored {} point{}.",
            score.total,
            if score.total == 1 { "" } else { "s" }
        );

        Ok(ActionResult {
            version: self.version,
            event: "show_scored".into(),
            finished: false,
            final_scores: None,
        })
    }

    fn handle_claim_count(
        &mut self,
        seat_idx: usize,
        points: i32,
    ) -> Result<ActionResult, ActionError> {
        if self.phase != Phase::Show {
            return Err(ActionError::IllegalMove("Not in the Show phase.".into()));
        }
        if self.rules.scoring_mode != ScoringMode::CountAloud {
            return Err(ActionError::IllegalMove(
                "claim_count is only used in count_aloud mode.".into(),
            ));
        }
        if self.pending_claim.is_some() {
            return Err(ActionError::IllegalMove(
                "A count has already been claimed; opponents must accept or call muggins.".into(),
            ));
        }
        let slot = &self.show_queue[self.show_cursor];
        if seat_idx != slot.owner_index {
            return Err(ActionError::NotYourTurn(format!(
                "Only {} may claim this count.",
                self.seats[slot.owner_index]
            )));
        }
        if !(0..=29).contains(&points) {
            return Err(ActionError::InvalidPayload(
                "Claimed Cribbage count must be between 0 and 29.".into(),
            ));
        }

        let kind_label = if slot.is_crib { "crib" } else { "hand" };
        self.pending_claim = Some(PendingCountClaim {
            claimed_points: points,
            accepted_team_indices: Vec::new(),
        });
        self.version += 1;
        self.last_summary = format!(
            "{} claimed {points} for their {kind_label}. Opponents may accept or call Muggins.",
            self.seats[seat_idx]
        );
        Ok(ActionResult {
            version: self.version,
            event: "count_claimed".into(),
            finished: false,
            final_scores: None,
        })
    }

    fn handle_accept_count(&mut self, seat_idx: usize) -> Result<ActionResult, ActionError> {
        if self.phase != Phase::Show || self.rules.scoring_mode != ScoringMode::CountAloud {
            return Err(ActionError::IllegalMove(
                "No claimed count waiting for acceptance.".into(),
            ));
        }
        let slot = self.show_queue[self.show_cursor].clone();
        let owner_team = self.team_index_for_seat(slot.owner_index);
        let caller_team = self.team_index_for_seat(seat_idx);
        if caller_team == owner_team {
            return Err(ActionError::IllegalMove(
                "Only an opponent may accept your claimed count.".into(),
            ));
        }
        let Some(mut claim) = self.pending_claim.take() else {
            return Err(ActionError::IllegalMove(
                "Waiting for the player to claim their count first.".into(),
            ));
        };
        if !claim.accepted_team_indices.contains(&caller_team) {
            claim.accepted_team_indices.push(caller_team);
        }

        let opponent_teams_needed = self.tracks.len() - 1;
        if claim.accepted_team_indices.len() < opponent_teams_needed {
            self.pending_claim = Some(claim);
            self.version += 1;
            self.last_summary = format!(
                "{} accepted the claimed count. Waiting on remaining opponents.",
                self.seats[seat_idx]
            );
            return Ok(ActionResult {
                version: self.version,
                event: "count_partially_accepted".into(),
                finished: false,
                final_scores: None,
            });
        }

        let starter = self.starter.expect("starter set");
        let cards = self.cards_for_slot(&slot);
        let actual = score_cribbage_hand(&cards, starter, slot.is_crib);
        let awarded = claim.claimed_points;
        let owner_name = self.seats[slot.owner_index].clone();
        let kind_label = if slot.is_crib { "crib" } else { "hand" };

        self.scored_shows.push(ScoredShowEntry {
            owner: owner_name.clone(),
            is_crib: slot.is_crib,
            cards,
            starter,
            score: actual,
            awarded_points: awarded,
            claimed_points: Some(claim.claimed_points),
            muggins_by: None,
            muggins_points: 0,
        });

        let won = self.award_points(
            slot.owner_index,
            awarded,
            format!("{owner_name}'s {kind_label} (claimed +{awarded})"),
        );
        if won {
            self.version += 1;
            return Ok(ActionResult {
                version: self.version,
                event: "show_win".into(),
                finished: true,
                final_scores: Some(self.seat_scores_map()),
            });
        }

        self.finish_show_slot();
        self.version += 1;
        self.last_summary = format!(
            "{owner_name}'s claimed {awarded} for their {kind_label} was accepted."
        );
        Ok(ActionResult {
            version: self.version,
            event: "count_accepted".into(),
            finished: false,
            final_scores: None,
        })
    }

    fn handle_muggins(&mut self, seat_idx: usize) -> Result<ActionResult, ActionError> {
        if self.phase != Phase::Show || self.rules.scoring_mode != ScoringMode::CountAloud {
            return Err(ActionError::IllegalMove(
                "Muggins can only be called during count_aloud Show.".into(),
            ));
        }
        let slot = self.show_queue[self.show_cursor].clone();
        let owner_team = self.team_index_for_seat(slot.owner_index);
        let caller_team = self.team_index_for_seat(seat_idx);
        if caller_team == owner_team {
            return Err(ActionError::IllegalMove(
                "You cannot call Muggins on your own team.".into(),
            ));
        }
        let Some(claim) = self.pending_claim.take() else {
            return Err(ActionError::IllegalMove(
                "Wait for the player to claim their count before calling Muggins.".into(),
            ));
        };

        let starter = self.starter.expect("starter set");
        let cards = self.cards_for_slot(&slot);
        let actual = score_cribbage_hand(&cards, starter, slot.is_crib);
        let owner_name = self.seats[slot.owner_index].clone();
        let caller_name = self.seats[seat_idx].clone();
        let kind_label = if slot.is_crib { "crib" } else { "hand" };

        let (owner_awarded, muggins_pts, summary) = if claim.claimed_points < actual.total {
            let missed = actual.total - claim.claimed_points;
            (
                claim.claimed_points,
                missed,
                format!(
                    "Muggins! {owner_name} claimed {} but had {} — {caller_name} claims {missed} missed point{}!",
                    claim.claimed_points,
                    actual.total,
                    if missed == 1 { "" } else { "s" }
                ),
            )
        } else if claim.claimed_points > actual.total {
            (
                actual.total,
                0,
                format!(
                    "Over-claim rejected! {owner_name} claimed {} for their {kind_label}, verified at {}.",
                    claim.claimed_points, actual.total
                ),
            )
        } else {
            (
                actual.total,
                0,
                format!(
                    "Muggins checked: {owner_name}'s claim of {} was exact.",
                    actual.total
                ),
            )
        };

        self.scored_shows.push(ScoredShowEntry {
            owner: owner_name.clone(),
            is_crib: slot.is_crib,
            cards,
            starter,
            score: actual,
            awarded_points: owner_awarded,
            claimed_points: Some(claim.claimed_points),
            muggins_by: (muggins_pts > 0).then(|| caller_name.clone()),
            muggins_points: muggins_pts,
        });

        let owner_won = self.award_points(
            slot.owner_index,
            owner_awarded,
            format!("{owner_name}'s {kind_label} (+{owner_awarded})"),
        );
        if owner_won {
            self.version += 1;
            return Ok(ActionResult {
                version: self.version,
                event: "show_win".into(),
                finished: true,
                final_scores: Some(self.seat_scores_map()),
            });
        }

        if muggins_pts > 0 {
            let caller_won = self.award_points(
                seat_idx,
                muggins_pts,
                format!("Muggins on {owner_name}'s {kind_label} (+{muggins_pts})"),
            );
            if caller_won {
                self.version += 1;
                return Ok(ActionResult {
                    version: self.version,
                    event: "muggins_win".into(),
                    finished: true,
                    final_scores: Some(self.seat_scores_map()),
                });
            }
        }

        self.finish_show_slot();
        self.version += 1;
        self.last_summary = summary;
        Ok(ActionResult {
            version: self.version,
            event: "muggins_resolved".into(),
            finished: false,
            final_scores: None,
        })
    }

    fn handle_next_hand(&mut self) -> Result<ActionResult, ActionError> {
        if self.phase != Phase::HandSummary {
            return Err(ActionError::IllegalMove(
                "Cannot deal next hand until the current hand finishes Show.".into(),
            ));
        }
        self.dealer_index = (self.dealer_index + 1) % self.seats.len();
        self.collect_and_deal_new_hand();
        self.version += 1;
        let dealer_name = self.seats[self.dealer_index].clone();
        self.last_summary = format!(
            "Hand {} dealt. {dealer_name} deals — discard to {dealer_name}'s crib.",
            self.hand_number
        );
        Ok(ActionResult {
            version: self.version,
            event: "next_hand_dealt".into(),
            finished: false,
            final_scores: None,
        })
    }
}

fn build_tracks(seats: &[SeatId]) -> Vec<PegTrack> {
    if seats.len() == 4 {
        vec![
            PegTrack {
                team_id: "team_a".into(),
                members: vec![seats[0].clone(), seats[2].clone()],
                front_peg: 0,
                back_peg: 0,
                skunk_status: SkunkStatus::None,
            },
            PegTrack {
                team_id: "team_b".into(),
                members: vec![seats[1].clone(), seats[3].clone()],
                front_peg: 0,
                back_peg: 0,
                skunk_status: SkunkStatus::None,
            },
        ]
    } else {
        seats
            .iter()
            .map(|s| PegTrack {
                team_id: s.clone(),
                members: vec![s.clone()],
                front_peg: 0,
                back_peg: 0,
                skunk_status: SkunkStatus::None,
            })
            .collect()
    }
}

fn sort_hand(hand: &mut [Card]) {
    hand.sort_by_key(|c| (c.rank().unwrap().order_ace_low(), c.suit().unwrap()));
}

/// Score the most recently played card in `pegging_pile` (15, 31, pairs/trips/quads, runs of 3+).
pub fn score_pegging_play(pegging_pile: &[(usize, Card)], running_count: u8) -> (i32, Vec<String>) {
    let mut points = 0i32;
    let mut reasons = Vec::new();

    if running_count == 15 {
        points += 2;
        reasons.push("Fifteen +2".into());
    } else if running_count == 31 {
        points += 2;
        reasons.push("Thirty-One +2".into());
    }

    let n = pegging_pile.len();
    if n >= 2 {
        let last_rank = pegging_pile[n - 1].1.rank().unwrap();
        let mut same = 1usize;
        for i in (0..(n - 1)).rev() {
            if pegging_pile[i].1.rank().unwrap() == last_rank {
                same += 1;
            } else {
                break;
            }
        }
        match same {
            2 => {
                points += 2;
                reasons.push("Pair +2".into());
            }
            3 => {
                points += 6;
                reasons.push("Pair Royal (3 of a kind) +6".into());
            }
            4 => {
                points += 12;
                reasons.push("Double Pair Royal (4 of a kind) +12".into());
            }
            _ => {}
        }
    }

    // Runs of 3+ in trailing sequence (in ANY order!).
    if n >= 3 {
        for len in (3..=n).rev() {
            let suffix = &pegging_pile[(n - len)..n];
            let mut orders: Vec<u8> = suffix
                .iter()
                .map(|(_, c)| c.rank().unwrap().order_ace_low())
                .collect();
            orders.sort_unstable();
            let distinct = orders.windows(2).all(|w| w[0] != w[1]);
            if distinct && (orders[len - 1] - orders[0] + 1) as usize == len {
                points += len as i32;
                reasons.push(format!("Run of {len} +{len}"));
                break;
            }
        }
    }

    (points, reasons)
}

impl GameEngine for CribbageEngine {
    fn kind(&self) -> GameKind {
        GameKind::Cribbage
    }

    fn version(&self) -> u64 {
        self.version
    }

    fn seats(&self) -> &[SeatId] {
        &self.seats
    }

    fn is_finished(&self) -> bool {
        self.finished
    }

    fn standings(&self) -> Vec<fch_core::engine::ScoringSide<'_>> {
        self.tracks
            .iter()
            .enumerate()
            .map(|(i, track)| fch_core::engine::ScoringSide {
                seats: track.members.iter().collect(),
                score: track.front_peg,
                won: self.winner_team.map(|winner| winner == i),
            })
            .collect()
    }

    fn apply_action(
        &mut self,
        seat: SeatId,
        expected_version: Option<u64>,
        action: Value,
    ) -> Result<ActionResult, ActionError> {
        if let Some(expected) = expected_version {
            if expected != self.version {
                return Err(ActionError::StaleVersion(format!(
                    "expected version {expected}, current version is {}",
                    self.version
                )));
            }
        }
        let seat_idx = self.seat_index(&seat)?;
        if self.finished {
            return Err(ActionError::GameOver(
                "Cribbage game is already finished.".into(),
            ));
        }

        let parsed: CribbageAction = serde_json::from_value(action)
            .map_err(|e| ActionError::InvalidPayload(format!("invalid cribbage action: {e}")))?;

        match parsed {
            CribbageAction::CutForDealer { index } => self.handle_cut_for_dealer(seat_idx, index),
            CribbageAction::DiscardToCrib { card_ids } => {
                self.handle_discard_to_crib(seat_idx, card_ids)
            }
            CribbageAction::CutStarter { index } => self.handle_cut_starter(seat_idx, index),
            CribbageAction::PlayCard { card_id } => self.handle_play_card(seat_idx, card_id),
            CribbageAction::Go => self.handle_go(seat_idx),
            CribbageAction::AdvanceShow => self.handle_advance_show(),
            CribbageAction::ClaimCount { points } => self.handle_claim_count(seat_idx, points),
            CribbageAction::AcceptCount => self.handle_accept_count(seat_idx),
            CribbageAction::Muggins => self.handle_muggins(seat_idx),
            CribbageAction::NextHand => self.handle_next_hand(),
        }
    }

    fn view_for(&self, seat: Option<SeatId>) -> SeatView {
        let viewer_idx = seat
            .as_ref()
            .and_then(|s| self.seats.iter().position(|id| id == s));

        let active_seats: Vec<SeatId> = match self.phase {
            Phase::CutForDealer => self
                .cut_candidates
                .iter()
                .filter(|idx| !self.cut_cards.contains_key(idx))
                .map(|&idx| self.seats[idx].clone())
                .collect(),
            Phase::DiscardToCrib => (0..self.seats.len())
                .filter(|&i| !self.discarded[i])
                .map(|i| self.seats[i].clone())
                .collect(),
            Phase::CutStarter | Phase::Pegging => vec![self.seats[self.current_turn].clone()],
            Phase::Show => {
                let slot = &self.show_queue[self.show_cursor];
                match self.rules.scoring_mode {
                    ScoringMode::VerifiedAuto => vec![self.seats[slot.owner_index].clone()],
                    ScoringMode::CountAloud => match &self.pending_claim {
                        None => vec![self.seats[slot.owner_index].clone()],
                        Some(claim) => {
                            let owner_team = self.team_index_for_seat(slot.owner_index);
                            (0..self.seats.len())
                                .filter(|&i| {
                                    let t = self.team_index_for_seat(i);
                                    t != owner_team && !claim.accepted_team_indices.contains(&t)
                                })
                                .map(|i| self.seats[i].clone())
                                .collect()
                        }
                    },
                }
            }
            Phase::HandSummary => vec![self.seats[(self.dealer_index + 1) % self.seats.len()].clone()],
            Phase::Finished => Vec::new(),
        };

        let my_hand: Option<Vec<Card>> = viewer_idx.map(|idx| self.hands[idx].clone());
        let hand_counts: BTreeMap<SeatId, usize> = self
            .seats
            .iter()
            .enumerate()
            .map(|(i, s)| (s.clone(), self.hands[i].len()))
            .collect();

        // Reveal the active Show slot's cards on the table as each hand/crib is counted,
        // while keeping future uncounted hands and the crib hidden until their turn!
        let current_show_view = if self.phase == Phase::Show {
            let slot = &self.show_queue[self.show_cursor];
            let cards = Some(self.cards_for_slot(slot));
            Some(json!({
                "owner": self.seats[slot.owner_index],
                "is_crib": slot.is_crib,
                "cards": cards,
                "claimed_points": self.pending_claim.as_ref().map(|c| c.claimed_points),
            }))
        } else {
            None
        };

        let pegging_pile_view: Vec<Value> = self
            .pegging_pile
            .iter()
            .map(|(idx, card)| {
                json!({
                    "seat": self.seats[*idx],
                    "card": card,
                })
            })
            .collect();

        let current_cuts_view: Vec<CutCardRecord> = self
            .cut_cards
            .iter()
            .map(|(&idx, &card)| CutCardRecord {
                seat: self.seats[idx].clone(),
                card,
            })
            .collect();

        let legal_actions = match viewer_idx {
            None => json!({ "actions": [] }),
            Some(idx) => match self.phase {
                Phase::CutForDealer => {
                    let can_cut = self.cut_candidates.contains(&idx)
                        && !self.cut_cards.contains_key(&idx);
                    json!({
                        "actions": if can_cut { vec!["cut_for_dealer"] } else { vec![] },
                        "can_cut_for_dealer": can_cut,
                    })
                }
                Phase::DiscardToCrib => {
                    let can_discard = !self.discarded[idx];
                    json!({
                        "actions": if can_discard { vec!["discard_to_crib"] } else { vec![] },
                        "can_discard": can_discard,
                        "required_discards": self.required_discards(),
                    })
                }
                Phase::CutStarter => {
                    let can_cut = idx == self.current_turn;
                    json!({
                        "actions": if can_cut { vec!["cut_starter"] } else { vec![] },
                        "can_cut_starter": can_cut,
                    })
                }
                Phase::Pegging => {
                    if idx == self.current_turn {
                        let playable: Vec<CardId> = self.hands[idx]
                            .iter()
                            .filter(|c| {
                                self.running_count + c.rank().unwrap().pip_value_ace_low() <= 31
                            })
                            .map(|c| c.id)
                            .collect();
                        let can_go = playable.is_empty();
                        let actions = if can_go { vec!["go"] } else { vec!["play_card"] };
                        json!({
                            "actions": actions,
                            "playable_card_ids": playable,
                            "can_go": can_go,
                        })
                    } else {
                        json!({
                            "actions": [],
                            "playable_card_ids": [],
                            "can_go": false,
                        })
                    }
                }
                Phase::Show => {
                    let slot = &self.show_queue[self.show_cursor];
                    match self.rules.scoring_mode {
                        ScoringMode::VerifiedAuto => json!({
                            "actions": ["advance_show"],
                            "can_advance_show": true,
                        }),
                        ScoringMode::CountAloud => match &self.pending_claim {
                            None => {
                                let can_claim = idx == slot.owner_index;
                                json!({
                                    "actions": if can_claim { vec!["claim_count"] } else { vec![] },
                                    "can_claim_count": can_claim,
                                })
                            }
                            Some(claim) => {
                                let owner_team = self.team_index_for_seat(slot.owner_index);
                                let my_team = self.team_index_for_seat(idx);
                                let can_respond = my_team != owner_team
                                    && !claim.accepted_team_indices.contains(&my_team);
                                json!({
                                    "actions": if can_respond { vec!["accept_count", "muggins"] } else { vec![] },
                                    "can_accept_count": can_respond,
                                    "can_muggins": can_respond,
                                })
                            }
                        },
                    }
                }
                Phase::HandSummary => json!({
                    "actions": ["next_hand"],
                    "can_next_hand": true,
                }),
                Phase::Finished => json!({ "actions": [] }),
            },
        };

        let state = json!({
            "rules": self.rules,
            "seats": self.seats,
            "tracks": self.tracks,
            "hand_number": self.hand_number,
            "dealer": if self.phase == Phase::CutForDealer { None } else { Some(&self.seats[self.dealer_index]) },
            "deck_count": self.deck.len(),
            "crib_count": self.crib.len(),
            "starter": self.starter,
            "my_hand": my_hand,
            "hand_counts": hand_counts,
            "discarded": self.seats.iter().enumerate().map(|(i, s)| (s.clone(), self.discarded[i])).collect::<BTreeMap<_, _>>(),
            "current_cuts": current_cuts_view,
            "last_cut_result": self.last_cut_result,
            "running_count": self.running_count,
            "pegging_pile": pegging_pile_view,
            "pegging_log": self.pegging_log,
            "last_pegging_sequence": self.last_pegging_sequence,
            "his_heels_event": self.his_heels_event,
            "current_show": current_show_view,
            "scored_shows": self.scored_shows,
            "recent_peg_events": self.recent_peg_events,
            "winner_team": self.winner_team.map(|idx| &self.tracks[idx].team_id),
        });

        SeatView {
            kind: GameKind::Cribbage,
            version: self.version,
            seat,
            phase: self.phase.as_str().to_string(),
            active_seats,
            finished: self.finished,
            scores: self.seat_scores_map(),
            state,
            legal_actions,
            summary: self.last_summary.clone(),
        }
    }

    fn snapshot(&self) -> Value {
        serde_json::to_value(self).expect("CribbageEngine serializes cleanly")
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use fch_core::Suit;
    use fch_core::cards::CardFace;

    fn card(id: CardId, rank: Rank, suit: Suit) -> Card {
        Card {
            id,
            deck_index: 0,
            face: CardFace::Standard { suit, rank },
        }
    }

    fn seat_ids(names: &[&str]) -> Vec<SeatId> {
        names.iter().map(|s| s.to_string()).collect()
    }

    #[test]
    fn classic_29_point_hand() {
        let hand = [
            card(1, Rank::Five, Suit::Clubs),
            card(2, Rank::Five, Suit::Diamonds),
            card(3, Rank::Five, Suit::Spades),
            card(4, Rank::Jack, Suit::Hearts),
        ];
        let starter = card(5, Rank::Five, Suit::Hearts);
        let score = score_cribbage_hand(&hand, starter, false);
        assert_eq!(score.total, 29);
        assert_eq!(
            score.items.iter().filter(|i| i.category == "fifteen").count(),
            8
        );
        assert_eq!(
            score.items.iter().filter(|i| i.category == "pair").count(),
            6
        );
        assert_eq!(
            score.items.iter().filter(|i| i.category == "nobs").count(),
            1
        );
        assert!(score.breakdown.iter().any(|s| s.contains("His Nobs (J♥) +1")));
    }

    #[test]
    fn classic_28_point_hand() {
        let hand = [
            card(1, Rank::Five, Suit::Clubs),
            card(2, Rank::Five, Suit::Diamonds),
            card(3, Rank::Five, Suit::Spades),
            card(4, Rank::Five, Suit::Hearts),
        ];
        let starter = card(5, Rank::Ten, Suit::Clubs);
        let score = score_cribbage_hand(&hand, starter, false);
        assert_eq!(score.total, 28);
    }

    #[test]
    fn classic_24_point_double_double_run() {
        let hand = [
            card(1, Rank::Seven, Suit::Clubs),
            card(2, Rank::Seven, Suit::Diamonds),
            card(3, Rank::Eight, Suit::Spades),
            card(4, Rank::Eight, Suit::Hearts),
        ];
        let starter = card(5, Rank::Nine, Suit::Clubs);
        let score = score_cribbage_hand(&hand, starter, false);
        assert_eq!(score.total, 24);
        assert_eq!(
            score.items.iter().filter(|i| i.category == "fifteen").count(),
            4
        );
        assert_eq!(
            score.items.iter().filter(|i| i.category == "pair").count(),
            2
        );
        assert_eq!(
            score.items.iter().filter(|i| i.category == "run").count(),
            4
        );
    }

    #[test]
    fn zero_point_nineteen_hand() {
        let hand = [
            card(1, Rank::Two, Suit::Clubs),
            card(2, Rank::Four, Suit::Diamonds),
            card(3, Rank::Six, Suit::Spades),
            card(4, Rank::Eight, Suit::Hearts),
        ];
        let starter = card(5, Rank::King, Suit::Clubs);
        let score = score_cribbage_hand(&hand, starter, false);
        assert_eq!(score.total, 0);
        assert!(score.breakdown.is_empty());
    }

    #[test]
    fn crib_flush_requires_all_five_cards() {
        let hand = [
            card(1, Rank::Two, Suit::Spades),
            card(2, Rank::Four, Suit::Spades),
            card(3, Rank::Six, Suit::Spades),
            card(4, Rank::King, Suit::Spades),
        ];
        let off_suit_starter = card(5, Rank::Eight, Suit::Hearts);
        let same_suit_starter = card(6, Rank::Eight, Suit::Spades);

        // Regular hand gets +4 for 4-card flush.
        let hand_4 = score_cribbage_hand(&hand, off_suit_starter, false);
        assert_eq!(hand_4.total, 4);

        // Crib gets 0 for 4-card flush!
        let crib_4 = score_cribbage_hand(&hand, off_suit_starter, true);
        assert_eq!(crib_4.total, 0);

        // Crib DOES get +5 for 5-card flush!
        let crib_5 = score_cribbage_hand(&hand, same_suit_starter, true);
        assert_eq!(crib_5.total, 5);
    }

    #[test]
    fn pegging_scores_fifteen_31_out_of_order_run_trips_and_go() {
        // 6 -> 4 -> 5 = count 15 (+2) AND out-of-order run of 3 (+3) = +5!
        let pile_run = vec![
            (0, card(1, Rank::Six, Suit::Clubs)),
            (1, card(2, Rank::Four, Suit::Diamonds)),
            (0, card(3, Rank::Five, Suit::Spades)),
        ];
        let (pts, reasons) = score_pegging_play(&pile_run, 15);
        assert_eq!(pts, 5, "reasons: {reasons:?}");

        // Three 7s in a row -> Pair Royal +6.
        let pile_trips = vec![
            (0, card(1, Rank::Seven, Suit::Clubs)),
            (1, card(2, Rank::Seven, Suit::Diamonds)),
            (0, card(3, Rank::Seven, Suit::Spades)),
        ];
        let (pts_trips, _) = score_pegging_play(&pile_trips, 21);
        assert_eq!(pts_trips, 6);

        // Reaching exact 31 with a matching 10 -> 31 (+2) + Pair (+2) = +4!
        let pile_31 = vec![
            (0, card(1, Rank::Ace, Suit::Clubs)),
            (1, card(2, Rank::Ten, Suit::Diamonds)),
            (0, card(3, Rank::Ten, Suit::Spades)),
            (1, card(4, Rank::Ten, Suit::Hearts)),
        ];
        let (pts_31, _) = score_pegging_play(&pile_31, 31);
        assert_eq!(pts_31, 2 + 6); // 31 (+2) + Pair Royal of 10s (+6) = 8!
    }

    /// Helper to deterministically put specific cards into a 2-player engine right at Pegging.
    fn setup_2p_pegging(
        p0_cards: Vec<(Rank, Suit)>,
        p1_cards: Vec<(Rank, Suit)>,
        starter_spec: (Rank, Suit),
        dealer_index: usize,
        rules: CribbageRules,
    ) -> CribbageEngine {
        let mut eng = CribbageEngine::new(seat_ids(&["alice", "bob"]), rules).unwrap();
        let mut all = DeckSpec::STANDARD_52.build();
        let mut take = |rank: Rank, suit: Suit| -> Card {
            let pos = all
                .iter()
                .position(|c| c.rank() == Some(rank) && c.suit() == Some(suit))
                .expect("card available");
            all.remove(pos)
        };

        let h0: Vec<Card> = p0_cards.into_iter().map(|(r, s)| take(r, s)).collect();
        let h1: Vec<Card> = p1_cards.into_iter().map(|(r, s)| take(r, s)).collect();
        let starter = take(starter_spec.0, starter_spec.1);
        let crib: Vec<Card> = (0..4).map(|_| all.pop().unwrap()).collect();

        eng.dealer_index = dealer_index;
        eng.hand_number = 1;
        eng.hands = vec![h0, h1];
        eng.crib = crib;
        eng.starter = Some(starter);
        eng.deck = all;
        eng.discarded = vec![true, true];
        eng.phase = Phase::Pegging;
        eng.current_turn = (dealer_index + 1) % 2;
        eng.validate_integrity().unwrap();
        eng
    }

    #[test]
    fn sudden_death_win_at_121_during_pegging_ends_before_show() {
        let mut eng = setup_2p_pegging(
            vec![
                (Rank::Six, Suit::Clubs),
                (Rank::Five, Suit::Spades),
                (Rank::Ten, Suit::Clubs),
                (Rank::Nine, Suit::Clubs),
            ],
            vec![
                (Rank::Four, Suit::Diamonds),
                (Rank::Eight, Suit::Diamonds),
                (Rank::King, Suit::Hearts),
                (Rank::Queen, Suit::Hearts),
            ],
            (Rank::Two, Suit::Hearts),
            1, // Bob deals, Alice leads!
            CribbageRules::default(),
        );
        // Set Alice at 117, Bob at 119.
        eng.tracks[0].front_peg = 117;
        eng.tracks[1].front_peg = 119;

        // Alice plays 6♣ (count 6).
        let a6 = eng.hands[0][0].id;
        eng.apply_action(
            "alice".into(),
            Some(eng.version()),
            json!({ "action": "play_card", "card_id": a6 }),
        )
        .unwrap();

        // Bob plays 4♦ (count 10).
        let b4 = eng.hands[1][0].id;
        eng.apply_action(
            "bob".into(),
            Some(eng.version()),
            json!({ "action": "play_card", "card_id": b4 }),
        )
        .unwrap();

        // Alice plays 5♠ (count 15 -> +2 AND run 6-4-5 -> +3 = +5 -> 117 + 5 = 121!)
        let a5 = eng.hands[0][0].id;
        let res = eng
            .apply_action(
                "alice".into(),
                Some(eng.version()),
                json!({ "action": "play_card", "card_id": a5 }),
            )
            .unwrap();

        assert!(res.finished);
        assert_eq!(eng.phase, Phase::Finished);
        assert_eq!(eng.tracks[0].front_peg, 121);
        assert_eq!(eng.tracks[0].back_peg, 117);
        assert_eq!(eng.tracks[1].front_peg, 119);
        assert!(eng.scored_shows.is_empty(), "game ended during pegging before Show");
        eng.validate_integrity().unwrap();
    }

    #[test]
    fn full_2p_round_with_go_secrecy_count_aloud_muggins_and_restore() {
        // Test full cut -> discard -> cut starter -> pegging (including Go) -> count_aloud + Muggins -> next_hand!
        let rules = CribbageRules {
            target_score: 121,
            scoring_mode: ScoringMode::CountAloud,
            enable_skunk_tracking: true,
        };
        let mut eng = CribbageEngine::new(seat_ids(&["alice", "bob"]), rules).unwrap();

        // Cut for dealer until resolved (handles any random tie cleanly).
        while eng.phase == Phase::CutForDealer {
            let active = eng.view_for(None).active_seats;
            for s in active {
                eng.apply_action(
                    s,
                    Some(eng.version()),
                    json!({ "action": "cut_for_dealer" }),
                )
                .unwrap();
                if eng.phase != Phase::CutForDealer {
                    break;
                }
            }
        }
        assert_eq!(eng.phase, Phase::DiscardToCrib);
        eng.validate_integrity().unwrap();

        // Verify hidden-hand secrecy: Alice sees only her 6 cards, Bob sees only his 6, spectator sees none!
        let v_alice = eng.view_for(Some("alice".into()));
        let v_bob = eng.view_for(Some("bob".into()));
        let v_spec = eng.view_for(None);
        assert_eq!(v_alice.state["my_hand"].as_array().unwrap().len(), 6);
        assert_eq!(v_bob.state["my_hand"].as_array().unwrap().len(), 6);
        assert_ne!(v_alice.state["my_hand"], v_bob.state["my_hand"]);
        assert!(v_spec.state["my_hand"].is_null());
        assert!(v_alice.state.get("deck").is_none());
        assert!(v_alice.state.get("crib").is_none());

        // Both discard 2 cards to crib.
        for seat in ["alice", "bob"] {
            let v = eng.view_for(Some(seat.into()));
            let ids: Vec<CardId> = v.state["my_hand"]
                .as_array()
                .unwrap()
                .iter()
                .take(2)
                .map(|c| c["id"].as_u64().unwrap() as CardId)
                .collect();
            eng.apply_action(
                seat.into(),
                Some(eng.version()),
                json!({ "action": "discard_to_crib", "card_ids": ids }),
            )
            .unwrap();
        }
        assert_eq!(eng.phase, Phase::CutStarter);
        eng.validate_integrity().unwrap();

        // Non-dealer cuts starter.
        let cutter = eng.view_for(None).active_seats[0].clone();
        eng.apply_action(
            cutter,
            Some(eng.version()),
            json!({ "action": "cut_starter" }),
        )
        .unwrap();
        assert_eq!(eng.phase, Phase::Pegging);
        eng.validate_integrity().unwrap();

        // Snapshot & restore mid-pegging!
        let snap = eng.snapshot();
        let mut restored = restore(snap).unwrap();
        assert_eq!(restored.version(), eng.version());

        // Play all cards through Pegging (handling Go whenever required).
        let mut steps = 0;
        while restored.view_for(None).phase == "pegging" {
            steps += 1;
            assert!(steps < 40, "pegging should terminate cleanly");
            let active = restored.view_for(None).active_seats[0].clone();
            let v = restored.view_for(Some(active.clone()));
            if v.legal_actions["can_go"] == true {
                restored
                    .apply_action(active, Some(restored.version()), json!({ "action": "go" }))
                    .unwrap();
            } else {
                let card_id = v.legal_actions["playable_card_ids"][0].as_u64().unwrap() as CardId;
                restored
                    .apply_action(
                        active,
                        Some(restored.version()),
                        json!({ "action": "play_card", "card_id": card_id }),
                    )
                    .unwrap();
            }
        }
        assert_eq!(restored.view_for(None).phase, "show");

        // In count_aloud Show: first player deliberately claims 0 and opponent calls Muggins;
        // remaining slots claim 29 (over-claim) and opponent calls Muggins to reject!
        let mut slot_num = 0;
        while restored.view_for(None).phase == "show" {
            let claimant = restored.view_for(None).active_seats[0].clone();
            let claim_pts = if slot_num == 0 { 0 } else { 29 };
            restored
                .apply_action(
                    claimant,
                    Some(restored.version()),
                    json!({ "action": "claim_count", "points": claim_pts }),
                )
                .unwrap();

            let responder = restored.view_for(None).active_seats[0].clone();
            restored
                .apply_action(
                    responder,
                    Some(restored.version()),
                    json!({ "action": "muggins" }),
                )
                .unwrap();
            slot_num += 1;
        }
        assert_eq!(slot_num, 3); // non-dealer hand, dealer hand, dealer crib
        assert_eq!(restored.view_for(None).phase, "hand_summary");

        // Advance to next hand and verify dealer rotated & 52 cards conserved.
        let old_dealer = restored.view_for(None).state["dealer"].as_str().unwrap().to_string();
        let next_actor = restored.view_for(None).active_seats[0].clone();
        restored
            .apply_action(
                next_actor,
                Some(restored.version()),
                json!({ "action": "next_hand" }),
            )
            .unwrap();
        let new_view = restored.view_for(None);
        assert_eq!(new_view.phase, "discard_to_crib");
        assert_ne!(new_view.state["dealer"].as_str().unwrap(), old_dealer);
    }

    #[test]
    fn four_player_partnership_round_and_verified_auto_show() {
        let mut eng = CribbageEngine::new(
            seat_ids(&["p0", "p1", "p2", "p3"]),
            CribbageRules::default(),
        )
        .unwrap();
        assert_eq!(eng.tracks.len(), 2);
        assert_eq!(eng.tracks[0].members, vec!["p0", "p2"]);
        assert_eq!(eng.tracks[1].members, vec!["p1", "p3"]);

        // Cut for dealer.
        while eng.phase == Phase::CutForDealer {
            let active = eng.view_for(None).active_seats;
            for s in active {
                eng.apply_action(s, Some(eng.version()), json!({ "action": "cut_for_dealer" }))
                    .unwrap();
                if eng.phase != Phase::CutForDealer {
                    break;
                }
            }
        }
        assert_eq!(eng.phase, Phase::DiscardToCrib);

        // Each of the 4 players was dealt 5 cards and discards 1 to the crib.
        for s in ["p0", "p1", "p2", "p3"] {
            let v = eng.view_for(Some(s.into()));
            assert_eq!(v.state["my_hand"].as_array().unwrap().len(), 5);
            let id = v.state["my_hand"][0]["id"].as_u64().unwrap() as CardId;
            eng.apply_action(
                s.into(),
                Some(eng.version()),
                json!({ "action": "discard_to_crib", "card_ids": [id] }),
            )
            .unwrap();
        }
        assert_eq!(eng.phase, Phase::CutStarter);
        assert_eq!(eng.crib.len(), 4);
        eng.validate_integrity().unwrap();

        // Cut starter.
        let cutter = eng.view_for(None).active_seats[0].clone();
        eng.apply_action(cutter, Some(eng.version()), json!({ "action": "cut_starter" }))
            .unwrap();
        assert_eq!(eng.phase, Phase::Pegging);

        // Complete Pegging.
        while eng.phase == Phase::Pegging {
            let active = eng.view_for(None).active_seats[0].clone();
            let v = eng.view_for(Some(active.clone()));
            if v.legal_actions["can_go"] == true {
                eng.apply_action(active, Some(eng.version()), json!({ "action": "go" }))
                    .unwrap();
            } else {
                let card_id = v.legal_actions["playable_card_ids"][0].as_u64().unwrap() as CardId;
                eng.apply_action(
                    active,
                    Some(eng.version()),
                    json!({ "action": "play_card", "card_id": card_id }),
                )
                .unwrap();
            }
        }
        assert_eq!(eng.phase, Phase::Show);
        eng.validate_integrity().unwrap();

        // Verified Auto Show: 4 player hands + 1 dealer crib = 5 advance_show steps.
        let mut steps = 0;
        while eng.phase == Phase::Show {
            let owner = eng.view_for(None).active_seats[0].clone();
            eng.apply_action(owner, Some(eng.version()), json!({ "action": "advance_show" }))
                .unwrap();
            steps += 1;
        }
        assert_eq!(steps, 5);
        assert_eq!(eng.phase, Phase::HandSummary);
        assert_eq!(eng.scored_shows.len(), 5);
        assert!(eng.scored_shows[4].is_crib);
        // Partnership scores match across teammates (p0 == p2 and p1 == p3).
        let scores = eng.view_for(None).scores;
        assert_eq!(scores["p0"], scores["p2"]);
        assert_eq!(scores["p1"], scores["p3"]);
        eng.validate_integrity().unwrap();
    }

    #[test]
    fn skunk_and_double_skunk_tracked_on_finish() {
        let mut eng = setup_2p_pegging(
            vec![
                (Rank::Five, Suit::Clubs),
                (Rank::Five, Suit::Diamonds),
                (Rank::Five, Suit::Spades),
                (Rank::Jack, Suit::Hearts),
            ],
            vec![
                (Rank::Two, Suit::Clubs),
                (Rank::Four, Suit::Diamonds),
                (Rank::Six, Suit::Spades),
                (Rank::Eight, Suit::Hearts),
            ],
            (Rank::Five, Suit::Hearts),
            1, // Bob deals, Alice shows first with 29!
            CribbageRules::default(),
        );
        eng.tracks[0].front_peg = 100;
        eng.tracks[1].front_peg = 55; // < 61 -> Double Skunk!
        eng.transition_to_show();

        let res = eng
            .apply_action(
                "alice".into(),
                Some(eng.version()),
                json!({ "action": "advance_show" }),
            )
            .unwrap();
        assert!(res.finished);
        assert_eq!(eng.tracks[0].front_peg, 121);
        assert_eq!(eng.tracks[0].skunk_status, SkunkStatus::None);
        assert_eq!(eng.tracks[1].skunk_status, SkunkStatus::DoubleSkunk);
    }

    #[test]
    fn three_player_cribbage_deals_direct_crib_card_and_plays_cleanly() {
        let mut eng = CribbageEngine::new(
            seat_ids(&["p0", "p1", "p2"]),
            CribbageRules {
                target_score: 61,
                scoring_mode: ScoringMode::VerifiedAuto,
                enable_skunk_tracking: true,
            },
        )
        .unwrap();
        assert_eq!(eng.tracks.len(), 3);

        while eng.phase == Phase::CutForDealer {
            let active = eng.view_for(None).active_seats;
            for s in active {
                eng.apply_action(s, Some(eng.version()), json!({ "action": "cut_for_dealer" }))
                    .unwrap();
                if eng.phase != Phase::CutForDealer {
                    break;
                }
            }
        }
        assert_eq!(eng.phase, Phase::DiscardToCrib);
        assert_eq!(eng.crib.len(), 1, "3P deals 1 starter card straight into the crib");
        eng.validate_integrity().unwrap();

        for s in ["p0", "p1", "p2"] {
            let v = eng.view_for(Some(s.into()));
            assert_eq!(v.state["my_hand"].as_array().unwrap().len(), 5);
            let id = v.state["my_hand"][0]["id"].as_u64().unwrap() as CardId;
            eng.apply_action(
                s.into(),
                Some(eng.version()),
                json!({ "action": "discard_to_crib", "card_ids": [id] }),
            )
            .unwrap();
        }
        assert_eq!(eng.crib.len(), 4);
        assert_eq!(eng.phase, Phase::CutStarter);

        let cutter = eng.view_for(None).active_seats[0].clone();
        eng.apply_action(cutter, Some(eng.version()), json!({ "action": "cut_starter" }))
            .unwrap();

        while eng.phase == Phase::Pegging {
            let active = eng.view_for(None).active_seats[0].clone();
            let v = eng.view_for(Some(active.clone()));
            if v.legal_actions["can_go"] == true {
                eng.apply_action(active, Some(eng.version()), json!({ "action": "go" }))
                    .unwrap();
            } else {
                let card_id = v.legal_actions["playable_card_ids"][0].as_u64().unwrap() as CardId;
                eng.apply_action(
                    active,
                    Some(eng.version()),
                    json!({ "action": "play_card", "card_id": card_id }),
                )
                .unwrap();
            }
        }
        if !eng.is_finished() {
            let mut shows = 0;
            while eng.phase == Phase::Show {
                let owner = eng.view_for(None).active_seats[0].clone();
                eng.apply_action(owner, Some(eng.version()), json!({ "action": "advance_show" }))
                    .unwrap();
                shows += 1;
            }
            assert!(shows <= 4);
        }
        eng.validate_integrity().unwrap();
    }

    #[test]
    fn go_continues_playing_under_31_and_scores_single_go_point() {
        let mut eng = setup_2p_pegging(
            vec![
                (Rank::Ten, Suit::Clubs),
                (Rank::Ten, Suit::Spades),
                (Rank::Two, Suit::Clubs),
                (Rank::Three, Suit::Clubs),
            ],
            vec![
                (Rank::Eight, Suit::Diamonds),
                (Rank::Nine, Suit::Diamonds),
                (Rank::Seven, Suit::Diamonds),
                (Rank::Six, Suit::Diamonds),
            ],
            (Rank::Ace, Suit::Hearts),
            1, // Bob deals, Alice leads.
            CribbageRules::default(),
        );

        let a10c = eng.hands[0][0].id;
        let a10s = eng.hands[0][1].id;
        let a2c = eng.hands[0][2].id;
        let b8d = eng.hands[1][0].id;

        // Alice plays 10♣ (10), Bob plays 8♦ (18), Alice plays 10♠ (28).
        eng.apply_action("alice".into(), Some(eng.version()), json!({ "action": "play_card", "card_id": a10c })).unwrap();
        eng.apply_action("bob".into(), Some(eng.version()), json!({ "action": "play_card", "card_id": b8d })).unwrap();
        eng.apply_action("alice".into(), Some(eng.version()), json!({ "action": "play_card", "card_id": a10s })).unwrap();
        assert_eq!(eng.running_count, 28);

        // Bob cannot play (smallest card is 6 -> 34 > 31).
        let b6d = eng.hands[1].iter().find(|c| c.rank() == Some(Rank::Six)).unwrap().id;
        assert!(eng.apply_action("bob".into(), Some(eng.version()), json!({ "action": "play_card", "card_id": b6d })).is_err());

        // Bob says Go -> Alice STILL has 2♣ (30 <= 31), so turn returns to Alice!
        eng.apply_action("bob".into(), Some(eng.version()), json!({ "action": "go" })).unwrap();
        assert_eq!(eng.current_turn, 0);
        // Alice cannot say Go while holding 2♣!
        assert!(eng.apply_action("alice".into(), Some(eng.version()), json!({ "action": "go" })).is_err());

        // Alice plays 2♣ (30); her last card is 3♣ (33 > 31), so she pegs +1 for Go and count resets to 0 with Bob leading!
        eng.apply_action("alice".into(), Some(eng.version()), json!({ "action": "play_card", "card_id": a2c })).unwrap();
        assert_eq!(eng.tracks[0].front_peg, 1);
        assert_eq!(eng.running_count, 0);
        assert_eq!(eng.current_turn, 1);
        eng.validate_integrity().unwrap();
    }

    #[test]
    fn his_heels_and_show_order_and_exact_muggins_accounting() {
        // 1. His Heels immediate win at 120 -> 121 when Jack is cut!
        let mut eng = setup_2p_pegging(
            vec![
                (Rank::Two, Suit::Clubs),
                (Rank::Four, Suit::Diamonds),
                (Rank::Six, Suit::Spades),
                (Rank::Eight, Suit::Hearts),
            ],
            vec![
                (Rank::Three, Suit::Clubs),
                (Rank::Five, Suit::Diamonds),
                (Rank::Seven, Suit::Spades),
                (Rank::Nine, Suit::Hearts),
            ],
            (Rank::King, Suit::Clubs),
            0, // Alice deals, Bob cuts starter
            CribbageRules::default(),
        );
        // Put starter back into deck, move a Jack to the end of deck, set phase = CutStarter!
        let old_starter = eng.starter.take().unwrap();
        eng.deck.push(old_starter);
        let j_pos = eng
            .deck
            .iter()
            .position(|c| c.rank() == Some(Rank::Jack))
            .unwrap();
        let jack = eng.deck.remove(j_pos);
        eng.deck.push(jack);
        eng.phase = Phase::CutStarter;
        eng.current_turn = 1;
        eng.tracks[0].front_peg = 120;
        eng.tracks[1].front_peg = 85; // < 91 -> Skunk!
        eng.validate_integrity().unwrap();

        let res = eng
            .apply_action("bob".into(), Some(eng.version()), json!({ "action": "cut_starter" }))
            .unwrap();
        assert!(res.finished);
        assert_eq!(res.event, "his_heels_win");
        assert_eq!(eng.tracks[0].front_peg, 121);
        assert_eq!(eng.tracks[1].skunk_status, SkunkStatus::Skunk);

        // 2. Show order sudden-death: non-dealer counts BEFORE dealer!
        let mut eng2 = setup_2p_pegging(
            // Non-dealer Alice: 4 points (5♣+10♣ = 15 + pair of 10s = 4)
            vec![
                (Rank::Five, Suit::Clubs),
                (Rank::Ten, Suit::Clubs),
                (Rank::Ten, Suit::Diamonds),
                (Rank::Ace, Suit::Spades),
            ],
            // Dealer Bob: 29-point hand (would win if he got to count!)
            vec![
                (Rank::Five, Suit::Diamonds),
                (Rank::Five, Suit::Spades),
                (Rank::Five, Suit::Hearts),
                (Rank::Jack, Suit::Clubs),
            ],
            (Rank::Two, Suit::Clubs),
            1, // Bob deals, Alice is non-dealer
            CribbageRules::default(),
        );
        eng2.tracks[0].front_peg = 119;
        eng2.tracks[1].front_peg = 120;
        eng2.transition_to_show();
        let r = eng2
            .apply_action("alice".into(), Some(eng2.version()), json!({ "action": "advance_show" }))
            .unwrap();
        assert!(r.finished);
        assert_eq!(eng2.tracks[0].front_peg, 121);
        assert_eq!(eng2.tracks[1].front_peg, 120, "dealer never counted after non-dealer won");

        // 3. Exact Muggins math: under-claim awards missed points; over-claim rejected!
        let mut eng3 = setup_2p_pegging(
            // Alice: 5♣ 5♦ 10♠ 10♥ + starter 2♣ -> 4 fifteens (8) + 2 pairs (4) = 12 pts!
            vec![
                (Rank::Five, Suit::Clubs),
                (Rank::Five, Suit::Diamonds),
                (Rank::Ten, Suit::Spades),
                (Rank::Ten, Suit::Hearts),
            ],
            // Bob: 7♣ 8♣ 9♦ K♠ + starter 2♣ -> 7+8=15 (2) + run 7-8-9 (3) = 5 pts!
            vec![
                (Rank::Seven, Suit::Clubs),
                (Rank::Eight, Suit::Clubs),
                (Rank::Nine, Suit::Diamonds),
                (Rank::King, Suit::Spades),
            ],
            (Rank::Two, Suit::Clubs),
            1, // Bob deals -> Alice shows first
            CribbageRules {
                target_score: 121,
                scoring_mode: ScoringMode::CountAloud,
                enable_skunk_tracking: true,
            },
        );
        eng3.transition_to_show();

        // Alice under-claims 8 on her 12-point hand -> Bob calls Muggins -> Alice +8, Bob +4!
        eng3.apply_action("alice".into(), Some(eng3.version()), json!({ "action": "claim_count", "points": 8 })).unwrap();
        eng3.apply_action("bob".into(), Some(eng3.version()), json!({ "action": "muggins" })).unwrap();
        assert_eq!(eng3.tracks[0].front_peg, 8);
        assert_eq!(eng3.tracks[1].front_peg, 4);

        // Bob over-claims 12 on his 5-point hand -> Alice calls Muggins -> rejected, Bob gets exact 5!
        eng3.apply_action("bob".into(), Some(eng3.version()), json!({ "action": "claim_count", "points": 12 })).unwrap();
        eng3.apply_action("alice".into(), Some(eng3.version()), json!({ "action": "muggins" })).unwrap();
        assert_eq!(eng3.tracks[1].front_peg, 4 + 5);
        assert_eq!(eng3.tracks[0].front_peg, 8);
    }

    #[test]
    fn last_pegging_sequence_persists_through_31_reset_and_clears_on_next_lead() {
        let mut eng = setup_2p_pegging(
            vec![
                (Rank::Ten, Suit::Spades),
                (Rank::Ace, Suit::Hearts),
                (Rank::Two, Suit::Clubs),
                (Rank::Three, Suit::Diamonds),
            ],
            vec![
                (Rank::King, Suit::Clubs),
                (Rank::Queen, Suit::Diamonds),
                (Rank::Four, Suit::Spades),
                (Rank::Five, Suit::Hearts),
            ],
            (Rank::Nine, Suit::Spades),
            1, // Bob deals -> Alice leads
            CribbageRules::default(),
        );
        // Alice 10 (10), Bob K (20), Alice A (21), Bob Q (31 -> +2 and reset!)
        let a_ten = eng.hands[0].iter().find(|c| c.rank() == Some(Rank::Ten)).unwrap().id;
        let b_k = eng.hands[1].iter().find(|c| c.rank() == Some(Rank::King)).unwrap().id;
        let a_ace = eng.hands[0].iter().find(|c| c.rank() == Some(Rank::Ace)).unwrap().id;
        let b_q = eng.hands[1].iter().find(|c| c.rank() == Some(Rank::Queen)).unwrap().id;
        let a_two = eng.hands[0].iter().find(|c| c.rank() == Some(Rank::Two)).unwrap().id;

        eng.apply_action("alice".into(), Some(eng.version()), json!({ "action": "play_card", "card_id": a_ten })).unwrap();
        eng.apply_action("bob".into(), Some(eng.version()), json!({ "action": "play_card", "card_id": b_k })).unwrap();
        eng.apply_action("alice".into(), Some(eng.version()), json!({ "action": "play_card", "card_id": a_ace })).unwrap();
        eng.apply_action("bob".into(), Some(eng.version()), json!({ "action": "play_card", "card_id": b_q })).unwrap();

        let view = eng.view_for(Some("alice".into()));
        assert_eq!(view.state["running_count"], 0);
        assert_eq!(view.state["pegging_pile"].as_array().unwrap().len(), 0);
        let residue = &view.state["last_pegging_sequence"];
        assert_eq!(residue["count"], 31);
        assert_eq!(residue["winner_seat"], "bob");
        assert_eq!(residue["points"], 2);
        assert_eq!(residue["plays"].as_array().unwrap().len(), 4);

        // Next lead naturally clears the prior sequence's residue.
        eng.apply_action("alice".into(), Some(eng.version()), json!({ "action": "play_card", "card_id": a_two })).unwrap();
        let view2 = eng.view_for(Some("alice".into()));
        assert!(view2.state["last_pegging_sequence"].is_null());
    }
}
