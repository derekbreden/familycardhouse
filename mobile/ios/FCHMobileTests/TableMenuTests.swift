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

    func testEndingSoloReturnsToExactlyOnePicker() {
        for fromShelf in [true, false] {
            let model = HouseSessionModel.snapshotFixture()
            if fromShelf { model.openGameShelf() }
            model.startSoloGame(.pitch, seed: 15)
            model.pauseSoloForMenu()
            model.endSoloGame()
            model.resumeSoloAfterMenu()
            XCTAssertNil(model.activeTable)
            XCTAssertEqual(model.navigationPath, [.gameShelf])
        }
        let host = HouseSessionModel.snapshotFixture(.hostedHouseAdmin)
        host.endSoloGame()
        XCTAssertEqual(host.navigationPath, [.table])
        XCTAssertEqual(host.activeTable?.isSolo, false)
    }

    func testDifferentGameNeedsFreshSeatsAndLeavesCallAlone() throws {
        let session = HouseSessionModel.snapshotFixture(.hostedHouseAdmin)
        guard case .live(let room) = session.activeTable else { return XCTFail("Missing house") }
        room.audioEnabled = false
        room.videoEnabled = true
        let everyone = ["grandpa", "grandma", "tom", "frank", "may"]
        let pitch = try RustGameSession(kind: .pitch, seatIDs: everyone, seed: 1)
        let tiles = try RustGameSession(kind: .tiles, seatIDs: ["grandpa", "may"], seed: 2)

        func receive(_ game: GameKind?, id: String? = nil, playing: [String] = [], live: Bool = false,
                     view: SeatViewSnapshot? = nil) throws {
            var payload: JSONValue = [
                "house_id": "house", "house_name": "Sunday", "your_seat_id": "grandma",
                "seats": .array(everyone.map { ["id": .string($0), "name": .string($0), "role": "player"] }),
                "playing_seat_ids": .array(playing.map(JSONValue.string)),
                "online_seat_ids": .array(everyone.map(JSONValue.string))
            ]
            if let game, let id {
                payload["game_id"] = .string(id)
                payload["invitation"] = try JSONValue.encode(GameInvitation(gameID: id, game: game, inProgress: live))
            }
            if let view { payload["active_game"] = try JSONValue.encode(view) }
            room.receive(try payload.decode(LiveHouseStatePayload.self))
            XCTAssertFalse(room.audioEnabled)
            XCTAssertTrue(room.videoEnabled)
            XCTAssertEqual(room.presentSeats.count, 5)
        }

        try receive(.pitch, id: "sunday", playing: everyone, live: true, view: pitch.view(for: "grandma"))
        XCTAssertTrue(room.hasSeat)
        XCTAssertTrue(room.isPlaying(try XCTUnwrap(session.tableSnapshot)))
        XCTAssertFalse(room.callers.contains { $0.id == "grandma" })
        XCTAssertFalse(room.isPlaying(try pitch.view(for: "may")))
        var finalScore = try JSONValue.encode(pitch.view(for: "grandma"))
        finalScore["finished"] = true
        try receive(nil, view: finalScore.decode(SeatViewSnapshot.self))
        XCTAssertEqual(room.activeGame?.finished, true)
        XCTAssertFalse(room.hasSeat)
        XCTAssertTrue(room.callers.isEmpty)
        try receive(nil)
        XCTAssertNil(room.inviteURL)
        XCTAssertNil(room.activeGame)
        XCTAssertFalse(room.hasSeat)
        try receive(.tiles, id: "next", playing: ["grandpa"])
        XCTAssertEqual(room.openGame, .tiles)
        XCTAssertEqual(room.gamePlayers.count, 1)
        XCTAssertEqual(room.callers.count, 4)
        try receive(.tiles, id: "next", playing: ["grandpa", "may"], live: true)
        XCTAssertEqual(room.gamePlayers.map(\.id), ["grandpa", "may"])
        XCTAssertEqual(room.callers.count, 3)
        XCTAssertNil(room.openGame)
        XCTAssertNil(session.tableSnapshot)
        XCTAssertFalse(room.isPlaying(try tiles.view(for: "may")))
        try receive(.tiles, id: "next", playing: ["grandpa", "may"], live: true, view: tiles.view(for: "may"))
        XCTAssertNil(session.tableSnapshot)
        try receive(.pitch, id: "later", playing: ["grandpa"])
        XCTAssertEqual(room.openGame, .pitch)
        XCTAssertFalse(room.hasSeat)
    }

    func testVisitorCanStayOnTheCallWithoutReceivingTheNextHand() throws {
        let link = try InviteLinkParser.parse("https://example.com/join/example7")
        var door = DoorwayContext(invite: link, stage: .loadingInfo)
        XCTAssertFalse(door.joinsGame)
        door.invitation = GameInvitation(gameID: "first", game: .pitch)
        XCTAssertTrue(door.joinsGame)
        door.returningPlayer = true
        XCTAssertFalse(door.joinsGame)
        door.returningPlayer = false
        door.invitation = GameInvitation(gameID: "next", game: .tiles, full: true)
        XCTAssertFalse(door.joinsGame)
        door.invitation = GameInvitation(gameID: "next", game: .tiles, inProgress: true)
        XCTAssertFalse(door.joinsGame)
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
        let longest = snapshots.map { HouseSessionModel.soloAIDelay(for: $0, after: $0.pitchState()) }.max() ?? 0
        let deadline = ContinuousClock.now + .milliseconds(longest + 1_000)
        while ContinuousClock.now < deadline {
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
