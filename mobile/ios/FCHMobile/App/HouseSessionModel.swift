import Foundation
import Observation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
import FCHMobileCore

// MARK: - Live House Presence & Doorway State

enum HouseLiveStatus: Equatable, Sendable {
    case checking
    case online
    case offline
}

struct HouseLivePresence: Equatable, Sendable {
    var status: HouseLiveStatus
    var houseName: String? = nil
    var activeGame: GameKind? = nil
    var seatedNames: [String] = []
}

enum AppRoute: Hashable {
    case gameShelf
    case joinTable
    case alwaysOnHouse
    case table
}

/// Deterministic snapshot presets for Simulator/macOS SwiftUI verification and App Store renders.
enum AppSnapshotFixture: String, CaseIterable, Sendable {
    case coldLaunch
    case returningLaunch
    case atYourHouseShot
    case alwaysOnDetail
    case hostedHouseAdmin
}

struct PendingDoorAuth: Equatable, Sendable {
    let code: String
    let provider: String
    let label: String?
    let suggestedName: String?
}

/// Native live house doorway flow (replaces legacy WebView doorway).
struct DoorwayContext: Equatable, Identifiable {
    enum Stage: Equatable {
        case loadingInfo
        case porch(PorchInfoResponse, pendingAuth: PendingDoorAuth?)
        case readyToEnter(houseName: String, requiresHostAdmission: Bool)
        case returning(houseName: String, seatName: String, token: String)
        case submitting
        case waitingForHost(houseName: String)
        case ended(String)
        case connecting(houseName: String)
        case failed(String)
    }

    let id = UUID()
    let invite: ParsedInviteLink
    var stage: Stage
    var invitation: GameInvitation?
    var returningPlayer = false
    var canTakeSeat = true

    var joinsGame: Bool {
        canTakeSeat && !returningPlayer && invitation != nil
            && invitation?.inProgress != true && invitation?.full != true
    }
}

/// Live multiplayer session state driven purely over native HTTP + WebSocket (`LiveHouseClient` & `LiveHouseConnection`).
@MainActor
@Observable
final class LiveHouseRoomState {
    let bookmark: HouseBookmark
    var houseName: String
    var yourSeatID: String?
    var yourRole: HouseRoleWire = .player
    var isAdmin: Bool = false
    var isOwner: Bool = false
    var isCloudHosted: Bool = false
    var hostedHouseID: String?
    var slug: String?
    var houseURL: URL?
    var authOrigin: String?
    var authProviders: AuthProvidersWire = AuthProvidersWire()
    var bundleURL: URL?
    var inviteURL: URL?
    var pending: [PendingAdmissionItem] = []
    var askFirst = false
    var invitation: GameInvitation?
    var invitationPlan: GameInvitation?
    var gameID: String?
    var playingSeatIDs: [String] = []
    var updatingGame = false
    var viewingLobby: Bool = false

    var isManagedCloud: Bool {
        isCloudHosted || connectionMode == "managed_cloud"
    }

    var publicDoorDisplay: String? {
        if let slug, !slug.isEmpty { return "\(slug).familycardhouse.com" }
        return nil
    }

    var shareDoorURL: URL? {
        if let slug, !slug.isEmpty { return URL(string: "https://\(slug).familycardhouse.com") }
        if let houseURL { return houseURL }
        return URL(string: "\(bookmark.origin.displayString)\(bookmark.housePath)")
    }

    var hasSeat: Bool {
        guard let yourSeatID else { return false }
        return playingSeatIDs.contains(yourSeatID)
    }

    var openGame: GameKind? {
        guard gameID != nil, invitation?.inProgress != true else { return nil }
        return invitation?.game
    }

    var gamePlayers: [PublicSeatWire] {
        seats.filter { seat in
            seat.role.canPlay && playingSeatIDs.contains(seat.id)
                && (invitation?.inProgress == true || seat.id == yourSeatID || onlineSeatIDs.contains(seat.id))
        }
    }

    var callers: [PublicSeatWire] {
        // The final score still has the players’ cameras when the invitation closes.
        let atTable = activeGame.map(playerIDs) ?? playingSeatIDs
        return presentSeats.filter { !atTable.contains($0.id) }
    }
    var history: [HouseMatch] = []
    var mediaIssue: String?

    var presentSeats: [PublicSeatWire] {
        seats.filter { $0.id == yourSeatID || onlineSeatIDs.contains($0.id) }
    }

    private func playerIDs(_ view: SeatViewSnapshot) -> [String] {
        if let seats = view.state["seats"]?.arrayValue {
            return seats.compactMap(\.stringValue)
        }
        return view.state["players"]?.arrayValue?.compactMap { $0["seat_id"]?.stringValue } ?? []
    }

    func isPlaying(_ view: SeatViewSnapshot) -> Bool {
        guard let seat = yourSeatID, view.seat == seat else { return false }
        return playerIDs(view).contains(seat)
    }

    private func personalGame(_ view: SeatViewSnapshot?) -> SeatViewSnapshot? {
        guard let view, isPlaying(view) else { return nil }
        if view.finished {
            return gameID == nil && !viewingLobby ? view : nil
        }
        guard hasSeat, gameID != nil, invitation?.game == view.kind else { return nil }
        return view
    }

    func returnToLobbyAfterGame() {
        guard activeGame?.finished == true else { return }
        viewingLobby = true
        activeGame = nil
    }

    func receive(_ state: LiveHouseStatePayload) {
        if gameID != state.gameID { inviteURL = nil }
        houseName = state.houseName
        yourSeatID = state.yourSeatID
        if let role = state.yourRole { yourRole = role }
        if let admin = state.isAdmin { isAdmin = admin }
        if let owner = state.isOwner { isOwner = owner }
        if let s = state.slug { slug = s.isEmpty ? nil : s }
        if let u = state.houseURL.flatMap(URL.init(string:)) { houseURL = u }
        connectionMode = state.connectionMode
        seats = state.seats
        onlineSeatIDs = state.onlineSeatIDs
        defaultGame = state.defaultGame
        invitation = state.invitation
        invitationPlan = state.invitationPlan
        gameID = state.gameID
        playingSeatIDs = state.playingSeatIDs
        savedRules = state.savedRules
        if state.activeGame == nil || state.activeGame?.finished == false {
            viewingLobby = false
        }
        activeGame = personalGame(state.activeGame)
        lastError = nil
    }

    func restore(_ snapshot: HouseSnapshotResponse) {
        houseName = snapshot.houseName
        yourSeatID = snapshot.yourSeatID
        yourRole = snapshot.yourRole
            ?? snapshot.seats.first(where: { $0.id == snapshot.yourSeatID })?.role
            ?? (snapshot.isAdmin ? .host : .player)
        isAdmin = snapshot.isAdmin
        isOwner = snapshot.isOwner ?? (yourRole == .host)
        slug = snapshot.slug?.isEmpty == false ? snapshot.slug : nil
        houseURL = snapshot.houseURL.flatMap(URL.init(string:))
        authOrigin = snapshot.authOrigin
        if let providers = snapshot.authProviders { authProviders = providers }
        connectionMode = snapshot.connectionMode
        seats = snapshot.seats
        onlineSeatIDs = snapshot.onlineSeatIDs
        savedRules = snapshot.savedRules
        defaultGame = snapshot.defaultGame
        gameID = snapshot.gameID
        playingSeatIDs = snapshot.playingSeatIDs
        invitation = snapshot.invitation
        invitationPlan = snapshot.invitationPlan
        if snapshot.activeGame == nil || snapshot.activeGame?.finished == false {
            viewingLobby = false
        }
        activeGame = personalGame(snapshot.activeGame)
        refreshHostInfo(snapshot)
    }

    // A request for a QR code or previous scores can return after the next game opens.
    // Only the ordered socket stream may replace a live roster or hand.
    func refreshHostInfo(_ snapshot: HouseSnapshotResponse) {
        guard gameID == snapshot.gameID else { return }
        isAdmin = snapshot.isAdmin
        if let role = snapshot.yourRole { yourRole = role }
        isOwner = snapshot.isOwner ?? (yourRole == .host)
        houseName = snapshot.houseName
        slug = snapshot.slug?.isEmpty == false ? snapshot.slug : slug
        if let u = snapshot.houseURL.flatMap(URL.init(string:)) { houseURL = u }
        if let origin = snapshot.authOrigin { authOrigin = origin }
        if let providers = snapshot.authProviders { authProviders = providers }
        inviteURL = gameID == nil ? nil : snapshot.inviteURL.flatMap(URL.init(string:))
        pending = snapshot.pendingAdmissions
        askFirst = snapshot.requireHostAdmission
        history = snapshot.history
    }

    var connectionMode: String = "lan_local"
    var connectionState: LiveConnectionState = .connecting
    var seats: [PublicSeatWire] = []
    var onlineSeatIDs: [String] = []
    var savedRules: [String: JSONValue] = [:]
    var defaultGame: GameKind = .pitch
    var activeGame: SeatViewSnapshot?
    var lastError: String?

    // Native family hangout media state synced to the host via `update_media_state`
    var audioEnabled: Bool
    var videoEnabled: Bool
    var inExternalCall: Bool = false

