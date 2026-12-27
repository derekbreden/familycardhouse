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

    func testPlayerNameHardLimitAndTieredSizingContract() {
        XCTAssertEqual(PlayerName.inkWidth, 72)
        XCTAssertEqual(PlayerName.tier1Size, 16)
        XCTAssertEqual(PlayerName.tier2Size, 12)
        XCTAssertEqual(PlayerName.tiers.count, 2)
        XCTAssertEqual(PlayerName.tiers[0].fontSize, 16)
        XCTAssertEqual(PlayerName.tiers[1].fontSize, 12)
        XCTAssertEqual(PlayerName.tiers[1].scaleRatio, 0.75, accuracy: 0.0001)

        // Proportional width drives tiering (NOT character count):
        // 10 narrow chars ("Uncle Bill") stay Tier 1 (16pt), while 9 wider chars ("Uncle Bob") drop to Tier 2 (12pt).
        XCTAssertEqual(PlayerName.fontSize(for: ""), 16)
        XCTAssertEqual(PlayerName.fontSize(for: "May"), 16)
        XCTAssertEqual(PlayerName.fontSize(for: "Frank"), 16)
        XCTAssertEqual(PlayerName.fontSize(for: "Lillian"), 16)
        XCTAssertEqual(PlayerName.fontSize(for: "Grandpa"), 16)
        XCTAssertEqual(PlayerName.fontSize(for: "Uncle Bill"), 16)
        XCTAssertEqual(PlayerName.fontSize(for: "iiiiiiiiiiii"), 16)
        XCTAssertEqual(PlayerName.tier(for: "Uncle Bill").index, 0)

        XCTAssertEqual(PlayerName.fontSize(for: "GRANDPA"), 12)
        XCTAssertEqual(PlayerName.fontSize(for: "Uncle Bob"), 12)
        XCTAssertEqual(PlayerName.fontSize(for: "Christopher"), 12)
        XCTAssertEqual(PlayerName.fontSize(for: "Bredenstein"), 12)
        XCTAssertEqual(PlayerName.tier(for: "Uncle Bob").index, 1)

        // Christopher, Bredenstein, and 6 W's fit in 72pt @ 12pt; 7 W's hit the wall.
        XCTAssertTrue(PlayerName.fits("Christopher"))
        XCTAssertTrue(PlayerName.fits("Bredenstein"))
        XCTAssertEqual(PlayerName.sanitize("Christopher"), "Christopher")
        XCTAssertEqual(PlayerName.sanitize("Bredenstein"), "Bredenstein")
        XCTAssertTrue(PlayerName.fits("WWWWWW"))
        XCTAssertFalse(PlayerName.fits("WWWWWWW"))
        XCTAssertEqual(PlayerName.clampTyping("WWWWWWWW"), "WWWWWW")
        XCTAssertEqual(PlayerName.clampTyping("iiiiiiiiiiii"), "iiiiiiiiiiii")
        XCTAssertLessThan(PlayerName.clampTyping("WWWWWWWW").count, PlayerName.clampTyping("iiiiiiiiiiii").count)

        // Wide multi-word names clamp strictly by width (shorter than 16 chars).
        let clampedGrandma = PlayerName.clampTyping("Grandma Margaret")
        XCTAssertEqual(clampedGrandma, "Grandma M")
        XCTAssertLessThan(clampedGrandma.count, 16)
        XCTAssertTrue(PlayerName.fits(clampedGrandma))
        XCTAssertEqual(PlayerName.sanitize("  Grandma Margaret Rose  "), "Grandma M")

        // Live space normalization: preserve single mid-word/trailing space while rejecting leading/double spaces.
        XCTAssertEqual(PlayerName.clampTyping("   "), "")
        XCTAssertEqual(PlayerName.clampTyping("  Uncle"), "Uncle")
        XCTAssertEqual(PlayerName.clampTyping("Uncle "), "Uncle ")
        XCTAssertEqual(PlayerName.clampTyping("Uncle   Bob"), "Uncle Bob")
        XCTAssertEqual(PlayerName.clampTyping("Jo\nLee\t!"), "Jo Lee !")
        XCTAssertEqual(PlayerName.sanitize("  Uncle  Bob  "), "Uncle Bob")

        // Calibrated fallback em-width table tracks CoreText SF Pro Semibold within ~2.5% across canonical names.
        for sample in ["Grandpa", "GRANDPA", "Lillian", "Uncle Bill", "Uncle Bob", "Christopher", "Bredenstein", "WWWWWW", "iiiiiiiiiiii", "Grandma M"] {
            let ct16 = PlayerName.measureWidth(sample, fontSize: 16)
            let est16 = PlayerName.estimateProportionalWidth(sample, fontSize: 16)
            XCTAssertLessThanOrEqual(abs(est16 - ct16) / ct16, 0.025, "16pt fallback drift for '\(sample)'")
            let ct12 = PlayerName.measureWidth(sample, fontSize: 12)
            let est12 = PlayerName.estimateProportionalWidth(sample, fontSize: 12)
            XCTAssertLessThanOrEqual(abs(est12 - ct12) / ct12, 0.025, "12pt fallback drift for '\(sample)'")
        }

        // Display size floor guarantee everywhere: >= tier size (16pt Tier 1, 12pt Tier 2).
        for sample in ["May", "Grandpa", "Uncle Bill", "Uncle Bob", "Christopher", "Bredenstein", "Grandma M"] {
            let floor = PlayerName.fontSize(for: sample)
            for preferred in [9.5, 11.0, 12.0, 15.0, 16.0, 21.0] {
                let displayed = PlayerName.displayFontSize(for: sample, preferred: preferred)
                XCTAssertGreaterThanOrEqual(displayed, floor)
                let minRendered = displayed * PlayerName.minimumScaleFactor(for: sample, nominalSize: displayed)
                XCTAssertGreaterThanOrEqual(minRendered, floor - 0.0001)
            }
        }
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

    func testPrivateSeatLinkHasNoPublicInviteAndKeepsCredentialsOutOfBookmarks() throws {
        let suite = "com.familycardhouse.tests.privateSeat.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = HouseBookmarkStore(defaults: defaults)
        let token = String(repeating: "ab", count: 16)
        let privateLink = try InviteLinkParser.parse("http://192.168.1.10:43941/#seat=\(token)")
        XCTAssertEqual(privateLink.privateSeatToken, token)
        XCTAssertTrue(privateLink.inviteCode.isEmpty)
        let bookmark = store.recordVisit(from: privateLink)
        XCTAssertNil(bookmark.lastInviteCode)
        XCTAssertNil(bookmark.seatFragment)
        XCTAssertEqual(store.load().first?.entryURL?.absoluteString, "http://192.168.1.10:43941/")
        XCTAssertThrowsError(try InviteLinkParser.parse("http://192.168.1.10:43941/#seat=short"))
        XCTAssertThrowsError(try InviteLinkParser.parse("http://example.org/#seat=\(token)"))
        let relay = try InviteLinkParser.parse("https://relay.example.org/join/house_10?invite=keep_this")
        XCTAssertEqual(relay.inviteCode, "keep_this")
    }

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

    func testGuestAndHostCanKeepDifferentSpellingsOnTheSameVisit() throws {
        let suite = "com.familycardhouse.tests.spelling.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = try InviteLinkParser.parse("https://familycardhouse.com/h/sunday/join/code_1111#seat=north")
        let next = try InviteLinkParser.parse("https://familycardhouse.com/h/sunday/join/code_2222")
        let names = ["Family Card House", "Family Cardhouse"]
        for (host, guest) in zip(names, names.reversed()) {
            let store = HouseBookmarkStore(defaults: defaults)
            let original = store.recordVisit(from: first, name: host)
            XCTAssertEqual(original.savedName, host)
            store.rename(id: original.id, to: guest)
            let reopened = HouseBookmarkStore(defaults: defaults)
            let returned = reopened.recordVisit(from: next, name: host)
            XCTAssertEqual(returned.name, host)
            XCTAssertEqual(returned.savedName, guest)
            XCTAssertEqual(returned.id, original.id)
            XCTAssertEqual(returned.seatFragment, "seat=north")
            XCTAssertEqual(returned.lastInviteCode, "code_2222")
            XCTAssertEqual(reopened.load(), [returned])

            // An update from the live table and a visit with no name must also keep the label.
            reopened.updateHouseName(id: original.id, to: "Sunday Pitch")
            let again = reopened.recordVisit(from: next)
            XCTAssertEqual(again.name, "Sunday Pitch")
            XCTAssertEqual(again.savedName, guest)
            // Saving the same spelling is not consent to follow future changes.
            reopened.updateHouseName(id: again.id, to: guest)
            reopened.rename(id: again.id, to: guest)
            reopened.updateHouseName(id: again.id, to: host)
            XCTAssertEqual(reopened.load().first?.savedName, guest)
            reopened.rename(id: again.id, to: nil)
            XCTAssertEqual(reopened.load().first?.savedName, host)
            reopened.remove(id: again.id)
        }
    }

    func testOneNameBookmarkSurvivesTheFirstHostReportAfterUpgrade() throws {
        let suite = "com.familycardhouse.tests.upgrade.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = HouseBookmarkStore(defaults: defaults)
        let spaced = "Family Card House", joined = "Family Cardhouse"
        for (path, old, host) in [("/h/sunday", joined, spaced), ("", spaced, joined), ("", joined, joined),
                                  ("/h/sunday", "House sunday", spaced)] {
            let id = "https://familycardhouse.com\(path)"
            let visit = try InviteLinkParser.parse("\(id)/join/code_2222")
            // Original on-disk shape. There was no field for who supplied the name.
            let legacy: [String: Any] = [
                "id": id, "name": old, "housePath": path, "lastVisitedAt": 10,
                "seatFragment": "seat=north", "lastInviteCode": "code_1111",
                "origin": ["scheme": "https", "host": "familycardhouse.com", "port": 443]
            ]
            defaults.set(try JSONSerialization.data(withJSONObject: [legacy]), forKey: HouseBookmarkStore.defaultKey)
            let first = store.recordVisit(from: visit)
            XCTAssertNil(first.reportedHouseName)
            XCTAssertEqual(first.savedName, old)
            store.updateHouseName(id: id, to: host)
            let returned = HouseBookmarkStore(defaults: defaults).recordVisit(from: visit, name: host)
            XCTAssertEqual(returned.reportedHouseName, host)
            XCTAssertEqual(returned.savedName, old == "House sunday" ? host : old)
            XCTAssertEqual(returned.seatFragment, "seat=north")
            XCTAssertEqual(returned.lastInviteCode, "code_2222")
            store.updateHouseName(id: id, to: "Pitch")
            XCTAssertEqual(store.load().first?.savedName, old == "House sunday" ? "Pitch" : old)
            store.rename(id: id, to: nil)
            XCTAssertEqual(store.load().first?.savedName, "Pitch")
        }
    }

    // MARK: - Live Demo Link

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

    // MARK: - Rust FFI Bridge, Catalog, JSONValue & WireCard

    func testRustCatalogDefaultRulesAndWireCardConversion() throws {
        let catalog = try RustGameSession.listGames()
        XCTAssertEqual(catalog.count, 6)
        let kinds = Set(catalog.map(\.kind))
        XCTAssertEqual(kinds, Set(GameKind.allCases))

        for kind in GameKind.allCases {
            let rules = try RustGameSession.defaultRules(for: kind)
            XCTAssertNotNil(rules.objectValue, "Expected default rules object for \(kind.rawValue)")
        }

        // Lossless JSONValue round-trip (strictly distinguishing Bool vs Int vs Double).
        let sample: JSONValue = [
            "flag_t": true,
            "flag_f": false,
            "zero": 0,
            "one": 1,
            "neg": -42,
            "pi": 3.14,
            "text": "hello",
            "empty": nil,
            "arr": [1, "two", true, nil],
        ]
        let encoded = try sample.jsonData()
        let decoded = try JSONValue.parse(encoded)
        XCTAssertEqual(decoded, sample)
        XCTAssertEqual(decoded["flag_t"]?.boolValue, true)
        XCTAssertEqual(decoded["zero"]?.intValue, 0)
        XCTAssertNil(decoded["zero"]?.boolValue)
        XCTAssertEqual(decoded["pi"]?.doubleValue, 3.14)

        // WireCard -> PitchCard conversion for standard cards & both Jokers.
        let aceHearts = WireCard(id: 1, deckIndex: 0, face: .standard(suit: .hearts, rank: .ace))
        XCTAssertEqual(aceHearts.toPitchCard(), .standard(suit: .hearts, rank: 14))
        XCTAssertEqual(aceHearts.shortLabel, "A♥")

        let hiJoker = WireCard(id: 53, deckIndex: 0, face: .joker(.high))
        XCTAssertEqual(hiJoker.toPitchCard(), .highJoker)
        XCTAssertEqual(hiJoker.shortLabel, "Hi★")

        let loJoker = WireCard(id: 54, deckIndex: 0, face: .joker(.low))
        XCTAssertEqual(loJoker.toPitchCard(), .lowJoker)
        XCTAssertEqual(loJoker.shortLabel, "Lo☆")
    }

    func testJSONValueAndRustSessionPreserveHighBitUInt64Seeds() throws {
        let boundary = UInt64(Int64.max) + 1
        let sampleHigh: UInt64 = 17_769_355_587_524_155_123
        let maxSeed = UInt64.max

        let payload: JSONValue = [
            "min_i64": .int(Int64.min),
            "max_i64": .from(UInt64(Int64.max)),
            "boundary": .from(boundary),
            "high": .from(sampleHigh),
            "max_u64": .from(maxSeed),
        ]

        let jsonText = try payload.jsonString(sortedKeys: true)
        XCTAssertTrue(jsonText.contains("\"boundary\":9223372036854775808"), jsonText)
        XCTAssertTrue(jsonText.contains("\"high\":17769355587524155123"), jsonText)
        XCTAssertTrue(jsonText.contains("\"max_u64\":18446744073709551615"), jsonText)
        XCTAssertFalse(jsonText.contains("e+"), "High UInt64 must serialize as exact JSON integer, got: \(jsonText)")

        let decoded = try JSONValue.parse(jsonText)
        XCTAssertEqual(decoded, payload)
        XCTAssertEqual(decoded["boundary"]?.uint64Value, boundary)
        XCTAssertEqual(decoded["high"]?.uint64Value, sampleHigh)
        XCTAssertEqual(decoded["max_u64"]?.uint64Value, maxSeed)
        XCTAssertNil(decoded["boundary"]?.intValue)
        XCTAssertNil(decoded["boundary"]?.uint32Value)
        XCTAssertEqual(decoded["max_i64"]?.uint64Value, UInt64(Int64.max))

        // .int and .uint agree on equality, hashing, and accessors for overlapping values.
        let int42 = JSONValue.int(42)
        let uint42 = JSONValue.uint(42)
        XCTAssertEqual(int42, uint42)
        XCTAssertEqual(Set([int42, uint42]).count, 1)
        XCTAssertEqual(uint42.intValue, 42)
        XCTAssertEqual(uint42.uint32Value, 42)
        XCTAssertEqual(uint42.uint64Value, 42)
        XCTAssertEqual(uint42.doubleValue, 42.0)
        XCTAssertNotEqual(JSONValue.int(1), JSONValue.double(1.0))
        XCTAssertNotEqual(JSONValue.uint(1), JSONValue.double(1.0))
        XCTAssertNotEqual(JSONValue.int(-1), JSONValue.uint(1))

        // Every game engine accepts high-bit UInt64 seeds across the Rust FFI boundary.
        let seatRosters: [(GameKind, [String])] = [
            (.pitch, ["You", "Grandpa", "May", "Frank", "Jo"]),
            (.rollingGreen, ["You", "Grandpa", "May", "Frank"]),
            (.nerts, ["You", "May"]),
            (.cribbage, ["You", "Grandpa"]),
            (.bridge, ["You", "Grandpa", "May", "Frank"]),
            (.tiles, ["You", "Grandpa"]),
        ]
        for (kind, seats) in seatRosters {
            for seed in [boundary, sampleHigh, maxSeed] {
                let session = try RustGameSession(kind: kind, seatIDs: seats, seed: seed)
                XCTAssertEqual(session.initialViews.count, seats.count, "\(kind) failed for seed \(seed)")
            }
        }

        // Adjacent 64-bit seeds that collapse to the same IEEE 754 Double remain distinct across FFI.
        let seats = ["You", "Grandpa", "May", "Frank", "Jo"]
        let seedA: UInt64 = 17_769_355_587_524_155_122
        let seedB: UInt64 = 17_769_355_587_524_155_123
        XCTAssertEqual(Double(seedA), Double(seedB), "Precondition: both seeds round to the same Double")
        let pitchA1 = try RustGameSession(kind: .pitch, seatIDs: seats, seed: seedA)
        let pitchA2 = try RustGameSession(kind: .pitch, seatIDs: seats, seed: seedA)
        let pitchB = try RustGameSession(kind: .pitch, seatIDs: seats, seed: seedB)
        XCTAssertEqual(pitchA1.initialViews["You"], pitchA2.initialViews["You"])
        XCTAssertNotEqual(pitchA1.initialViews["You"], pitchB.initialViews["You"])
    }

    // MARK: - 1. Pitch Full Hand via RustGameSession + SoloGameBot

    func testRustPitchFullHandWithSoloGameBotAcrossSeeds() throws {
        let seats = ["You", "Grandpa", "May", "Frank", "Jo"]
        for seed in [UInt64(42), UInt64(1337), UInt64(9001)] {
            let session = try RustGameSession(kind: .pitch, seatIDs: seats, seed: seed)
            var seenPhases = Set<String>()
            var reachedSummary = false

            for step in 0..<120 {
                let spec = try session.view(for: nil)
                let specPitch = try XCTUnwrap(spec.pitchState())
                XCTAssertTrue(specPitch.yourHand.isEmpty, "Spectator must never see private hands")
                seenPhases.insert(spec.phase)

                if spec.phase == "hand_summary" {
                    XCTAssertNotNil(specPitch.lastLedger, "Hand summary must include authoritative ledger")
                    let nextSeat = spec.activeSeats.first ?? seats[0]
                    let nextView = try session.view(for: nextSeat)
                    let action = try XCTUnwrap(SoloGameBot.chooseAction(for: nextSeat, kind: .pitch, seatView: nextView))
                    XCTAssertEqual(action["action"]?.stringValue, "next_hand")
                    _ = try session.applyAction(seatID: nextSeat, action: action)
                    reachedSummary = true
                    break
                }

                let activeSeat = try XCTUnwrap(spec.activeSeats.first, "Expected active seat at step \(step)")
                let seatView = try session.view(for: activeSeat)
                XCTAssertNotNil(seatView.pitchState(), "PitchSeatState must decode in phase \(seatView.phase)")
                let action = try XCTUnwrap(
                    SoloGameBot.chooseAction(for: activeSeat, kind: .pitch, seatView: seatView),
                    "Bot returned nil in Pitch phase \(seatView.phase) for \(activeSeat)"
                )
                _ = try session.applyAction(seatID: activeSeat, action: action)
            }

            XCTAssertTrue(reachedSummary, "Pitch seed \(seed) should complete a full hand through hand_summary")
            XCTAssertFalse(seenPhases.contains("cut"), "Cut ritual is retired by default")
            XCTAssertTrue(seenPhases.contains("auction"))
            XCTAssertTrue(seenPhases.contains("choose_trump_and_partner"))
            XCTAssertTrue(seenPhases.contains("play"))
            let finalSpec = try XCTUnwrap(try session.view(for: nil).pitchState())
            XCTAssertTrue(finalSpec.rules.firstJokerHigh)
            XCTAssertFalse(finalSpec.rules.lowToCaptor)
            XCTAssertTrue(finalSpec.rules.mustBidToWin)
            XCTAssertTrue(finalSpec.rules.autoDiscard)
        }

        // 4-player Pitch kitty look-through & pass-back through Rust FFI + SoloGameBot
        let fourSeats = ["North", "East", "South", "West"]
        let session4 = try RustGameSession(kind: .pitch, seatIDs: fourSeats, seed: 19)
        var sawKitty = false
        var reachedSummary4 = false
        for _ in 0..<160 {
            let spec = try session4.view(for: nil)
            if spec.phase == "kitty" { sawKitty = true }
            if spec.phase == "hand_summary" {
                let st = try XCTUnwrap(spec.pitchState())
                XCTAssertFalse(st.exchangeLog.isEmpty)
                reachedSummary4 = true
                break
            }
            let actor = try XCTUnwrap(spec.activeSeats.first)
            let seatView = try session4.view(for: actor)
            let action = try XCTUnwrap(SoloGameBot.chooseAction(for: actor, kind: .pitch, seatView: seatView))
            _ = try session4.applyAction(seatID: actor, action: action)
        }
        XCTAssertTrue(reachedSummary4, "4-player Pitch should complete cleanly through kitty and scoring")
        XCTAssertTrue(sawKitty, "4-player Pitch should exercise the kitty phase")
    }

    // MARK: - 2. Rolling Green Shuffle via RustGameSession + SoloGameBot

    func testRustRollingGreenWashDealAndPlayLifecycle() throws {
        // 1. Client-side validation & scoring mirror Rust 1:1 (Ace-low only, wilds, Queens x2, Kings x3).
        XCTAssertEqual(RollingGreenValidation.roundName(for: 3), "Threes")
        XCTAssertEqual(RollingGreenValidation.roundName(for: 12), "Queens")
        XCTAssertEqual(RollingGreenValidation.roundName(for: 13), "Kings")

        let aceLowRun = [
            WireCard(id: 1, face: .standard(suit: .spades, rank: .ace)),
            WireCard(id: 2, face: .standard(suit: .spades, rank: .two)),
            WireCard(id: 3, face: .standard(suit: .spades, rank: .three)),
        ]
        XCTAssertEqual(RollingGreenValidation.validateGroup(cards: aceLowRun, roundRank: 7)?.kind, .run)

        let aceHighRun = [
            WireCard(id: 4, face: .standard(suit: .spades, rank: .queen)),
            WireCard(id: 5, face: .standard(suit: .spades, rank: .king)),
            WireCard(id: 6, face: .standard(suit: .spades, rank: .ace)),
        ]
        XCTAssertNil(RollingGreenValidation.validateGroup(cards: aceHighRun, roundRank: 7))
        XCTAssertTrue(RollingGreenValidation.isAceHighAttempt(cards: aceHighRun, roundRank: 7))

        let wildRun = [
            WireCard(id: 7, face: .standard(suit: .diamonds, rank: .six)),
            WireCard(id: 8, face: .standard(suit: .spades, rank: .five)),
            WireCard(id: 9, face: .standard(suit: .spades, rank: .four)),
        ]
        let validatedWildRun = try XCTUnwrap(RollingGreenValidation.validateGroup(cards: wildRun, roundRank: 6))
        XCTAssertEqual(validatedWildRun.kind, .run)
        XCTAssertEqual(validatedWildRun.orderedCards.map(\.id), [9, 8, 7])

        let fiveQueens = [
            WireCard(id: 10, face: .standard(suit: .hearts, rank: .queen)),
            WireCard(id: 11, face: .standard(suit: .clubs, rank: .queen)),
            WireCard(id: 12, face: .standard(suit: .diamonds, rank: .queen)),
            WireCard(id: 13, face: .standard(suit: .spades, rank: .queen)),
            WireCard(id: 14, face: .standard(suit: .diamonds, rank: .queen)),
        ]
        XCTAssertEqual(RollingGreenValidation.validateGroup(cards: fiveQueens, roundRank: 5)?.kind, .set)

        let qAndJoker = [
            WireCard(id: 20, face: .standard(suit: .clubs, rank: .queen)),
            WireCard(id: 21, face: .joker(.low)),
        ]
        XCTAssertEqual(RollingGreenValidation.handPenalty(qAndJoker, roundRank: 12), 200)
        XCTAssertEqual(RollingGreenValidation.handPenalty(qAndJoker, roundRank: 13), 180)
        XCTAssertEqual(
            RollingGreenValidation.handPenalty([WireCard(id: 22, face: .standard(suit: .spades, rank: .king))], roundRank: 13),
            150
        )
        XCTAssertEqual(
            RollingGreenValidation.cardPenalty(WireCard(id: 23, face: .standard(suit: .hearts, rank: .ace)), roundRank: 7),
            1
        )

        // 2. Wash -> Polar push -> Deal -> Specific ring card draw -> Discard -> Bot turns -> Summary -> Next wash.
        let seats = ["You", "Grandpa", "May", "Frank"]
        let session = try RustGameSession(kind: .rollingGreen, seatIDs: seats, seed: 77)
        let washView = try session.view(for: "You")
        let washState = try XCTUnwrap(washView.rollingGreenState())
        XCTAssertEqual(washView.phase, "wash")
        XCTAssertEqual(washState.roundRank, 3)
        XCTAssertEqual(washState.roundName, "Threes")
        XCTAssertEqual(washState.multiplier, 1)
        XCTAssertEqual(washState.rules.deckCount, 4)
        XCTAssertTrue(washState.rules.includeJokers)
        XCTAssertFalse(washState.rules.drawOnKnock)
        XCTAssertEqual(washState.circle.count, 216)

        let pushed = try session.applyAction(
            seatID: "You",
            action: ["action": "push_wash", "angle": 0.4, "delta_angle": 0.35, "delta_radius": 0.1, "radius": 0.62]
        )
        let pushedState = try XCTUnwrap(pushed.view.rollingGreenState())
        XCTAssertGreaterThan(pushedState.washEnergy, 0)
        XCTAssertEqual(pushedState.lastAction?.kind, "wash")

        let dealt = try session.applyAction(seatID: "You", action: ["action": "start_deal"])
        XCTAssertEqual(dealt.view.phase, "play")
        let playState = try XCTUnwrap(dealt.view.rollingGreenState())
        XCTAssertEqual(playState.yourHand.count, 3)
        XCTAssertEqual(playState.turnSeat, "You")
        XCTAssertEqual(playState.turnStage, "open")
        XCTAssertNotNil(playState.discardTop)
        XCTAssertEqual(playState.circleCount, 216 - 12 - 1)
        XCTAssertTrue(playState.players.allSatisfy { $0.handBacks.count == 3 })

        // Draw a specific physical ring card and verify drawn_card_id matches.
        let chosenID = try XCTUnwrap(playState.circle.dropFirst(10).first?.id)
        let afterDraw = try session.applyAction(
            seatID: "You",
            action: ["action": "draw_from_circle", "card_id": .from(chosenID)]
        )
        let drawState = try XCTUnwrap(afterDraw.view.rollingGreenState())
        XCTAssertEqual(drawState.drawnCardID, chosenID)
        XCTAssertTrue(drawState.yourHand.contains(where: { $0.id == chosenID }))
        XCTAssertEqual(drawState.turnStage, "discard")
        XCTAssertFalse(drawState.legal.layDown, "Ordinary turns do not allow laying down after drawing")
        XCTAssertTrue(drawState.legal.discard)

        let discardID = try XCTUnwrap(drawState.yourHand.first?.id)
        let afterDiscard = try session.applyAction(
            seatID: "You",
            action: ["action": "discard", "card_id": .from(discardID)]
        )
        XCTAssertEqual(afterDiscard.view.rollingGreenState()?.turnSeat, "Grandpa")

        // Step active bots cleanly through several actions without illegal moves.
        for _ in 0..<12 {
            let probe = try session.view(for: nil)
            if probe.phase != "play" { break }
            guard let actor = probe.activeSeats.first else { break }
            let view = try session.view(for: actor)
            XCTAssertNotNil(view.rollingGreenState())
            let action = try XCTUnwrap(SoloGameBot.chooseAction(for: actor, kind: .rollingGreen, seatView: view))
            _ = try session.applyAction(seatID: actor, action: action)
        }

        // End round -> round_summary -> next_wash (Fours).
        if try session.view(for: "You").phase == "play" {
            let ended = try session.applyAction(seatID: "You", action: ["action": "end_round"])
            XCTAssertEqual(ended.view.phase, "round_summary")
        }
        let summaryView = try session.view(for: "You")
        let summaryState = try XCTUnwrap(summaryView.rollingGreenState())
        XCTAssertEqual(summaryState.lastRoundSummary?.roundRank, 3)
        XCTAssertEqual(summaryState.lastRoundSummary?.roundName, "Threes")
        XCTAssertEqual(summaryState.revealedHands?.count, seats.count)

        let nextAction = try XCTUnwrap(
            SoloGameBot.chooseAction(for: "Grandpa", kind: .rollingGreen, seatView: try session.view(for: "Grandpa"))
        )
        XCTAssertEqual(nextAction["action"]?.stringValue, "next_wash")
        let backToWash = try session.applyAction(seatID: "Grandpa", action: nextAction)
        XCTAssertEqual(backToWash.view.phase, "wash")
        let foursState = try XCTUnwrap(backToWash.view.rollingGreenState())
        XCTAssertEqual(foursState.roundRank, 4)
        XCTAssertEqual(foursState.roundName, "Fours")
        XCTAssertEqual(foursState.circle.count, 216)

        // 3. Full 11-round progression (Threes -> Kings) finishes with lowest cumulative score winning.
        let fullGame = try RustGameSession(kind: .rollingGreen, seatIDs: seats, seed: 2026)
        for rank in 3...13 {
            let dealOut = try fullGame.applyAction(seatID: "You", action: ["action": "start_deal"])
            XCTAssertEqual(dealOut.view.rollingGreenState()?.roundRank, rank)
            XCTAssertEqual(dealOut.view.rollingGreenState()?.yourHand.count, rank)
            let endOut = try fullGame.applyAction(seatID: "You", action: ["action": "end_round"])
            XCTAssertEqual(endOut.view.phase, "round_summary")
            if rank < 13 {
                XCTAssertFalse(endOut.view.finished)
                _ = try fullGame.applyAction(seatID: "You", action: ["action": "next_wash"])
            } else {
                XCTAssertTrue(endOut.view.finished)
                let minTotal = try XCTUnwrap(endOut.view.scores.values.min())
                XCTAssertGreaterThanOrEqual(minTotal, 0)
            }
        }
    }

    // MARK: - 3. Nerts Real-Time Multi-Seat Play + Stuck Agreement

    func testRustNertsMultiSeatBotAndStuckAgreement() throws {
        let seats = ["You", "May", "Frank", "Jo"]
        let session = try RustGameSession(kind: .nerts, seatIDs: seats, seed: 1234)
        var actionsApplied = 0
        var foundationBuilt = false

        for step in 0..<60 {
            let actor = seats[step % seats.count]
            let view = try session.view(for: actor)
            let state = try XCTUnwrap(view.nertsState())
            if !state.foundations.isEmpty {
                foundationBuilt = true
            }
            if view.finished { break }
            let action = try XCTUnwrap(SoloGameBot.chooseAction(for: actor, kind: .nerts, seatView: view))
            _ = try session.applyAction(seatID: actor, action: action)
            actionsApplied += 1
        }
        XCTAssertGreaterThanOrEqual(actionsApplied, 40)
        XCTAssertTrue(foundationBuilt, "Nerts bots should play Aces and build shared foundations")

        // Verify when human votes stuck, bots without foundation plays cooperate via vote_stuck.
        let fresh = try RustGameSession(kind: .nerts, seatIDs: ["You", "May"], seed: 99)
        _ = try fresh.applyAction(seatID: "You", action: ["action": "vote_stuck"])
        let mayView = try fresh.view(for: "May")
        let mayState = try XCTUnwrap(mayView.nertsState())
        let mayAction = try XCTUnwrap(SoloGameBot.chooseAction(for: "May", kind: .nerts, seatView: mayView))
        if mayState.legal.foundationPlays.isEmpty {
            XCTAssertEqual(mayAction["action"]?.stringValue, "vote_stuck")
        }
        _ = try fresh.applyAction(seatID: "May", action: mayAction)
    }

    // MARK: - 4. Cribbage Full Hand (Verified Auto & Count Aloud)

    func testRustCribbageFullHandVerifiedAutoAndCountAloud() throws {
        for scoringMode in ["verified_auto", "count_aloud"] {
            let rules: JSONValue = [
                "target_score": 121,
                "scoring_mode": .string(scoringMode),
                "enable_skunk_tracking": true,
            ]
            let session = try RustGameSession(kind: .cribbage, seatIDs: ["You", "Grandpa"], rules: rules)
            var seenPhases = Set<String>()
            var completedHand = false

            for step in 0..<120 {
                let probe = try session.view(for: "You")
                seenPhases.insert(probe.phase)
                if probe.finished || probe.phase == "hand_summary" {
                    let state = try XCTUnwrap(probe.cribbageState())
                    XCTAssertEqual(state.scoredShows.count, 3, "2-player Cribbage should score 2 hands + 1 crib")
                    for entry in state.scoredShows {
                        XCTAssertGreaterThanOrEqual(entry.score.total, 0)
                    }
                    if !probe.finished {
                        let nextAction = try XCTUnwrap(SoloGameBot.chooseAction(for: "You", kind: .cribbage, seatView: probe))
                        XCTAssertEqual(nextAction["action"]?.stringValue, "next_hand")
                        _ = try session.applyAction(seatID: "You", action: nextAction)
                    }
                    completedHand = true
                    break
                }

                let activeSeat = try XCTUnwrap(probe.activeSeats.first, "Expected active seat at step \(step)")
                let seatView = try session.view(for: activeSeat)
                XCTAssertNotNil(seatView.cribbageState())
                let action = try XCTUnwrap(
                    SoloGameBot.chooseAction(for: activeSeat, kind: .cribbage, seatView: seatView),
                    "Bot returned nil in Cribbage (\(scoringMode)) phase \(seatView.phase)"
                )
                _ = try session.applyAction(seatID: activeSeat, action: action)
            }

            XCTAssertTrue(completedHand, "Cribbage (\(scoringMode)) should complete a full hand")
            XCTAssertTrue(seenPhases.contains("cut_for_dealer"))
            XCTAssertTrue(seenPhases.contains("discard_to_crib"))
            XCTAssertTrue(seenPhases.contains("cut_starter"))
            XCTAssertTrue(seenPhases.contains("pegging"))
            XCTAssertTrue(seenPhases.contains("show"))
        }
    }

    // MARK: - 5. Bridge Full Deal + Dummy Ownership Semantics

    func testRustBridgeFullDealAndDeclarerControlsDummy() throws {
        let seats = ["North", "East", "South", "West"]
        let session = try RustGameSession(kind: .bridge, seatIDs: seats, seed: 55)

        // Force South to win a 1♠ contract so South is Declarer and North is Dummy.
        let initial = try session.view(for: "South")
        var current = initial
        var southBid = false
        while current.phase == "auction" {
            let active = try XCTUnwrap(current.activeSeats.first)
            let action: JSONValue
            if active == "South" && !southBid {
                action = ["action": "bid", "level": 1, "strain": "spades"]
                southBid = true
            } else {
                action = ["action": "pass"]
            }
            current = try session.applyAction(seatID: active, action: action).view
        }

        XCTAssertEqual(current.phase, "play")
        let afterAuction = try XCTUnwrap(try session.view(for: "South").bridgeState())
        XCTAssertEqual(afterAuction.contract?.declarer, "South")
        XCTAssertEqual(afterAuction.contract?.dummy, "North")
        XCTAssertFalse(afterAuction.dummyExposed)

        var southPlayedFromDummy = false
        var dummyWasExposed = false

        for _ in 0..<60 {
            let southView = try session.view(for: "South")
            let southState = try XCTUnwrap(southView.bridgeState())
            if southState.dummyExposed {
                dummyWasExposed = true
                XCTAssertNotNil(southState.dummyHand)
            }
            if southView.phase == "hand_summary" {
                XCTAssertNotNil(southState.lastBreakdown)
                XCTAssertEqual(southState.tricksWon.ns + southState.tricksWon.ew, 13)
                break
            }

            let controller = try XCTUnwrap(southView.activeSeats.first)
            // Dummy (North) must NEVER be an active seat during play when South is Declarer!
            XCTAssertNotEqual(controller, "North", "Declarer (South), not Dummy (North), must control Dummy's plays")

            let ctrlView = try session.view(for: controller)
            let ctrlState = try XCTUnwrap(ctrlView.bridgeState())
            if controller == "South" && ctrlState.legal.playFromSeat == "North" {
                southPlayedFromDummy = true
            }
            let action = try XCTUnwrap(SoloGameBot.chooseAction(for: controller, kind: .bridge, seatView: ctrlView))
            _ = try session.applyAction(seatID: controller, action: action)
        }

        XCTAssertTrue(dummyWasExposed, "Dummy hand must be exposed after opening lead")
        XCTAssertTrue(southPlayedFromDummy, "South (Declarer) must play North's (Dummy's) cards")

        // Also test fully autonomous AI Bridge auction + play from fresh seed.
        let autoSession = try RustGameSession(kind: .bridge, seatIDs: seats, seed: 2026)
        for _ in 0..<80 {
            let probe = try autoSession.view(for: "South")
            if probe.phase == "hand_summary" { break }
            let active = try XCTUnwrap(probe.activeSeats.first)
            let view = try autoSession.view(for: active)
            let action = try XCTUnwrap(SoloGameBot.chooseAction(for: active, kind: .bridge, seatView: view))
            _ = try autoSession.applyAction(seatID: active, action: action)
        }
        let autoEnd = try autoSession.view(for: "South")
        XCTAssertEqual(autoEnd.phase, "hand_summary")
    }

    // MARK: - 6. Tiles Valid ENABLE1 Word Play & Manual Auto-Accept

    func testRustTilesBotPlaysValidEnglishWordsAndAutoAcceptsManualMode() throws {
        let session = try RustGameSession(kind: .tiles, seatIDs: ["You", "Grandpa"])
        let initialView = try session.view(for: "You")
        let initialState = try XCTUnwrap(initialView.tilesState())
        XCTAssertGreaterThan(initialState.dictionaryWordCount, 170_000)
        XCTAssertEqual(initialState.myRack.count, 7)

        var wordsPlayed = 0
        var totalScoreEarned = 0

        for _ in 0..<10 {
            let probe = try session.view(for: "You")
            if probe.finished { break }
            let active = try XCTUnwrap(probe.activeSeats.first)
            let seatView = try session.view(for: active)
            let action = try XCTUnwrap(SoloGameBot.chooseAction(for: active, kind: .tiles, seatView: seatView))
            let outcome = try session.applyAction(seatID: active, action: action)
            let updatedState = try XCTUnwrap(outcome.view.tilesState())
            if action["action"]?.stringValue == "play_tiles" {
                wordsPlayed += 1
                // Every word the bot plays must pass authoritative ENABLE1 auto-challenge!
                XCTAssertEqual(
                    updatedState.lastChallengeLookup?.outcome,
                    "valid_play",
                    "Bot played a word rejected by ENABLE1: \(String(describing: updatedState.lastChallengeLookup))"
                )
            }
            totalScoreEarned = outcome.view.scores.values.reduce(0, +)
        }

        XCTAssertGreaterThanOrEqual(wordsPlayed, 2, "Tiles AI should play real valid English words on the board")
        XCTAssertGreaterThan(totalScoreEarned, 0, "Tiles AI moves must earn real board points")

        // Manual challenge mode: verify bot auto-accepts valid human word!
        let manualRules: JSONValue = [
            "auto_challenge_all_words": false,
            "free_challenges": true,
        ]
        let manual = try RustGameSession(kind: .tiles, seatIDs: ["You", "Grandpa"], rules: manualRules)
        let humanView = try manual.view(for: "You")
        if let validHumanPlay = SoloGameBot.chooseAction(for: "You", kind: .tiles, seatView: humanView),
           validHumanPlay["action"]?.stringValue == "play_tiles"
        {
            let afterHuman = try manual.applyAction(seatID: "You", action: validHumanPlay)
            XCTAssertEqual(afterHuman.view.phase, "pending_challenge")
            let grandpaView = try manual.view(for: "Grandpa")
            let grandpaResponse = try XCTUnwrap(SoloGameBot.chooseAction(for: "Grandpa", kind: .tiles, seatView: grandpaView))
            XCTAssertEqual(grandpaResponse["action"]?.stringValue, "accept")
            let afterAccept = try manual.applyAction(seatID: "Grandpa", action: grandpaResponse)
            XCTAssertEqual(afterAccept.view.phase, "playing")
        }
    }

    // MARK: - Unified SoloTableSession Driver

    @MainActor
    func testSoloTableSessionInitializesAndDrivesAllSixGames() throws {
        for kind in GameKind.allCases {
            let session = try SoloTableSession(kind: kind, humanName: "Derek", seed: 42)
            XCTAssertEqual(session.kind, kind)
            XCTAssertEqual(session.view.kind, kind)
            XCTAssertNil(session.lastError)

            if kind.isRealtime {
                XCTAssertTrue(session.stepRealtimeAITick(seatIndexHint: 0))
            } else {
                _ = session.stepAIUntilHumanTurn(maxSteps: 20)
                // After stepping AI turns, either human is active, summary is paused, or game finished.
                XCTAssertTrue(session.isHumanTurn || session.isSummaryPhase || session.view.finished)
            }
            try session.reset(seed: 43)
            XCTAssertNil(session.lastError)
        }
    }

    // MARK: - Keychain / InMemory Token Store & LiveHouseClient Protocol

    func testTokenStoreAndLiveHouseURLBuilders() throws {
        let store = InMemoryTokenStore()
        let originA = HouseOrigin(scheme: "https", host: "sunday.familycardhouse.com", port: 443)
        let originB = HouseOrigin(scheme: "http", host: "192.168.1.25", port: 43100)

        try store.saveToken("tok_a", for: originA)
        try store.saveToken("tok_b", for: originB, housePath: "/h/lake")
        XCTAssertEqual(store.token(for: originA), "tok_a")
        XCTAssertEqual(store.token(for: originB, housePath: "/h/lake"), "tok_b")
        XCTAssertNil(store.token(for: originB, housePath: ""))

        try store.deleteToken(for: originA)
        XCTAssertNil(store.token(for: originA))

        XCTAssertEqual(
            LiveHouseClient.webSocketURL(origin: originA, token: "abc123")?.absoluteString,
            "wss://sunday.familycardhouse.com/ws?token=abc123"
        )
        XCTAssertEqual(
            LiveHouseClient.webSocketURL(origin: originB, housePath: "/h/lake", token: "xyz")?.absoluteString,
            "ws://192.168.1.25:43100/h/lake/ws?token=xyz"
        )
    }

    func testLiveHouseClientHTTPFlowAndStatusFallback() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubHouseURLProtocol.self]
        let session = URLSession(configuration: config)
        let tokenStore = InMemoryTokenStore()
        let client = LiveHouseClient(session: session, tokenStore: tokenStore)
        let origin = HouseOrigin(scheme: "http", host: "127.0.0.1", port: 43100)

        // /api/status returns 404 -> probeStatus transparently falls back to /status!
        let status = try await client.probeStatus(origin: origin)
        XCTAssertTrue(status.online)
        XCTAssertEqual(status.houseName, "Sunday Table")
        XCTAssertEqual(status.activeGame, .pitch)
        XCTAssertEqual(status.seatedNames, ["Grandpa", "May"])

        let invite = try await client.fetchInviteInfo(origin: origin, code: "sunday2026")
        XCTAssertEqual(invite.houseName, "Sunday Table")
        XCTAssertTrue(invite.usable)
        XCTAssertFalse(invite.requireHostAdmission)

        let outcome = try await client.joinHouse(origin: origin, code: "sunday2026", guestName: "Derek", playing: true)
        guard case .seated(let creds) = outcome else {
            return XCTFail("Expected immediate seating")
        }
        XCTAssertEqual(creds.sessionToken, "seat_tok_999")
        XCTAssertEqual(client.savedToken(for: origin), "seat_tok_999")

        let house = try await client.fetchHouse(origin: origin, token: creds.sessionToken)
        XCTAssertEqual(house.houseName, "Sunday Table")
        XCTAssertEqual(house.yourSeatID, "seat_derek")
        XCTAssertEqual(house.onlineSeatIDs, ["seat_grandpa", "seat_derek"])

        let started = try await client.startGame(origin: origin, token: creds.sessionToken, gameID: "first",
                                                 game: .cribbage, seatIDs: house.onlineSeatIDs)
        XCTAssertEqual(started?.kind, .cribbage)
        XCTAssertEqual(started?.phase, "cut_for_dealer")
    }

    func testLiveWebSocketProtocolEncodingAndDecoding() throws {
        // Outgoing ClientMessage encoding matches crates/fch-core/src/protocol.rs exactly.
        let encoder = JSONEncoder()
        let actionMsg = LiveClientMessage.gameAction(
            gameID: "first",
            actionID: "act_1",
            expectedVersion: 7,
            action: ["action": "bid", "amount": 6]
        )
        let actionJSON = try JSONValue.parse(try encoder.encode(actionMsg))
        XCTAssertEqual(actionJSON["game_id"]?.stringValue, "first")
        XCTAssertEqual(actionJSON["type"]?.stringValue, "game_action")
        XCTAssertEqual(actionJSON["action_id"]?.stringValue, "act_1")
        XCTAssertEqual(actionJSON["expected_version"]?.intValue, 7)
        XCTAssertEqual(actionJSON["action"]?["amount"]?.intValue, 6)

        let mediaMsg = LiveClientMessage.updateMediaState(audioEnabled: true, videoEnabled: false, inExternalCall: false)
        let mediaJSON = try JSONValue.parse(try encoder.encode(mediaMsg))
        XCTAssertEqual(mediaJSON["type"]?.stringValue, "update_media_state")
        XCTAssertEqual(mediaJSON["audio_enabled"]?.boolValue, true)
        XCTAssertEqual(mediaJSON["video_enabled"]?.boolValue, false)

        // Incoming ServerMessage decoding (including flat serde-tagged `game_view`!).
        let decoder = JSONDecoder()

        let presenceRaw = #"{"type":"peer_presence","online_seat_ids":["seat_a","seat_b"]}"#
        let presence = try decoder.decode(LiveServerMessage.self, from: Data(presenceRaw.utf8))
        XCTAssertEqual(presence, .peerPresence(onlineSeatIDs: ["seat_a", "seat_b"]))

        let rejectedRaw = #"{"type":"action_rejected","code":"illegal_move","message":"Must follow suit"}"#
        let rejected = try decoder.decode(LiveServerMessage.self, from: Data(rejectedRaw.utf8))
        XCTAssertEqual(rejected, .actionRejected(code: "illegal_move", message: "Must follow suit"))

        let chatRaw = #"{"type":"chat_note","from_seat":"seat_a","from_name":"Grandpa","text":"Good bid!","ts":1700000000}"#
        let chat = try decoder.decode(LiveServerMessage.self, from: Data(chatRaw.utf8))
        if case .chatNote(let note) = chat {
            XCTAssertEqual(note.fromName, "Grandpa")
            XCTAssertEqual(note.text, "Good bid!")
        } else {
            XCTFail("Expected chatNote")
        }

        let sigRaw = #"{"type":"signal","from_seat":"seat_b","payload":{"signal":"offer","sdp":"v=0..."}}"#
        let sig = try decoder.decode(LiveServerMessage.self, from: Data(sigRaw.utf8))
        XCTAssertEqual(sig, .signal(fromSeat: "seat_b", payload: .offer(sdp: "v=0...")))

        // Build a real Rust SeatView, inject `"type": "game_view"`, and verify LiveServerMessage decodes it!
        let rustSession = try RustGameSession(kind: .pitch, seatIDs: ["a", "b", "c", "d", "e"], seed: 11)
        let realView = try rustSession.view(for: "a")
        var flatView = try JSONValue.encode(realView)
        flatView["type"] = "game_view"
        let decodedGameView = try decoder.decode(LiveServerMessage.self, from: try flatView.jsonData())
        XCTAssertEqual(decodedGameView, .gameView(realView))
    }

    // MARK: - Game-Authentic Card Hand Ordering (Phase 2 Triad Invariants)

    func testPitch17CardTrumpOrderAndRulesetModes() {
        let cards: [WireCard] = [
            WireCard(id: 1, face: .standard(suit: .hearts, rank: .two)),
            WireCard(id: 2, face: .standard(suit: .diamonds, rank: .three)), // Off-Three (hearts)
            WireCard(id: 3, face: .standard(suit: .hearts, rank: .three)),
            WireCard(id: 4, face: .standard(suit: .hearts, rank: .ten)),
            WireCard(id: 5, face: .joker(.low)),
            WireCard(id: 6, face: .joker(.high)),
            WireCard(id: 7, face: .standard(suit: .diamonds, rank: .jack)),  // Off-Jack (hearts)
            WireCard(id: 8, face: .standard(suit: .hearts, rank: .jack)),
            WireCard(id: 9, face: .standard(suit: .hearts, rank: .ace)),
            WireCard(id: 10, face: .standard(suit: .clubs, rank: .king)),
            WireCard(id: 11, face: .standard(suit: .spades, rank: .ace)),
            WireCard(id: 12, face: .standard(suit: .diamonds, rank: .queen)),
        ]

        // 13-point mode (first_joker_high = true): both Jokers share rank 11 between Off-J and 10♥
        let ordered13 = CardHandOrdering.orderPitchHand(cards, trump: .hearts, pointsMode: "thirteen")
        XCTAssertEqual(
            ordered13.map(\.card.shortLabel),
            ["A♥", "J♥", "J♦", "Lo☆", "Hi★", "10♥", "3♥", "3♦", "2♥", "A♠", "Q♦", "K♣"]
        )
        XCTAssertEqual(
            CardHandOrdering.pitchTrumpStrength(cards[4], trump: .hearts, pointsMode: "thirteen"),
            CardHandOrdering.pitchTrumpStrength(cards[5], trump: .hearts, pointsMode: "thirteen")
        )
        XCTAssertEqual(ordered13[2].pitchRole, .offJack(effectiveTrump: .hearts))
        XCTAssertEqual(ordered13[6].pitchRole, .onThree(effectiveTrump: .hearts))
        XCTAssertEqual(ordered13[7].pitchRole, .offThree(effectiveTrump: .hearts))
        XCTAssertEqual(ordered13[9].gapBefore, .trumpToOffSuit)
        XCTAssertEqual(ordered13[10].gapBefore, .suitBoundary)
        XCTAssertEqual(ordered13[11].gapBefore, .suitBoundary)

        // 10-point mode: Off-Three (3♦) is NOT trump (drops into diamonds off-suit)
        let ordered10 = CardHandOrdering.orderPitchHand(cards, trump: .hearts, pointsMode: "ten")
        let trumpLabels10 = ordered10.filter { $0.pitchRole.isTrump }.map(\.card.shortLabel)
        XCTAssertEqual(trumpLabels10, ["A♥", "J♥", "J♦", "Lo☆", "Hi★", "10♥", "3♥", "2♥"])

        // 3-point mode: Neither Off-Jack, Off-Three, nor Jokers are trump
        let ordered3 = CardHandOrdering.orderPitchHand(cards, trump: .hearts, pointsMode: "three")
        let trumpLabels3 = ordered3.filter { $0.pitchRole.isTrump }.map(\.card.shortLabel)
        XCTAssertEqual(trumpLabels3, ["A♥", "J♥", "10♥", "3♥", "2♥"])

        // Pre-trump auction: Jokers leftmost + trumpToOffSuit gap + void-aware alternating suits
        let preTrump = CardHandOrdering.orderPitchHand(cards, trump: nil, pointsMode: "thirteen")
        XCTAssertEqual(Array(preTrump.prefix(2)).map(\.card.shortLabel), ["Hi★", "Lo☆"])
        XCTAssertEqual(preTrump[2].gapBefore, .trumpToOffSuit)
    }

    func testBridgeVoidAwareAlternationAndDummyColumns() {
        // Void in Clubs: Spades, Hearts, Diamonds -> MUST alternate R-B-R (Hearts, Spades, Diamonds) so red suits don't touch!
        let voidClubs = CardHandOrdering.alternatingSuitOrder(presentSuits: [.spades, .hearts, .diamonds])
        XCTAssertEqual(voidClubs, [.hearts, .spades, .diamonds])

        // Void in Hearts: Spades, Clubs, Diamonds -> MUST alternate B-R-B (Spades, Diamonds, Clubs)
        let voidHearts = CardHandOrdering.alternatingSuitOrder(presentSuits: [.spades, .clubs, .diamonds])
        XCTAssertEqual(voidHearts, [.spades, .diamonds, .clubs])

        // Play with Hearts trump: Hearts leftmost, then alternating starting black (Spades, Diamonds, Clubs)
        let heartsTrump = CardHandOrdering.alternatingSuitOrder(
            presentSuits: [.spades, .hearts, .clubs, .diamonds],
            leadingSuit: .hearts
        )
        XCTAssertEqual(heartsTrump, [.hearts, .spades, .diamonds, .clubs])

        let dummyCards: [WireCard] = [
            WireCard(id: 1, face: .standard(suit: .clubs, rank: .king)),
            WireCard(id: 2, face: .standard(suit: .hearts, rank: .ten)),
            WireCard(id: 3, face: .standard(suit: .hearts, rank: .ace)),
            WireCard(id: 4, face: .standard(suit: .spades, rank: .queen)),
            WireCard(id: 5, face: .standard(suit: .diamonds, rank: .jack)),
        ]
        let columns = CardHandOrdering.bridgeDummyColumns(dummyCards, trump: .hearts)
        XCTAssertEqual(columns.map(\.suit), [.hearts, .spades, .diamonds, .clubs])
        XCTAssertEqual(columns[0].cards.map(\.shortLabel), ["A♥", "10♥"])
        XCTAssertTrue(columns[0].isTrump)
    }

    func testCribbageAceLowAndRollingGreenSortModes() {
        let cribCards: [WireCard] = [
            WireCard(id: 1, face: .standard(suit: .hearts, rank: .king)),
            WireCard(id: 2, face: .standard(suit: .clubs, rank: .five)),
            WireCard(id: 3, face: .standard(suit: .spades, rank: .ace)),
            WireCard(id: 4, face: .standard(suit: .diamonds, rank: .five)),
            WireCard(id: 5, face: .standard(suit: .hearts, rank: .two)),
            WireCard(id: 6, face: .standard(suit: .spades, rank: .ten)),
        ]
        let cribOrdered = CardHandOrdering.orderCribbageHand(cribCards)
        XCTAssertEqual(cribOrdered.map(\.card.shortLabel), ["A♠", "2♥", "5♣", "5♦", "10♠", "K♥"])

        let rgBySuit = CardHandOrdering.orderRollingGreenHand(cribCards, mode: .bySuit)
        XCTAssertEqual(rgBySuit.map(\.card.shortLabel), ["A♠", "10♠", "2♥", "K♥", "5♣", "5♦"])
        XCTAssertEqual(rgBySuit[2].gapBefore, .suitBoundary)

        let rgByRank = CardHandOrdering.orderRollingGreenHand(cribCards, mode: .byRank)
        XCTAssertEqual(rgByRank.map(\.card.shortLabel), ["A♠", "2♥", "5♣", "5♦", "10♠", "K♥"])
    }

    func testPitchPointProtectionAndTenSeedTrumpOnlyInvariants() throws {
        // 2s and Aces of trump are point cards (enforced last resort), while 9/8/4/K/Q are 0-pt trumps.
        let aceClubs = WireCard(id: 1, face: .standard(suit: .clubs, rank: .ace))
        let twoClubs = WireCard(id: 2, face: .standard(suit: .clubs, rank: .two))
        let threeClubs = WireCard(id: 3, face: .standard(suit: .clubs, rank: .three))
        let offThreeSpades = WireCard(id: 4, face: .standard(suit: .spades, rank: .three))
        let nineClubs = WireCard(id: 5, face: .standard(suit: .clubs, rank: .nine))
        let aceDiamonds = WireCard(id: 6, face: .standard(suit: .diamonds, rank: .ace))

        XCTAssertEqual(CardHandOrdering.pitchPointValue(aceClubs, trump: .clubs, pointsMode: "thirteen"), 1)
        XCTAssertEqual(CardHandOrdering.pitchPointValue(twoClubs, trump: .clubs, pointsMode: "thirteen"), 1)
        XCTAssertEqual(CardHandOrdering.pitchPointValue(threeClubs, trump: .clubs, pointsMode: "thirteen"), 3)
        XCTAssertEqual(CardHandOrdering.pitchPointValue(offThreeSpades, trump: .clubs, pointsMode: "thirteen"), 3)
        XCTAssertEqual(CardHandOrdering.pitchPointValue(nineClubs, trump: .clubs, pointsMode: "thirteen"), 0)
        XCTAssertEqual(CardHandOrdering.pitchPointValue(aceDiamonds, trump: .clubs, pointsMode: "thirteen"), 0)
        XCTAssertTrue(CardHandOrdering.isPitchPointCard(twoClubs, trump: .clubs, pointsMode: "thirteen"))
        XCTAssertFalse(CardHandOrdering.isPitchPointCard(nineClubs, trump: .clubs, pointsMode: "thirteen"))

        // 10 seeds of 5-handed Pitch through Rust FFI + SoloGameBot:
        // every card legal to play MUST be trump (no wrong trump ever played!), and every hand scores cleanly.
        let seats = ["You", "Grandpa", "May", "Frank", "Jo"]
        for seed in UInt64(1)...UInt64(10) {
            let session = try RustGameSession(kind: .pitch, seatIDs: seats, seed: seed)
            var reachedSummary = false
            for _ in 0..<140 {
                let spec = try session.view(for: nil)
                if spec.phase == "hand_summary" {
                    reachedSummary = true
                    break
                }
                let actor = try XCTUnwrap(spec.activeSeats.first)
                let view = try session.view(for: actor)
                let state = try XCTUnwrap(view.pitchState())
                XCTAssertTrue(state.rules.effectiveTrumpOnly)

                if view.phase == "play", let trump = state.trump {
                    XCTAssertEqual(state.handCounts[actor], state.yourHand.count)
                    let hasTrump = state.yourHand.contains {
                        CardHandOrdering.pitchTrumpStrength($0, trump: trump, pointsMode: state.rules.pointsMode) != nil
                    }
                    XCTAssertEqual(state.legal.canAnnounceOut, !hasTrump)
                    XCTAssertEqual(state.legal.playableCardIDs.isEmpty, !hasTrump)
                    for cardID in state.legal.playableCardIDs {
                        let card = try XCTUnwrap(state.yourHand.first(where: { $0.id == cardID }))
                        XCTAssertNotNil(
                            CardHandOrdering.pitchTrumpStrength(card, trump: trump, pointsMode: state.rules.pointsMode),
                            "Seed \(seed): wrong trump card \(card.shortLabel) was legal in play!"
                        )
                    }
                }
                let action = try XCTUnwrap(SoloGameBot.chooseAction(for: actor, kind: .pitch, seatView: view))
                _ = try session.applyAction(seatID: actor, action: action)
            }
            XCTAssertTrue(reachedSummary, "Seed \(seed) failed to complete trump-only hand")
            let summary = try XCTUnwrap(session.view(for: nil).pitchState())
            let ledger = try XCTUnwrap(summary.lastLedger)
            XCTAssertEqual(ledger.biddingTeamPoints + ledger.defendingTeamPoints, ledger.totalAwardedPoints)
            let played = summary.completedTricks.flatMap(\.plays).map(\.card)
            let laid = summary.laidHands.flatMap(\.cards)
            let physical = Set((played + laid).map(\.id))
            let awarded = ledger.awards.filter { $0.wonBy != nil }.compactMap { $0.card?.id }
            XCTAssertTrue(Set(awarded).isSubset(of: physical))
            XCTAssertEqual(Set(awarded).count, awarded.count)
        }
    }

    // MARK: - Tiles Family-Safe Rust Bot Filter, Blank Exchange & Living Table Persistence

    func testRustTilesFamilySafeFilterAndDictionaryChecker() throws {
        // Verify Rust's family-safe filter blocks slurs/profanity while allowing clean table words.
        let blockedSamples = [
            "gook", "spic", "wogs", "yids", "shit", "fuck", "cunt", "twat", "slut", "porn",
            "wank", "rape", "cock", "piss", "shat", "spaz", "tits", "turd", "semen", "sperm",
        ]
        for blocked in blockedSamples {
            XCTAssertFalse(RustGameSession.isFamilySafeBotWord(blocked), "Rust filter must block '\(blocked)'")
            XCTAssertFalse(SoloGameBot.isFamilySafeBotWord(blocked), "Facade must block '\(blocked)'")
        }

        let allowedSamples = ["QI", "ZA", "APPLE", "PITCH", "TABLE", "HOUSE", "FAMILY", "CARDS", "TILES"]
        for allowed in allowedSamples {
            XCTAssertTrue(RustGameSession.isFamilySafeBotWord(allowed), "Rust filter must allow '\(allowed)'")
            XCTAssertTrue(SoloGameBot.isFamilySafeBotWord(allowed), "Facade must allow '\(allowed)'")
            XCTAssertTrue(TilesDictionaryChecker.shared.isValid(allowed), "ENABLE1 must validate '\(allowed)'")
        }
        XCTAssertFalse(TilesDictionaryChecker.shared.isValid("ZZZZQ"))
    }

    func testTilesBotExchangeNeverPrioritizesBlanksOverLetterTiles() throws {
        // Empty 15x15 board + rack with a 0-pt blank plus C/V tiles (no 2-letter ENABLE1 words use C or V,
        // forcing chooseTilesAction into the exchange branch).
        let emptyRow: [JSONValue] = (0..<15).map { col in
            ["row": 0, "col": .from(col), "bonus": "none", "tile": .null]
        }
        let boardRows: [JSONValue] = (0..<15).map { row in
            .array((0..<15).map { col in
                ["row": .from(row), "col": .from(col), "bonus": (row == 7 && col == 7) ? "start" : "none", "tile": .null]
            })
        }
        _ = emptyRow

        let stateJSON: JSONValue = [
            "rules": [
                "auto_challenge_all_words": true,
                "free_challenges": true,
                "extra_high_value_tiles": 0,
                "extra_q": 0,
                "extra_z": 0,
                "extra_x": 0,
                "allow_custom_house_words": [],
                "rack_size": 7,
                "bingo_bonus": 50,
            ],
            "seats": ["You", "Grandpa"],
            "current_turn": "Grandpa",
            "move_number": 0,
            "bag_count": 80,
            "consecutive_passes": 0,
            "board": .array(boardRows),
            "rack_counts": ["You": 7, "Grandpa": 5],
            "my_rack": [
                ["id": 1, "letter": .null, "points": 0],
                ["id": 2, "letter": "C", "points": 3],
                ["id": 3, "letter": "C", "points": 3],
                ["id": 4, "letter": "C", "points": 3],
                ["id": 5, "letter": "C", "points": 3],
            ],
            "pending_challenge": .null,
            "last_challenge_lookup": .null,
            "challenge_history": [],
            "last_dictionary_check": .null,
            "endgame_adjustments": [],
            "score_history": [],
            "dictionary_word_count": 172835,
        ]
        let legalJSON: JSONValue = [
            "actions": ["play_tiles", "exchange", "pass"],
            "can_play_tiles": true,
            "can_exchange": true,
            "can_pass": true,
            "can_challenge": false,
            "can_accept": false,
            "can_lookup_word": true,
        ]
        let snapshot = SeatViewSnapshot(
            kind: .tiles,
            version: 1,
            seat: "Grandpa",
            phase: "playing",
            activeSeats: ["Grandpa"],
            finished: false,
            scores: ["You": 0, "Grandpa": 0],
            state: stateJSON,
            legalActions: legalJSON,
            summary: "Grandpa's turn."
        )

        let action = try XCTUnwrap(SoloGameBot.chooseAction(for: "Grandpa", kind: .tiles, seatView: snapshot))
        XCTAssertEqual(action["action"]?.stringValue, "exchange")
        let swappedIDs = (action["tile_ids"]?.arrayValue ?? []).compactMap(\.intValue)
        XCTAssertFalse(swappedIDs.isEmpty)
        XCTAssertFalse(swappedIDs.contains(1), "Tiles AI must never prioritize 0-pt blank tile (id 1) for exchange: \(swappedIDs)")
    }

    func testLivingTablePersistenceResidueAndNertsBotStuckRecovery() throws {
        // 1. Rolling Green Shuffle: persistent deck_index across 4 decks + last_wash_push residue.
        let rgSession = try RustGameSession(kind: .rollingGreen, seatIDs: ["You", "Grandpa", "May", "Frank"], seed: 17)
        let rgInitial = try XCTUnwrap(try rgSession.view(for: "You").rollingGreenState())
        let deckIndices = Set(rgInitial.circle.map(\.deckIndex))
        XCTAssertEqual(deckIndices, Set([0, 1, 2, 3]), "Rolling Green circle must expose persistent deck_index across all 4 decks")

        let rgAfterPush = try rgSession.applyAction(
            seatID: "You",
            action: ["action": "push_wash", "x": 0.1, "y": -0.1, "dx": 0.2, "dy": 0.15]
        )
        let rgPushedState = try XCTUnwrap(rgAfterPush.view.rollingGreenState())
        XCTAssertEqual(rgPushedState.lastWashPush?.seatID, "You")

        // 2. Nerts: last_foundation_play arrival residue + Rust bot votes stuck instead of infinite flip_stock.
        let nertsSession = try RustGameSession(kind: .nerts, seatIDs: ["You", "May", "Frank", "Jo"], seed: 29)
        var sawFoundationResidue = false
        for step in 0..<120 {
            let probe = try nertsSession.view(for: "You")
            if probe.finished || probe.phase != "playing" { break }
            let actor = nertsSession.seatIDs[step % nertsSession.seatIDs.count]
            if let action = try nertsSession.chooseBotAction(for: actor) {
                let out = try nertsSession.applyAction(seatID: actor, action: action)
                if let st = out.view.nertsState(), st.lastFoundationPlay != nil {
                    sawFoundationResidue = true
                    break
                }
            }
        }
        XCTAssertTrue(sawFoundationResidue, "Nerts must emit and decode last_foundation_play when a foundation card lands")

        // Verify deadlocked Nerts bot votes stuck via Rust handle BotMemory after cycling stock/waste.
        let stuckSession = try RustGameSession(kind: .nerts, seatIDs: ["You", "May"], seed: 29)
        var votedStuck = false
        for _ in 0..<120 {
            let probe = try stuckSession.view(for: "May")
            if probe.finished || probe.phase != "playing" { break }
            guard let action = try stuckSession.chooseBotAction(for: "May") else { break }
            if action["action"]?.stringValue == "vote_stuck" {
                votedStuck = true
                break
            }
            _ = try stuckSession.applyAction(seatID: "May", action: action)
        }
        XCTAssertTrue(votedStuck, "Deadlocked Nerts bot must initiate vote_stuck after cycling stock/waste")
        stuckSession.resetBotMemory()

        // 3. Cribbage: last_pegging_sequence & his_heels_event residue decoding from Rust engine.
        let cribSession = try RustGameSession(kind: .cribbage, seatIDs: ["You", "Grandpa"], seed: 7)
        var sawPeggingResidue = false
        for _ in 0..<120 {
            let spec = try cribSession.view(for: nil)
            if spec.finished || spec.phase == "show" || spec.phase == "hand_summary" { break }
            guard let actor = spec.activeSeats.first else { break }
            let view = try cribSession.view(for: actor)
            if let st = view.cribbageState(), let seq = st.lastPeggingSequence, !seq.plays.isEmpty {
                sawPeggingResidue = true
                break
            }
            guard let action = SoloGameBot.chooseAction(for: actor, kind: .cribbage, seatView: view) else { break }
            let out = try cribSession.applyAction(seatID: actor, action: action)
            if let st = out.view.cribbageState(), let seq = st.lastPeggingSequence, !seq.plays.isEmpty {
                sawPeggingResidue = true
                break
            }
        }
        XCTAssertTrue(sawPeggingResidue, "Cribbage must emit and decode last_pegging_sequence on Go/31/Last Card")

        // Decode his_heels_event wire shape explicitly.
        let heelsJSON: JSONValue = [
            "dealer": "Grandpa",
            "starter": ["id": 11, "deck_index": 0, "face": ["kind": "standard", "suit": "hearts", "rank": "jack"]],
            "points": 2,
        ]
        let decodedHeels = try heelsJSON.decode(CribbageHisHeelsEventWire.self)
        XCTAssertEqual(decodedHeels.dealer, "Grandpa")
        XCTAssertEqual(decodedHeels.points, 2)
        XCTAssertEqual(decodedHeels.starter.rank, .jack)
    }

    func testSuitTextPresentationSymbolsAndDisplayShortLabelsPreserveLegacySymbols() {
        XCTAssertEqual(PlayingSuit.hearts.symbol, "♥")
        XCTAssertEqual(PlayingSuit.hearts.textPresentationSymbol, "♥\u{FE0E}")
        XCTAssertEqual(PlayingSuit.diamonds.textPresentationSymbol, "♦\u{FE0E}")
        XCTAssertEqual(PlayingSuit.clubs.textPresentationSymbol, "♣\u{FE0E}")
        XCTAssertEqual(PlayingSuit.spades.textPresentationSymbol, "♠\u{FE0E}")

        XCTAssertEqual(BridgeStrainWire.hearts.symbol, "♥")
        XCTAssertEqual(BridgeStrainWire.hearts.textPresentationSymbol, "♥\u{FE0E}")
        XCTAssertEqual(BridgeStrainWire.notrump.symbol, "NT")
        XCTAssertEqual(BridgeStrainWire.notrump.textPresentationSymbol, "NT")

        let pitchCard = PitchCard.standard(suit: .hearts, rank: 11)
        XCTAssertEqual(pitchCard.shortLabel, "J♥")
        XCTAssertEqual(pitchCard.displayShortLabel, "J♥\u{FE0E}")

        let wireCard = WireCard(id: 1, face: .standard(suit: .spades, rank: .ten))
        XCTAssertEqual(wireCard.shortLabel, "10♠")
        XCTAssertEqual(wireCard.displayShortLabel, "10♠\u{FE0E}")

        let normalized = PlayingSuit.applyingTextPresentation(to: "A♠ 2♠\u{FE0E} 3♥\u{FE0F} NT")
        XCTAssertEqual(normalized, "A♠\u{FE0E} 2♠\u{FE0E} 3♥\u{FE0E} NT")
        XCTAssertEqual(PlayingSuit.applyingTextPresentation(to: normalized), normalized)
    }

    func testParsesClaimedHouseDoorwaysAndRejectsApexWithoutInvite() throws {
        let bareHost = try InviteLinkParser.parse("miller.familycardhouse.com")
        XCTAssertTrue(bareHost.isHouseDoorway)
        XCTAssertEqual(bareHost.inviteCode, "")
        XCTAssertEqual(bareHost.origin, HouseOrigin(scheme: "https", host: "miller.familycardhouse.com", port: 443))
        XCTAssertEqual(bareHost.housePath, "")
        XCTAssertEqual(bareHost.destinationURL.absoluteString, "https://miller.familycardhouse.com/")

        let httpsDoor = try InviteLinkParser.parse("https://miller.familycardhouse.com/")
        XCTAssertTrue(httpsDoor.isHouseDoorway)
        XCTAssertEqual(httpsDoor.origin.host, "miller.familycardhouse.com")

        let managedSubpath = try InviteLinkParser.parse("https://relay.familycardhouse.com/v1/managed/house_abc123")
        XCTAssertTrue(managedSubpath.isHouseDoorway)
        XCTAssertEqual(managedSubpath.housePath, "/v1/managed/house_abc123")
        XCTAssertEqual(managedSubpath.destinationURL.absoluteString, "https://relay.familycardhouse.com/v1/managed/house_abc123/")

        let inviteUnderSubdomain = try InviteLinkParser.parse("https://miller.familycardhouse.com/join/sunday_1234")
        XCTAssertFalse(inviteUnderSubdomain.isHouseDoorway)
        XCTAssertEqual(inviteUnderSubdomain.inviteCode, "sunday_1234")

        XCTAssertThrowsError(try InviteLinkParser.parse("https://familycardhouse.com/")) { error in
            XCTAssertEqual(error as? InviteLinkError, .missingInviteCode)
        }
        XCTAssertThrowsError(try InviteLinkParser.parse("https://www.familycardhouse.com/")) { error in
            XCTAssertEqual(error as? InviteLinkError, .missingInviteCode)
        }
    }

    func testDecodesManagedHouseSnapshotAndPorchAuthFields() throws {
        let snapshotJSON = """
        {
          "house_id": "house_miller",
          "house_name": "Miller House",
          "your_seat_id": "seat_owner",
          "your_role": "host",
          "is_owner": true,
          "is_admin": true,
          "connection_mode": "managed_cloud",
          "slug": "miller",
          "house_url": "https://miller.familycardhouse.com",
          "subscription_status": "active",
          "keep_alive": true,
          "auth_origin": "https://relay.familycardhouse.com",
          "auth_providers": { "passkey": true, "apple": true, "google": true },
          "seats": [
            { "id": "seat_owner", "name": "Alex", "role": "host" },
            { "id": "seat_cohost", "name": "Grandpa", "role": "co_host" }
          ],
          "online_seat_ids": ["seat_owner"],
          "pending_admissions": [
            { "id": "req_1", "guest_name": "Aunt May", "kind": "door_knock" }
          ],
          "default_game": "pitch",
          "saved_rules": {},
          "catalog": [],
          "active_game": null,
          "ice_servers": []
        }
        """
        let snapshot = try JSONDecoder().decode(HouseSnapshotResponse.self, from: Data(snapshotJSON.utf8))
        XCTAssertEqual(snapshot.yourRole, .host)
        XCTAssertEqual(snapshot.isOwner, true)
        XCTAssertTrue(snapshot.isAdmin)
        XCTAssertEqual(snapshot.slug, "miller")
        XCTAssertEqual(snapshot.houseURL, "https://miller.familycardhouse.com")
        XCTAssertEqual(snapshot.keepAlive, true)
        XCTAssertEqual(snapshot.authProviders?.passkey, true)
        XCTAssertEqual(snapshot.authProviders?.apple, true)
        XCTAssertEqual(snapshot.authProviders?.google, true)
        XCTAssertEqual(snapshot.pendingAdmissions.first?.guestName, "Aunt May")
        XCTAssertEqual(snapshot.seats.last?.role, .coHost)

        let porchJSON = """
        {
          "house_id": "house_miller",
          "house_name": "Miller House",
          "slug": "miller",
          "house_url": "https://miller.familycardhouse.com",
          "managed": true,
          "auth_origin": "https://relay.familycardhouse.com",
          "auth_providers": { "passkey": true, "apple": true, "apple_web": true, "google": true }
        }
        """
        let porch = try JSONDecoder().decode(PorchInfoResponse.self, from: Data(porchJSON.utf8))
        XCTAssertEqual(porch.houseName, "Miller House")
        XCTAssertEqual(porch.slug, "miller")
        XCTAssertEqual(porch.managed, true)
        XCTAssertEqual(porch.authProviders.appleWeb, true)
        XCTAssertEqual(porch.authProviders.google, true)
    }
}

