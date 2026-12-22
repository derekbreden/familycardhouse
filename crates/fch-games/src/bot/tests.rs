use super::{BotMemory, choose_action, choose_action_for_engine, is_family_safe_bot_word};
use crate::create_game;
use fch_core::{GameKind, SeatId, SeatView};
use serde_json::{Map, Value, json};
use std::collections::{BTreeMap, HashMap};

fn card_json(id: u32, suit: &str, rank: &str) -> Value {
    json!({
        "id": id,
        "deck_index": 0,
        "face": { "kind": "standard", "suit": suit, "rank": rank }
    })
}

fn joker_json(id: u32, kind: &str) -> Value {
    json!({
        "id": id,
        "deck_index": 0,
        "face": { "kind": "joker", "joker": kind }
    })
}

#[allow(clippy::too_many_arguments)]
fn pitch_view(
    seat: &str,
    seats: &[&str],
    phase: &str,
    points_mode: &str,
    award_game_point: bool,
    six_player_teams: &str,
    deal_cards: usize,
    keep_cards: usize,
    min_bid: i32,
    max_bid: i32,
    stock_count: usize,
    hand: Vec<Value>,
    hand_counts: Option<Map<String, Value>>,
    high_bid: Option<i32>,
    high_bidder: Option<&str>,
    trump: Option<&str>,
    current_trick: Vec<Value>,
    legal_allowed: Vec<Value>,
) -> SeatView {
    let counts = hand_counts.unwrap_or_else(|| {
        seats
            .iter()
            .map(|&s| (s.to_owned(), json!(hand.len())))
            .collect()
    });
    let exchange_done: Map<String, Value> =
        seats.iter().map(|&s| (s.to_owned(), json!(false))).collect();
    let tricks_won: Map<String, Value> = seats.iter().map(|&s| (s.to_owned(), json!(0))).collect();
    let scores: BTreeMap<String, i32> = seats.iter().map(|&s| (s.to_owned(), 0)).collect();

    let state = json!({
        "hand_number": 1,
        "seats": seats,
        "dealer": seats[0],
        "cutter": seats.last().copied().unwrap_or(seats[0]),
        "rules": {
            "points_mode": points_mode,
            "target_score": if points_mode == "three" { 11 } else { 52 },
            "deal_cards": deal_cards,
            "keep_cards": keep_cards,
            "min_bid": min_bid,
            "max_bid": max_bid,
            "allow_moon": points_mode != "three",
            "stick_dealer": false,
            "six_player_teams": six_player_teams,
            "low_to_captor": false,
            "first_joker_high": true,
            "allow_call_joker": false,
            "must_bid_to_win": true,
            "auto_discard": true,
            "call_partner": seats.len() == 5,
            "reveal_partner_immediately": false,
            "enable_cut_ritual": false,
            "trump_only": points_mode != "three",
            "award_game_point": award_game_point,
            "allow_rewind": false,
        },
        "your_hand": hand,
        "hand_counts": counts,
        "stock_count": stock_count,
        "discard_count": 0,
        "auction": {
            "history": [],
            "high_bidder": high_bidder,
            "high_bid": high_bid,
            "high_bid_moon": false,
            "turn": seat,
        },
        "trump": trump,
        "called_partner_label": Value::Null,
        "partner_revealed": false,
        "partner_seat": Value::Null,
        "bidding_team": [],
        "you_are_partner": false,
        "going_alone": false,
        "exchange_done": exchange_done,
        "kitty": {
            "holder": if phase == "kitty" { json!(seat) } else { Value::Null },
            "partner": Value::Null,
            "partners": [],
            "remaining": stock_count,
            "current_run_misses": 0,
        },
        "exchange_log": [],
        "seat_exchange": {},
        "your_exchange": Value::Null,
        "trick_number": 1,
        "current_trick": current_trick,
        "last_trick": Value::Null,
        "tricks_won": tricks_won,
        "last_ledger": Value::Null,
        "ledger_history": [],
        "winner": Value::Null,
        "pending_rewind": Value::Null,
        "can_rewind": false,
        "chatter": [],
    });

    SeatView {
        kind: GameKind::Pitch,
        version: 1,
        seat: Some(seat.to_owned()),
        phase: phase.to_owned(),
        active_seats: vec![seat.to_owned()],
        finished: false,
        scores,
        state,
        legal_actions: json!({ "allowed": legal_allowed }),
        summary: String::new(),
    }
}

#[allow(clippy::too_many_arguments)]
fn bridge_view(
    seat: &str,
    seats: &[&str; 4],
    phase: &str,
    hand: Vec<Value>,
    high_bid: Value,
    contract: Value,
    dummy_exposed: bool,
    dummy_hand: Option<Vec<Value>>,
    current_trick: Vec<Value>,
    pending_claim: Value,
    legal_allowed: Vec<Value>,
) -> SeatView {
    let hand_counts: Map<String, Value> = seats
        .iter()
        .map(|&s| (s.to_owned(), json!(hand.len())))
        .collect();
    let scores: BTreeMap<String, i32> = seats.iter().map(|&s| (s.to_owned(), 0)).collect();
    let state = json!({
        "deal_number": 1,
        "seats": seats,
        "partnerships": { "NS": [seats[0], seats[2]], "EW": [seats[1], seats[3]] },
        "dealer": seats[0],
        "vulnerability": { "ns": false, "ew": false },
        "rules": { "scoring_mode": "chicago", "allow_undo_agreement": false, "deals_per_match": 4 },
        "your_hand": hand,
        "hand_counts": hand_counts,
        "auction": {
            "history": [],
            "high_bid": high_bid,
            "doubling": "none",
            "consecutive_passes": 0,
        },
        "contract": contract,
        "dummy_exposed": dummy_exposed,
        "dummy_hand": dummy_hand,
        "turn_hand_seat": seat,
        "controlling_seat": seat,
        "trick_number": 1,
        "current_trick": current_trick,
        "last_trick": Value::Null,
        "tricks_won": { "NS": 0, "EW": 0 },
        "pending_claim": pending_claim,
    });
    SeatView {
        kind: GameKind::Bridge,
        version: 1,
        seat: Some(seat.to_owned()),
        phase: phase.to_owned(),
        active_seats: vec![seat.to_owned()],
        finished: false,
        scores,
        state,
        legal_actions: json!({ "allowed": legal_allowed }),
        summary: String::new(),
    }
}

