//! Distinct physical card and tile identities.
//!
//! Every physical card or tile carries a unique ID so multi-deck games (Nerts,
//! Rolling Green Shuffle) never conflate two identical faces.

use rand::Rng;
use rand::seq::SliceRandom;
use serde::{Deserialize, Serialize};

pub type CardId = u32;
pub type TileId = u32;

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Suit {
    Clubs,
    Diamonds,
    Hearts,
    Spades,
}

impl Suit {
    pub const ALL: [Suit; 4] = [Suit::Clubs, Suit::Diamonds, Suit::Hearts, Suit::Spades];

    pub fn is_red(self) -> bool {
        matches!(self, Suit::Diamonds | Suit::Hearts)
    }

    pub fn same_color_partner(self) -> Suit {
        match self {
            Suit::Clubs => Suit::Spades,
            Suit::Spades => Suit::Clubs,
            Suit::Diamonds => Suit::Hearts,
            Suit::Hearts => Suit::Diamonds,
        }
    }

    pub fn symbol(self) -> &'static str {
        match self {
            Suit::Clubs => "♣",
            Suit::Diamonds => "♦",
            Suit::Hearts => "♥",
            Suit::Spades => "♠",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Rank {
    Two = 2,
    Three = 3,
    Four = 4,
    Five = 5,
    Six = 6,
    Seven = 7,
    Eight = 8,
    Nine = 9,
    Ten = 10,
    Jack = 11,
    Queen = 12,
    King = 13,
    Ace = 14,
}

impl Rank {
    pub const ALL: [Rank; 13] = [
        Rank::Two,
        Rank::Three,
        Rank::Four,
        Rank::Five,
        Rank::Six,
        Rank::Seven,
        Rank::Eight,
        Rank::Nine,
        Rank::Ten,
        Rank::Jack,
        Rank::Queen,
        Rank::King,
        Rank::Ace,
    ];

    pub fn pip_value_ace_low(self) -> u8 {
        match self {
            Rank::Ace => 1,
            Rank::Two => 2,
            Rank::Three => 3,
            Rank::Four => 4,
            Rank::Five => 5,
            Rank::Six => 6,
            Rank::Seven => 7,
            Rank::Eight => 8,
            Rank::Nine => 9,
            Rank::Ten | Rank::Jack | Rank::Queen | Rank::King => 10,
        }
    }

    pub fn order_ace_low(self) -> u8 {
        match self {
            Rank::Ace => 1,
            r => r as u8,
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Rank::Two => "2",
            Rank::Three => "3",
            Rank::Four => "4",
            Rank::Five => "5",
            Rank::Six => "6",
            Rank::Seven => "7",
            Rank::Eight => "8",
            Rank::Nine => "9",
            Rank::Ten => "10",
            Rank::Jack => "J",
            Rank::Queen => "Q",
            Rank::King => "K",
            Rank::Ace => "A",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum JokerKind {
    High,
    Low,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum CardFace {
    Standard { suit: Suit, rank: Rank },
    Joker { joker: JokerKind },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Card {
    pub id: CardId,
    pub deck_index: u8,
    pub face: CardFace,
}

impl Card {
    pub fn suit(&self) -> Option<Suit> {
        match self.face {
            CardFace::Standard { suit, .. } => Some(suit),
            CardFace::Joker { .. } => None,
        }
    }

    pub fn rank(&self) -> Option<Rank> {
        match self.face {
            CardFace::Standard { rank, .. } => Some(rank),
            CardFace::Joker { .. } => None,
        }
    }

    pub fn joker(&self) -> Option<JokerKind> {
        match self.face {
            CardFace::Joker { joker } => Some(joker),
            CardFace::Standard { .. } => None,
        }
    }

    pub fn short_label(&self) -> String {
        match self.face {
            CardFace::Standard { suit, rank } => format!("{}{}", rank.label(), suit.symbol()),
            CardFace::Joker {
                joker: JokerKind::High,
            } => "Hi★".to_string(),
            CardFace::Joker {
                joker: JokerKind::Low,
            } => "Lo☆".to_string(),
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct DeckSpec {
    pub deck_count: u8,
    pub include_jokers: bool,
}

impl DeckSpec {
    pub const STANDARD_52: Self = Self {
        deck_count: 1,
        include_jokers: false,
    };
    pub const PITCH_54: Self = Self {
        deck_count: 1,
        include_jokers: true,
    };

    pub fn build(&self) -> Vec<Card> {
        let mut cards = Vec::with_capacity(
            self.deck_count as usize * if self.include_jokers { 54 } else { 52 },
        );
        let mut next_id: CardId = 1;
        for deck_index in 0..self.deck_count {
            for suit in Suit::ALL {
                for rank in Rank::ALL {
                    cards.push(Card {
                        id: next_id,
                        deck_index,
                        face: CardFace::Standard { suit, rank },
                    });
                    next_id += 1;
                }
            }
            if self.include_jokers {
                for joker in [JokerKind::High, JokerKind::Low] {
                    cards.push(Card {
                        id: next_id,
                        deck_index,
                        face: CardFace::Joker { joker },
                    });
                    next_id += 1;
                }
            }
        }
        cards
    }

    pub fn build_shuffled<R: Rng + ?Sized>(&self, rng: &mut R) -> Vec<Card> {
        let mut cards = self.build();
        cards.shuffle(rng);
        cards
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Tile {
    pub id: TileId,
    /// `None` represents a blank (wildcard) tile until assigned a letter on the board.
    pub letter: Option<char>,
    pub points: u8,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn multi_deck_ids_are_unique() {
        let deck = DeckSpec {
            deck_count: 4,
            include_jokers: true,
        }
        .build();
        assert_eq!(deck.len(), 216);
        let ids: std::collections::HashSet<_> = deck.iter().map(|c| c.id).collect();
        assert_eq!(ids.len(), 216);
    }
}
