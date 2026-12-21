import Foundation
import Observation
import FCHMobileCore
#if canImport(AVFoundation)
import AVFoundation
#endif
#if canImport(UIKit)
import UIKit
#endif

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

/// Native live house doorway flow (replaces legacy WebView doorway).
struct DoorwayContext: Equatable, Identifiable {
    enum Stage: Equatable {
        case loadingInfo
        case readyToEnter(houseName: String, requiresHostAdmission: Bool)
        case submitting
        case waitingForHost(houseName: String, admissionID: String, claimToken: String)
        case connecting(houseName: String)
        case failed(String)
    }

    let id = UUID()
    let invite: ParsedInviteLink
    var stage: Stage
}

/// Live multiplayer session state driven purely over native HTTP + WebSocket (`LiveHouseClient` & `LiveHouseConnection`).
@MainActor
@Observable
final class LiveHouseRoomState {
    let bookmark: HouseBookmark
    var houseName: String
    var yourSeatID: String?
    var isAdmin: Bool = false
    var isCloudHosted: Bool = false
    var hostedHouseID: String?
    var bundleURL: URL?
    var inviteURL: URL?
    var pending: [PendingAdmissionItem] = []
    var askFirst = false

    func refreshHostInfo(_ snapshot: HouseSnapshotResponse) {
        isAdmin = snapshot.isAdmin
        inviteURL = snapshot.inviteURL.flatMap(URL.init(string:))
        pending = snapshot.pendingAdmissions
        askFirst = snapshot.requireHostAdmission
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

    // Live native WebRTC family video & voice manager (wired to host signal channel)
    let videoManager = LiveVideoManager()

    // StoreKit 2 Always-on house subscription & relay provisioning manager
    let cloudSubscriptions: CloudSubscriptionManager

    // Optional deterministic snapshot override for full-screen Store/Admin verification renders
    var activeSnapshotOverride: AppSnapshotFixture? = nil

    // Active table (either offline solo Rust engine OR live family house over WebSocket)
    private(set) var activeTable: ActiveTableMode?

    // Sheets
    var showPrefsSheet: Bool = false
    var showQRScanner: Bool = false

    private var skipNetworkProbing: Bool = false
    private var aiLoopTask: Task<Void, Never>?
    private var liveEventTask: Task<Void, Never>?
    private var admissionPollTask: Task<Void, Never>?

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
        configureCallAudioSession()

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
            room.isAdmin = true
            room.isCloudHosted = true
            room.hostedHouseID = record.houseID
            room.bundleURL = record.bundleURLObject
            room.inviteURL = record.inviteURLObject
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
        if let record = await cloudSubscriptions.purchase(houseName: "Sunday House", hostName: hostName) {
            await openProvisionedCloudHouse(record)
        }
    }

    func restoreAlwaysOnHouse() async {
        let hostName = humanDisplayName == "You" ? "Host" : humanDisplayName
        if let record = await cloudSubscriptions.restorePurchases(houseName: "Sunday House", hostName: hostName) {
            await openProvisionedCloudHouse(record)
        }
    }