#[allow(clippy::too_many_arguments)]
fn cribbage_view(
    seat: &str,
    seats: &[&str],
    tracks: Vec<Value>,
    phase: &str,
    dealer: &str,
    my_hand: Vec<Value>,
    starter: Value,
    current_show: Value,
    legal_actions: Value,
) -> SeatView {
    let scores: BTreeMap<String, i32> = seats.iter().map(|&s| (s.to_owned(), 0)).collect();
    let state = json!({
        "rules": { "target_score": 121, "scoring_mode": "count_aloud", "enable_skunk_tracking": true },
        "seats": seats,
        "tracks": tracks,
        "hand_number": 1,
        "dealer": dealer,
        "deck_count": 40,
        "crib_count": 4,
        "starter": starter,
        "my_hand": my_hand,
        "running_count": 25,
        "pegging_pile": [],
        "current_show": current_show,
    });
    SeatView {
        kind: GameKind::Cribbage,
        version: 1,
        seat: Some(seat.to_owned()),
        phase: phase.to_owned(),
        active_seats: vec![seat.to_owned()],
        finished: false,
        scores,
        state,
        legal_actions,
        summary: String::new(),
    }
}

fn nerts_player(seat_id: &str, stuck_voted: bool, stock_count: u64, waste_count: u64) -> Value {
    json!({
        "seat_id": seat_id,
        "deck_index": 0,
        "nerts_count": 10,
        "work_piles": [[], [], [], []],
        "stock_count": stock_count,
        "waste_count": waste_count,
        "stuck_voted": stuck_voted,
        "can_call_nerts": false,
        "score": 0,
    })
}

fn nerts_view(
    seat: &str,
    players: Vec<Value>,
    can_vote_stuck: bool,
    can_flip_stock: bool,
    foundation_plays: Vec<Value>,
    work_moves: Vec<Value>,
) -> SeatView {
    SeatView {
        kind: GameKind::Nerts,
        version: 10,
        seat: Some(seat.to_owned()),
        phase: "playing".to_owned(),
        active_seats: vec![seat.to_owned()],
        finished: false,
        scores: BTreeMap::from([(seat.to_owned(), 0)]),
        state: json!({
            "round": 1,
            "rules": { "nerts_pile_size": 13, "target_score": 100, "flip_count": 3 },
            "foundations": [],
            "last_foundation_play": Value::Null,
            "players": players,
        }),
        legal_actions: json!({
            "can_call_nerts": false,
            "can_flip_stock": can_flip_stock,
            "can_vote_stuck": can_vote_stuck,
            "next_round": false,
            "foundation_plays": foundation_plays,
            "work_moves": work_moves,
        }),
        summary: String::new(),
    }
}

fn seat_ids(names: &[&str]) -> Vec<SeatId> {
    names.iter().map(|&s| s.to_owned()).collect()
}

// MARK: - 1. Pitch Tests

#[test]
fn pitch_four_point_bids_up_to_four_and_no_fake_three_bonus() {
    let mut mem = BotMemory::new();
    let seats = ["You", "Grandpa", "May", "Frank"];
    let legal = vec![
        json!({ "action": "pass" }),
        json!({ "action": "bid", "min_amount": 2, "max_amount": 4 }),
    ];

    // Strong 6-card hand A♥ Q♥ 2♥ opens at 2.
    let aq2 = vec![
        card_json(1, "hearts", "ace"),
        card_json(2, "hearts", "queen"),
        card_json(3, "hearts", "two"),
        card_json(4, "clubs", "seven"),
        card_json(5, "diamonds", "five"),
        card_json(6, "spades", "four"),
    ];
    let v_aq2 = pitch_view(
        "Grandpa", &seats, "auction", "three", true, "3v3", 6, 6, 2, 4, 28, aq2, None, None, None,
        None, vec![], legal.clone(),
    );
    let act_aq2 = choose_action(GameKind::Pitch, &v_aq2, &mut mem).unwrap();
    assert_eq!(act_aq2, json!({ "action": "bid", "amount": 2 }));

    // Monster 4-point hand A♥ K♥ J♥ 2♥ bids 4 (not capped at 3!).
    let monster = vec![
        card_json(11, "hearts", "ace"),
        card_json(12, "hearts", "king"),
        card_json(13, "hearts", "jack"),
        card_json(14, "hearts", "two"),
        card_json(15, "clubs", "seven"),
        card_json(16, "spades", "four"),
    ];
    let v_monster = pitch_view(
        "Grandpa", &seats, "auction", "three", true, "3v3", 6, 6, 2, 4, 28, monster, None, None,
        None, None, vec![], legal.clone(),
    );
    let act_monster = choose_action(GameKind::Pitch, &v_monster, &mut mem).unwrap();
    assert_eq!(act_monster, json!({ "action": "bid", "amount": 4 }));

    // 3 of trump is worth 0 in 4-point Pitch: A♥ 3♥ 4♥ + rags must pass.
    let three_hand = vec![
        card_json(21, "hearts", "ace"),
        card_json(22, "hearts", "three"),
        card_json(23, "hearts", "four"),
        card_json(24, "clubs", "seven"),
        card_json(25, "diamonds", "six"),
        card_json(26, "spades", "five"),
    ];
    let v_three = pitch_view(
        "Grandpa", &seats, "auction", "three", true, "3v3", 6, 6, 2, 4, 28, three_hand, None,
        None, None, None, vec![], legal,
    );
    let act_three = choose_action(GameKind::Pitch, &v_three, &mut mem).unwrap();
    assert_eq!(act_three, json!({ "action": "pass" }));
}