    init(
        bookmark: HouseBookmark,
        audioEnabled: Bool,
        videoEnabled: Bool
    ) {
        self.bookmark = bookmark
        self.houseName = bookmark.name
        self.audioEnabled = audioEnabled
        self.videoEnabled = videoEnabled
    }

    var connectionBadgeText: String {
        switch connectionState {
        case .connected:
            return connectionMode == "lan_local" ? "Wi-Fi Direct" : "Family Link"
        case .connecting:
            return "Connecting…"
        case .disconnected:
            return "Disconnected"
        case .failed:
            return "Reconnecting…"
        }
    }

    var isConnected: Bool {
        connectionState == .connected
    }
}

enum ActiveTableMode {
    case solo(SoloTableSession)
    case live(LiveHouseRoomState)

    var isSolo: Bool {
        if case .solo = self { return true }
        return false
    }
}

// MARK: - Main App Session Model (100% Native — Zero WKWebView)

@MainActor
@Observable
final class HouseSessionModel {
    private let prefsStore: PersonalPrefsStore
    private let bookmarkStore: HouseBookmarkStore
    private let liveClient: LiveHouseClient
    private let liveConnection: LiveHouseConnection

    var navigationPath: [AppRoute] = []

    var personalPrefs: PersonalPrefs {
        didSet { prefsStore.save(personalPrefs.normalized()) }
    }

    private static let soloRulesKey = "com.familycardhouse.ios.soloRules"
    private static let autoAdvanceActions: Set<String> = [
        "next_hand",
        "next_round",
        "next_wash",
    ]
    private static let benignAutoAdvanceRejectionCodes: Set<String> = [
        "illegal_move",
        "stale_version",
        "version_conflict",
        "conflict",
    ]
    private let defaults: UserDefaults
    private var soloRules: [String: HouseRules]
    var soloError: String?

    var savedHouses: [HouseBookmark]
    var houseLiveStatus: [String: HouseLiveStatus] = [:]
    var housePresence: [String: HouseLivePresence] = [:]

    // Join screen & invite parsing state
    var inviteInput: String = ""
    var inviteErrorMessage: String?
    var doorway: DoorwayContext?
    var incomingInvite: ParsedInviteLink?

    // Live native WebRTC family video & voice manager (wired to host signal channel)
    let videoManager = LiveVideoManager()

    // StoreKit 2 Always-on house subscription & relay provisioning manager
    let cloudSubscriptions: CloudSubscriptionManager

    // Native Apple HIG Passkey, Sign in with Apple & Sign in with Google coordinator
    let authManager = HouseAuthManager()

    // Optional deterministic snapshot override for full-screen Store/Admin verification renders
    var activeSnapshotOverride: AppSnapshotFixture? = nil

    // Active table (either offline solo Rust engine OR live family house over WebSocket)
    private(set) var activeTable: ActiveTableMode?

    // Sheets
    var showPrefsSheet: Bool = false
    var showQRScanner: Bool = false
    var showCloudSetupSheet: Bool = false
    var porchAuthBusy: Bool = false
    var porchAuthError: String? = nil
    var lastActionFailureNonce: Int = 0

    var activeManagedRoom: LiveHouseRoomState? {
        guard case .live(let room) = activeTable, room.isManagedCloud else { return nil }
        return room
    }

    private var skipNetworkProbing: Bool = false
    @ObservationIgnored private weak var pausedSolo: SoloTableSession?
    @ObservationIgnored private var pausedPitch: PitchSeatState?
    @ObservationIgnored private var currentSoloSeed: UInt64?
    @ObservationIgnored private var lastLiveAutoAdvance: (gameID: String, submittedAt: ContinuousClock.Instant)?
    private var aiLoopTask: Task<Void, Never>?
    private var liveEventTask: Task<Void, Never>?
    private var doorwayTask: Task<Void, Never>?

    init(
        defaults: UserDefaults = .standard,
        prefsStore: PersonalPrefsStore = PersonalPrefsStore(),
        bookmarkStore: HouseBookmarkStore = HouseBookmarkStore(),
        liveClient: LiveHouseClient = LiveHouseClient(),
        liveConnection: LiveHouseConnection = LiveHouseConnection(),
        cloudSubscriptions: CloudSubscriptionManager = CloudSubscriptionManager()
    ) {
        self.defaults = defaults
        self.soloRules = defaults.data(forKey: Self.soloRulesKey)
            .flatMap { try? JSONDecoder().decode([String: HouseRules].self, from: $0) } ?? [:]
        self.prefsStore = prefsStore
        self.bookmarkStore = bookmarkStore
        self.liveClient = liveClient
        self.liveConnection = liveConnection
        self.cloudSubscriptions = cloudSubscriptions
        self.personalPrefs = prefsStore.load()

        // Cleanly strip any legacy demo.familycardhouse.com bookmark from earlier builds so
        // returning users only see their real family tables.
        let loaded = bookmarkStore.load()
        for legacy in loaded where legacy.origin.host == "demo.familycardhouse.com" {
            bookmarkStore.remove(id: legacy.id)
        }
        self.savedHouses = loaded.filter { $0.origin.host != "demo.familycardhouse.com" }

        let conn = liveConnection
        self.videoManager.onSendSignal = { toSeat, payload in
            Task {
                try? await conn.sendSignal(toSeat: toSeat, payload: payload)
            }
        }
    }

    // MARK: - Snapshot Fixture Factory (Zero Disk / Network Side Effects)

    static func snapshotFixture(
        savedHouses: [HouseBookmark] = [],
        liveStatus: [String: HouseLiveStatus] = [:],
        presence: [String: HouseLivePresence] = [:],
        prefs: PersonalPrefs = .default,
        inviteInput: String = "",
        inviteError: String? = nil,
        doorway: DoorwayContext? = nil,
        soloSession: SoloTableSession? = nil,
        liveRoom: LiveHouseRoomState? = nil,
        hostedHouse: HostedHouseRecord? = nil,
        snapshotOverride: AppSnapshotFixture? = nil
    ) -> HouseSessionModel {
        let suite = UserDefaults(suiteName: "fch.snapshot.ephemeral.\(UUID().uuidString)") ?? .standard
        let subscriptions = CloudSubscriptionManager(
            keychainStore: HostedHouseKeychainStore(tokenStore: InMemoryTokenStore()),
            skipStoreKit: true,
            initialHostedHouse: hostedHouse
        )
        let model = HouseSessionModel(
            defaults: suite,
            prefsStore: PersonalPrefsStore(defaults: suite),
            bookmarkStore: HouseBookmarkStore(defaults: suite),
            liveClient: LiveHouseClient(tokenStore: InMemoryTokenStore()),
            liveConnection: LiveHouseConnection(),
            cloudSubscriptions: subscriptions
        )
        model.personalPrefs = prefs
        model.savedHouses = savedHouses
        model.skipNetworkProbing = true
        model.houseLiveStatus = liveStatus
        model.housePresence = presence
        model.inviteInput = inviteInput
        model.inviteErrorMessage = inviteError
        model.doorway = doorway
        model.activeSnapshotOverride = snapshotOverride
        if let liveRoom {
            model.activeTable = .live(liveRoom)
        } else if let soloSession {
            model.activeTable = .solo(soloSession)
        }
        return model
    }

    static func snapshotFixture(_ preset: AppSnapshotFixture) -> HouseSessionModel {
        switch preset {
        case .coldLaunch:
            return snapshotFixture()

        case .returningLaunch:
            let bookmark = HouseBookmark(
                id: "https://sunday.familycardhouse.com",
                name: "Sunday Table",
                origin: HouseOrigin(scheme: "https", host: "sunday.familycardhouse.com", port: 443),
                housePath: "",
                lastInviteCode: "sun2026"
            )
            return snapshotFixture(
                savedHouses: [bookmark],
                liveStatus: [bookmark.id: .online],
                presence: [
                    bookmark.id: HouseLivePresence(
                        status: .online,
                        houseName: "Sunday Table",
                        activeGame: nil,
                        seatedNames: ["Grandpa", "Grandma", "Sarah"]
                    ),
                ]
            )

        case .atYourHouseShot:
            return snapshotFixture(snapshotOverride: .atYourHouseShot)

        case .alwaysOnDetail:
            let model = snapshotFixture(snapshotOverride: .alwaysOnDetail)
            model.navigationPath = [.alwaysOnHouse]
            return model

        case .hostedHouseAdmin:
            let record = HostedHouseRecord(
                houseID: "fch_sunday77",
                houseName: "Sunday House",
                adminToken: "snapshot-admin-token",
                inviteLink: "https://familycardhouse.com/h/fch_sunday77/join/sunday77",
                wsURL: "wss://relay.familycardhouse.com/v1/managed/fch_sunday77/ws",
                bundleURL: "https://relay.familycardhouse.com/v1/managed/fch_sunday77/bundle",
                productID: CloudSubscriptionManager.productID,
                originalTransactionID: "2000000123456",
                provisionedAt: Date(timeIntervalSince1970: 1_766_268_000)
            )
            let room = LiveHouseRoomState(
                bookmark: record.makeBookmark(),
                audioEnabled: true,
                videoEnabled: true
            )
            room.houseName = record.houseName
            room.yourSeatID = "seat_host"
            room.yourRole = .host
            room.isAdmin = true
            room.isOwner = true
            room.slug = "sunday"
            room.houseURL = URL(string: "https://sunday.familycardhouse.com")
            room.isCloudHosted = true
            room.hostedHouseID = record.houseID
            room.bundleURL = record.bundleURLObject
            room.inviteURL = record.inviteURLObject
            room.gameID = "sunday"
            room.invitation = GameInvitation(gameID: "sunday", game: .pitch, expectedPlayers: 5)
            room.invitationPlan = room.invitation
            room.askFirst = true
            room.connectionMode = "managed_cloud"
            room.connectionState = .connected
            room.seats = [
                PublicSeatWire(id: "seat_host", name: "Sarah (You)", role: .host),
                PublicSeatWire(id: "seat_grandpa", name: "Grandpa", role: .player),
                PublicSeatWire(id: "seat_grandma", name: "Grandma", role: .player),
                PublicSeatWire(id: "seat_tom", name: "Tom", role: .player),
            ]
            room.onlineSeatIDs = ["seat_host", "seat_grandpa", "seat_grandma", "seat_tom"]
            room.playingSeatIDs = room.onlineSeatIDs
            room.pending = [
                PendingAdmissionItem(id: "knock_bob", guestName: "Uncle Bob"),
            ]
            let model = snapshotFixture(
                liveRoom: room,
                hostedHouse: record,
                snapshotOverride: .hostedHouseAdmin
            )
            model.navigationPath = [.table]
            return model
        }
    }

