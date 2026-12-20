import Foundation
import XCTest
@testable import FCHMobileCore

final class FCHMobileCoreTests: XCTestCase {

    // MARK: - PersonalPrefs

    func testPersonalPrefsDefaultSerializationAndPersistence() throws {
        let suiteName = "com.familycardhouse.tests.prefs.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = PersonalPrefsStore(defaults: defaults)
        XCTAssertEqual(store.load(), PersonalPrefs.default)

        let custom = PersonalPrefs(
            displayName: "  Table Guest \n",
            handedness: .left,
            cardSort: .suitThenRank,
            indexSize: .extraLarge,
            highContrast: true,
            videoLayout: .sideDock,
            autoJoinAudio: true,
            autoJoinCamera: false,
            preferLowBandwidth: true
        )
        store.save(custom)

        let reloaded = store.load()
        XCTAssertEqual(reloaded.displayName, "Table Guest")
        XCTAssertEqual(reloaded.handedness, .left)
        XCTAssertEqual(reloaded.cardSort, .suitThenRank)
        XCTAssertEqual(reloaded.indexSize, .extraLarge)
        XCTAssertTrue(reloaded.highContrast)
        XCTAssertEqual(reloaded.videoLayout, .sideDock)
        XCTAssertTrue(reloaded.autoJoinAudio)
        XCTAssertFalse(reloaded.autoJoinCamera)
        XCTAssertTrue(reloaded.preferLowBandwidth)

        let json = try reloaded.jsonString()
        XCTAssertTrue(json.contains("\"card_sort\":\"suit_then_rank\""))
        XCTAssertTrue(json.contains("\"index_size\":\"extra_large\""))
        XCTAssertTrue(json.contains("\"high_contrast\":true"))
        XCTAssertTrue(json.contains("\"video_layout\":\"side_dock\""))
        XCTAssertTrue(json.contains("\"auto_join_audio\":true"))
        XCTAssertTrue(json.contains("\"auto_join_camera\":false"))
        XCTAssertTrue(json.contains("\"handedness\":\"left\""))

        store.reset()
        XCTAssertEqual(store.load(), PersonalPrefs.default)
    }

    // MARK: - InviteLinkParser

    func testParsesUniversalLinkAndPreservesSeatFragment() throws {
        let parsed = try InviteLinkParser.parse("https://familycardhouse.com/join/sun_pitch_2026#seat=south")
        XCTAssertEqual(parsed.sourceKind, .universalLink)
        XCTAssertEqual(parsed.origin, HouseOrigin(scheme: "https", host: "familycardhouse.com", port: 443))
        XCTAssertEqual(parsed.housePath, "")
        XCTAssertEqual(parsed.inviteCode, "sun_pitch_2026")
        XCTAssertEqual(parsed.seatFragment, "seat=south")
        XCTAssertEqual(
            parsed.destinationURL.absoluteString,
            "https://familycardhouse.com/join/sun_pitch_2026#seat=south"
        )
    }

    func testParsesSubpathHouseUniversalLink() throws {
        let parsed = try InviteLinkParser.parse("https://familycardhouse.com/h/fch_sunday/join/abc12345")
        XCTAssertEqual(parsed.sourceKind, .universalLink)
        XCTAssertEqual(parsed.housePath, "/h/fch_sunday")
        XCTAssertEqual(parsed.inviteCode, "abc12345")
        XCTAssertEqual(
            parsed.destinationURL.absoluteString,
            "https://familycardhouse.com/h/fch_sunday/join/abc12345"
        )
    }

    func testParsesDirectHTTPSIPAndPort() throws {
        let parsed = try InviteLinkParser.parse("https://203.0.113.42:8443/join/direct_9988")
        XCTAssertEqual(parsed.sourceKind, .directHTTPS)
        XCTAssertEqual(parsed.origin, HouseOrigin(scheme: "https", host: "203.0.113.42", port: 8443))
        XCTAssertEqual(parsed.inviteCode, "direct_9988")
        XCTAssertEqual(parsed.destinationURL.absoluteString, "https://203.0.113.42:8443/join/direct_9988")
    }

