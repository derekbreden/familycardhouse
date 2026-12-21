//! Authoritative Four-Player Partnership Bridge engine.
//!
//! Strictly separates **visibility** from **permission**:
//! - Before the opening lead, dummy's hand is private to dummy (hidden from all others).
//! - Immediately after the opening lead, `dummy_exposed` becomes `true`: all four seats
//!   and spectators see `dummy_hand`, while ONLY declarer has permission to play cards
//!   from dummy's hand (any play attempt by the dummy seat is rejected).
//! - Supports Chicago / Duplicate 4-deal scoring (default) and classic Rubber Bridge
//!   scoring (below/above the line, part-score carryover, games, 700/500 rubber bonus),
//!   plus agreed Claims and agreed Undos.

use std::collections::{BTreeMap, HashSet};

use fch_core::{
    ActionError, ActionResult, Card, CardId, DeckSpec, GameEngine, GameKind, Rank, SeatId,
    SeatView, Suit,
};
use rand::Rng;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

const MAX_UNDO_DEPTH: usize = 64;
const MAX_CHATTER: usize = 48;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum BridgeScoringMode {
    Chicago,
    Rubber,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct BridgeRules {
    pub scoring_mode: BridgeScoringMode,
    pub allow_undo_agreement: bool,
    /// Optional match deal cap (e.g. `Some(4)` for a 4-deal Chicago session; `None` = continuous).
    pub deals_per_match: Option<u32>,
    /// Optional deterministic seed for reproducible deals/tests.
    pub seed: Option<u64>,
}

impl Default for BridgeRules {
    fn default() -> Self {
        Self {
            scoring_mode: BridgeScoringMode::Chicago,
            allow_undo_agreement: false,
            deals_per_match: None,
            seed: None,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Compass {
    North,
    East,
    South,
    West,
}

impl Compass {
    pub const ALL: [Compass; 4] = [Compass::North, Compass::East, Compass::South, Compass::West];

    pub fn from_index(idx: usize) -> Self {
        Self::ALL[idx % 4]
    }

    pub fn partnership(self) -> Partnership {
        match self {
            Compass::North | Compass::South => Partnership::Ns,
            Compass::East | Compass::West => Partnership::Ew,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum Partnership {
    #[serde(rename = "NS")]
    Ns,
    #[serde(rename = "EW")]
    Ew,
}

impl Partnership {
    pub fn as_str(self) -> &'static str {
        match self {
            Partnership::Ns => "NS",
            Partnership::Ew => "EW",
        }
    }

    pub fn opponent(self) -> Self {
        match self {
            Partnership::Ns => Partnership::Ew,
            Partnership::Ew => Partnership::Ns,
        }
    }

    pub fn from_seat_idx(idx: usize) -> Self {
        if idx % 2 == 0 {
            Partnership::Ns
        } else {
            Partnership::Ew
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum Strain {
    #[serde(rename = "clubs")]
    Clubs,
    #[serde(rename = "diamonds")]
    Diamonds,
    #[serde(rename = "hearts")]
    Hearts,
    #[serde(rename = "spades")]
    Spades,
    #[serde(rename = "notrump", alias = "no_trump", alias = "nt")]
    NoTrump,
}

impl Strain {
    pub const ALL: [Strain; 5] = [
        Strain::Clubs,
        Strain::Diamonds,
        Strain::Hearts,
        Strain::Spades,
        Strain::NoTrump,
    ];

    fn rank_order(self) -> u8 {
        match self {
            Strain::Clubs => 0,
            Strain::Diamonds => 1,
            Strain::Hearts => 2,
            Strain::Spades => 3,
            Strain::NoTrump => 4,
        }
    }

    pub fn trump_suit(self) -> Option<Suit> {
        match self {
            Strain::Clubs => Some(Suit::Clubs),
            Strain::Diamonds => Some(Suit::Diamonds),
            Strain::Hearts => Some(Suit::Hearts),
            Strain::Spades => Some(Suit::Spades),
            Strain::NoTrump => None,
        }
    }

    pub fn symbol(self) -> &'static str {
        match self {
            Strain::Clubs => "♣",
            Strain::Diamonds => "♦",
            Strain::Hearts => "♥",
            Strain::Spades => "♠",
            Strain::NoTrump => "NT",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Doubling {
    None,
    Doubled,
    Redoubled,
}

impl Doubling {
    fn suffix(self) -> &'static str {
        match self {
            Doubling::None => "",
            Doubling::Doubled => "X",
            Doubling::Redoubled => "XX",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ContractBid {
    pub level: u8,
    pub strain: Strain,
}

impl ContractBid {
    pub fn bid_rank(self) -> u8 {
        (self.level - 1) * 5 + self.strain.rank_order()
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "call", rename_all = "snake_case")]
pub enum AuctionCall {
    Pass,
    Bid { level: u8, strain: Strain },
    Double,
    Redouble,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct AuctionRecord {
    pub seat: SeatId,
    pub compass: Compass,
    pub call: AuctionCall,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Contract {
    pub level: u8,
    pub strain: Strain,
    pub doubling: Doubling,
    pub declarer: SeatId,
    pub declarer_idx: usize,
    pub dummy: SeatId,
    pub dummy_idx: usize,
    pub declaring_side: Partnership,
    pub vulnerable: bool,
}

impl Contract {
    pub fn target_tricks(&self) -> u8 {
        6 + self.level
    }

    pub fn label(&self) -> String {
        format!(
            "{}{}{}",
            self.level,
            self.strain.symbol(),
            self.doubling.suffix()
        )
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum BridgePhase {
    Auction,
    Play,
    HandSummary,
}

impl BridgePhase {
    fn as_str(self) -> &'static str {
        match self {
            BridgePhase::Auction => "auction",
            BridgePhase::Play => "play",
            BridgePhase::HandSummary => "hand_summary",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct TrickPlay {
    /// The hand/seat position that owns this card on the trick (e.g. Dummy's seat).
    pub seat: SeatId,
    pub compass: Compass,
    /// The seat that actually submitted the play (Declarer when playing Dummy's card).
    pub played_by: SeatId,
    pub card: Card,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CompletedTrick {
    pub number: usize,
    pub led_suit: Suit,
    pub plays: Vec<TrickPlay>,
    pub winner: SeatId,
    pub winner_side: Partnership,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Vulnerability {
    pub ns: bool,
    pub ew: bool,
}

impl Vulnerability {
    pub fn is_vulnerable(&self, side: Partnership) -> bool {
        match side {
            Partnership::Ns => self.ns,
            Partnership::Ew => self.ew,
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct RubberTrack {
    pub ns_games: u8,
    pub ew_games: u8,
    pub ns_part_score: i32,
    pub ew_part_score: i32,
    pub ns_rubbers: u32,
    pub ew_rubbers: u32,
    pub ns_below_total: i32,
    pub ew_below_total: i32,
    pub ns_above_total: i32,
    pub ew_above_total: i32,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ScoreBreakdown {
    pub deal_number: u32,
    pub dealer: SeatId,
    pub vulnerability: Vulnerability,
    pub passed_out: bool,
    pub contract: Option<Contract>,
    pub declarer_tricks: u8,
    pub defender_tricks: u8,
    pub claimed: bool,
    pub made: bool,
    pub overtricks: u8,
    pub undertricks: u8,
    pub contract_trick_score: i32,
    pub overtrick_score: i32,
    pub undertrick_penalty: i32,
    pub game_bonus: i32,
    pub part_score_bonus: i32,
    pub slam_bonus: i32,
    pub insult_bonus: i32,
    pub rubber_bonus: i32,
    pub awarded_to: Option<Partnership>,
    pub ns_delta: i32,
    pub ew_delta: i32,
    pub cumulative_scores: BTreeMap<String, i32>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ClaimProposal {
    pub proposer: SeatId,
    pub proposer_side: Partnership,
    /// Remaining tricks claimed by `proposer_side` (`0..=remaining_tricks`).
    pub tricks_claimed: u8,
    pub remaining_tricks: u8,
    pub note: Option<String>,
    pub acceptances: Vec<SeatId>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct UndoProposal {
    pub proposer: SeatId,
    pub reason: Option<String>,
    pub approvals: Vec<SeatId>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
struct BridgeCheckpoint {
    rng_state: u64,
    phase: BridgePhase,
    deal_number: u32,
    dealer_idx: usize,
    turn_idx: usize,
    hands: [Vec<Card>; 4],
    claimed_cards: Vec<Card>,
    auction_history: Vec<AuctionRecord>,
    high_bid: Option<(usize, ContractBid)>,
    doubling: Doubling,
    consecutive_passes: u8,
    contract: Option<Contract>,
    dummy_exposed: bool,
    current_trick: Vec<TrickPlay>,
    completed_tricks: Vec<CompletedTrick>,
    ns_tricks: u8,
    ew_tricks: u8,
    vulnerability: Vulnerability,
    rubber: RubberTrack,
    scores: BTreeMap<String, i32>,
    last_breakdown: Option<ScoreBreakdown>,
    #[serde(default)]
    deal_history: Vec<ScoreBreakdown>,
    finished: bool,
    chatter: Vec<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BridgeEngine {
    rules: BridgeRules,
    seats: Vec<SeatId>,
    version: u64,
    rng_state: u64,
    phase: BridgePhase,
    deal_number: u32,
    dealer_idx: usize,
    turn_idx: usize,
    hands: [Vec<Card>; 4],
    claimed_cards: Vec<Card>,
    auction_history: Vec<AuctionRecord>,
    high_bid: Option<(usize, ContractBid)>,
    doubling: Doubling,
    consecutive_passes: u8,
    contract: Option<Contract>,
    dummy_exposed: bool,
    current_trick: Vec<TrickPlay>,
    completed_tricks: Vec<CompletedTrick>,
    ns_tricks: u8,
    ew_tricks: u8,
    vulnerability: Vulnerability,
    rubber: RubberTrack,
    scores: BTreeMap<String, i32>,
    last_breakdown: Option<ScoreBreakdown>,
    #[serde(default)]
    deal_history: Vec<ScoreBreakdown>,
    finished: bool,
    chatter: Vec<String>,
    pending_claim: Option<ClaimProposal>,
    undo_stack: Vec<BridgeCheckpoint>,
    pending_undo: Option<UndoProposal>,
}

#[derive(Debug, Deserialize)]
#[serde(tag = "action", rename_all = "snake_case")]
enum BridgeAction {
    Bid {
        level: u8,
        strain: Strain,
    },
    Pass,
    Double,
    Redouble,
    PlayCard {
        card_id: CardId,
    },
    ProposeClaim {
        tricks: u8,
        #[serde(default)]
        note: Option<String>,
    },
    AcceptClaim,
    RejectClaim,
    #[serde(alias = "propose_rewind")]
    ProposeUndo {
        #[serde(default)]
        reason: Option<String>,
    },
    #[serde(alias = "approve_rewind")]
    ApproveUndo,
    #[serde(alias = "reject_rewind", alias = "cancel_undo")]
    RejectUndo,
    NextHand,
}

pub fn default_rules() -> Value {
    serde_json::to_value(BridgeRules::default()).unwrap_or_else(|_| json!({}))
}

pub fn create(seats: Vec<SeatId>, rules: Value) -> Result<Box<dyn GameEngine>, ActionError> {
    let parsed_rules: BridgeRules = if rules.is_null() {
        BridgeRules::default()
    } else {
        serde_json::from_value(rules)
            .map_err(|e| ActionError::InvalidPayload(format!("Invalid Bridge rules: {e}")))?
    };
    let engine = BridgeEngine::new(seats, parsed_rules)?;
    Ok(Box::new(engine))
}

pub fn restore(snapshot: Value) -> Result<Box<dyn GameEngine>, ActionError> {
    let engine: BridgeEngine = serde_json::from_value(snapshot)
        .map_err(|e| ActionError::InvalidPayload(format!("Invalid Bridge snapshot: {e}")))?;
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
    if s == 0 { 0xB41D_6E00_5200_1337 } else { s }
}

/// Official Bridge contract scoring calculator (pure, inspectable, shared by Chicago & Rubber).
pub fn calculate_contract_score(
    contract: &Contract,
    declarer_tricks: u8,
    scoring_mode: BridgeScoringMode,
    rubber: &mut RubberTrack,
) -> (i32, i32, i32, i32, i32, i32, i32, i32, bool, u8, u8) {
    let target = contract.target_tricks();
    if declarer_tricks >= target {
        let overtricks = declarer_tricks - target;
        let base_trick_score = match contract.strain {
            Strain::Clubs | Strain::Diamonds => 20 * i32::from(contract.level),
            Strain::Hearts | Strain::Spades => 30 * i32::from(contract.level),
            Strain::NoTrump => 40 + 30 * i32::from(contract.level - 1),
        };
        let mult = match contract.doubling {
            Doubling::None => 1,
            Doubling::Doubled => 2,
            Doubling::Redoubled => 4,
        };
        let contract_trick_score = base_trick_score * mult;

        let overtrick_score = match contract.doubling {
            Doubling::None => {
                let per = match contract.strain {
                    Strain::Clubs | Strain::Diamonds => 20,
                    Strain::Hearts | Strain::Spades | Strain::NoTrump => 30,
                };
                per * i32::from(overtricks)
            }
            Doubling::Doubled => {
                let per = if contract.vulnerable { 200 } else { 100 };
                per * i32::from(overtricks)
            }
            Doubling::Redoubled => {
                let per = if contract.vulnerable { 400 } else { 200 };
                per * i32::from(overtricks)
            }
        };

        let insult_bonus = match contract.doubling {
            Doubling::None => 0,
            Doubling::Doubled => 50,
            Doubling::Redoubled => 100,
        };

        let slam_bonus = match contract.level {
            6 => {
                if contract.vulnerable {
                    750
                } else {
                    500
                }
            }
            7 => {
                if contract.vulnerable {
                    1500
                } else {
                    1000
                }
            }
            _ => 0,
        };

        let (game_bonus, part_score_bonus, rubber_bonus) = match scoring_mode {
            BridgeScoringMode::Chicago => {
                if contract_trick_score >= 100 {
                    (if contract.vulnerable { 500 } else { 300 }, 0, 0)
                } else {
                    (0, 50, 0)
                }
            }
            BridgeScoringMode::Rubber => {
                let mut r_bonus = 0;
                match contract.declaring_side {
                    Partnership::Ns => {
                        rubber.ns_below_total += contract_trick_score;
                        rubber.ns_part_score += contract_trick_score;
                        if rubber.ns_part_score >= 100 {
                            rubber.ns_games += 1;
                            rubber.ns_part_score = 0;
                            rubber.ew_part_score = 0;
                            if rubber.ns_games >= 2 {
                                r_bonus = if rubber.ew_games == 0 { 700 } else { 500 };
                                rubber.ns_rubbers += 1;
                                rubber.ns_games = 0;
                                rubber.ew_games = 0;
                            }
                        }
                        rubber.ns_above_total += overtrick_score + insult_bonus + slam_bonus + r_bonus;
                    }
                    Partnership::Ew => {
                        rubber.ew_below_total += contract_trick_score;
                        rubber.ew_part_score += contract_trick_score;
                        if rubber.ew_part_score >= 100 {
                            rubber.ew_games += 1;
                            rubber.ns_part_score = 0;
                            rubber.ew_part_score = 0;
                            if rubber.ew_games >= 2 {
                                r_bonus = if rubber.ns_games == 0 { 700 } else { 500 };
                                rubber.ew_rubbers += 1;
                                rubber.ns_games = 0;
                                rubber.ew_games = 0;
                            }
                        }
                        rubber.ew_above_total += overtrick_score + insult_bonus + slam_bonus + r_bonus;
                    }
                }
                (0, 0, r_bonus)
            }
        };

        (
            contract_trick_score,
            overtrick_score,
            0,
            game_bonus,
            part_score_bonus,
            slam_bonus,
            insult_bonus,
            rubber_bonus,
            true,
            overtricks,
            0,
        )
    } else {
        let undertricks = target - declarer_tricks;
        let penalty = match contract.doubling {
            Doubling::None => {
                let per = if contract.vulnerable { 100 } else { 50 };
                per * i32::from(undertricks)
            }
            Doubling::Doubled => doubled_undertrick_penalty(undertricks, contract.vulnerable),
            Doubling::Redoubled => 2 * doubled_undertrick_penalty(undertricks, contract.vulnerable),
        };
        if scoring_mode == BridgeScoringMode::Rubber {
            match contract.declaring_side.opponent() {
                Partnership::Ns => rubber.ns_above_total += penalty,
                Partnership::Ew => rubber.ew_above_total += penalty,
            }
        }
        (0, 0, penalty, 0, 0, 0, 0, 0, false, 0, undertricks)
    }
}

fn doubled_undertrick_penalty(undertricks: u8, vulnerable: bool) -> i32 {
    let n = i32::from(undertricks);
    if n <= 0 {
        return 0;
    }
    if vulnerable {
        // 1st undertrick = 200, each subsequent = 300.
        200 + (n - 1) * 300
    } else {
        // 1st = 100, 2nd & 3rd = 200 each, 4th+ = 300 each.
        match n {
            1 => 100,
            2 => 300,
            3 => 500,
            k => 500 + (k - 3) * 300,
        }
    }
}

impl BridgeEngine {
    pub fn new(seats: Vec<SeatId>, rules: BridgeRules) -> Result<Self, ActionError> {
        if seats.len() != 4 {
            return Err(ActionError::InvalidPayload(format!(
                "Bridge requires exactly 4 seats (N, E, S, W), got {}.",
                seats.len()
            )));
        }
        let mut unique = HashSet::new();
        for s in &seats {
            if s.trim().is_empty() || !unique.insert(s.clone()) {
                return Err(ActionError::InvalidPayload(
                    "Bridge seats must be non-empty and unique.".into(),
                ));
            }
        }

        let rng_state = rules.seed.unwrap_or_else(fresh_seed);
        let mut scores = BTreeMap::new();
        scores.insert("NS".to_string(), 0);
        scores.insert("EW".to_string(), 0);

        let mut engine = Self {
            rules,
            seats,
            version: 1,
            rng_state,
            phase: BridgePhase::Auction,
            deal_number: 1,
            dealer_idx: 0,
            turn_idx: 0,
            hands: [Vec::new(), Vec::new(), Vec::new(), Vec::new()],
            claimed_cards: Vec::new(),
            auction_history: Vec::new(),
            high_bid: None,
            doubling: Doubling::None,
            consecutive_passes: 0,
            contract: None,
            dummy_exposed: false,
            current_trick: Vec::new(),
            completed_tricks: Vec::new(),
            ns_tricks: 0,
            ew_tricks: 0,
            vulnerability: Vulnerability { ns: false, ew: false },
            rubber: RubberTrack::default(),
            scores,
            last_breakdown: None,
            deal_history: Vec::new(),
            finished: false,
            chatter: Vec::new(),
            pending_claim: None,
            undo_stack: Vec::new(),
            pending_undo: None,
        };
        engine.setup_deal();
        Ok(engine)
    }

    fn compute_vulnerability(&self) -> Vulnerability {
        match self.rules.scoring_mode {
            BridgeScoringMode::Chicago => match (self.deal_number - 1) % 4 {
                0 => Vulnerability { ns: false, ew: false },
                1 => Vulnerability { ns: true, ew: false },
                2 => Vulnerability { ns: false, ew: true },
                _ => Vulnerability { ns: true, ew: true },
            },
            BridgeScoringMode::Rubber => Vulnerability {
                ns: self.rubber.ns_games >= 1,
                ew: self.rubber.ew_games >= 1,
            },
        }
    }

    fn setup_deal(&mut self) {
        let mut deck = DeckSpec::STANDARD_52.build();
        shuffle_cards(&mut deck, &mut self.rng_state);

        self.hands = [Vec::new(), Vec::new(), Vec::new(), Vec::new()];
        for (i, card) in deck.into_iter().enumerate() {
            self.hands[i % 4].push(card);
        }
        // Sort each hand cleanly by suit (S, H, D, C) and descending rank for readability.
        for hand in &mut self.hands {
            hand.sort_by(|a, b| {
                let sa = a.suit().map(|s| s as u8).unwrap_or(0);
                let sb = b.suit().map(|s| s as u8).unwrap_or(0);
                let ra = a.rank().map(|r| r as u8).unwrap_or(0);
                let rb = b.rank().map(|r| r as u8).unwrap_or(0);
                sb.cmp(&sa).then_with(|| rb.cmp(&ra))
            });
        }

        self.claimed_cards.clear();
        self.auction_history.clear();
        self.high_bid = None;
        self.doubling = Doubling::None;
        self.consecutive_passes = 0;
        self.contract = None;
        self.dummy_exposed = false;
        self.current_trick.clear();
        self.completed_tricks.clear();
        self.ns_tricks = 0;
        self.ew_tricks = 0;
        self.pending_claim = None;
        self.pending_undo = None;
        self.undo_stack.clear();
        self.vulnerability = self.compute_vulnerability();
        self.phase = BridgePhase::Auction;
        self.turn_idx = self.dealer_idx;
    }

    fn push_chatter(&mut self, msg: impl Into<String>) {
        self.chatter.push(msg.into());
        if self.chatter.len() > MAX_CHATTER {
            let drain = self.chatter.len() - MAX_CHATTER;
            self.chatter.drain(0..drain);
        }
    }

    fn seat_index(&self, seat: &str) -> Option<usize> {
        self.seats.iter().position(|s| s == seat)
    }

    /// Permission separation: when it is Dummy's turn during Play, Declarer has sole
    /// control over playing Dummy's exposed hand.
    fn controlling_seat_idx(&self, hand_idx: usize) -> usize {
        if self.phase == BridgePhase::Play {
            if let Some(c) = &self.contract {
                if hand_idx == c.dummy_idx {
                    return c.declarer_idx;
                }
            }
        }
        hand_idx
    }

    fn active_seat_indices(&self) -> Vec<usize> {
        if self.finished {
            return Vec::new();
        }
        match self.phase {
            BridgePhase::Auction => vec![self.turn_idx],
            BridgePhase::Play => {
                if let Some(claim) = &self.pending_claim {
                    let pending: Vec<usize> = (0..4)
                        .filter(|&idx| {
                            Partnership::from_seat_idx(idx) != claim.proposer_side
                                && !claim.acceptances.contains(&self.seats[idx])
                        })
                        .collect();
                    if !pending.is_empty() {
                        return pending;
                    }
                }
                vec![self.controlling_seat_idx(self.turn_idx)]
            }
            BridgePhase::HandSummary => vec![0, 1, 2, 3],
        }
    }

    fn checkpoint(&self) -> BridgeCheckpoint {
        BridgeCheckpoint {
            rng_state: self.rng_state,
            phase: self.phase,
            deal_number: self.deal_number,
            dealer_idx: self.dealer_idx,
            turn_idx: self.turn_idx,
            hands: self.hands.clone(),
            claimed_cards: self.claimed_cards.clone(),
            auction_history: self.auction_history.clone(),
            high_bid: self.high_bid,
            doubling: self.doubling,
            consecutive_passes: self.consecutive_passes,
            contract: self.contract.clone(),
            dummy_exposed: self.dummy_exposed,
            current_trick: self.current_trick.clone(),
            completed_tricks: self.completed_tricks.clone(),
            ns_tricks: self.ns_tricks,
            ew_tricks: self.ew_tricks,
            vulnerability: self.vulnerability.clone(),
            rubber: self.rubber.clone(),
            scores: self.scores.clone(),
            last_breakdown: self.last_breakdown.clone(),
            deal_history: self.deal_history.clone(),
            finished: self.finished,
            chatter: self.chatter.clone(),
        }
    }

    fn push_checkpoint(&mut self) {
        let cp = self.checkpoint();
        self.undo_stack.push(cp);
        if self.undo_stack.len() > MAX_UNDO_DEPTH {
            let drain = self.undo_stack.len() - MAX_UNDO_DEPTH;
            self.undo_stack.drain(0..drain);
        }
    }

    fn restore_checkpoint(&mut self, cp: BridgeCheckpoint) {
        self.rng_state = cp.rng_state;
        self.phase = cp.phase;
        self.deal_number = cp.deal_number;
        self.dealer_idx = cp.dealer_idx;
        self.turn_idx = cp.turn_idx;
        self.hands = cp.hands;
        self.claimed_cards = cp.claimed_cards;
        self.auction_history = cp.auction_history;
        self.high_bid = cp.high_bid;
        self.doubling = cp.doubling;
        self.consecutive_passes = cp.consecutive_passes;
        self.contract = cp.contract;
        self.dummy_exposed = cp.dummy_exposed;
        self.current_trick = cp.current_trick;
        self.completed_tricks = cp.completed_tricks;
        self.ns_tricks = cp.ns_tricks;
        self.ew_tricks = cp.ew_tricks;
        self.vulnerability = cp.vulnerability;
        self.rubber = cp.rubber;
        self.scores = cp.scores;
        self.last_breakdown = cp.last_breakdown;
        self.deal_history = cp.deal_history;
        self.finished = cp.finished;
        self.chatter = cp.chatter;
    }

    pub fn verify_conservation(&self) -> Result<(), ActionError> {
        let mut seen = HashSet::with_capacity(52);
        let mut count = 0usize;
        let all_cards = self
            .hands
            .iter()
            .flat_map(|h| h.iter())
            .chain(self.claimed_cards.iter())
            .chain(self.current_trick.iter().map(|p| &p.card))
            .chain(
                self.completed_tricks
                    .iter()
                    .flat_map(|t| t.plays.iter().map(|p| &p.card)),
            );
        for c in all_cards {
            count += 1;
            if c.id == 0 || c.id > 52 || !seen.insert(c.id) {
                return Err(ActionError::InvalidPayload(format!(
                    "Bridge card conservation violated at card id {}.",
                    c.id
                )));
            }
        }
        if count != 52 || seen.len() != 52 {
            return Err(ActionError::InvalidPayload(format!(
                "Bridge card conservation violated: expected 52 unique cards, found {count} ({} unique).",
                seen.len()
            )));
        }
        Ok(())
    }

    fn can_double(&self, actor_idx: usize) -> bool {
        let Some((bidder_idx, _)) = self.high_bid else {
            return false;
        };
        self.doubling == Doubling::None
            && Partnership::from_seat_idx(actor_idx) != Partnership::from_seat_idx(bidder_idx)
    }

    fn can_redouble(&self, actor_idx: usize) -> bool {
        let Some((bidder_idx, _)) = self.high_bid else {
            return false;
        };
        self.doubling == Doubling::Doubled
            && Partnership::from_seat_idx(actor_idx) == Partnership::from_seat_idx(bidder_idx)
    }

    fn legal_play_card_ids(&self, hand_idx: usize) -> Vec<CardId> {
        let hand = &self.hands[hand_idx];
        if let Some(first) = self.current_trick.first() {
            let led_suit = first.card.suit().expect("standard 52 card has suit");
            let matching: Vec<CardId> = hand
                .iter()
                .filter(|c| c.suit() == Some(led_suit))
                .map(|c| c.id)
                .collect();
            if !matching.is_empty() {
                return matching;
            }
        }
        hand.iter().map(|c| c.id).collect()
    }

    fn trick_winner_idx(&self, trick: &[TrickPlay]) -> usize {
        let trump = self.contract.as_ref().and_then(|c| c.strain.trump_suit());
        let led_suit = trick[0].card.suit().expect("standard card has suit");

        let mut best_pos = 0usize;
        for (i, play) in trick.iter().enumerate().skip(1) {
            let best_card = &trick[best_pos].card;
            let cand = &play.card;
            let best_suit = best_card.suit().unwrap();
            let cand_suit = cand.suit().unwrap();
            let best_is_trump = trump == Some(best_suit);
            let cand_is_trump = trump == Some(cand_suit);

            let cand_wins = match (best_is_trump, cand_is_trump) {
                (false, true) => true,
                (true, false) => false,
                (true, true) => cand.rank().unwrap() > best_card.rank().unwrap(),
                (false, false) => {
                    cand_suit == led_suit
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

    fn finalize_contract_from_auction(&mut self) {
        let (high_bidder_idx, bid) = self.high_bid.expect("high bid exists");
        let winning_side = Partnership::from_seat_idx(high_bidder_idx);

        // Declarer is the FIRST player on the winning partnership who bid the winning strain.
        let declarer_idx = self
            .auction_history
            .iter()
            .find_map(|rec| {
                let idx = self.seat_index(&rec.seat)?;
                if Partnership::from_seat_idx(idx) == winning_side {
                    if let AuctionCall::Bid { strain, .. } = rec.call {
                        if strain == bid.strain {
                            return Some(idx);
                        }
                    }
                }
                None
            })
            .unwrap_or(high_bidder_idx);

        let dummy_idx = (declarer_idx + 2) % 4;
        let opening_leader = (declarer_idx + 1) % 4;

        let contract = Contract {
            level: bid.level,
            strain: bid.strain,
            doubling: self.doubling,
            declarer: self.seats[declarer_idx].clone(),
            declarer_idx,
            dummy: self.seats[dummy_idx].clone(),
            dummy_idx,
            declaring_side: winning_side,
            vulnerable: self.vulnerability.is_vulnerable(winning_side),
        };
        self.push_chatter(format!(
            "Contract set: {} by {} (dummy: {}, opening lead: {}).",
            contract.label(),
            contract.declarer,
            contract.dummy,
            self.seats[opening_leader]
        ));
        self.contract = Some(contract);
        self.dummy_exposed = false;
        self.phase = BridgePhase::Play;
        self.turn_idx = opening_leader;
    }

    fn finish_hand_and_score(&mut self, declarer_tricks: u8, claimed: bool) {
        let contract = self.contract.clone().expect("contract exists");
        let defender_tricks = 13u8.saturating_sub(declarer_tricks);
        let (
            contract_trick_score,
            overtrick_score,
            undertrick_penalty,
            game_bonus,
            part_score_bonus,
            slam_bonus,
            insult_bonus,
            rubber_bonus,
            made,
            overtricks,
            undertricks,
        ) = calculate_contract_score(
            &contract,
            declarer_tricks,
            self.rules.scoring_mode,
            &mut self.rubber,
        );

        let (awarded_to, total_pts) = if made {
            let total = contract_trick_score
                + overtrick_score
                + game_bonus
                + part_score_bonus
                + slam_bonus
                + insult_bonus
                + rubber_bonus;
            (contract.declaring_side, total)
        } else {
            (contract.declaring_side.opponent(), undertrick_penalty)
        };

        let (ns_delta, ew_delta) = match awarded_to {
            Partnership::Ns => (total_pts, 0),
            Partnership::Ew => (0, total_pts),
        };
        *self.scores.entry("NS".to_string()).or_insert(0) += ns_delta;
        *self.scores.entry("EW".to_string()).or_insert(0) += ew_delta;

        let breakdown = ScoreBreakdown {
            deal_number: self.deal_number,
            dealer: self.seats[self.dealer_idx].clone(),
            vulnerability: self.vulnerability.clone(),
            passed_out: false,
            contract: Some(contract.clone()),
            declarer_tricks,
            defender_tricks,
            claimed,
            made,
            overtricks,
            undertricks,
            contract_trick_score,
            overtrick_score,
            undertrick_penalty,
            game_bonus,
            part_score_bonus,
            slam_bonus,
            insult_bonus,
            rubber_bonus,
            awarded_to: Some(awarded_to),
            ns_delta,
            ew_delta,
            cumulative_scores: self.scores.clone(),
        };
        self.push_chatter(if made {
            format!(
                "Deal {} complete: {} made {} (+{} to {}).",
                self.deal_number,
                contract.label(),
                declarer_tricks,
                total_pts,
                awarded_to.as_str()
            )
        } else {
            format!(
                "Deal {} complete: {} down {} (+{} to {}).",
                self.deal_number,
                contract.label(),
                undertricks,
                total_pts,
                awarded_to.as_str()
            )
        });
        self.deal_history.push(breakdown.clone());
        self.last_breakdown = Some(breakdown);
        self.pending_claim = None;
        self.phase = BridgePhase::HandSummary;

        if let Some(cap) = self.rules.deals_per_match {
            if self.deal_number >= cap {
                self.finished = true;
            }
        }
    }

    fn legal_actions_for(&self, viewer: Option<&SeatId>) -> Value {
        let Some(viewer_id) = viewer else {
            return json!({ "allowed": [] });
        };
        let Some(viewer_idx) = self.seat_index(viewer_id) else {
            return json!({ "allowed": [] });
        };

        let mut allowed: Vec<Value> = Vec::new();
        if !self.finished {
            match self.phase {
                BridgePhase::Auction if self.turn_idx == viewer_idx => {
                    allowed.push(json!({ "action": "pass" }));
                    let min_rank = self.high_bid.map(|(_, b)| b.bid_rank() + 1).unwrap_or(0);
                    let mut legal_bids = Vec::new();
                    for level in 1..=7u8 {
                        for strain in Strain::ALL {
                            let cand = ContractBid { level, strain };
                            if cand.bid_rank() >= min_rank {
                                legal_bids.push(json!({ "level": level, "strain": strain }));
                            }
                        }
                    }
                    if !legal_bids.is_empty() {
                        allowed.push(json!({ "action": "bid", "options": legal_bids }));
                    }
                    if self.can_double(viewer_idx) {
                        allowed.push(json!({ "action": "double" }));
                    }
                    if self.can_redouble(viewer_idx) {
                        allowed.push(json!({ "action": "redouble" }));
                    }
                }
                BridgePhase::Play => {
                    // Permission check: ONLY the controlling seat can play from `turn_idx`'s hand.
                    // When `turn_idx == dummy_idx`, controlling seat is `declarer_idx`, NEVER `dummy_idx`!
                    if self.controlling_seat_idx(self.turn_idx) == viewer_idx {
                        let playable = self.legal_play_card_ids(self.turn_idx);
                        allowed.push(json!({
                            "action": "play_card",
                            "from_seat": self.seats[self.turn_idx],
                            "playable_card_ids": playable,
                        }));
                    }

                    // Claim actions during Play (after opening lead / dummy exposed).
                    let is_dummy = self
                        .contract
                        .as_ref()
                        .is_some_and(|c| c.dummy_idx == viewer_idx);
                    if let Some(claim) = &self.pending_claim {
                        let viewer_side = Partnership::from_seat_idx(viewer_idx);
                        if viewer_side != claim.proposer_side
                            && !claim.acceptances.contains(viewer_id)
                        {
                            allowed.push(json!({ "action": "accept_claim" }));
                        }
                        if viewer_side != claim.proposer_side || claim.proposer == *viewer_id {
                            allowed.push(json!({ "action": "reject_claim" }));
                        }
                    } else if self.dummy_exposed && !is_dummy {
                        let rem = 13usize.saturating_sub(self.completed_tricks.len());
                        if rem > 0 {
                            allowed.push(json!({
                                "action": "propose_claim",
                                "max_tricks": rem,
                            }));
                        }
                    }
                }
                BridgePhase::HandSummary => {
                    allowed.push(json!({ "action": "next_hand" }));
                }
                _ => {}
            }

            if self.rules.allow_undo_agreement && !self.undo_stack.is_empty() {
                if let Some(prop) = &self.pending_undo {
                    if !prop.approvals.contains(viewer_id) {
                        allowed.push(json!({ "action": "approve_undo" }));
                    }
                    allowed.push(json!({ "action": "reject_undo" }));
                } else {
                    allowed.push(json!({ "action": "propose_undo" }));
                }
            }
        }

        json!({ "allowed": allowed })
    }

    fn summary_text(&self) -> String {
        if self.finished {
            return format!(
                "Match complete — NS {}, EW {}.",
                self.scores["NS"], self.scores["EW"]
            );
        }
        match self.phase {
            BridgePhase::Auction => format!(
                "Deal {}: Auction — {} ({:?}) to call.",
                self.deal_number,
                self.seats[self.turn_idx],
                Compass::from_index(self.turn_idx)
            ),
            BridgePhase::Play => {
                let c_label = self
                    .contract
                    .as_ref()
                    .map(|c| c.label())
                    .unwrap_or_default();
                let controller = self.seats[self.controlling_seat_idx(self.turn_idx)].as_str();
                if self.contract.as_ref().is_some_and(|c| c.dummy_idx == self.turn_idx) {
                    format!(
                        "Deal {} ({c_label}): Trick {}/13 — {controller} plays from dummy's exposed hand.",
                        self.deal_number,
                        self.completed_tricks.len() + 1
                    )
                } else {
                    format!(
                        "Deal {} ({c_label}): Trick {}/13 — {controller} to play.",
                        self.deal_number,
                        self.completed_tricks.len() + 1
                    )
                }
            }
            BridgePhase::HandSummary => format!(
                "Deal {} scored — NS {}, EW {}. Ready for next hand.",
                self.deal_number, self.scores["NS"], self.scores["EW"]
            ),
        }
    }
}

impl GameEngine for BridgeEngine {
    fn kind(&self) -> GameKind {
        GameKind::Bridge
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
        let top = self.scores.values().max();
        ["NS", "EW"]
            .iter()
            .enumerate()
            .map(|(i, &side)| fch_core::engine::ScoringSide {
                seats: vec![&self.seats[i], &self.seats[i + 2]],
                score: self.scores[side],
                won: top.map(|&score| self.scores[side] == score),
            })
            .collect()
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
        let actor_idx = self.seat_index(&seat).ok_or_else(|| {
            ActionError::Unauthorized(format!(
                "Seat '{seat}' is not seated at this Bridge table."
            ))
        })?;
        if self.finished {
            return Err(ActionError::GameOver("This Bridge match has finished.".into()));
        }

        let parsed: BridgeAction = serde_json::from_value(action)
            .map_err(|e| ActionError::InvalidPayload(format!("Invalid Bridge action: {e}")))?;

        let event = match parsed {
            BridgeAction::ProposeUndo { reason } => {
                if !self.rules.allow_undo_agreement {
                    return Err(ActionError::IllegalMove(
                        "Agreed undo is disabled by house rules.".into(),
                    ));
                }
                if self.undo_stack.is_empty() {
                    return Err(ActionError::IllegalMove(
                        "There is no earlier play in this deal to undo.".into(),
                    ));
                }
                if self.pending_undo.is_some() {
                    return Err(ActionError::IllegalMove(
                        "An undo proposal is already pending.".into(),
                    ));
                }
                self.pending_undo = Some(UndoProposal {
                    proposer: seat.clone(),
                    reason,
                    approvals: vec![seat.clone()],
                });
                self.push_chatter(format!("{seat} proposed undoing the last play."));
                "undo_proposed".to_string()
            }

            BridgeAction::RejectUndo => {
                if self.pending_undo.is_none() {
                    return Err(ActionError::IllegalMove(
                        "No pending undo proposal to reject.".into(),
                    ));
                }
                self.pending_undo = None;
                self.push_chatter(format!("{seat} declined the undo proposal."));
                "undo_rejected".to_string()
            }

            BridgeAction::ApproveUndo => {
                let prop = self.pending_undo.as_ref().ok_or_else(|| {
                    ActionError::IllegalMove("No pending undo proposal to approve.".into())
                })?;
                if prop.approvals.contains(&seat) {
                    return Err(ActionError::IllegalMove(
                        "You have already approved this undo.".into(),
                    ));
                }
                let mut approvals = prop.approvals.clone();
                approvals.push(seat.clone());

                if approvals.len() == self.seats.len() {
                    let cp = self
                        .undo_stack
                        .pop()
                        .ok_or_else(|| ActionError::IllegalMove("Undo stack is empty.".into()))?;
                    self.restore_checkpoint(cp);
                    self.pending_undo = None;
                    self.pending_claim = None;
                    self.push_chatter("Table agreed to undo the last play.");
                    "undone".to_string()
                } else {
                    if let Some(p) = self.pending_undo.as_mut() {
                        p.approvals = approvals;
                    }
                    self.push_chatter(format!("{seat} approved the undo proposal."));
                    "undo_approved_waiting".to_string()
                }
            }

            BridgeAction::Bid { level, strain } => {
                if self.phase != BridgePhase::Auction {
                    return Err(ActionError::IllegalMove(
                        "Bidding is only allowed during the auction.".into(),
                    ));
                }
                if self.turn_idx != actor_idx {
                    return Err(ActionError::NotYourTurn(format!(
                        "It is {}'s turn to call.",
                        self.seats[self.turn_idx]
                    )));
                }
                if !(1..=7).contains(&level) {
                    return Err(ActionError::IllegalMove(
                        "Bid level must be between 1 and 7.".into(),
                    ));
                }
                let cand = ContractBid { level, strain };
                if let Some((_, prev)) = self.high_bid {
                    if cand.bid_rank() <= prev.bid_rank() {
                        return Err(ActionError::IllegalMove(format!(
                            "Bid {}{} must be strictly higher than {}{}.",
                            level,
                            strain.symbol(),
                            prev.level,
                            prev.strain.symbol()
                        )));
                    }
                }
                self.push_checkpoint();
                self.pending_undo = None;
                self.high_bid = Some((actor_idx, cand));
                self.doubling = Doubling::None;
                self.consecutive_passes = 0;
                self.auction_history.push(AuctionRecord {
                    seat: seat.clone(),
                    compass: Compass::from_index(actor_idx),
                    call: AuctionCall::Bid { level, strain },
                });
                self.push_chatter(format!("{seat} bid {}{}.", level, strain.symbol()));
                self.turn_idx = (actor_idx + 1) % 4;
                format!("bid_{}_{}", level, strain.symbol())
            }

            BridgeAction::Double => {
                if self.phase != BridgePhase::Auction {
                    return Err(ActionError::IllegalMove(
                        "Doubling is only allowed during the auction.".into(),
                    ));
                }
                if self.turn_idx != actor_idx {
                    return Err(ActionError::NotYourTurn(format!(
                        "It is {}'s turn to call.",
                        self.seats[self.turn_idx]
                    )));
                }
                if !self.can_double(actor_idx) {
                    return Err(ActionError::IllegalMove(
                        "Can only double an undoubled contract held by the opposing partnership."
                            .into(),
                    ));
                }
                self.push_checkpoint();
                self.pending_undo = None;
                self.doubling = Doubling::Doubled;
                self.consecutive_passes = 0;
                self.auction_history.push(AuctionRecord {
                    seat: seat.clone(),
                    compass: Compass::from_index(actor_idx),
                    call: AuctionCall::Double,
                });
                self.push_chatter(format!("{seat} doubled."));
                self.turn_idx = (actor_idx + 1) % 4;
                "doubled".to_string()
            }

            BridgeAction::Redouble => {
                if self.phase != BridgePhase::Auction {
                    return Err(ActionError::IllegalMove(
                        "Redoubling is only allowed during the auction.".into(),
                    ));
                }
                if self.turn_idx != actor_idx {
                    return Err(ActionError::NotYourTurn(format!(
                        "It is {}'s turn to call.",
                        self.seats[self.turn_idx]
                    )));
                }
                if !self.can_redouble(actor_idx) {
                    return Err(ActionError::IllegalMove(
                        "Can only redouble your own partnership's doubled contract.".into(),
                    ));
                }
                self.push_checkpoint();
                self.pending_undo = None;
                self.doubling = Doubling::Redoubled;
                self.consecutive_passes = 0;
                self.auction_history.push(AuctionRecord {
                    seat: seat.clone(),
                    compass: Compass::from_index(actor_idx),
                    call: AuctionCall::Redouble,
                });
                self.push_chatter(format!("{seat} redoubled!"));
                self.turn_idx = (actor_idx + 1) % 4;
                "redoubled".to_string()
            }

            BridgeAction::Pass => {
                if self.phase != BridgePhase::Auction {
                    return Err(ActionError::IllegalMove(
                        "Passing is only allowed during the auction.".into(),
                    ));
                }
                if self.turn_idx != actor_idx {
                    return Err(ActionError::NotYourTurn(format!(
                        "It is {}'s turn to call.",
                        self.seats[self.turn_idx]
                    )));
                }
                self.push_checkpoint();
                self.pending_undo = None;
                self.consecutive_passes += 1;
                self.auction_history.push(AuctionRecord {
                    seat: seat.clone(),
                    compass: Compass::from_index(actor_idx),
                    call: AuctionCall::Pass,
                });
                self.push_chatter(format!("{seat} passed."));

                if self.high_bid.is_none() && self.consecutive_passes >= 4 {
                    // Passed out — 0 points to both sides, advance to HandSummary.
                    let breakdown = ScoreBreakdown {
                        deal_number: self.deal_number,
                        dealer: self.seats[self.dealer_idx].clone(),
                        vulnerability: self.vulnerability.clone(),
                        passed_out: true,
                        contract: None,
                        declarer_tricks: 0,
                        defender_tricks: 0,
                        claimed: false,
                        made: false,
                        overtricks: 0,
                        undertricks: 0,
                        contract_trick_score: 0,
                        overtrick_score: 0,
                        undertrick_penalty: 0,
                        game_bonus: 0,
                        part_score_bonus: 0,
                        slam_bonus: 0,
                        insult_bonus: 0,
                        rubber_bonus: 0,
                        awarded_to: None,
                        ns_delta: 0,
                        ew_delta: 0,
                        cumulative_scores: self.scores.clone(),
                    };
                    self.deal_history.push(breakdown.clone());
                    self.last_breakdown = Some(breakdown);
                    self.phase = BridgePhase::HandSummary;
                    self.push_chatter("All four players passed — deal passed out.");
                    if let Some(cap) = self.rules.deals_per_match {
                        if self.deal_number >= cap {
                            self.finished = true;
                        }
                    }
                    "passed_out".to_string()
                } else if self.high_bid.is_some() && self.consecutive_passes >= 3 {
                    self.finalize_contract_from_auction();
                    "contract_set".to_string()
                } else {
                    self.turn_idx = (actor_idx + 1) % 4;
                    "passed".to_string()
                }
            }

            BridgeAction::PlayCard { card_id } => {
                if self.phase != BridgePhase::Play {
                    return Err(ActionError::IllegalMove(
                        "Cards can only be played during trick play.".into(),
                    ));
                }
                if self.pending_claim.is_some() {
                    return Err(ActionError::IllegalMove(
                        "Resolve the pending claim (accept or reject) before playing another card."
                            .into(),
                    ));
                }
                let expected_controller = self.controlling_seat_idx(self.turn_idx);
                if actor_idx != expected_controller {
                    if let Some(c) = &self.contract {
                        if actor_idx == c.dummy_idx {
                            return Err(ActionError::NotYourTurn(
                                "Dummy's exposed cards are played by declarer, not by the dummy seat."
                                    .into(),
                            ));
                        }
                    }
                    return Err(ActionError::NotYourTurn(format!(
                        "It is {}'s turn to play.",
                        self.seats[expected_controller]
                    )));
                }

                let hand_idx = self.turn_idx;
                let legal = self.legal_play_card_ids(hand_idx);
                if !legal.contains(&card_id) {
                    if !self.hands[hand_idx].iter().any(|c| c.id == card_id) {
                        return Err(ActionError::IllegalMove(format!(
                            "Card {card_id} is not in {}'s hand.",
                            self.seats[hand_idx]
                        )));
                    }
                    return Err(ActionError::IllegalMove(
                        "You must follow the led suit.".into(),
                    ));
                }

                self.push_checkpoint();
                self.pending_undo = None;

                let pos = self.hands[hand_idx]
                    .iter()
                    .position(|c| c.id == card_id)
                    .expect("validated in hand");
                let card = self.hands[hand_idx].remove(pos);

                let was_opening_lead = !self.dummy_exposed
                    && self.completed_tricks.is_empty()
                    && self.current_trick.is_empty();

                self.current_trick.push(TrickPlay {
                    seat: self.seats[hand_idx].clone(),
                    compass: Compass::from_index(hand_idx),
                    played_by: seat.clone(),
                    card,
                });

                if was_opening_lead {
                    self.dummy_exposed = true;
                    if let Some(c) = &self.contract {
                        self.push_chatter(format!(
                            "{seat} made the opening lead ({}) — {}'s dummy hand is now exposed!",
                            card.short_label(),
                            c.dummy
                        ));
                    }
                }

                if self.current_trick.len() == 4 {
                    let led_suit = self.current_trick[0].card.suit().unwrap();
                    let winner_idx = self.trick_winner_idx(&self.current_trick);
                    let winner_side = Partnership::from_seat_idx(winner_idx);
                    match winner_side {
                        Partnership::Ns => self.ns_tricks += 1,
                        Partnership::Ew => self.ew_tricks += 1,
                    }
                    let completed = CompletedTrick {
                        number: self.completed_tricks.len() + 1,
                        led_suit,
                        plays: std::mem::take(&mut self.current_trick),
                        winner: self.seats[winner_idx].clone(),
                        winner_side,
                    };
                    self.completed_tricks.push(completed);

                    if self.completed_tricks.len() == 13 {
                        let declaring_side = self.contract.as_ref().unwrap().declaring_side;
                        let decl_tricks = match declaring_side {
                            Partnership::Ns => self.ns_tricks,
                            Partnership::Ew => self.ew_tricks,
                        };
                        self.finish_hand_and_score(decl_tricks, false);
                        "hand_scored".to_string()
                    } else {
                        self.turn_idx = winner_idx;
                        "trick_completed".to_string()
                    }
                } else {
                    self.turn_idx = (hand_idx + 1) % 4;
                    if was_opening_lead {
                        "opening_lead_dummy_exposed".to_string()
                    } else {
                        "card_played".to_string()
                    }
                }
            }

            BridgeAction::ProposeClaim { tricks, note } => {
                if self.phase != BridgePhase::Play {
                    return Err(ActionError::IllegalMove(
                        "Claims are only allowed during trick play.".into(),
                    ));
                }
                if !self.dummy_exposed {
                    return Err(ActionError::IllegalMove(
                        "Cannot claim before the opening lead exposes dummy.".into(),
                    ));
                }
                if self.contract.as_ref().is_some_and(|c| c.dummy_idx == actor_idx) {
                    return Err(ActionError::Unauthorized(
                        "Dummy cannot propose a claim; declarer must claim.".into(),
                    ));
                }
                if self.pending_claim.is_some() {
                    return Err(ActionError::IllegalMove(
                        "A claim proposal is already pending.".into(),
                    ));
                }
                let remaining = (13usize.saturating_sub(self.completed_tricks.len())) as u8;
                if tricks > remaining {
                    return Err(ActionError::IllegalMove(format!(
                        "Cannot claim {tricks} tricks when only {remaining} remain."
                    )));
                }
                let side = Partnership::from_seat_idx(actor_idx);
                self.pending_claim = Some(ClaimProposal {
                    proposer: seat.clone(),
                    proposer_side: side,
                    tricks_claimed: tricks,
                    remaining_tricks: remaining,
                    note,
                    acceptances: Vec::new(),
                });
                self.push_chatter(format!(
                    "{seat} ({}) claimed {tricks} of the remaining {remaining} tricks.",
                    side.as_str()
                ));
                "claim_proposed".to_string()
            }

            BridgeAction::RejectClaim => {
                let claim = self.pending_claim.as_ref().ok_or_else(|| {
                    ActionError::IllegalMove("There is no pending claim to reject.".into())
                })?;
                let actor_side = Partnership::from_seat_idx(actor_idx);
                if actor_side == claim.proposer_side && seat != claim.proposer {
                    return Err(ActionError::Unauthorized(
                        "Only the opposing partnership or the claimant can reject/cancel a claim."
                            .into(),
                    ));
                }
                self.pending_claim = None;
                self.push_chatter(format!("{seat} rejected the claim — play continues."));
                "claim_rejected".to_string()
            }

            BridgeAction::AcceptClaim => {
                let claim = self.pending_claim.as_ref().ok_or_else(|| {
                    ActionError::IllegalMove("There is no pending claim to accept.".into())
                })?;
                let actor_side = Partnership::from_seat_idx(actor_idx);
                if actor_side == claim.proposer_side {
                    return Err(ActionError::IllegalMove(
                        "Only opponents can accept a claim.".into(),
                    ));
                }
                if claim.acceptances.contains(&seat) {
                    return Err(ActionError::IllegalMove(
                        "You have already accepted this claim.".into(),
                    ));
                }
                let mut acceptances = claim.acceptances.clone();
                acceptances.push(seat.clone());
                let proposer_side = claim.proposer_side;
                let tricks_claimed = claim.tricks_claimed;
                let remaining = claim.remaining_tricks;

                if acceptances.len() >= 2 {
                    self.push_checkpoint();
                    // Move all remaining unplayed cards + any partial current trick into claimed_cards
                    // so strict 52-card conservation holds!
                    for play in self.current_trick.drain(..) {
                        self.claimed_cards.push(play.card);
                    }
                    for hand in &mut self.hands {
                        self.claimed_cards.extend(hand.drain(..));
                    }

                    let opp_remaining = remaining - tricks_claimed;
                    match proposer_side {
                        Partnership::Ns => {
                            self.ns_tricks += tricks_claimed;
                            self.ew_tricks += opp_remaining;
                        }
                        Partnership::Ew => {
                            self.ew_tricks += tricks_claimed;
                            self.ns_tricks += opp_remaining;
                        }
                    }
                    let declaring_side = self.contract.as_ref().unwrap().declaring_side;
                    let decl_tricks = match declaring_side {
                        Partnership::Ns => self.ns_tricks,
                        Partnership::Ew => self.ew_tricks,
                    };
                    self.finish_hand_and_score(decl_tricks, true);
                    "claim_accepted_hand_scored".to_string()
                } else {
                    if let Some(c) = self.pending_claim.as_mut() {
                        c.acceptances = acceptances;
                    }
                    self.push_chatter(format!("{seat} accepted the claim (waiting on partner)."));
                    "claim_accepted_waiting".to_string()
                }
            }

            BridgeAction::NextHand => {
                if self.phase != BridgePhase::HandSummary {
                    return Err(ActionError::IllegalMove(
                        "Cannot deal the next hand until the current deal is complete.".into(),
                    ));
                }
                self.dealer_idx = (self.dealer_idx + 1) % 4;
                self.deal_number += 1;
                self.setup_deal();
                self.push_chatter(format!(
                    "Starting deal {} — {} deals.",
                    self.deal_number, self.seats[self.dealer_idx]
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

        // CRITICAL VISIBILITY RULE:
        // - Before opening lead (`dummy_exposed == false`): `dummy_hand` is None for everyone!
        // - After opening lead (`dummy_exposed == true`): ALL 4 seats AND spectators see `dummy_hand`!
        // - Non-dummy hands are NEVER leaked to any other seat or spectator!
        let dummy_hand: Option<Vec<Card>> = if self.dummy_exposed {
            self.contract
                .as_ref()
                .map(|c| self.hands[c.dummy_idx].clone())
        } else {
            None
        };

        let hand_counts: BTreeMap<SeatId, usize> = self
            .seats
            .iter()
            .enumerate()
            .map(|(i, s)| (s.clone(), self.hands[i].len()))
            .collect();

        let compass_seats: BTreeMap<String, SeatId> = Compass::ALL
            .iter()
            .enumerate()
            .map(|(i, c)| (format!("{c:?}").to_ascii_lowercase(), self.seats[i].clone()))
            .collect();

        let active_seats: Vec<SeatId> = self
            .active_seat_indices()
            .into_iter()
            .map(|i| self.seats[i].clone())
            .collect();

        let turn_hand_seat = match self.phase {
            BridgePhase::Auction | BridgePhase::Play => Some(self.seats[self.turn_idx].clone()),
            BridgePhase::HandSummary => None,
        };
        let controlling_seat = match self.phase {
            BridgePhase::Auction | BridgePhase::Play => {
                Some(self.seats[self.controlling_seat_idx(self.turn_idx)].clone())
            }
            BridgePhase::HandSummary => None,
        };

        let state = json!({
            "deal_number": self.deal_number,
            "seats": self.seats,
            "compass_seats": compass_seats,
            "partnerships": {
                "NS": [self.seats[0], self.seats[2]],
                "EW": [self.seats[1], self.seats[3]],
            },
            "dealer": self.seats[self.dealer_idx],
            "vulnerability": self.vulnerability,
            "rules": self.rules,
            "your_hand": your_hand,
            "your_compass": viewer_idx.map(Compass::from_index),
            "hand_counts": hand_counts,
            "auction": {
                "history": self.auction_history,
                "high_bid": self.high_bid.map(|(i, b)| json!({
                    "seat": self.seats[i],
                    "level": b.level,
                    "strain": b.strain,
                })),
                "doubling": self.doubling,
                "consecutive_passes": self.consecutive_passes,
            },
            "contract": self.contract,
            "dummy_exposed": self.dummy_exposed,
            "dummy_hand": dummy_hand,
            "turn_hand_seat": turn_hand_seat,
            "controlling_seat": controlling_seat,
            "trick_number": if self.phase == BridgePhase::Play { self.completed_tricks.len() + 1 } else { self.completed_tricks.len() },
            "current_trick": self.current_trick,
            "last_trick": self.completed_tricks.last(),
            "tricks_won": {
                "NS": self.ns_tricks,
                "EW": self.ew_tricks,
            },
            "rubber": self.rubber,
            "last_breakdown": self.last_breakdown,
            "deal_history": self.deal_history,
            "pending_claim": self.pending_claim,
            "pending_undo": self.pending_undo,
            "can_undo": self.rules.allow_undo_agreement && !self.undo_stack.is_empty() && !self.finished,
            "chatter": self.chatter,
        });

        SeatView {
            kind: GameKind::Bridge,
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
        serde_json::to_value(self).expect("BridgeEngine serialization cannot fail")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn seats() -> Vec<SeatId> {
        vec!["north".into(), "east".into(), "south".into(), "west".into()]
    }

    fn assert_conservation(engine: &BridgeEngine) {
        engine
            .verify_conservation()
            .expect("all 52 Bridge cards must be conserved uniquely");
    }

    fn collect_card_ids(v: &Value, out: &mut HashSet<CardId>) {
        match v {
            Value::Object(map) => {
                if let (Some(Value::Number(id)), Some(Value::Object(_))) =
                    (map.get("id"), map.get("face"))
                {
                    if let Some(cid) = id.as_u64() {
                        out.insert(cid as CardId);
                    }
                }
                for val in map.values() {
                    collect_card_ids(val, out);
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

    fn assert_visibility_invariants(engine: &BridgeEngine) {
        let dummy_idx = engine.contract.as_ref().map(|c| c.dummy_idx);

        // Spectator view: NEVER sees any non-dummy private hand; sees dummy_hand iff dummy_exposed.
        let spec = engine.view_for(None);
        let mut spec_ids = HashSet::new();
        collect_card_ids(&spec.state, &mut spec_ids);
        assert_eq!(spec.state["your_hand"].as_array().unwrap().len(), 0);
        if engine.dummy_exposed {
            let d_idx = dummy_idx.expect("contract exists when dummy exposed");
            let dh = spec.state["dummy_hand"]
                .as_array()
                .expect("spectator must see dummy_hand after opening lead");
            assert_eq!(dh.len(), engine.hands[d_idx].len());
            for c in &engine.hands[d_idx] {
                assert!(spec_ids.contains(&c.id));
            }
        } else {
            assert!(
                spec.state["dummy_hand"].is_null(),
                "dummy_hand must be hidden before opening lead"
            );
        }
        for (i, h) in engine.hands.iter().enumerate() {
            if engine.dummy_exposed && Some(i) == dummy_idx {
                continue;
            }
            for c in h {
                assert!(
                    !spec_ids.contains(&c.id),
                    "Spectator leaked private card {} from seat {}!",
                    c.id,
                    engine.seats[i]
                );
            }
        }

        // Every seated player sees their own hand, sees dummy_hand iff dummy_exposed,
        // and NEVER sees any other private hand.
        for (idx, seat_id) in engine.seats.iter().enumerate() {
            let view = engine.view_for(Some(seat_id.clone()));
            let mut visible = HashSet::new();
            collect_card_ids(&view.state, &mut visible);
            for (other_idx, other_hand) in engine.hands.iter().enumerate() {
                if other_idx == idx {
                    continue;
                }
                if engine.dummy_exposed && Some(other_idx) == dummy_idx {
                    for c in other_hand {
                        assert!(
                            visible.contains(&c.id),
                            "Seat {seat_id} should see exposed dummy card {}!",
                            c.id
                        );
                    }
                    continue;
                }
                for c in other_hand {
                    assert!(
                        !visible.contains(&c.id),
                        "Seat {seat_id} leaked private card {} from seat {}!",
                        c.id,
                        engine.seats[other_idx]
                    );
                }
            }
        }
    }

    #[test]
    fn visibility_vs_permission_and_reconnect_before_and_after_dummy_exposure() {
        let mut rules = BridgeRules::default();
        rules.seed = Some(42);
        let mut engine = BridgeEngine::new(seats(), rules).unwrap();
        assert_conservation(&engine);
        assert_visibility_invariants(&engine);

        // Auction: North 1S, East Pass, South 4S, West Pass, North Pass, East Pass.
        // North was FIRST on NS to bid Spades -> North = Declarer, South = Dummy, East = Opening Leader!
        for (seat, act) in [
            ("north", json!({"action": "bid", "level": 1, "strain": "spades"})),
            ("east", json!({"action": "pass"})),
            ("south", json!({"action": "bid", "level": 4, "strain": "spades"})),
            ("west", json!({"action": "pass"})),
            ("north", json!({"action": "pass"})),
            ("east", json!({"action": "pass"})),
        ] {
            engine
                .apply_action(seat.into(), Some(engine.version()), act)
                .unwrap();
            assert_conservation(&engine);
            assert_visibility_invariants(&engine);
        }

        assert_eq!(engine.phase, BridgePhase::Play);
        let contract = engine.contract.as_ref().unwrap();
        assert_eq!(contract.declarer, "north");
        assert_eq!(contract.dummy, "south");
        assert!(!engine.dummy_exposed);
        assert_eq!(engine.turn_idx, 1); // East leads

        // BEFORE opening lead: dummy's hand MUST be hidden from declarer, defenders, AND spectator!
        for viewer in [Some("north".into()), Some("east".into()), Some("south".into()), Some("west".into()), None] {
            let v = engine.view_for(viewer);
            assert_eq!(v.state["dummy_exposed"], Value::Bool(false));
            assert!(v.state["dummy_hand"].is_null());
        }
        // Snapshot & restore BEFORE dummy exposure preserves hidden dummy!
        let snap_before_lead = engine.snapshot();
        let restored_before = restore(snap_before_lead).unwrap();
        assert_eq!(
            restored_before.view_for(Some("north".into())).state["dummy_exposed"],
            Value::Bool(false)
        );
        assert!(
            restored_before.view_for(Some("north".into())).state["dummy_hand"].is_null()
        );
        assert!(restored_before.view_for(None).state["dummy_hand"].is_null());

        // East plays opening lead!
        let lead_card = engine.legal_play_card_ids(1)[0];
        let res = engine
            .apply_action(
                "east".into(),
                Some(engine.version()),
                json!({"action": "play_card", "card_id": lead_card}),
            )
            .unwrap();
        assert_eq!(res.event, "opening_lead_dummy_exposed");
        assert!(engine.dummy_exposed);
        assert_eq!(engine.turn_idx, 2); // Dummy's hand (South) is next!
        assert_conservation(&engine);
        assert_visibility_invariants(&engine);

        // AFTER opening lead: ALL 4 seats AND spectator see dummy_hand!
        for viewer in [Some("north".into()), Some("east".into()), Some("south".into()), Some("west".into()), None] {
            let v = engine.view_for(viewer);
            assert_eq!(v.state["dummy_exposed"], Value::Bool(true));
            assert_eq!(v.state["dummy_hand"].as_array().unwrap().len(), 13);
            // Active seat MUST be ONLY Declarer ("north"), NEVER Dummy ("south")!
            assert_eq!(v.active_seats, vec!["north".to_string()]);
        }

        // Snapshot & restore AFTER dummy exposure preserves exposed dummy + declarer permission!
        let snap_after_lead = engine.snapshot();
        let mut restored_after = restore(snap_after_lead).unwrap();
        assert_eq!(
            restored_after.view_for(None).state["dummy_exposed"],
            Value::Bool(true)
        );
        assert_eq!(
            restored_after.view_for(None).state["dummy_hand"]
                .as_array()
                .unwrap()
                .len(),
            13
        );
        assert_eq!(
            restored_after.view_for(Some("south".into())).active_seats,
            vec!["north".to_string()]
        );

        // PERMISSION CHECK: Dummy seat ("south") attempting to play their own exposed card MUST FAIL!
        let dummy_card = engine.legal_play_card_ids(2)[0];
        let snap_unchanged = engine.snapshot();
        let err = engine
            .apply_action(
                "south".into(),
                Some(engine.version()),
                json!({"action": "play_card", "card_id": dummy_card}),
            )
            .unwrap_err();
        assert!(matches!(err, ActionError::NotYourTurn(_)));
        assert_eq!(engine.snapshot(), snap_unchanged);

        // Same rejection on restored engine too!
        let err2 = restored_after
            .apply_action(
                "south".into(),
                Some(restored_after.version()),
                json!({"action": "play_card", "card_id": dummy_card}),
            )
            .unwrap_err();
        assert!(matches!(err2, ActionError::NotYourTurn(_)));

        // Declarer ("north") CAN play Dummy's card!
        engine
            .apply_action(
                "north".into(),
                Some(engine.version()),
                json!({"action": "play_card", "card_id": dummy_card}),
            )
            .unwrap();
        assert_eq!(engine.hands[2].len(), 12);
        assert_eq!(engine.current_trick.len(), 2);
        assert_eq!(engine.current_trick[1].seat, "south");
        assert_eq!(engine.current_trick[1].played_by, "north");
        assert_conservation(&engine);
        assert_visibility_invariants(&engine);
    }

    #[test]
    fn full_thirteen_trick_bridge_hand_and_next_deal_rotation() {
        let mut rules = BridgeRules::default();
        rules.seed = Some(7);
        let mut engine = BridgeEngine::new(seats(), rules).unwrap();

        // North bids 1C, East passes, South bids 1NT, West passes, North bids 3NT, 3 passes.
        // South was first on NS to bid NoTrump -> South = Declarer, North = Dummy, West = Opening Leader!
        for (seat, act) in [
            ("north", json!({"action": "bid", "level": 1, "strain": "clubs"})),
            ("east", json!({"action": "pass"})),
            ("south", json!({"action": "bid", "level": 1, "strain": "notrump"})),
            ("west", json!({"action": "pass"})),
            ("north", json!({"action": "bid", "level": 3, "strain": "notrump"})),
            ("east", json!({"action": "pass"})),
            ("south", json!({"action": "pass"})),
            ("west", json!({"action": "pass"})),
        ] {
            engine
                .apply_action(seat.into(), Some(engine.version()), act)
                .unwrap();
        }

        let contract = engine.contract.as_ref().unwrap();
        assert_eq!(contract.declarer, "south");
        assert_eq!(contract.dummy, "north");
        assert_eq!(contract.label(), "3NT");
        assert_eq!(engine.turn_idx, 3); // West leads

        // Play all 13 tricks (52 card plays), always letting controlling_seat act!
        let mut plays = 0usize;
        while engine.phase == BridgePhase::Play {
            let hand_idx = engine.turn_idx;
            let controller_idx = engine.controlling_seat_idx(hand_idx);
            let actor = engine.seats[controller_idx].clone();
            let card_id = engine.legal_play_card_ids(hand_idx)[0];
            engine
                .apply_action(
                    actor,
                    Some(engine.version()),
                    json!({"action": "play_card", "card_id": card_id}),
                )
                .unwrap();
            plays += 1;
            assert_conservation(&engine);
            assert_visibility_invariants(&engine);
        }
        assert_eq!(plays, 52);
        assert_eq!(engine.phase, BridgePhase::HandSummary);
        assert_eq!(engine.ns_tricks + engine.ew_tricks, 13);

        let bd = engine.last_breakdown.as_ref().unwrap();
        assert!(!bd.passed_out);
        assert_eq!(bd.declarer_tricks + bd.defender_tricks, 13);
        assert_eq!(engine.scores["NS"] + engine.scores["EW"], bd.ns_delta + bd.ew_delta);

        // Next hand rotates dealer to East (1) and sets NS vulnerable (Deal 2 in Chicago).
        engine
            .apply_action("north".into(), Some(engine.version()), json!({"action": "next_hand"}))
            .unwrap();
        assert_eq!(engine.deal_number, 2);
        assert_eq!(engine.dealer_idx, 1);
        assert_eq!(engine.turn_idx, 1);
        assert!(engine.vulnerability.ns);
        assert!(!engine.vulnerability.ew);
        assert!(!engine.dummy_exposed);
        assert_conservation(&engine);
    }

    #[test]
    fn scoring_made_game_doubled_undertrick_small_slam_and_rubber() {
        let mut r = RubberTrack::default();

        // 1. Made Game: 4S non-vul making 4 (10 tricks) -> 120 + 300 = 420.
        let c_game = Contract {
            level: 4,
            strain: Strain::Spades,
            doubling: Doubling::None,
            declarer: "north".into(),
            declarer_idx: 0,
            dummy: "south".into(),
            dummy_idx: 2,
            declaring_side: Partnership::Ns,
            vulnerable: false,
        };
        let (ts, ot, ut, gb, psb, sb, ib, rb, made, ov, un) =
            calculate_contract_score(&c_game, 10, BridgeScoringMode::Chicago, &mut r);
        assert!(made);
        assert_eq!((ts, ot, ut, gb, psb, sb, ib, rb, ov, un), (120, 0, 0, 300, 0, 0, 0, 0, 0, 0));

        // 2. Doubled undertricks: 4H doubled down 3 non-vul -> 500; vul -> 800; redoubled vul down 2 -> 1000.
        let c_dbl_nv = Contract {
            level: 4,
            strain: Strain::Hearts,
            doubling: Doubling::Doubled,
            declarer: "east".into(),
            declarer_idx: 1,
            dummy: "west".into(),
            dummy_idx: 3,
            declaring_side: Partnership::Ew,
            vulnerable: false,
        };
        let (_, _, ut_nv, _, _, _, _, _, made_nv, _, un_nv) =
            calculate_contract_score(&c_dbl_nv, 7, BridgeScoringMode::Chicago, &mut r);
        assert!(!made_nv);
        assert_eq!((un_nv, ut_nv), (3, 500));

        let mut c_dbl_v = c_dbl_nv.clone();
        c_dbl_v.vulnerable = true;
        let (_, _, ut_v, _, _, _, _, _, _, _, un_v) =
            calculate_contract_score(&c_dbl_v, 7, BridgeScoringMode::Chicago, &mut r);
        assert_eq!((un_v, ut_v), (3, 800));

        let mut c_rdbl_v = c_dbl_v.clone();
        c_rdbl_v.doubling = Doubling::Redoubled;
        let (_, _, ut_rv, _, _, _, _, _, _, _, un_rv) =
            calculate_contract_score(&c_rdbl_v, 8, BridgeScoringMode::Chicago, &mut r);
        assert_eq!((un_rv, ut_rv), (2, 1000));

        // 3. Small Slam: 6H vul making 6 (12 tricks) -> 180 + 500 game + 750 slam = 1430.
        let c_slam = Contract {
            level: 6,
            strain: Strain::Hearts,
            doubling: Doubling::None,
            declarer: "north".into(),
            declarer_idx: 0,
            dummy: "south".into(),
            dummy_idx: 2,
            declaring_side: Partnership::Ns,
            vulnerable: true,
        };
        let (ts, ot, _, gb, _, sb, _, _, made, _, _) =
            calculate_contract_score(&c_slam, 12, BridgeScoringMode::Chicago, &mut r);
        assert!(made);
        assert_eq!(ts + ot + gb + sb, 1430);

        // 4. Rubber Bridge: two part-scores make game 1, then 3NT makes game 2 -> +700 rubber bonus!
        let mut rub = RubberTrack::default();
        let c_2s = Contract {
            level: 2,
            strain: Strain::Spades,
            doubling: Doubling::None,
            declarer: "north".into(),
            declarer_idx: 0,
            dummy: "south".into(),
            dummy_idx: 2,
            declaring_side: Partnership::Ns,
            vulnerable: false,
        };
        // 2S making 2 = 60 below the line (not game yet)
        let (ts1, _, _, _, _, _, _, rb1, _, _, _) =
            calculate_contract_score(&c_2s, 8, BridgeScoringMode::Rubber, &mut rub);
        assert_eq!((ts1, rb1, rub.ns_part_score, rub.ns_games), (60, 0, 60, 0));
        // Second 2S making 2 = +60 -> 120 >= 100 -> Game 1 won, part-score resets!
        let (ts2, _, _, _, _, _, _, rb2, _, _, _) =
            calculate_contract_score(&c_2s, 8, BridgeScoringMode::Rubber, &mut rub);
        assert_eq!((ts2, rb2, rub.ns_part_score, rub.ns_games), (60, 0, 0, 1));
        // 3NT making 3 = 100 -> Game 2 won while EW has 0 games -> +700 rubber bonus!
        let c_3nt = Contract {
            level: 3,
            strain: Strain::NoTrump,
            doubling: Doubling::None,
            declarer: "north".into(),
            declarer_idx: 0,
            dummy: "south".into(),
            dummy_idx: 2,
            declaring_side: Partnership::Ns,
            vulnerable: true,
        };
        let (ts3, _, _, _, _, _, _, rb3, _, _, _) =
            calculate_contract_score(&c_3nt, 9, BridgeScoringMode::Rubber, &mut rub);
        assert_eq!((ts3, rb3, rub.ns_rubbers, rub.ns_games), (100, 700, 1, 0));
    }

    #[test]
    fn passed_out_hand_and_claim_agreement_and_undo() {
        // 1. Passed-out hand!
        let mut rules = BridgeRules::default();
        assert!(!rules.allow_undo_agreement);
        rules.allow_undo_agreement = true;
        rules.seed = Some(55);
        let mut engine = BridgeEngine::new(seats(), rules).unwrap();
        for s in ["north", "east", "south", "west"] {
            let r = engine
                .apply_action(s.into(), Some(engine.version()), json!({"action": "pass"}))
                .unwrap();
            if s == "west" {
                assert_eq!(r.event, "passed_out");
            }
        }
        assert_eq!(engine.phase, BridgePhase::HandSummary);
        assert!(engine.last_breakdown.as_ref().unwrap().passed_out);
        assert_eq!(engine.scores["NS"], 0);
        assert_eq!(engine.scores["EW"], 0);
        assert_conservation(&engine);

        // Start Deal 2 -> test Double, Redouble, Opening Lead Undo, and Claim Agreement!
        engine
            .apply_action("north".into(), Some(engine.version()), json!({"action": "next_hand"}))
            .unwrap();
        assert_eq!(engine.dealer_idx, 1); // East deals

        for (seat, act) in [
            ("east", json!({"action": "bid", "level": 3, "strain": "hearts"})),
            ("south", json!({"action": "double"})),
            ("west", json!({"action": "redouble"})),
            ("north", json!({"action": "pass"})),
            ("east", json!({"action": "pass"})),
            ("south", json!({"action": "pass"})),
        ] {
            engine
                .apply_action(seat.into(), Some(engine.version()), act)
                .unwrap();
        }
        assert_eq!(engine.contract.as_ref().unwrap().label(), "3♥XX");
        assert_eq!(engine.contract.as_ref().unwrap().declarer, "east");
        assert_eq!(engine.turn_idx, 2); // South leads

        // South makes opening lead -> dummy exposed!
        let lead = engine.legal_play_card_ids(2)[0];
        engine
            .apply_action(
                "south".into(),
                Some(engine.version()),
                json!({"action": "play_card", "card_id": lead}),
            )
            .unwrap();
        assert!(engine.dummy_exposed);

        // Agreed Undo right across the opening lead!
        engine
            .apply_action(
                "south".into(),
                Some(engine.version()),
                json!({"action": "propose_undo", "reason": "wrong lead"}),
            )
            .unwrap();
        for voter in ["north", "west"] {
            let wait = engine
                .apply_action(voter.into(), Some(engine.version()), json!({"action": "approve_undo"}))
                .unwrap();
            assert_eq!(wait.event, "undo_approved_waiting");
            assert!(engine.dummy_exposed);
        }
        let u = engine
            .apply_action("east".into(), Some(engine.version()), json!({"action": "approve_undo"}))
            .unwrap();
        assert_eq!(u.event, "undone");
        assert!(!engine.dummy_exposed);
        assert!(engine.current_trick.is_empty());
        assert_conservation(&engine);

        // South leads again -> dummy exposed -> East claims 9 of remaining 13 tricks -> South & North accept!
        let lead2 = engine.legal_play_card_ids(2)[0];
        engine
            .apply_action(
                "south".into(),
                Some(engine.version()),
                json!({"action": "play_card", "card_id": lead2}),
            )
            .unwrap();
        assert!(engine.dummy_exposed);

        // Dummy ("west") cannot claim!
        let err = engine
            .apply_action(
                "west".into(),
                Some(engine.version()),
                json!({"action": "propose_claim", "tricks": 9}),
            )
            .unwrap_err();
        assert!(matches!(err, ActionError::Unauthorized(_)));

        // Declarer ("east") claims 9 of remaining 13 tricks (making 3♥XX!).
        engine
            .apply_action(
                "east".into(),
                Some(engine.version()),
                json!({"action": "propose_claim", "tricks": 9, "note": "high trumps"}),
            )
            .unwrap();
        let a1 = engine
            .apply_action("south".into(), Some(engine.version()), json!({"action": "accept_claim"}))
            .unwrap();
        assert_eq!(a1.event, "claim_accepted_waiting");
        let a2 = engine
            .apply_action("north".into(), Some(engine.version()), json!({"action": "accept_claim"}))
            .unwrap();
        assert_eq!(a2.event, "claim_accepted_hand_scored");
        assert_eq!(engine.phase, BridgePhase::HandSummary);
        assert_conservation(&engine);

        let bd = engine.last_breakdown.as_ref().unwrap();
        assert!(bd.claimed);
        assert!(bd.made);
        assert_eq!(bd.declarer_tricks, 9);
        // 3♥XX non-vul (Deal 2: NS vul, EW non-vul): 90*4 = 360 trick score + 300 game + 100 insult = 760!
        assert_eq!(bd.contract_trick_score, 360);
        assert_eq!(bd.game_bonus, 300);
        assert_eq!(bd.insult_bonus, 100);
        assert_eq!(bd.ew_delta, 760);
    }

    #[test]
    fn bad_actions_rejected_atomically() {
        let mut rules = BridgeRules::default();
        rules.seed = Some(13);
        let mut engine = BridgeEngine::new(seats(), rules).unwrap();
        let snap = engine.snapshot();

        // Stale version
        assert!(matches!(
            engine.apply_action("north".into(), Some(99), json!({"action": "pass"})),
            Err(ActionError::StaleVersion(_))
        ));
        assert_eq!(engine.snapshot(), snap);

        // Spectator
        assert!(matches!(
            engine.apply_action("kibitzer".into(), Some(engine.version()), json!({"action": "pass"})),
            Err(ActionError::Unauthorized(_))
        ));
        assert_eq!(engine.snapshot(), snap);

        // Double with no bid
        assert!(matches!(
            engine.apply_action("north".into(), Some(engine.version()), json!({"action": "double"})),
            Err(ActionError::IllegalMove(_))
        ));
        assert_eq!(engine.snapshot(), snap);

        // Bid 2H, then East cannot bid lower (2C)
        engine
            .apply_action(
                "north".into(),
                Some(engine.version()),
                json!({"action": "bid", "level": 2, "strain": "hearts"}),
            )
            .unwrap();
        let snap2 = engine.snapshot();
        assert!(matches!(
            engine.apply_action(
                "east".into(),
                Some(engine.version()),
                json!({"action": "bid", "level": 2, "strain": "clubs"})
            ),
            Err(ActionError::IllegalMove(_))
        ));
        assert_eq!(engine.snapshot(), snap2);
    }

    #[test]
    fn illegal_follow_suit_dummy_leads_after_winning_trick_and_claim_reject() {
        let mut rules = BridgeRules::default();
        rules.seed = Some(99);
        let mut engine = BridgeEngine::new(seats(), rules).unwrap();

        // North bids 2S -> North declarer, South dummy, East leads.
        for (seat, act) in [
            ("north", json!({"action": "bid", "level": 2, "strain": "spades"})),
            ("east", json!({"action": "pass"})),
            ("south", json!({"action": "pass"})),
            ("west", json!({"action": "pass"})),
        ] {
            engine
                .apply_action(seat.into(), Some(engine.version()), act)
                .unwrap();
        }

        // Play trick 1 opening lead -> dummy exposed.
        let lead_id = engine.legal_play_card_ids(1)[0];
        engine
            .apply_action(
                "east".into(),
                Some(engine.version()),
                json!({"action": "play_card", "card_id": lead_id}),
            )
            .unwrap();
        assert!(engine.dummy_exposed);

        // Test claim proposal -> play blocked while pending -> opponent rejects -> play resumes!
        engine
            .apply_action(
                "north".into(),
                Some(engine.version()),
                json!({"action": "propose_claim", "tricks": 10}),
            )
            .unwrap();
        let dummy_legal = engine.legal_play_card_ids(2)[0];
        assert!(matches!(
            engine.apply_action(
                "north".into(),
                Some(engine.version()),
                json!({"action": "play_card", "card_id": dummy_legal})
            ),
            Err(ActionError::IllegalMove(_))
        ));
        engine
            .apply_action("west".into(), Some(engine.version()), json!({"action": "reject_claim"}))
            .unwrap();
        assert!(engine.pending_claim.is_none());

        // Play through the whole hand testing illegal follow-suit AND verifying that whenever
        // Dummy wins a trick, Declarer leads from Dummy's hand while Dummy is rejected!
        let mut tested_illegal_follow = false;
        let mut tested_dummy_lead = false;

        while engine.phase == BridgePhase::Play {
            let hand_idx = engine.turn_idx;
            let controller_idx = engine.controlling_seat_idx(hand_idx);
            let legal = engine.legal_play_card_ids(hand_idx);

            // When it is Dummy's turn (either leading or following), Dummy seat MUST be rejected!
            if hand_idx == 2 {
                if engine.current_trick.is_empty() {
                    tested_dummy_lead = true;
                }
                let snap = engine.snapshot();
                assert!(matches!(
                    engine.apply_action(
                        "south".into(),
                        Some(engine.version()),
                        json!({"action": "play_card", "card_id": legal[0]})
                    ),
                    Err(ActionError::NotYourTurn(_))
                ));
                assert_eq!(engine.snapshot(), snap);
            }

            // Test illegal follow-suit when the active hand has off-suit cards available.
            if !tested_illegal_follow && !engine.current_trick.is_empty() {
                if let Some(illegal_id) = engine.hands[hand_idx]
                    .iter()
                    .find(|c| !legal.contains(&c.id))
                    .map(|c| c.id)
                {
                    let snap = engine.snapshot();
                    let err = engine
                        .apply_action(
                            engine.seats[controller_idx].clone(),
                            Some(engine.version()),
                            json!({"action": "play_card", "card_id": illegal_id}),
                        )
                        .unwrap_err();
                    assert!(matches!(err, ActionError::IllegalMove(_)));
                    assert_eq!(engine.snapshot(), snap);
                    tested_illegal_follow = true;
                }
            }

            let actor = engine.seats[controller_idx].clone();
            // Let dummy play high and others play low so dummy definitely wins tricks and leads via declarer.
            let chosen = if hand_idx == 2 {
                legal[0]
            } else {
                *legal.last().unwrap()
            };
            engine
                .apply_action(
                    actor,
                    Some(engine.version()),
                    json!({"action": "play_card", "card_id": chosen}),
                )
                .unwrap();
            assert_conservation(&engine);
            assert_visibility_invariants(&engine);
        }

        assert!(tested_illegal_follow, "expected to test illegal follow-suit");
        assert!(tested_dummy_lead, "expected dummy to win at least one trick and lead via declarer");
    }

    #[test]
    fn rubber_bridge_multi_deal_and_chicago_four_deal_cycle_and_ten_seed_invariants() {
        // Verify public API default_rules() -> create() -> restore().
        let dr = default_rules();
        let boxed = create(seats(), dr).unwrap();
        assert_eq!(boxed.kind(), GameKind::Bridge);
        let restored = restore(boxed.snapshot()).unwrap();
        assert_eq!(restored.version(), boxed.version());

        // 1. Multi-deal Rubber Bridge: NS wins part-score 2S (+60), then 2S (+60 -> Game 1, NS becomes vul!),
        // then 4S (+120 -> Game 2 -> +700 Rubber bonus, fresh rubber non-vul!).
        let mut rub_rules = BridgeRules::default();
        rub_rules.scoring_mode = BridgeScoringMode::Rubber;
        rub_rules.seed = Some(303);
        let mut rub = BridgeEngine::new(seats(), rub_rules).unwrap();

        let play_and_claim = |e: &mut BridgeEngine, bid_level: u8, bid_strain: &str, claim_tricks: u8| {
            // Advance to north to bid (dealer rotates each hand).
            while e.turn_idx != 0 {
                let s = e.seats[e.turn_idx].clone();
                e.apply_action(s, Some(e.version()), json!({"action": "pass"}))
                    .unwrap();
            }
            e.apply_action(
                "north".into(),
                Some(e.version()),
                json!({"action": "bid", "level": bid_level, "strain": bid_strain}),
            )
            .unwrap();
            for s in ["east", "south", "west"] {
                e.apply_action(s.into(), Some(e.version()), json!({"action": "pass"}))
                    .unwrap();
            }
            let lead = e.legal_play_card_ids(1)[0];
            e.apply_action(
                "east".into(),
                Some(e.version()),
                json!({"action": "play_card", "card_id": lead}),
            )
            .unwrap();
            e.apply_action(
                "north".into(),
                Some(e.version()),
                json!({"action": "propose_claim", "tricks": claim_tricks}),
            )
            .unwrap();
            e.apply_action("east".into(), Some(e.version()), json!({"action": "accept_claim"}))
                .unwrap();
            e.apply_action("west".into(), Some(e.version()), json!({"action": "accept_claim"}))
                .unwrap();
            assert_conservation(e);
        };

        // Deal 1: 2S making 8 (60 below)
        assert!(!rub.vulnerability.ns && !rub.vulnerability.ew);
        play_and_claim(&mut rub, 2, "spades", 8);
        assert_eq!(rub.scores["NS"], 60);
        assert_eq!(rub.rubber.ns_part_score, 60);
        assert_eq!(rub.rubber.ns_games, 0);

        // Deal 2: 2S making 8 (+60 -> 120 >= 100 -> Game 1 won! NS vulnerable on Deal 3!)
        rub.apply_action("north".into(), Some(rub.version()), json!({"action": "next_hand"}))
            .unwrap();
        play_and_claim(&mut rub, 2, "spades", 8);
        assert_eq!(rub.scores["NS"], 120);
        assert_eq!(rub.rubber.ns_games, 1);

        // Deal 3: NS is vulnerable! Bid 4S making 10 (+120 below + 700 rubber bonus = +820!)
        rub.apply_action("north".into(), Some(rub.version()), json!({"action": "next_hand"}))
            .unwrap();
        assert!(rub.vulnerability.ns);
        assert!(!rub.vulnerability.ew);
        play_and_claim(&mut rub, 4, "spades", 10);
        let bd3 = rub.last_breakdown.as_ref().unwrap();
        assert_eq!(bd3.rubber_bonus, 700);
        assert_eq!(bd3.ns_delta, 820);
        assert_eq!(rub.scores["NS"], 940);
        assert_eq!(rub.rubber.ns_rubbers, 1);

        // Deal 4: fresh rubber -> neither side vulnerable!
        rub.apply_action("north".into(), Some(rub.version()), json!({"action": "next_hand"}))
            .unwrap();
        assert!(!rub.vulnerability.ns && !rub.vulnerability.ew);

        // 2. Chicago 4-deal vulnerability cycle + deals_per_match completion!
        let mut chi_rules = BridgeRules::default();
        chi_rules.deals_per_match = Some(4);
        chi_rules.seed = Some(404);
        let mut chi = BridgeEngine::new(seats(), chi_rules).unwrap();
        let expected_vuls = [
            (false, false),
            (true, false),
            (false, true),
            (true, true),
        ];
        for (i, (ns_v, ew_v)) in expected_vuls.into_iter().enumerate() {
            assert_eq!((chi.vulnerability.ns, chi.vulnerability.ew), (ns_v, ew_v));
            for _ in 0..4 {
                let s = chi.seats[chi.turn_idx].clone();
                chi.apply_action(s, Some(chi.version()), json!({"action": "pass"}))
                    .unwrap();
            }
            if i < 3 {
                assert!(!chi.is_finished());
                chi.apply_action("north".into(), Some(chi.version()), json!({"action": "next_hand"}))
                    .unwrap();
            } else {
                assert!(chi.is_finished());
                assert!(matches!(
                    chi.apply_action("north".into(), Some(chi.version()), json!({"action": "next_hand"})),
                    Err(ActionError::GameOver(_))
                ));
            }
        }

        // 3. 10-seed full 13-trick stress test verifying conservation + visibility/permission on every card!
        for seed in 1..=10u64 {
            let mut rules = BridgeRules::default();
            rules.seed = Some(seed);
            let mut e = BridgeEngine::new(seats(), rules).unwrap();
            let strain = Strain::ALL[(seed as usize) % 5];
            e.apply_action(
                "north".into(),
                Some(e.version()),
                json!({"action": "bid", "level": 3, "strain": strain}),
            )
            .unwrap();
            for s in ["east", "south", "west"] {
                e.apply_action(s.into(), Some(e.version()), json!({"action": "pass"}))
                    .unwrap();
            }
            while e.phase == BridgePhase::Play {
                let h_idx = e.turn_idx;
                let ctrl = e.controlling_seat_idx(h_idx);
                let cid = e.legal_play_card_ids(h_idx)[0];
                e.apply_action(
                    e.seats[ctrl].clone(),
                    Some(e.version()),
                    json!({"action": "play_card", "card_id": cid}),
                )
                .unwrap();
                assert_conservation(&e);
                assert_visibility_invariants(&e);
            }
            assert_eq!(e.ns_tricks + e.ew_tricks, 13);
        }
    }
}
