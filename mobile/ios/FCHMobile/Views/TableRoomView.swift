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
    @Environment(\.colorScheme) private var scheme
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
    }

    @ViewBuilder
    private var tableGround: some View {
        if currentGameKind == .tiles { TilesFelt() }
        else { FeltBackgroundView() }
    }

    @ViewBuilder
    private func tableHeader(profile: TableLayoutProfile, room: LiveHouseRoomState?) -> some View {
        if currentGameKind == .tiles {
            tilesHeader(profile: profile, room: room)
        } else {
            quietCornerBar(profile: profile, isSolo: room == nil, liveRoom: room)
        }
    }

    private func tilesHeader(profile: TableLayoutProfile, room: LiveHouseRoomState?) -> some View {
        let dark = scheme == .dark
        let ink = Color.tiles(dark ? 0xfff3d8 : 0x123e38)
        let paper = Color.tiles(dark ? 0x092723 : 0xf9f0dc)
        let mark: CGFloat = profile.isWide ? 36 : 31
        return HStack(spacing: 0) {
            Button {
                HouseHaptics.light()
                session.pauseSoloForMenu()
                showTableMenu = true
            } label: {
                HStack(spacing: 9) {
                    HouseAceMarkView()
                        .frame(width: mark, height: mark)
                        .background(Color.tiles(0x164440))
                    if profile.isWide && room?.callers.isEmpty != false {
                        Text("Family Card House").font(.custom("Georgia-Bold", fixedSize: 21)).kerning(-0.9)
                        Divider().frame(height: 24).padding(.horizontal, 7)
                        Text("Tiles").font(.system(size: 16, weight: .semibold))
                    } else {
                        Text("Tiles").font(.custom("Georgia-Bold", fixedSize: 23)).kerning(-0.7)
                    }
                    Image(systemName: "line.3.horizontal").font(.system(size: 15, weight: .medium))
                }
                .lineLimit(1)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Tiles, table menu")
            if let room, room.isAdmin, !room.pending.isEmpty {
                Button { openHouseSheet(for: room) } label: {
                    Image(systemName: "door.left.hand.open").frame(width: 44, height: 44)
                }
                .accessibilityLabel("\(room.pending.count) waiting to join")
            }
            if let room, !room.callers.isEmpty {
                visitingCameras(room, wide: profile.isWide)
            } else {
                Spacer(minLength: 0)
            }
            Button {
                HouseHaptics.selection()
                tilesFullBoard.toggle()
            } label: {
                Image(systemName: tilesFullBoard ? "arrow.down.right.and.arrow.up.left" : "viewfinder")
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(tilesFullBoard ? "Look closer" : "Show the whole board")
            Button {
                HouseHaptics.light()
                session.pauseSoloForMenu()
                showScores = true
            } label: {
                Image(systemName: "list.number").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Score sheet")
            if let room {
                if room.inExternalCall {
                    Button { showTableMenu = true } label: {
                        Image(systemName: "phone.fill").frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("On another call")
                } else {
                    Button {
                        session.updateLiveMediaState(audio: !room.audioEnabled, externalCall: false)
                    } label: {
                        Image(systemName: room.audioEnabled ? "mic.fill" : "mic.slash.fill")
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel(room.audioEnabled ? "Mute microphone" : "Unmute microphone")
                    Button {
                        session.updateLiveMediaState(video: !room.videoEnabled, externalCall: false)
                    } label: {
                        Image(systemName: room.videoEnabled ? "video.fill" : "video.slash.fill")
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel(room.videoEnabled ? "Turn camera off" : "Turn camera on")
                }
            }
        }
        .buttonStyle(FeltChromePressStyle())
        .font(.system(size: 18, weight: .medium))
        .foregroundStyle(ink)
        .padding(.leading, 12).padding(.trailing, 4)
        .frame(minHeight: profile.isWide ? 58 : (profile.isPhoneLandscape ? 44 : 50))
        .background(paper.ignoresSafeArea(edges: .top))
    }

    private func quietCornerBar(
        profile: TableLayoutProfile,
        isSolo: Bool,
        liveRoom: LiveHouseRoomState?
    ) -> some View {
        HStack(spacing: 8) {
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

            if currentGameKind != nil {
                Button {
                    HouseHaptics.light()
                    session.pauseSoloForMenu()
                    showScores = true
                } label: {
                    topbarTool("Scores", icon: "list.number")
                }
                .buttonStyle(FeltChromePressStyle())
            }
            if let room = liveRoom {
                HStack(spacing: 8) {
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
                        if room.isAdmin && room.gameID != nil {
                            Spacer(minLength: 0)
                            Button {
                                HouseHaptics.light()
                                openHouseSheet(for: room)
                            } label: {
                                Label("Invite", systemImage: "qrcode")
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
    var body: some View {
        RoomSheet(title: rules.kind.shortTitle) {
            ForEach(Array(bullets.enumerated()), id: \.offset) { _, item in
                VStack(alignment: .leading, spacing: 7) {
                    Text(item.0).font(.system(.title3, design: .serif, weight: .semibold))
                    Text(item.1).font(.body).foregroundStyle(Room.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 18)
                RoomLine()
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

struct LiveGameShelf: View {
    let room: LiveHouseRoomState
    var prefs: PersonalPrefs = .default
    let open: (GameKind) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        GeometryReader { geometry in
            let columns = typeSize.isAccessibilitySize ? 1 : geometry.size.width >= 630 ? 3 : 2
            let compact = geometry.size.height < 680
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Open a game")
                            .font(.system(.largeTitle, design: .serif, weight: .semibold))
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button {
                            HouseHaptics.light()
                            dismiss()
                        } label: {
                            Text("Cancel")
                                .font(.body.weight(.medium))
                                .padding(.horizontal, 8)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(FeltChromePressStyle())
                    }
                    let column = GridItem(.flexible(), spacing: 12)
                    LazyVGrid(columns: Array(repeating: column, count: columns), spacing: 12) {
                        ForEach(GameKind.allCases) { kind in
                            let rules = HouseRules(kind, saved: room.savedRules[kind.rawValue])
                            Button { open(kind) } label: {
                                GameChoice(rules: rules, cardWidth: compact ? 32 : 42,
                                           rowHeight: compact ? 134 : 176, live: true, prefs: prefs)
                            }
                            .buttonStyle(FirstSightPressButtonStyle())
                            .accessibilityHint("Open \(kind.shortTitle) for family to join")
                            .disabled(!room.isConnected || room.updatingGame)
                        }
                    }
                }
                .frame(maxWidth: 780)
                .padding(16)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(HousePalette.brandCreamText)
        .background(FeltBackgroundView(style: .house))
    }
}
