import SwiftUI
import FCHMobileCore

struct TableMenuAction: Identifiable {
    let id: String
    let title: String
    let icon: String
    var detail: String? = nil
    var destructive: Bool = false
    var confirmTitle: String? = nil
    var confirmMessage: String? = nil
    var confirmActionLabel: String? = nil
    var perform: () -> Void
}

@MainActor
@Observable
final class TableMenuExtras {
    var onStartNewGame: (() -> Void)? = nil
    var gameActions: [TableMenuAction] = []
    var isOverlayPresented: Bool = false
    var isLocalOverlayPresented: Bool = false
    var actionFailureNonce: Int = 0
}

struct TableRoomView: View {
    @Bindable var session: HouseSessionModel
    @Environment(\.dismiss) private var dismiss
    @State private var menuExtras = TableMenuExtras()
    @State private var toastCenter = TableToastCenter()
    @State private var showTableMenu = false
    @State private var showScores = false
    @State private var tilesFullBoard = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var review: PitchTrickReview?
    @State private var afterMenu: (() -> Void)?
    private struct SheetRoom: Identifiable {
        let id = UUID()
        let room: LiveHouseRoomState
    }

    @State private var houseSheetRoom: SheetRoom?
    @State private var showLobbyRules = false
    @State private var openGamesRoom: SheetRoom?
    @State private var answeringKnock = false
    @State private var dismissedSoloError: String?

    private var currentGameKind: GameKind? { session.tableSnapshot?.kind }

    private var liveRoom: LiveHouseRoomState? {
        if case .live(let room) = session.activeTable { return room }
        return nil
    }

    private var soloErrorText: String? {
        if case .solo(let solo) = session.activeTable { return solo.lastError }
        return nil
    }

    private func openHouseSheet(for room: LiveHouseRoomState) {
        guard case .live(let active) = session.activeTable, active === room, room.isAdmin else { return }
        houseSheetRoom = SheetRoom(room: room)
    }

    private func openGamesSheet(for room: LiveHouseRoomState) {
        guard room.isAdmin, room.gameID == nil else { return }
        openGamesRoom = SheetRoom(room: room)
    }

    private var tableSeats: TableSeatFormatting {
        if case .live(let room) = session.activeTable { return TableSeatFormatting(room.seats) }
        return TableSeatFormatting()
    }

