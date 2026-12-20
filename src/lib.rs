//! An end position, deliberately smaller than a ruleset. All ten cards are hearts.
//! No ties, jokers, off-suit trump, discards, bidding or points occur here.
use serde::Serialize;

pub const PLAYERS: [&str; 5] = ["Grandpa", "May", "Frank", "Jo", "Sam"];
const HANDS: [[u8; 2]; 5] = [[13, 9], [10, 5], [8, 12], [6, 7], [14, 4]];

#[derive(Clone, Copy, Debug, Serialize, PartialEq)]
pub struct Play {
    pub seat: usize,
    pub card: u8,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Table {
    hands: [Vec<u8>; 5],
    next: Option<usize>,
    plays: Vec<Play>,
    winners: Vec<usize>,
}

impl Default for Table {
    fn default() -> Self {
        Self {
            hands: HANDS.map(Vec::from),
            next: Some(0),
            plays: vec![],
            winners: vec![],
        }
    }
}

#[derive(Debug, PartialEq)]
pub enum Illegal {
    Stale,
    WrongSeat,
    NotInHand,
}

/// Deliberately separate from Table. Only this type crosses the wire.
#[derive(Serialize)]
pub struct View<'a> {
    pub seat: usize,
    pub hand: &'a [u8],
    pub next: Option<usize>,
    pub plays: &'a [Play],
    pub winners: &'a [usize],
    pub version: usize,
}

impl Table {
    pub fn view(&self, seat: usize) -> View<'_> {
        View {
            seat,
            hand: &self.hands[seat],
            next: self.next,
            plays: &self.plays,
            winners: &self.winners,
            version: self.plays.len(),
        }
    }

    pub fn play(&mut self, seat: usize, card: u8, version: usize) -> Result<(), Illegal> {
        if self.plays.len() != version {
            return Err(Illegal::Stale);
        }
        if self.next != Some(seat) {
            return Err(Illegal::WrongSeat);
        }
        let hand = &mut self.hands[seat];
        let index = hand
            .iter()
            .position(|&r| r == card)
            .ok_or(Illegal::NotInHand)?;
        hand.remove(index);
        self.plays.push(Play { seat, card });
        let seats = PLAYERS.len();
        if self.plays.len().is_multiple_of(seats) {
            let winner = self
                .plays
                .iter()
                .rev()
                .take(seats)
                .max_by_key(|p| p.card)
                .unwrap()
                .seat;
            self.winners.push(winner);
            self.next = (!hand.is_empty()).then_some(winner);
        } else {
            self.next = Some((seat + 1) % seats);
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn bad_plays_are_atomic() {
        let mut t = Table::default();
        for (s, r, v, reason) in [
            (1, 10, 0, Illegal::WrongSeat),
            (0, 14, 0, Illegal::NotInHand),
            (0, 9, 1, Illegal::Stale),
        ] {
            assert_eq!(t.play(s, r, v), Err(reason));
            assert_eq!(t, Table::default());
        }
        t.play(0, 13, 0).unwrap();
        let after = t.clone();
        assert_eq!(t.play(0, 13, 0), Err(Illegal::Stale));
        assert_eq!(t, after);
    }
    #[test]
    fn every_order_finishes_once_and_only_the_winner_leads() {
        for bits in 0..32 {
            let mut t = Table::default();
            for v in 0..10 {
                let player = t.next.unwrap();
                let index = if v < 5 { (bits >> player) & 1 } else { 0 };
                let card = t.hands[player][index];
                t.play(player, card, v).unwrap();
                if v == 4 {
                    assert_eq!(t.next, Some(t.winners[0]));
                }
            }
            assert!(t.next.is_none());
            assert!(t.hands.iter().all(Vec::is_empty));
            for (trick, &winner) in t.plays.chunks(5).zip(&t.winners) {
                assert!(
                    trick
                        .iter()
                        .all(|p| p.card <= trick.iter().find(|q| q.seat == winner).unwrap().card)
                );
            }
            assert!(t.play(0, 13, 10).is_err());
        }
    }
    #[test]
    fn one_hand_per_view() {
        let t = Table::default();
        for (i, hand) in HANDS.iter().enumerate() {
            assert_eq!(
                serde_json::to_value(t.view(i)).unwrap(),
                serde_json::json!({
                    "seat":i,"next":0,"version":0,"hand":hand,"plays":[],"winners":[]
                })
            );
        }
    }
}
