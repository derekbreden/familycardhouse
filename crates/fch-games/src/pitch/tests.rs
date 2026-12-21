use std::collections::HashSet;

use fch_core::cards::CardFace;
use fch_core::{
    ActionError, Card, CardId, DeckSpec, GameEngine, GameKind, JokerKind, Rank, SeatId, Suit,
};
use serde_json::{Value, json};

use super::*;

fn five_seats() -> Vec<SeatId> {
    vec![
        "grandpa".into(),
        "may".into(),
        "frank".into(),
        "jo".into(),
        "sam".into(),
    ]
}

fn four_seats() -> Vec<SeatId> {
    vec!["north".into(), "east".into(), "south".into(), "west".into()]
}

fn six_seats() -> Vec<SeatId> {
    vec![
        "p1".into(),
        "p2".into(),
        "p3".into(),
        "p4".into(),
        "p5".into(),
        "p6".into(),
    ]
}

fn assert_card_conservation(engine: &PitchEngine) {
    engine
        .verify_conservation()
        .expect("all deck cards must be conserved uniquely");
}

fn collect_card_ids_in_json(v: &Value, out: &mut HashSet<CardId>) {
    match v {
        Value::Object(map) => {
            // Match serialized `Card { id, deck_index, face }` objects.
            if let (Some(Value::Number(id)), Some(Value::Object(_))) =
                (map.get("id"), map.get("face"))
            {
                if let Some(cid) = id.as_u64() {
                    out.insert(cid as CardId);
                }
            }
            for val in map.values() {
                collect_card_ids_in_json(val, out);
            }
        }
        Value::Array(arr) => {
            for item in arr {
                collect_card_ids_in_json(item, out);
            }
        }
        _ => {}
    }
}

fn assert_secrecy(engine: &PitchEngine) {
    let public_burns: HashSet<_> = engine
        .private_exchange
        .iter()
        .flat_map(|detail| detail.burned_cards.iter().map(|c| c.id))
        .collect();
    let spec_view = engine.view_for(None);
    let mut spec_cards = HashSet::new();
    assert!(spec_view.state["rules"]["seed"].is_null());
    collect_card_ids_in_json(&spec_view.state, &mut spec_cards);
    assert!(public_burns.is_subset(&spec_cards));
    let private_all: HashSet<CardId> = engine
        .hands
        .iter()
        .flat_map(|h| h.iter().map(|c| c.id))
        .filter(|id| Some(*id) != engine.reveals.showing_off)
        .chain(engine.stock.iter().map(|c| c.id))
        .chain(engine.discards.iter().map(|c| c.id).filter(|id| !public_burns.contains(id)))
        .collect();
    for cid in &private_all {
        assert!(
            !spec_cards.contains(cid),
            "Spectator view leaked private card {cid}!"
        );
    }
    assert_eq!(spec_view.state["your_hand"].as_array().unwrap().len(), 0);
    assert!(spec_view.state["your_exchange"].is_null());
    assert_eq!(spec_view.legal_actions["allowed"], json!([]));

    // Each seated player sees ONLY their own hand — never another seat's hand or stock.
    for (idx, seat_id) in engine.seats.iter().enumerate() {
        let view = engine.view_for(Some(seat_id.clone()));
        let aside = &view.state["your_exchange"]["set_aside_card_ids"];
        for id in aside.as_array().unwrap() {
            assert!(engine.hands[idx].iter().any(|c| c.id == *id));
        }
        assert_eq!(view.state["current_trick"], spec_view.state["current_trick"]);
        assert_eq!(view.state["completed_tricks"], spec_view.state["completed_tricks"]);
        let play = view.legal_actions["allowed"]
            .as_array()
            .unwrap()
            .iter()
            .find(|a| a.get("burns_by_play").is_some());
        let allowed = view.legal_actions["allowed"].as_array().unwrap();
        let announce = allowed.iter().any(|a| a["action"] == "announce_out");
        assert_eq!(announce, engine.can_announce_out(idx));
        if announce {
            assert!(play.is_none());
        } else if engine.phase == PitchPhase::Play && idx == engine.turn_idx {
            let play = play.expect("active player must see their own preview");
            let previews = play["burns_by_play"].as_object().unwrap();
            let ids = play["playable_card_ids"].as_array().unwrap();
            assert_eq!(previews.len(), ids.len());
            let hand = &engine.hands[idx];
            for id in ids {
                assert_eq!(&previews[&id.to_string()], aside);
                let burns = previews[&id.to_string()].as_array().unwrap();
                assert_eq!(
                    burns.len(),
                    hand.len().saturating_sub(engine.rules.keep_cards)
                );
                for burn in burns {
                    assert_ne!(burn, id);
                    assert!(hand.iter().any(|c| c.id == *burn));
                }
            }
        } else {
            assert!(
                play.is_none(),
                "non-acting seat received a private burn preview"
            );
        }
        let mut visible = HashSet::new();
        collect_card_ids_in_json(&view.state, &mut visible);
        for (other_idx, other_hand) in engine.hands.iter().enumerate() {
            if other_idx == idx {
                continue;
            }
            for card in other_hand {
                if Some(card.id) == engine.reveals.showing_off {
                    assert_eq!(view.state["showing_off"]["card"], json!(card));
                    continue;
                }
                assert!(
                    !visible.contains(&card.id),
                    "Seat {seat_id} leaked card {} from seat {}!",
                    card.id,
                    engine.seats[other_idx]
                );
            }
        }
        for card in &engine.stock {
            assert!(
                !visible.contains(&card.id),
                "Seat {seat_id} leaked stock card {}!",
                card.id
            );
        }
        let own_private_discards: HashSet<CardId> = engine
            .private_exchange
            .get(idx)
            .map(|pe| {
                pe.burned_cards
                    .iter()
                    .map(|c| c.id)
                    .chain(pe.kitty_cards.iter().map(|c| c.id))
                    .collect()
            })
            .unwrap_or_default();
        for card in &engine.discards {
            if own_private_discards.contains(&card.id) || public_burns.contains(&card.id) {
                continue;
            }
            assert!(
                !visible.contains(&card.id),
                "Seat {seat_id} leaked discarded card {}!",
                card.id
            );
        }

        // Unrevealed partner secrecy: non-partner seats never see partner_seat.
        if !engine.partner_revealed {
            assert!(
                view.state["partner_seat"].is_null(),
                "Unrevealed partner_seat leaked to {seat_id}!"
            );
            if Some(idx) != engine.partner_idx {
                assert_eq!(view.state["you_are_partner"], Value::Bool(false));
            }
        }
    }
}

fn choose_legal_discards(engine: &PitchEngine, seat_idx: usize) -> Vec<CardId> {
    let view = engine.view_for(Some(engine.seats[seat_idx].clone()));
    let options = &view.legal_actions["allowed"][0];
    assert_eq!(options["action"], "discard");
    let mut ids: Vec<CardId> =
        serde_json::from_value(options["discardable_card_ids"].clone()).unwrap();
    ids.truncate(options["min_cards"].as_u64().unwrap() as usize);
    ids
}

fn playable_ids(engine: &PitchEngine) -> Vec<CardId> {
    let view = engine.view_for(Some(engine.seats[engine.turn_idx].clone()));
    let play = &view.legal_actions["allowed"][0];
    assert_eq!(play["action"], "play_card");
    serde_json::from_value(play["playable_card_ids"].clone()).unwrap()
}

fn next_play(engine: &PitchEngine) -> Value {
    let view = engine.view_for(Some(engine.seats[engine.turn_idx].clone()));
    let choice = &view.legal_actions["allowed"][0];
    if choice["action"] == "announce_out" {
        assert!(engine.hands[engine.turn_idx].iter().all(|c| {
            !is_trump(c, engine.trump.unwrap(), engine.rules.points_mode)
        }));
        return choice.clone();
    }
    assert_eq!(choice["action"], "play_card");
    let ids = choice["playable_card_ids"].as_array().unwrap();
    assert!(!ids.is_empty());
    for id in ids {
        let card = engine.hands[engine.turn_idx].iter().find(|c| c.id == *id).unwrap();
        assert!(is_trump(card, engine.trump.unwrap(), engine.rules.points_mode));
    }
    json!({"action": "play_card", "card_id": ids[0]})
}

fn assert_five_hands(engine: &PitchEngine, trump: Suit) {
    let state = engine.view_for(None).state;
    let mut total = 0;
    for (i, hand) in engine.hands.iter().enumerate() {
        let trumps = hand.iter().filter(|c| is_trump(c, trump, PointsMode::Thirteen)).count();
        let summary = &engine.seat_exchange[i];
        assert_eq!(hand.len(), trumps.max(engine.rules.keep_cards));
        assert_eq!(summary.kept_initial + summary.drew_from_kitty, hand.len());
        assert_eq!(state["hand_counts"][&engine.seats[i]], hand.len());
        total += trumps;
    }
    assert_eq!(total, 17);
}

fn web_called_jack_deal(seed: u64, bidder: &str) -> PitchEngine {
    let rules = PitchRules { seed: Some(seed), ..PitchRules::default() };
    let mut game = PitchEngine::new(five_seats(), rules).unwrap();

    // Web Solo records a wasm32 seed. Reproduce its first deal in a native
    // test without changing how live native games shuffle or replay.
    let mut state = seed;
    game.stock = DeckSpec::PITCH_54.build();
    for i in (1..game.stock.len()).rev() {
        let j = (splitmix64_next(&mut state) as u32 as usize) % (i + 1);
        game.stock.swap(i, j);
    }
    game.hands.iter_mut().for_each(Vec::clear);
    game.deal_hands_from_stock();
    for seat in ["may", "frank", "jo", "sam", "grandpa"] {
        let action = if seat == bidder {
            json!({"action": "bid", "amount": 7})
        } else {
            json!({"action": "pass"})
        };
        game.apply_action(seat.into(), None, action).unwrap();
    }
    game.apply_action(
        bidder.into(),
        None,
        json!({"action": "choose_trump", "suit": "hearts", "call_partner_rank": "jack"}),
    )
    .unwrap();
    assert_five_hands(&game, Suit::Hearts);
    assert_card_conservation(&game);
    assert_secrecy(&game);
    game
}

fn assert_rejoins(game: &PitchEngine) {
    let restored = restore(game.snapshot()).unwrap();
    for viewer in game.seats.iter().cloned().map(Some).chain([None]) {
        assert_eq!(restored.view_for(viewer.clone()), game.view_for(viewer));
    }
}

#[test]
fn the_bidder_finding_the_called_jack_in_the_kitty_must_lead_it() {
    let mut game = web_called_jack_deal(64, "grandpa");
    let [jack, ace] = ["J♥", "A♥"].map(card_named);
    assert_eq!(game.private_exchange[0].kitty_cards.last(), Some(&jack));
    assert!(game.hands[0].contains(&ace));
    assert_eq!(playable_ids(&game), [jack.id]);
    assert_eq!(game.view_for(None).state["going_alone"], false);
    assert_eq!(game.view_for(Some("grandpa".into())).state["going_alone"], true);
    let before = game.snapshot();
    assert!(game.apply_action(
        "grandpa".into(), None, json!({"action":"play_card", "card_id":ace.id})
    ).is_err());
    assert_eq!(game.snapshot(), before);
    game.apply_action("grandpa".into(), None, next_play(&game)).unwrap();
    let public = game.view_for(None).state;
    assert_eq!(public["current_trick"][0]["card"], json!(jack));
    assert_eq!(public["going_alone"], true);
    assert_eq!(public["bidding_team"], json!(["grandpa"]));
    assert_rejoins(&game);
}

#[test]
fn a_real_deal_keeps_the_surprise_until_the_last_opponent_opens_their_hand() {
    let mut game = web_called_jack_deal(11_393_515, "sam");
    game.scores.insert("sam".into(), 43);
    game.scores.insert("may".into(), 50);
    game.scores.insert("frank".into(), 51);
    let public = game.view_for(None).state;
    for (i, seat) in game.seats.iter().enumerate() {
        assert_eq!(public["hand_counts"][seat], 6);
        if i != 4 {
            assert_eq!(public["seat_exchange"][seat], public["seat_exchange"]["frank"]);
            assert_eq!(public["exchange_log"][i]["kept_cards"], 6);
            assert!(public["exchange_log"][i].get("kept_trumps").is_none());
        }
    }
    assert_eq!(game.hands[2].iter().filter(|c| {
        !is_trump(c, Suit::Hearts, PointsMode::Thirteen)
    }).count(), 4);
    assert_eq!(game.seat_exchange[2].discarded_offsuit, 3);

    let play = |game: &mut PitchEngine, seat: &str, label: &str| {
        assert_eq!(game.seats[game.turn_idx], seat);
        let action = if label == "out" {
            json!({"action": "announce_out"})
        } else {
            json!({"action": "play_card", "card_id": card_named(label).id})
        };
        game.apply_action(seat.into(), Some(game.version()), action).unwrap();
        assert_card_conservation(game);
        assert_secrecy(game);
    };
    play(&mut game, "sam", "7♥");
    play(&mut game, "grandpa", "A♥");
    assert!(!game.partner_revealed);
    assert_eq!(playable_ids(&game), [card_named("J♥").id]);
    let before = game.snapshot();
    assert!(game.apply_action(
        "may".into(), None, json!({"action":"play_card", "card_id":card_named("9♥").id})
    ).is_err());
    assert_eq!(game.snapshot(), before);
    play(&mut game, "may", "J♥");
    assert_eq!(game.view_for(None).state["partner_seat"], "may");
    play(&mut game, "frank", "2♥");
    play(&mut game, "jo", "Lo☆");
    let before = game.snapshot();
    for seat in ["jo", "grandpa"] {
        assert!(game.apply_action(seat.into(), None, json!({"action":"announce_out"})).is_err());
    }
    assert_eq!(game.snapshot(), before);
    play(&mut game, "grandpa", "10♥");
    play(&mut game, "may", "9♥");
    play(&mut game, "frank", "3♦");
    assert_eq!(game.view_for(None).state["hand_counts"]["jo"], 5);
    play(&mut game, "jo", "out");
    play(&mut game, "sam", "Q♥");
    play(&mut game, "sam", "J♦");
    play(&mut game, "grandpa", "4♥");
    play(&mut game, "may", "Hi★");
    let public = game.view_for(None).state;
    assert_eq!(public["hand_counts"]["frank"], 4);
    assert_eq!(public["out_hands"].as_array().unwrap().len(), 1);
    assert!(game.hands[2].contains(&card_named("A♣")));
    assert!(game.off_aces(2).is_empty(), "a teammate is still holding cards");

    // Trade a hidden off-suit for a trump. Everyone outside that swap must
    // see identical counts, exchange, turn, history, actions and summary.
    let mut still_in: PitchEngine = serde_json::from_value(game.snapshot()).unwrap();
    let five = still_in.hands[1].iter().position(|c| *c == card_named("5♥")).unwrap();
    let [_, may, frank, ..] = still_in.hands.as_mut_slice() else { unreachable!() };
    std::mem::swap(&mut may[five], &mut frank[0]);
    assert_eq!(next_play(&still_in)["action"], "play_card");
    assert_eq!(next_play(&game)["action"], "announce_out");
    for viewer in [None, Some("grandpa".into()), Some("jo".into()), Some("sam".into())] {
        assert_eq!(game.view_for(viewer.clone()), still_in.view_for(viewer));
    }
    play(&mut game, "frank", "out");
    play(&mut game, "sam", "K♥");

    let ace = card_named("A♦");
    let show = json!({"action": "show_off_card", "card_id": ace.id});
    let holder = game.view_for(Some("grandpa".into()));
    assert_eq!(holder.legal_actions["allowed"][0], json!({"action": "announce_out"}));
    assert_eq!(holder.legal_actions["allowed"][1],
        json!({"action": "show_off_card", "card_ids": [ace.id]}));
    let public = game.view_for(None);
    assert_eq!(public.active_seats, ["grandpa"]);
    assert_eq!(public.state["hand_counts"]["grandpa"], 3);
    assert_eq!(public.state["hand_counts"]["may"], 3);
    assert!(public.state["showing_off"].is_null());
    assert!(public.state["laid_hands"].as_array().unwrap().is_empty());
    let before = game.snapshot();
    for (seat, action) in [
        ("grandpa", json!({"action":"play_card", "card_id":ace.id})),
        ("grandpa", json!({"action":"show_off_card", "card_id":card_named("J♣").id})),
        ("may", show.clone()),
    ] {
        assert!(game.apply_action(seat.into(), None, action).is_err());
        assert_eq!(game.snapshot(), before);
    }

    let mut direct = restore(before).unwrap();
    direct.apply_action("grandpa".into(), None, json!({"action": "announce_out"})).unwrap();
    game.apply_action("grandpa".into(), None, show.clone()).unwrap();
    let shown = game.view_for(None);
    assert_eq!(shown.active_seats, public.active_seats);
    for key in ["hand_counts", "current_trick", "completed_tricks", "out_hands", "laid_hands"] {
        assert_eq!(shown.state[key], public.state[key]);
    }
    assert_eq!(shown.state["showing_off"], json!({"seat":"grandpa","card":ace}));
    let own = game.view_for(Some("grandpa".into()));
    assert_eq!(own.state["showing_off"], shown.state["showing_off"]);
    assert_eq!(own.state["your_hand"], holder.state["your_hand"]);
    assert_eq!(own.legal_actions["allowed"][0]["action"], "announce_out");
    assert!(!own.legal_actions["allowed"].as_array().unwrap().iter()
        .any(|a| a["action"] == "show_off_card"));
    assert!(game.apply_action("grandpa".into(), None, show.clone()).is_err());
    assert_rejoins(&game);
    assert_secrecy(&game);

    rewind_with_host(&mut game, "sam");
    assert_eq!(game.view_for(None).state["showing_off"], Value::Null);
    assert_eq!(game.view_for(None).state["out_hands"], public.state["out_hands"]);
    game.apply_action("grandpa".into(), None, show).unwrap();
    let mut resumed = restore(game.snapshot()).unwrap();
    resumed.apply_action("grandpa".into(), None, json!({"action":"announce_out"})).unwrap();
    play(&mut game, "grandpa", "out");
    assert_rejoins(&game);
    assert_eq!(resumed.view_for(None), game.view_for(None));
    let end = game.view_for(None);
    for key in ["last_ledger", "out_hands", "laid_hands", "completed_tricks", "winner"] {
        assert_eq!(end.state[key], direct.view_for(None).state[key]);
    }
    assert!(end.state["showing_off"].is_null());
    assert_eq!(game.reveals.out_hands.len(), 3);
    assert_eq!(game.reveals.out_hands[2].seat, "grandpa");
    assert!(game.reveals.out_hands[2].cards.contains(&ace));
    assert_eq!(game.reveals.laid_hands.len(), 2);
    assert_eq!(game.reveals.laid_hands[0].seat, "may");
    assert_eq!(game.reveals.laid_hands[0].cards.len(), 3);
    assert_eq!(game.reveals.laid_hands[1].seat, "sam");
    assert_eq!(game.reveals.laid_hands[1].cards.len(), 2);
    assert!(game.hands.iter().all(Vec::is_empty));
    assert_eq!(game.completed_tricks.len(), 4);
    assert_eq!(game.completed_tricks[3].plays.len(), 1);
    assert_eq!(game.completed_tricks[3].plays[0].card, card_named("K♥"));
    let ledger = game.last_ledger.as_ref().unwrap();
    assert_eq!((ledger.bidding_team_points, ledger.defending_team_points), (9, 4));
    assert_eq!(ledger.total_awarded_points, 13);
    assert_eq!(ledger.bid_amount, 7);
    assert!(ledger.bid_made);
    assert_eq!(ledger.partner.as_deref(), Some("may"));
    assert!(ledger.awards.iter().all(|a| a.card != Some(ace)));
    for (label, seat) in [("2♥", "frank"), ("3♥", "may")] {
        let award = ledger.awards.iter().find(|a| a.card == Some(card_named(label))).unwrap();
        assert_eq!(award.won_by.as_deref(), Some(seat));
    }
    assert_eq!(end.scores["sam"], 52);
    assert_eq!(end.scores["may"], 59);
    assert_eq!(end.scores["frank"], 55);
    assert_eq!(end.state["winner"], "sam");
    assert!(end.finished);
}

