//! Authoritative simultaneous real-time Nerts engine (2–8 players).
//!
//! Each seat receives its own shuffled 52-card deck with a distinct card-back
//! theme and a unique `CardId` range (`1..=52` for seat 0, `53..=104` for
//! seat 1, etc.) so every physical card is uniquely identifiable and knows its
//! owning seat. There is no turn lock during play: concurrent actions arbitrate
//! atomically against the authoritative state.

use std::collections::{BTreeMap, HashSet};

use fch_core::cards::CardFace;
use fch_core::{
    ActionError, ActionResult, Card, CardId, DeckSpec, GameEngine, GameKind, Rank, SeatId,
    SeatView, Suit,
};
use rand::rngs::StdRng;
use rand::{Rng, SeedableRng};
use serde::de::{self, Deserializer, MapAccess, Visitor};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

const CARDS_PER_DECK: usize = 52;
const WORK_PILE_COUNT: usize = 4;

const DECK_BACKS: [&str; 8] = [
    "crimson", "navy", "forest", "amber", "plum", "teal", "copper", "slate",
];

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct NertsRules {
    /// Cards dealt into each player's personal Nerts pile (classic: 13; short: 10).
    pub nerts_pile_size: usize,
    /// Cumulative score target to win the match.
    pub target_score: i32,
    /// Cards flipped per stock-to-waste action (classic: 3).
    pub flip_count: usize,
}

impl Default for NertsRules {
    fn default() -> Self {
        Self {
            nerts_pile_size: 13,
            target_score: 100,
            flip_count: 3,
        }
    }
}

