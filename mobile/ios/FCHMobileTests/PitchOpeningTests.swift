import XCTest
@testable import FamilyCardHouse
import FCHMobileCore

@MainActor
final class PitchOpeningTests: XCTestCase {
    private let seats = ["You", "Grandpa", "May", "Frank", "Jo", "Sam"]

    private func position(_ view: SeatViewSnapshot) throws -> PitchOpening.Position {
        let state = try XCTUnwrap(view.pitchState())
        let seat = try XCTUnwrap(view.seat)
        let layout = PitchHandPlaces(width: 393, card: 116, first: state.yourHand.count > 6 ? 4 : 0,
                                     stepY: 86, lowCenter: CGPoint(x: 196.5, y: 730), left: false)
        let ordered = CardHandOrdering.orderPitchHand(state.yourHand, trump: state.trump, pointsMode: state.rules.pointsMode)
        return PitchOpening.Position(view, state, viewer: seat, cards: ordered.map(\.card), layout: layout)
    }

    private func act(_ action: JSONValue, at game: RustGameSession) throws {
        let visible = try game.view(for: nil)
        let player = try XCTUnwrap(visible.activeSeats.first)
        try game.applyAction(seatID: player, action: action, expectedVersion: visible.version)
    }

    func testPrivateDrawAndPublicBurnFollowConsecutiveSeatViews() throws {
        let game = try RustGameSession(kind: .pitch, seatIDs: Array(seats.prefix(5)),
                                       rules: HouseRules(.pitch, seats: 5).payload, seed: 48)
        let initial = try game.view(for: "You")
        let first = try position(initial)
        let deal = try XCTUnwrap(PitchOpening(from: first, to: first))
        XCTAssertEqual(deal.kind, .deal)
        let start = deal.start.addingTimeInterval(0.035)
        XCTAssertGreaterThan(deal.dealt(start, index: 0, seat: "Grandpa"), 0)
        XCTAssertEqual(deal.dealt(start, index: 0, seat: "You"), 0)
        let bidding = try XCTUnwrap(initial.pitchState())
        XCTAssertEqual(PitchPace.computerDelay(bidding, phase: initial.phase), PitchPace.deal + PitchPace.bid)

        for _ in 0..<4 { try act(["action": "pass"], at: game) }
        try act(["action": "bid", "amount": 7], at: game)
        let prior = try position(game.view(for: "You"))
        let previousPeer = try position(game.view(for: "May"))
        try act(["action": "choose_trump", "suit": "hearts", "call_partner_rank": "jack"], at: game)
        let visible = try game.view(for: "You")
        let state = try XCTUnwrap(visible.pitchState())
        let now = try position(visible)
        let peer = try position(game.view(for: "May"))
        let motion = try XCTUnwrap(PitchOpening(from: prior, to: now))
        XCTAssertEqual(motion.kind, .exchange)
        XCTAssertEqual(Set(motion.discarded(in: now).map(\.shortLabel)), ["10♦", "7♦", "J♣", "Q♠"])
        XCTAssertEqual(now.kittyCards.map(\.shortLabel), ["4♣", "A♣", "10♣", "A♥", "8♣", "6♦", "5♣", "J♦", "9♥"])
        let detail = try XCTUnwrap(state.yourExchange)
        XCTAssertEqual(detail.drawnTrumps.map(\.shortLabel), ["A♥", "J♦", "9♥"])
        XCTAssertTrue(now.burned.isEmpty)
        XCTAssertEqual(now.hand.count, 8)
        XCTAssertEqual(motion.duration, 8650)
        XCTAssertEqual(motion.localCount(in: now, at: motion.start), 9)
        XCTAssertEqual(motion.localCount(in: now, at: motion.start.addingTimeInterval(1.1)), 5)
        XCTAssertEqual(motion.localCount(in: now, at: motion.start.addingTimeInterval(8.7)), 8)
        XCTAssertEqual(motion.looksFinished(motion.start.addingTimeInterval(8.4)), 8)
        XCTAssertEqual(PitchPace.computerDelay(state, phase: "play"), 10450)
        XCTAssertTrue(peer.draws.isEmpty)
        XCTAssertTrue(peer.kittyCards.isEmpty)
        XCTAssertTrue(peer.burned.isEmpty)
        XCTAssertEqual(peer.publicBurns["You"], 0)
        XCTAssertEqual(peer.counts["You"], 8)
        XCTAssertNil(PitchOpening(from: previousPeer, to: now))
        XCTAssertNil(PitchOpening(from: first, to: now))
        XCTAssertNil(PitchOpening(from: now, to: now))
        XCTAssertFalse(motion.matches(peer))
        XCTAssertTrue(motion.discarded(in: peer).isEmpty)

        func id(_ label: String) throws -> UInt32 {
            try XCTUnwrap(now.hand.first { $0.shortLabel == label }?.id)
        }
        let ace = try id("A♥")
        let nine = try id("9♥")
        let seven = try id("7♥")
        XCTAssertEqual(now.setAside, [seven, nine])
        XCTAssertTrue(peer.setAside.isEmpty)
        let choices = Set(state.legal.playableCardIDs)
        let available = now.hand.filter {
            PitchHandTone($0.id, choices: choices, setAside: now.setAside.contains($0.id)) == .choice
        }
        XCTAssertEqual(available.count, 6)
        XCTAssertEqual(Set(available.map(\.id)), choices)
        XCTAssertEqual(PitchHandTone(ace, choices: []), .resting)
        XCTAssertEqual(PitchHandTone(ace, choices: [ace]), .choice)
        XCTAssertEqual(PitchHandTone(nine, choices: [nine], setAside: true), .resting)
        XCTAssertEqual(state.legal.burnsByPlay[ace], [seven, nine])
        XCTAssertFalse(state.legal.playableCardIDs.contains(nine))
        XCTAssertNil(state.legal.burnsByPlay[nine])
        try act(["action": "play_card", "card_id": .from(ace)], at: game)
        let ledView = try game.view(for: "You")
        let led = try position(ledView)
        let publicView = try game.view(for: "May")
        let publicLed = try position(publicView)
        XCTAssertTrue(publicLed.burned.isEmpty)
        XCTAssertTrue(publicLed.kittyCards.isEmpty)
        let publicPlay = try XCTUnwrap(publicView.pitchState()?.currentTrick.first)
        XCTAssertEqual(publicPlay.card.id, ace)
        XCTAssertEqual(publicPlay.burnedCards.map(\.id), [seven, nine])
        XCTAssertEqual(publicLed.publicBurns["You"], 2)
        XCTAssertEqual(publicLed.counts["You"], 5)
        XCTAssertEqual(PitchOpening(from: peer, to: publicLed)?.kind, .burn)
        XCTAssertFalse(motion.matches(led))
        XCTAssertEqual(led.draws, now.draws)
        XCTAssertEqual(led.burned, [seven, nine])
        XCTAssertEqual(led.hand.count, 5)
        XCTAssertEqual(Set(led.draws).intersection(led.burned), [nine])
        let arrival = try XCTUnwrap(PitchOpening(from: now, to: led))
        XCTAssertEqual(arrival.kind, .burn)
        XCTAssertEqual(arrival.burner, "You")
        XCTAssertTrue(led.setAside.isEmpty)
        let halfway = arrival.start.addingTimeInterval(0.68)
        XCTAssertGreaterThan(arrival.burn(halfway, index: 0), 0)
        XCTAssertEqual(arrival.burn(halfway, index: 1), 0)
        let after = try XCTUnwrap(ledView.pitchState())
        XCTAssertEqual(PitchPace.computerDelay(after, phase: "play", after: state), 2600)
    }

