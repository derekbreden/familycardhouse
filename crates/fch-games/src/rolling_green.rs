//! Authoritative real-time Rolling Green Shuffle engine (2–8 players, 4–8 decks).
//!
//! Built directly around the family's circular wash shuffle: four or more decks
//! sit face down in a rough circle on the green felt, and between hands everyone
//! pushes the face-down cards around together before dealing or picking cards
//! straight off the circle. Every physical card keeps a distinct `CardId` so
//! identical faces across decks never collide, and face-down cards in the wash
//! circle never leak suit, rank, or joker identity in `view_for`.

use std::collections::{BTreeMap, HashSet};
use std::f32::consts::{PI, TAU};

use fch_core::{
    ActionError, ActionResult, Card, CardId, DeckSpec, GameEngine, GameKind, SeatId, SeatView,
};
use rand::rngs::StdRng;
use rand::seq::SliceRandom;
use rand::{Rng, SeedableRng};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

pub const ARENA_RADIUS: f32 = 1.0;
const CLAMP_RADIUS: f32 = 0.999;
const INITIAL_SCATTER_RADIUS: f32 = 0.85;
const MAX_PUSH_DISPLACEMENT: f32 = 0.75;

fn default_deck_count() -> u8 {
    4
}
fn default_include_jokers() -> bool {
    true
}
fn default_hand_size() -> usize {
    7
}
fn default_wash_energy_target() -> u32 {
    100
}
fn default_push_radius() -> f32 {
    0.35
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct RollingGreenRules {
    /// Number of standard decks washed together (4..=8).
    #[serde(default = "default_deck_count")]
    pub deck_count: u8,
    /// Whether each deck includes High & Low Jokers (54 vs 52 cards per deck).
    #[serde(default = "default_include_jokers")]
    pub include_jokers: bool,
    /// Cards dealt per player when `start_deal` is triggered.
    #[serde(default = "default_hand_size")]
    pub hand_size: usize,
    /// Target wash progress meter (table may still deal whenever ready).
    #[serde(default = "default_wash_energy_target")]
    pub wash_energy_target: u32,
    /// Optional turn order lock during Play (default false for flexible family play).
    pub turn_based_play: bool,
    /// Optional cumulative target score to end the session automatically.
    pub target_score: Option<i32>,
}

impl Default for RollingGreenRules {
    fn default() -> Self {
        Self {
            deck_count: default_deck_count(),
            include_jokers: default_include_jokers(),
            hand_size: default_hand_size(),
            wash_energy_target: default_wash_energy_target(),
            turn_based_play: false,
            target_score: None,
        }
    }
}

impl RollingGreenRules {
    pub fn cards_per_deck(&self) -> usize {
        if self.include_jokers { 54 } else { 52 }
    }

    pub fn total_cards(&self) -> usize {
        self.deck_count as usize * self.cards_per_deck()
    }

    fn validate(&self, seat_count: usize) -> Result<(), ActionError> {
        if !(4..=8).contains(&self.deck_count) {
            return Err(ActionError::InvalidPayload(
                "deck_count must be between 4 and 8".into(),
            ));
        }
        if self.hand_size == 0 || seat_count * self.hand_size > self.total_cards() {
            return Err(ActionError::InvalidPayload(format!(
                "hand_size {} invalid for {seat_count} players and {} total cards",
                self.hand_size,
                self.total_cards()
            )));
        }
        if let Some(target) = self.target_score {
            if target <= 0 {
                return Err(ActionError::InvalidPayload(
                    "target_score must be positive when set".into(),
                ));
            }
        }
        Ok(())
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RollingGreenPhase {
    Wash,
    Play,
    RoundSummary,
}

impl RollingGreenPhase {
    fn as_str(self) -> &'static str {
        match self {
            Self::Wash => "wash",
            Self::Play => "play",
            Self::RoundSummary => "round_summary",
        }
    }
}

/// Authoritative face-down card lying in the circular green felt wash arena.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct WashCard {
    pub card: Card,
    pub x: f32,
    pub y: f32,
    pub angle: f32,
    pub z_order: u64,
}

/// Public view of a face-down card in the wash circle: ZERO face fields!
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct CircleCardView {
    pub id: CardId,
    #[serde(default)]
    pub deck_index: u8,
    pub x: f32,
    pub y: f32,
    pub angle: f32,
    pub z_order: u64,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct WashPushResidue {
    pub seat_id: SeatId,
    pub x: f32,
    pub y: f32,
    pub dx: f32,
    pub dy: f32,
    pub seq: u64,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct TableMeld {
    pub id: u64,
    pub owner_seat: SeatId,
    pub shared: bool,
    pub cards: Vec<Card>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CenterPlayCard {
    pub card: Card,
    pub played_by: SeatId,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct PlayerSeatState {
    pub seat_id: SeatId,
    pub hand: Vec<Card>,
    pub captured: Vec<Card>,
    pub wash_pushes: u32,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct RoundScoreSummary {
    pub round: u32,
    pub ended_by: SeatId,
    pub went_out_seat: Option<SeatId>,
    pub round_scores: BTreeMap<SeatId, i32>,
    pub cumulative_scores: BTreeMap<SeatId, i32>,
}

#[derive(Debug, Deserialize)]
#[serde(tag = "action", rename_all = "snake_case")]
enum RollingGreenAction {
    PushWash {
        x: f32,
        y: f32,
        dx: f32,
        dy: f32,
        #[serde(default = "default_push_radius")]
        radius: f32,
    },
    QuickWash,
    StartDeal,
    DrawFromCircle {
        #[serde(default)]
        card_id: Option<CardId>,
    },
    DrawFromDiscard,
    PlayMeld {
        card_ids: Vec<CardId>,
        #[serde(default)]
        target_meld_id: Option<u64>,
        #[serde(default)]
        shared: bool,
    },
    PlayToCenter {
        card_id: CardId,
    },
    ClaimCenter,
    Discard {
        card_id: CardId,
    },
    EndRound {
        #[serde(default)]
        round_scores: Option<BTreeMap<SeatId, i32>>,
    },
    NextWash,
    FinishSession,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct RollingGreenEngine {
    rules: RollingGreenRules,
    seats: Vec<SeatId>,
    version: u64,
    round: u32,
    phase: RollingGreenPhase,
    finished: bool,
    rng_seed: u64,
    rng_step: u64,
    next_z_order: u64,
    next_meld_id: u64,
    turn_index: usize,
    wash_energy: u32,
    scores: BTreeMap<SeatId, i32>,
    circle: Vec<WashCard>,
    players: Vec<PlayerSeatState>,
    melds: Vec<TableMeld>,
    center_cards: Vec<CenterPlayCard>,
    discard_pile: Vec<Card>,
    last_round_summary: Option<RoundScoreSummary>,
    #[serde(default)]
    round_history: Vec<RoundScoreSummary>,
    #[serde(default)]
    last_wash_push: Option<WashPushResidue>,
    last_event: String,
}

impl RollingGreenEngine {
    pub fn new(seats: Vec<SeatId>, rules: RollingGreenRules) -> Result<Self, ActionError> {
        let seed = rand::rng().random();
        Self::new_with_seed(seats, rules, seed)
    }

    pub fn new_with_seed(
        seats: Vec<SeatId>,
        rules: RollingGreenRules,
        seed: u64,
    ) -> Result<Self, ActionError> {
        validate_seats(&seats)?;
        rules.validate(seats.len())?;

        let scores: BTreeMap<SeatId, i32> = seats.iter().map(|s| (s.clone(), 0)).collect();
        let players: Vec<PlayerSeatState> = seats
            .iter()
            .map(|s| PlayerSeatState {
                seat_id: s.clone(),
                hand: Vec::new(),
                captured: Vec::new(),
                wash_pushes: 0,
            })
            .collect();

        let mut engine = Self {
            rules: rules.clone(),
            seats,
            version: 0,
            round: 1,
            phase: RollingGreenPhase::Wash,
            finished: false,
            rng_seed: seed,
            rng_step: 0,
            next_z_order: 0,
            next_meld_id: 1,
            turn_index: 0,
            wash_energy: 0,
            scores,
            circle: Vec::with_capacity(rules.total_cards()),
            players,
            melds: Vec::new(),
            center_cards: Vec::new(),
            discard_pile: Vec::new(),
            last_round_summary: None,
            round_history: Vec::new(),
            last_wash_push: None,
            last_event: format!(
                "Round 1 wash ready — {} face-down cards in the green circle.",
                rules.total_cards()
            ),
        };

        let mut rng = engine.next_rng();
        let deck = DeckSpec {
            deck_count: engine.rules.deck_count,
            include_jokers: engine.rules.include_jokers,
        }
        .build_shuffled(&mut rng);

        for card in deck {
            let (x, y, angle) = sample_circle_pose(&mut rng, INITIAL_SCATTER_RADIUS);
            engine.next_z_order += 1;
            engine.circle.push(WashCard {
                card,
                x,
                y,
                angle,
                z_order: engine.next_z_order,
            });
        }

        Ok(engine)
    }

    fn next_rng(&mut self) -> StdRng {
        self.rng_step = self.rng_step.wrapping_add(1);
        let mixed = splitmix64(self.rng_seed ^ self.rng_step.wrapping_mul(0x9E37_79B9_7F4A_7C15));
        StdRng::seed_from_u64(mixed)
    }

    fn seat_index(&self, seat: &str) -> Result<usize, ActionError> {
        self.seats
            .iter()
            .position(|s| s == seat)
            .ok_or_else(|| ActionError::Unauthorized(format!("seat {seat} is not in this game")))
    }

    fn check_play_turn(&self, seat_idx: usize) -> Result<(), ActionError> {
        if self.rules.turn_based_play && seat_idx != self.turn_index {
            return Err(ActionError::NotYourTurn(format!(
                "waiting for {} to act",
                self.seats[self.turn_index]
            )));
        }
        Ok(())
    }

    fn handle_push_wash(
        &mut self,
        seat_idx: usize,
        x: f32,
        y: f32,
        dx: f32,
        dy: f32,
        radius: f32,
    ) -> Result<String, ActionError> {
        if self.phase != RollingGreenPhase::Wash {
            return Err(ActionError::IllegalMove(
                "push_wash is only allowed during the wash phase".into(),
            ));
        }
        if !x.is_finite()
            || !y.is_finite()
            || !dx.is_finite()
            || !dy.is_finite()
            || !radius.is_finite()
        {
            return Err(ActionError::InvalidPayload(
                "push_wash coordinates and vectors must be finite numbers".into(),
            ));
        }
        if radius <= 0.0 {
            return Err(ActionError::InvalidPayload(
                "push_wash radius must be positive".into(),
            ));
        }
        if x.hypot(y) > ARENA_RADIUS * 2.0 {
            return Err(ActionError::InvalidPayload(
                "push_wash origin is outside the felt table".into(),
            ));
        }

        let raw_mag = dx.hypot(dy);
        if raw_mag <= 1e-6 {
            return Err(ActionError::InvalidPayload(
                "push_wash vector (dx, dy) must be non-zero".into(),
            ));
        }

        let eff_radius = radius.clamp(0.05, 1.25);
        let scale = if raw_mag > MAX_PUSH_DISPLACEMENT {
            MAX_PUSH_DISPLACEMENT / raw_mag
        } else {
            1.0
        };
        let push_dx = dx * scale;
        let push_dy = dy * scale;
        let push_mag = push_dx.hypot(push_dy);

        let mut moved_cards: u32 = 0;
        let mut total_disp: f32 = 0.0;
        let step_salt = self.version.wrapping_add(1);

        for wc in &mut self.circle {
            let rx = wc.x - x;
            let ry = wc.y - y;
            let dist = rx.hypot(ry);
            if dist > eff_radius {
                continue;
            }

            let falloff = 1.0 - (dist / eff_radius) * 0.7;

            // Deterministic micro-scatter + hand-edge swirl so stacked cards interleave naturally.
            let h1 = unit_signed_hash(wc.card.id, step_salt, 1);
            let h2 = unit_signed_hash(wc.card.id, step_salt, 2);
            let h3 = unit_signed_hash(wc.card.id, step_salt, 3);

            // Tangential swirl around the push origin based on cross product (r x push).
            let cross = rx * push_dy - ry * push_dx;
            let swirl_x = -ry * cross * 0.25 * falloff;
            let swirl_y = rx * cross * 0.25 * falloff;

            let scatter = 0.08 * push_mag * falloff;
            let cand_x = wc.x + push_dx * falloff + swirl_x + h1 * scatter;
            let cand_y = wc.y + push_dy * falloff + swirl_y + h2 * scatter;

            let (clamped_x, clamped_y) = clamp_to_felt_circle(cand_x, cand_y);
            let disp = (clamped_x - wc.x).hypot(clamped_y - wc.y);

            wc.x = clamped_x;
            wc.y = clamped_y;
            wc.angle = normalize_angle(wc.angle + cross * 1.4 + h3 * 0.45 * push_mag * falloff);
            self.next_z_order += 1;
            wc.z_order = self.next_z_order;

            moved_cards += 1;
            total_disp += disp;
        }

        if moved_cards > 0 {
            let energy_gain = (total_disp * 12.0).ceil().max(1.0) as u32;
            self.wash_energy = self.wash_energy.saturating_add(energy_gain);
        }
        self.players[seat_idx].wash_pushes = self.players[seat_idx].wash_pushes.saturating_add(1);
        self.last_wash_push = Some(WashPushResidue {
            seat_id: self.seats[seat_idx].clone(),
            x,
            y,
            dx,
            dy,
            seq: self.version + 1,
        });

        Ok(format!(
            "{} washed {moved_cards} cards across the green circle",
            self.seats[seat_idx]
        ))
    }

    fn handle_quick_wash(&mut self, seat_idx: usize) -> Result<String, ActionError> {
        if self.phase != RollingGreenPhase::Wash {
            return Err(ActionError::IllegalMove(
                "quick_wash is only allowed during the wash phase".into(),
            ));
        }

        let mut rng = self.next_rng();
        self.circle.shuffle(&mut rng);
        for wc in &mut self.circle {
            let (x, y, angle) = sample_circle_pose(&mut rng, INITIAL_SCATTER_RADIUS);
            wc.x = x;
            wc.y = y;
            wc.angle = angle;
            self.next_z_order += 1;
            wc.z_order = self.next_z_order;
        }

        self.wash_energy = self.wash_energy.max(self.rules.wash_energy_target);
        self.players[seat_idx].wash_pushes = self.players[seat_idx].wash_pushes.saturating_add(1);

        Ok(format!(
            "{} ran a quick wash across all {} face-down cards",
            self.seats[seat_idx],
            self.circle.len()
        ))
    }

    fn handle_start_deal(&mut self, seat_idx: usize) -> Result<String, ActionError> {
        if self.phase != RollingGreenPhase::Wash {
            return Err(ActionError::IllegalMove(
                "start_deal is only allowed during the wash phase".into(),
            ));
        }

        let needed = self.seats.len() * self.rules.hand_size;
        if self.circle.len() < needed {
            return Err(ActionError::IllegalMove(format!(
                "not enough cards in the wash circle to deal {needed} cards"
            )));
        }

        // Deal by descending z_order (cards most recently brought to top of the washed pile).
        self.circle.sort_by_key(|wc| wc.z_order);
        self.last_wash_push = None;
        for _ in 0..self.rules.hand_size {
            for player in &mut self.players {
                let wc = self.circle.pop().expect("validated sufficient cards");
                player.hand.push(wc.card);
            }
        }

        self.phase = RollingGreenPhase::Play;
        self.turn_index = (self.round as usize - 1) % self.seats.len();

        Ok(format!(
            "{} dealt {} card(s) to each seat from the green circle ({} remaining in circle)",
            self.seats[seat_idx],
            self.rules.hand_size,
            self.circle.len()
        ))
    }

    fn handle_draw_from_circle(
        &mut self,
        seat_idx: usize,
        card_id: Option<CardId>,
    ) -> Result<String, ActionError> {
        match self.phase {
            RollingGreenPhase::Wash => {}
            RollingGreenPhase::Play => self.check_play_turn(seat_idx)?,
            RollingGreenPhase::RoundSummary => {
                return Err(ActionError::IllegalMove(
                    "cannot draw cards during round summary".into(),
                ));
            }
        }

        let pos = if let Some(target_id) = card_id {
            self.circle
                .iter()
                .position(|wc| wc.card.id == target_id)
                .ok_or_else(|| {
                    ActionError::IllegalMove(format!(
                        "card {target_id} is not available in the wash circle"
                    ))
                })?
        } else {
            self.circle
                .iter()
                .enumerate()
                .max_by_key(|(_, wc)| wc.z_order)
                .map(|(i, _)| i)
                .ok_or_else(|| ActionError::IllegalMove("wash circle is empty".into()))?
        };

        let wc = self.circle.remove(pos);
        let transitioned = self.phase == RollingGreenPhase::Wash;
        if transitioned {
            self.phase = RollingGreenPhase::Play;
            self.turn_index = seat_idx;
        }
        self.players[seat_idx].hand.push(wc.card);

        Ok(format!(
            "{} drew a face-down card from the green circle ({} remaining)",
            self.seats[seat_idx],
            self.circle.len()
        ))
    }

    fn handle_draw_from_discard(&mut self, seat_idx: usize) -> Result<String, ActionError> {
        if self.phase != RollingGreenPhase::Play {
            return Err(ActionError::IllegalMove(
                "draw_from_discard is only allowed during play".into(),
            ));
        }
        self.check_play_turn(seat_idx)?;

        let card = self
            .discard_pile
            .pop()
            .ok_or_else(|| ActionError::IllegalMove("discard pile is empty".into()))?;
        let label = card.short_label();
        self.players[seat_idx].hand.push(card);

        Ok(format!(
            "{} picked up {label} from the discard pile",
            self.seats[seat_idx]
        ))
    }

    fn handle_play_meld(
        &mut self,
        seat_idx: usize,
        card_ids: Vec<CardId>,
        target_meld_id: Option<u64>,
        shared: bool,
    ) -> Result<String, ActionError> {
        if self.phase != RollingGreenPhase::Play {
            return Err(ActionError::IllegalMove(
                "play_meld is only allowed during play".into(),
            ));
        }
        self.check_play_turn(seat_idx)?;

        if card_ids.is_empty() {
            return Err(ActionError::InvalidPayload(
                "play_meld requires at least one card_id".into(),
            ));
        }

        // Validate distinct card_ids and ownership atomically before mutation.
        let mut uniq = HashSet::with_capacity(card_ids.len());
        for &cid in &card_ids {
            if !uniq.insert(cid) {
                return Err(ActionError::InvalidPayload(format!(
                    "duplicate card_id {cid} in play_meld"
                )));
            }
            if !self.players[seat_idx].hand.iter().any(|c| c.id == cid) {
                return Err(ActionError::IllegalMove(format!(
                    "card {cid} is not in {}'s hand",
                    self.seats[seat_idx]
                )));
            }
        }

        let target_idx = if let Some(mid) = target_meld_id {
            let pos = self
                .melds
                .iter()
                .position(|m| m.id == mid)
                .ok_or_else(|| ActionError::IllegalMove(format!("meld #{mid} does not exist")))?;
            let meld = &self.melds[pos];
            if !meld.shared && meld.owner_seat != self.seats[seat_idx] {
                return Err(ActionError::IllegalMove(format!(
                    "meld #{mid} belongs to {} and is not shared",
                    meld.owner_seat
                )));
            }
            Some(pos)
        } else {
            None
        };

        // Commit move atomically.
        let mut moved = Vec::with_capacity(card_ids.len());
        for cid in card_ids {
            let pos = self.players[seat_idx]
                .hand
                .iter()
                .position(|c| c.id == cid)
                .expect("validated present");
            moved.push(self.players[seat_idx].hand.remove(pos));
        }

        let count = moved.len();
        let seat_id = self.seats[seat_idx].clone();
        let meld_id = if let Some(pos) = target_idx {
            self.melds[pos].cards.extend(moved);
            self.melds[pos].id
        } else {
            let id = self.next_meld_id;
            self.next_meld_id += 1;
            self.melds.push(TableMeld {
                id,
                owner_seat: seat_id.clone(),
                shared,
                cards: moved,
            });
            id
        };

        if self.players[seat_idx].hand.is_empty() {
            return self.finish_round(seat_idx, Some(seat_id), None);
        }

        Ok(format!(
            "{} placed {count} card(s) onto meld #{meld_id}",
            self.seats[seat_idx]
        ))
    }

    fn handle_play_to_center(
        &mut self,
        seat_idx: usize,
        card_id: CardId,
    ) -> Result<String, ActionError> {
        if self.phase != RollingGreenPhase::Play {
            return Err(ActionError::IllegalMove(
                "play_to_center is only allowed during play".into(),
            ));
        }
        self.check_play_turn(seat_idx)?;

        let pos = self.players[seat_idx]
            .hand
            .iter()
            .position(|c| c.id == card_id)
            .ok_or_else(|| {
                ActionError::IllegalMove(format!(
                    "card {card_id} is not in {}'s hand",
                    self.seats[seat_idx]
                ))
            })?;

        let card = self.players[seat_idx].hand.remove(pos);
        let label = card.short_label();
        let seat_id = self.seats[seat_idx].clone();
        self.center_cards.push(CenterPlayCard {
            card,
            played_by: seat_id.clone(),
        });

        if self.rules.turn_based_play {
            self.turn_index = (self.turn_index + 1) % self.seats.len();
        }

        if self.players[seat_idx].hand.is_empty() {
            return self.finish_round(seat_idx, Some(seat_id), None);
        }

        Ok(format!("{seat_id} played {label} to the table center"))
    }

    fn handle_claim_center(&mut self, seat_idx: usize) -> Result<String, ActionError> {
        if self.phase != RollingGreenPhase::Play {
            return Err(ActionError::IllegalMove(
                "claim_center is only allowed during play".into(),
            ));
        }
        if self.center_cards.is_empty() {
            return Err(ActionError::IllegalMove(
                "there are no cards in the table center to claim".into(),
            ));
        }

        let count = self.center_cards.len();
        let drained: Vec<Card> = self
            .center_cards
            .drain(..)
            .map(|entry| entry.card)
            .collect();
        self.players[seat_idx].captured.extend(drained);
        self.turn_index = seat_idx;

        Ok(format!(
            "{} collected {count} card(s) from the table center",
            self.seats[seat_idx]
        ))
    }

    fn handle_discard(&mut self, seat_idx: usize, card_id: CardId) -> Result<String, ActionError> {
        if self.phase != RollingGreenPhase::Play {
            return Err(ActionError::IllegalMove(
                "discard is only allowed during play".into(),
            ));
        }
        self.check_play_turn(seat_idx)?;

        let pos = self.players[seat_idx]
            .hand
            .iter()
            .position(|c| c.id == card_id)
            .ok_or_else(|| {
                ActionError::IllegalMove(format!(
                    "card {card_id} is not in {}'s hand",
                    self.seats[seat_idx]
                ))
            })?;

        let card = self.players[seat_idx].hand.remove(pos);
        let label = card.short_label();
        let seat_id = self.seats[seat_idx].clone();
        self.discard_pile.push(card);

        if self.rules.turn_based_play {
            self.turn_index = (self.turn_index + 1) % self.seats.len();
        }

        if self.players[seat_idx].hand.is_empty() {
            return self.finish_round(seat_idx, Some(seat_id), None);
        }

        Ok(format!("{seat_id} discarded {label}"))
    }

    fn handle_end_round(
        &mut self,
        seat_idx: usize,
        round_scores: Option<BTreeMap<SeatId, i32>>,
    ) -> Result<String, ActionError> {
        if self.phase != RollingGreenPhase::Play {
            return Err(ActionError::IllegalMove(
                "end_round is only allowed during play".into(),
            ));
        }
        if let Some(ref provided) = round_scores {
            for key in provided.keys() {
                if !self.seats.iter().any(|s| s == key) {
                    return Err(ActionError::InvalidPayload(format!(
                        "unknown seat '{key}' in round_scores"
                    )));
                }
            }
        }
        self.finish_round(seat_idx, None, round_scores)
    }

    fn finish_round(
        &mut self,
        ended_by_idx: usize,
        went_out_seat: Option<SeatId>,
        explicit_scores: Option<BTreeMap<SeatId, i32>>,
    ) -> Result<String, ActionError> {
        let ended_by = self.seats[ended_by_idx].clone();
        let mut round_scores: BTreeMap<SeatId, i32> = BTreeMap::new();

        if let Some(provided) = explicit_scores {
            for seat in &self.seats {
                round_scores.insert(seat.clone(), provided.get(seat).copied().unwrap_or(0));
            }
        } else {
            let mut meld_counts: BTreeMap<SeatId, i32> =
                self.seats.iter().map(|s| (s.clone(), 0)).collect();
            for meld in &self.melds {
                *meld_counts.entry(meld.owner_seat.clone()).or_insert(0) +=
                    meld.cards.len() as i32;
            }
            for player in &self.players {
                let melded = *meld_counts.get(&player.seat_id).unwrap_or(&0);
                let captured = player.captured.len() as i32;
                let left_in_hand = player.hand.len() as i32;
                let out_bonus = if went_out_seat.as_deref() == Some(player.seat_id.as_str()) {
                    5
                } else {
                    0
                };
                round_scores.insert(
                    player.seat_id.clone(),
                    melded + captured + out_bonus - left_in_hand,
                );
            }
        }

        for (seat, delta) in &round_scores {
            *self.scores.entry(seat.clone()).or_insert(0) += *delta;
        }

        if let Some(target) = self.rules.target_score {
            if self.scores.values().any(|&s| s >= target) {
                self.finished = true;
            }
        }

        let summary = RoundScoreSummary {
            round: self.round,
            ended_by: ended_by.clone(),
            went_out_seat: went_out_seat.clone(),
            round_scores,
            cumulative_scores: self.scores.clone(),
        };
        self.round_history.push(summary.clone());
        self.last_round_summary = Some(summary);
        self.phase = RollingGreenPhase::RoundSummary;

        if let Some(out_seat) = went_out_seat {
            Ok(format!(
                "{out_seat} emptied their hand — round {} scored!",
                self.round
            ))
        } else {
            Ok(format!(
                "{ended_by} ended round {} — ready for the next communal wash.",
                self.round
            ))
        }
    }

    fn handle_next_wash(&mut self, seat_idx: usize) -> Result<String, ActionError> {
        if self.phase != RollingGreenPhase::RoundSummary {
            return Err(ActionError::IllegalMove(
                "next_wash is only allowed from round summary".into(),
            ));
        }

        // Collect all played/held/discarded/captured cards back face-down into the green circle.
        // Untouched cards already sitting in the circle keep their coordinates until pushed!
        let mut returning = Vec::new();
        for player in &mut self.players {
            returning.append(&mut player.hand);
            returning.append(&mut player.captured);
            player.wash_pushes = 0;
        }
        for mut meld in self.melds.drain(..) {
            returning.append(&mut meld.cards);
        }
        for entry in self.center_cards.drain(..) {
            returning.push(entry.card);
        }
        returning.append(&mut self.discard_pile);

        let mut rng = self.next_rng();
        returning.shuffle(&mut rng);
        for card in returning {
            let (x, y, angle) = sample_circle_pose(&mut rng, INITIAL_SCATTER_RADIUS);
            self.next_z_order += 1;
            self.circle.push(WashCard {
                card,
                x,
                y,
                angle,
                z_order: self.next_z_order,
            });
        }

        self.round += 1;
        self.wash_energy = 0;
        self.phase = RollingGreenPhase::Wash;

        Ok(format!(
            "{} gathered all {} cards face down into the green circle for round {} wash!",
            self.seats[seat_idx],
            self.circle.len(),
            self.round
        ))
    }

    fn handle_finish_session(&mut self, seat_idx: usize) -> Result<String, ActionError> {
        if self.phase != RollingGreenPhase::RoundSummary {
            return Err(ActionError::IllegalMove(
                "finish_session is only allowed from round summary".into(),
            ));
        }
        self.finished = true;
        Ok(format!(
            "{} wrapped up the Rolling Green Shuffle session after round {}.",
            self.seats[seat_idx], self.round
        ))
    }

    pub fn verify_invariants(&self) -> Result<(), String> {
        let expected_total = self.rules.total_cards();
        let mut seen_ids = HashSet::with_capacity(expected_total);

        if self.players.len() != self.seats.len() {
            return Err("players length mismatch".into());
        }

        for wc in &self.circle {
            if !wc.x.is_finite() || !wc.y.is_finite() || !wc.angle.is_finite() {
                return Err(format!("non-finite coordinates for circle card {}", wc.card.id));
            }
            if wc.x.hypot(wc.y) > ARENA_RADIUS + 1e-5 {
                return Err(format!(
                    "circle card {} outside arena radius: ({}, {})",
                    wc.card.id, wc.x, wc.y
                ));
            }
            if !seen_ids.insert(wc.card.id) {
                return Err(format!("duplicate CardId {} in circle", wc.card.id));
            }
        }

        for p in &self.players {
            for card in p.hand.iter().chain(p.captured.iter()) {
                if !seen_ids.insert(card.id) {
                    return Err(format!(
                        "duplicate CardId {} in seat {}'s piles",
                        card.id, p.seat_id
                    ));
                }
            }
        }

        for meld in &self.melds {
            for card in &meld.cards {
                if !seen_ids.insert(card.id) {
                    return Err(format!("duplicate CardId {} in meld {}", card.id, meld.id));
                }
            }
        }

        for entry in &self.center_cards {
            if !seen_ids.insert(entry.card.id) {
                return Err(format!("duplicate CardId {} in center", entry.card.id));
            }
        }

        for card in &self.discard_pile {
            if !seen_ids.insert(card.id) {
                return Err(format!("duplicate CardId {} in discard pile", card.id));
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

        if self.phase == RollingGreenPhase::Wash && self.circle.len() != expected_total {
            return Err(format!(
                "Wash phase must have all {expected_total} cards in circle, found {}",
                self.circle.len()
            ));
        }

        Ok(())
    }
}

impl GameEngine for RollingGreenEngine {
    fn kind(&self) -> GameKind {
        GameKind::RollingGreen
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
        crate::individual_standings(&self.seats, &self.scores)
    }

    fn apply_action(
        &mut self,
        seat: SeatId,
        _expected_version: Option<u64>,
        action: Value,
    ) -> Result<ActionResult, ActionError> {
        if self.finished {
            return Err(ActionError::GameOver(
                "this Rolling Green Shuffle session is finished".into(),
            ));
        }

        let seat_idx = self.seat_index(&seat)?;
        let parsed: RollingGreenAction = serde_json::from_value(action).map_err(|e| {
            ActionError::InvalidPayload(format!("invalid Rolling Green Shuffle action: {e}"))
        })?;

        let event = match parsed {
            RollingGreenAction::PushWash {
                x,
                y,
                dx,
                dy,
                radius,
            } => self.handle_push_wash(seat_idx, x, y, dx, dy, radius)?,
            RollingGreenAction::QuickWash => self.handle_quick_wash(seat_idx)?,
            RollingGreenAction::StartDeal => self.handle_start_deal(seat_idx)?,
            RollingGreenAction::DrawFromCircle { card_id } => {
                self.handle_draw_from_circle(seat_idx, card_id)?
            }
            RollingGreenAction::DrawFromDiscard => self.handle_draw_from_discard(seat_idx)?,
            RollingGreenAction::PlayMeld {
                card_ids,
                target_meld_id,
                shared,
            } => self.handle_play_meld(seat_idx, card_ids, target_meld_id, shared)?,
            RollingGreenAction::PlayToCenter { card_id } => {
                self.handle_play_to_center(seat_idx, card_id)?
            }
            RollingGreenAction::ClaimCenter => self.handle_claim_center(seat_idx)?,
            RollingGreenAction::Discard { card_id } => self.handle_discard(seat_idx, card_id)?,
            RollingGreenAction::EndRound { round_scores } => {
                self.handle_end_round(seat_idx, round_scores)?
            }
            RollingGreenAction::NextWash => self.handle_next_wash(seat_idx)?,
            RollingGreenAction::FinishSession => self.handle_finish_session(seat_idx)?,
        };

        self.version += 1;
        self.last_event = event.clone();

        Ok(ActionResult {
            version: self.version,
            event,
            finished: self.finished,
            final_scores: if self.finished {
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

        let active_seats = if self.finished {
            Vec::new()
        } else if self.phase == RollingGreenPhase::Play && self.rules.turn_based_play {
            vec![self.seats[self.turn_index].clone()]
        } else {
            self.seats.clone()
        };

        // Face-down circle cards expose ONLY (id, deck_index, x, y, angle, z_order) — ZERO faces!
        let circle_view: Vec<CircleCardView> = self
            .circle
            .iter()
            .map(|wc| CircleCardView {
                id: wc.card.id,
                deck_index: wc.card.deck_index,
                x: wc.x,
                y: wc.y,
                angle: wc.angle,
                z_order: wc.z_order,
            })
            .collect();

        let players_view: Vec<Value> = self
            .players
            .iter()
            .map(|p| {
                json!({
                    "seat_id": p.seat_id,
                    "hand_count": p.hand.len(),
                    "captured_count": p.captured.len(),
                    "wash_pushes": p.wash_pushes,
                    "score": self.scores.get(&p.seat_id).copied().unwrap_or(0),
                })
            })
            .collect();

        // Only the viewing seat sees their own private hand (and in Wash all hands are empty).
        let your_hand: Vec<Card> = match viewer_idx {
            Some(idx) => self.players[idx].hand.clone(),
            None => Vec::new(),
        };

        // During RoundSummary, remaining held hands are laid down for family scoring verification;
        // during Wash and Play, other players' hands are strictly omitted.
        let revealed_hands: Option<BTreeMap<SeatId, Vec<Card>>> =
            if self.phase == RollingGreenPhase::RoundSummary {
                Some(
                    self.players
                        .iter()
                        .map(|p| (p.seat_id.clone(), p.hand.clone()))
                        .collect(),
                )
            } else {
                None
            };

        let legal_actions = match (self.finished, viewer_idx, self.phase) {
            (true, _, _) | (_, None, _) => json!({}),
            (false, Some(_), RollingGreenPhase::Wash) => json!({
                "push_wash": true,
                "quick_wash": true,
                "start_deal": self.circle.len() >= self.seats.len() * self.rules.hand_size,
                "draw_from_circle": !self.circle.is_empty(),
            }),
            (false, Some(idx), RollingGreenPhase::Play) => {
                let can_act = !self.rules.turn_based_play || idx == self.turn_index;
                let has_hand = !self.players[idx].hand.is_empty();
                json!({
                    "draw_from_circle": can_act && !self.circle.is_empty(),
                    "draw_from_discard": can_act && !self.discard_pile.is_empty(),
                    "play_meld": can_act && has_hand,
                    "play_to_center": can_act && has_hand,
                    "claim_center": !self.center_cards.is_empty(),
                    "discard": can_act && has_hand,
                    "end_round": true,
                })
            }
            (false, Some(_), RollingGreenPhase::RoundSummary) => json!({
                "next_wash": true,
                "finish_session": true,
            }),
        };

        let mut state = json!({
            "round": self.round,
            "rules": self.rules,
            "arena_radius": ARENA_RADIUS,
            "wash_energy": self.wash_energy,
            "wash_energy_target": self.rules.wash_energy_target,
            "circle_count": circle_view.len(),
            "circle": circle_view,
            "players": players_view,
            "your_hand": your_hand,
            "melds": self.melds,
            "center_cards": self.center_cards,
            "discard_count": self.discard_pile.len(),
            "discard_top": self.discard_pile.last().copied(),
            "last_round_summary": self.last_round_summary,
            "round_history": self.round_history,
            "last_wash_push": self.last_wash_push,
            "last_event": self.last_event,
        });

        if let Some(hands) = revealed_hands {
            state["revealed_hands"] = serde_json::to_value(hands).expect("serializable");
        }

        SeatView {
            kind: GameKind::RollingGreen,
            version: self.version,
            seat,
            phase: self.phase.as_str().to_string(),
            active_seats,
            finished: self.finished,
            scores: self.scores.clone(),
            state,
            legal_actions,
            summary: self.last_event.clone(),
        }
    }

    fn snapshot(&self) -> Value {
        serde_json::to_value(self).expect("RollingGreenEngine serialization cannot fail")
    }
}

pub fn default_rules() -> Value {
    serde_json::to_value(RollingGreenRules::default())
        .expect("default RollingGreenRules serialization")
}

pub fn create(seats: Vec<SeatId>, rules: Value) -> Result<Box<dyn GameEngine>, ActionError> {
    let parsed: RollingGreenRules = if rules.is_null() {
        RollingGreenRules::default()
    } else {
        serde_json::from_value(rules).map_err(|e| {
            ActionError::InvalidPayload(format!("invalid Rolling Green Shuffle rules: {e}"))
        })?
    };
    Ok(Box::new(RollingGreenEngine::new(seats, parsed)?))
}

pub fn restore(snapshot: Value) -> Result<Box<dyn GameEngine>, ActionError> {
    let engine: RollingGreenEngine = serde_json::from_value(snapshot).map_err(|e| {
        ActionError::InvalidPayload(format!("invalid Rolling Green Shuffle snapshot: {e}"))
    })?;
    validate_seats(&engine.seats)?;
    engine.rules.validate(engine.seats.len())?;
    engine.verify_invariants().map_err(|e| {
        ActionError::InvalidPayload(format!("corrupted Rolling Green Shuffle snapshot: {e}"))
    })?;
    Ok(Box::new(engine))
}

fn validate_seats(seats: &[SeatId]) -> Result<(), ActionError> {
    let min = GameKind::RollingGreen.min_players();
    let max = GameKind::RollingGreen.max_players();
    if seats.len() < min || seats.len() > max {
        return Err(ActionError::InvalidPayload(format!(
            "Rolling Green Shuffle requires {min}..={max} players, got {}",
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

fn sample_circle_pose<R: Rng + ?Sized>(rng: &mut R, max_radius: f32) -> (f32, f32, f32) {
    let u: f32 = rng.random_range(0.0..1.0);
    let r = max_radius * u.sqrt();
    let theta: f32 = rng.random_range(0.0..TAU);
    let angle: f32 = rng.random_range(-PI..PI);
    (r * theta.cos(), r * theta.sin(), angle)
}

fn clamp_to_felt_circle(x: f32, y: f32) -> (f32, f32) {
    let r = x.hypot(y);
    if r <= CLAMP_RADIUS {
        return (x, y);
    }
    // Gentle cushion bounce off the circular felt rim, strictly bounded inside ARENA_RADIUS.
    let excess = r - CLAMP_RADIUS;
    let bounced_r = (CLAMP_RADIUS - excess * 0.35).clamp(0.0, CLAMP_RADIUS);
    let scale = bounced_r / r;
    (x * scale, y * scale)
}

fn normalize_angle(mut angle: f32) -> f32 {
    while angle > PI {
        angle -= TAU;
    }
    while angle < -PI {
        angle += TAU;
    }
    angle
}

fn unit_signed_hash(card_id: CardId, step: u64, channel: u64) -> f32 {
    let mixed = splitmix64(
        (card_id as u64).wrapping_mul(0xD6E8_FEB8_6659_FD93)
            ^ step.wrapping_mul(0x9E37_79B9_7F4A_7C15)
            ^ channel.wrapping_mul(0xA076_1D64_78BD_642F),
    );
    let unit = (mixed >> 40) as f32 / ((1u64 << 24) as f32);
    unit * 2.0 - 1.0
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
    use fch_core::cards::CardFace;
    use fch_core::{JokerKind, Rank, Suit};

    fn seats(n: usize) -> Vec<SeatId> {
        (1..=n).map(|i| format!("p{i}")).collect()
    }

    #[test]
    fn distinct_physical_card_ids_across_4_to_8_decks_never_collide() {
        // Default 4 decks with jokers = 216 distinct CardIds.
        let engine =
            RollingGreenEngine::new_with_seed(seats(4), RollingGreenRules::default(), 42).unwrap();
        engine.verify_invariants().unwrap();
        assert_eq!(engine.circle.len(), 216);

        // Verify four A♠ cards exist with four distinct CardIds and four distinct deck_index values.
        let ace_spades: Vec<&WashCard> = engine
            .circle
            .iter()
            .filter(|wc| {
                wc.card.face
                    == CardFace::Standard {
                        suit: Suit::Spades,
                        rank: Rank::Ace,
                    }
            })
            .collect();
        assert_eq!(ace_spades.len(), 4);
        let ids: HashSet<CardId> = ace_spades.iter().map(|wc| wc.card.id).collect();
        let decks: HashSet<u8> = ace_spades.iter().map(|wc| wc.card.deck_index).collect();
        assert_eq!(ids.len(), 4);
        assert_eq!(decks.len(), 4);

        // Verify 4 High Jokers & 4 Low Jokers keep distinct CardIds.
        let high_jokers: HashSet<CardId> = engine
            .circle
            .iter()
            .filter(|wc| wc.card.joker() == Some(JokerKind::High))
            .map(|wc| wc.card.id)
            .collect();
        assert_eq!(high_jokers.len(), 4);

        // Check 4..=8 decks both with and without jokers (208..=432 unique CardIds).
        for deck_count in 4..=8u8 {
            for include_jokers in [false, true] {
                let rules = RollingGreenRules {
                    deck_count,
                    include_jokers,
                    ..RollingGreenRules::default()
                };
                let eng = RollingGreenEngine::new_with_seed(seats(4), rules, 11).unwrap();
                eng.verify_invariants().unwrap();
                let expected = deck_count as usize * if include_jokers { 54 } else { 52 };
                assert_eq!(eng.circle.len(), expected);
            }
        }
    }

    #[test]
    fn face_down_secrecy_during_wash_exposes_only_pose_and_zero_faces() {
        let engine =
            RollingGreenEngine::new_with_seed(seats(4), RollingGreenRules::default(), 77).unwrap();

        for viewer in [None, Some("p1".into()), Some("p2".into())] {
            let view = engine.view_for(viewer.clone());
            assert_eq!(view.phase, "wash");
            assert_eq!(view.active_seats.len(), 4);

            let circle_arr = view.state["circle"].as_array().unwrap();
            assert_eq!(circle_arr.len(), 216);

            for item in circle_arr {
                let obj = item.as_object().unwrap();
                let keys: HashSet<&str> = obj.keys().map(|k| k.as_str()).collect();
                let expected_keys: HashSet<&str> =
                    ["id", "deck_index", "x", "y", "angle", "z_order"].into_iter().collect();
                assert_eq!(
                    keys, expected_keys,
                    "circle card view must contain ONLY (id, deck_index, x, y, angle, z_order)"
                );
            }

            // Full serialized SeatView must contain ZERO face/suit/rank/joker tokens.
            let serialized = serde_json::to_string(&view).unwrap().to_lowercase();
            for forbidden in [
                "\"face\"",
                "\"suit\"",
                "\"rank\"",
                "\"joker\"",
                "\"hearts\"",
                "\"spades\"",
                "\"clubs\"",
                "\"diamonds\"",
            ] {
                assert!(
                    !serialized.contains(forbidden),
                    "wash view for {viewer:?} leaked forbidden token {forbidden}"
                );
            }
        }
    }

    #[test]
    fn communal_simultaneous_wash_full_lifecycle_and_snapshot_restore() {
        let mut engine =
            RollingGreenEngine::new_with_seed(seats(4), RollingGreenRules::default(), 2026)
                .unwrap();

        let before_coords: BTreeMap<CardId, (f32, f32, u64)> = engine
            .circle
            .iter()
            .map(|wc| (wc.card.id, (wc.x, wc.y, wc.z_order)))
            .collect();

        // Multiple players send concurrent push_wash vectors (same observed version 0 — no turn lock!).
        let pushes = [
            ("p1", json!({"action":"push_wash","x":0.0,"y":0.0,"dx":0.4,"dy":0.25,"radius":0.6})),
            ("p2", json!({"action":"push_wash","x":0.5,"y":0.5,"dx":0.8,"dy":0.8,"radius":0.7})),
            ("p3", json!({"action":"push_wash","x":-0.4,"y":-0.3,"dx":-0.6,"dy":0.5,"radius":0.7})),
            ("p4", json!({"action":"push_wash","x":0.2,"y":-0.5,"dx":0.3,"dy":-0.7,"radius":0.8})),
        ];

        for (seat, payload) in pushes {
            engine.apply_action(seat.into(), Some(0), payload).unwrap();
        }

        // Verify coordinates moved, wash_energy increased, z_orders advanced, and all cards stay inside radius 1.0.
        let mut moved_count = 0usize;
        for wc in &engine.circle {
            assert!(
                wc.x.hypot(wc.y) <= ARENA_RADIUS,
                "card {} escaped circle: ({}, {})",
                wc.card.id,
                wc.x,
                wc.y
            );
            let (ox, oy, oz) = before_coords[&wc.card.id];
            if (wc.x - ox).abs() > 1e-6 || (wc.y - oy).abs() > 1e-6 || wc.z_order != oz {
                moved_count += 1;
            }
        }
        assert!(moved_count > 50, "expected substantial wash movement, moved {moved_count}");
        assert!(engine.wash_energy > 0);
        engine.verify_invariants().unwrap();

        // Snapshot during Wash and restore.
        let wash_snap = engine.snapshot();
        let mut restored = restore(wash_snap).unwrap();
        assert_eq!(restored.version(), engine.version());

        // Deal hands from the washed circle (`Wash -> Play`).
        restored
            .apply_action("p1".into(), None, json!({ "action": "start_deal" }))
            .unwrap();
        let play_view_p1 = restored.view_for(Some("p1".into()));
        let play_view_p2 = restored.view_for(Some("p2".into()));
        let spec_view = restored.view_for(None);

        assert_eq!(play_view_p1.phase, "play");
        let p1_hand: Vec<Card> =
            serde_json::from_value(play_view_p1.state["your_hand"].clone()).unwrap();
        let p2_hand: Vec<Card> =
            serde_json::from_value(play_view_p2.state["your_hand"].clone()).unwrap();
        assert_eq!(p1_hand.len(), 7);
        assert_eq!(p2_hand.len(), 7);
        assert!(spec_view.state["your_hand"].as_array().unwrap().is_empty());
        assert_eq!(play_view_p1.state["circle_count"], json!(216 - 4 * 7));

        // Ensure p2's private hand cards never appear anywhere in p1's view!
        fn collect_ids(val: &Value, out: &mut HashSet<CardId>) {
            match val {
                Value::Object(map) => {
                    if let Some(id) = map.get("id").and_then(|v| v.as_u64()) {
                        out.insert(id as CardId);
                    }
                    for v in map.values() {
                        collect_ids(v, out);
                    }
                }
                Value::Array(arr) => {
                    for item in arr {
                        collect_ids(item, out);
                    }
                }
                _ => {}
            }
        }
        let mut p1_visible_ids = HashSet::new();
        collect_ids(&play_view_p1.state, &mut p1_visible_ids);
        for card in &p2_hand {
            assert!(
                !p1_visible_ids.contains(&card.id),
                "p2's private card {} leaked to p1",
                card.id
            );
        }

        // Concurrent draw_from_circle race: both p1 and p2 try to pick the exact same circle card!
        let target_circle_id = play_view_p1.state["circle"][0]["id"].as_u64().unwrap() as CardId;
        restored
            .apply_action(
                "p1".into(),
                None,
                json!({ "action": "draw_from_circle", "card_id": target_circle_id }),
            )
            .unwrap();
        assert!(matches!(
            restored.apply_action(
                "p2".into(),
                None,
                json!({ "action": "draw_from_circle", "card_id": target_circle_id }),
            ),
            Err(ActionError::IllegalMove(_))
        ));

        // p1 plays a 2-card meld, plays 1 card to center, p2 claims center, p1 discards.
        restored
            .apply_action(
                "p1".into(),
                None,
                json!({
                    "action": "play_meld",
                    "card_ids": [p1_hand[0].id, p1_hand[1].id],
                    "shared": true
                }),
            )
            .unwrap();
        restored
            .apply_action(
                "p1".into(),
                None,
                json!({ "action": "play_to_center", "card_id": p1_hand[2].id }),
            )
            .unwrap();
        restored
            .apply_action("p2".into(), None, json!({ "action": "claim_center" }))
            .unwrap();
        restored
            .apply_action(
                "p1".into(),
                None,
                json!({ "action": "discard", "card_id": p1_hand[3].id }),
            )
            .unwrap();

        // Snapshot mid-Play and restore cleanly!
        let play_snap = restored.snapshot();
        let mut restored_play = restore(play_snap).unwrap();

        // End round with explicit family scores (`Play -> RoundSummary`).
        restored_play
            .apply_action(
                "p1".into(),
                None,
                json!({
                    "action": "end_round",
                    "round_scores": { "p1": 15, "p2": 10, "p3": -5, "p4": 8 }
                }),
            )
            .unwrap();
        let summary_view = restored_play.view_for(Some("p1".into()));
        assert_eq!(summary_view.phase, "round_summary");
        assert_eq!(summary_view.scores["p1"], 15);
        assert_eq!(summary_view.scores["p3"], -5);

        // Next wash collects ALL 216 cards face-down back into the green circle (`RoundSummary -> Wash`).
        restored_play
            .apply_action("p3".into(), None, json!({ "action": "next_wash" }))
            .unwrap();
        let next_wash_view = restored_play.view_for(Some("p2".into()));
        assert_eq!(next_wash_view.phase, "wash");
        assert_eq!(next_wash_view.state["round"], json!(2));
        assert_eq!(next_wash_view.state["circle_count"], json!(216));
        assert_eq!(next_wash_view.state["wash_energy"], json!(0));
        assert_eq!(next_wash_view.scores["p1"], 15);

        // Zero faces leak on Round 2 wash too!
        let round2_serialized = serde_json::to_string(&next_wash_view).unwrap().to_lowercase();
        assert!(!round2_serialized.contains("\"face\""));
        assert!(!round2_serialized.contains("\"suit\""));

        // Final snapshot passes full 216-card conservation check on restore.
        let final_snap = restored_play.snapshot();
        restore(final_snap).unwrap();
    }

    #[test]
    fn quick_wash_direct_circle_pick_and_auto_round_end_on_empty_hand() {
        let rules = RollingGreenRules {
            hand_size: 2,
            ..RollingGreenRules::default()
        };
        let mut engine = RollingGreenEngine::new_with_seed(seats(2), rules, 9001).unwrap();

        // Quick wash reaches target energy while keeping all 216 cards face-down inside the circle.
        engine
            .apply_action("p1".into(), None, json!({ "action": "quick_wash" }))
            .unwrap();
        assert!(engine.wash_energy >= 100);
        engine.verify_invariants().unwrap();

        // Direct draw_from_circle during Wash transitions straight to Play!
        let pick_id = engine.circle[0].card.id;
        engine
            .apply_action(
                "p1".into(),
                None,
                json!({ "action": "draw_from_circle", "card_id": pick_id }),
            )
            .unwrap();
        assert_eq!(engine.phase, RollingGreenPhase::Play);
        assert_eq!(engine.players[0].hand.len(), 1);
        assert_eq!(engine.players[0].hand[0].id, pick_id);

        // Playing/discarding that last card empties p1's hand and auto-ends the round!
        engine
            .apply_action(
                "p1".into(),
                None,
                json!({ "action": "discard", "card_id": pick_id }),
            )
            .unwrap();
        assert_eq!(engine.phase, RollingGreenPhase::RoundSummary);
        assert_eq!(
            engine
                .last_round_summary
                .as_ref()
                .unwrap()
                .went_out_seat
                .as_deref(),
            Some("p1")
        );
        engine.verify_invariants().unwrap();
    }

    #[test]
    fn validates_rules_bounds_and_rejects_bad_push_vectors() {
        assert!(create(seats(4), json!({ "deck_count": 3 })).is_err());
        assert!(create(seats(4), json!({ "deck_count": 9 })).is_err());
        assert!(create(seats(1), default_rules()).is_err());
        assert!(create(seats(9), default_rules()).is_err());

        let mut engine = create(seats(2), default_rules()).unwrap();
        assert!(matches!(
            engine.apply_action(
                "p1".into(),
                None,
                json!({ "action": "push_wash", "x": 0.0, "y": 0.0, "dx": 0.0, "dy": 0.0, "radius": 0.4 })
            ),
            Err(ActionError::InvalidPayload(_))
        ));
        assert!(matches!(
            engine.apply_action(
                "p1".into(),
                None,
                json!({ "action": "push_wash", "x": 0.0, "y": 0.0, "dx": 0.2, "dy": 0.2, "radius": -0.1 })
            ),
            Err(ActionError::InvalidPayload(_))
        ));
        assert!(matches!(
            engine.apply_action("outsider".into(), None, json!({ "action": "quick_wash" })),
            Err(ActionError::Unauthorized(_))
        ));
    }

    #[test]
    fn eight_deck_eight_player_heavy_wash_stays_bounded_and_preserves_untouched_cards() {
        let rules = RollingGreenRules {
            deck_count: 8,
            include_jokers: true,
            hand_size: 7,
            wash_energy_target: 200,
            turn_based_play: false,
            target_score: Some(25),
        };
        let mut engine = RollingGreenEngine::new_with_seed(seats(8), rules, 31415).unwrap();
        assert_eq!(engine.circle.len(), 432);

        // 40 vigorous simultaneous pushes from all 8 seats in all directions, including rim-hitting pushes.
        for step in 0..40usize {
            let seat = format!("p{}", (step % 8) + 1);
            let angle = (step as f32) * 0.73;
            let x = 0.7 * angle.cos();
            let y = 0.7 * angle.sin();
            let dx = 1.5 * (angle + 0.4).cos();
            let dy = 1.5 * (angle + 0.4).sin();
            engine
                .apply_action(
                    seat,
                    Some(0),
                    json!({
                        "action": "push_wash",
                        "x": x,
                        "y": y,
                        "dx": dx,
                        "dy": dy,
                        "radius": 0.65
                    }),
                )
                .unwrap();
        }
        engine.verify_invariants().unwrap();

        // Deal 7 cards to each of the 8 players (56 dealt, 376 untouched in circle).
        engine
            .apply_action("p1".into(), None, json!({ "action": "start_deal" }))
            .unwrap();
        assert_eq!(engine.circle.len(), 432 - 56);
        let untouched_poses: BTreeMap<CardId, (f32, f32, f32)> = engine
            .circle
            .iter()
            .map(|wc| (wc.card.id, (wc.x, wc.y, wc.angle)))
            .collect();

        // Discard and draw back from discard pile.
        let discarded_id = engine.players[0].hand[0].id;
        engine
            .apply_action(
                "p1".into(),
                None,
                json!({ "action": "discard", "card_id": discarded_id }),
            )
            .unwrap();
        engine
            .apply_action("p2".into(), None, json!({ "action": "draw_from_discard" }))
            .unwrap();
        assert!(engine.players[1].hand.iter().any(|c| c.id == discarded_id));
        engine.verify_invariants().unwrap();

        // End round below target_score -> next_wash preserves untouched circle card poses!
        engine
            .apply_action(
                "p1".into(),
                None,
                json!({ "action": "end_round", "round_scores": { "p1": 10 } }),
            )
            .unwrap();
        assert!(!engine.is_finished());
        engine
            .apply_action("p1".into(), None, json!({ "action": "next_wash" }))
            .unwrap();
        assert_eq!(engine.circle.len(), 432);
        for (cid, expected_pose) in untouched_poses {
            let wc = engine.circle.iter().find(|w| w.card.id == cid).unwrap();
            assert_eq!((wc.x, wc.y, wc.angle), expected_pose);
        }
        engine.verify_invariants().unwrap();

        // Round 2 reaches target_score = 25 and finishes cleanly.
        engine
            .apply_action("p1".into(), None, json!({ "action": "start_deal" }))
            .unwrap();
        let res = engine
            .apply_action(
                "p1".into(),
                None,
                json!({ "action": "end_round", "round_scores": { "p1": 15 } }),
            )
            .unwrap();
        assert!(res.finished);
        assert_eq!(res.final_scores.unwrap()["p1"], 25);
        assert!(matches!(
            engine.apply_action("p1".into(), None, json!({ "action": "next_wash" })),
            Err(ActionError::GameOver(_))
        ));
    }

    #[test]
    fn turn_based_play_option_and_manual_finish_session() {
        let rules = RollingGreenRules {
            turn_based_play: true,
            ..RollingGreenRules::default()
        };
        let mut engine = RollingGreenEngine::new_with_seed(seats(2), rules, 55).unwrap();
        engine
            .apply_action("p1".into(), None, json!({ "action": "start_deal" }))
            .unwrap();

        // Round 1 starts on p1's turn; p2 cannot discard out of turn when turn_based_play is true.
        let p2_card = engine.players[1].hand[0].id;
        assert!(matches!(
            engine.apply_action(
                "p2".into(),
                None,
                json!({ "action": "discard", "card_id": p2_card })
            ),
            Err(ActionError::NotYourTurn(_))
        ));

        // p1 discards -> advances turn to p2.
        let p1_card = engine.players[0].hand[0].id;
        engine
            .apply_action(
                "p1".into(),
                None,
                json!({ "action": "discard", "card_id": p1_card }),
            )
            .unwrap();
        engine
            .apply_action(
                "p2".into(),
                None,
                json!({ "action": "discard", "card_id": p2_card }),
            )
            .unwrap();

        // End round with default auto-scoring and wrap up session manually.
        engine
            .apply_action("p1".into(), None, json!({ "action": "end_round" }))
            .unwrap();
        let res = engine
            .apply_action("p2".into(), None, json!({ "action": "finish_session" }))
            .unwrap();
        assert!(res.finished);
        assert!(res.final_scores.is_some());
        engine.verify_invariants().unwrap();
    }
}
