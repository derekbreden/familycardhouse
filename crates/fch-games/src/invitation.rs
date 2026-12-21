//! Private details for a checked invitation or a returning seat.
//! Never send the snapshot, custom word lists or shuffle seeds to the doorway.

use fch_core::{GameKind, House};
use serde::{Serialize, de::DeserializeOwned};
use serde_json::{Value, json};

fn public_rules(game: GameKind, rules: Value) -> Value {
    fn typed<T: DeserializeOwned + Default + Serialize>(rules: Value) -> Value {
        json!(serde_json::from_value::<T>(rules).unwrap_or_default())
    }
    let mut values = match game {
        GameKind::Pitch => typed::<crate::pitch::PitchRules>(rules),
        GameKind::Bridge => typed::<crate::bridge::BridgeRules>(rules),
        GameKind::Cribbage => typed::<crate::cribbage::CribbageRules>(rules),
        GameKind::Nerts => typed::<crate::nerts::NertsRules>(rules),
        GameKind::RollingGreen => typed::<crate::rolling_green::RollingGreenRules>(rules),
        GameKind::Tiles => typed::<crate::tiles::TilesRules>(rules),
    };
    if let Some(fields) = values.as_object_mut() {
        fields.remove("seed");
        fields.remove("allow_custom_house_words");
    }
    values
}

pub fn details(house: &House, in_progress: bool) -> Option<Value> {
    let plan = house.invitation_plan.as_ref();
    let (game, expected_players, rules) = if in_progress {
        let active = house.active_game.as_ref()?;
        (
            active.game,
            Some(active.seat_ids.len()),
            active.rules.clone(),
        )
    } else {
        let planned = plan?;
        let game = planned.game;
        let mut rules = house.saved_rules.get(&game).cloned();
        if let Some(count) = planned.expected_players {
            rules = rules_for_deal(game, count, rules);
        }
        (game, planned.expected_players, rules.unwrap_or_default())
    };
    let title = plan
        .filter(|p| p.game == game)
        .and_then(|p| p.title.as_deref());
    Some(json!({
        "game": game,
        "expected_players": expected_players,
        "title": title,
        "rules": public_rules(game, rules),
        "in_progress": in_progress,
    }))
}

// The same house can play fixed partners today and call a partner tomorrow.
// Only this deal reflects the number of players actually seated.
pub fn rules_for_deal(kind: GameKind, seats: usize, mut rules: Option<Value>) -> Option<Value> {
    if kind == GameKind::Pitch {
        let had_saved = rules.is_some();
        let pitch = rules.get_or_insert_with(|| crate::default_rules(kind));
        if let Some(values) = pitch.as_object_mut() {
            values.insert("call_partner".into(), json!(seats == 5));
            values.insert("allow_call_joker".into(), json!(false));
            values.insert("enable_cut_ritual".into(), json!(false));
            let classic = values.get("points_mode").and_then(|v| v.as_str()) == Some("three");
            if classic {
                values.insert("deal_cards".into(), json!(6));
            } else if seats == 6 {
                let deal = values
                    .get("deal_cards")
                    .and_then(|v| v.as_u64())
                    .filter(|&d| d == 8 || d == 9)
                    .unwrap_or(9);
                values.insert("deal_cards".into(), json!(deal));
                if !had_saved {
                    values.insert("min_bid".into(), json!(6));
                    values.insert("stick_dealer".into(), json!(true));
                }
            } else {
                values.insert("deal_cards".into(), json!(9));
            }
        }
    }
    rules
}