#[test]
fn trump_ranking_order_is_strictly_17_cards() {
    let deck = DeckSpec::PITCH_54.build();
    let trump = Suit::Hearts;
    let mut trumps: Vec<(u8, String)> = deck
        .iter()
        .filter_map(|c| trump_strength(c, trump, PointsMode::Thirteen).map(|s| (s, c.short_label())))
        .collect();
    trumps.sort_by(|a, b| b.0.cmp(&a.0));
    let labels: Vec<&str> = trumps.iter().map(|(_, l)| l.as_str()).collect();
    assert_eq!(
        labels,
        vec![
            "A♥", "K♥", "Q♥", "J♥", "J♦", "Hi★", "Lo☆", "10♥", "9♥", "8♥", "7♥", "6♥", "5♥",
            "4♥", "3♥", "3♦", "2♥"
        ]
    );
}

#[test]
fn full_five_handed_hand_scoring_rewind_and_snapshot_roundtrip() {
    let mut rules = PitchRules::default();
    rules.enable_cut_ritual = true;
    rules.seed = Some(42);
    let mut engine = PitchEngine::new(five_seats(), rules).unwrap();
    assert_card_conservation(&engine);
    assert_secrecy(&engine);

    // 1. Cut ritual (cutter is right of dealer: sam)
    let v0 = engine.view_for(Some("sam".into()));
    assert_eq!(v0.phase, "cut");
    assert_eq!(v0.active_seats, vec!["sam".to_string()]);
    assert_eq!(v0.state["stock_count"], 54);

    let r = engine
        .apply_action(
            "sam".into(),
            Some(engine.version()),
            json!({"action": "cut", "top_half_toward_dealer": true}),
        )
        .unwrap();
    assert_eq!(r.event, "deck_cut_and_dealt");
    assert_card_conservation(&engine);
    assert_secrecy(&engine);

    // 2. Auction: may bids 7, frank passes, jo bids 8, sam passes, grandpa passes -> jo wins at 8!
    for (seat, act) in [
        ("may", json!({"action": "bid", "amount": 7})),
        ("frank", json!({"action": "pass"})),
        ("jo", json!({"action": "bid", "amount": 8})),
        ("sam", json!({"action": "pass"})),
        ("grandpa", json!({"action": "pass"})),
    ] {
        engine
            .apply_action(seat.into(), Some(engine.version()), act)
            .unwrap();
        assert_card_conservation(&engine);
        assert_secrecy(&engine);
    }

    // 3. Choose trump & partner (pick a trump suit where someone ELSE holds the Ace so we verify hidden->revealed partner!)
    let jo_idx = engine.seat_index("jo").unwrap();
    let chosen_suit = Suit::ALL
        .into_iter()
        .find(|&s| {
            // Ensure another seat holds Ace of s (not jo and not in stock).
            engine.hands.iter().enumerate().any(|(i, h)| {
                i != jo_idx
                    && h.iter().any(|c| {
                        matches!(c.face, CardFace::Standard { suit, rank } if suit == s && rank == Rank::Ace)
                    })
            })
        })
        .expect("some suit has Ace held by a non-bidder");

    engine
        .apply_action(
            "jo".into(),
            Some(engine.version()),
            json!({"action": "choose_trump", "suit": chosen_suit, "call_partner_rank": "ace"}),
        )
        .unwrap();
    assert_card_conservation(&engine);
    assert_secrecy(&engine);

    let partner_idx = engine.partner_idx.expect("another seat holds the called Ace");
    let partner_seat = engine.seats[partner_idx].clone();
    assert_ne!(partner_seat, "jo");
    assert!(!engine.partner_revealed);

    // Non-partner seats and spectator must NOT see partner_seat before Ace is played!
    for s in &engine.seats {
        let v = engine.view_for(Some(s.clone()));
        assert!(v.state["partner_seat"].is_null());
        assert_eq!(v.state["you_are_partner"], Value::Bool(s == &partner_seat));
    }
    assert!(engine.view_for(None).state["partner_seat"].is_null());

    assert_eq!(engine.phase, PitchPhase::Play);
    assert!(
        !engine.exchange_log.is_empty(),
        "public exchange_log must explain what each seat kept/drew/burned"
    );
    assert_five_hands(&engine, chosen_suit);

    // Snapshot & restore mid-play round-trip check!
    let snap = engine.snapshot();
    let restored = restore(snap).unwrap();
    assert_eq!(restored.version(), engine.version());
    assert_eq!(
        restored.view_for(Some("jo".into())).state["your_hand"],
        engine.view_for(Some("jo".into())).state["your_hand"]
    );

    // Test agreed rewind on the very first card play!
    let pre_play_version = engine.version();
    let leader = engine.seats[engine.turn_idx].clone();
    let first_card = playable_ids(&engine)[0];
    engine
        .apply_action(
            leader.clone(),
            Some(pre_play_version),
            json!({"action": "play_card", "card_id": first_card}),
        )
        .unwrap();
    assert_eq!(engine.current_trick.len(), 1);
    assert_card_conservation(&engine);

    // Leader proposes rewind; host ("grandpa") approves -> host + proposer rewinds 1 play!
    let proposer = leader.clone();
    engine
        .apply_action(
            proposer.clone(),
            Some(engine.version()),
            json!({"action": "propose_rewind", "reason": "misclick"}),
        )
        .unwrap();
    let approver = if proposer == "grandpa" {
        "may"
    } else {
        "grandpa"
    };
    let rew = engine
        .apply_action(
            approver.into(),
            Some(engine.version()),
            json!({"action": "approve_rewind"}),
        )
        .unwrap();
    if rew.event != "rewound" {
        // If proposer was host, need majority (3 of 5).
        engine
            .apply_action(
                "frank".into(),
                Some(engine.version()),
                json!({"action": "approve_rewind"}),
            )
            .unwrap();
    }
    assert_eq!(engine.current_trick.len(), 0);
    assert!(engine.version() > pre_play_version);
    assert_card_conservation(&engine);

    // Check what a returning player can reconstruct after each play.
    let mut played = Vec::new();
    let mut saw_reveal = false;
    while engine.phase == PitchPhase::Play {
        let turn = engine.turn_idx;
        let seat = engine.seats[turn].clone();
        let action = next_play(&engine);
        let was_revealed = engine.partner_revealed;
        if let Some(card_id) = action.get("card_id") {
            played.push((seat.clone(), card_id.clone()));
        }
        engine.apply_action(seat, Some(engine.version()), action).unwrap();
        let restored = restore(engine.snapshot()).unwrap();
        let public = restored.view_for(None).state;
        let history = public["completed_tricks"].as_array().unwrap();
        assert_eq!(history.last().unwrap_or(&Value::Null), &public["last_trick"]);
        let visible: Vec<_> = history
            .iter()
            .flat_map(|t| t["plays"].as_array().unwrap())
            .chain(public["current_trick"].as_array().unwrap())
            .map(|p| (p["seat"].as_str().unwrap().to_string(), p["card"]["id"].clone()))
            .collect();
        assert_eq!(visible, played);
        assert_eq!(
            public["completed_tricks"],
            engine.view_for(Some(partner_seat.clone())).state["completed_tricks"]
        );
        if !was_revealed && engine.partner_revealed {
            saw_reveal = true;
            // Now every seat and spectator sees partner_seat!
            assert_eq!(
                engine.view_for(None).state["partner_seat"],
                Value::String(partner_seat.clone())
            );
        }
        assert_card_conservation(&engine);
        assert_secrecy(&engine);
    }
    assert!(saw_reveal, "partner must be revealed when called Ace is played");
    assert_eq!(engine.phase, PitchPhase::HandSummary);

    // 6. Inspect 13-point scoring ledger: total awarded points MUST equal 13!
    let ledger = engine.last_ledger.as_ref().expect("ledger populated");
    assert_eq!(ledger.awards.len(), 9);
    assert_eq!(
        ledger.total_awarded_points, 13,
        "all 13 points must be awarded: {:?}",
        ledger.awards
    );
    assert_eq!(
        ledger.bidding_team_points + ledger.defending_team_points,
        13
    );

    // 7. Next hand rotates dealer cleanly!
    let old_dealer = engine.dealer_idx;
    engine
        .apply_action(
            "grandpa".into(),
            Some(engine.version()),
            json!({"action": "next_hand"}),
        )
        .unwrap();
    assert_eq!(engine.dealer_idx, (old_dealer + 1) % 5);
    assert_eq!(engine.hand_number, 2);
    assert_eq!(engine.phase, PitchPhase::Cut);
    assert_eq!(engine.view_for(None).state["completed_tricks"], json!([]));
    assert_card_conservation(&engine);
}

#[test]
fn bad_actions_are_atomic_with_zero_state_mutation() {
    let mut rules = PitchRules::default();
    rules.enable_cut_ritual = false;
    rules.trump_only = false;
    rules.seed = Some(77);
    let mut engine = PitchEngine::new(five_seats(), rules).unwrap();
    let before = engine.snapshot();

    // Stale version rejected.
    let err = engine
        .apply_action("may".into(), Some(999), json!({"action": "pass"}))
        .unwrap_err();
    assert!(matches!(err, ActionError::StaleVersion(_)));
    assert_eq!(engine.snapshot(), before);

    // Spectator rejected.
    let err = engine
        .apply_action("intruder".into(), Some(engine.version()), json!({"action": "pass"}))
        .unwrap_err();
    assert!(matches!(err, ActionError::Unauthorized(_)));
    assert_eq!(engine.snapshot(), before);

    // Wrong turn rejected.
    let err = engine
        .apply_action("grandpa".into(), Some(engine.version()), json!({"action": "pass"}))
        .unwrap_err();
    assert!(matches!(err, ActionError::NotYourTurn(_)));
    assert_eq!(engine.snapshot(), before);

    // Out-of-range bid rejected.
    let err = engine
        .apply_action(
            "may".into(),
            Some(engine.version()),
            json!({"action": "bid", "amount": 2}),
        )
        .unwrap_err();
    assert!(matches!(err, ActionError::IllegalMove(_)));
    assert_eq!(engine.snapshot(), before);

    // Advance into Play and test illegal follow-suit rejection!
    engine
        .apply_action(
            "may".into(),
            Some(engine.version()),
            json!({"action": "bid", "amount": 6}),
        )
        .unwrap();
    for s in ["frank", "jo", "sam", "grandpa"] {
        engine
            .apply_action(s.into(), Some(engine.version()), json!({"action": "pass"}))
            .unwrap();
    }
    engine
        .apply_action(
            "may".into(),
            Some(engine.version()),
            json!({"action": "choose_trump", "suit": "hearts", "call_partner_rank": "alone"}),
        )
        .unwrap();
    for i in 0..5 {
        let s = engine.seats[i].clone();
        let d = choose_legal_discards(&engine, i);
        engine
            .apply_action(s, Some(engine.version()), json!({"action": "discard", "card_ids": d}))
            .unwrap();
    }
    assert_eq!(engine.phase, PitchPhase::Play);

    // Find a trick moment where the active seat has BOTH legal and illegal cards.
    let mut tested_illegal_follow = false;
    while engine.phase == PitchPhase::Play {
        let turn = engine.turn_idx;
        let seat = engine.seats[turn].clone();
        let legal = playable_ids(&engine);
        if !tested_illegal_follow {
            if let Some(illegal_card) = engine.hands[turn]
                .iter()
                .find(|c| !legal.contains(&c.id))
                .map(|c| c.id)
            {
                let snap_before = engine.snapshot();
                let err = engine
                    .apply_action(
                        seat.clone(),
                        Some(engine.version()),
                        json!({"action": "play_card", "card_id": illegal_card}),
                    )
                    .unwrap_err();
                assert!(matches!(err, ActionError::IllegalMove(_)));
                assert_eq!(engine.snapshot(), snap_before);
                tested_illegal_follow = true;
            }
        }
        engine
            .apply_action(
                seat,
                Some(engine.version()),
                json!({"action": "play_card", "card_id": legal[0]}),
            )
            .unwrap();
    }
    assert!(tested_illegal_follow, "expected to exercise illegal follow-suit check");
}

#[test]
fn low_to_captor_vs_low_to_holder_and_partner_in_bidder_hand() {
    // Test low_to_captor = false vs true with identical seed!
    let run_with_low_rule = |low_to_captor: bool| -> PointAward {
        let mut rules = PitchRules::default();
        rules.enable_cut_ritual = false;
        rules.low_to_captor = low_to_captor;
        rules.seed = Some(101);
        let mut engine = PitchEngine::new(five_seats(), rules).unwrap();

        engine
            .apply_action(
                "may".into(),
                Some(engine.version()),
                json!({"action": "bid", "amount": 5}),
            )
            .unwrap();
        for s in ["frank", "jo", "sam", "grandpa"] {
            engine
                .apply_action(s.into(), Some(engine.version()), json!({"action": "pass"}))
                .unwrap();
        }
        // Pick a card that may holds (after stock pickup) so bidder plays alone!
        engine
            .apply_action(
                "may".into(),
                Some(engine.version()),
                json!({"action": "choose_trump", "suit": "spades", "call_partner_rank": "ace"}),
            )
            .unwrap();
        assert_eq!(engine.phase, PitchPhase::Play);
        while engine.phase == PitchPhase::Play {
            let turn = engine.turn_idx;
            let s = engine.seats[turn].clone();
            engine.apply_action(s, Some(engine.version()), next_play(&engine)).unwrap();
        }
        engine
            .last_ledger
            .unwrap()
            .awards
            .into_iter()
            .find(|a| a.category == "low")
            .unwrap()
    };

    let low_captor = run_with_low_rule(true);
    let low_holder = run_with_low_rule(false);
    assert_eq!(low_captor.card, low_holder.card);
    assert_eq!(low_holder.won_by, low_holder.played_by);
    assert!(low_captor.won_by.is_some());
}

#[test]
fn all_pass_redeals_and_stick_dealer_enforces_bid() {
    // Without stick_dealer: all pass -> redeal with next dealer.
    let mut rules = PitchRules::default();
    rules.enable_cut_ritual = false;
    rules.stick_dealer = false;
    rules.seed = Some(5);
    let mut engine = PitchEngine::new(five_seats(), rules).unwrap();
    assert_eq!(engine.dealer_idx, 0);
    for s in ["may", "frank", "jo", "sam", "grandpa"] {
        let res = engine
            .apply_action(s.into(), Some(engine.version()), json!({"action": "pass"}))
            .unwrap();
        if s == "grandpa" {
            assert_eq!(res.event, "all_passed_redealt");
        }
    }
    assert_eq!(engine.dealer_idx, 1);
    assert_eq!(engine.phase, PitchPhase::Auction);
    assert_card_conservation(&engine);

    // With stick_dealer: dealer cannot pass if everyone else passed.
    let mut stuck_rules = PitchRules::default();
    stuck_rules.enable_cut_ritual = false;
    stuck_rules.stick_dealer = true;
    stuck_rules.seed = Some(5);
    let mut stuck = PitchEngine::new(five_seats(), stuck_rules).unwrap();
    for s in ["may", "frank", "jo", "sam"] {
        stuck
            .apply_action(s.into(), Some(stuck.version()), json!({"action": "pass"}))
            .unwrap();
    }
    let err = stuck
        .apply_action("grandpa".into(), Some(stuck.version()), json!({"action": "pass"}))
        .unwrap_err();
    assert!(matches!(err, ActionError::IllegalMove(_)));
    stuck
        .apply_action(
            "grandpa".into(),
            Some(stuck.version()),
            json!({"action": "bid", "amount": 5}),
        )
        .unwrap();
    assert_eq!(stuck.phase, PitchPhase::ChooseTrumpAndPartner);
}