    func testParsesLocalNetworkAndLoopbackHTTP() throws {
        let lan = try InviteLinkParser.parse("http://192.168.1.25:43100/join/lan_code_1")
        XCTAssertEqual(lan.sourceKind, .localNetworkHTTP)
        XCTAssertEqual(lan.origin.displayString, "http://192.168.1.25:43100")
        XCTAssertEqual(lan.inviteCode, "lan_code_1")

        let mdns = try InviteLinkParser.parse("http://livingroom.local:43100/join/mdns_code_2")
        XCTAssertEqual(mdns.sourceKind, .localNetworkHTTP)
        XCTAssertEqual(mdns.inviteCode, "mdns_code_2")

        let loopback = try InviteLinkParser.parse("http://127.0.0.1:49000/join/local_test")
        XCTAssertEqual(loopback.sourceKind, .loopbackHTTP)
    }

    func testParsesCustomSchemeJoinLinks() throws {
        let defaultHost = try InviteLinkParser.parse("familycardhouse://join?code=sunday_77#seat=west")
        XCTAssertEqual(defaultHost.sourceKind, .customScheme)
        XCTAssertEqual(defaultHost.origin.displayString, "https://familycardhouse.com")
        XCTAssertEqual(defaultHost.inviteCode, "sunday_77")
        XCTAssertEqual(defaultHost.seatFragment, "seat=west")

        let customHost = try InviteLinkParser.parse(
            "familycardhouse://join?host=https://198.51.100.12:8443&code=table_42"
        )
        XCTAssertEqual(customHost.origin, HouseOrigin(scheme: "https", host: "198.51.100.12", port: 8443))
        XCTAssertEqual(customHost.inviteCode, "table_42")

        let pathCode = try InviteLinkParser.parse("familycardhouse://join/direct_code_9")
        XCTAssertEqual(pathCode.inviteCode, "direct_code_9")
    }

    func testRejectsUntrustedSchemesPublicHTTPAndMalformedInvites() {
        XCTAssertThrowsError(try InviteLinkParser.parse("javascript:alert(1)")) { error in
            XCTAssertEqual(error as? InviteLinkError, .untrustedScheme("javascript"))
        }
        XCTAssertThrowsError(try InviteLinkParser.parse("file:///etc/passwd")) { error in
            XCTAssertEqual(error as? InviteLinkError, .untrustedScheme("file"))
        }
        XCTAssertThrowsError(try InviteLinkParser.parse("data:text/html,hi")) { error in
            XCTAssertEqual(error as? InviteLinkError, .untrustedScheme("data"))
        }
        XCTAssertThrowsError(try InviteLinkParser.parse("http://familycardhouse.com/join/abcd1234")) { error in
            XCTAssertEqual(error as? InviteLinkError, .insecurePublicHTTP("familycardhouse.com"))
        }
        XCTAssertThrowsError(try InviteLinkParser.parse("http://0.0.0.0:8080/join/abcd1234")) { error in
            XCTAssertEqual(error as? InviteLinkError, .insecurePublicHTTP("0.0.0.0"))
        }
        XCTAssertThrowsError(try InviteLinkParser.parse("https://user:pass@familycardhouse.com/join/abcd1234")) { error in
            XCTAssertEqual(error as? InviteLinkError, .embeddedCredentialsForbidden)
        }
        XCTAssertThrowsError(try InviteLinkParser.parse("https://familycardhouse.com/join/ab")) { error in
            XCTAssertEqual(error as? InviteLinkError, .invalidInviteCode)
        }
        XCTAssertThrowsError(try InviteLinkParser.parse("https://familycardhouse.com/not-a-join")) { error in
            XCTAssertEqual(error as? InviteLinkError, .missingInviteCode)
        }
        XCTAssertThrowsError(
            try InviteLinkParser.parse("familycardhouse://join?host=http://evil.example.com&code=abcd1234")
        ) { error in
            XCTAssertEqual(error as? InviteLinkError, .insecurePublicHTTP("evil.example.com"))
        }
    }

    // MARK: - OriginPolicy

