//! Pitch trick resolution, out-declaration & lay-down count, 4/10/13-pt scoring, and victory check.

use std::collections::BTreeMap;

use fch_core::cards::CardFace;
use fch_core::{ActionError, Card, CardId, JokerKind, Rank, SeatId, Suit};
use serde::{Deserialize, Serialize};

use super::cards::game_pip_points;
use super::{
    PitchEngine, PitchPhase, PointsMode, effective_suit, is_trump, trump_strength_with_rules,
};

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
pub(super) struct OpenHand {
    pub(super) seat: SeatId,
    pub(super) cards: Vec<Card>,
}

/// The offered ace is still held, so this reference never enters a trick or the count.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub(super) struct HandReveals {
    pub(super) showing_off: Option<CardId>,
    pub(super) out_hands: Vec<OpenHand>,
    pub(super) laid_hands: Vec<OpenHand>,
}

fn build_point_award(
    category: &str,
    label: &str,
    points: i32,
    entry: Option<(&SeatId, &SeatId, Card)>,
    is_bidding_seat: &dyn Fn(&str) -> bool,
) -> PointAward {
    match entry {
        Some((pb, recipient, card)) => PointAward {
            category: category.into(),
            label: label.into(),
            points,
            card: Some(card),
            played_by: Some(pb.clone()),
            won_by: Some(recipient.clone()),
            team: Some(if is_bidding_seat(recipient) {
                "bidding".into()
            } else {
                "defending".into()
            }),
        },
        None => PointAward {
            category: category.into(),
            label: label.into(),
            points,
            card: None,
            played_by: None,
            won_by: None,
            team: None,
        },
    }
}

impl PitchEngine {
    pub(super) fn scoring_standings(&self) -> Vec<fch_core::engine::ScoringSide<'_>> {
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

    pub(super) fn handle_show_off_card(
        &mut self,
        seat_idx: usize,
        card_id: CardId,
    ) -> Result<String, ActionError> {
        if !self.off_aces(seat_idx).contains(&card_id) {
            return Err(ActionError::IllegalMove(
                "That card cannot be shown now.".into(),
            ));
        }
        self.push_checkpoint();
        self.pending_rewind = None;
        self.reveals.showing_off = Some(card_id);
        Ok("off_card_shown".to_string())
    }

    pub(super) fn handle_announce_out(
        &mut self,
        seat_idx: usize,
        seat: &SeatId,
    ) -> Result<String, ActionError> {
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
        Ok(self.advance_play(seat_idx, "announced_out"))
    }

    pub(super) fn enter_play_or_score(&mut self, play_event: &str) -> String {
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
        let mut sides = self
            .hands
            .iter()
            .enumerate()
            .filter(|(i, h)| {
                !h.is_empty() || self.current_trick.iter().any(|p| p.seat == self.seats[*i])
            })
            .map(|(i, _)| team.contains(&i));
        let first = sides.next();
        sides.all(|side| Some(side) == first)
    }

    pub(super) fn advance_play(&mut self, seat_idx: usize, event: &str) -> String {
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
            let led_suit = effective_suit(
                &lead.card,
                self.trump.expect("trump set"),
                self.rules.points_mode,
            );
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

    fn score_completed_hand(&mut self) -> HandLedger {
        let trump = self.trump.expect("trump set");
        let mode = self.rules.points_mode;
        let first_joker_high = self.rules.first_joker_high;
        let bidder_idx = self.high_bidder.expect("bidder set");
        let bid_amount = self
            .high_bid
            .unwrap_or_else(|| self.rules.effective_min_bid());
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

        awards.push(build_point_award(
            "high",
            "High",
            1,
            high_entry.map(|(pb, wb, c)| (pb, wb, *c)),
            &is_bidding_seat,
        ));
        awards.push(build_point_award(
            "low",
            "Low",
            1,
            low_entry.map(|(pb, wb, c)| {
                let recipient = if self.rules.low_to_captor { wb } else { pb };
                (pb, recipient, *c)
            }),
            &is_bidding_seat,
        ));

        let make_card_award = |category: &str,
                               label: &str,
                               pts: i32,
                               predicate: &dyn Fn(&Card) -> bool|
         -> PointAward {
            let found = played_entries
                .iter()
                .find(|(_, _, c)| predicate(c))
                .map(|(pb, wb, c)| (pb, wb, *c));
            build_point_award(category, label, pts, found, &is_bidding_seat)
        };

        let make_joker_awards = || -> Vec<PointAward> {
            let mut out = Vec::with_capacity(2);
            if first_joker_high {
                let jokers_played: Vec<&(SeatId, SeatId, Card)> = played_entries
                    .iter()
                    .filter(|(_, _, c)| matches!(c.face, CardFace::Joker { .. }))
                    .collect();
                for (slot, cat) in ["high_joker", "low_joker"].into_iter().enumerate() {
                    let entry = jokers_played
                        .get(slot)
                        .copied()
                        .map(|(pb, wb, c)| (pb, wb, *c));
                    out.push(build_point_award(cat, "Joker", 1, entry, &is_bidding_seat));
                }
            } else {
                for (cat, label, target_joker) in [
                    ("high_joker", "High Joker", JokerKind::High),
                    ("low_joker", "Low Joker", JokerKind::Low),
                ] {
                    let found = played_entries
                        .iter()
                        .find(|(_, _, c)| {
                            matches!(c.face, CardFace::Joker { joker } if joker == target_joker)
                        })
                        .map(|(pb, wb, c)| (pb, wb, *c));
                    out.push(build_point_award(cat, label, 1, found, &is_bidding_seat));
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
            PointsMode::Thirteen | PointsMode::Ten => {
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
                if mode == PointsMode::Thirteen {
                    awards.push(make_card_award("off_three", "Off-Three", 3, &|c| {
                        matches!(
                            c.face,
                            CardFace::Standard { suit, rank } if suit == off_suit && rank == Rank::Three
                        )
                    }));
                }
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
}