#[test]
fn pitch_ten_point_and_six_player_kitty_adjustments() {
    let mut mem = BotMemory::new();
    let six_seats = ["You", "Grandpa", "May", "Frank", "Jo", "Sam"];

    // 6-player 2v2v2 10-point (8+6 kitty, min_bid = 4) honors min_bid 4.
    let opening_hand = vec![
        card_json(1, "hearts", "ace"),
        card_json(2, "hearts", "king"),
        card_json(3, "hearts", "jack"),
        card_json(4, "hearts", "seven"),
        card_json(5, "clubs", "eight"),
        card_json(6, "clubs", "five"),
        card_json(7, "spades", "nine"),
        card_json(8, "spades", "four"),
    ];
    let v_2v2v2 = pitch_view(
        "Grandpa",
        &six_seats,
        "auction",
        "ten",
        false,
        "2v2v2",
        8,
        6,
        4,
        10,
        6,
        opening_hand,
        None,
        None,
        None,
        None,
        vec![],
        vec![
            json!({ "action": "pass" }),
            json!({ "action": "bid", "min_amount": 4, "max_amount": 10 }),
        ],
    );
    let open_act = choose_action(GameKind::Pitch, &v_2v2v2, &mut mem).unwrap();
    assert_eq!(open_act, json!({ "action": "bid", "amount": 4 }));

    // 5-player 10-point monster hand scales down to 6–7 (not 8–9).
    let monster10 = vec![
        card_json(11, "hearts", "ace"),
        card_json(12, "hearts", "king"),
        card_json(13, "hearts", "queen"),
        card_json(14, "hearts", "jack"),
        joker_json(15, "high"),
        card_json(16, "hearts", "three"),
        card_json(17, "clubs", "eight"),
        card_json(18, "spades", "seven"),
        card_json(19, "spades", "four"),
    ];
    let five_seats = ["You", "Grandpa", "May", "Frank", "Jo"];
    let v_10 = pitch_view(
        "Grandpa",
        &five_seats,
        "auction",
        "ten",
        false,
        "3v3",
        9,
        6,
        5,
        10,
        9,
        monster10,
        None,
        None,
        None,
        None,
        vec![],
        vec![
            json!({ "action": "pass" }),
            json!({ "action": "bid", "min_amount": 5, "max_amount": 10 }),
        ],
    );
    let act10 = choose_action(GameKind::Pitch, &v_10, &mut mem).unwrap();
    let bid10 = act10["amount"].as_i64().unwrap();
    assert!((6..=7).contains(&bid10), "expected 6..=7, got {bid10}");

    // 6-player 3v3 no-kitty (stock_count = 0) bids lower than 5-player with 9-card kitty.
    let strong = vec![
        card_json(31, "hearts", "ace"),
        card_json(32, "hearts", "king"),
        card_json(33, "hearts", "jack"),
        card_json(34, "hearts", "ten"),
        card_json(35, "hearts", "three"),
        card_json(36, "clubs", "eight"),
        card_json(37, "clubs", "six"),
        card_json(38, "spades", "seven"),
        card_json(39, "spades", "four"),
    ];
    let with_kitty = pitch_view(
        "Grandpa",
        &five_seats,
        "auction",
        "thirteen",
        false,
        "3v3",
        9,
        6,
        5,
        13,
        9,
        strong.clone(),
        None,
        None,
        None,
        None,
        vec![],
        vec![
            json!({ "action": "pass" }),
            json!({ "action": "bid", "min_amount": 5, "max_amount": 13 }),
        ],
    );
    let no_kitty = pitch_view(
        "Grandpa",
        &six_seats,
        "auction",
        "thirteen",
        false,
        "3v3",
        9,
        6,
        6,
        13,
        0,
        strong,
        None,
        None,
        None,
        None,
        vec![],
        vec![
            json!({ "action": "pass" }),
            json!({ "action": "bid", "min_amount": 6, "max_amount": 13 }),
        ],
    );
    let bid_kitty = choose_action(GameKind::Pitch, &with_kitty, &mut mem).unwrap()["amount"]
        .as_i64()
        .unwrap();
    let bid_no_kitty = choose_action(GameKind::Pitch, &no_kitty, &mut mem).unwrap()["amount"]
        .as_i64()
        .unwrap();
    assert!(bid_no_kitty < bid_kitty);
}

#[test]
fn pitch_play_skipped_last_seat_never_feeds_boss_ace_announce_out_and_kitty_done() {
    let mut mem = BotMemory::new();
    let seats = ["North", "East", "South", "West"];
    let trick = vec![json!({
        "seat": "North",
        "card": card_json(100, "hearts", "king"),
        "burned_cards": [],
    })];
    let counts: Map<String, Value> = [
        ("North".into(), json!(2)),
        ("East".into(), json!(0)),
        ("South".into(), json!(3)),
        ("West".into(), json!(0)),
    ]
    .into_iter()
    .collect();

    // Case A: East & West out of trump -> South is last and feeds 3♥ (id 2), NOT boss A♥ or 9♥.
    let hand_three = vec![
        card_json(1, "hearts", "ace"),
        card_json(2, "hearts", "three"),
        card_json(3, "hearts", "nine"),
    ];
    let v_feed = pitch_view(
        "South",
        &seats,
        "play",
        "thirteen",
        false,
        "3v3",
        9,
        6,
        5,
        13,
        0,
        hand_three,
        Some(counts.clone()),
        Some(6),
        Some("North"),
        Some("hearts"),
        trick.clone(),
        vec![json!({ "action": "play_card", "playable_card_ids": [1, 2, 3] })],
    );
    let act_feed = choose_action(GameKind::Pitch, &v_feed, &mut mem).unwrap();
    assert_eq!(act_feed, json!({ "action": "play_card", "card_id": 2 }));

    // Case B: Holding only boss A♥ (1) and 9♥ (3) -> saves boss A♥ and plays 9♥.
    let hand_ace_nine = vec![
        card_json(1, "hearts", "ace"),
        card_json(3, "hearts", "nine"),
    ];
    let v_save_ace = pitch_view(
        "South",
        &seats,
        "play",
        "thirteen",
        false,
        "3v3",
        9,
        6,
        5,
        13,
        0,
        hand_ace_nine.clone(),
        Some(counts),
        Some(6),
        Some("North"),
        Some("hearts"),
        trick,
        vec![json!({ "action": "play_card", "playable_card_ids": [1, 3] })],
    );
    let act_save = choose_action(GameKind::Pitch, &v_save_ace, &mut mem).unwrap();
    assert_eq!(act_save, json!({ "action": "play_card", "card_id": 3 }));

    // Case C: `announce_out` takes priority when allowed.
    let v_out = pitch_view(
        "South",
        &seats,
        "play",
        "thirteen",
        false,
        "3v3",
        9,
        6,
        5,
        13,
        0,
        vec![card_json(50, "clubs", "ace")],
        None,
        Some(6),
        Some("North"),
        Some("hearts"),
        vec![],
        vec![
            json!({ "action": "announce_out" }),
            json!({ "action": "show_off_card", "card_ids": [50] }),
        ],
    );
    assert_eq!(
        choose_action(GameKind::Pitch, &v_out, &mut mem),
        Some(json!({ "action": "announce_out" }))
    );

    // Case D: Defensive `kitty_done` handling.
    let v_done = pitch_view(
        "South",
        &seats,
        "kitty",
        "thirteen",
        false,
        "3v3",
        9,
        6,
        5,
        13,
        0,
        hand_ace_nine,
        None,
        Some(6),
        Some("North"),
        Some("hearts"),
        vec![],
        vec![json!({ "action": "kitty_done", "kitty_remaining": 0 })],
    );
    assert_eq!(
        choose_action(GameKind::Pitch, &v_done, &mut mem),
        Some(json!({ "action": "kitty_done" }))
    );
}