#[test]
fn four_player_kitty_and_six_player_variants() {
    // 4-player 10-point Pitch enters Kitty phase (4*9=36 dealt, 18 in kitty, bidder auto-fills to 6).
    let mut rules4 = PitchRules::default();
    rules4.points_mode = PointsMode::Ten;
    rules4.enable_cut_ritual = false;
    rules4.call_partner = false;
    rules4.seed = Some(19);
    let mut e4 = PitchEngine::new(four_seats(), rules4).unwrap();
    assert_card_conservation(&e4);

    e4.apply_action("east".into(), Some(e4.version()), json!({"action": "bid", "amount": 6}))
        .unwrap();
    for s in ["south", "west", "north"] {
        e4.apply_action(s.into(), Some(e4.version()), json!({"action": "pass"}))
            .unwrap();
    }
    e4.apply_action(
        "east".into(),
        Some(e4.version()),
        json!({"action": "choose_trump", "suit": "clubs"}),
    )
    .unwrap();
    // Auto-fill ran for East (bidder) until holding 6 trumps (or kitty empty).
    assert_eq!(e4.phase, PitchPhase::Kitty);
    assert_eq!(e4.kitty_holder, Some(1)); // east
    assert_eq!(e4.hands[1].len(), 6);
    assert!(e4.stock.len() < 18);
    assert_card_conservation(&e4);
    assert_secrecy(&e4);

    // Pass kitty to partner (West = idx 3); West auto-fills to 6 (or kitty empties).
    e4.apply_action("east".into(), Some(e4.version()), json!({"action": "kitty_pass"}))
        .unwrap();
    assert_card_conservation(&e4);
    assert_secrecy(&e4);
    // The entire kitty must be exhausted; stopping early while cards remain is illegal.
    if e4.phase == PitchPhase::Kitty && !e4.stock.is_empty() {
        let holder = e4.seats[e4.kitty_holder.unwrap()].clone();
        assert!(e4
            .apply_action(holder.clone(), Some(e4.version()), json!({"action": "kitty_done"}))
            .is_err());
        while e4.phase == PitchPhase::Kitty {
            let h = e4.seats[e4.kitty_holder.unwrap()].clone();
            e4.apply_action(h, Some(e4.version()), json!({"action": "kitty_draw"}))
                .unwrap();
        }
    }
    assert_eq!(e4.stock.len(), 0, "entire 4-player kitty must be exhausted");
    assert_eq!(e4.phase, PitchPhase::Play);
    assert_eq!(e4.hands.iter().map(Vec::len).sum::<usize>(), 16);
    for h in &e4.hands {
        assert!(h.iter().all(|c| is_trump(c, Suit::Clubs, PointsMode::Ten)));
    }
    assert_card_conservation(&e4);

    // 6-player 13-point Pitch (6*9 = 54, 0 stock)
    let mut rules6 = PitchRules::default();
    rules6.enable_cut_ritual = false;
    rules6.call_partner = false;
    rules6.seed = Some(23);
    let e6 = PitchEngine::new(six_seats(), rules6).unwrap();
    assert_eq!(e6.stock.len(), 0);
    assert_card_conservation(&e6);
    assert_secrecy(&e6);

    // Classic 3-point Pitch (52-card deck)
    let mut rules3 = PitchRules::default();
    rules3.points_mode = PointsMode::Three;
    rules3.enable_cut_ritual = false;
    rules3.call_partner = false;
    rules3.seed = Some(31);
    let e3 = PitchEngine::new(four_seats(), rules3).unwrap();
    assert_eq!(e3.rules.effective_max_bid(), 3);
    assert_card_conservation(&e3);
}

#[test]
fn four_point_pitch_plays_all_six_cards_and_keeps_the_stock_private() {
    for (seats, call_from_stock) in [
        (four_seats(), false),
        (five_seats(), false),
        (five_seats(), true),
    ] {
        let players = seats.len();
        let mut game = create(
            seats.clone(),
            json!({
                "points_mode": "three", "award_game_point": true, "target_score": 11,
                "deal_cards": 6, "keep_cards": 6, "trump_only": false,
                "min_bid": 2, "max_bid": 4, "allow_moon": false,
                "call_partner": players == 5, "enable_cut_ritual": false, "seed": 42
            }),
        )
        .unwrap();
        let deal = game.snapshot();
        let stock = &deal["stock"];
        assert_eq!(stock.as_array().unwrap().len(), 52 - 6 * players);
        let bidder = &seats[1];
        let opening = game.view_for(Some(bidder.clone()));
        assert_eq!(opening.phase, "auction");
        assert_eq!(opening.state["your_hand"].as_array().unwrap().len(), 6);
        assert!(opening.legal_actions["allowed"].as_array().unwrap().contains(
            &json!({"action": "bid", "min_amount": 2, "max_amount": 4})
        ));
        game.apply_action(bidder.clone(), None, json!({"action": "bid", "amount": 2}))
            .unwrap();
        for seat in seats.iter().cycle().skip(2).take(players - 1) {
            game.apply_action(seat.clone(), None, json!({"action":"pass"})).unwrap();
        }
        let called = if call_from_stock { &stock[0] } else { &deal["hands"][3][0] };
        let mut choice = json!({"action": "choose_trump", "suit": called["face"]["suit"]});
        if players == 5 {
            choice["call_partner_rank"] = called["face"]["rank"].clone();
        }
        game.apply_action(bidder.clone(), None, choice).unwrap();
        let play = game.view_for(Some(bidder.clone()));
        assert_eq!(play.phase, "play");
        assert_eq!(play.active_seats, vec![bidder.clone()]);
        assert_eq!(play.state["going_alone"], false);
        assert_eq!(play.state["exchange_log"], json!([]));
        assert_eq!(game.snapshot()["hands"], deal["hands"]);
        assert_eq!(game.snapshot()["stock"], *stock);
        if players == 5 {
            assert!(play.state["partner_seat"].is_null());
            assert_eq!(game.view_for(Some(seats[3].clone())).state["you_are_partner"], !call_from_stock);
        } else {
            assert_eq!(play.state["partner_seat"], seats[3]);
        }
        game = restore(game.snapshot()).unwrap();
        for _ in 0..6 * players {
            let seat = game.view_for(None).active_seats[0].clone();
            let view = game.view_for(Some(seat.clone()));
            let card = &view.legal_actions["allowed"][0]["playable_card_ids"][0];
            game.apply_action(seat, Some(view.version), json!({"action":"play_card","card_id":card})).unwrap();
        }
        let summary = game.view_for(None);
        assert_eq!(summary.phase, "hand_summary");
        assert_eq!(summary.state["completed_tricks"].as_array().unwrap().len(), 6);
        assert_eq!(summary.state["going_alone"], call_from_stock);
        let ledger = &summary.state["last_ledger"];
        let partner = (!call_from_stock).then_some(&seats[3]);
        assert_eq!(ledger["partner"], json!(partner));
        assert_eq!(ledger["awards"].as_array().unwrap().len(), 4);
        assert_eq!(game.snapshot()["stock"], *stock);
        assert_eq!(game.snapshot()["discards"], json!([]));
    }
}

#[test]
fn four_point_low_and_game_decide_the_race_to_eleven() {
    // East takes High and Jack in the first trick. South plays Low.
    // The defenders win Game on pips captured in the other three suits.
    let hands = [
        ["J♥", "A♣", "7♦", "6♠", "4♣", "2♦"],
        ["K♥", "2♣", "10♦", "Q♠", "5♣", "3♦"],
        ["4♥", "10♣", "K♦", "A♠", "J♣", "A♦"],
        ["9♥", "3♣", "Q♦", "10♠", "6♣", "J♦"],
    ];
    for (low_to_captor, must_bid_to_win) in [(false, true), (false, false), (true, true)] {
        let rules = PitchRules {
            points_mode: PointsMode::Three,
            award_game_point: true,
            target_score: 11,
            deal_cards: 6,
            min_bid: 2,
            enable_cut_ritual: false,
            low_to_captor,
            must_bid_to_win,
            ..PitchRules::default()
        };
        let mut game = PitchEngine::new(four_seats(), rules).unwrap();
        game.stock = DeckSpec::STANDARD_52.build();
        for (i, labels) in hands.iter().enumerate() {
            game.scores.insert(game.seats[i].clone(), if i % 2 == 1 { 7 } else { 10 });
            game.hands[i] = labels.iter().map(|label| {
                let pos = game.stock.iter().position(|c| c.short_label() == *label).unwrap();
                game.stock.swap_remove(pos)
            }).collect();
        }
        game.apply_action("east".into(), None, json!({"action": "bid", "amount": 2})).unwrap();
        for seat in ["south", "west", "north"] {
            game.apply_action(seat.into(), None, json!({"action":"pass"})).unwrap();
        }
        game.apply_action("east".into(), None, json!({"action":"choose_trump", "suit":"hearts"})).unwrap();
        for _ in 0..24 {
            let seat = game.seats[game.turn_idx].clone();
            let card = game.hands[game.turn_idx][0];
            game.apply_action(seat, None, json!({"action":"play_card", "card_id":card.id})).unwrap();
        }
        let ledger = game.last_ledger.as_ref().unwrap();
        let award = |key: &str| ledger.awards.iter().find(|a| a.category == key).unwrap();
        assert_eq!(award("high").card.unwrap().short_label(), "K♥");
        assert_eq!(award("low").card.unwrap().short_label(), "4♥");
        assert_eq!(award("low").won_by.as_deref(), Some(if low_to_captor { "east" } else { "south" }));
        assert_eq!(award("jack").team.as_deref(), Some("bidding"));
        assert_eq!(award("game").team.as_deref(), Some("defending"));
        assert_eq!(ledger.total_awarded_points, 4);
        assert_eq!(game.scores["east"], if low_to_captor { 10 } else { 9 });
        assert_eq!(game.scores["north"], if low_to_captor { 11 } else { 12 });
        assert_eq!(game.is_finished(), !must_bid_to_win);
    }
}

#[test]
fn bidder_holding_called_partner_card_plays_alone() {
    let mut rules = PitchRules::default();
    rules.enable_cut_ritual = false;
    rules.seed = Some(88);
    let mut engine = PitchEngine::new(five_seats(), rules).unwrap();

    engine
        .apply_action("may".into(), Some(engine.version()), json!({"action": "moon"}))
        .unwrap();
    assert_eq!(engine.phase, PitchPhase::ChooseTrumpAndPartner);

    // Pick a suit where `may` already holds a rank (say her first standard card).
    let (suit, rank_str) = engine.hands[1]
        .iter()
        .find_map(|c| match c.face {
            CardFace::Standard { suit, rank } => {
                let r = serde_json::to_value(rank).unwrap();
                Some((suit, r.as_str().unwrap().to_string()))
            }
            _ => None,
        })
        .unwrap();

    engine
        .apply_action(
            "may".into(),
            Some(engine.version()),
            json!({"action": "choose_trump", "suit": suit, "call_partner_rank": rank_str}),
        )
        .unwrap();
    assert!(engine.going_alone);
    assert!(engine.partner_idx.is_none());
    // Bidder knows they are going alone; other seats do NOT know yet until card is played!
    assert_eq!(
        engine.view_for(Some("may".into())).state["going_alone"],
        Value::Bool(true)
    );
    assert_eq!(
        engine.view_for(Some("frank".into())).state["going_alone"],
        Value::Bool(false)
    );
    assert_card_conservation(&engine);
}

#[test]
fn off_jack_off_three_and_jokers_follow_trump_suit_and_win_in_order() {
    let deck = DeckSpec::PITCH_54.build();
    let find_std = |s: Suit, r: Rank| {
        *deck
            .iter()
            .find(|c| matches!(c.face, CardFace::Standard { suit, rank } if suit == s && rank == r))
            .unwrap()
    };
    let hi_joker = *deck
        .iter()
        .find(|c| matches!(c.face, CardFace::Joker { joker: JokerKind::High }))
        .unwrap();
    let lo_joker = *deck
        .iter()
        .find(|c| matches!(c.face, CardFace::Joker { joker: JokerKind::Low }))
        .unwrap();

    let trump = Suit::Hearts;
    let off_jack = find_std(Suit::Diamonds, Rank::Jack);
    let off_three = find_std(Suit::Diamonds, Rank::Three);
    let heart_two = find_std(Suit::Hearts, Rank::Two);
    let heart_three = find_std(Suit::Hearts, Rank::Three);
    let heart_ten = find_std(Suit::Hearts, Rank::Ten);
    let heart_jack = find_std(Suit::Hearts, Rank::Jack);
    let spade_ace = find_std(Suit::Spades, Rank::Ace);
    let diamond_king = find_std(Suit::Diamonds, Rank::King);
    let club_ace = find_std(Suit::Clubs, Rank::Ace);

    // Effective suit checks: Off-Jack, Off-Three, Hi-Joker, Lo-Joker are ALL Hearts!
    assert_eq!(effective_suit(&off_jack, trump, PointsMode::Thirteen), Suit::Hearts);
    assert_eq!(effective_suit(&off_three, trump, PointsMode::Thirteen), Suit::Hearts);
    assert_eq!(effective_suit(&hi_joker, trump, PointsMode::Thirteen), Suit::Hearts);
    assert_eq!(effective_suit(&lo_joker, trump, PointsMode::Thirteen), Suit::Hearts);
    // Ordinary Diamonds remain Diamonds.
    assert_eq!(effective_suit(&diamond_king, trump, PointsMode::Thirteen), Suit::Diamonds);

    // Construct a clean controlled Play state (all-suits variant) to verify follow-suit enforcement & trick ranking.
    let mut rules = PitchRules::default();
    rules.enable_cut_ritual = false;
    rules.trump_only = false;
    rules.seed = Some(1);
    let mut engine = PitchEngine::new(five_seats(), rules).unwrap();
    engine.phase = PitchPhase::Play;
    engine.trump = Some(Suit::Hearts);
    engine.high_bidder = Some(0);
    engine.high_bid = Some(6);
    engine.turn_idx = 0;

    // Place specific cards in hands and rest in discards to preserve 54-card conservation.
    let used_ids: HashSet<CardId> = [
        heart_two.id,
        off_jack.id,
        spade_ace.id,
        hi_joker.id,
        lo_joker.id,
        off_three.id,
        club_ace.id,
        heart_three.id,
        heart_ten.id,
        heart_jack.id,
        diamond_king.id,
    ]
    .into_iter()
    .collect();
    engine.stock.clear();
    engine.discards = deck.into_iter().filter(|c| !used_ids.contains(&c.id)).collect();
    engine.hands = vec![
        vec![heart_two, diamond_king],
        vec![off_jack, spade_ace],
        vec![hi_joker, club_ace],
        vec![lo_joker, heart_ten],
        vec![off_three, heart_three],
    ];
    // Put heart_jack in discards so all 54 cards are accounted for.
    engine.discards.push(heart_jack);
    assert_card_conservation(&engine);

    // Trick 1: Grandpa leads 2♥ (trump).
    engine
        .apply_action("grandpa".into(), Some(engine.version()), json!({"action": "play_card", "card_id": heart_two.id}))
        .unwrap();
    // May holds Off-Jack (J♦) + A♠. Playing A♠ MUST fail because J♦ belongs to trump!
    let err = engine
        .apply_action("may".into(), Some(engine.version()), json!({"action": "play_card", "card_id": spade_ace.id}))
        .unwrap_err();
    assert!(matches!(err, ActionError::IllegalMove(_)));
    // Playing Off-Jack succeeds and beats 2♥!
    engine
        .apply_action("may".into(), Some(engine.version()), json!({"action": "play_card", "card_id": off_jack.id}))
        .unwrap();
    // Frank holds Hi-Joker + A♣. Playing A♣ MUST fail because Hi-Joker belongs to trump!
    let err = engine
        .apply_action("frank".into(), Some(engine.version()), json!({"action": "play_card", "card_id": club_ace.id}))
        .unwrap_err();
    assert!(matches!(err, ActionError::IllegalMove(_)));
    engine
        .apply_action("frank".into(), Some(engine.version()), json!({"action": "play_card", "card_id": hi_joker.id}))
        .unwrap();
    // Jo plays Low Joker (loses to Hi-Joker & Off-Jack).
    engine
        .apply_action("jo".into(), Some(engine.version()), json!({"action": "play_card", "card_id": lo_joker.id}))
        .unwrap();
    // Sam plays Off-Three (beats 2♥, loses to Off-Jack).
    engine
        .apply_action("sam".into(), Some(engine.version()), json!({"action": "play_card", "card_id": off_three.id}))
        .unwrap();

    // Off-Jack (13) > High Joker (12) > Low Joker (11) > Off-Three (2) > 2♥ (1) -> May wins!
    assert_eq!(engine.completed_tricks[0].winner, "may");
    assert_eq!(engine.turn_idx, 1);

    // Verify void-in-Diamonds: if Grandpa leads K♦ and Sam holds only 3♥ (no Diamonds), Sam can play 3♥.
    // Swap trick 2: May leads A♠, Frank plays A♣, Jo plays 10♥ (trumps in!), Sam plays 3♥, Grandpa plays K♦ -> Jo wins with 10♥!
    engine
        .apply_action("may".into(), Some(engine.version()), json!({"action": "play_card", "card_id": spade_ace.id}))
        .unwrap();
    engine
        .apply_action("frank".into(), Some(engine.version()), json!({"action": "play_card", "card_id": club_ace.id}))
        .unwrap();
    engine
        .apply_action("jo".into(), Some(engine.version()), json!({"action": "play_card", "card_id": heart_ten.id}))
        .unwrap();
    engine
        .apply_action("sam".into(), Some(engine.version()), json!({"action": "play_card", "card_id": heart_three.id}))
        .unwrap();
    engine
        .apply_action("grandpa".into(), Some(engine.version()), json!({"action": "play_card", "card_id": diamond_king.id}))
        .unwrap();
    assert_eq!(engine.completed_tricks[1].winner, "jo");
    assert_card_conservation(&engine);
}