    // MARK: - Navigation Helpers

    var humanDisplayName: String {
        let clean = PersonalPrefs.sanitizeDisplayName(personalPrefs.displayName)
        return clean.isEmpty ? "You" : clean
    }

    func openGameShelf() {
        if navigationPath.last != .gameShelf {
            navigationPath.append(.gameShelf)
        }
    }

    func openJoinTable() {
        if navigationPath.last != .joinTable {
            navigationPath.append(.joinTable)
        }
    }

    func openAlwaysOnDetail() {
        if navigationPath.last != .alwaysOnHouse {
            navigationPath.append(.alwaysOnHouse)
        }
    }

    // MARK: - Always-On Cloud House (StoreKit 2 + Relay Provisioning)

    func subscribeToAlwaysOnHouse() async {
        let hostName = humanDisplayName == "You" ? "Host" : humanDisplayName
        let initialHouseName = hostName == "Host" ? "Sunday House" : "\(hostName)’s House"
        if let record = await cloudSubscriptions.purchase(houseName: initialHouseName, hostName: hostName) {
            await openProvisionedCloudHouse(record)
            if record.setupCompleted != true {
                showCloudSetupSheet = true
            }
        }
    }

    func restoreAlwaysOnHouse() async {
        let hostName = humanDisplayName == "You" ? "Host" : humanDisplayName
        if let record = await cloudSubscriptions.restorePurchases(houseName: "Sunday House", hostName: hostName) {
            await openProvisionedCloudHouse(record)
            if record.setupCompleted != true && record.slug == nil {
                showCloudSetupSheet = true
            }
        }
    }

    func openHostedCloudHouse() {
        guard cloudSubscriptions.isSubscribed, let record = cloudSubscriptions.activeHostedHouse else {
            openAlwaysOnDetail()
            return
        }
        Task { [weak self] in
            await self?.openProvisionedCloudHouse(record)
        }
    }

    func openProvisionedCloudHouse(_ record: HostedHouseRecord) async {
        let origin = record.resolvedOrigin
        let housePath = record.resolvedHousePath
        try? liveClient.saveToken(record.adminToken, for: origin, housePath: housePath)
        let bookmark = record.makeBookmark()

        let wantsExternal = personalPrefs.videoLayout == .externalCall
        let wantsAudioOnly = personalPrefs.videoLayout == .audioOnly
        let room = LiveHouseRoomState(
            bookmark: bookmark,
            audioEnabled: !wantsExternal && personalPrefs.autoJoinAudio,
            videoEnabled: !wantsExternal && !wantsAudioOnly && personalPrefs.autoJoinCamera
        )
        room.inExternalCall = wantsExternal
        room.houseName = record.houseName
        room.slug = record.slug
        room.houseURL = record.publicDoorURL
        room.isCloudHosted = true
        room.hostedHouseID = record.houseID
        room.bundleURL = record.bundleURLObject
        room.connectionMode = "managed_cloud"
        stopLiveRoomTasks()
        activeTable = .live(room)
        if navigationPath.last == .alwaysOnHouse {
            navigationPath.removeLast()
        }
        if navigationPath.last != .table {
            navigationPath.append(.table)
        }

        guard !skipNetworkProbing else {
            room.yourSeatID = "seat_host"
            room.yourRole = .host
            room.isAdmin = true
            room.isOwner = true
            room.seats = [PublicSeatWire(id: "seat_host", name: humanDisplayName, role: .host)]
            room.onlineSeatIDs = ["seat_host"]
            room.connectionState = .connected
            return
        }

        do {
            let snapshot = try await liveClient.fetchHouse(
                origin: origin, housePath: housePath, token: record.adminToken
            )
            guard case .live(let current) = activeTable, current === room else { return }
            guard snapshot.isAdmin, snapshot.yourSeatID != nil else { throw LiveHouseError.unauthorized }
            cloudSubscriptions.updateHostedHouseMetadata(
                name: snapshot.houseName,
                slug: .some(snapshot.slug),
                houseURL: .some(snapshot.houseURL),
                keepAlive: snapshot.keepAlive
            )
            await joinTable(room, snapshot: snapshot, token: record.adminToken)
        } catch LiveHouseError.unauthorized, LiveHouseError.httpError(statusCode: 403, _) {
            guard case .live(let current) = activeTable, current === room else { return }
            cloudSubscriptions.markSubscriptionInactiveFromServer()
            activeTable = nil
            if navigationPath.last == .table {
                navigationPath.removeLast()
            }
            openAlwaysOnDetail()
        } catch {
            room.connectionState = .disconnected
            room.lastError = "Couldn’t reach your house. Go back and open it again."
        }
    }

    // MARK: - Solo Offline Table (All 6 Pure-Rust Games)

    func soloSetup(_ kind: GameKind) -> HouseRules {
        soloRules[kind.rawValue] ?? HouseRules(kind)
    }

    func saveSoloSetup(_ setup: HouseRules) {
        let normalized = HouseRules(setup.kind, seats: setup.seats, saved: setup.payload)
        soloRules[setup.kind.rawValue] = normalized
        defaults.set(try? JSONEncoder().encode(soloRules), forKey: Self.soloRulesKey)
    }

    func startSoloGame(_ kind: GameKind, seed: UInt64? = nil, setup: HouseRules? = nil) {
        let rules = setup ?? soloSetup(kind)
        var (seats, human) = kind.soloSeats(count: rules.seats, humanName: humanDisplayName)
        if seats.filter({ $0 == human }).count > 1 {
            // Solo seat IDs double as visible names. Keep the player's own name.
            for i in seats.indices.dropFirst() where seats[i] == human { seats[i] += " 2" }
        }
        do {
            let dealSeed = seed ?? UInt64.random(in: 1...UInt64.max)
            let solo = try SoloTableSession(
                kind: kind, humanName: human, seatIDs: seats, humanSeatID: human,
                rules: rules.payload, seed: dealSeed
            )
            if case .live = activeTable { stopLiveRoomTasks() }
            aiLoopTask?.cancel()
            pausedSolo = nil
            pausedPitch = nil
            currentSoloSeed = dealSeed
            soloError = nil
            if let setup { saveSoloSetup(setup) }
            activeTable = .solo(solo)
            if navigationPath.last != .table {
                navigationPath.append(.table)
            }
            scheduleSoloAILoop(for: solo)
        } catch {
            soloError = error.localizedDescription
        }
    }

    var canReplaySoloDeal: Bool {
        guard case .solo(let solo) = activeTable, solo.view.finished else { return false }
        return (solo.kind == .pitch || solo.kind == .bridge) && currentSoloSeed != nil
    }

    func restartSoloGame() {
        guard case .solo(let solo) = activeTable, solo.view.finished else { return }
        aiLoopTask?.cancel()
        aiLoopTask = nil
        pausedSolo = nil
        pausedPitch = nil
        do {
            let dealSeed = UInt64.random(in: 1...UInt64.max)
            try solo.reset(seed: dealSeed)
            currentSoloSeed = dealSeed
            scheduleSoloAILoop(for: solo)
        } catch {
            soloError = error.localizedDescription
        }
    }

    func replaySoloDeal() {
        guard case .solo(let solo) = activeTable, solo.view.finished,
              let seed = currentSoloSeed else { return }
        aiLoopTask?.cancel()
        aiLoopTask = nil
        pausedSolo = nil
        pausedPitch = nil
        do {
            try solo.reset(seed: seed)
            scheduleSoloAILoop(for: solo)
        } catch {
            soloError = error.localizedDescription
        }
    }

    func returnToLobbyAfterGame() {
        guard case .live(let room) = activeTable else { return }
        room.returnToLobbyAfterGame()
    }