#[test]
fn pitch_live_engines_finish_full_hands_across_variants() {
    let variants: Vec<(Vec<&str>, Value)> = vec![
        (vec!["You", "Grandpa", "May", "Frank", "Jo"], json!({ "seed": 42 })),
        (
            vec!["You", "Grandpa", "May", "Frank"],
            json!({ "seed": 119, "call_partner": false }),
        ),
        (
            vec!["You", "Grandpa", "May", "Frank", "Jo", "Sam"],
            json!({ "seed": 77, "six_player_teams": "3v3", "deal_cards": 9, "min_bid": 6, "stick_dealer": true }),
        ),
        (
            vec!["You", "Grandpa", "May", "Frank", "Jo", "Sam"],
            json!({ "seed": 88, "six_player_teams": "2v2v2", "deal_cards": 8, "min_bid": 5 }),
        ),
        (
            vec!["You", "Grandpa", "May", "Frank"],
            json!({ "seed": 19, "points_mode": "three", "deal_cards": 6, "keep_cards": 6, "min_bid": 2, "max_bid": 4, "award_game_point": true, "trump_only": false, "allow_moon": false, "call_partner": false }),
        ),
    ];

    for (names, rules) in variants {
        let mut engine = create_game(GameKind::Pitch, seat_ids(&names), Some(rules)).unwrap();
        let mut mem = BotMemory::new();
        for _ in 0..250 {
            let v = engine.view_for(None);
            if v.finished || v.phase == "hand_summary" {
                break;
            }
            let actor = v.active_seats[0].clone();
            let act = choose_action_for_engine(engine.as_ref(), &actor, &mut mem)
                .unwrap_or_else(|| panic!("no Pitch bot action for {actor} in {}", v.phase));
            engine
                .apply_action(actor, Some(v.version), act)
                .expect("Pitch bot action must be legal");
        }
        let end = engine.view_for(None);
        assert!(
            end.finished || end.phase == "hand_summary",
            "Pitch hand did not conclude: phase={}",
            end.phase
        );
    }
}

// MARK: - 2. Bridge Tests

#[test]
fn bridge_bidding_prefers_3nt_over_4minor_and_allows_5minor_with_custom_seat_names() {
    let mut mem = BotMemory::new();
    let seats = ["Alice", "Bob", "Carol", "Dave"];
    let bid_options: Vec<Value> = [
        (3, "clubs"),
        (3, "diamonds"),
        (3, "hearts"),
        (3, "spades"),
        (3, "notrump"),
        (4, "clubs"),
        (4, "diamonds"),
        (4, "hearts"),
        (4, "spades"),
        (5, "clubs"),
        (5, "diamonds"),
    ]
    .into_iter()
    .map(|(l, s)| json!({ "level": l, "strain": s }))
    .collect();
    let legal = vec![
        json!({ "action": "pass" }),
        json!({ "action": "bid", "options": bid_options }),
    ];

    // Balanced 14 HCP with 4 clubs over partner Carol's 2♣ raise -> 3NT (never 4♣).
    let balanced = vec![
        card_json(1, "clubs", "ace"),
        card_json(2, "clubs", "king"),
        card_json(3, "clubs", "seven"),
        card_json(4, "clubs", "three"),
        card_json(5, "spades", "ace"),
        card_json(6, "spades", "eight"),
        card_json(7, "spades", "four"),
        card_json(8, "hearts", "king"),
        card_json(9, "hearts", "nine"),
        card_json(10, "hearts", "two"),
        card_json(11, "diamonds", "seven"),
        card_json(12, "diamonds", "five"),
        card_json(13, "diamonds", "two"),
    ];
    let v_3nt = bridge_view(
        "Alice",
        &seats,
        "auction",
        balanced,
        json!({ "seat": "Carol", "level": 2, "strain": "clubs" }),
        Value::Null,
        false,
        None,
        vec![],
        Value::Null,
        legal.clone(),
    );
    assert_eq!(
        choose_action(GameKind::Bridge, &v_3nt, &mut mem),
        Some(json!({ "action": "bid", "level": 3, "strain": "notrump" }))
    );

    // Distributional 6-club hand with singleton spade over partner's 2♣ -> 5♣.
    let dist = vec![
        card_json(21, "clubs", "ace"),
        card_json(22, "clubs", "king"),
        card_json(23, "clubs", "queen"),
        card_json(24, "clubs", "ten"),
        card_json(25, "clubs", "six"),
        card_json(26, "clubs", "three"),
        card_json(27, "hearts", "ace"),
        card_json(28, "hearts", "eight"),
        card_json(29, "hearts", "four"),
        card_json(30, "diamonds", "king"),
        card_json(31, "diamonds", "seven"),
        card_json(32, "diamonds", "two"),
        card_json(33, "spades", "five"),
    ];
    let v_5c = bridge_view(
        "Alice",
        &seats,
        "auction",
        dist,
        json!({ "seat": "Carol", "level": 2, "strain": "clubs" }),
        Value::Null,
        false,
        None,
        vec![],
        Value::Null,
        legal,
    );
    assert_eq!(
        choose_action(GameKind::Bridge, &v_5c, &mut mem),
        Some(json!({ "action": "bid", "level": 5, "strain": "clubs" }))
    );
}

