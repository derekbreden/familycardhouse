//! Pitch seat projection, legal action generation, summary prose, and private state redaction.

use std::collections::BTreeMap;

use fch_core::{Card, CardId, GameKind, SeatId, SeatView, Suit};
use serde::Serialize;
use serde_json::{Value, json};

use super::cards::PlayChoices;
use super::{
    PitchEngine, PitchPhase, PitchRules, PrivateSeatExchange, SeatExchangeSummary, SixPlayerTeams,
};

#[derive(Serialize)]
struct PrivateExchangeView<'a> {
    #[serde(flatten)]
    exchange: &'a PrivateSeatExchange,
    set_aside_card_ids: Vec<CardId>,
}

impl PitchEngine {
    pub(super) fn active_seat_indices(&self) -> Vec<usize> {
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
                self.hand_number, self.seats[self.turn_idx]
            ),
            PitchPhase::Auction => format!(
                "Hand {}: Auction — {} to bid or pass.",
                self.hand_number, self.seats[self.turn_idx]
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

    pub(super) fn build_view(&self, seat: Option<SeatId>) -> SeatView {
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
                    && !self
                        .stock
                        .iter()
                        .any(|c| Some(c.id) == self.called_partner_card_id)));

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
            self.hands[self.turn_idx]
                .iter()
                .find(|card| card.id == id)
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
}
