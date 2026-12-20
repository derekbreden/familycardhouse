import SwiftUI
import FCHMobileCore

// MARK: - Contextual Per-Game Table Menu Actions (Keeps Live Felt Clean!)

struct TableMenuExtraItem: Identifiable {
    let id: String
    let icon: String
    let title: String
    let subtitle: String
    var isDestructive: Bool = false
    let action: () -> Void
}

@MainActor
@Observable
final class TableMenuExtras {
    var items: [TableMenuExtraItem] = []
    var onStartNewGame: (() -> Void)? = nil
}

/// Unified native room shell hosting BOTH offline Solo play (via `SoloTableSession`)
/// and live family multiplayer (via `LiveHouseRoomState`) through the exact same
/// six native SwiftUI game views — zero WKWebView, zero bottom tab bar, zero hair-trigger exits.
struct TableRoomView: View {
    @Bindable var session: HouseSessionModel
    @Environment(\.dismiss) private var dismiss

    @State private var menuExtras = TableMenuExtras()
    @State private var showTableMenu = false
    @State private var showFamilyVideoSheet = false
    @State private var showNewDealConfirm = false
    @State private var showLeaveConfirm = false
    @State private var pendingSwitchGame: GameKind? = nil

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            ZStack {
                FeltBackgroundView()

                switch session.activeTable {
                case .solo(let solo):
                    VStack(spacing: 0) {
                        quietCornerBar(
                            profile: profile,
                            isSolo: true,
                            liveRoom: nil
                        )
                        if let err = solo.lastError {
                            errorBanner(err)
                        }
                        gameCanvas(
                            snapshot: solo.view,
                            seatID: solo.humanSeatID,
                            presence: .solo
                        )
                    }

                case .live(let room):
                    VStack(spacing: 0) {
                        quietCornerBar(
                            profile: profile,
                            isSolo: false,
                            liveRoom: room
                        )
                        if let err = room.lastError {
                            errorBanner(err)
                        }
                        if let activeView = room.activeGame {
                            gameCanvas(
                                snapshot: activeView,
                                seatID: room.yourSeatID ?? activeView.seat ?? session.humanDisplayName,
                                presence: TablePresenceContext(
                                    isSolo: false,
                                    onlineSeatIDs: Set(room.onlineSeatIDs),
                                    videoEnabled: room.videoEnabled,
                                    audioEnabled: room.audioEnabled,
                                    inExternalCall: room.inExternalCall,
                                    houseName: room.houseName,
                                    peerMediaStates: session.videoManager.peerMediaStates
                                )
                            )
                        } else {
                            liveLobbyView(room, profile: profile)
                        }
                    }

                case .none:
                    VStack(spacing: 14) {
                        Text("No table open")
                            .font(.system(.title3, design: .serif, weight: .bold))
                            .foregroundStyle(HousePalette.textPrimary)
                        Button("Back to Home") {
                            dismiss()
                        }
                        .buttonStyle(BrassPrimaryButtonStyle())
                        .frame(maxWidth: 220)
                    }
                }
            }
        }
        .environment(session.videoManager)
        .environment(menuExtras)
        .onAppear {
            syncNewGameHandler()
        }
        .onChange(of: currentGameKind) { _, _ in
            menuExtras.items = []
            syncNewGameHandler()
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .sheet(isPresented: $showTableMenu) {
            TableMenuSheet(
                session: session,
                currentGame: currentGameKind,
                contextualItems: menuExtras.items,
                onRequestNewDeal: {
                    showTableMenu = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                        showNewDealConfirm = true
                    }
                },
                onRequestSwitchGame: { kind in
                    showTableMenu = false
                    if isMidGame {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                            pendingSwitchGame = kind
                        }
                    } else {
                        performSwitchGame(to: kind)
                    }
                },
                onRequestLeave: {
                    showTableMenu = false
                    if isMidGame {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                            showLeaveConfirm = true
                        }
                    } else {
                        session.leaveActiveTable()
                    }
                },
                onOpenMyDeck: {
                    showTableMenu = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                        session.showPrefsSheet = true
                    }
                },
                onOpenFamilyVideo: {
                    showTableMenu = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                        showFamilyVideoSheet = true
                    }
                }
            )
            .preferredColorScheme(.dark)
            .tint(HousePalette.brass)
        }
        .sheet(isPresented: $showFamilyVideoSheet) {
            FamilyVideoInfoSheet(
                onJoinFamilyTable: {
                    showFamilyVideoSheet = false
                    session.leaveTableAndOpenJoin()
                }
            )
            .preferredColorScheme(.dark)
            .tint(HousePalette.brass)
        }
        .sheet(isPresented: $session.showQuickRulesSheet) {
            if let kind = currentGameKind {
                QuickRulesSheet(kind: kind)
                    .preferredColorScheme(.dark)
                    .tint(HousePalette.brass)
            }
        }
        .confirmationDialog("Start a Fresh Deal?", isPresented: $showNewDealConfirm, titleVisibility: .visible) {
            Button("Deal Fresh Cards", role: .destructive) {
                session.restartSoloGame()
            }
            Button("Keep Playing", role: .cancel) {}
        } message: {
            Text("Resets the current hand and deals fresh cards.")
        }
        .confirmationDialog("Leave This Table?", isPresented: $showLeaveConfirm, titleVisibility: .visible) {
            Button("Leave Table", role: .destructive) {
                session.leaveActiveTable()
            }
            Button("Stay at Table", role: .cancel) {}
        } message: {
            Text(leaveConfirmationMessage)
        }
        .confirmationDialog(
            "Switch to \(pendingSwitchGame?.shortTitle ?? "Another Game")?",
            isPresented: Binding(
                get: { pendingSwitchGame != nil },
                set: { if !$0 { pendingSwitchGame = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let nextKind = pendingSwitchGame {
                Button("Switch to \(nextKind.shortTitle)", role: .destructive) {
                    performSwitchGame(to: nextKind)
                    pendingSwitchGame = nil
                }
            }
            Button("Stay in \(currentGameKind?.shortTitle ?? "Game")", role: .cancel) {
                pendingSwitchGame = nil
            }
        } message: {
            Text("Your current hand will end and a fresh table will be dealt.")
        }
    }

    private var currentGameKind: GameKind? {
        switch session.activeTable {
        case .solo(let solo): return solo.kind
        case .live(let room): return room.activeGame?.kind
        case .none: return nil
        }
    }

    private var isMidGame: Bool {
        switch session.activeTable {
        case .solo(let solo):
            return !solo.view.finished && !solo.isSummaryPhase
        case .live(let room):
            return room.activeGame != nil
        case .none:
            return false
        }
    }

    private var leaveConfirmationMessage: String {
        switch session.activeTable {
        case .live(let room):
            return "You’ll leave \(room.houseName)’s table and video call. You can rejoin from the home screen anytime."
        case .solo, .none:
            return "Your current solo hand will close and return to the game shelf."
        }
    }

    private func performSwitchGame(to kind: GameKind) {
        switch session.activeTable {
        case .solo:
            session.switchSoloGame(to: kind)
        case .live:
            session.startLiveGame(kind)
        case .none:
            break
        }
    }

    private func syncNewGameHandler() {
        switch session.activeTable {
        case .solo:
            menuExtras.onStartNewGame = { session.restartSoloGame() }
        case .live(let room):
            if room.isAdmin, let kind = room.activeGame?.kind {
                menuExtras.onStartNewGame = { session.startLiveGame(kind) }
            } else {
                menuExtras.onStartNewGame = nil
            }
        case .none:
            menuExtras.onStartNewGame = nil
        }
    }

    // MARK: - Calm, Grandpa-Safe Top Corners (Zero 1-Tap Exits, First-Class Video Presence)

    private func quietCornerBar(
        profile: TableLayoutProfile,
        isSolo: Bool,
        liveRoom: LiveHouseRoomState?
    ) -> some View {
        HStack(spacing: 8) {
            // Top-Left: Single calm Table Menu button (never an accidental back/exit arrow!)
            Button {
                HouseHaptics.light()
                showTableMenu = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: profile.isCompact ? 13 : 14, weight: .semibold))
                    if profile.isWide {
                        Text("Menu")
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .foregroundStyle(HousePalette.textPrimary)
                .padding(.horizontal, profile.isWide ? 13 : 11)
                .frame(height: 34)
                .background(HousePalette.well.opacity(0.76), in: Capsule(style: .circular))
                .overlay(Capsule(style: .circular).strokeBorder(HousePalette.hairlineStrong, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Table Menu")

            if let liveRoom, profile.isWide {
                // Quiet borderless house name on the felt (never looks like a second button)
                HStack(spacing: 6) {
                    Circle()
                        .fill(liveRoom.isConnected ? HousePalette.liveEmerald : HousePalette.brass)
                        .frame(width: 7, height: 7)
                    Text(liveRoom.houseName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HousePalette.textSecondary)
                        .lineLimit(1)
                }
                .padding(.leading, 4)
            }

            Spacer(minLength: 8)

            // Top-Right: Conventional Meeting-Standard Video & Voice Dock
            // Quiet recessed camera-off slot in Solo so the table's video identity stays visible;
            // familiar Mic / Cam toggles with unmistakable on/off states on live family tables.
            if isSolo {
                Button {
                    HouseHaptics.light()
                    showFamilyVideoSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "video.slash.fill")
                            .font(.system(size: 12.5, weight: .semibold))
                        if profile.isWide {
                            Text("Video Off")
                                .font(.caption.weight(.semibold))
                        }
                    }
                    .foregroundStyle(HousePalette.textSecondary.opacity(0.88))
                    .padding(.horizontal, profile.isWide ? 12 : 11)
                    .frame(height: 34)
                    .background(HousePalette.well.opacity(0.46), in: Capsule(style: .circular))
                    .overlay(
                        Capsule(style: .circular).strokeBorder(HousePalette.hairline.opacity(0.85), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Family video off in solo practice. Tap for family table details.")
            } else if let room = liveRoom {
                HStack(spacing: 8) {
                    if room.inExternalCall {
                        Button {
                            HouseHaptics.light()
                            showTableMenu = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "phone.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("On Another Call")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(HousePalette.textPrimary)
                            .padding(.horizontal, 11)
                            .frame(height: 34)
                            .background(HousePalette.chromeBg, in: Capsule(style: .circular))
                            .overlay(Capsule(style: .circular).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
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
                            label: profile.isWide ? (room.videoEnabled ? "Cam" : "Cam Off") : nil,
                            active: room.videoEnabled
                        ) {
                            session.updateLiveMediaState(video: !room.videoEnabled, externalCall: false)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, profile.isWide ? 18 : 12)
        .padding(.top, profile.isLandscape ? 6 : 6)
        .padding(.bottom, profile.isLandscape ? 2 : 4)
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
            .frame(height: 34)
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
        .buttonStyle(.plain)
    }

    // MARK: - Live Lobby (Seated Around the Parlor Table Before Host Deals)

    private func liveLobbyView(_ room: LiveHouseRoomState, profile: TableLayoutProfile) -> some View {
        let myID = room.yourSeatID
        let otherSeats = room.seats.filter { $0.id != myID }
        let mySeat = room.seats.first(where: { $0.id == myID })

        return GeometryReader { geo in
            let isLandscape = profile.isLandscape
            ScrollView(showsIndicators: false) {
                VStack(spacing: isLandscape ? 14 : 18) {
                    VStack(spacing: 4) {
                        Text(room.houseName)
                            .font(.system(size: isLandscape ? 26 : 28, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)
                        Text(
                            room.isAdmin
                                ? "Pick a game to deal everyone in."
                                : "Waiting for your host to deal."
                        )
                        .font(.subheadline)
                        .foregroundStyle(HousePalette.textSecondary)
                        .multilineTextAlignment(.center)
                    }
                    .padding(.top, isLandscape ? 6 : 12)

                    ZStack {
                        TableFeltRim(cornerRadius: isLandscape ? 54 : 38)
                            .padding(.horizontal, isLandscape ? 48 : 14)
                            .padding(.vertical, isLandscape ? 28 : 22)

                        VStack(spacing: isLandscape ? 16 : 18) {
                            if !otherSeats.isEmpty {
                                HStack(spacing: isLandscape ? 28 : 16) {
                                    ForEach(otherSeats) { seat in
                                        lobbySeatPod(seat, room: room, compact: profile.isCompact)
                                    }
                                }
                            }

                            if room.isAdmin {
                                LazyVGrid(
                                    columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: isLandscape ? 3 : 2),
                                    spacing: 10
                                ) {
                                    ForEach(GameKind.allCases) { kind in
                                        Button {
                                            HouseHaptics.medium()
                                            session.startLiveGame(kind)
                                        } label: {
                                            VStack(alignment: .leading, spacing: 5) {
                                                Image(systemName: kind.sfSymbolName)
                                                    .font(.headline)
                                                    .foregroundStyle(HousePalette.brass)
                                                Text(kind.shortTitle)
                                                    .font(.system(size: 16, weight: .bold, design: .serif))
                                                    .foregroundStyle(HousePalette.textPrimary)
                                                    .lineLimit(1)
                                                Text(
                                                    kind.minPlayers == kind.maxPlayers
                                                        ? "\(kind.minPlayers) players"
                                                        : "\(kind.minPlayers)–\(kind.maxPlayers) players"
                                                )
                                                .font(.caption)
                                                .foregroundStyle(HousePalette.textMuted)
                                            }
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 12)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(HousePalette.well.opacity(0.86), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(HousePalette.hairlineStrong, lineWidth: 1))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .frame(maxWidth: isLandscape ? 620 : 340)
                                .padding(.horizontal, isLandscape ? 30 : 12)
                            } else {
                                VStack(spacing: 10) {
                                    ZStack {
                                        PlayingCardBackView(style: .pine, width: 46)
                                            .rotationEffect(.degrees(-10))
                                            .offset(x: -14, y: 2)
                                        PlayingCardBackView(style: .midnight, width: 46)
                                            .rotationEffect(.degrees(10))
                                            .offset(x: 14, y: 2)
                                        PlayingCardBackView(style: .burgundy, width: 50)
                                    }
                                    Text("\(room.onlineSeatIDs.count) of \(max(room.seats.count, room.onlineSeatIDs.count)) here")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(HousePalette.textSecondary)
                                }
                                .padding(.vertical, 36)
                            }

                            if let me = mySeat {
                                lobbySeatPod(me, room: room, compact: profile.isCompact, isYou: true)
                            }
                        }
                        .padding(.vertical, 12)
                    }
                    .frame(minHeight: isLandscape ? min(560, geo.size.height - 90) : 440)
                    .frame(maxWidth: isLandscape ? 880 : 480)
                }
                .padding(.horizontal, isLandscape ? 28 : 16)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func lobbySeatPod(_ seat: PublicSeatWire, room: LiveHouseRoomState, compact: Bool, isYou: Bool = false) -> some View {
        let online = room.onlineSeatIDs.contains(seat.id)
        let presence = TablePresenceContext(
            isSolo: false,
            onlineSeatIDs: Set(room.onlineSeatIDs),
            videoEnabled: room.videoEnabled,
            audioEnabled: room.audioEnabled,
            inExternalCall: room.inExternalCall,
            houseName: room.houseName,
            peerMediaStates: session.videoManager.peerMediaStates
        )
        let statLabel: String = {
            if isYou {
                return seat.role == .host ? "You · Host" : "You"
            }
            if seat.role == .host {
                return online ? "Host · Here" : "Host · Away"
            }
            return online ? "Here" : "Away"
        }()
        return TableSeatPod(
            name: seat.name,
            videoState: presence.videoState(for: seat.id),
            seatID: seat.id,
            stat: statLabel,
            compact: compact
        )
    }

    // MARK: - Unified 6-Game Dispatch Canvas

    @ViewBuilder
    private func gameCanvas(snapshot: SeatViewSnapshot, seatID: String, presence: TablePresenceContext) -> some View {
        switch snapshot.kind {
        case .pitch:
            if let state = snapshot.pitchState() {
                PitchGameView(
                    snapshot: snapshot,
                    state: state,
                    seatID: seatID,
                    isSolo: presence.isSolo,
                    presence: presence,
                    prefs: session.personalPrefs,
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
                    isSolo: presence.isSolo,
                    presence: presence,
                    prefs: session.personalPrefs,
                    onAction: { session.submitTableAction($0) }
                )
            }
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(HousePalette.alertCoral)
            Text(message)
                .font(.caption.weight(.medium))
                .foregroundStyle(HousePalette.textPrimary)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(HousePalette.backBurgundy.opacity(0.92))
    }
}

// MARK: - Calm Pause / Table Menu Sheet (Grandpa-Safe Navigation)

struct TableMenuSheet: View {
    @Bindable var session: HouseSessionModel
    let currentGame: GameKind?
    var contextualItems: [TableMenuExtraItem] = []
    let onRequestNewDeal: () -> Void
    let onRequestSwitchGame: (GameKind) -> Void
    let onRequestLeave: () -> Void
    let onOpenMyDeck: () -> Void
    let onOpenFamilyVideo: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var showSwitchGames = false

    private var isSolo: Bool {
        session.activeTable?.isSolo ?? true
    }

    private var canSwitchGame: Bool {
        switch session.activeTable {
        case .solo: return true
        case .live(let room): return room.isAdmin
        case .none: return false
        }
    }

    private var houseSubtitle: String {
        switch session.activeTable {
        case .live(let room):
            return "\(room.houseName) · \(room.connectionBadgeText)"
        case .solo:
            return "Solo practice · Computer seats"
        case .none:
            return "Family Card House"
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackgroundView()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        // Game Header
                        VStack(spacing: 4) {
                            Text(currentGame?.title ?? "Card Table")
                                .font(.system(size: 26, weight: .bold, design: .serif))
                                .foregroundStyle(HousePalette.textPrimary)
                            Text(houseSubtitle)
                                .font(.subheadline)
                                .foregroundStyle(HousePalette.textSecondary)
                        }
                        .padding(.top, 4)

                        // Unmistakable, comforting Resume button right at the top of the menu
                        Button {
                            HouseHaptics.light()
                            dismiss()
                        } label: {
                            Label("Resume \(currentGame?.shortTitle ?? "Game")", systemImage: "play.fill")
                        }
                        .buttonStyle(BrassPrimaryButtonStyle())

                        // Contextual Game Actions (e.g., Bridge Auction Record, Tiles Word Check, Rolling Green End Round)
                        if !contextualItems.isEmpty {
                            VStack(spacing: 1) {
                                ForEach(Array(contextualItems.enumerated()), id: \.element.id) { idx, item in
                                    if idx > 0 {
                                        menuDivider
                                    }
                                    Button {
                                        HouseHaptics.light()
                                        dismiss()
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                                            item.action()
                                        }
                                    } label: {
                                        HStack(spacing: 12) {
                                            Image(systemName: item.icon)
                                                .font(.system(size: 16, weight: .semibold))
                                                .foregroundStyle(item.isDestructive ? HousePalette.alertCoral : HousePalette.brass)
                                                .frame(width: 28)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(item.title)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(item.isDestructive ? HousePalette.alertCoral : HousePalette.textPrimary)
                                                Text(item.subtitle)
                                                    .font(.caption)
                                                    .foregroundStyle(HousePalette.textMuted)
                                            }
                                            Spacer()
                                            Image(systemName: "chevron.right")
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(HousePalette.textMuted)
                                        }
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 14)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .background(HousePalette.well.opacity(0.84), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(HousePalette.hairline, lineWidth: 1))
                        }

                        // Group 1: Comfort, Rules & Family Video
                        VStack(spacing: 1) {
                            if let kind = currentGame {
                                NavigationLink {
                                    QuickRulesContentView(kind: kind)
                                } label: {
                                    menuRow(
                                        icon: "book.closed.fill",
                                        title: "Quick Rules",
                                        subtitle: "How \(kind.shortTitle) is played and scored"
                                    )
                                }
                                .buttonStyle(.plain)
                                menuDivider
                            }

                            Button(action: onOpenMyDeck) {
                                menuRow(
                                    icon: "slider.horizontal.3",
                                    title: "My Deck & Card Size",
                                    subtitle: "Handedness, 4-color suits, Extra Large print"
                                )
                            }
                            .buttonStyle(.plain)

                            menuDivider

                            if case .live(let room) = session.activeTable {
                                liveMediaMenuSection(room)
                            } else {
                                Button(action: onOpenFamilyVideo) {
                                    menuRow(
                                        icon: "video.fill",
                                        title: "Family Video",
                                        subtitle: "Off in solo · Join a family table for live video"
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .background(HousePalette.well.opacity(0.84), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(HousePalette.hairline, lineWidth: 1))

                        // Group 2: Table Controls (Host / Solo Switch Game & Fresh Deal)
                        if canSwitchGame || isSolo {
                        VStack(spacing: 1) {
                            if canSwitchGame {
                            Button {
                                HouseHaptics.light()
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                    showSwitchGames.toggle()
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "square.grid.2x2.fill")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(HousePalette.brass)
                                        .frame(width: 28)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Switch Game")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(HousePalette.textPrimary)
                                        Text("Choose another game")
                                            .font(.caption)
                                            .foregroundStyle(HousePalette.textMuted)
                                    }
                                    Spacer()
                                    Image(systemName: showSwitchGames ? "chevron.up" : "chevron.down")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(HousePalette.textMuted)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 14)
                            }
                            .buttonStyle(.plain)

                            if showSwitchGames {
                                menuDivider
                                LazyVGrid(
                                    columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                                    spacing: 8
                                ) {
                                    ForEach(GameKind.allCases) { kind in
                                        let isCurrent = kind == currentGame
                                        Button {
                                            HouseHaptics.selection()
                                            if isCurrent {
                                                dismiss()
                                            } else {
                                                onRequestSwitchGame(kind)
                                            }
                                        } label: {
                                            HStack(spacing: 7) {
                                                Image(systemName: isCurrent ? "checkmark.circle.fill" : kind.sfSymbolName)
                                                    .font(.caption.weight(.bold))
                                                    .foregroundStyle(isCurrent ? HousePalette.brassInk : HousePalette.brass)
                                                Text(kind.shortTitle)
                                                    .font(.caption.weight(.bold))
                                                    .foregroundStyle(isCurrent ? HousePalette.brassInk : HousePalette.textPrimary)
                                                    .lineLimit(1)
                                                Spacer(minLength: 0)
                                            }
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 10)
                                            .background(
                                                isCurrent ? HousePalette.brass : HousePalette.raised.opacity(0.72),
                                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(12)
                            }
                            }

                            if isSolo {
                                if canSwitchGame {
                                    menuDivider
                                }
                                Button(action: onRequestNewDeal) {
                                    HStack(spacing: 12) {
                                        Image(systemName: "arrow.clockwise")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(HousePalette.brass)
                                            .frame(width: 28)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("New Game")
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(HousePalette.textPrimary)
                                            Text("Reset scores and deal from scratch")
                                                .font(.caption)
                                                .foregroundStyle(HousePalette.textMuted)
                                        }
                                        Spacer()
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 14)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .background(HousePalette.well.opacity(0.84), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(HousePalette.hairline, lineWidth: 1))
                        }

                        // Group 3: Deliberate Exit (Clearly Separated)
                        Button(action: onRequestLeave) {
                            HStack(spacing: 12) {
                                Image(systemName: "rectangle.portrait.and.arrow.right")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(HousePalette.alertCoral)
                                    .frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Leave Table")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(HousePalette.alertCoral)
                                    Text(isSolo ? "Return to the game shelf" : "Step away from this family table")
                                        .font(.caption)
                                        .foregroundStyle(HousePalette.textMuted)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .background(HousePalette.well.opacity(0.84), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(HousePalette.alertCoral.opacity(0.32), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Table Menu")
            #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Resume") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(HousePalette.brass)
                }
            }
        }
    }

    private func menuRow(
        icon: String,
        title: String,
        subtitle: String,
        iconColor: Color = HousePalette.brass
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HousePalette.textPrimary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(HousePalette.textMuted)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(HousePalette.textMuted.opacity(0.7))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }

    private var menuDivider: some View {
        Rectangle()
            .fill(HousePalette.hairline)
            .frame(height: 1)
            .padding(.leading, 56)
    }

    private func liveMediaMenuSection(_ room: LiveHouseRoomState) -> some View {
        let micBinding = Binding<Bool>(
            get: { room.audioEnabled && !room.inExternalCall },
            set: { next in session.updateLiveMediaState(audio: next, externalCall: false) }
        )
        let camBinding = Binding<Bool>(
            get: { room.videoEnabled && !room.inExternalCall },
            set: { next in session.updateLiveMediaState(video: next, externalCall: false) }
        )
        let externalCallBinding = Binding<Bool>(
            get: { room.inExternalCall },
            set: { next in
                session.updateLiveMediaState(
                    audio: next ? false : room.audioEnabled,
                    video: next ? false : room.videoEnabled,
                    externalCall: next
                )
            }
        )

        return VStack(alignment: .leading, spacing: 10) {
            Text("Family Video & Voice")
                .font(.caption.weight(.bold))
                .foregroundStyle(HousePalette.textSecondary)

            Toggle(isOn: micBinding) {
                Label("Microphone", systemImage: micBinding.wrappedValue ? "mic.fill" : "mic.slash.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HousePalette.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .tint(HousePalette.liveEmerald)

            Toggle(isOn: camBinding) {
                Label("Camera", systemImage: camBinding.wrappedValue ? "video.fill" : "video.slash.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HousePalette.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .tint(HousePalette.liveEmerald)

            Toggle(isOn: externalCallBinding) {
                Label("Using FaceTime / Another Call", systemImage: "phone.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(HousePalette.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .tint(HousePalette.brass)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }
}

// MARK: - Calm Solo Family Video Info Sheet

struct FamilyVideoInfoSheet: View {
    let onJoinFamilyTable: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackgroundView()
                VStack(spacing: 22) {
                    Spacer(minLength: 8)

                    ZStack {
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .fill(HousePalette.baizeCenter.opacity(0.65))
                            .frame(width: 210, height: 126)
                            .overlay(
                                RoundedRectangle(cornerRadius: 28, style: .continuous)
                                    .strokeBorder(HousePalette.brass.opacity(0.45), lineWidth: 1.5)
                            )

                        HStack(spacing: -8) {
                            PlayingCardBackView(style: .burgundy, width: 26)
                                .rotationEffect(.degrees(-8))
                            PlayingCardBackView(style: .midnight, width: 26)
                                .rotationEffect(.degrees(8))
                        }

                        miniCameraChip(active: true).offset(x: -102, y: 0)
                        miniCameraChip(active: true).offset(x: -44, y: -64)
                        miniCameraChip(active: true).offset(x: 44, y: -64)
                        miniCameraChip(active: true).offset(x: 102, y: 0)
                    }
                    .frame(height: 168)

                    VStack(spacing: 8) {
                        Text("Video is off in solo practice")
                            .font(.system(size: 22, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)
                            .multilineTextAlignment(.center)

                        Text("Join a family table hosted on Mac or Windows to play together with live camera and voice at every chair.")
                            .font(.subheadline)
                            .foregroundStyle(HousePalette.textSecondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 12)

                    VStack(spacing: 10) {
                        Button {
                            HouseHaptics.light()
                            dismiss()
                        } label: {
                            Text("Resume Solo Game")
                        }
                        .buttonStyle(BrassPrimaryButtonStyle())

                        Button {
                            HouseHaptics.medium()
                            onJoinFamilyTable()
                        } label: {
                            Label("Join a Family Table", systemImage: "person.2.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 46)
                        }
                        .buttonStyle(FeltRaisedButtonStyle())
                    }

                    Spacer(minLength: 8)
                }
                .padding(22)
                .frame(maxWidth: 420)
            }
            .navigationTitle("Family Video")
            #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(HousePalette.brass)
                }
            }
        }
    }

    private func miniCameraChip(active: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(HousePalette.well)
                .frame(width: 40, height: 30)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(HousePalette.brass.opacity(0.55), lineWidth: 1)
                )
            Image(systemName: active ? "video.fill" : "video.slash.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(active ? HousePalette.liveEmerald : HousePalette.textMuted)
        }
        .shadow(color: .black.opacity(0.32), radius: 4, y: 2)
    }
}

// MARK: - Tailored Plain-Language Quick Rules Sheet

private struct QuickRulesSheet: View {
    let kind: GameKind
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            QuickRulesContentView(kind: kind)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                            .foregroundStyle(HousePalette.brass)
                    }
                }
        }
    }
}

struct QuickRulesContentView: View {
    let kind: GameKind

    var body: some View {
        ZStack {
            FeltBackgroundView()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    Text(kind.title)
                        .font(.system(size: 28, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)

                    ForEach(Array(bullets.enumerated()), id: \.offset) { idx, item in
                        HStack(alignment: .top, spacing: 12) {
                            Text("\(idx + 1)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(HousePalette.brassInk)
                                .frame(width: 24, height: 24)
                                .background(HousePalette.brass, in: Circle())
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.0)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(HousePalette.textPrimary)
                                Text(item.1)
                                    .font(.subheadline)
                                    .foregroundStyle(HousePalette.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(HousePalette.well.opacity(0.78), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(HousePalette.hairline, lineWidth: 1))
                    }
                }
                .padding(20)
            }
        }
        .navigationTitle("Quick Rules")
        #if canImport(UIKit)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private var bullets: [(String, String)] {
        switch kind {
        case .pitch:
            return [
                ("Bid out of 13 points", "High Ace (1), Low 2 (1), Jack (1), Off-Jack (1), High Joker (1), Low Joker (1), Ten (1), Trump 3 (3), and Off-3 (3). Point cards can only be discarded as an enforced last resort."),
                ("Trump only", "Off-suit cards are discarded before play; only trump (including Jokers, Off-Jack, and Off-3) may be played. Players out of trump sit out remaining tricks."),
                ("Secret partner", "In 5-handed Pitch, after naming trump the high bidder chooses a partner card or Play Alone. Whoever holds that card quietly teams up with the bidder."),
                ("Make your bid or go set", "Take at least as many points as you bid; otherwise you lose your bid amount."),
            ]
        case .rollingGreen:
            return [
                ("Swirl to mix 4 decks", "Drag across the felt circle to mix all 4 decks face down before dealing."),
                ("Draw & build sets", "Draw from the remaining circle, lay down 3-of-a-kind sets or runs, or play cards into the center."),
                ("Claim the center", "Grab center cards or discard to keep your hand moving until someone goes out."),
            ]
        case .nerts:
            return [
                ("Empty your Nerts pile first", "Your 13-card Nerts pile is the race — empty it and tap Call Nerts to end the round."),
                ("Build Ace → King in the center", "Everyone plays onto the shared center Ace piles at the same time (+1 point per card you play there)."),
                ("Stack alternating colors below", "Build your 4 work columns descending in alternating red/black colors, or flip 3 cards from your Stock."),
            ]
        case .cribbage:
            return [
                ("Tuck 2 cards into the Crib", "The dealer gets the extra 4-card Crib hand at the end of the round."),
                ("Peg up to 31", "Take turns playing cards while calling running totals. Score +2 for hitting 15 or 31, pairs, and runs; say Go when you can’t stay under 31."),
                ("Count your hand + Starter", "Every combination adding to 15 scores 2, pairs score 2, runs score 1 per card, and Nobs (Jack matching Starter suit) scores 1."),
            ]
        case .bridge:
            return [
                ("Bid tricks above 6", "A bid of 1♥ promises 7 tricks with Hearts as trump; 3NT promises 9 tricks with no trump."),
                ("Declarer plays Dummy (North)", "After the opening lead, Dummy lays their 13 cards face up. If you are Declarer, you tap cards for both South and Dummy (North)."),
                ("Follow suit & make your contract", "Always follow the led suit if you can. Making your contract scores below the line toward Game (100 pts)."),
            ]
        case .tiles:
            return [
                ("Place tiles & build words", "Tap a tile on your wooden rack, then tap a board square. Your first word must cover the center ★ star."),
                ("Use bonus squares", "2L / 3L multiply a single letter; 2W / 3W multiply the whole word."),
                ("Shared dictionary & free challenges", "Anyone can look up a word in the shared dictionary, and challenging an opponent’s word carries zero penalty."),
            ]
        }
    }
}