#[test]
fn bridge_rejects_fraudulent_claim_and_accepts_honest_claim() {
    let mut mem = BotMemory::new();
    let seats = ["North", "East", "South", "West"];
    let contract = json!({
        "level": 4, "strain": "spades", "doubling": "none",
        "declarer": "South", "declarer_idx": 2, "dummy": "North", "dummy_idx": 0,
        "declaring_side": "NS", "vulnerable": false,
    });
    let legal = vec![
        json!({ "action": "accept_claim" }),
        json!({ "action": "reject_claim" }),
    ];

    let defender_ace = vec![
        card_json(1, "spades", "ace"),
        card_json(2, "clubs", "seven"),
        card_json(3, "diamonds", "five"),
        card_json(4, "hearts", "three"),
    ];
    let fraud_claim = json!({
        "proposer": "South", "proposer_side": "NS",
        "tricks_claimed": 4, "remaining_tricks": 4, "note": Value::Null, "acceptances": [],
    });
    let v_fraud = bridge_view(
        "East",
        &seats,
        "play",
        defender_ace.clone(),
        Value::Null,
        contract.clone(),
        true,
        None,
        vec![],
        fraud_claim.clone(),
        legal.clone(),
    );
    assert_eq!(
        choose_action(GameKind::Bridge, &v_fraud, &mut mem),
        Some(json!({ "action": "reject_claim" }))
    );

    // Conceding 1 trick for East's A♠ -> accept.
    let partial_claim = json!({
        "proposer": "South", "proposer_side": "NS",
        "tricks_claimed": 3, "remaining_tricks": 4, "note": Value::Null, "acceptances": [],
    });
    let v_partial = bridge_view(
        "East",
        &seats,
        "play",
        defender_ace,
        Value::Null,
        contract.clone(),
        true,
        None,
        vec![],
        partial_claim,
        legal.clone(),
    );
    assert_eq!(
        choose_action(GameKind::Bridge, &v_partial, &mut mem),
        Some(json!({ "action": "accept_claim" }))
    );

    // All-tricks claim against pure rags -> accept.
    let rags = vec![
        card_json(11, "clubs", "seven"),
        card_json(12, "diamonds", "five"),
        card_json(13, "hearts", "three"),
        card_json(14, "clubs", "two"),
    ];
    let v_rags = bridge_view(
        "East",
        &seats,
        "play",
        rags,
        Value::Null,
        contract,
        true,
        None,
        vec![],
        fraud_claim,
        legal,
    );
    assert_eq!(
        choose_action(GameKind::Bridge, &v_rags, &mut mem),
        Some(json!({ "action": "accept_claim" }))
    );
}

#[test]
fn bridge_live_engine_finishes_full_deal() {
    let mut engine = create_game(
        GameKind::Bridge,
        seat_ids(&["North", "East", "South", "West"]),
        Some(json!({ "seed": 55, "allow_undo_agreement": false })),
    )
    .unwrap();
    let mut mem = BotMemory::new();
    for _ in 0..150 {
        let v = engine.view_for(None);
        if v.finished || v.phase == "hand_summary" {
            break;
        }
        let actor = v.active_seats[0].clone();
        let act = choose_action_for_engine(engine.as_ref(), &actor, &mut mem).unwrap();
        engine
            .apply_action(actor, Some(v.version), act)
            .expect("Bridge bot action must be legal");
    }
    let summary = engine.view_for(Some("South".into()));
    assert_eq!(summary.phase, "hand_summary");
    let next = choose_action(GameKind::Bridge, &summary, &mut mem).unwrap();
    assert_eq!(next, json!({ "action": "next_hand" }));
}

// MARK: - 3. Cribbage Tests

#[test]
fn cribbage_four_player_partner_crib_guarded_go_and_muggins_over_under_claims() {
    let mut mem = BotMemory::new();
    let four_seats = ["You", "Grandpa", "May", "Frank"];
    let tracks = vec![
        json!({ "team_id": "ns", "members": ["You", "May"], "front_peg": 0, "back_peg": 0, "skunk_status": "none" }),
        json!({ "team_id": "ew", "members": ["Grandpa", "Frank"], "front_peg": 0, "back_peg": 0, "skunk_status": "none" }),
    ];
    let hand = vec![
        card_json(1, "clubs", "two"),
        card_json(2, "diamonds", "two"),
        card_json(3, "spades", "six"),
        card_json(4, "hearts", "nine"),
        card_json(5, "spades", "five"),
    ];
    let discard_legal = json!({ "can_discard": true, "required_discards": 1 });

    // Partner Frank is dealer -> friendly crib -> toss 5♠ (id 5).
    let partner_v = cribbage_view(
        "Grandpa",
        &four_seats,
        tracks.clone(),
        "discard_to_crib",
        "Frank",
        hand.clone(),
        Value::Null,
        Value::Null,
        discard_legal.clone(),
    );
    let partner_act = choose_action(GameKind::Cribbage, &partner_v, &mut mem).unwrap();
    assert_eq!(partner_act["card_ids"][0], 5);

    // Opponent You is dealer -> hostile crib -> toss 9♥ (id 4).
    let opp_v = cribbage_view(
        "Grandpa",
        &four_seats,
        tracks.clone(),
        "discard_to_crib",
        "You",
        hand.clone(),
        Value::Null,
        Value::Null,
        discard_legal,
    );
    let opp_act = choose_action(GameKind::Cribbage, &opp_v, &mut mem).unwrap();
    assert_eq!(opp_act["card_ids"][0], 4);

    // Strictly guard "go" on `can_go`.
    let no_go = cribbage_view(
        "Grandpa",
        &["You", "Grandpa"],
        tracks.clone(),
        "pegging",
        "You",
        hand.clone(),
        Value::Null,
        Value::Null,
        json!({ "playable_card_ids": [], "can_go": false }),
    );
    assert_eq!(choose_action(GameKind::Cribbage, &no_go, &mut mem), None);

    let yes_go = cribbage_view(
        "Grandpa",
        &["You", "Grandpa"],
        tracks.clone(),
        "pegging",
        "You",
        hand,
        Value::Null,
        Value::Null,
        json!({ "playable_card_ids": [], "can_go": true }),
    );
    assert_eq!(
        choose_action(GameKind::Cribbage, &yes_go, &mut mem),
        Some(json!({ "action": "go" }))
    );

    // CountAloud muggins catches BOTH over-claims and under-claims, and accepts exact claims.
    let two_pt_hand = vec![
        card_json(11, "clubs", "ace"),
        card_json(12, "diamonds", "three"),
        card_json(13, "spades", "seven"),
        card_json(14, "hearts", "eight"),
    ]; // 7+8 = 15 (2 pts), starter K♣ adds 0.
    let starter = card_json(15, "clubs", "king");
    let show_legal = json!({ "can_accept_count": true, "can_muggins": true });

    let over = cribbage_view(
        "Grandpa",
        &["You", "Grandpa"],
        tracks.clone(),
        "show",
        "You",
        two_pt_hand.clone(),
        starter.clone(),
        json!({ "owner": "You", "is_crib": false, "cards": two_pt_hand, "claimed_points": 29 }),
        show_legal.clone(),
    );
    assert_eq!(
        choose_action(GameKind::Cribbage, &over, &mut mem),
        Some(json!({ "action": "muggins" }))
    );

    let under = cribbage_view(
        "Grandpa",
        &["You", "Grandpa"],
        tracks.clone(),
        "show",
        "You",
        two_pt_hand.clone(),
        starter.clone(),
        json!({ "owner": "You", "is_crib": false, "cards": two_pt_hand, "claimed_points": 0 }),
        show_legal.clone(),
    );
    assert_eq!(
        choose_action(GameKind::Cribbage, &under, &mut mem),
        Some(json!({ "action": "muggins" }))
    );

    let exact = cribbage_view(
        "Grandpa",
        &["You", "Grandpa"],
        tracks,
        "show",
        "You",
        two_pt_hand.clone(),
        starter,
        json!({ "owner": "You", "is_crib": false, "cards": two_pt_hand, "claimed_points": 2 }),
        show_legal,
    );
    assert_eq!(
        choose_action(GameKind::Cribbage, &exact, &mut mem),
        Some(json!({ "action": "accept_count" }))
    );
}

