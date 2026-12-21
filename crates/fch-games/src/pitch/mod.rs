//! Authoritative Pitch game engine.
//!
//! Flagship default: Five-handed 13-point 54-card Pitch (9 dealt, 9 stock, 6 kept,
//! hidden called partner revealed when played, optional cut ritual, agreed rewind).
//! Configurable via `PitchRules` for 4/5/6 players and 13-point, 10-point, or
//! classic 3/4-point family house rules.

mod cards;
mod kitty;
mod rules;
mod scoring;
mod view;

#[cfg(test)]
mod tests;

use std::collections::{BTreeMap, HashSet};

use fch_core::{
    ActionError, ActionResult, Card, CardId, GameEngine, GameKind, SeatId, SeatView, Suit,
};
use serde::{Deserialize, Serialize};
use serde_json::Value;

pub use cards::{
    effective_suit, is_point_trump_card, is_trump, trump_strength, trump_strength_with_rules,
};
pub use kitty::{
    ExchangeEvent, InitialKeep, PrivateKittyFlip, PrivateSeatExchange, SeatExchangeSummary,
};
pub use rules::{CalledPartnerSpec, PitchRules, PointsMode, SixPlayerTeams, default_rules};
pub use scoring::{CompletedTrick, HandLedger, PointAward, TrickPlay};

use cards::{PlayChoices, fresh_seed, shuffle_cards, splitmix64_next};
use scoring::HandReveals;

const MAX_REWIND_DEPTH: usize = 32;
const MAX_CHATTER: usize = 40;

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

impl PitchEngine {
    pub fn new(seats: Vec<SeatId>, rules: PitchRules) -> Result<Self, ActionError> {
        rules.validate(&seats)?;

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

    fn handle_propose_rewind(
        &mut self,
        seat: &SeatId,
        reason: Option<String>,
    ) -> Result<String, ActionError> {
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
        Ok("rewind_proposed".to_string())
    }

    fn handle_reject_rewind(&mut self, seat: &SeatId) -> Result<String, ActionError> {
        if self.pending_rewind.is_none() {
            return Err(ActionError::IllegalMove(
                "No pending rewind proposal to reject.".into(),
            ));
        }
        self.pending_rewind = None;
        self.push_chatter(format!("{seat} declined the rewind proposal."));
        Ok("rewind_rejected".to_string())
    }

    fn handle_approve_rewind(&mut self, seat: &SeatId) -> Result<String, ActionError> {
        let prop = self.pending_rewind.as_ref().ok_or_else(|| {
            ActionError::IllegalMove("No pending rewind proposal to approve.".into())
        })?;
        if prop.approvals.contains(seat) {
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
            let cp = self
                .rewind_stack
                .pop()
                .ok_or_else(|| ActionError::IllegalMove("Rewind stack is empty.".into()))?;
            self.restore_checkpoint(cp);
            self.pending_rewind = None;
            self.push_chatter("Table agreed to rewind the last play.");
            Ok("rewound".to_string())
        } else {
            if let Some(p) = self.pending_rewind.as_mut() {
                p.approvals = approvals;
            }
            self.push_chatter(format!("{seat} approved the rewind proposal."));
            Ok("rewind_approved_waiting".to_string())
        }
    }

    fn handle_cut(
        &mut self,
        seat_idx: usize,
        seat: &SeatId,
        top_half_toward_dealer: bool,
        cut_index: Option<usize>,
    ) -> Result<String, ActionError> {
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
        Ok("deck_cut_and_dealt".to_string())
    }

    fn handle_decline_cut(&mut self, seat_idx: usize, seat: &SeatId) -> Result<String, ActionError> {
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
        Ok("cut_declined_and_dealt".to_string())
    }

    fn handle_bid(
        &mut self,
        seat_idx: usize,
        seat: &SeatId,
        amount: u8,
    ) -> Result<String, ActionError> {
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
        Ok(format!("bid_{amount}"))
    }

    fn handle_moon(&mut self, seat_idx: usize, seat: &SeatId) -> Result<String, ActionError> {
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
        Ok("bid_moon".to_string())
    }

    fn handle_pass(&mut self, seat_idx: usize, seat: &SeatId) -> Result<String, ActionError> {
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
        if self.rules.stick_dealer && seat_idx == self.dealer_idx && self.high_bidder.is_none() {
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
        Ok(if redealt {
            "all_passed_redealt".to_string()
        } else {
            "passed".to_string()
        })
    }

    fn handle_play_card(
        &mut self,
        seat_idx: usize,
        seat: &SeatId,
        card_id: CardId,
    ) -> Result<String, ActionError> {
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

        self.reveal_called_partner_if_matched(seat_idx, seat, card);

        self.current_trick.push(TrickPlay {
            seat: seat.clone(),
            card,
            burned_cards: burns,
        });

        Ok(self.advance_play(seat_idx, "card_played"))
    }

    fn reveal_called_partner_if_matched(&mut self, seat_idx: usize, seat: &SeatId, card: Card) {
        if self.partner_revealed {
            return;
        }
        if self.called_partner_spec == Some(CalledPartnerSpec::Joker) && card.joker().is_some() {
            if Some(seat_idx) == self.high_bidder {
                if self.going_alone {
                    self.partner_revealed = true;
                    self.push_chatter(format!("{seat} played a Joker — playing alone!"));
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

    fn handle_next_hand(&mut self) -> Result<String, ActionError> {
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
        Ok("next_hand_started".to_string())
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
        self.scoring_standings()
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
            PitchAction::ProposeRewind { reason } => self.handle_propose_rewind(&seat, reason)?,
            PitchAction::RejectRewind => self.handle_reject_rewind(&seat)?,
            PitchAction::ApproveRewind => self.handle_approve_rewind(&seat)?,
            PitchAction::Cut {
                top_half_toward_dealer,
                cut_index,
            } => self.handle_cut(seat_idx, &seat, top_half_toward_dealer, cut_index)?,
            PitchAction::Decline => self.handle_decline_cut(seat_idx, &seat)?,
            PitchAction::Bid { amount } => self.handle_bid(seat_idx, &seat, amount)?,
            PitchAction::Moon => self.handle_moon(seat_idx, &seat)?,
            PitchAction::Pass => self.handle_pass(seat_idx, &seat)?,
            PitchAction::ChooseTrump {
                suit,
                call_partner_rank,
            } => self.handle_choose_trump(seat_idx, &seat, suit, call_partner_rank)?,
            PitchAction::KittyDraw => self.handle_kitty_draw(seat_idx, &seat)?,
            PitchAction::KittyPass { to } => self.handle_kitty_pass(seat_idx, &seat, to)?,
            PitchAction::KittyDone => self.handle_kitty_done(seat_idx, &seat)?,
            PitchAction::Discard { card_ids } => self.handle_discard(seat_idx, card_ids)?,
            PitchAction::ShowOffCard { card_id } => self.handle_show_off_card(seat_idx, card_id)?,
            PitchAction::AnnounceOut => self.handle_announce_out(seat_idx, &seat)?,
            PitchAction::PlayCard { card_id } => self.handle_play_card(seat_idx, &seat, card_id)?,
            PitchAction::NextHand => self.handle_next_hand()?,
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
        self.build_view(seat)
    }

    fn snapshot(&self) -> Value {
        serde_json::to_value(self).expect("PitchEngine serialization cannot fail")
    }
}
