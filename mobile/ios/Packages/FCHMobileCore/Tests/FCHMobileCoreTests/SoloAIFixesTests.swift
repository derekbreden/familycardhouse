import Foundation
import XCTest
@testable import FCHMobileCore

final class SoloAIFixesTests: XCTestCase {

    // MARK: - Card & Snapshot Helpers

    private func cardJSON(id: UInt32, suit: String, rank: String) -> JSONValue {
        [
            "id": .from(id),
            "deck_index": 0,
            "face": ["kind": "standard", "suit": .string(suit), "rank": .string(rank)],
        ]
    }

    private func jokerJSON(id: UInt32, kind: String) -> JSONValue {
        [
            "id": .from(id),
            "deck_index": 0,
            "face": ["kind": "joker", "joker": .string(kind)],
        ]
    }

    private func pitchView(
        seat: String = "Grandpa",
        seats: [String] = ["You", "Grandpa", "May", "Frank"],
        phase: String = "auction",
        pointsMode: String = "thirteen",
        awardGamePoint: Bool = false,
        sixPlayerTeams: String = "3v3",
        dealCards: Int = 9,
        keepCards: Int = 6,
        minBid: Int = 5,
        maxBid: Int = 13,
        stockCount: Int = 9,
        hand: [JSONValue],
        handCounts: [String: Int]? = nil,
        highBid: Int? = nil,
        highBidder: String? = nil,
        trump: String? = nil,
        currentTrick: [JSONValue] = [],
        legalAllowed: [JSONValue]
    ) -> SeatViewSnapshot {
        let resolvedCounts = handCounts ?? Dictionary(uniqueKeysWithValues: seats.map { ($0, hand.count) })
        let countsJSON = JSONValue.object(resolvedCounts.mapValues { .from($0) })
        let exchangeDoneJSON = JSONValue.object(Dictionary(uniqueKeysWithValues: seats.map { ($0, JSONValue.bool(false)) }))
        let tricksWonJSON = JSONValue.object(Dictionary(uniqueKeysWithValues: seats.map { ($0, JSONValue.from(0)) }))
        let scores = Dictionary(uniqueKeysWithValues: seats.map { ($0, 0) })

        let stateJSON: JSONValue = [
            "hand_number": 1,
            "seats": .array(seats.map { .string($0) }),
            "dealer": .string(seats[0]),
            "cutter": .string(seats.last ?? seats[0]),
            "rules": [
                "points_mode": .string(pointsMode),
                "target_score": pointsMode == "three" ? 11 : 52,
                "deal_cards": .from(dealCards),
                "keep_cards": .from(keepCards),
                "min_bid": .from(minBid),
                "max_bid": .from(maxBid),
                "allow_moon": .bool(pointsMode != "three"),
                "stick_dealer": false,
                "six_player_teams": .string(sixPlayerTeams),
                "low_to_captor": false,
                "first_joker_high": true,
                "allow_call_joker": false,
                "must_bid_to_win": true,
                "auto_discard": true,
                "call_partner": .bool(seats.count == 5),
                "reveal_partner_immediately": false,
                "enable_cut_ritual": false,
                "trump_only": .bool(pointsMode != "three"),
                "award_game_point": .bool(awardGamePoint),
                "allow_rewind": true,
            ],
            "your_hand": .array(hand),
            "hand_counts": countsJSON,
            "stock_count": .from(stockCount),
            "discard_count": 0,
            "auction": [
                "history": [],
                "high_bidder": highBidder.map { .string($0) } ?? .null,
                "high_bid": highBid.map { .from($0) } ?? .null,
                "high_bid_moon": false,
                "turn": .string(seat),
            ],
            "trump": trump.map { .string($0) } ?? .null,
            "called_partner_label": .null,
            "partner_revealed": false,
            "partner_seat": .null,
            "bidding_team": [],
            "you_are_partner": false,
            "going_alone": false,
            "exchange_done": exchangeDoneJSON,
            "kitty": [
                "holder": phase == "kitty" ? .string(seat) : .null,
                "partner": .null,
                "partners": [],
                "remaining": .from(stockCount),
                "current_run_misses": 0,
            ],
            "exchange_log": [],
            "seat_exchange": [:],
            "your_exchange": .null,
            "trick_number": 1,
            "current_trick": .array(currentTrick),
            "last_trick": .null,
            "tricks_won": tricksWonJSON,
            "last_ledger": .null,
            "ledger_history": [],
            "winner": .null,
            "pending_rewind": .null,
            "can_rewind": false,
            "chatter": [],
        ]

        return SeatViewSnapshot(
            kind: .pitch,
            version: 1,
            seat: seat,
            phase: phase,
            activeSeats: [seat],
            finished: false,
            scores: scores,
            state: stateJSON,
            legalActions: ["allowed": .array(legalAllowed)],
            summary: ""
        )
    }

    private func bridgeView(
        seat: String,
        phase: String,
        hand: [JSONValue],
        highBid: JSONValue = .null,
        contract: JSONValue = .null,
        dummyExposed: Bool = false,
        dummyHand: [JSONValue]? = nil,
        currentTrick: [JSONValue] = [],
        pendingClaim: JSONValue = .null,
        legalAllowed: [JSONValue]
    ) -> SeatViewSnapshot {
        let seats = ["North", "East", "South", "West"]
        let stateJSON: JSONValue = [
            "deal_number": 1,
            "seats": ["North", "East", "South", "West"],
            "compass_seats": ["N": "North", "E": "East", "S": "South", "W": "West"],
            "partnerships": ["NS": ["North", "South"], "EW": ["East", "West"]],
            "dealer": "North",
            "vulnerability": ["ns": false, "ew": false],
            "rules": [
                "scoring_mode": "chicago",
                "allow_undo_agreement": true,
                "deals_per_match": 4,
            ],
            "your_hand": .array(hand),
            "your_compass": .string(String(seat.prefix(1))),
            "hand_counts": ["North": .from(hand.count), "East": .from(hand.count), "South": .from(hand.count), "West": .from(hand.count)],
            "auction": [
                "history": [],
                "high_bid": highBid,
                "doubling": "none",
                "consecutive_passes": 0,
            ],
            "contract": contract,
            "dummy_exposed": .bool(dummyExposed),
            "dummy_hand": dummyHand.map { .array($0) } ?? .null,
            "turn_hand_seat": .string(seat),
            "controlling_seat": .string(seat),
            "trick_number": 1,
            "current_trick": .array(currentTrick),
            "last_trick": .null,
            "tricks_won": ["NS": 0, "EW": 0],
            "rubber": [
                "ns_games": 0, "ew_games": 0,
                "ns_part_score": 0, "ew_part_score": 0,
                "ns_rubbers": 0, "ew_rubbers": 0,
                "ns_below_total": 0, "ew_below_total": 0,
                "ns_above_total": 0, "ew_above_total": 0,
            ],
            "last_breakdown": .null,
            "deal_history": [],
            "pending_claim": pendingClaim,
            "pending_undo": .null,
            "can_undo": false,
            "chatter": [],
        ]

        return SeatViewSnapshot(
            kind: .bridge,
            version: 1,
            seat: seat,
            phase: phase,
            activeSeats: [seat],
            finished: false,
            scores: Dictionary(uniqueKeysWithValues: seats.map { ($0, 0) }),
            state: stateJSON,
            legalActions: ["allowed": .array(legalAllowed)],
            summary: ""
        )
    }

