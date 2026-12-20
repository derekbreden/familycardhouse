import XCTest
@testable import FamilyCardHouse
import FCHMobileCore

@MainActor
final class FCHMobileTests: XCTestCase {
    func testSessionModelParsesIncomingUniversalInviteLinkIntoNativeDoorway() {
        let suiteName = "com.familycardhouse.app.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let model = HouseSessionModel(
            prefsStore: PersonalPrefsStore(defaults: defaults),
            bookmarkStore: HouseBookmarkStore(defaults: defaults),
            liveClient: LiveHouseClient(tokenStore: InMemoryTokenStore())
        )
        let url = URL(string: "https://familycardhouse.com/join/sunday_pitch_1#seat=north")!
        model.handleIncomingURL(url)

        XCTAssertNil(model.inviteErrorMessage)
        XCTAssertEqual(model.navigationPath.last, .joinTable)
        XCTAssertEqual(model.doorway?.invite.inviteCode, "sunday_pitch_1")
        XCTAssertEqual(model.doorway?.invite.seatFragment, "seat=north")
    }

    func testSessionModelStartsAndSwitchesAllSixSoloGamesNatively() {
        let suiteName = "com.familycardhouse.app.tests.solo.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let model = HouseSessionModel.snapshotFixture()
        for kind in GameKind.allCases {
            model.startSoloGame(kind, seed: 42)
            XCTAssertEqual(model.navigationPath.last, .table)
            guard case .solo(let solo) = model.activeTable else {
                XCTFail("Expected solo session for \(kind)")
                continue
            }
            XCTAssertEqual(solo.kind, kind)
        }

        model.leaveActiveTable()
        XCTAssertNil(model.activeTable)
    }

    func testActiveRulesStaySeparateFromNextDeal() throws {
        let model = HouseSessionModel.snapshotFixture()
        var partners = model.soloSetup(.pitch)
        partners.seats = 4
        partners["allow_call_joker"] = true
        model.startSoloGame(.pitch, seed: 42, setup: partners)
        let active = HouseRules(active: try XCTUnwrap(model.tableSnapshot))
        XCTAssertEqual(active.seats, 4)
        XCTAssertFalse(active.flag("allow_call_joker"))
        XCTAssertFalse(active.flag("call_partner"))
        var five = HouseRules(.pitch, seats: 5)
        five["allow_call_joker"] = true
        five["target_score"] = 62
        model.saveSoloSetup(five)
        XCTAssertEqual(HouseRules(active: try XCTUnwrap(model.tableSnapshot)), active)
        model.startSoloGame(.pitch, seed: 43)
        let next = HouseRules(active: try XCTUnwrap(model.tableSnapshot))
        XCTAssertEqual(next.seats, 5)
        XCTAssertEqual(next.target, 62)
        XCTAssertTrue(next.canCallEqualJoker)
        XCTAssertTrue(next.flag("allow_call_joker"))
        five["first_joker_high"] = false
        XCTAssertEqual(five.payload["allow_call_joker"], false)
    }

    func testRulesMatchAllSixLiveSeatViews() throws {
        let model = HouseSessionModel.snapshotFixture()
        for kind in GameKind.allCases {
            var rules = model.soloSetup(kind)
            if kind == .cribbage {
                rules["target_score"] = 61
                rules["scoring_mode"] = "count_aloud"
            }
            if kind == .tiles { rules["extra_high_value_tiles"] = 2 }
            if kind == .bridge { XCTAssertFalse(rules.flag("allow_undo_agreement")) }
            model.startSoloGame(kind, seed: 17, setup: rules)
            let actual = HouseRules(active: try XCTUnwrap(model.tableSnapshot))
            XCTAssertEqual(actual.kind, kind)
            XCTAssertEqual(actual.summary, rules.summary)
        }
    }

    func testTilesCountAloudAllowsWritingAndCorrectingAnotherTurn() throws {
        var rules = HouseRules(.tiles)
        rules["manual_count_aloud"] = true
        rules["extra_high_value_tiles"] = 1
        let game = try SoloTableSession(kind: .tiles, rules: rules.payload, seed: 16)
        let move = try XCTUnwrap(SoloGameBot.chooseAction(for: game.humanSeatID, kind: .tiles, seatView: game.view))
        XCTAssertTrue(game.submitHumanAction(move))
        XCTAssertTrue(game.view.countingTiles)
        let state = try XCTUnwrap(game.view.tilesState())
        XCTAssertNil(game.view.boardWithoutPointLabels(state).lastChallengeLookup)
        XCTAssertEqual(game.view.legalActions["can_record_score"], true)
        let turn = game.view.activeSeats
        let number = try XCTUnwrap(state.scoreHistory.first?.moveNumber)
        for total in [24, 26] {
            XCTAssertTrue(game.submitHumanAction(["action": "record_score", "move_number": .from(number), "total": .from(total)]))
            XCTAssertEqual(game.view.activeSeats, turn)
            XCTAssertEqual(game.view.scores[game.humanSeatID], total)
            XCTAssertEqual(game.view.state["score_history"]?[0]?["written_total"]?.intValue, total)
        }
    }
}
