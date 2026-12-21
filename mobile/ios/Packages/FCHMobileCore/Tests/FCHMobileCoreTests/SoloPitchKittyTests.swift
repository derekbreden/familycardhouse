import XCTest
@testable import FCHMobileCore

@MainActor
final class SoloPitchKittyTests: XCTestCase {
    private func bidHearts(seed: UInt64, seats: Int = 4, keep: Int = 6) throws -> SoloTableSession {
        let roster = GameKind.pitch.soloSeats(count: seats, humanName: "Dylan")
        let game = try SoloTableSession(
            kind: .pitch, seatIDs: roster.seatIDs, humanSeatID: roster.humanSeatID,
            rules: ["enable_cut_ritual": false, "call_partner": false, "keep_cards": .from(keep),
                    "deal_cards": .from(seats == 6 ? 8 : 9)],
            seed: seed
        )
        game.stepAIUntilHumanTurn()
        XCTAssertTrue(game.submitHumanAction(["action": "bid", "amount": 10]))
        XCTAssertTrue(game.submitHumanAction(["action": "choose_trump", "suit": "hearts"]))
        return game
    }

    func testFillThenDigPassGetItBackAndBurnOnFirstPlay() throws {
        let game = try bidHearts(seed: 119)
        let initial = try XCTUnwrap(game.view.pitchState())
        XCTAssertEqual(initial.seatExchange["Dylan"]?.keptInitial, 4)
        XCTAssertEqual(initial.seatExchange["Dylan"]?.drewFromKitty, 2)
        XCTAssertEqual(initial.yourHand.count, 6)
        for count in [6, 6, 7] {
            XCTAssertTrue(game.submitHumanAction(["action": "kitty_draw"]))
            XCTAssertEqual(game.view.pitchState()?.yourHand.count, count)
        }
        let seven = try XCTUnwrap(game.view.pitchState())
        XCTAssertEqual(seven.yourExchange?.lastKittyFlip?.attemptInRun, 3)
        XCTAssertTrue(game.submitHumanAction(["action": "kitty_pass", "to": "May"]))
        let filled = try XCTUnwrap(game.view.pitchState())
        XCTAssertEqual(filled.handCounts["May"], 6)
        XCTAssertEqual(filled.seatExchange["May"]?.drewFromKitty, 2)
        XCTAssertEqual(filled.stockCount, 9)
        XCTAssertFalse(filled.legal.canKittyDraw)
        XCTAssertFalse(filled.legal.canKittyPass)
        XCTAssertEqual(game.stepAIUntilHumanTurn(), 1)
        let returned = try XCTUnwrap(game.view.pitchState())
        XCTAssertEqual(returned.kitty.holder, "Dylan")
        XCTAssertEqual(returned.stockCount, filled.stockCount)
        XCTAssertEqual(returned.yourExchange, seven.yourExchange)
        XCTAssertEqual(returned.kittyPasses.map(\.to), ["May", "Dylan"])
        XCTAssertEqual(returned.kittyPasses.map(\.returned), [false, true])
        XCTAssertEqual(returned.recentKittyPass?.kept, 2)
        for _ in 0..<returned.stockCount {
            XCTAssertTrue(game.submitHumanAction(["action": "kitty_draw"]))
            XCTAssertNil(game.view.pitchState()?.recentKittyPass)
        }
        let lead = try XCTUnwrap(game.view.pitchState())
        XCTAssertEqual(game.view.phase, "play")
        XCTAssertEqual(lead.stockCount, 0)
        XCTAssertEqual(lead.yourHand.count, 8)
        XCTAssertEqual(lead.yourExchange?.burnedCards, [])
        let id = try XCTUnwrap(lead.legal.playableCardIDs.first)
        let burns = try XCTUnwrap(lead.legal.burnsByPlay[id])
        XCTAssertEqual(burns.count, 2)
        XCTAssertTrue(game.submitHumanAction(["action": "play_card", "card_id": .from(id)]))
        XCTAssertEqual(game.view.pitchState()?.yourExchange?.burnedCards.map(\.id), burns)
        XCTAssertEqual(game.view.pitchState()?.yourHand.count, 5)
    }