    private func cribbageView(
        seat: String,
        seats: [String],
        tracks: [JSONValue],
        phase: String,
        dealer: String,
        myHand: [JSONValue],
        starter: JSONValue = .null,
        currentShow: JSONValue = .null,
        legalJSON: JSONValue
    ) -> SeatViewSnapshot {
        let counts = JSONValue.object(Dictionary(uniqueKeysWithValues: seats.map { ($0, JSONValue.from(myHand.count)) }))
        let discarded = JSONValue.object(Dictionary(uniqueKeysWithValues: seats.map { ($0, JSONValue.bool(false)) }))
        let stateJSON: JSONValue = [
            "rules": [
                "target_score": 121,
                "scoring_mode": "count_aloud",
                "enable_skunk_tracking": true,
            ],
            "seats": .array(seats.map { .string($0) }),
            "tracks": .array(tracks),
            "hand_number": 1,
            "dealer": .string(dealer),
            "deck_count": 40,
            "crib_count": 4,
            "starter": starter,
            "my_hand": .array(myHand),
            "hand_counts": counts,
            "discarded": discarded,
            "current_cuts": [],
            "last_cut_result": [],
            "running_count": 25,
            "pegging_pile": [],
            "pegging_log": [],
            "last_pegging_sequence": .null,
            "his_heels_event": .null,
            "current_show": currentShow,
            "scored_shows": [],
            "recent_peg_events": [],
            "winner_team": .null,
        ]
        return SeatViewSnapshot(
            kind: .cribbage,
            version: 1,
            seat: seat,
            phase: phase,
            activeSeats: [seat],
            finished: false,
            scores: Dictionary(uniqueKeysWithValues: seats.map { ($0, 0) }),
            state: stateJSON,
            legalActions: legalJSON,
            summary: ""
        )
    }

    private func nertsView(
        seat: String = "May",
        players: [JSONValue],
        canVoteStuck: Bool,
        canFlipStock: Bool,
        foundationPlays: [JSONValue] = [],
        workMoves: [JSONValue] = []
    ) -> SeatViewSnapshot {
        let stateJSON: JSONValue = [
            "round": 1,
            "rules": ["nerts_pile_size": 13, "target_score": 100, "flip_count": 3],
            "foundations": [],
            "last_foundation_play": .null,
            "players": .array(players),
            "last_round_summary": .null,
            "round_history": [],
            "winners": [],
            "last_event": "Waiting",
        ]
        let legalJSON: JSONValue = [
            "can_call_nerts": false,
            "can_flip_stock": .bool(canFlipStock),
            "can_vote_stuck": .bool(canVoteStuck),
            "next_round": false,
            "foundation_plays": .array(foundationPlays),
            "work_moves": .array(workMoves),
        ]
        return SeatViewSnapshot(
            kind: .nerts,
            version: 10,
            seat: seat,
            phase: "playing",
            activeSeats: [seat],
            finished: false,
            scores: [seat: 0],
            state: stateJSON,
            legalActions: legalJSON,
            summary: ""
        )
    }

    private func nertsPlayerJSON(
        seatID: String,
        stuckVoted: Bool,
        stockCount: Int = 6,
        wasteCount: Int = 3
    ) -> JSONValue {
        [
            "seat_id": .string(seatID),
            "deck_index": 0,
            "deck_back": "crimson",
            "nerts_count": 10,
            "nerts_top": .null,
            "work_piles": [[], [], [], []],
            "stock_count": .from(stockCount),
            "waste_count": .from(wasteCount),
            "waste_top": .null,
            "waste_fan": [],
            "stuck_voted": .bool(stuckVoted),
            "can_call_nerts": false,
            "score": 0,
        ]
    }

    // MARK: - 1. Pitch AI Fixes

    func testPitchFourPointBiddingUpToFourAndNoFakeThreeBonus() throws {
        let auctionLegal: [JSONValue] = [
            ["action": "pass"],
            ["action": "bid", "min_amount": 2, "max_amount": 4],
        ]

        // Strong 6-card hand A♥ Q♥ 2♥ must bid cleanly instead of passing.
        let aq2Hand = [
            cardJSON(id: 1, suit: "hearts", rank: "ace"),
            cardJSON(id: 2, suit: "hearts", rank: "queen"),
            cardJSON(id: 3, suit: "hearts", rank: "two"),
            cardJSON(id: 4, suit: "clubs", rank: "seven"),
            cardJSON(id: 5, suit: "diamonds", rank: "five"),
            cardJSON(id: 6, suit: "spades", rank: "four"),
        ]
        let aq2View = pitchView(
            pointsMode: "three", awardGamePoint: true, dealCards: 6, keepCards: 6,
            minBid: 2, maxBid: 4, stockCount: 28, hand: aq2Hand, legalAllowed: auctionLegal
        )
        let aq2Action = try XCTUnwrap(SoloGameBot.chooseAction(for: "Grandpa", kind: .pitch, seatView: aq2View))
        XCTAssertEqual(aq2Action["action"]?.stringValue, "bid")
        XCTAssertEqual(aq2Action["amount"]?.intValue, 2)

        // Monster 4-point hand A♥ K♥ J♥ 2♥ must bid 4 (not capped at 3!).
        let monsterHand = [
            cardJSON(id: 11, suit: "hearts", rank: "ace"),
            cardJSON(id: 12, suit: "hearts", rank: "king"),
            cardJSON(id: 13, suit: "hearts", rank: "jack"),
            cardJSON(id: 14, suit: "hearts", rank: "two"),
            cardJSON(id: 15, suit: "clubs", rank: "seven"),
            cardJSON(id: 16, suit: "spades", rank: "four"),
        ]
        let monsterView = pitchView(
            pointsMode: "three", awardGamePoint: true, dealCards: 6, keepCards: 6,
            minBid: 2, maxBid: 4, stockCount: 28, hand: monsterHand, legalAllowed: auctionLegal
        )
        let monsterAction = try XCTUnwrap(SoloGameBot.chooseAction(for: "Grandpa", kind: .pitch, seatView: monsterView))
        XCTAssertEqual(monsterAction["action"]?.stringValue, "bid")
        XCTAssertEqual(monsterAction["amount"]?.intValue, 4)

        // 3 of trump is worth 0 in 4-point mode: A♥ 3♥ 4♥ with rags should pass, not get a fake +1.3 bonus.
        let threeHand = [
            cardJSON(id: 21, suit: "hearts", rank: "ace"),
            cardJSON(id: 22, suit: "hearts", rank: "three"),
            cardJSON(id: 23, suit: "hearts", rank: "four"),
            cardJSON(id: 24, suit: "clubs", rank: "seven"),
            cardJSON(id: 25, suit: "diamonds", rank: "six"),
            cardJSON(id: 26, suit: "spades", rank: "five"),
        ]
        let threeView = pitchView(
            pointsMode: "three", awardGamePoint: true, dealCards: 6, keepCards: 6,
            minBid: 2, maxBid: 4, stockCount: 28, hand: threeHand, legalAllowed: auctionLegal
        )
        let threeAction = try XCTUnwrap(SoloGameBot.chooseAction(for: "Grandpa", kind: .pitch, seatView: threeView))
        XCTAssertEqual(threeAction["action"]?.stringValue, "pass")
    }

