import Foundation
import XCTest
@testable import FCHMobileCore

final class GameInvitationTests: XCTestCase {
    func testAllPlayerViewsDecodeWithoutPrivateHouseRules() throws {
        for kind in GameKind.allCases {
            let players = (0..<kind.defaultSoloPlayerCount).map { "seat-\($0)" }
            let game = try RustGameSession(kind: kind, seatIDs: players, seed: 32)
            var wire = try JSONValue.encode(game.view(for: players[0]))
            var state = try XCTUnwrap(wire["state"])
            var rules = try XCTUnwrap(state["rules"]?.objectValue)
            rules.removeValue(forKey: "seed")
            rules.removeValue(forKey: "allow_custom_house_words")
            state["rules"] = .object(rules)
            wire["state"] = state
            let view = try wire.decode(SeatViewSnapshot.self)
            switch kind {
            case .pitch: XCTAssertNotNil(view.pitchState())
            case .bridge: XCTAssertNotNil(view.bridgeState())
            case .cribbage: XCTAssertNotNil(view.cribbageState())
            case .nerts: XCTAssertNotNil(view.nertsState())
            case .rollingGreen: XCTAssertNotNil(view.rollingGreenState())
            case .tiles:
                let tiles = try XCTUnwrap(view.tilesState())
                XCTAssertEqual(tiles.myRack.count, 7)
                XCTAssertTrue(tiles.rules.allowCustomHouseWords.isEmpty)
            }
        }
    }

    func testCallingAndPlayingAreSeparateOnEverySnapshot() throws {
        let state = """
        {"type":"house_state","house_name":"Sunday","house_id":"house","your_seat_id":"grandma",
         "game_id":"second","playing_seat_ids":["grandpa","may"],"online_seat_ids":["grandpa","grandma","may"],
         "invitation":{"game_id":"second","game":"tiles","expected_players":2,"in_progress":true,"full":true},
         "active_game":null}
        """
        let decoder = JSONDecoder()
        let house = try decoder.decode(HouseSnapshotResponse.self, from: Data(state.utf8))
        let message = try decoder.decode(LiveServerMessage.self, from: Data(state.utf8))
        guard case .houseState(let live) = message else { return XCTFail("Missing updated game") }
        XCTAssertEqual(live.playingSeatIDs, ["grandpa", "may"])
        XCTAssertEqual(house.playingSeatIDs, live.playingSeatIDs)
        XCTAssertEqual(house.gameID, "second")
        XCTAssertEqual(live.gameID, house.invitation?.gameID)
        XCTAssertEqual(live.invitation?.full, true)
        XCTAssertTrue(live.onlineSeatIDs.contains("grandma"))
        XCTAssertNil(house.activeGame)
        XCTAssertNil(live.activeGame)
        let ended = try decoder.decode(LiveHouseStatePayload.self, from: Data(
            #"{"house_name":"Sunday","house_id":"house","game_id":null,"playing_seat_ids":[],"online_seat_ids":["grandpa","grandma","may"]}"#.utf8
        ))
        XCTAssertNil(ended.gameID)
        XCTAssertTrue(ended.playingSeatIDs.isEmpty)
        XCTAssertEqual(ended.onlineSeatIDs, live.onlineSeatIDs)
    }

    func testSocketDealNamesTheGameAndOnlyItsParticipants() throws {
        let deal = LiveClientMessage.startGame(gameID: "second", game: .tiles, rules: nil,
                                               seatIDs: ["grandpa", "may"])
        let encoded = try JSONValue.parse(JSONEncoder().encode(deal))
        XCTAssertEqual(encoded["game_id"], "second")
        XCTAssertEqual(encoded["seat_ids"], ["grandpa", "may"])
        XCTAssertEqual(encoded["game"], "tiles")
    }

    func testHouseInvitationDoesNotGuessGameOrAttendance() throws {
        let json = #"{"house_name":"Sunday House","usable":true,"require_host_admission":false}"#
        let info = try JSONDecoder().decode(InviteInfoResponse.self, from: Data(json.utf8))
        XCTAssertNil(info.invitation)
    }

    func testPlannedGameAndActualDealStaySeparate() throws {
        let json = """
        {
          "house_name":"Sunday House","usable":true,"require_host_admission":true,
          "house_id":"sunday",
          "invitation_plan":{"game":"pitch","expected_players":5,"title":"Sunday Pitch"},
          "invitation":{"game":"pitch","expected_players":4,"title":"Sunday Pitch","in_progress":true,
                        "rules":{"points_mode":"ten","target_score":41}}
        }
        """
        let data = Data(json.utf8)
        let decoder = JSONDecoder()
        let info = try decoder.decode(InviteInfoResponse.self, from: data)
        let snapshot = try decoder.decode(HouseSnapshotResponse.self, from: data)
        let live = try decoder.decode(LiveHouseStatePayload.self, from: data)
        XCTAssertEqual(snapshot.invitationPlan?.expectedPlayers, 5)
        XCTAssertEqual(live.invitationPlan, snapshot.invitationPlan)
        XCTAssertEqual(live.invitation, info.invitation)
        XCTAssertEqual(snapshot.invitation, info.invitation)
        let game = try XCTUnwrap(info.invitation)
        XCTAssertEqual(game.game, .pitch)
        XCTAssertEqual(game.expectedPlayers, 4)
        XCTAssertEqual(game.title, "Sunday Pitch")
        XCTAssertEqual(game.inProgress, true)
        XCTAssertEqual(game.rules?["points_mode"], "ten")
        XCTAssertEqual(game.rules?["target_score"], 41)
    }

    func testPrivateManagedSeatKeepsHousePath() throws {
        let token = String(repeating: "a", count: 32)
        let url = "https://example.com/v1/managed/sunday_123/#seat=\(token)"
        let link = try InviteLinkParser.parse(url)
        XCTAssertEqual(link.privateSeatToken, token)
        XCTAssertEqual(link.housePath, "/v1/managed/sunday_123")
        XCTAssertEqual(link.destinationURL.absoluteString, url)
        XCTAssertThrowsError(try InviteLinkParser.parse("https://example.com/v1/managed/a.b/#seat=\(token)"))
    }

    func testPriorScoresComeFromTheSavedHouse() throws {
        let data = Data(#"{"house_id":"h","house_name":"Sunday","history":[{"id":"1","game":"pitch","finished_at_ms":1778550111922,"participants":["A","B"],"scores":{"seat_a":-7,"seat_b":54}}]}"#.utf8)
        let house = try JSONDecoder().decode(HouseSnapshotResponse.self, from: data)
        XCTAssertEqual(house.history.last?.scores["seat_a"], -7)
        XCTAssertEqual(house.history.last?.participants, ["A", "B"])
    }

    func testPriorPitchWinnerIsIndependentOfTheLargestScore() throws {
        let data = Data("""
        {"id":"2","game":"pitch","finished_at_ms":1778550111922,
         "participants":["Sam","Alice","Bo","Lou","May"],"scores":{},
         "results":[{"names":["Sam"],"score":53,"won":true},
                    {"names":["Lou"],"score":60,"won":false}]}
        """.utf8)
        let match = try JSONDecoder().decode(HouseMatch.self, from: data)
        XCTAssertEqual(match.results?.first(where: { $0.won == true })?.names, ["Sam"])
        XCTAssertEqual(match.results?.last?.score, 60)
    }
}
