import XCTest
@testable import FamilyCardHouse
import FCHMobileCore

@MainActor
final class TableMenuTests: XCTestCase {
    func testMenuUsesRulesInThisHandEvenAfterAnotherSetupIsSaved() throws {
        let model = HouseSessionModel.snapshotFixture()
        for kind in GameKind.allCases {
            model.startSoloGame(kind, seed: 15)
            let view = try XCTUnwrap(model.tableSnapshot)
            let active = HouseRules(active: view)
            XCTAssertEqual(active.seats, model.soloSetup(kind).seats, kind.title)
            XCTAssertFalse(active.tableSummary.isEmpty, kind.title)
        }
        var six = HouseRules(.pitch, seats: 6)
        six["six_player_teams"] = "2v2v2"
        model.startSoloGame(.pitch, seed: 21, setup: six)
        var four = HouseRules(.pitch, seats: 4)
        four.choosePitchPoints(10)
        model.saveSoloSetup(four)
        let current = HouseRules(active: try XCTUnwrap(model.tableSnapshot))
        XCTAssertEqual(current.tableSummary, "13-point to 52 · Three teams of 2")
        XCTAssertEqual(model.soloSetup(.pitch).tableSummary, "10-point to 52 · Fixed partners")
    }

    func testChooseAnotherGameReturnsToExactlyOnePicker() {
        for fromShelf in [true, false] {
            let model = HouseSessionModel.snapshotFixture()
            if fromShelf { model.openGameShelf() }
            model.startSoloGame(.pitch, seed: 15)
            model.pauseSoloForMenu()
            model.chooseAnotherSoloGame()
            model.resumeSoloAfterMenu()
            XCTAssertNil(model.activeTable)
            XCTAssertEqual(model.navigationPath, [.gameShelf])
        }
        let host = HouseSessionModel.snapshotFixture(.hostedHouseAdmin)
        host.chooseAnotherSoloGame()
        XCTAssertEqual(host.navigationPath, [.table])
        XCTAssertEqual(host.activeTable?.isSolo, false)
    }

    func testAnotherCallKeepsRememberedMicrophoneAndCameraChoices() async throws {
        let model = HouseSessionModel.snapshotFixture(.hostedHouseAdmin)
        guard case .live(let room) = model.activeTable else { return XCTFail("Missing house") }
        model.personalPrefs.autoJoinAudio = true
        model.personalPrefs.autoJoinCamera = true
        model.updateLiveMediaState(externalCall: true)
        for _ in 0..<20 {
            if !room.audioEnabled && !room.videoEnabled { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(room.inExternalCall)
        XCTAssertFalse(room.audioEnabled)
        XCTAssertFalse(room.videoEnabled)
        XCTAssertTrue(model.personalPrefs.autoJoinAudio)
        XCTAssertTrue(model.personalPrefs.autoJoinCamera)
    }

    func testMenuHoldsBothSoloClocksUntilDismissed() async throws {
        let suite = "fch.menu.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let games: [GameKind] = [.pitch, .nerts]
        let models = games.map { kind in
            let model = HouseSessionModel(
                defaults: defaults,
                prefsStore: PersonalPrefsStore(defaults: defaults),
                bookmarkStore: HouseBookmarkStore(defaults: defaults),
                liveClient: LiveHouseClient(tokenStore: InMemoryTokenStore()),
                cloudSubscriptions: CloudSubscriptionManager(
                    keychainStore: HostedHouseKeychainStore(tokenStore: InMemoryTokenStore()),
                    skipStoreKit: true
                )
            )
            model.startSoloGame(kind, seed: 15)
            return model
        }
        defer { for model in models { model.leaveActiveTable() } }
        let hands = models.compactMap { model -> SoloTableSession? in
            guard case .solo(let solo) = model.activeTable else { return nil }
            model.pauseSoloForMenu()
            return solo
        }
        guard hands.count == models.count else { return XCTFail("Couldn’t start all games") }
        let snapshots = hands.map(\.view)
        try await Task.sleep(for: .milliseconds(1_400))
        for (index, model) in models.enumerated() {
            XCTAssertEqual(model.tableSnapshot, snapshots[index], games[index].title)
            model.resumeSoloAfterMenu()
        }
        for _ in 0..<40 {
            if hands.indices.allSatisfy({ hands[$0].view.version > snapshots[$0].version }) { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        for (index, model) in models.enumerated() {
            guard case .solo(let current) = model.activeTable else { return XCTFail("Lost the hand") }
            XCTAssertTrue(current === hands[index])
            XCTAssertGreaterThan(current.view.version, snapshots[index].version, current.kind.title)
        }
    }
}