    func testPitchTenPointScaledThresholdsAndHonorsMinBidFour() throws {
        // 6-player 2v2v2 10-point (8+6 kitty, legal.minBid == 4): decent hand opens at 4 instead of max(5, ...).
        let sixSeats = ["You", "Grandpa", "May", "Frank", "Jo", "Sam"]
        let openingHand = [
            cardJSON(id: 1, suit: "hearts", rank: "ace"),
            cardJSON(id: 2, suit: "hearts", rank: "king"),
            cardJSON(id: 3, suit: "hearts", rank: "jack"),
            cardJSON(id: 4, suit: "hearts", rank: "seven"),
            cardJSON(id: 5, suit: "clubs", rank: "eight"),
            cardJSON(id: 6, suit: "clubs", rank: "five"),
            cardJSON(id: 7, suit: "spades", rank: "nine"),
            cardJSON(id: 8, suit: "spades", rank: "four"),
        ]
        let view2v2v2 = pitchView(
            seat: "Grandpa", seats: sixSeats, pointsMode: "ten", sixPlayerTeams: "2v2v2",
            dealCards: 8, keepCards: 6, minBid: 4, maxBid: 10, stockCount: 6,
            hand: openingHand,
            legalAllowed: [["action": "pass"], ["action": "bid", "min_amount": 4, "max_amount": 10]]
        )
        let openAction = try XCTUnwrap(SoloGameBot.chooseAction(for: "Grandpa", kind: .pitch, seatView: view2v2v2))
        XCTAssertEqual(openAction["action"]?.stringValue, "bid")
        XCTAssertEqual(openAction["amount"]?.intValue, 4)

        // 5-player 10-point: monster 6-trump hand must scale down (<= 7 out of 10, not 8–9).
        let monster10Hand = [
            cardJSON(id: 11, suit: "hearts", rank: "ace"),
            cardJSON(id: 12, suit: "hearts", rank: "king"),
            cardJSON(id: 13, suit: "hearts", rank: "queen"),
            cardJSON(id: 14, suit: "hearts", rank: "jack"),
            jokerJSON(id: 15, kind: "high"),
            cardJSON(id: 16, suit: "hearts", rank: "three"),
            cardJSON(id: 17, suit: "clubs", rank: "eight"),
            cardJSON(id: 18, suit: "spades", rank: "seven"),
            cardJSON(id: 19, suit: "spades", rank: "four"),
        ]
        let fiveSeats = ["You", "Grandpa", "May", "Frank", "Jo"]
        let view10 = pitchView(
            seat: "Grandpa", seats: fiveSeats, pointsMode: "ten",
            dealCards: 9, keepCards: 6, minBid: 5, maxBid: 10, stockCount: 9,
            hand: monster10Hand,
            legalAllowed: [["action": "pass"], ["action": "bid", "min_amount": 5, "max_amount": 10]]
        )
        let monster10Action = try XCTUnwrap(SoloGameBot.chooseAction(for: "Grandpa", kind: .pitch, seatView: view10))
        XCTAssertEqual(monster10Action["action"]?.stringValue, "bid")
        let bid10 = try XCTUnwrap(monster10Action["amount"]?.intValue)
        XCTAssertLessThanOrEqual(bid10, 7, "10-point Pitch bot must scale thresholds down instead of overbidding \(bid10)/10")
        XCTAssertGreaterThanOrEqual(bid10, 6)
    }

    func testPitchSixPlayerNoKittyAdjustsBidExpectations() throws {
        let sixSeats = ["You", "Grandpa", "May", "Frank", "Jo", "Sam"]
        // Marginal 4-trump hand: opens with a 9-card kitty, but must PASS when stockCount == 0 (9-each no kitty).
        let marginalHand = [
            cardJSON(id: 1, suit: "hearts", rank: "ace"),
            cardJSON(id: 2, suit: "hearts", rank: "ten"),
            cardJSON(id: 3, suit: "hearts", rank: "eight"),
            cardJSON(id: 4, suit: "hearts", rank: "four"),
            cardJSON(id: 5, suit: "clubs", rank: "nine"),
            cardJSON(id: 6, suit: "clubs", rank: "six"),
            cardJSON(id: 7, suit: "spades", rank: "seven"),
            cardJSON(id: 8, suit: "spades", rank: "five"),
            cardJSON(id: 9, suit: "diamonds", rank: "eight"),
        ]
        let noKittyView = pitchView(
            seat: "Grandpa", seats: sixSeats, pointsMode: "thirteen", sixPlayerTeams: "3v3",
            dealCards: 9, keepCards: 6, minBid: 6, maxBid: 13, stockCount: 0,
            hand: marginalHand,
            legalAllowed: [["action": "pass"], ["action": "bid", "min_amount": 6, "max_amount": 13]]
        )
        let noKittyAction = try XCTUnwrap(SoloGameBot.chooseAction(for: "Grandpa", kind: .pitch, seatView: noKittyView))
        XCTAssertEqual(noKittyAction["action"]?.stringValue, "pass")

        // Strong 5-trump hand bids lower with stockCount == 0 than with a 9-card kitty.
        let strongHand = [
            cardJSON(id: 11, suit: "hearts", rank: "ace"),
            cardJSON(id: 12, suit: "hearts", rank: "king"),
            cardJSON(id: 13, suit: "hearts", rank: "jack"),
            cardJSON(id: 14, suit: "hearts", rank: "ten"),
            cardJSON(id: 15, suit: "hearts", rank: "three"),
            cardJSON(id: 16, suit: "clubs", rank: "eight"),
            cardJSON(id: 17, suit: "clubs", rank: "six"),
            cardJSON(id: 18, suit: "spades", rank: "seven"),
            cardJSON(id: 19, suit: "spades", rank: "four"),
        ]
        let withKittyView = pitchView(
            seat: "Grandpa", seats: ["You", "Grandpa", "May", "Frank", "Jo"],
            pointsMode: "thirteen", dealCards: 9, keepCards: 6, minBid: 5, maxBid: 13, stockCount: 9,
            hand: strongHand,
            legalAllowed: [["action": "pass"], ["action": "bid", "min_amount": 5, "max_amount": 13]]
        )
        let noKittyStrongView = pitchView(
            seat: "Grandpa", seats: sixSeats, pointsMode: "thirteen", sixPlayerTeams: "3v3",
            dealCards: 9, keepCards: 6, minBid: 6, maxBid: 13, stockCount: 0,
            hand: strongHand,
            legalAllowed: [["action": "pass"], ["action": "bid", "min_amount": 6, "max_amount": 13]]
        )
        let withKittyBid = try XCTUnwrap(SoloGameBot.chooseAction(for: "Grandpa", kind: .pitch, seatView: withKittyView)?["amount"]?.intValue)
        let noKittyBid = try XCTUnwrap(SoloGameBot.chooseAction(for: "Grandpa", kind: .pitch, seatView: noKittyStrongView)?["amount"]?.intValue)
        XCTAssertLessThan(noKittyBid, withKittyBid, "9-each no-kitty 6-player Pitch must bid lower than kitty Pitch on the same hand")
    }

