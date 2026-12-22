import XCTest
@testable import FamilyCardHouse
import FCHMobileCore

@MainActor
final class PitchOpeningTests: XCTestCase {
    private let seats = ["You", "Grandpa", "May", "Frank", "Jo", "Sam"]

    private func position(_ view: SeatViewSnapshot) throws -> PitchOpening.Position {
        let state = try XCTUnwrap(view.pitchState())
        let seat = try XCTUnwrap(view.seat)
        let layout = PitchHandPlaces(width: 393, card: 116, first: state.yourHand.count > 6 ? state.yourHand.count / 2 : 0,
                                     stepY: state.yourHand.count > 6 ? 136 : 0, lowCenter: CGPoint(x: 196.5, y: 730), left: false)
        let ordered = CardHandOrdering.orderPitchHand(state.yourHand, trump: state.trump, pointsMode: state.rules.pointsMode)
        return PitchOpening.Position(view, state, viewer: seat, cards: ordered.map(\.card), layout: layout, back: 20)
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

    func testEveryPlayLeavesTheHandOnceAndClosesWithoutJumping() throws {
        let game = try RustGameSession(kind: .pitch, seatIDs: Array(seats.prefix(5)),
                                       rules: HouseRules(.pitch, seats: 5).payload, seed: 1_061_448_718)
        for _ in 0..<4 { try act(["action": "pass"], at: game) }
        try act(["action": "bid", "amount": 10], at: game)
        let bidding = try position(game.view(for: "You"))
        try act(["action": "choose_trump", "suit": "diamonds", "call_partner_rank": "jack"], at: game)
        let opening = try position(game.view(for: "You"))
        let drawn = PitchPresentation(opening, after: PitchPresentation(bidding, after: nil))
        XCTAssertEqual(drawn.motion?.kind, .exchange)
        XCTAssertEqual(PitchPresentation(opening, after: drawn).motion?.start, drawn.motion?.start)
        XCTAssertNil(PitchPresentation(opening, after: nil).motion)

        var table = try game.view(for: nil)
        var plays = 0
        while table.phase == "play", plays < 54 {
            let actor = try XCTUnwrap(table.activeSeats.first)
            let view = try game.view(for: actor)
            let before = try position(view)
            let legal = try XCTUnwrap(view.pitchState()?.legal)
            if legal.canAnnounceOut {
                try act(["action": "announce_out"], at: game)
                let next = try position(game.view(for: actor))
                XCTAssertEqual(next.outCount, before.outCount + 1)
                XCTAssertTrue(next.hand.isEmpty)
                XCTAssertNotNil(PitchPresentation(next, after: PitchPresentation(before, after: nil)).release)
                table = try game.view(for: nil)
                continue
            }
            let choices = legal.playableCardIDs
            let card = try XCTUnwrap(before.hand.first { choices.contains($0.id) })
            let swipe = plays == 0 ? PitchSwipe(card: card.id, offset: -96) : nil
            try act(["action": "play_card", "card_id": .from(card.id)], at: game)
            let next = try position(game.view(for: actor))
            let first = PitchPresentation(next, after: PitchPresentation(before, after: nil), swipe: swipe)
            let move = try XCTUnwrap(first.motion)
            let arrival = try XCTUnwrap(move.play)
            XCTAssertEqual(arrival.card, card)
            XCTAssertEqual(move.kind, plays == 0 ? .burn : .play)
            XCTAssertNil(PitchPresentation(next, after: nil).motion)
            let end = move.start.addingTimeInterval(Double(move.duration) / 1000)
            let redraw = PitchPresentation(next, after: first, start: end)
            XCTAssertEqual(redraw.motion?.start, move.start)
            XCTAssertEqual(move.waitingToBurn(at: move.start), arrival.burnedCards.count)
            XCTAssertEqual(move.waitingToBurn(at: end), 0)

            let frames = stride(from: 0, to: move.duration, by: 16).map {
                move.start.addingTimeInterval(Double($0) / 1000)
            } + [end]
            for (index, held) in before.hand.enumerated() {
                if let destination = next.hand.firstIndex(of: held) {
                    let points = frames.compactMap { move.retained(index, in: next, at: $0) }
                    XCTAssertEqual(points.count, frames.count)
                    XCTAssertEqual(points.first, before.center(index))
                    XCTAssertEqual(points.last, next.center(destination))
                    for (a, b) in zip(points, points.dropFirst()) {
                        XCTAssertLessThan(hypot(a.x - b.x, a.y - b.y), 20)
                    }
                } else {
                    let burn = arrival.burnedCards.firstIndex(of: held)
                    XCTAssertTrue(held == card || burn != nil)
                    XCTAssertNil(move.retained(index, in: next, at: move.start))
                    var source = before.center(index)
                    if held == card { source.y += swipe?.offset ?? 0 }
                    XCTAssertEqual(move.origin(of: held, from: .zero), source)
                    let progress = frames.map { move.flight($0, burn: burn) }
                    XCTAssertEqual(progress.first, 0)
                    XCTAssertEqual(progress.last, 1)
                    for (a, b) in zip(progress, progress.dropFirst()) {
                        XCTAssertTrue((0...0.08).contains(b - a))
                    }
                }
            }
            plays += 1
            table = try game.view(for: nil)
        }
        XCTAssertEqual(table.phase, "hand_summary")
        let last = try XCTUnwrap(table.pitchState())
        let trumpsLeft = last.laidHands.flatMap(\.cards).filter {
            CardHandOrdering.pitchTrumpStrength($0, trump: .diamonds, pointsMode: last.rules.pointsMode) != nil
        }
        XCTAssertEqual(plays + trumpsLeft.count, 15)
    }

    func testFiveChairsKeepTheOffAcePrivateUntilShownThenCountTheLaidHandsOnce() throws {
        let players = Array(seats.prefix(5))
        let game = try RustGameSession(kind: .pitch, seatIDs: players,
                                       rules: HouseRules(.pitch, seats: 5).payload, seed: 7)
        for _ in 0..<4 { try act(["action": "pass"], at: game) }
        try act(["action": "bid", "amount": 7], at: game)
        try act(["action": "choose_trump", "suit": "hearts", "call_partner_rank": "jack"], at: game)
        let publicDeal = try XCTUnwrap(game.view(for: nil).pitchState())
        XCTAssertEqual(Set(publicDeal.handCounts.values), [6])
        let two = try XCTUnwrap(game.view(for: "May").pitchState())
        XCTAssertEqual(two.seatExchange["May"]?.discardedOffsuit, 3)
        XCTAssertEqual(two.yourHand.filter { $0.suit == .hearts }.count, 2)
        var called = false
        for _ in 0..<16 {
            let actor = try XCTUnwrap(game.view(for: nil).activeSeats.first)
            let state = try XCTUnwrap(game.view(for: actor).pitchState())
            if state.legal.canAnnounceOut {
                XCTAssertTrue(state.legal.playableCardIDs.isEmpty)
                if actor == "May" {
                    XCTAssertEqual(state.yourHand.count, 4)
                    XCTAssertEqual(try game.view(for: "You").pitchState()?.handCounts["May"], 4)
                }
                try act(["action": "announce_out"], at: game)
            } else {
                if !called && actor == "Frank" {
                    called = true
                    let ids = state.legal.playableCardIDs
                    XCTAssertEqual(state.yourHand.filter { ids.contains($0.id) }.map(\.shortLabel), ["J♥"])
                }
                let card = try XCTUnwrap(state.legal.playableCardIDs.first)
                try act(["action": "play_card", "card_id": .from(card)], at: game)
            }
        }
        XCTAssertTrue(called)
        let offer = try game.view(for: "Jo")
        let held = try XCTUnwrap(offer.pitchState())
        let previous = try position(offer)
        let ace = try XCTUnwrap(held.legal.showOffCardIDs.first)
        XCTAssertEqual(held.legal.showOffCardIDs.count, 2)
        XCTAssertTrue(held.legal.playableCardIDs.isEmpty)
        XCTAssertEqual(SoloGameBot.chooseAction(for: "Jo", kind: .pitch, seatView: offer)?["action"], "announce_out")
        for seat in players.dropLast() {
            let peer = try XCTUnwrap(game.view(for: seat).pitchState())
            XCTAssertTrue(peer.legal.showOffCardIDs.isEmpty)
            XCTAssertNil(peer.showingOff)
            XCTAssertEqual(peer.handCounts["Jo"], 3)
        }
        XCTAssertThrowsError(try act(["action": "play_card", "card_id": .from(ace)], at: game))
        try act(["action": "show_off_card", "card_id": .from(ace)], at: game)
        let shown = try position(game.view(for: "Jo"))
        let index = try XCTUnwrap(previous.hand.firstIndex { $0.id == ace })
        let toss = try XCTUnwrap(PitchRelease(from: previous, to: shown, swipe: PitchSwipe(card: ace, offset: -76)))
        let source = toss.source(previous.hand[index], seat: "Jo", chair: .zero)
        XCTAssertEqual(source.0.y, previous.center(index).y - 76)
        XCTAssertNil(PitchPresentation(shown, after: nil).release)
        for seat in players {
            let view = try game.view(for: seat)
            let state = try XCTUnwrap(view.pitchState())
            XCTAssertEqual(view.activeSeats, ["Jo"])
            XCTAssertEqual(state.showingOff?.seat, "Jo")
            XCTAssertEqual(state.showingOff?.card.id, ace)
            XCTAssertEqual(state.handCounts["Jo"], 3)
            XCTAssertEqual(state.currentTrick, held.currentTrick)
            XCTAssertEqual(state.legal.canAnnounceOut, seat == "Jo")
            XCTAssertTrue(state.legal.showOffCardIDs.isEmpty)
        }

        try act(["action": "announce_out"], at: game)
        let done = try XCTUnwrap(game.view(for: nil).pitchState())
        XCTAssertNil(done.showingOff)
        XCTAssertEqual(done.outHands.last?.seat, "Jo")
        XCTAssertEqual(done.outHands.last?.cards, held.yourHand)
        XCTAssertEqual(done.laidHands.map(\.seat), ["You", "Frank"])
        XCTAssertEqual(done.lastTrick?.plays, held.currentTrick)
        let ledger = try XCTUnwrap(done.lastLedger)
        XCTAssertFalse(ledger.awards.contains { $0.card?.id == ace })
        let group = ["You", "Frank"]
        let tally = PitchCount(ledger.awards, members: group)
        XCTAssertEqual(tally.ordered.count, 9)
        XCTAssertEqual((1...3).map { tally.total(through: $0) }, [3, 6, 7])
        XCTAssertEqual(tally.total(through: 9), ledger.biddingTeamPoints)
        XCTAssertEqual(ledger.biddingTeamPoints, 13)
    }

    func testFifthPlayerBurnsWithoutMovingTheFourLandedCards() throws {
        let game = try RustGameSession(kind: .pitch, seatIDs: Array(seats.prefix(5)),
                                       rules: HouseRules(.pitch, seats: 5).payload, seed: 117)
        for _ in 0..<4 { try act(["action": "pass"], at: game) }
        try act(["action": "bid", "amount": 10], at: game)
        try act(["action": "choose_trump", "suit": "diamonds", "call_partner_rank": "jack"], at: game)
        var offsets: [CGFloat] = []
        for count in 1...5 {
            let actor = try XCTUnwrap(game.view(for: nil).activeSeats.first)
            let card = try XCTUnwrap(game.view(for: actor).pitchState()?.legal.playableCardIDs.first)
            try act(["action": "play_card", "card_id": .from(card)], at: game)
            let state = try XCTUnwrap(game.view(for: "Jo").pitchState())
            let trick = PitchTrickLayout(state, viewer: "Jo")
            XCTAssertEqual(trick.plays.count, count)
            XCTAssertEqual(trick.burns.count, 5)
            XCTAssertEqual(trick.burns.reduce(0, +), 2)
            XCTAssertEqual(trick.handCount, 8)
            let lane = PitchTrickPlaces(lane: 373, maxCard: 140, places: trick.burns.count, burns: trick.burns)
            for (index, offset) in offsets.enumerated() {
                XCTAssertEqual(lane.offset(index), offset)
            }
            offsets.append(lane.offset(count - 1))
            if count == 5 {
                XCTAssertTrue(state.currentTrick.isEmpty)
                XCTAssertEqual(state.lastTrick?.plays.last?.burnedCards.count, 2)
                XCTAssertEqual(state.yourHand.count, 5)
            }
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

    func testCoalescedFramesAndDiscardPersistenceAndSharedPrimitives() throws {
        // 1. TableLayoutProfile classifies landscape iPhones as compact .phoneLandscape (not giant iPad).
        let phoneLandscape = TableLayoutProfile(size: CGSize(width: 852, height: 393))
        XCTAssertEqual(phoneLandscape, .phoneLandscape)
        XCTAssertTrue(phoneLandscape.isPhoneLandscape)
        XCTAssertTrue(phoneLandscape.isCompact)
        XCTAssertFalse(phoneLandscape.isWide)
        XCTAssertFalse(phoneLandscape.isLandscape)
        XCTAssertEqual(TableLayoutProfile(size: CGSize(width: 393, height: 852)), .compactPortrait)
        XCTAssertEqual(TableLayoutProfile(size: CGSize(width: 834, height: 1194)), .padPortrait)
        XCTAssertEqual(TableLayoutProfile(size: CGSize(width: 1194, height: 834)), .padLandscape)

        // 2. Live lobby preserves saved 6-player Pitch rules before all 6 seats join.
        var savedSix = HouseRules(.pitch, seats: 6)
        savedSix.chooseSixPlayerTeams("2v2v2")
        savedSix["deal_cards"] = 8
        savedSix["min_bid"] = 6
        savedSix["stick_dealer"] = false
        let lobbyPending = HouseRules(.pitch, seats: 2, saved: savedSix.payload, preserveSixPlayer: true)
        XCTAssertTrue(lobbyPending.showsSixHandedRules)
        XCTAssertTrue(lobbyPending.showsThreePairs)
        XCTAssertEqual(lobbyPending.count("deal_cards"), 8)
        XCTAssertEqual(lobbyPending.count("min_bid"), 6)
        XCTAssertFalse(lobbyPending.flag("stick_dealer"))
        XCTAssertEqual(lobbyPending.payload["deal_cards"]?.intValue, 8)
        XCTAssertEqual(lobbyPending.payload["six_player_teams"]?.stringValue, "2v2v2")

        // 3. Initial discard persists across kitty_pass / kitty_draw, and coalesced frames (>1 version step) animate.
        let game = try RustGameSession(kind: .pitch, seatIDs: Array(seats.prefix(4)),
                                       rules: HouseRules(.pitch, seats: 4).payload, seed: 1)
        for _ in 0..<3 { try act(["action": "pass"], at: game) }
        try act(["action": "bid", "amount": 7], at: game)
        let beforeDeclare = PitchPresentation(try position(game.view(for: "You")), after: nil)
        try act(["action": "choose_trump", "suit": "hearts"], at: game)
        let afterDeclare = PitchPresentation(try position(game.view(for: "You")), after: beforeDeclare)
        XCTAssertEqual(afterDeclare.motion?.kind, .exchange)
        let initialDiscard = afterDeclare.position.initialDiscard
        XCTAssertNotNil(initialDiscard)

        // Coalesce two kitty_draws (version jumps by 2) — should still animate .pickup AND retain initialDiscard.
        try act(["action": "kitty_draw"], at: game)
        try act(["action": "kitty_draw"], at: game)
        let afterTwoDraws = PitchPresentation(try position(game.view(for: "You")), after: afterDeclare)
        XCTAssertEqual(afterTwoDraws.motion?.kind, .pickup)
        XCTAssertEqual(afterTwoDraws.position.initialDiscard, initialDiscard)

        // Finish kitty and play 1 full trick to verify completedTricks decodes directly on PitchSeatState.
        var table = try game.view(for: nil)
        while table.phase == "kitty" {
            let actor = try XCTUnwrap(table.activeSeats.first)
            let legal = try XCTUnwrap(game.view(for: actor).pitchState()?.legal)
            if legal.canKittyDraw {
                try act(["action": "kitty_draw"], at: game)
            } else if let to = legal.kittyPassTo {
                try act(["action": "kitty_pass", "to": .string(to)], at: game)
            } else { break }
            table = try game.view(for: nil)
        }
        let beforePlays = try position(game.view(for: "You"))
        for _ in 0..<4 where table.phase == "play" {
            let actor = try XCTUnwrap(table.activeSeats.first)
            let card = try XCTUnwrap(game.view(for: actor).pitchState()?.legal.playableCardIDs.first)
            try act(["action": "play_card", "card_id": .from(card)], at: game)
            table = try game.view(for: nil)
        }
        let afterTrickView = try game.view(for: "You")
        let afterTrickState = try XCTUnwrap(afterTrickView.pitchState())
        XCTAssertEqual(afterTrickState.completedTricks.count, 1)
        let coalescedPlay = PitchOpening(from: beforePlays, to: try position(afterTrickView))
        XCTAssertNotNil(coalescedPlay)
        XCTAssertTrue(coalescedPlay?.kind == .play || coalescedPlay?.kind == .burn)
    }

    func testGatheredTrickLayoutExcludesOutHandsAndReviewMetricsFitsWrappedFourCardTricks() throws {
        // 1. PitchScoreReviewPlays.metrics splits 4-play tricks on narrow iPhones (307pt stage) into 2 rows
        //    and returns enough height for both stacked rows (never clipping at 165pt).
        let trickJSON: JSONValue = [
            "number": 1,
            "led_suit": "hearts",
            "winner": "You",
            "plays": [
                ["seat": "You", "card": ["id": 1, "deck_index": 0, "face": ["kind": "standard", "suit": "hearts", "rank": "ace"]]],
                ["seat": "Grandpa", "card": ["id": 2, "deck_index": 0, "face": ["kind": "standard", "suit": "hearts", "rank": "king"]]],
                ["seat": "May", "card": ["id": 3, "deck_index": 0, "face": ["kind": "standard", "suit": "hearts", "rank": "queen"]]],
                ["seat": "Frank", "card": ["id": 4, "deck_index": 0, "face": ["kind": "standard", "suit": "hearts", "rank": "jack"]]],
            ],
        ]
        let trick = try trickJSON.decode(PitchCompletedTrickWire.self)
        let narrow = PitchScoreReviewPlays.metrics(for: trick, width: 307, hasSelection: false)
        XCTAssertEqual(narrow.rowCount, 2)
        XCTAssertEqual(narrow.split, 2)
        XCTAssertGreaterThan(narrow.totalHeight, 250)

        let wide = PitchScoreReviewPlays.metrics(for: trick, width: 420, hasSelection: false)
        XCTAssertEqual(wide.rowCount, 1)
        XCTAssertEqual(wide.split, 4)

        // 2. PitchTrickLayout(..., gathered: true) drops outThisTrick empty slots so collected stacks center cleanly.
        let players = Array(seats.prefix(5))
        let game = try RustGameSession(kind: .pitch, seatIDs: players,
                                       rules: HouseRules(.pitch, seats: 5).payload, seed: 7)
        for _ in 0..<4 { try act(["action": "pass"], at: game) }
        try act(["action": "bid", "amount": 7], at: game)
        try act(["action": "choose_trump", "suit": "hearts", "call_partner_rank": "jack"], at: game)
        for _ in 0..<17 {
            let actor = try XCTUnwrap(game.view(for: nil).activeSeats.first)
            let st = try XCTUnwrap(game.view(for: actor).pitchState())
            if st.legal.canAnnounceOut {
                try act(["action": "announce_out"], at: game)
            } else {
                let card = try XCTUnwrap(st.legal.playableCardIDs.first)
                try act(["action": "play_card", "card_id": .from(card)], at: game)
            }
        }
        let done = try XCTUnwrap(game.view(for: "You").pitchState())
        let spreadLayout = PitchTrickLayout(done, viewer: "You", gathered: false)
        let gatheredLayout = PitchTrickLayout(done, viewer: "You", gathered: true)
        XCTAssertGreaterThan(spreadLayout.burns.count, gatheredLayout.burns.count)
        XCTAssertEqual(gatheredLayout.burns.count, gatheredLayout.plays.count)

        // 3. InlineCardToken parses rank+suit strings cleanly (with or without FE0E).
        let parsed = try XCTUnwrap(InlineCardToken.parseLabel("J♥\u{FE0E}"))
        XCTAssertEqual(parsed.rank, "J")
        XCTAssertEqual(parsed.suit, .hearts)
        XCTAssertNil(InlineCardToken.parseLabel("Going alone"))
    }
}
