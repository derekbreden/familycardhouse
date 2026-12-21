import SwiftUI
import FCHMobileCore

extension HouseRules {
    var tableSummary: String {
        switch kind {
        case .pitch:
            let partners = switch seats {
            case 4: "Fixed partners"
            case 5: flag("call_partner") ? "Call a partner" : "Play alone"
            case 6: isThreePairs ? "Three teams of 2" : "Two teams of 3"
            default: twoRule
            }
            return "\(pitchMode) to \(target) · \(partners)"
        case .rollingGreen: return "\(count("deck_count")) decks · \(count("hand_size")) cards each"
        case .nerts: return "\(count("nerts_pile_size"))-card pile · Flip \(count("flip_count")) · To \(target)"
        case .cribbage: return "\(target) holes · \(boardCount)"
        case .bridge: return "\(bridgeScore) · \(flag("allow_undo_agreement") ? "Agreed takebacks" : "No takebacks")"
        case .tiles: return "\(wordCheck) · \(flag("manual_count_aloud") ? "Count aloud" : "Automatic scoring")"
        }
    }
}

struct TableMenuSheet: View {
    let session: HouseSessionModel
    let closeThen: (@escaping () -> Void) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var panel: Panel?
    @State private var nextDeal: (() -> Void)?
    @State private var confirmExit = false
    @State private var confirmRound = false
    @State private var requestTakeback = false
    @State private var headerHeight: CGFloat = 100
    @State private var bodyHeight: CGFloat = 430
    @ScaledMetric(relativeTo: .body) private var labelSize: CGFloat = 17
    @ScaledMetric(relativeTo: .subheadline) private var detailSize: CGFloat = 14
    @ScaledMetric(relativeTo: .title) private var titleSize: CGFloat = 28

    private enum Panel: String, Identifiable {
        case rules, setup, guide, scores, trick, auction, lookup, settings, house, call, games
        var id: String { rawValue }
    }

    private var live: LiveHouseRoomState? {
        if case .live(let room) = session.activeTable { return room }
        return nil
    }