    func testAlreadyFullPartnerLooksBeforeReturningAndTakesTheRemainderOnSecondPass() throws {
        let game = try bidHearts(seed: 174)
        let pass: JSONValue = ["action": "kitty_pass", "to": "May"]
        XCTAssertEqual(game.view.pitchState()?.handCounts["May"], 6)
        XCTAssertTrue(game.submitHumanAction(pass))
        XCTAssertEqual(game.view.pitchState()?.stockCount, 11)
        XCTAssertTrue(game.stepSingleAIAction())
        XCTAssertEqual(game.view.pitchState()?.kitty.holder, "May")
        XCTAssertEqual(game.view.pitchState()?.stockCount, 10)
        XCTAssertNil(game.view.pitchState()?.recentKittyPass)
        XCTAssertEqual(game.stepAIUntilHumanTurn(), 1)
        XCTAssertEqual(game.view.pitchState()?.recentKittyPass?.kept, 0)
        XCTAssertTrue(game.submitHumanAction(pass))
        XCTAssertEqual(game.stepAIUntilHumanTurn(), 10)
        XCTAssertEqual(game.view.phase, "play")
        XCTAssertEqual(game.view.pitchState()?.kittyPasses.map(\.to), ["May", "Dylan", "May"])
    }

    func testHumanPartnerMayLookAndHandItBackWithoutAnotherOffer() throws {
        let game = try SoloTableSession(
            kind: .pitch, humanName: "Jamie", seatIDs: ["Jamie", "Grandpa", "May", "Frank"],
            rules: ["enable_cut_ritual": false, "call_partner": false], seed: 15
        )
        game.stepAIUntilHumanTurn()
        XCTAssertTrue(game.submitHumanAction(["action": "pass"]))
        game.stepAIUntilHumanTurn()
        let arrival = try XCTUnwrap(game.view.pitchState())
        XCTAssertEqual(arrival.recentKittyPass?.from, "May")
        XCTAssertEqual(arrival.recentKittyPass?.returned, false)
        XCTAssertEqual(arrival.yourHand.count, 6)
        XCTAssertTrue(game.submitHumanAction(["action": "kitty_draw"]))
        XCTAssertNil(game.view.pitchState()?.recentKittyPass)
        XCTAssertTrue(game.submitHumanAction(["action": "kitty_pass", "to": "May"]))
        game.stepAIUntilHumanTurn()
        XCTAssertEqual(game.view.pitchState()?.stockCount, 0)
        XCTAssertEqual(game.view.pitchState()?.kittyPasses.map(\.to), ["Jamie", "May"])
    }

    func testFullOpeningOffersBothChoicesWithoutTurningOverACard() throws {
        for (seed, count) in [(UInt64(59), 6), (665, 7)] {
            let game = try bidHearts(seed: seed)
            let initial = try XCTUnwrap(game.view.pitchState())
            XCTAssertEqual(initial.yourHand.count, count)
            XCTAssertEqual(initial.stockCount, 18)
            XCTAssertEqual(initial.yourExchange?.kittyCards, [])
            XCTAssertTrue(initial.legal.canKittyDraw && initial.legal.canKittyPass)
            XCTAssertTrue(game.submitHumanAction(["action": "kitty_draw"]))
            XCTAssertEqual(game.view.pitchState()?.stockCount, 17)
        }
    }

    func testThreeAgainstThreeFillsOtherTeammateBeforeReturning() throws {
        let game = try bidHearts(seed: 6763, seats: 6)
        XCTAssertEqual(game.view.pitchState()?.legal.kittyPassTargets.map(\.seat), ["May", "Jo"])
        XCTAssertTrue(game.submitHumanAction(["action": "kitty_pass", "to": "May"]))
        XCTAssertTrue(game.stepSingleAIAction())
        let state = try XCTUnwrap(game.view.pitchState())
        XCTAssertEqual(state.kittyPasses.map(\.to), ["May", "Jo"])
        XCTAssertEqual(state.stockCount, 0)
    }

    func testThirdTeammateCanReturnToTheOriginalSender() throws {
        // Seventeen trumps can't fill three hands of six. A smaller test target
        // lets the third teammate fill up with cards still in the stock.
        let game = try bidHearts(seed: 6763, seats: 6, keep: 2)
        XCTAssertTrue(game.submitHumanAction(["action": "kitty_pass", "to": "May"]))
        XCTAssertEqual(game.stepAIUntilHumanTurn(), 2)
        let state = try XCTUnwrap(game.view.pitchState())
        XCTAssertEqual(state.kittyPasses.map(\.to), ["May", "Jo", "Dylan"])
        XCTAssertEqual(state.recentKittyPass?.returned, true)
        XCTAssertEqual(state.stockCount, 5)
    }
}