    func testPitchPlayRecognizesSkippedLastSeatNeverFeedsAceAndHandlesKittyDone() throws {
        // 4-player 2v2: North (0) and South (2) are partners.
        // North led K♥; East and West are out of trump (handCounts == 0), so South IS playing last
        // even though currentTrick.count == 1 (< seats.count - 1 == 3).
        let seats = ["North", "East", "South", "West"]
        let trick: [JSONValue] = [
            ["seat": "North", "card": cardJSON(id: 100, suit: "hearts", rank: "king"), "burned_cards": []],
        ]
        let counts = ["North": 2, "East": 0, "South": 3, "West": 0]

        // Case A: South holds A♥ (1), 3♥ (2), 9♥ (3) -> must feed 3♥ (3 points) safely, NOT duck 9♥ or throw A♥!
        let handWithThree = [
            cardJSON(id: 1, suit: "hearts", rank: "ace"),
            cardJSON(id: 2, suit: "hearts", rank: "three"),
            cardJSON(id: 3, suit: "hearts", rank: "nine"),
        ]
        let viewWithThree = pitchView(
            seat: "South", seats: seats, phase: "play",
            hand: handWithThree, handCounts: counts, highBid: 6, highBidder: "North", trump: "hearts",
            currentTrick: trick,
            legalAllowed: [["action": "play_card", "playable_card_ids": [1, 2, 3]]]
        )
        let feedAction = try XCTUnwrap(SoloGameBot.chooseAction(for: "South", kind: .pitch, seatView: viewWithThree))
        XCTAssertEqual(feedAction["action"]?.stringValue, "play_card")
        XCTAssertEqual(feedAction["card_id"]?.intValue, 2, "Bot should recognize skipped seats make it last and feed 3♥ onto partner's K♥")

        // Case B: South holds ONLY A♥ (1) and 9♥ (3) -> must save boss A♥ and play 9♥!
        let handAceAndNine = [
            cardJSON(id: 1, suit: "hearts", rank: "ace"),
            cardJSON(id: 3, suit: "hearts", rank: "nine"),
        ]
        let viewAceAndNine = pitchView(
            seat: "South", seats: seats, phase: "play",
            hand: handAceAndNine, handCounts: ["North": 2, "East": 0, "South": 2, "West": 0],
            highBid: 6, highBidder: "North", trump: "hearts", currentTrick: trick,
            legalAllowed: [["action": "play_card", "playable_card_ids": [1, 3]]]
        )
        let saveAceAction = try XCTUnwrap(SoloGameBot.chooseAction(for: "South", kind: .pitch, seatView: viewAceAndNine))
        XCTAssertEqual(saveAceAction["card_id"]?.intValue, 3, "Bot must NOT throw boss Ace of trump onto partner's winning K♥")

        // Case C: Defensive `kitty_done` handling when present as legal action.
        let kittyDoneView = pitchView(
            seat: "South", seats: seats, phase: "kitty", stockCount: 0,
            hand: handAceAndNine, trump: "hearts",
            legalAllowed: [["action": "kitty_done", "kitty_remaining": 0]]
        )
        let doneAction = try XCTUnwrap(SoloGameBot.chooseAction(for: "South", kind: .pitch, seatView: kittyDoneView))
        XCTAssertEqual(doneAction["action"]?.stringValue, "kitty_done")
    }

    // MARK: - 2 & 3. Nerts AI & Realtime AI Seat Starvation Fixes

    func testNertsStuckVotePersistsWithoutSelfCancellingFlipStock() throws {
        // When stuckVoted == true and canVoteStuck == false, bot MUST return nil rather than flip_stock!
        let alreadyStuckView = nertsView(
            seat: "May",
            players: [
                nertsPlayerJSON(seatID: "You", stuckVoted: false),
                nertsPlayerJSON(seatID: "May", stuckVoted: true),
            ],
            canVoteStuck: false,
            canFlipStock: true
        )
        let idleResult = SoloGameBot.chooseAction(
            for: "May", kind: .nerts, seatView: alreadyStuckView
        )
        XCTAssertNil(idleResult, "Already-stuck Nerts bot must NOT fall through to flip_stock and cancel its own stuck vote")

        // If an actual productive foundation play opens up while stuck, bot leaves stuck state and plays it.
        let productiveView = nertsView(
            seat: "May",
            players: [
                nertsPlayerJSON(seatID: "You", stuckVoted: false),
                nertsPlayerJSON(seatID: "May", stuckVoted: true),
            ],
            canVoteStuck: false,
            canFlipStock: true,
            foundationPlays: [["source": "nerts", "foundation_index": .null]]
        )
        let productiveAction = try XCTUnwrap(SoloGameBot.chooseAction(
            for: "May", kind: .nerts, seatView: productiveView
        ))
        XCTAssertEqual(productiveAction["action"]?.stringValue, "play_to_foundation")
    }

