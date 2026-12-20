//! Browser adapter for the offline study in docs/studies/pitch. One practice
//! table per Wasm instance. No sockets, credentials or saved House data.
use fch_core::{Card, DeckSpec, GameEngine, Suit};
use fch_games::pitch::{self, PitchEngine, PitchRules, PointsMode};
use serde_json::{Value, json};
use std::cell::RefCell;

const PLAYERS: [&str; 5] = ["You", "Grandpa", "May", "Frank", "Jo"];

fn table(seed: Option<u64>, trump_only: bool) -> Box<dyn GameEngine> {
    let rules = PitchRules {
        seed: Some(seed.unwrap_or(3333)),
        enable_cut_ritual: false,
        allow_rewind: false,
        trump_only,
        ..PitchRules::default()
    };
    let seats = PLAYERS.map(String::from).to_vec();
    let game = PitchEngine::new(seats, rules).unwrap();
    if seed.is_some() {
        return Box::new(game);
    }

    // The study opens on the same nine cards each time. Give Grandpa
    // hearts so passing also exercises the off-jack and the hidden call.
    let mut snapshot = game.snapshot();
    let deck = DeckSpec::PITCH_54.build();
    let by_label = |label: &str| *deck.iter().find(|c| c.short_label() == label).unwrap();
    let you = ["Lo☆", "7♠", "2♠", "Q♥", "9♥", "7♣", "K♦", "J♦", "10♦"].map(by_label);
    let grandpa = ["A♥", "K♥", "J♥", "10♥", "8♣", "2♣", "9♠", "Q♠", "5♦"].map(by_label);
    let stock = ["A♦", "3♥", "4♣", "6♠", "6♥", "8♥", "8♠", "K♣", "3♠"].map(by_label);
    let dealt: Vec<Vec<Card>> = serde_json::from_value(snapshot["hands"].take()).unwrap();
    let kitty: Vec<Card> = serde_json::from_value(snapshot["stock"].take()).unwrap();
    let others: Vec<_> = dealt
        .into_iter()
        .flatten()
        .chain(kitty)
        .filter(|c| !you.contains(c) && !grandpa.contains(c) && !stock.contains(c))
        .collect();
    snapshot["hands"] = json!([you, grandpa, &others[..9], &others[9..18], &others[18..]]);
    snapshot["stock"] = json!(stock);
    pitch::restore(snapshot).unwrap()
}

fn strengths() -> Value {
    let mut map = json!({});
    for suit in Suit::ALL {
        let mut ranked: Vec<_> = DeckSpec::PITCH_54
            .build()
            .iter()
            .filter_map(|card| {
                pitch::trump_strength(card, suit, PointsMode::Thirteen).map(|n| (n, card.id))
            })
            .collect();
        ranked.sort_unstable_by(|a, b| b.cmp(a));
        map[serde_json::to_value(suit).unwrap().as_str().unwrap()] =
            json!(ranked.into_iter().map(|(_, id)| id).collect::<Vec<_>>());
    }
    map
}

thread_local! {
    static GAME: RefCell<Box<dyn GameEngine>> = RefCell::new(table(None, false));
    static BUFFER: RefCell<Vec<u8>> = const { RefCell::new(Vec::new()) };
}

fn handle(request: Value) -> Value {
    if request["order"] == true {
        return strengths();
    }
    GAME.with_borrow_mut(|game| {
        if request["reset"] == true {
            *game = table(request["seed"].as_u64(), request["trump_only"] == true);
        }
        let seat = request["seat"].as_str().unwrap_or("You").to_owned();
        if let Some(action) = request.get("move")
            && let Err(err) = game.apply_action(seat, request["version"].as_u64(), action.clone())
        {
            return json!({ "error": err.to_string() });
        }
        let viewer = request["view"].as_str().unwrap_or("You");
        json!(game.view_for(Some(viewer.to_owned())))
    })
}

// JS writes one JSON request between reserve() and run(). The response
// remains in this instance's linear memory until the next request.
#[unsafe(no_mangle)]
pub extern "C" fn reserve(size: usize) -> *mut u8 {
    BUFFER.with_borrow_mut(|v| {
        v.resize(size, 0);
        v.as_mut_ptr()
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn run() -> usize {
    BUFFER.with_borrow_mut(|v| {
        let request = serde_json::from_slice(v).expect("study request");
        *v = serde_json::to_vec(&handle(request)).unwrap();
        v.len()
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn response() -> *const u8 {
    BUFFER.with_borrow(|v| v.as_ptr())
}

fn main() {}