impl NertsRules {
    fn validate(&self) -> Result<(), ActionError> {
        if self.nerts_pile_size == 0 || self.nerts_pile_size > CARDS_PER_DECK - WORK_PILE_COUNT - 1
        {
            return Err(ActionError::InvalidPayload(format!(
                "nerts_pile_size must be between 1 and {}",
                CARDS_PER_DECK - WORK_PILE_COUNT - 1
            )));
        }
        if self.flip_count == 0 || self.flip_count > 5 {
            return Err(ActionError::InvalidPayload(
                "flip_count must be between 1 and 5".into(),
            ));
        }
        if self.target_score <= 0 {
            return Err(ActionError::InvalidPayload(
                "target_score must be positive".into(),
            ));
        }
        Ok(())
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum NertsPhase {
    Playing,
    RoundSummary,
}

impl NertsPhase {
    fn as_str(self) -> &'static str {
        match self {
            Self::Playing => "playing",
            Self::RoundSummary => "round_summary",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct FoundationCard {
    pub card: Card,
    pub owner_seat: SeatId,
    pub deck_back: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct FoundationPile {
    pub suit: Suit,
    pub cards: Vec<FoundationCard>,
}

impl FoundationPile {
    fn top_rank(&self) -> Option<Rank> {
        self.cards.last().and_then(|fc| fc.card.rank())
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct PlayerBoard {
    pub seat_id: SeatId,
    pub deck_index: u8,
    pub deck_back: String,
    /// Bottom-to-top; only `last()` is face-up.
    pub nerts_pile: Vec<Card>,
    /// Four face-up tableau columns; bottom-to-top.
    pub work_piles: [Vec<Card>; WORK_PILE_COUNT],
    /// Top-to-bottom face-down draw stack (`stock[0]` is flipped first).
    pub stock: Vec<Card>,
    /// Bottom-to-top face-up discard stack (`waste.last()` is playable).
    pub waste: Vec<Card>,
    pub stuck_voted: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct SeatRoundScore {
    pub seat_id: SeatId,
    pub foundation_cards: i32,
    pub remaining_nerts: i32,
    pub round_delta: i32,
    pub cumulative_score: i32,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct LastFoundationPlay {
    pub foundation_index: usize,
    pub seat_id: SeatId,
    pub card_id: CardId,
    pub seq: u64,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct NertsRoundSummary {
    pub round: u32,
    pub caller_seat: SeatId,
    pub seat_scores: Vec<SeatRoundScore>,
    pub winners: Vec<SeatId>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum FoundationSource {
    Nerts,
    Waste,
    Work(usize),
}

impl<'de> Deserialize<'de> for FoundationSource {
    fn deserialize<D>(deserializer: D) -> Result<Self, D::Error>
    where
        D: Deserializer<'de>,
    {
        struct SourceVisitor;

        impl<'de> Visitor<'de> for SourceVisitor {
            type Value = FoundationSource;

            fn expecting(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
                write!(f, r#""nerts", "waste", or {{"work": col}}"#)
            }

            fn visit_str<E>(self, value: &str) -> Result<Self::Value, E>
            where
                E: de::Error,
            {
                match value {
                    "nerts" => Ok(FoundationSource::Nerts),
                    "waste" => Ok(FoundationSource::Waste),
                    other => Err(E::custom(format!("unknown foundation source: {other}"))),
                }
            }

            fn visit_map<A>(self, mut map: A) -> Result<Self::Value, A::Error>
            where
                A: MapAccess<'de>,
            {
                let mut col: Option<usize> = None;
                while let Some(key) = map.next_key::<String>()? {
                    match key.as_str() {
                        "work" => {
                            if col.is_some() {
                                return Err(de::Error::duplicate_field("work"));
                            }
                            col = Some(map.next_value()?);
                        }
                        other => {
                            return Err(de::Error::unknown_field(other, &["work"]));
                        }
                    }
                }
                let col = col.ok_or_else(|| de::Error::missing_field("work"))?;
                Ok(FoundationSource::Work(col))
            }
        }

        deserializer.deserialize_any(SourceVisitor)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum WorkSource {
    Nerts,
    Waste,
    Work { col: usize, count: usize },
}

impl<'de> Deserialize<'de> for WorkSource {
    fn deserialize<D>(deserializer: D) -> Result<Self, D::Error>
    where
        D: Deserializer<'de>,
    {
        struct SourceVisitor;

        impl<'de> Visitor<'de> for SourceVisitor {
            type Value = WorkSource;

            fn expecting(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
                write!(f, r#""nerts", "waste", or {{"work": col, "count": n}}"#)
            }

            fn visit_str<E>(self, value: &str) -> Result<Self::Value, E>
            where
                E: de::Error,
            {
                match value {
                    "nerts" => Ok(WorkSource::Nerts),
                    "waste" => Ok(WorkSource::Waste),
                    other => Err(E::custom(format!("unknown work source: {other}"))),
                }
            }

            fn visit_map<A>(self, mut map: A) -> Result<Self::Value, A::Error>
            where
                A: MapAccess<'de>,
            {
                let mut col: Option<usize> = None;
                let mut count: Option<usize> = None;
                while let Some(key) = map.next_key::<String>()? {
                    match key.as_str() {
                        "work" => {
                            if col.is_some() {
                                return Err(de::Error::duplicate_field("work"));
                            }
                            col = Some(map.next_value()?);
                        }
                        "count" => {
                            if count.is_some() {
                                return Err(de::Error::duplicate_field("count"));
                            }
                            count = Some(map.next_value()?);
                        }
                        other => {
                            return Err(de::Error::unknown_field(other, &["work", "count"]));
                        }
                    }
                }
                let col = col.ok_or_else(|| de::Error::missing_field("work"))?;
                Ok(WorkSource::Work {
                    col,
                    count: count.unwrap_or(1),
                })
            }
        }

        deserializer.deserialize_any(SourceVisitor)
    }
}

#[derive(Debug, Deserialize)]
#[serde(tag = "action", rename_all = "snake_case")]
enum NertsAction {
    PlayToFoundation {
        source: FoundationSource,
        #[serde(default)]
        foundation_index: Option<usize>,
    },
    MoveWork {
        source: WorkSource,
        dest_col: usize,
    },
    FlipStock,
    VoteStuck,
    CallNerts,
    NextRound,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct NertsEngine {
    rules: NertsRules,
    seats: Vec<SeatId>,
    version: u64,
    round: u32,
    phase: NertsPhase,
    match_finished: bool,
    rng_seed: u64,
    rng_step: u64,
    scores: BTreeMap<SeatId, i32>,
    players: Vec<PlayerBoard>,
    foundations: Vec<FoundationPile>,
    #[serde(default)]
    last_foundation_play: Option<LastFoundationPlay>,
    last_round_summary: Option<NertsRoundSummary>,
    #[serde(default)]
    round_history: Vec<NertsRoundSummary>,
    winners: Vec<SeatId>,
    last_event: String,
}

impl NertsEngine {
    pub fn new(seats: Vec<SeatId>, rules: NertsRules) -> Result<Self, ActionError> {
        let seed = rand::rng().random();
        Self::new_with_seed(seats, rules, seed)
    }

    pub fn new_with_seed(
        seats: Vec<SeatId>,
        rules: NertsRules,
        seed: u64,
    ) -> Result<Self, ActionError> {
        rules.validate()?;
        validate_seats(&seats)?;

        let scores: BTreeMap<SeatId, i32> = seats.iter().map(|s| (s.clone(), 0)).collect();
        let mut engine = Self {
            rules,
            seats,
            version: 0,
            round: 1,
            phase: NertsPhase::Playing,
            match_finished: false,
            rng_seed: seed,
            rng_step: 0,
            scores,
            players: Vec::new(),
            foundations: Vec::new(),
            last_foundation_play: None,
            last_round_summary: None,
            round_history: Vec::new(),
            winners: Vec::new(),
            last_event: "Round 1 dealt — play simultaneously!".to_string(),
        };
        engine.deal_round();
        Ok(engine)
    }

    fn next_rng(&mut self) -> StdRng {
        self.rng_step = self.rng_step.wrapping_add(1);
        let mixed = splitmix64(self.rng_seed ^ self.rng_step.wrapping_mul(0x9E37_79B9_7F4A_7C15));
        StdRng::seed_from_u64(mixed)
    }

    fn deal_round(&mut self) {
        let mut rng = self.next_rng();
        let mut players = Vec::with_capacity(self.seats.len());

        for (idx, seat_id) in self.seats.iter().enumerate() {
            let deck_index = idx as u8;
            let deck_back = DECK_BACKS[idx % DECK_BACKS.len()].to_string();
            let id_offset = (idx as CardId) * (CARDS_PER_DECK as CardId);

            let mut deck: Vec<Card> = DeckSpec::STANDARD_52
                .build_shuffled(&mut rng)
                .into_iter()
                .map(|mut card| {
                    card.id += id_offset;
                    card.deck_index = deck_index;
                    card
                })
                .collect();

            let nerts_pile: Vec<Card> = deck.drain(0..self.rules.nerts_pile_size).collect();
            let mut work_piles: [Vec<Card>; WORK_PILE_COUNT] = Default::default();
            for pile in &mut work_piles {
                if let Some(card) = deck.pop() {
                    pile.push(card);
                }
            }
            let stock = deck;

            players.push(PlayerBoard {
                seat_id: seat_id.clone(),
                deck_index,
                deck_back,
                nerts_pile,
                work_piles,
                stock,
                waste: Vec::new(),
                stuck_voted: false,
            });
        }

        self.players = players;
        self.foundations.clear();
        self.last_foundation_play = None;
        self.phase = NertsPhase::Playing;
    }

    fn seat_index(&self, seat: &str) -> Result<usize, ActionError> {
        self.seats
            .iter()
            .position(|s| s == seat)
            .ok_or_else(|| ActionError::Unauthorized(format!("seat {seat} is not in this game")))
    }

    fn handle_play_to_foundation(
        &mut self,
        seat_idx: usize,
        source: FoundationSource,
        foundation_index: Option<usize>,
    ) -> Result<String, ActionError> {
        if self.phase != NertsPhase::Playing {
            return Err(ActionError::IllegalMove(
                "cannot play to a foundation outside the playing phase".into(),
            ));
        }

        // Validate source and peek card atomically without mutating state.
        let card = {
            let player = &self.players[seat_idx];
            match source {
                FoundationSource::Nerts => player
                    .nerts_pile
                    .last()
                    .copied()
                    .ok_or_else(|| ActionError::IllegalMove("Nerts pile is empty".into()))?,
                FoundationSource::Waste => player
                    .waste
                    .last()
                    .copied()
                    .ok_or_else(|| ActionError::IllegalMove("waste pile is empty".into()))?,
                FoundationSource::Work(col) => {
                    if col >= WORK_PILE_COUNT {
                        return Err(ActionError::InvalidPayload(format!(
                            "work column {col} out of range (0..{WORK_PILE_COUNT})"
                        )));
                    }
                    player.work_piles[col].last().copied().ok_or_else(|| {
                        ActionError::IllegalMove(format!("work pile {col} is empty"))
                    })?
                }
            }
        };

        let (suit, rank) = match card.face {
            CardFace::Standard { suit, rank } => (suit, rank),
            CardFace::Joker { .. } => {
                return Err(ActionError::IllegalMove(
                    "jokers cannot be played to Nerts foundations".into(),
                ));
            }
        };

        // Validate foundation target atomically before removing card from source.
        if rank == Rank::Ace {
            if foundation_index.is_some() {
                return Err(ActionError::IllegalMove(
                    "Aces start a new foundation pile (foundation_index must be null)".into(),
                ));
            }
        } else {
            let idx = foundation_index.ok_or_else(|| {
                ActionError::IllegalMove(
                    "non-Ace cards must specify an existing foundation_index".into(),
                )
            })?;
            let pile = self.foundations.get(idx).ok_or_else(|| {
                ActionError::IllegalMove(format!("foundation {idx} does not exist"))
            })?;
            if pile.suit != suit {
                return Err(ActionError::IllegalMove(format!(
                    "foundation {idx} is {} and cannot accept {}",
                    pile.suit.symbol(),
                    card.short_label()
                )));
            }
            let top_order = pile
                .top_rank()
                .ok_or_else(|| ActionError::IllegalMove("foundation pile is empty".into()))?
                .order_ace_low();
            if rank.order_ace_low() != top_order + 1 {
                return Err(ActionError::IllegalMove(format!(
                    "foundation {idx} needs rank {} of {}, not {}",
                    top_order + 1,
                    pile.suit.symbol(),
                    card.short_label()
                )));
            }
        }

        // All validations passed — commit atomically.
        let (owner_seat, deck_back) = {
            let player = &mut self.players[seat_idx];
            match source {
                FoundationSource::Nerts => {
                    player.nerts_pile.pop();
                }
                FoundationSource::Waste => {
                    player.waste.pop();
                }
                FoundationSource::Work(col) => {
                    player.work_piles[col].pop();
                }
            }
            (player.seat_id.clone(), player.deck_back.clone())
        };

        let entry = FoundationCard {
            card,
            owner_seat: owner_seat.clone(),
            deck_back,
        };

        let placed_idx = if rank == Rank::Ace {
            self.foundations.push(FoundationPile {
                suit,
                cards: vec![entry],
            });
            self.foundations.len() - 1
        } else {
            let idx = foundation_index.expect("validated Some");
            self.foundations[idx].cards.push(entry);
            idx
        };

        // Shared center changed: clear all stuck votes & record transient arrival cue.
        self.last_foundation_play = Some(LastFoundationPlay {
            foundation_index: placed_idx,
            seat_id: owner_seat.clone(),
            card_id: card.id,
            seq: self.version + 1,
        });
        for p in &mut self.players {
            p.stuck_voted = false;
        }

        Ok(format!(
            "{owner_seat} played {} onto foundation #{placed_idx}",
            card.short_label()
        ))
    }

    fn handle_move_work(
        &mut self,
        seat_idx: usize,
        source: WorkSource,
        dest_col: usize,
    ) -> Result<String, ActionError> {
        if self.phase != NertsPhase::Playing {
            return Err(ActionError::IllegalMove(
                "cannot move work cards outside the playing phase".into(),
            ));
        }
        if dest_col >= WORK_PILE_COUNT {
            return Err(ActionError::InvalidPayload(format!(
                "dest_col {dest_col} out of range (0..{WORK_PILE_COUNT})"
            )));
        }

        let player = &mut self.players[seat_idx];

        // Validate source and destination before mutating anything.
        match source {
            WorkSource::Nerts => {
                let card = player
                    .nerts_pile
                    .last()
                    .copied()
                    .ok_or_else(|| ActionError::IllegalMove("Nerts pile is empty".into()))?;
                validate_work_placement(player.work_piles[dest_col].last().copied(), card)?;
                let popped = player.nerts_pile.pop().expect("checked non-empty");
                player.work_piles[dest_col].push(popped);
                player.stuck_voted = false;
                Ok(format!(
                    "{} moved {} from Nerts to work pile {dest_col}",
                    player.seat_id,
                    popped.short_label()
                ))
            }
            WorkSource::Waste => {
                let card = player
                    .waste
                    .last()
                    .copied()
                    .ok_or_else(|| ActionError::IllegalMove("waste pile is empty".into()))?;
                validate_work_placement(player.work_piles[dest_col].last().copied(), card)?;
                let popped = player.waste.pop().expect("checked non-empty");
                player.work_piles[dest_col].push(popped);
                player.stuck_voted = false;
                Ok(format!(
                    "{} moved {} from waste to work pile {dest_col}",
                    player.seat_id,
                    popped.short_label()
                ))
            }
            WorkSource::Work { col, count } => {
                if col >= WORK_PILE_COUNT {
                    return Err(ActionError::InvalidPayload(format!(
                        "source work column {col} out of range (0..{WORK_PILE_COUNT})"
                    )));
                }
                if col == dest_col {
                    return Err(ActionError::IllegalMove(
                        "source and destination work columns must differ".into(),
                    ));
                }
                if count == 0 || count > player.work_piles[col].len() {
                    return Err(ActionError::IllegalMove(format!(
                        "cannot move {count} card(s) from work pile {col} (len {})",
                        player.work_piles[col].len()
                    )));
                }
                let start = player.work_piles[col].len() - count;
                let moving = &player.work_piles[col][start..];
                validate_work_sequence(moving)?;
                validate_work_placement(player.work_piles[dest_col].last().copied(), moving[0])?;

                let moved: Vec<Card> = player.work_piles[col].drain(start..).collect();
                let lead_label = moved[0].short_label();
                player.work_piles[dest_col].extend(moved);
                player.stuck_voted = false;
                Ok(format!(
                    "{} moved {count} card(s) starting at {lead_label} from work {col} to work {dest_col}",
                    player.seat_id
                ))
            }
        }
    }

    fn handle_flip_stock(&mut self, seat_idx: usize) -> Result<String, ActionError> {
        if self.phase != NertsPhase::Playing {
            return Err(ActionError::IllegalMove(
                "cannot flip stock outside the playing phase".into(),
            ));
        }

        let flip_count = self.rules.flip_count;
        let player = &mut self.players[seat_idx];
        player.stuck_voted = false;

        if !player.stock.is_empty() {
            let take = flip_count.min(player.stock.len());
            for card in player.stock.drain(0..take) {
                player.waste.push(card);
            }
            let top = player
                .waste
                .last()
                .map(|c| c.short_label())
                .unwrap_or_default();
            Ok(format!(
                "{} flipped {take} card(s) from stock (top: {top})",
                player.seat_id
            ))
        } else if !player.waste.is_empty() {
            let count = player.waste.len();
            player.stock = std::mem::take(&mut player.waste);
            Ok(format!(
                "{} recycled {count} waste card(s) back into stock",
                player.seat_id
            ))
        } else {
            Err(ActionError::IllegalMove(
                "both stock and waste are empty".into(),
            ))
        }
    }

    fn handle_vote_stuck(&mut self, seat_idx: usize) -> Result<String, ActionError> {
        if self.phase != NertsPhase::Playing {
            return Err(ActionError::IllegalMove(
                "cannot vote stuck outside the playing phase".into(),
            ));
        }
        if self.players[seat_idx].stuck_voted {
            return Err(ActionError::IllegalMove(
                "you have already marked yourself stuck".into(),
            ));
        }

        let voter = self.players[seat_idx].seat_id.clone();
        self.players[seat_idx].stuck_voted = true;

        if self.players.iter().all(|p| p.stuck_voted) {
            for p in &mut self.players {
                if p.stock.len() <= 1 && !p.waste.is_empty() {
                    p.stock.append(&mut p.waste);
                }
                if p.stock.len() > 1 {
                    let top = p.stock.remove(0);
                    p.stock.push(top);
                }
                p.stuck_voted = false;
            }
            Ok(
                "All players voted stuck — everyone cycled 1 card from top to bottom of stock"
                    .to_string(),
            )
        } else {
            let voted = self.players.iter().filter(|p| p.stuck_voted).count();
            Ok(format!(
                "{voter} voted stuck ({voted}/{} players)",
                self.players.len()
            ))
        }
    }

    fn handle_call_nerts(&mut self, seat_idx: usize) -> Result<String, ActionError> {
        if self.phase != NertsPhase::Playing {
            return Err(ActionError::IllegalMove(
                "cannot call Nerts outside the playing phase".into(),
            ));
        }
        if !self.players[seat_idx].nerts_pile.is_empty() {
            return Err(ActionError::IllegalMove(format!(
                "cannot call Nerts with {} card(s) left in your Nerts pile",
                self.players[seat_idx].nerts_pile.len()
            )));
        }

        let caller_seat = self.players[seat_idx].seat_id.clone();

        let mut foundation_counts: BTreeMap<SeatId, i32> =
            self.seats.iter().map(|s| (s.clone(), 0)).collect();
        for pile in &self.foundations {
            for fc in &pile.cards {
                *foundation_counts.entry(fc.owner_seat.clone()).or_insert(0) += 1;
            }
        }

        let mut seat_scores = Vec::with_capacity(self.players.len());
        for player in &self.players {
            let found = *foundation_counts.get(&player.seat_id).unwrap_or(&0);
            let rem = player.nerts_pile.len() as i32;
            let delta = found - 2 * rem;
            let total = self.scores.entry(player.seat_id.clone()).or_insert(0);
            *total += delta;
            seat_scores.push(SeatRoundScore {
                seat_id: player.seat_id.clone(),
                foundation_cards: found,
                remaining_nerts: rem,
                round_delta: delta,
                cumulative_score: *total,
            });
        }

        let max_score = self.scores.values().copied().max().unwrap_or(i32::MIN);
        let winners: Vec<SeatId> = if max_score >= self.rules.target_score {
            self.match_finished = true;
            self.seats
                .iter()
                .filter(|s| self.scores.get(*s).copied() == Some(max_score))
                .cloned()
                .collect()
        } else {
            Vec::new()
        };

        self.winners = winners.clone();
        let summary = NertsRoundSummary {
            round: self.round,
            caller_seat: caller_seat.clone(),
            seat_scores,
            winners: winners.clone(),
        };
        self.round_history.push(summary.clone());
        self.last_round_summary = Some(summary);
        self.phase = NertsPhase::RoundSummary;

        if self.match_finished {
            Ok(format!(
                "{caller_seat} called NERTS! Match won by {} ({max_score} pts)",
                winners.join(", ")
            ))
        } else {
            Ok(format!(
                "{caller_seat} called NERTS! Round {} scored.",
                self.round
            ))
        }
    }

    fn handle_next_round(&mut self) -> Result<String, ActionError> {
        if self.match_finished {
            return Err(ActionError::GameOver(
                "match already reached target score".into(),
            ));
        }
        if self.phase != NertsPhase::RoundSummary {
            return Err(ActionError::IllegalMove(
                "cannot deal next round while current round is still in play".into(),
            ));
        }

        self.round += 1;
        self.deal_round();
        Ok(format!(
            "Round {} dealt — play simultaneously!",
            self.round
        ))
    }

    fn legal_actions_for_seat(&self, seat_idx: usize) -> Value {
        if self.match_finished {
            return json!({});
        }
        match self.phase {
            NertsPhase::RoundSummary => json!({ "next_round": true }),
            NertsPhase::Playing => {
                let player = &self.players[seat_idx];
                let mut foundation_plays = Vec::new();

                let candidates: Vec<(Value, Option<Card>)> = {
                    let mut list = vec![
                        (json!("nerts"), player.nerts_pile.last().copied()),
                        (json!("waste"), player.waste.last().copied()),
                    ];
                    for col in 0..WORK_PILE_COUNT {
                        list.push((json!({ "work": col }), player.work_piles[col].last().copied()));
                    }
                    list
                };

                for (src_val, maybe_card) in candidates {
                    let Some(card) = maybe_card else { continue };
                    let CardFace::Standard { suit, rank } = card.face else {
                        continue;
                    };
                    if rank == Rank::Ace {
                        foundation_plays.push(json!({
                            "source": src_val,
                            "foundation_index": Value::Null,
                        }));
                    } else {
                        for (idx, pile) in self.foundations.iter().enumerate() {
                            if pile.suit == suit
                                && pile.top_rank().is_some_and(|top| {
                                    rank.order_ace_low() == top.order_ace_low() + 1
                                })
                            {
                                foundation_plays.push(json!({
                                    "source": src_val,
                                    "foundation_index": idx,
                                }));
                            }
                        }
                    }
                }

                let mut work_moves = Vec::new();
                for dest_col in 0..WORK_PILE_COUNT {
                    let dest_top = player.work_piles[dest_col].last().copied();
                    if let Some(card) = player.nerts_pile.last().copied() {
                        if validate_work_placement(dest_top, card).is_ok() {
                            work_moves.push(json!({ "source": "nerts", "dest_col": dest_col }));
                        }
                    }
                    if let Some(card) = player.waste.last().copied() {
                        if validate_work_placement(dest_top, card).is_ok() {
                            work_moves.push(json!({ "source": "waste", "dest_col": dest_col }));
                        }
                    }
                    for src_col in 0..WORK_PILE_COUNT {
                        if src_col == dest_col {
                            continue;
                        }
                        let len = player.work_piles[src_col].len();
                        for count in 1..=len {
                            let slice = &player.work_piles[src_col][len - count..];
                            if validate_work_sequence(slice).is_ok()
                                && validate_work_placement(dest_top, slice[0]).is_ok()
                            {
                                work_moves.push(json!({
                                    "source": { "work": src_col, "count": count },
                                    "dest_col": dest_col
                                }));
                            }
                        }
                    }
                }

                json!({
                    "can_call_nerts": player.nerts_pile.is_empty(),
                    "can_flip_stock": !player.stock.is_empty() || !player.waste.is_empty(),
                    "can_vote_stuck": !player.stuck_voted,
                    "foundation_plays": foundation_plays,
                    "work_moves": work_moves,
                })
            }
        }
    }

    pub fn verify_invariants(&self) -> Result<(), String> {
        let expected_total = self.seats.len() * CARDS_PER_DECK;
        let mut seen_ids = HashSet::with_capacity(expected_total);
        let mut per_deck_counts = vec![0usize; self.seats.len()];

        if self.players.len() != self.seats.len() {
            return Err("players length does not match seats length".into());
        }

        for (idx, player) in self.players.iter().enumerate() {
            if player.seat_id != self.seats[idx] {
                return Err(format!("player seat mismatch at index {idx}"));
            }
            if player.deck_index as usize != idx {
                return Err(format!("deck_index mismatch for seat {}", player.seat_id));
            }
            let iter = player
                .nerts_pile
                .iter()
                .chain(player.work_piles.iter().flat_map(|p| p.iter()))
                .chain(player.stock.iter())
                .chain(player.waste.iter());

            for card in iter {
                if card.deck_index as usize != idx {
                    return Err(format!(
                        "card {} with deck_index {} found in player {}'s piles",
                        card.id, card.deck_index, player.seat_id
                    ));
                }
                if !seen_ids.insert(card.id) {
                    return Err(format!("duplicate CardId {}", card.id));
                }
                per_deck_counts[idx] += 1;
            }
        }

        for (f_idx, pile) in self.foundations.iter().enumerate() {
            if pile.cards.is_empty() {
                return Err(format!("foundation {f_idx} is empty"));
            }
            for (pos, fc) in pile.cards.iter().enumerate() {
                let CardFace::Standard { suit, rank } = fc.card.face else {
                    return Err(format!("non-standard card in foundation {f_idx}"));
                };
                if suit != pile.suit {
                    return Err(format!("wrong suit in foundation {f_idx}"));
                }
                if rank.order_ace_low() != (pos as u8) + 1 {
                    return Err(format!(
                        "out-of-order rank {} at position {pos} in foundation {f_idx}",
                        rank.label()
                    ));
                }
                let owner_idx = fc.card.deck_index as usize;
                if owner_idx >= self.seats.len() || self.seats[owner_idx] != fc.owner_seat {
                    return Err(format!("foundation card {} owner mismatch", fc.card.id));
                }
                if !seen_ids.insert(fc.card.id) {
                    return Err(format!("duplicate CardId {} in foundation", fc.card.id));
                }
                per_deck_counts[owner_idx] += 1;
            }
        }

        if seen_ids.len() != expected_total {
            return Err(format!(
                "expected {expected_total} unique cards, found {}",
                seen_ids.len()
            ));
        }
        for id in 1..=(expected_total as CardId) {
            if !seen_ids.contains(&id) {
                return Err(format!("missing CardId {id}"));
            }
        }
        for (idx, count) in per_deck_counts.iter().enumerate() {
            if *count != CARDS_PER_DECK {
                return Err(format!(
                    "seat {} deck has {count} cards instead of {CARDS_PER_DECK}",
                    self.seats[idx]
                ));
            }
        }
        Ok(())
    }
}

impl GameEngine for NertsEngine {
    fn kind(&self) -> GameKind {
        GameKind::Nerts
    }

    fn version(&self) -> u64 {
        self.version
    }

    fn seats(&self) -> &[SeatId] {
        &self.seats
    }

    fn is_finished(&self) -> bool {
        self.match_finished
    }

    fn standings(&self) -> Vec<fch_core::engine::ScoringSide<'_>> {
        self.seats
            .iter()
            .map(|seat| fch_core::engine::ScoringSide {
                seats: vec![seat],
                score: self.scores[seat],
                won: Some(self.winners.contains(seat)),
            })
            .collect()
    }

    fn apply_action(
        &mut self,
        seat: SeatId,
        _expected_version: Option<u64>,
        action: Value,
    ) -> Result<ActionResult, ActionError> {
        if self.match_finished {
            return Err(ActionError::GameOver("this Nerts match is finished".into()));
        }

        let seat_idx = self.seat_index(&seat)?;
        let parsed: NertsAction = serde_json::from_value(action)
            .map_err(|e| ActionError::InvalidPayload(format!("invalid Nerts action: {e}")))?;

        let event = match parsed {
            NertsAction::PlayToFoundation {
                source,
                foundation_index,
            } => self.handle_play_to_foundation(seat_idx, source, foundation_index)?,
            NertsAction::MoveWork { source, dest_col } => {
                self.handle_move_work(seat_idx, source, dest_col)?
            }
            NertsAction::FlipStock => self.handle_flip_stock(seat_idx)?,
            NertsAction::VoteStuck => self.handle_vote_stuck(seat_idx)?,
            NertsAction::CallNerts => self.handle_call_nerts(seat_idx)?,
            NertsAction::NextRound => self.handle_next_round()?,
        };

        self.version += 1;
        self.last_event = event.clone();

        Ok(ActionResult {
            version: self.version,
            event,
            finished: self.match_finished,
            final_scores: if self.match_finished {
                Some(self.scores.clone())
            } else {
                None
            },
        })
    }

    fn view_for(&self, seat: Option<SeatId>) -> SeatView {
        let viewer_idx = seat
            .as_deref()
            .and_then(|s| self.seats.iter().position(|id| id == s));

        let active_seats = if self.match_finished {
            Vec::new()
        } else {
            self.seats.clone()
        };

        let foundations_view: Vec<Value> = self
            .foundations
            .iter()
            .enumerate()
            .map(|(index, pile)| {
                json!({
                    "index": index,
                    "suit": pile.suit,
                    "top_rank": pile.top_rank(),
                    "count": pile.cards.len(),
                    "cards": pile.cards,
                })
            })
            .collect();

        // Face-down `stock` and lower `nerts_pile` cards are NEVER included in any view.
        let players_view: Vec<Value> = self
            .players
            .iter()
            .map(|p| {
                let waste_fan_start = p.waste.len().saturating_sub(self.rules.flip_count);
                let waste_fan = &p.waste[waste_fan_start..];
                json!({
                    "seat_id": p.seat_id,
                    "deck_index": p.deck_index,
                    "deck_back": p.deck_back,
                    "nerts_count": p.nerts_pile.len(),
                    "nerts_top": p.nerts_pile.last().copied(),
                    "work_piles": p.work_piles,
                    "stock_count": p.stock.len(),
                    "waste_count": p.waste.len(),
                    "waste_top": p.waste.last().copied(),
                    "waste_fan": waste_fan,
                    "stuck_voted": p.stuck_voted,
                    "can_call_nerts": p.nerts_pile.is_empty(),
                    "score": self.scores.get(&p.seat_id).copied().unwrap_or(0),
                })
            })
            .collect();

        let legal_actions = match viewer_idx {
            Some(idx) => self.legal_actions_for_seat(idx),
            None => json!({}),
        };

        SeatView {
            kind: GameKind::Nerts,
            version: self.version,
            seat,
            phase: self.phase.as_str().to_string(),
            active_seats,
            finished: self.match_finished,
            scores: self.scores.clone(),
            state: json!({
                "round": self.round,
                "rules": self.rules,
                "foundations": foundations_view,
                "last_foundation_play": self.last_foundation_play,
                "players": players_view,
                "last_round_summary": self.last_round_summary,
                "round_history": self.round_history,
                "winners": self.winners,
                "last_event": self.last_event,
            }),
            legal_actions,
            summary: self.last_event.clone(),
        }
    }

    fn snapshot(&self) -> Value {
        serde_json::to_value(self).expect("NertsEngine serialization cannot fail")
    }
}

pub fn default_rules() -> Value {
    serde_json::to_value(NertsRules::default()).expect("default NertsRules serialization")
}

pub fn create(seats: Vec<SeatId>, rules: Value) -> Result<Box<dyn GameEngine>, ActionError> {
    let parsed: NertsRules = if rules.is_null() {
        NertsRules::default()
    } else {
        serde_json::from_value(rules)
            .map_err(|e| ActionError::InvalidPayload(format!("invalid Nerts rules: {e}")))?
    };
    Ok(Box::new(NertsEngine::new(seats, parsed)?))
}

pub fn restore(snapshot: Value) -> Result<Box<dyn GameEngine>, ActionError> {
    let engine: NertsEngine = serde_json::from_value(snapshot)
        .map_err(|e| ActionError::InvalidPayload(format!("invalid Nerts snapshot: {e}")))?;
    engine.rules.validate()?;
    validate_seats(&engine.seats)?;
    engine
        .verify_invariants()
        .map_err(|e| ActionError::InvalidPayload(format!("corrupted Nerts snapshot: {e}")))?;
    Ok(Box::new(engine))
}

fn validate_seats(seats: &[SeatId]) -> Result<(), ActionError> {
    let min = GameKind::Nerts.min_players();
    let max = GameKind::Nerts.max_players();
    if seats.len() < min || seats.len() > max {
        return Err(ActionError::InvalidPayload(format!(
            "Nerts requires {min}..={max} players, got {}",
            seats.len()
        )));
    }
    let mut unique = HashSet::with_capacity(seats.len());
    for seat in seats {
        if seat.trim().is_empty() || !unique.insert(seat.as_str()) {
            return Err(ActionError::InvalidPayload(format!(
                "invalid or duplicate seat id: {seat}"
            )));
        }
    }
    Ok(())
}

fn validate_work_placement(dest_top: Option<Card>, moving_bottom: Card) -> Result<(), ActionError> {
    let Some(target) = dest_top else {
        return Ok(());
    };
    let (target_suit, target_rank) = match target.face {
        CardFace::Standard { suit, rank } => (suit, rank),
        CardFace::Joker { .. } => {
            return Err(ActionError::IllegalMove("invalid card on work pile".into()));
        }
    };
    let (moving_suit, moving_rank) = match moving_bottom.face {
        CardFace::Standard { suit, rank } => (suit, rank),
        CardFace::Joker { .. } => {
            return Err(ActionError::IllegalMove("invalid moving card".into()));
        }
    };

    if moving_rank == Rank::Ace {
        return Err(ActionError::IllegalMove(
            "Aces go to center foundations or an empty work pile, not onto another work card"
                .into(),
        ));
    }
    if target_suit.is_red() == moving_suit.is_red() {
        return Err(ActionError::IllegalMove(format!(
            "{} must be placed on an alternating color, not {}",
            moving_bottom.short_label(),
            target.short_label()
        )));
    }
    if target_rank.order_ace_low() != moving_rank.order_ace_low() + 1 {
        return Err(ActionError::IllegalMove(format!(
            "{} must descend by 1 rank below {}",
            moving_bottom.short_label(),
            target.short_label()
        )));
    }
    Ok(())
}

fn validate_work_sequence(cards: &[Card]) -> Result<(), ActionError> {
    if cards.is_empty() {
        return Err(ActionError::IllegalMove("empty work sequence".into()));
    }
    for pair in cards.windows(2) {
        validate_work_placement(Some(pair[0]), pair[1])?;
    }
    Ok(())
}

fn splitmix64(mut x: u64) -> u64 {
    x = x.wrapping_add(0x9E37_79B9_7F4A_7C15);
    let mut z = x;
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^ (z >> 31)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn seats(n: usize) -> Vec<SeatId> {
        (1..=n).map(|i| format!("p{i}")).collect()
    }

    /// Move a card with the requested face inside a single player's own piles
    /// so deterministic unit tests can stage exact race/scoring scenarios while
    /// keeping 100% card conservation intact.
    fn place_card_on_nerts_top(engine: &mut NertsEngine, seat_idx: usize, suit: Suit, rank: Rank) {
        let player = &mut engine.players[seat_idx];
        let target = CardFace::Standard { suit, rank };

        if player.nerts_pile.last().is_some_and(|c| c.face == target) {
            return;
        }
        if let Some(pos) = player.nerts_pile.iter().position(|c| c.face == target) {
            let card = player.nerts_pile.remove(pos);
            player.nerts_pile.push(card);
            return;
        }
        if let Some(pos) = player.stock.iter().position(|c| c.face == target) {
            let card = player.stock.remove(pos);
            let displaced = player.nerts_pile.pop().expect("non-empty nerts");
            player.stock.push(displaced);
            player.nerts_pile.push(card);
            return;
        }
        if let Some(pos) = player.waste.iter().position(|c| c.face == target) {
            let card = player.waste.remove(pos);
            let displaced = player.nerts_pile.pop().expect("non-empty nerts");
            player.waste.push(displaced);
            player.nerts_pile.push(card);
            return;
        }
        for col in 0..WORK_PILE_COUNT {
            if let Some(pos) = player.work_piles[col].iter().position(|c| c.face == target) {
                let card = player.work_piles[col].remove(pos);
                let displaced = player.nerts_pile.pop().expect("non-empty nerts");
                player.work_piles[col].push(displaced);
                player.nerts_pile.push(card);
                return;
            }
        }
        panic!("card {rank:?} of {suit:?} not found in seat {seat_idx}'s deck");
    }

    fn place_card_on_work_top(
        engine: &mut NertsEngine,
        seat_idx: usize,
        col: usize,
        suit: Suit,
        rank: Rank,
    ) {
        let player = &mut engine.players[seat_idx];
        let target = CardFace::Standard { suit, rank };

        if player.work_piles[col]
            .last()
            .is_some_and(|c| c.face == target)
        {
            return;
        }
        if let Some(pos) = player.work_piles[col]
            .iter()
            .position(|c| c.face == target)
        {
            let card = player.work_piles[col].remove(pos);
            player.work_piles[col].push(card);
            return;
        }
        for other in 0..WORK_PILE_COUNT {
            if other == col {
                continue;
            }
            if let Some(pos) = player.work_piles[other]
                .iter()
                .position(|c| c.face == target)
            {
                let card = player.work_piles[other].remove(pos);
                if let Some(displaced) = player.work_piles[col].pop() {
                    player.work_piles[other].push(displaced);
                }
                player.work_piles[col].push(card);
                return;
            }
        }
        if let Some(pos) = player.stock.iter().position(|c| c.face == target) {
            let card = player.stock.remove(pos);
            if let Some(displaced) = player.work_piles[col].pop() {
                player.stock.push(displaced);
            }
            player.work_piles[col].push(card);
            return;
        }
        if let Some(pos) = player.nerts_pile.iter().position(|c| c.face == target) {
            let card = player.nerts_pile.remove(pos);
            if let Some(displaced) = player.work_piles[col].pop() {
                player.nerts_pile.push(displaced);
            }
            player.work_piles[col].push(card);
            return;
        }
        if let Some(pos) = player.waste.iter().position(|c| c.face == target) {
            let card = player.waste.remove(pos);
            if let Some(displaced) = player.work_piles[col].pop() {
                player.waste.push(displaced);
            }
            player.work_piles[col].push(card);
            return;
        }
        panic!("card {rank:?} of {suit:?} not found in seat {seat_idx}'s deck");
    }

    #[test]
    fn initial_deal_conservation_and_distinct_decks_across_player_counts() {
        for player_count in 2..=8 {
            let engine =
                NertsEngine::new_with_seed(seats(player_count), NertsRules::default(), 42).unwrap();
            engine.verify_invariants().unwrap();

            let mut backs = HashSet::new();
            for (idx, p) in engine.players.iter().enumerate() {
                assert_eq!(p.nerts_pile.len(), 13);
                assert!(p.work_piles.iter().all(|w| w.len() == 1));
                assert_eq!(p.stock.len(), 52 - 13 - 4);
                assert!(p.waste.is_empty());
                assert_eq!(p.deck_index, idx as u8);
                assert!(backs.insert(p.deck_back.clone()));
            }
            // All seats are active simultaneously during Playing.
            let view = engine.view_for(Some("p1".into()));
            assert_eq!(view.active_seats.len(), player_count);
            assert_eq!(view.phase, "playing");
        }
    }

    #[test]
    fn concurrent_foundation_race_arbitrates_atomically_and_conserves_208_cards() {
        let mut engine = NertsEngine::new_with_seed(seats(4), NertsRules::default(), 7).unwrap();

        // Stage A♥ on p1's Nerts top, and 2♥ on BOTH p2's and p3's Nerts tops, plus A♠ on p4's.
        place_card_on_nerts_top(&mut engine, 0, Suit::Hearts, Rank::Ace);
        place_card_on_nerts_top(&mut engine, 1, Suit::Hearts, Rank::Two);
        place_card_on_nerts_top(&mut engine, 2, Suit::Hearts, Rank::Two);
        place_card_on_nerts_top(&mut engine, 3, Suit::Spades, Rank::Ace);
        engine.verify_invariants().unwrap();

        // p1 opens foundation #0 with A♥.
        let r0 = engine
            .apply_action(
                "p1".into(),
                Some(0),
                json!({
                    "action": "play_to_foundation",
                    "source": "nerts",
                    "foundation_index": null
                }),
            )
            .unwrap();
        assert_eq!(r0.version, 1);
        assert_eq!(engine.foundations.len(), 1);
        assert_eq!(engine.players[0].nerts_pile.len(), 12);

        // Both p2 and p3 race using the same observed version `Some(1)` to place 2♥ on foundation #0.
        let p3_nerts_before = engine.players[2].nerts_pile.clone();
        let r1 = engine
            .apply_action(
                "p2".into(),
                Some(1),
                json!({
                    "action": "play_to_foundation",
                    "source": "nerts",
                    "foundation_index": 0
                }),
            )
            .unwrap();
        assert_eq!(r1.version, 2);
        assert_eq!(engine.players[1].nerts_pile.len(), 12);

        // p3's concurrent 2♥ arrives milliseconds later (with stale expected_version Some(1)):
        // rejected atomically with IllegalMove, leaving p3's Nerts pile completely unchanged!
        let err = engine
            .apply_action(
                "p3".into(),
                Some(1),
                json!({
                    "action": "play_to_foundation",
                    "source": "nerts",
                    "foundation_index": 0
                }),
            )
            .unwrap_err();
        assert!(matches!(err, ActionError::IllegalMove(_)));
        assert_eq!(engine.version(), 2);
        assert_eq!(engine.players[2].nerts_pile, p3_nerts_before);

        // Meanwhile p4 concurrently plays A♠ with the older expected_version Some(0) — no turn lock!
        let r2 = engine
            .apply_action(
                "p4".into(),
                Some(0),
                json!({
                    "action": "play_to_foundation",
                    "source": "nerts",
                    "foundation_index": null
                }),
            )
            .unwrap();
        assert_eq!(r2.version, 3);
        assert_eq!(engine.foundations.len(), 2);

        // All 52 * 4 = 208 unique CardIds remain conserved.
        engine.verify_invariants().unwrap();
    }

    #[test]
    fn hidden_info_secrecy_never_leaks_stock_or_buried_nerts_cards() {
        let engine = NertsEngine::new_with_seed(seats(4), NertsRules::default(), 99).unwrap();

        let mut hidden_ids: HashSet<CardId> = HashSet::new();
        for p in &engine.players {
            for card in &p.stock {
                hidden_ids.insert(card.id);
            }
            for card in &p.nerts_pile[..p.nerts_pile.len() - 1] {
                hidden_ids.insert(card.id);
            }
        }
        assert_eq!(hidden_ids.len(), 4 * (35 + 12));

        // Check every player's view AND spectator view.
        let viewers: Vec<Option<SeatId>> = vec![
            None,
            Some("p1".into()),
            Some("p2".into()),
            Some("p3".into()),
            Some("p4".into()),
        ];

        for viewer in viewers {
            let view = engine.view_for(viewer.clone());
            let mut exposed_ids = HashSet::new();
            collect_card_ids(&view.state, &mut exposed_ids);

            for hidden in &hidden_ids {
                assert!(
                    !exposed_ids.contains(hidden),
                    "hidden card id {hidden} leaked in view for {viewer:?}"
                );
            }

            // Visible cards: 1 top Nerts + 4 work pile cards per player = 20 total.
            assert_eq!(exposed_ids.len(), 20);
        }
    }

    fn collect_card_ids(val: &Value, out: &mut HashSet<CardId>) {
        match val {
            Value::Object(map) => {
                if let (Some(id), Some(_face)) = (map.get("id").and_then(|v| v.as_u64()), map.get("face")) {
                    out.insert(id as CardId);
                }
                for v in map.values() {
                    collect_card_ids(v, out);
                }
            }
            Value::Array(arr) => {
                for item in arr {
                    collect_card_ids(item, out);
                }
            }
            _ => {}
        }
    }

    #[test]
    fn work_pile_moves_sequences_and_empty_column_acceptance() {
        let mut engine = NertsEngine::new_with_seed(seats(2), NertsRules::default(), 123).unwrap();

        // Arrange p1's work piles: col 0 = 7♠, col 1 = 6♥, col 2 = 5♣, col 3 = 8♦.
        place_card_on_work_top(&mut engine, 0, 0, Suit::Spades, Rank::Seven);
        place_card_on_work_top(&mut engine, 0, 1, Suit::Hearts, Rank::Six);
        place_card_on_work_top(&mut engine, 0, 2, Suit::Clubs, Rank::Five);
        place_card_on_work_top(&mut engine, 0, 3, Suit::Diamonds, Rank::Eight);
        engine.verify_invariants().unwrap();

        // Illegal same-color move: 5♣ onto 7♠ fails cleanly.
        let err = engine
            .apply_action(
                "p1".into(),
                None,
                json!({
                    "action": "move_work",
                    "source": { "work": 2, "count": 1 },
                    "dest_col": 0
                }),
            )
            .unwrap_err();
        assert!(matches!(err, ActionError::IllegalMove(_)));

        // Move 5♣ (col 2) onto 6♥ (col 1) -> col 2 is now empty!
        engine
            .apply_action(
                "p1".into(),
                None,
                json!({
                    "action": "move_work",
                    "source": { "work": 2, "count": 1 },
                    "dest_col": 1
                }),
            )
            .unwrap();
        assert!(engine.players[0].work_piles[2].is_empty());
        assert_eq!(engine.players[0].work_piles[1].len(), 2);

        // Move 2-card sequence [6♥, 5♣] from col 1 onto 7♠ (col 0).
        engine
            .apply_action(
                "p1".into(),
                None,
                json!({
                    "action": "move_work",
                    "source": { "work": 1, "count": 2 },
                    "dest_col": 0
                }),
            )
            .unwrap();
        assert_eq!(engine.players[0].work_piles[0].len(), 3);
        assert!(engine.players[0].work_piles[1].is_empty());

        // Move entire 3-card sequence [7♠, 6♥, 5♣] onto 8♦ (col 3).
        engine
            .apply_action(
                "p1".into(),
                None,
                json!({
                    "action": "move_work",
                    "source": { "work": 0, "count": 3 },
                    "dest_col": 3
                }),
            )
            .unwrap();
        assert_eq!(engine.players[0].work_piles[3].len(), 4);
        assert!(engine.players[0].work_piles[0].is_empty());

        // Empty work pile accepts ANY Nerts top card and flips the next Nerts card automatically!
        let prev_nerts_top = *engine.players[0].nerts_pile.last().unwrap();
        let next_nerts_card = engine.players[0].nerts_pile[engine.players[0].nerts_pile.len() - 2];
        engine
            .apply_action(
                "p1".into(),
                None,
                json!({
                    "action": "move_work",
                    "source": "nerts",
                    "dest_col": 0
                }),
            )
            .unwrap();
        assert_eq!(engine.players[0].work_piles[0], vec![prev_nerts_top]);
        assert_eq!(*engine.players[0].nerts_pile.last().unwrap(), next_nerts_card);

        // Empty work pile also accepts a multi-card sequence!
        engine
            .apply_action(
                "p1".into(),
                None,
                json!({
                    "action": "move_work",
                    "source": { "work": 3, "count": 4 },
                    "dest_col": 2
                }),
            )
            .unwrap();
        assert_eq!(engine.players[0].work_piles[2].len(), 4);
        assert!(engine.players[0].work_piles[3].is_empty());

        engine.verify_invariants().unwrap();
    }

    #[test]
    fn stock_flip_recycle_without_shuffle_and_stuck_vote_cycle() {
        let mut engine = NertsEngine::new_with_seed(seats(2), NertsRules::default(), 555).unwrap();
        let original_stock = engine.players[0].stock.clone();
        assert_eq!(original_stock.len(), 35);

        // Flip 3 cards at a time: 11 flips of 3 (33) + 1 flip of 2 (35) = 12 flips.
        for _ in 0..11 {
            engine
                .apply_action("p1".into(), None, json!({ "action": "flip_stock" }))
                .unwrap();
        }
        assert_eq!(engine.players[0].stock.len(), 2);
        assert_eq!(engine.players[0].waste.len(), 33);

        engine
            .apply_action("p1".into(), None, json!({ "action": "flip_stock" }))
            .unwrap();
        assert!(engine.players[0].stock.is_empty());
        assert_eq!(engine.players[0].waste.len(), 35);
        assert_eq!(engine.players[0].waste, original_stock);

        // Next flip recycles waste back into stock WITHOUT shuffling.
        engine
            .apply_action("p1".into(), None, json!({ "action": "flip_stock" }))
            .unwrap();
        assert!(engine.players[0].waste.is_empty());
        assert_eq!(engine.players[0].stock, original_stock);

        // Stuck vote: first player marks stuck, nothing cycles yet.
        let p1_top_before = engine.players[0].stock[0];
        let p2_top_before = engine.players[1].stock[0];
        engine
            .apply_action("p1".into(), None, json!({ "action": "vote_stuck" }))
            .unwrap();
        assert!(engine.players[0].stuck_voted);
        assert_eq!(engine.players[0].stock[0], p1_top_before);

        // Duplicate vote from same player rejected cleanly.
        assert!(matches!(
            engine.apply_action("p1".into(), None, json!({ "action": "vote_stuck" })),
            Err(ActionError::IllegalMove(_))
        ));

        // Second player marks stuck -> ALL players cycle 1 card top-to-bottom and flags reset.
        engine
            .apply_action("p2".into(), None, json!({ "action": "vote_stuck" }))
            .unwrap();
        assert!(!engine.players[0].stuck_voted);
        assert!(!engine.players[1].stuck_voted);
        assert_eq!(*engine.players[0].stock.last().unwrap(), p1_top_before);
        assert_eq!(*engine.players[1].stock.last().unwrap(), p2_top_before);
        assert_ne!(engine.players[0].stock[0], p1_top_before);

        engine.verify_invariants().unwrap();
    }

    #[test]
    fn full_round_to_call_nerts_exact_scoring_next_round_and_snapshot_restore() {
        let rules = NertsRules {
            nerts_pile_size: 2,
            target_score: 5,
            flip_count: 3,
        };
        let mut engine = NertsEngine::new_with_seed(seats(2), rules, 88).unwrap();

        // Stage p1's 2-card Nerts pile: bottom A♠, top A♥ so p1 can empty it cleanly onto foundations!
        place_card_on_nerts_top(&mut engine, 0, Suit::Spades, Rank::Ace);
        let ace_spades = engine.players[0].nerts_pile.pop().unwrap();
        // Temporarily put it back at index 0, swap with current index 0.
        let other = engine.players[0].nerts_pile.remove(0);
        engine.players[0].nerts_pile.push(ace_spades);
        engine.players[0].nerts_pile.push(other);
        place_card_on_nerts_top(&mut engine, 0, Suit::Hearts, Rank::Ace);

        // Also stage 2♥ on p2's Nerts top so p2 scores +1 on foundation with 1 Nerts card left.
        place_card_on_nerts_top(&mut engine, 1, Suit::Hearts, Rank::Two);
        engine.verify_invariants().unwrap();

        // Cannot call Nerts while Nerts pile still has cards.
        assert!(matches!(
            engine.apply_action("p1".into(), None, json!({ "action": "call_nerts" })),
            Err(ActionError::IllegalMove(_))
        ));

        // p1 plays A♥ (foundation #0), p2 plays 2♥ (foundation #0), p1 plays A♠ (foundation #1).
        engine
            .apply_action(
                "p1".into(),
                None,
                json!({ "action": "play_to_foundation", "source": "nerts", "foundation_index": null }),
            )
            .unwrap();
        engine
            .apply_action(
                "p2".into(),
                None,
                json!({ "action": "play_to_foundation", "source": "nerts", "foundation_index": 0 }),
            )
            .unwrap();
        engine
            .apply_action(
                "p1".into(),
                None,
                json!({ "action": "play_to_foundation", "source": "nerts", "foundation_index": null }),
            )
            .unwrap();

        // Snapshot mid-round and restore via public `restore` API!
        let snap = engine.snapshot();
        let mut restored = restore(snap).unwrap();
        assert_eq!(restored.version(), engine.version());

        // p1 calls Nerts!
        // Scoring:
        // - p1: +2 foundation cards, 0 remaining nerts => +2
        // - p2: +1 foundation card, 1 remaining nerts => 1 - 2*1 = -1
        let res = restored
            .apply_action("p1".into(), None, json!({ "action": "call_nerts" }))
            .unwrap();
        assert!(!res.finished);
        let view = restored.view_for(Some("p1".into()));
        assert_eq!(view.phase, "round_summary");
        assert_eq!(view.scores["p1"], 2);
        assert_eq!(view.scores["p2"], -1);

        // Next round redeals fresh decks and carries cumulative scores forward.
        restored
            .apply_action("p2".into(), None, json!({ "action": "next_round" }))
            .unwrap();
        let view2 = restored.view_for(Some("p1".into()));
        assert_eq!(view2.phase, "playing");
        assert_eq!(view2.state["round"], json!(2));
        assert_eq!(view2.scores["p1"], 2);
        assert_eq!(view2.scores["p2"], -1);

        // Round-trip snapshot after next_round passes restore invariant verification.
        let snap2 = restored.snapshot();
        let restored2 = restore(snap2).unwrap();
        assert_eq!(restored2.version(), restored.version());
    }

    #[test]
    fn reaching_target_score_finishes_match_and_blocks_further_actions() {
        let rules = NertsRules {
            nerts_pile_size: 1,
            target_score: 1,
            flip_count: 3,
        };
        let mut engine = NertsEngine::new_with_seed(seats(2), rules, 101).unwrap();
        place_card_on_nerts_top(&mut engine, 0, Suit::Clubs, Rank::Ace);

        engine
            .apply_action(
                "p1".into(),
                None,
                json!({ "action": "play_to_foundation", "source": "nerts", "foundation_index": null }),
            )
            .unwrap();

        let res = engine
            .apply_action("p1".into(), None, json!({ "action": "call_nerts" }))
            .unwrap();
        assert!(res.finished);
        assert!(engine.is_finished());
        let final_scores = res.final_scores.unwrap();
        assert_eq!(final_scores["p1"], 1);
        assert_eq!(final_scores["p2"], -2);

        // Further actions return GameOver.
        assert!(matches!(
            engine.apply_action("p1".into(), None, json!({ "action": "next_round" })),
            Err(ActionError::GameOver(_))
        ));
    }

    #[test]
    fn rejects_unauthorized_spectator_and_invalid_rules() {
        assert!(create(seats(1), default_rules()).is_err());
        assert!(create(seats(9), default_rules()).is_err());
        assert!(create(vec!["p1".into(), "p1".into()], default_rules()).is_err());
        assert!(create(seats(2), json!({ "nerts_pile_size": 0 })).is_err());

        let mut engine = create(seats(2), default_rules()).unwrap();
        assert!(matches!(
            engine.apply_action("spectator".into(), None, json!({ "action": "flip_stock" })),
            Err(ActionError::Unauthorized(_))
        ));
    }

    #[test]
    fn foundation_full_ace_to_king_and_waste_work_sources() {
        let rules = NertsRules {
            nerts_pile_size: 10,
            target_score: 100,
            flip_count: 3,
        };
        let mut engine = NertsEngine::new_with_seed(seats(2), rules, 777).unwrap();
        assert_eq!(engine.players[0].nerts_pile.len(), 10);

        // Place A♦ on p1 work col 0, 2♦ on p2 work col 0, and build A♦..K♦ alternating players.
        let ranks_asc = [
            Rank::Ace,
            Rank::Two,
            Rank::Three,
            Rank::Four,
            Rank::Five,
            Rank::Six,
            Rank::Seven,
            Rank::Eight,
            Rank::Nine,
            Rank::Ten,
            Rank::Jack,
            Rank::Queen,
            Rank::King,
        ];

        for (step, rank) in ranks_asc.iter().enumerate() {
            let seat_idx = step % 2;
            let seat = format!("p{}", seat_idx + 1);
            place_card_on_work_top(&mut engine, seat_idx, 0, Suit::Diamonds, *rank);
            let f_idx = if *rank == Rank::Ace {
                Value::Null
            } else {
                json!(0)
            };
            engine
                .apply_action(
                    seat,
                    None,
                    json!({
                        "action": "play_to_foundation",
                        "source": { "work": 0 },
                        "foundation_index": f_idx
                    }),
                )
                .unwrap();
        }
        assert_eq!(engine.foundations[0].cards.len(), 13);

        // Attempting to play another card (p2's K♦) onto a completed King foundation fails atomically.
        place_card_on_work_top(&mut engine, 1, 1, Suit::Diamonds, Rank::King);
        assert!(matches!(
            engine.apply_action(
                "p2".into(),
                None,
                json!({
                    "action": "play_to_foundation",
                    "source": { "work": 1 },
                    "foundation_index": 0
                }),
            ),
            Err(ActionError::IllegalMove(_))
        ));

        // Flip stock and move waste top onto empty work col 0, and check Ace rejected on non-empty 2.
        engine
            .apply_action("p1".into(), None, json!({ "action": "flip_stock" }))
            .unwrap();
        let waste_top = *engine.players[0].waste.last().unwrap();
        engine
            .apply_action(
                "p1".into(),
                None,
                json!({
                    "action": "move_work",
                    "source": "waste",
                    "dest_col": 0
                }),
            )
            .unwrap();
        assert_eq!(*engine.players[0].work_piles[0].last().unwrap(), waste_top);

        place_card_on_work_top(&mut engine, 0, 2, Suit::Hearts, Rank::Two);
        place_card_on_work_top(&mut engine, 0, 3, Suit::Spades, Rank::Ace);
        assert!(matches!(
            engine.apply_action(
                "p1".into(),
                None,
                json!({
                    "action": "move_work",
                    "source": { "work": 3 },
                    "dest_col": 2
                }),
            ),
            Err(ActionError::IllegalMove(_))
        ));

        engine.verify_invariants().unwrap();
    }
}