#[test]
fn public_create_default_rules_target_score_finish_and_twenty_seed_invariants() {
    // Verify public API default_rules() -> create() -> restore() works seamlessly.
    let dr = default_rules();
    let boxed = create(five_seats(), dr).unwrap();
    assert_eq!(boxed.kind(), GameKind::Pitch);
    let restored = restore(boxed.snapshot()).unwrap();
    assert_eq!(restored.version(), boxed.version());

    // Verify finishing at target_score sets finished=true and blocks further actions with GameOver.
    let mut fast_rules = PitchRules::default();
    fast_rules.target_score = 5;
    fast_rules.must_bid_to_win = false;
    fast_rules.enable_cut_ritual = false;
    fast_rules.seed = Some(12);
    let mut fast = PitchEngine::new(five_seats(), fast_rules).unwrap();
    fast.apply_action("may".into(), Some(fast.version()), json!({"action": "bid", "amount": 5}))
        .unwrap();
    for s in ["frank", "jo", "sam", "grandpa"] {
        fast.apply_action(s.into(), Some(fast.version()), json!({"action": "pass"}))
            .unwrap();
    }
    fast.apply_action(
        "may".into(),
        Some(fast.version()),
        json!({"action": "choose_trump", "suit": "hearts", "call_partner_rank": "ace"}),
    )
    .unwrap();
    assert_eq!(fast.phase, PitchPhase::Play);
    let mut last_res = None;
    while fast.phase == PitchPhase::Play {
        let turn = fast.turn_idx;
        let s = fast.seats[turn].clone();
        last_res = Some(fast.apply_action(s, Some(fast.version()), next_play(&fast)).unwrap());
    }
    let res = last_res.unwrap();
    assert!(res.finished);
    assert!(res.final_scores.is_some());
    assert!(fast.is_finished());
    let err = fast
        .apply_action("grandpa".into(), Some(fast.version()), json!({"action": "next_hand"}))
        .unwrap_err();
    assert!(matches!(err, ActionError::GameOver(_)));

    // Stress test across 20 deterministic seeds: conservation + secrecy + full 13-point ledger!
    for seed in 1..=20u64 {
        let mut rules = PitchRules::default();
        rules.enable_cut_ritual = true;
        rules.seed = Some(seed);
        let mut engine = PitchEngine::new(five_seats(), rules).unwrap();
        assert_card_conservation(&engine);
        assert_secrecy(&engine);

        // Alternate cut vs decline across seeds.
        let cutter = engine.seats[engine.turn_idx].clone();
        let cut_action = if seed % 2 == 0 {
            json!({"action": "cut", "top_half_toward_dealer": seed % 4 == 0})
        } else {
            json!({"action": "decline"})
        };
        engine
            .apply_action(cutter, Some(engine.version()), cut_action)
            .unwrap();
        assert_card_conservation(&engine);
        assert_secrecy(&engine);

        // Auction
        engine
            .apply_action(
                engine.seats[engine.turn_idx].clone(),
                Some(engine.version()),
                json!({"action": "bid", "amount": 6}),
            )
            .unwrap();
        while engine.phase == PitchPhase::Auction {
            let s = engine.seats[engine.turn_idx].clone();
            engine
                .apply_action(s, Some(engine.version()), json!({"action": "pass"}))
                .unwrap();
        }

        // Choose trump & partner
        let bidder = engine.seats[engine.high_bidder.unwrap()].clone();
        let suit = Suit::ALL[(seed as usize) % 4];
        engine
            .apply_action(
                bidder,
                Some(engine.version()),
                json!({"action": "choose_trump", "suit": suit, "call_partner_rank": "ace"}),
            )
            .unwrap();
        assert_card_conservation(&engine);
        assert_secrecy(&engine);

        assert_eq!(engine.phase, PitchPhase::Play);
        assert_five_hands(&engine, suit);
        assert!(engine.seat_exchange.iter().all(|e| e.burned_trumps == 0));

        // Play all tricks (every played card MUST be trump under default trump-only rules!)
        while engine.phase == PitchPhase::Play {
            let turn = engine.turn_idx;
            let s = engine.seats[turn].clone();
            engine.apply_action(s, Some(engine.version()), next_play(&engine)).unwrap();
            assert_card_conservation(&engine);
            assert_secrecy(&engine);
        }

        let ledger = engine.last_ledger.as_ref().unwrap();
        assert_eq!(
            ledger.bidding_team_points + ledger.defending_team_points,
            ledger.total_awarded_points
        );
        let dead_points: i32 = engine
            .discards
            .iter()
            .filter(|c| is_point_trump_card(c, suit, PointsMode::Thirteen))
            .map(|c| if c.rank() == Some(Rank::Three) { 3 } else { 1 })
            .sum();
        assert_eq!(ledger.total_awarded_points + dead_points, 13, "seed {seed}");
    }
}

// The first two chairs and the kitty have the specified cards, padded
// with off-suits. Deal the rest of the physical deck to the other seats.
fn hearts_deal(
    seats: Vec<SeatId>,
    deal_cards: usize,
    bidder: &[&str],
    next: &[&str],
    kitty: &[&str],
) -> PitchEngine {
    let rules = PitchRules {
        deal_cards,
        enable_cut_ritual: false,
        seed: Some(1),
        ..PitchRules::default()
    };
    let mut game = PitchEngine::new(seats, rules).unwrap();
    let mut deck = DeckSpec::PITCH_54.build();
    let mut take = |labels: &[&str]| -> Vec<Card> {
        labels
            .iter()
            .map(|&label| {
                let i = deck.iter().position(|c| c.short_label() == label).unwrap();
                deck.remove(i)
            })
            .collect()
    };
    let kitty_size = game.stock.len();
    game.stock = take(kitty);
    game.hands[0] = take(bidder);
    game.hands[1] = take(next);
    deck.sort_by_key(|c| is_trump(c, Suit::Hearts, game.rules.points_mode));
    game.stock
        .extend(deck.drain(..kitty_size - game.stock.len()));
    game.stock.reverse();
    for (i, hand) in game.hands.iter_mut().enumerate() {
        if i > 1 {
            hand.clear();
        }
        hand.extend(deck.drain(..deal_cards - hand.len()));
    }
    game.phase = PitchPhase::ChooseTrumpAndPartner;
    game.high_bidder = Some(0);
    game.high_bid = Some(7);
    game.turn_idx = 0;
    assert_card_conservation(&game);
    game
}

fn choose_hearts(game: &mut PitchEngine, call: &str) {
    game.apply_action(
        game.seats[0].clone(),
        None,
        json!({"action": "choose_trump", "suit": "hearts", "call_partner_rank": call}),
    )
    .unwrap();
}

fn rewind_with_host(game: &mut PitchEngine, proposer: &str) {
    game.apply_action(proposer.into(), None, json!({"action": "propose_rewind"}))
        .unwrap();
    let result = game
        .apply_action(
            game.seats[0].clone(),
            None,
            json!({"action": "approve_rewind"}),
        )
        .unwrap();
    assert_eq!(result.event, "rewound");
}

fn card_named(label: &str) -> Card {
    DeckSpec::PITCH_54
        .build()
        .into_iter()
        .find(|c| c.short_label() == label)
        .unwrap()
}

#[test]
fn eight_trumps_in_diamonds_set_aside_the_four_and_five_before_any_lead() {
    let rules = PitchRules {
        enable_cut_ritual: false,
        seed: Some(if cfg!(target_pointer_width = "32") { 4_282_918_995 } else { 1_061_448_718 }),
        ..PitchRules::default()
    };
    let mut game = PitchEngine::new(five_seats(), rules).unwrap();
    for i in 1..5 {
        game.apply_action(game.seats[i].clone(), None, json!({"action": "pass"})).unwrap();
    }
    let bidder = game.seats[0].clone();
    game.apply_action(bidder.clone(), None, json!({"action": "bid", "amount": 10})).unwrap();
    game.apply_action(
        bidder.clone(),
        None,
        json!({"action": "choose_trump", "suit": "diamonds", "call_partner_rank": "jack"}),
    )
    .unwrap();

    let kept = ["A♦", "K♦", "Q♦", "J♥", "7♦", "6♦"].map(card_named);
    let burns = ["4♦", "5♦"].map(card_named);
    let drawn = ["4♦", "5♦", "7♦", "J♥"].map(card_named);
    assert_eq!(game.hands[0].len(), 8);
    assert!(kept.iter().chain(&burns).all(|c| game.hands[0].contains(c)));
    assert_eq!(game.private_exchange[0].drawn_trumps.len(), 4);
    assert!(drawn.iter().all(|c| game.private_exchange[0].drawn_trumps.contains(c)));
    let legal = playable_ids(&game);
    assert_eq!(legal.len(), 6);
    assert!(kept.iter().all(|c| legal.contains(&c.id)));
    let owner = game.view_for(Some(bidder.clone()));
    let ids = json!(burns.map(|card| card.id));
    assert_eq!(owner.state["your_exchange"]["set_aside_card_ids"], ids);
    assert_eq!(owner.state["your_exchange"]["burned_cards"], json!([]));
    assert_secrecy(&game);
    let before = game.snapshot();
    for card in burns {
        assert!(
            game.apply_action(
                bidder.clone(),
                None,
                json!({"action": "play_card", "card_id": card.id}),
            )
            .is_err()
        );
        assert_eq!(game.snapshot(), before);
    }
    for card in kept {
        let mut trial = restore(before.clone()).unwrap();
        let play = &owner.legal_actions["allowed"][0];
        assert_eq!(play["burns_by_play"][card.id.to_string()], ids);
        trial
            .apply_action(
                bidder.clone(),
                None,
                json!({"action": "play_card", "card_id": card.id}),
            )
            .unwrap();
        let restored = restore(trial.snapshot()).unwrap();
        for viewer in game.seats.iter().cloned().map(Some).chain([None]) {
            let v = restored.view_for(viewer);
            let play = &v.state["current_trick"][0];
            assert_eq!(play["card"], json!(card));
            assert_eq!(play["burned_cards"], json!(burns));
            assert_eq!(v.state["hand_counts"][&bidder], 5);
            assert!(v.state["partner_seat"].is_null());
        }
        let after = restored.view_for(Some(bidder.clone()));
        assert_eq!(after.state["your_exchange"]["set_aside_card_ids"], json!([]));
        assert_eq!(after.state["your_exchange"]["burned_cards"], json!(burns));
    }
}

#[test]
fn five_handed_kitty_is_private_and_every_lead_burns_the_same_surplus() {
    let kitty = ["4♣", "J♦", "6♦", "K♠", "9♥", "3♣", "4♦", "7♦", "A♥"];
    let mut game = hearts_deal(
        five_seats(),
        9,
        &["6♥", "2♥", "3♥", "Lo☆", "K♥"],
        &[],
        &kitty,
    );
    choose_hearts(&mut game, "jack");
    assert_eq!(game.phase, PitchPhase::Play);
    let bidder = game.view_for(Some("grandpa".into()));
    let exchange = &bidder.state["your_exchange"];
    assert_eq!(exchange["kitty_cards"], json!(kitty.map(card_named)));
    assert_eq!(
        exchange["drawn_trumps"],
        json!(["J♦", "9♥", "A♥"].map(card_named))
    );
    assert_eq!(exchange["burned_cards"], json!([]));
    assert_eq!(bidder.state["your_hand"].as_array().unwrap().len(), 8);
    let public = game.view_for(None);
    assert!(public.state["your_exchange"].is_null());
    assert_eq!(public.state["hand_counts"]["grandpa"], 8);
    let counts = &public.state["seat_exchange"]["grandpa"];
    assert_eq!(counts["kept_initial"], 5);
    assert_eq!(counts["kitty_cards_looked"], 9);
    assert_eq!(counts["drew_from_kitty"], 3);
    assert_eq!(counts["burned_trumps"], 0);
    assert_secrecy(&game);

    let [six, nine, king, ace] = ["6♥", "9♥", "K♥", "A♥"].map(card_named);
    let previews = &bidder.legal_actions["allowed"][0]["burns_by_play"];
    assert_eq!(previews[ace.id.to_string()], json!([six.id, nine.id]));
    assert_eq!(previews[king.id.to_string()], json!([six.id, nine.id]));
    assert!(previews.get(six.id.to_string()).is_none());
    assert!(previews.get(nine.id.to_string()).is_none());
    let before = game.snapshot();
    for (actor, version, card) in [
        ("may", game.version(), six),
        ("grandpa", game.version() - 1, ace),
        ("grandpa", game.version(), card_named("4♣")),
        ("grandpa", game.version(), six),
        ("grandpa", game.version(), nine),
    ] {
        assert!(
            game.apply_action(
                actor.into(),
                Some(version),
                json!({"action": "play_card", "card_id": card.id})
            )
            .is_err()
        );
        assert_eq!(game.snapshot(), before);
    }
    let burns = [six, nine];
    for play in [king, ace] {
        let mut restored = restore(before.clone()).unwrap();
        let actor = "grandpa".to_string();
        restored
            .apply_action(
                actor.clone(),
                None,
                json!({"action": "play_card", "card_id": play.id}),
            )
            .unwrap();
        let own = restored.view_for(Some(actor));
        assert_eq!(own.state["current_trick"][0]["card"], json!(play));
        assert_eq!(own.state["your_exchange"]["burned_cards"], json!(burns));
        assert_eq!(own.state["your_hand"].as_array().unwrap().len(), 5);
        let other = restored.view_for(Some("may".into()));
        assert_eq!(other.state["current_trick"][0]["burned_cards"], json!(burns));
        assert_eq!(other.state["your_exchange"]["kitty_cards"], json!([]));
        assert_eq!(other.state["your_exchange"]["burned_cards"], json!([]));
        assert_eq!(other.state["hand_counts"]["grandpa"], 5);
        assert_eq!(
            other.state["exchange_log"]
                .as_array()
                .unwrap()
                .last()
                .unwrap(),
            &json!({"kind": "burned_trumps", "seat": "grandpa", "count": 2, "hand_count": 5})
        );
    }
}

#[test]
fn defender_keeps_excess_across_team_kitty_and_another_players_lead() {
    for (seats, deal) in [
        (four_seats(), 9),
        (five_seats(), 9),
        (six_seats(), 8),
        (six_seats(), 9),
    ] {
        let mut game = hearts_deal(
            seats,
            deal,
            &["A♥", "J♦", "J♥", "10♥", "9♥", "8♥"],
            &["2♥", "3♥", "4♥", "5♥", "6♥", "7♥", "K♥"],
            &[],
        );
        let bidder = game.seats[0].clone();
        let defender = game.seats[1].clone();
        choose_hearts(&mut game, "alone");
        if game.phase == PitchPhase::Kitty {
            assert_eq!(game.hands[1].len(), 7);
            assert_eq!(game.seat_exchange[1].burned_trumps, 0);
            game.apply_action(bidder.clone(), None, json!({"action": "kitty_pass"}))
                .unwrap();
        }
        assert_eq!(game.phase, PitchPhase::Play);
        assert_eq!(game.hands[1].len(), 7);
        let [four, five] = ["4♥", "5♥"].map(card_named);
        let waiting = game.view_for(Some(defender.clone()));
        assert_eq!(waiting.state["your_exchange"]["set_aside_card_ids"], json!([four.id]));
        let bidder_view = game.view_for(Some(bidder.clone()));
        assert_eq!(bidder_view.state["your_exchange"]["set_aside_card_ids"], json!([]));
        let ace = card_named("A♥");
        let lead = &bidder_view.legal_actions["allowed"][0];
        assert_eq!(lead["burns_by_play"][ace.id.to_string()], json!([]));
        game.apply_action(
            bidder,
            None,
            json!({"action": "play_card", "card_id": ace.id}),
        )
        .unwrap();
        let public = game.view_for(None);
        assert_eq!(public.state["hand_counts"][&defender], 7);
        assert_eq!(public.state["seat_exchange"][&defender]["burned_trumps"], 0);
        assert!(game.private_exchange[1].burned_cards.is_empty());
        assert!(!playable_ids(&game).contains(&four.id));
        game.apply_action(
            defender.clone(),
            None,
            json!({"action": "play_card", "card_id": five.id}),
        )
        .unwrap();
        assert_eq!(game.private_exchange[1].burned_cards, [four]);
        assert_eq!(game.view_for(None).state["current_trick"][1]["burned_cards"], json!([four]));
        assert_eq!(game.view_for(None).state["hand_counts"][&defender], 5);
        assert_eq!(game.seat_exchange[1].burned_trumps, 1);
        assert_card_conservation(&game);
        assert_secrecy(&game);
    }
}

