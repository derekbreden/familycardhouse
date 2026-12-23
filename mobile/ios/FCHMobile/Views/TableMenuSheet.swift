import SwiftUI
import FCHMobileCore

extension HouseRules {
    fileprivate var pitchPartners: String {
        switch seats {
        case 4: "Fixed partners"
        case 5: flag("call_partner") ? "Call a partner" : "Play alone"
        case 6: isThreePairs ? "Three teams of 2" : "Two teams of 3"
        default: twoRule
        }
    }

    var tableSummary: String {
        switch kind {
        case .pitch: return "\(pitchMode) to \(target) · \(pitchPartners)"
        case .rollingGreen: return "\(count("deck_count")) decks · 3s to Kings · \(flag("draw_on_knock") ? "Draw on knock" : "Knocker is done")"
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
    @Environment(\.tableSeats) private var tableSeats
    @Environment(TableMenuExtras.self) private var menuExtras: TableMenuExtras?
    @State private var panel: Panel?
    @State private var confirmingGameAction: TableMenuAction?
    @State private var endingID: String?
    @State private var confirmExit = false
    @State private var confirmRound = false
    @State private var requestTakeback = false
    @State private var headerHeight: CGFloat = 0
    @State private var bodyHeight: CGFloat = 0
    @State private var settledDetentHeight: CGFloat?
    @ScaledMetric(relativeTo: .body) private var labelSize: CGFloat = 17
    @ScaledMetric(relativeTo: .subheadline) private var detailSize: CGFloat = 14
    @ScaledMetric(relativeTo: .title) private var titleSize: CGFloat = 28

    private enum Panel: String, Identifiable {
        case rules, guide, scores, trick, auction, lookup, settings, house, call
        var id: String { rawValue }
    }

    private var live: LiveHouseRoomState? {
        if case .live(let room) = session.activeTable { return room }
        return nil
    }

    private func estimatedHeight(for snapshot: SeatViewSnapshot?) -> CGFloat {
        var total: CGFloat = 104 + 18
        if let snapshot {
            var toolRows = 1 + (menuExtras?.gameActions.count ?? 0)
            if snapshot.pitchState()?.lastTrick != nil { toolRows += 1 }
            if let bridge = snapshot.bridgeState() {
                if bridge.lastTrick != nil { toolRows += 1 }
                if !bridge.auction.history.isEmpty { toolRows += 1 }
                if live != nil && bridge.legal.canProposeUndo { toolRows += 1 }
            }
            if let tiles = snapshot.tilesState(), tiles.legal.canLookupWord || tiles.pendingChallenge != nil { toolRows += 1 }
            if snapshot.phase == "play", snapshot.rollingGreenState()?.legal.endRound == true { toolRows += 1 }
            if let nerts = snapshot.nertsState(), !snapshot.finished,
               snapshot.phase != "round_summary" && snapshot.phase != "game_over",
               nerts.legal.canVoteStuck || (nerts.board(for: snapshot.seat ?? "")?.stuckVoted == true) {
                toolRows += 1
            }
            total += CGFloat(toolRows) * 56 + 14
            total += 126 + 14 // preferences (House Rules + Settings)
        } else {
            total += 56 + 14 // Settings only
        }
        if let live {
            total += (live.isAdmin ? 112 : 56) + 14 // houseControls
            var leaveRows = 1
            if live.activeGame?.finished == true { leaveRows += 1 }
            if live.isAdmin && live.gameID != nil && live.invitation?.game != nil { leaveRows += 1 }
            total += CGFloat(leaveRows) * 56
        } else if let snapshot {
            total += (snapshot.finished && session.canReplaySoloDeal ? 126 : 56)
        }
        return max(320, ceil(total))
    }

    private func updateDetentHeight() {
        let total = labelSize > 22 ? bodyHeight : (headerHeight + bodyHeight)
        guard total > 120, (labelSize > 22 || (headerHeight > 0 && bodyHeight > 0)) else { return }
        let candidate = max(320, ceil(total))
        if let current = settledDetentHeight, abs(candidate - current) <= 2 {
            return
        }
        settledDetentHeight = candidate
    }

    var body: some View {
        let snapshot = session.tableSnapshot
        let detentHeight = settledDetentHeight ?? estimatedHeight(for: snapshot)
        VStack(spacing: 0) {
            if labelSize <= 22 { menuHeading(snapshot) }
            ScrollView {
                if labelSize > 22 { menuHeading(snapshot) }
                VStack(spacing: 14) {
                    if let snapshot { tools(snapshot) }
                    preferences(snapshot)
                    if let live {
                        houseControls(live)
                        leaveTable(live)
                    } else if let snapshot {
                        leaveSolo(snapshot)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 18)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    bodyHeight = height
                    updateDetentHeight()
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: 550)
        .frame(maxWidth: .infinity)
        .foregroundStyle(Room.ink)
        .background(Room.ground.ignoresSafeArea())
        .roomAppearance()
        #if os(iOS)
        .presentationDetents([.height(detentHeight), .large])
        .presentationDragIndicator(.visible)
        #endif
        .sheet(item: $panel) { destination in
            subview(destination)
                .environment(\.tableSeats, tableSeats)
        }
        .onChange(of: snapshot?.kind) { _, _ in panel = nil }
        .onChange(of: live?.isAdmin) { _, isAdmin in
            if panel == .house && isAdmin != true { panel = nil }
        }
        .alert(
            confirmingGameAction?.confirmTitle ?? "",
            isPresented: Binding(
                get: { confirmingGameAction != nil },
                set: { if !$0 { confirmingGameAction = nil } }
            ),
            presenting: confirmingGameAction
        ) { action in
            Button(action.confirmActionLabel ?? action.title, role: action.destructive ? .destructive : nil) {
                closeThen { action.perform() }
            }
            Button("Keep playing", role: .cancel) {}
        } message: { action in
            if let msg = action.confirmMessage {
                Text(msg)
            }
        }
    }

    private func menuHeading(_ snapshot: SeatViewSnapshot?) -> some View {
        header(snapshot.map(HouseRules.init(active:)))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                headerHeight = height
                updateDetentHeight()
            }
    }

    private func header(_ rules: HouseRules?) -> some View {
        let title = rules?.kind.title ?? live?.houseName ?? "Table"
        let detail = rules.map { "\(live?.houseName ?? "Solo") · \($0.seats) players" }
        let heading = HStack(spacing: 12) {
            if let rules {
                GameMiniature(rules: rules, cardWidth: 31, prefs: session.personalPrefs)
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
                if let rules, rules.kind == .pitch {
                    Text(rules.pitchPartners).font(.system(size: detailSize)).foregroundStyle(Room.muted)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        let back = "Back to table"
        let resume = Button(back) { dismiss() }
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
                Button(back) { dismiss() }
                    .buttonStyle(RoomButton(expanded: true))
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 24)
        .padding(.bottom, 19)
    }

    private func reference(_ title: String, _ icon: String, _ destination: Panel) -> some View {
        Button {
            panel = destination
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: labelSize, weight: .medium))
                    .accessibilityHidden(true)
                Text(title).font(.system(size: labelSize, weight: .semibold))
            }
            .foregroundStyle(Room.accent)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 12)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(RoomRowPressStyle(cornerRadius: 12))
    }

    private func tools(_ view: SeatViewSnapshot) -> some View {
        let scores = reference("Score sheet", "list.number", .scores)
        let guide = reference("How to play", "book", .guide)
        return section {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    scores
                    Rectangle().fill(Room.rule).frame(width: 1).padding(.vertical, 12)
                    guide
                }
                .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 0) {
                    scores
                    divider
                    guide
                }
            }
            if let actions = menuExtras?.gameActions, !actions.isEmpty {
                ForEach(actions) { action in
                    divider
                    row(action.title, action.icon, detail: action.detail, destructive: action.destructive) {
                        if action.confirmTitle != nil {
                            confirmingGameAction = action
                        } else {
                            closeThen { action.perform() }
                        }
                    }
                }
            }
            if let nerts = view.nertsState(), !view.finished,
               view.phase != "round_summary" && view.phase != "game_over" {
                let myBoard = nerts.board(for: view.seat ?? "")
                let votes = nerts.players.filter(\.stuckVoted).count
                let total = nerts.players.count
                if myBoard?.stuckVoted == true {
                    divider
                    row("Voted stuck ✓", "hand.raised.fill", detail: "\(votes) of \(total) players") {}
                        .disabled(true)
                } else if nerts.legal.canVoteStuck {
                    divider
                    row("We’re stuck", "hand.raised", detail: votes > 0 ? "\(votes) of \(total) voted" : "Flip 1 card if everyone agrees") {
                        closeThen {
                            session.submitTableAction(["action": "vote_stuck"])
                        }
                    }
                }
            }
            if let pitch = view.pitchState(), let trick = pitch.lastTrick {
                let count = pitch.completedTricks.count
                divider
                row(count > 1 ? "Tricks this hand (\(count))" : "Previous trick", "rectangle.on.rectangle.angled",
                    detail: "\(session.tableName(trick.winner)) took trick \(trick.number)") { panel = .trick }
            }
            if let bridge = view.bridgeState() {
                if let trick = bridge.lastTrick {
                    divider
                    row("Previous trick", "rectangle.on.rectangle.angled",
                        detail: "\(session.tableName(trick.winner)) took trick \(trick.number)") { panel = .trick }
                }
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
        }
    }