    func submitTableAction(_ action: JSONValue) {
        switch activeTable {
        case .solo(let solo):
            let previous = solo.view.pitchState()
            if solo.submitHumanAction(action) {
                scheduleSoloAILoop(for: solo, after: previous)
            } else {
                lastActionFailureNonce += 1
            }
        case .live(let live):
            let actionName = action["action"]?.stringValue
            guard let gameID = live.gameID, let view = live.activeGame, !view.finished,
                  live.isPlaying(view) else {
                if actionName == "next_hand" {
                    lastActionFailureNonce += 1
                }
                return
            }
            let isAutoAdvance = actionName.map(Self.autoAdvanceActions.contains) ?? false
            lastLiveAutoAdvance = isAutoAdvance ? (gameID: gameID, submittedAt: ContinuousClock.now) : nil
            let expectedVersion = view.version
            let actionID = UUID().uuidString
            Task { [weak self] in
                guard let self, case .live(let current) = self.activeTable, current === live,
                      current.gameID == gameID else { return }
                do {
                    try await self.liveConnection.sendGameAction(
                        action, gameID: gameID, actionID: actionID,
                        expectedVersion: expectedVersion
                    )
                } catch {
                    // Fallback to HTTP action endpoint if socket momentarily reconnecting
                    if let token = self.liveClient.savedToken(
                        for: live.bookmark.origin,
                        housePath: live.bookmark.housePath
                    ) {
                        do {
                            let updated = try await self.liveClient.sendHttpAction(
                                origin: live.bookmark.origin,
                                housePath: live.bookmark.housePath,
                                token: token, gameID: gameID,
                                action: action, actionID: actionID,
                                expectedVersion: expectedVersion
                            )
                            guard live.gameID == gameID, updated.version >= (live.activeGame?.version ?? 0) else { return }
                            live.activeGame = updated
                            live.lastError = nil
                        } catch LiveHouseError.httpError(statusCode: 409, _) where isAutoAdvance {
                            self.lastLiveAutoAdvance = nil
                        } catch {
                            live.lastError = error.localizedDescription
                            self.lastActionFailureNonce += 1
                        }
                    } else {
                        live.lastError = error.localizedDescription
                        self.lastActionFailureNonce += 1
                    }
                }
            }
        case .none:
            break
        }
    }

    func leaveActiveTable() {
        aiLoopTask?.cancel()
        aiLoopTask = nil
        pausedSolo = nil
        pausedPitch = nil
        currentSoloSeed = nil
        stopLiveRoomTasks()
        activeTable = nil
        if navigationPath.last == .table {
            navigationPath.removeLast()
        }
    }

    func leaveTableAndOpenJoin() {
        aiLoopTask?.cancel()
        aiLoopTask = nil
        pausedSolo = nil
        pausedPitch = nil
        currentSoloSeed = nil
        stopLiveRoomTasks()
        activeTable = nil
        navigationPath = [.joinTable]
    }

    func pauseSoloForMenu() {
        guard case .solo(let solo) = activeTable else { return }
        pausedSolo = solo
        pausedPitch = solo.view.pitchState()
        aiLoopTask?.cancel()
        aiLoopTask = nil
    }

    func resumeSoloAfterMenu() {
        guard let paused = pausedSolo else { return }
        let priorPitch = pausedPitch
        pausedSolo = nil
        pausedPitch = nil
        guard case .solo(let solo) = activeTable, solo === paused else { return }
        scheduleSoloAILoop(for: solo, after: priorPitch ?? solo.view.pitchState())
    }

    func endSoloGame() {
        guard case .solo = activeTable else { return }
        leaveActiveTable()
        openGameShelf()
    }

    private static var reduceMotionEnabled: Bool {
        #if canImport(UIKit)
        UIAccessibility.isReduceMotionEnabled
        #elseif canImport(AppKit)
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #else
        false
        #endif
    }

    static func soloAIDelay(
        for view: SeatViewSnapshot,
        after previousPitch: PitchSeatState?,
        reduceMotion: Bool? = nil
    ) -> Int {
        let reduced = reduceMotion ?? reduceMotionEnabled
        if let pitch = view.pitchState() {
            return PitchPace.computerDelay(pitch, phase: view.phase, after: previousPitch)
        }
        if view.kind == .bridge, view.phase == "play",
           let bridge = view.bridgeState(),
           bridge.currentTrick.isEmpty,
           bridge.lastTrick?.plays.count == 4
        {
            return reduced ? 460 : 1800
        }
        if view.kind == .cribbage,
           let crib = view.cribbageState()
        {
            let completedPegging = crib.peggingPile.isEmpty && !(crib.lastPeggingSequence?.plays.isEmpty ?? true)
            if completedPegging || crib.hisHeelsEvent != nil {
                return reduced ? 460 : 1800
            }
        }
        if view.kind == .rollingGreen {
            return reduced ? 450 : 900
        }
        return 460
    }

    private func scheduleSoloAILoop(for solo: SoloTableSession, after previousPitch: PitchSeatState? = nil) {
        guard !skipNetworkProbing, pausedSolo !== solo else { return }
        aiLoopTask?.cancel()

        if solo.kind.isRealtime {
            aiLoopTask = Task { @MainActor [weak self, weak solo] in
                while !Task.isCancelled {
                    let delayMs: Int = if let solo, solo.kind == .rollingGreen {
                        Self.soloAIDelay(for: solo.view, after: nil)
                    } else {
                        1150
                    }
                    try? await Task.sleep(for: .milliseconds(delayMs))
                    guard !Task.isCancelled, let self, let solo,
                          case .solo(let active) = self.activeTable, active === solo
                    else { return }
                    guard !solo.view.finished, !solo.isSummaryPhase else { continue }
                    // In Rolling Green wash phase, let human drag and enjoy mixing without bots rushing startDeal!
                    if solo.kind == .rollingGreen && solo.view.phase == "wash" {
                        continue
                    }
                    _ = solo.stepRealtimeAITick()
                }
            }
        } else {
            aiLoopTask = Task { @MainActor [weak self, weak solo] in
                var before = previousPitch
                while !Task.isCancelled {
                    guard let self, let solo,
                          case .solo(let active) = self.activeTable, active === solo
                    else { return }
                    guard !solo.view.finished, !solo.isSummaryPhase else { return }

                    let activeAI = solo.view.activeSeats.filter { $0 != solo.humanSeatID }
                    guard !activeAI.isEmpty else { return }

                    // Do not race ahead if it's exclusively human's turn in turn-based phases
                    let simultaneousPhases: Set<String> = ["exchange", "discard_to_crib", "cut_for_dealer"]
                    if solo.view.activeSeats.contains(solo.humanSeatID) && !simultaneousPhases.contains(solo.view.phase) {
                        return
                    }

                    let pitch = solo.view.pitchState()
                    let delay = Self.soloAIDelay(for: solo.view, after: before)
                    try? await Task.sleep(for: .milliseconds(delay))
                    guard !Task.isCancelled, case .solo(let current) = self.activeTable,
                          current === solo else { return }
                    before = pitch
                    let progressed = solo.stepSingleAIAction(preferredSeatID: activeAI[0])
                    if !progressed { return }
                }
            }
        }
    }

    // MARK: - Live House Status Probing

    func refreshHouseStatuses() async {
        guard !skipNetworkProbing else { return }
        let houses = savedHouses
        guard !houses.isEmpty else { return }
        for bookmark in houses where houseLiveStatus[bookmark.id] == nil {
            houseLiveStatus[bookmark.id] = .checking
        }
        let client = liveClient
        await withTaskGroup(of: (HouseBookmark, HouseLivePresence).self) { group in
            for bookmark in houses {
                group.addTask {
                    do {
                        let status = try await client.probeStatus(origin: bookmark.origin, housePath: bookmark.housePath, timeout: 3.5)
                        return (
                            bookmark,
                            HouseLivePresence(
                                status: status.online ? .online : .offline,
                                houseName: status.houseName,
                                activeGame: status.activeGame,
                                seatedNames: status.seatedNames
                            )
                        )
                    } catch {
                        return (bookmark, HouseLivePresence(status: .offline))
                    }
                }
            }
            for await (bookmark, presence) in group {
                let id = bookmark.id
                houseLiveStatus[id] = presence.status
                housePresence[id] = presence
                // The house may have been renamed while the status request was in flight.
                if let name = presence.houseName, !name.isEmpty,
                   let current = savedHouses.first(where: { $0.id == id }),
                   current.reportedHouseName != name,
                   current.reportedHouseName == bookmark.reportedHouseName
                {
                    updateHouseName(id: id, to: name)
                }
            }
        }
    }

    // MARK: - Native Invite Parsing, Doorway & Live Room Connection

    func handleIncomingURL(_ url: URL) {
        do {
            let invite = try InviteLinkParser.parse(url)
            if case .live(let room) = activeTable,
               room.bookmark.origin == invite.origin, room.bookmark.housePath == invite.housePath,
               invite.privateSeatToken == nil { return }
            if activeTable != nil {
                incomingInvite = invite
            } else {
                beginJoinFlow(from: invite)
            }
        } catch {
            guard activeTable == nil else { return }
            cancelDoorway()
            inviteErrorMessage = "Open the full invitation your host sent you, or scan their QR code."
            openJoinTable()
        }
    }