#[test]
fn each_burn_stays_under_its_own_card_and_cannot_win_the_trick() {
    for mode in [PointsMode::Ten, PointsMode::Thirteen] {
        let mut game = hearts_deal(
            five_seats(),
            9,
            &["A♥", "K♥", "Q♥", "J♥", "J♦", "Lo☆", "10♥", "2♥"],
            &["3♥", "3♦", "Hi★", "4♥", "5♥", "6♥", "7♥", "8♥", "9♥"],
            &[],
        );
        game.rules.points_mode = mode;
        choose_hearts(&mut game, "alone");
        for (index, label) in ["10♥", "Hi★"].into_iter().enumerate() {
            assert_secrecy(&game);
            game.apply_action(
                game.seats[index].clone(),
                None,
                json!({"action": "play_card", "card_id": card_named(label).id}),
            )
            .unwrap();
        }
        if mode == PointsMode::Thirteen {
            for seat in ["frank", "jo", "sam"] {
                assert_eq!(game.seats[game.turn_idx], seat);
                game.apply_action(seat.into(), None, json!({"action": "announce_out"})).unwrap();
            }
        }
        let restored = restore(game.snapshot()).unwrap();
        let public = restored.view_for(None);
        let trick = &public.state["last_trick"];
        assert_eq!(trick["winner"], "may");
        assert_eq!(trick["plays"].as_array().unwrap().len(), 2);
        assert_eq!(trick["plays"][0]["burned_cards"], json!(["Q♥", "K♥"].map(card_named)));
        let extra = if mode == PointsMode::Ten { 2 } else { 3 };
        let burns = ["4♥", "5♥", "6♥"].map(card_named);
        assert_eq!(trick["plays"][1]["burned_cards"], json!(&burns[..extra]));
        assert_eq!(public.state["completed_tricks"][0], *trick);
        assert_secrecy(&game);
        assert_card_conservation(&game);
    }
}

#[test]
fn called_king_is_protected_even_when_a_point_must_burn() {
    let mut game = hearts_deal(
        five_seats(),
        9,
        &["3♥", "Lo☆", "8♥", "A♥", "J♦", "3♦", "K♥", "J♥"],
        &[],
        &[],
    );
    choose_hearts(&mut game, "king");
    assert_eq!(game.phase, PitchPhase::Play);
    let [king, eight, three, off_three] = ["K♥", "8♥", "3♥", "3♦"].map(card_named);
    let allowed = game.view_for(Some("grandpa".into())).legal_actions;
    let previews = &allowed["allowed"][0]["burns_by_play"];
    assert!(previews.get(eight.id.to_string()).is_none());
    assert_eq!(
        previews[king.id.to_string()],
        json!([eight.id, off_three.id])
    );
    assert!(previews.get(off_three.id.to_string()).is_none());
    assert!(previews.get(three.id.to_string()).is_none());
    assert_eq!(playable_ids(&game), [king.id]);
    game.apply_action(
        "grandpa".into(),
        None,
        json!({"action": "play_card", "card_id": king.id}),
    )
    .unwrap();
    assert_eq!(game.private_exchange[0].burned_cards, [eight, off_three]);
    assert!(game.hands[0].contains(&three));
    assert!(game.partner_revealed);
    assert_card_conservation(&game);
    assert_secrecy(&game);
}

#[test]
fn a_play_that_would_burn_the_called_card_is_never_offered() {
    let mut game = hearts_deal(five_seats(), 9, &["K♥", "A♥", "4♥", "2♥"], &[], &[]);
    game.rules.keep_cards = 1;
    choose_hearts(&mut game, "king");
    let [king, ace, four, two] = ["K♥", "A♥", "4♥", "2♥"].map(card_named);
    assert_eq!(playable_ids(&game), [king.id]);
    let before = game.snapshot();
    assert!(
        game.apply_action(
            "grandpa".into(),
            None,
            json!({"action": "play_card", "card_id": ace.id})
        )
        .is_err()
    );
    assert_eq!(game.snapshot(), before);
    game.apply_action(
        "grandpa".into(),
        None,
        json!({"action": "play_card", "card_id": king.id}),
    )
    .unwrap();
    assert!(game.partner_revealed);
    assert!(game.hands[0].is_empty());
    assert_eq!(game.private_exchange[0].burned_cards, [four, two, ace]);
    assert_card_conservation(&game);
    assert_secrecy(&game);
}

#[test]
fn manual_exchange_discards_only_off_suits_even_with_eight_trumps() {
    for trump_only in [true, false] {
        let mut game = hearts_deal(
            five_seats(),
            9,
            &["A♥", "J♦", "Lo☆", "9♥", "8♥", "4♥", "3♥", "2♥"],
            &[],
            &[],
        );
        game.rules.auto_discard = false;
        game.rules.trump_only = trump_only;
        choose_hearts(&mut game, "alone");
        assert_eq!(game.phase, PitchPhase::Exchange);
        let discard = &game.view_for(Some("grandpa".into())).legal_actions["allowed"][0];
        assert_eq!(discard["min_cards"], 10);
        assert_eq!(discard["max_cards"], 10);
        assert_eq!(discard["keep_cards"], 8);
        assert_eq!(
            discard["mandatory_discard_card_ids"],
            discard["discardable_card_ids"]
        );
        let off = choose_legal_discards(&game, 0);
        let before = game.snapshot();
        for card in ["2♥", "A♥", "4♥"] {
            let mut illegal = off.clone();
            illegal[0] = card_named(card).id;
            assert!(
                game.apply_action(
                    "grandpa".into(),
                    None,
                    json!({"action": "discard", "card_ids": illegal})
                )
                .is_err()
            );
            assert_eq!(game.snapshot(), before);
        }
        for i in 0..5 {
            let drop = choose_legal_discards(&game, i);
            game.apply_action(
                game.seats[i].clone(),
                None,
                json!({"action": "discard", "card_ids": drop}),
            )
            .unwrap();
        }
        assert_eq!(game.phase, PitchPhase::Play);
        assert_eq!(game.hands[0].len(), 8);
        assert!(game.private_exchange[0].burned_cards.is_empty());
        let [ace, two, four, eight] = ["A♥", "2♥", "4♥", "8♥"].map(card_named);
        game.apply_action(
            "grandpa".into(),
            None,
            json!({"action": "play_card", "card_id": ace.id}),
        )
        .unwrap();
        assert_eq!(game.private_exchange[0].burned_cards, [four, eight]);
        assert!(game.hands[0].contains(&two));
        assert_card_conservation(&game);
        assert_secrecy(&game);
    }
}

#[test]
fn seven_points_set_aside_the_lowest_point_and_it_scores_for_nobody() {
    let mut game = hearts_deal(
        five_seats(),
        9,
        &["A♥", "J♥", "J♦", "Hi★", "Lo☆", "10♥", "2♥"],
        &[],
        &[],
    );
    choose_hearts(&mut game, "alone");
    assert_eq!(game.phase, PitchPhase::Play);
    let [ace, two, ten] = ["A♥", "2♥", "10♥"].map(card_named);
    let allowed = game.view_for(Some("grandpa".into())).legal_actions;
    let previews = &allowed["allowed"][0]["burns_by_play"];
    assert_eq!(previews[ace.id.to_string()], json!([two.id]));
    assert_eq!(previews[ten.id.to_string()], json!([two.id]));
    assert!(previews.get(two.id.to_string()).is_none());
    game.apply_action(
        "grandpa".into(),
        None,
        json!({"action": "play_card", "card_id": ace.id}),
    )
    .unwrap();
    assert_eq!(game.private_exchange[0].burned_cards, [two]);
    assert_eq!(game.view_for(None).state["current_trick"][0]["burned_cards"], json!([two]));
    while game.phase == PitchPhase::Play {
        let actor = game.seats[game.turn_idx].clone();
        game.apply_action(actor, None, next_play(&game)).unwrap();
    }
    assert_eq!(game.private_exchange[0].burned_cards, [two]);
    let ledger = game.last_ledger.as_ref().unwrap();
    let low = ledger.awards.iter().find(|a| a.category == "low").unwrap();
    assert!(low.won_by.is_none());
    assert!(low.played_by.is_none());
    assert_eq!(ledger.total_awarded_points, 12);
    let rejoined = restore(game.snapshot()).unwrap().view_for(None);
    assert_eq!(rejoined.state["completed_tricks"][0]["plays"][0]["burned_cards"], json!([two]));
    assert!(rejoined.state["completed_tricks"][1]["plays"][0].get("burned_cards").is_none());
    assert_secrecy(&game);
    assert_card_conservation(&game);
}

#[test]
fn a_leader_out_of_trump_declares_before_the_other_side_lays_down() {
    let deck = DeckSpec::PITCH_54.build();
    let find_std = |s: Suit, r: Rank| {
        *deck
            .iter()
            .find(|c| matches!(c.face, CardFace::Standard { suit, rank } if suit == s && rank == r))
            .unwrap()
    };

    let trump = Suit::Clubs;
    let a_c = find_std(Suit::Clubs, Rank::Ace);
    let k_c = find_std(Suit::Clubs, Rank::King);
    let q_c = find_std(Suit::Clubs, Rank::Queen);
    let three_c = find_std(Suit::Clubs, Rank::Three);
    let two_c = find_std(Suit::Clubs, Rank::Two);
    let a_d = find_std(Suit::Diamonds, Rank::Ace); // wrong trump!

    let mut rules = PitchRules::default();
    rules.enable_cut_ritual = false;
    rules.seed = Some(13);
    let mut engine = PitchEngine::new(five_seats(), rules).unwrap();
    engine.phase = PitchPhase::Play;
    engine.trump = Some(trump);
    engine.high_bidder = Some(0);
    engine.high_bid = Some(5);
    engine.going_alone = true;
    engine.partner_revealed = true;
    engine.turn_idx = 0;
    engine.trick_leader = Some(0);
    engine.stock.clear();

    // Grandpa (0) has 3 trumps; May (1) has 0 trumps (sits out!); Frank (2) has 1 trump (A♣) + an illegal A♦;
    // Jo (3) has 1 trump (Q♣); Sam (4) has 0 trumps (sits out!).
    let used: HashSet<CardId> = [k_c.id, three_c.id, two_c.id, a_c.id, a_d.id, q_c.id]
        .into_iter()
        .collect();
    engine.hands = vec![
        vec![k_c, three_c, two_c],
        vec![],
        vec![a_c, a_d],
        vec![q_c],
        vec![],
    ];
    engine.discards = deck.iter().copied().filter(|c| !used.contains(&c.id)).collect();
    assert_card_conservation(&engine);

    // Trick 1: Grandpa leads K♣ -> May (0 trumps) is automatically skipped -> Frank's turn!
    engine
        .apply_action("grandpa".into(), Some(engine.version()), json!({"action": "play_card", "card_id": k_c.id}))
        .unwrap();
    assert_eq!(engine.seats[engine.turn_idx], "frank");

    // Frank CANNOT play A♦ (wrong trump) even if he wanted to!
    let err = engine
        .apply_action("frank".into(), Some(engine.version()), json!({"action": "play_card", "card_id": a_d.id}))
        .unwrap_err();
    assert!(matches!(err, ActionError::IllegalMove(_)));

    // Frank plays A♣ (his last trump!) -> Jo plays Q♣ (her last trump!) -> Sam skipped -> Trick 1 completes!
    engine
        .apply_action("frank".into(), Some(engine.version()), json!({"action": "play_card", "card_id": a_c.id}))
        .unwrap();
    assert_eq!(engine.seats[engine.turn_idx], "jo");
    engine
        .apply_action("jo".into(), Some(engine.version()), json!({"action": "play_card", "card_id": q_c.id}))
        .unwrap();
    assert_eq!(engine.completed_tricks.len(), 1);
    assert_eq!(engine.completed_tricks[0].winner, "frank");
    assert_eq!(engine.seats[engine.turn_idx], "frank");
    assert_eq!(next_play(&engine), json!({"action": "announce_out"}));
    engine.apply_action("frank".into(), None, next_play(&engine)).unwrap();
    assert_eq!(engine.completed_tricks.len(), 1);
    assert_eq!(engine.reveals.out_hands[0].cards, [a_d]);
    assert_eq!(engine.reveals.laid_hands[0].cards, [three_c, two_c]);
    assert_eq!(engine.phase, PitchPhase::HandSummary);
    let ledger = engine.last_ledger.as_ref().unwrap();
    // Grandpa captured 3♣ (3) + Low 2♣ (1) = 4 pts; Frank captured High A♣ (1) = 1 pt.
    assert_eq!(ledger.bidding_team_points, 4);
    assert_eq!(ledger.defending_team_points, 1);
    assert_card_conservation(&engine);
}

#[test]
fn first_joker_played_beats_second_joker_in_both_orders() {
    let deck = DeckSpec::PITCH_54.build();
    let find_std = |s: Suit, r: Rank| {
        *deck
            .iter()
            .find(|c| matches!(c.face, CardFace::Standard { suit, rank } if suit == s && rank == r))
            .unwrap()
    };
    let hi_joker = *deck
        .iter()
        .find(|c| matches!(c.face, CardFace::Joker { joker: JokerKind::High }))
        .unwrap();
    let lo_joker = *deck
        .iter()
        .find(|c| matches!(c.face, CardFace::Joker { joker: JokerKind::Low }))
        .unwrap();
    let ten_h = find_std(Suit::Hearts, Rank::Ten);
    let two_h = find_std(Suit::Hearts, Rank::Two);

    // Both orders: (Low then High) AND (High then Low) -> first joker played MUST win!
    for (first_joker, second_joker) in [(lo_joker, hi_joker), (hi_joker, lo_joker)] {
        let mut rules = PitchRules::default();
        assert!(rules.first_joker_high);
        rules.enable_cut_ritual = false;
        rules.seed = Some(9);
        let mut engine = PitchEngine::new(five_seats(), rules).unwrap();
        engine.phase = PitchPhase::Play;
        engine.trump = Some(Suit::Hearts);
        engine.high_bidder = Some(0);
        engine.high_bid = Some(5);
        engine.going_alone = true;
        engine.turn_idx = 0;
        engine.trick_leader = Some(0);
        engine.stock.clear();
        let used: HashSet<CardId> = [ten_h.id, first_joker.id, second_joker.id, two_h.id]
            .into_iter()
            .collect();
        engine.hands = vec![
            vec![ten_h],
            vec![first_joker],
            vec![second_joker],
            vec![two_h],
            vec![],
        ];
        engine.discards = deck.iter().copied().filter(|c| !used.contains(&c.id)).collect();
        assert_card_conservation(&engine);

        engine
            .apply_action("grandpa".into(), Some(engine.version()), json!({"action": "play_card", "card_id": ten_h.id}))
            .unwrap();
        engine
            .apply_action("may".into(), Some(engine.version()), json!({"action": "play_card", "card_id": first_joker.id}))
            .unwrap();
        engine
            .apply_action("frank".into(), Some(engine.version()), json!({"action": "play_card", "card_id": second_joker.id}))
            .unwrap();
        engine
            .apply_action("jo".into(), Some(engine.version()), json!({"action": "play_card", "card_id": two_h.id}))
            .unwrap();

        // May played the first joker -> May MUST win over Frank's second joker and Grandpa's 10♥!
        assert_eq!(engine.completed_tricks[0].winner, "may");
        let ledger = engine.last_ledger.as_ref().unwrap();
        // "two takes itself" -> Jo played 2♥ so Jo keeps Low even though May won the trick!
        let low = ledger.awards.iter().find(|a| a.category == "low").unwrap();
        assert_eq!(low.played_by.as_deref(), Some("jo"));
        assert_eq!(low.won_by.as_deref(), Some("jo"));
        // High belongs strictly to the Ace of trump (burned/unplayed here -> nobody gets High!).
        let high = ledger.awards.iter().find(|a| a.category == "high").unwrap();
        assert_eq!(high.card, None);
        assert_eq!(high.won_by, None);
        // Both jokers award 1 point each with equal "Joker" label.
        let joker_awards: Vec<&PointAward> = ledger
            .awards
            .iter()
            .filter(|a| a.category == "high_joker" || a.category == "low_joker")
            .collect();
        assert_eq!(joker_awards.len(), 2);
        assert!(joker_awards.iter().all(|a| a.label == "Joker" && a.points == 1));
    }
}

#[test]
fn burned_point_cards_including_two_and_ace_are_dead_and_never_reassigned() {
    let deck = DeckSpec::PITCH_54.build();
    let find_std = |s: Suit, r: Rank| {
        *deck
            .iter()
            .find(|c| matches!(c.face, CardFace::Standard { suit, rank } if suit == s && rank == r))
            .unwrap()
    };
    let king_h = find_std(Suit::Hearts, Rank::King);
    let four_h = find_std(Suit::Hearts, Rank::Four);
    let ten_h = find_std(Suit::Hearts, Rank::Ten);

    // Neither A♥ nor 2♥ is played (as when forced-burned): K♥ MUST NOT get High and 4♥ MUST NOT get Low!
    let mut engine = PitchEngine::new(five_seats(), PitchRules::default()).unwrap();
    engine.phase = PitchPhase::Play;
    engine.trump = Some(Suit::Hearts);
    engine.high_bidder = Some(0);
    engine.high_bid = Some(5);
    engine.going_alone = true;
    engine.turn_idx = 0;
    engine.trick_leader = Some(0);
    engine.stock.clear();
    let used: HashSet<CardId> = [king_h.id, ten_h.id, four_h.id].into_iter().collect();
    engine.hands = vec![vec![king_h], vec![ten_h], vec![four_h], vec![], vec![]];
    engine.discards = deck.iter().copied().filter(|c| !used.contains(&c.id)).collect();

    engine
        .apply_action("grandpa".into(), Some(engine.version()), json!({"action": "play_card", "card_id": king_h.id}))
        .unwrap();
    engine
        .apply_action("may".into(), Some(engine.version()), json!({"action": "play_card", "card_id": ten_h.id}))
        .unwrap();
    engine
        .apply_action("frank".into(), Some(engine.version()), json!({"action": "play_card", "card_id": four_h.id}))
        .unwrap();

    let ledger = engine.last_ledger.as_ref().unwrap();
    let high = ledger.awards.iter().find(|a| a.category == "high").unwrap();
    let low = ledger.awards.iter().find(|a| a.category == "low").unwrap();
    assert_eq!(high.won_by, None, "burned Ace must not award High to King");
    assert_eq!(low.won_by, None, "burned Two must not award Low to Four");
    // Only the 10♥ (1 pt) was played and captured by Grandpa!
    assert_eq!(ledger.total_awarded_points, 1);
    assert_eq!(ledger.bidding_team_points, 1);
    assert_eq!(ledger.defending_team_points, 0);
}

