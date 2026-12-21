import SwiftUI
import FCHMobileCore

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

struct TableRoomView: View {
    @Bindable var session: HouseSessionModel
    @Environment(\.dismiss) private var dismiss
    @State private var menuExtras = TableMenuExtras()
    @State private var showTableMenu = false
    @State private var showScores = false
    @State private var afterMenu: (() -> Void)?
    @State private var showHouse = false
    @State private var showLobbyRules = false
    @State private var selectedGame: GameKind?

    private var currentGameKind: GameKind? { session.tableSnapshot?.kind }

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            switch session.activeTable {
            case .solo(let solo):
                VStack(spacing: 0) {
                    quietCornerBar(profile: profile, isSolo: true, liveRoom: nil)
                    if let error = solo.lastError { errorBanner(error) }
                    gameCanvas(snapshot: solo.view, seatID: solo.humanSeatID, presence: .solo)
                        .id(ObjectIdentifier(solo))
                }
                .background(FeltBackgroundView())
            case .live(let room):
                if let view = room.activeGame {
                    VStack(spacing: 0) {
                        quietCornerBar(profile: profile, isSolo: false, liveRoom: room)
                        if let error = room.lastError { errorBanner(error) }
                        if let bridge = view.bridgeState(), let proposal = bridge.pendingUndo {
                            BridgeTakeback(session: session, proposal: proposal, legal: bridge.legal)
                        }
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
                    }
                    .background(FeltBackgroundView())
                } else {
                    liveLobbyView(room, profile: profile)
                }
            case .none:
                Button("Home") { dismiss() }.buttonStyle(RoomButton())
            }
        }
        .environment(session.videoManager)
        .environment(menuExtras)
        .onAppear { syncNewGameHandler() }
        .onChange(of: currentGameKind) { _, _ in
            menuExtras.items = []
            syncNewGameHandler()
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden()
        #endif
        .sheet(isPresented: $showTableMenu, onDismiss: {
            let pending = afterMenu
            afterMenu = nil
            pending?()
        }) {
            TableMenuSheet(session: session, contextualItems: menuExtras.items) { action in
                afterMenu = action
                showTableMenu = false
            }
        }
        .sheet(isPresented: $showScores) { TableScoresSheet(session: session) }
        .sheet(isPresented: $showHouse) {
            if case .live(let room) = session.activeTable, room.isAdmin {
                HouseSheet(session: session, room: room)
            }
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

    private func quietCornerBar(
        profile: TableLayoutProfile,
        isSolo: Bool,
        liveRoom: LiveHouseRoomState?
    ) -> some View {
        HStack(spacing: 8) {
            Button {
                HouseHaptics.light()
                showTableMenu = true
            } label: {
                if currentGameKind == .pitch {
                    pitchTool("Menu", icon: "line.3.horizontal")
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "line.3.horizontal")
                            .font(.system(size: profile.isCompact ? 13 : 14, weight: .semibold))
                        if profile.isWide { Text("Menu").font(.subheadline.weight(.semibold)) }
                    }
                    .foregroundStyle(HousePalette.textPrimary)
                    .padding(.horizontal, profile.isWide ? 13 : 11)
                    .frame(minWidth: 44, minHeight: 40)
                    .background(HousePalette.well.opacity(0.76), in: Capsule(style: .circular))
                    .overlay(Capsule(style: .circular).strokeBorder(HousePalette.hairlineStrong, lineWidth: 1))
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Table Menu")

            if let liveRoom, profile.isWide {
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

            Spacer(minLength: 8)

            if currentGameKind == .pitch {
                Button { showScores = true } label: {
                    pitchTool("Scores", icon: "list.number")
                }
                .buttonStyle(.plain)
            }
            if isSolo && currentGameKind != .pitch {
                Label("Video off in solo", systemImage: "video.slash.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(HousePalette.textSecondary)
                    .padding(.trailing, 4)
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
                            .frame(minWidth: 44, minHeight: 40)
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
        .padding(.top, 6)
        .padding(.bottom, profile.isLandscape ? 2 : 4)
    }

    private func pitchTool(_ title: String, icon: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium))
            Text(title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
        }
        .foregroundStyle(HousePalette.textPrimary)
        .padding(.horizontal, 4)
        .frame(minHeight: 44)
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
            .frame(minWidth: 44, minHeight: 40)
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
        .accessibilityLabel(icon.hasPrefix("mic") ? "Microphone" : "Camera")
        .accessibilityValue(active ? "On" : "Off")
    }

    private func liveLobbyView(_ room: LiveHouseRoomState, profile: TableLayoutProfile) -> some View {
        let kind = selectedGame ?? room.defaultGame
        let rules = room.setup(for: kind)
        let otherSeats = room.seats.filter { $0.id != room.yourSeatID }
        let columns = min(max(1, otherSeats.count), profile.isCompact ? (otherSeats.count == 4 ? 2 : 3) : 4)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Button { showTableMenu = true } label: {
                        Label("Menu", systemImage: "line.3.horizontal").frame(minHeight: 44)
                    }
                    Spacer()
                    if room.isAdmin {
                        Button { showHouse = true } label: {
                            Text(room.pending.isEmpty ? "The House" : "At the door (\(room.pending.count))")
                                .frame(minHeight: 44)
                        }
                    }
                }
                .frame(minHeight: 56)
                .font(.body.weight(.semibold))
                .foregroundStyle(Room.accent)
                .buttonStyle(.plain)
                Text(room.houseName).font(.system(.largeTitle, design: .serif, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 16)
                if room.isAdmin && room.isCloudHosted {
                    HStack(spacing: 10) {
                        if let link = room.inviteURL ?? session.cloudSubscriptions.activeHostedHouse?.inviteURLObject {
                            ShareLink(
                                item: link,
                                subject: Text(room.houseName),
                                message: Text("Pull up a chair at \(room.houseName):")
                            ) {
                                Label("Text invite link", systemImage: "message.fill")
                            }
                            .buttonStyle(RoomButton(expanded: true))
                        }
                        Button {
                            HouseHaptics.light()
                            showHouse = true
                        } label: {
                            Label("QR & House", systemImage: "qrcode")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Room.accent)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 46)
                                .background(Room.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.bottom, 14)
                }
                RoomLine()
                RoomPicker(title: "Game", choices: GameKind.allCases, selection: Binding(
                    get: { kind }, set: { selectedGame = $0 }
                ), label: \.title)
                RoomLine()
                RoomRow(title: "House Rules", detail: rules.summary) { showLobbyRules = true }
                if room.isAdmin {
                    let ready = rules.seats >= kind.minPlayers
                    let verb = kind == .tiles || kind == .rollingGreen ? "Start" : "Deal"
                    Button("\(verb) \(kind.shortTitle)") { session.startLiveGame(kind) }
                        .buttonStyle(RoomButton(expanded: true)).disabled(!ready)
                    if !ready {
                        Text("\(kind.shortTitle) needs at least \(kind.minPlayers) players.")
                            .font(.subheadline).foregroundStyle(Room.muted)
                            .padding(.top, 10)
                    }
                } else {
                    Text("Waiting for the host to deal.")
                        .font(.body).foregroundStyle(Room.muted)
                }
                if let error = room.lastError {
                    Text(error).foregroundStyle(Room.warning).padding(.top, 8)
                }
                VStack(spacing: 22) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: columns),
                              spacing: 14) {
                        ForEach(otherSeats) { seat in
                            lobbySeatPod(seat, room: room, compact: profile.isCompact)
                        }
                    }
                    if let me = room.seats.first(where: { $0.id == room.yourSeatID }) {
                        lobbySeatPod(me, room: room, compact: profile.isCompact, isYou: true)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity)
                .background(HousePalette.baizeMid, in: RoundedRectangle(cornerRadius: 35))
                .padding(.vertical, 22)
            }
            .padding(.horizontal, 22)
            .frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .foregroundStyle(Room.ink)
        .background(Room.ground.ignoresSafeArea())
        .sheet(isPresented: $showLobbyRules) {
            HouseRulesSheetView(rules, use: room.isAdmin ? .host : .guest) {
                try await session.saveLiveSetup($0, in: room)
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
            isSelf: isYou,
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
                VStack(spacing: 0) {
                    if snapshot.countingTiles {
                        CountAloudStrip(session: session, state: state, snapshot: snapshot) { showScores = true }
                    }
                    TilesGameView(
                        snapshot: snapshot,
                        state: snapshot.boardWithoutPointLabels(state),
                        seatID: seatID,
                        isSolo: presence.isSolo,
                        presence: presence,
                        prefs: session.personalPrefs,
                        onAction: { session.submitTableAction($0) }
                    )
                    .environment(\.writableScoreSheet, snapshot.countingTiles ? $showScores : nil)
                }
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

struct TableMenuSheet: View {
    @Bindable var session: HouseSessionModel
    var contextualItems: [TableMenuExtraItem] = []
    let closeThen: (@escaping () -> Void) -> Void
    @State private var panel: Panel?
    @State private var confirmExit = false
    @State private var choosingGame = false
    @State private var pendingGame: GameKind?
    @State private var requestTakeback = false

    private enum Panel: String, Identifiable {
        case rules, setup, guide, scores, trick, deck, house
        var id: String { rawValue }
    }

    private var solo: Bool { session.activeTable?.isSolo == true }

    var body: some View {
        let snapshot = session.tableSnapshot
        RoomSheet(title: "Table Menu", action: snapshot == nil ? "Done" : "Resume") {
            if let view = snapshot {
                let rules = HouseRules(active: view)
                Text(view.kind.title)
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .padding(.top, 16)
                RoomRow(title: "House Rules", detail: rules.summary, symbol: "book") { panel = .rules }
                RoomLine()
                RoomRow(title: "Score sheet", symbol: "pencil.and.list.clipboard") { panel = .scores }
                RoomLine()
                if view.pitchState()?.lastTrick != nil {
                    RoomRow(title: "Previous trick", symbol: "rectangle.on.rectangle.angled") { panel = .trick }
                    RoomLine()
                }
                ForEach(contextualItems) { item in
                    RoomRow(title: item.title, detail: item.subtitle, symbol: item.icon, destructive: item.isDestructive) {
                        closeThen(item.action)
                    }
                    RoomLine()
                }
                if !solo, view.bridgeState()?.legal.canProposeUndo == true {
                    RoomRow(title: "Ask for a takeback", symbol: "hand.raised") { requestTakeback = true }
                        .confirmationDialog("Ask everyone to take back the last play?",
                                            isPresented: $requestTakeback, titleVisibility: .visible) {
                            Button("Ask the table") {
                                guard session.tableSnapshot?.version == view.version else { return }
                                session.submitTableAction(["action": "propose_undo"])
                                closeThen({})
                            }
                            Button("Cancel", role: .cancel) {}
                        }
                    RoomLine()
                }
                RoomRow(title: "How to play", symbol: "questionmark.circle") { panel = .guide }
                RoomLine()
            }
            if case .live(let room) = session.activeTable {
                liveMedia(room)
                if room.isAdmin {
                    RoomRow(title: "The House", detail: room.pending.isEmpty ? nil : "\(room.pending.count) at the door", symbol: "house") {
                        panel = .house
                    }
                    RoomLine()
                }
            } else {
                Label("Video off in solo", systemImage: "video.slash")
                    .font(.subheadline).foregroundStyle(Room.muted)
                    .frame(minHeight: 50)
                RoomLine()
            }
            RoomRow(title: "Settings", symbol: "slider.horizontal.3") { panel = .deck }
            if let game = snapshot?.kind {
                if solo {
                    RoomLine()
                    RoomRow(title: "Start a new game", detail: "Choose rules or deal again", symbol: "shuffle") { panel = .setup }
                } else if case .live(let room) = session.activeTable, room.isAdmin {
                    RoomLine()
                    RoomRow(title: "Rules for the next game", symbol: "book.closed") { panel = .setup }
                    RoomLine()
                    RoomRow(title: "Deal a new game", symbol: "shuffle") { choosingGame = true }
                    .confirmationDialog("Choose a game", isPresented: $choosingGame, titleVisibility: .visible) {
                        ForEach(GameKind.allCases) { kind in
                            Button(kind == game ? "New \(kind.title) game" : kind.title) { pendingGame = kind }
                                .disabled(room.setup(for: kind).seats < kind.minPlayers)
                        }
                        Button("Cancel", role: .cancel) {}
                    }
                    .confirmationDialog("Replace this game for everyone?", isPresented: Binding(
                        get: { pendingGame != nil }, set: { if !$0 { pendingGame = nil } }
                    ), titleVisibility: .visible, presenting: pendingGame) { next in
                        Button("Start \(next.shortTitle)", role: .destructive) {
                            closeThen { session.startLiveGame(next) }
                        }
                        Button("Cancel", role: .cancel) {}
                    }
                }
            }
            RoomLine().padding(.top, 18)
            RoomRow(title: solo ? "Choose another game" : "Leave table",
                    symbol: "rectangle.portrait.and.arrow.right", destructive: true) { confirmExit = true }
                .confirmationDialog(solo ? "End this solo game?" : "Leave the table and call?",
                                    isPresented: $confirmExit, titleVisibility: .visible) {
                    Button(solo ? "End game" : "Leave table", role: .destructive) {
                        closeThen { session.leaveActiveTable() }
                    }
                    Button("Keep playing", role: .cancel) {}
                } message: {
                    Text(solo ? "The current score will be cleared." : "You can return to your chair from Home.")
                }
        }
        .sheet(item: $panel) { panel in
            switch panel {
            case .deck: MyDeckView(session: session)
            case .scores: TableScoresSheet(session: session)
            case .trick:
                if let pitch = session.tableSnapshot?.pitchState(), let trick = pitch.lastTrick {
                    RoomSheet(title: "Trick \(trick.number)") {
                        ForEach(trick.plays) { play in
                            HStack(spacing: 16) {
                                PlayingCardView(card: play.card.toPitchCard(), prefs: session.personalPrefs, size: .crest)
                                Text(session.tableName(play.seat))
                                if play.seat == trick.winner { Text("took the trick").foregroundStyle(Room.muted) }
                            }
                            .padding(.vertical, 8)
                        }
                    }
                    .environment(\.equalPitchJokers, pitch.rules.firstJokerHigh)
                }
            case .house:
                if case .live(let room) = session.activeTable, room.isAdmin {
                    HouseSheet(session: session, room: room)
                }
            case .guide:
                if let view = session.tableSnapshot { QuickRulesContentView(rules: HouseRules(active: view)) }
            case .rules:
                if let view = session.tableSnapshot {
                    HouseRulesSheetView(HouseRules(active: view), use: .inPlay)
                }
            case .setup:
                if let kind = session.tableSnapshot?.kind {
                    if case .live(let room) = session.activeTable, room.isAdmin {
                        HouseRulesSheetView(room.setup(for: kind), use: .host) {
                            try await session.saveLiveSetup($0, in: room)
                        }
                    } else if case .solo(let solo) = session.activeTable {
                        HouseRulesSheetView(HouseRules(active: solo.view), use: .newSoloGame) { setup in
                            panelDismissThen {
                                session.startSoloGame(kind, setup: setup)
                            }
                        }
                    }
                }
            }
        }
    }

    private func panelDismissThen(_ action: @escaping () -> Void) {
        panel = nil
        closeThen(action)
    }

    @ViewBuilder
    private func liveMedia(_ room: LiveHouseRoomState) -> some View {
        if !room.inExternalCall {
            RoomSwitch(title: "Microphone", isOn: Binding(
                get: { room.audioEnabled }, set: { session.updateLiveMediaState(audio: $0) }
            ))
            RoomLine()
            RoomSwitch(title: "Camera", isOn: Binding(
                get: { room.videoEnabled }, set: { session.updateLiveMediaState(video: $0) }
            ))
            RoomLine()
        }
        RoomSwitch(title: "On another call", isOn: Binding(
            get: { room.inExternalCall },
            set: { external in
                session.updateLiveMediaState(audio: false, video: false, externalCall: external)
            }
        ))
        RoomLine()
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
        .padding(.horizontal, 12)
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
            var guide: [(String, String)] = []
            if rules["points_mode"] == "thirteen" {
                guide.append(("Thirteen points", "Ace, two, jack, off-jack, both jokers and ten are each worth one. The three and off-three count three apiece. \(rules.twoRule)."))
            } else if rules["points_mode"] == "ten" {
                guide.append(("Ten points", "Ace, two, jack, off-jack, both jokers and ten are each worth one. Only the trump three counts three. \(rules.twoRule)."))
            } else if !rules.hasJokers {
                guide.append(("High, Jack and Low", "The highest and lowest trump dealt and the jack of trump are each worth one. \(rules.twoRule)."))
                if rules.flag("award_game_point") {
                    guide.append(("Game", "Take the most pips across all suits for one more point. Tens count 10, aces 4, kings 3, queens 2 and jacks 1."))
                }
                if rules.seats == 4 {
                    guide.append(("Partners", "Play with the person opposite. All four suits stay in play."))
                }
            }
            if rules.hasJokers {
                guide.append((rules.jokerOrder, rules.flag("first_joker_high")
                    ? "Both rank between the off-jack and ten. In one trick the first joker beats the second."
                    : "Both rank between the off-jack and ten. The high joker beats the low joker."))
            }
            if rules.seats == 5 && rules.flag("call_partner") {
                let reveal = rules.flag("reveal_partner_immediately") ? "" : " The partner stays hidden until the called card appears."
                guide.append(("Call a partner", "The bidder names trump and calls a partner card, or goes alone." + reveal))
            } else if rules.seats == 4 && rules.hasJokers && rules.flag("trump_only") {
                guide.append(("Partners", "You play with the person opposite. Only the bidding side takes the kitty. Look at the next card or pass the kitty back until it’s empty."))
            }
            guide.append(("Make the bid", "Fall short and lose the amount you bid. " + (rules.flag("must_bid_to_win") ? "You must bid to win." : "First to \(rules.target) wins.")))
            return guide
        case .rollingGreen:
            return [("Wash the cards", "Everyone can push the \(rules.count("deck_count")) face-down decks around the green together. Deal \(rules.count("hand_size")) cards apiece when you’re ready."),
                    ("Draw and play", "Take a card from the circle or the top of the discard pile. Lay cards together on the table, or add to a group already down.")]
        case .nerts:
            return [("Race to empty your pile", "Play together without waiting for turns. Call Nerts when you clear your pile."),
                    ("Build from aces", "Play up in suit in the center and down in alternating colors in your four work columns.")]
        case .cribbage:
            return [("The crib", "Set cards aside for the dealer’s crib, then cut the starter."),
                    ("Peg to 31", "Play in turn. Count pairs, runs, fifteens and 31. Say Go when you can’t play without passing 31."),
                    ("The show", "Count each hand with the starter, then count the crib. First to \(rules.target) wins.")]
                + (rules["scoring_mode"] == "count_aloud" ? [("Muggins", "If someone counts too few, an opponent may claim the points they missed.")] : [])
        case .bridge:
            return [("The auction", "A bid of 1♥ promises seven tricks with hearts as trump. 3NT promises nine tricks without trump."),
                    ("The opening lead", "Dummy lays down a hand after the opening lead. Declarer plays both hands. Follow suit whenever possible.")]
        case .tiles:
            return [("Lay a word", "The first word covers the center star. Build on letters already on the board."),
                    ("Count the bonuses", "2L and 3L multiply one letter. 2W and 3W multiply the whole word."),
                    (rules.wordCheck, "A bad word comes back to the rack and costs a turn.")]
                + (rules.flag("manual_count_aloud") ? [("Count aloud", "Tap the score sheet to write or correct either player’s running total. The board checks the final count.")] : [])
        }
    }
}
