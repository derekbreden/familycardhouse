//! Authoritative Pitch game engine.
//!
//! Flagship default: Five-handed 13-point 54-card Pitch (9 dealt, 9 stock, 6 kept,
//! hidden called partner revealed when played, optional cut ritual, agreed rewind).
//! Configurable via `PitchRules` for 4/5/6 players and 13-point, 10-point, or
//! classic 3/4-point family house rules.

use std::collections::{BTreeMap, HashSet};

use fch_core::cards::CardFace;
use fch_core::{
    ActionError, ActionResult, Card, CardId, DeckSpec, GameEngine, GameKind, JokerKind, Rank,
    SeatId, SeatView, Suit,
};
use rand::Rng;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

const MAX_REWIND_DEPTH: usize = 32;
const MAX_CHATTER: usize = 40;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PointsMode {
    Thirteen,
    Ten,
    Three,
}

impl PointsMode {
    pub fn max_points(self, award_game_point: bool) -> u8 {
        match self {
            PointsMode::Thirteen => 13,
            PointsMode::Ten => 10,
            PointsMode::Three => {
                if award_game_point {
                    4
                } else {
                    3
                }
            }
        }
    }

    pub fn deck_spec(self) -> DeckSpec {
        match self {
            PointsMode::Thirteen | PointsMode::Ten => DeckSpec::PITCH_54,
            PointsMode::Three => DeckSpec::STANDARD_52,
        }
    }

