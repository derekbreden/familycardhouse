//! Pitch card ranking, trump order, point-card identification, shuffling, and burn/discard math.

use std::collections::HashSet;

use fch_core::cards::CardFace;
use fch_core::{ActionError, Card, CardId, JokerKind, Rank, Suit};
use rand::Rng;

use super::{PitchEngine, PitchPhase, PointsMode};

#[derive(Default)]
pub(super) struct PlayChoices {
    pub(super) cards: Vec<Card>,
    pub(super) burns: Vec<Card>,
}

pub(super) struct DiscardOptions {
    pub(super) min_cards: usize,
    pub(super) max_cards: usize,
    pub(super) keep_cards: usize,
    pub(super) off_suit_ids: Vec<CardId>,
}

pub(super) fn splitmix64_next(state: &mut u64) -> u64 {
    *state = state.wrapping_add(0x9E37_79B9_7F4A_7C15);
    let mut z = *state;
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^ (z >> 31)
}

pub(super) fn shuffle_cards(cards: &mut [Card], state: &mut u64) {
    if cards.len() <= 1 {
        return;
    }
    for i in (1..cards.len()).rev() {
        let j = (splitmix64_next(state) as usize) % (i + 1);
        cards.swap(i, j);
    }
}

pub(super) fn fresh_seed() -> u64 {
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

pub(super) fn game_pip_points(card: &Card) -> u32 {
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

    pub(super) fn first_seat_with_turn_from(&self, start_idx: usize) -> Option<usize> {
        let n = self.seats.len();
        for offset in 0..n {
            let idx = (start_idx + offset) % n;
            if self.seat_takes_turn(idx) {
                return Some(idx);
            }
        }
        None
    }

    pub(super) fn next_seat_in_current_trick(&self, after_idx: usize) -> Option<usize> {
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
    pub(super) fn set_aside_cards(&self, seat_idx: usize) -> Vec<Card> {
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

    pub(super) fn legal_plays(&self, seat_idx: usize) -> PlayChoices {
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

    pub(super) fn required_call(&self, seat_idx: usize) -> Option<CardId> {
        self.called_partner_card_id.filter(|id| {
            self.holds_offsuits()
                && self.completed_tricks.is_empty()
                && self.hands[seat_idx].iter().any(|card| card.id == *id)
        })
    }

    pub(super) fn can_announce_out(&self, seat_idx: usize) -> bool {
        self.phase == PitchPhase::Play
            && self.turn_idx == seat_idx
            && self.holds_offsuits()
            && !self.hands[seat_idx].is_empty()
            && self.hands[seat_idx].iter().all(|c| {
                !is_trump(
                    c,
                    self.trump.expect("trump set in play"),
                    self.rules.points_mode,
                )
            })
    }

    pub(super) fn off_aces(&self, seat_idx: usize) -> Vec<CardId> {
        if !self.can_announce_out(seat_idx)
            || self.reveals.showing_off.is_some()
            || !self.partner_revealed
        {
            return Vec::new();
        }
        let bidders = self.bidding_team_indices();
        let same_team = |i: usize| bidders.contains(&i) == bidders.contains(&seat_idx);
        if self
            .hands
            .iter()
            .enumerate()
            .any(|(i, h)| i != seat_idx && same_team(i) && !h.is_empty())
        {
            return Vec::new();
        }
        self.hands[seat_idx]
            .iter()
            .filter(|c| c.rank() == Some(Rank::Ace))
            .map(|c| c.id)
            .collect()
    }

    pub(super) fn discard_options(&self, seat_idx: usize, trump: Suit) -> DiscardOptions {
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
        DiscardOptions {
            min_cards,
            max_cards,
            keep_cards,
            off_suit_ids,
        }
    }

    pub(super) fn validate_discard(
        &self,
        seat_idx: usize,
        card_ids: &[CardId],
    ) -> Result<(), ActionError> {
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
            return Err(ActionError::IllegalMove(
                if options.min_cards == options.max_cards {
                    format!("Discard exactly {} off-suit cards.", options.min_cards)
                } else {
                    format!(
                        "Discard {} to {} off-suit cards.",
                        options.min_cards, options.max_cards
                    )
                },
            ));
        }
        Ok(())
    }
}
