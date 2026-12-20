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
}