    pub fn deck_size(self) -> usize {
        match self {
            PointsMode::Thirteen | PointsMode::Ten => 54,
            PointsMode::Three => 52,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct PitchRules {
    pub points_mode: PointsMode,
    pub target_score: i32,
    pub deal_cards: usize,
    pub keep_cards: usize,
    pub min_bid: u8,
    pub max_bid: u8,
    pub allow_moon: bool,
    pub stick_dealer: bool,
    pub low_to_captor: bool,
    pub call_partner: bool,
    pub reveal_partner_immediately: bool,
    pub enable_cut_ritual: bool,
    /// Only trump cards may be played (no off-suit / wrong-trump leads or sloughs).
    /// Non-trumps are discarded during Exchange; seats with 0 trump sit out remaining tricks.
    pub trump_only: bool,
    /// Optional 4th point (Game) when `points_mode == PointsMode::Three`.
    pub award_game_point: bool,
    pub allow_rewind: bool,
    /// Optional deterministic seed for reproducible deals/tests.
    pub seed: Option<u64>,
}

impl Default for PitchRules {
    fn default() -> Self {
        Self {
            points_mode: PointsMode::Thirteen,
            target_score: 52,
            deal_cards: 9,
            keep_cards: 6,
            min_bid: 5,
            max_bid: 13,
            allow_moon: true,
            stick_dealer: false,
            low_to_captor: true,
            call_partner: true,
            reveal_partner_immediately: false,
            enable_cut_ritual: true,
            trump_only: true,
            award_game_point: false,
            allow_rewind: true,
            seed: None,
        }
    }
}

impl PitchRules {
    pub fn mode_max_points(&self) -> u8 {
        self.points_mode.max_points(self.award_game_point)
    }

    pub fn effective_max_bid(&self) -> u8 {
        let cap = self.mode_max_points();
        self.max_bid.min(cap).max(1)
    }

    pub fn effective_min_bid(&self) -> u8 {
        let max_b = self.effective_max_bid();
        self.min_bid.min(max_b).max(1)
    }

    /// Classic 3-point Pitch uses all four suits (including off-suit Game pips);
    /// 13-point and 10-point Pitch default to strict trump-only play.
    pub fn effective_trump_only(&self) -> bool {
        self.trump_only && self.points_mode != PointsMode::Three
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PitchPhase {
    Cut,
    Auction,
    ChooseTrumpAndPartner,
    Exchange,
    Play,
    HandSummary,
}

impl PitchPhase {
    fn as_str(self) -> &'static str {
        match self {
            PitchPhase::Cut => "cut",
            PitchPhase::Auction => "auction",
            PitchPhase::ChooseTrumpAndPartner => "choose_trump_and_partner",
            PitchPhase::Exchange => "exchange",
            PitchPhase::Play => "play",
            PitchPhase::HandSummary => "hand_summary",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum AuctionBidKind {
    Pass,
    Bid { amount: u8 },
    Moon,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct AuctionEntry {
    pub seat: SeatId,
    pub bid: AuctionBidKind,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum CalledPartnerSpec {
    Alone,
    TrumpRank { rank: Rank },
    OffJack,
    OffThree,
    HighJoker,
    LowJoker,
}

impl CalledPartnerSpec {
    fn parse(raw: &str, mode: PointsMode) -> Result<Self, ActionError> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "alone" | "none" | "go_alone" => Ok(Self::Alone),
            "ace" | "a" => Ok(Self::TrumpRank { rank: Rank::Ace }),
            "king" | "k" => Ok(Self::TrumpRank { rank: Rank::King }),
            "queen" | "q" => Ok(Self::TrumpRank { rank: Rank::Queen }),
            "jack" | "j" => Ok(Self::TrumpRank { rank: Rank::Jack }),
            "ten" | "10" => Ok(Self::TrumpRank { rank: Rank::Ten }),
            "nine" | "9" => Ok(Self::TrumpRank { rank: Rank::Nine }),
            "eight" | "8" => Ok(Self::TrumpRank { rank: Rank::Eight }),
            "seven" | "7" => Ok(Self::TrumpRank { rank: Rank::Seven }),
            "six" | "6" => Ok(Self::TrumpRank { rank: Rank::Six }),
            "five" | "5" => Ok(Self::TrumpRank { rank: Rank::Five }),
            "four" | "4" => Ok(Self::TrumpRank { rank: Rank::Four }),
            "three" | "3" => Ok(Self::TrumpRank { rank: Rank::Three }),
            "two" | "2" => Ok(Self::TrumpRank { rank: Rank::Two }),
            "off_jack" | "off-jack" => {
                if mode == PointsMode::Three {
                    Err(ActionError::IllegalMove(
                        "Off-Jack is not a trump card in 3-point Pitch.".into(),
                    ))
                } else {
                    Ok(Self::OffJack)
                }
            }
            "off_three" | "off-three" => {
                if mode != PointsMode::Thirteen {
                    Err(ActionError::IllegalMove(
                        "Off-Three is only a trump card in 13-point Pitch.".into(),
                    ))
                } else {
                    Ok(Self::OffThree)
                }
            }
            "high_joker" | "hi_joker" | "big_joker" => {
                if mode == PointsMode::Three {
                    Err(ActionError::IllegalMove(
                        "Jokers are not used in 3-point Pitch.".into(),
                    ))
                } else {
                    Ok(Self::HighJoker)
                }
            }
            "low_joker" | "lo_joker" | "little_joker" => {
                if mode == PointsMode::Three {
                    Err(ActionError::IllegalMove(
                        "Jokers are not used in 3-point Pitch.".into(),
                    ))
                } else {
                    Ok(Self::LowJoker)
                }
            }
            other => Err(ActionError::InvalidPayload(format!(
                "Unrecognized call_partner_rank '{other}'."
            ))),
        }
    }

    fn matches_card(self, card: &Card, trump: Suit) -> bool {
        match (self, card.face) {
            (Self::Alone, _) => false,
            (Self::TrumpRank { rank }, CardFace::Standard { suit, rank: r }) => {
                suit == trump && r == rank
            }
            (Self::OffJack, CardFace::Standard { suit, rank }) => {
                suit == trump.same_color_partner() && rank == Rank::Jack
            }
            (Self::OffThree, CardFace::Standard { suit, rank }) => {
                suit == trump.same_color_partner() && rank == Rank::Three
            }
            (Self::HighJoker, CardFace::Joker { joker }) => joker == JokerKind::High,
            (Self::LowJoker, CardFace::Joker { joker }) => joker == JokerKind::Low,
            _ => false,
        }
    }

    fn display_label(self, trump: Suit) -> String {
        match self {
            Self::Alone => "Going alone".to_string(),
            Self::TrumpRank { rank } => format!("{}{}", rank.label(), trump.symbol()),
            Self::OffJack => format!("J{} (Off-Jack)", trump.same_color_partner().symbol()),
            Self::OffThree => format!("3{} (Off-Three)", trump.same_color_partner().symbol()),
            Self::HighJoker => "High Joker".to_string(),
            Self::LowJoker => "Low Joker".to_string(),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct TrickPlay {
    pub seat: SeatId,
    pub card: Card,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CompletedTrick {
    pub number: usize,
    pub led_suit: Suit,
    pub plays: Vec<TrickPlay>,
    pub winner: SeatId,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct PointAward {
    pub category: String,
    pub label: String,
    pub points: i32,
    pub card: Option<Card>,
    pub played_by: Option<SeatId>,
    pub won_by: Option<SeatId>,
    pub team: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct HandLedger {
    pub hand_number: u32,
    pub dealer: SeatId,
    pub high_bidder: SeatId,
    pub bid_amount: u8,
    pub bid_moon: bool,
    pub trump: Suit,
    pub partner: Option<SeatId>,
    pub going_alone: bool,
    pub awards: Vec<PointAward>,
    pub total_awarded_points: i32,
    pub bidding_team_points: i32,
    pub defending_team_points: i32,
    pub bid_made: bool,
    pub score_deltas: BTreeMap<SeatId, i32>,
    pub cumulative_scores: BTreeMap<SeatId, i32>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct RewindProposal {
    pub proposer: SeatId,
    pub reason: Option<String>,
    pub approvals: Vec<SeatId>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
struct PitchCheckpoint {
    rng_state: u64,
    phase: PitchPhase,
    hand_number: u32,
    dealer_idx: usize,
    turn_idx: usize,
    stock: Vec<Card>,
    hands: Vec<Vec<Card>>,
    discards: Vec<Card>,
    auction_history: Vec<AuctionEntry>,
    high_bidder: Option<usize>,
    high_bid: Option<u8>,
    high_bid_moon: bool,
    trump: Option<Suit>,
    called_partner_spec: Option<CalledPartnerSpec>,
    called_partner_card_id: Option<CardId>,
    partner_idx: Option<usize>,
    going_alone: bool,
    partner_revealed: bool,
    exchanged: Vec<bool>,
    trick_leader: Option<usize>,
    current_trick: Vec<TrickPlay>,
    completed_tricks: Vec<CompletedTrick>,
    scores: BTreeMap<SeatId, i32>,
    last_ledger: Option<HandLedger>,
    #[serde(default)]
    ledger_history: Vec<HandLedger>,
    finished: bool,
    winner: Option<SeatId>,
    chatter: Vec<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PitchEngine {
    rules: PitchRules,
    seats: Vec<SeatId>,
    version: u64,
    rng_state: u64,
    phase: PitchPhase,
    hand_number: u32,
    dealer_idx: usize,
    turn_idx: usize,
    stock: Vec<Card>,
    hands: Vec<Vec<Card>>,
    discards: Vec<Card>,
    auction_history: Vec<AuctionEntry>,
    high_bidder: Option<usize>,
    high_bid: Option<u8>,
    high_bid_moon: bool,
    trump: Option<Suit>,
    called_partner_spec: Option<CalledPartnerSpec>,
    called_partner_card_id: Option<CardId>,
    partner_idx: Option<usize>,
    going_alone: bool,
    partner_revealed: bool,
    exchanged: Vec<bool>,
    trick_leader: Option<usize>,
    current_trick: Vec<TrickPlay>,
    completed_tricks: Vec<CompletedTrick>,
    scores: BTreeMap<SeatId, i32>,
    last_ledger: Option<HandLedger>,
    #[serde(default)]
    ledger_history: Vec<HandLedger>,
    finished: bool,
    winner: Option<SeatId>,
    chatter: Vec<String>,
    rewind_stack: Vec<PitchCheckpoint>,
    pending_rewind: Option<RewindProposal>,
}

#[derive(Debug, Deserialize)]
#[serde(tag = "action", rename_all = "snake_case")]
enum PitchAction {
    Cut {
        #[serde(default = "default_true")]
        top_half_toward_dealer: bool,
        #[serde(default)]
        cut_index: Option<usize>,
    },
    #[serde(alias = "decline_cut")]
    Decline,
    Bid {
        amount: u8,
    },
    Moon,
    Pass,
    ChooseTrump {
        suit: Suit,
        #[serde(default)]
        call_partner_rank: Option<String>,
    },
    Discard {
        card_ids: Vec<CardId>,
    },
    PlayCard {
        card_id: CardId,
    },
    NextHand,
    ProposeRewind {
        #[serde(default)]
        reason: Option<String>,
    },
    ApproveRewind,
    #[serde(alias = "cancel_rewind")]
    RejectRewind,
}

fn default_true() -> bool {
    true
}

pub fn default_rules() -> Value {
    serde_json::to_value(PitchRules::default()).unwrap_or_else(|_| json!({}))
}

pub fn create(seats: Vec<SeatId>, rules: Value) -> Result<Box<dyn GameEngine>, ActionError> {
    let parsed_rules: PitchRules = if rules.is_null() {
        PitchRules::default()
    } else {
        serde_json::from_value(rules)
            .map_err(|e| ActionError::InvalidPayload(format!("Invalid Pitch rules: {e}")))?
    };
    let engine = PitchEngine::new(seats, parsed_rules)?;
    Ok(Box::new(engine))
}

pub fn restore(snapshot: Value) -> Result<Box<dyn GameEngine>, ActionError> {
    let engine: PitchEngine = serde_json::from_value(snapshot)
        .map_err(|e| ActionError::InvalidPayload(format!("Invalid Pitch snapshot: {e}")))?;
    engine.verify_conservation()?;
    Ok(Box::new(engine))
}

fn splitmix64_next(state: &mut u64) -> u64 {
    *state = state.wrapping_add(0x9E37_79B9_7F4A_7C15);
    let mut z = *state;
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^ (z >> 31)
}

fn shuffle_cards(cards: &mut [Card], state: &mut u64) {
    if cards.len() <= 1 {
        return;
    }
    for i in (1..cards.len()).rev() {
        let j = (splitmix64_next(state) as usize) % (i + 1);
        cards.swap(i, j);
    }
}

fn fresh_seed() -> u64 {
    let mut bytes = [0u8; 8];
    rand::rng().fill(&mut bytes[..]);
    let s = u64::from_le_bytes(bytes);
    if s == 0 { 0xA5A5_5A5A_1234_5678 } else { s }
}

/// Whether `card` belongs to the trump suit under `trump` and `mode`.
pub fn is_trump(card: &Card, trump: Suit, mode: PointsMode) -> bool {
    match card.face {
        CardFace::Standard { suit, rank } => {
            if suit == trump {
                true
            } else if suit == trump.same_color_partner() {
                match rank {
                    Rank::Jack => mode != PointsMode::Three,
                    Rank::Three => mode == PointsMode::Thirteen,
                    _ => false,
                }
            } else {
                false
            }
        }
        CardFace::Joker { .. } => mode != PointsMode::Three,
    }
}

/// Effective suit of `card` during play (Jokers, Off-Jack, Off-Three belong to trump).
pub fn effective_suit(card: &Card, trump: Suit, mode: PointsMode) -> Suit {
    if is_trump(card, trump, mode) {
        trump
    } else {
        card.suit().unwrap_or(trump)
    }
}

/// Strict total ordering among trump cards (higher beats lower):
/// `A(17) > K(16) > Q(15) > J(14) > Off-Jack(13) > HighJoker(12) > LowJoker(11)
///  > 10(10) > 9(9) > 8(8) > 7(7) > 6(6) > 5(5) > 4(4) > 3(3) > Off-Three(2) > 2(1)`.
pub fn trump_strength(card: &Card, trump: Suit, mode: PointsMode) -> Option<u8> {
    if !is_trump(card, trump, mode) {
        return None;
    }
    match card.face {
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
        CardFace::Joker {
            joker: JokerKind::High,
        } => Some(12),
        CardFace::Joker {
            joker: JokerKind::Low,
        } => Some(11),
        _ => None,
    }
}

/// Whether `card` is a point-bearing trump card whose discard is an enforced last resort.
/// - 13-point: A (High), J, Off-J, Hi Joker, Lo Joker, 10, 3 (3 pts), Off-3 (3 pts), 2 (Low).
/// - 10-point: A (High), J, Off-J, Hi Joker, Lo Joker, 10, 3 (3 pts), 2 (Low).
/// - 3-point:  A (High), J, 2 (Low).
pub fn is_point_trump_card(card: &Card, trump: Suit, mode: PointsMode) -> bool {
    match card.face {
        CardFace::Standard { suit, rank } if suit == trump => match mode {
            PointsMode::Thirteen | PointsMode::Ten => matches!(
                rank,
                Rank::Ace | Rank::Jack | Rank::Ten | Rank::Three | Rank::Two
            ),
            PointsMode::Three => matches!(rank, Rank::Ace | Rank::Jack | Rank::Two),
        },
        CardFace::Standard { suit, rank } if suit == trump.same_color_partner() => match mode {
            PointsMode::Thirteen => matches!(rank, Rank::Jack | Rank::Three),
            PointsMode::Ten => rank == Rank::Jack,
            PointsMode::Three => false,
        },
        CardFace::Joker { .. } => mode != PointsMode::Three,
        _ => false,
    }
}

fn game_pip_points(card: &Card) -> u32 {
    match card.face {
        CardFace::Standard { rank, .. } => match rank {
            Rank::Ten => 10,
            Rank::Ace => 4,
            Rank::King => 3,
            Rank::Queen => 2,
            Rank::Jack => 1,
            _ => 0,
        },
        CardFace::Joker { .. } => 0,
    }
}

impl PitchEngine {
    pub fn new(seats: Vec<SeatId>, rules: PitchRules) -> Result<Self, ActionError> {
        let min_p = GameKind::Pitch.min_players();
        let max_p = GameKind::Pitch.max_players();
        if seats.len() < min_p || seats.len() > max_p {
            return Err(ActionError::InvalidPayload(format!(
                "Pitch requires between {min_p} and {max_p} players, got {}.",
                seats.len()
            )));
        }
        let mut unique = HashSet::new();
        for s in &seats {
            if s.trim().is_empty() || !unique.insert(s.clone()) {
                return Err(ActionError::InvalidPayload(
                    "Pitch seats must be non-empty and unique.".into(),
                ));
            }
        }
        if rules.keep_cards == 0 || rules.deal_cards < rules.keep_cards {
            return Err(ActionError::InvalidPayload(
                "Invalid Pitch rules: deal_cards must be >= keep_cards >= 1.".into(),
            ));
        }
        if rules.target_score <= 0 {
            return Err(ActionError::InvalidPayload(
                "Invalid Pitch rules: target_score must be positive.".into(),
            ));
        }
        let deck_size = rules.points_mode.deck_size();
        if seats.len() * rules.deal_cards > deck_size {
            return Err(ActionError::InvalidPayload(format!(
                "Cannot deal {} cards to {} players from a {}-card deck.",
                rules.deal_cards,
                seats.len(),
                deck_size
            )));
        }

        let rng_state = rules.seed.unwrap_or_else(fresh_seed);
        let n = seats.len();
        let mut scores = BTreeMap::new();
        for s in &seats {
            scores.insert(s.clone(), 0);
        }

        let mut engine = Self {
            rules,
            seats,
            version: 1,
            rng_state,
            phase: PitchPhase::Cut,
            hand_number: 1,
            dealer_idx: 0,
            turn_idx: 0,
            stock: Vec::new(),
            hands: vec![Vec::new(); n],
            discards: Vec::new(),
            auction_history: Vec::new(),
            high_bidder: None,
            high_bid: None,
            high_bid_moon: false,
            trump: None,
            called_partner_spec: None,
            called_partner_card_id: None,
            partner_idx: None,
            going_alone: false,
            partner_revealed: false,
            exchanged: vec![false; n],
            trick_leader: None,
            current_trick: Vec::new(),
            completed_tricks: Vec::new(),
            scores,
            last_ledger: None,
            ledger_history: Vec::new(),
            finished: false,
            winner: None,
            chatter: Vec::new(),
            rewind_stack: Vec::new(),
            pending_rewind: None,
        };
        engine.setup_hand(true);
        Ok(engine)
    }

    fn cutter_idx(&self) -> usize {
        (self.dealer_idx + self.seats.len() - 1) % self.seats.len()
    }

    fn left_of(&self, idx: usize) -> usize {
        (idx + 1) % self.seats.len()
    }

    fn push_chatter(&mut self, msg: impl Into<String>) {
        self.chatter.push(msg.into());
        if self.chatter.len() > MAX_CHATTER {
            let drain = self.chatter.len() - MAX_CHATTER;
            self.chatter.drain(0..drain);
        }
    }

    fn setup_hand(&mut self, fresh_hand: bool) {
        let n = self.seats.len();
        let mut deck = self.rules.points_mode.deck_spec().build();
        shuffle_cards(&mut deck, &mut self.rng_state);

        self.stock = deck;
        self.hands = vec![Vec::new(); n];
        self.discards.clear();
        self.auction_history.clear();
        self.high_bidder = None;
        self.high_bid = None;
        self.high_bid_moon = false;
        self.trump = None;
        self.called_partner_spec = None;
        self.called_partner_card_id = None;
        self.partner_idx = None;
        self.going_alone = false;
        self.partner_revealed = false;
        self.exchanged = vec![false; n];
        self.trick_leader = None;
        self.current_trick.clear();
        self.completed_tricks.clear();
        self.pending_rewind = None;
        if fresh_hand {
            self.rewind_stack.clear();
        }

        if self.rules.enable_cut_ritual {
            self.phase = PitchPhase::Cut;
            self.turn_idx = self.cutter_idx();
        } else {
            self.deal_hands_from_stock();
            self.phase = PitchPhase::Auction;
            self.turn_idx = self.left_of(self.dealer_idx);
        }
    }

    fn deal_hands_from_stock(&mut self) {
        let n = self.seats.len();
        let start = self.left_of(self.dealer_idx);
        for _ in 0..self.rules.deal_cards {
            for offset in 0..n {
                let seat_i = (start + offset) % n;
                if let Some(card) = self.stock.pop() {
                    self.hands[seat_i].push(card);
                }
            }
        }
    }

    fn checkpoint(&self) -> PitchCheckpoint {
        PitchCheckpoint {
            rng_state: self.rng_state,
            phase: self.phase,
            hand_number: self.hand_number,
            dealer_idx: self.dealer_idx,
            turn_idx: self.turn_idx,
            stock: self.stock.clone(),
            hands: self.hands.clone(),
            discards: self.discards.clone(),
            auction_history: self.auction_history.clone(),
            high_bidder: self.high_bidder,
            high_bid: self.high_bid,
            high_bid_moon: self.high_bid_moon,
            trump: self.trump,
            called_partner_spec: self.called_partner_spec,
            called_partner_card_id: self.called_partner_card_id,
            partner_idx: self.partner_idx,
            going_alone: self.going_alone,
            partner_revealed: self.partner_revealed,
            exchanged: self.exchanged.clone(),
            trick_leader: self.trick_leader,
            current_trick: self.current_trick.clone(),
            completed_tricks: self.completed_tricks.clone(),
            scores: self.scores.clone(),
            last_ledger: self.last_ledger.clone(),
            ledger_history: self.ledger_history.clone(),
            finished: self.finished,
            winner: self.winner.clone(),
            chatter: self.chatter.clone(),
        }
    }

    fn push_checkpoint(&mut self) {
        let cp = self.checkpoint();
        self.rewind_stack.push(cp);
        if self.rewind_stack.len() > MAX_REWIND_DEPTH {
            let drain = self.rewind_stack.len() - MAX_REWIND_DEPTH;
            self.rewind_stack.drain(0..drain);
        }
    }

    fn restore_checkpoint(&mut self, cp: PitchCheckpoint) {
        self.rng_state = cp.rng_state;
        self.phase = cp.phase;
        self.hand_number = cp.hand_number;
        self.dealer_idx = cp.dealer_idx;
        self.turn_idx = cp.turn_idx;
        self.stock = cp.stock;
        self.hands = cp.hands;
        self.discards = cp.discards;
        self.auction_history = cp.auction_history;
        self.high_bidder = cp.high_bidder;
        self.high_bid = cp.high_bid;
        self.high_bid_moon = cp.high_bid_moon;
        self.trump = cp.trump;
        self.called_partner_spec = cp.called_partner_spec;
        self.called_partner_card_id = cp.called_partner_card_id;
        self.partner_idx = cp.partner_idx;
        self.going_alone = cp.going_alone;
        self.partner_revealed = cp.partner_revealed;
        self.exchanged = cp.exchanged;
        self.trick_leader = cp.trick_leader;
        self.current_trick = cp.current_trick;
        self.completed_tricks = cp.completed_tricks;
        self.scores = cp.scores;
        self.last_ledger = cp.last_ledger;
        self.ledger_history = cp.ledger_history;
        self.finished = cp.finished;
        self.winner = cp.winner;
        self.chatter = cp.chatter;
    }

    fn seat_index(&self, seat: &str) -> Option<usize> {
        self.seats.iter().position(|s| s == seat)
    }

    fn active_seat_indices(&self) -> Vec<usize> {
        if self.finished {
            return Vec::new();
        }
        match self.phase {
            PitchPhase::Cut | PitchPhase::Auction | PitchPhase::Play => vec![self.turn_idx],
            PitchPhase::ChooseTrumpAndPartner => self.high_bidder.into_iter().collect(),
            PitchPhase::Exchange => (0..self.seats.len())
                .filter(|&i| !self.exchanged[i])
                .collect(),
            PitchPhase::HandSummary => (0..self.seats.len()).collect(),
        }
    }

    fn all_cards_iter(&self) -> impl Iterator<Item = &Card> {
        self.stock
            .iter()
            .chain(self.hands.iter().flat_map(|h| h.iter()))
            .chain(self.discards.iter())
            .chain(self.current_trick.iter().map(|p| &p.card))
            .chain(
                self.completed_tricks
                    .iter()
                    .flat_map(|t| t.plays.iter().map(|p| &p.card)),
            )
    }

    pub fn verify_conservation(&self) -> Result<(), ActionError> {
        let expected = self.rules.points_mode.deck_size();
        let mut seen = HashSet::with_capacity(expected);
        let mut count = 0usize;
        for c in self.all_cards_iter() {
            count += 1;
            if c.id == 0 || (c.id as usize) > expected || !seen.insert(c.id) {
                return Err(ActionError::InvalidPayload(format!(
                    "Card conservation violated at card id {}.",
                    c.id
                )));
            }
        }
        if count != expected || seen.len() != expected {
            return Err(ActionError::InvalidPayload(format!(
                "Card conservation violated: expected {expected} unique cards, found {count} ({} unique).",
                seen.len()
            )));
        }
        Ok(())
    }

    fn refresh_called_partner_owner(&mut self) {
        let Some(trump) = self.trump else {
            return;
        };
        let Some(bidder_idx) = self.high_bidder else {
            return;
        };
        let Some(spec) = self.called_partner_spec else {
            return;
        };

        if spec == CalledPartnerSpec::Alone {
            self.called_partner_card_id = None;
            self.partner_idx = None;
            self.going_alone = true;
            self.partner_revealed = true;
            return;
        }

        // Locate the physical card ID matching the called specification.
        if self.called_partner_card_id.is_none() {
            let found = self
                .all_cards_iter()
                .find(|c| spec.matches_card(c, trump))
                .map(|c| c.id);
            self.called_partner_card_id = found;
        }
        let Some(target_id) = self.called_partner_card_id else {
            self.partner_idx = None;
            self.going_alone = true;
            return;
        };

        let mut holder: Option<usize> = None;
        for (i, hand) in self.hands.iter().enumerate() {
            if hand.iter().any(|c| c.id == target_id) {
                holder = Some(i);
                break;
            }
        }
        match holder {
            Some(i) if i != bidder_idx => {
                self.partner_idx = Some(i);
                self.going_alone = false;
            }
            _ => {
                // In bidder's own hand or unowned (e.g. still in stock): bidder plays alone.
                self.partner_idx = None;
                self.going_alone = true;
            }
        }
    }

    fn bidding_team_indices(&self) -> Vec<usize> {
        let Some(bidder_idx) = self.high_bidder else {
            return Vec::new();
        };
        if !self.rules.call_partner {
            match self.seats.len() {
                4 => vec![bidder_idx, (bidder_idx + 2) % 4],
                6 => (0..6).filter(|i| i % 2 == bidder_idx % 2).collect(),
                _ => vec![bidder_idx],
            }
        } else if let Some(p) = self.partner_idx {
            vec![bidder_idx, p]
        } else {
            vec![bidder_idx]
        }
    }

    fn seat_has_playable_card(&self, seat_idx: usize) -> bool {
        let Some(trump) = self.trump else {
            return !self.hands[seat_idx].is_empty();
        };
        if self.rules.effective_trump_only() {
            let mode = self.rules.points_mode;
            self.hands[seat_idx]
                .iter()
                .any(|c| is_trump(c, trump, mode))
        } else {
            !self.hands[seat_idx].is_empty()
        }
    }

    fn first_playable_seat_from(&self, start_idx: usize) -> Option<usize> {
        let n = self.seats.len();
        for offset in 0..n {
            let idx = (start_idx + offset) % n;
            if self.seat_has_playable_card(idx) {
                return Some(idx);
            }
        }
        None
    }

    fn next_seat_in_current_trick(&self, after_idx: usize) -> Option<usize> {
        let n = self.seats.len();
        for offset in 1..n {
            let idx = (after_idx + offset) % n;
            let seat_id = &self.seats[idx];
            let already_played = self.current_trick.iter().any(|p| &p.seat == seat_id);
            if !already_played && self.seat_has_playable_card(idx) {
                return Some(idx);
            }
        }
        None
    }

    fn legal_play_card_ids(&self, seat_idx: usize) -> Vec<CardId> {
        if self.phase != PitchPhase::Play || self.turn_idx != seat_idx {
            return Vec::new();
        }
        let Some(trump) = self.trump else {
            return Vec::new();
        };
        let hand = &self.hands[seat_idx];
        let mode = self.rules.points_mode;
        if self.rules.effective_trump_only() {
            return hand
                .iter()
                .filter(|c| is_trump(c, trump, mode))
                .map(|c| c.id)
                .collect();
        }
        if let Some(first) = self.current_trick.first() {
            let led_suit = effective_suit(&first.card, trump, mode);
            let matching: Vec<CardId> = hand
                .iter()
                .filter(|c| effective_suit(c, trump, mode) == led_suit)
                .map(|c| c.id)
                .collect();
            if !matching.is_empty() {
                return matching;
            }
        }
        hand.iter().map(|c| c.id).collect()
    }

    // The called card occupies one place even when it has no point value.
    // Count it once when deciding whether a point discard is unavoidable.
    fn protected_count(&self, hand: &[Card], trump: Suit) -> usize {
        hand.iter()
            .filter(|c| {
                Some(c.id) == self.called_partner_card_id
                    || is_point_trump_card(c, trump, self.rules.points_mode)
            })
            .count()
    }

    fn validate_discard(&self, seat_idx: usize, card_ids: &[CardId]) -> Result<(), ActionError> {
        if self.phase != PitchPhase::Exchange {
            return Err(ActionError::IllegalMove(
                "Discards are only allowed during the exchange phase.".into(),
            ));
        }
        if self.exchanged[seat_idx] {
            return Err(ActionError::NotYourTurn(
                "You have already completed your discard.".into(),
            ));
        }
        let trump = self
            .trump
            .ok_or_else(|| ActionError::IllegalMove("Trump has not been chosen.".into()))?;
        let hand = &self.hands[seat_idx];

        let mut discard_set = HashSet::with_capacity(card_ids.len());
        for &cid in card_ids {
            if !discard_set.insert(cid) {
                return Err(ActionError::InvalidPayload(format!(
                    "Duplicate card_id {cid} in discard list."
                )));
            }
            if !hand.iter().any(|c| c.id == cid) {
                return Err(ActionError::IllegalMove(format!(
                    "Card {cid} is not in your hand."
                )));
            }
        }

        let mode = self.rules.points_mode;
        let trump_only = self.rules.effective_trump_only();
        let remaining_count = hand.len() - card_ids.len();
        if remaining_count > self.rules.keep_cards {
            return Err(ActionError::IllegalMove(format!(
                "Must discard down to at most {} cards (would keep {}).",
                self.rules.keep_cards, remaining_count
            )));
        }

        let discarded_cards: Vec<&Card> = hand
            .iter()
            .filter(|c| discard_set.contains(&c.id))
            .collect();
        let kept_cards: Vec<&Card> = hand
            .iter()
            .filter(|c| !discard_set.contains(&c.id))
            .collect();

        let kept_any_non_trump = kept_cards.iter().any(|c| !is_trump(c, trump, mode));
        let discarded_any_trump = discarded_cards.iter().any(|c| is_trump(c, trump, mode));

        if trump_only {
            if kept_any_non_trump {
                return Err(ActionError::IllegalMove(
                    "In trump-only Pitch, all non-trump cards must be discarded.".into(),
                ));
            }
            let trump_count = hand.iter().filter(|c| is_trump(c, trump, mode)).count();
            let required_keep = trump_count.min(self.rules.keep_cards);
            if remaining_count != required_keep {
                return Err(ActionError::IllegalMove(format!(
                    "Must keep {required_keep} trump card(s) and discard all {} other card(s).",
                    hand.len() - required_keep
                )));
            }
        } else {
            if remaining_count < self.rules.keep_cards {
                let need = self.rules.keep_cards - remaining_count;
                if self.stock.len() < need {
                    return Err(ActionError::IllegalMove(format!(
                        "Not enough cards in stock ({}) to draw {} replacement cards; keep at least {} cards.",
                        self.stock.len(),
                        need,
                        self.rules.keep_cards - self.stock.len()
                    )));
                }
            }
            if discarded_any_trump && kept_any_non_trump {
                return Err(ActionError::IllegalMove(
                    "Must discard non-trump cards before discarding trump.".into(),
                ));
            }
        }

        // Never discard the called partner card.
        if let Some(called_id) = self.called_partner_card_id {
            if discard_set.contains(&called_id) && remaining_count >= 1 {
                return Err(ActionError::IllegalMove(
                    "Cannot discard the called partner card.".into(),
                ));
            }
        }

        let protected = self.protected_count(hand, trump);
        let discarded_point_trump = discarded_cards
            .iter()
            .any(|c| is_point_trump_card(c, trump, mode));
        let kept_non_point_trump = kept_cards.iter().any(|c| {
            Some(c.id) != self.called_partner_card_id
                && is_trump(c, trump, mode)
                && !is_point_trump_card(c, trump, mode)
        });
        if discarded_point_trump
            && (protected <= self.rules.keep_cards || kept_non_point_trump || kept_any_non_trump)
        {
            return Err(ActionError::IllegalMove(
                "Point cards (including 2s and Aces of trump) can only be discarded as a last resort after all non-point trumps.".into(),
            ));
        }

        Ok(())
    }

    fn trick_winner_idx(&self, trick: &[TrickPlay]) -> usize {
        let trump = self.trump.expect("trump set during play");
        let mode = self.rules.points_mode;
        let led_suit = effective_suit(&trick[0].card, trump, mode);

        let mut best_pos = 0usize;
        for (i, play) in trick.iter().enumerate().skip(1) {
            let best_card = &trick[best_pos].card;
            let cand = &play.card;
            let best_t = trump_strength(best_card, trump, mode);
            let cand_t = trump_strength(cand, trump, mode);
            let cand_wins = match (best_t, cand_t) {
                (Some(b), Some(c)) => c > b,
                (None, Some(_)) => true,
                (Some(_), None) => false,
                (None, None) => {
                    effective_suit(cand, trump, mode) == led_suit
                        && cand.rank().unwrap_or(Rank::Two)
                            > best_card.rank().unwrap_or(Rank::Two)
                }
            };
            if cand_wins {
                best_pos = i;
            }
        }
        self.seat_index(&trick[best_pos].seat).unwrap_or(0)
    }

    fn score_completed_hand(&mut self) -> HandLedger {
        let trump = self.trump.expect("trump set");
        let mode = self.rules.points_mode;
        let bidder_idx = self.high_bidder.expect("bidder set");
        let bid_amount = self.high_bid.unwrap_or_else(|| self.rules.effective_min_bid());
        let bid_moon = self.high_bid_moon;
        self.partner_revealed = true;

        let bidding_indices = self.bidding_team_indices();
        let is_bidding_seat = |seat_id: &str| -> bool {
            self.seat_index(seat_id)
                .is_some_and(|i| bidding_indices.contains(&i))
        };

        // Flatten every card played across completed tricks with (played_by, trick_winner, card).
        let mut played_entries: Vec<(SeatId, SeatId, Card)> = Vec::new();
        for trick in &self.completed_tricks {
            for play in &trick.plays {
                played_entries.push((play.seat.clone(), trick.winner.clone(), play.card));
            }
        }

        let mut awards: Vec<PointAward> = Vec::new();

        // 1. High (1 pt)
        let high_entry = played_entries
            .iter()
            .filter_map(|(pb, wb, c)| trump_strength(c, trump, mode).map(|s| (s, pb, wb, c)))
            .max_by_key(|(s, _, _, _)| *s);
        awards.push(match high_entry {
            Some((_, pb, wb, c)) => PointAward {
                category: "high".into(),
                label: "High".into(),
                points: 1,
                card: Some(*c),
                played_by: Some(pb.clone()),
                won_by: Some(wb.clone()),
                team: Some(if is_bidding_seat(wb) {
                    "bidding".into()
                } else {
                    "defending".into()
                }),
            },
            None => PointAward {
                category: "high".into(),
                label: "High".into(),
                points: 1,
                card: None,
                played_by: None,
                won_by: None,
                team: None,
            },
        });

        // 2. Low (1 pt) — configurable low_to_captor vs low_to_holder
        let low_entry = played_entries
            .iter()
            .filter_map(|(pb, wb, c)| trump_strength(c, trump, mode).map(|s| (s, pb, wb, c)))
            .min_by_key(|(s, _, _, _)| *s);
        awards.push(match low_entry {
            Some((_, pb, wb, c)) => {
                let recipient = if self.rules.low_to_captor { wb } else { pb };
                PointAward {
                    category: "low".into(),
                    label: "Low".into(),
                    points: 1,
                    card: Some(*c),
                    played_by: Some(pb.clone()),
                    won_by: Some(recipient.clone()),
                    team: Some(if is_bidding_seat(recipient) {
                        "bidding".into()
                    } else {
                        "defending".into()
                    }),
                }
            }
            None => PointAward {
                category: "low".into(),
                label: "Low".into(),
                points: 1,
                card: None,
                played_by: None,
                won_by: None,
                team: None,
            },
        });

        // Helper for specific captured point cards.
        let mut push_card_award =
            |category: &str, label: &str, pts: i32, predicate: &dyn Fn(&Card) -> bool| {
                let found = played_entries.iter().find(|(_, _, c)| predicate(c));
                awards.push(match found {
                    Some((pb, wb, c)) => PointAward {
                        category: category.into(),
                        label: label.into(),
                        points: pts,
                        card: Some(*c),
                        played_by: Some(pb.clone()),
                        won_by: Some(wb.clone()),
                        team: Some(if is_bidding_seat(wb) {
                            "bidding".into()
                        } else {
                            "defending".into()
                        }),
                    },
                    None => PointAward {
                        category: category.into(),
                        label: label.into(),
                        points: pts,
                        card: None,
                        played_by: None,
                        won_by: None,
                        team: None,
                    },
                });
            };

        let off_suit = trump.same_color_partner();

        // 3. Jack (1 pt) — all modes
        push_card_award("jack", "Jack", 1, &|c| {
            matches!(
                c.face,
                CardFace::Standard { suit, rank } if suit == trump && rank == Rank::Jack
            )
        });

        match mode {
            PointsMode::Thirteen => {
                push_card_award("off_jack", "Off-Jack", 1, &|c| {
                    matches!(
                        c.face,
                        CardFace::Standard { suit, rank } if suit == off_suit && rank == Rank::Jack
                    )
                });
                push_card_award("high_joker", "High Joker", 1, &|c| {
                    matches!(
                        c.face,
                        CardFace::Joker {
                            joker: JokerKind::High
                        }
                    )
                });
                push_card_award("low_joker", "Low Joker", 1, &|c| {
                    matches!(
                        c.face,
                        CardFace::Joker {
                            joker: JokerKind::Low
                        }
                    )
                });
                push_card_award("ten", "Ten", 1, &|c| {
                    matches!(
                        c.face,
                        CardFace::Standard { suit, rank } if suit == trump && rank == Rank::Ten
                    )
                });
                push_card_award("three", "Three", 3, &|c| {
                    matches!(
                        c.face,
                        CardFace::Standard { suit, rank } if suit == trump && rank == Rank::Three
                    )
                });
                push_card_award("off_three", "Off-Three", 3, &|c| {
                    matches!(
                        c.face,
                        CardFace::Standard { suit, rank } if suit == off_suit && rank == Rank::Three
                    )
                });
            }
            PointsMode::Ten => {
                push_card_award("off_jack", "Off-Jack", 1, &|c| {
                    matches!(
                        c.face,
                        CardFace::Standard { suit, rank } if suit == off_suit && rank == Rank::Jack
                    )
                });
                push_card_award("high_joker", "High Joker", 1, &|c| {
                    matches!(
                        c.face,
                        CardFace::Joker {
                            joker: JokerKind::High
                        }
                    )
                });
                push_card_award("low_joker", "Low Joker", 1, &|c| {
                    matches!(
                        c.face,
                        CardFace::Joker {
                            joker: JokerKind::Low
                        }
                    )
                });
                push_card_award("ten", "Ten", 1, &|c| {
                    matches!(
                        c.face,
                        CardFace::Standard { suit, rank } if suit == trump && rank == Rank::Ten
                    )
                });
                push_card_award("three", "Three", 3, &|c| {
                    matches!(
                        c.face,
                        CardFace::Standard { suit, rank } if suit == trump && rank == Rank::Three
                    )
                });
            }
            PointsMode::Three => {
                if self.rules.award_game_point {
                    let mut bid_pips = 0u32;
                    let mut def_pips = 0u32;
                    for (_, wb, c) in &played_entries {
                        if is_bidding_seat(wb) {
                            bid_pips += game_pip_points(c);
                        } else {
                            def_pips += game_pip_points(c);
                        }
                    }
                    let (winner_seat, team) = if bid_pips > def_pips {
                        (Some(self.seats[bidder_idx].clone()), Some("bidding".into()))
                    } else if def_pips > bid_pips {
                        let def_seat = (0..self.seats.len())
                            .find(|i| !bidding_indices.contains(i))
                            .map(|i| self.seats[i].clone());
                        (def_seat, Some("defending".into()))
                    } else {
                        (None, None)
                    };
                    awards.push(PointAward {
                        category: "game".into(),
                        label: "Game".into(),
                        points: 1,
                        card: None,
                        played_by: None,
                        won_by: winner_seat,
                        team,
                    });
                }
            }
        }

        let mut bidding_team_points = 0i32;
        let mut defending_team_points = 0i32;
        let mut total_awarded_points = 0i32;
        for a in &awards {
            if let Some(team) = &a.team {
                total_awarded_points += a.points;
                if team == "bidding" {
                    bidding_team_points += a.points;
                } else {
                    defending_team_points += a.points;
                }
            }
        }

        let mode_max = i32::from(self.rules.mode_max_points());
        let bid_made = if bid_moon {
            bidding_team_points >= mode_max
        } else {
            bidding_team_points >= i32::from(bid_amount)
        };

        let mut score_deltas = BTreeMap::new();
        for (idx, seat_id) in self.seats.iter().enumerate() {
            let delta = if bidding_indices.contains(&idx) {
                if bid_moon {
                    if bid_made {
                        mode_max * 2
                    } else {
                        -(mode_max * 2)
                    }
                } else if bid_made {
                    bidding_team_points
                } else {
                    -i32::from(bid_amount)
                }
            } else {
                defending_team_points
            };
            score_deltas.insert(seat_id.clone(), delta);
            *self.scores.entry(seat_id.clone()).or_insert(0) += delta;
        }

        // Standard Pitch "bidder goes out first" check.
        let mut winning_seat: Option<SeatId> = None;
        if bid_made {
            let mut best_bidder_team: Option<(i32, SeatId)> = None;
            for &idx in &bidding_indices {
                let s = &self.seats[idx];
                let sc = self.scores[s];
                if sc >= self.rules.target_score
                    && best_bidder_team.as_ref().is_none_or(|(b, _)| sc > *b)
                {
                    best_bidder_team = Some((sc, s.clone()));
                }
            }
            if let Some((_, s)) = best_bidder_team {
                winning_seat = Some(s);
            }
        }
        if winning_seat.is_none() {
            let mut best: Option<(i32, SeatId)> = None;
            for s in &self.seats {
                let sc = self.scores[s];
                if sc >= self.rules.target_score && best.as_ref().is_none_or(|(b, _)| sc > *b) {
                    best = Some((sc, s.clone()));
                }
            }
            if let Some((_, s)) = best {
                winning_seat = Some(s);
            }
        }
        if let Some(w) = winning_seat {
            self.finished = true;
            self.winner = Some(w);
        }

        HandLedger {
            hand_number: self.hand_number,
            dealer: self.seats[self.dealer_idx].clone(),
            high_bidder: self.seats[bidder_idx].clone(),
            bid_amount,
            bid_moon,
            trump,
            partner: self.partner_idx.map(|i| self.seats[i].clone()),
            going_alone: self.going_alone,
            awards,
            total_awarded_points,
            bidding_team_points,
            defending_team_points,
            bid_made,
            score_deltas,
            cumulative_scores: self.scores.clone(),
        }
    }

    fn legal_actions_for(&self, viewer: Option<&SeatId>) -> Value {
        let Some(viewer_id) = viewer else {
            return json!({ "allowed": [] });
        };
        let Some(seat_idx) = self.seat_index(viewer_id) else {
            return json!({ "allowed": [] });
        };

        let mut allowed: Vec<Value> = Vec::new();
        if !self.finished {
            match self.phase {
                PitchPhase::Cut if self.turn_idx == seat_idx => {
                    allowed.push(json!({
                        "action": "cut",
                        "top_half_toward_dealer": [true, false],
                    }));
                    allowed.push(json!({ "action": "decline" }));
                }
                PitchPhase::Auction if self.turn_idx == seat_idx => {
                    let min_b = self.rules.effective_min_bid();
                    let max_b = self.rules.effective_max_bid();
                    let next_min = self.high_bid.map(|b| b + 1).unwrap_or(min_b);
                    let dealer_stuck = self.rules.stick_dealer
                        && seat_idx == self.dealer_idx
                        && self.high_bidder.is_none();
                    if !dealer_stuck {
                        allowed.push(json!({ "action": "pass" }));
                    }
                    if !self.high_bid_moon && next_min <= max_b {
                        allowed.push(json!({
                            "action": "bid",
                            "min_amount": next_min,
                            "max_amount": max_b,
                        }));
                    }
                    if self.rules.allow_moon && !self.high_bid_moon {
                        allowed.push(json!({ "action": "moon" }));
                    }
                }
                PitchPhase::ChooseTrumpAndPartner if self.high_bidder == Some(seat_idx) => {
                    allowed.push(json!({
                        "action": "choose_trump",
                        "suits": Suit::ALL,
                        "call_partner": self.rules.call_partner,
                    }));
                }
                PitchPhase::Exchange if !self.exchanged[seat_idx] => {
                    let hand = &self.hands[seat_idx];
                    let trump = self.trump.unwrap_or(Suit::Hearts);
                    let mode = self.rules.points_mode;
                    let trump_only = self.rules.effective_trump_only();
                    let trump_count = hand.iter().filter(|x| is_trump(x, trump, mode)).count();
                    let protected = self.protected_count(hand, trump);
                    let (must_discard, max_discard, keep_target) = if trump_only {
                        let keep = trump_count.min(self.rules.keep_cards);
                        let exact = hand.len().saturating_sub(keep);
                        (exact, exact, keep)
                    } else {
                        let min_d = hand.len().saturating_sub(self.rules.keep_cards);
                        let max_d = hand
                            .len()
                            .saturating_sub(self.rules.keep_cards.saturating_sub(self.stock.len()));
                        (min_d, max_d, self.rules.keep_cards)
                    };
                    let discardable_ids: Vec<CardId> = hand
                        .iter()
                        .filter(|c| Some(c.id) != self.called_partner_card_id)
                        .filter(|c| {
                            if !is_trump(c, trump, mode) {
                                true
                            } else if trump_count <= self.rules.keep_cards {
                                false
                            } else if is_point_trump_card(c, trump, mode) {
                                protected > self.rules.keep_cards
                            } else {
                                true
                            }
                        })
                        .map(|c| c.id)
                        .collect();
                    let mandatory_discard_ids: Vec<CardId> = hand
                        .iter()
                        .filter(|c| Some(c.id) != self.called_partner_card_id)
                        .filter(|c| {
                            if !is_trump(c, trump, mode) {
                                trump_only || trump_count >= self.rules.keep_cards
                            } else if !is_point_trump_card(c, trump, mode) {
                                trump_count > self.rules.keep_cards
                                    && protected >= self.rules.keep_cards
                            } else {
                                false
                            }
                        })
                        .map(|c| c.id)
                        .collect();
                    allowed.push(json!({
                        "action": "discard",
                        "min_cards": must_discard,
                        "max_cards": max_discard,
                        "keep_cards": keep_target,
                        "stock_available": self.stock.len(),
                        "discardable_card_ids": discardable_ids,
                        "mandatory_discard_card_ids": mandatory_discard_ids,
                    }));
                }
                PitchPhase::Play if self.turn_idx == seat_idx => {
                    let playable = self.legal_play_card_ids(seat_idx);
                    allowed.push(json!({
                        "action": "play_card",
                        "playable_card_ids": playable,
                    }));
                }
                PitchPhase::HandSummary => {
                    allowed.push(json!({ "action": "next_hand" }));
                }
                _ => {}
            }

            if self.rules.allow_rewind && !self.rewind_stack.is_empty() {
                if let Some(prop) = &self.pending_rewind {
                    if !prop.approvals.contains(viewer_id) {
                        allowed.push(json!({ "action": "approve_rewind" }));
                    }
                    allowed.push(json!({ "action": "reject_rewind" }));
                } else {
                    allowed.push(json!({ "action": "propose_rewind" }));
                }
            }
        }

        json!({ "allowed": allowed })
    }

    fn summary_text(&self) -> String {
        if let Some(w) = &self.winner {
            return format!("Game over — {w} wins at {} points.", self.scores[w]);
        }
        match self.phase {
            PitchPhase::Cut => format!(
                "Hand {}: {} to cut or decline before the deal.",
                self.hand_number,
                self.seats[self.turn_idx]
            ),
            PitchPhase::Auction => format!(
                "Hand {}: Auction — {} to bid or pass.",
                self.hand_number,
                self.seats[self.turn_idx]
            ),
            PitchPhase::ChooseTrumpAndPartner => format!(
                "Hand {}: {} won the bid and chooses trump.",
                self.hand_number,
                self.high_bidder
                    .map(|i| self.seats[i].as_str())
                    .unwrap_or("bidder")
            ),
            PitchPhase::Exchange => {
                let remaining = self.exchanged.iter().filter(|&&done| !done).count();
                format!(
                    "Hand {}: Exchange — waiting on {remaining} seat(s) to discard to {} cards.",
                    self.hand_number, self.rules.keep_cards
                )
            }
            PitchPhase::Play => format!(
                "Hand {}: Trick {} — {} to play.",
                self.hand_number,
                self.completed_tricks.len() + 1,
                self.seats[self.turn_idx]
            ),
            PitchPhase::HandSummary => format!(
                "Hand {} complete — review the point ledger or start the next hand.",
                self.hand_number
            ),
        }
    }
}

impl GameEngine for PitchEngine {
    fn kind(&self) -> GameKind {
        GameKind::Pitch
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

    fn apply_action(
        &mut self,
        seat: SeatId,
        expected_version: Option<u64>,
        action: Value,
    ) -> Result<ActionResult, ActionError> {
        if let Some(ev) = expected_version {
            if ev != self.version {
                return Err(ActionError::StaleVersion(format!(
                    "Expected version {}, but engine is at version {}.",
                    ev, self.version
                )));
            }
        }
        let seat_idx = self.seat_index(&seat).ok_or_else(|| {
            ActionError::Unauthorized(format!(
                "Seat '{seat}' is not seated at this Pitch table."
            ))
        })?;
        if self.finished {
            return Err(ActionError::GameOver("This Pitch game has finished.".into()));
        }

        let parsed: PitchAction = serde_json::from_value(action)
            .map_err(|e| ActionError::InvalidPayload(format!("Invalid Pitch action: {e}")))?;

        let event = match parsed {
            PitchAction::ProposeRewind { reason } => {
                if !self.rules.allow_rewind {
                    return Err(ActionError::IllegalMove(
                        "Agreed rewind is disabled by house rules.".into(),
                    ));
                }
                if self.rewind_stack.is_empty() {
                    return Err(ActionError::IllegalMove(
                        "There is no earlier play in this hand to rewind.".into(),
                    ));
                }
                if self.pending_rewind.is_some() {
                    return Err(ActionError::IllegalMove(
                        "A rewind proposal is already pending.".into(),
                    ));
                }
                self.pending_rewind = Some(RewindProposal {
                    proposer: seat.clone(),
                    reason,
                    approvals: vec![seat.clone()],
                });
                self.push_chatter(format!("{seat} proposed rewinding the last play."));
                "rewind_proposed".to_string()
            }

            PitchAction::RejectRewind => {
                if self.pending_rewind.is_none() {
                    return Err(ActionError::IllegalMove(
                        "No pending rewind proposal to reject.".into(),
                    ));
                }
                self.pending_rewind = None;
                self.push_chatter(format!("{seat} declined the rewind proposal."));
                "rewind_rejected".to_string()
            }

            PitchAction::ApproveRewind => {
                let prop = self.pending_rewind.as_ref().ok_or_else(|| {
                    ActionError::IllegalMove("No pending rewind proposal to approve.".into())
                })?;
                if prop.approvals.contains(&seat) {
                    return Err(ActionError::IllegalMove(
                        "You have already approved this rewind.".into(),
                    ));
                }
                let mut approvals = prop.approvals.clone();
                let proposer = prop.proposer.clone();
                approvals.push(seat.clone());

                let host_id = &self.seats[0];
                let majority = approvals.len() * 2 > self.seats.len();
                let host_plus_proposer =
                    approvals.len() >= 2 && approvals.contains(host_id) && proposer != *host_id;

                if majority || host_plus_proposer {
                    let cp = self.rewind_stack.pop().ok_or_else(|| {
                        ActionError::IllegalMove("Rewind stack is empty.".into())
                    })?;
                    self.restore_checkpoint(cp);
                    self.pending_rewind = None;
                    self.push_chatter("Table agreed to rewind the last play.");
                    "rewound".to_string()
                } else {
                    if let Some(p) = self.pending_rewind.as_mut() {
                        p.approvals = approvals;
                    }
                    self.push_chatter(format!("{seat} approved the rewind proposal."));
                    "rewind_approved_waiting".to_string()
                }
            }

            PitchAction::Cut {
                top_half_toward_dealer,
                cut_index,
            } => {
                if self.phase != PitchPhase::Cut {
                    return Err(ActionError::IllegalMove(
                        "Cut ritual is only allowed before the deal.".into(),
                    ));
                }
                if self.turn_idx != seat_idx {
                    return Err(ActionError::NotYourTurn(format!(
                        "Waiting on {} to cut the deck.",
                        self.seats[self.turn_idx]
                    )));
                }
                let len = self.stock.len();
                let idx = match cut_index {
                    Some(i) if i >= 1 && i < len => i,
                    Some(_) => {
                        return Err(ActionError::InvalidPayload(format!(
                            "cut_index must be between 1 and {}.",
                            len - 1
                        )));
                    }
                    None => {
                        let span = (len / 3).max(1);
                        let low = span;
                        let high = (len - span).max(low + 1);
                        low + (splitmix64_next(&mut self.rng_state) as usize) % (high - low)
                    }
                };
                self.push_checkpoint();
                self.pending_rewind = None;
                self.stock.rotate_left(idx);
                let dir = if top_half_toward_dealer {
                    "top half toward dealer"
                } else {
                    "top half away from dealer"
                };
                self.push_chatter(format!("{seat} cut the deck ({dir})."));
                self.deal_hands_from_stock();
                self.phase = PitchPhase::Auction;
                self.turn_idx = self.left_of(self.dealer_idx);
                "deck_cut_and_dealt".to_string()
            }

            PitchAction::Decline => {
                if self.phase != PitchPhase::Cut {
                    return Err(ActionError::IllegalMove(
                        "Declining the cut is only allowed before the deal.".into(),
                    ));
                }
                if self.turn_idx != seat_idx {
                    return Err(ActionError::NotYourTurn(format!(
                        "Waiting on {} to cut or decline.",
                        self.seats[self.turn_idx]
                    )));
                }
                self.push_checkpoint();
                self.pending_rewind = None;
                self.push_chatter(format!("{seat} tapped the deck and declined the cut."));
                self.deal_hands_from_stock();
                self.phase = PitchPhase::Auction;
                self.turn_idx = self.left_of(self.dealer_idx);
                "cut_declined_and_dealt".to_string()
            }

            PitchAction::Bid { amount } => {
                if self.phase != PitchPhase::Auction {
                    return Err(ActionError::IllegalMove(
                        "Bidding is only allowed during the auction.".into(),
                    ));
                }
                if self.turn_idx != seat_idx {
                    return Err(ActionError::NotYourTurn(format!(
                        "It is {}'s turn to bid.",
                        self.seats[self.turn_idx]
                    )));
                }
                if self.high_bid_moon {
                    return Err(ActionError::IllegalMove(
                        "Cannot outbid a Moon bid.".into(),
                    ));
                }
                let min_b = self.rules.effective_min_bid();
                let max_b = self.rules.effective_max_bid();
                if amount < min_b || amount > max_b {
                    return Err(ActionError::IllegalMove(format!(
                        "Bid must be between {min_b} and {max_b}."
                    )));
                }
                if let Some(curr) = self.high_bid {
                    if amount <= curr {
                        return Err(ActionError::IllegalMove(format!(
                            "Bid {amount} must beat current high bid {curr}."
                        )));
                    }
                }
                self.push_checkpoint();
                self.pending_rewind = None;
                self.high_bidder = Some(seat_idx);
                self.high_bid = Some(amount);
                self.auction_history.push(AuctionEntry {
                    seat: seat.clone(),
                    bid: AuctionBidKind::Bid { amount },
                });
                self.push_chatter(format!("{seat} bid {amount}."));
                self.advance_auction();
                format!("bid_{amount}")
            }

            PitchAction::Moon => {
                if self.phase != PitchPhase::Auction {
                    return Err(ActionError::IllegalMove(
                        "Moon bids are only allowed during the auction.".into(),
                    ));
                }
                if self.turn_idx != seat_idx {
                    return Err(ActionError::NotYourTurn(format!(
                        "It is {}'s turn to bid.",
                        self.seats[self.turn_idx]
                    )));
                }
                if !self.rules.allow_moon {
                    return Err(ActionError::IllegalMove(
                        "Shooting the moon is disabled by house rules.".into(),
                    ));
                }
                if self.high_bid_moon {
                    return Err(ActionError::IllegalMove(
                        "Someone has already bid Moon.".into(),
                    ));
                }
                self.push_checkpoint();
                self.pending_rewind = None;
                self.high_bidder = Some(seat_idx);
                self.high_bid = Some(self.rules.effective_max_bid());
                self.high_bid_moon = true;
                self.auction_history.push(AuctionEntry {
                    seat: seat.clone(),
                    bid: AuctionBidKind::Moon,
                });
                self.push_chatter(format!("{seat} shot the Moon!"));
                // Nobody can outbid Moon; move directly to trump selection.
                self.phase = PitchPhase::ChooseTrumpAndPartner;
                self.turn_idx = seat_idx;
                "bid_moon".to_string()
            }

            PitchAction::Pass => {
                if self.phase != PitchPhase::Auction {
                    return Err(ActionError::IllegalMove(
                        "Passing is only allowed during the auction.".into(),
                    ));
                }
                if self.turn_idx != seat_idx {
                    return Err(ActionError::NotYourTurn(format!(
                        "It is {}'s turn in the auction.",
                        self.seats[self.turn_idx]
                    )));
                }
                if self.rules.stick_dealer
                    && seat_idx == self.dealer_idx
                    && self.high_bidder.is_none()
                {
                    return Err(ActionError::IllegalMove(format!(
                        "Dealer is stuck and must bid at least {}.",
                        self.rules.effective_min_bid()
                    )));
                }
                self.push_checkpoint();
                self.pending_rewind = None;
                self.auction_history.push(AuctionEntry {
                    seat: seat.clone(),
                    bid: AuctionBidKind::Pass,
                });
                self.push_chatter(format!("{seat} passed."));
                let redealt = self.advance_auction();
                if redealt {
                    "all_passed_redealt".to_string()
                } else {
                    "passed".to_string()
                }
            }

            PitchAction::ChooseTrump {
                suit,
                call_partner_rank,
            } => {
                if self.phase != PitchPhase::ChooseTrumpAndPartner {
                    return Err(ActionError::IllegalMove(
                        "Trump selection is only allowed right after the auction.".into(),
                    ));
                }
                if self.high_bidder != Some(seat_idx) {
                    return Err(ActionError::NotYourTurn(
                        "Only the high bidder chooses trump and partner.".into(),
                    ));
                }

                let spec = if self.rules.call_partner {
                    let raw = call_partner_rank.as_deref().ok_or_else(|| {
                        ActionError::InvalidPayload(
                            "call_partner_rank is required when call_partner is enabled (e.g. \"ace\" or \"alone\")."
                                .into(),
                        )
                    })?;
                    Some(CalledPartnerSpec::parse(raw, self.rules.points_mode)?)
                } else {
                    None
                };

                self.push_checkpoint();
                self.pending_rewind = None;
                self.trump = Some(suit);
                self.called_partner_spec = spec;

                // High bidder picks up stock (up to 9 cards if larger, all of stock for 5-handed 9-card deal).
                if !self.stock.is_empty() {
                    let take = if self.stock.len() <= 9 {
                        self.stock.len()
                    } else {
                        9
                    };
                    let split_at = self.stock.len() - take;
                    let picked: Vec<Card> = self.stock.drain(split_at..).collect();
                    self.hands[seat_idx].extend(picked);
                }

                if self.rules.call_partner {
                    self.refresh_called_partner_owner();
                    if self.rules.reveal_partner_immediately {
                        self.partner_revealed = true;
                    }
                    let spec_label = spec
                        .map(|s| s.display_label(suit))
                        .unwrap_or_else(|| "Alone".to_string());
                    self.push_chatter(format!(
                        "{seat} named {} trump and called {spec_label}.",
                        suit.symbol()
                    ));
                } else {
                    self.partner_revealed = true;
                    self.partner_idx = match self.seats.len() {
                        4 => Some((seat_idx + 2) % 4),
                        _ => None,
                    };
                    self.going_alone = self.seats.len() == 5;
                    self.push_chatter(format!("{seat} named {} trump.", suit.symbol()));
                }

                self.exchanged = vec![false; self.seats.len()];
                self.phase = PitchPhase::Exchange;
                self.turn_idx = seat_idx;
                "trump_chosen".to_string()
            }

            PitchAction::Discard { card_ids } => {
                self.validate_discard(seat_idx, &card_ids)?;
                self.push_checkpoint();
                self.pending_rewind = None;

                let discard_set: HashSet<CardId> = card_ids.iter().copied().collect();
                let mut kept = Vec::with_capacity(self.hands[seat_idx].len());
                for card in self.hands[seat_idx].drain(..) {
                    if discard_set.contains(&card.id) {
                        self.discards.push(card);
                    } else {
                        kept.push(card);
                    }
                }
                self.hands[seat_idx] = kept;

                // Draw replacements from remaining stock if under keep_cards.
                if self.hands[seat_idx].len() < self.rules.keep_cards && !self.stock.is_empty() {
                    let need = self.rules.keep_cards - self.hands[seat_idx].len();
                    let trump = self.trump.expect("trump set during exchange");
                    let mode = self.rules.points_mode;
                    let trump_only = self.rules.effective_trump_only();
                    for _ in 0..need {
                        if let Some(c) = self.stock.pop() {
                            if trump_only && !is_trump(&c, trump, mode) {
                                self.discards.push(c);
                            } else {
                                self.hands[seat_idx].push(c);
                            }
                        }
                    }
                    if self.rules.call_partner {
                        self.refresh_called_partner_owner();
                    }
                }

                self.exchanged[seat_idx] = true;
                if self.exchanged.iter().all(|&d| d) {
                    if self.rules.call_partner {
                        self.refresh_called_partner_owner();
                    }
                    let leader = self.high_bidder.unwrap_or(self.left_of(self.dealer_idx));
                    if let Some(first_leader) = self.first_playable_seat_from(leader) {
                        self.phase = PitchPhase::Play;
                        self.trick_leader = Some(first_leader);
                        self.turn_idx = first_leader;
                        self.push_chatter(format!(
                            "Exchange complete — {} leads the first trick.",
                            self.seats[first_leader]
                        ));
                        "exchange_complete".to_string()
                    } else {
                        self.finish_and_score_hand();
                        "hand_scored".to_string()
                    }
                } else {
                    "discarded".to_string()
                }
            }

            PitchAction::PlayCard { card_id } => {
                if self.phase != PitchPhase::Play {
                    return Err(ActionError::IllegalMove(
                        "Cards can only be played during trick play.".into(),
                    ));
                }
                if self.turn_idx != seat_idx {
                    return Err(ActionError::NotYourTurn(format!(
                        "It is {}'s turn to play.",
                        self.seats[self.turn_idx]
                    )));
                }
                let legal = self.legal_play_card_ids(seat_idx);
                if !legal.contains(&card_id) {
                    if !self.hands[seat_idx].iter().any(|c| c.id == card_id) {
                        return Err(ActionError::IllegalMove(format!(
                            "Card {card_id} is not in your hand."
                        )));
                    }
                    if self.rules.effective_trump_only() {
                        return Err(ActionError::IllegalMove(
                            "Only trump cards can be played in trump-only Pitch.".into(),
                        ));
                    }
                    return Err(ActionError::IllegalMove(
                        "You must follow the led suit (including trump/jokers/off-jack/off-three when trump is led)."
                            .into(),
                    ));
                }

                self.push_checkpoint();
                self.pending_rewind = None;

                let pos = self.hands[seat_idx]
                    .iter()
                    .position(|c| c.id == card_id)
                    .expect("validated in hand");
                let card = self.hands[seat_idx].remove(pos);

                // Reveal partner if the called card was just played.
                if Some(card.id) == self.called_partner_card_id && !self.partner_revealed {
                    self.partner_revealed = true;
                    if Some(seat_idx) == self.high_bidder {
                        self.push_chatter(format!(
                            "{seat} played the called card ({}) — playing alone!",
                            card.short_label()
                        ));
                    } else {
                        self.push_chatter(format!(
                            "{seat} played the called card ({}) and is revealed as partner!",
                            card.short_label()
                        ));
                    }
                }

                self.current_trick.push(TrickPlay {
                    seat: seat.clone(),
                    card,
                });

                if let Some(next_idx) = self.next_seat_in_current_trick(seat_idx) {
                    self.turn_idx = next_idx;
                    "card_played".to_string()
                } else {
                    let trump = self.trump.expect("trump set");
                    let led_suit = effective_suit(&self.current_trick[0].card, trump, self.rules.points_mode);
                    let winner_idx = self.trick_winner_idx(&self.current_trick);
                    let winner_id = self.seats[winner_idx].clone();
                    let completed = CompletedTrick {
                        number: self.completed_tricks.len() + 1,
                        led_suit,
                        plays: std::mem::take(&mut self.current_trick),
                        winner: winner_id.clone(),
                    };
                    self.completed_tricks.push(completed);
                    self.push_chatter(format!(
                        "{winner_id} won trick {}.",
                        self.completed_tricks.len()
                    ));

                    let next_leader = if self.completed_tricks.len() >= self.rules.keep_cards {
                        None
                    } else {
                        self.first_playable_seat_from(winner_idx)
                    };

                    if let Some(leader_idx) = next_leader {
                        self.trick_leader = Some(leader_idx);
                        self.turn_idx = leader_idx;
                        "trick_completed".to_string()
                    } else {
                        self.finish_and_score_hand();
                        "hand_scored".to_string()
                    }
                }
            }

            PitchAction::NextHand => {
                if self.phase != PitchPhase::HandSummary {
                    return Err(ActionError::IllegalMove(
                        "Cannot start the next hand until the current hand is scored.".into(),
                    ));
                }
                self.dealer_idx = self.left_of(self.dealer_idx);
                self.hand_number += 1;
                self.setup_hand(true);
                self.push_chatter(format!(
                    "Starting hand {} — {} deals.",
                    self.hand_number, self.seats[self.dealer_idx]
                ));
                "next_hand_started".to_string()
            }
        };

        self.version += 1;
        debug_assert!(self.verify_conservation().is_ok());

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
        let viewer_idx = seat.as_ref().and_then(|s| self.seat_index(s));
        let your_hand: Vec<Card> = viewer_idx
            .map(|i| self.hands[i].clone())
            .unwrap_or_default();

        let hand_counts: BTreeMap<SeatId, usize> = self
            .seats
            .iter()
            .enumerate()
            .map(|(i, s)| (s.clone(), self.hands[i].len()))
            .collect();

        let exchange_done: BTreeMap<SeatId, bool> = self
            .seats
            .iter()
            .enumerate()
            .map(|(i, s)| (s.clone(), self.exchanged[i]))
            .collect();

        let mut tricks_won: BTreeMap<SeatId, usize> =
            self.seats.iter().map(|s| (s.clone(), 0)).collect();
        for t in &self.completed_tricks {
            *tricks_won.entry(t.winner.clone()).or_insert(0) += 1;
        }

        // Strict hidden-partner secrecy: non-partner seats & spectators NEVER see
        // an unrevealed partner's identity.
        let public_partner_seat: Option<SeatId> = if self.partner_revealed {
            self.partner_idx.map(|i| self.seats[i].clone())
        } else {
            None
        };
        let you_are_partner = viewer_idx.is_some() && viewer_idx == self.partner_idx;
        let visible_going_alone = if self.partner_revealed || viewer_idx == self.high_bidder {
            self.going_alone
        } else {
            false
        };

        let called_partner_label = match (self.called_partner_spec, self.trump) {
            (Some(spec), Some(t)) => Some(spec.display_label(t)),
            _ => None,
        };

        let active_seats: Vec<SeatId> = self
            .active_seat_indices()
            .into_iter()
            .map(|i| self.seats[i].clone())
            .collect();

        let state = json!({
            "hand_number": self.hand_number,
            "seats": self.seats,
            "dealer": self.seats[self.dealer_idx],
            "cutter": self.seats[self.cutter_idx()],
            "rules": self.rules,
            "your_hand": your_hand,
            "hand_counts": hand_counts,
            "stock_count": self.stock.len(),
            "discard_count": self.discards.len(),
            "auction": {
                "history": self.auction_history,
                "high_bidder": self.high_bidder.map(|i| self.seats[i].clone()),
                "high_bid": self.high_bid,
                "high_bid_moon": self.high_bid_moon,
                "turn": if self.phase == PitchPhase::Auction { Some(self.seats[self.turn_idx].clone()) } else { None },
            },
            "trump": self.trump,
            "called_partner_spec": self.called_partner_spec,
            "called_partner_label": called_partner_label,
            "partner_revealed": self.partner_revealed,
            "partner_seat": public_partner_seat,
            "you_are_partner": you_are_partner,
            "going_alone": visible_going_alone,
            "exchange_done": exchange_done,
            "trick_number": if self.phase == PitchPhase::Play { self.completed_tricks.len() + 1 } else { self.completed_tricks.len() },
            "current_trick": self.current_trick,
            "last_trick": self.completed_tricks.last(),
            "completed_tricks": self.completed_tricks,
            "tricks_won": tricks_won,
            "last_ledger": self.last_ledger,
            "ledger_history": self.ledger_history,
            "winner": self.winner,
            "pending_rewind": self.pending_rewind,
            "can_rewind": self.rules.allow_rewind && !self.rewind_stack.is_empty() && !self.finished,
            "chatter": self.chatter,
        });

        SeatView {
            kind: GameKind::Pitch,
            version: self.version,
            seat: seat.clone(),
            phase: self.phase.as_str().to_string(),
            active_seats,
            finished: self.finished,
            scores: self.scores.clone(),
            state,
            legal_actions: self.legal_actions_for(seat.as_ref()),
            summary: self.summary_text(),
        }
    }

    fn snapshot(&self) -> Value {
        serde_json::to_value(self).expect("PitchEngine serialization cannot fail")
    }
}

impl PitchEngine {
    fn finish_and_score_hand(&mut self) {
        let ledger = self.score_completed_hand();
        let summary_line = if ledger.bid_made {
            format!(
                "Hand {} scored: {} made bid ({} pts; defenders {} pts).",
                ledger.hand_number,
                ledger.high_bidder,
                ledger.bidding_team_points,
                ledger.defending_team_points
            )
        } else {
            format!(
                "Hand {} scored: {} set (got {} of {}; defenders {} pts).",
                ledger.hand_number,
                ledger.high_bidder,
                ledger.bidding_team_points,
                ledger.bid_amount,
                ledger.defending_team_points
            )
        };
        self.push_chatter(summary_line);
        self.ledger_history.push(ledger.clone());
        self.last_ledger = Some(ledger);
        self.phase = PitchPhase::HandSummary;
        self.turn_idx = self.dealer_idx;
    }

    /// Returns `true` if everyone passed and a redeal occurred.
    fn advance_auction(&mut self) -> bool {
        if self.auction_history.len() >= self.seats.len() {
            if let Some(bidder_idx) = self.high_bidder {
                self.phase = PitchPhase::ChooseTrumpAndPartner;
                self.turn_idx = bidder_idx;
                false
            } else {
                // Everyone passed — rotate dealer and redeal.
                self.dealer_idx = self.left_of(self.dealer_idx);
                self.setup_hand(false);
                self.push_chatter(format!(
                    "Everyone passed — redealing with {} as dealer.",
                    self.seats[self.dealer_idx]
                ));
                true
            }
        } else {
            self.turn_idx = self.left_of(self.turn_idx);
            false
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn five_seats() -> Vec<SeatId> {
        vec![
            "grandpa".into(),
            "may".into(),
            "frank".into(),
            "jo".into(),
            "sam".into(),
        ]
    }

    fn four_seats() -> Vec<SeatId> {
        vec!["north".into(), "east".into(), "south".into(), "west".into()]
    }

    fn six_seats() -> Vec<SeatId> {
        vec![
            "p1".into(),
            "p2".into(),
            "p3".into(),
            "p4".into(),
            "p5".into(),
            "p6".into(),
        ]
    }

    fn assert_card_conservation(engine: &PitchEngine) {
        engine
            .verify_conservation()
            .expect("all deck cards must be conserved uniquely");
    }

    fn collect_card_ids_in_json(v: &Value, out: &mut HashSet<CardId>) {
        match v {
            Value::Object(map) => {
                // Match serialized `Card { id, deck_index, face }` objects.
                if let (Some(Value::Number(id)), Some(Value::Object(_))) =
                    (map.get("id"), map.get("face"))
                {
                    if let Some(cid) = id.as_u64() {
                        out.insert(cid as CardId);
                    }
                }
                for val in map.values() {
                    collect_card_ids_in_json(val, out);
                }
            }
            Value::Array(arr) => {
                for item in arr {
                    collect_card_ids_in_json(item, out);
                }
            }
            _ => {}
        }
    }

    fn assert_secrecy(engine: &PitchEngine) {
        // Spectator view MUST NEVER expose any private hand, stock, or discard cards.
        let spec_view = engine.view_for(None);
        let mut spec_cards = HashSet::new();
        collect_card_ids_in_json(&spec_view.state, &mut spec_cards);
        let private_all: HashSet<CardId> = engine
            .hands
            .iter()
            .flat_map(|h| h.iter().map(|c| c.id))
            .chain(engine.stock.iter().map(|c| c.id))
            .chain(engine.discards.iter().map(|c| c.id))
            .collect();
        for cid in &private_all {
            assert!(
                !spec_cards.contains(cid),
                "Spectator view leaked private card {cid}!"
            );
        }
        assert_eq!(spec_view.state["your_hand"].as_array().unwrap().len(), 0);

        // Each seated player sees ONLY their own hand — never another seat's hand or stock.
        for (idx, seat_id) in engine.seats.iter().enumerate() {
            let view = engine.view_for(Some(seat_id.clone()));
            let mut visible = HashSet::new();
            collect_card_ids_in_json(&view.state, &mut visible);
            for (other_idx, other_hand) in engine.hands.iter().enumerate() {
                if other_idx == idx {
                    continue;
                }
                for card in other_hand {
                    assert!(
                        !visible.contains(&card.id),
                        "Seat {seat_id} leaked card {} from seat {}!",
                        card.id,
                        engine.seats[other_idx]
                    );
                }
            }
            for card in &engine.stock {
                assert!(
                    !visible.contains(&card.id),
                    "Seat {seat_id} leaked stock card {}!",
                    card.id
                );
            }
            for card in &engine.discards {
                assert!(
                    !visible.contains(&card.id),
                    "Seat {seat_id} leaked discarded card {}!",
                    card.id
                );
            }

            // Unrevealed partner secrecy: non-partner seats never see partner_seat.
            if !engine.partner_revealed {
                assert!(
                    view.state["partner_seat"].is_null(),
                    "Unrevealed partner_seat leaked to {seat_id}!"
                );
                if Some(idx) != engine.partner_idx {
                    assert_eq!(view.state["you_are_partner"], Value::Bool(false));
                }
            }
        }
    }

    /// Pick legal discard IDs for a seat to satisfy current Pitch rules.
    fn choose_legal_discards(engine: &PitchEngine, seat_idx: usize) -> Vec<CardId> {
        let trump = engine.trump.unwrap();
        let mode = engine.rules.points_mode;
        let hand = &engine.hands[seat_idx];
        let trump_count = hand.iter().filter(|c| is_trump(c, trump, mode)).count();
        let need_drop = if engine.rules.effective_trump_only() {
            hand.len().saturating_sub(trump_count.min(engine.rules.keep_cards))
        } else {
            hand.len().saturating_sub(engine.rules.keep_cards)
        };
        let mut candidates: Vec<&Card> = hand
            .iter()
            .filter(|c| Some(c.id) != engine.called_partner_card_id)
            .collect();
        // Sort non-trump first, then non-point trump, then point trump last.
        candidates.sort_by_key(|c| {
            let t = is_trump(c, trump, mode) as u8;
            let p = is_point_trump_card(c, trump, mode) as u8;
            (t, p, c.id)
        });
        candidates.into_iter().take(need_drop).map(|c| c.id).collect()
    }

    #[test]
    fn trump_ranking_order_is_strictly_17_cards() {
        let deck = DeckSpec::PITCH_54.build();
        let trump = Suit::Hearts;
        let mut trumps: Vec<(u8, String)> = deck
            .iter()
            .filter_map(|c| trump_strength(c, trump, PointsMode::Thirteen).map(|s| (s, c.short_label())))
            .collect();
        trumps.sort_by(|a, b| b.0.cmp(&a.0));
        let labels: Vec<&str> = trumps.iter().map(|(_, l)| l.as_str()).collect();
        assert_eq!(
            labels,
            vec![
                "A♥", "K♥", "Q♥", "J♥", "J♦", "Hi★", "Lo☆", "10♥", "9♥", "8♥", "7♥", "6♥", "5♥",
                "4♥", "3♥", "3♦", "2♥"
            ]
        );
    }

    #[test]
    fn full_five_handed_hand_scoring_rewind_and_snapshot_roundtrip() {
        let mut rules = PitchRules::default();
        rules.seed = Some(42);
        let mut engine = PitchEngine::new(five_seats(), rules).unwrap();
        assert_card_conservation(&engine);
        assert_secrecy(&engine);

        // 1. Cut ritual (cutter is right of dealer: sam)
        let v0 = engine.view_for(Some("sam".into()));
        assert_eq!(v0.phase, "cut");
        assert_eq!(v0.active_seats, vec!["sam".to_string()]);
        assert_eq!(v0.state["stock_count"], 54);

        let r = engine
            .apply_action(
                "sam".into(),
                Some(engine.version()),
                json!({"action": "cut", "top_half_toward_dealer": true}),
            )
            .unwrap();
        assert_eq!(r.event, "deck_cut_and_dealt");
        assert_card_conservation(&engine);
        assert_secrecy(&engine);

        // 2. Auction: may bids 7, frank passes, jo bids 8, sam passes, grandpa passes -> jo wins at 8!
        for (seat, act) in [
            ("may", json!({"action": "bid", "amount": 7})),
            ("frank", json!({"action": "pass"})),
            ("jo", json!({"action": "bid", "amount": 8})),
            ("sam", json!({"action": "pass"})),
            ("grandpa", json!({"action": "pass"})),
        ] {
            engine
                .apply_action(seat.into(), Some(engine.version()), act)
                .unwrap();
            assert_card_conservation(&engine);
            assert_secrecy(&engine);
        }

        // 3. Choose trump & partner (pick a trump suit where someone ELSE holds the Ace so we verify hidden->revealed partner!)
        let jo_idx = engine.seat_index("jo").unwrap();
        let chosen_suit = Suit::ALL
            .into_iter()
            .find(|&s| {
                // Ensure another seat holds Ace of s (not jo and not in stock).
                engine.hands.iter().enumerate().any(|(i, h)| {
                    i != jo_idx
                        && h.iter().any(|c| {
                            matches!(c.face, CardFace::Standard { suit, rank } if suit == s && rank == Rank::Ace)
                        })
                })
            })
            .expect("some suit has Ace held by a non-bidder");

        engine
            .apply_action(
                "jo".into(),
                Some(engine.version()),
                json!({"action": "choose_trump", "suit": chosen_suit, "call_partner_rank": "ace"}),
            )
            .unwrap();
        assert_card_conservation(&engine);
        assert_secrecy(&engine);

        let partner_idx = engine.partner_idx.expect("another seat holds the called Ace");
        let partner_seat = engine.seats[partner_idx].clone();
        assert_ne!(partner_seat, "jo");
        assert!(!engine.partner_revealed);

        // Non-partner seats and spectator must NOT see partner_seat before Ace is played!
        for s in &engine.seats {
            let v = engine.view_for(Some(s.clone()));
            assert!(v.state["partner_seat"].is_null());
            assert_eq!(v.state["you_are_partner"], Value::Bool(s == &partner_seat));
        }
        assert!(engine.view_for(None).state["partner_seat"].is_null());

        // 4. Exchange: everyone discards down to 6 cards!
        for i in 0..5 {
            let s = engine.seats[i].clone();
            let drop_ids = choose_legal_discards(&engine, i);
            engine
                .apply_action(
                    s,
                    Some(engine.version()),
                    json!({"action": "discard", "card_ids": drop_ids}),
                )
                .unwrap();
            assert_card_conservation(&engine);
            assert_secrecy(&engine);
        }
        assert_eq!(engine.phase, PitchPhase::Play);
        for h in &engine.hands {
            assert!(h.len() <= 6);
            assert!(
                h.iter().all(|c| is_trump(c, chosen_suit, PointsMode::Thirteen)),
                "default 13-pt Pitch is trump-only; no non-trump card may enter Play"
            );
        }

        // Snapshot & restore mid-play round-trip check!
        let snap = engine.snapshot();
        let restored = restore(snap).unwrap();
        assert_eq!(restored.version(), engine.version());
        assert_eq!(
            restored.view_for(Some("jo".into())).state["your_hand"],
            engine.view_for(Some("jo".into())).state["your_hand"]
        );

        // Test agreed rewind on the very first card play!
        let pre_play_version = engine.version();
        let leader = engine.seats[engine.turn_idx].clone();
        let first_card = engine.legal_play_card_ids(engine.turn_idx)[0];
        engine
            .apply_action(
                leader.clone(),
                Some(pre_play_version),
                json!({"action": "play_card", "card_id": first_card}),
            )
            .unwrap();
        assert_eq!(engine.current_trick.len(), 1);
        assert_card_conservation(&engine);

        // Leader proposes rewind; host ("grandpa") approves -> host + proposer rewinds 1 play!
        let proposer = leader.clone();
        engine
            .apply_action(
                proposer.clone(),
                Some(engine.version()),
                json!({"action": "propose_rewind", "reason": "misclick"}),
            )
            .unwrap();
        let approver = if proposer == "grandpa" {
            "may"
        } else {
            "grandpa"
        };
        let rew = engine
            .apply_action(
                approver.into(),
                Some(engine.version()),
                json!({"action": "approve_rewind"}),
            )
            .unwrap();
        if rew.event != "rewound" {
            // If proposer was host, need majority (3 of 5).
            engine
                .apply_action(
                    "frank".into(),
                    Some(engine.version()),
                    json!({"action": "approve_rewind"}),
                )
                .unwrap();
        }
        assert_eq!(engine.current_trick.len(), 0);
        assert!(engine.version() > pre_play_version);
        assert_card_conservation(&engine);

        // Check what a returning player can reconstruct after each play.
        let mut played = Vec::new();
        let mut saw_reveal = false;
        while engine.phase == PitchPhase::Play {
            let turn = engine.turn_idx;
            let seat = engine.seats[turn].clone();
            let legal = engine.legal_play_card_ids(turn);
            assert!(!legal.is_empty());
            let card_id = legal[0];
            let was_revealed = engine.partner_revealed;
            played.push((seat.clone(), json!(card_id)));
            engine
                .apply_action(
                    seat,
                    Some(engine.version()),
                    json!({"action": "play_card", "card_id": card_id}),
                )
                .unwrap();
            let restored = restore(engine.snapshot()).unwrap();
            let public = restored.view_for(None).state;
            let history = public["completed_tricks"].as_array().unwrap();
            assert_eq!(history.last().unwrap_or(&Value::Null), &public["last_trick"]);
            let visible: Vec<_> = history
                .iter()
                .flat_map(|t| t["plays"].as_array().unwrap())
                .chain(public["current_trick"].as_array().unwrap())
                .map(|p| (p["seat"].as_str().unwrap().to_string(), p["card"]["id"].clone()))
                .collect();
            assert_eq!(visible, played);
            assert_eq!(
                public["completed_tricks"],
                engine.view_for(Some(partner_seat.clone())).state["completed_tricks"]
            );
            if !was_revealed && engine.partner_revealed {
                saw_reveal = true;
                // Now every seat and spectator sees partner_seat!
                assert_eq!(
                    engine.view_for(None).state["partner_seat"],
                    Value::String(partner_seat.clone())
                );
            }
            assert_card_conservation(&engine);
            assert_secrecy(&engine);
        }
        assert!(saw_reveal, "partner must be revealed when called Ace is played");
        assert_eq!(engine.phase, PitchPhase::HandSummary);

        // 6. Inspect 13-point scoring ledger: total awarded points MUST equal 13!
        let ledger = engine.last_ledger.as_ref().expect("ledger populated");
        assert_eq!(ledger.awards.len(), 9);
        assert_eq!(
            ledger.total_awarded_points, 13,
            "all 13 points must be awarded: {:?}",
            ledger.awards
        );
        assert_eq!(
            ledger.bidding_team_points + ledger.defending_team_points,
            13
        );

        // 7. Next hand rotates dealer cleanly!
        let old_dealer = engine.dealer_idx;
        engine
            .apply_action(
                "grandpa".into(),
                Some(engine.version()),
                json!({"action": "next_hand"}),
            )
            .unwrap();
        assert_eq!(engine.dealer_idx, (old_dealer + 1) % 5);
        assert_eq!(engine.hand_number, 2);
        assert_eq!(engine.phase, PitchPhase::Cut);
        assert_eq!(engine.view_for(None).state["completed_tricks"], json!([]));
        assert_card_conservation(&engine);
    }

    #[test]
    fn bad_actions_are_atomic_with_zero_state_mutation() {
        let mut rules = PitchRules::default();
        rules.enable_cut_ritual = false;
        rules.trump_only = false;
        rules.seed = Some(77);
        let mut engine = PitchEngine::new(five_seats(), rules).unwrap();
        let before = engine.snapshot();

        // Stale version rejected.
        let err = engine
            .apply_action("may".into(), Some(999), json!({"action": "pass"}))
            .unwrap_err();
        assert!(matches!(err, ActionError::StaleVersion(_)));
        assert_eq!(engine.snapshot(), before);

        // Spectator rejected.
        let err = engine
            .apply_action("intruder".into(), Some(engine.version()), json!({"action": "pass"}))
            .unwrap_err();
        assert!(matches!(err, ActionError::Unauthorized(_)));
        assert_eq!(engine.snapshot(), before);

        // Wrong turn rejected.
        let err = engine
            .apply_action("grandpa".into(), Some(engine.version()), json!({"action": "pass"}))
            .unwrap_err();
        assert!(matches!(err, ActionError::NotYourTurn(_)));
        assert_eq!(engine.snapshot(), before);

        // Out-of-range bid rejected.
        let err = engine
            .apply_action(
                "may".into(),
                Some(engine.version()),
                json!({"action": "bid", "amount": 2}),
            )
            .unwrap_err();
        assert!(matches!(err, ActionError::IllegalMove(_)));
        assert_eq!(engine.snapshot(), before);

        // Advance into Play and test illegal follow-suit rejection!
        engine
            .apply_action(
                "may".into(),
                Some(engine.version()),
                json!({"action": "bid", "amount": 6}),
            )
            .unwrap();
        for s in ["frank", "jo", "sam", "grandpa"] {
            engine
                .apply_action(s.into(), Some(engine.version()), json!({"action": "pass"}))
                .unwrap();
        }
        engine
            .apply_action(
                "may".into(),
                Some(engine.version()),
                json!({"action": "choose_trump", "suit": "hearts", "call_partner_rank": "alone"}),
            )
            .unwrap();
        for i in 0..5 {
            let s = engine.seats[i].clone();
            let d = choose_legal_discards(&engine, i);
            engine
                .apply_action(s, Some(engine.version()), json!({"action": "discard", "card_ids": d}))
                .unwrap();
        }
        assert_eq!(engine.phase, PitchPhase::Play);

        // Find a trick moment where the active seat has BOTH legal and illegal cards.
        let mut tested_illegal_follow = false;
        while engine.phase == PitchPhase::Play {
            let turn = engine.turn_idx;
            let seat = engine.seats[turn].clone();
            let legal = engine.legal_play_card_ids(turn);
            if !tested_illegal_follow {
                if let Some(illegal_card) = engine.hands[turn]
                    .iter()
                    .find(|c| !legal.contains(&c.id))
                    .map(|c| c.id)
                {
                    let snap_before = engine.snapshot();
                    let err = engine
                        .apply_action(
                            seat.clone(),
                            Some(engine.version()),
                            json!({"action": "play_card", "card_id": illegal_card}),
                        )
                        .unwrap_err();
                    assert!(matches!(err, ActionError::IllegalMove(_)));
                    assert_eq!(engine.snapshot(), snap_before);
                    tested_illegal_follow = true;
                }
            }
            engine
                .apply_action(
                    seat,
                    Some(engine.version()),
                    json!({"action": "play_card", "card_id": legal[0]}),
                )
                .unwrap();
        }
        assert!(tested_illegal_follow, "expected to exercise illegal follow-suit check");
    }

    #[test]
    fn low_to_captor_vs_low_to_holder_and_partner_in_bidder_hand() {
        // Test low_to_captor = false vs true with identical seed!
        let run_with_low_rule = |low_to_captor: bool| -> PointAward {
            let mut rules = PitchRules::default();
            rules.enable_cut_ritual = false;
            rules.low_to_captor = low_to_captor;
            rules.seed = Some(101);
            let mut engine = PitchEngine::new(five_seats(), rules).unwrap();

            engine
                .apply_action(
                    "may".into(),
                    Some(engine.version()),
                    json!({"action": "bid", "amount": 5}),
                )
                .unwrap();
            for s in ["frank", "jo", "sam", "grandpa"] {
                engine
                    .apply_action(s.into(), Some(engine.version()), json!({"action": "pass"}))
                    .unwrap();
            }
            // Pick a card that may holds (after stock pickup) so bidder plays alone!
            engine
                .apply_action(
                    "may".into(),
                    Some(engine.version()),
                    json!({"action": "choose_trump", "suit": "spades", "call_partner_rank": "ace"}),
                )
                .unwrap();
            for i in 0..5 {
                let s = engine.seats[i].clone();
                let d = choose_legal_discards(&engine, i);
                engine
                    .apply_action(s, Some(engine.version()), json!({"action": "discard", "card_ids": d}))
                    .unwrap();
            }
            while engine.phase == PitchPhase::Play {
                let turn = engine.turn_idx;
                let s = engine.seats[turn].clone();
                let cid = engine.legal_play_card_ids(turn)[0];
                engine
                    .apply_action(s, Some(engine.version()), json!({"action": "play_card", "card_id": cid}))
                    .unwrap();
            }
            engine
                .last_ledger
                .unwrap()
                .awards
                .into_iter()
                .find(|a| a.category == "low")
                .unwrap()
        };

        let low_captor = run_with_low_rule(true);
        let low_holder = run_with_low_rule(false);
        assert_eq!(low_captor.card, low_holder.card);
        assert_eq!(low_holder.won_by, low_holder.played_by);
        assert!(low_captor.won_by.is_some());
    }

    #[test]
    fn all_pass_redeals_and_stick_dealer_enforces_bid() {
        // Without stick_dealer: all pass -> redeal with next dealer.
        let mut rules = PitchRules::default();
        rules.enable_cut_ritual = false;
        rules.stick_dealer = false;
        rules.seed = Some(5);
        let mut engine = PitchEngine::new(five_seats(), rules).unwrap();
        assert_eq!(engine.dealer_idx, 0);
        for s in ["may", "frank", "jo", "sam", "grandpa"] {
            let res = engine
                .apply_action(s.into(), Some(engine.version()), json!({"action": "pass"}))
                .unwrap();
            if s == "grandpa" {
                assert_eq!(res.event, "all_passed_redealt");
            }
        }
        assert_eq!(engine.dealer_idx, 1);
        assert_eq!(engine.phase, PitchPhase::Auction);
        assert_card_conservation(&engine);

        // With stick_dealer: dealer cannot pass if everyone else passed.
        let mut stuck_rules = PitchRules::default();
        stuck_rules.enable_cut_ritual = false;
        stuck_rules.stick_dealer = true;
        stuck_rules.seed = Some(5);
        let mut stuck = PitchEngine::new(five_seats(), stuck_rules).unwrap();
        for s in ["may", "frank", "jo", "sam"] {
            stuck
                .apply_action(s.into(), Some(stuck.version()), json!({"action": "pass"}))
                .unwrap();
        }
        let err = stuck
            .apply_action("grandpa".into(), Some(stuck.version()), json!({"action": "pass"}))
            .unwrap_err();
        assert!(matches!(err, ActionError::IllegalMove(_)));
        stuck
            .apply_action(
                "grandpa".into(),
                Some(stuck.version()),
                json!({"action": "bid", "amount": 5}),
            )
            .unwrap();
        assert_eq!(stuck.phase, PitchPhase::ChooseTrumpAndPartner);
    }

    #[test]
    fn four_player_replacement_draw_and_six_player_variants() {
        // 4-player 10-point Pitch with stock replacement drawing!
        let mut rules4 = PitchRules::default();
        rules4.points_mode = PointsMode::Ten;
        rules4.enable_cut_ritual = false;
        rules4.call_partner = false;
        rules4.seed = Some(19);
        let mut e4 = PitchEngine::new(four_seats(), rules4).unwrap();
        assert_card_conservation(&e4);

        e4.apply_action("east".into(), Some(e4.version()), json!({"action": "bid", "amount": 6}))
            .unwrap();
        for s in ["south", "west", "north"] {
            e4.apply_action(s.into(), Some(e4.version()), json!({"action": "pass"}))
                .unwrap();
        }
        e4.apply_action(
            "east".into(),
            Some(e4.version()),
            json!({"action": "choose_trump", "suit": "clubs"}),
        )
        .unwrap();
        // 4*9 = 36 dealt, 18 stock -> bidder took 9, 9 remain in stock!
        assert_eq!(e4.stock.len(), 9);

        // A non-bidder discards ALL non-trumps (leaving < 6 cards) and draws replacements from stock!
        let trump = e4.trump.unwrap();
        let south_non_trumps: Vec<CardId> = e4.hands[2]
            .iter()
            .filter(|c| !is_trump(c, trump, PointsMode::Ten))
            .map(|c| c.id)
            .collect();
        if south_non_trumps.len() > 3 {
            e4.apply_action(
                "south".into(),
                Some(e4.version()),
                json!({"action": "discard", "card_ids": south_non_trumps}),
            )
            .unwrap();
            assert!(e4.hands[2].len() <= 6);
            assert!(
                e4.hands[2]
                    .iter()
                    .all(|c| is_trump(c, trump, PointsMode::Ten)),
                "trump-only replacement draw keeps only drawn trump cards"
            );
            assert!(e4.stock.len() < 9);
            assert_card_conservation(&e4);
        }

        // 6-player 13-point Pitch (6*9 = 54, 0 stock)
        let mut rules6 = PitchRules::default();
        rules6.enable_cut_ritual = false;
        rules6.call_partner = false;
        rules6.seed = Some(23);
        let e6 = PitchEngine::new(six_seats(), rules6).unwrap();
        assert_eq!(e6.stock.len(), 0);
        assert_card_conservation(&e6);
        assert_secrecy(&e6);

        // Classic 3-point Pitch (52-card deck)
        let mut rules3 = PitchRules::default();
        rules3.points_mode = PointsMode::Three;
        rules3.enable_cut_ritual = false;
        rules3.call_partner = false;
        rules3.seed = Some(31);
        let e3 = PitchEngine::new(four_seats(), rules3).unwrap();
        assert_eq!(e3.rules.effective_max_bid(), 3);
        assert_card_conservation(&e3);
    }

    #[test]
    fn bidder_holding_called_partner_card_plays_alone() {
        let mut rules = PitchRules::default();
        rules.enable_cut_ritual = false;
        rules.seed = Some(88);
        let mut engine = PitchEngine::new(five_seats(), rules).unwrap();

        engine
            .apply_action("may".into(), Some(engine.version()), json!({"action": "moon"}))
            .unwrap();
        assert_eq!(engine.phase, PitchPhase::ChooseTrumpAndPartner);

        // Pick a suit where `may` already holds a rank (say her first standard card).
        let (suit, rank_str) = engine.hands[1]
            .iter()
            .find_map(|c| match c.face {
                CardFace::Standard { suit, rank } => {
                    let r = serde_json::to_value(rank).unwrap();
                    Some((suit, r.as_str().unwrap().to_string()))
                }
                _ => None,
            })
            .unwrap();

        engine
            .apply_action(
                "may".into(),
                Some(engine.version()),
                json!({"action": "choose_trump", "suit": suit, "call_partner_rank": rank_str}),
            )
            .unwrap();
        assert!(engine.going_alone);
        assert!(engine.partner_idx.is_none());
        // Bidder knows they are going alone; other seats do NOT know yet until card is played!
        assert_eq!(
            engine.view_for(Some("may".into())).state["going_alone"],
            Value::Bool(true)
        );
        assert_eq!(
            engine.view_for(Some("frank".into())).state["going_alone"],
            Value::Bool(false)
        );
        assert_card_conservation(&engine);
    }

    #[test]
    fn off_jack_off_three_and_jokers_follow_trump_suit_and_win_in_order() {
        let deck = DeckSpec::PITCH_54.build();
        let find_std = |s: Suit, r: Rank| {
            *deck
                .iter()
                .find(|c| matches!(c.face, CardFace::Standard { suit, rank } if suit == s && rank == r))
                .unwrap()
        };
        let hi_joker = *deck
            .iter()
            .find(|c| matches!(c.face, CardFace::Joker { joker: JokerKind::High }))
            .unwrap();
        let lo_joker = *deck
            .iter()
            .find(|c| matches!(c.face, CardFace::Joker { joker: JokerKind::Low }))
            .unwrap();

        let trump = Suit::Hearts;
        let off_jack = find_std(Suit::Diamonds, Rank::Jack);
        let off_three = find_std(Suit::Diamonds, Rank::Three);
        let heart_two = find_std(Suit::Hearts, Rank::Two);
        let heart_three = find_std(Suit::Hearts, Rank::Three);
        let heart_ten = find_std(Suit::Hearts, Rank::Ten);
        let heart_jack = find_std(Suit::Hearts, Rank::Jack);
        let spade_ace = find_std(Suit::Spades, Rank::Ace);
        let diamond_king = find_std(Suit::Diamonds, Rank::King);
        let club_ace = find_std(Suit::Clubs, Rank::Ace);

        // Effective suit checks: Off-Jack, Off-Three, Hi-Joker, Lo-Joker are ALL Hearts!
        assert_eq!(effective_suit(&off_jack, trump, PointsMode::Thirteen), Suit::Hearts);
        assert_eq!(effective_suit(&off_three, trump, PointsMode::Thirteen), Suit::Hearts);
        assert_eq!(effective_suit(&hi_joker, trump, PointsMode::Thirteen), Suit::Hearts);
        assert_eq!(effective_suit(&lo_joker, trump, PointsMode::Thirteen), Suit::Hearts);
        // Ordinary Diamonds remain Diamonds.
        assert_eq!(effective_suit(&diamond_king, trump, PointsMode::Thirteen), Suit::Diamonds);

        // Construct a clean controlled Play state (all-suits variant) to verify follow-suit enforcement & trick ranking.
        let mut rules = PitchRules::default();
        rules.enable_cut_ritual = false;
        rules.trump_only = false;
        rules.seed = Some(1);
        let mut engine = PitchEngine::new(five_seats(), rules).unwrap();
        engine.phase = PitchPhase::Play;
        engine.trump = Some(Suit::Hearts);
        engine.high_bidder = Some(0);
        engine.high_bid = Some(6);
        engine.turn_idx = 0;

        // Place specific cards in hands and rest in discards to preserve 54-card conservation.
        let used_ids: HashSet<CardId> = [
            heart_two.id,
            off_jack.id,
            spade_ace.id,
            hi_joker.id,
            lo_joker.id,
            off_three.id,
            club_ace.id,
            heart_three.id,
            heart_ten.id,
            heart_jack.id,
            diamond_king.id,
        ]
        .into_iter()
        .collect();
        engine.stock.clear();
        engine.discards = deck.into_iter().filter(|c| !used_ids.contains(&c.id)).collect();
        engine.hands = vec![
            vec![heart_two, diamond_king],
            vec![off_jack, spade_ace],
            vec![hi_joker, club_ace],
            vec![lo_joker, heart_ten],
            vec![off_three, heart_three],
        ];
        // Put heart_jack in discards so all 54 cards are accounted for.
        engine.discards.push(heart_jack);
        assert_card_conservation(&engine);

        // Trick 1: Grandpa leads 2♥ (trump).
        engine
            .apply_action("grandpa".into(), Some(engine.version()), json!({"action": "play_card", "card_id": heart_two.id}))
            .unwrap();
        // May holds Off-Jack (J♦) + A♠. Playing A♠ MUST fail because J♦ belongs to trump!
        let err = engine
            .apply_action("may".into(), Some(engine.version()), json!({"action": "play_card", "card_id": spade_ace.id}))
            .unwrap_err();
        assert!(matches!(err, ActionError::IllegalMove(_)));
        // Playing Off-Jack succeeds and beats 2♥!
        engine
            .apply_action("may".into(), Some(engine.version()), json!({"action": "play_card", "card_id": off_jack.id}))
            .unwrap();
        // Frank holds Hi-Joker + A♣. Playing A♣ MUST fail because Hi-Joker belongs to trump!
        let err = engine
            .apply_action("frank".into(), Some(engine.version()), json!({"action": "play_card", "card_id": club_ace.id}))
            .unwrap_err();
        assert!(matches!(err, ActionError::IllegalMove(_)));
        engine
            .apply_action("frank".into(), Some(engine.version()), json!({"action": "play_card", "card_id": hi_joker.id}))
            .unwrap();
        // Jo plays Low Joker (loses to Hi-Joker & Off-Jack).
        engine
            .apply_action("jo".into(), Some(engine.version()), json!({"action": "play_card", "card_id": lo_joker.id}))
            .unwrap();
        // Sam plays Off-Three (beats 2♥, loses to Off-Jack).
        engine
            .apply_action("sam".into(), Some(engine.version()), json!({"action": "play_card", "card_id": off_three.id}))
            .unwrap();

        // Off-Jack (13) > High Joker (12) > Low Joker (11) > Off-Three (2) > 2♥ (1) -> May wins!
        assert_eq!(engine.completed_tricks[0].winner, "may");
        assert_eq!(engine.turn_idx, 1);

        // Verify void-in-Diamonds: if Grandpa leads K♦ and Sam holds only 3♥ (no Diamonds), Sam can play 3♥.
        // Swap trick 2: May leads A♠, Frank plays A♣, Jo plays 10♥ (trumps in!), Sam plays 3♥, Grandpa plays K♦ -> Jo wins with 10♥!
        engine
            .apply_action("may".into(), Some(engine.version()), json!({"action": "play_card", "card_id": spade_ace.id}))
            .unwrap();
        engine
            .apply_action("frank".into(), Some(engine.version()), json!({"action": "play_card", "card_id": club_ace.id}))
            .unwrap();
        engine
            .apply_action("jo".into(), Some(engine.version()), json!({"action": "play_card", "card_id": heart_ten.id}))
            .unwrap();
        engine
            .apply_action("sam".into(), Some(engine.version()), json!({"action": "play_card", "card_id": heart_three.id}))
            .unwrap();
        engine
            .apply_action("grandpa".into(), Some(engine.version()), json!({"action": "play_card", "card_id": diamond_king.id}))
            .unwrap();
        assert_eq!(engine.completed_tricks[1].winner, "jo");
        assert_card_conservation(&engine);
    }

    #[test]
    fn public_create_default_rules_target_score_finish_and_twenty_seed_invariants() {
        // Verify public API default_rules() -> create() -> restore() works seamlessly.
        let dr = default_rules();
        let boxed = create(five_seats(), dr).unwrap();
        assert_eq!(boxed.kind(), GameKind::Pitch);
        let restored = restore(boxed.snapshot()).unwrap();
        assert_eq!(restored.version(), boxed.version());

        // Verify finishing at target_score sets finished=true and blocks further actions with GameOver.
        let mut fast_rules = PitchRules::default();
        fast_rules.target_score = 5;
        fast_rules.enable_cut_ritual = false;
        fast_rules.seed = Some(12);
        let mut fast = PitchEngine::new(five_seats(), fast_rules).unwrap();
        fast.apply_action("may".into(), Some(fast.version()), json!({"action": "bid", "amount": 5}))
            .unwrap();
        for s in ["frank", "jo", "sam", "grandpa"] {
            fast.apply_action(s.into(), Some(fast.version()), json!({"action": "pass"}))
                .unwrap();
        }
        fast.apply_action(
            "may".into(),
            Some(fast.version()),
            json!({"action": "choose_trump", "suit": "hearts", "call_partner_rank": "ace"}),
        )
        .unwrap();
        for i in 0..5 {
            let s = fast.seats[i].clone();
            let d = choose_legal_discards(&fast, i);
            fast.apply_action(s, Some(fast.version()), json!({"action": "discard", "card_ids": d}))
                .unwrap();
        }
        let mut last_res = None;
        while fast.phase == PitchPhase::Play {
            let turn = fast.turn_idx;
            let s = fast.seats[turn].clone();
            let cid = fast.legal_play_card_ids(turn)[0];
            last_res = Some(
                fast.apply_action(s, Some(fast.version()), json!({"action": "play_card", "card_id": cid}))
                    .unwrap(),
            );
        }
        let res = last_res.unwrap();
        assert!(res.finished);
        assert!(res.final_scores.is_some());
        assert!(fast.is_finished());
        let err = fast
            .apply_action("grandpa".into(), Some(fast.version()), json!({"action": "next_hand"}))
            .unwrap_err();
        assert!(matches!(err, ActionError::GameOver(_)));

        // Stress test across 20 deterministic seeds: conservation + secrecy + full 13-point ledger!
        for seed in 1..=20u64 {
            let mut rules = PitchRules::default();
            rules.seed = Some(seed);
            let mut engine = PitchEngine::new(five_seats(), rules).unwrap();
            assert_card_conservation(&engine);
            assert_secrecy(&engine);

            // Alternate cut vs decline across seeds.
            let cutter = engine.seats[engine.turn_idx].clone();
            let cut_action = if seed % 2 == 0 {
                json!({"action": "cut", "top_half_toward_dealer": seed % 4 == 0})
            } else {
                json!({"action": "decline"})
            };
            engine
                .apply_action(cutter, Some(engine.version()), cut_action)
                .unwrap();
            assert_card_conservation(&engine);
            assert_secrecy(&engine);

            // Auction
            engine
                .apply_action(
                    engine.seats[engine.turn_idx].clone(),
                    Some(engine.version()),
                    json!({"action": "bid", "amount": 6}),
                )
                .unwrap();
            while engine.phase == PitchPhase::Auction {
                let s = engine.seats[engine.turn_idx].clone();
                engine
                    .apply_action(s, Some(engine.version()), json!({"action": "pass"}))
                    .unwrap();
            }

            // Choose trump & partner
            let bidder = engine.seats[engine.high_bidder.unwrap()].clone();
            let suit = Suit::ALL[(seed as usize) % 4];
            engine
                .apply_action(
                    bidder,
                    Some(engine.version()),
                    json!({"action": "choose_trump", "suit": suit, "call_partner_rank": "ace"}),
                )
                .unwrap();
            assert_card_conservation(&engine);
            assert_secrecy(&engine);

            // Exchange
            for i in 0..5 {
                let s = engine.seats[i].clone();
                let d = choose_legal_discards(&engine, i);
                engine
                    .apply_action(s, Some(engine.version()), json!({"action": "discard", "card_ids": d}))
                    .unwrap();
                assert_card_conservation(&engine);
                assert_secrecy(&engine);
            }

            // Play all tricks (every played card MUST be trump under default trump-only rules!)
            while engine.phase == PitchPhase::Play {
                let turn = engine.turn_idx;
                let s = engine.seats[turn].clone();
                let legal = engine.legal_play_card_ids(turn);
                assert!(!legal.is_empty());
                let cid = legal[0];
                let card = engine.hands[turn].iter().find(|c| c.id == cid).copied().unwrap();
                assert!(
                    is_trump(&card, suit, PointsMode::Thirteen),
                    "seed {seed}: non-trump card {:?} was offered as legal in trump-only Play!",
                    card
                );
                engine
                    .apply_action(s, Some(engine.version()), json!({"action": "play_card", "card_id": cid}))
                    .unwrap();
                assert_card_conservation(&engine);
                assert_secrecy(&engine);
            }

            let ledger = engine.last_ledger.as_ref().unwrap();
            assert_eq!(
                ledger.bidding_team_points + ledger.defending_team_points,
                ledger.total_awarded_points
            );
            // Unless a single seat literally drew 7+ point trumps in one hand and had to discard 1
            // as an enforced last resort, every 5-handed 13-point hand awards all 13 points!
            let discarded_point_cards = engine
                .discards
                .iter()
                .filter(|c| is_point_trump_card(c, suit, PointsMode::Thirteen))
                .count();
            if discarded_point_cards == 0 {
                assert_eq!(
                    ledger.total_awarded_points, 13,
                    "seed {seed} expected 13 awarded points, got {:?}",
                    ledger.awards
                );
            }
        }
    }

    #[test]
    fn called_king_and_six_point_trumps_fit_the_exchange() {
        let mut game = PitchEngine::new(five_seats(), PitchRules::default()).unwrap();
        let deck = DeckSpec::PITCH_54.build();
        let hand = [
            "3♥", "Lo☆", "8♣", "5♦", "8♥", "7♦", "A♥", "10♠", "Q♣",
            "J♣", "J♦", "6♣", "3♦", "10♦", "K♥", "7♠", "J♥", "A♣",
        ];
        let id = |label: &str| deck.iter().find(|c| c.short_label() == label).unwrap().id;
        let (king, eight, joker) = (id("K♥"), id("8♥"), id("Lo☆"));
        game.hands = vec![vec![]; 5];
        game.stock.clear();
        (game.hands[3], game.discards) = deck
            .into_iter()
            .partition(|c| hand.contains(&c.short_label().as_str()));
        game.high_bidder = Some(3);
        game.trump = Some(Suit::Hearts);
        game.called_partner_spec = Some(CalledPartnerSpec::TrumpRank { rank: Rank::King });
        game.refresh_called_partner_owner();
        game.phase = PitchPhase::Exchange;
        assert_eq!(game.called_partner_card_id, Some(king));
        let view = game.view_for(Some("jo".into()));
        let discard = &view.legal_actions["allowed"][0];
        let options: Vec<CardId> =
            serde_json::from_value(discard["discardable_card_ids"].clone()).unwrap();
        let mut drop: Vec<CardId> =
            serde_json::from_value(discard["mandatory_discard_card_ids"].clone()).unwrap();
        assert_eq!(discard["min_cards"], 12);
        assert_eq!(drop.len(), 11);
        assert!(drop.contains(&eight));
        assert!(!options.contains(&king));
        assert!(options.contains(&joker));
        drop.push(king);
        assert!(game.validate_discard(3, &drop).is_err());
        drop.pop();
        drop.push(joker);
        game.apply_action("jo".into(), None, json!({"action": "discard", "card_ids": drop}))
            .unwrap();
        assert_eq!(game.hands[3].len(), 6);
        assert!(game.hands[3].iter().any(|c| c.id == king));
        assert_card_conservation(&game);
    }

    #[test]
    fn two_and_ace_are_protected_point_cards_enforced_last_resort() {
        let deck = DeckSpec::PITCH_54.build();
        let find_std = |s: Suit, r: Rank| {
            *deck
                .iter()
                .find(|c| matches!(c.face, CardFace::Standard { suit, rank } if suit == s && rank == r))
                .unwrap()
        };
        let hi_joker = *deck
            .iter()
            .find(|c| matches!(c.face, CardFace::Joker { joker: JokerKind::High }))
            .unwrap();
        let lo_joker = *deck
            .iter()
            .find(|c| matches!(c.face, CardFace::Joker { joker: JokerKind::Low }))
            .unwrap();

        let trump = Suit::Clubs;
        let a_c = find_std(Suit::Clubs, Rank::Ace);
        let j_c = find_std(Suit::Clubs, Rank::Jack);
        let off_j = find_std(Suit::Spades, Rank::Jack);
        let ten_c = find_std(Suit::Clubs, Rank::Ten);
        let nine_c = find_std(Suit::Clubs, Rank::Nine);
        let eight_c = find_std(Suit::Clubs, Rank::Eight);
        let four_c = find_std(Suit::Clubs, Rank::Four);
        let three_c = find_std(Suit::Clubs, Rank::Three);
        let two_c = find_std(Suit::Clubs, Rank::Two);

        assert!(is_point_trump_card(&a_c, trump, PointsMode::Thirteen));
        assert!(is_point_trump_card(&two_c, trump, PointsMode::Thirteen));
        assert!(is_point_trump_card(&three_c, trump, PointsMode::Thirteen));
        assert!(is_point_trump_card(&off_j, trump, PointsMode::Thirteen));
        assert!(is_point_trump_card(&lo_joker, trump, PointsMode::Thirteen));
        assert!(!is_point_trump_card(&nine_c, trump, PointsMode::Thirteen));
        assert!(!is_point_trump_card(&eight_c, trump, PointsMode::Thirteen));
        assert!(!is_point_trump_card(&four_c, trump, PointsMode::Thirteen));

        // Scenario 1: Exact hand from live playtest — 5 point trumps (A♣, J♠, LO☆, 3♣, 2♣)
        // + 3 non-point trumps (9♣, 8♣, 4♣) + 10 off-suit cards = 18 cards.
        let off_ten: Vec<Card> = deck
            .iter()
            .copied()
            .filter(|c| !is_trump(c, trump, PointsMode::Thirteen))
            .take(10)
            .collect();
        let mut bidder_hand = vec![a_c, off_j, lo_joker, nine_c, eight_c, four_c, three_c, two_c];
        bidder_hand.extend(off_ten.iter().copied());

        let mut rules = PitchRules::default();
        rules.enable_cut_ritual = false;
        rules.seed = Some(7);
        let mut engine = PitchEngine::new(five_seats(), rules).unwrap();
        engine.phase = PitchPhase::Exchange;
        engine.trump = Some(trump);
        engine.high_bidder = Some(0);
        engine.high_bid = Some(7);
        engine.going_alone = true;
        engine.exchanged = vec![false, true, true, true, true];
        engine.stock.clear();
        let used: HashSet<CardId> = bidder_hand.iter().map(|c| c.id).collect();
        engine.hands = vec![bidder_hand, vec![], vec![], vec![], vec![]];
        engine.discards = deck.iter().copied().filter(|c| !used.contains(&c.id)).collect();
        assert_card_conservation(&engine);

        // Legal actions must protect ALL 5 point cards (including 2♣ and A♣)!
        let view = engine.view_for(Some("grandpa".into()));
        let disc_action = view.legal_actions["allowed"]
            .as_array()
            .unwrap()
            .iter()
            .find(|a| a["action"] == "discard")
            .unwrap();
        let discardable: HashSet<CardId> = disc_action["discardable_card_ids"]
            .as_array()
            .unwrap()
            .iter()
            .map(|v| v.as_u64().unwrap() as CardId)
            .collect();
        for protected in [a_c, off_j, lo_joker, three_c, two_c] {
            assert!(
                !discardable.contains(&protected.id),
                "Point card {:?} MUST NOT be discardable when <= 6 point trumps exist",
                protected
            );
        }
        for flex in [nine_c, eight_c, four_c] {
            assert!(discardable.contains(&flex.id));
        }

        // Attempting to discard 2♣ + 4♣ while keeping 9♣ and 8♣ MUST fail!
        let mut bad_ids: Vec<CardId> = off_ten.iter().map(|c| c.id).collect();
        bad_ids.push(four_c.id);
        bad_ids.push(two_c.id);
        let err = engine
            .apply_action(
                "grandpa".into(),
                Some(engine.version()),
                json!({"action": "discard", "card_ids": bad_ids}),
            )
            .unwrap_err();
        assert!(matches!(err, ActionError::IllegalMove(_)));

        // Attempting to discard A♣ + 4♣ while keeping 9♣ and 8♣ MUST also fail!
        let mut bad_ace_ids: Vec<CardId> = off_ten.iter().map(|c| c.id).collect();
        bad_ace_ids.push(four_c.id);
        bad_ace_ids.push(a_c.id);
        let err = engine
            .apply_action(
                "grandpa".into(),
                Some(engine.version()),
                json!({"action": "discard", "card_ids": bad_ace_ids}),
            )
            .unwrap_err();
        assert!(matches!(err, ActionError::IllegalMove(_)));

        // Discarding all 10 off-suits + 4♣ + 8♣ (keeping A♣, J♠, LO☆, 9♣, 3♣, 2♣) SUCCEEDS!
        let mut good_ids: Vec<CardId> = off_ten.iter().map(|c| c.id).collect();
        good_ids.push(four_c.id);
        good_ids.push(eight_c.id);
        engine
            .apply_action(
                "grandpa".into(),
                Some(engine.version()),
                json!({"action": "discard", "card_ids": good_ids}),
            )
            .unwrap();
        assert_eq!(engine.hands[0].len(), 6);
        assert!(engine.hands[0].iter().any(|c| c.id == two_c.id));
        assert_card_conservation(&engine);

        // Scenario 2 (Enforced last resort): 7 point trumps + 1 non-point trump (4♣) + 10 off-suits.
        let mut last_resort_hand = vec![a_c, j_c, off_j, hi_joker, lo_joker, ten_c, two_c, four_c];
        last_resort_hand.extend(off_ten.iter().copied());
        let mut e2 = PitchEngine::new(five_seats(), PitchRules { enable_cut_ritual: false, seed: Some(8), ..Default::default() }).unwrap();
        e2.phase = PitchPhase::Exchange;
        e2.trump = Some(trump);
        e2.high_bidder = Some(0);
        e2.high_bid = Some(8);
        e2.going_alone = true;
        e2.exchanged = vec![false, true, true, true, true];
        e2.stock.clear();
        let used2: HashSet<CardId> = last_resort_hand.iter().map(|c| c.id).collect();
        e2.hands = vec![last_resort_hand, vec![], vec![], vec![], vec![]];
        e2.discards = deck.iter().copied().filter(|c| !used2.contains(&c.id)).collect();
        assert_card_conservation(&e2);

        // Still forbidden to keep 4♣ while tossing 2♣ + 10♣!
        let mut illegal_keep_nonpoint: Vec<CardId> = off_ten.iter().map(|c| c.id).collect();
        illegal_keep_nonpoint.push(two_c.id);
        illegal_keep_nonpoint.push(ten_c.id);
        assert!(e2
            .apply_action(
                "grandpa".into(),
                Some(e2.version()),
                json!({"action": "discard", "card_ids": illegal_keep_nonpoint}),
            )
            .is_err());

        // Dropping all 10 off-suits + 4♣ + 2♣ (last-resort point drop) SUCCEEDS!
        let mut legal_last_resort: Vec<CardId> = off_ten.iter().map(|c| c.id).collect();
        legal_last_resort.push(four_c.id);
        legal_last_resort.push(two_c.id);
        e2.apply_action(
            "grandpa".into(),
            Some(e2.version()),
            json!({"action": "discard", "card_ids": legal_last_resort}),
        )
        .unwrap();
        assert_eq!(e2.hands[0].len(), 6);
        assert_card_conservation(&e2);
    }

    #[test]
    fn trump_only_rejects_off_suit_play_and_skips_exhausted_seats() {
        let deck = DeckSpec::PITCH_54.build();
        let find_std = |s: Suit, r: Rank| {
            *deck
                .iter()
                .find(|c| matches!(c.face, CardFace::Standard { suit, rank } if suit == s && rank == r))
                .unwrap()
        };

        let trump = Suit::Clubs;
        let a_c = find_std(Suit::Clubs, Rank::Ace);
        let k_c = find_std(Suit::Clubs, Rank::King);
        let q_c = find_std(Suit::Clubs, Rank::Queen);
        let three_c = find_std(Suit::Clubs, Rank::Three);
        let two_c = find_std(Suit::Clubs, Rank::Two);
        let a_d = find_std(Suit::Diamonds, Rank::Ace); // wrong trump!

        let mut rules = PitchRules::default();
        rules.enable_cut_ritual = false;
        rules.seed = Some(13);
        let mut engine = PitchEngine::new(five_seats(), rules).unwrap();
        engine.phase = PitchPhase::Play;
        engine.trump = Some(trump);
        engine.high_bidder = Some(0);
        engine.high_bid = Some(5);
        engine.going_alone = true;
        engine.turn_idx = 0;
        engine.trick_leader = Some(0);
        engine.stock.clear();

        // Grandpa (0) has 3 trumps; May (1) has 0 trumps (sits out!); Frank (2) has 1 trump (A♣) + an illegal A♦;
        // Jo (3) has 1 trump (Q♣); Sam (4) has 0 trumps (sits out!).
        let used: HashSet<CardId> = [k_c.id, three_c.id, two_c.id, a_c.id, a_d.id, q_c.id]
            .into_iter()
            .collect();
        engine.hands = vec![
            vec![k_c, three_c, two_c],
            vec![],
            vec![a_c, a_d],
            vec![q_c],
            vec![],
        ];
        engine.discards = deck.iter().copied().filter(|c| !used.contains(&c.id)).collect();
        assert_card_conservation(&engine);

        // Trick 1: Grandpa leads K♣ -> May (0 trumps) is automatically skipped -> Frank's turn!
        engine
            .apply_action("grandpa".into(), Some(engine.version()), json!({"action": "play_card", "card_id": k_c.id}))
            .unwrap();
        assert_eq!(engine.seats[engine.turn_idx], "frank");

        // Frank CANNOT play A♦ (wrong trump) even if he wanted to!
        let err = engine
            .apply_action("frank".into(), Some(engine.version()), json!({"action": "play_card", "card_id": a_d.id}))
            .unwrap_err();
        assert!(matches!(err, ActionError::IllegalMove(_)));

        // Frank plays A♣ (his last trump!) -> Jo plays Q♣ (her last trump!) -> Sam skipped -> Trick 1 completes!
        engine
            .apply_action("frank".into(), Some(engine.version()), json!({"action": "play_card", "card_id": a_c.id}))
            .unwrap();
        assert_eq!(engine.seats[engine.turn_idx], "jo");
        engine
            .apply_action("jo".into(), Some(engine.version()), json!({"action": "play_card", "card_id": q_c.id}))
            .unwrap();
        assert_eq!(engine.completed_tricks.len(), 1);
        assert_eq!(engine.completed_tricks[0].winner, "frank");
        // Frank won Trick 1 with his LAST trump (only illegal A♦ remains); Jo/Sam/May also have 0 trumps!
        // Lead MUST rotate past Frank, Jo, Sam to Grandpa (the only seat still holding trump)!
        assert_eq!(engine.seats[engine.turn_idx], "grandpa");

        // Trick 2 & Trick 3: Grandpa is the ONLY seat with trump left -> plays 3♣ and 2♣ uncontested, then hand scores!
        engine
            .apply_action("grandpa".into(), Some(engine.version()), json!({"action": "play_card", "card_id": three_c.id}))
            .unwrap();
        assert_eq!(engine.completed_tricks.len(), 2);
        assert_eq!(engine.completed_tricks[1].winner, "grandpa");
        assert_eq!(engine.phase, PitchPhase::Play);
        assert_eq!(engine.seats[engine.turn_idx], "grandpa");

        engine
            .apply_action("grandpa".into(), Some(engine.version()), json!({"action": "play_card", "card_id": two_c.id}))
            .unwrap();
        assert_eq!(engine.completed_tricks.len(), 3);
        assert_eq!(engine.phase, PitchPhase::HandSummary);
        let ledger = engine.last_ledger.as_ref().unwrap();
        // Grandpa captured 3♣ (3) + Low 2♣ (1) = 4 pts; Frank captured High A♣ (1) = 1 pt.
        assert_eq!(ledger.bidding_team_points, 4);
        assert_eq!(ledger.defending_team_points, 1);
        assert_card_conservation(&engine);
    }
}