    func testOriginPolicyStrictConfinement() throws {
        let allowed = HouseOrigin(scheme: "https", host: "familycardhouse.com", port: 443)

        XCTAssertEqual(
            OriginPolicy.decideNavigation(
                url: URL(string: "https://familycardhouse.com/table/pitch"),
                isMainFrame: true,
                allowedOrigin: allowed
            ),
            .allow
        )
        XCTAssertEqual(
            OriginPolicy.decideNavigation(
                url: URL(string: "about:blank"),
                isMainFrame: true,
                allowedOrigin: allowed
            ),
            .allow
        )

        // Different host, port, or scheme must be blocked.
        let badURLs = [
            "https://evil.example.com/join/abcd1234",
            "https://familycardhouse.com:8443/join/abcd1234",
            "http://familycardhouse.com/join/abcd1234",
            "https://sub.familycardhouse.com/join/abcd1234",
            "file:///tmp/index.html",
            "javascript:alert(1)",
        ]
        for raw in badURLs {
            let decision = OriginPolicy.decideNavigation(
                url: URL(string: raw),
                isMainFrame: true,
                allowedOrigin: allowed
            )
            if case .block = decision {
                // Expected
            } else {
                XCTFail("Expected navigation to \(raw) to be blocked, got \(decision)")
            }
        }

        // WKSecurityOrigin passes port == 0 for default HTTPS/HTTP ports.
        XCTAssertTrue(
            OriginPolicy.isTrustedScriptMessage(
                isMainFrame: true,
                scheme: "https",
                host: "familycardhouse.com",
                port: 0,
                allowedOrigin: allowed
            )
        )
        XCTAssertFalse(
            OriginPolicy.isTrustedScriptMessage(
                isMainFrame: false,
                scheme: "https",
                host: "familycardhouse.com",
                port: 0,
                allowedOrigin: allowed
            )
        )
        XCTAssertFalse(
            OriginPolicy.isTrustedScriptMessage(
                isMainFrame: true,
                scheme: "https",
                host: "evil.example.com",
                port: 0,
                allowedOrigin: allowed
            )
        )
    }

    // MARK: - HouseBookmark & Persistent DataStore IDs

    func testHouseBookmarkStoreDeduplicatesAndIsolatesDataStores() throws {
        let suiteName = "com.familycardhouse.tests.bookmarks.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = HouseBookmarkStore(defaults: defaults)
        let firstInvite = try InviteLinkParser.parse("https://familycardhouse.com/h/sunday/join/code_1111#seat=north")
        let secondInvite = try InviteLinkParser.parse("https://203.0.113.42:8443/join/code_2222")

        let b1 = store.recordVisit(from: firstInvite, name: "Sunday House", visitedAt: Date(timeIntervalSince1970: 100))
        let b2 = store.recordVisit(from: secondInvite, name: "Lake House", visitedAt: Date(timeIntervalSince1970: 200))

        XCTAssertNotEqual(b1.dataStoreIdentifier, b2.dataStoreIdentifier)
        XCTAssertEqual(b1.dataStoreIdentifier, b1.origin.persistentDataStoreIdentifier(housePath: b1.housePath))

        let loaded = store.load()
        XCTAssertEqual(loaded.map(\.id), [b2.id, b1.id])

        // Visiting the first house again updates recency without duplicating.
        let revisit = try InviteLinkParser.parse("https://familycardhouse.com/h/sunday/join/code_3333")
        let updated = store.recordVisit(from: revisit, visitedAt: Date(timeIntervalSince1970: 300))
        XCTAssertEqual(updated.name, "Sunday House")
        XCTAssertEqual(updated.seatFragment, "seat=north")
        XCTAssertEqual(store.load().count, 2)
        XCTAssertEqual(store.load().first?.id, b1.id)
    }

    func testNativePrefsInjectionEscapesScriptBreakouts() {
        let prefs = PersonalPrefs(displayName: "</script><img src=x>", handedness: .left)
        let origin = HouseOrigin(scheme: "https", host: "familycardhouse.com", port: 443)
        let js = NativePrefsInjection.bootstrapScript(prefs: prefs, allowedOrigin: origin)
        XCTAssertTrue(js.contains("window.__FCH_NATIVE_PREFS__"))
        XCTAssertFalse(js.contains("</script>"))
        XCTAssertTrue(js.contains("<\\/script>"))
    }

