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
}
