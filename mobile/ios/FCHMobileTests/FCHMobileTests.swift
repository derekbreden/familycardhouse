import XCTest
import CoreGraphics
#if targetEnvironment(simulator)
import SwiftUI
import UIKit
#endif
@testable import FamilyCardHouse
import FCHMobileCore

@MainActor
final class FCHMobileTests: XCTestCase {
    #if targetEnvironment(simulator)
    func testCardBacksFollowAllTheFaceSizes() throws {
        let deck = try XCTUnwrap(PlayingCardPrint.deck)
        let first = deck.numberOfPages - CardBackView.nertsDecks.count - 1
        XCTAssertEqual(CardBackView(width: 58).page, first)
        XCTAssertEqual(CardBackView(width: 42).page, first + 1)
        for (index, color) in CardBackView.nertsDecks.enumerated() {
            XCTAssertEqual(CardBackView(nerts: color).page, first + 2 + index)
            XCTAssertEqual(CardBackView.backPage(nertsIndex: index, width: 42), first + 2 + index)
        }
    }

    func testEveryPrintedFaceHasTwoMatchingCorners() throws {
        let deck = try XCTUnwrap(PlayingCardPrint.deck)
        XCTAssertEqual(deck.numberOfPages, PlayingCardPrint.firstBack + 9)
        let width = 360, height = 504
        let bitmap = try XCTUnwrap(CGContext(data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue))
        // Compare the actual printed rank and suit against the other corner turned end for end.
        for page in 1..<PlayingCardPrint.firstBack {
            let art = try XCTUnwrap(deck.page(at: page))
            let media = art.getBoxRect(.mediaBox)
            bitmap.setFillColor(gray: 1, alpha: 1)
            bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
            bitmap.saveGState()
            bitmap.scaleBy(x: CGFloat(width) / media.width, y: CGFloat(height) / media.height)
            bitmap.drawPDFPage(art)
            bitmap.restoreGState()
            bitmap.flush()
            let pixels = try XCTUnwrap(bitmap.data).assumingMemoryBound(to: UInt8.self)
            var ink = 0, difference = 0
            for y in 0..<238 {
                for x in 0..<104 {
                    let i = y * width + x
                    ink += 255 - Int(pixels[i])
                    difference += abs(Int(pixels[i]) - Int(pixels[width * height - 1 - i]))
                }
            }
            XCTAssertGreaterThan(ink, 400_000, "Missing upper-left index on page \(page)")
            XCTAssertLessThan(difference, ink / 5, "Mismatched corners on page \(page)")
        }
    }
    #endif

    func testRollingGreenDrawLeavesBothRowsReadableInEitherHand() {
        for (width, height, stack, short) in [(320, 106, true, false), (390, 300, true, false),
                                             (410, 78, false, true), (820, 420, true, false),
                                             (574, 240, false, false)] {
            for count in 1...13 {
                func layout(_ left: Bool, _ draw: Bool) -> RollingGreenHandLayout {
                    RollingGreenHandLayout(width: CGFloat(width), heightLimit: CGFloat(height),
                        cardCount: count + (draw ? 1 : 0), hasDraw: draw, leftHanded: left,
                        stacked: stack, short: short, inPlay: true)
                }
                let before = layout(false, false)
                let right = layout(false, true)
                let left = layout(true, true)
                let w = right.cardWidth
                XCTAssertEqual(w, before.cardWidth)
                XCTAssertEqual(right.height, before.height)
                XCTAssertLessThanOrEqual(right.height, CGFloat(height))
                for hand in [left, right] {
                    let cards = hand.slots.dropLast()
                    let front = cards.filter { $0.y > 0.8 * w }
                    if !front.isEmpty {
                        XCTAssertEqual(front.map(\.x).max()!, cards.map(\.x).max()!, accuracy: 0.01)
                    }
                }
                for (i, slot) in right.slots.enumerated() {
                    if i == count {
                        XCTAssertEqual(slot.x + left.slots[i].x + w, CGFloat(width), accuracy: 0.01)
                    }
                    XCTAssertEqual(slot.angle, -left.slots[i].angle)
                    XCTAssertGreaterThanOrEqual(slot.y - slot.lift, 0)
                    XCTAssertLessThan(slot.y + 1.44 * w, right.height)
                    guard i < count else { continue }
                    XCTAssertEqual(slot.y, before.slots[i].y)
                    XCTAssertGreaterThan(right.slots[count].x - slot.x, 1.15 * w)
                    XCTAssertGreaterThan(left.slots[i].x - left.slots[count].x, 1.15 * w)
                    for j in (i + 1)..<count {
                        let next = right.slots[j]
                        XCTAssertGreaterThan(next.depth, slot.depth)
                        if abs(next.y - slot.y) < w * 0.1 {
                            XCTAssertGreaterThanOrEqual(next.x - slot.x, 0.34 * w)
                            XCTAssertLessThan(left.slots[j].depth, left.slots[i].depth)
                        } else {
                            XCTAssertGreaterThan(left.slots[j].depth, left.slots[i].depth)
                            XCTAssertGreaterThan(next.y - next.lift - slot.y, 0.76 * w)
                        }
                    }
                }
            }
        }
    }