    private func preferences(_ view: SeatViewSnapshot?) -> some View {
        section {
            if let view {
                let rules = HouseRules(active: view)
                let summary = rules.kind == .pitch
                    ? "\(rules.pitchMode) to \(rules.target)\n\(rules.twoRule)"
                    : rules.tableSummary.replacingOccurrences(of: " · ", with: "\n")
                choice("House Rules", summary) { panel = .rules }
                divider
            }
            let size = session.personalPrefs.indexSize.label
            choice("Settings", "\(size) \(view?.kind == .tiles ? "tiles" : "cards")") { panel = .settings }
        }
    }

    private func choice(_ label: String, _ value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            let title = Text(label).font(.system(size: labelSize, weight: .semibold))
            let detail = Text(value).font(.system(size: detailSize, weight: .medium)).foregroundStyle(Room.muted)
            HStack(spacing: 9) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) {
                        title
                        Spacer(minLength: 12)
                        detail.multilineTextAlignment(.trailing)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        title
                        detail
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Room.muted)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 13)
            .padding(.horizontal, 16)
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(RoomRowPressStyle(cornerRadius: 12))
    }

    private func leaveSolo(_ view: SeatViewSnapshot) -> some View {
        VStack(spacing: 14) {
            if view.finished && session.canReplaySoloDeal {
                section {
                    row("Replay this deal", "arrow.counterclockwise", detail: "Same cards") {
                        closeThen { session.replaySoloDeal() }
                    }
                }
            }
            section {
                if view.finished {
                    row("Done", "rectangle.portrait.and.arrow.right", destructive: false) {
                        closeThen { session.endSoloGame() }
                    }
                } else {
                    row("End game", "rectangle.portrait.and.arrow.right", destructive: true) {
                        confirmExit = true
                    }
                    .alert("End this \(view.kind.shortTitle) game?", isPresented: $confirmExit) {
                        Button("End game", role: .destructive) { closeThen { session.endSoloGame() } }
                        Button("Keep playing", role: .cancel) {}
                    } message: {
                        Text("Your current score will be cleared. You’ll return to the game list.")
                    }
                }
            }
        }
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
                row("The House", "house", detail: room.pending.isEmpty ? (room.gameID == nil ? "Guests" : "Invitation & guests") : "\(room.pending.count) at the door") {
                    panel = .house
                }
            }
        }
    }

    private func leaveTable(_ room: LiveHouseRoomState) -> some View {
        section {
            if room.activeGame?.finished == true {
                row(room.isAdmin ? "Next game" : "Back to everyone", "person.2", destructive: false) {
                    closeThen { session.returnToLobbyAfterGame() }
                }
                divider
            }
            if room.isAdmin, let gameID = room.gameID, let game = room.invitation?.game {
                let playing = room.invitation?.inProgress == true
                let action = playing ? "End game for everyone" : "Cancel invitation"
                row(action, "stop.circle", destructive: true) { endingID = gameID }
                    .disabled(!room.isConnected || room.updatingGame)
                    .alert(playing ? "End \(game.shortTitle) for everyone?" : "Cancel \(game.shortTitle)?",
                           isPresented: Binding(get: { endingID != nil }, set: { if !$0 { endingID = nil } }),
                           presenting: endingID) { id in
                        Button(action, role: .destructive) {
                            closeThen {
                                guard room.gameID == id else { return }
                                session.changeGame(.endGame(gameID: id), in: room)
                            }
                        }
                        Button(playing ? "Keep playing" : "Keep invitation", role: .cancel) {}
                    } message: { _ in
                        Text(playing ? "The unfinished score will be lost. Everyone stays on the call."
                             : "The link will stop working. Everyone stays on the call.")
                    }
                divider
            }
            let leave = room.inExternalCall ? "Leave table" : "Leave table and call"
            row(leave, "rectangle.portrait.and.arrow.right", destructive: true) { confirmExit = true }
                .alert(room.inExternalCall ? "Leave the table?" : "Leave the table and call?",
                       isPresented: $confirmExit) {
                    Button(leave, role: .destructive) { closeThen { session.leaveActiveTable() } }
                    Button("Stay", role: .cancel) {}
                } message: {
                    Text("You can return from Home.")
                }
        }
    }

    @ViewBuilder private func subview(_ destination: Panel) -> some View {
        let view = session.tableSnapshot
        switch destination {
        case .settings: SettingsSheetView(session: session, isSolo: live == nil)
        case .scores: TableScoresSheet(session: session)
        case .trick:
            if let pitch = view?.pitchState(), !pitch.completedTricks.isEmpty {
                let showLedger = view?.phase == "hand_summary" || view?.phase == "game_over" || view?.finished == true
                PitchTrickBookView(
                    handNumber: pitch.handNumber,
                    tricks: pitch.completedTricks,
                    initialTrickNumber: pitch.lastTrick?.number,
                    seatID: view?.seat ?? "",
                    prefs: session.personalPrefs,
                    equalJokers: pitch.rules.firstJokerHigh,
                    ledger: showLedger ? pitch.lastLedger : nil,
                    name: session.tableName
                )
            } else if let bridge = view?.bridgeState(), let trick = bridge.lastTrick {
                RoomSheet(title: "Trick \(trick.number)") {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("\(session.tableName(trick.winner)) took trick \(trick.number)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Room.muted)
                        ForEach(Array(trick.plays.enumerated()), id: \.offset) { _, play in
                            HStack(spacing: 12) {
                                PitchPaper(card: play.card, prefs: session.personalPrefs, equalJokers: true, width: 46, onTable: true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(session.tableName(play.seat))
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(Room.ink)
                                    Text(play.compass.capitalized)
                                        .font(.caption)
                                        .foregroundStyle(Room.muted)
                                }
                                Spacer()
                                if play.seat == trick.winner {
                                    Text("Won")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Room.accent)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .padding(.top, 14)
                }
            } else {
                RoomSheet(title: "Previous trick", onFinish: { panel = nil }) {
                    Text("No completed trick to review yet.")
                        .foregroundStyle(Room.muted)
                        .padding(.top, 16)
                }
            }
        case .auction:
            if let bridge = view?.bridgeState() {
                RoomSheet(title: "Auction record") {
                    BridgeCompassAuctionPadView(history: bridge.auction.history, compassSeats: bridge.compassSeats,
                        seatID: view?.seat ?? "", compact: true)
                        .padding(.top, 14)
                }
            } else {
                RoomSheet(title: "Auction record", onFinish: { panel = nil }) {
                    Text("No auction record available.")
                        .foregroundStyle(Room.muted)
                        .padding(.top, 16)
                }
            }
        case .lookup:
            if let tiles = view?.tilesState() {
                TileWordLookup(state: tiles, name: session.tableName, onAction: session.submitTableAction)
            } else {
                RoomSheet(title: "Check a word", onFinish: { panel = nil }) {
                    Text("Word lookup isn’t available right now.")
                        .foregroundStyle(Room.muted)
                        .padding(.top, 16)
                }
            }
        case .house:
            if let live, live.isAdmin {
                HouseSheet(session: session, room: live)
            } else {
                RoomSheet(title: "The House", onFinish: { panel = nil }) {
                    Text("Only the host can manage house settings.")
                        .foregroundStyle(Room.muted)
                        .padding(.top, 16)
                }
            }
        case .call:
            if let live {
                callSettings(live)
            } else {
                RoomSheet(title: "Call controls", onFinish: { panel = nil }) {
                    Text("You’re not in a live call.")
                        .foregroundStyle(Room.muted)
                        .padding(.top, 16)
                }
            }
        case .guide:
            if let view {
                QuickRulesContentView(rules: HouseRules(active: view))
            } else {
                RoomSheet(title: "How to play", onFinish: { panel = nil }) {
                    Text("Open a game to see its rules.")
                        .foregroundStyle(Room.muted)
                        .padding(.top, 16)
                }
            }
        case .rules:
            if let view {
                HouseRulesSheetView(HouseRules(active: view), use: .inPlay, trump: view.pitchState()?.trump)
                    .environment(\.personalPrefs, session.personalPrefs)
            } else {
                RoomSheet(title: "House Rules", onFinish: { panel = nil }) {
                    Text("Open a game to inspect its rules.")
                        .foregroundStyle(Room.muted)
                        .padding(.top, 16)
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
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        return VStack(spacing: 0) { content() }
            .background(Room.sheet, in: shape)
            .overlay {
                shape.strokeBorder(Room.rule, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.10), radius: 6, y: 2)
    }

    private var divider: some View { RoomLine().padding(.horizontal, 16) }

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
        .buttonStyle(RoomRowPressStyle(cornerRadius: 12))
    }
}