    var body: some View {
        let snapshot = session.tableSnapshot
        VStack(spacing: 0) {
            header(snapshot.map(HouseRules.init(active:)))
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
            ScrollView {
                VStack(spacing: 14) {
                    if let snapshot { tools(snapshot) }
                    if let live { houseControls(live) }
                    section {
                        row("Settings", "slider.horizontal.3", detail: snapshot?.kind == .tiles ? "Your tiles & appearance" : "Your cards & appearance") {
                            panel = .settings
                        }
                    }
                    if let snapshot, live?.isAdmin != false { gameActions(snapshot) }
                    if let live { leaveTable(live) }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 18)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bodyHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: 550)
        .frame(maxWidth: .infinity)
        .foregroundStyle(Room.ink)
        .background(Room.ground.ignoresSafeArea())
        .roomAppearance()
        #if os(iOS)
        .presentationDetents([.height(ceil(headerHeight + bodyHeight)), .large])
        .presentationDragIndicator(.visible)
        #endif
        .sheet(item: $panel, onDismiss: startPendingDeal) { destination in
            subview(destination)
        }
        .onChange(of: snapshot?.kind) { _, _ in panel = nil }
    }

    private func header(_ rules: HouseRules?) -> some View {
        let title = rules?.kind.title ?? live?.houseName ?? "Table"
        let detail = rules.map { "\(live?.houseName ?? "Solo") · \($0.seats) players" }
        let heading = HStack(spacing: 12) {
            if let rules {
                GameMiniature(rules: rules, cardWidth: 31)
                    .frame(width: 86, height: 60)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: titleSize, weight: .semibold, design: .serif))
                    .accessibilityAddTraits(.isHeader)
                if let detail {
                    Text(detail).font(.system(size: detailSize, weight: .medium)).foregroundStyle(Room.muted)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        let resume = Button(live == nil ? "Resume" : "Back to table") { dismiss() }
            .buttonStyle(RoomButton())
            .fixedSize(horizontal: true, vertical: false)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                heading.fixedSize()
                Spacer(minLength: 0)
                resume
            }
            VStack(alignment: .leading, spacing: 12) {
                heading
                Button(live == nil ? "Resume" : "Back to table") { dismiss() }
                    .buttonStyle(RoomButton(expanded: true))
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 24)
        .padding(.bottom, 19)
    }

    @ViewBuilder private func tools(_ view: SeatViewSnapshot) -> some View {
        let rules = HouseRules(active: view)
        section {
            row("Score sheet", "list.number") { panel = .scores }
            if let trick = view.pitchState()?.lastTrick {
                divider
                row("Previous trick", "rectangle.on.rectangle.angled",
                    detail: "\(session.tableName(trick.winner)) took trick \(trick.number)") { panel = .trick }
            }
            if let bridge = view.bridgeState() {
                if !bridge.auction.history.isEmpty {
                    divider
                    row("Auction record", "list.bullet.rectangle") { panel = .auction }
                }
                if live != nil && bridge.legal.canProposeUndo {
                    divider
                    row("Ask for a takeback", "hand.raised") { requestTakeback = true }
                        .alert("Ask everyone to take back the last play?",
                               isPresented: $requestTakeback) {
                            Button("Ask the table") {
                                guard session.tableSnapshot?.version == view.version else { return }
                                session.submitTableAction(["action": "propose_undo"])
                                dismiss()
                            }
                            Button("Cancel", role: .cancel) {}
                        }
                }
            }
            if let tiles = view.tilesState(), tiles.legal.canLookupWord || tiles.pendingChallenge != nil {
                divider
                row("Check a word", "text.magnifyingglass") { panel = .lookup }
            }
            if view.phase == "play", view.rollingGreenState()?.legal.endRound == true {
                divider
                row("End round & score", "flag.checkered", destructive: true) { confirmRound = true }
                    .alert("End this round?", isPresented: $confirmRound) {
                        Button("End round & score", role: .destructive) {
                            guard session.tableSnapshot?.rollingGreenState()?.legal.endRound == true else { return }
                            session.submitTableAction(["action": "end_round"])
                            dismiss()
                        }
                        Button("Keep playing", role: .cancel) {}
                    }
            }
            divider
            row("House Rules", "book", detail: rules.tableSummary) { panel = .rules }
            divider
            row("How to play", "questionmark.circle") { panel = .guide }
        }
    }

    private func gameActions(_ view: SeatViewSnapshot) -> some View {
        section {
            row("New \(view.kind.shortTitle) game", "plus.rectangle.on.rectangle") { panel = .setup }
            divider
            row("Choose another game", "square.grid.2x2") {
                if live != nil { panel = .games }
                else if view.finished { chooseAnotherGame() }
                else { confirmExit = true }
            }
            .alert("End this \(view.kind.shortTitle) game?", isPresented: $confirmExit) {
                Button("End game", role: .destructive) { chooseAnotherGame() }
                Button("Keep playing", role: .cancel) {}
            } message: {
                Text("Your current score will be cleared. You’ll return to the game list.")
            }
        }
    }

    private func chooseAnotherGame() {
        closeThen { session.chooseAnotherSoloGame() }
    }

    private func houseControls(_ room: LiveHouseRoomState) -> some View {
        section {
            let mic = room.audioEnabled ? "Mic on" : "Mic off"
            let camera = room.videoEnabled ? "Camera on" : "Camera off"
            row("Call controls", "video", detail: room.inExternalCall ? "On another call" : "\(mic) · \(camera)") {
                panel = .call
            }
            if room.isAdmin {
                divider
                row("The House", "house", detail: room.pending.isEmpty ? "Invitations & guests" : "\(room.pending.count) at the door") {
                    panel = .house
                }
            }
        }
    }

    private func startPendingDeal() {
        guard let action = nextDeal else { return }
        nextDeal = nil
        closeThen(action)
    }

    private func leaveTable(_ room: LiveHouseRoomState) -> some View {
        section {
            row("Leave table", "rectangle.portrait.and.arrow.right", destructive: true) { confirmExit = true }
                .alert(room.inExternalCall ? "Leave the table?" : "Leave the table and call?",
                       isPresented: $confirmExit) {
                    Button("Leave table", role: .destructive) { closeThen { session.leaveActiveTable() } }
                    Button("Stay", role: .cancel) {}
                } message: {
                    Text("You can return to your chair from Home.")
                }
        }
    }

    @ViewBuilder private func subview(_ destination: Panel) -> some View {
        let view = session.tableSnapshot
        switch destination {
        case .settings: MyDeckView(session: session)
        case .scores: TableScoresSheet(session: session)
        case .trick:
            if let pitch = view?.pitchState(), let trick = pitch.lastTrick {
                PitchTrickReview(trick: trick, prefs: session.personalPrefs,
                                 equalJokers: pitch.rules.firstJokerHigh, name: session.tableName)
            }
        case .auction:
            if let bridge = view?.bridgeState() {
                RoomSheet(title: "Auction record") {
                    BridgeCompassAuctionPadView(history: bridge.auction.history, compassSeats: bridge.compassSeats,
                        seatID: view?.seat ?? "", compact: true)
                }
            }
        case .lookup:
            if let tiles = view?.tilesState() {
                TileWordLookup(state: tiles, name: session.tableName, onAction: session.submitTableAction)
            }
        case .house:
            if let live, live.isAdmin { HouseSheet(session: session, room: live) }
        case .call:
            if let live { callSettings(live) }
        case .guide:
            if let view { QuickRulesContentView(rules: HouseRules(active: view)) }
        case .rules:
            if let view {
                HouseRulesSheetView(HouseRules(active: view), use: .inPlay, trump: view.pitchState()?.trump)
            }
        case .setup, .games:
            if let view {
                if let live, live.isAdmin {
                    HostGameChoice(session: session, room: live,
                                   initial: destination == .setup ? view.kind : nil) { kind in
                        nextDeal = {
                            guard case .live(let current) = session.activeTable, current === live else { return }
                            session.startLiveGame(kind)
                        }
                    }
                } else if case .solo(let solo) = session.activeTable {
                    HouseRulesSheetView(HouseRules(active: view), use: .newSoloGame, replacingGame: !view.finished) { setup in
                        nextDeal = {
                            guard case .solo(let current) = session.activeTable, current === solo else { return }
                            session.startSoloGame(setup.kind, setup: setup)
                        }
                    }
                }
            }
        }
    }

    private func callSettings(_ room: LiveHouseRoomState) -> some View {
        RoomSheet(title: "Call controls") {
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
                set: { session.updateLiveMediaState(externalCall: $0) }
            ))
        }
    }

    private func section(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 0) { content() }
            .background(Room.sheet, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
    }

    private var divider: some View { RoomLine().padding(.leading, 53) }

    private func row(_ title: String, _ icon: String, detail: String? = nil,
                     destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: labelSize, weight: .medium))
                    .foregroundStyle(destructive ? Room.warning : Room.accent)
                    .frame(width: 25)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: labelSize, weight: .semibold))
                        .foregroundStyle(destructive ? Room.warning : Room.ink)
                    if let detail {
                        Text(detail).font(.system(size: detailSize)).foregroundStyle(Room.muted)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if !destructive {
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Room.muted)
                        .accessibilityHidden(true)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct HostGameChoice: View {
    let session: HouseSessionModel
    let room: LiveHouseRoomState
    let initial: GameKind?
    let onStart: (GameKind) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var choice: GameKind?
    @State private var editing = false
    @State private var replacing = false

    var body: some View {
        if let kind = initial ?? choice {
            let rules = room.setup(for: kind)
            let players = room.players(for: kind)
            let enoughPlayers = rules.seats >= kind.minPlayers
            RoomSheet(title: "New \(kind.shortTitle) game", action: initial == nil ? "Back" : "Cancel", onFinish: {
                if initial == nil { choice = nil } else { dismiss() }
            }) {
                HStack(spacing: 16) {
                    GameMiniature(rules: rules, cardWidth: 32)
                        .frame(width: 95, height: 70).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(rules.seats) \(rules.seats == 1 ? "player" : "players")")
                            .font(.system(.title2, design: .serif, weight: .semibold))
                        Text(players.map { session.tableName($0.id) }.joined(separator: ", "))
                            .font(.subheadline).foregroundStyle(Room.muted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 20)
                RoomLine()
                RoomRow(title: "House Rules", detail: rules.tableSummary, symbol: "book") { editing = true }
                RoomLine()
                if !enoughPlayers {
                    Text("\(kind.shortTitle) needs at least \(kind.minPlayers) players.")
                        .foregroundStyle(Room.muted).padding(.top, 20)
                }
                Button("Start game") {
                    if room.activeGame?.finished == false { replacing = true }
                    else { start(kind) }
                }
                .buttonStyle(RoomButton(expanded: true))
                .disabled(!room.isConnected || !enoughPlayers || !room.isAdmin)
                .padding(.top, 20)
                .alert("Replace this game for everyone?", isPresented: $replacing) {
                    Button("Start \(kind.shortTitle)", role: .destructive) { start(kind) }
                    Button("Keep playing", role: .cancel) {}
                }
            }
            .sheet(isPresented: $editing) {
                HouseRulesSheetView(rules, use: .host) {
                    try await session.saveLiveSetup($0, in: room)
                }
            }
        } else {
            RoomSheet(title: "Choose another game") {
                ForEach(GameKind.allCases.filter { $0 != room.activeGame?.kind }) { kind in
                    GameRow(rules: room.setup(for: kind)) { choice = kind }
                        .accessibilityHint("Review players and rules")
                    RoomLine()
                }
            }
        }
    }

    private func start(_ kind: GameKind) {
        guard room.isAdmin, room.isConnected, room.setup(for: kind).seats >= kind.minPlayers else { return }
        onStart(kind)
        dismiss()
    }
}

struct PitchTrickReview: View, Identifiable {
    let trick: PitchCompletedTrickWire
    let prefs: PersonalPrefs
    let equalJokers: Bool
    let name: (String) -> String

    nonisolated var id: Int { trick.number }

    var body: some View {
        RoomSheet(title: "Trick \(trick.number)") {
            ForEach(trick.plays) { play in
                HStack(spacing: 16) {
                    PlayingCardView(card: play.card.toPitchCard(), prefs: prefs, size: .crest)
                    Text(name(play.seat))
                    if play.seat == trick.winner { Text("took the trick").foregroundStyle(Room.muted) }
                }
                .padding(.vertical, 8)
            }
        }
        .environment(\.equalPitchJokers, equalJokers)
    }
}