#[test]
fn cribbage_live_engine_finishes_count_aloud_hand() {
    let mut engine = create_game(
        GameKind::Cribbage,
        seat_ids(&["You", "Grandpa"]),
        Some(json!({ "target_score": 61, "scoring_mode": "count_aloud" })),
    )
    .unwrap();
    let mut mem = BotMemory::new();
    for _ in 0..120 {
        let v = engine.view_for(None);
        if v.finished || v.phase == "hand_summary" {
            break;
        }
        let actor = v.active_seats[0].clone();
        let act = choose_action_for_engine(engine.as_ref(), &actor, &mut mem).unwrap();
        engine
            .apply_action(actor, Some(v.version), act)
            .expect("Cribbage bot action must be legal");
    }
    let end = engine.view_for(None);
    assert!(end.finished || end.phase == "hand_summary");
}

// MARK: - 4. Nerts Tests

#[test]
fn nerts_stuck_vote_persists_memory_is_isolated_and_anti_bounce_prevents_loop() {
    // 1. Stuck-vote persistence: already stuck returns None instead of flip_stock.
    let mut mem = BotMemory::new();
    let already_stuck = nerts_view(
        "May",
        vec![
            nerts_player("You", false, 6, 3),
            nerts_player("May", true, 6, 3),
        ],
        false,
        true,
        vec![],
        vec![],
    );
    assert_eq!(choose_action(GameKind::Nerts, &already_stuck, &mut mem), None);

    // When a productive foundation play opens up while stuck, play it!
    let productive = nerts_view(
        "May",
        vec![
            nerts_player("You", false, 6, 3),
            nerts_player("May", true, 6, 3),
        ],
        false,
        true,
        vec![json!({ "source": "nerts", "foundation_index": Value::Null })],
        vec![],
    );
    assert_eq!(
        choose_action(GameKind::Nerts, &productive, &mut mem).unwrap()["action"],
        "play_to_foundation"
    );

    // 2. Per-session BotMemory isolation across two independent sessions.
    let mut mem_a = BotMemory::new();
    let mut mem_b = BotMemory::new();
    let deadlocked = nerts_view(
        "May",
        vec![nerts_player("May", false, 6, 3)],
        true,
        true,
        vec![],
        vec![],
    );
    for _ in 0..4 {
        assert_eq!(
            choose_action(GameKind::Nerts, &deadlocked, &mut mem_a).unwrap()["action"],
            "flip_stock"
        );
    }
    assert_eq!(
        choose_action(GameKind::Nerts, &deadlocked, &mut mem_a).unwrap()["action"],
        "vote_stuck"
    );
    assert_eq!(
        choose_action(GameKind::Nerts, &deadlocked, &mut mem_b).unwrap()["action"],
        "flip_stock"
    );

    // 3. Anti-bounce: moving full column 0 (top card id 77) onto col 1 happens ONCE,
    //    then repeating with the same top card id 77 does NOT bounce back!
    let mut mem_bounce = BotMemory::new();
    let col_move = json!({ "source": { "work": 0, "count": 1 }, "dest_col": 1 });
    let bounce_view = SeatView {
        kind: GameKind::Nerts,
        version: 20,
        seat: Some("May".into()),
        phase: "playing".into(),
        active_seats: vec!["May".into()],
        finished: false,
        scores: BTreeMap::from([("May".into(), 0)]),
        state: json!({
            "round": 1,
            "rules": { "nerts_pile_size": 13, "target_score": 100, "flip_count": 3 },
            "foundations": [],
            "last_foundation_play": Value::Null,
            "players": [{
                "seat_id": "May",
                "nerts_count": 5,
                "work_piles": [
                    [card_json(77, "hearts", "six")],
                    [card_json(88, "spades", "seven")],
                    [],
                    []
                ],
                "stock_count": 6,
                "waste_count": 0,
                "stuck_voted": false,
            }],
        }),
        legal_actions: json!({
            "can_call_nerts": false,
            "can_flip_stock": true,
            "can_vote_stuck": true,
            "foundation_plays": [],
            "work_moves": [col_move],
        }),
        summary: String::new(),
    };
    let first = choose_action(GameKind::Nerts, &bounce_view, &mut mem_bounce).unwrap();
    assert_eq!(first["action"], "move_work");
    let second = choose_action(GameKind::Nerts, &bounce_view, &mut mem_bounce).unwrap();
    assert_eq!(second["action"], "flip_stock");
}

// MARK: - 5. Rolling Green Shuffle Tests