    // MARK: - Live Demo Link & Offline Practice Pitch

    func testParsesDemoHouseUniversalLinkWithFriendlyDefaultName() throws {
        let suiteName = "com.familycardhouse.tests.demo.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let parsed = try InviteLinkParser.parse("https://demo.familycardhouse.com/join/demo")
        XCTAssertEqual(parsed.sourceKind, .universalLink)
        XCTAssertEqual(parsed.origin.displayString, "https://demo.familycardhouse.com")
        XCTAssertEqual(parsed.inviteCode, "demo")

        let store = HouseBookmarkStore(defaults: defaults)
        let bookmark = store.recordVisit(from: parsed)
        XCTAssertEqual(bookmark.name, "Live Demo House")
    }

    func testOfflinePracticePitchWinningAndSplitBranches() throws {
        let start = PracticePitchState.initial
        XCTAssertEqual(start.phase, .trickOneChoice)
        XCTAssertEqual(start.tablePlays.count, 4)
        XCTAssertEqual(start.yourHand, [PracticePitchState.aceOfHearts, PracticePitchState.fourOfHearts])

        // Branch 1: Duck with 4♥ -> Grandpa's K♥ takes trick 1, then A♥ takes trick 2 (2-0 win)
        let afterDuck = try XCTUnwrap(start.playing(PracticePitchState.fourOfHearts))
        XCTAssertEqual(afterDuck.phase, .trickTwoAfterGrandpaWon)
        XCTAssertEqual(afterDuck.completedTricks.first?.winner, .grandpa)
        XCTAssertEqual(afterDuck.yourHand, [PracticePitchState.aceOfHearts])
        XCTAssertEqual(afterDuck.playedCard(for: .frank), PracticeCard(suit: .hearts, rank: 12))

        let wonBoth = try XCTUnwrap(afterDuck.playing(PracticePitchState.aceOfHearts))
        XCTAssertEqual(wonBoth.phase, .completeWonBoth)
        XCTAssertTrue(wonBoth.isFinished)
        XCTAssertTrue(wonBoth.partnershipWonBoth)
        XCTAssertEqual(wonBoth.completedTricks.map(\.winner), [.grandpa, .you])
        XCTAssertNil(wonBoth.playing(PracticePitchState.aceOfHearts))

        // Branch 2: Overtake with A♥ -> You win trick 1, lead 4♥, Frank's Q♥ takes trick 2 (1-1 split)
        let afterOvertake = try XCTUnwrap(start.playing(PracticePitchState.aceOfHearts))
        XCTAssertEqual(afterOvertake.phase, .trickTwoAfterYouWon)
        XCTAssertEqual(afterOvertake.completedTricks.first?.winner, .you)
        XCTAssertEqual(afterOvertake.tablePlays.count, 0)
        XCTAssertEqual(afterOvertake.yourHand, [PracticePitchState.fourOfHearts])

        let split = try XCTUnwrap(afterOvertake.playing(PracticePitchState.fourOfHearts))
        XCTAssertEqual(split.phase, .completeSplit)
        XCTAssertTrue(split.isFinished)
        XCTAssertFalse(split.partnershipWonBoth)
        XCTAssertEqual(split.completedTricks.map(\.winner), [.you, .frank])
    }

    func testPracticeCardOrderingFollowsHandednessAndCardSort() {
        let sample = PracticeCard.stylePreviewSample

        let trumpRight = PracticeCard.orderedHand(
            sample,
            prefs: PersonalPrefs(handedness: .right, cardSort: .trumpFirst),
            trump: .hearts
        )
        XCTAssertEqual(trumpRight.first, PracticeCard(suit: .hearts, rank: 14))
        XCTAssertEqual(trumpRight[1], PracticeCard(suit: .hearts, rank: 4))

        let trumpLeft = PracticeCard.orderedHand(
            sample,
            prefs: PersonalPrefs(handedness: .left, cardSort: .trumpFirst),
            trump: .hearts
        )
        XCTAssertEqual(trumpLeft, Array(trumpRight.reversed()))

        let byRank = PracticeCard.orderedHand(
            sample,
            prefs: PersonalPrefs(handedness: .right, cardSort: .rankThenSuit),
            trump: .hearts
        )
        XCTAssertEqual(byRank.map(\.rank), [14, 13, 11, 10, 4])

        let manualRight = PracticeCard.orderedHand(
            sample,
            prefs: PersonalPrefs(handedness: .right, cardSort: .manual),
            trump: .hearts
        )
        XCTAssertEqual(manualRight, sample)
    }