    func openHostedCloudHouse() {
        guard let record = cloudSubscriptions.activeHostedHouse else {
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
        room.yourSeatID = "seat_host"
        room.isAdmin = true
        room.isCloudHosted = true
        room.hostedHouseID = record.houseID
        room.bundleURL = record.bundleURLObject
        room.inviteURL = record.inviteURLObject
        room.connectionMode = "managed_cloud"
        room.seats = [
            PublicSeatWire(id: "seat_host", name: humanDisplayName, role: .host),
        ]
        room.onlineSeatIDs = ["seat_host"]

        activeTable = .live(room)
        if navigationPath.last == .alwaysOnHouse {
            navigationPath.removeLast()
        }
        if navigationPath.last != .table {
            navigationPath.append(.table)
        }

        guard !skipNetworkProbing else {
            room.connectionState = .connected
            return
        }

        // Attempt live WebSocket sync with the provisioned ManagedHouseRoom
        let stream = await liveConnection.connect(
            origin: origin,
            housePath: housePath,
            token: record.adminToken
        )
        liveEventTask?.cancel()
        liveEventTask = Task { @MainActor [weak self, weak room] in
            for await event in stream {
                guard !Task.isCancelled, let self, let room else { break }
                self.handleLiveEvent(event, for: room)
            }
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
        var (seats, human) = kind.defaultSoloSeats(humanName: humanDisplayName)
        if kind == .pitch && rules.seats == 4 { seats.removeLast() }
        if seats.filter({ $0 == human }).count > 1 {
            // Solo seat IDs double as visible names. Keep the player's own name.
            for i in seats.indices.dropFirst() where seats[i] == human { seats[i] += " 2" }
        }
        do {
            let solo = try SoloTableSession(
                kind: kind, humanName: human, seatIDs: seats, humanSeatID: human,
                rules: rules.payload, seed: seed
            )
            if case .live = activeTable { stopLiveRoomTasks() }
            aiLoopTask?.cancel()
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

    func switchSoloGame(to kind: GameKind) {
        startSoloGame(kind)
    }

    func restartSoloGame() {
        guard case .solo(let solo) = activeTable else { return }
        aiLoopTask?.cancel()
        aiLoopTask = nil
        do {
            try solo.reset()
            scheduleSoloAILoop(for: solo)
        } catch {
            soloError = error.localizedDescription
        }
    }

    func submitTableAction(_ action: JSONValue) {
        switch activeTable {
        case .solo(let solo):
            if solo.submitHumanAction(action) {
                scheduleSoloAILoop(for: solo)
            }
        case .live(let live):
            let expectedVersion = live.activeGame?.version
            Task { [weak self] in
                guard let self else { return }
                do {
                    try await self.liveConnection.sendGameAction(
                        action,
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
                                token: token,
                                action: action,
                                expectedVersion: expectedVersion
                            )
                            live.activeGame = updated
                            live.lastError = nil
                        } catch {
                            live.lastError = error.localizedDescription
                        }
                    } else {
                        live.lastError = error.localizedDescription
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
        stopLiveRoomTasks()
        activeTable = nil
        if navigationPath.last == .table {
            navigationPath.removeLast()
        }
    }

    func leaveTableAndOpenJoin() {
        aiLoopTask?.cancel()
        aiLoopTask = nil
        stopLiveRoomTasks()
        activeTable = nil
        navigationPath = [.joinTable]
    }

    private func scheduleSoloAILoop(for solo: SoloTableSession) {
        guard !skipNetworkProbing else { return }
        aiLoopTask?.cancel()

        if solo.kind.isRealtime {
            aiLoopTask = Task { @MainActor [weak self, weak solo] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(1150))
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
                    let collecting = pitch?.lastTrick != nil && pitch?.currentTrick.isEmpty == true
                    let delay = collecting ? PitchPace.nextLead : pitch == nil ? 460 : solo.view.phase == "play" ? 1350 : 900
                    try? await Task.sleep(for: .milliseconds(delay))
                    guard !Task.isCancelled else { return }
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
        await withTaskGroup(of: (String, HouseLivePresence).self) { group in
            for bookmark in houses {
                let id = bookmark.id
                let origin = bookmark.origin
                let path = bookmark.housePath
                group.addTask {
                    do {
                        let status = try await client.probeStatus(origin: origin, housePath: path, timeout: 3.5)
                        return (
                            id,
                            HouseLivePresence(
                                status: status.online ? .online : .offline,
                                houseName: status.houseName,
                                activeGame: status.activeGame,
                                seatedNames: status.seatedNames
                            )
                        )
                    } catch {
                        return (id, HouseLivePresence(status: .offline))
                    }
                }
            }
            for await (id, presence) in group {
                houseLiveStatus[id] = presence.status
                housePresence[id] = presence
                if let name = presence.houseName, !name.isEmpty,
                   let idx = savedHouses.firstIndex(where: { $0.id == id }),
                   savedHouses[idx].name == savedHouses[idx].origin.host
                {
                    renameBookmark(savedHouses[idx], to: name)
                }
            }
        }
    }

    // MARK: - Native Invite Parsing, Doorway & Live Room Connection

    func handleIncomingURL(_ url: URL) {
        do {
            let parsed = try InviteLinkParser.parse(url)
            beginJoinFlow(from: parsed)
        } catch {
            inviteErrorMessage = error.localizedDescription
            openJoinTable()
        }
    }

    func joinFromInput() {
        inviteErrorMessage = nil
        do {
            let parsed = try InviteLinkParser.parse(inviteInput)
            inviteInput = ""
            beginJoinFlow(from: parsed)
        } catch {
            inviteErrorMessage = error.localizedDescription
        }
    }

    func beginJoinFlow(from parsed: ParsedInviteLink) {
        inviteErrorMessage = nil
        admissionPollTask?.cancel()
        admissionPollTask = nil

        // If we already hold a Keychain seat token for this exact house, try reconnecting directly first!
        if let savedToken = liveClient.savedToken(for: parsed.origin, housePath: parsed.housePath),
           !savedToken.isEmpty
        {
            let bookmark = bookmarkStore.recordVisit(from: parsed)
            savedHouses = bookmarkStore.load()
            openJoinTable()
            doorway = DoorwayContext(invite: parsed, stage: .connecting(houseName: bookmark.name))
            Task { [weak self] in
                await self?.connectLiveRoom(bookmark: bookmark, token: savedToken, fallbackInvite: parsed)
            }
            return
        }

        openJoinTable()
        doorway = DoorwayContext(invite: parsed, stage: .loadingInfo)
        Task { [weak self] in
            guard let self else { return }
            do {
                let info = try await self.liveClient.fetchInviteInfo(
                    origin: parsed.origin,
                    housePath: parsed.housePath,
                    code: parsed.inviteCode
                )
                guard info.usable else {
                    self.doorway?.stage = .failed("This invite link has expired or been replaced. Ask your host for a fresh one.")
                    return
                }
                self.doorway?.stage = .readyToEnter(
                    houseName: info.houseName,
                    requiresHostAdmission: info.requireHostAdmission
                )
            } catch {
                self.doorway?.stage = .failed(
                    "Could not reach that family computer right now. Make sure the host has their table open, then try again."
                )
            }
        }
    }

    func confirmDoorwayJoin(guestName: String) {
        guard let ctx = doorway else { return }
        let cleaned = PersonalPrefs.sanitizeDisplayName(guestName)
        let finalName = cleaned.isEmpty ? "Guest" : cleaned
        if personalPrefs.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            personalPrefs.displayName = finalName
        }

        let houseName: String
        if case .readyToEnter(let name, _) = ctx.stage {
            houseName = name
        } else {
            houseName = ctx.invite.origin.host
        }

        doorway?.stage = .submitting
        let invite = ctx.invite
        Task { [weak self] in
            guard let self else { return }
            do {
                let outcome = try await self.liveClient.joinHouse(
                    origin: invite.origin,
                    housePath: invite.housePath,
                    code: invite.inviteCode,
                    guestName: finalName
                )
                switch outcome {
                case .seated(let creds):
                    let bookmark = self.bookmarkStore.recordVisit(from: invite, name: houseName)
                    self.savedHouses = self.bookmarkStore.load()
                    self.doorway?.stage = .connecting(houseName: bookmark.name)
                    await self.connectLiveRoom(bookmark: bookmark, token: creds.sessionToken, fallbackInvite: nil)
                case let .pending(admissionID, claimToken):
                    self.doorway?.stage = .waitingForHost(
                        houseName: houseName,
                        admissionID: admissionID,
                        claimToken: claimToken
                    )
                    self.startPollingAdmission(
                        invite: invite,
                        houseName: houseName,
                        admissionID: admissionID,
                        claimToken: claimToken
                    )
                }
            } catch {
                self.doorway?.stage = .failed(error.localizedDescription)
            }
        }
    }

    func cancelDoorway() {
        admissionPollTask?.cancel()
        admissionPollTask = nil
        doorway = nil
    }

    func openSavedBookmark(_ bookmark: HouseBookmark) {
        inviteErrorMessage = nil
        if let token = liveClient.savedToken(for: bookmark.origin, housePath: bookmark.housePath),
           !token.isEmpty
        {
            Task { [weak self] in
                await self?.connectLiveRoom(bookmark: bookmark, token: token, fallbackInvite: nil)
            }
        } else if let entryURL = bookmark.entryURL, let parsed = try? InviteLinkParser.parse(entryURL) {
            beginJoinFlow(from: parsed)
        } else {
            inviteErrorMessage = "Ask your host for a fresh invite link to sit back down at \(bookmark.name)."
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

    private func refreshHostInfo(_ room: LiveHouseRoomState) async throws {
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

    func startLiveGame(_ kind: GameKind) {
        guard case .live(let live) = activeTable, live.isAdmin else { return }
        Task { [weak self] in
            guard let self else { return }
            do {
                let firstDeal = live.savedRules[kind.rawValue] == nil ? live.setup(for: kind).payload : nil
                try await self.liveConnection.sendStartGame(game: kind, rules: firstDeal)
            } catch {
                live.lastError = error.localizedDescription
            }
        }
    }

    func updateLiveMediaState(audio: Bool? = nil, video: Bool? = nil, externalCall: Bool? = nil) {
        guard case .live(let live) = activeTable else { return }
        if let audio { live.audioEnabled = audio }
        if let video { live.videoEnabled = video }
        if let externalCall { live.inExternalCall = externalCall }
        let a = live.audioEnabled
        let v = live.videoEnabled
        let e = live.inExternalCall
        Task { [weak self] in
            guard let self else { return }
            await self.videoManager.updateMediaState(audioEnabled: a, videoEnabled: v, inExternalCall: e)
            live.audioEnabled = self.videoManager.localAudioEnabled
            live.videoEnabled = self.videoManager.localVideoEnabled
            try? await self.liveConnection.sendMediaState(
                audioEnabled: self.videoManager.localAudioEnabled,
                videoEnabled: self.videoManager.localVideoEnabled,
                inExternalCall: self.videoManager.inExternalCall
            )
        }
    }

    func removeBookmark(_ bookmark: HouseBookmark) {
        if case .live(let live) = activeTable, live.bookmark.id == bookmark.id {
            leaveActiveTable()
        }
        try? liveClient.clearToken(for: bookmark.origin, housePath: bookmark.housePath)
        bookmarkStore.remove(id: bookmark.id)
        savedHouses = bookmarkStore.load()
        houseLiveStatus.removeValue(forKey: bookmark.id)
        housePresence.removeValue(forKey: bookmark.id)
    }

    func renameBookmark(_ bookmark: HouseBookmark, to newName: String) {
        bookmarkStore.rename(id: bookmark.id, to: newName)
        savedHouses = bookmarkStore.load()
        if case .live(let live) = activeTable, live.bookmark.id == bookmark.id {
            live.houseName = newName
        }
    }

    // MARK: - Private Live Room Wiring

    private func startPollingAdmission(
        invite: ParsedInviteLink,
        houseName: String,
        admissionID: String,
        claimToken: String
    ) {
        admissionPollTask?.cancel()
        admissionPollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, let self else { return }
                do {
                    let poll = try await self.liveClient.pollAdmission(
                        origin: invite.origin,
                        housePath: invite.housePath,
                        admissionID: admissionID,
                        claimToken: claimToken
                    )
                    if poll.isAdmitted, let token = poll.sessionToken, !token.isEmpty {
                        let bookmark = self.bookmarkStore.recordVisit(from: invite, name: houseName)
                        self.savedHouses = self.bookmarkStore.load()
                        self.doorway?.stage = .connecting(houseName: bookmark.name)
                        await self.connectLiveRoom(bookmark: bookmark, token: token, fallbackInvite: nil)
                        return
                    } else if poll.isDenied {
                        self.doorway?.stage = .failed("The host did not admit this request.")
                        return
                    }
                } catch {
                    // Keep polling softly on transient blips
                }
            }
        }
    }

    private func connectLiveRoom(
        bookmark: HouseBookmark,
        token: String,
        fallbackInvite: ParsedInviteLink?
    ) async {
        stopLiveRoomTasks()
        aiLoopTask?.cancel()
        aiLoopTask = nil

        do {
            let snapshot = try await liveClient.fetchHouse(
                origin: bookmark.origin,
                housePath: bookmark.housePath,
                token: token
            )
            let wantsExternal = personalPrefs.videoLayout == .externalCall
            let wantsAudioOnly = personalPrefs.videoLayout == .audioOnly
            let room = LiveHouseRoomState(
                bookmark: bookmark,
                audioEnabled: !wantsExternal && personalPrefs.autoJoinAudio,
                videoEnabled: !wantsExternal && !wantsAudioOnly && personalPrefs.autoJoinCamera
            )
            room.inExternalCall = wantsExternal
            room.houseName = snapshot.houseName
            room.yourSeatID = snapshot.yourSeatID
            room.refreshHostInfo(snapshot)
            room.connectionMode = snapshot.connectionMode
            room.seats = snapshot.seats
            room.onlineSeatIDs = snapshot.onlineSeatIDs
            room.savedRules = snapshot.savedRules
            room.defaultGame = snapshot.defaultGame
            room.activeGame = snapshot.activeGame

            if bookmark.name != snapshot.houseName {
                renameBookmark(bookmark, to: snapshot.houseName)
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
            liveEventTask = Task { @MainActor [weak self, weak room] in
                for await event in stream {
                    guard !Task.isCancelled, let self, let room else { break }
                    self.handleLiveEvent(event, for: room)
                }
            }

            await videoManager.join(
                audioEnabled: room.audioEnabled,
                videoEnabled: room.videoEnabled,
                inExternalCall: room.inExternalCall
            )
            room.audioEnabled = videoManager.localAudioEnabled
            room.videoEnabled = videoManager.localVideoEnabled
            videoManager.syncOnlinePeers(room.onlineSeatIDs)
            try? await liveConnection.sendMediaState(
                audioEnabled: room.audioEnabled,
                videoEnabled: room.videoEnabled,
                inExternalCall: room.inExternalCall
            )
        } catch LiveHouseError.unauthorized {
            try? liveClient.clearToken(for: bookmark.origin, housePath: bookmark.housePath)
            if let fallbackInvite {
                // Saved token expired; fall back cleanly to normal doorway with the invite link!
                beginJoinFlow(from: fallbackInvite)
            } else {
                inviteErrorMessage = "Your seat expired. Scan the QR code or paste a fresh invite link."
                doorway = nil
            }
        } catch {
            if doorway != nil {
                doorway?.stage = .failed(error.localizedDescription)
            } else {
                inviteErrorMessage = "Could not connect to \(bookmark.name). Make sure your host’s computer is open."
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
                room.houseName = state.houseName
                room.yourSeatID = state.yourSeatID
                room.connectionMode = state.connectionMode
                room.seats = state.seats
                if let me = room.seats.first(where: { $0.id == room.yourSeatID }),
                   me.role.canManageHouse != room.isAdmin {
                    room.isAdmin = me.role.canManageHouse
                    Task { try? await refreshHostInfo(room) }
                }
                room.onlineSeatIDs = state.onlineSeatIDs
                room.defaultGame = state.defaultGame
                room.savedRules = state.savedRules
                room.activeGame = state.activeGame
                room.lastError = nil
                if let mySeat = state.yourSeatID {
                    videoManager.configure(
                        mySeatID: mySeat,
                        iceServers: state.iceServers,
                        lowBandwidth: personalPrefs.preferLowBandwidth
                    )
                }
                videoManager.syncOnlinePeers(state.onlineSeatIDs)
            case .gameView(let view):
                if room.activeGame?.kind != view.kind, let rules = view.state["rules"] {
                    room.savedRules[view.kind.rawValue] = rules
                }
                room.activeGame = view
                room.lastError = nil
            case .peerPresence(let onlineIDs):
                room.onlineSeatIDs = onlineIDs
                videoManager.syncOnlinePeers(onlineIDs)
            case .actionRejected(_, let message):
                room.lastError = message
            case let .signal(fromSeat, payload):
                videoManager.handleSignal(fromSeat: fromSeat, payload: payload)
            case .pong, .chatNote:
                break
            }
        }
    }

    private func stopLiveRoomTasks() {
        liveEventTask?.cancel()
        liveEventTask = nil
        admissionPollTask?.cancel()
        admissionPollTask = nil
        videoManager.leave()
        let conn = liveConnection
        Task { await conn.disconnect() }
    }

    private func configureCallAudioSession() {
        #if canImport(UIKit) && canImport(AVFoundation)
        let session = AVAudioSession.sharedInstance()
        do {
            #if compiler(>=6.2)
            let bluetoothHFP: AVAudioSession.CategoryOptions = .allowBluetoothHFP
            #else
            let bluetoothHFP: AVAudioSession.CategoryOptions = .allowBluetooth
            #endif
            try session.setCategory(
                .playAndRecord,
                mode: .videoChat,
                options: [.defaultToSpeaker, bluetoothHFP, .allowBluetoothA2DP, .mixWithOthers]
            )
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            // Audio session configuration can be deferred when restricted.
        }
        #endif
    }
}