#[test]
fn rolling_green_bot_enforces_ace_low_only_knocks_and_picks_specific_ring_cards() {
    let mut mem = BotMemory::new();
    let make_view = |hand: Vec<Value>, can_lay: bool, is_last_turn: bool, round_rank: u8| SeatView {
        kind: GameKind::RollingGreen,
        version: 5,
        seat: Some("Grandpa".into()),
        phase: "play".into(),
        active_seats: vec!["Grandpa".into()],
        finished: false,
        scores: BTreeMap::from([("Grandpa".into(), 0)]),
        state: json!({
            "round": round_rank - 2,
            "round_rank": round_rank,
            "turn_stage": "open",
            "is_last_turn": is_last_turn,
            "players": [
                {"seat_id": "You", "hand_count": 3},
                {"seat_id": "Grandpa", "hand_count": hand.len()},
            ],
            "circle": [
                {"id": 90, "deck_index": 0, "ring_angle": -1.5, "ring_radius": 1.0, "tilt": 0.1, "x": 0.0, "y": -0.8, "angle": 0.1, "z_order": 1},
            ],
            "your_hand": hand,
        }),
        legal_actions: json!({
            "lay_down": can_lay,
            "play_meld": can_lay,
            "knock": false,
            "draw_from_circle": true,
            "draw_from_discard": false,
            "discard": false,
        }),
        summary: String::new(),
    };

    // Ace-low run A♥-2♥-3♥ empties hand on Threes -> bot lays down to knock!
    let ace_low = vec![
        card_json(1, "hearts", "ace"),
        card_json(2, "hearts", "two"),
        card_json(3, "hearts", "three"),
    ];
    let act_low = choose_action(
        GameKind::RollingGreen,
        &make_view(ace_low.clone(), true, false, 3),
        &mut mem,
    )
    .unwrap();
    assert_eq!(act_low["action"], "lay_down");
    let mut ids_low: Vec<u64> = act_low["card_ids"]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v.as_u64().unwrap())
        .collect();
    ids_low.sort_unstable();
    assert_eq!(ids_low, vec![1, 2, 3]);

    // Strictly gated on legal.lay_down -> draws specific ring card_id 90!
    let act_no_lay = choose_action(
        GameKind::RollingGreen,
        &make_view(ace_low, false, false, 3),
        &mut mem,
    )
    .unwrap();
    assert_eq!(act_no_lay["action"], "draw_from_circle");
    assert_eq!(act_no_lay["card_id"], json!(90));

    // Q♠-K♠-A♠ must NOT meld (Ace runs low only!).
    let ace_high = vec![
        card_json(11, "spades", "queen"),
        card_json(12, "spades", "king"),
        card_json(13, "spades", "ace"),
    ];
    let act_high = choose_action(
        GameKind::RollingGreen,
        &make_view(ace_high, true, true, 7),
        &mut mem,
    )
    .unwrap();
    assert_ne!(act_high["action"], "lay_down");

    // Wrap-around K♥-A♥-2♥ must NOT meld as a run.
    let wrap = vec![
        card_json(21, "hearts", "king"),
        card_json(22, "hearts", "ace"),
        card_json(23, "hearts", "two"),
    ];
    let act_wrap = choose_action(
        GameKind::RollingGreen,
        &make_view(wrap, true, true, 7),
        &mut mem,
    )
    .unwrap();
    assert_ne!(act_wrap["action"], "lay_down");
}

#[test]
fn rolling_green_four_bots_play_complete_hands_with_knock_and_last_turns() {
    use fch_core::GameEngine;
    let seats: Vec<SeatId> = vec!["You".into(), "Jo".into(), "Grandpa".into(), "May".into()];
    let mut engine = crate::rolling_green::RollingGreenEngine::new_with_seed(
        seats.clone(),
        crate::rolling_green::RollingGreenRules::default(),
        42,
    )
    .unwrap();
    let mut mem = BotMemory::new();

    // Play Threes and Fours end-to-end purely via bots (washing, dealing, knocking, last turns, scoring, gathering).
    for expected_rank in [3u8, 4u8] {
        engine
            .apply_action("You".into(), None, json!({"action": "start_deal"}))
            .unwrap();
        let mut saw_knock = false;
        let mut steps = 0;
        while engine.view_for(None).phase == "play" && steps < 400 {
            let active = engine.view_for(None).active_seats[0].clone();
            let action = choose_action_for_engine(&engine, &active, &mut mem)
                .expect("active bot must produce a legal action");
            if action["action"] == "knock" {
                saw_knock = true;
            }
            let ver = engine.version();
            engine.apply_action(active, Some(ver), action).unwrap();
            steps += 1;
        }
        assert!(saw_knock, "expected a bot to knock on rank {expected_rank}");
        let summary_view = engine.view_for(Some("You".into()));
        assert_eq!(summary_view.phase, "round_summary");
        assert_eq!(summary_view.state["round_rank"], json!(expected_rank));
        assert!(summary_view.state["revealed_hands"].is_object());
        engine.verify_invariants().unwrap();
        engine
            .apply_action("You".into(), None, json!({"action": "next_wash"}))
            .unwrap();
    }
    assert_eq!(engine.view_for(None).state["round_rank"], json!(5));
}

// MARK: - 6. Tiles Tests