    func testKingsDrawAndDiscardStayWithTheirPhysicalCards() throws {
        let table = try SoloTableSession(kind: .rollingGreen, seatIDs: ["You", "May"], seed: 49)
        for round in 3...13 {
            XCTAssertTrue(table.submitHumanAction(["action": "quick_wash"]))
            XCTAssertTrue(table.submitHumanAction(["action": "start_deal"]))
            if round < 13 {
                XCTAssertTrue(table.submitHumanAction(["action": "end_round"]))
                XCTAssertTrue(table.submitHumanAction(["action": "next_wash"]))
            }
        }
        let before = try XCTUnwrap(table.view.rollingGreenState())
        let drawn = try XCTUnwrap(before.circle.first?.id)
        XCTAssertTrue(table.submitHumanAction(["action": "draw_from_circle", "card_id": .from(drawn)]))
        let hand = try XCTUnwrap(table.view.rollingGreenState())
        XCTAssertEqual(hand.drawnCardID, drawn)
        XCTAssertEqual(hand.yourHand.count, 14)
        XCTAssertNil(try table.view(for: "May").rollingGreenState()?.drawnCardID)

        #if targetEnvironment(simulator)
        for side in [Handedness.left, .right] {
            var prefs = PersonalPrefs.default
            prefs.handedness = side
            prefs.indexSize = .extraLarge
            let session = HouseSessionModel.snapshotFixture(prefs: prefs, soloSession: table)
            let size = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen.bounds.size }.first)
            let screen = TableRoomView(session: session)
                .frame(width: size.width, height: size.height)
                .environment(\.colorScheme, side == .left ? .dark : .light)
            let renderer = ImageRenderer(content: screen)
            renderer.scale = 2
            let capture = XCTAttachment(image: try XCTUnwrap(renderer.uiImage))
            capture.name = "Kings-\(side.rawValue)"
            capture.lifetime = .keepAlways
            add(capture)
        }
        #endif

        XCTAssertTrue(table.submitHumanAction(["action": "discard", "card_id": .from(drawn)]))
        let after = try XCTUnwrap(table.view.rollingGreenState())
        XCTAssertNil(after.drawnCardID)
        XCTAssertEqual(after.discardTop?.id, drawn)
        XCTAssertEqual(after.yourHand, before.yourHand)
    }

    func testPitchCallKeepsItsActionAndEveryChoiceInBounds() {
        let phone = PitchCallLayout(width: 373, available: 287, options: 12)
        XCTAssertEqual(phone.columns, 7)
        XCTAssertEqual(phone.rows, 2)
        XCTAssertGreaterThanOrEqual(phone.cellWidth, 44)
        for (width, height) in [(373, 287), (355, 249), (300, 208), (427, 176), (502, 185), (526, 432)] {
            for count in 1...17 {
                let layout = PitchCallLayout(width: CGFloat(width), available: CGFloat(height), options: count)
                XCTAssertGreaterThanOrEqual(layout.columns * layout.rows, count + 2)
                XCTAssertEqual(layout.gridHeight, layout.cardArea)
                XCTAssertLessThanOrEqual(layout.height, CGFloat(height))
                XCTAssertGreaterThanOrEqual(layout.height - layout.gridHeight, layout.inlineAction ? 52 : 104)
            }
        }
    }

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

    func testStartSoloGameHandlesHighBitAndRandomSeedsAcrossAllSixGames() {
        let model = HouseSessionModel.snapshotFixture()
        let boundarySeeds: [UInt64] = [
            UInt64(Int64.max),
            UInt64(Int64.max) + 1,
            17_769_355_587_524_155_123,
            UInt64.max,
        ]
        for kind in GameKind.allCases {
            for seed in boundarySeeds {
                model.startSoloGame(kind, seed: seed)
                XCTAssertNil(model.soloError, "\(kind) failed for seed \(seed): \(model.soloError ?? "")")
                guard case .solo(let solo) = model.activeTable else {
                    XCTFail("Expected solo session for \(kind) with seed \(seed)")
                    continue
                }
                XCTAssertEqual(solo.kind, kind)
            }
            // Exercise the default random UInt64 seed path repeatedly so high-bit seeds are hit.
            for attempt in 0..<8 {
                model.startSoloGame(kind)
                XCTAssertNil(model.soloError, "\(kind) random deal \(attempt) failed: \(model.soloError ?? "")")
            }
        }
        model.leaveActiveTable()
    }

    func testActiveRulesStaySeparateFromNextDeal() throws {
        let model = HouseSessionModel.snapshotFixture()
        var partners = model.soloSetup(.pitch)
        partners.seats = 4
        partners["allow_call_joker"] = true
        partners["enable_cut_ritual"] = true
        model.startSoloGame(.pitch, seed: 42, setup: partners)
        let active = HouseRules(active: try XCTUnwrap(model.tableSnapshot))
        XCTAssertEqual(active.seats, 4)
        XCTAssertFalse(active.flag("allow_call_joker"))
        XCTAssertFalse(active.flag("enable_cut_ritual"))
        XCTAssertFalse(active.flag("call_partner"))
        var five = HouseRules(.pitch, seats: 5)
        five["points_mode"] = "ten"
        five["allow_call_joker"] = true
        five["enable_cut_ritual"] = true
        five["target_score"] = 62
        model.saveSoloSetup(five)
        XCTAssertEqual(HouseRules(active: try XCTUnwrap(model.tableSnapshot)), active)
        model.startSoloGame(.pitch, seed: 43)
        let next = HouseRules(active: try XCTUnwrap(model.tableSnapshot))
        XCTAssertEqual(next.seats, 5)
        XCTAssertEqual(next.target, 62)
        XCTAssertEqual(next["points_mode"], "ten")
        XCTAssertFalse(next.flag("allow_call_joker"))
        XCTAssertFalse(next.flag("enable_cut_ritual"))
        five["first_joker_high"] = false
        XCTAssertEqual(five.payload["allow_call_joker"], false)
        XCTAssertEqual(five.payload["enable_cut_ritual"], false)
    }

    func testPitchScoringChoicesReachTheDealAndSurviveStorage() throws {
        let model = HouseSessionModel.snapshotFixture()
        for seats in [4, 5] {
            var rules = HouseRules(.pitch, seats: seats)
            rules["first_joker_high"] = false
            rules["low_to_captor"] = true
            rules["must_bid_to_win"] = false
            for points in [4, 10, 4, 13] {
                let classic = points == 4
                rules.choosePitchPoints(points)
                model.saveSoloSetup(rules)
                model.startSoloGame(.pitch, seed: 32)
                let snapshot = try XCTUnwrap(model.tableSnapshot)
                let actual = HouseRules(active: snapshot)
                XCTAssertEqual(actual.summary, rules.summary)
                XCTAssertEqual(actual.pitchPoints, points)
                XCTAssertEqual(actual.target, classic ? 11 : 52)
                XCTAssertEqual(actual.flag("call_partner"), seats == 5)
                XCTAssertEqual(actual.flag("award_game_point"), classic)
                XCTAssertEqual(actual.flag("trump_only"), !classic)
                XCTAssertEqual(actual.flag("allow_moon"), !classic)
                XCTAssertEqual(actual.count("min_bid"), classic ? 2 : 5)
                XCTAssertEqual(actual.count("max_bid"), points)
                XCTAssertEqual(actual.count("keep_cards"), 6)
                XCTAssertEqual(try XCTUnwrap(snapshot.pitchState()).yourHand.count, classic ? 6 : 9)
                XCTAssertEqual(actual.flag("low_to_captor"), true)
                XCTAssertFalse(actual.flag("first_joker_high"))
                XCTAssertFalse(actual.flag("must_bid_to_win"))
            }
        }
    }

    func testPitchTargetsFollowTheModeUntilEdited() {
        var rules = HouseRules(.pitch)
        rules.choosePitchPoints(4)
        XCTAssertEqual(rules.target, 11)
        rules.choosePitchPoints(13, keepTarget: true)
        XCTAssertEqual(rules.target, 11)
        rules["target_score"] = 73
        rules.choosePitchPoints(4)
        rules.choosePitchPoints(10)
        XCTAssertEqual(rules.target, 73)
    }

    func testSixHandedPitchRulesAndDealsAcrossBothTeamFormats() throws {
        let model = HouseSessionModel.snapshotFixture()

        // Default 6-handed: 3 vs 3, 9 each no kitty, min bid 6, stick dealer ON.
        var threeVsThree = HouseRules(.pitch, seats: 6)
        XCTAssertEqual(threeVsThree.sixPlayerTeams, "3v3")
        XCTAssertEqual(threeVsThree.count("deal_cards"), 9)
        XCTAssertEqual(threeVsThree.count("min_bid"), 6)
        XCTAssertTrue(threeVsThree.flag("stick_dealer"))
        model.startSoloGame(.pitch, seed: 61, setup: threeVsThree)
        let s1 = try XCTUnwrap(model.tableSnapshot?.pitchState())
        XCTAssertEqual(s1.seats.count, 6)
        XCTAssertEqual(s1.yourHand.count, 9)
        XCTAssertEqual(s1.stockCount, 0)
        XCTAssertEqual(s1.rules.sixPlayerTeams, "3v3")
        XCTAssertEqual(s1.rules.minBid, 6)
        XCTAssertTrue(s1.rules.stickDealer)

        // Switching to Three teams of 2 shifts default min bid to 5; 8 each + 6 kitty deals 8 with 6 in kitty.
        threeVsThree.chooseSixPlayerTeams("2v2v2")
        XCTAssertEqual(threeVsThree.count("min_bid"), 5)
        threeVsThree["deal_cards"] = 8
        threeVsThree["stick_dealer"] = false
        model.startSoloGame(.pitch, seed: 62, setup: threeVsThree)
        let s2 = try XCTUnwrap(model.tableSnapshot?.pitchState())
        XCTAssertEqual(s2.seats.count, 6)
        XCTAssertEqual(s2.yourHand.count, 8)
        XCTAssertEqual(s2.stockCount, 6)
        XCTAssertEqual(s2.rules.sixPlayerTeams, "2v2v2")
        XCTAssertEqual(s2.rules.minBid, 5)
        XCTAssertFalse(s2.rules.stickDealer)
        let padCols = PitchScorePadBuilder.columns(for: s2, seatID: "You").columns
        XCTAssertEqual(padCols.count, 3)

        // 4-point 6-handed deals 6 each and leaves 16 undealt.
        threeVsThree.choosePitchPoints(4)
        model.startSoloGame(.pitch, seed: 63, setup: threeVsThree)
        let s3 = try XCTUnwrap(model.tableSnapshot?.pitchState())
        XCTAssertEqual(s3.yourHand.count, 6)
        XCTAssertEqual(s3.stockCount, 16)
        XCTAssertEqual(s3.rules.minBid, 2)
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
        // Tiles shuffles even when given a seed. With challenges by hand, any
        // two letters through the center make a score line until challenged.
        rules["auto_challenge_all_words"] = false
        let game = try SoloTableSession(kind: .tiles, rules: rules.payload)
        let rack = try XCTUnwrap(game.view.tilesState()).myRack.filter { !$0.isBlank }
        let placements: [JSONValue] = rack.prefix(2).enumerated().map { offset, tile in
            ["tile_id": .from(tile.id), "row": 7, "col": .from(7 + offset)]
        }
        XCTAssertTrue(game.submitHumanAction(["action": "play_tiles", "placements": .array(placements)]))
        XCTAssertEqual(game.view.phase, "pending_challenge")
        try checkTilesCorrection(game)
    }

    func testTilesOpeningExchangeLeavesTheScoreSheetEmpty() throws {
        var rules = HouseRules(.tiles)
        rules["manual_count_aloud"] = true
        rules["extra_high_value_tiles"] = 1
        let game = try SoloTableSession(kind: .tiles, rules: rules.payload)
        let tile = try XCTUnwrap(game.view.tilesState()?.myRack.first)
        XCTAssertTrue(game.submitHumanAction(["action": "exchange", "tile_ids": [.from(tile.id)]]))
        try checkEmptyTilesSheet(game)

        // Keep the original automatic dictionary check, including a rack
        // where the bot trades its letters instead of opening with a word.
        try game.reset()
        let move = try XCTUnwrap(SoloGameBot.chooseAction(for: game.humanSeatID, kind: .tiles, seatView: game.view))
        XCTAssertTrue(game.submitHumanAction(move))
        if move["action"] == "exchange" {
            try checkEmptyTilesSheet(game)
        } else {
            XCTAssertEqual(move["action"], "play_tiles")
            try checkTilesCorrection(game)
        }
    }

    private func checkEmptyTilesSheet(_ game: SoloTableSession) throws {
        XCTAssertTrue(game.view.countingTiles)
        XCTAssertTrue(try XCTUnwrap(game.view.tilesState()).scoreHistory.isEmpty)
        XCTAssertEqual(game.view.legalActions["can_record_score"], false)
    }

    private func checkTilesCorrection(_ game: SoloTableSession) throws {
        XCTAssertTrue(game.view.countingTiles)
        let state = try XCTUnwrap(game.view.tilesState())
        XCTAssertNil(TilesPlaySummary(state: state, counting: game.view.countingTiles, name: { $0 }).points)
        XCTAssertEqual(game.view.legalActions["can_record_score"], true)
        let turn = game.view.activeSeats
        XCTAssertFalse(turn.contains(game.humanSeatID))
        let number = try XCTUnwrap(state.scoreHistory.first?.moveNumber)
        for total in [24, 26] {
            XCTAssertTrue(game.submitHumanAction(["action": "record_score", "move_number": .from(number), "total": .from(total)]))
            XCTAssertEqual(game.view.activeSeats, turn)
            XCTAssertEqual(game.view.scores[game.humanSeatID], total)
            XCTAssertEqual(game.view.state["score_history"]?[0]?["written_total"]?.intValue, total)
        }
    }

    func testCloudSubscriptionConstantsAndKeychainStoreRoundTrip() throws {
        XCTAssertEqual(CloudSubscriptionManager.productID, "com.familycardhouse.ios.cloud_house.monthly")
        XCTAssertEqual(CloudSubscriptionManager.fallbackDisplayPrice, "$20 / month")
        XCTAssertEqual(CloudSubscriptionManager.termsURL.absoluteString, "https://familycardhouse.com/app-terms.html")
        XCTAssertEqual(CloudSubscriptionManager.privacyURL.absoluteString, "https://familycardhouse.com/privacy.html")

        let memory = InMemoryTokenStore()
        let store = HostedHouseKeychainStore(tokenStore: memory)
        XCTAssertNil(store.load())

        let record = HostedHouseRecord(
            houseID: "fch_sunday42",
            houseName: "Sunday House",
            adminToken: "admin-secret-42",
            inviteLink: "https://familycardhouse.com/h/fch_sunday42/join/abc12345",
            wsURL: "wss://relay.familycardhouse.com/v1/managed/fch_sunday42/ws",
            bundleURL: "https://relay.familycardhouse.com/v1/managed/fch_sunday42/bundle",
            productID: CloudSubscriptionManager.productID,
            originalTransactionID: "2000000999888",
            provisionedAt: Date(timeIntervalSince1970: 1_766_268_000)
        )
        try store.save(record)
        let loaded = try XCTUnwrap(store.load())
        XCTAssertEqual(loaded, record)
        XCTAssertEqual(loaded.resolvedOrigin, HouseOrigin(scheme: "https", host: "relay.familycardhouse.com", port: 443))
        XCTAssertEqual(loaded.resolvedHousePath, "/v1/managed/fch_sunday42")
        XCTAssertEqual(loaded.makeBookmark().name, "Sunday House")

        try store.clear()
        XCTAssertNil(store.load())
    }

    func testCloudSubscriptionProvisioningPersistsCredentials() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockProvisionURLProtocol.self]
        let session = URLSession(configuration: config)
        let memory = InMemoryTokenStore()
        let store = HostedHouseKeychainStore(tokenStore: memory)

        MockProvisionURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/v1/managed/apple/provision")
            let body: [String: Any] = [
                "ok": true,
                "house_id": "fch_apple99",
                "name": "Bredensteiner Sunday House",
                "admin_token": "tok_live_99",
                "invite_link": "https://familycardhouse.com/h/fch_apple99/join/invite99",
                "ws_url": "wss://relay.familycardhouse.com/v1/managed/fch_apple99/ws",
                "bundle_url": "https://relay.familycardhouse.com/v1/managed/fch_apple99/bundle",
                "already_existed": false,
            ]
            let data = try JSONSerialization.data(withJSONObject: body)
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 201,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, data)
        }
        defer { MockProvisionURLProtocol.handler = nil }

        let manager = CloudSubscriptionManager(
            keychainStore: store,
            provisionBaseURL: URL(string: "https://relay.test.familycardhouse.com")!,
            urlSession: session,
            skipStoreKit: true
        )
        XCTAssertFalse(manager.isSubscribed)
        XCTAssertEqual(manager.displayPrice, "$20 / month")

        let record = try await manager.provisionHouse(
            jwsRepresentation: "header.payload.sig",
            originalTransactionID: "9000123456",
            houseName: "Sunday House",
            hostName: "Sarah"
        )
        XCTAssertEqual(record.houseID, "fch_apple99")
        XCTAssertEqual(record.adminToken, "tok_live_99")
        XCTAssertEqual(record.inviteLink, "https://familycardhouse.com/h/fch_apple99/join/invite99")
        XCTAssertTrue(manager.isSubscribed)
        XCTAssertFalse(manager.hasExpiredHostedHouse)
        XCTAssertEqual(store.load(), record)

        // Simulate Sandbox expiry / server 403 house_inactive: user is no longer locked out
        // and still retains the Keychain record for .fchhouse backup export or re-subscription.
        manager.markSubscriptionInactiveFromServer()
        XCTAssertFalse(manager.isSubscribed)
        XCTAssertTrue(manager.hasExpiredHostedHouse)
        XCTAssertEqual(manager.activeHostedHouse, record)
        XCTAssertNotNil(manager.statusMessage)

        let backupURL = try await manager.exportBackupFileURL(for: record.houseName, fallbackHouseID: record.houseID)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))

        manager.clearStoredHouse()
        XCTAssertFalse(manager.isSubscribed)
        XCTAssertFalse(manager.hasExpiredHostedHouse)
        XCTAssertNil(manager.activeHostedHouse)
        XCTAssertNil(store.load())
    }

    func testSnapshotFixturesCoverAllFiveFirstSightAndAdminStates() throws {
        let cold = HouseSessionModel.snapshotFixture(.coldLaunch)
        XCTAssertTrue(cold.savedHouses.isEmpty)
        XCTAssertNil(cold.cloudSubscriptions.activeHostedHouse)
        XCTAssertNil(cold.activeSnapshotOverride)

        let returning = HouseSessionModel.snapshotFixture(.returningLaunch)
        XCTAssertEqual(returning.savedHouses.first?.name, "Sunday Table")
        XCTAssertEqual(returning.houseLiveStatus[try XCTUnwrap(returning.savedHouses.first?.id)], .online)

        let contrast = HouseSessionModel.snapshotFixture(.atYourHouseShot)
        XCTAssertEqual(contrast.activeSnapshotOverride, .atYourHouseShot)

        let alwaysOn = HouseSessionModel.snapshotFixture(.alwaysOnDetail)
        XCTAssertEqual(alwaysOn.activeSnapshotOverride, .alwaysOnDetail)
        XCTAssertEqual(alwaysOn.navigationPath, [.alwaysOnHouse])
        XCTAssertEqual(alwaysOn.cloudSubscriptions.displayPrice, "$20 / month")

        let admin = HouseSessionModel.snapshotFixture(.hostedHouseAdmin)
        XCTAssertEqual(admin.activeSnapshotOverride, .hostedHouseAdmin)
        XCTAssertTrue(admin.cloudSubscriptions.isSubscribed)
        guard case .live(let room) = admin.activeTable else {
            XCTFail("Expected live room for hostedHouseAdmin fixture")
            return
        }
        XCTAssertTrue(room.isAdmin)
        XCTAssertTrue(room.isCloudHosted)
        XCTAssertEqual(room.seats.count, 4)
        XCTAssertEqual(room.pending.count, 1)
        let inviteURL = try XCTUnwrap(room.inviteURL)
        XCTAssertNotNil(HouseSheet.qrImage(for: inviteURL))

        for preset in AppSnapshotFixture.allCases {
            _ = SnapshotFixtureView(preset: preset)
        }
    }

    func testSVGPathBuilderParsesHostArtworkAndMarkPaths() {
        let laptopArcs = SVGPathBuilder.path("M118 85C75 85 97 126 55 126M276 85C321 85 309 125 347 125")
        XCTAssertFalse(laptopArcs.boundingRect.isEmpty)

        let cloudOuter = SVGPathBuilder.path(
            "M-54-21C-99-21-96-80-62-80C-59-99-44-107-30-105C-10-144 54-136 57-90C95-88 104-21 53-21Z"
        )
        XCTAssertFalse(cloudOuter.boundingRect.isEmpty)

        let houseCutout = SVGPathBuilder.path("M-14 0 0-11 14 0H10.4V9H3.6V2H-3.6V9H-10.4V0Z")
        XCTAssertEqual(houseCutout.boundingRect.width, 28, accuracy: 0.5)
        XCTAssertEqual(houseCutout.boundingRect.height, 20, accuracy: 0.5)
    }
}

private final class MockProvisionURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
