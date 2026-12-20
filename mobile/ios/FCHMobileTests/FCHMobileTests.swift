import XCTest
@testable import FamilyCardHouse
import FCHMobileCore

@MainActor
final class FCHMobileTests: XCTestCase {
    func testSessionModelHandlesUniversalInviteLink() {
        let suiteName = "com.familycardhouse.app.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let model = HouseSessionModel(
            prefsStore: PersonalPrefsStore(defaults: defaults),
            bookmarkStore: HouseBookmarkStore(defaults: defaults)
        )
        let url = URL(string: "https://familycardhouse.com/join/sunday_pitch_1#seat=north")!
        model.handleIncomingURL(url)

        XCTAssertNil(model.inviteErrorMessage)
        XCTAssertEqual(model.savedHouses.count, 1)
        XCTAssertEqual(model.activeBookmark?.origin.displayString, "https://familycardhouse.com")
        XCTAssertEqual(model.activeBookmark?.seatFragment, "seat=north")
        XCTAssertNotNil(model.webController)
    }

    func testSessionModelOpensLiveDemoHouse() {
        let suiteName = "com.familycardhouse.app.tests.demo.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let model = HouseSessionModel(
            prefsStore: PersonalPrefsStore(defaults: defaults),
            bookmarkStore: HouseBookmarkStore(defaults: defaults)
        )
        model.openDemoHouse()

        XCTAssertNil(model.inviteErrorMessage)
        XCTAssertEqual(model.activeBookmark?.name, "Live Demo House")
        XCTAssertEqual(model.activeBookmark?.origin.displayString, "https://demo.familycardhouse.com")
        XCTAssertNotNil(model.webController)

        model.leaveCurrentHouse()
        XCTAssertNil(model.activeBookmark)
        XCTAssertNil(model.webController)
    }
}