#[test]
fn tiles_family_safe_full_board_anchors_blank_preservation_and_challenges() {
    // 1. Family-safe filter.
    for blocked in ["shit", "fuck", "cunt", "nigger", "slut", "poop", "dong", "taint"] {
        assert!(
            !is_family_safe_bot_word(blocked),
            "must block '{blocked}'"
        );
    }
    for allowed in ["quartz", "family", "pitch", "qi", "za", "jazz"] {
        assert!(is_family_safe_bot_word(allowed), "must allow '{allowed}'");
    }

    // 2. Top-half row 0 anchor discovered despite 18 unplayable Q tiles in rows 10..=14.
    let mut placed: HashMap<(usize, usize), (u32, &str, u8, bool)> = HashMap::new();
    // Place a blank tile assigned 'A' at (0, 7) to test both full-board sampling AND assigned_letter!
    placed.insert((0, 7), (100, "A", 0, true));
    let mut next_id = 101u32;
    for r in 10..=14 {
        for c in [1usize, 4, 8, 12] {
            if placed.len() < 19 {
                placed.insert((r, c), (next_id, "Q", 10, false));
                next_id += 1;
            }
        }
    }
    let board: Vec<Vec<Value>> = (0..15)
        .map(|r| {
            (0..15)
                .map(|c| {
                    let tile = placed.get(&(r, c)).map(|&(id, letter, pts, is_blank)| {
                        if is_blank {
                            json!({
                                "tile_id": id,
                                "letter": Value::Null,
                                "assigned_letter": letter,
                                "points": pts,
                                "is_blank": true,
                            })
                        } else {
                            json!({
                                "tile_id": id,
                                "letter": letter,
                                "points": pts,
                                "is_blank": false,
                            })
                        }
                    });
                    json!({
                        "row": r,
                        "col": c,
                        "bonus": if r == 7 && c == 7 { "start" } else { "none" },
                        "tile": tile,
                    })
                })
                .collect()
        })
        .collect();

    let view = SeatView {
        kind: GameKind::Tiles,
        version: 12,
        seat: Some("Grandpa".into()),
        phase: "playing".into(),
        active_seats: vec!["Grandpa".into()],
        finished: false,
        scores: BTreeMap::from([("You".into(), 40), ("Grandpa".into(), 35)]),
        state: json!({
            "rules": { "allow_custom_house_words": [], "rack_size": 7, "bingo_bonus": 50 },
            "move_number": 10,
            "bag_count": 60,
            "board": board,
            "my_rack": [
                { "id": 1, "letter": "C", "points": 3 },
                { "id": 2, "letter": "T", "points": 1 },
            ],
            "pending_challenge": Value::Null,
        }),
        legal_actions: json!({
            "can_play_tiles": true,
            "can_exchange": true,
            "can_pass": true,
            "can_challenge": false,
            "can_accept": false,
        }),
        summary: String::new(),
    };
    let mut mem = BotMemory::new();
    let act = choose_action(GameKind::Tiles, &view, &mut mem).unwrap();
    assert_eq!(act["action"], "play_tiles");
    let placements = act["placements"].as_array().unwrap();
    assert!(!placements.is_empty());
    assert!(
        placements.iter().all(|p| p["row"].as_u64().unwrap() <= 2),
        "expected play anchored at top-half cell (0,7), got {placements:?}"
    );

    // 3. Pending challenge accepts valid words and challenges invalid words.
    let challenge_view = |word: &str| SeatView {
        kind: GameKind::Tiles,
        version: 15,
        seat: Some("Grandpa".into()),
        phase: "pending_final_challenge".into(),
        active_seats: vec!["Grandpa".into()],
        finished: false,
        scores: BTreeMap::new(),
        state: json!({
            "rules": { "allow_custom_house_words": [] },
            "pending_challenge": { "words": [{ "word": word, "points": 10 }] },
        }),
        legal_actions: json!({
            "can_play_tiles": false,
            "can_challenge": true,
            "can_accept": true,
        }),
        summary: String::new(),
    };
    assert_eq!(
        choose_action(GameKind::Tiles, &challenge_view("QUARTZ"), &mut mem),
        Some(json!({ "action": "accept" }))
    );
    assert_eq!(
        choose_action(GameKind::Tiles, &challenge_view("QZXVV"), &mut mem),
        Some(json!({ "action": "challenge" }))
    );

    // 4. Blank-preserving exchange fallback + 2-exchange streak cap before passing.
    let blocked_board: Vec<Vec<Value>> = (0..15)
        .map(|r| {
            (0..15)
                .map(|c| {
                    let tile = if r == 7 && (c == 7 || c == 8) {
                        Some(json!({
                            "tile_id": 200 + c,
                            "letter": "V",
                            "points": 4,
                            "is_blank": false,
                        }))
                    } else {
                        None
                    };
                    json!({ "row": r, "col": c, "bonus": "none", "tile": tile })
                })
                .collect()
        })
        .collect();
    let stuck_view = SeatView {
        kind: GameKind::Tiles,
        version: 20,
        seat: Some("Grandpa".into()),
        phase: "playing".into(),
        active_seats: vec!["Grandpa".into()],
        finished: false,
        scores: BTreeMap::new(),
        state: json!({
            "rules": { "allow_custom_house_words": [], "rack_size": 7, "bingo_bonus": 50 },
            "move_number": 5,
            "bag_count": 30,
            "board": blocked_board,
            "my_rack": [
                { "id": 1, "letter": Value::Null, "points": 0 },
                { "id": 2, "letter": "Q", "points": 10 },
            ],
            "pending_challenge": Value::Null,
        }),
        legal_actions: json!({
            "can_play_tiles": true,
            "can_exchange": true,
            "can_pass": true,
            "can_challenge": false,
            "can_accept": false,
        }),
        summary: String::new(),
    };
    let mut ex_mem = BotMemory::new();
    let ex1 = choose_action(GameKind::Tiles, &stuck_view, &mut ex_mem).unwrap();
    assert_eq!(ex1, json!({ "action": "exchange", "tile_ids": [2] }));
    let ex2 = choose_action(GameKind::Tiles, &stuck_view, &mut ex_mem).unwrap();
    assert_eq!(ex2, json!({ "action": "exchange", "tile_ids": [2] }));
    let ex3 = choose_action(GameKind::Tiles, &stuck_view, &mut ex_mem).unwrap();
    assert_eq!(ex3, json!({ "action": "pass" }));
}

#[test]
fn tiles_live_engine_plays_valid_family_safe_turns() {
    let mut engine = create_game(GameKind::Tiles, seat_ids(&["You", "Grandpa"]), None).unwrap();
    let mut mem = BotMemory::new();
    let mut word_plays = 0usize;
    for _ in 0..12 {
        let v = engine.view_for(None);
        if v.finished {
            break;
        }
        let actor = v.active_seats[0].clone();
        let act = choose_action_for_engine(engine.as_ref(), &actor, &mut mem).unwrap();
        if act["action"] == "play_tiles" {
            word_plays += 1;
        }
        engine
            .apply_action(actor, Some(v.version), act)
            .expect("Tiles bot action must be legal");
        let after = engine.view_for(None);
        if let Some(lookup) = after.state.get("last_challenge_lookup").filter(|x| x.is_object()) {
            for entry in lookup["words"].as_array().unwrap() {
                let w = entry["word"].as_str().unwrap();
                assert_eq!(entry["valid"], true, "bot played invalid word {w}");
                assert!(
                    is_family_safe_bot_word(w),
                    "bot played non-family-safe word {w}"
                );
            }
        }
    }
    assert!(word_plays >= 2, "expected bots to play real words, got {word_plays}");
}
