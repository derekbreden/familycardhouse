//! Pitch house rules, rule validation, partner calling, and seating/team helpers.

use std::collections::HashSet;

use fch_core::cards::CardFace;
use fch_core::{ActionError, Card, DeckSpec, GameKind, JokerKind, Rank, SeatId, Suit};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use super::PitchEngine;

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

    pub(super) fn validate(&self, seats: &[SeatId]) -> Result<(), ActionError> {
        let min_p = GameKind::Pitch.min_players();
        let max_p = GameKind::Pitch.max_players();
        if seats.len() < min_p || seats.len() > max_p {
            return Err(ActionError::InvalidPayload(format!(
                "Pitch requires between {min_p} and {max_p} players, got {}.",
                seats.len()
            )));
        }
        let mut unique = HashSet::new();
        for s in seats {
            if s.trim().is_empty() || !unique.insert(s.clone()) {
                return Err(ActionError::InvalidPayload(
                    "Pitch seats must be non-empty and unique.".into(),
                ));
            }
        }
        if self.keep_cards == 0 || self.deal_cards < self.keep_cards {
            return Err(ActionError::InvalidPayload(
                "Invalid Pitch rules: deal_cards must be >= keep_cards >= 1.".into(),
            ));
        }
        if self.target_score <= 0 {
            return Err(ActionError::InvalidPayload(
                "Invalid Pitch rules: target_score must be positive.".into(),
            ));
        }
        let deck_size = self.points_mode.deck_size();
        if seats.len() * self.deal_cards > deck_size {
            return Err(ActionError::InvalidPayload(format!(
                "Cannot deal {} cards to {} players from a {}-card deck.",
                self.deal_cards,
                seats.len(),
                deck_size
            )));
        }
        Ok(())
    }
}

pub fn default_rules() -> Value {
    serde_json::to_value(PitchRules::default()).unwrap_or_else(|_| json!({}))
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
    fn parse_joker_call(
        mode: PointsMode,
        first_joker_high: bool,
        allow_call_joker: bool,
        ranked: Self,
    ) -> Result<Self, ActionError> {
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
            Ok(ranked)
        }
    }

    pub(super) fn parse(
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
            "joker" => Self::parse_joker_call(mode, first_joker_high, allow_call_joker, Self::Joker),
            "high_joker" | "hi_joker" | "big_joker" => {
                Self::parse_joker_call(mode, first_joker_high, allow_call_joker, Self::HighJoker)
            }
            "low_joker" | "lo_joker" | "little_joker" => {
                Self::parse_joker_call(mode, first_joker_high, allow_call_joker, Self::LowJoker)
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

    pub(super) fn display_label(self, trump: Suit) -> String {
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

impl PitchEngine {
    pub(super) fn cutter_idx(&self) -> usize {
        (self.dealer_idx + self.seats.len() - 1) % self.seats.len()
    }

    pub(super) fn left_of(&self, idx: usize) -> usize {
        (idx + 1) % self.seats.len()
    }

    pub(super) fn seat_index(&self, seat: &str) -> Option<usize> {
        self.seats.iter().position(|s| s == seat)
    }

    pub(super) fn deal_hands_from_stock(&mut self) {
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

    pub(super) fn uses_called_partner(&self) -> bool {
        self.rules.call_partner && self.seats.len() == 5
    }

    pub(super) fn is_three_pairs(&self) -> bool {
        self.seats.len() == 6 && self.rules.six_player_teams == SixPlayerTeams::TwoVsTwoVsTwo
    }

    pub(super) fn uses_team_kitty(&self) -> bool {
        matches!(self.seats.len(), 4 | 6)
            && !self.uses_called_partner()
            && self.rules.effective_trump_only()
            && !self.stock.is_empty()
    }

    pub(super) fn play_as_dealt(&self) -> bool {
        self.rules.points_mode == PointsMode::Three
            && self.rules.award_game_point
            && self.rules.deal_cards == 6
            && self.rules.keep_cards == 6
    }

    pub(super) fn holds_offsuits(&self) -> bool {
        self.seats.len() == 5
            && self.rules.points_mode == PointsMode::Thirteen
            && self.rules.trump_only
    }

    pub(super) fn fixed_partner_for_seat(&self, seat_idx: usize) -> Option<usize> {
        match (self.seats.len(), self.rules.six_player_teams) {
            (4, _) => Some((seat_idx + 2) % 4),
            (6, SixPlayerTeams::TwoVsTwoVsTwo) => Some((seat_idx + 3) % 6),
            _ => None,
        }
    }

    pub(super) fn teammate_indices_clockwise(&self, seat_idx: usize) -> Vec<usize> {
        match (self.seats.len(), self.rules.six_player_teams) {
            (4, _) => vec![(seat_idx + 2) % 4],
            (6, SixPlayerTeams::ThreeVsThree) => vec![(seat_idx + 2) % 6, (seat_idx + 4) % 6],
            (6, SixPlayerTeams::TwoVsTwoVsTwo) => vec![(seat_idx + 3) % 6],
            _ => Vec::new(),
        }
    }

    pub(super) fn refresh_called_partner_owner(&mut self) {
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

    pub(super) fn bidding_team_indices(&self) -> Vec<usize> {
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
}