#[test]
fn two_takes_itself_by_default_even_when_captured_by_other_team() {
    let rules = PitchRules::default();
    assert!(!rules.low_to_captor, "default 13-point Pitch must give Low to who played it");

    let deck = DeckSpec::PITCH_54.build();
    let find_std = |s: Suit, r: Rank| {
        *deck
            .iter()
            .find(|c| matches!(c.face, CardFace::Standard { suit, rank } if suit == s && rank == r))
            .unwrap()
    };
    let ace_s = find_std(Suit::Spades, Rank::Ace);
    let two_s = find_std(Suit::Spades, Rank::Two);

    let mut engine = PitchEngine::new(five_seats(), rules).unwrap();
    engine.phase = PitchPhase::Play;
    engine.trump = Some(Suit::Spades);
    engine.high_bidder = Some(0); // grandpa bids alone
    engine.high_bid = Some(5);
    engine.going_alone = true;
    engine.turn_idx = 0;
    engine.trick_leader = Some(0);
    engine.stock.clear();
    let used: HashSet<CardId> = [ace_s.id, two_s.id].into_iter().collect();
    engine.hands = vec![vec![ace_s], vec![two_s], vec![], vec![], vec![]];
    engine.discards = deck.iter().copied().filter(|c| !used.contains(&c.id)).collect();

    engine
        .apply_action("grandpa".into(), Some(engine.version()), json!({"action": "play_card", "card_id": ace_s.id}))
        .unwrap();
    engine
        .apply_action("may".into(), Some(engine.version()), json!({"action": "play_card", "card_id": two_s.id}))
        .unwrap();

    assert_eq!(engine.completed_tricks[0].winner, "grandpa");
    let ledger = engine.last_ledger.as_ref().unwrap();
    let low = ledger.awards.iter().find(|a| a.category == "low").unwrap();
    assert_eq!(low.played_by.as_deref(), Some("may"));
    assert_eq!(low.won_by.as_deref(), Some("may"));
    assert_eq!(low.team.as_deref(), Some("defending"));
    // Grandpa got High (1), May kept Low (1) despite Grandpa winning the trick!
    assert_eq!(ledger.bidding_team_points, 1);
    assert_eq!(ledger.defending_team_points, 1);
}

#[test]
fn first_play_forces_burning_king_to_keep_ten_and_all_point_cards() {
    let names = ["A♥", "K♥", "J♥", "J♦", "10♥", "3♥", "2♥"];
    let [ace_h, king_h, jack_h, off_j, ten_h, three_h, two_h] = names.map(card_named);
    let mut engine = hearts_deal(five_seats(), 9, &names, &[], &[]);
    choose_hearts(&mut engine, "alone");
    assert_eq!(engine.phase, PitchPhase::Play);
    assert_eq!(engine.hands[0].len(), 7);
    let choices = engine.view_for(Some("grandpa".into())).legal_actions;
    let preview = &choices["allowed"][0]["burns_by_play"];
    assert!(preview.get(king_h.id.to_string()).is_none());
    assert!(!playable_ids(&engine).contains(&king_h.id));
    for pt in [ace_h, jack_h, off_j, ten_h, three_h, two_h] {
        assert_eq!(preview[pt.id.to_string()], json!([king_h.id]));
    }
    let before = engine.snapshot();
    assert!(
        engine
            .apply_action(
                "grandpa".into(),
                None,
                json!({"action": "play_card", "card_id": king_h.id})
            )
            .is_err()
    );
    assert_eq!(before, engine.snapshot());
    engine
        .apply_action(
            "grandpa".into(),
            None,
            json!({"action": "play_card", "card_id": ace_h.id}),
        )
        .unwrap();
    assert_eq!(engine.hands[0], [jack_h, off_j, ten_h, three_h, two_h]);

    let pub_view = engine.view_for(Some("may".into()));
    assert_eq!(pub_view.state["current_trick"][0]["burned_cards"], json!([king_h]));
    assert_eq!(
        pub_view.state["seat_exchange"]["grandpa"]["burned_trumps"],
        1
    );
    assert!(
        pub_view.state["seat_exchange"]["grandpa"]["summary"]
            .as_str()
            .unwrap()
            .contains("burned 1")
    );
    let grandpa_view = engine.view_for(Some("grandpa".into()));
    let burned = grandpa_view.state["your_exchange"]["burned_cards"]
        .as_array()
        .unwrap();
    assert_eq!(burned.len(), 1);
    assert_eq!(burned[0]["id"], king_h.id);
    assert_card_conservation(&engine);
    assert_secrecy(&engine);
}

#[test]
fn must_bid_to_win_blocks_defenders_and_set_bidders_past_target() {
    let deck = DeckSpec::PITCH_54.build();
    let find_std = |s: Suit, r: Rank| {
        *deck
            .iter()
            .find(|c| matches!(c.face, CardFace::Standard { suit, rank } if suit == s && rank == r))
            .unwrap()
    };
    let ace_h = find_std(Suit::Hearts, Rank::Ace);
    let three_h = find_std(Suit::Hearts, Rank::Three);
    let two_h = find_std(Suit::Hearts, Rank::Two);

    let mut rules = PitchRules::default();
    assert!(rules.must_bid_to_win);
    rules.target_score = 52;
    rules.enable_cut_ritual = false;
    rules.seed = Some(55);

    // Case 1: Defender starts at 50, takes 4 points on defense -> reaches 54, MUST NOT win!
    let mut e1 = PitchEngine::new(four_seats(), rules.clone()).unwrap();
    e1.scores.insert("north".into(), 50);
    e1.scores.insert("south".into(), 50);
    e1.scores.insert("east".into(), 40);
    e1.scores.insert("west".into(), 40);
    e1.phase = PitchPhase::Play;
    e1.trump = Some(Suit::Hearts);
    e1.high_bidder = Some(1); // east & west bid 5
    e1.partner_idx = Some(3);
    e1.high_bid = Some(5);
    e1.turn_idx = 0;
    e1.trick_leader = Some(0);
    e1.stock.clear();
    let used: HashSet<CardId> = [ace_h.id, three_h.id].into_iter().collect();
    e1.hands = vec![vec![ace_h], vec![three_h], vec![], vec![]];
    e1.discards = deck.iter().copied().filter(|c| !used.contains(&c.id)).collect();

    e1.apply_action("north".into(), Some(e1.version()), json!({"action": "play_card", "card_id": ace_h.id}))
        .unwrap();
    e1.apply_action("east".into(), Some(e1.version()), json!({"action": "play_card", "card_id": three_h.id}))
        .unwrap();
    assert_eq!(e1.scores["north"], 54);
    assert!(!e1.is_finished(), "defenders crossing 52 MUST NOT win under must_bid_to_win");
    assert!(e1.winner.is_none());

    // Case 2: Bidder already at 60, bids 5, gets SET -> drops to 55 (>= 52), MUST NOT win!
    let mut e2 = PitchEngine::new(four_seats(), rules.clone()).unwrap();
    e2.scores.insert("east".into(), 60);
    e2.scores.insert("west".into(), 60);
    e2.phase = PitchPhase::Play;
    e2.trump = Some(Suit::Hearts);
    e2.high_bidder = Some(1);
    e2.partner_idx = Some(3);
    e2.high_bid = Some(5);
    e2.turn_idx = 1;
    e2.trick_leader = Some(1);
    e2.stock.clear();
    let used2: HashSet<CardId> = [two_h.id].into_iter().collect();
    e2.hands = vec![vec![], vec![two_h], vec![], vec![]];
    e2.discards = deck.iter().copied().filter(|c| !used2.contains(&c.id)).collect();
    e2.apply_action("east".into(), Some(e2.version()), json!({"action": "play_card", "card_id": two_h.id}))
        .unwrap();
    assert_eq!(e2.scores["east"], 55);
    assert!(!e2.is_finished(), "a set bidder staying above 52 MUST NOT win");

    // Case 3: Bidder at 49, bids 5, makes 5 -> reaches 54 and WINS!
    let mut e3 = PitchEngine::new(four_seats(), rules).unwrap();
    e3.scores.insert("north".into(), 63);
    e3.scores.insert("south".into(), 63);
    e3.scores.insert("east".into(), 49);
    e3.scores.insert("west".into(), 49);
    e3.phase = PitchPhase::Play;
    e3.trump = Some(Suit::Hearts);
    e3.high_bidder = Some(1);
    e3.partner_idx = Some(3);
    e3.high_bid = Some(5);
    e3.turn_idx = 1;
    e3.trick_leader = Some(1);
    e3.stock.clear();
    let used3: HashSet<CardId> = [ace_h.id, three_h.id, two_h.id].into_iter().collect();
    e3.hands = vec![vec![], vec![ace_h, three_h, two_h], vec![], vec![]];
    e3.discards = deck.iter().copied().filter(|c| !used3.contains(&c.id)).collect();
    for cid in [ace_h.id, three_h.id, two_h.id] {
        e3.apply_action("east".into(), Some(e3.version()), json!({"action": "play_card", "card_id": cid}))
            .unwrap();
    }
    assert_eq!(e3.scores["east"], 54);
    assert!(e3.is_finished(), "bidder making bid and reaching 52 MUST win");
    assert_eq!(e3.winner.as_deref(), Some("east"));
    let sheet = e3.standings();
    assert_eq!(sheet.len(), 2);
    assert_eq!((sheet[0].score, sheet[0].won), (63, Some(false)));
    assert_eq!((sheet[1].score, sheet[1].won), (54, Some(true)));
    assert_eq!(sheet[1].seats, ["east", "west"]);
}

#[test]
fn four_player_kitty_auto_fill_look_pass_back_and_burn_matches_family_flow() {
    // Exact scenario described by Derek:
    // South (bidder, idx 2) keeps 4, auto-draws 2 to fill to 6, digs through kitty and on the
    // 3rd card finds a trump (7), passes to North (partner, idx 0) who fills to 6, North passes
    // back to South, who finds one more trump (8) and burns two with the opening lead.
    let deck = DeckSpec::PITCH_54.build();
    let trump = Suit::Spades;
    let find_std = |s: Suit, r: Rank| {
        *deck
            .iter()
            .find(|c| matches!(c.face, CardFace::Standard { suit, rank } if suit == s && rank == r))
            .unwrap()
    };
    let hi_joker = *deck
        .iter()
        .find(|c| matches!(c.face, CardFace::Joker { joker: JokerKind::High }))
        .unwrap();
    let lo_joker = *deck
        .iter()
        .find(|c| matches!(c.face, CardFace::Joker { joker: JokerKind::Low }))
        .unwrap();

    let trumps_s = [
        find_std(Suit::Spades, Rank::Ace),   // 0
        find_std(Suit::Spades, Rank::King),  // 1
        find_std(Suit::Spades, Rank::Queen), // 2
        find_std(Suit::Spades, Rank::Jack),  // 3
        find_std(Suit::Clubs, Rank::Jack),   // 4 Off-J
        hi_joker,                             // 5
        lo_joker,                             // 6
        find_std(Suit::Spades, Rank::Ten),   // 7
        find_std(Suit::Spades, Rank::Nine),  // 8
        find_std(Suit::Spades, Rank::Eight), // 9
        find_std(Suit::Spades, Rank::Seven), // 10
        find_std(Suit::Spades, Rank::Six),   // 11
        find_std(Suit::Spades, Rank::Five),  // 12
        find_std(Suit::Spades, Rank::Four),  // 13
        find_std(Suit::Spades, Rank::Three), // 14
        find_std(Suit::Clubs, Rank::Three),  // 15 Off-3
        find_std(Suit::Spades, Rank::Two),   // 16
    ];
    let off: Vec<Card> = deck
        .iter()
        .copied()
        .filter(|c| !is_trump(c, trump, PointsMode::Thirteen))
        .collect();
    assert_eq!(off.len(), 37);

    // Deal 9 each (36 total):
    // North (0, partner): 4 trumps (J, Off-J, 9, 8) + 5 off
    // East  (1, defender): 2 trumps (HiJ, LoJ) + 7 off
    // South (2, bidder):   4 trumps (A, K, 10, 6) + 5 off
    // West  (3, defender): 1 trump (2) + 8 off
    let north_hand: Vec<Card> = vec![
        trumps_s[3], trumps_s[4], trumps_s[8], trumps_s[9],
        off[0], off[1], off[2], off[3], off[4],
    ];
    let east_hand: Vec<Card> = vec![
        trumps_s[5], trumps_s[6],
        off[5], off[6], off[7], off[8], off[9], off[10], off[11],
    ];
    let south_hand: Vec<Card> = vec![
        trumps_s[0], trumps_s[1], trumps_s[7], trumps_s[11],
        off[12], off[13], off[14], off[15], off[16],
    ];
    let west_hand: Vec<Card> = vec![
        trumps_s[16],
        off[17], off[18], off[19], off[20], off[21], off[22], off[23], off[24],
    ];

    // 18-card kitty popped from the BACK (so stack top = last element!):
    // Pop order:
    //  1..3 (South auto-fill +2): off[25], 5♠ (trumps_s[12]), 4♠ (trumps_s[13]) -> South has 6!
    //  4..6 (South manual dig, 3rd card hit!): off[26], off[27], 3♠ (trumps_s[14]) -> South has 7!
    //  7..10 (North auto-fill +2): off[28], Q♠ (trumps_s[2]), off[29], 7♠ (trumps_s[10]) -> North has 6!
    //  11..12 (South gets kitty back, digs 2): off[30], 3♣ (trumps_s[15]) -> South has 8!
    //  13..18 (remaining 6 off-suit): off[31..37]
    let pop_order = [
        off[25],
        trumps_s[12], // 5♠
        trumps_s[13], // 4♠
        off[26],
        off[27],
        trumps_s[14], // 3♠
        off[28],
        trumps_s[2],  // Q♠
        off[29],
        trumps_s[10], // 7♠
        off[30],
        trumps_s[15], // 3♣ (Off-3)
        off[31],
        off[32],
        off[33],
        off[34],
        off[35],
        off[36],
    ];

    let mut rules = PitchRules::default();
    rules.enable_cut_ritual = false;
    rules.seed = Some(77);
    let mut engine = PitchEngine::new(four_seats(), rules).unwrap();
    engine.hands = vec![north_hand, east_hand, south_hand, west_hand];
    engine.stock = pop_order.iter().copied().rev().collect();
    engine.discards.clear();
    engine.phase = PitchPhase::ChooseTrumpAndPartner;
    engine.high_bidder = Some(2); // south
    engine.high_bid = Some(8);
    engine.turn_idx = 2;
    assert_card_conservation(&engine);

    // 1. South names Spades trump -> everyone sweeps off-suit, South auto-fills +2 to 6!
    let r = engine
        .apply_action("south".into(), Some(engine.version()), json!({"action": "choose_trump", "suit": "spades"}))
        .unwrap();
    assert_eq!(r.event, "trump_chosen_kitty");
    assert_eq!(engine.phase, PitchPhase::Kitty);
    assert_eq!(engine.kitty_holder, Some(2));
    assert_eq!(engine.hands[2].len(), 6); // 4 kept + 2 auto-filled
    assert_eq!(engine.stock.len(), 15);
    assert_card_conservation(&engine);
    assert_secrecy(&engine);

    // Rewinding a look restores both the actual top card and private history.
    let before_look = engine.checkpoint();
    engine
        .apply_action("south".into(), None, json!({"action": "kitty_draw"}))
        .unwrap();
    rewind_with_host(&mut engine, "south");
    assert_eq!(engine.stock, before_look.stock);
    assert_eq!(engine.private_exchange, before_look.private_exchange);
    assert_card_conservation(&engine);

    // 2. South digs 3 cards from kitty: miss, miss, HIT (3♠) -> holding 7!
    assert_eq!(
        engine
            .apply_action("south".into(), Some(engine.version()), json!({"action": "kitty_draw"}))
            .unwrap()
            .event,
        "kitty_drew_offsuit"
    );
    assert_eq!(engine.kitty_look_run, 1);
    assert_eq!(
        engine
            .apply_action("south".into(), Some(engine.version()), json!({"action": "kitty_draw"}))
            .unwrap()
            .event,
        "kitty_drew_offsuit"
    );
    assert_eq!(engine.kitty_look_run, 2);
    assert_eq!(
        engine
            .apply_action("south".into(), Some(engine.version()), json!({"action": "kitty_draw"}))
            .unwrap()
            .event,
        "kitty_drew_trump"
    );
    assert_eq!(engine.kitty_look_run, 0);
    assert_eq!(engine.hands[2].len(), 7);
    assert_eq!(engine.stock.len(), 12);
    assert_secrecy(&engine);

    // 3. South passes kitty to North -> North auto-fills +2 to 6!
    assert_eq!(
        engine
            .apply_action("south".into(), Some(engine.version()), json!({"action": "kitty_pass"}))
            .unwrap()
            .event,
        "kitty_passed"
    );
    assert_eq!(engine.kitty_holder, Some(0)); // north
    assert_eq!(engine.hands[0].len(), 6); // 4 kept + 2 filled
    assert_eq!(engine.stock.len(), 8);
    assert_secrecy(&engine);

    // 4. North passes kitty BACK to South! South already holds 7, so no auto-fill; South chooses!
    assert_eq!(
        engine
            .apply_action("north".into(), Some(engine.version()), json!({"action": "kitty_pass"}))
            .unwrap()
            .event,
        "kitty_passed"
    );
    assert_eq!(engine.kitty_holder, Some(2)); // south
    assert_eq!(engine.hands[2].len(), 7);
    assert_eq!(engine.stock.len(), 8);

    // 5. South digs through the rest of the kitty -> finds Off-3 (3♣) -> now holds 8 trumps,
    //    and cannot stop early with cards left in the kitty; exhausting the last card starts Play!
    engine
        .apply_action("south".into(), Some(engine.version()), json!({"action": "kitty_draw"}))
        .unwrap();
    engine
        .apply_action("south".into(), Some(engine.version()), json!({"action": "kitty_draw"}))
        .unwrap();
    assert_eq!(engine.hands[2].len(), 8);
    assert_eq!(engine.stock.len(), 6);
    assert!(
        engine
            .apply_action("south".into(), Some(engine.version()), json!({"action": "kitty_done"}))
            .is_err(),
        "cannot leave cards buried in the 4-player kitty"
    );
    let mut final_res = None;
    while engine.phase == PitchPhase::Kitty {
        final_res = Some(
            engine
                .apply_action("south".into(), Some(engine.version()), json!({"action": "kitty_draw"}))
                .unwrap(),
        );
    }
    assert_eq!(engine.stock.len(), 0);
    assert_eq!(final_res.unwrap().event, "kitty_complete");
    assert_eq!(engine.phase, PitchPhase::Play);
    assert_eq!(engine.turn_idx, 2); // South leads first trick!
    assert_eq!(engine.hands[2].len(), 8);
    let south = engine.view_for(Some("south".into()));
    let north = engine.view_for(Some("north".into()));
    let seen_by_south = [&pop_order[..6], &pop_order[10..]].concat();
    assert_eq!(
        south.state["your_exchange"]["kitty_cards"],
        json!(seen_by_south)
    );
    assert_eq!(
        north.state["your_exchange"]["kitty_cards"],
        json!(pop_order[6..10])
    );
    assert_eq!(south.state["your_exchange"]["burned_cards"], json!([]));
    assert_eq!(north.state["seat_exchange"]["south"]["burned_trumps"], 0);
    assert_eq!(north.state["hand_counts"]["south"], 8);
    assert_secrecy(&engine);

    let burns = &south.legal_actions["allowed"][0]["burns_by_play"];
    let (ace, six, five, four) = (trumps_s[0], trumps_s[11], trumps_s[12], trumps_s[13]);
    assert_eq!(burns[ace.id.to_string()], json!([four.id, five.id]));
    assert_eq!(burns[six.id.to_string()], json!([four.id, five.id]));
    assert!(burns.get(four.id.to_string()).is_none());
    assert!(burns.get(five.id.to_string()).is_none());
    engine
        .apply_action(
            "south".into(),
            None,
            json!({"action": "play_card", "card_id": ace.id}),
        )
        .unwrap();
    assert_eq!(engine.hands[2].len(), 5);
    assert!(
        !engine.hands[2]
            .iter()
            .any(|c| c.id == trumps_s[12].id || c.id == trumps_s[13].id)
    );
    assert!(engine.hands[2].iter().any(|c| c.id == trumps_s[1].id)); // kept K♠
    assert!(engine.hands[2].iter().any(|c| c.id == trumps_s[11].id)); // kept 6♠

    let east_view = engine.view_for(Some("east".into()));
    let south_summary = east_view.state["seat_exchange"]["south"]["summary"]
        .as_str()
        .unwrap();
    assert!(south_summary.contains("Kept 4"), "summary was: {south_summary}");
    assert!(south_summary.contains("drew 2 to fill"), "summary was: {south_summary}");
    assert!(south_summary.contains("kept 1 on #3"), "summary was: {south_summary}");
    assert!(south_summary.contains("passed to north"), "summary was: {south_summary}");
    assert!(south_summary.contains("got kitty back"), "summary was: {south_summary}");
    assert!(south_summary.contains("burned 2"), "summary was: {south_summary}");
    assert_eq!(east_view.state["seat_exchange"]["south"]["burned_trumps"], 2);
    assert_eq!(east_view.state["hand_counts"]["south"], 5);
    assert_eq!(east_view.state["your_exchange"]["kitty_cards"], json!([]));

    assert_eq!(east_view.state["current_trick"][0]["burned_cards"], json!([four, five]));
    let south_view = engine.view_for(Some("south".into()));
    let burned_ids: HashSet<CardId> = south_view.state["your_exchange"]["burned_cards"]
        .as_array()
        .unwrap()
        .iter()
        .map(|c| c["id"].as_u64().unwrap() as CardId)
        .collect();
    assert_eq!(burned_ids, HashSet::from([trumps_s[12].id, trumps_s[13].id]));
    rewind_with_host(&mut engine, "south");
    assert_secrecy(&engine);
    let returned = engine.view_for(Some("south".into()));
    assert_eq!(returned.legal_actions, south.legal_actions);
    for key in [
        "your_hand",
        "hand_counts",
        "current_trick",
        "exchange_log",
        "your_exchange",
        "seat_exchange",
    ] {
        assert_eq!(returned.state[key], south.state[key]);
    }
    engine
        .apply_action(
            "south".into(),
            None,
            json!({"action": "play_card", "card_id": six.id}),
        )
        .unwrap();
    assert_eq!(engine.private_exchange[2].burned_cards, [four, five]);
    assert_card_conservation(&engine);
    assert_secrecy(&engine);
}