    func testRustNertsBotMemoryIsIsolatedAcrossIndependentSessions() throws {
        let sessionA = try RustGameSession(kind: .nerts, seatIDs: ["You", "May"], seed: 99)
        let sessionB = try RustGameSession(kind: .nerts, seatIDs: ["You", "May"], seed: 99)

        // Advance sessionA until May exhausts moves and cycles into vote_stuck.
        var aVotedStuck = false
        for _ in 0..<120 {
            let action = try XCTUnwrap(try sessionA.chooseBotAction(for: "May"))
            if action["action"]?.stringValue == "vote_stuck" {
                aVotedStuck = true
                break
            }
            _ = try sessionA.applyAction(seatID: "May", action: action)
        }
        XCTAssertTrue(aVotedStuck, "Session A should reach vote_stuck after cycling stock/waste")

        // Session B (same seat name "May"!) must have completely isolated Rust BotMemory.
        let bFirst = try XCTUnwrap(try sessionB.chooseBotAction(for: "May"))
        XCTAssertNotEqual(bFirst["action"]?.stringValue, "vote_stuck", "Rust BotMemory must not leak across sessions")

        // Resetting bot memory on Session A resets its idle-flip counter back to flip_stock.
        sessionA.resetBotMemory()
        let aAfterReset = try XCTUnwrap(try sessionA.chooseBotAction(for: "May"))
        XCTAssertEqual(aAfterReset["action"]?.stringValue, "flip_stock", "resetBotMemory must clear Nerts idle-flip state")
    }

    @MainActor
    func testRealtimeAITickRoundRobinsPastIdleStuckNertsSeat() throws {
        let session = try SoloTableSession(
            kind: .nerts,
            seatIDs: ["You", "May", "Frank", "Jo"],
            humanSeatID: "You",
            seed: 99
        )

        // Clear any immediate opening foundation plays for May so she agrees to vote stuck.
        for _ in 0..<12 {
            let mayView = try session.view(for: "May")
            if mayView.nertsState()?.legal.foundationPlays.isEmpty == true { break }
            XCTAssertTrue(session.stepSingleAIAction(preferredSeatID: "May"))
        }

        // Human votes stuck -> May agrees (stuck_voted = true, can_vote_stuck = false).
        XCTAssertTrue(session.submitHumanAction(["action": "vote_stuck"]))
        XCTAssertTrue(session.stepSingleAIAction(preferredSeatID: "May"))
        let afterMay = try XCTUnwrap(try session.view(for: "May").nertsState())
        XCTAssertEqual(afterMay.board(for: "May")?.stuckVoted, true)

        // Pin seatIndexHint = 0 ("May", who now returns nil while holding stuck_voted == true).
        // stepRealtimeAITick MUST advance past May to Frank/Jo instead of starving the table!
        let advanced = session.stepRealtimeAITick(seatIndexHint: 0)
        XCTAssertTrue(advanced, "stepRealtimeAITick must round-robin past an idle/stuck bot instead of freezing other seats")

        // Verify May stayed stuck (did not act or cancel her vote via flip_stock) while another AI seat acted.
        let stateAfterTick = try XCTUnwrap(session.view.nertsState())
        XCTAssertFalse(
            stateAfterTick.lastEvent.hasPrefix("May "),
            "Idle stuck seat May should not have acted; got: \(stateAfterTick.lastEvent)"
        )
        let mayStillStuck = stateAfterTick.board(for: "May")?.stuckVoted == true
        let resolvedUnanimous = stateAfterTick.players.allSatisfy { !$0.stuckVoted }
        XCTAssertTrue(mayStillStuck || resolvedUnanimous)
    }

    // MARK: - 4. Cribbage AI Fixes

    func testCribbageRejectsCountAloudOverClaim() throws {
        // Verified 0-point hand: A♣ 3♦ 7♠ 9♥ + starter K♣ (no 15s, pairs, runs, flush, or nobs).
        let zeroHand = [
            cardJSON(id: 1, suit: "clubs", rank: "ace"),
            cardJSON(id: 2, suit: "diamonds", rank: "three"),
            cardJSON(id: 3, suit: "spades", rank: "seven"),
            cardJSON(id: 4, suit: "hearts", rank: "nine"),
        ]
        let starter = cardJSON(id: 5, suit: "clubs", rank: "king")
        let tracks: [JSONValue] = [
            ["team_id": "t0", "members": ["You"], "front_peg": 0, "back_peg": 0, "skunk_status": "none"],
            ["team_id": "t1", "members": ["Grandpa"], "front_peg": 0, "back_peg": 0, "skunk_status": "none"],
        ]
        let showLegal: JSONValue = [
            "actions": ["accept_count", "muggins"],
            "can_accept_count": true,
            "can_muggins": true,
        ]

        // Over-claim: human claims 29 on a 0-point hand -> bot MUST challenge via muggins!
        let overClaimView = cribbageView(
            seat: "Grandpa", seats: ["You", "Grandpa"], tracks: tracks, phase: "show", dealer: "You",
            myHand: zeroHand, starter: starter,
            currentShow: ["owner": "You", "is_crib": false, "cards": .array(zeroHand), "claimed_points": 29],
            legalJSON: showLegal
        )
        let overAction = try XCTUnwrap(SoloGameBot.chooseAction(for: "Grandpa", kind: .cribbage, seatView: overClaimView))
        XCTAssertEqual(overAction["action"]?.stringValue, "muggins", "Cribbage AI must reject CountAloud over-claims")

        // Exact claim (0 on a 0-point hand) -> bot accepts cleanly.
        let exactView = cribbageView(
            seat: "Grandpa", seats: ["You", "Grandpa"], tracks: tracks, phase: "show", dealer: "You",
            myHand: zeroHand, starter: starter,
            currentShow: ["owner": "You", "is_crib": false, "cards": .array(zeroHand), "claimed_points": 0],
            legalJSON: showLegal
        )
        let exactAction = try XCTUnwrap(SoloGameBot.chooseAction(for: "Grandpa", kind: .cribbage, seatView: exactView))
        XCTAssertEqual(exactAction["action"]?.stringValue, "accept_count")
    }

