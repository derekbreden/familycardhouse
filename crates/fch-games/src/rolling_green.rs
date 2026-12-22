//! Authoritative Rolling Green Shuffle engine (2–8 players, 4–8 decks, 11 hands: Threes to Kings).
//!
//! Built directly around the family's open circular wash ring:
//! - Four or more decks lie face down in a rough ring around an open middle.
//! - Between hands, laid-down groups and remaining cards return near their seats with no invisible
//!   reshuffle; players push the face-down cards around together before the dealer draws from nearby.
//! - The ring stays open throughout play. Players can draw the top face-up discard or touch any
//!   specific face-down back in the ring (near their chair or reaching across).
//! - Eleven hands progress from Threes (3 cards dealt, 3s wild) through Kings (13 cards dealt,
//!   Kings wild), with Jokers always wild when enabled.
//! - Turn flow: at the start of a turn (before drawing), lay down 0+ groups of 3+ of one rank or
//!   3+ consecutive cards of one suit (Ace runs low only: A-2-3). Emptying your hand before drawing
//!   lets you knock; by default (`draw_on_knock: false`) the knocker is done and the face-up card
//!   stays untouched. Everyone else gets one last turn where they may lay down both before and
//!   after drawing (keeping one card to discard).
//! - Scoring counts only cards left in hand: Ace = 1, 2–10 = face value, J/Q/K = 10, wilds = 50
//!   (wild checked first). Queens double the hand's penalty; Kings triple it. Lowest total wins.

use std::collections::{BTreeMap, HashSet};
use std::f32::consts::{FRAC_PI_2, PI, TAU};

use fch_core::{
    ActionError, ActionResult, Card, CardId, DeckSpec, GameEngine, GameKind, Rank, SeatId,
    SeatView,
};
use rand::rngs::StdRng;
use rand::{Rng, SeedableRng};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

pub const ARENA_RADIUS: f32 = 1.0;
pub const MIN_ROUND_RANK: u8 = 3;
pub const MAX_ROUND_RANK: u8 = 13;
const MIN_RING_RADIUS: f32 = 0.84;
const MAX_RING_RADIUS: f32 = 1.16;
const MAX_ANGULAR_PUSH: f32 = 0.55;