#[test]
fn five_player_called_joker_reveals_first_non_bidder_joker() {
    let deck = DeckSpec::PITCH_54.build();
    let hi_joker = *deck
        .iter()
        .find(|c| matches!(c.face, CardFace::Joker { joker: JokerKind::High }))
        .unwrap();
    let lo_joker = *deck
        .iter()
        .find(|c| matches!(c.face, CardFace::Joker { joker: JokerKind::Low }))
        .unwrap();
    let ace_h = *deck
        .iter()
        .find(|c| matches!(c.face, CardFace::Standard { suit: Suit::Hearts, rank: Rank::Ace }))
        .unwrap();
    let off: Vec<Card> = deck
        .iter()
        .copied()
        .filter(|c| !is_trump(c, Suit::Hearts, PointsMode::Thirteen))
        .collect();

    let mut rules = PitchRules::default();
    assert!(!rules.allow_call_joker, "calling an equal joker must be OFF by default");
    rules.enable_cut_ritual = false;
    rules.seed = Some(33);
    let mut default_engine = PitchEngine::new(five_seats(), rules.clone()).unwrap();
    default_engine.phase = PitchPhase::ChooseTrumpAndPartner;
    default_engine.high_bidder = Some(0);
    default_engine.high_bid = Some(6);
    default_engine.turn_idx = 0;
    assert!(
        default_engine
            .apply_action(
                "grandpa".into(),
                Some(default_engine.version()),
                json!({"action": "choose_trump", "suit": "hearts", "call_partner_rank": "joker"}),
            )
            .is_err(),
        "calling a joker must be rejected by default under equal-joker rules"
    );

    // When the narrow non-default 5-handed variant is explicitly enabled, first non-bidder joker reveals partner.
    rules.allow_call_joker = true;
    let mut engine = PitchEngine::new(five_seats(), rules).unwrap();
    let used: HashSet<CardId> = [ace_h.id, hi_joker.id, lo_joker.id]
        .into_iter()
        .chain(off.iter().take(9).map(|c| c.id))
        .collect();
    let rest: Vec<Card> = deck.iter().copied().filter(|c| !used.contains(&c.id)).collect();
    // Grandpa bids and calls "joker"; May holds Low Joker, Frank holds High Joker!
    engine.hands = vec![
        vec![ace_h],
        vec![lo_joker],
        vec![hi_joker],
        vec![],
        vec![],
    ];
    engine.stock = off[0..9].to_vec();
    engine.discards = rest;
    engine.phase = PitchPhase::ChooseTrumpAndPartner;
    engine.high_bidder = Some(0);
    engine.high_bid = Some(6);
    engine.turn_idx = 0;
    assert_card_conservation(&engine);

    engine
        .apply_action(
            "grandpa".into(),
            Some(engine.version()),
            json!({"action": "choose_trump", "suit": "hearts", "call_partner_rank": "joker"}),
        )
        .unwrap();
    assert_eq!(engine.phase, PitchPhase::Play);
    assert!(engine.partner_idx.is_none());
    assert!(!engine.going_alone);
    assert!(!engine.partner_revealed);

    engine
        .apply_action("grandpa".into(), Some(engine.version()), json!({"action": "play_card", "card_id": ace_h.id}))
        .unwrap();
    // May plays the first non-bidder joker -> May becomes partner!
    engine
        .apply_action("may".into(), Some(engine.version()), json!({"action": "play_card", "card_id": lo_joker.id}))
        .unwrap();
    assert!(engine.partner_revealed);
    assert_eq!(engine.partner_idx, Some(1));
    assert_eq!(engine.view_for(None).state["partner_seat"], "may");
    // Frank plays the second joker -> partner remains May!
    engine
        .apply_action("frank".into(), Some(engine.version()), json!({"action": "play_card", "card_id": hi_joker.id}))
        .unwrap();
    assert_eq!(engine.partner_idx, Some(1));
    assert_card_conservation(&engine);
}

#[test]
fn six_handed_three_vs_three_nine_each_and_stick_dealer() {
    let mut rules = PitchRules::default();
    rules.enable_cut_ritual = false;
    rules.call_partner = false;
    rules.six_player_teams = SixPlayerTeams::ThreeVsThree;
    rules.deal_cards = 9;
    rules.min_bid = 6;
    rules.stick_dealer = true;
    rules.seed = Some(601);

    let seats = six_seats(); // ["p1", "p2", "p3", "p4", "p5", "p6"], dealer = p1 (idx 0)
    let mut engine = PitchEngine::new(seats.clone(), rules).unwrap();
    assert_eq!(engine.stock.len(), 0, "6 x 9 = 54 leaves no kitty");
    assert_card_conservation(&engine);
    assert_secrecy(&engine);

    // Five players pass -> dealer ("p1") is stuck and must bid at least 6.
    for s in ["p2", "p3", "p4", "p5", "p6"] {
        engine
            .apply_action(s.into(), Some(engine.version()), json!({"action": "pass"}))
            .unwrap();
    }
    assert!(
        engine
            .apply_action("p1".into(), Some(engine.version()), json!({"action": "pass"}))
            .is_err(),
        "stuck dealer cannot pass"
    );
    assert!(
        engine
            .apply_action("p1".into(), Some(engine.version()), json!({"action": "bid", "amount": 5}))
            .is_err(),
        "bid below min_bid 6 must be rejected"
    );
    engine
        .apply_action("p1".into(), Some(engine.version()), json!({"action": "bid", "amount": 6}))
        .unwrap();
    assert_eq!(engine.phase, PitchPhase::ChooseTrumpAndPartner);

    engine
        .apply_action(
            "p1".into(),
            Some(engine.version()),
            json!({"action": "choose_trump", "suit": "hearts"}),
        )
        .unwrap();
    assert_eq!(engine.phase, PitchPhase::Play);
    assert_eq!(engine.hands.iter().map(Vec::len).sum::<usize>(), 17);
    let v_p3 = engine.view_for(Some("p3".into()));
    let v_p5 = engine.view_for(Some("p5".into()));
    let v_p2 = engine.view_for(Some("p2".into()));
    assert_eq!(v_p3.state["you_are_partner"], true);
    assert_eq!(v_p5.state["you_are_partner"], true);
    assert_eq!(v_p2.state["you_are_partner"], false);
    assert_eq!(v_p3.state["bidding_team"], json!(["p1", "p3", "p5"]));

    // Play out the full hand.
    let mut guard = 0;
    while engine.phase != PitchPhase::HandSummary && guard < 200 {
        guard += 1;
        let active = engine.active_seat_indices()[0];
        let s = seats[active].clone();
        let view = engine.view_for(Some(s.clone()));
        let allowed = view.legal_actions["allowed"].as_array().unwrap();
        let p = allowed.iter().find(|a| a["action"] == "play_card").unwrap();
        let act = json!({"action": "play_card", "card_id": p["playable_card_ids"][0]});
        engine.apply_action(s, Some(engine.version()), act).unwrap();
    }
    assert_eq!(engine.phase, PitchPhase::HandSummary);
    let ledger = engine.last_ledger.as_ref().unwrap();
    assert_eq!(ledger.score_deltas["p1"], ledger.score_deltas["p3"]);
    assert_eq!(ledger.score_deltas["p1"], ledger.score_deltas["p5"]);
    assert_eq!(ledger.score_deltas["p2"], ledger.score_deltas["p4"]);
    assert_eq!(ledger.score_deltas["p2"], ledger.score_deltas["p6"]);
    assert_card_conservation(&engine);
}

#[test]
fn six_handed_three_vs_three_eight_each_plus_six_kitty_pass_both_teammates() {
    let deck = DeckSpec::PITCH_54.build();
    let hearts: Vec<Card> = deck
        .iter()
        .copied()
        .filter(|c| is_trump(c, Suit::Hearts, PointsMode::Thirteen))
        .collect();
    let off: Vec<Card> = deck
        .iter()
        .copied()
        .filter(|c| !is_trump(c, Suit::Hearts, PointsMode::Thirteen))
        .collect();
    assert_eq!(hearts.len(), 17);
    assert_eq!(off.len(), 37);

    let mut rules = PitchRules::default();
    rules.enable_cut_ritual = false;
    rules.call_partner = false;
    rules.six_player_teams = SixPlayerTeams::ThreeVsThree;
    rules.deal_cards = 8;
    rules.min_bid = 6;
    rules.seed = Some(602);

    let mut engine = PitchEngine::new(six_seats(), rules).unwrap();
    assert_eq!(engine.stock.len(), 6, "6 x 8 = 48 leaves 6 cards in kitty");
    assert_card_conservation(&engine);

    let mut h_idx = 0usize;
    let mut o_idx = 0usize;
    let mut take_h = |n: usize| -> Vec<Card> {
        let slice = hearts[h_idx..h_idx + n].to_vec();
        h_idx += n;
        slice
    };
    let mut take_o = |n: usize| -> Vec<Card> {
        let slice = off[o_idx..o_idx + n].to_vec();
        o_idx += n;
        slice
    };

    // 6 + 5 + 5 + 1(stock) = 17 trumps; 2 + 3 + 3 + 8 + 8 + 8 + 5(stock) = 37 off-suit.
    let mut p1_hand = take_h(6);
    p1_hand.extend(take_o(2));
    let mut p3_hand = take_h(5);
    p3_hand.extend(take_o(3));
    let mut p5_hand = take_h(5);
    p5_hand.extend(take_o(3));
    let p2_hand = take_o(8);
    let p4_hand = take_o(8);
    let p6_hand = take_o(8);
    // Stock pops from the end: [off, off, off, off, H, off]
    let mut stock = Vec::new();
    stock.extend(take_o(4));
    stock.extend(take_h(1)); // popped by p5 auto-fill -> fills p5 to 6, leaves 4
    stock.extend(take_o(1)); // popped by p1 manual kitty_draw -> leaves 5
    assert_eq!(h_idx, hearts.len());
    assert_eq!(o_idx, off.len());

    engine.hands = vec![p1_hand, p2_hand, p3_hand, p4_hand, p5_hand, p6_hand];
    engine.stock = stock;
    engine.phase = PitchPhase::ChooseTrumpAndPartner;
    engine.high_bidder = Some(0);
    engine.high_bid = Some(6);
    engine.turn_idx = 0;
    assert_card_conservation(&engine);

    engine
        .apply_action(
            "p1".into(),
            Some(engine.version()),
            json!({"action": "choose_trump", "suit": "hearts"}),
        )
        .unwrap();
    assert_eq!(engine.phase, PitchPhase::Kitty);
    assert_eq!(engine.kitty_holder, Some(0));
    assert_eq!(engine.stock.len(), 6);

    let v1 = engine.view_for(Some("p1".into()));
    let pass_act = v1.legal_actions["allowed"]
        .as_array()
        .unwrap()
        .iter()
        .find(|a| a["action"] == "kitty_pass")
        .unwrap();
    let targets = pass_act["targets"].as_array().unwrap();
    assert_eq!(targets.len(), 2);
    assert_eq!(targets[0]["seat"], "p3");
    assert_eq!(targets[1]["seat"], "p5");

    // Passing to an opponent (p2) is illegal.
    assert!(
        engine
            .apply_action(
                "p1".into(),
                Some(engine.version()),
                json!({"action": "kitty_pass", "to": "p2"}),
            )
            .is_err()
    );

    // p1 looks at 1 off-suit card manually (5 left in kitty).
    engine
        .apply_action("p1".into(), Some(engine.version()), json!({"action": "kitty_draw"}))
        .unwrap();
    assert_eq!(engine.stock.len(), 5);

    // Pass directly to second teammate p5!
    engine
        .apply_action(
            "p1".into(),
            Some(engine.version()),
            json!({"action": "kitty_pass", "to": "p5"}),
        )
        .unwrap();
    assert_eq!(engine.phase, PitchPhase::Kitty);
    assert_eq!(engine.kitty_holder, Some(4));
    assert_eq!(engine.hands[4].len(), 6, "p5 auto-filled to 6 from kitty");
    assert_eq!(engine.stock.len(), 4);

    // Now p5 passes to p3 -> p3 looks through remaining 4 off-suit cards, exhausting the kitty!
    engine
        .apply_action(
            "p5".into(),
            Some(engine.version()),
            json!({"action": "kitty_pass", "to": "p3"}),
        )
        .unwrap();
    assert_eq!(engine.stock.len(), 0);
    assert_eq!(engine.phase, PitchPhase::Play);
    assert_card_conservation(&engine);
}