    func testCribbageFourPlayerPartnerCribOwnershipAndGuardedGo() throws {
        // 4-player teams: [You, May] vs [Grandpa, Frank].
        // Hand {2♣(1), 2♦(2), 6♠(3), 9♥(4), 5♠(5)} with 1 discard:
        // - Tossing 5♠ leaves {2,2,6,9} = 4 pts (pair + 6+9=15) and sends 5 to crib.
        // - Tossing 9♥ leaves {2,2,6,5} = 4 pts (pair + 2+2+6+5=15) and avoids sending 5.
        // When partner Frank is dealer, crib is friendly -> toss 5♠ (id 5).
        // When opponent You is dealer, crib is hostile -> toss 9♥ (id 4).
        let fourSeats = ["You", "Grandpa", "May", "Frank"]
        let tracks: [JSONValue] = [
            ["team_id": "ns", "members": ["You", "May"], "front_peg": 0, "back_peg": 0, "skunk_status": "none"],
            ["team_id": "ew", "members": ["Grandpa", "Frank"], "front_peg": 0, "back_peg": 0, "skunk_status": "none"],
        ]
        let hand = [
            cardJSON(id: 1, suit: "clubs", rank: "two"),
            cardJSON(id: 2, suit: "diamonds", rank: "two"),
            cardJSON(id: 3, suit: "spades", rank: "six"),
            cardJSON(id: 4, suit: "hearts", rank: "nine"),
            cardJSON(id: 5, suit: "spades", rank: "five"),
        ]
        let discardLegal: JSONValue = ["can_discard": true, "required_discards": 1]

        let partnerDealerView = cribbageView(
            seat: "Grandpa", seats: fourSeats, tracks: tracks, phase: "discard_to_crib",
            dealer: "Frank", myHand: hand, legalJSON: discardLegal
        )
        let partnerAction = try XCTUnwrap(SoloGameBot.chooseAction(for: "Grandpa", kind: .cribbage, seatView: partnerDealerView))
        XCTAssertEqual(partnerAction["card_ids"]?[0]?.intValue, 5, "In 4-player Cribbage, bot should feed 5 to partner's crib")

        let oppDealerView = cribbageView(
            seat: "Grandpa", seats: fourSeats, tracks: tracks, phase: "discard_to_crib",
            dealer: "You", myHand: hand, legalJSON: discardLegal
        )
        let oppAction = try XCTUnwrap(SoloGameBot.chooseAction(for: "Grandpa", kind: .cribbage, seatView: oppDealerView))
        XCTAssertEqual(oppAction["card_ids"]?[0]?.intValue, 4, "In 4-player Cribbage, bot should avoid feeding 5 to opponent's crib")

        // Guard "go" fallback on legal.canGo!
        let illegalGoView = cribbageView(
            seat: "Grandpa", seats: ["You", "Grandpa"], tracks: tracks, phase: "pegging",
            dealer: "You", myHand: hand,
            legalJSON: ["playable_card_ids": [], "can_go": false]
        )
        XCTAssertNil(SoloGameBot.chooseAction(for: "Grandpa", kind: .cribbage, seatView: illegalGoView))

        let legalGoView = cribbageView(
            seat: "Grandpa", seats: ["You", "Grandpa"], tracks: tracks, phase: "pegging",
            dealer: "You", myHand: hand,
            legalJSON: ["playable_card_ids": [], "can_go": true]
        )
        let goAction = try XCTUnwrap(SoloGameBot.chooseAction(for: "Grandpa", kind: .cribbage, seatView: legalGoView))
        XCTAssertEqual(goAction["action"]?.stringValue, "go")
    }

    // MARK: - 5. Bridge AI Fixes

    func testBridgeRejectsFraudulentClaimAndAcceptsHonestClaim() throws {
        let spadesContract: JSONValue = [
            "level": 4, "strain": "spades", "doubling": "none",
            "declarer": "South", "declarer_idx": 2, "dummy": "North", "dummy_idx": 0,
            "declaring_side": "NS", "vulnerable": false,
        ]
        let claimLegal: [JSONValue] = [["action": "accept_claim"], ["action": "reject_claim"]]

        // Fraudulent claim: East holds A♠ (sure trump winner!) and South claims all 4 of 4 remaining tricks.
        let defenderWithAce = [
            cardJSON(id: 1, suit: "spades", rank: "ace"),
            cardJSON(id: 2, suit: "clubs", rank: "seven"),
            cardJSON(id: 3, suit: "diamonds", rank: "five"),
            cardJSON(id: 4, suit: "hearts", rank: "three"),
        ]
        let fraudClaim: JSONValue = [
            "proposer": "South", "proposer_side": "NS",
            "tricks_claimed": 4, "remaining_tricks": 4, "note": .null, "acceptances": [],
        ]
        let fraudView = bridgeView(
            seat: "East", phase: "play", hand: defenderWithAce,
            contract: spadesContract, pendingClaim: fraudClaim, legalAllowed: claimLegal
        )
        let fraudAction = try XCTUnwrap(SoloGameBot.chooseAction(for: "East", kind: .bridge, seatView: fraudView))
        XCTAssertEqual(fraudAction["action"]?.stringValue, "reject_claim", "Bridge AI must reject claims defeated by its own sure trump Ace")

        // Honest partial claim: South claims 3 of 4 (conceding 1 trick for East's A♠) -> accept!
        let partialClaim: JSONValue = [
            "proposer": "South", "proposer_side": "NS",
            "tricks_claimed": 3, "remaining_tricks": 4, "note": .null, "acceptances": [],
        ]
        let partialView = bridgeView(
            seat: "East", phase: "play", hand: defenderWithAce,
            contract: spadesContract, pendingClaim: partialClaim, legalAllowed: claimLegal
        )
        let partialAction = try XCTUnwrap(SoloGameBot.chooseAction(for: "East", kind: .bridge, seatView: partialView))
        XCTAssertEqual(partialAction["action"]?.stringValue, "accept_claim")

        // Legitimate all-tricks claim when defender holds only small spot cards (0 winners) -> accept!
        let rags = [
            cardJSON(id: 11, suit: "clubs", rank: "seven"),
            cardJSON(id: 12, suit: "diamonds", rank: "five"),
            cardJSON(id: 13, suit: "hearts", rank: "three"),
            cardJSON(id: 14, suit: "clubs", rank: "two"),
        ]
        let ragsView = bridgeView(
            seat: "East", phase: "play", hand: rags,
            contract: spadesContract, pendingClaim: fraudClaim, legalAllowed: claimLegal
        )
        let ragsAction = try XCTUnwrap(SoloGameBot.chooseAction(for: "East", kind: .bridge, seatView: ragsView))
        XCTAssertEqual(ragsAction["action"]?.stringValue, "accept_claim")
    }