    private var isAnyTableOverlayOpen: Bool {
        showTableMenu
            || showScores
            || review != nil
            || houseSheetRoom != nil
            || openGamesRoom != nil
            || showLobbyRules
            || session.showPrefsSheet
            || session.showCloudSetupSheet
            || session.incomingInvite != nil
    }

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            switch session.activeTable {
            case .solo(let solo):
                VStack(spacing: 0) {
                    tableHeader(profile: profile, room: nil)
                    gameCanvas(snapshot: solo.view, seatID: solo.humanSeatID, presence: .solo)
                        .id(ObjectIdentifier(solo))
                        .overlay(alignment: .top) {
                            gameplayToastOverlay(
                                error: (solo.lastError != dismissedSoloError) ? solo.lastError : nil,
                                onDismissError: { dismissedSoloError = solo.lastError },
                                room: nil
                            )
                        }
                }
                .background { tableGround }
            case .live(let room):
                if let view = room.activeGame, room.isPlaying(view) {
                    VStack(spacing: 0) {
                        tableHeader(profile: profile, room: room)
                        gameCanvas(
                            snapshot: view,
                            seatID: room.yourSeatID ?? view.seat ?? session.humanDisplayName,
                            presence: TablePresenceContext(
                                isSolo: false, onlineSeatIDs: Set(room.onlineSeatIDs),
                                videoEnabled: room.videoEnabled, audioEnabled: room.audioEnabled,
                                inExternalCall: room.inExternalCall, houseName: room.houseName,
                                peerMediaStates: session.videoManager.peerMediaStates
                            )
                        )
                        .id(room.gameID)
                        .overlay(alignment: .top) {
                            VStack(spacing: 6) {
                                gameplayToastOverlay(
                                    error: room.lastError,
                                    onDismissError: { room.lastError = nil },
                                    room: room
                                )
                                if let bridge = view.bridgeState(), let proposal = bridge.pendingUndo {
                                    BridgeTakeback(session: session, proposal: proposal, legal: bridge.legal)
                                }
                            }
                        }
                        if view.finished && view.kind != .pitch {
                            Button(room.isAdmin ? "Next game" : "Back to everyone") {
                                HouseHaptics.light()
                                session.returnToLobbyAfterGame()
                            }
                            .buttonStyle(InvitationButton())
                            .frame(maxWidth: 400)
                            .padding(.horizontal, 16).padding(.bottom, 10)
                        }
                    }
                    .background { tableGround }
                } else {
                    liveLobbyView(room, profile: profile)
                }
            case .none:
                Button("Home") { dismiss() }.buttonStyle(RoomButton())
            }
        }
        .environment(\.tableSeats, tableSeats)
        .environment(session.videoManager)
        .environment(menuExtras)
        .environment(toastCenter)
        .onAppear {
            if case .solo = session.activeTable {
                menuExtras.onStartNewGame = { session.restartSoloGame() }
            }
        }
        .onChange(of: liveRoom?.gameID) { _, newGameID in
            showTableMenu = false
            houseSheetRoom = nil
            showLobbyRules = false
            showScores = false
            tilesFullBoard = false
            menuExtras.gameActions = []
            menuExtras.isLocalOverlayPresented = false
            toastCenter.clear(resetKey: true)
            if newGameID != nil { openGamesRoom = nil }
            review = nil
        }
        .onChange(of: currentGameKind) { _, _ in
            menuExtras.gameActions = []
            menuExtras.isLocalOverlayPresented = false
            toastCenter.clear(resetKey: true)
        }
        .onChange(of: liveRoom?.isAdmin) { _, isAdmin in
            if isAdmin != true {
                houseSheetRoom = nil
                openGamesRoom = nil
            }
        }
        .onChange(of: soloErrorText) { _, next in
            if next != dismissedSoloError {
                dismissedSoloError = nil
            }
        }
        .onChange(of: showScores) { _, isOpen in
            if isOpen {
                session.pauseSoloForMenu()
            }
        }
        .onChange(of: isAnyTableOverlayOpen, initial: true) { _, isOpen in
            menuExtras.isOverlayPresented = isOpen || menuExtras.isLocalOverlayPresented
        }
        .onChange(of: menuExtras.isLocalOverlayPresented) { _, isOpen in
            menuExtras.isOverlayPresented = isAnyTableOverlayOpen || isOpen
            if isOpen {
                session.pauseSoloForMenu()
            } else if !isAnyTableOverlayOpen {
                session.resumeSoloAfterMenu()
            }
        }
        .onChange(of: session.lastActionFailureNonce, initial: true) { _, nonce in
            menuExtras.actionFailureNonce = nonce
        }
        .alert(session.activeTable?.isSolo == true ? "End this solo game?" : "Leave this table?",
               isPresented: Binding(get: { session.incomingInvite != nil },
                                    set: { if !$0 { session.incomingInvite = nil } }),
               presenting: session.incomingInvite) { invite in
            Button("Open invitation", role: .destructive) {
                session.leaveActiveTable()
                session.beginJoinFlow(from: invite)
            }
            Button("Stay", role: .cancel) {}
        } message: { _ in
            Text(session.activeTable?.isSolo == true ? "You’ll lose your current score and open the invitation."
                 : "You’ll leave the current call and open the invitation.")
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden()
        #endif
        .sheet(isPresented: $showTableMenu, onDismiss: {
            let pending = afterMenu
            afterMenu = nil
            pending?()
            if !isAnyTableOverlayOpen && !menuExtras.isLocalOverlayPresented {
                session.resumeSoloAfterMenu()
            }
        }) {
            TableMenuSheet(session: session) { action in
                afterMenu = action
                showTableMenu = false
            }
            .environment(\.tableSeats, tableSeats)
            .environment(\.personalPrefs, session.personalPrefs)
            .environment(menuExtras)
        }
        .sheet(item: $review, onDismiss: {
            if !isAnyTableOverlayOpen && !menuExtras.isLocalOverlayPresented {
                session.resumeSoloAfterMenu()
            }
        }) { $0 }
        .sheet(isPresented: $showScores, onDismiss: {
            if !isAnyTableOverlayOpen && !menuExtras.isLocalOverlayPresented {
                session.resumeSoloAfterMenu()
            }
        }) {
            TableScoresSheet(session: session).environment(\.tableSeats, tableSeats)
        }
        .sheet(item: $openGamesRoom) { target in
            if target.room.isAdmin, target.room.gameID == nil {
                LiveGameShelf(room: target.room, prefs: session.personalPrefs) { game in
                    openGamesRoom = nil
                    session.changeGame(.invitation(game: game), in: target.room)
                }
            } else {
                RoomSheet(title: "Open a game", onFinish: { openGamesRoom = nil }) {
                    Text("A game is already open.")
                        .foregroundStyle(Room.muted)
                        .padding(.top, 16)
                }
            }
        }
        .sheet(item: $houseSheetRoom) { target in
            if case .live(let room) = session.activeTable, room === target.room, room.isAdmin {
                HouseSheet(session: session, room: room)
            } else {
                RoomSheet(title: "The House", onFinish: { houseSheetRoom = nil }) {
                    Text("Only the host can manage house settings.")
                        .foregroundStyle(Room.muted)
                        .padding(.top, 16)
                }
            }
        }
        .sheet(isPresented: $session.showCloudSetupSheet) {
            if let room = liveRoom, room.isManagedCloud, room.isOwner {
                AlwaysOnHouseSetupView(session: session, room: room)
            } else {
                RoomSheet(title: "Your Front Door", onFinish: { session.showCloudSetupSheet = false }) {
                    Text("Open your Always-on house to edit your front door.")
                        .foregroundStyle(Room.muted)
                        .padding(.top, 16)
                }
            }
        }
    }

    @ViewBuilder
    private var tableGround: some View {
        if currentGameKind == .tiles { TilesFelt() }
        else { FeltBackgroundView() }
    }

    @ViewBuilder
    private func tableHeader(profile: TableLayoutProfile, room: LiveHouseRoomState?) -> some View {
        quietCornerBar(profile: profile, isSolo: room == nil, liveRoom: room)
    }

    private func quietCornerBar(
        profile: TableLayoutProfile,
        isSolo: Bool,
        liveRoom: LiveHouseRoomState?
    ) -> some View {
        let compactLiveTiles = currentGameKind == .tiles && profile.isCompact && liveRoom != nil
        return HStack(spacing: compactLiveTiles ? 4 : 8) {
            Button {
                HouseHaptics.light()
                session.pauseSoloForMenu()
                showTableMenu = true
            } label: {
                topbarTool("Menu", icon: "line.3.horizontal")
            }
            .buttonStyle(FeltChromePressStyle())
            .accessibilityLabel("Table menu")

            if let liveRoom, liveRoom.isAdmin, !liveRoom.pending.isEmpty {
                Button {
                    HouseHaptics.light()
                    openHouseSheet(for: liveRoom)
                } label: {
                    Label("\(liveRoom.pending.count)", systemImage: "door.left.hand.open")
                        .foregroundStyle(HousePalette.brandCreamText)
                        .padding(.horizontal, 6)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(FeltChromePressStyle())
                .accessibilityLabel("\(liveRoom.pending.count) waiting to join")
            } else if let liveRoom, profile.isWide && liveRoom.callers.isEmpty {
                // Quiet borderless house name on the felt (never looks like a second button)
                HStack(spacing: 6) {
                    Circle()
                        .fill(liveRoom.isConnected ? HousePalette.liveEmerald : HousePalette.textMuted)
                        .frame(width: 7, height: 7)
                    Text(liveRoom.houseName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HousePalette.textSecondary)
                        .lineLimit(1)
                }
                .padding(.leading, 4)
            }

            if let liveRoom, !liveRoom.callers.isEmpty {
                visitingCameras(liveRoom, wide: profile.isWide)
            } else {
                Spacer(minLength: 8)
            }

            if currentGameKind == .tiles {
                Button {
                    HouseHaptics.selection()
                    tilesFullBoard.toggle()
                } label: {
                    Image(systemName: tilesFullBoard ? "arrow.down.right.and.arrow.up.left" : "viewfinder")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(HousePalette.textPrimary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(FeltChromePressStyle())
                .accessibilityLabel(tilesFullBoard ? "Look closer" : "Show the whole board")
            }

            if currentGameKind != nil {
                Button {
                    HouseHaptics.light()
                    session.pauseSoloForMenu()
                    showScores = true
                } label: {
                    if compactLiveTiles {
                        Image(systemName: "list.number")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(HousePalette.textPrimary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    } else {
                        topbarTool("Scores", icon: "list.number")
                    }
                }
                .buttonStyle(FeltChromePressStyle())
                .accessibilityLabel("Score sheet")
            }
            if let room = liveRoom {
                HStack(spacing: compactLiveTiles ? 6 : 8) {
                    if room.inExternalCall {
                        Button {
                            HouseHaptics.light()
                            showTableMenu = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "phone.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("On another call")
                                    .font(.caption.weight(.semibold))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(HousePalette.textSecondary)
                            }
                            .foregroundStyle(HousePalette.textPrimary)
                            .padding(.horizontal, 11)
                            .frame(minWidth: 44, minHeight: 44)
                            .background(HousePalette.chromeBg, in: Capsule(style: .circular))
                            .overlay(Capsule(style: .circular).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                        }
                        .buttonStyle(FeltChromePressStyle(cornerRadius: 22))
                    } else {
                        mediaTogglePill(
                            icon: room.audioEnabled ? "mic.fill" : "mic.slash.fill",
                            label: profile.isWide ? (room.audioEnabled ? "Mic" : "Muted") : nil,
                            active: room.audioEnabled
                        ) {
                            session.updateLiveMediaState(audio: !room.audioEnabled, externalCall: false)
                        }

                        mediaTogglePill(
                            icon: room.videoEnabled ? "video.fill" : "video.slash.fill",
                            label: profile.isWide ? (room.videoEnabled ? "Camera" : "Camera off") : nil,
                            active: room.videoEnabled
                        ) {
                            session.updateLiveMediaState(video: !room.videoEnabled, externalCall: false)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, profile.isWide ? 18 : 12)
        .padding(.top, 6)
        .padding(.bottom, profile.isLandscape ? 2 : 4)
    }

    private func visitingCameras(_ room: LiveHouseRoomState, wide: Bool) -> some View {
        let visitors = room.callers
        let width: CGFloat = wide ? 86 : 60
        let height: CGFloat = wide ? 64 : 52
        let presence = TablePresenceContext(
            isSolo: false, onlineSeatIDs: Set(room.onlineSeatIDs), videoEnabled: room.videoEnabled,
            audioEnabled: room.audioEnabled, inExternalCall: room.inExternalCall,
            houseName: room.houseName, peerMediaStates: session.videoManager.peerMediaStates
        )
        return ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(visitors) { seat in
                    let mine = seat.id == room.yourSeatID
                    PitchCamera(name: seat.name, seat: seat.id, isSelf: mine,
                                video: mine ? presence.selfVideoState() : presence.videoState(for: seat.id),
                                turn: nil, width: width, height: height)
                }
            }
        }
        .defaultScrollAnchor(.center)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .frame(height: height)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("On the call")
    }

    private func topbarTool(_ title: String, icon: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium))
            Text(title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
        }
        .foregroundStyle(HousePalette.textPrimary)
        .padding(.horizontal, 4)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }

    private func mediaTogglePill(icon: String, label: String?, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            HouseHaptics.light()
            action()
        } label: {
            HStack(spacing: 5.5) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(active ? HousePalette.textPrimary : HousePalette.alertCoral)
                if let label {
                    Text(label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(active ? HousePalette.textPrimary : HousePalette.textSecondary)
                }
            }
            .padding(.horizontal, label == nil ? 11 : 12)
            .frame(minWidth: 44, minHeight: 44)
            .background(
                active ? HousePalette.raised.opacity(0.92) : HousePalette.well.opacity(0.82),
                in: Capsule(style: .circular)
            )
            .overlay(
                Capsule(style: .circular).strokeBorder(
                    active ? HousePalette.hairlineStrong : HousePalette.alertCoral.opacity(0.45),
                    lineWidth: 1
                )
            )
        }
        .buttonStyle(TableControlButtonStyle(cornerRadius: 22))
        .accessibilityLabel(icon.hasPrefix("mic") ? "Microphone" : "Camera")
        .accessibilityValue(active ? "On" : "Off")
    }

    @ViewBuilder private func roomNotice(_ room: LiveHouseRoomState) -> some View {
        if !room.isConnected {
            Text("Reconnecting to \(room.houseName)…")
                .font(.subheadline.bold()).foregroundStyle(HousePalette.brandCreamText)
                .padding(.vertical, 6)
        } else if let issue = room.mediaIssue {
            HStack(spacing: 9) {
                Text(issue)
                #if os(iOS)
                if let settings = URL(string: UIApplication.openSettingsURLString) {
                    Link(destination: settings) {
                        Text("Open Settings")
                            .underline()
                            .padding(.horizontal, 6)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(FeltChromePressStyle())
                }
                #endif
                Button {
                    HouseHaptics.light()
                    room.mediaIssue = nil
                } label: {
                    Image(systemName: "xmark")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(FeltChromePressStyle())
                .accessibilityLabel("Dismiss")
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(HousePalette.brandCreamText)
            .padding(.horizontal, 12)
        }
    }

    private func liveLobbyView(_ room: LiveHouseRoomState, profile: TableLayoutProfile) -> some View {
        let kind = room.invitation?.game ?? room.defaultGame
        let rules = room.activeGame.map(HouseRules.init(active:)) ?? room.setup(for: kind)
        return FullBleedTopContainer { fullSize, topInset in
            let safeHeight = max(360, fullSize.height - topInset)
            let visibleHeight = max(fullSize.width * 316 / 1440, min(190, fullSize.width * 0.3, safeHeight * 0.22))
            ScrollView {
                VStack(spacing: 0) {
                    HouseSceneHeader(.parlorLamp, topBleed: topInset)
                        .frame(height: visibleHeight + topInset)
                    Text(room.houseName).font(.system(.largeTitle, design: .serif, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 16)
                    if room.isManagedCloud {
                        if let doorDisplay = room.publicDoorDisplay, let doorURL = room.shareDoorURL {
                            ShareLink(
                                item: doorURL,
                                subject: Text(room.houseName),
                                message: Text("Visit \(room.houseName) anytime:")
                            ) {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(HousePalette.liveEmerald)
                                        .frame(width: 7, height: 7)
                                    Text(doorDisplay)
                                        .font(.caption.monospaced().weight(.semibold))
                                        .lineLimit(1)
                                    Image(systemName: "square.and.arrow.up")
                                        .font(.caption2.weight(.bold))
                                }
                                .foregroundStyle(HousePalette.brandCreamText.opacity(0.92))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.black.opacity(0.24), in: Capsule(style: .continuous))
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(HousePalette.brandCreamText.opacity(0.20), lineWidth: 1)
                                )
                                .frame(minHeight: 38)
                                .contentShape(Capsule(style: .continuous))
                            }
                            .buttonStyle(FeltChromePressStyle(cornerRadius: 19))
                            .padding(.top, 6)
                        } else if room.isOwner {
                            Button {
                                HouseHaptics.light()
                                session.showCloudSetupSheet = true
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "globe")
                                        .font(.caption.weight(.semibold))
                                    Text("Claim your web address")
                                        .font(.caption.weight(.semibold))
                                }
                                .foregroundStyle(HousePalette.brandPlayGold)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(HousePalette.brandPlayGold.opacity(0.14), in: Capsule(style: .continuous))
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(HousePalette.brandPlayGold.opacity(0.45), lineWidth: 1)
                                )
                                .frame(minHeight: 38)
                                .contentShape(Capsule(style: .continuous))
                            }
                            .buttonStyle(FeltChromePressStyle(cornerRadius: 19))
                            .padding(.top, 6)
                        }
                    }
                    HStack(spacing: 12) {
                        Button {
                            HouseHaptics.light()
                            showTableMenu = true
                        } label: {
                            Label("Menu", systemImage: "line.3.horizontal")
                                .padding(.horizontal, 8)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(FeltChromePressStyle())
                        Spacer(minLength: 0)
                        if !room.history.isEmpty {
                            Button {
                                HouseHaptics.light()
                                showScores = true
                            } label: {
                                Label("Scores", systemImage: "list.number")
                                    .padding(.horizontal, 8)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(FeltChromePressStyle())
                        }
                        if room.isAdmin {
                            Spacer(minLength: 0)
                            Button {
                                HouseHaptics.light()
                                openHouseSheet(for: room)
                            } label: {
                                Label(
                                    room.gameID != nil ? "Invite" : "The House",
                                    systemImage: room.gameID != nil ? "qrcode" : "house"
                                )
                                    .padding(.horizontal, 8)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(FeltChromePressStyle())
                        }
                    }
                    .font(.body.weight(.semibold))
                    .padding(.horizontal, 22)
                    .frame(maxWidth: 790)
                    roomNotice(room)
                    if let error = room.lastError {
                        errorBanner(error) { room.lastError = nil }
                    }
                    gathering(room, width: min(790, fullSize.width))
                    VStack(spacing: 16) {
                        if room.isAdmin, let knock = room.pending.first {
                            HStack {
                                Button {
                                    answeringKnock = true
                                    Task {
                                        defer { answeringKnock = false }
                                        do { try await session.updateSeat(.answerKnock(id: knock.id, admit: true), in: room) }
                                        catch { room.lastError = "Couldn’t let \(knock.guestName) in. Try again." }
                                    }
                                } label: {
                                    Text("Let \(knock.guestName) in")
                                }
                                .buttonStyle(InvitationButton())
                                .disabled(answeringKnock || !room.isConnected)
                                Button {
                                    HouseHaptics.light()
                                    openHouseSheet(for: room)
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(FeltChromePressStyle())
                                .accessibilityLabel("At the door")
                            }
                        }
                        if !room.inExternalCall {
                            HStack(spacing: 10) {
                                InvitationSwitch(title: "Mic", enabled: Binding(get: { room.audioEnabled },
                                    set: { session.updateLiveMediaState(audio: $0) }))
                                if session.personalPrefs.videoLayout != .audioOnly {
                                    InvitationSwitch(title: "Camera", enabled: Binding(get: { room.videoEnabled },
                                        set: { session.updateLiveMediaState(video: $0) }))
                                }
                            }
                        }
                        if room.gameID != nil || room.isAdmin {
                            Divider().overlay(HousePalette.brandSageText.opacity(0.45))
                            lobbyGame(room, rules: rules)
                        }
                        Divider().overlay(HousePalette.brandSageText.opacity(0.30))
                            .padding(.top, 2)
                        WhileWeVisitView(compact: true)
                    }
                    .padding(.horizontal, 20)
                    .frame(maxWidth: 456)
                    .padding(.bottom, 32)
                }
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: .top)
        }
        .foregroundStyle(HousePalette.brandCreamText)
        .background(FeltBackgroundView(style: .houseMelt))
        .sheet(isPresented: $showLobbyRules) {
            HouseRulesSheetView(rules, use: room.isAdmin && room.openGame != nil ? .host : .guest) {
                try await session.saveLiveSetup($0, in: room)
            }
        }
    }

    private func gathering(_ room: LiveHouseRoomState, width: CGFloat) -> some View {
        let seats = room.presentSeats
        let limit = width < 600 ? (seats.count == 4 ? 2 : 3) : (seats.count > 5 ? 4 : 5)
        let columns = max(1, min(limit, seats.count))
        let size = min(164, floor((width - 40 - CGFloat(columns - 1) * 8) / CGFloat(columns)))
        let presence = TablePresenceContext(
            isSolo: false, onlineSeatIDs: Set(room.onlineSeatIDs), videoEnabled: room.videoEnabled,
            audioEnabled: room.audioEnabled, inExternalCall: room.inExternalCall,
            houseName: room.houseName, peerMediaStates: session.videoManager.peerMediaStates
        )
        return VStack(spacing: 8) {
            ForEach(Array(stride(from: 0, to: seats.count, by: columns)), id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(seats.dropFirst(row).prefix(columns)) { seat in
                        let mine = seat.id == room.yourSeatID
                        PitchCamera(name: seat.name, seat: seat.id, isSelf: mine,
                                    video: mine ? presence.selfVideoState() : presence.videoState(for: seat.id),
                                    turn: nil, width: size, height: size * 0.75)
                    }
                }
            }
        }
        .padding(.vertical, 14)
    }

    @ViewBuilder private func lobbyGame(_ room: LiveHouseRoomState, rules: HouseRules) -> some View {
        if let gameID = room.gameID, let invitation = room.invitation {
            let players = room.gamePlayers
            let kind = invitation.game
            let ready = (kind.minPlayers...kind.maxPlayers).contains(players.count)
            let title = invitation.title ?? kind.title
            let partners = switch rules.seats {
            case 4: "Fixed partners"
            case 5: "Call a partner"
            case 6: rules.isThreePairs ? "Three teams of 2" : "Two teams of 3"
            default: ""
            }
            let details = [rules.shortDescription(players: nil), kind == .pitch ? partners : "",
                           invitation.inProgress == true ? "In progress" : ""]
                .filter { !$0.isEmpty }.joined(separator: " · ")
            HStack(spacing: 18) {
                GameMiniature(rules: rules, cardWidth: 34, prefs: session.personalPrefs)
                    .frame(width: 92).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.system(.title2, design: .serif, weight: .semibold))
                    if !details.isEmpty {
                        Text(details).font(.subheadline.weight(.semibold)).foregroundStyle(HousePalette.brandSageText)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if !players.isEmpty {
                let names = players.map { $0.id == room.yourSeatID ? "You" : $0.name }
                Text(names.formatted(.list(type: .and)))
                    .font(.body.weight(.medium))
                    .multilineTextAlignment(.center)
                    .accessibilityLabel("Playing: " + names.formatted(.list(type: .and)))
            }
            if room.openGame != nil {
                let eligible = room.seats.first(where: { $0.id == room.yourSeatID })?.role.canPlay == true
                if room.isAdmin && ready {
                    if kind == .pitch {
                        LobbyDealMedallionButton(
                            title: "Deal",
                            subtitle: "\(players.count)-handed Pitch",
                            diameter: 148,
                            accessibilityLabel: "Deal for \(players.count)"
                        ) {
                            session.startLiveGame(in: room)
                        }
                        .disabled(!room.isConnected || room.updatingGame)
                        .padding(.vertical, 6)
                    } else {
                        let action = kind == .tiles || kind == .rollingGreen ? "Start" : "Deal"
                        Button("\(action) for \(players.count)") { session.startLiveGame(in: room) }
                            .buttonStyle(InvitationButton())
                            .disabled(!room.isConnected || room.updatingGame)
                    }
                } else if room.hasSeat && !ready {
                    let count = kind.minPlayers - players.count
                    Text(count == 1 ? "Waiting for one more player" : "Waiting for \(count) more players")
                        .font(.subheadline).foregroundStyle(HousePalette.brandSageText)
                    if room.isAdmin {
                        Button {
                            HouseHaptics.light()
                            openHouseSheet(for: room)
                        } label: {
                            Label("Invite family", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(InvitationButton())
                        .padding(.top, 4)
                    }
                }
                if !room.hasSeat && eligible {
                    if invitation.full == true {
                        Text("All seats are taken").foregroundStyle(HousePalette.brandSageText)
                    } else {
                        Button("Join \(kind.shortTitle)") {
                            session.changeGame(.participation(gameID: gameID, playing: true), in: room)
                        }
                        .buttonStyle(InvitationButton())
                        .disabled(!room.isConnected || room.updatingGame)
                    }
                }
            }
            HStack(spacing: 24) {
                Button {
                    HouseHaptics.light()
                    showLobbyRules = true
                } label: {
                    Text("House Rules")
                        .underline()
                        .padding(.horizontal, 8)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(FeltChromePressStyle())
                if room.hasSeat && room.openGame != nil {
                    Button {
                        HouseHaptics.light()
                        session.changeGame(.participation(gameID: gameID, playing: false), in: room)
                    } label: {
                        Text("Sit out")
                            .underline()
                            .padding(.horizontal, 8)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(FeltChromePressStyle())
                    .disabled(!room.isConnected || room.updatingGame)
                }
            }
        } else if room.isAdmin {
            Button("Open a game") {
                openGamesSheet(for: room)
            }
                .buttonStyle(InvitationButton())
                .disabled(!room.isConnected || room.updatingGame)
        }
    }

    // MARK: - Unified 6-Game Dispatch Canvas

    @ViewBuilder
    private func gameCanvas(snapshot: SeatViewSnapshot, seatID: String, presence: TablePresenceContext) -> some View {
        switch snapshot.kind {
        case .pitch:
            if let state = snapshot.pitchState() {
                let liveFinish: PitchLiveFinishAction? = presence.isSolo ? nil : PitchLiveFinishAction(
                    title: liveRoom?.isAdmin == true ? "Next game" : "Back to everyone",
                    subtitle: liveRoom?.isAdmin == true ? "Return to lobby" : "Back to the call",
                    perform: { session.returnToLobbyAfterGame() }
                )
                PitchGameView(
                    snapshot: snapshot,
                    state: state,
                    seatID: seatID,
                    isSolo: presence.isSolo,
                    presence: presence,
                    prefs: session.personalPrefs,
                    onReviewTrick: { trick in
                        session.pauseSoloForMenu()
                        review = PitchTrickReview(trick: trick, prefs: session.personalPrefs,
                                                  equalJokers: state.rules.firstJokerHigh, name: session.tableName)
                    },
                    liveFinishAction: liveFinish,
                    onAction: { session.submitTableAction($0) }
                )
            }
        case .rollingGreen:
            if let state = snapshot.rollingGreenState() {
                RollingGreenGameView(
                    snapshot: snapshot,
                    state: state,
                    seatID: seatID,
                    isSolo: presence.isSolo,
                    presence: presence,
                    prefs: session.personalPrefs,
                    onAction: { session.submitTableAction($0) }
                )
            }
        case .nerts:
            if let state = snapshot.nertsState() {
                NertsGameView(
                    snapshot: snapshot,
                    state: state,
                    seatID: seatID,
                    isSolo: presence.isSolo,
                    presence: presence,
                    prefs: session.personalPrefs,
                    onAction: { session.submitTableAction($0) }
                )
            }
        case .cribbage:
            if let state = snapshot.cribbageState() {
                CribbageGameView(
                    snapshot: snapshot,
                    state: state,
                    seatID: seatID,
                    isSolo: presence.isSolo,
                    presence: presence,
                    prefs: session.personalPrefs,
                    onAction: { session.submitTableAction($0) }
                )
            }
        case .bridge:
            if let state = snapshot.bridgeState() {
                BridgeGameView(
                    snapshot: snapshot,
                    state: state,
                    seatID: seatID,
                    isSolo: presence.isSolo,
                    presence: presence,
                    prefs: session.personalPrefs,
                    onAction: { session.submitTableAction($0) }
                )
            }
        case .tiles:
            if let state = snapshot.tilesState() {
                TilesGameView(
                    snapshot: snapshot,
                    state: state,
                    seatID: seatID,
                    presence: presence,
                    fullBoard: $tilesFullBoard,
                    onAction: { session.submitTableAction($0) }
                )
                .environment(\.writableScoreSheet, snapshot.countingTiles ? $showScores : nil)
            }
        }
    }

    @ViewBuilder
    private func gameplayToastOverlay(error: String?, onDismissError: @escaping () -> Void, room: LiveHouseRoomState?) -> some View {
        Group {
            if let error {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(HousePalette.alertCoral)
                    Text(error)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HousePalette.textPrimary)
                        .lineLimit(2)
                    Button {
                        HouseHaptics.light()
                        onDismissError()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(HousePalette.textPrimary)
                            .frame(minWidth: 36, minHeight: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(FeltChromePressStyle(cornerRadius: 18))
                    .accessibilityLabel("Dismiss")
                }
                .padding(.leading, 14)
                .padding(.trailing, 4)
                .padding(.vertical, 2)
                .background(HousePalette.backBurgundy.opacity(0.95), in: Capsule(style: .continuous))
                .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
                .shadow(color: .black.opacity(0.36), radius: 10, y: 4)
            } else if let room, !room.isConnected {
                Text("Reconnecting to \(room.houseName)…")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(HousePalette.brandCreamText)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color(red: 0.03, green: 0.11, blue: 0.08).opacity(0.92), in: Capsule(style: .continuous))
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
                    .shadow(color: .black.opacity(0.36), radius: 10, y: 4)
                    .allowsHitTesting(false)
            } else if let room, let issue = room.mediaIssue {
                HStack(spacing: 8) {
                    Text(issue)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HousePalette.brandCreamText)
                        .lineLimit(2)
                    #if os(iOS)
                    if let settings = URL(string: UIApplication.openSettingsURLString) {
                        Link(destination: settings) {
                            Text("Settings")
                                .font(.caption.weight(.bold))
                                .underline()
                                .foregroundStyle(HousePalette.brandCreamText)
                                .padding(.horizontal, 4)
                                .frame(minHeight: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(FeltChromePressStyle(cornerRadius: 14))
                    }
                    #endif
                    Button {
                        HouseHaptics.light()
                        room.mediaIssue = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(HousePalette.brandCreamText)
                            .frame(minWidth: 36, minHeight: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(FeltChromePressStyle(cornerRadius: 18))
                    .accessibilityLabel("Dismiss")
                }
                .padding(.leading, 14)
                .padding(.trailing, 4)
                .padding(.vertical, 2)
                .background(Color(red: 0.03, green: 0.11, blue: 0.08).opacity(0.92), in: Capsule(style: .continuous))
                .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
                .shadow(color: .black.opacity(0.36), radius: 10, y: 4)
            } else if let toast = toastCenter.current {
                let isWarning = toast.tone == .warning
                HStack(spacing: 6) {
                    Text(PlayingSuit.applyingTextPresentation(to: toast.title))
                        .font(.system(size: 16, weight: .semibold))
                    if let detail = toast.detail {
                        Text("·")
                            .opacity(0.55)
                        Text(PlayingSuit.applyingTextPresentation(to: detail))
                            .font(.system(size: 16, weight: .medium))
                            .opacity(0.84)
                    }
                }
                .foregroundStyle(isWarning ? Color(red: 1.0, green: 0.94, blue: 0.82) : Color(red: 1.0, green: 0.97, blue: 0.90))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(
                    (isWarning ? Color(red: 0.21, green: 0.09, blue: 0.05) : Color(red: 0.03, green: 0.11, blue: 0.08))
                        .opacity(0.90),
                    in: Capsule(style: .continuous)
                )
                .overlay(
                    Capsule(style: .continuous).strokeBorder(
                        isWarning ? HousePalette.beaconAmber.opacity(0.48) : Color.white.opacity(0.22),
                        lineWidth: 1
                    )
                )
                .shadow(color: .black.opacity(0.36), radius: 10, y: 4)
                .allowsHitTesting(false)
                .accessibilityElement(children: .combine)
                .transition(reduceMotion ? .identity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: toastCenter.current?.id)
    }

    private func errorBanner(_ message: String, onDismiss: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(HousePalette.alertCoral)
            Text(message)
                .font(.caption.weight(.medium))
                .foregroundStyle(HousePalette.textPrimary)
                .lineLimit(2)
            Spacer(minLength: 0)
            Button {
                HouseHaptics.light()
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HousePalette.textPrimary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(FeltChromePressStyle())
            .accessibilityLabel("Dismiss")
        }
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .padding(.vertical, 2)
        .background(HousePalette.backBurgundy.opacity(0.92))
    }
}

private struct BridgeTakeback: View {
    let session: HouseSessionModel
    let proposal: BridgeUndoProposalWire
    let legal: BridgeLegalActions

    var body: some View {
        HStack(spacing: 12) {
            Text("Takeback · \(proposal.approvals.count) of 4 agree")
                .font(.subheadline).foregroundStyle(HousePalette.textPrimary)
            if legal.canApproveUndo {
                Button("Agree") { session.submitTableAction(["action": "approve_undo"]) }
                    .buttonStyle(IvoryCommitButtonStyle(compact: true))
            }
            if legal.canRejectUndo {
                Button("Decline") { session.submitTableAction(["action": "reject_undo"]) }
                    .buttonStyle(FeltRaisedButtonStyle())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(red: 0.03, green: 0.11, blue: 0.08).opacity(0.92), in: Capsule(style: .continuous))
        .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
        .shadow(color: .black.opacity(0.36), radius: 10, y: 4)
    }
}

struct QuickRulesContentView: View {
    let rules: HouseRules
    @Environment(\.personalPrefs) private var envPrefs

    private var displayPrefs: PersonalPrefs {
        var prefs = envPrefs ?? .default
        prefs.handedness = .right
        return prefs
    }

    private var guideSubtitle: String {
        let detail = rules.shortDescription(players: nil)
        return detail.isEmpty ? "How to play" : "How to play · \(detail)"
    }

    var body: some View {
        RoomSheet(title: rules.kind.shortTitle, subtitle: guideSubtitle) {
            QuickRulesVisualCard(rules: rules, prefs: displayPrefs)
                .padding(.top, 16)
                .padding(.bottom, 10)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(bullets.enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(index + 1)")
                            .font(.system(size: 12, weight: .bold, design: .serif).monospacedDigit())
                            .foregroundStyle(Room.accent)
                            .frame(width: 22, height: 22)
                            .background(Room.accent.opacity(0.12), in: Circle())
                            .overlay(Circle().strokeBorder(Room.accent.opacity(0.28), lineWidth: 0.75))
                            .padding(.top, 2)
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.0)
                                .font(.system(.title3, design: .serif, weight: .semibold))
                                .foregroundStyle(Room.ink)
                            Text(item.1)
                                .font(.body)
                                .foregroundStyle(Room.muted)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 15)

                    if index < bullets.count - 1 {
                        RoomLine()
                    }
                }
            }
        }
    }

    private var bullets: [(String, String)] {
        switch rules.kind {
        case .pitch:
            var guide = [("Bid or pass", "Bid the points you think your side can take. The highest bidder names trump.")]
            if rules.seats == 5 && rules.flag("call_partner") {
                let reveal = rules.flag("reveal_partner_immediately") ? "" : " The partner stays hidden until the called card appears."
                guide.append(("Call a partner", "Call a card to find your partner, or go alone." + reveal))
            } else if rules.seats == 4 || rules.isThreePairs {
                guide.append(("Partners", "Your partner sits opposite."))
            } else if rules.isSixHanded {
                guide.append(("Teams of three", "Teams alternate around the table. Your teammates sit two places to your left and right."))
            }
            if rules.hasJokers {
                if rules.seats == 4 || (rules.isSixHanded && rules.count("deal_cards") == 8) {
                    guide.append(("The kitty", "Only the bidding side takes the kitty. Look at the next card or pass to a teammate until the kitty is empty."))
                }
                let full = rules["points_mode"] == "thirteen"
                let off = full ? "The jack and three of the other suit of the same color are trump too." : "The jack of the other suit of the same color is trump too."
                guide.append(("Take tricks", "Only trump can take a trick. " + off))
                guide.append((rules.jokerOrder, rules.flag("first_joker_high")
                    ? "Both rank between the off-jack and ten. In one trick the first joker beats the second."
                    : "Both rank between the off-jack and ten. The high joker beats the low joker."))
                let threes = full ? "The three and off-three count three apiece." : "Only the trump three counts three."
                guide.append((full ? "Thirteen points" : "Ten points", "Ace, two, jack, off-jack, both jokers and ten are each worth one. \(threes) \(rules.twoRule)."))
            } else {
                guide.append(("Take tricks", "Lead any suit. Follow the suit led if you can. The highest trump wins, or the highest card of the suit led if no one plays trump."))
                guide.append(("High, Jack and Low", "The highest and lowest trump dealt and the jack of trump are each worth one. \(rules.twoRule)."))
                if rules.flag("award_game_point") {
                    guide.append(("Game", "Take the most pips across all suits for one more point. Tens count 10, aces 4, kings 3, queens 2 and jacks 1."))
                }
            }
            let win = rules.seats == 5 ? "you must make your own bid to win." : "your team must make its bid to win."
            guide.append(("Make the bid", "Fall short and lose the amount you bid. " + (rules.flag("must_bid_to_win") ? "At \(rules.target) or more, \(win)" : "First to \(rules.target) wins.")))
            return guide
        case .rollingGreen:
            let knockHouse = rules.flag("draw_on_knock")
                ? "Draw one card and discard it to finish your turn."
                : "Your turn ends there. The top card stays put."
            let wildLine = rules.flag("include_jokers")
                ? "The round’s rank and jokers are wild. Deal three each on Threes, four on Fours, all the way up to thirteen on Kings."
                : "The round’s rank is wild. Deal three each on Threes, four on Fours, all the way up to thirteen on Kings."
            return [
                ("Wash the ring", "Everyone pushes the \(rules.count("deck_count")) face-down decks around the green together. Between hands the cards return near their seats with no extra shuffle."),
                ("Threes to Kings", wildLine),
                ("Before you draw", "Lay down three or more of one rank, or three or more consecutive cards of one suit. Aces run low only, as in A♠\u{FE0E} 2♠\u{FE0E} 3♠\u{FE0E}. Then take the top card or any face-down card in the ring, and finish by discarding one."),
                ("Knock", "Empty your hand before drawing and knock on the table. \(knockHouse) Everyone else gets one last turn and may lay down both before and after drawing, keeping one card to discard."),
                ("Scoring", "Only cards left in hand count: aces are 1, number cards face value, faces 10, and every wild 50. Queens double the hand; Kings triple it. Lowest total after all eleven hands wins."),
            ]
        case .nerts:
            return [("Race to empty your pile", "Play together without waiting for turns. Call Nerts when you clear your pile."),
                    ("Build from aces", "Play up in suit in the center and down in alternating colors in your four work columns.")]
        case .cribbage:
            return [("The crib", "Set cards aside for the dealer’s crib, then cut the starter."),
                    ("Peg to 31", "Play in turn. Count pairs, runs, fifteens and 31. Say Go when you can’t play without passing 31."),
                    ("The show", "Count each hand with the starter, then count the crib. First to \(rules.target) wins.")]
                + (rules["scoring_mode"] == "count_aloud" ? [("Muggins", "If someone counts too few, an opponent may claim the points they missed.")] : [])
        case .bridge:
            return [("The auction", "A bid of 1♥\u{FE0E} promises seven tricks with hearts as trump. 3NT promises nine tricks without trump."),
                    ("The opening lead", "Dummy lays down a hand after the opening lead. Declarer plays both hands. Follow suit whenever possible.")]
        case .tiles:
            return [("Lay a word", "The first word covers the center star. Build on letters already on the board."),
                    ("Count the bonuses", "2L and 3L multiply one letter. 2W and 3W multiply the whole word."),
                    (rules.wordCheck, "A bad word comes back to the rack and costs a turn.")]
                + (rules.flag("manual_count_aloud") ? [("Count aloud", "Tap the score sheet to write or correct either player’s running total. The board checks the final count.")] : [])
        }
    }
}

/// Illustrated baize reference header at the top of each game's folding parlor guide,
/// built from real `CardPaperView`, `CardBackView`, and `WoodenLetter` pieces.
private struct QuickRulesVisualCard: View {
    let rules: HouseRules
    let prefs: PersonalPrefs

    private var caption: String {
        switch rules.kind {
        case .pitch:
            if rules.hasJokers {
                return rules["points_mode"] == "thirteen"
                    ? "13 points in trump · 3♥\u{FE0E} & 3♦\u{FE0E} count 3 each"
                    : "10 points in trump · 3♥\u{FE0E} counts 3"
            }
            return "High · Jack · Low · Game"
        case .rollingGreen:
            return "Round’s rank is wild · suited runs of 3+ (Aces low)"
        case .nerts:
            return "Empty your Nerts pile · build up from Aces"
        case .cribbage:
            return "Fifteens (7+8) · Pairs (8–8) · Runs (7–8–9)"
        case .bridge:
            return "Follow suit · highest trump takes the trick"
        case .tiles:
            return "Cover ★ first · 2L, 3L, 2W, 3W multiply scores"
        }
    }

    private func cardView(_ face: PitchCard, width: CGFloat = 44, stock: CardPaperStock = .ivory) -> some View {
        CardPaperView(
            face: face,
            prefs: prefs,
            equalJokers: rules.flag("first_joker_high"),
            stock: stock,
            cornerRadius: width * 0.085,
            paperShadowColor: .black.opacity(0.32),
            paperShadowRadius: 3.5,
            paperShadowY: 2.5
        )
        .frame(width: width, height: width * 1.4)
    }

    private func cardFan(_ faces: [PitchCard], width: CGFloat = 42, step: CGFloat = 24, spread: Double = 2.4) -> some View {
        let count = faces.count
        let totalWidth = width + CGFloat(max(0, count - 1)) * step
        return ZStack {
            ForEach(Array(faces.enumerated()), id: \.offset) { idx, face in
                let centered = Double(idx) - Double(count - 1) / 2.0
                let x = CGFloat(centered) * step
                let y = CGFloat(abs(centered)) * 1.35
                cardView(face, width: width, stock: rules.kind == .pitch ? .warm : .ivory)
                    .rotationEffect(.degrees(centered * spread))
                    .offset(x: x, y: y)
                    .zIndex(Double(idx))
            }
        }
        .frame(width: totalWidth, height: width * 1.4 + 10)
    }

    @ViewBuilder
    private var artworkStrip: some View {
        switch rules.kind {
        case .pitch:
            if rules.hasJokers {
                let faces: [PitchCard] = rules["points_mode"] == "thirteen"
                    ? [
                        .standard(suit: .hearts, rank: 14),
                        .standard(suit: .hearts, rank: 11),
                        .standard(suit: .diamonds, rank: 11),
                        .highJoker,
                        .lowJoker,
                        .standard(suit: .hearts, rank: 10),
                        .standard(suit: .hearts, rank: 3),
                        .standard(suit: .diamonds, rank: 3),
                        .standard(suit: .hearts, rank: 2),
                    ]
                    : [
                        .standard(suit: .hearts, rank: 14),
                        .standard(suit: .hearts, rank: 11),
                        .standard(suit: .diamonds, rank: 11),
                        .highJoker,
                        .lowJoker,
                        .standard(suit: .hearts, rank: 10),
                        .standard(suit: .hearts, rank: 3),
                        .standard(suit: .hearts, rank: 2),
                    ]
                cardFan(faces, width: 42, step: 23, spread: 1.9)
            } else {
                cardFan([
                    .standard(suit: .hearts, rank: 14),
                    .standard(suit: .hearts, rank: 13),
                    .standard(suit: .hearts, rank: 12),
                    .standard(suit: .hearts, rank: 11),
                    .standard(suit: .hearts, rank: 10),
                    .standard(suit: .hearts, rank: 2),
                ], width: 44, step: 26, spread: 2.4)
            }

        case .cribbage:
            cardFan([
                .standard(suit: .spades, rank: 7),
                .standard(suit: .hearts, rank: 8),
                .standard(suit: .diamonds, rank: 8),
                .standard(suit: .clubs, rank: 9),
            ], width: 46, step: 30, spread: 3.0)

        case .bridge:
            HStack(spacing: -14) {
                cardView(.standard(suit: .spades, rank: 10), width: 44)
                    .rotationEffect(.degrees(-4))
                cardView(.standard(suit: .spades, rank: 12), width: 44)
                    .rotationEffect(.degrees(2))
                    .offset(y: 4)
                cardView(.standard(suit: .spades, rank: 14), width: 44)
                    .rotationEffect(.degrees(-2))
                cardView(.standard(suit: .hearts, rank: 4), width: 44, stock: .warm)
                    .rotationEffect(.degrees(5))
                    .offset(y: -5)
                    .overlay(
                        RoundedRectangle(cornerRadius: 44 * 0.085, style: .continuous)
                            .strokeBorder(HousePalette.brandWarmGold.opacity(0.85), lineWidth: 1.5)
                            .rotationEffect(.degrees(5))
                            .offset(y: -5)
                    )
            }
            .frame(height: 70)

        case .nerts:
            HStack(spacing: 18) {
                ZStack {
                    CardBackView(nerts: "crimson", width: 40)
                        .rotationEffect(.degrees(-7))
                        .offset(x: -5, y: 2)
                    CardBackView(nerts: "crimson", width: 40)
                        .rotationEffect(.degrees(-2))
                        .offset(x: -2, y: 1)
                    cardView(.standard(suit: .clubs, rank: 7), width: 40)
                        .rotationEffect(.degrees(4))
                        .offset(x: 4, y: -2)
                }
                .frame(width: 54, height: 64)

                Image(systemName: "arrow.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(HousePalette.brandWarmGold.opacity(0.75))

                cardFan([
                    .standard(suit: .hearts, rank: 14),
                    .standard(suit: .hearts, rank: 2),
                    .standard(suit: .hearts, rank: 3),
                ], width: 42, step: 26, spread: 2.8)
            }

        case .rollingGreen:
            HStack(spacing: 16) {
                VStack(spacing: 3) {
                    cardView(.standard(suit: .diamonds, rank: 3), width: 42, stock: .warm)
                        .rotationEffect(.degrees(-5))
                        .overlay(
                            RoundedRectangle(cornerRadius: 42 * 0.085, style: .continuous)
                                .strokeBorder(HousePalette.brandWarmGold.opacity(0.85), lineWidth: 1.5)
                                .rotationEffect(.degrees(-5))
                        )
                    Text("WILD")
                        .font(.system(size: 8.5, weight: .heavy))
                        .tracking(0.8)
                        .foregroundStyle(HousePalette.brandWarmGold)
                }

                cardFan([
                    .standard(suit: .spades, rank: 14),
                    .standard(suit: .spades, rank: 2),
                    .standard(suit: .spades, rank: 3),
                ], width: 42, step: 26, spread: 2.5)
            }

        case .tiles:
            HStack(spacing: 5) {
                WoodenLetter("C", 3, side: 42)
                    .rotationEffect(.degrees(-3))
                ZStack {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.tiles(0xe3a176))
                        .frame(width: 48, height: 48)
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(Color.tiles(0x602918).opacity(0.35), lineWidth: 1)
                        )
                    WoodenLetter("A", 1, side: 42)
                }
                WoodenLetter("T", 1, side: 42)
                    .rotationEffect(.degrees(3))
            }
            .frame(height: 62)
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        VStack(spacing: 10) {
            artworkStrip
                .accessibilityHidden(true)

            Text(caption)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(HousePalette.brandCreamText.opacity(0.92))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background(
            RadialGradient(
                colors: [
                    HousePalette.baizeCenter,
                    HousePalette.baizeMid,
                    HousePalette.baizeEdge,
                ],
                center: UnitPoint(x: 0.5, y: 0.35),
                startRadius: 8,
                endRadius: 240
            ),
            in: shape
        )
        .overlay(
            shape.strokeBorder(HousePalette.brandWarmGold.opacity(0.34), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.18), radius: 6, y: 3)
    }
}

struct LiveGameShelf: View {
    let room: LiveHouseRoomState
    var prefs: PersonalPrefs = .default
    let open: (GameKind) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        FullBleedTopContainer { fullSize, topInset in
            let columns = typeSize.isAccessibilitySize ? 1 : (fullSize.width >= 620 ? 3 : 2)
            let content = picker(fullSize: fullSize, topInset: topInset, columns: columns)
            ViewThatFits(in: .vertical) {
                content
                ScrollView { content }
                    .scrollBounceBehavior(.basedOnSize)
                    .ignoresSafeArea(edges: .top)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(FeltBackgroundView(style: .houseMelt))
        .foregroundStyle(HousePalette.brandCreamText)
    }

    private func picker(fullSize: CGSize, topInset: CGFloat, columns: Int) -> some View {
        let games = GameKind.allCases
        let safeHeight = max(360, fullSize.height - topInset)
        let wide = columns == 3
        let compact = safeHeight < 680
        let gap: CGFloat = compact ? 9 : (wide ? 18 : 12)
        let visibleSceneHeight: CGFloat = if wide {
            max(fullSize.width * 260 / 1440, min(172, safeHeight * 0.21))
        } else if compact {
            min(118, max(96, safeHeight * 0.175))
        } else {
            min(156, max(144, fullSize.width * 0.376))
        }
        let sceneScale = max(fullSize.width / 1440, visibleSceneHeight / 316)
        let corbelBottom = 246 * sceneScale
        let meltOverlap = max(0, visibleSceneHeight - corbelBottom - 6)
        let headingAndNavigation: CGFloat = (visibleSceneHeight - meltOverlap) + (compact ? 92 : 112)
        let rowCount = CGFloat(max(1, games.count / columns))
        let height = (safeHeight - headingAndNavigation + gap) / rowCount - gap
        let rowHeight = max(106, min(height, wide ? 268 : 200))
        let cardWidth = min(fullSize.width * 0.112, rowHeight * (compact ? 0.22 : 0.25), wide ? 65 : 48)
        return VStack(spacing: 0) {
            HouseSceneHeader(.gameShelf, topBleed: topInset)
                .frame(height: visibleSceneHeight + topInset)
                .overlay(alignment: .top) {
                    HStack {
                        Spacer()
                        Button {
                            HouseHaptics.light()
                            dismiss()
                        } label: {
                            Text("Cancel")
                                .padding(.horizontal, 8)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(FeltChromePressStyle())
                    }
                    .font(.body.weight(.medium))
                    .foregroundStyle(HousePalette.brandCreamText)
                    .padding(.horizontal, fullSize.width < 360 ? 6 : 10)
                    .padding(.top, max(8, topInset + 2))
                }

            VStack(alignment: .leading, spacing: 0) {
                Text("Open a game")
                    .font(.system(.largeTitle, design: .serif, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("Choose a game for everyone in \(room.houseName) to join.")
                    .font(.subheadline)
                    .foregroundStyle(HousePalette.brandBridgeText)
                    .padding(.bottom, compact ? 8 : 12)

                Grid(horizontalSpacing: gap, verticalSpacing: gap) {
                    ForEach(Array(stride(from: 0, to: games.count, by: columns)), id: \.self) { start in
                        GridRow {
                            ForEach(games.dropFirst(start).prefix(columns)) { kind in
                                let rules = HouseRules(kind, saved: room.savedRules[kind.rawValue])
                                Button {
                                    HouseHaptics.medium()
                                    open(kind)
                                } label: {
                                    GameChoice(rules: rules, cardWidth: cardWidth, rowHeight: rowHeight,
                                               live: true, prefs: prefs)
                                }
                                .buttonStyle(FirstSightPressButtonStyle())
                                .accessibilityHint("Open \(kind.shortTitle) for family to join")
                                .disabled(!room.isConnected || room.updatingGame)
                            }
                        }
                    }
                }

                Spacer(minLength: 12)
            }
            .padding(.top, -meltOverlap)
            .padding(.horizontal, fullSize.width < 360 ? 12 : 18)
            .frame(maxWidth: 816)
        }
        .frame(maxWidth: .infinity, minHeight: fullSize.height, alignment: .top)
    }
}