#[test]
fn six_handed_two_vs_two_vs_two_independent_pair_scoring_and_kitty() {
    let deck = DeckSpec::PITCH_54.build();
    let find_std = |suit: Suit, rank: Rank| -> Card {
        *deck
            .iter()
            .find(|c| matches!(c.face, CardFace::Standard { suit: s, rank: r } if s == suit && r == rank))
            .unwrap()
    };
    let hi_joker = *deck
        .iter()
        .find(|c| matches!(c.face, CardFace::Joker { joker: JokerKind::High }))
        .unwrap();
    let lo_joker = *deck
        .iter()
        .find(|c| matches!(c.face, CardFace::Joker { joker: JokerKind::Low }))
        .unwrap();

    let ace_h = find_std(Suit::Hearts, Rank::Ace);
    let king_h = find_std(Suit::Hearts, Rank::King);
    let jack_h = find_std(Suit::Hearts, Rank::Jack);
    let off_j = find_std(Suit::Diamonds, Rank::Jack);
    let ten_h = find_std(Suit::Hearts, Rank::Ten);
    let three_h = find_std(Suit::Hearts, Rank::Three);
    let off_3 = find_std(Suit::Diamonds, Rank::Three);
    let two_h = find_std(Suit::Hearts, Rank::Two);
    let nine_h = find_std(Suit::Hearts, Rank::Nine);
    let eight_h = find_std(Suit::Hearts, Rank::Eight);
    let seven_h = find_std(Suit::Hearts, Rank::Seven);
    let six_h = find_std(Suit::Hearts, Rank::Six);

    let used: HashSet<CardId> = [
        ace_h, king_h, jack_h, off_j, hi_joker, lo_joker, ten_h, three_h, off_3, two_h, nine_h,
        eight_h, seven_h, six_h,
    ]
    .iter()
    .map(|c| c.id)
    .collect();
    let rest: Vec<Card> = deck.iter().copied().filter(|c| !used.contains(&c.id)).collect();

    // Seats: p1(0), p2(1), p3(2), p4(3), p5(4), p6(5).
    // Opposite pairs: Pair 0 = {p1, p4}, Pair 1 = {p2, p5}, Pair 2 = {p3, p6}.
    let run_scenario = |bid: u8, start_scores: [i32; 6], must_bid_to_win: bool| -> PitchEngine {
        let mut rules = PitchRules::default();
        rules.enable_cut_ritual = false;
        rules.call_partner = false;
        rules.six_player_teams = SixPlayerTeams::TwoVsTwoVsTwo;
        rules.deal_cards = 8;
        rules.min_bid = 5;
        rules.must_bid_to_win = must_bid_to_win;
        rules.seed = Some(603);

        let mut engine = PitchEngine::new(six_seats(), rules).unwrap();
        for (i, sc) in start_scores.into_iter().enumerate() {
            engine.scores.insert(format!("p{}", i + 1), sc);
        }
        engine.hands = vec![
            vec![ace_h, king_h, nine_h, eight_h, seven_h, six_h], // p1 (Pair 0)
            vec![off_j, off_3],                                   // p2 (Pair 1)
            vec![hi_joker, two_h],                                // p3 (Pair 2)
            vec![jack_h, ten_h],                                  // p4 (Pair 0)
            vec![three_h],                                        // p5 (Pair 1)
            vec![lo_joker],                                       // p6 (Pair 2)
        ];
        engine.stock = vec![rest[0]];
        engine.discards = rest[1..].to_vec();
        engine.phase = PitchPhase::ChooseTrumpAndPartner;
        engine.high_bidder = Some(0);
        engine.high_bid = Some(bid);
        engine.turn_idx = 0;
        assert_card_conservation(&engine);

        engine
            .apply_action(
                "p1".into(),
                Some(engine.version()),
                json!({"action": "choose_trump", "suit": "hearts"}),
            )
            .unwrap();
        assert_eq!(engine.phase, PitchPhase::Kitty);
        assert_eq!(engine.partner_idx, Some(3), "opposite seat p4 is partner");
        assert!(
            engine
                .apply_action(
                    "p1".into(),
                    Some(engine.version()),
                    json!({"action": "kitty_pass", "to": "p3"}),
                )
                .is_err(),
            "p3 is not p1's partner in 2v2v2"
        );
        engine
            .apply_action(
                "p1".into(),
                Some(engine.version()),
                json!({"action": "kitty_pass", "to": "p4"}),
            )
            .unwrap();
        assert_eq!(engine.phase, PitchPhase::Play);

        let plays: &[(&str, Card)] = &[
            // Trick 1: p2 (Pair 1) wins with off_j(13), capturing off_j(1)+ten_h(1)+three_h(3)+lo_joker(1) = 6 pts.
            // p3 (Pair 2) keeps two_h(1) via two-takes-itself.
            ("p1", seven_h),
            ("p2", off_j),
            ("p3", two_h),
            ("p4", ten_h),
            ("p5", three_h),
            ("p6", lo_joker),
            // Trick 2: p1 (Pair 0) wins with ace_h(17), capturing off_3(3)+hi_joker(1)+jack_h(1)+ace_h(1) = 6 pts.
            ("p2", off_3),
            ("p3", hi_joker),
            ("p4", jack_h),
            ("p1", ace_h),
            // Remaining 4 single-card tricks by p1 (0 pts each).
            ("p1", king_h),
            ("p1", nine_h),
            ("p1", eight_h),
            ("p1", six_h),
        ];
        for &(s, card) in plays {
            engine
                .apply_action(
                    s.into(),
                    Some(engine.version()),
                    json!({"action": "play_card", "card_id": card.id}),
                )
                .unwrap();
        }
        assert_eq!(engine.phase, PitchPhase::HandSummary);
        engine
    };

    // Case 1: Pair 0 bids 6 and MAKES 6; Pair 1 takes 6; Pair 2 takes 1 (two-takes-itself).
    // Under must_bid_to_win = true, Pair 1 crosses 52 (48 + 6 = 54) WITHOUT winning!
    let made = run_scenario(6, [40, 48, 30, 40, 48, 30], true);
    let l1 = made.last_ledger.as_ref().unwrap();
    assert!(l1.bid_made);
    assert_eq!(l1.bidding_team_points, 6);
    assert_eq!(l1.defending_team_points, 7);
    assert_eq!(l1.score_deltas["p1"], 6);
    assert_eq!(l1.score_deltas["p4"], 6);
    assert_eq!(l1.score_deltas["p2"], 6, "Pair 1 gets ONLY its own 6 pts");
    assert_eq!(l1.score_deltas["p5"], 6);
    assert_eq!(l1.score_deltas["p3"], 1, "Pair 2 gets ONLY its own 1 pt (Low)");
    assert_eq!(l1.score_deltas["p6"], 1);
    assert!(!made.finished, "defending Pair 1 cannot win at 54 when must_bid_to_win=true");
    assert_eq!(made.scores["p2"], 54);

    // Case 2: Pair 0 bids 8 and is SET (-8); Pair 1 still gets +6, Pair 2 still gets +1.
    // With must_bid_to_win = false, Pair 1 wins at 54!
    let set_game = run_scenario(8, [40, 48, 30, 40, 48, 30], false);
    let l2 = set_game.last_ledger.as_ref().unwrap();
    assert!(!l2.bid_made);
    assert_eq!(l2.score_deltas["p1"], -8);
    assert_eq!(l2.score_deltas["p4"], -8);
    assert_eq!(l2.score_deltas["p2"], 6);
    assert_eq!(l2.score_deltas["p5"], 6);
    assert_eq!(l2.score_deltas["p3"], 1);
    assert_eq!(l2.score_deltas["p6"], 1);
    assert!(set_game.finished, "Pair 1 wins at 54 when must_bid_to_win=false");
    assert_eq!(set_game.winner.as_deref(), Some("p2"));
    let sheet = set_game.standings();
    assert_eq!(sheet.len(), 3);
    assert_eq!(sheet[1].seats, ["p2", "p5"]);
    assert_eq!(sheet[1].won, Some(true));
}

#[test]
fn six_handed_four_point_three_pair_game_pips_and_tie() {
    let deck = DeckSpec::STANDARD_52.build();
    let find_std = |suit: Suit, rank: Rank| -> Card {
        *deck
            .iter()
            .find(|c| matches!(c.face, CardFace::Standard { suit: s, rank: r } if s == suit && r == rank))
            .unwrap()
    };

    // 1. Live 6-handed 4-point deal deals 6 each and keeps 16 cards face down.
    // Dealer is p1 (idx 0), so p2 (idx 1) bids first; opposite partner of p2 is p5 (idx 4).
    let mut live = create(
        six_seats(),
        json!({
            "points_mode": "three", "award_game_point": true, "target_score": 11,
            "deal_cards": 6, "keep_cards": 6, "trump_only": false,
            "min_bid": 2, "max_bid": 4, "allow_moon": false,
            "six_player_teams": "2v2v2", "call_partner": false,
            "enable_cut_ritual": false, "seed": 604
        }),
    )
    .unwrap();
    assert_eq!(live.snapshot()["stock"].as_array().unwrap().len(), 16);
    live.apply_action("p2".into(), None, json!({"action": "bid", "amount": 2}))
        .unwrap();
    for s in ["p3", "p4", "p5", "p6", "p1"] {
        live.apply_action(s.into(), None, json!({"action": "pass"})).unwrap();
    }
    live.apply_action("p2".into(), None, json!({"action": "choose_trump", "suit": "spades"}))
        .unwrap();
    let view = live.view_for(Some("p2".into()));
    assert_eq!(view.phase, "play");
    assert_eq!(view.state["partner_seat"], "p5");

    // 2. Deterministic 3-pair Game pip test: Pair 2 ({p3, p6}) wins Game uniquely.
    let ten_d = find_std(Suit::Diamonds, Rank::Ten);
    let mut rules = PitchRules::default();
    rules.points_mode = PointsMode::Three;
    rules.award_game_point = true;
    rules.target_score = 11;
    rules.deal_cards = 6;
    rules.keep_cards = 6;
    rules.trump_only = false;
    rules.six_player_teams = SixPlayerTeams::TwoVsTwoVsTwo;
    rules.call_partner = false;
    rules.enable_cut_ritual = false;
    rules.seed = Some(605);
    let mut e = PitchEngine::new(six_seats(), rules).unwrap();

    let king_s = find_std(Suit::Spades, Rank::King); // 3 pips
    let two_s = find_std(Suit::Spades, Rank::Two); // 0 pips
    let ace_c = find_std(Suit::Clubs, Rank::Ace); // 4 pips
    let four_c = find_std(Suit::Clubs, Rank::Four);
    let five_c = find_std(Suit::Clubs, Rank::Five);
    let six_c = find_std(Suit::Clubs, Rank::Six);
    let seven_c = find_std(Suit::Clubs, Rank::Seven);
    let eight_c = find_std(Suit::Clubs, Rank::Eight);
    let nine_c = find_std(Suit::Clubs, Rank::Nine);
    let ace_d = find_std(Suit::Diamonds, Rank::Ace); // 4 pips
    let four_d = find_std(Suit::Diamonds, Rank::Four);

    let used: HashSet<CardId> = [
        king_s, two_s, ace_c, ten_d, four_c, five_c, six_c, seven_c, eight_c, nine_c, ace_d,
        four_d,
    ]
    .iter()
    .map(|c| c.id)
    .collect();
    let rest: Vec<Card> = deck.iter().copied().filter(|c| !used.contains(&c.id)).collect();
    e.hands = vec![
        vec![king_s, four_d],
        vec![four_c, ace_d],
        vec![five_c, two_s],
        vec![six_c, nine_c],
        vec![seven_c, ace_c],
        vec![eight_c, ten_d],
    ];
    e.stock = rest[..16].to_vec();
    e.discards = rest[16..].to_vec();
    e.phase = PitchPhase::Play;
    e.high_bidder = Some(0);
    e.high_bid = Some(2);
    e.trump = Some(Suit::Spades);
    e.partner_idx = Some(3);
    e.partner_revealed = true;
    e.exchanged = vec![true; 6];
    e.trick_leader = Some(0);
    e.turn_idx = 0;

    for &(s, card) in &[
        // Trick 1: p1 leads 4♦; p3 is void in diamonds and trumps in with 2♠ -> Pair 2 wins 18 pips!
        ("p1", four_d), ("p2", ace_d), ("p3", two_s), ("p4", nine_c), ("p5", ace_c), ("p6", ten_d),
        // Trick 2: p3 leads 5♣; p1 is void in clubs and trumps in with K♠ -> Pair 0 wins 3 pips!
        ("p3", five_c), ("p4", six_c), ("p5", seven_c), ("p6", eight_c), ("p1", king_s), ("p2", four_c),
    ] {
        e.apply_action(s.into(), Some(e.version()), json!({"action": "play_card", "card_id": card.id}))
            .unwrap();
    }
    let l_win = e.last_ledger.clone().unwrap();
    let game_award = l_win.awards.iter().find(|a| a.category == "game").unwrap();
    assert_eq!(game_award.won_by.as_deref(), Some("p3"));
    // Pair 2 ({p3, p6}) got Low (1) + Game (1) = 2; Pair 1 ({p2, p5}) got 0; Pair 0 ({p1, p4}) got High (1) < bid 2 -> set (-2).
    assert_eq!(l_win.score_deltas["p3"], 2);
    assert_eq!(l_win.score_deltas["p6"], 2);
    assert_eq!(l_win.score_deltas["p2"], 0);
    assert_eq!(l_win.score_deltas["p5"], 0);
    assert_eq!(l_win.score_deltas["p1"], -2);

    // 3. Tie for Game between Pair 0 ({p1, p4}) and Pair 1 ({p2, p5}) (4 pips each, Pair 2 has 0) -> no Game award.
    let mut tie_rules = PitchRules::default();
    tie_rules.points_mode = PointsMode::Three;
    tie_rules.award_game_point = true;
    tie_rules.deal_cards = 6;
    tie_rules.keep_cards = 6;
    tie_rules.trump_only = false;
    tie_rules.six_player_teams = SixPlayerTeams::TwoVsTwoVsTwo;
    tie_rules.call_partner = false;
    tie_rules.enable_cut_ritual = false;
    tie_rules.seed = Some(606);
    let mut tie_e = PitchEngine::new(six_seats(), tie_rules).unwrap();
    let ace_s = find_std(Suit::Spades, Rank::Ace);
    let ace_h = find_std(Suit::Hearts, Rank::Ace);
    let d5 = find_std(Suit::Diamonds, Rank::Five);
    let d6 = find_std(Suit::Diamonds, Rank::Six);
    let d7 = find_std(Suit::Diamonds, Rank::Seven);
    let used2: HashSet<CardId> = [
        ace_s, two_s, ace_h, four_c, five_c, six_c, seven_c, eight_c, four_d, d5, d6, d7,
    ]
    .iter()
    .map(|c| c.id)
    .collect();
    let rest2: Vec<Card> = deck.iter().copied().filter(|c| !used2.contains(&c.id)).collect();
    tie_e.hands = vec![
        vec![ace_s, four_d],
        vec![four_c, two_s],
        vec![five_c, d5],
        vec![six_c, d6],
        vec![seven_c, ace_h],
        vec![eight_c, d7],
    ];
    tie_e.stock = rest2[..16].to_vec();
    tie_e.discards = rest2[16..].to_vec();
    tie_e.phase = PitchPhase::Play;
    tie_e.high_bidder = Some(0);
    tie_e.high_bid = Some(2);
    tie_e.trump = Some(Suit::Spades);
    tie_e.partner_idx = Some(3);
    tie_e.partner_revealed = true;
    tie_e.exchanged = vec![true; 6];
    tie_e.trick_leader = Some(0);
    tie_e.turn_idx = 0;
    for &(s, card) in &[
        // Trick 1: p1 leads 4♦; p2 is void in diamonds and trumps in with 2♠; p5 sloughs A♥ -> Pair 1 wins 4 pips!
        ("p1", four_d), ("p2", two_s), ("p3", d5), ("p4", d6), ("p5", ace_h), ("p6", d7),
        // Trick 2: p2 leads 4♣; p1 is void in clubs and trumps in with A♠ -> Pair 0 wins 4 pips!
        ("p2", four_c), ("p3", five_c), ("p4", six_c), ("p5", seven_c), ("p6", eight_c), ("p1", ace_s),
    ] {
        tie_e
            .apply_action(s.into(), Some(tie_e.version()), json!({"action": "play_card", "card_id": card.id}))
            .unwrap();
    }
    let l_tie = tie_e.last_ledger.as_ref().unwrap();
    let tie_game = l_tie.awards.iter().find(|a| a.category == "game").unwrap();
    assert!(tie_game.won_by.is_none(), "tied top pairs (4 vs 4) must not award Game");
}

#[test]
fn default_rules_retire_cut_ritual_and_start_in_auction() {
    let defaults = PitchRules::default();
    assert!(!defaults.enable_cut_ritual);

    let engine = PitchEngine::new(five_seats(), defaults).unwrap();
    assert_eq!(engine.phase, PitchPhase::Auction);
    let view = engine.view_for(Some("may".into()));
    assert_eq!(view.phase, "auction");
    assert_eq!(view.state["your_hand"].as_array().unwrap().len(), 9);
    assert_eq!(view.state["stock_count"], 9);

    // Explicit opt-in remains functional for legacy rules or tests.
    let mut with_cut = PitchRules::default();
    with_cut.enable_cut_ritual = true;
    let cut_engine = PitchEngine::new(five_seats(), with_cut).unwrap();
    assert_eq!(cut_engine.phase, PitchPhase::Cut);
}