    func testBridgeMinorSuitOverbidPrefers3NTAndAllows5Minor() throws {
        let bidOptions: [JSONValue] = [
            ["level": 3, "strain": "clubs"],
            ["level": 3, "strain": "diamonds"],
            ["level": 3, "strain": "hearts"],
            ["level": 3, "strain": "spades"],
            ["level": 3, "strain": "notrump"],
            ["level": 4, "strain": "clubs"],
            ["level": 4, "strain": "diamonds"],
            ["level": 4, "strain": "hearts"],
            ["level": 4, "strain": "spades"],
            ["level": 5, "strain": "clubs"],
            ["level": 5, "strain": "diamonds"],
        ]
        let auctionLegal: [JSONValue] = [["action": "pass"], ["action": "bid", "options": .array(bidOptions)]]

        // Balanced 14 HCP with 4 clubs over partner's 2♣ raise -> must bid 3NT, NOT non-game 4♣!
        let balancedClubsHand = [
            cardJSON(id: 1, suit: "clubs", rank: "ace"),
            cardJSON(id: 2, suit: "clubs", rank: "king"),
            cardJSON(id: 3, suit: "clubs", rank: "seven"),
            cardJSON(id: 4, suit: "clubs", rank: "three"),
            cardJSON(id: 5, suit: "spades", rank: "ace"),
            cardJSON(id: 6, suit: "spades", rank: "eight"),
            cardJSON(id: 7, suit: "spades", rank: "four"),
            cardJSON(id: 8, suit: "hearts", rank: "king"),
            cardJSON(id: 9, suit: "hearts", rank: "nine"),
            cardJSON(id: 10, suit: "hearts", rank: "two"),
            cardJSON(id: 11, suit: "diamonds", rank: "seven"),
            cardJSON(id: 12, suit: "diamonds", rank: "five"),
            cardJSON(id: 13, suit: "diamonds", rank: "two"),
        ]
        let view2C = bridgeView(
            seat: "North", phase: "auction", hand: balancedClubsHand,
            highBid: ["seat": "South", "level": 2, "strain": "clubs"],
            legalAllowed: auctionLegal
        )
        let action3NT = try XCTUnwrap(SoloGameBot.chooseAction(for: "North", kind: .bridge, seatView: view2C))
        XCTAssertEqual(action3NT["action"]?.stringValue, "bid")
        XCTAssertEqual(action3NT["level"]?.intValue, 3)
        XCTAssertEqual(action3NT["strain"]?.stringValue, "notrump")

        // Strong distributional 6-club hand with singleton spade over partner's 2♣ raise -> bids 5♣!
        let distributionalClubsHand = [
            cardJSON(id: 21, suit: "clubs", rank: "ace"),
            cardJSON(id: 22, suit: "clubs", rank: "king"),
            cardJSON(id: 23, suit: "clubs", rank: "queen"),
            cardJSON(id: 24, suit: "clubs", rank: "ten"),
            cardJSON(id: 25, suit: "clubs", rank: "six"),
            cardJSON(id: 26, suit: "clubs", rank: "three"),
            cardJSON(id: 27, suit: "hearts", rank: "ace"),
            cardJSON(id: 28, suit: "hearts", rank: "eight"),
            cardJSON(id: 29, suit: "hearts", rank: "four"),
            cardJSON(id: 30, suit: "diamonds", rank: "king"),
            cardJSON(id: 31, suit: "diamonds", rank: "seven"),
            cardJSON(id: 32, suit: "diamonds", rank: "two"),
            cardJSON(id: 33, suit: "spades", rank: "five"),
        ]
        let view5C = bridgeView(
            seat: "North", phase: "auction", hand: distributionalClubsHand,
            highBid: ["seat": "South", "level": 2, "strain": "clubs"],
            legalAllowed: auctionLegal
        )
        let action5C = try XCTUnwrap(SoloGameBot.chooseAction(for: "North", kind: .bridge, seatView: view5C))
        XCTAssertEqual(action5C["action"]?.stringValue, "bid")
        XCTAssertEqual(action5C["level"]?.intValue, 5)
        XCTAssertEqual(action5C["strain"]?.stringValue, "clubs")
    }

    // MARK: - 6. Rolling Green Shuffle AI Fix

    func testRollingGreenBotEnforcesAceLowOnlyKnocksAndDrawsSpecificRingCard() throws {
        func rgPlayView(
            hand: [JSONValue],
            roundRank: Int,
            turnStage: String = "open",
            isLastTurn: Bool = false,
            canLay: Bool = true,
            canKnock: Bool = false,
            canDrawRing: Bool = true
        ) -> SeatViewSnapshot {
            let stateJSON: JSONValue = [
                "round": .from(roundRank - 2),
                "round_rank": .from(roundRank),
                "round_name": .string(RollingGreenValidation.roundName(for: roundRank)),
                "multiplier": .from(RollingGreenValidation.roundMultiplier(for: roundRank)),
                "rules": [
                    "deck_count": 4,
                    "include_jokers": true,
                    "draw_on_knock": false,
                ],
                "dealer_seat": "You",
                "turn_seat": "Grandpa",
                "turn_stage": .string(turnStage),
                "knocker": isLastTurn ? "You" : .null,
                "is_last_turn": .bool(isLastTurn),
                "passed_seats": [],
                "arena_radius": 1.0,
                "wash_energy": 100,
                "circle_count": 1,
                "circle": [
                    [
                        "id": 90,
                        "deck_index": 2,
                        "ring_angle": -1.5,
                        "ring_radius": 1.0,
                        "tilt": 0.1,
                        "x": 0.0,
                        "y": -0.8,
                        "angle": 0.1,
                        "z_order": 1,
                    ],
                ],
                "players": [
                    [
                        "seat_id": "You",
                        "hand_count": 3,
                        "hand_backs": [0, 1, 2],
                        "wash_pushes": 1,
                        "score": 0,
                        "knocked": .bool(isLastTurn),
                        "is_dealer": true,
                        "done_last_turn": false,
                    ],
                    [
                        "seat_id": "Grandpa",
                        "hand_count": .from(hand.count),
                        "hand_backs": .array(hand.map { _ in JSONValue.from(0) }),
                        "wash_pushes": 1,
                        "score": 0,
                        "knocked": false,
                        "is_dealer": false,
                        "done_last_turn": false,
                    ],
                ],
                "your_hand": .array(hand),
                "drawn_card_id": .null,
                "melds": [],
                "discard_count": 0,
                "discard_top": .null,
                "discard_preview": [],
                "last_round_summary": .null,
                "round_history": [],
                "last_wash_push": .null,
                "last_action": .null,
                "last_event": "Play",
                "revealed_hands": .null,
            ]
            let legalJSON: JSONValue = [
                "push_wash": false,
                "quick_wash": false,
                "start_deal": false,
                "draw_from_circle": .bool(canDrawRing),
                "draw_from_discard": false,
                "lay_down": .bool(canLay),
                "play_meld": .bool(canLay),
                "knock": .bool(canKnock),
                "discard": false,
                "end_round": true,
                "next_wash": false,
                "finish_session": false,
            ]
            return SeatViewSnapshot(
                kind: .rollingGreen,
                version: 5,
                seat: "Grandpa",
                phase: "play",
                activeSeats: ["Grandpa"],
                finished: false,
                scores: ["You": 0, "Grandpa": 0],
                state: stateJSON,
                legalActions: legalJSON,
                summary: ""
            )
        }

        // 1. Ace-low run A♥-2♥-3♥ empties hand on Threes -> bot lays down!
        let aceLowHand = [
            cardJSON(id: 1, suit: "hearts", rank: "ace"),
            cardJSON(id: 2, suit: "hearts", rank: "two"),
            cardJSON(id: 3, suit: "hearts", rank: "three"),
        ]
        let aceLowView = rgPlayView(hand: aceLowHand, roundRank: 3)
        XCTAssertNotNil(aceLowView.rollingGreenState())
        let aceLowAction = try XCTUnwrap(SoloGameBot.chooseAction(for: "Grandpa", kind: .rollingGreen, seatView: aceLowView))
        XCTAssertEqual(aceLowAction["action"]?.stringValue, "lay_down")
        let aceLowIDs = Set((aceLowAction["card_ids"]?.arrayValue ?? []).compactMap(\.intValue))
        XCTAssertEqual(aceLowIDs, Set([1, 2, 3]))

        // 2. When turn_stage is knock and legal.knock is true -> bot knocks!
        let knockView = rgPlayView(hand: [], roundRank: 3, turnStage: "knock", canLay: false, canKnock: true, canDrawRing: false)
        let knockAction = try XCTUnwrap(SoloGameBot.chooseAction(for: "Grandpa", kind: .rollingGreen, seatView: knockView))
        XCTAssertEqual(knockAction["action"]?.stringValue, "knock")

        // 3. Q♠-K♠-A♠ must NOT lay down (Ace runs low only!) — bot draws specific ring card_id 90 instead!
        let aceHighHand = [
            cardJSON(id: 11, suit: "spades", rank: "queen"),
            cardJSON(id: 12, suit: "spades", rank: "king"),
            cardJSON(id: 13, suit: "spades", rank: "ace"),
        ]
        let aceHighAction = try XCTUnwrap(
            SoloGameBot.chooseAction(for: "Grandpa", kind: .rollingGreen, seatView: rgPlayView(hand: aceHighHand, roundRank: 7, isLastTurn: true))
        )
        XCTAssertEqual(aceHighAction["action"]?.stringValue, "draw_from_circle")
        XCTAssertEqual(aceHighAction["card_id"]?.intValue, 90)

        // 4. Wrap-around K♥-A♥-2♥ must NOT lay down as a run.
        let wrapHand = [
            cardJSON(id: 21, suit: "hearts", rank: "king"),
            cardJSON(id: 22, suit: "hearts", rank: "ace"),
            cardJSON(id: 23, suit: "hearts", rank: "two"),
        ]
        let wrapAction = try XCTUnwrap(
            SoloGameBot.chooseAction(for: "Grandpa", kind: .rollingGreen, seatView: rgPlayView(hand: wrapHand, roundRank: 7, isLastTurn: true))
        )
        XCTAssertNotEqual(wrapAction["action"]?.stringValue, "lay_down")
    }

