//! All six authoritative game engines for Family Card House:
//! Pitch, Tiles, Nerts, Rolling Green Shuffle, Cribbage, and Bridge.

pub mod bot;
pub mod bridge;
pub mod cribbage;
pub mod invitation;
pub mod nerts;
pub mod pitch;
pub mod rolling_green;
pub mod tiles;

use fch_core::{ActionError, GameEngine, GameKind, GameMetadata, SeatId};
use serde_json::Value;

fn individual_standings<'a>(
    seats: &'a [SeatId],
    scores: &std::collections::BTreeMap<SeatId, i32>,
) -> Vec<fch_core::engine::ScoringSide<'a>> {
    let top = scores.values().max();
    seats
        .iter()
        .map(|seat| fch_core::engine::ScoringSide {
            seats: vec![seat],
            score: scores[seat],
            won: top.map(|&score| scores[seat] == score),
        })
        .collect()
}

pub fn catalog() -> Vec<GameMetadata> {
    vec![
        GameMetadata {
            kind: GameKind::Pitch,
            name: "Pitch".to_string(),
            tagline: "Five-handed 13-point 54-card Pitch (plus 4/6-player and 10/3-point rules)."
                .to_string(),
            min_players: 4,
            max_players: 6,
            realtime: false,
        },
        GameMetadata {
            kind: GameKind::Tiles,
            name: "Tiles".to_string(),
            tagline: "Crossword tile game with free challenges, shared dictionary lookup, and optional extra Q/Z/X tiles."
                .to_string(),
            min_players: 2,
            max_players: 4,
            realtime: false,
        },
        GameMetadata {
            kind: GameKind::Nerts,
            name: "Nerts".to_string(),
            tagline: "Real-time multiplayer solitaire — own deck per player, shared Ace rivers."
                .to_string(),
            min_players: 2,
            max_players: 8,
            realtime: true,
        },
        GameMetadata {
            kind: GameKind::RollingGreen,
            name: "Rolling Green Shuffle".to_string(),
            tagline: "Four or more decks face down in a circle — push the wash together between hands."
                .to_string(),
            min_players: 2,
            max_players: 8,
            realtime: true,
        },
        GameMetadata {
            kind: GameKind::Cribbage,
            name: "Cribbage".to_string(),
            tagline: "Cut, discard to the crib, peg around a phone-readable track, count aloud or verify."
                .to_string(),
            min_players: 2,
            max_players: 4,
            realtime: false,
        },
        GameMetadata {
            kind: GameKind::Bridge,
            name: "Bridge".to_string(),
            tagline: "Four-player partnerships with auction, exposed dummy, and Rubber or Chicago scoring."
                .to_string(),
            min_players: 4,
            max_players: 4,
            realtime: false,
        },
    ]
}

pub fn default_rules(kind: GameKind) -> Value {
    match kind {
        GameKind::Pitch => pitch::default_rules(),
        GameKind::Tiles => tiles::default_rules(),
        GameKind::Nerts => nerts::default_rules(),
        GameKind::RollingGreen => rolling_green::default_rules(),
        GameKind::Cribbage => cribbage::default_rules(),
        GameKind::Bridge => bridge::default_rules(),
    }
}

pub fn create_game(
    kind: GameKind,
    seats: Vec<SeatId>,
    rules: Option<Value>,
) -> Result<Box<dyn GameEngine>, ActionError> {
    let rules = rules.unwrap_or_else(|| default_rules(kind));
    match kind {
        GameKind::Pitch => pitch::create(seats, rules),
        GameKind::Tiles => tiles::create(seats, rules),
        GameKind::Nerts => nerts::create(seats, rules),
        GameKind::RollingGreen => rolling_green::create(seats, rules),
        GameKind::Cribbage => cribbage::create(seats, rules),
        GameKind::Bridge => bridge::create(seats, rules),
    }
}