    func testDrawLiftAndSetAsideStayOnTheirOwnCardsAcrossRows() throws {
        let game = try RustGameSession(kind: .pitch, seatIDs: Array(seats.prefix(5)),
                                       rules: HouseRules(.pitch, seats: 5).payload, seed: 1_061_448_718)
        for _ in 0..<4 { try act(["action": "pass"], at: game) }
        try act(["action": "bid", "amount": 10], at: game)
        try act(["action": "choose_trump", "suit": "diamonds", "call_partner_rank": "jack"], at: game)
        let view = try game.view(for: "You")
        let before = try position(view)
        let legal = try XCTUnwrap(view.pitchState()?.legal)
        XCTAssertEqual(before.hand.map(\.shortLabel), ["A♦", "K♦", "Q♦", "J♥", "7♦", "6♦", "5♦", "4♦"])
        XCTAssertEqual(before.hand.filter { legal.playableCardIDs.contains($0.id) }.map(\.shortLabel),
                       ["A♦", "K♦", "Q♦", "J♥", "7♦", "6♦"])
        for (index, card) in before.hand.enumerated() {
            let center = before.center(index)
            let resting = before.layout.center(index, count: 8)
            XCTAssertEqual(center.x, resting.x)
            XCTAssertEqual(resting.y - center.y, [3, 4, 6, 7].contains(index) ? 12 : 0, accuracy: 0.001)
            XCTAssertEqual(before.setAside.contains(card.id), index >= 6)
        }
        try act(["action": "play_card", "card_id": .from(before.hand[0].id)], at: game)
        for seat in seats.prefix(5) {
            let view = try game.view(for: seat)
            let state = try XCTUnwrap(view.pitchState())
            XCTAssertEqual(state.handCounts["You"], 5)
            let led = try XCTUnwrap(state.currentTrick.first)
            XCTAssertEqual(led.card.shortLabel, "A♦")
            XCTAssertEqual(led.burnedCards.map(\.shortLabel), ["4♦", "5♦"])
        }
    }