fn default_deck_count() -> u8 {
    4
}
fn default_include_jokers() -> bool {
    true
}
fn default_push_radius() -> f32 {
    0.58
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct RollingGreenRules {
    /// Number of standard decks washed together into the open ring (4..=8).
    #[serde(default = "default_deck_count")]
    pub deck_count: u8,
    /// Whether each deck includes two wild Jokers (54 vs 52 cards per deck).
    #[serde(default = "default_include_jokers")]
    pub include_jokers: bool,
    /// After laying down the last group and knocking:
    /// - `false` (default, "You're done"): turn ends immediately and the top card stays untouched.
    /// - `true` ("Draw and discard"): knocker draws one card and discards it face up.
    #[serde(default)]
    pub draw_on_knock: bool,
    /// Optional deterministic seed (redacted from public house rules and seat views).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub seed: Option<u64>,
}

impl Default for RollingGreenRules {
    fn default() -> Self {
        Self {
            deck_count: default_deck_count(),
            include_jokers: default_include_jokers(),
            draw_on_knock: false,
            seed: None,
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

    pub fn public_rules(&self) -> Self {
        Self {
            deck_count: self.deck_count,
            include_jokers: self.include_jokers,
            draw_on_knock: self.draw_on_knock,
            seed: None,
        }
    }

    fn validate(&self, seat_count: usize) -> Result<(), ActionError> {
        if !(4..=8).contains(&self.deck_count) {
            return Err(ActionError::InvalidPayload(
                "deck_count must be between 4 and 8".into(),
            ));
        }
        let max_needed = seat_count * (MAX_ROUND_RANK as usize) + 1;
        if self.total_cards() < max_needed {
            return Err(ActionError::InvalidPayload(format!(
                "{} decks ({} cards) is not enough for {seat_count} players through Kings ({max_needed} cards needed)",
                self.deck_count,
                self.total_cards()
            )));
        }
        Ok(())
    }
}

pub fn round_name(round_rank: u8) -> &'static str {
    match round_rank {
        3 => "Threes",
        4 => "Fours",
        5 => "Fives",
        6 => "Sixes",
        7 => "Sevens",
        8 => "Eights",
        9 => "Nines",
        10 => "Tens",
        11 => "Jacks",
        12 => "Queens",
        13 => "Kings",
        _ => "Round",
    }
}

pub fn rank_number(rank: Rank) -> u8 {
    match rank {
        Rank::Ace => 1,
        Rank::Two => 2,
        Rank::Three => 3,
        Rank::Four => 4,
        Rank::Five => 5,
        Rank::Six => 6,
        Rank::Seven => 7,
        Rank::Eight => 8,
        Rank::Nine => 9,
        Rank::Ten => 10,
        Rank::Jack => 11,
        Rank::Queen => 12,
        Rank::King => 13,
    }
}

pub fn is_wild(card: Card, round_rank: u8) -> bool {
    card.joker().is_some() || card.rank().map(rank_number) == Some(round_rank)
}

pub fn card_penalty(card: Card, round_rank: u8) -> i32 {
    if is_wild(card, round_rank) {
        return 50;
    }
    match card.rank() {
        Some(rank) => rank_number(rank).min(10) as i32,
        None => 50,
    }
}

pub fn round_multiplier(round_rank: u8) -> i32 {
    match round_rank {
        12 => 2,
        13 => 3,
        _ => 1,
    }
}

pub fn hand_penalty(hand: &[Card], round_rank: u8) -> i32 {
    let base: i32 = hand.iter().map(|&c| card_penalty(c, round_rank)).sum();
    base * round_multiplier(round_rank)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MeldKind {
    Set,
    Run,
}

/// Validates a 3+ card group (set of one rank, or straight flush in one suit with Ace low only).
/// Returns canonical display order when valid.
pub fn validate_group(cards: &[Card], round_rank: u8) -> Option<(MeldKind, Vec<Card>)> {
    if cards.len() < 3 {
        return None;
    }
    let mut seen_ids = HashSet::with_capacity(cards.len());
    for c in cards {
        if !seen_ids.insert(c.id) {
            return None;
        }
    }

    let fixed: Vec<Card> = cards.iter().copied().filter(|&c| !is_wild(c, round_rank)).collect();
    let mut wilds: Vec<Card> = cards.iter().copied().filter(|&c| is_wild(c, round_rank)).collect();

    // 1. Set: 3 or more of one rank (repeated suits allowed across decks; all-wild also legal).
    if fixed.is_empty() || fixed.iter().all(|c| c.rank() == fixed[0].rank()) {
        return Some((MeldKind::Set, cards.to_vec()));
    }

    // 2. Straight flush (run in one suit), Ace runs low only (A=1 through K=13).
    if cards.len() > 13 {
        return None;
    }
    let suit = fixed[0].suit()?;
    if !fixed.iter().all(|c| c.suit() == Some(suit)) {
        return None;
    }

    let mut by_rank: BTreeMap<u8, Card> = BTreeMap::new();
    for c in &fixed {
        let num = rank_number(c.rank()?);
        if by_rank.insert(num, *c).is_some() {
            // Duplicate natural rank cannot sit in a single straight flush.
            return None;
        }
    }
    let lo = *by_rank.keys().next()?;
    let hi = *by_rank.keys().next_back()?;
    if usize::from(hi - lo) >= cards.len() {
        return None;
    }

    let start = lo.min(14u8.saturating_sub(cards.len() as u8));
    let mut ordered = Vec::with_capacity(cards.len());
    for offset in 0..(cards.len() as u8) {
        let slot = start + offset;
        if let Some(natural) = by_rank.remove(&slot) {
            ordered.push(natural);
        } else if !wilds.is_empty() {
            ordered.push(wilds.remove(0));
        } else {
            return None;
        }
    }
    Some((MeldKind::Run, ordered))
}

fn is_ace_high_run_attempt(cards: &[Card], round_rank: u8) -> bool {
    if cards.len() < 3 {
        return false;
    }
    let fixed: Vec<Card> = cards.iter().copied().filter(|&c| !is_wild(c, round_rank)).collect();
    if fixed.len() < 2 {
        return false;
    }
    let Some(suit) = fixed[0].suit() else {
        return false;
    };
    if !fixed.iter().all(|c| c.suit() == Some(suit)) {
        return false;
    }
    let has_ace = fixed.iter().any(|c| c.rank() == Some(Rank::Ace));
    let has_king = fixed.iter().any(|c| c.rank() == Some(Rank::King));
    has_ace && has_king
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

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TurnStage {
    Wash,
    Open,
    Knock,
    Draw,
    Discard,
    Score,
}

impl TurnStage {
    fn as_str(self) -> &'static str {
        match self {
            Self::Wash => "wash",
            Self::Open => "open",
            Self::Knock => "knock",
            Self::Draw => "draw",
            Self::Discard => "discard",
            Self::Score => "score",
        }
    }
}

/// Authoritative face-down card lying in the open circular green felt ring.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct WashCard {
    pub card: Card,
    pub ring_angle: f32,
    pub ring_radius: f32,
    pub tilt: f32,
    pub z_order: u64,
}

impl WashCard {
    fn to_cartesian(&self) -> (f32, f32) {
        let r_norm = (self.ring_radius / MAX_RING_RADIUS) * 0.92;
        (r_norm * self.ring_angle.cos(), r_norm * self.ring_angle.sin())
    }
}

/// Public view of a face-down card in the ring: ZERO face, suit, rank, or joker fields!
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct CircleCardView {
    pub id: CardId,
    #[serde(default)]
    pub deck_index: u8,
    pub ring_angle: f32,
    pub ring_radius: f32,
    pub tilt: f32,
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
    pub kind: MeldKind,
    #[serde(default)]
    pub shared: bool,
    pub cards: Vec<Card>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct LastTableAction {
    pub seq: u64,
    pub seat_id: SeatId,
    pub kind: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub count: Option<usize>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub card: Option<Card>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub deck_index: Option<u8>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub from_angle: Option<f32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub from_radius: Option<f32>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct PlayerSeatState {
    pub seat_id: SeatId,
    pub hand: Vec<Card>,
    pub wash_pushes: u32,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct RoundScoreSummary {
    pub round: u32,
    pub round_rank: u8,
    pub round_name: String,
    pub multiplier: i32,
    pub knocked_by: Option<SeatId>,
    pub ended_by: SeatId,
    pub went_out_seat: Option<SeatId>,
    pub round_scores: BTreeMap<SeatId, i32>,
    pub cumulative_scores: BTreeMap<SeatId, i32>,
}

#[derive(Debug, Deserialize)]
#[serde(tag = "action", rename_all = "snake_case")]
enum RollingGreenAction {
    PushWash {
        #[serde(default)]
        angle: Option<f32>,
        #[serde(default)]
        delta_angle: Option<f32>,
        #[serde(default)]
        delta_radius: Option<f32>,
        #[serde(default)]
        x: Option<f32>,
        #[serde(default)]
        y: Option<f32>,
        #[serde(default)]
        dx: Option<f32>,
        #[serde(default)]
        dy: Option<f32>,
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
    #[serde(alias = "play_meld")]
    LayDown {
        card_ids: Vec<CardId>,
    },
    Knock,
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
    round_rank: u8,
    phase: RollingGreenPhase,
    turn_stage: TurnStage,
    finished: bool,
    rng_seed: u64,
    rng_step: u64,
    next_z_order: u64,
    next_meld_id: u64,
    dealer_index: usize,
    turn_index: usize,
    knocker: Option<usize>,
    drawn_card_id: Option<CardId>,
    passed_seats: Vec<SeatId>,
    blended: bool,
    wash_energy: u32,
    scores: BTreeMap<SeatId, i32>,
    circle: Vec<WashCard>,
    players: Vec<PlayerSeatState>,
    melds: Vec<TableMeld>,
    discard_pile: Vec<Card>,
    last_round_summary: Option<RoundScoreSummary>,
    #[serde(default)]
    round_history: Vec<RoundScoreSummary>,
    #[serde(default)]
    last_wash_push: Option<WashPushResidue>,
    #[serde(default)]
    last_action: Option<LastTableAction>,
    last_event: String,
}

impl RollingGreenEngine {
    pub fn new(seats: Vec<SeatId>, rules: RollingGreenRules) -> Result<Self, ActionError> {
        let seed = rules.seed.unwrap_or_else(|| rand::rng().random());
        Self::new_with_seed(seats, rules, seed)
    }

    pub fn new_with_seed(
        seats: Vec<SeatId>,
        rules: RollingGreenRules,
        seed: u64,
    ) -> Result<Self, ActionError> {
        validate_seats(&seats)?;
        rules.validate(seats.len())?;

        let seat_count = seats.len();
        let scores: BTreeMap<SeatId, i32> = seats.iter().map(|s| (s.clone(), 0)).collect();
        let players: Vec<PlayerSeatState> = seats
            .iter()
            .map(|s| PlayerSeatState {
                seat_id: s.clone(),
                hand: Vec::new(),
                wash_pushes: 0,
            })
            .collect();

        // Start dealer at the last chair so seat 0 goes first clockwise on Threes.
        let dealer_index = seat_count - 1;
        let mut engine = Self {
            rules: rules.public_rules(),
            seats,
            version: 0,
            round: 1,
            round_rank: MIN_ROUND_RANK,
            phase: RollingGreenPhase::Wash,
            turn_stage: TurnStage::Wash,
            finished: false,
            rng_seed: seed,
            rng_step: 0,
            next_z_order: 0,
            next_meld_id: 1,
            dealer_index,
            turn_index: 0,
            knocker: None,
            drawn_card_id: None,
            passed_seats: Vec::new(),
            blended: false,
            wash_energy: 0,
            scores,
            circle: Vec::with_capacity(rules.total_cards()),
            players,
            melds: Vec::new(),
            discard_pile: Vec::new(),
            last_round_summary: None,
            round_history: Vec::new(),
            last_wash_push: None,
            last_action: None,
            last_event: format!(
                "Threes · {} cards face down in the ring. Push the cards around, then deal 3 each.",
                rules.total_cards()
            ),
        };

        let mut rng = engine.next_rng();
        let deck = DeckSpec {
            deck_count: engine.rules.deck_count,
            include_jokers: engine.rules.include_jokers,
        }
        .build_shuffled(&mut rng);

        for (i, card) in deck.into_iter().enumerate() {
            let a = normalize_angle(((i as f32) * 0.618_034 + 0.02 * rng.random::<f32>()) * TAU);
            let r = 0.86 + 0.28 * rng.random::<f32>();
            let tilt = normalize_angle(a + 0.45 + rng.random::<f32>() * 1.6);
            engine.next_z_order += 1;
            engine.circle.push(WashCard {
                card,
                ring_angle: a,
                ring_radius: r,
                tilt,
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

    fn seat_bearing(&self, seat_idx: usize) -> f32 {
        seat_bearing(seat_idx, self.seats.len())
    }

    fn is_last_turn(&self, seat_idx: usize) -> bool {
        self.knocker.is_some_and(|k| k != seat_idx)
    }

    fn check_active_turn(&self, seat_idx: usize) -> Result<(), ActionError> {
        if self.phase != RollingGreenPhase::Play {
            return Err(ActionError::IllegalMove(
                "that action is only allowed during play".into(),
            ));
        }
        if seat_idx != self.turn_index {
            return Err(ActionError::NotYourTurn(format!(
                "waiting for {} to act",
                self.seats[self.turn_index]
            )));
        }
        Ok(())
    }

    fn apply_ring_wave(&mut self, a: f32, da: f32, dr: f32, radius: f32) -> (u32, f32) {
        let clamped_da = da.clamp(-MAX_ANGULAR_PUSH, MAX_ANGULAR_PUSH);
        let eff_radius = radius.clamp(0.18, PI);
        let mut moved_cards = 0u32;
        let mut total_disp = 0.0f32;

        for wc in &mut self.circle {
            let dist = normalize_angle(wc.ring_angle - a).abs();
            if dist >= eff_radius {
                continue;
            }
            let w = 1.0 - dist / eff_radius;
            let cid = wc.card.id as f32;
            let old_a = wc.ring_angle;
            let old_r = wc.ring_radius;

            wc.ring_angle = normalize_angle(wc.ring_angle + clamped_da * w * (1.0 + 0.19 * cid.sin()));
            wc.ring_radius = (wc.ring_radius
                + (dr * 0.24 + 0.05 * (cid * 1.25 + clamped_da).sin()) * w)
                .clamp(MIN_RING_RADIUS, MAX_RING_RADIUS);
            wc.tilt = normalize_angle(wc.tilt + clamped_da * w * 2.0 + 0.18 * cid.cos() * w);
            self.next_z_order += 1;
            wc.z_order = self.next_z_order;

            moved_cards += 1;
            total_disp += normalize_angle(wc.ring_angle - old_a).abs() + (wc.ring_radius - old_r).abs();
        }

        if moved_cards > 0 {
            self.circle.sort_by_key(|wc| wc.z_order);
            self.blended = true;
            let gain = (total_disp * 8.0).ceil().max(1.0) as u32;
            self.wash_energy = self.wash_energy.saturating_add(gain);
        }
        (moved_cards, total_disp)
    }

    #[allow(clippy::too_many_arguments)]
    fn handle_push_wash(
        &mut self,
        seat_idx: usize,
        angle: Option<f32>,
        delta_angle: Option<f32>,
        delta_radius: Option<f32>,
        x: Option<f32>,
        y: Option<f32>,
        dx: Option<f32>,
        dy: Option<f32>,
        radius: f32,
    ) -> Result<String, ActionError> {
        if self.phase != RollingGreenPhase::Wash {
            return Err(ActionError::IllegalMove(
                "push_wash is only allowed during the wash phase".into(),
            ));
        }
        if !radius.is_finite() || radius <= 0.0 {
            return Err(ActionError::InvalidPayload(
                "push_wash radius must be a positive finite number".into(),
            ));
        }

        let (a, da, dr, eff_radius, res_x, res_y, res_dx, res_dy) =
            if let (Some(a), Some(da)) = (angle, delta_angle) {
                let dr = delta_radius.unwrap_or(0.0);
                if !a.is_finite() || !da.is_finite() || !dr.is_finite() {
                    return Err(ActionError::InvalidPayload(
                        "push_wash polar values must be finite".into(),
                    ));
                }
                if da.abs() <= 1e-6 && dr.abs() <= 1e-6 {
                    return Err(ActionError::InvalidPayload(
                        "push_wash delta must be non-zero".into(),
                    ));
                }
                let rx = a.cos() * 0.85;
                let ry = a.sin() * 0.85;
                let rdx = -a.sin() * da.clamp(-0.5, 0.5) * 0.5;
                let rdy = a.cos() * da.clamp(-0.5, 0.5) * 0.5;
                (normalize_angle(a), da, dr, radius.clamp(0.25, 1.5), rx, ry, rdx, rdy)
            } else if let (Some(x), Some(y), Some(dx), Some(dy)) = (x, y, dx, dy) {
                if !x.is_finite() || !y.is_finite() || !dx.is_finite() || !dy.is_finite() {
                    return Err(ActionError::InvalidPayload(
                        "push_wash coordinates must be finite".into(),
                    ));
                }
                if x.hypot(y) > ARENA_RADIUS * 2.0 {
                    return Err(ActionError::InvalidPayload(
                        "push_wash origin is outside the felt table".into(),
                    ));
                }
                if dx.hypot(dy) <= 1e-6 {
                    return Err(ActionError::InvalidPayload(
                        "push_wash vector (dx, dy) must be non-zero".into(),
                    ));
                }
                let r1 = x.hypot(y);
                let (a, da, dr) = if r1 < 0.08 {
                    let dir = dy.atan2(dx);
                    (dir, 0.42, 0.12)
                } else {
                    let a1 = y.atan2(x);
                    let a2 = (y + dy).atan2(x + dx);
                    let r2 = (x + dx).hypot(y + dy);
                    let mut da = normalize_angle(a2 - a1) * 1.8;
                    if da.abs() < 0.08 {
                        da = if dx >= 0.0 { 0.24 } else { -0.24 };
                    }
                    (a1, da, (r2 - r1) * 1.2)
                };
                (
                    a,
                    da,
                    dr,
                    (radius * 1.8).clamp(0.45, 1.5),
                    x,
                    y,
                    dx,
                    dy,
                )
            } else {
                return Err(ActionError::InvalidPayload(
                    "push_wash requires polar (angle, delta_angle) or Cartesian (x, y, dx, dy)"
                        .into(),
                ));
            };

        let (moved_cards, _) = self.apply_ring_wave(a, da, dr, eff_radius);
        self.players[seat_idx].wash_pushes = self.players[seat_idx].wash_pushes.saturating_add(1);
        let next_seq = self.version + 1;
        self.last_wash_push = Some(WashPushResidue {
            seat_id: self.seats[seat_idx].clone(),
            x: res_x,
            y: res_y,
            dx: res_dx,
            dy: res_dy,
            seq: next_seq,
        });
        self.last_action = Some(LastTableAction {
            seq: next_seq,
            seat_id: self.seats[seat_idx].clone(),
            kind: "wash".into(),
            count: Some(moved_cards as usize),
            card: None,
            deck_index: None,
            from_angle: Some(a),
            from_radius: None,
        });

        Ok(format!(
            "{} pushed {moved_cards} cards around the ring.",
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
        let base_angle: f32 = rng.random_range(-PI..PI);
        for step in 0..6 {
            let a = normalize_angle(base_angle + (step as f32) * (TAU / 6.0));
            let dir = if step % 2 == 0 { 0.44 } else { -0.38 };
            let dr = if step % 2 == 0 { 0.14 } else { -0.14 };
            self.apply_ring_wave(a, dir, dr, 0.95);
        }
        self.players[seat_idx].wash_pushes = self.players[seat_idx].wash_pushes.saturating_add(1);
        self.wash_energy = self.wash_energy.max(100);
        let next_seq = self.version + 1;
        self.last_action = Some(LastTableAction {
            seq: next_seq,
            seat_id: self.seats[seat_idx].clone(),
            kind: "wash".into(),
            count: Some(self.circle.len()),
            card: None,
            deck_index: None,
            from_angle: Some(base_angle),
            from_radius: None,
        });

        Ok(format!(
            "{} swirled the ring.",
            self.seats[seat_idx]
        ))
    }

    fn handle_start_deal(&mut self, seat_idx: usize) -> Result<String, ActionError> {
        if self.phase != RollingGreenPhase::Wash {
            return Err(ActionError::IllegalMove(
                "start_deal is only allowed during the wash phase".into(),
            ));
        }

        let hand_size = self.round_rank as usize;
        let needed = self.seats.len() * hand_size + 1;
        if self.circle.len() < needed {
            return Err(ActionError::IllegalMove(format!(
                "not enough cards in the ring to deal {needed} cards"
            )));
        }

        // Dealer takes cards from nearby in the ring, preferring top cards nearest their bearing.
        let dealer_bearing = self.seat_bearing(self.dealer_index);
        self.circle.sort_by_key(|wc| wc.z_order);
        let len_f = self.circle.len() as f32;
        let mut ranked: Vec<(f32, WashCard)> = self
            .circle
            .drain(..)
            .enumerate()
            .map(|(z_idx, wc)| {
                let dist = normalize_angle(wc.ring_angle - dealer_bearing).abs();
                let reach = (z_idx as f32) - dist * len_f * 0.26;
                (reach, wc)
            })
            .collect();
        ranked.sort_by(|a, b| a.0.total_cmp(&b.0));
        self.circle = ranked.into_iter().map(|(_, wc)| wc).collect();

        let seat_count = self.seats.len();
        for _ in 0..hand_size {
            for offset in 1..=seat_count {
                let target = (self.dealer_index + offset) % seat_count;
                let wc = self.circle.pop().expect("validated sufficient cards");
                self.players[target].hand.push(wc.card);
            }
        }
        let starter = self.circle.pop().expect("validated starter card").card;
        self.discard_pile.push(starter);

        // Restore remaining ring cards to visual z_order.
        self.circle.sort_by_key(|wc| wc.z_order);

        self.last_wash_push = None;
        self.knocker = None;
        self.drawn_card_id = None;
        self.passed_seats.clear();
        self.phase = RollingGreenPhase::Play;
        self.turn_stage = TurnStage::Open;
        self.turn_index = (self.dealer_index + 1) % seat_count;
        let next_seq = self.version + 1;
        self.last_action = Some(LastTableAction {
            seq: next_seq,
            seat_id: self.seats[seat_idx].clone(),
            kind: "deal".into(),
            count: Some(hand_size),
            card: Some(starter),
            deck_index: None,
            from_angle: None,
            from_radius: None,
        });

        Ok(format!(
            "{} · {} cards each. {} starts.",
            round_name(self.round_rank),
            hand_size,
            self.seats[self.turn_index]
        ))
    }

    fn recycle_buried_discards_into_ring(&mut self) {
        if self.discard_pile.len() <= 1 {
            return;
        }
        let top = self.discard_pile.pop().expect("len > 1");
        let buried: Vec<Card> = self.discard_pile.drain(..).collect();
        self.discard_pile.push(top);

        let mut rng = self.next_rng();
        let mut a = self.seat_bearing(self.dealer_index) + (rng.random::<f32>() - 0.5) * 1.1;
        for card in buried {
            a = normalize_angle(a + 0.041);
            let r = 0.92 + rng.random::<f32>() * 0.14;
            let tilt = normalize_angle(a + 1.2 + rng.random::<f32>() * 0.57);
            self.next_z_order += 1;
            self.circle.push(WashCard {
                card,
                ring_angle: a,
                ring_radius: r,
                tilt,
                z_order: self.next_z_order,
            });
        }
        self.circle.sort_by_key(|wc| wc.z_order);
    }

    fn handle_draw_from_circle(
        &mut self,
        seat_idx: usize,
        card_id: Option<CardId>,
    ) -> Result<String, ActionError> {
        self.check_active_turn(seat_idx)?;
        if !matches!(self.turn_stage, TurnStage::Open | TurnStage::Draw) {
            return Err(ActionError::IllegalMove(
                "you can only draw before discarding".into(),
            ));
        }

        if self.circle.is_empty() {
            self.recycle_buried_discards_into_ring();
        }
        if self.circle.is_empty() {
            return Err(ActionError::IllegalMove("the ring is empty".into()));
        }

        let pos = if let Some(target_id) = card_id {
            self.circle
                .iter()
                .position(|wc| wc.card.id == target_id)
                .ok_or_else(|| {
                    ActionError::IllegalMove(format!(
                        "card {target_id} is no longer in the ring"
                    ))
                })?
        } else {
            let my_bearing = self.seat_bearing(seat_idx);
            self.circle
                .iter()
                .enumerate()
                .min_by(|(_, a), (_, b)| {
                    let da = normalize_angle(a.ring_angle - my_bearing).abs();
                    let db = normalize_angle(b.ring_angle - my_bearing).abs();
                    da.total_cmp(&db).then_with(|| b.z_order.cmp(&a.z_order))
                })
                .map(|(i, _)| i)
                .expect("non-empty ring")
        };

        let wc = self.circle.remove(pos);
        let deck_index = wc.card.deck_index;
        let drawn_id = wc.card.id;
        self.players[seat_idx].hand.push(wc.card);
        self.drawn_card_id = Some(drawn_id);
        self.turn_stage = TurnStage::Discard;

        let next_seq = self.version + 1;
        self.last_action = Some(LastTableAction {
            seq: next_seq,
            seat_id: self.seats[seat_idx].clone(),
            kind: "draw_ring".into(),
            count: None,
            card: None,
            deck_index: Some(deck_index),
            from_angle: Some(wc.ring_angle),
            from_radius: Some(wc.ring_radius),
        });

        Ok(format!("{} draws from the ring.", self.seats[seat_idx]))
    }

    fn handle_draw_from_discard(&mut self, seat_idx: usize) -> Result<String, ActionError> {
        self.check_active_turn(seat_idx)?;
        if !matches!(self.turn_stage, TurnStage::Open | TurnStage::Draw) {
            return Err(ActionError::IllegalMove(
                "you can only draw before discarding".into(),
            ));
        }

        let card = self
            .discard_pile
            .pop()
            .ok_or_else(|| ActionError::IllegalMove("no card on top of the middle pile".into()))?;
        let label = card.short_label();
        self.players[seat_idx].hand.push(card);
        self.drawn_card_id = Some(card.id);
        self.turn_stage = TurnStage::Discard;

        let next_seq = self.version + 1;
        self.last_action = Some(LastTableAction {
            seq: next_seq,
            seat_id: self.seats[seat_idx].clone(),
            kind: "draw_discard".into(),
            count: None,
            card: Some(card),
            deck_index: Some(card.deck_index),
            from_angle: None,
            from_radius: None,
        });

        Ok(format!("{} takes {label}.", self.seats[seat_idx]))
    }

    fn handle_lay_down(
        &mut self,
        seat_idx: usize,
        card_ids: Vec<CardId>,
    ) -> Result<String, ActionError> {
        self.check_active_turn(seat_idx)?;
        let can_lay = self.turn_stage == TurnStage::Open
            || (self.turn_stage == TurnStage::Discard && self.is_last_turn(seat_idx));
        if !can_lay {
            return Err(ActionError::IllegalMove(
                "groups can be laid down before drawing, or after drawing on your last turn".into(),
            ));
        }
        if card_ids.len() < 3 {
            return Err(ActionError::InvalidPayload(
                "Select three or more cards to lay down a group.".into(),
            ));
        }

        let mut uniq = HashSet::with_capacity(card_ids.len());
        let mut selected = Vec::with_capacity(card_ids.len());
        for &cid in &card_ids {
            if !uniq.insert(cid) {
                return Err(ActionError::InvalidPayload(format!(
                    "duplicate card_id {cid} in lay_down"
                )));
            }
            let card = self.players[seat_idx]
                .hand
                .iter()
                .copied()
                .find(|c| c.id == cid)
                .ok_or_else(|| {
                    ActionError::IllegalMove(format!(
                        "card {cid} is not in {}'s hand",
                        self.seats[seat_idx]
                    ))
                })?;
            selected.push(card);
        }

        if self.turn_stage == TurnStage::Discard
            && selected.len() >= self.players[seat_idx].hand.len()
        {
            return Err(ActionError::IllegalMove(
                "Keep one card to discard.".into(),
            ));
        }

        let Some((kind, ordered)) = validate_group(&selected, self.round_rank) else {
            if is_ace_high_run_attempt(&selected, self.round_rank) {
                return Err(ActionError::IllegalMove(
                    "The ace goes before the two.".into(),
                ));
            }
            return Err(ActionError::IllegalMove(
                "Same rank or a run in one suit.".into(),
            ));
        };

        self.players[seat_idx]
            .hand
            .retain(|c| !uniq.contains(&c.id));
        if let Some(drawn) = self.drawn_card_id
            && uniq.contains(&drawn)
        {
            self.drawn_card_id = None;
        }

        let meld_id = self.next_meld_id;
        self.next_meld_id += 1;
        let count = ordered.len();
        self.melds.push(TableMeld {
            id: meld_id,
            owner_seat: self.seats[seat_idx].clone(),
            kind,
            shared: false,
            cards: ordered,
        });

        if self.players[seat_idx].hand.is_empty() && self.knocker.is_none() {
            self.turn_stage = TurnStage::Knock;
        }

        let next_seq = self.version + 1;
        self.last_action = Some(LastTableAction {
            seq: next_seq,
            seat_id: self.seats[seat_idx].clone(),
            kind: "lay_down".into(),
            count: Some(count),
            card: None,
            deck_index: None,
            from_angle: None,
            from_radius: None,
        });

        Ok(format!(
            "{} lays down {count}.",
            self.seats[seat_idx]
        ))
    }

    fn handle_knock(&mut self, seat_idx: usize) -> Result<String, ActionError> {
        self.check_active_turn(seat_idx)?;
        if self.turn_stage != TurnStage::Knock {
            return Err(ActionError::IllegalMove(
                "you can knock only after laying down your last cards before drawing".into(),
            ));
        }

        self.knocker = Some(seat_idx);
        let seat_name = self.seats[seat_idx].clone();
        let next_seq = self.version + 1;
        self.last_action = Some(LastTableAction {
            seq: next_seq,
            seat_id: seat_name.clone(),
            kind: "knock".into(),
            count: None,
            card: None,
            deck_index: None,
            from_angle: None,
            from_radius: None,
        });

        if self.rules.draw_on_knock {
            self.turn_stage = TurnStage::Draw;
            Ok(format!("{seat_name} knocks. Draw once, then discard."))
        } else {
            self.advance_turn(seat_idx);
            Ok(format!("{seat_name} knocks."))
        }
    }

    fn handle_discard(&mut self, seat_idx: usize, card_id: CardId) -> Result<String, ActionError> {
        self.check_active_turn(seat_idx)?;
        if self.turn_stage != TurnStage::Discard {
            return Err(ActionError::IllegalMove(
                "draw a card before discarding".into(),
            ));
        }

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
        let seat_name = self.seats[seat_idx].clone();
        self.discard_pile.push(card);
        self.drawn_card_id = None;

        if self.is_last_turn(seat_idx) && !self.passed_seats.contains(&seat_name) {
            self.passed_seats.push(seat_name.clone());
        }

        let next_seq = self.version + 1;
        self.last_action = Some(LastTableAction {
            seq: next_seq,
            seat_id: seat_name.clone(),
            kind: "discard".into(),
            count: None,
            card: Some(card),
            deck_index: Some(card.deck_index),
            from_angle: None,
            from_radius: None,
        });

        self.advance_turn(seat_idx);
        Ok(format!("{seat_name} discards {label}."))
    }

    fn advance_turn(&mut self, ended_by_idx: usize) {
        self.turn_index = (self.turn_index + 1) % self.seats.len();
        if Some(self.turn_index) == self.knocker {
            self.score_round(ended_by_idx, None);
        } else {
            self.turn_stage = TurnStage::Open;
        }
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
        self.score_round(seat_idx, round_scores);
        Ok(format!(
            "{} scored.",
            round_name(self.round_rank)
        ))
    }

    fn score_round(
        &mut self,
        ended_by_idx: usize,
        explicit_scores: Option<BTreeMap<SeatId, i32>>,
    ) {
        let ended_by = self.seats[ended_by_idx].clone();
        let knocked_by = self.knocker.map(|i| self.seats[i].clone());
        let mut round_scores: BTreeMap<SeatId, i32> = BTreeMap::new();

        if let Some(provided) = explicit_scores {
            for seat in &self.seats {
                round_scores.insert(seat.clone(), provided.get(seat).copied().unwrap_or(0));
            }
        } else {
            for player in &self.players {
                let pts = hand_penalty(&player.hand, self.round_rank);
                round_scores.insert(player.seat_id.clone(), pts);
            }
        }

        for (seat, delta) in &round_scores {
            *self.scores.entry(seat.clone()).or_insert(0) += *delta;
        }

        let went_out_seat = knocked_by.clone().or_else(|| {
            self.players
                .iter()
                .find(|p| p.hand.is_empty())
                .map(|p| p.seat_id.clone())
        });

        let summary = RoundScoreSummary {
            round: self.round,
            round_rank: self.round_rank,
            round_name: round_name(self.round_rank).to_string(),
            multiplier: round_multiplier(self.round_rank),
            knocked_by,
            ended_by,
            went_out_seat,
            round_scores,
            cumulative_scores: self.scores.clone(),
        };
        self.round_history.push(summary.clone());
        self.last_round_summary = Some(summary);
        self.phase = RollingGreenPhase::RoundSummary;
        self.turn_stage = TurnStage::Score;
        self.drawn_card_id = None;

        if self.round_rank >= MAX_ROUND_RANK {
            self.finished = true;
        }
    }

    fn return_pile_near(&mut self, pile: Vec<Card>, seat_idx: usize, rng: &mut StdRng) {
        if pile.is_empty() {
            return;
        }
        let mut a = self.seat_bearing(seat_idx) + (rng.random::<f32>() - 0.5) * 1.1;
        for card in pile {
            a = normalize_angle(a + 0.041);
            let r = 0.92 + rng.random::<f32>() * 0.14;
            let tilt = normalize_angle(a + 1.2 + rng.random::<f32>() * 0.57);
            self.next_z_order += 1;
            self.circle.push(WashCard {
                card,
                ring_angle: a,
                ring_radius: r,
                tilt,
                z_order: self.next_z_order,
            });
        }
    }

    fn handle_next_wash(&mut self, seat_idx: usize) -> Result<String, ActionError> {
        if self.phase != RollingGreenPhase::RoundSummary {
            return Err(ActionError::IllegalMove(
                "next_wash is only allowed from round summary".into(),
            ));
        }
        if self.round_rank >= MAX_ROUND_RANK {
            return Err(ActionError::GameOver(
                "Kings was the final hand of this game".into(),
            ));
        }

        // Physical return: each seat's leftover hand and laid-down groups go back near their chair;
        // the middle discard returns near the dealer. Zero invisible reshuffle!
        let mut rng = self.next_rng();
        let seat_count = self.seats.len();
        let hands: Vec<Vec<Card>> = self
            .players
            .iter_mut()
            .map(|p| {
                p.wash_pushes = 0;
                std::mem::take(&mut p.hand)
            })
            .collect();
        let melds: Vec<TableMeld> = self.melds.drain(..).collect();
        let discards: Vec<Card> = self.discard_pile.drain(..).collect();

        for (i, hand) in hands.into_iter().enumerate() {
            self.return_pile_near(hand, i, &mut rng);
        }
        for meld in melds {
            let owner_idx = self
                .seats
                .iter()
                .position(|s| s == &meld.owner_seat)
                .unwrap_or(self.dealer_index);
            self.return_pile_near(meld.cards, owner_idx, &mut rng);
        }
        self.return_pile_near(discards, self.dealer_index, &mut rng);
        self.circle.sort_by_key(|wc| wc.z_order);

        self.round += 1;
        self.round_rank += 1;
        self.dealer_index = (self.dealer_index + 1) % seat_count;
        self.turn_index = (self.dealer_index + 1) % seat_count;
        self.knocker = None;
        self.drawn_card_id = None;
        self.passed_seats.clear();
        self.blended = false;
        self.wash_energy = 0;
        self.last_wash_push = None;
        self.phase = RollingGreenPhase::Wash;
        self.turn_stage = TurnStage::Wash;

        Ok(format!(
            "{} gathered the cards for {}.",
            self.seats[seat_idx],
            round_name(self.round_rank)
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
            "{} wrapped up the table after {}.",
            self.seats[seat_idx],
            round_name(self.round_rank)
        ))
    }

    pub fn verify_invariants(&self) -> Result<(), String> {
        let expected_total = self.rules.total_cards();
        let mut seen_ids = HashSet::with_capacity(expected_total);

        if self.players.len() != self.seats.len() {
            return Err("players length mismatch".into());
        }
        if !(MIN_ROUND_RANK..=MAX_ROUND_RANK).contains(&self.round_rank) {
            return Err(format!("invalid round_rank {}", self.round_rank));
        }

        for wc in &self.circle {
            if !wc.ring_angle.is_finite() || !wc.ring_radius.is_finite() || !wc.tilt.is_finite() {
                return Err(format!("non-finite pose for ring card {}", wc.card.id));
            }
            if !(MIN_RING_RADIUS - 1e-4..=MAX_RING_RADIUS + 1e-4).contains(&wc.ring_radius) {
                return Err(format!(
                    "ring card {} radius out of bounds: {}",
                    wc.card.id, wc.ring_radius
                ));
            }
            if !seen_ids.insert(wc.card.id) {
                return Err(format!("duplicate CardId {} in ring", wc.card.id));
            }
        }

        for p in &self.players {
            for card in &p.hand {
                if !seen_ids.insert(card.id) {
                    return Err(format!(
                        "duplicate CardId {} in seat {}'s hand",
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
                "Wash phase must have all {expected_total} cards in ring, found {}",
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

    /// Lowest cumulative penalty score wins in Rolling Green Shuffle.
    fn standings(&self) -> Vec<fch_core::engine::ScoringSide<'_>> {
        let lowest = self.scores.values().min();
        self.seats
            .iter()
            .map(|seat| fch_core::engine::ScoringSide {
                seats: vec![seat],
                score: self.scores[seat],
                won: lowest.map(|&score| self.scores[seat] == score),
            })
            .collect()
    }

    fn apply_action(
        &mut self,
        seat: SeatId,
        expected_version: Option<u64>,
        action: Value,
    ) -> Result<ActionResult, ActionError> {
        if self.finished {
            return Err(ActionError::GameOver(
                "this Rolling Green Shuffle game is finished".into(),
            ));
        }

        // Enforce expected_version during single-actor play; stay lock-free during concurrent wash.
        if self.phase == RollingGreenPhase::Play
            && let Some(expected) = expected_version
            && expected != self.version
        {
            return Err(ActionError::StaleVersion(format!(
                "expected version {expected}, current version is {}",
                self.version
            )));
        }

        let seat_idx = self.seat_index(&seat)?;
        let parsed: RollingGreenAction = serde_json::from_value(action).map_err(|e| {
            ActionError::InvalidPayload(format!("invalid Rolling Green Shuffle action: {e}"))
        })?;

        let event = match parsed {
            RollingGreenAction::PushWash {
                angle,
                delta_angle,
                delta_radius,
                x,
                y,
                dx,
                dy,
                radius,
            } => self.handle_push_wash(
                seat_idx,
                angle,
                delta_angle,
                delta_radius,
                x,
                y,
                dx,
                dy,
                radius,
            )?,
            RollingGreenAction::QuickWash => self.handle_quick_wash(seat_idx)?,
            RollingGreenAction::StartDeal => self.handle_start_deal(seat_idx)?,
            RollingGreenAction::DrawFromCircle { card_id } => {
                self.handle_draw_from_circle(seat_idx, card_id)?
            }
            RollingGreenAction::DrawFromDiscard => self.handle_draw_from_discard(seat_idx)?,
            RollingGreenAction::LayDown { card_ids } => self.handle_lay_down(seat_idx, card_ids)?,
            RollingGreenAction::Knock => self.handle_knock(seat_idx)?,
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
        } else {
            match self.phase {
                RollingGreenPhase::Play => vec![self.seats[self.turn_index].clone()],
                RollingGreenPhase::Wash | RollingGreenPhase::RoundSummary => self.seats.clone(),
            }
        };

        // Face-down ring cards expose ONLY pose + (id, deck_index) — ZERO face/suit/rank/joker fields!
        let circle_view: Vec<CircleCardView> = self
            .circle
            .iter()
            .map(|wc| {
                let (x, y) = wc.to_cartesian();
                CircleCardView {
                    id: wc.card.id,
                    deck_index: wc.card.deck_index,
                    ring_angle: wc.ring_angle,
                    ring_radius: wc.ring_radius,
                    tilt: wc.tilt,
                    x,
                    y,
                    angle: wc.tilt,
                    z_order: wc.z_order,
                }
            })
            .collect();

        let players_view: Vec<Value> = self
            .players
            .iter()
            .enumerate()
            .map(|(idx, p)| {
                let hand_backs: Vec<u8> = p.hand.iter().map(|c| c.deck_index).collect();
                json!({
                    "seat_id": p.seat_id,
                    "hand_count": p.hand.len(),
                    "hand_backs": hand_backs,
                    "wash_pushes": p.wash_pushes,
                    "score": self.scores.get(&p.seat_id).copied().unwrap_or(0),
                    "knocked": self.knocker == Some(idx),
                    "is_dealer": self.dealer_index == idx,
                    "done_last_turn": self.passed_seats.contains(&p.seat_id),
                })
            })
            .collect();

        let your_hand: Vec<Card> = match viewer_idx {
            Some(idx) => self.players[idx].hand.clone(),
            None => Vec::new(),
        };

        let drawn_card_id = match viewer_idx {
            Some(idx) if self.phase == RollingGreenPhase::Play && idx == self.turn_index => {
                self.drawn_card_id
            }
            _ => None,
        };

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

        let discard_preview: Vec<Card> = self
            .discard_pile
            .iter()
            .rev()
            .take(3)
            .rev()
            .copied()
            .collect();

        let legal_actions = match (self.finished, viewer_idx, self.phase) {
            (true, _, _) | (_, None, _) => json!({}),
            (false, Some(_), RollingGreenPhase::Wash) => json!({
                "push_wash": true,
                "quick_wash": true,
                "start_deal": self.circle.len() >= self.seats.len() * (self.round_rank as usize) + 1,
            }),
            (false, Some(idx), RollingGreenPhase::Play) => {
                let my_turn = idx == self.turn_index;
                let hand_len = self.players[idx].hand.len();
                let last_turn = self.is_last_turn(idx);
                let can_lay = my_turn
                    && ((self.turn_stage == TurnStage::Open && hand_len >= 3)
                        || (self.turn_stage == TurnStage::Discard && last_turn && hand_len >= 4));
                let can_knock = my_turn && self.turn_stage == TurnStage::Knock;
                let can_draw_ring = my_turn
                    && matches!(self.turn_stage, TurnStage::Open | TurnStage::Draw)
                    && (!self.circle.is_empty() || self.discard_pile.len() > 1);
                let can_draw_discard = my_turn
                    && matches!(self.turn_stage, TurnStage::Open | TurnStage::Draw)
                    && !self.discard_pile.is_empty();
                let can_discard = my_turn && self.turn_stage == TurnStage::Discard && hand_len > 0;
                json!({
                    "lay_down": can_lay,
                    "play_meld": can_lay,
                    "knock": can_knock,
                    "draw_from_circle": can_draw_ring,
                    "draw_from_discard": can_draw_discard,
                    "discard": can_discard,
                    "end_round": true,
                })
            }
            (false, Some(_), RollingGreenPhase::RoundSummary) => json!({
                "next_wash": self.round_rank < MAX_ROUND_RANK,
                "finish_session": true,
            }),
        };

        let mut state = json!({
            "round": self.round,
            "round_rank": self.round_rank,
            "round_name": round_name(self.round_rank),
            "multiplier": round_multiplier(self.round_rank),
            "rules": self.rules.public_rules(),
            "dealer_seat": self.seats[self.dealer_index],
            "turn_seat": if self.phase == RollingGreenPhase::Play { Some(&self.seats[self.turn_index]) } else { None },
            "turn_stage": self.turn_stage.as_str(),
            "knocker": self.knocker.map(|i| &self.seats[i]),
            "is_last_turn": self.phase == RollingGreenPhase::Play && self.is_last_turn(self.turn_index),
            "passed_seats": self.passed_seats,
            "arena_radius": ARENA_RADIUS,
            "wash_energy": self.wash_energy,
            "circle_count": circle_view.len(),
            "circle": circle_view,
            "players": players_view,
            "your_hand": your_hand,
            "drawn_card_id": drawn_card_id,
            "melds": self.melds,
            "discard_count": self.discard_pile.len(),
            "discard_top": self.discard_pile.last().copied(),
            "discard_preview": discard_preview,
            "last_round_summary": self.last_round_summary,
            "round_history": self.round_history,
            "last_wash_push": self.last_wash_push,
            "last_action": self.last_action,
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

pub fn seat_bearing(seat_idx: usize, seat_count: usize) -> f32 {
    if seat_count == 0 {
        return FRAC_PI_2;
    }
    normalize_angle(FRAC_PI_2 + TAU * (seat_idx as f32) / (seat_count as f32))
}

pub fn normalize_angle(mut angle: f32) -> f32 {
    while angle > PI {
        angle -= TAU;
    }
    while angle < -PI {
        angle += TAU;
    }
    angle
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
    use fch_core::{JokerKind, Suit};

    fn seats(n: usize) -> Vec<SeatId> {
        (1..=n).map(|i| format!("p{i}")).collect()
    }

    fn std_card(id: CardId, suit: Suit, rank: Rank) -> Card {
        Card {
            id,
            deck_index: 0,
            face: CardFace::Standard { suit, rank },
        }
    }

    fn joker_card(id: CardId, kind: JokerKind) -> Card {
        Card {
            id,
            deck_index: 0,
            face: CardFace::Joker { joker: kind },
        }
    }

    #[test]
    fn distinct_physical_card_ids_and_zero_face_leaks_in_wash_ring() {
        let engine =
            RollingGreenEngine::new_with_seed(seats(4), RollingGreenRules::default(), 42).unwrap();
        engine.verify_invariants().unwrap();
        assert_eq!(engine.circle.len(), 216);

        let view = engine.view_for(Some("p1".into()));
        assert_eq!(view.phase, "wash");
        assert_eq!(view.state["round_rank"], json!(3));
        assert_eq!(view.state["round_name"], json!("Threes"));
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
                "wash view leaked forbidden token {forbidden}"
            );
        }
    }

    #[test]
    fn group_validation_enforces_ace_low_only_wilds_and_repeated_suit_sets() {
        // Ace-low run A♠ 2♠ 3♠ is valid on Sevens.
        let low = vec![
            std_card(1, Suit::Spades, Rank::Ace),
            std_card(2, Suit::Spades, Rank::Two),
            std_card(3, Suit::Spades, Rank::Three),
        ];
        assert_eq!(validate_group(&low, 7).map(|(k, _)| k), Some(MeldKind::Run));

        // Q♠ K♠ A♠ is REJECTED (Ace runs low only).
        let high = vec![
            std_card(4, Suit::Spades, Rank::Queen),
            std_card(5, Suit::Spades, Rank::King),
            std_card(6, Suit::Spades, Rank::Ace),
        ];
        assert!(validate_group(&high, 7).is_none());

        // 4♠ 5♠ 6♦ on Sixes (6♦ is wild) forms a valid run ordered [4♠, 5♠, 6♦].
        let wild_run = vec![
            std_card(7, Suit::Diamonds, Rank::Six),
            std_card(8, Suit::Spades, Rank::Five),
            std_card(9, Suit::Spades, Rank::Four),
        ];
        let (kind, ordered) = validate_group(&wild_run, 6).expect("6♦ is wild on Sixes");
        assert_eq!(kind, MeldKind::Run);
        assert_eq!(ordered.iter().map(|c| c.id).collect::<Vec<_>>(), vec![9, 8, 7]);

        // Five queens with repeated suits (Q♥ Q♣ Q♦ Q♠ Q♦) forms a valid set.
        let five_queens = vec![
            std_card(10, Suit::Hearts, Rank::Queen),
            std_card(11, Suit::Clubs, Rank::Queen),
            std_card(12, Suit::Diamonds, Rank::Queen),
            std_card(13, Suit::Spades, Rank::Queen),
            std_card(14, Suit::Diamonds, Rank::Queen),
        ];
        assert_eq!(
            validate_group(&five_queens, 5).map(|(k, _)| k),
            Some(MeldKind::Set)
        );
    }

    #[test]
    fn penalty_scoring_matches_queens_double_and_kings_triple_audit_cases() {
        let q_and_joker = vec![
            std_card(1, Suit::Clubs, Rank::Queen),
            joker_card(2, JokerKind::Low),
        ];
        // Audit case: Queen + Joker on Queens = (50 + 50) * 2 = 200.
        assert_eq!(hand_penalty(&q_and_joker, 12), 200);
        // Audit case: Queen + Joker on Kings = (10 + 50) * 3 = 180.
        assert_eq!(hand_penalty(&q_and_joker, 13), 180);
        // King held on Kings = 50 * 3 = 150.
        assert_eq!(
            hand_penalty(&[std_card(3, Suit::Spades, Rank::King)], 13),
            150
        );
        // Ace held on Sevens = 1.
        assert_eq!(
            hand_penalty(&[std_card(4, Suit::Hearts, Rank::Ace)], 7),
            1
        );
    }

    #[test]
    fn knock_defaults_to_knocker_done_leaving_middle_card_untouched_and_supports_draw_on_knock() {
        for draw_on_knock in [false, true] {
            let mut eng = RollingGreenEngine::new_with_seed(
                seats(4),
                RollingGreenRules {
                    draw_on_knock,
                    ..RollingGreenRules::default()
                },
                99,
            )
            .unwrap();
            eng.apply_action("p1".into(), None, json!({"action": "start_deal"}))
                .unwrap();

            // Inject a clean 3-of-a-kind for p1 while preserving card conservation.
            let hand_ids: Vec<CardId> = eng.players[0].hand.iter().map(|c| c.id).collect();
            for (idx, card) in eng.players[0].hand.iter_mut().enumerate() {
                card.face = CardFace::Standard {
                    suit: Suit::ALL[idx],
                    rank: Rank::Six,
                };
            }
            let top_before = *eng.discard_pile.last().unwrap();

            eng.apply_action("p1".into(), None, json!({"action": "lay_down", "card_ids": hand_ids}))
                .unwrap();
            assert_eq!(eng.turn_stage, TurnStage::Knock);

            eng.apply_action("p1".into(), None, json!({"action": "knock"}))
                .unwrap();

            if !draw_on_knock {
                // Default: knocker is done, top middle card untouched, p2 starts last turn.
                assert_eq!(eng.seats[eng.turn_index], "p2");
                assert_eq!(eng.turn_stage, TurnStage::Open);
                assert_eq!(eng.discard_pile.last(), Some(&top_before));
            } else {
                // Optional rule: knocker draws once and discards before p2 goes.
                assert_eq!(eng.seats[eng.turn_index], "p1");
                assert_eq!(eng.turn_stage, TurnStage::Draw);
                eng.apply_action("p1".into(), None, json!({"action": "draw_from_circle"}))
                    .unwrap();
                assert_eq!(eng.turn_stage, TurnStage::Discard);
                let drawn_id = eng.players[0].hand[0].id;
                eng.apply_action(
                    "p1".into(),
                    None,
                    json!({"action": "discard", "card_id": drawn_id}),
                )
                .unwrap();
                assert_eq!(eng.seats[eng.turn_index], "p2");
                assert_ne!(eng.discard_pile.last().map(|c| c.id), Some(top_before.id));
            }
            eng.verify_invariants().unwrap();
        }
    }

    #[test]
    fn specific_ring_card_draw_and_post_knock_laydown_before_and_after_draw_work() {
        let mut eng =
            RollingGreenEngine::new_with_seed(seats(4), RollingGreenRules::default(), 77).unwrap();
        eng.apply_action(
            "p1".into(),
            None,
            json!({"action": "push_wash", "angle": 0.4, "delta_angle": 0.35, "delta_radius": 0.1}),
        )
        .unwrap();
        eng.apply_action("p1".into(), None, json!({"action": "start_deal"}))
            .unwrap();

        let p1_view = eng.view_for(Some("p1".into()));
        let p2_view = eng.view_for(Some("p2".into()));
        assert_eq!(p1_view.state["your_hand"].as_array().unwrap().len(), 3);
        assert_eq!(p1_view.state["circle_count"], json!(216 - 12 - 1));
        assert!(p1_view.state["discard_top"].is_object());
        assert_eq!(p1_view.active_seats, vec!["p1"]);
        assert_eq!(p2_view.legal_actions["draw_from_circle"], json!(false));

        // Pick a specific ring card and verify p1 receives THAT exact card ID.
        let chosen_id = p1_view.state["circle"][15]["id"].as_u64().unwrap() as CardId;
        eng.apply_action(
            "p1".into(),
            Some(eng.version()),
            json!({"action": "draw_from_circle", "card_id": chosen_id}),
        )
        .unwrap();
        let after_draw = eng.view_for(Some("p1".into()));
        assert_eq!(after_draw.state["drawn_card_id"], json!(chosen_id));
        assert_eq!(eng.view_for(Some("p2".into())).state["drawn_card_id"], Value::Null);
        assert!(after_draw.state["your_hand"]
            .as_array()
            .unwrap()
            .iter()
            .any(|c| c["id"] == json!(chosen_id)));

        // On an ordinary turn, laying down AFTER drawing is forbidden.
        assert_eq!(after_draw.legal_actions["lay_down"], json!(false));
        let discard_id = after_draw.state["your_hand"][0]["id"].as_u64().unwrap() as CardId;
        eng.apply_action(
            "p1".into(),
            Some(eng.version()),
            json!({"action": "discard", "card_id": discard_id}),
        )
        .unwrap();
        assert_eq!(eng.seats[eng.turn_index], "p2");

        // Snapshot & restore mid-play preserves every card and turn state.
        let snap = eng.snapshot();
        let restored = restore(snap).unwrap();
        assert_eq!(restored.view_for(Some("p2".into())), eng.view_for(Some("p2".into())));
    }

    #[test]
    fn full_eleven_rounds_threes_through_kings_finishes_with_lowest_score_winner() {
        let mut eng =
            RollingGreenEngine::new_with_seed(seats(4), RollingGreenRules::default(), 2026)
                .unwrap();

        for expected_rank in 3..=13u8 {
            assert_eq!(eng.phase, RollingGreenPhase::Wash);
            assert_eq!(eng.round_rank, expected_rank);
            eng.apply_action("p1".into(), None, json!({"action": "start_deal"}))
                .unwrap();
            assert_eq!(eng.players[0].hand.len(), expected_rank as usize);
            eng.apply_action("p1".into(), None, json!({"action": "end_round"}))
                .unwrap();
            assert_eq!(eng.phase, RollingGreenPhase::RoundSummary);
            eng.verify_invariants().unwrap();
            if expected_rank < 13 {
                assert!(!eng.is_finished());
                eng.apply_action("p1".into(), None, json!({"action": "next_wash"}))
                    .unwrap();
            } else {
                assert!(eng.is_finished());
            }
        }

        let standings = eng.standings();
        let min_score = standings.iter().map(|s| s.score).min().unwrap();
        for side in standings {
            assert_eq!(side.won, Some(side.score == min_score));
        }
    }
}
