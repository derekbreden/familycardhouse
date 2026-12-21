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

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum SixPlayerTeams {
    #[default]
    #[serde(rename = "3v3")]
    ThreeVsThree,
    #[serde(rename = "2v2v2")]
    TwoVsTwoVsTwo,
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
    /// Six-handed partnership structure: `"3v3"` (two alternating teams of three, default)
    /// or `"2v2v2"` (three opposite pairs, each keeping only its own captured points).
    pub six_player_teams: SixPlayerTeams,
    /// When `false` (default), "two takes itself" — the player who plays Low keeps
    /// the Low point even when another seat wins the trick.
    pub low_to_captor: bool,
    /// When `true` (default), both jokers rank equally between Off-Jack and Ten,
    /// and the first joker played in a trick beats the second.
    pub first_joker_high: bool,
    /// Narrow non-default 5-handed variant: allows calling an equal joker as partner
    /// (first non-bidder joker played joins the bidder). Off by default because equal
    /// jokers turn partner calling into a different game where joker holders decide
    /// whether to race to join or dodge the bidder.
    pub allow_call_joker: bool,
    /// When `true` (default), defenders cannot win by crossing `target_score`;
    /// you must bid and make your bid to win the game.
    pub must_bid_to_win: bool,
    /// When `true` (default), formulaic discards in trump-only Pitch run
    /// automatically without pausing for a manual confirm.
    pub auto_discard: bool,
    pub call_partner: bool,
    pub reveal_partner_immediately: bool,
    pub enable_cut_ritual: bool,
    /// Only trump cards may be played (no off-suit / wrong-trump leads or sloughs).
    /// In five-handed 13-point play the holder declares when only off-suits remain.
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
            six_player_teams: SixPlayerTeams::ThreeVsThree,
            low_to_captor: false,
            first_joker_high: true,
            allow_call_joker: false,
            must_bid_to_win: true,
            auto_discard: true,
            call_partner: true,
            reveal_partner_immediately: false,
            enable_cut_ritual: false,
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
    Kitty,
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
            PitchPhase::Kitty => "kitty",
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
    Joker,
    HighJoker,
    LowJoker,
}