    // MARK: - Full 54-Card 13-Point Pitch Table Engine

    func testPitch17CardTrumpHierarchyIsStrictlyOrdered() {
        let trump: PlayingSuit = .hearts
        let expected: [PitchCard] = [
            .standard(suit: .hearts, rank: 14),
            .standard(suit: .hearts, rank: 13),
            .standard(suit: .hearts, rank: 12),
            .standard(suit: .hearts, rank: 11),
            .standard(suit: .diamonds, rank: 11), // Off-Jack
            .highJoker,
            .lowJoker,
            .standard(suit: .hearts, rank: 10),
            .standard(suit: .hearts, rank: 9),
            .standard(suit: .hearts, rank: 8),
            .standard(suit: .hearts, rank: 7),
            .standard(suit: .hearts, rank: 6),
            .standard(suit: .hearts, rank: 5),
            .standard(suit: .hearts, rank: 4),
            .standard(suit: .hearts, rank: 3),
            .standard(suit: .diamonds, rank: 3), // Off-Three
            .standard(suit: .hearts, rank: 2),
        ]
        let strengths = expected.compactMap { $0.trumpStrength(for: trump) }
        XCTAssertEqual(strengths, Array((1...17).reversed()))
        XCTAssertEqual(PitchCard.full54Deck.filter { $0.isTrump(for: trump) }.count, 17)
    }

    func testPitchOpeningDealPlaysAllSixTricksToThirteenPointSummary() throws {
        var state = PitchTableState.openingDeal
        XCTAssertEqual(state.turnSeat, .you)
        XCTAssertEqual(state.currentTrick.count, 3)
        XCTAssertEqual(state.yourHand.count, 6)

        var safety = 0
        while !state.isHandFinished && safety < 80 {
            safety += 1
            if state.currentTrick.count == 5 {
                state = state.collectCompletedTrick()
            } else if state.turnSeat == .you {
                let legal = state.legalCards(for: .you)
                XCTAssertFalse(legal.isEmpty)
                state = try XCTUnwrap(state.playing(legal[0]))
            } else {
                state = try XCTUnwrap(state.playBestAICard())
            }
        }
        XCTAssertTrue(state.isHandFinished)
        let summary = try XCTUnwrap(state.summary)
        XCTAssertEqual(state.ourTricksWon + state.theirTricksWon, 6)
        XCTAssertGreaterThanOrEqual(summary.ourRawPoints + summary.theirRawPoints, 10)
        XCTAssertLessThanOrEqual(summary.ourRawPoints + summary.theirRawPoints, 13)
    }

    func testRollingGreenPhysicsStaysInsideCircularFeltArena() {
        var wash = RollingGreenState.initial(count: 44, seed: 42)
        XCTAssertEqual(wash.cards.count, 44)
        XCTAssertEqual(wash.faceUpCount, 0)

        let touched = wash.applyPush(px: 0, py: 0, dx: 0.4, dy: -0.25)
        XCTAssertGreaterThan(touched, 0)
        for _ in 0..<60 {
            wash.step(dt: 1.0 / 60.0)
        }
        for card in wash.cards {
            XCTAssertLessThanOrEqual(hypot(card.x, card.y), RollingGreenState.arenaRadius + 0.001)
        }

        wash.toggleFlip(cardID: 0)
        XCTAssertEqual(wash.faceUpCount, 1)

        wash.quickWash(seed: 99)
        XCTAssertEqual(wash.faceUpCount, 0)
        XCTAssertEqual(wash.washCount, 1)

        wash.gatherIntoStack()
        for card in wash.cards {
            XCTAssertLessThan(hypot(card.x, card.y), 0.05)
        }
    }
}
