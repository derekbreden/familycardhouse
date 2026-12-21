import Foundation
import XCTest
@testable import FCHMobileCore

final class GameInvitationTests: XCTestCase {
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