    func joinFromInput() {
        do {
            let parsed = try InviteLinkParser.parse(inviteInput)
            inviteInput = ""
            beginJoinFlow(from: parsed)
        } catch {
            inviteErrorMessage = "Paste the full link your host sent you, or scan their QR code."
        }
    }

    // The first LAN read can fail while iOS is still showing its Local Network prompt.
    // Only retry read-only requests. A second join could create a second chair.
    private func readAtDoor<T: Sendable>(
        _ origin: HouseOrigin, _ read: () async throws -> T
    ) async throws -> T {
        if origin.isLocalNetwork {
            let deadline = ContinuousClock.now + .seconds(8)
            for delay in [400, 900, 1500, 2200, 3000] {
                do { return try await read() }
                catch LiveHouseError.networkError where ContinuousClock.now < deadline {
                    try await Task.sleep(for: .milliseconds(delay))
                }
            }
        }
        return try await read()
    }

    private func connectionHint(_ origin: HouseOrigin) -> String {
        origin.isLocalNetwork
            ? "Join the host’s Wi-Fi and allow Local Network access for Family Card House, then try again."
            : "Check your connection and that the host has the house open, then try again."
    }

    func beginJoinFlow(from invite: ParsedInviteLink, asNewGuest: Bool = false) {
        if !asNewGuest, doorway?.invite == invite {
            switch doorway?.stage {
            case .submitting, .waitingForHost, .connecting: return
            default: break
            }
        }
        cancelDoorway()
        inviteErrorMessage = nil
        openJoinTable()
        doorway = DoorwayContext(invite: invite, stage: .loadingInfo)
        doorwayTask = Task { [weak self] in
            guard let self else { return }
            do {
                // A saved chair restores our hand. A link from Messages still has to
                // belong to the game that was offered, even on a familiar device.
                var checked: InviteInfoResponse?
                if !invite.inviteCode.isEmpty, invite.privateSeatToken == nil {
                    let info = try await readAtDoor(invite.origin) {
                        try await self.liveClient.fetchInviteInfo(
                            origin: invite.origin, housePath: invite.housePath, code: invite.inviteCode
                        )
                    }
                    try Task.checkCancellation()
                    guard info.usable, info.invitation?.gameID != nil else {
                        doorway?.stage = .ended("That invitation has ended. Ask the host for a fresh link.")
                        return
                    }
                    checked = info
                }
                if !asNewGuest,
                   let token = invite.privateSeatToken ?? liveClient.savedToken(for: invite.origin, housePath: invite.housePath) {
                    do {
                        let house = try await readAtDoor(invite.origin) {
                            try await self.liveClient.fetchHouse(
                                origin: invite.origin, housePath: invite.housePath, token: token
                            )
                        }
                        try Task.checkCancellation()
                        if let checked, checked.invitation?.gameID != house.gameID {
                            doorway?.stage = .ended("That game has ended. Ask the host for a fresh link.")
                            return
                        }
                        if let seat = house.seats.first(where: { $0.id == house.yourSeatID }) {
                            doorway?.invitation = house.invitation
                            doorway?.returningPlayer = house.playingSeatIDs.contains(seat.id)
                            doorway?.canTakeSeat = seat.role.canPlay
                            doorway?.stage = .returning(houseName: house.houseName, seatName: seat.name, token: token)
                            return
                        }
                    } catch LiveHouseError.unauthorized {
                        try Task.checkCancellation()
                        if invite.privateSeatToken != nil {
                            doorway?.stage = .ended("That seat link has been replaced. Ask the host for a fresh one.")
                            return
                        }
                        try? liveClient.clearToken(for: invite.origin, housePath: invite.housePath)
                    }
                }
                if invite.isHouseDoorway {
                    let porch = try await readAtDoor(invite.origin) {
                        try await self.liveClient.fetchPorch(origin: invite.origin, housePath: invite.housePath)
                    }
                    try Task.checkCancellation()
                    if let saved = liveClient.savedKnock(for: invite) {
                        doorway?.stage = .waitingForHost(houseName: porch.houseName)
                        guard let admitted = try await waitForHost(
                            invite: invite, admissionID: saved.id, claimToken: saved.claim
                        ) else { return }
                        let house = try await liveClient.fetchHouse(origin: invite.origin, housePath: invite.housePath, token: admitted)
                        try Task.checkCancellation()
                        doorway?.invitation = house.invitation
                        doorway?.returningPlayer = house.playingSeatIDs.contains { $0 == house.yourSeatID }
                        doorway?.canTakeSeat = false
                        doorway?.stage = .returning(houseName: porch.houseName, seatName: saved.name, token: admitted)
                        return
                    }
                    porchAuthError = nil
                    doorway?.stage = .porch(porch, pendingAuth: nil)
                    return
                }
                guard let info = checked else {
                    doorway?.stage = .ended("Ask your host for a fresh invitation to return to your seat.")
                    return
                }
                doorway?.invitation = info.invitation
                if let saved = liveClient.savedKnock(for: invite) {
                    doorway?.stage = .waitingForHost(houseName: info.houseName)
                    guard let admitted = try await waitForHost(
                        invite: invite, admissionID: saved.id, claimToken: saved.claim
                    ) else { return }
                    // A return from Messages or a fresh app launch needs a deliberate tap before capture.
                    let house = try await liveClient.fetchHouse(origin: invite.origin, housePath: invite.housePath, token: admitted)
                    try Task.checkCancellation()
                    guard house.gameID == info.invitation?.gameID else {
                        doorway?.stage = .ended("That game has ended. Ask the host for a fresh link.")
                        return
                    }
                    doorway?.invitation = house.invitation
                    doorway?.returningPlayer = house.playingSeatIDs.contains { $0 == house.yourSeatID }
                    doorway?.canTakeSeat = false
                    doorway?.stage = .returning(houseName: info.houseName, seatName: saved.name, token: admitted)
                    return
                }
                doorway?.stage = .readyToEnter(houseName: info.houseName, requiresHostAdmission: info.requireHostAdmission)
            } catch {
                if !Task.isCancelled { doorway?.stage = .failed(connectionHint(invite.origin)) }
            }
        }
    }

    func confirmDoorwayJoin(
        guestName: String,
        callOnly: Bool = false,
        joinAudio: Bool? = nil,
        joinCamera: Bool? = nil
    ) {
        guard let ctx = doorway else { return }
        let invite = ctx.invite
        let houseName: String
        let existingToken: String?
        let porchPendingAuth: PendingDoorAuth?
        let isDoorKnock: Bool
        switch ctx.stage {
        case .porch(let porch, let pendingAuth):
            let cleaned = PersonalPrefs.sanitizeDisplayName(guestName)
            guard !cleaned.isEmpty else { return }
            personalPrefs.displayName = cleaned
            houseName = porch.houseName
            existingToken = nil
            porchPendingAuth = pendingAuth
            isDoorKnock = true
        case .readyToEnter(let house, _):
            let cleaned = PersonalPrefs.sanitizeDisplayName(guestName)
            guard !cleaned.isEmpty else { return }
            personalPrefs.displayName = cleaned
            houseName = house
            existingToken = nil
            porchPendingAuth = nil
            isDoorKnock = false
        case let .returning(house, seat, token):
            personalPrefs.displayName = seat
            houseName = house
            existingToken = token
            porchPendingAuth = nil
            isDoorKnock = false
        default:
            return
        }
        let external = personalPrefs.videoLayout == .externalCall
        if let joinAudio, !external {
            personalPrefs.autoJoinAudio = joinAudio
        }
        if let joinCamera, !external {
            if joinCamera && personalPrefs.videoLayout == .audioOnly {
                personalPrefs.videoLayout = .aroundTable
            }
            if personalPrefs.videoLayout != .audioOnly || joinCamera {
                personalPrefs.autoJoinCamera = joinCamera
            }
        }
        doorway?.stage = .submitting
        doorwayTask = Task { [weak self] in
            guard let self else { return }
            do {
                let token: String
                if let existingToken {
                    token = existingToken
                    if !callOnly, ctx.joinsGame, let id = ctx.invitation?.gameID {
                        try await liveClient.updateSeat(
                            origin: invite.origin, housePath: invite.housePath, token: token,
                            update: .participation(gameID: id, playing: true)
                        )
                    }
                } else if isDoorKnock {
                    let (admissionID, claimToken) = try await liveClient.knockAtDoor(
                        origin: invite.origin,
                        housePath: invite.housePath,
                        guestName: personalPrefs.displayName,
                        playing: !callOnly,
                        pendingAuthCode: porchPendingAuth?.code
                    )
                    try Task.checkCancellation()
                    doorway?.stage = .waitingForHost(houseName: houseName)
                    guard let admitted = try await waitForHost(
                        invite: invite, admissionID: admissionID, claimToken: claimToken
                    ) else { return }
                    token = admitted
                } else {
                    let outcome = try await liveClient.joinHouse(
                        origin: invite.origin, housePath: invite.housePath,
                        code: invite.inviteCode, guestName: personalPrefs.displayName, playing: !callOnly && ctx.joinsGame
                    )
                    try Task.checkCancellation()
                    switch outcome {
                    case .seated(let creds):
                        token = creds.sessionToken
                    case let .pending(admissionID, claimToken):
                        doorway?.stage = .waitingForHost(houseName: houseName)
                        guard let admitted = try await waitForHost(
                            invite: invite, admissionID: admissionID, claimToken: claimToken
                        ) else { return }
                        token = admitted
                    }
                }
                try Task.checkCancellation()
                let bookmark = bookmarkStore.recordVisit(from: invite, name: houseName)
                savedHouses = bookmarkStore.load()
                doorway?.stage = .connecting(houseName: bookmark.name)
                await connectLiveRoom(bookmark: bookmark, token: token, fallbackInvite: invite,
                                      gameID: isDoorKnock ? nil : ctx.invitation?.gameID)
            } catch LiveHouseError.httpError(statusCode: 409, _) {
                guard !Task.isCancelled else { return }
                doorway = nil
                beginJoinFlow(from: invite)
            } catch LiveHouseError.httpError(statusCode: 403, _) {
                if !Task.isCancelled {
                    doorway?.stage = .ended("This invitation has expired or been replaced. Ask the host for a fresh link.")
                }
            } catch {
                if !Task.isCancelled { doorway?.stage = .failed(connectionHint(invite.origin)) }
            }
        }
    }

