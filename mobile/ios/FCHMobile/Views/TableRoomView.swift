import SwiftUI
import FCHMobileCore

/// Unified native room shell hosting BOTH offline Solo play (via `SoloTableSession`)
/// and live family multiplayer (via `LiveHouseRoomState`) through the exact same
/// six native SwiftUI game views — zero WKWebView, zero bottom tab bar, zero hair-trigger exits.
struct TableRoomView: View {
    @Bindable var session: HouseSessionModel
    @Environment(\.dismiss) private var dismiss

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
                                    houseName: room.houseName
                                )
                            )
                        } else {
                            liveLobbyView(room)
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
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .sheet(isPresented: $showTableMenu) {
            TableMenuSheet(
                session: session,
                currentGame: currentGameKind,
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

            // Top-Right: First-Class Family Video & Voice Dock
            // Visibly disabled/muted in Solo so players immediately see what the app is built around;
            // live & interactive in a family table!
            if isSolo {
                Button {
                    HouseHaptics.light()
                    showFamilyVideoSheet = true
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "video.slash.fill")
                            .font(.system(size: 12.5, weight: .semibold))
                        Image(systemName: "mic.slash.fill")
                            .font(.system(size: 12, weight: .semibold))
                        if profile.isWide {
                            Text("Video Off")
                                .font(.caption.weight(.semibold))
                        }
                    }
                    .foregroundStyle(HousePalette.textSecondary.opacity(0.78))
                    .padding(.horizontal, profile.isWide ? 12 : 10)
                    .frame(height: 34)
                    .background(HousePalette.well.opacity(0.54), in: Capsule(style: .circular))
                    .overlay(
                        Capsule(style: .circular).strokeBorder(
                            HousePalette.hairlineStrong.opacity(0.85),
                            style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                        )
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Family video off in solo practice. Tap to learn about family video tables.")
            } else if let room = liveRoom {
                // Calm, well-separated Mic & Cam controls only ("On Another Call" stays safely inside Menu)
                HStack(spacing: 10) {
                    mediaTogglePill(
                        icon: room.audioEnabled && !room.inExternalCall ? "mic.fill" : "mic.slash.fill",
                        label: profile.isWide ? (room.audioEnabled && !room.inExternalCall ? "Mic On" : "Muted") : nil,
                        active: room.audioEnabled && !room.inExternalCall
                    ) {
                        session.updateLiveMediaState(audio: !room.audioEnabled, externalCall: false)
                    }

                    mediaTogglePill(
                        icon: room.videoEnabled && !room.inExternalCall ? "video.fill" : "video.slash.fill",
                        label: profile.isWide ? (room.videoEnabled && !room.inExternalCall ? "Cam On" : "Cam Off") : nil,
                        active: room.videoEnabled && !room.inExternalCall
                    ) {
                        session.updateLiveMediaState(video: !room.videoEnabled, externalCall: false)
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
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .bold))
                if let label {
                    Text(label)
                        .font(.caption.weight(.semibold))
                }
            }
            .foregroundStyle(active ? HousePalette.brassInk : HousePalette.textSecondary)
            .padding(.horizontal, label == nil ? 10 : 11)
            .frame(height: 34)
            .background(active ? HousePalette.brass : HousePalette.well.opacity(0.76), in: Capsule(style: .circular))
            .overlay(Capsule(style: .circular).strokeBorder(active ? Color.clear : HousePalette.hairlineStrong, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Live Lobby (Seated Before Host Deals)

    private func liveLobbyView(_ room: LiveHouseRoomState) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 20) {
                VStack(spacing: 6) {
                    Text("Seated at \(room.houseName)")
                        .font(.system(size: 26, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)
                    Text(
                        room.isAdmin
                            ? "Pick a game below to deal everyone in."
                            : "Waiting for your host to deal — video stays open while you visit."
                    )
                    .font(.subheadline)
                    .foregroundStyle(HousePalette.textSecondary)
                    .multilineTextAlignment(.center)
                }
                .padding(.top, 14)

                // Small seated video portraits in the lobby
                if !room.seats.isEmpty {
                    HStack(spacing: 14) {
                        ForEach(room.seats) { seat in
                            let online = room.onlineSeatIDs.contains(seat.id)
                            TableSeatPod(
                                name: seat.name,
                                videoState: online
                                    ? (room.videoEnabled ? .liveCamera(speaking: false) : .liveAudioOnly(speaking: false))
                                    : .liveOffline,
                                stat: seat.id == room.yourSeatID ? "You" : (online ? "Here" : "Away"),
                                compact: false
                            )
                        }
                    }
                    .padding(.vertical, 6)
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(GameKind.allCases) { kind in
                        Button {
                            HouseHaptics.medium()
                            session.startLiveGame(kind)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Image(systemName: kind.sfSymbolName)
                                    .font(.title3)
                                    .foregroundStyle(HousePalette.brass)
                                Text(kind.shortTitle)
                                    .font(.system(size: 16, weight: .bold, design: .serif))
                                    .foregroundStyle(HousePalette.textPrimary)
                                Text("\(kind.minPlayers)–\(kind.maxPlayers) players")
                                    .font(.caption)
                                    .foregroundStyle(HousePalette.textMuted)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(HousePalette.well.opacity(0.82), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(HousePalette.hairlineStrong, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: 540)
        }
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
                                        icon: "video.slash.fill",
                                        title: "Family Video & Voice",
                                        subtitle: "Off in solo practice · Turns on at a family table",
                                        iconColor: HousePalette.textMuted
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .background(HousePalette.well.opacity(0.84), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(HousePalette.hairline, lineWidth: 1))

                        // Group 2: Table Controls (Switch Game / New Deal)
                        VStack(spacing: 1) {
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
                                        Text("Choose from all six family classics")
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

                            if isSolo {
                                menuDivider
                                Button(action: onRequestNewDeal) {
                                    menuRow(
                                        icon: "arrow.clockwise",
                                        title: "Start a Fresh Deal",
                                        subtitle: "Shuffle and deal a brand-new hand"
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .background(HousePalette.well.opacity(0.84), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(HousePalette.hairline, lineWidth: 1))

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
        VStack(alignment: .leading, spacing: 10) {
            Text("Family Video & Voice")
                .font(.caption.weight(.bold))
                .foregroundStyle(HousePalette.textSecondary)
            HStack(spacing: 8) {
                Button {
                    session.updateLiveMediaState(audio: !room.audioEnabled, externalCall: false)
                } label: {
                    Label(room.audioEnabled ? "Mic On" : "Muted", systemImage: room.audioEnabled ? "mic.fill" : "mic.slash.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(room.audioEnabled ? HousePalette.brass : HousePalette.raised, in: RoundedRectangle(cornerRadius: 10))
                        .foregroundStyle(room.audioEnabled ? HousePalette.brassInk : HousePalette.textPrimary)
                }
                .buttonStyle(.plain)

                Button {
                    session.updateLiveMediaState(video: !room.videoEnabled, externalCall: false)
                } label: {
                    Label(room.videoEnabled ? "Cam On" : "Cam Off", systemImage: room.videoEnabled ? "video.fill" : "video.slash.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(room.videoEnabled ? HousePalette.brass : HousePalette.raised, in: RoundedRectangle(cornerRadius: 10))
                        .foregroundStyle(room.videoEnabled ? HousePalette.brassInk : HousePalette.textPrimary)
                }
                .buttonStyle(.plain)
            }

            Button {
                let next = !room.inExternalCall
                session.updateLiveMediaState(
                    audio: next ? false : room.audioEnabled,
                    video: next ? false : room.videoEnabled,
                    externalCall: next
                )
            } label: {
                Label(
                    room.inExternalCall ? "Using Another Call (Tap to Switch Back)" : "Using FaceTime / Another Call",
                    systemImage: "phone.fill"
                )
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(room.inExternalCall ? HousePalette.brass : HousePalette.raised.opacity(0.72), in: RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(room.inExternalCall ? HousePalette.brassInk : HousePalette.textSecondary)
            }
            .buttonStyle(.plain)
        }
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
                VStack(spacing: 20) {
                    Spacer(minLength: 4)

                    // Small, calm preview of family seats with video windows around the cards
                    VStack(spacing: 10) {
                        Text("EXAMPLE FAMILY TABLE")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.0)
                            .foregroundStyle(HousePalette.textMuted)
                        HStack(spacing: 14) {
                            TableSeatPod(name: "Grandpa", videoState: .liveCamera(speaking: true), stat: "Live", compact: false)
                            TableSeatPod(name: "May", videoState: .liveCamera(speaking: false), stat: "Live", compact: false)
                            TableSeatPod(name: "Frank", videoState: .liveAudioOnly(speaking: false), stat: "Audio", compact: false)
                        }
                    }
                    .padding(.vertical, 16)
                    .padding(.horizontal, 18)
                    .background(HousePalette.well.opacity(0.74), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(HousePalette.hairline, lineWidth: 1))

                    VStack(spacing: 8) {
                        Text("Family Video Tables")
                            .font(.system(size: 24, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)
                            .multilineTextAlignment(.center)

                        Text("When someone opens a family table on Mac or Windows, small live video seats sit around the felt so everyone stays relaxed and focused on the cards.")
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
                            Text("Back to Solo Practice")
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
                ("Bid out of 13 points", "High (1), Low (1), Jack (1), Off-Jack (1), High Joker (1), Low Joker (1), Ten of Trump (1), Trump 3 (3), and Off-3 (3)."),
                ("Trump includes Jokers & same-color Jack/3", "If Hearts are trump, the Jack of Diamonds, 3 of Diamonds, and both Jokers count as Hearts trump."),
                ("Secret partner", "In 5-handed Pitch, the high bidder calls a card. Whoever holds it quietly teams up with the bidder."),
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