impl CalledPartnerSpec {
    fn parse(
        raw: &str,
        mode: PointsMode,
        first_joker_high: bool,
        allow_call_joker: bool,
    ) -> Result<Self, ActionError> {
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
                        "Off-Jack is not a trump card in 52-card Pitch.".into(),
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
            "joker" => {
                if mode == PointsMode::Three {
                    Err(ActionError::IllegalMove(
                        "Jokers are not used in 52-card Pitch.".into(),
                    ))
                } else if first_joker_high && !allow_call_joker {
                    Err(ActionError::IllegalMove(
                        "Cannot call a Joker as partner under equal-joker rules unless the 5-handed call-a-joker variant is enabled.".into(),
                    ))
                } else {
                    Ok(Self::Joker)
                }
            }
            "high_joker" | "hi_joker" | "big_joker" => {
                if mode == PointsMode::Three {
                    Err(ActionError::IllegalMove(
                        "Jokers are not used in 52-card Pitch.".into(),
                    ))
                } else if first_joker_high {
                    if allow_call_joker {
                        Ok(Self::Joker)
                    } else {
                        Err(ActionError::IllegalMove(
                            "Cannot call a Joker as partner under equal-joker rules unless the 5-handed call-a-joker variant is enabled.".into(),
                        ))
                    }
                } else {
                    Ok(Self::HighJoker)
                }
            }
            "low_joker" | "lo_joker" | "little_joker" => {
                if mode == PointsMode::Three {
                    Err(ActionError::IllegalMove(
                        "Jokers are not used in 52-card Pitch.".into(),
                    ))
                } else if first_joker_high {
                    if allow_call_joker {
                        Ok(Self::Joker)
                    } else {
                        Err(ActionError::IllegalMove(
                            "Cannot call a Joker as partner under equal-joker rules unless the 5-handed call-a-joker variant is enabled.".into(),
                        ))
                    }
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
            (Self::Joker, CardFace::Joker { .. }) => true,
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
            Self::Joker => "Joker".to_string(),
            Self::HighJoker => "High Joker".to_string(),
            Self::LowJoker => "Low Joker".to_string(),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct TrickPlay {
    pub seat: SeatId,
    pub card: Card,
    /// Face up under this play. Only the top card competes or scores.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub burned_cards: Vec<Card>,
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

/// Physical cards kept. Only the tables that discard all off-suits know
/// that this is a trump count.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum InitialKeep {
    #[serde(rename = "kept_cards")]
    Cards(usize),
    #[serde(rename = "kept_trumps")]
    Trumps(usize),
}

/// Public table-visible record of discard, kitty look-through, pass-back, and burned trumps.
/// Never exposes hidden card identities.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum ExchangeEvent {
    KeptInitial {
        seat: SeatId,
        #[serde(flatten)]
        kept: InitialKeep,
        discarded_offsuit: usize,
    },
    KittyPickupAll {
        seat: SeatId,
        total_cards: usize,
        kept_trumps: usize,
        discarded_offsuit: usize,
        hand_count: usize,
    },
    KittyAutoFill {
        seat: SeatId,
        drew_trumps: usize,
        cards_looked: usize,
        hand_count: usize,
        kitty_remaining: usize,
    },
    KittyLook {
        seat: SeatId,
        cards_looked: usize,
        found_trump: bool,
        hand_count: usize,
        kitty_remaining: usize,
    },
    KittyPass {
        from: SeatId,
        to: SeatId,
        kitty_remaining: usize,
    },
    KittyDone {
        seat: SeatId,
        kitty_remaining: usize,
    },
    BurnedTrumps {
        seat: SeatId,
        count: usize,
        hand_count: usize,
    },
}

/// Per-seat public table summary of discard, kitty drawing, and burned trumps.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct SeatExchangeSummary {
    pub kept_initial: usize,
    pub discarded_offsuit: usize,
    pub drew_from_kitty: usize,
    pub kitty_cards_looked: usize,
    pub burned_trumps: usize,
    pub summary: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct PrivateKittyFlip {
    pub card: Card,
    pub kept_trump: bool,
    pub attempt_in_run: usize,
}

/// The owner's draw history stays private even after a burn becomes public.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct PrivateSeatExchange {
    /// Every card this seat turned up, in order, including off-suit misses.
    #[serde(default)]
    pub kitty_cards: Vec<Card>,
    pub drawn_card_ids: Vec<CardId>,
    pub drawn_trumps: Vec<Card>,
    pub burned_cards: Vec<Card>,
    pub last_kitty_flip: Option<PrivateKittyFlip>,
}

#[derive(Serialize)]
struct PrivateExchangeView<'a> {
    #[serde(flatten)]
    exchange: &'a PrivateSeatExchange,
    set_aside_card_ids: Vec<CardId>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
struct OpenHand {
    seat: SeatId,
    cards: Vec<Card>,
}

/// The offered ace is still held, so this reference never enters a trick or the count.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
struct HandReveals {
    showing_off: Option<CardId>,
    out_hands: Vec<OpenHand>,
    laid_hands: Vec<OpenHand>,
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
    #[serde(default)]
    reveals: HandReveals,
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
    #[serde(default)]
    kitty_holder: Option<usize>,
    #[serde(default)]
    kitty_look_run: usize,
    #[serde(default)]
    exchange_log: Vec<ExchangeEvent>,
    #[serde(default)]
    seat_exchange: Vec<SeatExchangeSummary>,
    #[serde(default)]
    private_exchange: Vec<PrivateSeatExchange>,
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
    #[serde(default)]
    reveals: HandReveals,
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
    #[serde(default)]
    kitty_holder: Option<usize>,
    #[serde(default)]
    kitty_look_run: usize,
    #[serde(default)]
    exchange_log: Vec<ExchangeEvent>,
    #[serde(default)]
    seat_exchange: Vec<SeatExchangeSummary>,
    #[serde(default)]
    private_exchange: Vec<PrivateSeatExchange>,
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

#[derive(Default)]
struct PlayChoices {
    cards: Vec<Card>,
    burns: Vec<Card>,
}

struct DiscardOptions {
    min_cards: usize,
    max_cards: usize,
    keep_cards: usize,
    off_suit_ids: Vec<CardId>,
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
    KittyDraw,
    KittyPass {
        #[serde(default)]
        to: Option<SeatId>,
    },
    KittyDone,
    Discard {
        card_ids: Vec<CardId>,
    },
    PlayCard {
        card_id: CardId,
    },
    ShowOffCard {
        card_id: CardId,
    },
    AnnounceOut,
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

/// Trump strength ordering (higher beats lower):
/// - With `first_joker_high == true` (settled 13-point default):
///   `A(17) > K(16) > Q(15) > J(14) > Off-Jack(13) > Joker(11) == Joker(11)
///    > 10(10) > 9(9) > 8(8) > 7(7) > 6(6) > 5(5) > 4(4) > 3(3) > Off-Three(2) > 2(1)`.
///   Equal strength means the first joker played in a trick beats the second.
/// - With `first_joker_high == false`: `HighJoker(12) > LowJoker(11)`.
pub fn trump_strength_with_rules(
    card: &Card,
    trump: Suit,
    mode: PointsMode,
    first_joker_high: bool,
) -> Option<u8> {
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
        } => Some(if first_joker_high { 11 } else { 12 }),
        CardFace::Joker {
            joker: JokerKind::Low,
        } => Some(11),
        _ => None,
    }
}

/// Trump strength under the default settled 13-point rule (`first_joker_high = true`).
pub fn trump_strength(card: &Card, trump: Suit, mode: PointsMode) -> Option<u8> {
    trump_strength_with_rules(card, trump, mode, true)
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
            reveals: HandReveals::default(),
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
            kitty_holder: None,
            kitty_look_run: 0,
            exchange_log: Vec::new(),
            seat_exchange: vec![SeatExchangeSummary::default(); n],
            private_exchange: vec![PrivateSeatExchange::default(); n],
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
        self.reveals = HandReveals::default();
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
        self.kitty_holder = None;
        self.kitty_look_run = 0;
        self.exchange_log.clear();
        self.seat_exchange = vec![SeatExchangeSummary::default(); n];
        self.private_exchange = vec![PrivateSeatExchange::default(); n];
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
            reveals: self.reveals.clone(),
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
            kitty_holder: self.kitty_holder,
            kitty_look_run: self.kitty_look_run,
            exchange_log: self.exchange_log.clone(),
            seat_exchange: self.seat_exchange.clone(),
            private_exchange: self.private_exchange.clone(),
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
        self.reveals = cp.reveals;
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
        self.kitty_holder = cp.kitty_holder;
        self.kitty_look_run = cp.kitty_look_run;
        self.exchange_log = cp.exchange_log;
        self.seat_exchange = if cp.seat_exchange.len() == self.seats.len() {
            cp.seat_exchange
        } else {
            vec![SeatExchangeSummary::default(); self.seats.len()]
        };
        self.private_exchange = if cp.private_exchange.len() == self.seats.len() {
            cp.private_exchange
        } else {
            vec![PrivateSeatExchange::default(); self.seats.len()]
        };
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

    fn uses_called_partner(&self) -> bool {
        self.rules.call_partner && self.seats.len() == 5
    }

    fn is_three_pairs(&self) -> bool {
        self.seats.len() == 6 && self.rules.six_player_teams == SixPlayerTeams::TwoVsTwoVsTwo
    }

    fn uses_team_kitty(&self) -> bool {
        matches!(self.seats.len(), 4 | 6)
            && !self.uses_called_partner()
            && self.rules.effective_trump_only()
            && !self.stock.is_empty()
    }

    fn fixed_partner_for_seat(&self, seat_idx: usize) -> Option<usize> {
        match (self.seats.len(), self.rules.six_player_teams) {
            (4, _) => Some((seat_idx + 2) % 4),
            (6, SixPlayerTeams::TwoVsTwoVsTwo) => Some((seat_idx + 3) % 6),
            _ => None,
        }
    }

    fn teammate_indices_clockwise(&self, seat_idx: usize) -> Vec<usize> {
        match (self.seats.len(), self.rules.six_player_teams) {
            (4, _) => vec![(seat_idx + 2) % 4],
            (6, SixPlayerTeams::ThreeVsThree) => vec![(seat_idx + 2) % 6, (seat_idx + 4) % 6],
            (6, SixPlayerTeams::TwoVsTwoVsTwo) => vec![(seat_idx + 3) % 6],
            _ => Vec::new(),
        }
    }

    fn ensure_exchange_vectors(&mut self) {
        let n = self.seats.len();
        if self.seat_exchange.len() != n {
            self.seat_exchange = vec![SeatExchangeSummary::default(); n];
        }
        if self.private_exchange.len() != n {
            self.private_exchange = vec![PrivateSeatExchange::default(); n];
        }
    }

    fn active_seat_indices(&self) -> Vec<usize> {
        if self.finished {
            return Vec::new();
        }
        match self.phase {
            PitchPhase::Cut | PitchPhase::Auction | PitchPhase::Play => vec![self.turn_idx],
            PitchPhase::ChooseTrumpAndPartner => self.high_bidder.into_iter().collect(),
            PitchPhase::Kitty => self.kitty_holder.into_iter().collect(),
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
            .chain(self.reveals.out_hands.iter().flat_map(|h| &h.cards))
            .chain(self.reveals.laid_hands.iter().flat_map(|h| &h.cards))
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

        if spec == CalledPartnerSpec::Joker {
            self.called_partner_card_id = None;
            let mut other_holders: Vec<usize> = Vec::new();
            for (i, hand) in self.hands.iter().enumerate() {
                if i != bidder_idx && hand.iter().any(|c| c.joker().is_some()) {
                    other_holders.push(i);
                }
            }
            match other_holders.len() {
                0 => {
                    self.partner_idx = None;
                    self.going_alone = true;
                }
                1 => {
                    self.partner_idx = Some(other_holders[0]);
                    self.going_alone = false;
                }
                _ => {
                    // Two non-bidder seats each hold a joker: first non-bidder to play
                    // a joker becomes the partner ("first joker played is high").
                    self.partner_idx = None;
                    self.going_alone = false;
                }
            }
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
        if !self.uses_called_partner() {
            match (self.seats.len(), self.rules.six_player_teams) {
                (4, _) => vec![bidder_idx, (bidder_idx + 2) % 4],
                (6, SixPlayerTeams::ThreeVsThree) => {
                    (0..6).filter(|i| i % 2 == bidder_idx % 2).collect()
                }
                (6, SixPlayerTeams::TwoVsTwoVsTwo) => {
                    (0..6).filter(|i| i % 3 == bidder_idx % 3).collect()
                }
                _ => vec![bidder_idx],
            }
        } else if let Some(p) = self.partner_idx {
            vec![bidder_idx, p]
        } else {
            vec![bidder_idx]
        }
    }

    fn holds_offsuits(&self) -> bool {
        self.seats.len() == 5
            && self.rules.points_mode == PointsMode::Thirteen
            && self.rules.trump_only
    }

    fn seat_takes_turn(&self, seat_idx: usize) -> bool {
        if self.holds_offsuits() {
            return !self.hands[seat_idx].is_empty();
        }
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

    fn first_seat_with_turn_from(&self, start_idx: usize) -> Option<usize> {
        let n = self.seats.len();
        for offset in 0..n {
            let idx = (start_idx + offset) % n;
            if self.seat_takes_turn(idx) {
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
            if !already_played && self.seat_takes_turn(idx) {
                return Some(idx);
            }
        }
        None
    }

    /// The surplus is fixed when play opens. It stays in the holder's hand
    /// until their first card is accepted, even while other players lead.
    fn set_aside_cards(&self, seat_idx: usize) -> Vec<Card> {
        let hand = &self.hands[seat_idx];
        let excess = hand.len().saturating_sub(self.rules.keep_cards);
        if self.phase != PitchPhase::Play || excess == 0 {
            return Vec::new();
        }
        let trump = self.trump.expect("trump set during play");
        let mode = self.rules.points_mode;
        let mut eligible: Vec<_> = hand
            .iter()
            .copied()
            .filter(|c| Some(c.id) != self.called_partner_card_id && is_trump(c, trump, mode))
            .collect();
        eligible.sort_by_key(|c| {
            (
                is_point_trump_card(c, trump, mode),
                trump_strength_with_rules(c, trump, mode, self.rules.first_joker_high),
                c.id,
            )
        });
        eligible.truncate(excess);
        eligible
    }

    fn legal_plays(&self, seat_idx: usize) -> PlayChoices {
        if self.phase != PitchPhase::Play || self.turn_idx != seat_idx {
            return PlayChoices::default();
        }
        let Some(trump) = self.trump else {
            return PlayChoices::default();
        };
        let hand = &self.hands[seat_idx];
        let mode = self.rules.points_mode;
        let required_suit = if self.rules.effective_trump_only() {
            Some(trump)
        } else {
            self.current_trick
                .first()
                .map(|lead| effective_suit(&lead.card, trump, mode))
                .filter(|&suit| hand.iter().any(|c| effective_suit(c, trump, mode) == suit))
        };

        let burns = self.set_aside_cards(seat_idx);
        let required = self.required_call(seat_idx);
        let cards = hand
            .iter()
            .filter(|c| required.is_none_or(|id| id == c.id))
            .filter(|c| required_suit.is_none_or(|s| effective_suit(c, trump, mode) == s))
            .filter(|c| !burns.contains(c))
            .copied()
            .collect();
        PlayChoices { cards, burns }
    }

    fn required_call(&self, seat_idx: usize) -> Option<CardId> {
        self.called_partner_card_id.filter(|id| {
            self.holds_offsuits()
                && self.completed_tricks.is_empty()
                && self.hands[seat_idx].iter().any(|card| card.id == *id)
        })
    }

    fn can_announce_out(&self, seat_idx: usize) -> bool {
        self.phase == PitchPhase::Play
            && self.turn_idx == seat_idx
            && self.holds_offsuits()
            && !self.hands[seat_idx].is_empty()
            && self.hands[seat_idx].iter().all(|c| {
                !is_trump(c, self.trump.expect("trump set in play"), self.rules.points_mode)
            })
    }

    fn off_aces(&self, seat_idx: usize) -> Vec<CardId> {
        if !self.can_announce_out(seat_idx)
            || self.reveals.showing_off.is_some()
            || !self.partner_revealed
        {
            return Vec::new();
        }
        let bidders = self.bidding_team_indices();
        let same_team = |i: usize| bidders.contains(&i) == bidders.contains(&seat_idx);
        if self.hands.iter().enumerate().any(|(i, h)| {
            i != seat_idx && same_team(i) && !h.is_empty()
        }) {
            return Vec::new();
        }
        self.hands[seat_idx].iter()
            .filter(|c| c.rank() == Some(Rank::Ace))
            .map(|c| c.id)
            .collect()
    }

    fn discard_options(&self, seat_idx: usize, trump: Suit) -> DiscardOptions {
        let hand = &self.hands[seat_idx];
        let off_suit_ids: Vec<CardId> = hand
            .iter()
            .filter(|c| !is_trump(c, trump, self.rules.points_mode))
            .map(|c| c.id)
            .collect();
        let trumps = hand.len() - off_suit_ids.len();
        let keep_cards = if self.rules.effective_trump_only() && !self.holds_offsuits() {
            trumps
        } else {
            trumps.max(self.rules.keep_cards)
        };
        let min_cards = hand.len().saturating_sub(keep_cards);
        let max_cards = off_suit_ids.len().min(min_cards + self.stock.len());
        DiscardOptions { min_cards, max_cards, keep_cards, off_suit_ids }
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
        let options = self.discard_options(seat_idx, trump);
        let mut discard_set = HashSet::with_capacity(card_ids.len());
        for &cid in card_ids {
            if !discard_set.insert(cid) {
                return Err(ActionError::InvalidPayload(format!(
                    "Duplicate card_id {cid} in discard list."
                )));
            }
            if !options.off_suit_ids.contains(&cid) {
                return Err(ActionError::IllegalMove(
                    "Only off-suit cards in your hand can be discarded. Keep all trumps until your first play.".into(),
                ));
            }
        }
        if card_ids.len() < options.min_cards || card_ids.len() > options.max_cards {
            return Err(ActionError::IllegalMove(if options.min_cards == options.max_cards {
                format!("Discard exactly {} off-suit cards.", options.min_cards)
            } else {
                format!("Discard {} to {} off-suit cards.", options.min_cards, options.max_cards)
            }));
        }
        Ok(())
    }

    fn trick_winner_idx(&self, trick: &[TrickPlay]) -> usize {
        let trump = self.trump.expect("trump set during play");
        let mode = self.rules.points_mode;
        let first_joker_high = self.rules.first_joker_high;
        let led_suit = effective_suit(&trick[0].card, trump, mode);

        let mut best_pos = 0usize;
        for (i, play) in trick.iter().enumerate().skip(1) {
            let best_card = &trick[best_pos].card;
            let cand = &play.card;
            let best_t = trump_strength_with_rules(best_card, trump, mode, first_joker_high);
            let cand_t = trump_strength_with_rules(cand, trump, mode, first_joker_high);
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
        let first_joker_high = self.rules.first_joker_high;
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

        // Once the other side is out, each unplayed trump belongs to its holder.
        // No invented tricks, and no off-suit or set-aside card gets a point.
        for hand in &self.reveals.laid_hands {
            for card in &hand.cards {
                if is_trump(card, trump, mode) {
                    played_entries.push((hand.seat.clone(), hand.seat.clone(), *card));
                }
            }
        }

        let mut awards: Vec<PointAward> = Vec::new();

        // 1. High (1 pt) & 2. Low (1 pt)
        // In 13-point and 10-point Pitch (54-card deck fully dealt/exhausted), every point
        // belongs strictly to its physical point card (Ace of trump = High, 2 of trump = Low).
        // If a point card is forced-burned, that point is dead — never reassigned to another card.
        // In classic 3-point Pitch (52-card deck with undealt stock), High/Low are the
        // highest/lowest trump played.
        let (high_entry, low_entry) = match mode {
            PointsMode::Thirteen | PointsMode::Ten => {
                let high = played_entries.iter().find(|(_, _, c)| {
                    matches!(c.face, CardFace::Standard { suit, rank } if suit == trump && rank == Rank::Ace)
                });
                let low = played_entries.iter().find(|(_, _, c)| {
                    matches!(c.face, CardFace::Standard { suit, rank } if suit == trump && rank == Rank::Two)
                });
                (high, low)
            }
            PointsMode::Three => {
                let mut high: Option<(u8, &(SeatId, SeatId, Card))> = None;
                let mut low: Option<(u8, &(SeatId, SeatId, Card))> = None;
                for entry in &played_entries {
                    if let Some(s) =
                        trump_strength_with_rules(&entry.2, trump, mode, first_joker_high)
                    {
                        if high.is_none_or(|(best_s, _)| s > best_s) {
                            high = Some((s, entry));
                        }
                        if low.is_none_or(|(best_s, _)| s <= best_s) {
                            low = Some((s, entry));
                        }
                    }
                }
                (high.map(|(_, e)| e), low.map(|(_, e)| e))
            }
        };

        awards.push(match high_entry {
            Some((pb, wb, c)) => PointAward {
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

        awards.push(match low_entry {
            Some((pb, wb, c)) => {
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
        let make_card_award =
            |category: &str, label: &str, pts: i32, predicate: &dyn Fn(&Card) -> bool| -> PointAward {
                let found = played_entries.iter().find(|(_, _, c)| predicate(c));
                match found {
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
                }
            };

        let make_joker_awards = || -> Vec<PointAward> {
            let mut out = Vec::with_capacity(2);
            if first_joker_high {
                let jokers_played: Vec<&(SeatId, SeatId, Card)> = played_entries
                    .iter()
                    .filter(|(_, _, c)| matches!(c.face, CardFace::Joker { .. }))
                    .collect();
                for (slot, cat) in ["high_joker", "low_joker"].into_iter().enumerate() {
                    out.push(match jokers_played.get(slot) {
                        Some((pb, wb, c)) => PointAward {
                            category: cat.into(),
                            label: "Joker".into(),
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
                            category: cat.into(),
                            label: "Joker".into(),
                            points: 1,
                            card: None,
                            played_by: None,
                            won_by: None,
                            team: None,
                        },
                    });
                }
            } else {
                for (cat, label, target_joker) in [
                    ("high_joker", "High Joker", JokerKind::High),
                    ("low_joker", "Low Joker", JokerKind::Low),
                ] {
                    let found = played_entries.iter().find(|(_, _, c)| {
                        matches!(c.face, CardFace::Joker { joker } if joker == target_joker)
                    });
                    out.push(match found {
                        Some((pb, wb, c)) => PointAward {
                            category: cat.into(),
                            label: label.into(),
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
                            category: cat.into(),
                            label: label.into(),
                            points: 1,
                            card: None,
                            played_by: None,
                            won_by: None,
                            team: None,
                        },
                    });
                }
            }
            out
        };

        let off_suit = trump.same_color_partner();

        // 3. Jack (1 pt) — all modes
        awards.push(make_card_award("jack", "Jack", 1, &|c| {
            matches!(
                c.face,
                CardFace::Standard { suit, rank } if suit == trump && rank == Rank::Jack
            )
        }));

        match mode {
            PointsMode::Thirteen => {
                awards.push(make_card_award("off_jack", "Off-Jack", 1, &|c| {
                    matches!(
                        c.face,
                        CardFace::Standard { suit, rank } if suit == off_suit && rank == Rank::Jack
                    )
                }));
                awards.extend(make_joker_awards());
                awards.push(make_card_award("ten", "Ten", 1, &|c| {
                    matches!(
                        c.face,
                        CardFace::Standard { suit, rank } if suit == trump && rank == Rank::Ten
                    )
                }));
                awards.push(make_card_award("three", "Three", 3, &|c| {
                    matches!(
                        c.face,
                        CardFace::Standard { suit, rank } if suit == trump && rank == Rank::Three
                    )
                }));
                awards.push(make_card_award("off_three", "Off-Three", 3, &|c| {
                    matches!(
                        c.face,
                        CardFace::Standard { suit, rank } if suit == off_suit && rank == Rank::Three
                    )
                }));
            }
            PointsMode::Ten => {
                awards.push(make_card_award("off_jack", "Off-Jack", 1, &|c| {
                    matches!(
                        c.face,
                        CardFace::Standard { suit, rank } if suit == off_suit && rank == Rank::Jack
                    )
                }));
                awards.extend(make_joker_awards());
                awards.push(make_card_award("ten", "Ten", 1, &|c| {
                    matches!(
                        c.face,
                        CardFace::Standard { suit, rank } if suit == trump && rank == Rank::Ten
                    )
                }));
                awards.push(make_card_award("three", "Three", 3, &|c| {
                    matches!(
                        c.face,
                        CardFace::Standard { suit, rank } if suit == trump && rank == Rank::Three
                    )
                }));
            }
            PointsMode::Three => {
                if self.rules.award_game_point {
                    let (winner_seat, team) = if self.is_three_pairs() {
                        let mut pair_pips = [0u32; 3];
                        for (_, wb, c) in &played_entries {
                            if let Some(i) = self.seat_index(wb) {
                                pair_pips[i % 3] += game_pip_points(c);
                            }
                        }
                        let max_pips = *pair_pips.iter().max().unwrap_or(&0);
                        let winners: Vec<usize> =
                            (0..3).filter(|&t| pair_pips[t] == max_pips).collect();
                        if winners.len() == 1 && max_pips > 0 {
                            let win_pair = winners[0];
                            let bid_pair = bidder_idx % 3;
                            let rep = if win_pair == bid_pair {
                                self.seats[bidder_idx].clone()
                            } else {
                                self.seats[win_pair].clone()
                            };
                            let side = if win_pair == bid_pair {
                                "bidding"
                            } else {
                                "defending"
                            };
                            (Some(rep), Some(side.into()))
                        } else {
                            (None, None)
                        }
                    } else {
                        let mut bid_pips = 0u32;
                        let mut def_pips = 0u32;
                        for (_, wb, c) in &played_entries {
                            if is_bidding_seat(wb) {
                                bid_pips += game_pip_points(c);
                            } else {
                                def_pips += game_pip_points(c);
                            }
                        }
                        if bid_pips > def_pips {
                            (Some(self.seats[bidder_idx].clone()), Some("bidding".into()))
                        } else if def_pips > bid_pips {
                            let def_seat = (0..self.seats.len())
                                .find(|i| !bidding_indices.contains(i))
                                .map(|i| self.seats[i].clone());
                            (def_seat, Some("defending".into()))
                        } else {
                            (None, None)
                        }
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
        let mut pair_points = [0i32; 3];
        for a in &awards {
            if let Some(team) = &a.team {
                total_awarded_points += a.points;
                if team == "bidding" {
                    bidding_team_points += a.points;
                } else {
                    defending_team_points += a.points;
                }
            }
            if self.is_three_pairs() {
                if let Some(wb) = &a.won_by {
                    if let Some(i) = self.seat_index(wb) {
                        pair_points[i % 3] += a.points;
                    }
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
            } else if self.is_three_pairs() {
                pair_points[idx % 3]
            } else {
                defending_team_points
            };
            score_deltas.insert(seat_id.clone(), delta);
            *self.scores.entry(seat_id.clone()).or_insert(0) += delta;
        }

        // Winner check:
        // With `must_bid_to_win == true` (settled 13-point default), defenders can NEVER
        // win by crossing `target_score` — scores keep climbing until you bid and make it.
        // In 4/6-player fixed teams the bidding team wins together; in 5-player called-partner
        // play the high bidder wins upon reaching `target_score` on a made bid.
        let mut winning_seat: Option<SeatId> = None;
        if bid_made {
            if self.rules.must_bid_to_win && self.uses_called_partner() {
                let bidder_seat = &self.seats[bidder_idx];
                if self.scores[bidder_seat] >= self.rules.target_score {
                    winning_seat = Some(bidder_seat.clone());
                }
            } else {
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
        }
        if !self.rules.must_bid_to_win && winning_seat.is_none() {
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
                        "call_partner": self.uses_called_partner(),
                        "first_joker_high": self.rules.first_joker_high,
                        "allow_call_joker": self.rules.allow_call_joker,
                    }));
                }
                PitchPhase::Kitty if self.kitty_holder == Some(seat_idx) => {
                    let teammates = self.teammate_indices_clockwise(seat_idx);
                    // The entire team kitty is always exhausted among the bidder and partner(s);
                    // nothing is ever left face-down in the kitty.
                    if !self.stock.is_empty() && !teammates.is_empty() {
                        let default_partner = teammates[0];
                        let targets: Vec<Value> = teammates
                            .iter()
                            .map(|&idx| {
                                json!({
                                    "seat": self.seats[idx],
                                    "hand_count": self.hands[idx].len(),
                                })
                            })
                            .collect();
                        allowed.push(json!({
                            "action": "kitty_draw",
                            "kitty_remaining": self.stock.len(),
                        }));
                        allowed.push(json!({
                            "action": "kitty_pass",
                            "to": self.seats[default_partner],
                            "partner_hand_count": self.hands[default_partner].len(),
                            "targets": targets,
                            "kitty_remaining": self.stock.len(),
                        }));
                    }
                }
                PitchPhase::Exchange if !self.exchanged[seat_idx] => {
                    let trump = self.trump.expect("trump set during exchange");
                    let options = self.discard_options(seat_idx, trump);
                    let mandatory = if options.min_cards == options.off_suit_ids.len() {
                        options.off_suit_ids.as_slice()
                    } else {
                        &[]
                    };
                    allowed.push(json!({
                        "action": "discard",
                        "min_cards": options.min_cards,
                        "max_cards": options.max_cards,
                        "keep_cards": options.keep_cards,
                        "stock_available": self.stock.len(),
                        "discardable_card_ids": options.off_suit_ids,
                        "mandatory_discard_card_ids": mandatory,
                    }));
                }
                PitchPhase::Play if self.can_announce_out(seat_idx) => {
                    allowed.push(json!({ "action": "announce_out" }));
                    let aces = self.off_aces(seat_idx);
                    if !aces.is_empty() {
                        allowed.push(json!({ "action": "show_off_card", "card_ids": aces }));
                    }
                }
                PitchPhase::Play if self.turn_idx == seat_idx => {
                    let PlayChoices { cards, burns } = self.legal_plays(seat_idx);
                    let playable: Vec<_> = cards.iter().map(|c| c.id).collect();
                    let ids: Vec<_> = burns.iter().map(|c| c.id).collect();
                    let burns_by_play: BTreeMap<_, _> = playable
                        .iter()
                        .map(|id| (id.to_string(), &ids))
                        .collect();
                    allowed.push(json!({
                        "action": "play_card",
                        "playable_card_ids": playable,
                        "burns_by_play": burns_by_play,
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
            PitchPhase::Kitty => {
                let target_word = if self.seats.len() == 6
                    && self.rules.six_player_teams == SixPlayerTeams::ThreeVsThree
                {
                    "a teammate"
                } else {
                    "partner"
                };
                format!(
                    "Hand {}: Kitty ({} left) — {} may look at the next card or pass to {target_word}.",
                    self.hand_number,
                    self.stock.len(),
                    self.kitty_holder
                        .map(|i| self.seats[i].as_str())
                        .unwrap_or("bidder")
                )
            }
            PitchPhase::Exchange => {
                let remaining = self.exchanged.iter().filter(|&&done| !done).count();
                format!(
                    "Hand {}: Exchange — waiting on {remaining} seat(s) to discard.",
                    self.hand_number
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

    fn standings(&self) -> Vec<fch_core::engine::ScoringSide<'_>> {
        let mut sides = Vec::new();
        for (index, seat) in self.seats.iter().enumerate() {
            let partners = self.teammate_indices_clockwise(index);
            if partners.iter().any(|&other| other < index) {
                continue;
            }
            let mut seats = vec![seat];
            seats.extend(partners.into_iter().map(|i| &self.seats[i]));
            sides.push(fch_core::engine::ScoringSide {
                won: self.winner.as_ref().map(|winner| seats.contains(&winner)),
                score: self.scores[seat],
                seats,
            });
        }
        sides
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

                let call_partner = self.uses_called_partner();
                let spec = if call_partner {
                    let raw = call_partner_rank.as_deref().ok_or_else(|| {
                        ActionError::InvalidPayload(
                            "call_partner_rank is required when call_partner is enabled (e.g. \"ace\" or \"alone\")."
                                .into(),
                        )
                    })?;
                    Some(CalledPartnerSpec::parse(
                        raw,
                        self.rules.points_mode,
                        self.rules.first_joker_high,
                        self.rules.allow_call_joker,
                    )?)
                } else {
                    None
                };

                self.push_checkpoint();
                self.pending_rewind = None;
                self.ensure_exchange_vectors();
                self.exchange_log.clear();
                self.seat_exchange = vec![SeatExchangeSummary::default(); self.seats.len()];
                self.private_exchange = vec![PrivateSeatExchange::default(); self.seats.len()];
                self.kitty_holder = None;
                self.kitty_look_run = 0;

                self.trump = Some(suit);
                self.called_partner_spec = spec;

                if call_partner {
                    self.partner_revealed = self.rules.reveal_partner_immediately;
                    let spec_label = spec.expect("partner call validated").display_label(suit);
                    self.push_chatter(format!(
                        "{seat} named {} trump and called {spec_label}.",
                        suit.symbol()
                    ));
                } else {
                    self.partner_revealed = true;
                    self.partner_idx = self.fixed_partner_for_seat(seat_idx);
                    self.going_alone = self.seats.len() == 5;
                    self.push_chatter(format!("{seat} named {} trump.", suit.symbol()));
                }

                let team_kitty = self.uses_team_kitty();
                let play_as_dealt = self.rules.points_mode == PointsMode::Three
                    && self.rules.award_game_point
                    && self.rules.deal_cards == 6
                    && self.rules.keep_cards == 6;
                if team_kitty || (self.rules.auto_discard && self.rules.effective_trump_only()) {
                    for i in 0..self.seats.len() {
                        let (kept, tossed) = self.discard_initial_offsuits(i);
                        self.seat_exchange[i].kept_initial = kept;
                        self.seat_exchange[i].discarded_offsuit = tossed;
                        self.exchange_log.push(ExchangeEvent::KeptInitial {
                            seat: self.seats[i].clone(),
                            kept: if self.holds_offsuits() {
                                InitialKeep::Cards(kept)
                            } else {
                                InitialKeep::Trumps(kept)
                            },
                            discarded_offsuit: tossed,
                        });
                    }
                    self.exchanged.fill(true);
                    if team_kitty {
                        for i in self.bidding_team_indices() {
                            self.exchanged[i] = false;
                        }
                        self.give_kitty_to(seat_idx, "trump_chosen_kitty")
                    } else {
                        let total_cards = self.stock.len();
                        if total_cards > 0 {
                            while !self.stock.is_empty() {
                                self.turn_kitty_card(seat_idx);
                            }
                            let kept_trumps = self.seat_exchange[seat_idx].drew_from_kitty;
                            self.exchange_log.push(ExchangeEvent::KittyPickupAll {
                                seat: seat.clone(),
                                total_cards,
                                kept_trumps,
                                discarded_offsuit: total_cards - kept_trumps,
                                hand_count: self.hands[seat_idx].len(),
                            });
                        }
                        self.refresh_called_partner_owner();
                        self.rebuild_seat_exchange_summaries();
                        self.enter_play_or_score("trump_chosen_ready")
                    }
                } else {
                    // The undealt cards stay face down in six-card, four-point Pitch.
                    if !play_as_dealt {
                        let take = if self.rules.effective_trump_only() {
                            self.stock.len()
                        } else {
                            self.stock.len().min(9)
                        };
                        for _ in 0..take {
                            let card = self.stock.pop().expect("kitty card available");
                            self.private_exchange[seat_idx].kitty_cards.push(card);
                            self.hands[seat_idx].push(card);
                        }
                    }
                    self.refresh_called_partner_owner();
                    self.exchanged.fill(play_as_dealt);
                    if play_as_dealt {
                        self.enter_play_or_score("trump_chosen_ready")
                    } else {
                        self.phase = PitchPhase::Exchange;
                        self.turn_idx = seat_idx;
                        "trump_chosen".to_string()
                    }
                }
            }

            PitchAction::KittyDraw => {
                if self.phase != PitchPhase::Kitty {
                    return Err(ActionError::IllegalMove(
                        "Kitty actions are only allowed during the kitty phase.".into(),
                    ));
                }
                if self.kitty_holder != Some(seat_idx) {
                    return Err(ActionError::NotYourTurn(format!(
                        "Waiting on {} to act on the kitty.",
                        self.kitty_holder
                            .map(|i| self.seats[i].as_str())
                            .unwrap_or("bidder")
                    )));
                }
                if self.stock.is_empty() {
                    return Err(ActionError::IllegalMove("The kitty is already empty.".into()));
                }

                self.push_checkpoint();
                self.pending_rewind = None;
                self.ensure_exchange_vectors();

                self.kitty_look_run += 1;
                let (card, kept_trump) = self.turn_kitty_card(seat_idx);
                self.private_exchange[seat_idx].last_kitty_flip = Some(PrivateKittyFlip {
                    card,
                    kept_trump,
                    attempt_in_run: self.kitty_look_run,
                });

                if kept_trump {
                    let attempts = self.kitty_look_run;
                    self.kitty_look_run = 0;
                    self.exchange_log.push(ExchangeEvent::KittyLook {
                        seat: seat.clone(),
                        cards_looked: attempts,
                        found_trump: true,
                        hand_count: self.hands[seat_idx].len(),
                        kitty_remaining: self.stock.len(),
                    });
                    self.push_chatter(format!(
                        "{seat} found a trump on kitty card #{attempts} (now holding {}).",
                        self.hands[seat_idx].len()
                    ));
                }

                if self.stock.is_empty() {
                    self.flush_kitty_look_run(seat_idx);
                    self.finish_kitty()
                } else {
                    self.rebuild_seat_exchange_summaries();
                    if kept_trump {
                        "kitty_drew_trump".to_string()
                    } else {
                        "kitty_drew_offsuit".to_string()
                    }
                }
            }

            PitchAction::KittyPass { to } => {
                if self.phase != PitchPhase::Kitty {
                    return Err(ActionError::IllegalMove(
                        "Kitty actions are only allowed during the kitty phase.".into(),
                    ));
                }
                if self.kitty_holder != Some(seat_idx) {
                    return Err(ActionError::NotYourTurn(format!(
                        "Waiting on {} to act on the kitty.",
                        self.kitty_holder
                            .map(|i| self.seats[i].as_str())
                            .unwrap_or("bidder")
                    )));
                }
                if self.stock.is_empty() {
                    return Err(ActionError::IllegalMove(
                        "The kitty is already empty.".into(),
                    ));
                }

                let teammates = self.teammate_indices_clockwise(seat_idx);
                let partner_idx = match to {
                    Some(target_seat) => {
                        let idx = self.seat_index(&target_seat).ok_or_else(|| {
                            ActionError::IllegalMove(format!(
                                "Seat '{target_seat}' is not at this table."
                            ))
                        })?;
                        if !teammates.contains(&idx) {
                            return Err(ActionError::IllegalMove(format!(
                                "You can only pass the kitty to a teammate (not '{target_seat}')."
                            )));
                        }
                        idx
                    }
                    None => *teammates.first().ok_or_else(|| {
                        ActionError::IllegalMove("No teammate available to receive the kitty.".into())
                    })?,
                };

                self.push_checkpoint();
                self.pending_rewind = None;
                self.ensure_exchange_vectors();
                self.flush_kitty_look_run(seat_idx);

                let partner_seat = self.seats[partner_idx].clone();
                self.exchange_log.push(ExchangeEvent::KittyPass {
                    from: seat.clone(),
                    to: partner_seat.clone(),
                    kitty_remaining: self.stock.len(),
                });
                self.push_chatter(format!(
                    "{seat} passed the kitty ({} left) to {partner_seat}.",
                    self.stock.len()
                ));

                self.give_kitty_to(partner_idx, "kitty_passed")
            }

            PitchAction::KittyDone => {
                if self.phase != PitchPhase::Kitty {
                    return Err(ActionError::IllegalMove(
                        "Kitty actions are only allowed during the kitty phase.".into(),
                    ));
                }
                if self.kitty_holder != Some(seat_idx) {
                    return Err(ActionError::NotYourTurn(format!(
                        "Waiting on {} to act on the kitty.",
                        self.kitty_holder
                            .map(|i| self.seats[i].as_str())
                            .unwrap_or("bidder")
                    )));
                }
                if !self.stock.is_empty() {
                    return Err(ActionError::IllegalMove(
                        "The entire kitty must be gone through by the bidding team — look at the next card or pass it to a teammate.".into(),
                    ));
                }

                self.push_checkpoint();
                self.pending_rewind = None;
                self.ensure_exchange_vectors();
                self.flush_kitty_look_run(seat_idx);
                self.exchange_log.push(ExchangeEvent::KittyDone {
                    seat: seat.clone(),
                    kitty_remaining: 0,
                });
                self.finish_kitty()
            }

            PitchAction::Discard { card_ids } => {
                self.validate_discard(seat_idx, &card_ids)?;
                self.push_checkpoint();
                self.pending_rewind = None;
                self.ensure_exchange_vectors();

                let trump = self.trump.expect("trump set during exchange");
                let mode = self.rules.points_mode;
                self.hands[seat_idx].retain(|card| {
                    if card_ids.contains(&card.id) {
                        self.discards.push(*card);
                        false
                    } else {
                        true
                    }
                });
                let holds_offsuits = self.holds_offsuits();
                let private = &mut self.private_exchange[seat_idx];
                private.drawn_trumps = private.kitty_cards.iter()
                    .copied().filter(|c| is_trump(c, trump, mode)).collect();
                private.drawn_card_ids = private.drawn_trumps.iter().map(|c| c.id).collect();
                let summary = &mut self.seat_exchange[seat_idx];
                let retained = self.hands[seat_idx].iter()
                    .filter(|c| holds_offsuits || is_trump(c, trump, mode));
                summary.kept_initial = retained.clone().filter(|c| !private.kitty_cards.contains(c)).count();
                summary.discarded_offsuit = card_ids.len();
                summary.drew_from_kitty = retained.filter(|c| private.kitty_cards.contains(c)).count();
                summary.kitty_cards_looked = private.kitty_cards.len();

                // Draw replacements from remaining stock if under keep_cards.
                if self.hands[seat_idx].len() < self.rules.keep_cards && !self.stock.is_empty() {
                    let need = self.rules.keep_cards - self.hands[seat_idx].len();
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
                    if self.uses_called_partner() {
                        self.refresh_called_partner_owner();
                    }
                }

                self.exchanged[seat_idx] = true;
                self.rebuild_seat_exchange_summaries();
                if self.exchanged.iter().all(|&d| d) {
                    if self.uses_called_partner() {
                        self.refresh_called_partner_owner();
                    }
                    self.enter_play_or_score("exchange_complete")
                } else {
                    "discarded".to_string()
                }
            }

            PitchAction::ShowOffCard { card_id } => {
                if !self.off_aces(seat_idx).contains(&card_id) {
                    return Err(ActionError::IllegalMove("That card cannot be shown now.".into()));
                }
                self.push_checkpoint();
                self.pending_rewind = None;
                self.reveals.showing_off = Some(card_id);
                "off_card_shown".to_string()
            }

            PitchAction::AnnounceOut => {
                if !self.can_announce_out(seat_idx) {
                    return Err(ActionError::IllegalMove(
                        "You can go out on your turn when you have no trump.".into(),
                    ));
                }
                self.push_checkpoint();
                self.pending_rewind = None;
                self.reveals.showing_off = None;
                self.reveals.out_hands.push(OpenHand {
                    seat: seat.clone(),
                    cards: std::mem::take(&mut self.hands[seat_idx]),
                });
                self.push_chatter(format!("{seat} is out."));
                self.advance_play(seat_idx, "announced_out")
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
                let PlayChoices { cards, burns } = self.legal_plays(seat_idx);
                let Some(card) = cards.into_iter().find(|c| c.id == card_id) else {
                    if !self.hands[seat_idx].iter().any(|c| c.id == card_id) {
                        return Err(ActionError::IllegalMove(format!(
                            "Card {card_id} is not in your hand."
                        )));
                    }
                    if burns.iter().any(|c| c.id == card_id) {
                        return Err(ActionError::IllegalMove(
                            "That card is set aside to burn.".into(),
                        ));
                    }
                    if self.required_call(seat_idx).is_some() {
                        return Err(ActionError::IllegalMove(
                            "Play the called card on the first trick.".into(),
                        ));
                    }
                    if self.rules.effective_trump_only() {
                        return Err(ActionError::IllegalMove(
                            "Only trump cards can be played in trump-only Pitch.".into(),
                        ));
                    }
                    return Err(ActionError::IllegalMove(
                        "You must follow the suit that was led.".into(),
                    ));
                };

                self.push_checkpoint();
                self.pending_rewind = None;
                self.hands[seat_idx].retain(|c| c.id != card_id && !burns.contains(c));
                if !burns.is_empty() {
                    self.ensure_exchange_vectors();
                    let count = burns.len();
                    self.discards.extend_from_slice(&burns);
                    self.private_exchange[seat_idx].burned_cards = burns.clone();
                    self.seat_exchange[seat_idx].burned_trumps = count;
                    self.exchange_log.push(ExchangeEvent::BurnedTrumps {
                        seat: seat.clone(),
                        count,
                        hand_count: self.hands[seat_idx].len(),
                    });
                    self.rebuild_seat_exchange_summaries();
                    self.push_chatter(format!(
                        "{seat} burned {count} excess {}.",
                        if count == 1 { "trump" } else { "trumps" }
                    ));
                }

                // Reveal partner if the called card (or called Joker) was just played.
                if !self.partner_revealed {
                    if self.called_partner_spec == Some(CalledPartnerSpec::Joker)
                        && card.joker().is_some()
                    {
                        if Some(seat_idx) == self.high_bidder {
                            if self.going_alone {
                                self.partner_revealed = true;
                                self.push_chatter(format!(
                                    "{seat} played a Joker — playing alone!"
                                ));
                            }
                        } else {
                            self.partner_idx = Some(seat_idx);
                            self.going_alone = false;
                            self.partner_revealed = true;
                            self.push_chatter(format!(
                                "{seat} played a Joker and is revealed as partner!"
                            ));
                        }
                    } else if Some(card.id) == self.called_partner_card_id {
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
                }

                self.current_trick.push(TrickPlay {
                    seat: seat.clone(),
                    card,
                    burned_cards: burns,
                });

                self.advance_play(seat_idx, "card_played")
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
        let you_are_partner = viewer_idx.is_some_and(|v| {
            if self.uses_called_partner() {
                Some(v) == self.partner_idx
            } else {
                Some(v) != self.high_bidder && self.bidding_team_indices().contains(&v)
            }
        });
        let public_bidding_team: Vec<SeatId> =
            if self.partner_revealed || !self.uses_called_partner() {
                self.bidding_team_indices()
                    .into_iter()
                    .map(|i| self.seats[i].clone())
                    .collect()
            } else {
                self.high_bidder
                    .map(|i| vec![self.seats[i].clone()])
                    .unwrap_or_default()
            };
        // Even the bidder cannot see whether the called card went undealt.
        let visible_going_alone = self.going_alone
            && (self.partner_revealed
                || (viewer_idx == self.high_bidder
                    && !self.stock.iter().any(|c| Some(c.id) == self.called_partner_card_id)));

        let called_partner_label = match (self.called_partner_spec, self.trump) {
            (Some(spec), Some(t)) => Some(spec.display_label(t)),
            _ => None,
        };

        let active_seats: Vec<SeatId> = self
            .active_seat_indices()
            .into_iter()
            .map(|i| self.seats[i].clone())
            .collect();

        let seat_exchange_map: BTreeMap<SeatId, SeatExchangeSummary> = self
            .seats
            .iter()
            .enumerate()
            .map(|(i, s)| {
                let entry = self
                    .seat_exchange
                    .get(i)
                    .cloned()
                    .unwrap_or_default();
                (s.clone(), entry)
            })
            .collect();

        let your_exchange = viewer_idx.and_then(|i| {
            Some(PrivateExchangeView {
                exchange: self.private_exchange.get(i)?,
                set_aside_card_ids: self.set_aside_cards(i).iter().map(|c| c.id).collect(),
            })
        });

        let kitty_partners: Vec<SeatId> = self
            .kitty_holder
            .map(|i| {
                self.teammate_indices_clockwise(i)
                    .into_iter()
                    .map(|p| self.seats[p].clone())
                    .collect()
            })
            .unwrap_or_default();

        let kitty_state = json!({
            "holder": self.kitty_holder.map(|i| self.seats[i].clone()),
            "partner": kitty_partners.first().cloned(),
            "partners": kitty_partners,
            "remaining": self.stock.len(),
            "current_run_misses": self.kitty_look_run,
        });

        let showing_off = self.reveals.showing_off.and_then(|id| {
            self.hands[self.turn_idx].iter().find(|card| card.id == id)
                .map(|card| json!({ "seat": self.seats[self.turn_idx], "card": card }))
        });
        let declared_discards: usize = self.reveals.out_hands.iter().map(|h| h.cards.len()).sum();

        let state = json!({
            "hand_number": self.hand_number,
            "seats": self.seats,
            "dealer": self.seats[self.dealer_idx],
            "cutter": self.seats[self.cutter_idx()],
            "rules": PitchRules { seed: None, ..self.rules.clone() },
            "your_hand": your_hand,
            "hand_counts": hand_counts,
            "stock_count": self.stock.len(),
            "discard_count": self.discards.len() + declared_discards,
            "showing_off": showing_off,
            "out_hands": self.reveals.out_hands,
            "laid_hands": self.reveals.laid_hands,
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
            "bidding_team": public_bidding_team,
            "you_are_partner": you_are_partner,
            "going_alone": visible_going_alone,
            "exchange_done": exchange_done,
            "kitty": kitty_state,
            "exchange_log": self.exchange_log,
            "seat_exchange": seat_exchange_map,
            "your_exchange": your_exchange,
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
    fn discard_initial_offsuits(&mut self, seat_idx: usize) -> (usize, usize) {
        let trump = self.trump.expect("trump set before discard");
        let mode = self.rules.points_mode;
        let hand = &self.hands[seat_idx];
        let mut off: Vec<_> = hand.iter().copied()
            .filter(|c| !is_trump(c, trump, mode))
            .collect();
        if self.holds_offsuits() {
            // In the five-seat pickup the bidder takes the whole kitty. Count
            // replacements before choosing which of the original nine stay.
            let drawn = if self.high_bidder == Some(seat_idx) {
                self.stock.iter().filter(|c| is_trump(c, trump, mode)).count()
            } else {
                0
            };
            // Keep an off ace when possible. Otherwise use the order dealt.
            off.sort_by_key(|card| card.rank() == Some(Rank::Ace));
            off.truncate((hand.len() + drawn).saturating_sub(self.rules.keep_cards));
        }
        self.hands[seat_idx].retain(|card| !off.contains(card));
        let tossed = off.len();
        self.discards.extend(off);
        (self.hands[seat_idx].len(), tossed)
    }

    fn turn_kitty_card(&mut self, seat_idx: usize) -> (Card, bool) {
        let card = self.stock.pop().expect("kitty card available");
        let trump = self.trump.expect("trump set during kitty");
        let kept = is_trump(&card, trump, self.rules.points_mode);
        let private = &mut self.private_exchange[seat_idx];
        let summary = &mut self.seat_exchange[seat_idx];
        private.kitty_cards.push(card);
        summary.kitty_cards_looked += 1;
        if kept {
            self.hands[seat_idx].push(card);
            private.drawn_card_ids.push(card.id);
            private.drawn_trumps.push(card);
            summary.drew_from_kitty += 1;
        } else {
            self.discards.push(card);
            summary.discarded_offsuit += 1;
        }
        (card, kept)
    }

    fn give_kitty_to(&mut self, seat_idx: usize, event: &str) -> String {
        self.phase = PitchPhase::Kitty;
        self.kitty_holder = Some(seat_idx);
        self.turn_idx = seat_idx;
        self.kitty_look_run = 0;
        let target = self.rules.keep_cards;
        let initial_count = self.hands[seat_idx].len();
        let initial_stock = self.stock.len();
        while self.hands[seat_idx].len() < target && !self.stock.is_empty() {
            self.turn_kitty_card(seat_idx);
        }
        let cards_looked = initial_stock - self.stock.len();
        if cards_looked > 0 {
            let hand_count = self.hands[seat_idx].len();
            let drew_trumps = hand_count - initial_count;
            let seat = self.seats[seat_idx].clone();
            self.exchange_log.push(ExchangeEvent::KittyAutoFill {
                seat: seat.clone(),
                drew_trumps,
                cards_looked,
                hand_count,
                kitty_remaining: self.stock.len(),
            });
            if hand_count >= target {
                self.push_chatter(format!(
                    "{seat} drew {drew_trumps} from the kitty to fill to {hand_count}."
                ));
            } else {
                self.push_chatter(format!(
                    "{seat} drew {drew_trumps} from the kitty (now {hand_count}, kitty empty)."
                ));
            }
        }
        if self.stock.is_empty() {
            self.finish_kitty()
        } else {
            self.rebuild_seat_exchange_summaries();
            event.to_string()
        }
    }

    fn flush_kitty_look_run(&mut self, seat_idx: usize) {
        if self.kitty_look_run > 0 {
            let looked = self.kitty_look_run;
            self.kitty_look_run = 0;
            self.exchange_log.push(ExchangeEvent::KittyLook {
                seat: self.seats[seat_idx].clone(),
                cards_looked: looked,
                found_trump: false,
                hand_count: self.hands[seat_idx].len(),
                kitty_remaining: self.stock.len(),
            });
        }
    }

    fn finish_kitty(&mut self) -> String {
        self.kitty_holder = None;
        self.kitty_look_run = 0;
        self.exchanged.fill(true);
        self.rebuild_seat_exchange_summaries();
        self.enter_play_or_score("kitty_complete")
    }

    fn enter_play_or_score(&mut self, play_event: &str) -> String {
        let leader = self.high_bidder.unwrap_or(self.left_of(self.dealer_idx));
        if let Some(first_leader) = self.first_seat_with_turn_from(leader) {
            self.phase = PitchPhase::Play;
            self.trick_leader = Some(first_leader);
            self.turn_idx = first_leader;
            self.push_chatter(format!(
                "{} leads the first trick.",
                self.seats[first_leader]
            ));
            play_event.to_string()
        } else {
            self.finish_and_score_hand();
            "hand_scored".to_string()
        }
    }

    fn rebuild_seat_exchange_summaries(&mut self) {
        self.ensure_exchange_vectors();
        let mut parts: Vec<Vec<String>> = vec![Vec::new(); self.seats.len()];
        let mut passed_once: Vec<bool> = vec![false; self.seats.len()];

        for ev in &self.exchange_log {
            match ev {
                ExchangeEvent::KeptInitial {
                    seat, kept: InitialKeep::Cards(count) | InitialKeep::Trumps(count), ..
                } => {
                    if let Some(idx) = self.seat_index(seat) {
                        parts[idx].push(format!("kept {count}"));
                    }
                }
                ExchangeEvent::KittyPickupAll {
                    seat, kept_trumps, ..
                } => {
                    if let Some(idx) = self.seat_index(seat) {
                        parts[idx].push(format!("+{kept_trumps} from kitty"));
                    }
                }
                ExchangeEvent::KittyAutoFill {
                    seat,
                    drew_trumps,
                    hand_count,
                    ..
                } => {
                    if let Some(idx) = self.seat_index(seat) {
                        if *hand_count >= self.rules.keep_cards {
                            parts[idx].push(format!("drew {drew_trumps} to fill"));
                        } else {
                            parts[idx].push(format!("drew {drew_trumps}"));
                        }
                    }
                }
                ExchangeEvent::KittyLook {
                    seat,
                    cards_looked,
                    found_trump,
                    ..
                } => {
                    if let Some(idx) = self.seat_index(seat) {
                        if *found_trump {
                            if *cards_looked == 1 {
                                parts[idx].push("kept 1 from kitty".into());
                            } else {
                                parts[idx].push(format!("kept 1 on #{cards_looked}"));
                            }
                        } else {
                            parts[idx].push(format!("passed after {cards_looked} off"));
                        }
                    }
                }
                ExchangeEvent::KittyPass { from, to, .. } => {
                    if let Some(idx) = self.seat_index(from) {
                        passed_once[idx] = true;
                        parts[idx].push(format!("passed to {to}"));
                    }
                    if let Some(to_idx) = self.seat_index(to) {
                        if passed_once[to_idx] {
                            parts[to_idx].push("got kitty back".into());
                        }
                    }
                }
                ExchangeEvent::KittyDone { .. } => {}
                ExchangeEvent::BurnedTrumps { seat, count, .. } => {
                    if let Some(idx) = self.seat_index(seat) {
                        parts[idx].push(format!("burned {count}"));
                    }
                }
            }
        }

        for (i, segs) in parts.into_iter().enumerate() {
            if segs.is_empty() {
                self.seat_exchange[i].summary.clear();
            } else {
                let mut joined = segs.join(" · ");
                if let Some(first) = joined.get_mut(0..1) {
                    first.make_ascii_uppercase();
                }
                self.seat_exchange[i].summary = joined;
            }
        }
    }

    fn can_lay_down(&self) -> bool {
        if !self.holds_offsuits()
            || self.reveals.out_hands.is_empty()
            || !self.partner_revealed
            || self.hands.iter().enumerate().any(|(i, hand)| {
                hand.len() > self.rules.keep_cards || self.required_call(i).is_some()
            })
        {
            return false;
        }
        let team = self.bidding_team_indices();
        // A seat which just played its sixth card can still take this trick.
        // Never settle a contested trick early, even if that seat's hand is empty.
        let mut sides = self.hands.iter().enumerate()
            .filter(|(i, h)| {
                !h.is_empty() || self.current_trick.iter().any(|p| p.seat == self.seats[*i])
            })
            .map(|(i, _)| team.contains(&i));
        let first = sides.next();
        sides.all(|side| Some(side) == first)
    }

    fn advance_play(&mut self, seat_idx: usize, event: &str) -> String {
        let lay_down = self.can_lay_down();
        if !lay_down {
            if let Some(next) = self.next_seat_in_current_trick(seat_idx) {
                self.turn_idx = next;
                if self.current_trick.is_empty() {
                    self.trick_leader = Some(next);
                }
                return event.to_string();
            }
        }

        if let Some(lead) = self.current_trick.first() {
            let led_suit = effective_suit(&lead.card, self.trump.expect("trump set"), self.rules.points_mode);
            let winner_idx = self.trick_winner_idx(&self.current_trick);
            let winner = self.seats[winner_idx].clone();
            let number = self.completed_tricks.len() + 1;
            self.completed_tricks.push(CompletedTrick {
                number,
                led_suit,
                plays: std::mem::take(&mut self.current_trick),
                winner: winner.clone(),
            });
            self.push_chatter(format!("{winner} won trick {number}."));

            if !lay_down && number < self.rules.keep_cards {
                if let Some(leader) = self.first_seat_with_turn_from(winner_idx) {
                    self.trick_leader = Some(leader);
                    self.turn_idx = leader;
                    return "trick_completed".to_string();
                }
            }
        }
        if lay_down {
            for (seat, hand) in self.seats.iter().zip(&mut self.hands) {
                if !hand.is_empty() {
                    self.reveals.laid_hands.push(OpenHand {
                        seat: seat.clone(),
                        cards: std::mem::take(hand),
                    });
                }
            }
        }
        self.finish_and_score_hand();
        "hand_scored".to_string()
    }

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
        let public_burns: HashSet<_> = engine
            .private_exchange
            .iter()
            .flat_map(|detail| detail.burned_cards.iter().map(|c| c.id))
            .collect();
        let spec_view = engine.view_for(None);
        let mut spec_cards = HashSet::new();
        assert!(spec_view.state["rules"]["seed"].is_null());
        collect_card_ids_in_json(&spec_view.state, &mut spec_cards);
        assert!(public_burns.is_subset(&spec_cards));
        let private_all: HashSet<CardId> = engine
            .hands
            .iter()
            .flat_map(|h| h.iter().map(|c| c.id))
            .filter(|id| Some(*id) != engine.reveals.showing_off)
            .chain(engine.stock.iter().map(|c| c.id))
            .chain(engine.discards.iter().map(|c| c.id).filter(|id| !public_burns.contains(id)))
            .collect();
        for cid in &private_all {
            assert!(
                !spec_cards.contains(cid),
                "Spectator view leaked private card {cid}!"
            );
        }
        assert_eq!(spec_view.state["your_hand"].as_array().unwrap().len(), 0);
        assert!(spec_view.state["your_exchange"].is_null());
        assert_eq!(spec_view.legal_actions["allowed"], json!([]));

        // Each seated player sees ONLY their own hand — never another seat's hand or stock.
        for (idx, seat_id) in engine.seats.iter().enumerate() {
            let view = engine.view_for(Some(seat_id.clone()));
            let aside = &view.state["your_exchange"]["set_aside_card_ids"];
            for id in aside.as_array().unwrap() {
                assert!(engine.hands[idx].iter().any(|c| c.id == *id));
            }
            assert_eq!(view.state["current_trick"], spec_view.state["current_trick"]);
            assert_eq!(view.state["completed_tricks"], spec_view.state["completed_tricks"]);
            let play = view.legal_actions["allowed"]
                .as_array()
                .unwrap()
                .iter()
                .find(|a| a.get("burns_by_play").is_some());
            let allowed = view.legal_actions["allowed"].as_array().unwrap();
            let announce = allowed.iter().any(|a| a["action"] == "announce_out");
            assert_eq!(announce, engine.can_announce_out(idx));
            if announce {
                assert!(play.is_none());
            } else if engine.phase == PitchPhase::Play && idx == engine.turn_idx {
                let play = play.expect("active player must see their own preview");
                let previews = play["burns_by_play"].as_object().unwrap();
                let ids = play["playable_card_ids"].as_array().unwrap();
                assert_eq!(previews.len(), ids.len());
                let hand = &engine.hands[idx];
                for id in ids {
                    assert_eq!(&previews[&id.to_string()], aside);
                    let burns = previews[&id.to_string()].as_array().unwrap();
                    assert_eq!(
                        burns.len(),
                        hand.len().saturating_sub(engine.rules.keep_cards)
                    );
                    for burn in burns {
                        assert_ne!(burn, id);
                        assert!(hand.iter().any(|c| c.id == *burn));
                    }
                }
            } else {
                assert!(
                    play.is_none(),
                    "non-acting seat received a private burn preview"
                );
            }
            let mut visible = HashSet::new();
            collect_card_ids_in_json(&view.state, &mut visible);
            for (other_idx, other_hand) in engine.hands.iter().enumerate() {
                if other_idx == idx {
                    continue;
                }
                for card in other_hand {
                    if Some(card.id) == engine.reveals.showing_off {
                        assert_eq!(view.state["showing_off"]["card"], json!(card));
                        continue;
                    }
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
            let own_private_discards: HashSet<CardId> = engine
                .private_exchange
                .get(idx)
                .map(|pe| {
                    pe.burned_cards
                        .iter()
                        .map(|c| c.id)
                        .chain(pe.kitty_cards.iter().map(|c| c.id))
                        .collect()
                })
                .unwrap_or_default();
            for card in &engine.discards {
                if own_private_discards.contains(&card.id) || public_burns.contains(&card.id) {
                    continue;
                }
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

    fn choose_legal_discards(engine: &PitchEngine, seat_idx: usize) -> Vec<CardId> {
        let view = engine.view_for(Some(engine.seats[seat_idx].clone()));
        let options = &view.legal_actions["allowed"][0];
        assert_eq!(options["action"], "discard");
        let mut ids: Vec<CardId> =
            serde_json::from_value(options["discardable_card_ids"].clone()).unwrap();
        ids.truncate(options["min_cards"].as_u64().unwrap() as usize);
        ids
    }

    fn playable_ids(engine: &PitchEngine) -> Vec<CardId> {
        let view = engine.view_for(Some(engine.seats[engine.turn_idx].clone()));
        let play = &view.legal_actions["allowed"][0];
        assert_eq!(play["action"], "play_card");
        serde_json::from_value(play["playable_card_ids"].clone()).unwrap()
    }

    fn next_play(engine: &PitchEngine) -> Value {
        let view = engine.view_for(Some(engine.seats[engine.turn_idx].clone()));
        let choice = &view.legal_actions["allowed"][0];
        if choice["action"] == "announce_out" {
            assert!(engine.hands[engine.turn_idx].iter().all(|c| {
                !is_trump(c, engine.trump.unwrap(), engine.rules.points_mode)
            }));
            return choice.clone();
        }
        assert_eq!(choice["action"], "play_card");
        let ids = choice["playable_card_ids"].as_array().unwrap();
        assert!(!ids.is_empty());
        for id in ids {
            let card = engine.hands[engine.turn_idx].iter().find(|c| c.id == *id).unwrap();
            assert!(is_trump(card, engine.trump.unwrap(), engine.rules.points_mode));
        }
        json!({"action": "play_card", "card_id": ids[0]})
    }

    fn assert_five_hands(engine: &PitchEngine, trump: Suit) {
        let state = engine.view_for(None).state;
        let mut total = 0;
        for (i, hand) in engine.hands.iter().enumerate() {
            let trumps = hand.iter().filter(|c| is_trump(c, trump, PointsMode::Thirteen)).count();
            let summary = &engine.seat_exchange[i];
            assert_eq!(hand.len(), trumps.max(engine.rules.keep_cards));
            assert_eq!(summary.kept_initial + summary.drew_from_kitty, hand.len());
            assert_eq!(state["hand_counts"][&engine.seats[i]], hand.len());
            total += trumps;
        }
        assert_eq!(total, 17);
    }

    fn web_called_jack_deal(seed: u64, bidder: &str) -> PitchEngine {
        let rules = PitchRules { seed: Some(seed), ..PitchRules::default() };
        let mut game = PitchEngine::new(five_seats(), rules).unwrap();

        // Web Solo records a wasm32 seed. Reproduce its first deal in a native
        // test without changing how live native games shuffle or replay.
        let mut state = seed;
        game.stock = DeckSpec::PITCH_54.build();
        for i in (1..game.stock.len()).rev() {
            let j = (splitmix64_next(&mut state) as u32 as usize) % (i + 1);
            game.stock.swap(i, j);
        }
        game.hands.iter_mut().for_each(Vec::clear);
        game.deal_hands_from_stock();
        for seat in ["may", "frank", "jo", "sam", "grandpa"] {
            let action = if seat == bidder {
                json!({"action": "bid", "amount": 7})
            } else {
                json!({"action": "pass"})
            };
            game.apply_action(seat.into(), None, action).unwrap();
        }
        game.apply_action(
            bidder.into(),
            None,
            json!({"action": "choose_trump", "suit": "hearts", "call_partner_rank": "jack"}),
        )
        .unwrap();
        assert_five_hands(&game, Suit::Hearts);
        assert_card_conservation(&game);
        assert_secrecy(&game);
        game
    }

    fn assert_rejoins(game: &PitchEngine) {
        let restored = restore(game.snapshot()).unwrap();
        for viewer in game.seats.iter().cloned().map(Some).chain([None]) {
            assert_eq!(restored.view_for(viewer.clone()), game.view_for(viewer));
        }
    }

    #[test]
    fn the_bidder_finding_the_called_jack_in_the_kitty_must_lead_it() {
        let mut game = web_called_jack_deal(64, "grandpa");
        let [jack, ace] = ["J♥", "A♥"].map(card_named);
        assert_eq!(game.private_exchange[0].kitty_cards.last(), Some(&jack));
        assert!(game.hands[0].contains(&ace));
        assert_eq!(playable_ids(&game), [jack.id]);
        assert_eq!(game.view_for(None).state["going_alone"], false);
        assert_eq!(game.view_for(Some("grandpa".into())).state["going_alone"], true);
        let before = game.snapshot();
        assert!(game.apply_action(
            "grandpa".into(), None, json!({"action":"play_card", "card_id":ace.id})
        ).is_err());
        assert_eq!(game.snapshot(), before);
        game.apply_action("grandpa".into(), None, next_play(&game)).unwrap();
        let public = game.view_for(None).state;
        assert_eq!(public["current_trick"][0]["card"], json!(jack));
        assert_eq!(public["going_alone"], true);
        assert_eq!(public["bidding_team"], json!(["grandpa"]));
        assert_rejoins(&game);
    }

    #[test]
    fn a_real_deal_keeps_the_surprise_until_the_last_opponent_opens_their_hand() {
        let mut game = web_called_jack_deal(11_393_515, "sam");
        game.scores.insert("sam".into(), 43);
        game.scores.insert("may".into(), 50);
        game.scores.insert("frank".into(), 51);
        let public = game.view_for(None).state;
        for (i, seat) in game.seats.iter().enumerate() {
            assert_eq!(public["hand_counts"][seat], 6);
            if i != 4 {
                assert_eq!(public["seat_exchange"][seat], public["seat_exchange"]["frank"]);
                assert_eq!(public["exchange_log"][i]["kept_cards"], 6);
                assert!(public["exchange_log"][i].get("kept_trumps").is_none());
            }
        }
        assert_eq!(game.hands[2].iter().filter(|c| {
            !is_trump(c, Suit::Hearts, PointsMode::Thirteen)
        }).count(), 4);
        assert_eq!(game.seat_exchange[2].discarded_offsuit, 3);

        let play = |game: &mut PitchEngine, seat: &str, label: &str| {
            assert_eq!(game.seats[game.turn_idx], seat);
            let action = if label == "out" {
                json!({"action": "announce_out"})
            } else {
                json!({"action": "play_card", "card_id": card_named(label).id})
            };
            game.apply_action(seat.into(), Some(game.version()), action).unwrap();
            assert_card_conservation(game);
            assert_secrecy(game);
        };
        play(&mut game, "sam", "7♥");
        play(&mut game, "grandpa", "A♥");
        assert!(!game.partner_revealed);
        assert_eq!(playable_ids(&game), [card_named("J♥").id]);
        let before = game.snapshot();
        assert!(game.apply_action(
            "may".into(), None, json!({"action":"play_card", "card_id":card_named("9♥").id})
        ).is_err());
        assert_eq!(game.snapshot(), before);
        play(&mut game, "may", "J♥");
        assert_eq!(game.view_for(None).state["partner_seat"], "may");
        play(&mut game, "frank", "2♥");
        play(&mut game, "jo", "Lo☆");
        let before = game.snapshot();
        for seat in ["jo", "grandpa"] {
            assert!(game.apply_action(seat.into(), None, json!({"action":"announce_out"})).is_err());
        }
        assert_eq!(game.snapshot(), before);
        play(&mut game, "grandpa", "10♥");
        play(&mut game, "may", "9♥");
        play(&mut game, "frank", "3♦");
        assert_eq!(game.view_for(None).state["hand_counts"]["jo"], 5);
        play(&mut game, "jo", "out");
        play(&mut game, "sam", "Q♥");
        play(&mut game, "sam", "J♦");
        play(&mut game, "grandpa", "4♥");
        play(&mut game, "may", "Hi★");
        let public = game.view_for(None).state;
        assert_eq!(public["hand_counts"]["frank"], 4);
        assert_eq!(public["out_hands"].as_array().unwrap().len(), 1);
        assert!(game.hands[2].contains(&card_named("A♣")));
        assert!(game.off_aces(2).is_empty(), "a teammate is still holding cards");

        // Trade a hidden off-suit for a trump. Everyone outside that swap must
        // see identical counts, exchange, turn, history, actions and summary.
        let mut still_in: PitchEngine = serde_json::from_value(game.snapshot()).unwrap();
        let five = still_in.hands[1].iter().position(|c| *c == card_named("5♥")).unwrap();
        let [_, may, frank, ..] = still_in.hands.as_mut_slice() else { unreachable!() };
        std::mem::swap(&mut may[five], &mut frank[0]);
        assert_eq!(next_play(&still_in)["action"], "play_card");
        assert_eq!(next_play(&game)["action"], "announce_out");
        for viewer in [None, Some("grandpa".into()), Some("jo".into()), Some("sam".into())] {
            assert_eq!(game.view_for(viewer.clone()), still_in.view_for(viewer));
        }
        play(&mut game, "frank", "out");
        play(&mut game, "sam", "K♥");

        let ace = card_named("A♦");
        let show = json!({"action": "show_off_card", "card_id": ace.id});
        let holder = game.view_for(Some("grandpa".into()));
        assert_eq!(holder.legal_actions["allowed"][0], json!({"action": "announce_out"}));
        assert_eq!(holder.legal_actions["allowed"][1],
            json!({"action": "show_off_card", "card_ids": [ace.id]}));
        let public = game.view_for(None);
        assert_eq!(public.active_seats, ["grandpa"]);
        assert_eq!(public.state["hand_counts"]["grandpa"], 3);
        assert_eq!(public.state["hand_counts"]["may"], 3);
        assert!(public.state["showing_off"].is_null());
        assert!(public.state["laid_hands"].as_array().unwrap().is_empty());
        let before = game.snapshot();
        for (seat, action) in [
            ("grandpa", json!({"action":"play_card", "card_id":ace.id})),
            ("grandpa", json!({"action":"show_off_card", "card_id":card_named("J♣").id})),
            ("may", show.clone()),
        ] {
            assert!(game.apply_action(seat.into(), None, action).is_err());
            assert_eq!(game.snapshot(), before);
        }

        let mut direct = restore(before).unwrap();
        direct.apply_action("grandpa".into(), None, json!({"action": "announce_out"})).unwrap();
        game.apply_action("grandpa".into(), None, show.clone()).unwrap();
        let shown = game.view_for(None);
        assert_eq!(shown.active_seats, public.active_seats);
        for key in ["hand_counts", "current_trick", "completed_tricks", "out_hands", "laid_hands"] {
            assert_eq!(shown.state[key], public.state[key]);
        }
        assert_eq!(shown.state["showing_off"], json!({"seat":"grandpa","card":ace}));
        let own = game.view_for(Some("grandpa".into()));
        assert_eq!(own.state["showing_off"], shown.state["showing_off"]);
        assert_eq!(own.state["your_hand"], holder.state["your_hand"]);
        assert_eq!(own.legal_actions["allowed"][0]["action"], "announce_out");
        assert!(!own.legal_actions["allowed"].as_array().unwrap().iter()
            .any(|a| a["action"] == "show_off_card"));
        assert!(game.apply_action("grandpa".into(), None, show.clone()).is_err());
        assert_rejoins(&game);
        assert_secrecy(&game);

        rewind_with_host(&mut game, "sam");
        assert_eq!(game.view_for(None).state["showing_off"], Value::Null);
        assert_eq!(game.view_for(None).state["out_hands"], public.state["out_hands"]);
        game.apply_action("grandpa".into(), None, show).unwrap();
        let mut resumed = restore(game.snapshot()).unwrap();
        resumed.apply_action("grandpa".into(), None, json!({"action":"announce_out"})).unwrap();
        play(&mut game, "grandpa", "out");
        assert_rejoins(&game);
        assert_eq!(resumed.view_for(None), game.view_for(None));
        let end = game.view_for(None);
        for key in ["last_ledger", "out_hands", "laid_hands", "completed_tricks", "winner"] {
            assert_eq!(end.state[key], direct.view_for(None).state[key]);
        }
        assert!(end.state["showing_off"].is_null());
        assert_eq!(game.reveals.out_hands.len(), 3);
        assert_eq!(game.reveals.out_hands[2].seat, "grandpa");
        assert!(game.reveals.out_hands[2].cards.contains(&ace));
        assert_eq!(game.reveals.laid_hands.len(), 2);
        assert_eq!(game.reveals.laid_hands[0].seat, "may");
        assert_eq!(game.reveals.laid_hands[0].cards.len(), 3);
        assert_eq!(game.reveals.laid_hands[1].seat, "sam");
        assert_eq!(game.reveals.laid_hands[1].cards.len(), 2);
        assert!(game.hands.iter().all(Vec::is_empty));
        assert_eq!(game.completed_tricks.len(), 4);
        assert_eq!(game.completed_tricks[3].plays.len(), 1);
        assert_eq!(game.completed_tricks[3].plays[0].card, card_named("K♥"));
        let ledger = game.last_ledger.as_ref().unwrap();
        assert_eq!((ledger.bidding_team_points, ledger.defending_team_points), (9, 4));
        assert_eq!(ledger.total_awarded_points, 13);
        assert_eq!(ledger.bid_amount, 7);
        assert!(ledger.bid_made);
        assert_eq!(ledger.partner.as_deref(), Some("may"));
        assert!(ledger.awards.iter().all(|a| a.card != Some(ace)));
        for (label, seat) in [("2♥", "frank"), ("3♥", "may")] {
            let award = ledger.awards.iter().find(|a| a.card == Some(card_named(label))).unwrap();
            assert_eq!(award.won_by.as_deref(), Some(seat));
        }
        assert_eq!(end.scores["sam"], 52);
        assert_eq!(end.scores["may"], 59);
        assert_eq!(end.scores["frank"], 55);
        assert_eq!(end.state["winner"], "sam");
        assert!(end.finished);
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
        rules.enable_cut_ritual = true;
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

        assert_eq!(engine.phase, PitchPhase::Play);
        assert!(
            !engine.exchange_log.is_empty(),
            "public exchange_log must explain what each seat kept/drew/burned"
        );
        assert_five_hands(&engine, chosen_suit);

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
        let first_card = playable_ids(&engine)[0];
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
            let action = next_play(&engine);
            let was_revealed = engine.partner_revealed;
            if let Some(card_id) = action.get("card_id") {
                played.push((seat.clone(), card_id.clone()));
            }
            engine.apply_action(seat, Some(engine.version()), action).unwrap();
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
            let legal = playable_ids(&engine);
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
            assert_eq!(engine.phase, PitchPhase::Play);
            while engine.phase == PitchPhase::Play {
                let turn = engine.turn_idx;
                let s = engine.seats[turn].clone();
                engine.apply_action(s, Some(engine.version()), next_play(&engine)).unwrap();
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
    fn four_player_kitty_and_six_player_variants() {
        // 4-player 10-point Pitch enters Kitty phase (4*9=36 dealt, 18 in kitty, bidder auto-fills to 6).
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
        // Auto-fill ran for East (bidder) until holding 6 trumps (or kitty empty).
        assert_eq!(e4.phase, PitchPhase::Kitty);
        assert_eq!(e4.kitty_holder, Some(1)); // east
        assert_eq!(e4.hands[1].len(), 6);
        assert!(e4.stock.len() < 18);
        assert_card_conservation(&e4);
        assert_secrecy(&e4);

        // Pass kitty to partner (West = idx 3); West auto-fills to 6 (or kitty empties).
        e4.apply_action("east".into(), Some(e4.version()), json!({"action": "kitty_pass"}))
            .unwrap();
        assert_card_conservation(&e4);
        assert_secrecy(&e4);
        // The entire kitty must be exhausted; stopping early while cards remain is illegal.
        if e4.phase == PitchPhase::Kitty && !e4.stock.is_empty() {
            let holder = e4.seats[e4.kitty_holder.unwrap()].clone();
            assert!(e4
                .apply_action(holder.clone(), Some(e4.version()), json!({"action": "kitty_done"}))
                .is_err());
            while e4.phase == PitchPhase::Kitty {
                let h = e4.seats[e4.kitty_holder.unwrap()].clone();
                e4.apply_action(h, Some(e4.version()), json!({"action": "kitty_draw"}))
                    .unwrap();
            }
        }
        assert_eq!(e4.stock.len(), 0, "entire 4-player kitty must be exhausted");
        assert_eq!(e4.phase, PitchPhase::Play);
        assert_eq!(e4.hands.iter().map(Vec::len).sum::<usize>(), 16);
        for h in &e4.hands {
            assert!(h.iter().all(|c| is_trump(c, Suit::Clubs, PointsMode::Ten)));
        }
        assert_card_conservation(&e4);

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
    fn four_point_pitch_plays_all_six_cards_and_keeps_the_stock_private() {
        for (seats, call_from_stock) in [
            (four_seats(), false),
            (five_seats(), false),
            (five_seats(), true),
        ] {
            let players = seats.len();
            let mut game = create(
                seats.clone(),
                json!({
                    "points_mode": "three", "award_game_point": true, "target_score": 11,
                    "deal_cards": 6, "keep_cards": 6, "trump_only": false,
                    "min_bid": 2, "max_bid": 4, "allow_moon": false,
                    "call_partner": players == 5, "enable_cut_ritual": false, "seed": 42
                }),
            )
            .unwrap();
            let deal = game.snapshot();
            let stock = &deal["stock"];
            assert_eq!(stock.as_array().unwrap().len(), 52 - 6 * players);
            let bidder = &seats[1];
            let opening = game.view_for(Some(bidder.clone()));
            assert_eq!(opening.phase, "auction");
            assert_eq!(opening.state["your_hand"].as_array().unwrap().len(), 6);
            assert!(opening.legal_actions["allowed"].as_array().unwrap().contains(
                &json!({"action": "bid", "min_amount": 2, "max_amount": 4})
            ));
            game.apply_action(bidder.clone(), None, json!({"action": "bid", "amount": 2}))
                .unwrap();
            for seat in seats.iter().cycle().skip(2).take(players - 1) {
                game.apply_action(seat.clone(), None, json!({"action":"pass"})).unwrap();
            }
            let called = if call_from_stock { &stock[0] } else { &deal["hands"][3][0] };
            let mut choice = json!({"action": "choose_trump", "suit": called["face"]["suit"]});
            if players == 5 {
                choice["call_partner_rank"] = called["face"]["rank"].clone();
            }
            game.apply_action(bidder.clone(), None, choice).unwrap();
            let play = game.view_for(Some(bidder.clone()));
            assert_eq!(play.phase, "play");
            assert_eq!(play.active_seats, vec![bidder.clone()]);
            assert_eq!(play.state["going_alone"], false);
            assert_eq!(play.state["exchange_log"], json!([]));
            assert_eq!(game.snapshot()["hands"], deal["hands"]);
            assert_eq!(game.snapshot()["stock"], *stock);
            if players == 5 {
                assert!(play.state["partner_seat"].is_null());
                assert_eq!(game.view_for(Some(seats[3].clone())).state["you_are_partner"], !call_from_stock);
            } else {
                assert_eq!(play.state["partner_seat"], seats[3]);
            }
            game = restore(game.snapshot()).unwrap();
            for _ in 0..6 * players {
                let seat = game.view_for(None).active_seats[0].clone();
                let view = game.view_for(Some(seat.clone()));
                let card = &view.legal_actions["allowed"][0]["playable_card_ids"][0];
                game.apply_action(seat, Some(view.version), json!({"action":"play_card","card_id":card})).unwrap();
            }
            let summary = game.view_for(None);
            assert_eq!(summary.phase, "hand_summary");
            assert_eq!(summary.state["completed_tricks"].as_array().unwrap().len(), 6);
            assert_eq!(summary.state["going_alone"], call_from_stock);
            let ledger = &summary.state["last_ledger"];
            let partner = (!call_from_stock).then_some(&seats[3]);
            assert_eq!(ledger["partner"], json!(partner));
            assert_eq!(ledger["awards"].as_array().unwrap().len(), 4);
            assert_eq!(game.snapshot()["stock"], *stock);
            assert_eq!(game.snapshot()["discards"], json!([]));
        }
    }

    #[test]
    fn four_point_low_and_game_decide_the_race_to_eleven() {
        // East takes High and Jack in the first trick. South plays Low.
        // The defenders win Game on pips captured in the other three suits.
        let hands = [
            ["J♥", "A♣", "7♦", "6♠", "4♣", "2♦"],
            ["K♥", "2♣", "10♦", "Q♠", "5♣", "3♦"],
            ["4♥", "10♣", "K♦", "A♠", "J♣", "A♦"],
            ["9♥", "3♣", "Q♦", "10♠", "6♣", "J♦"],
        ];
        for (low_to_captor, must_bid_to_win) in [(false, true), (false, false), (true, true)] {
            let rules = PitchRules {
                points_mode: PointsMode::Three,
                award_game_point: true,
                target_score: 11,
                deal_cards: 6,
                min_bid: 2,
                enable_cut_ritual: false,
                low_to_captor,
                must_bid_to_win,
                ..PitchRules::default()
            };
            let mut game = PitchEngine::new(four_seats(), rules).unwrap();
            game.stock = DeckSpec::STANDARD_52.build();
            for (i, labels) in hands.iter().enumerate() {
                game.scores.insert(game.seats[i].clone(), if i % 2 == 1 { 7 } else { 10 });
                game.hands[i] = labels.iter().map(|label| {
                    let pos = game.stock.iter().position(|c| c.short_label() == *label).unwrap();
                    game.stock.swap_remove(pos)
                }).collect();
            }
            game.apply_action("east".into(), None, json!({"action": "bid", "amount": 2})).unwrap();
            for seat in ["south", "west", "north"] {
                game.apply_action(seat.into(), None, json!({"action":"pass"})).unwrap();
            }
            game.apply_action("east".into(), None, json!({"action":"choose_trump", "suit":"hearts"})).unwrap();
            for _ in 0..24 {
                let seat = game.seats[game.turn_idx].clone();
                let card = game.hands[game.turn_idx][0];
                game.apply_action(seat, None, json!({"action":"play_card", "card_id":card.id})).unwrap();
            }
            let ledger = game.last_ledger.as_ref().unwrap();
            let award = |key: &str| ledger.awards.iter().find(|a| a.category == key).unwrap();
            assert_eq!(award("high").card.unwrap().short_label(), "K♥");
            assert_eq!(award("low").card.unwrap().short_label(), "4♥");
            assert_eq!(award("low").won_by.as_deref(), Some(if low_to_captor { "east" } else { "south" }));
            assert_eq!(award("jack").team.as_deref(), Some("bidding"));
            assert_eq!(award("game").team.as_deref(), Some("defending"));
            assert_eq!(ledger.total_awarded_points, 4);
            assert_eq!(game.scores["east"], if low_to_captor { 10 } else { 9 });
            assert_eq!(game.scores["north"], if low_to_captor { 11 } else { 12 });
            assert_eq!(game.is_finished(), !must_bid_to_win);
        }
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
        fast_rules.must_bid_to_win = false;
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
        assert_eq!(fast.phase, PitchPhase::Play);
        let mut last_res = None;
        while fast.phase == PitchPhase::Play {
            let turn = fast.turn_idx;
            let s = fast.seats[turn].clone();
            last_res = Some(fast.apply_action(s, Some(fast.version()), next_play(&fast)).unwrap());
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
            rules.enable_cut_ritual = true;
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

            assert_eq!(engine.phase, PitchPhase::Play);
            assert_five_hands(&engine, suit);
            assert!(engine.seat_exchange.iter().all(|e| e.burned_trumps == 0));

            // Play all tricks (every played card MUST be trump under default trump-only rules!)
            while engine.phase == PitchPhase::Play {
                let turn = engine.turn_idx;
                let s = engine.seats[turn].clone();
                engine.apply_action(s, Some(engine.version()), next_play(&engine)).unwrap();
                assert_card_conservation(&engine);
                assert_secrecy(&engine);
            }

            let ledger = engine.last_ledger.as_ref().unwrap();
            assert_eq!(
                ledger.bidding_team_points + ledger.defending_team_points,
                ledger.total_awarded_points
            );
            let dead_points: i32 = engine
                .discards
                .iter()
                .filter(|c| is_point_trump_card(c, suit, PointsMode::Thirteen))
                .map(|c| if c.rank() == Some(Rank::Three) { 3 } else { 1 })
                .sum();
            assert_eq!(ledger.total_awarded_points + dead_points, 13, "seed {seed}");
        }
    }

    // The first two chairs and the kitty have the specified cards, padded
    // with off-suits. Deal the rest of the physical deck to the other seats.
    fn hearts_deal(
        seats: Vec<SeatId>,
        deal_cards: usize,
        bidder: &[&str],
        next: &[&str],
        kitty: &[&str],
    ) -> PitchEngine {
        let rules = PitchRules {
            deal_cards,
            enable_cut_ritual: false,
            seed: Some(1),
            ..PitchRules::default()
        };
        let mut game = PitchEngine::new(seats, rules).unwrap();
        let mut deck = DeckSpec::PITCH_54.build();
        let mut take = |labels: &[&str]| -> Vec<Card> {
            labels
                .iter()
                .map(|&label| {
                    let i = deck.iter().position(|c| c.short_label() == label).unwrap();
                    deck.remove(i)
                })
                .collect()
        };
        let kitty_size = game.stock.len();
        game.stock = take(kitty);
        game.hands[0] = take(bidder);
        game.hands[1] = take(next);
        deck.sort_by_key(|c| is_trump(c, Suit::Hearts, game.rules.points_mode));
        game.stock
            .extend(deck.drain(..kitty_size - game.stock.len()));
        game.stock.reverse();
        for (i, hand) in game.hands.iter_mut().enumerate() {
            if i > 1 {
                hand.clear();
            }
            hand.extend(deck.drain(..deal_cards - hand.len()));
        }
        game.phase = PitchPhase::ChooseTrumpAndPartner;
        game.high_bidder = Some(0);
        game.high_bid = Some(7);
        game.turn_idx = 0;
        assert_card_conservation(&game);
        game
    }

    fn choose_hearts(game: &mut PitchEngine, call: &str) {
        game.apply_action(
            game.seats[0].clone(),
            None,
            json!({"action": "choose_trump", "suit": "hearts", "call_partner_rank": call}),
        )
        .unwrap();
    }

    fn rewind_with_host(game: &mut PitchEngine, proposer: &str) {
        game.apply_action(proposer.into(), None, json!({"action": "propose_rewind"}))
            .unwrap();
        let result = game
            .apply_action(
                game.seats[0].clone(),
                None,
                json!({"action": "approve_rewind"}),
            )
            .unwrap();
        assert_eq!(result.event, "rewound");
    }

    fn card_named(label: &str) -> Card {
        DeckSpec::PITCH_54
            .build()
            .into_iter()
            .find(|c| c.short_label() == label)
            .unwrap()
    }

    #[test]
    fn eight_trumps_in_diamonds_set_aside_the_four_and_five_before_any_lead() {
        let rules = PitchRules {
            enable_cut_ritual: false,
            seed: Some(if cfg!(target_pointer_width = "32") { 4_282_918_995 } else { 1_061_448_718 }),
            ..PitchRules::default()
        };
        let mut game = PitchEngine::new(five_seats(), rules).unwrap();
        for i in 1..5 {
            game.apply_action(game.seats[i].clone(), None, json!({"action": "pass"})).unwrap();
        }
        let bidder = game.seats[0].clone();
        game.apply_action(bidder.clone(), None, json!({"action": "bid", "amount": 10})).unwrap();
        game.apply_action(
            bidder.clone(),
            None,
            json!({"action": "choose_trump", "suit": "diamonds", "call_partner_rank": "jack"}),
        )
        .unwrap();

        let kept = ["A♦", "K♦", "Q♦", "J♥", "7♦", "6♦"].map(card_named);
        let burns = ["4♦", "5♦"].map(card_named);
        let drawn = ["4♦", "5♦", "7♦", "J♥"].map(card_named);
        assert_eq!(game.hands[0].len(), 8);
        assert!(kept.iter().chain(&burns).all(|c| game.hands[0].contains(c)));
        assert_eq!(game.private_exchange[0].drawn_trumps.len(), 4);
        assert!(drawn.iter().all(|c| game.private_exchange[0].drawn_trumps.contains(c)));
        let legal = playable_ids(&game);
        assert_eq!(legal.len(), 6);
        assert!(kept.iter().all(|c| legal.contains(&c.id)));
        let owner = game.view_for(Some(bidder.clone()));
        let ids = json!(burns.map(|card| card.id));
        assert_eq!(owner.state["your_exchange"]["set_aside_card_ids"], ids);
        assert_eq!(owner.state["your_exchange"]["burned_cards"], json!([]));
        assert_secrecy(&game);
        let before = game.snapshot();
        for card in burns {
            assert!(
                game.apply_action(
                    bidder.clone(),
                    None,
                    json!({"action": "play_card", "card_id": card.id}),
                )
                .is_err()
            );
            assert_eq!(game.snapshot(), before);
        }
        for card in kept {
            let mut trial = restore(before.clone()).unwrap();
            let play = &owner.legal_actions["allowed"][0];
            assert_eq!(play["burns_by_play"][card.id.to_string()], ids);
            trial
                .apply_action(
                    bidder.clone(),
                    None,
                    json!({"action": "play_card", "card_id": card.id}),
                )
                .unwrap();
            let restored = restore(trial.snapshot()).unwrap();
            for viewer in game.seats.iter().cloned().map(Some).chain([None]) {
                let v = restored.view_for(viewer);
                let play = &v.state["current_trick"][0];
                assert_eq!(play["card"], json!(card));
                assert_eq!(play["burned_cards"], json!(burns));
                assert_eq!(v.state["hand_counts"][&bidder], 5);
                assert!(v.state["partner_seat"].is_null());
            }
            let after = restored.view_for(Some(bidder.clone()));
            assert_eq!(after.state["your_exchange"]["set_aside_card_ids"], json!([]));
            assert_eq!(after.state["your_exchange"]["burned_cards"], json!(burns));
        }
    }

    #[test]
    fn five_handed_kitty_is_private_and_every_lead_burns_the_same_surplus() {
        let kitty = ["4♣", "J♦", "6♦", "K♠", "9♥", "3♣", "4♦", "7♦", "A♥"];
        let mut game = hearts_deal(
            five_seats(),
            9,
            &["6♥", "2♥", "3♥", "Lo☆", "K♥"],
            &[],
            &kitty,
        );
        choose_hearts(&mut game, "jack");
        assert_eq!(game.phase, PitchPhase::Play);
        let bidder = game.view_for(Some("grandpa".into()));
        let exchange = &bidder.state["your_exchange"];
        assert_eq!(exchange["kitty_cards"], json!(kitty.map(card_named)));
        assert_eq!(
            exchange["drawn_trumps"],
            json!(["J♦", "9♥", "A♥"].map(card_named))
        );
        assert_eq!(exchange["burned_cards"], json!([]));
        assert_eq!(bidder.state["your_hand"].as_array().unwrap().len(), 8);
        let public = game.view_for(None);
        assert!(public.state["your_exchange"].is_null());
        assert_eq!(public.state["hand_counts"]["grandpa"], 8);
        let counts = &public.state["seat_exchange"]["grandpa"];
        assert_eq!(counts["kept_initial"], 5);
        assert_eq!(counts["kitty_cards_looked"], 9);
        assert_eq!(counts["drew_from_kitty"], 3);
        assert_eq!(counts["burned_trumps"], 0);
        assert_secrecy(&game);

        let [six, nine, king, ace] = ["6♥", "9♥", "K♥", "A♥"].map(card_named);
        let previews = &bidder.legal_actions["allowed"][0]["burns_by_play"];
        assert_eq!(previews[ace.id.to_string()], json!([six.id, nine.id]));
        assert_eq!(previews[king.id.to_string()], json!([six.id, nine.id]));
        assert!(previews.get(six.id.to_string()).is_none());
        assert!(previews.get(nine.id.to_string()).is_none());
        let before = game.snapshot();
        for (actor, version, card) in [
            ("may", game.version(), six),
            ("grandpa", game.version() - 1, ace),
            ("grandpa", game.version(), card_named("4♣")),
            ("grandpa", game.version(), six),
            ("grandpa", game.version(), nine),
        ] {
            assert!(
                game.apply_action(
                    actor.into(),
                    Some(version),
                    json!({"action": "play_card", "card_id": card.id})
                )
                .is_err()
            );
            assert_eq!(game.snapshot(), before);
        }
        let burns = [six, nine];
        for play in [king, ace] {
            let mut restored = restore(before.clone()).unwrap();
            let actor = "grandpa".to_string();
            restored
                .apply_action(
                    actor.clone(),
                    None,
                    json!({"action": "play_card", "card_id": play.id}),
                )
                .unwrap();
            let own = restored.view_for(Some(actor));
            assert_eq!(own.state["current_trick"][0]["card"], json!(play));
            assert_eq!(own.state["your_exchange"]["burned_cards"], json!(burns));
            assert_eq!(own.state["your_hand"].as_array().unwrap().len(), 5);
            let other = restored.view_for(Some("may".into()));
            assert_eq!(other.state["current_trick"][0]["burned_cards"], json!(burns));
            assert_eq!(other.state["your_exchange"]["kitty_cards"], json!([]));
            assert_eq!(other.state["your_exchange"]["burned_cards"], json!([]));
            assert_eq!(other.state["hand_counts"]["grandpa"], 5);
            assert_eq!(
                other.state["exchange_log"]
                    .as_array()
                    .unwrap()
                    .last()
                    .unwrap(),
                &json!({"kind": "burned_trumps", "seat": "grandpa", "count": 2, "hand_count": 5})
            );
        }
    }

    #[test]
    fn defender_keeps_excess_across_team_kitty_and_another_players_lead() {
        for (seats, deal) in [
            (four_seats(), 9),
            (five_seats(), 9),
            (six_seats(), 8),
            (six_seats(), 9),
        ] {
            let mut game = hearts_deal(
                seats,
                deal,
                &["A♥", "J♦", "J♥", "10♥", "9♥", "8♥"],
                &["2♥", "3♥", "4♥", "5♥", "6♥", "7♥", "K♥"],
                &[],
            );
            let bidder = game.seats[0].clone();
            let defender = game.seats[1].clone();
            choose_hearts(&mut game, "alone");
            if game.phase == PitchPhase::Kitty {
                assert_eq!(game.hands[1].len(), 7);
                assert_eq!(game.seat_exchange[1].burned_trumps, 0);
                game.apply_action(bidder.clone(), None, json!({"action": "kitty_pass"}))
                    .unwrap();
            }
            assert_eq!(game.phase, PitchPhase::Play);
            assert_eq!(game.hands[1].len(), 7);
            let [four, five] = ["4♥", "5♥"].map(card_named);
            let waiting = game.view_for(Some(defender.clone()));
            assert_eq!(waiting.state["your_exchange"]["set_aside_card_ids"], json!([four.id]));
            let bidder_view = game.view_for(Some(bidder.clone()));
            assert_eq!(bidder_view.state["your_exchange"]["set_aside_card_ids"], json!([]));
            let ace = card_named("A♥");
            let lead = &bidder_view.legal_actions["allowed"][0];
            assert_eq!(lead["burns_by_play"][ace.id.to_string()], json!([]));
            game.apply_action(
                bidder,
                None,
                json!({"action": "play_card", "card_id": ace.id}),
            )
            .unwrap();
            let public = game.view_for(None);
            assert_eq!(public.state["hand_counts"][&defender], 7);
            assert_eq!(public.state["seat_exchange"][&defender]["burned_trumps"], 0);
            assert!(game.private_exchange[1].burned_cards.is_empty());
            assert!(!playable_ids(&game).contains(&four.id));
            game.apply_action(
                defender.clone(),
                None,
                json!({"action": "play_card", "card_id": five.id}),
            )
            .unwrap();
            assert_eq!(game.private_exchange[1].burned_cards, [four]);
            assert_eq!(game.view_for(None).state["current_trick"][1]["burned_cards"], json!([four]));
            assert_eq!(game.view_for(None).state["hand_counts"][&defender], 5);
            assert_eq!(game.seat_exchange[1].burned_trumps, 1);
            assert_card_conservation(&game);
            assert_secrecy(&game);
        }
    }

    #[test]
    fn each_burn_stays_under_its_own_card_and_cannot_win_the_trick() {
        for mode in [PointsMode::Ten, PointsMode::Thirteen] {
            let mut game = hearts_deal(
                five_seats(),
                9,
                &["A♥", "K♥", "Q♥", "J♥", "J♦", "Lo☆", "10♥", "2♥"],
                &["3♥", "3♦", "Hi★", "4♥", "5♥", "6♥", "7♥", "8♥", "9♥"],
                &[],
            );
            game.rules.points_mode = mode;
            choose_hearts(&mut game, "alone");
            for (index, label) in ["10♥", "Hi★"].into_iter().enumerate() {
                assert_secrecy(&game);
                game.apply_action(
                    game.seats[index].clone(),
                    None,
                    json!({"action": "play_card", "card_id": card_named(label).id}),
                )
                .unwrap();
            }
            if mode == PointsMode::Thirteen {
                for seat in ["frank", "jo", "sam"] {
                    assert_eq!(game.seats[game.turn_idx], seat);
                    game.apply_action(seat.into(), None, json!({"action": "announce_out"})).unwrap();
                }
            }
            let restored = restore(game.snapshot()).unwrap();
            let public = restored.view_for(None);
            let trick = &public.state["last_trick"];
            assert_eq!(trick["winner"], "may");
            assert_eq!(trick["plays"].as_array().unwrap().len(), 2);
            assert_eq!(trick["plays"][0]["burned_cards"], json!(["Q♥", "K♥"].map(card_named)));
            let extra = if mode == PointsMode::Ten { 2 } else { 3 };
            let burns = ["4♥", "5♥", "6♥"].map(card_named);
            assert_eq!(trick["plays"][1]["burned_cards"], json!(&burns[..extra]));
            assert_eq!(public.state["completed_tricks"][0], *trick);
            assert_secrecy(&game);
            assert_card_conservation(&game);
        }
    }

    #[test]
    fn called_king_is_protected_even_when_a_point_must_burn() {
        let mut game = hearts_deal(
            five_seats(),
            9,
            &["3♥", "Lo☆", "8♥", "A♥", "J♦", "3♦", "K♥", "J♥"],
            &[],
            &[],
        );
        choose_hearts(&mut game, "king");
        assert_eq!(game.phase, PitchPhase::Play);
        let [king, eight, three, off_three] = ["K♥", "8♥", "3♥", "3♦"].map(card_named);
        let allowed = game.view_for(Some("grandpa".into())).legal_actions;
        let previews = &allowed["allowed"][0]["burns_by_play"];
        assert!(previews.get(eight.id.to_string()).is_none());
        assert_eq!(
            previews[king.id.to_string()],
            json!([eight.id, off_three.id])
        );
        assert!(previews.get(off_three.id.to_string()).is_none());
        assert!(previews.get(three.id.to_string()).is_none());
        assert_eq!(playable_ids(&game), [king.id]);
        game.apply_action(
            "grandpa".into(),
            None,
            json!({"action": "play_card", "card_id": king.id}),
        )
        .unwrap();
        assert_eq!(game.private_exchange[0].burned_cards, [eight, off_three]);
        assert!(game.hands[0].contains(&three));
        assert!(game.partner_revealed);
        assert_card_conservation(&game);
        assert_secrecy(&game);
    }

    #[test]
    fn a_play_that_would_burn_the_called_card_is_never_offered() {
        let mut game = hearts_deal(five_seats(), 9, &["K♥", "A♥", "4♥", "2♥"], &[], &[]);
        game.rules.keep_cards = 1;
        choose_hearts(&mut game, "king");
        let [king, ace, four, two] = ["K♥", "A♥", "4♥", "2♥"].map(card_named);
        assert_eq!(playable_ids(&game), [king.id]);
        let before = game.snapshot();
        assert!(
            game.apply_action(
                "grandpa".into(),
                None,
                json!({"action": "play_card", "card_id": ace.id})
            )
            .is_err()
        );
        assert_eq!(game.snapshot(), before);
        game.apply_action(
            "grandpa".into(),
            None,
            json!({"action": "play_card", "card_id": king.id}),
        )
        .unwrap();
        assert!(game.partner_revealed);
        assert!(game.hands[0].is_empty());
        assert_eq!(game.private_exchange[0].burned_cards, [four, two, ace]);
        assert_card_conservation(&game);
        assert_secrecy(&game);
    }

    #[test]
    fn manual_exchange_discards_only_off_suits_even_with_eight_trumps() {
        for trump_only in [true, false] {
            let mut game = hearts_deal(
                five_seats(),
                9,
                &["A♥", "J♦", "Lo☆", "9♥", "8♥", "4♥", "3♥", "2♥"],
                &[],
                &[],
            );
            game.rules.auto_discard = false;
            game.rules.trump_only = trump_only;
            choose_hearts(&mut game, "alone");
            assert_eq!(game.phase, PitchPhase::Exchange);
            let discard = &game.view_for(Some("grandpa".into())).legal_actions["allowed"][0];
            assert_eq!(discard["min_cards"], 10);
            assert_eq!(discard["max_cards"], 10);
            assert_eq!(discard["keep_cards"], 8);
            assert_eq!(
                discard["mandatory_discard_card_ids"],
                discard["discardable_card_ids"]
            );
            let off = choose_legal_discards(&game, 0);
            let before = game.snapshot();
            for card in ["2♥", "A♥", "4♥"] {
                let mut illegal = off.clone();
                illegal[0] = card_named(card).id;
                assert!(
                    game.apply_action(
                        "grandpa".into(),
                        None,
                        json!({"action": "discard", "card_ids": illegal})
                    )
                    .is_err()
                );
                assert_eq!(game.snapshot(), before);
            }
            for i in 0..5 {
                let drop = choose_legal_discards(&game, i);
                game.apply_action(
                    game.seats[i].clone(),
                    None,
                    json!({"action": "discard", "card_ids": drop}),
                )
                .unwrap();
            }
            assert_eq!(game.phase, PitchPhase::Play);
            assert_eq!(game.hands[0].len(), 8);
            assert!(game.private_exchange[0].burned_cards.is_empty());
            let [ace, two, four, eight] = ["A♥", "2♥", "4♥", "8♥"].map(card_named);
            game.apply_action(
                "grandpa".into(),
                None,
                json!({"action": "play_card", "card_id": ace.id}),
            )
            .unwrap();
            assert_eq!(game.private_exchange[0].burned_cards, [four, eight]);
            assert!(game.hands[0].contains(&two));
            assert_card_conservation(&game);
            assert_secrecy(&game);
        }
    }

    #[test]
    fn seven_points_set_aside_the_lowest_point_and_it_scores_for_nobody() {
        let mut game = hearts_deal(
            five_seats(),
            9,
            &["A♥", "J♥", "J♦", "Hi★", "Lo☆", "10♥", "2♥"],
            &[],
            &[],
        );
        choose_hearts(&mut game, "alone");
        assert_eq!(game.phase, PitchPhase::Play);
        let [ace, two, ten] = ["A♥", "2♥", "10♥"].map(card_named);
        let allowed = game.view_for(Some("grandpa".into())).legal_actions;
        let previews = &allowed["allowed"][0]["burns_by_play"];
        assert_eq!(previews[ace.id.to_string()], json!([two.id]));
        assert_eq!(previews[ten.id.to_string()], json!([two.id]));
        assert!(previews.get(two.id.to_string()).is_none());
        game.apply_action(
            "grandpa".into(),
            None,
            json!({"action": "play_card", "card_id": ace.id}),
        )
        .unwrap();
        assert_eq!(game.private_exchange[0].burned_cards, [two]);
        assert_eq!(game.view_for(None).state["current_trick"][0]["burned_cards"], json!([two]));
        while game.phase == PitchPhase::Play {
            let actor = game.seats[game.turn_idx].clone();
            game.apply_action(actor, None, next_play(&game)).unwrap();
        }
        assert_eq!(game.private_exchange[0].burned_cards, [two]);
        let ledger = game.last_ledger.as_ref().unwrap();
        let low = ledger.awards.iter().find(|a| a.category == "low").unwrap();
        assert!(low.won_by.is_none());
        assert!(low.played_by.is_none());
        assert_eq!(ledger.total_awarded_points, 12);
        let rejoined = restore(game.snapshot()).unwrap().view_for(None);
        assert_eq!(rejoined.state["completed_tricks"][0]["plays"][0]["burned_cards"], json!([two]));
        assert!(rejoined.state["completed_tricks"][1]["plays"][0].get("burned_cards").is_none());
        assert_secrecy(&game);
        assert_card_conservation(&game);
    }

    #[test]
    fn a_leader_out_of_trump_declares_before_the_other_side_lays_down() {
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
        engine.partner_revealed = true;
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
        assert_eq!(engine.seats[engine.turn_idx], "frank");
        assert_eq!(next_play(&engine), json!({"action": "announce_out"}));
        engine.apply_action("frank".into(), None, next_play(&engine)).unwrap();
        assert_eq!(engine.completed_tricks.len(), 1);
        assert_eq!(engine.reveals.out_hands[0].cards, [a_d]);
        assert_eq!(engine.reveals.laid_hands[0].cards, [three_c, two_c]);
        assert_eq!(engine.phase, PitchPhase::HandSummary);
        let ledger = engine.last_ledger.as_ref().unwrap();
        // Grandpa captured 3♣ (3) + Low 2♣ (1) = 4 pts; Frank captured High A♣ (1) = 1 pt.
        assert_eq!(ledger.bidding_team_points, 4);
        assert_eq!(ledger.defending_team_points, 1);
        assert_card_conservation(&engine);
    }

    #[test]
    fn first_joker_played_beats_second_joker_in_both_orders() {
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
        let ten_h = find_std(Suit::Hearts, Rank::Ten);
        let two_h = find_std(Suit::Hearts, Rank::Two);

        // Both orders: (Low then High) AND (High then Low) -> first joker played MUST win!
        for (first_joker, second_joker) in [(lo_joker, hi_joker), (hi_joker, lo_joker)] {
            let mut rules = PitchRules::default();
            assert!(rules.first_joker_high);
            rules.enable_cut_ritual = false;
            rules.seed = Some(9);
            let mut engine = PitchEngine::new(five_seats(), rules).unwrap();
            engine.phase = PitchPhase::Play;
            engine.trump = Some(Suit::Hearts);
            engine.high_bidder = Some(0);
            engine.high_bid = Some(5);
            engine.going_alone = true;
            engine.turn_idx = 0;
            engine.trick_leader = Some(0);
            engine.stock.clear();
            let used: HashSet<CardId> = [ten_h.id, first_joker.id, second_joker.id, two_h.id]
                .into_iter()
                .collect();
            engine.hands = vec![
                vec![ten_h],
                vec![first_joker],
                vec![second_joker],
                vec![two_h],
                vec![],
            ];
            engine.discards = deck.iter().copied().filter(|c| !used.contains(&c.id)).collect();
            assert_card_conservation(&engine);

            engine
                .apply_action("grandpa".into(), Some(engine.version()), json!({"action": "play_card", "card_id": ten_h.id}))
                .unwrap();
            engine
                .apply_action("may".into(), Some(engine.version()), json!({"action": "play_card", "card_id": first_joker.id}))
                .unwrap();
            engine
                .apply_action("frank".into(), Some(engine.version()), json!({"action": "play_card", "card_id": second_joker.id}))
                .unwrap();
            engine
                .apply_action("jo".into(), Some(engine.version()), json!({"action": "play_card", "card_id": two_h.id}))
                .unwrap();

            // May played the first joker -> May MUST win over Frank's second joker and Grandpa's 10♥!
            assert_eq!(engine.completed_tricks[0].winner, "may");
            let ledger = engine.last_ledger.as_ref().unwrap();
            // "two takes itself" -> Jo played 2♥ so Jo keeps Low even though May won the trick!
            let low = ledger.awards.iter().find(|a| a.category == "low").unwrap();
            assert_eq!(low.played_by.as_deref(), Some("jo"));
            assert_eq!(low.won_by.as_deref(), Some("jo"));
            // High belongs strictly to the Ace of trump (burned/unplayed here -> nobody gets High!).
            let high = ledger.awards.iter().find(|a| a.category == "high").unwrap();
            assert_eq!(high.card, None);
            assert_eq!(high.won_by, None);
            // Both jokers award 1 point each with equal "Joker" label.
            let joker_awards: Vec<&PointAward> = ledger
                .awards
                .iter()
                .filter(|a| a.category == "high_joker" || a.category == "low_joker")
                .collect();
            assert_eq!(joker_awards.len(), 2);
            assert!(joker_awards.iter().all(|a| a.label == "Joker" && a.points == 1));
        }
    }

    #[test]
    fn burned_point_cards_including_two_and_ace_are_dead_and_never_reassigned() {
        let deck = DeckSpec::PITCH_54.build();
        let find_std = |s: Suit, r: Rank| {
            *deck
                .iter()
                .find(|c| matches!(c.face, CardFace::Standard { suit, rank } if suit == s && rank == r))
                .unwrap()
        };
        let king_h = find_std(Suit::Hearts, Rank::King);
        let four_h = find_std(Suit::Hearts, Rank::Four);
        let ten_h = find_std(Suit::Hearts, Rank::Ten);

        // Neither A♥ nor 2♥ is played (as when forced-burned): K♥ MUST NOT get High and 4♥ MUST NOT get Low!
        let mut engine = PitchEngine::new(five_seats(), PitchRules::default()).unwrap();
        engine.phase = PitchPhase::Play;
        engine.trump = Some(Suit::Hearts);
        engine.high_bidder = Some(0);
        engine.high_bid = Some(5);
        engine.going_alone = true;
        engine.turn_idx = 0;
        engine.trick_leader = Some(0);
        engine.stock.clear();
        let used: HashSet<CardId> = [king_h.id, ten_h.id, four_h.id].into_iter().collect();
        engine.hands = vec![vec![king_h], vec![ten_h], vec![four_h], vec![], vec![]];
        engine.discards = deck.iter().copied().filter(|c| !used.contains(&c.id)).collect();

        engine
            .apply_action("grandpa".into(), Some(engine.version()), json!({"action": "play_card", "card_id": king_h.id}))
            .unwrap();
        engine
            .apply_action("may".into(), Some(engine.version()), json!({"action": "play_card", "card_id": ten_h.id}))
            .unwrap();
        engine
            .apply_action("frank".into(), Some(engine.version()), json!({"action": "play_card", "card_id": four_h.id}))
            .unwrap();

        let ledger = engine.last_ledger.as_ref().unwrap();
        let high = ledger.awards.iter().find(|a| a.category == "high").unwrap();
        let low = ledger.awards.iter().find(|a| a.category == "low").unwrap();
        assert_eq!(high.won_by, None, "burned Ace must not award High to King");
        assert_eq!(low.won_by, None, "burned Two must not award Low to Four");
        // Only the 10♥ (1 pt) was played and captured by Grandpa!
        assert_eq!(ledger.total_awarded_points, 1);
        assert_eq!(ledger.bidding_team_points, 1);
        assert_eq!(ledger.defending_team_points, 0);
    }

    #[test]
    fn two_takes_itself_by_default_even_when_captured_by_other_team() {
        let rules = PitchRules::default();
        assert!(!rules.low_to_captor, "default 13-point Pitch must give Low to who played it");

        let deck = DeckSpec::PITCH_54.build();
        let find_std = |s: Suit, r: Rank| {
            *deck
                .iter()
                .find(|c| matches!(c.face, CardFace::Standard { suit, rank } if suit == s && rank == r))
                .unwrap()
        };
        let ace_s = find_std(Suit::Spades, Rank::Ace);
        let two_s = find_std(Suit::Spades, Rank::Two);

        let mut engine = PitchEngine::new(five_seats(), rules).unwrap();
        engine.phase = PitchPhase::Play;
        engine.trump = Some(Suit::Spades);
        engine.high_bidder = Some(0); // grandpa bids alone
        engine.high_bid = Some(5);
        engine.going_alone = true;
        engine.turn_idx = 0;
        engine.trick_leader = Some(0);
        engine.stock.clear();
        let used: HashSet<CardId> = [ace_s.id, two_s.id].into_iter().collect();
        engine.hands = vec![vec![ace_s], vec![two_s], vec![], vec![], vec![]];
        engine.discards = deck.iter().copied().filter(|c| !used.contains(&c.id)).collect();

        engine
            .apply_action("grandpa".into(), Some(engine.version()), json!({"action": "play_card", "card_id": ace_s.id}))
            .unwrap();
        engine
            .apply_action("may".into(), Some(engine.version()), json!({"action": "play_card", "card_id": two_s.id}))
            .unwrap();

        assert_eq!(engine.completed_tricks[0].winner, "grandpa");
        let ledger = engine.last_ledger.as_ref().unwrap();
        let low = ledger.awards.iter().find(|a| a.category == "low").unwrap();
        assert_eq!(low.played_by.as_deref(), Some("may"));
        assert_eq!(low.won_by.as_deref(), Some("may"));
        assert_eq!(low.team.as_deref(), Some("defending"));
        // Grandpa got High (1), May kept Low (1) despite Grandpa winning the trick!
        assert_eq!(ledger.bidding_team_points, 1);
        assert_eq!(ledger.defending_team_points, 1);
    }

    #[test]
    fn first_play_forces_burning_king_to_keep_ten_and_all_point_cards() {
        let names = ["A♥", "K♥", "J♥", "J♦", "10♥", "3♥", "2♥"];
        let [ace_h, king_h, jack_h, off_j, ten_h, three_h, two_h] = names.map(card_named);
        let mut engine = hearts_deal(five_seats(), 9, &names, &[], &[]);
        choose_hearts(&mut engine, "alone");
        assert_eq!(engine.phase, PitchPhase::Play);
        assert_eq!(engine.hands[0].len(), 7);
        let choices = engine.view_for(Some("grandpa".into())).legal_actions;
        let preview = &choices["allowed"][0]["burns_by_play"];
        assert!(preview.get(king_h.id.to_string()).is_none());
        assert!(!playable_ids(&engine).contains(&king_h.id));
        for pt in [ace_h, jack_h, off_j, ten_h, three_h, two_h] {
            assert_eq!(preview[pt.id.to_string()], json!([king_h.id]));
        }
        let before = engine.snapshot();
        assert!(
            engine
                .apply_action(
                    "grandpa".into(),
                    None,
                    json!({"action": "play_card", "card_id": king_h.id})
                )
                .is_err()
        );
        assert_eq!(before, engine.snapshot());
        engine
            .apply_action(
                "grandpa".into(),
                None,
                json!({"action": "play_card", "card_id": ace_h.id}),
            )
            .unwrap();
        assert_eq!(engine.hands[0], [jack_h, off_j, ten_h, three_h, two_h]);

        let pub_view = engine.view_for(Some("may".into()));
        assert_eq!(pub_view.state["current_trick"][0]["burned_cards"], json!([king_h]));
        assert_eq!(
            pub_view.state["seat_exchange"]["grandpa"]["burned_trumps"],
            1
        );
        assert!(
            pub_view.state["seat_exchange"]["grandpa"]["summary"]
                .as_str()
                .unwrap()
                .contains("burned 1")
        );
        let grandpa_view = engine.view_for(Some("grandpa".into()));
        let burned = grandpa_view.state["your_exchange"]["burned_cards"]
            .as_array()
            .unwrap();
        assert_eq!(burned.len(), 1);
        assert_eq!(burned[0]["id"], king_h.id);
        assert_card_conservation(&engine);
        assert_secrecy(&engine);
    }

    #[test]
    fn must_bid_to_win_blocks_defenders_and_set_bidders_past_target() {
        let deck = DeckSpec::PITCH_54.build();
        let find_std = |s: Suit, r: Rank| {
            *deck
                .iter()
                .find(|c| matches!(c.face, CardFace::Standard { suit, rank } if suit == s && rank == r))
                .unwrap()
        };
        let ace_h = find_std(Suit::Hearts, Rank::Ace);
        let three_h = find_std(Suit::Hearts, Rank::Three);
        let two_h = find_std(Suit::Hearts, Rank::Two);

        let mut rules = PitchRules::default();
        assert!(rules.must_bid_to_win);
        rules.target_score = 52;
        rules.enable_cut_ritual = false;
        rules.seed = Some(55);

        // Case 1: Defender starts at 50, takes 4 points on defense -> reaches 54, MUST NOT win!
        let mut e1 = PitchEngine::new(four_seats(), rules.clone()).unwrap();
        e1.scores.insert("north".into(), 50);
        e1.scores.insert("south".into(), 50);
        e1.scores.insert("east".into(), 40);
        e1.scores.insert("west".into(), 40);
        e1.phase = PitchPhase::Play;
        e1.trump = Some(Suit::Hearts);
        e1.high_bidder = Some(1); // east & west bid 5
        e1.partner_idx = Some(3);
        e1.high_bid = Some(5);
        e1.turn_idx = 0;
        e1.trick_leader = Some(0);
        e1.stock.clear();
        let used: HashSet<CardId> = [ace_h.id, three_h.id].into_iter().collect();
        e1.hands = vec![vec![ace_h], vec![three_h], vec![], vec![]];
        e1.discards = deck.iter().copied().filter(|c| !used.contains(&c.id)).collect();

        e1.apply_action("north".into(), Some(e1.version()), json!({"action": "play_card", "card_id": ace_h.id}))
            .unwrap();
        e1.apply_action("east".into(), Some(e1.version()), json!({"action": "play_card", "card_id": three_h.id}))
            .unwrap();
        assert_eq!(e1.scores["north"], 54);
        assert!(!e1.is_finished(), "defenders crossing 52 MUST NOT win under must_bid_to_win");
        assert!(e1.winner.is_none());

        // Case 2: Bidder already at 60, bids 5, gets SET -> drops to 55 (>= 52), MUST NOT win!
        let mut e2 = PitchEngine::new(four_seats(), rules.clone()).unwrap();
        e2.scores.insert("east".into(), 60);
        e2.scores.insert("west".into(), 60);
        e2.phase = PitchPhase::Play;
        e2.trump = Some(Suit::Hearts);
        e2.high_bidder = Some(1);
        e2.partner_idx = Some(3);
        e2.high_bid = Some(5);
        e2.turn_idx = 1;
        e2.trick_leader = Some(1);
        e2.stock.clear();
        let used2: HashSet<CardId> = [two_h.id].into_iter().collect();
        e2.hands = vec![vec![], vec![two_h], vec![], vec![]];
        e2.discards = deck.iter().copied().filter(|c| !used2.contains(&c.id)).collect();
        e2.apply_action("east".into(), Some(e2.version()), json!({"action": "play_card", "card_id": two_h.id}))
            .unwrap();
        assert_eq!(e2.scores["east"], 55);
        assert!(!e2.is_finished(), "a set bidder staying above 52 MUST NOT win");

        // Case 3: Bidder at 49, bids 5, makes 5 -> reaches 54 and WINS!
        let mut e3 = PitchEngine::new(four_seats(), rules).unwrap();
        e3.scores.insert("north".into(), 63);
        e3.scores.insert("south".into(), 63);
        e3.scores.insert("east".into(), 49);
        e3.scores.insert("west".into(), 49);
        e3.phase = PitchPhase::Play;
        e3.trump = Some(Suit::Hearts);
        e3.high_bidder = Some(1);
        e3.partner_idx = Some(3);
        e3.high_bid = Some(5);
        e3.turn_idx = 1;
        e3.trick_leader = Some(1);
        e3.stock.clear();
        let used3: HashSet<CardId> = [ace_h.id, three_h.id, two_h.id].into_iter().collect();
        e3.hands = vec![vec![], vec![ace_h, three_h, two_h], vec![], vec![]];
        e3.discards = deck.iter().copied().filter(|c| !used3.contains(&c.id)).collect();
        for cid in [ace_h.id, three_h.id, two_h.id] {
            e3.apply_action("east".into(), Some(e3.version()), json!({"action": "play_card", "card_id": cid}))
                .unwrap();
        }
        assert_eq!(e3.scores["east"], 54);
        assert!(e3.is_finished(), "bidder making bid and reaching 52 MUST win");
        assert_eq!(e3.winner.as_deref(), Some("east"));
        let sheet = e3.standings();
        assert_eq!(sheet.len(), 2);
        assert_eq!((sheet[0].score, sheet[0].won), (63, Some(false)));
        assert_eq!((sheet[1].score, sheet[1].won), (54, Some(true)));
        assert_eq!(sheet[1].seats, ["east", "west"]);
    }

    #[test]
    fn four_player_kitty_auto_fill_look_pass_back_and_burn_matches_family_flow() {
        // Exact scenario described by Derek:
        // South (bidder, idx 2) keeps 4, auto-draws 2 to fill to 6, digs through kitty and on the
        // 3rd card finds a trump (7), passes to North (partner, idx 0) who fills to 6, North passes
        // back to South, who finds one more trump (8) and burns two with the opening lead.
        let deck = DeckSpec::PITCH_54.build();
        let trump = Suit::Spades;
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

        let trumps_s = [
            find_std(Suit::Spades, Rank::Ace),   // 0
            find_std(Suit::Spades, Rank::King),  // 1
            find_std(Suit::Spades, Rank::Queen), // 2
            find_std(Suit::Spades, Rank::Jack),  // 3
            find_std(Suit::Clubs, Rank::Jack),   // 4 Off-J
            hi_joker,                             // 5
            lo_joker,                             // 6
            find_std(Suit::Spades, Rank::Ten),   // 7
            find_std(Suit::Spades, Rank::Nine),  // 8
            find_std(Suit::Spades, Rank::Eight), // 9
            find_std(Suit::Spades, Rank::Seven), // 10
            find_std(Suit::Spades, Rank::Six),   // 11
            find_std(Suit::Spades, Rank::Five),  // 12
            find_std(Suit::Spades, Rank::Four),  // 13
            find_std(Suit::Spades, Rank::Three), // 14
            find_std(Suit::Clubs, Rank::Three),  // 15 Off-3
            find_std(Suit::Spades, Rank::Two),   // 16
        ];
        let off: Vec<Card> = deck
            .iter()
            .copied()
            .filter(|c| !is_trump(c, trump, PointsMode::Thirteen))
            .collect();
        assert_eq!(off.len(), 37);

        // Deal 9 each (36 total):
        // North (0, partner): 4 trumps (J, Off-J, 9, 8) + 5 off
        // East  (1, defender): 2 trumps (HiJ, LoJ) + 7 off
        // South (2, bidder):   4 trumps (A, K, 10, 6) + 5 off
        // West  (3, defender): 1 trump (2) + 8 off
        let north_hand: Vec<Card> = vec![
            trumps_s[3], trumps_s[4], trumps_s[8], trumps_s[9],
            off[0], off[1], off[2], off[3], off[4],
        ];
        let east_hand: Vec<Card> = vec![
            trumps_s[5], trumps_s[6],
            off[5], off[6], off[7], off[8], off[9], off[10], off[11],
        ];
        let south_hand: Vec<Card> = vec![
            trumps_s[0], trumps_s[1], trumps_s[7], trumps_s[11],
            off[12], off[13], off[14], off[15], off[16],
        ];
        let west_hand: Vec<Card> = vec![
            trumps_s[16],
            off[17], off[18], off[19], off[20], off[21], off[22], off[23], off[24],
        ];

        // 18-card kitty popped from the BACK (so stack top = last element!):
        // Pop order:
        //  1..3 (South auto-fill +2): off[25], 5♠ (trumps_s[12]), 4♠ (trumps_s[13]) -> South has 6!
        //  4..6 (South manual dig, 3rd card hit!): off[26], off[27], 3♠ (trumps_s[14]) -> South has 7!
        //  7..10 (North auto-fill +2): off[28], Q♠ (trumps_s[2]), off[29], 7♠ (trumps_s[10]) -> North has 6!
        //  11..12 (South gets kitty back, digs 2): off[30], 3♣ (trumps_s[15]) -> South has 8!
        //  13..18 (remaining 6 off-suit): off[31..37]
        let pop_order = [
            off[25],
            trumps_s[12], // 5♠
            trumps_s[13], // 4♠
            off[26],
            off[27],
            trumps_s[14], // 3♠
            off[28],
            trumps_s[2],  // Q♠
            off[29],
            trumps_s[10], // 7♠
            off[30],
            trumps_s[15], // 3♣ (Off-3)
            off[31],
            off[32],
            off[33],
            off[34],
            off[35],
            off[36],
        ];

        let mut rules = PitchRules::default();
        rules.enable_cut_ritual = false;
        rules.seed = Some(77);
        let mut engine = PitchEngine::new(four_seats(), rules).unwrap();
        engine.hands = vec![north_hand, east_hand, south_hand, west_hand];
        engine.stock = pop_order.iter().copied().rev().collect();
        engine.discards.clear();
        engine.phase = PitchPhase::ChooseTrumpAndPartner;
        engine.high_bidder = Some(2); // south
        engine.high_bid = Some(8);
        engine.turn_idx = 2;
        assert_card_conservation(&engine);

        // 1. South names Spades trump -> everyone sweeps off-suit, South auto-fills +2 to 6!
        let r = engine
            .apply_action("south".into(), Some(engine.version()), json!({"action": "choose_trump", "suit": "spades"}))
            .unwrap();
        assert_eq!(r.event, "trump_chosen_kitty");
        assert_eq!(engine.phase, PitchPhase::Kitty);
        assert_eq!(engine.kitty_holder, Some(2));
        assert_eq!(engine.hands[2].len(), 6); // 4 kept + 2 auto-filled
        assert_eq!(engine.stock.len(), 15);
        assert_card_conservation(&engine);
        assert_secrecy(&engine);

        // Rewinding a look restores both the actual top card and private history.
        let before_look = engine.checkpoint();
        engine
            .apply_action("south".into(), None, json!({"action": "kitty_draw"}))
            .unwrap();
        rewind_with_host(&mut engine, "south");
        assert_eq!(engine.stock, before_look.stock);
        assert_eq!(engine.private_exchange, before_look.private_exchange);
        assert_card_conservation(&engine);

        // 2. South digs 3 cards from kitty: miss, miss, HIT (3♠) -> holding 7!
        assert_eq!(
            engine
                .apply_action("south".into(), Some(engine.version()), json!({"action": "kitty_draw"}))
                .unwrap()
                .event,
            "kitty_drew_offsuit"
        );
        assert_eq!(engine.kitty_look_run, 1);
        assert_eq!(
            engine
                .apply_action("south".into(), Some(engine.version()), json!({"action": "kitty_draw"}))
                .unwrap()
                .event,
            "kitty_drew_offsuit"
        );
        assert_eq!(engine.kitty_look_run, 2);
        assert_eq!(
            engine
                .apply_action("south".into(), Some(engine.version()), json!({"action": "kitty_draw"}))
                .unwrap()
                .event,
            "kitty_drew_trump"
        );
        assert_eq!(engine.kitty_look_run, 0);
        assert_eq!(engine.hands[2].len(), 7);
        assert_eq!(engine.stock.len(), 12);
        assert_secrecy(&engine);

        // 3. South passes kitty to North -> North auto-fills +2 to 6!
        assert_eq!(
            engine
                .apply_action("south".into(), Some(engine.version()), json!({"action": "kitty_pass"}))
                .unwrap()
                .event,
            "kitty_passed"
        );
        assert_eq!(engine.kitty_holder, Some(0)); // north
        assert_eq!(engine.hands[0].len(), 6); // 4 kept + 2 filled
        assert_eq!(engine.stock.len(), 8);
        assert_secrecy(&engine);

        // 4. North passes kitty BACK to South! South already holds 7, so no auto-fill; South chooses!
        assert_eq!(
            engine
                .apply_action("north".into(), Some(engine.version()), json!({"action": "kitty_pass"}))
                .unwrap()
                .event,
            "kitty_passed"
        );
        assert_eq!(engine.kitty_holder, Some(2)); // south
        assert_eq!(engine.hands[2].len(), 7);
        assert_eq!(engine.stock.len(), 8);

        // 5. South digs through the rest of the kitty -> finds Off-3 (3♣) -> now holds 8 trumps,
        //    and cannot stop early with cards left in the kitty; exhausting the last card starts Play!
        engine
            .apply_action("south".into(), Some(engine.version()), json!({"action": "kitty_draw"}))
            .unwrap();
        engine
            .apply_action("south".into(), Some(engine.version()), json!({"action": "kitty_draw"}))
            .unwrap();
        assert_eq!(engine.hands[2].len(), 8);
        assert_eq!(engine.stock.len(), 6);
        assert!(
            engine
                .apply_action("south".into(), Some(engine.version()), json!({"action": "kitty_done"}))
                .is_err(),
            "cannot leave cards buried in the 4-player kitty"
        );
        let mut final_res = None;
        while engine.phase == PitchPhase::Kitty {
            final_res = Some(
                engine
                    .apply_action("south".into(), Some(engine.version()), json!({"action": "kitty_draw"}))
                    .unwrap(),
            );
        }
        assert_eq!(engine.stock.len(), 0);
        assert_eq!(final_res.unwrap().event, "kitty_complete");
        assert_eq!(engine.phase, PitchPhase::Play);
        assert_eq!(engine.turn_idx, 2); // South leads first trick!
        assert_eq!(engine.hands[2].len(), 8);
        let south = engine.view_for(Some("south".into()));
        let north = engine.view_for(Some("north".into()));
        let seen_by_south = [&pop_order[..6], &pop_order[10..]].concat();
        assert_eq!(
            south.state["your_exchange"]["kitty_cards"],
            json!(seen_by_south)
        );
        assert_eq!(
            north.state["your_exchange"]["kitty_cards"],
            json!(pop_order[6..10])
        );
        assert_eq!(south.state["your_exchange"]["burned_cards"], json!([]));
        assert_eq!(north.state["seat_exchange"]["south"]["burned_trumps"], 0);
        assert_eq!(north.state["hand_counts"]["south"], 8);
        assert_secrecy(&engine);

        let burns = &south.legal_actions["allowed"][0]["burns_by_play"];
        let (ace, six, five, four) = (trumps_s[0], trumps_s[11], trumps_s[12], trumps_s[13]);
        assert_eq!(burns[ace.id.to_string()], json!([four.id, five.id]));
        assert_eq!(burns[six.id.to_string()], json!([four.id, five.id]));
        assert!(burns.get(four.id.to_string()).is_none());
        assert!(burns.get(five.id.to_string()).is_none());
        engine
            .apply_action(
                "south".into(),
                None,
                json!({"action": "play_card", "card_id": ace.id}),
            )
            .unwrap();
        assert_eq!(engine.hands[2].len(), 5);
        assert!(
            !engine.hands[2]
                .iter()
                .any(|c| c.id == trumps_s[12].id || c.id == trumps_s[13].id)
        );
        assert!(engine.hands[2].iter().any(|c| c.id == trumps_s[1].id)); // kept K♠
        assert!(engine.hands[2].iter().any(|c| c.id == trumps_s[11].id)); // kept 6♠

        let east_view = engine.view_for(Some("east".into()));
        let south_summary = east_view.state["seat_exchange"]["south"]["summary"]
            .as_str()
            .unwrap();
        assert!(south_summary.contains("Kept 4"), "summary was: {south_summary}");
        assert!(south_summary.contains("drew 2 to fill"), "summary was: {south_summary}");
        assert!(south_summary.contains("kept 1 on #3"), "summary was: {south_summary}");
        assert!(south_summary.contains("passed to north"), "summary was: {south_summary}");
        assert!(south_summary.contains("got kitty back"), "summary was: {south_summary}");
        assert!(south_summary.contains("burned 2"), "summary was: {south_summary}");
        assert_eq!(east_view.state["seat_exchange"]["south"]["burned_trumps"], 2);
        assert_eq!(east_view.state["hand_counts"]["south"], 5);
        assert_eq!(east_view.state["your_exchange"]["kitty_cards"], json!([]));

        assert_eq!(east_view.state["current_trick"][0]["burned_cards"], json!([four, five]));
        let south_view = engine.view_for(Some("south".into()));
        let burned_ids: HashSet<CardId> = south_view.state["your_exchange"]["burned_cards"]
            .as_array()
            .unwrap()
            .iter()
            .map(|c| c["id"].as_u64().unwrap() as CardId)
            .collect();
        assert_eq!(burned_ids, HashSet::from([trumps_s[12].id, trumps_s[13].id]));
        rewind_with_host(&mut engine, "south");
        assert_secrecy(&engine);
        let returned = engine.view_for(Some("south".into()));
        assert_eq!(returned.legal_actions, south.legal_actions);
        for key in [
            "your_hand",
            "hand_counts",
            "current_trick",
            "exchange_log",
            "your_exchange",
            "seat_exchange",
        ] {
            assert_eq!(returned.state[key], south.state[key]);
        }
        engine
            .apply_action(
                "south".into(),
                None,
                json!({"action": "play_card", "card_id": six.id}),
            )
            .unwrap();
        assert_eq!(engine.private_exchange[2].burned_cards, [four, five]);
        assert_card_conservation(&engine);
        assert_secrecy(&engine);
    }

    #[test]
    fn five_player_called_joker_reveals_first_non_bidder_joker() {
        let deck = DeckSpec::PITCH_54.build();
        let hi_joker = *deck
            .iter()
            .find(|c| matches!(c.face, CardFace::Joker { joker: JokerKind::High }))
            .unwrap();
        let lo_joker = *deck
            .iter()
            .find(|c| matches!(c.face, CardFace::Joker { joker: JokerKind::Low }))
            .unwrap();
        let ace_h = *deck
            .iter()
            .find(|c| matches!(c.face, CardFace::Standard { suit: Suit::Hearts, rank: Rank::Ace }))
            .unwrap();
        let off: Vec<Card> = deck
            .iter()
            .copied()
            .filter(|c| !is_trump(c, Suit::Hearts, PointsMode::Thirteen))
            .collect();

        let mut rules = PitchRules::default();
        assert!(!rules.allow_call_joker, "calling an equal joker must be OFF by default");
        rules.enable_cut_ritual = false;
        rules.seed = Some(33);
        let mut default_engine = PitchEngine::new(five_seats(), rules.clone()).unwrap();
        default_engine.phase = PitchPhase::ChooseTrumpAndPartner;
        default_engine.high_bidder = Some(0);
        default_engine.high_bid = Some(6);
        default_engine.turn_idx = 0;
        assert!(
            default_engine
                .apply_action(
                    "grandpa".into(),
                    Some(default_engine.version()),
                    json!({"action": "choose_trump", "suit": "hearts", "call_partner_rank": "joker"}),
                )
                .is_err(),
            "calling a joker must be rejected by default under equal-joker rules"
        );

        // When the narrow non-default 5-handed variant is explicitly enabled, first non-bidder joker reveals partner.
        rules.allow_call_joker = true;
        let mut engine = PitchEngine::new(five_seats(), rules).unwrap();
        let used: HashSet<CardId> = [ace_h.id, hi_joker.id, lo_joker.id]
            .into_iter()
            .chain(off.iter().take(9).map(|c| c.id))
            .collect();
        let rest: Vec<Card> = deck.iter().copied().filter(|c| !used.contains(&c.id)).collect();
        // Grandpa bids and calls "joker"; May holds Low Joker, Frank holds High Joker!
        engine.hands = vec![
            vec![ace_h],
            vec![lo_joker],
            vec![hi_joker],
            vec![],
            vec![],
        ];
        engine.stock = off[0..9].to_vec();
        engine.discards = rest;
        engine.phase = PitchPhase::ChooseTrumpAndPartner;
        engine.high_bidder = Some(0);
        engine.high_bid = Some(6);
        engine.turn_idx = 0;
        assert_card_conservation(&engine);

        engine
            .apply_action(
                "grandpa".into(),
                Some(engine.version()),
                json!({"action": "choose_trump", "suit": "hearts", "call_partner_rank": "joker"}),
            )
            .unwrap();
        assert_eq!(engine.phase, PitchPhase::Play);
        assert!(engine.partner_idx.is_none());
        assert!(!engine.going_alone);
        assert!(!engine.partner_revealed);

        engine
            .apply_action("grandpa".into(), Some(engine.version()), json!({"action": "play_card", "card_id": ace_h.id}))
            .unwrap();
        // May plays the first non-bidder joker -> May becomes partner!
        engine
            .apply_action("may".into(), Some(engine.version()), json!({"action": "play_card", "card_id": lo_joker.id}))
            .unwrap();
        assert!(engine.partner_revealed);
        assert_eq!(engine.partner_idx, Some(1));
        assert_eq!(engine.view_for(None).state["partner_seat"], "may");
        // Frank plays the second joker -> partner remains May!
        engine
            .apply_action("frank".into(), Some(engine.version()), json!({"action": "play_card", "card_id": hi_joker.id}))
            .unwrap();
        assert_eq!(engine.partner_idx, Some(1));
        assert_card_conservation(&engine);
    }

    #[test]
    fn six_handed_three_vs_three_nine_each_and_stick_dealer() {
        let mut rules = PitchRules::default();
        rules.enable_cut_ritual = false;
        rules.call_partner = false;
        rules.six_player_teams = SixPlayerTeams::ThreeVsThree;
        rules.deal_cards = 9;
        rules.min_bid = 6;
        rules.stick_dealer = true;
        rules.seed = Some(601);

        let seats = six_seats(); // ["p1", "p2", "p3", "p4", "p5", "p6"], dealer = p1 (idx 0)
        let mut engine = PitchEngine::new(seats.clone(), rules).unwrap();
        assert_eq!(engine.stock.len(), 0, "6 x 9 = 54 leaves no kitty");
        assert_card_conservation(&engine);
        assert_secrecy(&engine);

        // Five players pass -> dealer ("p1") is stuck and must bid at least 6.
        for s in ["p2", "p3", "p4", "p5", "p6"] {
            engine
                .apply_action(s.into(), Some(engine.version()), json!({"action": "pass"}))
                .unwrap();
        }
        assert!(
            engine
                .apply_action("p1".into(), Some(engine.version()), json!({"action": "pass"}))
                .is_err(),
            "stuck dealer cannot pass"
        );
        assert!(
            engine
                .apply_action("p1".into(), Some(engine.version()), json!({"action": "bid", "amount": 5}))
                .is_err(),
            "bid below min_bid 6 must be rejected"
        );
        engine
            .apply_action("p1".into(), Some(engine.version()), json!({"action": "bid", "amount": 6}))
            .unwrap();
        assert_eq!(engine.phase, PitchPhase::ChooseTrumpAndPartner);

        engine
            .apply_action(
                "p1".into(),
                Some(engine.version()),
                json!({"action": "choose_trump", "suit": "hearts"}),
            )
            .unwrap();
        assert_eq!(engine.phase, PitchPhase::Play);
        assert_eq!(engine.hands.iter().map(Vec::len).sum::<usize>(), 17);
        let v_p3 = engine.view_for(Some("p3".into()));
        let v_p5 = engine.view_for(Some("p5".into()));
        let v_p2 = engine.view_for(Some("p2".into()));
        assert_eq!(v_p3.state["you_are_partner"], true);
        assert_eq!(v_p5.state["you_are_partner"], true);
        assert_eq!(v_p2.state["you_are_partner"], false);
        assert_eq!(v_p3.state["bidding_team"], json!(["p1", "p3", "p5"]));

        // Play out the full hand.
        let mut guard = 0;
        while engine.phase != PitchPhase::HandSummary && guard < 200 {
            guard += 1;
            let active = engine.active_seat_indices()[0];
            let s = seats[active].clone();
            let view = engine.view_for(Some(s.clone()));
            let allowed = view.legal_actions["allowed"].as_array().unwrap();
            let p = allowed.iter().find(|a| a["action"] == "play_card").unwrap();
            let act = json!({"action": "play_card", "card_id": p["playable_card_ids"][0]});
            engine.apply_action(s, Some(engine.version()), act).unwrap();
        }
        assert_eq!(engine.phase, PitchPhase::HandSummary);
        let ledger = engine.last_ledger.as_ref().unwrap();
        assert_eq!(ledger.score_deltas["p1"], ledger.score_deltas["p3"]);
        assert_eq!(ledger.score_deltas["p1"], ledger.score_deltas["p5"]);
        assert_eq!(ledger.score_deltas["p2"], ledger.score_deltas["p4"]);
        assert_eq!(ledger.score_deltas["p2"], ledger.score_deltas["p6"]);
        assert_card_conservation(&engine);
    }

    #[test]
    fn six_handed_three_vs_three_eight_each_plus_six_kitty_pass_both_teammates() {
        let deck = DeckSpec::PITCH_54.build();
        let hearts: Vec<Card> = deck
            .iter()
            .copied()
            .filter(|c| is_trump(c, Suit::Hearts, PointsMode::Thirteen))
            .collect();
        let off: Vec<Card> = deck
            .iter()
            .copied()
            .filter(|c| !is_trump(c, Suit::Hearts, PointsMode::Thirteen))
            .collect();
        assert_eq!(hearts.len(), 17);
        assert_eq!(off.len(), 37);

        let mut rules = PitchRules::default();
        rules.enable_cut_ritual = false;
        rules.call_partner = false;
        rules.six_player_teams = SixPlayerTeams::ThreeVsThree;
        rules.deal_cards = 8;
        rules.min_bid = 6;
        rules.seed = Some(602);

        let mut engine = PitchEngine::new(six_seats(), rules).unwrap();
        assert_eq!(engine.stock.len(), 6, "6 x 8 = 48 leaves 6 cards in kitty");
        assert_card_conservation(&engine);

        let mut h_idx = 0usize;
        let mut o_idx = 0usize;
        let mut take_h = |n: usize| -> Vec<Card> {
            let slice = hearts[h_idx..h_idx + n].to_vec();
            h_idx += n;
            slice
        };
        let mut take_o = |n: usize| -> Vec<Card> {
            let slice = off[o_idx..o_idx + n].to_vec();
            o_idx += n;
            slice
        };

        // 6 + 5 + 5 + 1(stock) = 17 trumps; 2 + 3 + 3 + 8 + 8 + 8 + 5(stock) = 37 off-suit.
        let mut p1_hand = take_h(6);
        p1_hand.extend(take_o(2));
        let mut p3_hand = take_h(5);
        p3_hand.extend(take_o(3));
        let mut p5_hand = take_h(5);
        p5_hand.extend(take_o(3));
        let p2_hand = take_o(8);
        let p4_hand = take_o(8);
        let p6_hand = take_o(8);
        // Stock pops from the end: [off, off, off, off, H, off]
        let mut stock = Vec::new();
        stock.extend(take_o(4));
        stock.extend(take_h(1)); // popped by p5 auto-fill -> fills p5 to 6, leaves 4
        stock.extend(take_o(1)); // popped by p1 manual kitty_draw -> leaves 5
        assert_eq!(h_idx, hearts.len());
        assert_eq!(o_idx, off.len());

        engine.hands = vec![p1_hand, p2_hand, p3_hand, p4_hand, p5_hand, p6_hand];
        engine.stock = stock;
        engine.phase = PitchPhase::ChooseTrumpAndPartner;
        engine.high_bidder = Some(0);
        engine.high_bid = Some(6);
        engine.turn_idx = 0;
        assert_card_conservation(&engine);

        engine
            .apply_action(
                "p1".into(),
                Some(engine.version()),
                json!({"action": "choose_trump", "suit": "hearts"}),
            )
            .unwrap();
        assert_eq!(engine.phase, PitchPhase::Kitty);
        assert_eq!(engine.kitty_holder, Some(0));
        assert_eq!(engine.stock.len(), 6);

        let v1 = engine.view_for(Some("p1".into()));
        let pass_act = v1.legal_actions["allowed"]
            .as_array()
            .unwrap()
            .iter()
            .find(|a| a["action"] == "kitty_pass")
            .unwrap();
        let targets = pass_act["targets"].as_array().unwrap();
        assert_eq!(targets.len(), 2);
        assert_eq!(targets[0]["seat"], "p3");
        assert_eq!(targets[1]["seat"], "p5");

        // Passing to an opponent (p2) is illegal.
        assert!(
            engine
                .apply_action(
                    "p1".into(),
                    Some(engine.version()),
                    json!({"action": "kitty_pass", "to": "p2"}),
                )
                .is_err()
        );

        // p1 looks at 1 off-suit card manually (5 left in kitty).
        engine
            .apply_action("p1".into(), Some(engine.version()), json!({"action": "kitty_draw"}))
            .unwrap();
        assert_eq!(engine.stock.len(), 5);

        // Pass directly to second teammate p5!
        engine
            .apply_action(
                "p1".into(),
                Some(engine.version()),
                json!({"action": "kitty_pass", "to": "p5"}),
            )
            .unwrap();
        assert_eq!(engine.phase, PitchPhase::Kitty);
        assert_eq!(engine.kitty_holder, Some(4));
        assert_eq!(engine.hands[4].len(), 6, "p5 auto-filled to 6 from kitty");
        assert_eq!(engine.stock.len(), 4);

        // Now p5 passes to p3 -> p3 looks through remaining 4 off-suit cards, exhausting the kitty!
        engine
            .apply_action(
                "p5".into(),
                Some(engine.version()),
                json!({"action": "kitty_pass", "to": "p3"}),
            )
            .unwrap();
        assert_eq!(engine.stock.len(), 0);
        assert_eq!(engine.phase, PitchPhase::Play);
        assert_card_conservation(&engine);
    }

    #[test]
    fn six_handed_two_vs_two_vs_two_independent_pair_scoring_and_kitty() {
        let deck = DeckSpec::PITCH_54.build();
        let find_std = |suit: Suit, rank: Rank| -> Card {
            *deck
                .iter()
                .find(|c| matches!(c.face, CardFace::Standard { suit: s, rank: r } if s == suit && r == rank))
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

        let ace_h = find_std(Suit::Hearts, Rank::Ace);
        let king_h = find_std(Suit::Hearts, Rank::King);
        let jack_h = find_std(Suit::Hearts, Rank::Jack);
        let off_j = find_std(Suit::Diamonds, Rank::Jack);
        let ten_h = find_std(Suit::Hearts, Rank::Ten);
        let three_h = find_std(Suit::Hearts, Rank::Three);
        let off_3 = find_std(Suit::Diamonds, Rank::Three);
        let two_h = find_std(Suit::Hearts, Rank::Two);
        let nine_h = find_std(Suit::Hearts, Rank::Nine);
        let eight_h = find_std(Suit::Hearts, Rank::Eight);
        let seven_h = find_std(Suit::Hearts, Rank::Seven);
        let six_h = find_std(Suit::Hearts, Rank::Six);

        let used: HashSet<CardId> = [
            ace_h, king_h, jack_h, off_j, hi_joker, lo_joker, ten_h, three_h, off_3, two_h, nine_h,
            eight_h, seven_h, six_h,
        ]
        .iter()
        .map(|c| c.id)
        .collect();
        let rest: Vec<Card> = deck.iter().copied().filter(|c| !used.contains(&c.id)).collect();

        // Seats: p1(0), p2(1), p3(2), p4(3), p5(4), p6(5).
        // Opposite pairs: Pair 0 = {p1, p4}, Pair 1 = {p2, p5}, Pair 2 = {p3, p6}.
        let run_scenario = |bid: u8, start_scores: [i32; 6], must_bid_to_win: bool| -> PitchEngine {
            let mut rules = PitchRules::default();
            rules.enable_cut_ritual = false;
            rules.call_partner = false;
            rules.six_player_teams = SixPlayerTeams::TwoVsTwoVsTwo;
            rules.deal_cards = 8;
            rules.min_bid = 5;
            rules.must_bid_to_win = must_bid_to_win;
            rules.seed = Some(603);

            let mut engine = PitchEngine::new(six_seats(), rules).unwrap();
            for (i, sc) in start_scores.into_iter().enumerate() {
                engine.scores.insert(format!("p{}", i + 1), sc);
            }
            engine.hands = vec![
                vec![ace_h, king_h, nine_h, eight_h, seven_h, six_h], // p1 (Pair 0)
                vec![off_j, off_3],                                   // p2 (Pair 1)
                vec![hi_joker, two_h],                                // p3 (Pair 2)
                vec![jack_h, ten_h],                                  // p4 (Pair 0)
                vec![three_h],                                        // p5 (Pair 1)
                vec![lo_joker],                                       // p6 (Pair 2)
            ];
            engine.stock = vec![rest[0]];
            engine.discards = rest[1..].to_vec();
            engine.phase = PitchPhase::ChooseTrumpAndPartner;
            engine.high_bidder = Some(0);
            engine.high_bid = Some(bid);
            engine.turn_idx = 0;
            assert_card_conservation(&engine);

            engine
                .apply_action(
                    "p1".into(),
                    Some(engine.version()),
                    json!({"action": "choose_trump", "suit": "hearts"}),
                )
                .unwrap();
            assert_eq!(engine.phase, PitchPhase::Kitty);
            assert_eq!(engine.partner_idx, Some(3), "opposite seat p4 is partner");
            assert!(
                engine
                    .apply_action(
                        "p1".into(),
                        Some(engine.version()),
                        json!({"action": "kitty_pass", "to": "p3"}),
                    )
                    .is_err(),
                "p3 is not p1's partner in 2v2v2"
            );
            engine
                .apply_action(
                    "p1".into(),
                    Some(engine.version()),
                    json!({"action": "kitty_pass", "to": "p4"}),
                )
                .unwrap();
            assert_eq!(engine.phase, PitchPhase::Play);

            let plays: &[(&str, Card)] = &[
                // Trick 1: p2 (Pair 1) wins with off_j(13), capturing off_j(1)+ten_h(1)+three_h(3)+lo_joker(1) = 6 pts.
                // p3 (Pair 2) keeps two_h(1) via two-takes-itself.
                ("p1", seven_h),
                ("p2", off_j),
                ("p3", two_h),
                ("p4", ten_h),
                ("p5", three_h),
                ("p6", lo_joker),
                // Trick 2: p1 (Pair 0) wins with ace_h(17), capturing off_3(3)+hi_joker(1)+jack_h(1)+ace_h(1) = 6 pts.
                ("p2", off_3),
                ("p3", hi_joker),
                ("p4", jack_h),
                ("p1", ace_h),
                // Remaining 4 single-card tricks by p1 (0 pts each).
                ("p1", king_h),
                ("p1", nine_h),
                ("p1", eight_h),
                ("p1", six_h),
            ];
            for &(s, card) in plays {
                engine
                    .apply_action(
                        s.into(),
                        Some(engine.version()),
                        json!({"action": "play_card", "card_id": card.id}),
                    )
                    .unwrap();
            }
            assert_eq!(engine.phase, PitchPhase::HandSummary);
            engine
        };

        // Case 1: Pair 0 bids 6 and MAKES 6; Pair 1 takes 6; Pair 2 takes 1 (two-takes-itself).
        // Under must_bid_to_win = true, Pair 1 crosses 52 (48 + 6 = 54) WITHOUT winning!
        let made = run_scenario(6, [40, 48, 30, 40, 48, 30], true);
        let l1 = made.last_ledger.as_ref().unwrap();
        assert!(l1.bid_made);
        assert_eq!(l1.bidding_team_points, 6);
        assert_eq!(l1.defending_team_points, 7);
        assert_eq!(l1.score_deltas["p1"], 6);
        assert_eq!(l1.score_deltas["p4"], 6);
        assert_eq!(l1.score_deltas["p2"], 6, "Pair 1 gets ONLY its own 6 pts");
        assert_eq!(l1.score_deltas["p5"], 6);
        assert_eq!(l1.score_deltas["p3"], 1, "Pair 2 gets ONLY its own 1 pt (Low)");
        assert_eq!(l1.score_deltas["p6"], 1);
        assert!(!made.finished, "defending Pair 1 cannot win at 54 when must_bid_to_win=true");
        assert_eq!(made.scores["p2"], 54);

        // Case 2: Pair 0 bids 8 and is SET (-8); Pair 1 still gets +6, Pair 2 still gets +1.
        // With must_bid_to_win = false, Pair 1 wins at 54!
        let set_game = run_scenario(8, [40, 48, 30, 40, 48, 30], false);
        let l2 = set_game.last_ledger.as_ref().unwrap();
        assert!(!l2.bid_made);
        assert_eq!(l2.score_deltas["p1"], -8);
        assert_eq!(l2.score_deltas["p4"], -8);
        assert_eq!(l2.score_deltas["p2"], 6);
        assert_eq!(l2.score_deltas["p5"], 6);
        assert_eq!(l2.score_deltas["p3"], 1);
        assert_eq!(l2.score_deltas["p6"], 1);
        assert!(set_game.finished, "Pair 1 wins at 54 when must_bid_to_win=false");
        assert_eq!(set_game.winner.as_deref(), Some("p2"));
        let sheet = set_game.standings();
        assert_eq!(sheet.len(), 3);
        assert_eq!(sheet[1].seats, ["p2", "p5"]);
        assert_eq!(sheet[1].won, Some(true));
    }

    #[test]
    fn six_handed_four_point_three_pair_game_pips_and_tie() {
        let deck = DeckSpec::STANDARD_52.build();
        let find_std = |suit: Suit, rank: Rank| -> Card {
            *deck
                .iter()
                .find(|c| matches!(c.face, CardFace::Standard { suit: s, rank: r } if s == suit && r == rank))
                .unwrap()
        };

        // 1. Live 6-handed 4-point deal deals 6 each and keeps 16 cards face down.
        // Dealer is p1 (idx 0), so p2 (idx 1) bids first; opposite partner of p2 is p5 (idx 4).
        let mut live = create(
            six_seats(),
            json!({
                "points_mode": "three", "award_game_point": true, "target_score": 11,
                "deal_cards": 6, "keep_cards": 6, "trump_only": false,
                "min_bid": 2, "max_bid": 4, "allow_moon": false,
                "six_player_teams": "2v2v2", "call_partner": false,
                "enable_cut_ritual": false, "seed": 604
            }),
        )
        .unwrap();
        assert_eq!(live.snapshot()["stock"].as_array().unwrap().len(), 16);
        live.apply_action("p2".into(), None, json!({"action": "bid", "amount": 2}))
            .unwrap();
        for s in ["p3", "p4", "p5", "p6", "p1"] {
            live.apply_action(s.into(), None, json!({"action": "pass"})).unwrap();
        }
        live.apply_action("p2".into(), None, json!({"action": "choose_trump", "suit": "spades"}))
            .unwrap();
        let view = live.view_for(Some("p2".into()));
        assert_eq!(view.phase, "play");
        assert_eq!(view.state["partner_seat"], "p5");

        // 2. Deterministic 3-pair Game pip test: Pair 2 ({p3, p6}) wins Game uniquely.
        let ten_d = find_std(Suit::Diamonds, Rank::Ten);
        let mut rules = PitchRules::default();
        rules.points_mode = PointsMode::Three;
        rules.award_game_point = true;
        rules.target_score = 11;
        rules.deal_cards = 6;
        rules.keep_cards = 6;
        rules.trump_only = false;
        rules.six_player_teams = SixPlayerTeams::TwoVsTwoVsTwo;
        rules.call_partner = false;
        rules.enable_cut_ritual = false;
        rules.seed = Some(605);
        let mut e = PitchEngine::new(six_seats(), rules).unwrap();

        let king_s = find_std(Suit::Spades, Rank::King); // 3 pips
        let two_s = find_std(Suit::Spades, Rank::Two); // 0 pips
        let ace_c = find_std(Suit::Clubs, Rank::Ace); // 4 pips
        let four_c = find_std(Suit::Clubs, Rank::Four);
        let five_c = find_std(Suit::Clubs, Rank::Five);
        let six_c = find_std(Suit::Clubs, Rank::Six);
        let seven_c = find_std(Suit::Clubs, Rank::Seven);
        let eight_c = find_std(Suit::Clubs, Rank::Eight);
        let nine_c = find_std(Suit::Clubs, Rank::Nine);
        let ace_d = find_std(Suit::Diamonds, Rank::Ace); // 4 pips
        let four_d = find_std(Suit::Diamonds, Rank::Four);

        let used: HashSet<CardId> = [
            king_s, two_s, ace_c, ten_d, four_c, five_c, six_c, seven_c, eight_c, nine_c, ace_d,
            four_d,
        ]
        .iter()
        .map(|c| c.id)
        .collect();
        let rest: Vec<Card> = deck.iter().copied().filter(|c| !used.contains(&c.id)).collect();
        e.hands = vec![
            vec![king_s, four_d],
            vec![four_c, ace_d],
            vec![five_c, two_s],
            vec![six_c, nine_c],
            vec![seven_c, ace_c],
            vec![eight_c, ten_d],
        ];
        e.stock = rest[..16].to_vec();
        e.discards = rest[16..].to_vec();
        e.phase = PitchPhase::Play;
        e.high_bidder = Some(0);
        e.high_bid = Some(2);
        e.trump = Some(Suit::Spades);
        e.partner_idx = Some(3);
        e.partner_revealed = true;
        e.exchanged = vec![true; 6];
        e.trick_leader = Some(0);
        e.turn_idx = 0;

        for &(s, card) in &[
            // Trick 1: p1 leads 4♦; p3 is void in diamonds and trumps in with 2♠ -> Pair 2 wins 18 pips!
            ("p1", four_d), ("p2", ace_d), ("p3", two_s), ("p4", nine_c), ("p5", ace_c), ("p6", ten_d),
            // Trick 2: p3 leads 5♣; p1 is void in clubs and trumps in with K♠ -> Pair 0 wins 3 pips!
            ("p3", five_c), ("p4", six_c), ("p5", seven_c), ("p6", eight_c), ("p1", king_s), ("p2", four_c),
        ] {
            e.apply_action(s.into(), Some(e.version()), json!({"action": "play_card", "card_id": card.id}))
                .unwrap();
        }
        let l_win = e.last_ledger.clone().unwrap();
        let game_award = l_win.awards.iter().find(|a| a.category == "game").unwrap();
        assert_eq!(game_award.won_by.as_deref(), Some("p3"));
        // Pair 2 ({p3, p6}) got Low (1) + Game (1) = 2; Pair 1 ({p2, p5}) got 0; Pair 0 ({p1, p4}) got High (1) < bid 2 -> set (-2).
        assert_eq!(l_win.score_deltas["p3"], 2);
        assert_eq!(l_win.score_deltas["p6"], 2);
        assert_eq!(l_win.score_deltas["p2"], 0);
        assert_eq!(l_win.score_deltas["p5"], 0);
        assert_eq!(l_win.score_deltas["p1"], -2);

        // 3. Tie for Game between Pair 0 ({p1, p4}) and Pair 1 ({p2, p5}) (4 pips each, Pair 2 has 0) -> no Game award.
        let mut tie_rules = PitchRules::default();
        tie_rules.points_mode = PointsMode::Three;
        tie_rules.award_game_point = true;
        tie_rules.deal_cards = 6;
        tie_rules.keep_cards = 6;
        tie_rules.trump_only = false;
        tie_rules.six_player_teams = SixPlayerTeams::TwoVsTwoVsTwo;
        tie_rules.call_partner = false;
        tie_rules.enable_cut_ritual = false;
        tie_rules.seed = Some(606);
        let mut tie_e = PitchEngine::new(six_seats(), tie_rules).unwrap();
        let ace_s = find_std(Suit::Spades, Rank::Ace);
        let ace_h = find_std(Suit::Hearts, Rank::Ace);
        let d5 = find_std(Suit::Diamonds, Rank::Five);
        let d6 = find_std(Suit::Diamonds, Rank::Six);
        let d7 = find_std(Suit::Diamonds, Rank::Seven);
        let used2: HashSet<CardId> = [
            ace_s, two_s, ace_h, four_c, five_c, six_c, seven_c, eight_c, four_d, d5, d6, d7,
        ]
        .iter()
        .map(|c| c.id)
        .collect();
        let rest2: Vec<Card> = deck.iter().copied().filter(|c| !used2.contains(&c.id)).collect();
        tie_e.hands = vec![
            vec![ace_s, four_d],
            vec![four_c, two_s],
            vec![five_c, d5],
            vec![six_c, d6],
            vec![seven_c, ace_h],
            vec![eight_c, d7],
        ];
        tie_e.stock = rest2[..16].to_vec();
        tie_e.discards = rest2[16..].to_vec();
        tie_e.phase = PitchPhase::Play;
        tie_e.high_bidder = Some(0);
        tie_e.high_bid = Some(2);
        tie_e.trump = Some(Suit::Spades);
        tie_e.partner_idx = Some(3);
        tie_e.partner_revealed = true;
        tie_e.exchanged = vec![true; 6];
        tie_e.trick_leader = Some(0);
        tie_e.turn_idx = 0;
        for &(s, card) in &[
            // Trick 1: p1 leads 4♦; p2 is void in diamonds and trumps in with 2♠; p5 sloughs A♥ -> Pair 1 wins 4 pips!
            ("p1", four_d), ("p2", two_s), ("p3", d5), ("p4", d6), ("p5", ace_h), ("p6", d7),
            // Trick 2: p2 leads 4♣; p1 is void in clubs and trumps in with A♠ -> Pair 0 wins 4 pips!
            ("p2", four_c), ("p3", five_c), ("p4", six_c), ("p5", seven_c), ("p6", eight_c), ("p1", ace_s),
        ] {
            tie_e
                .apply_action(s.into(), Some(tie_e.version()), json!({"action": "play_card", "card_id": card.id}))
                .unwrap();
        }
        let l_tie = tie_e.last_ledger.as_ref().unwrap();
        let tie_game = l_tie.awards.iter().find(|a| a.category == "game").unwrap();
        assert!(tie_game.won_by.is_none(), "tied top pairs (4 vs 4) must not award Game");
    }

    #[test]
    fn default_rules_retire_cut_ritual_and_start_in_auction() {
        let defaults = PitchRules::default();
        assert!(!defaults.enable_cut_ritual);

        let engine = PitchEngine::new(five_seats(), defaults).unwrap();
        assert_eq!(engine.phase, PitchPhase::Auction);
        let view = engine.view_for(Some("may".into()));
        assert_eq!(view.phase, "auction");
        assert_eq!(view.state["your_hand"].as_array().unwrap().len(), 9);
        assert_eq!(view.state["stock_count"], 9);

        // Explicit opt-in remains functional for legacy rules or tests.
        let mut with_cut = PitchRules::default();
        with_cut.enable_cut_ritual = true;
        let cut_engine = PitchEngine::new(five_seats(), with_cut).unwrap();
        assert_eq!(cut_engine.phase, PitchPhase::Cut);
    }
}