    func cancelDoorway() {
        doorwayTask?.cancel()
        doorwayTask = nil
        doorway = nil
        porchAuthError = nil
        porchAuthBusy = false
    }

    func clearPendingPorchAuth() {
        guard case .porch(let porch, _) = doorway?.stage else { return }
        porchAuthError = nil
        doorway?.stage = .porch(porch, pendingAuth: nil)
    }

    func signInOnPorch(provider: String, joinAudio: Bool? = nil, joinCamera: Bool? = nil) {
        guard let ctx = doorway, case .porch(let porch, _) = ctx.stage, !porchAuthBusy else { return }
        porchAuthBusy = true
        porchAuthError = nil
        let invite = ctx.invite
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.porchAuthBusy = false }
            do {
                let result: AuthCompletionResponse
                switch provider {
                case "passkey":
                    result = try await authManager.signInWithPasskey(
                        client: liveClient,
                        origin: invite.origin,
                        housePath: invite.housePath
                    )
                case "apple":
                    result = try await authManager.signInWithApple(
                        client: liveClient,
                        origin: invite.origin,
                        housePath: invite.housePath,
                        token: nil,
                        mode: "porch"
                    )
                case "google":
                    result = try await authManager.signInWithGoogle(
                        client: liveClient,
                        origin: invite.origin,
                        housePath: invite.housePath,
                        authOrigin: porch.authOrigin,
                        houseTarget: porch.slug ?? porch.houseID,
                        token: nil,
                        mode: "porch"
                    )
                default:
                    return
                }
                if result.status == "signed_in", let token = result.token, !token.isEmpty {
                    try? liveClient.saveToken(token, for: invite.origin, housePath: invite.housePath)
                    if let n = result.name, !n.isEmpty { personalPrefs.displayName = n }
                    let external = personalPrefs.videoLayout == .externalCall
                    if let joinAudio, !external { personalPrefs.autoJoinAudio = joinAudio }
                    if let joinCamera, !external {
                        if joinCamera && personalPrefs.videoLayout == .audioOnly { personalPrefs.videoLayout = .aroundTable }
                        if personalPrefs.videoLayout != .audioOnly || joinCamera { personalPrefs.autoJoinCamera = joinCamera }
                    }
                    let bookmark = bookmarkStore.recordVisit(from: invite, name: result.houseName ?? porch.houseName)
                    savedHouses = bookmarkStore.load()
                    doorway?.stage = .connecting(houseName: bookmark.name)
                    await connectLiveRoom(bookmark: bookmark, token: token, fallbackInvite: invite, gameID: nil)
                } else if result.status == "needs_knock", let pendingCode = result.pendingAuthCode {
                    let pending = PendingDoorAuth(
                        code: pendingCode,
                        provider: result.provider ?? provider,
                        label: result.label,
                        suggestedName: result.suggestedName
                    )
                    if let suggested = result.suggestedName, !suggested.isEmpty, personalPrefs.displayName.isEmpty {
                        personalPrefs.displayName = suggested
                    }
                    doorway?.stage = .porch(porch, pendingAuth: pending)
                } else {
                    porchAuthError = "No chair found for this passkey yet. Knock with your name first."
                }
            } catch HouseAuthError.cancelled {
                // User cancelled the system sheet — stay calmly on the porch.
            } catch {
                porchAuthError = error.localizedDescription
            }
        }
    }

    // MARK: - Host Parity & Cross-Device Auth (Managed Cloud House)

    func checkSlugAvailable(_ slug: String, in room: LiveHouseRoomState) async throws -> SlugAvailabilityResponse {
        try await liveClient.checkSlugAvailable(
            origin: room.bookmark.origin,
            housePath: room.bookmark.housePath,
            slug: slug,
            houseID: room.hostedHouseID
        )
    }

    @discardableResult
    func updateHouseIdentity(
        name: String? = nil,
        slug: String?? = nil,
        in room: LiveHouseRoomState
    ) async throws -> HouseIdentityUpdateResponse {
        guard let token = liveClient.savedToken(for: room.bookmark.origin, housePath: room.bookmark.housePath) else {
            throw LiveHouseError.unauthorized
        }
        let updated = try await liveClient.updateHouseIdentity(
            origin: room.bookmark.origin,
            housePath: room.bookmark.housePath,
            token: token,
            name: name,
            slug: slug
        )
        room.houseName = updated.name
        if !room.isCloudHosted { updateHouseName(id: room.bookmark.id, to: updated.name) }
        room.slug = updated.slug
        if let rawURL = updated.houseURL, let url = URL(string: rawURL) {
            room.houseURL = url
        }
        if room.isCloudHosted {
            cloudSubscriptions.updateHostedHouseMetadata(
                name: updated.name,
                slug: .some(updated.slug),
                houseURL: .some(updated.houseURL),
                setupCompleted: true
            )
        }
        try? await refreshHostInfo(room)
        return updated
    }

    func setSeatRole(_ seatID: String, role: HouseRoleWire, in room: LiveHouseRoomState) async throws {
        guard let token = liveClient.savedToken(for: room.bookmark.origin, housePath: room.bookmark.housePath) else {
            throw LiveHouseError.unauthorized
        }
        try await liveClient.setSeatRole(
            origin: room.bookmark.origin,
            housePath: room.bookmark.housePath,
            token: token,
            seatID: seatID,
            role: role
        )
        try await refreshHostInfo(room)
    }

    func takeOverSeat(_ seatID: String, in room: LiveHouseRoomState) async throws -> URL {
        guard let token = liveClient.savedToken(for: room.bookmark.origin, housePath: room.bookmark.housePath) else {
            throw LiveHouseError.unauthorized
        }
        let creds = try await liveClient.takeOverSeat(
            origin: room.bookmark.origin,
            housePath: room.bookmark.housePath,
            token: token,
            seatID: seatID
        )
        let baseStr = room.shareDoorURL?.absoluteString ?? "\(room.bookmark.origin.displayString)\(room.bookmark.housePath)"
        let cleanBase = baseStr.hasSuffix("/") ? baseStr : "\(baseStr)/"
        guard let link = URL(string: "\(cleanBase)#seat=\(creds.sessionToken)") else {
            throw LiveHouseError.invalidURL
        }
        return link
    }

    func handDownHost(_ seatID: String, in room: LiveHouseRoomState) async throws {
        guard let token = liveClient.savedToken(for: room.bookmark.origin, housePath: room.bookmark.housePath) else {
            throw LiveHouseError.unauthorized
        }
        try await liveClient.handDownHost(
            origin: room.bookmark.origin,
            housePath: room.bookmark.housePath,
            token: token,
            seatID: seatID
        )
        try await refreshHostInfo(room)
    }

    func kickSeat(_ seatID: String, in room: LiveHouseRoomState) async throws {
        guard let token = liveClient.savedToken(for: room.bookmark.origin, housePath: room.bookmark.housePath) else {
            throw LiveHouseError.unauthorized
        }
        try await liveClient.kickSeat(
            origin: room.bookmark.origin,
            housePath: room.bookmark.housePath,
            token: token,
            seatID: seatID
        )
        try await refreshHostInfo(room)
    }

    func deleteCloudHouse(in room: LiveHouseRoomState) async throws {
        guard let token = liveClient.savedToken(for: room.bookmark.origin, housePath: room.bookmark.housePath) else {
            throw LiveHouseError.unauthorized
        }
        try await liveClient.deleteCloudHouse(
            origin: room.bookmark.origin,
            housePath: room.bookmark.housePath,
            token: token
        )
        try? liveClient.clearToken(for: room.bookmark.origin, housePath: room.bookmark.housePath)
        if room.isCloudHosted {
            cloudSubscriptions.clearStoredHouse()
        }
        leaveActiveTable()
    }

    func fetchLinkedIdentities(in room: LiveHouseRoomState) async throws -> SeatIdentitiesResponse {
        guard let token = liveClient.savedToken(for: room.bookmark.origin, housePath: room.bookmark.housePath) else {
            throw LiveHouseError.unauthorized
        }
        return try await liveClient.fetchIdentities(
            origin: room.bookmark.origin,
            housePath: room.bookmark.housePath,
            token: token
        )
    }

    func linkPasskey(in room: LiveHouseRoomState) async throws {
        guard let token = liveClient.savedToken(for: room.bookmark.origin, housePath: room.bookmark.housePath) else {
            throw LiveHouseError.unauthorized
        }
        _ = try await authManager.registerPasskey(
            client: liveClient,
            origin: room.bookmark.origin,
            housePath: room.bookmark.housePath,
            token: token
        )
    }

    func linkApple(in room: LiveHouseRoomState) async throws {
        guard let token = liveClient.savedToken(for: room.bookmark.origin, housePath: room.bookmark.housePath) else {
            throw LiveHouseError.unauthorized
        }
        _ = try await authManager.signInWithApple(
            client: liveClient,
            origin: room.bookmark.origin,
            housePath: room.bookmark.housePath,
            token: token,
            mode: "link"
        )
    }

    func linkGoogle(in room: LiveHouseRoomState) async throws {
        guard let token = liveClient.savedToken(for: room.bookmark.origin, housePath: room.bookmark.housePath) else {
            throw LiveHouseError.unauthorized
        }
        let houseTarget = room.slug ?? room.hostedHouseID ?? room.bookmark.origin.host
        _ = try await authManager.signInWithGoogle(
            client: liveClient,
            origin: room.bookmark.origin,
            housePath: room.bookmark.housePath,
            authOrigin: room.authOrigin,
            houseTarget: houseTarget,
            token: token,
            mode: "link"
        )
    }

    func removeLinkedIdentity(passkeyID: String? = nil, provider: String? = nil, in room: LiveHouseRoomState) async throws {
        guard let token = liveClient.savedToken(for: room.bookmark.origin, housePath: room.bookmark.housePath) else {
            throw LiveHouseError.unauthorized
        }
        try await liveClient.removeIdentity(
            origin: room.bookmark.origin,
            housePath: room.bookmark.housePath,
            token: token,
            passkeyCredentialID: passkeyID,
            oidcProvider: provider
        )
    }

    func signOutCurrentSeat(in room: LiveHouseRoomState) {
        try? liveClient.clearToken(for: room.bookmark.origin, housePath: room.bookmark.housePath)
        leaveActiveTable()
    }

    func openSavedBookmark(_ bookmark: HouseBookmark) {
        inviteErrorMessage = nil
        if let url = bookmark.entryURL,
           liveClient.savedToken(for: bookmark.origin, housePath: bookmark.housePath) != nil {
            beginJoinFlow(from: ParsedInviteLink(
                origin: bookmark.origin, housePath: bookmark.housePath, inviteCode: "", seatFragment: nil,
                destinationURL: url, sourceKind: bookmark.origin.isHTTPS ? .directHTTPS : .localNetworkHTTP
            ))
        } else if let url = bookmark.entryURL, let parsed = try? InviteLinkParser.parse(url) {
            beginJoinFlow(from: parsed)
        } else {
            inviteErrorMessage = "Ask your host for a fresh invite link to sit back down at \(bookmark.savedName)."
            openJoinTable()
        }
    }

    func updateSeat(_ update: LiveHouseClient.SeatUpdate, in room: LiveHouseRoomState) async throws {
        guard case .live(let live) = activeTable, live === room,
              let token = liveClient.savedToken(for: room.bookmark.origin, housePath: room.bookmark.housePath)
        else { throw LiveHouseError.unauthorized }
        try await liveClient.updateSeat(
            origin: room.bookmark.origin, housePath: room.bookmark.housePath,
            token: token, update: update
        )
        if room.isAdmin { try await refreshHostInfo(room) }
    }

    func refreshHostInfo(_ room: LiveHouseRoomState) async throws {
        guard let token = liveClient.savedToken(for: room.bookmark.origin, housePath: room.bookmark.housePath)
        else { throw LiveHouseError.unauthorized }
        let snapshot = try await liveClient.fetchHouse(
            origin: room.bookmark.origin, housePath: room.bookmark.housePath, token: token
        )
        room.refreshHostInfo(snapshot)
    }

    func saveLiveSetup(_ setup: HouseRules, in room: LiveHouseRoomState) async throws {
        guard case .live(let live) = activeTable, live === room, live.isAdmin,
              let token = liveClient.savedToken(for: live.bookmark.origin, housePath: live.bookmark.housePath)
        else { throw LiveHouseError.unauthorized }
        try await liveClient.saveHouseRules(
            origin: live.bookmark.origin, housePath: live.bookmark.housePath,
            token: token, game: setup.kind, rules: setup.payload
        )
        live.savedRules[setup.kind.rawValue] = setup.payload
    }

    func changeGame(_ change: LiveHouseClient.SeatUpdate, in room: LiveHouseRoomState) {
        guard room.isConnected, !room.updatingGame else { return }
        room.updatingGame = true
        room.lastError = nil
        Task {
            defer { room.updatingGame = false }
            do {
                try await updateSeat(change, in: room)
            } catch {
                room.lastError = "Couldn’t update the game. Check who’s playing and try again."
            }
        }
    }

    func startLiveGame(in room: LiveHouseRoomState) {
        guard case .live(let live) = activeTable, live === room, live.isAdmin, live.isConnected,
              let kind = live.openGame, let gameID = live.gameID, !live.updatingGame,
              let token = liveClient.savedToken(for: live.bookmark.origin, housePath: live.bookmark.housePath)
        else { return }
        let seats = live.gamePlayers.map(\.id)
        guard (kind.minPlayers...kind.maxPlayers).contains(seats.count) else {
            live.lastError = "Check the number of players for \(kind.shortTitle)."
            return
        }
        let resolvedRules = HouseRules(kind, seats: seats.count, saved: live.savedRules[kind.rawValue]).payload
        live.updatingGame = true
        Task {
            defer { live.updatingGame = false }
            do {
                _ = try await liveClient.startGame(
                    origin: live.bookmark.origin, housePath: live.bookmark.housePath, token: token,
                    gameID: gameID, game: kind, rules: resolvedRules, seatIDs: seats
                )
            } catch {
                live.lastError = error.localizedDescription
            }
        }
    }

    func updateLiveMediaState(audio: Bool? = nil, video: Bool? = nil, externalCall: Bool? = nil) {
        guard case .live(let live) = activeTable else { return }
        if let audio {
            live.audioEnabled = audio
        }
        if let video {
            live.videoEnabled = video
        }
        if let externalCall { live.inExternalCall = externalCall }
        let a = live.audioEnabled
        let v = live.videoEnabled
        let e = live.inExternalCall
        Task { [weak self] in
            guard let self else { return }
            await self.videoManager.updateMediaState(audioEnabled: a, videoEnabled: v, inExternalCall: e)
            guard case .live(let current) = self.activeTable, current === live else { return }
            self.refreshLocalMedia(live)
            try? await self.liveConnection.sendMediaState(
                audioEnabled: self.videoManager.localAudioEnabled,
                videoEnabled: self.videoManager.localVideoEnabled,
                inExternalCall: self.videoManager.inExternalCall
            )
        }
    }

    private func refreshLocalMedia(_ room: LiveHouseRoomState) {
        let audioDenied = room.audioEnabled && !videoManager.localAudioEnabled
        let cameraDenied = room.videoEnabled && !videoManager.localVideoEnabled
        room.audioEnabled = videoManager.localAudioEnabled
        room.videoEnabled = videoManager.localVideoEnabled
        if !room.inExternalCall, audioDenied || cameraDenied {
            let what = audioDenied ? (cameraDenied ? "Microphone and camera" : "Microphone") : "Camera"
            room.mediaIssue = "\(what) access is off."
        } else {
            room.mediaIssue = nil
        }
    }

    func removeBookmark(_ bookmark: HouseBookmark) {
        if case .live(let live) = activeTable, live.bookmark.id == bookmark.id {
            leaveActiveTable()
        }
        try? liveClient.clearToken(for: bookmark.origin, housePath: bookmark.housePath)
        liveClient.clearKnock(for: bookmark.origin, housePath: bookmark.housePath)
        bookmarkStore.remove(id: bookmark.id)
        savedHouses = bookmarkStore.load()
        houseLiveStatus.removeValue(forKey: bookmark.id)
        housePresence.removeValue(forKey: bookmark.id)
    }

    func renameBookmark(_ bookmark: HouseBookmark, to newName: String?) {
        bookmarkStore.rename(id: bookmark.id, to: newName)
        savedHouses = bookmarkStore.load()
    }

    private func updateHouseName(id: String, to name: String) {
        bookmarkStore.updateHouseName(id: id, to: name)
        savedHouses = bookmarkStore.load()
    }

    // MARK: - Private Live Room Wiring

    private func waitForHost(
        invite: ParsedInviteLink, admissionID: String, claimToken: String
    ) async throws -> String? {
        while !Task.isCancelled {
            try await Task.sleep(for: .seconds(2))
            do {
                let poll = try await liveClient.pollAdmission(
                    origin: invite.origin, housePath: invite.housePath,
                    admissionID: admissionID, claimToken: claimToken
                )
                try Task.checkCancellation()
                if poll.isAdmitted, let token = poll.sessionToken, !token.isEmpty { return token }
                if poll.isDenied {
                    doorway?.stage = .ended("The host declined this request. Check with them before trying again.")
                    return nil
                }
            } catch LiveHouseError.networkError {
                continue
            } catch LiveHouseError.httpError(statusCode: 404, _) {
                liveClient.clearKnock(for: invite.origin, housePath: invite.housePath)
                if !Task.isCancelled { doorway?.stage = .ended("This request has ended. Ask your host for a fresh invitation.") }
                return nil
            }
        }
        return nil
    }

    private func connectLiveRoom(
        bookmark: HouseBookmark,
        token: String,
        fallbackInvite: ParsedInviteLink,
        gameID: String?
    ) async {
        do {
            let snapshot = try await readAtDoor(bookmark.origin) {
                try await self.liveClient.fetchHouse(
                    origin: bookmark.origin, housePath: bookmark.housePath, token: token
                )
            }
            try Task.checkCancellation()
            guard fallbackInvite.isHouseDoorway || gameID == snapshot.gameID else {
                doorway?.stage = .ended("The game changed. Open the latest invitation to join.")
                return
            }
            if fallbackInvite.privateSeatToken != nil {
                try liveClient.saveToken(token, for: bookmark.origin, housePath: bookmark.housePath)
            }
            doorwayTask = nil
            stopLiveRoomTasks()
            aiLoopTask?.cancel()
            aiLoopTask = nil
            let wantsExternal = personalPrefs.videoLayout == .externalCall
            let wantsAudioOnly = personalPrefs.videoLayout == .audioOnly
            let room = LiveHouseRoomState(
                bookmark: bookmark,
                audioEnabled: !wantsExternal && personalPrefs.autoJoinAudio,
                videoEnabled: !wantsExternal && !wantsAudioOnly && personalPrefs.autoJoinCamera
            )
            room.inExternalCall = wantsExternal
            await joinTable(room, snapshot: snapshot, token: token)
        } catch LiveHouseError.unauthorized {
            guard !Task.isCancelled else { return }
            if fallbackInvite.privateSeatToken == nil {
                try? liveClient.clearToken(for: bookmark.origin, housePath: bookmark.housePath)
            }
            if fallbackInvite.privateSeatToken == nil, !fallbackInvite.inviteCode.isEmpty {
                beginJoinFlow(from: fallbackInvite, asNewGuest: true)
            } else {
                doorway?.stage = .ended("Your seat link has expired. Ask the host for a fresh one.")
            }
        } catch {
            if !Task.isCancelled { doorway?.stage = .failed(connectionHint(bookmark.origin)) }
        }
    }

    private func joinTable(_ room: LiveHouseRoomState, snapshot: HouseSnapshotResponse, token: String) async {
        let bookmark = room.bookmark
        room.restore(snapshot)

        if !room.isCloudHosted, bookmark.reportedHouseName != snapshot.houseName {
            updateHouseName(id: bookmark.id, to: snapshot.houseName)
        }

        activeTable = .live(room)
        doorway = nil
        if navigationPath.last != .table {
            navigationPath.append(.table)
        }

        if let mySeat = snapshot.yourSeatID {
            videoManager.configure(
                mySeatID: mySeat,
                iceServers: snapshot.iceServers,
                lowBandwidth: personalPrefs.preferLowBandwidth
            )
        }

        let stream = await liveConnection.connect(
            origin: bookmark.origin,
            housePath: bookmark.housePath,
            token: token
        )
        guard case .live(let active) = activeTable, active === room else { return }
        observeSeat(room, token: token, events: stream)

        await videoManager.join(
            audioEnabled: room.audioEnabled,
            videoEnabled: room.videoEnabled,
            inExternalCall: room.inExternalCall
        )
        guard case .live(let current) = activeTable, current === room else { return }
        refreshLocalMedia(room)
        videoManager.syncOnlinePeers(room.onlineSeatIDs)
        try? await liveConnection.sendMediaState(
            audioEnabled: room.audioEnabled,
            videoEnabled: room.videoEnabled,
            inExternalCall: room.inExternalCall
        )
    }

    private func observeSeat(_ room: LiveHouseRoomState, token: String, events: AsyncStream<LiveHouseEvent>) {
        let client = liveClient
        let connection = liveConnection
        let bookmark = room.bookmark
        liveEventTask = Task { @MainActor [weak self, weak room] in
            var stream = events
            while !Task.isCancelled {
                for await event in stream {
                    guard !Task.isCancelled, let self, let room else { return }
                    self.handleLiveEvent(event, for: room)
                }
                guard !Task.isCancelled, let room, case .failed = room.connectionState else { return }
                room.onlineSeatIDs = []
                self?.videoManager.syncOnlinePeers([])

                // A host can reopen the same saved house while we're still at the
                // table. Verify this chair before reattaching, without joining again.
                var delay = 1
                while !Task.isCancelled {
                    do {
                        try await Task.sleep(for: .seconds(delay))
                        let snapshot = try await client.fetchHouse(
                            origin: bookmark.origin, housePath: bookmark.housePath, token: token
                        )
                        guard !Task.isCancelled, case .live(let current) = self?.activeTable,
                              current === room else { return }
                        guard snapshot.yourSeatID == room.yourSeatID else { throw LiveHouseError.unauthorized }
                        room.restore(snapshot)
                        stream = await connection.connect(
                            origin: bookmark.origin, housePath: bookmark.housePath, token: token
                        )
                        break
                    } catch LiveHouseError.unauthorized, LiveHouseError.httpError(statusCode: 403, _) {
                        guard !Task.isCancelled else { return }
                        try? client.clearToken(for: bookmark.origin, housePath: bookmark.housePath)
                        if room.isCloudHosted {
                            self?.cloudSubscriptions.markSubscriptionInactiveFromServer()
                            self?.stopLiveRoomTasks()
                            self?.activeTable = nil
                            if self?.navigationPath.last == .table {
                                self?.navigationPath.removeLast()
                            }
                            self?.openAlwaysOnDetail()
                        } else {
                            self?.leaveTableAndOpenJoin()
                            self?.inviteErrorMessage = "This seat is no longer on this device. Ask the host for a fresh invitation."
                        }
                        return
                    } catch {
                        delay = min(delay * 2, 10)
                    }
                }
            }
        }
    }

    private func handleLiveEvent(_ event: LiveHouseEvent, for room: LiveHouseRoomState) {
        switch event {
        case .stateChanged(let state):
            room.connectionState = state
        case .message(let msg):
            switch msg {
            case .adminChanged:
                Task { try? await refreshHostInfo(room) }
            case .houseState(let state):
                let changedGame = room.gameID != state.gameID
                let finished = state.activeGame?.finished == true && room.activeGame?.finished != true
                room.receive(state)
                let admin = room.seats.first { $0.id == room.yourSeatID }?.role.canManageHouse ?? room.isAdmin
                if admin != room.isAdmin || changedGame || finished {
                    room.isAdmin = admin
                    Task { try? await refreshHostInfo(room) }
                }
                if let mySeat = state.yourSeatID {
                    videoManager.configure(
                        mySeatID: mySeat,
                        iceServers: state.iceServers,
                        lowBandwidth: personalPrefs.preferLowBandwidth
                    )
                }
                videoManager.syncOnlinePeers(state.onlineSeatIDs)
            case .gameView(let view):
                guard room.gameID != nil, room.hasSeat, room.isPlaying(view),
                      room.invitation?.game == view.kind else { return }
                if !view.finished { room.viewingLobby = false }
                room.activeGame = view
                room.lastError = nil
            case .peerPresence(let onlineIDs):
                room.onlineSeatIDs = onlineIDs
                videoManager.syncOnlinePeers(onlineIDs)
            case .actionRejected(let code, let message):
                if shouldAbsorbAutoAdvanceRejection(code: code, for: room) {
                    lastLiveAutoAdvance = nil
                } else {
                    room.lastError = message
                    lastActionFailureNonce += 1
                }
            case let .signal(fromSeat, payload):
                videoManager.handleSignal(fromSeat: fromSeat, payload: payload)
            case .pong, .chatNote:
                break
            }
        }
    }

    private func shouldAbsorbAutoAdvanceRejection(code: String, for room: LiveHouseRoomState) -> Bool {
        guard let pending = lastLiveAutoAdvance,
              pending.gameID == room.gameID,
              Self.benignAutoAdvanceRejectionCodes.contains(code),
              pending.submittedAt.duration(to: ContinuousClock.now) < .seconds(3.5)
        else {
            return false
        }
        return true
    }

    private func stopLiveRoomTasks() {
        // Cancelling this stream disconnects only its own socket. A later connect
        // replaces the previous socket synchronously on the connection actor.
        liveEventTask?.cancel()
        liveEventTask = nil
        lastLiveAutoAdvance = nil
        videoManager.leave()
    }
}