pub fn restore_game(kind: GameKind, snapshot: Value) -> Result<Box<dyn GameEngine>, ActionError> {
    match kind {
        GameKind::Pitch => pitch::restore(snapshot),
        GameKind::Tiles => tiles::restore(snapshot),
        GameKind::Nerts => nerts::restore(snapshot),
        GameKind::RollingGreen => rolling_green::restore(snapshot),
        GameKind::Cribbage => cribbage::restore(snapshot),
        GameKind::Bridge => bridge::restore(snapshot),
    }
}

#[cfg(test)]
mod history_tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn multi_round_score_histories_accumulate_and_survive_restore() {
        // 1. Rolling Green Shuffle: 2 rounds accumulate in `round_history`
        let rg_seats: Vec<SeatId> = vec!["You".into(), "Grandpa".into()];
        let mut rg = create_game(GameKind::RollingGreen, rg_seats.clone(), None).unwrap();
        for expected_rounds in 1..=2 {
            rg.apply_action("You".into(), None, json!({"action": "quick_wash"})).unwrap();
            rg.apply_action("You".into(), None, json!({"action": "start_deal"})).unwrap();
            rg.apply_action("You".into(), None, json!({"action": "end_round"})).unwrap();
            let v = rg.view_for(Some("You".into()));
            assert_eq!(v.state["round_history"].as_array().unwrap().len(), expected_rounds);
            let restored = restore_game(GameKind::RollingGreen, rg.snapshot()).unwrap();
            assert_eq!(
                restored.view_for(Some("You".into())).state["round_history"].as_array().unwrap().len(),
                expected_rounds
            );
            if expected_rounds == 1 {
                rg.apply_action("You".into(), None, json!({"action": "next_wash"})).unwrap();
            }
        }

        // 2. Bridge: 2 passed-out deals accumulate in `deal_history`
        let br_seats: Vec<SeatId> = vec!["North".into(), "East".into(), "South".into(), "West".into()];
        let mut br = create_game(GameKind::Bridge, br_seats, None).unwrap();
        for expected_deals in 1..=2 {
            for _ in 0..4 {
                let actor = br.view_for(None).active_seats[0].clone();
                br.apply_action(actor, None, json!({"action": "pass"})).unwrap();
            }
            let v = br.view_for(Some("South".into()));
            assert_eq!(v.state["deal_history"].as_array().unwrap().len(), expected_deals);
            let restored = restore_game(GameKind::Bridge, br.snapshot()).unwrap();
            assert_eq!(
                restored.view_for(Some("South".into())).state["deal_history"].as_array().unwrap().len(),
                expected_deals
            );
            if expected_deals == 1 {
                br.apply_action("South".into(), None, json!({"action": "next_hand"})).unwrap();
            }
        }

        // 3. Cribbage VerifiedAuto exposes active Show slot cards on table while keeping future slots hidden
        let crib_seats: Vec<SeatId> = vec!["You".into(), "Grandpa".into()];
        let mut crib = create_game(GameKind::Cribbage, crib_seats.clone(), None).unwrap();
        for _ in 0..80 {
            let v = crib.view_for(None);
            if v.phase == "show" {
                let cards = v.state["current_show"]["cards"].as_array().expect("active show cards visible");
                assert_eq!(cards.len(), 4);
                break;
            }
            let actor = v.active_seats[0].clone();
            let pv = crib.view_for(Some(actor.clone()));
            let act = match pv.phase.as_str() {
                "cut_for_dealer" => json!({"action": "cut_for_dealer", "index": 10}),
                "discard_to_crib" => {
                    let req = pv.legal_actions["required_discards"].as_u64().unwrap() as usize;
                    let ids: Vec<u64> = pv.state["my_hand"].as_array().unwrap().iter().take(req).map(|c| c["id"].as_u64().unwrap()).collect();
                    json!({"action": "discard_to_crib", "card_ids": ids})
                }
                "cut_starter" => json!({"action": "cut_starter", "index": 12}),
                "pegging" => {
                    let playable = pv.legal_actions["playable_card_ids"].as_array().unwrap();
                    if let Some(first) = playable.first() {
                        json!({"action": "play_card", "card_id": first.as_u64().unwrap()})
                    } else {
                        json!({"action": "go"})
                    }
                }
                _ => break,
            };
            crib.apply_action(actor, None, act).unwrap();
        }
    }
}