// MARK: - Stub URLProtocol for LiveHouseClient Tests

private final class StubHouseURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let path = url.path
        let statusCode: Int
        let body: String

        switch path {
        case "/api/status":
            statusCode = 404
            body = #"{"error":"not_found"}"#
        case "/status":
            statusCode = 200
            body = #"{"ok":true,"online":true,"house_id":"fch_1","house_name":"Sunday Table","seats":3,"active_game":"pitch","seated_names":["Grandpa","May"]}"#
        case "/api/invite-info":
            statusCode = 200
            body = #"{"house_name":"Sunday Table","usable":true,"require_host_admission":false}"#
        case "/api/join":
            statusCode = 200
            body = #"{"outcome":"seated","seat":{"id":"seat_derek","name":"Derek","role":"player","session_token":"seat_tok_999","device_generation":1,"active":true,"joined_at_ms":1000}}"#
        case "/api/house":
            statusCode = 200
            body = #"{"house_id":"fch_1","house_name":"Sunday Table","your_seat_id":"seat_derek","is_admin":false,"connection_mode":"lan_local","seats":[{"id":"seat_grandpa","name":"Grandpa","role":"host"},{"id":"seat_derek","name":"Derek","role":"player"}],"online_seat_ids":["seat_grandpa","seat_derek"],"pending_admissions":[],"default_game":"pitch","saved_rules":{},"catalog":[],"active_game":null,"ice_servers":[]}"#
        case "/api/game/start":
            statusCode = 200
            body = #"{"view":{"kind":"cribbage","version":1,"seat":"seat_derek","phase":"cut_for_dealer","active_seats":["seat_derek"],"finished":false,"scores":{},"state":{},"legal_actions":{},"summary":"Cut for dealer."}}"#
        default:
            statusCode = 404
            body = #"{"error":"unmatched route"}"#
        }

        let response = HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
