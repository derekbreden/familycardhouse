//! Pitch discard/exchange phase and 4P/6P team kitty exhaustion & pass-back.

use fch_core::{ActionError, Card, CardId, Rank, SeatId, Suit};
use serde::{Deserialize, Serialize};

use super::{CalledPartnerSpec, PitchEngine, PitchPhase, is_trump};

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

impl PitchEngine {
    pub(super) fn ensure_exchange_vectors(&mut self) {
        let n = self.seats.len();
        if self.seat_exchange.len() != n {
            self.seat_exchange = vec![SeatExchangeSummary::default(); n];
        }
        if self.private_exchange.len() != n {
            self.private_exchange = vec![PrivateSeatExchange::default(); n];
        }
    }

    fn ensure_kitty_turn(&self, seat_idx: usize) -> Result<(), ActionError> {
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
        Ok(())
    }

    pub(super) fn handle_choose_trump(
        &mut self,
        seat_idx: usize,
        seat: &SeatId,
        suit: Suit,
        call_partner_rank: Option<String>,
    ) -> Result<String, ActionError> {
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
        let play_as_dealt = self.play_as_dealt();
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
                Ok(self.give_kitty_to(seat_idx, "trump_chosen_kitty"))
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
                Ok(self.enter_play_or_score("trump_chosen_ready"))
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
                Ok(self.enter_play_or_score("trump_chosen_ready"))
            } else {
                self.phase = PitchPhase::Exchange;
                self.turn_idx = seat_idx;
                Ok("trump_chosen".to_string())
            }
        }
    }

    pub(super) fn handle_kitty_draw(
        &mut self,
        seat_idx: usize,
        seat: &SeatId,
    ) -> Result<String, ActionError> {
        self.ensure_kitty_turn(seat_idx)?;
        if self.stock.is_empty() {
            return Err(ActionError::IllegalMove(
                "The kitty is already empty.".into(),
            ));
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
            Ok(self.finish_kitty())
        } else {
            self.rebuild_seat_exchange_summaries();
            Ok(if kept_trump {
                "kitty_drew_trump".to_string()
            } else {
                "kitty_drew_offsuit".to_string()
            })
        }
    }

    pub(super) fn handle_kitty_pass(
        &mut self,
        seat_idx: usize,
        seat: &SeatId,
        to: Option<SeatId>,
    ) -> Result<String, ActionError> {
        self.ensure_kitty_turn(seat_idx)?;
        if self.stock.is_empty() {
            return Err(ActionError::IllegalMove(
                "The kitty is already empty.".into(),
            ));
        }

        let teammates = self.teammate_indices_clockwise(seat_idx);
        let partner_idx = match to {
            Some(target_seat) => {
                let idx = self.seat_index(&target_seat).ok_or_else(|| {
                    ActionError::IllegalMove(format!("Seat '{target_seat}' is not at this table."))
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

        Ok(self.give_kitty_to(partner_idx, "kitty_passed"))
    }

    pub(super) fn handle_kitty_done(
        &mut self,
        seat_idx: usize,
        seat: &SeatId,
    ) -> Result<String, ActionError> {
        self.ensure_kitty_turn(seat_idx)?;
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
        Ok(self.finish_kitty())
    }

    pub(super) fn handle_discard(
        &mut self,
        seat_idx: usize,
        card_ids: Vec<CardId>,
    ) -> Result<String, ActionError> {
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
        private.drawn_trumps = private
            .kitty_cards
            .iter()
            .copied()
            .filter(|c| is_trump(c, trump, mode))
            .collect();
        private.drawn_card_ids = private.drawn_trumps.iter().map(|c| c.id).collect();
        let summary = &mut self.seat_exchange[seat_idx];
        let retained = self.hands[seat_idx]
            .iter()
            .filter(|c| holds_offsuits || is_trump(c, trump, mode));
        summary.kept_initial = retained
            .clone()
            .filter(|c| !private.kitty_cards.contains(c))
            .count();
        summary.discarded_offsuit = card_ids.len();
        summary.drew_from_kitty = retained
            .filter(|c| private.kitty_cards.contains(c))
            .count();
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
            Ok(self.enter_play_or_score("exchange_complete"))
        } else {
            Ok("discarded".to_string())
        }
    }

    fn discard_initial_offsuits(&mut self, seat_idx: usize) -> (usize, usize) {
        let trump = self.trump.expect("trump set before discard");
        let mode = self.rules.points_mode;
        let hand = &self.hands[seat_idx];
        let mut off: Vec<_> = hand
            .iter()
            .copied()
            .filter(|c| !is_trump(c, trump, mode))
            .collect();
        if self.holds_offsuits() {
            // In the five-seat pickup the bidder takes the whole kitty. Count
            // replacements before choosing which of the original nine stay.
            let drawn = if self.high_bidder == Some(seat_idx) {
                self.stock
                    .iter()
                    .filter(|c| is_trump(c, trump, mode))
                    .count()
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

    pub(super) fn rebuild_seat_exchange_summaries(&mut self) {
        self.ensure_exchange_vectors();
        let mut parts: Vec<Vec<String>> = vec![Vec::new(); self.seats.len()];
        let mut passed_once: Vec<bool> = vec![false; self.seats.len()];

        for ev in &self.exchange_log {
            match ev {
                ExchangeEvent::KeptInitial {
                    seat,
                    kept: InitialKeep::Cards(count) | InitialKeep::Trumps(count),
                    ..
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
}