    // MARK: - 7. Tiles AI Fixes

    func testTilesCoversTopHalfBoardAnchorsBeyondSuffixFourteen() throws {
        // Place 18 unplayable Q tiles across rows 10–14 and ONE open 'A' anchor at (0, 7) in the top half!
        // With rack ["C", "T"], no valid English word can anchor on Q, so ONLY (0, 7) is playable (CAT / ACT / AT).
        var placed: [Int: (UInt32, String, Int)] = [0 * 15 + 7: (100, "A", 1)]
        var nextID: UInt32 = 101
        for r in 10...14 {
            for c in [1, 4, 8, 12] where placed.count < 19 {
                placed[r * 15 + c] = (nextID, "Q", 10)
                nextID += 1
            }
        }
        XCTAssertEqual(placed.count, 19, "Need >14 occupied cells to expose the old .suffix(14) blind spot")

        let boardRows: [JSONValue] = (0..<15).map { r in
            .array((0..<15).map { c in
                let tileJSON: JSONValue
                if let (id, letter, pts) = placed[r * 15 + c] {
                    tileJSON = [
                        "tile_id": .from(id),
                        "letter": .string(letter),
                        "points": .from(pts),
                        "is_blank": false,
                        "placed_by": "You",
                        "move_number": 1,
                    ]
                } else {
                    tileJSON = .null
                }
                return [
                    "row": .from(r),
                    "col": .from(c),
                    "bonus": (r == 7 && c == 7) ? "start" : "none",
                    "tile": tileJSON,
                ]
            })
        }

        let stateJSON: JSONValue = [
            "rules": [
                "auto_challenge_all_words": true,
                "free_challenges": true,
                "extra_high_value_tiles": 0,
                "extra_q": 0, "extra_z": 0, "extra_x": 0,
                "allow_custom_house_words": [],
                "rack_size": 7,
                "bingo_bonus": 50,
            ],
            "seats": ["You", "Grandpa"],
            "current_turn": "Grandpa",
            "move_number": 10,
            "bag_count": 60,
            "consecutive_passes": 0,
            "board": .array(boardRows),
            "rack_counts": ["You": 7, "Grandpa": 2],
            "my_rack": [
                ["id": 1, "letter": "C", "points": 3],
                ["id": 2, "letter": "T", "points": 1],
            ],
            "pending_challenge": .null,
            "last_challenge_lookup": .null,
            "challenge_history": [],
            "last_dictionary_check": .null,
            "endgame_adjustments": [],
            "score_history": [],
            "dictionary_word_count": 172835,
        ]
        let legalJSON: JSONValue = [
            "actions": ["play_tiles", "exchange", "pass"],
            "can_play_tiles": true,
            "can_exchange": true,
            "can_pass": true,
            "can_challenge": false,
            "can_accept": false,
            "can_lookup_word": true,
        ]
        let snapshot = SeatViewSnapshot(
            kind: .tiles, version: 12, seat: "Grandpa", phase: "playing",
            activeSeats: ["Grandpa"], finished: false, scores: ["You": 40, "Grandpa": 35],
            state: stateJSON, legalActions: legalJSON, summary: ""
        )

        let action = try XCTUnwrap(SoloGameBot.chooseAction(for: "Grandpa", kind: .tiles, seatView: snapshot))
        XCTAssertEqual(action["action"]?.stringValue, "play_tiles", "Tiles AI must discover top-half row 0 anchor instead of exchanging/passing")
        let placements = try XCTUnwrap(action["placements"]?.arrayValue)
        XCTAssertFalse(placements.isEmpty)
        XCTAssertTrue(
            placements.allSatisfy { ($0["row"]?.intValue ?? 99) <= 2 },
            "Expected play anchored at top-half cell (0, 7), got \(placements)"
        )
    }
}