    func testBurnedCornersAndActiveCardsFitTheSameTrick() {
        for lane: CGFloat in [304, 373, 538, 830] {
            for extra in [[2, 0, 0, 0, 0], [0, 0, 3, 0], [2, 0, 0, 0, 2, 0]] {
                let row = PitchTrickPlaces(lane: lane, maxCard: 140, places: extra.count, burns: extra)
                var prior: CGFloat?
                for index in extra.indices {
                    let x = row.offset(index)
                    let edge = x - row.card / 2 - CGFloat(extra[index]) * row.tuck
                    XCTAssertGreaterThanOrEqual(edge, -lane / 2 - 0.001)
                    if let prior { XCTAssertGreaterThanOrEqual(edge - prior, row.card * 0.35) }
                    prior = x - row.card / 2
                    XCTAssertLessThanOrEqual(x + row.card / 2, lane / 2 + 0.001)
                }
            }
        }
    }

    func testOpeningSkipsFourPointAndHandlesBothKittySizes() throws {
        for count in [4, 6] {
            for points in [4, 10, 13] {
                var rules = HouseRules(.pitch, seats: count)
                rules.choosePitchPoints(points)
                if count == 6 && points != 4 { rules["deal_cards"] = 8 }
                let game = try RustGameSession(kind: .pitch, seatIDs: Array(seats.prefix(count)),
                                               rules: rules.payload, seed: count == 4 ? 1 : 6763)
                for _ in 1..<count { try act(["action": "pass"], at: game) }
                try act(["action": "bid", "amount": .from(points == 4 ? 2 : 7)], at: game)
                let prior = try position(game.view(for: "You"))
                try act(["action": "choose_trump", "suit": "hearts"], at: game)
                var visible = try game.view(for: "You")
                let now = try position(visible)
                let opening = PitchOpening(from: prior, to: now)
                if points == 4 {
                    XCTAssertNil(opening)
                    XCTAssertEqual(visible.phase, "play")
                    XCTAssertEqual(Set(prior.drawOrder), Set(now.drawOrder))
                    continue
                }
                XCTAssertEqual(prior.kitty, count == 4 ? 18 : 6)
                XCTAssertEqual(opening?.kind, .exchange)
                XCTAssertEqual(visible.phase, "kitty")
                for next in ["May", "You"] {
                    let priorState = try XCTUnwrap(visible.pitchState())
                    let before = try position(visible)
                    let peerBefore = try position(game.view(for: "May"))
                    try act(["action": "kitty_pass", "to": .string(next)], at: game)
                    visible = try game.view(for: "You")
                    let current = try XCTUnwrap(visible.pitchState())
                    XCTAssertEqual(current.kitty.holder, next)
                    XCTAssertEqual(current.yourExchange?.kittyCards, priorState.yourExchange?.kittyCards)
                    let turns = priorState.stockCount - current.stockCount
                    let handoff = try XCTUnwrap(PitchOpening(from: before, to: position(visible)))
                    let peer = try XCTUnwrap(PitchOpening(from: peerBefore, to: position(game.view(for: "May"))))
                    XCTAssertEqual(handoff.kind, .handoff)
                    XCTAssertEqual(peer.kind, .handoff)
                    XCTAssertEqual(handoff.duration, 700 + turns * 850)
                    XCTAssertEqual(peer.duration, handoff.duration)
                    XCTAssertEqual(handoff.look(handoff.start.addingTimeInterval(0.63), index: 0), 0)
                    XCTAssertEqual(PitchPace.computerDelay(current, phase: "kitty", after: priorState),
                                   handoff.duration + PitchPace.lingerAfterLook)
                    if next == "You" {
                        XCTAssertEqual(turns, 0)
                        XCTAssertEqual(current.recentKittyPass?.from, "May")
                    }
                }
                XCTAssertEqual(visible.pitchState()?.kitty.holder, "You")
                for _ in 0..<prior.kitty where visible.phase == "kitty" {
                    let last = try position(visible)
                    try act(["action": "kitty_draw"], at: game)
                    visible = try game.view(for: "You")
                    let next = try position(visible)
                    XCTAssertEqual(PitchOpening(from: last, to: next)?.kind, .pickup)
                    XCTAssertNil(visible.pitchState()?.recentKittyPass)
                    XCTAssertEqual(last.kitty - next.kitty, 1)
                    XCTAssertEqual(next.kittyCards.count - last.kittyCards.count, 1)
                }
                XCTAssertEqual(try position(visible).kitty, 0)
            }
        }
        XCTAssertEqual(PitchPace.linger, 6000)
    }
}
