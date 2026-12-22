import SwiftUI
import FCHMobileCore

/// Phase 2 Sunday Parlor Arc — Tiles (15×15 Crossword Board).
/// Full-bleed radial baize, symmetric 4:3 Opponent & Self chairs wearing the ONE exclusive
/// `#F4B942` Turn Beacon, pinch-and-toggle zoomable 15×15 tabletop board with readable point
/// subscripts & underlying bonus markers, dynamically fitted single-row sculpted walnut rack
/// with waiting-turn shade + active focus rim, high-contrast Light/Dark blank picker,
/// shared dictionary lookup surfacing, endgame rack adjustments, safe post-finish board inspection,
/// and dedicated iPhone Landscape layout.
struct TilesGameView: View {
    @Environment(\.tableSeats) private var tableSeats
    let snapshot: SeatViewSnapshot
    let state: TilesSeatState
    let seatID: String
    let isSolo: Bool
    let presence: TablePresenceContext
    let prefs: PersonalPrefs
    let onAction: (JSONValue) -> Void

    @Environment(TableMenuExtras.self) private var menuExtras: TableMenuExtras?

    private struct StagedPlacement: Equatable {
        let tile: TilesRackTileWire
        let row: Int
        let col: Int
        let assignedLetter: String
    }

    @State private var rackOrder: [UInt32] = []
    @State private var selectedRackTileID: UInt32? = nil
    @State private var staged: [StagedPlacement] = []
    @State private var pendingBlankTarget: (tile: TilesRackTileWire, row: Int, col: Int)? = nil
    @State private var exchangeMode = false
    @State private var exchangeTileIDs: Set<UInt32> = []
    @State private var confirmingPass = false
    @State private var submittedVersion: UInt64? = nil
    @State private var showLookupSheet = false
    @State private var showScoreSheet = false
    @State private var showBoardAfterFinish = false
    @State private var boardZoom: CGFloat = 1.0
    @GestureState private var pinchScale: CGFloat = 1.0
    @State private var visibleDictionaryCheckKey: String? = nil

    private var opponents: [String] {
        state.seats.filter { $0 != seatID }
    }

    private var isMyTurn: Bool {
        snapshot.activeSeats.contains(seatID)
    }

    private var isActionLocked: Bool {
        submittedVersion == snapshot.version
    }

    private var canInteractWithRack: Bool {
        guard !snapshot.finished, !isActionLocked else { return false }
        return exchangeMode ? state.legal.canExchange : state.legal.canPlayTiles
    }

    private var stagedTileIDs: Set<UInt32> {
        Set(staged.map(\.tile.id))
    }

    private var orderedVisibleRack: [TilesRackTileWire] {
        let byID = Dictionary(uniqueKeysWithValues: state.myRack.map { ($0.id, $0) })
        var out: [TilesRackTileWire] = []
        for id in rackOrder {
            if let tile = byID[id], !stagedTileIDs.contains(id) {
                out.append(tile)
            }
        }
        let seen = Set(out.map(\.id))
        for tile in state.myRack where !seen.contains(tile.id) && !stagedTileIDs.contains(tile.id) {
            out.append(tile)
        }
        return out
    }

    private var myTurnLabel: String {
        if state.pendingChallenge != nil { return "REVIEW" }
        return "YOUR TURN"
    }

    private var showPeekingScore: Bool {
        !(snapshot.finished && !showBoardAfterFinish)
    }

    private var dictionaryCheckKey: String? {
        guard let check = state.lastDictionaryCheck else { return nil }
        return "\(check.requestedBy)|\(check.word.uppercased())|\(check.valid)"
    }

    private var showingDictionaryCheckBar: Bool {
        !snapshot.finished
            && state.pendingChallenge == nil
            && state.lastDictionaryCheck != nil
            && visibleDictionaryCheckKey == dictionaryCheckKey
    }

    private var hasTopBanner: Bool {
        if state.pendingChallenge != nil { return true }
        if let lookup = state.lastChallengeLookup, !lookup.words.isEmpty, !(snapshot.finished && !showBoardAfterFinish) {
            return true
        }
        return showingDictionaryCheckBar
    }

    private var effectiveZoom: CGFloat {
        min(2.0, max(1.0, boardZoom * pinchScale))
    }

    private func clearTransientSelection() {
        if selectedRackTileID != nil {
            selectedRackTileID = nil
        }
        if confirmingPass {
            confirmingPass = false
        }
        if visibleDictionaryCheckKey != nil {
            visibleDictionaryCheckKey = nil
        }
    }

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        clearTransientSelection()
                    }

                VStack(spacing: 0) {
                    floatingStatusBar(profile: profile)

                    if let pending = state.pendingChallenge {
                        pendingChallengeBar(pending, profile: profile)
                            .padding(.leading, profile.isWide ? 20 : 12)
                            .padding(.trailing, showPeekingScore ? (profile.isCompact ? 76 : 92) : (profile.isWide ? 20 : 12))
                            .padding(.bottom, 4)
                    } else if showingDictionaryCheckBar, let check = state.lastDictionaryCheck {
                        dictionaryCheckToastBar(check, profile: profile)
                            .padding(.leading, profile.isWide ? 20 : 12)
                            .padding(.trailing, showPeekingScore ? (profile.isCompact ? 76 : 92) : (profile.isWide ? 20 : 12))
                            .padding(.bottom, 4)
                    } else if let lookup = state.lastChallengeLookup, !lookup.words.isEmpty, !(snapshot.finished && !showBoardAfterFinish) {
                        lastChallengeLookupBar(lookup, profile: profile)
                            .padding(.leading, profile.isWide ? 20 : 12)
                            .padding(.trailing, showPeekingScore ? (profile.isCompact ? 76 : 92) : (profile.isWide ? 20 : 12))
                            .padding(.bottom, 4)
                    }

                    if snapshot.finished && !showBoardAfterFinish {
                        tilesFinishedPadView(profile: profile)
                    } else if profile.isPhoneLandscape {
                        phoneLandscapeLayout(size: geo.size, profile: profile)
                    } else if profile.isLandscape {
                        landscapeLayout(size: geo.size, profile: profile)
                    } else {
                        portraitLayout(size: geo.size, profile: profile)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                if showPeekingScore {
                    PeekingScoreSheetEdge(
                        preview: MultiRoundPadBuilders.tilesPeek(state: state, scores: snapshot.scores, seatID: seatID, tableSeats: tableSeats),
                        compact: profile.isCompact
                    ) {
                        showScoreSheet = true
                    }
                    .padding(.top, profile.isCompact ? 4 : 8)
                }
            }
            .peekingPaperOverlay(isPresented: $showScoreSheet) {
                let built = MultiRoundPadBuilders.tilesWordPad(state: state, scores: snapshot.scores, seatID: seatID, isFinished: snapshot.finished, tableSeats: tableSeats)
                PaperScorePadView(
                    title: "",
                    subtitle: nil,
                    columns: built.columns,
                    rows: built.rows,
                    emptyPrompt: "Each word and running total will appear here as you play.",
                    compact: profile.isCompact,
                    showSpareLines: !snapshot.finished,
                    marginColumnWidth: 36
                )
            }
        }
        .task(id: submittedVersion) {
            guard submittedVersion != nil else { return }
            try? await Task.sleep(for: .milliseconds(1800))
            if !Task.isCancelled {
                submittedVersion = nil
            }
        }
        .task(id: dictionaryCheckKey) {
            guard let key = dictionaryCheckKey else { return }
            visibleDictionaryCheckKey = key
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled && visibleDictionaryCheckKey == key {
                visibleDictionaryCheckKey = nil
            }
        }
        .onChange(of: snapshot.version) { _, _ in
            submittedVersion = nil
        }
        .onChange(of: state.legal.canExchange) { _, canEx in
            if !canEx && exchangeMode {
                exchangeMode = false
                exchangeTileIDs.removeAll()
            }
        }
        .onChange(of: state.moveNumber) { _, newMove in
            clearDraft()
            if newMove == 0 {
                showBoardAfterFinish = false
                boardZoom = 1.0
            }
        }
        .onChange(of: state.currentTurn) { _, _ in
            clearDraft()
        }
        .onChange(of: state.challengeHistory.count) { _, _ in
            clearDraft()
        }
        .onChange(of: snapshot.phase) { _, _ in
            clearDraft()
        }
        .onChange(of: snapshot.finished) { _, finished in
            if finished {
                clearDraft()
                showScoreSheet = false
            } else {
                showBoardAfterFinish = false
            }
        }
        .onChange(of: state.myRack.map(\.id)) { _, newIDs in
            syncRackOrder(newIDs)
            clearDraft()
        }
        .onAppear {
            syncRackOrder(state.myRack.map(\.id))
            if !snapshot.finished {
                showBoardAfterFinish = false
            }
        }
        .sheet(isPresented: $showLookupSheet) {
            TileWordLookup(state: state, name: { tableSeats.displayName($0, selfSeatID: seatID) }, onAction: onAction)
        }
        .sheet(isPresented: Binding(
            get: { pendingBlankTarget != nil },
            set: { if !$0 { pendingBlankTarget = nil } }
        )) {
            blankLetterPickerSheet
        }
    }

    // MARK: - Quiet Top Floating Bar (Tile Bag Count + Board Zoom Toggle)

    private func floatingStatusBar(profile: TableLayoutProfile) -> some View {
        let zoomed = boardZoom > 1.05
        return HStack(spacing: 10) {
            HStack(spacing: 5) {
                Image(systemName: "bag.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(HousePalette.textSecondary)
                Text("\(state.bagCount) left")
                    .font(.system(size: profile.isCompact ? 12 : 13.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(HousePalette.textPrimary)
            }
            .padding(.leading, 2)

            if !(snapshot.finished && !showBoardAfterFinish) {
                Button {
                    HouseHaptics.selection()
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        boardZoom = zoomed ? 1.0 : 1.65
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: zoomed ? "minus.magnifyingglass" : "plus.magnifyingglass")
                            .font(.system(size: 11, weight: .bold))
                        Text(zoomed ? "1×" : "Zoom")
                            .font(.system(size: 11.5, weight: .bold))
                    }
                    .foregroundStyle(zoomed ? HousePalette.selectedChipInk : HousePalette.textPrimary)
                    .padding(.horizontal, 11)
                    .frame(minHeight: 36)
                    .background(
                        zoomed ? HousePalette.selectedChipBg : HousePalette.chromeBg,
                        in: Capsule()
                    )
                    .overlay(
                        Capsule().strokeBorder(
                            zoomed ? HousePalette.dealerDiscBorder : HousePalette.chromeHairline,
                            lineWidth: 1
                        )
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(FeltChromePressStyle(cornerRadius: 18))
                .accessibilityLabel(zoomed ? "Reset board zoom to 1x" : "Zoom in on board")
            }

            Spacer(minLength: 6)
        }
        .padding(.leading, profile.isWide ? 18 : 12)
        .padding(.trailing, showPeekingScore ? (profile.isCompact ? 76 : 94) : (profile.isWide ? 18 : 12))
        .padding(.top, 2)
        .padding(.bottom, profile.isPhoneLandscape ? 2 : 4)
    }

    // MARK: - Responsive Board + Chairs + Single-Row Walnut Rack

    /// Dedicated iPhone Landscape layout (`height < 470 && width > height`):
    /// Scrollable opponents on left, dynamically fitted zoomable board in center,
    /// self-chair + actions + dynamically fitted rack on right!
    private func phoneLandscapeLayout(size: CGSize, profile: TableLayoutProfile) -> some View {
        let oppRailW: CGFloat = 86
        let topReserve: CGFloat = hasTopBanner ? 84 : 36
        let boardSide = max(180, min(size.height - topReserve, size.width * 0.42))
        let rightRailW = max(210, size.width - oppRailW - boardSide - 34)

        return HStack(alignment: .center, spacing: 10) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 10) {
                    ForEach(opponents, id: \.self) { opp in
                        opponentPod(opp, direction: .trailing, compact: true, horizontalCompact: true)
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(width: oppRailW)

            zoomableCrosswordBoard(baseSide: boardSide)

            VStack(spacing: 8) {
                if snapshot.finished && showBoardAfterFinish {
                    Spacer(minLength: 4)
                    postFinishInspectionBar(compact: true, vertical: true)
                    Spacer(minLength: 4)
                } else {
                    HStack(alignment: .center, spacing: 8) {
                        TableSeatPod(
                            name: tableSeats.displayName(seatID, selfSeatID: seatID),
                            videoState: presence.selfVideoState(isActiveTurn: isMyTurn),
                            seatID: seatID,
                            isSelf: true,
                            stat: "\(snapshot.scores[seatID] ?? 0) pts",
                            isActiveTurn: isMyTurn,
                            turnLabel: myTurnLabel,
                            beaconDirection: .leading,
                            compact: true,
                            horizontalCompact: true
                        )
                        Spacer(minLength: 2)
                    }

                    rackActionButtons(compact: true, vertical: false)

                    Spacer(minLength: 2)

                    walnutRackRow(availableWidth: rightRailW, compact: true)
                }
            }
            .frame(width: rightRailW)
            .padding(.bottom, 4)
        }
        .padding(.horizontal, 10)
        .frame(maxHeight: .infinity)
    }

    private func landscapeLayout(size: CGSize, profile: TableLayoutProfile) -> some View {
        let boardReserve: CGFloat = (hasTopBanner ? 216 : 168)
        let boardSide = max(220, min(size.height - boardReserve, size.width * 0.56))

        return VStack(spacing: 8) {
            HStack(alignment: .center, spacing: 20) {
                // Scrollable Left Opponent Column (fits 3 opponents cleanly on any iPad height!)
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 14) {
                        ForEach(opponents, id: \.self) { opp in
                            opponentPod(opp, direction: .trailing, compact: false)
                        }
                    }
                    .padding(.vertical, 6)
                }
                .frame(width: 120)

                Spacer(minLength: 6)

                zoomableCrosswordBoard(baseSide: boardSide)

                Spacer(minLength: 6)

                // Right Column: Self-Chair + Action Stack
                VStack(spacing: 14) {
                    TableSeatPod(
                        name: tableSeats.displayName(seatID, selfSeatID: seatID),
                        videoState: presence.selfVideoState(isActiveTurn: isMyTurn),
                        seatID: seatID,
                        isSelf: true,
                        stat: "\(snapshot.scores[seatID] ?? 0) pts",
                        isActiveTurn: isMyTurn,
                        turnLabel: myTurnLabel,
                        beaconDirection: .leading,
                        compact: false
                    )

                    if !(snapshot.finished && showBoardAfterFinish) {
                        rackActionButtons(compact: false, vertical: true)
                    }
                }
                .frame(width: 154)
            }
            .padding(.horizontal, 20)
            .frame(maxHeight: .infinity)

            if snapshot.finished && showBoardAfterFinish {
                postFinishInspectionBar(compact: false, vertical: false)
                    .padding(.bottom, 12)
            } else {
                walnutRackRow(availableWidth: size.width, compact: false)
                    .padding(.bottom, 10)
            }
        }
    }

    private func portraitLayout(size: CGSize, profile: TableLayoutProfile) -> some View {
        let bannerReserve: CGFloat = hasTopBanner ? (profile.isCompact ? 56 : 52) : 0
        let chromeReserve: CGFloat = (snapshot.finished && showBoardAfterFinish)
            ? (profile.isCompact ? 176 : 210)
            : (profile.isCompact ? 278 : 300)
        let maxBoardByHeight = size.height - bannerReserve - chromeReserve
        let maxBoardByWidth = size.width - (profile.isCompact ? 14 : 56)
        let boardSide = max(200, min(maxBoardByWidth, maxBoardByHeight))
        let trailingClearance: CGFloat = showPeekingScore ? (profile.isCompact ? 76 : 94) : (profile.isCompact ? 10 : 20)

        return VStack(spacing: profile.isCompact ? 5 : 10) {
            // Top Opponent Chairs (scrollable with safe trailing clearance for 3-4P portrait!)
            let chairs = HStack(spacing: profile.isCompact ? 12 : 30) {
                ForEach(opponents, id: \.self) { opp in
                    opponentPod(opp, direction: .down, compact: profile.isCompact)
                }
            }
            .padding(.top, 4)

            if opponents.count >= 3 && profile.isCompact {
                ScrollView(.horizontal, showsIndicators: false) {
                    chairs
                        .padding(.leading, 10)
                        .padding(.trailing, trailingClearance)
                }
            } else {
                HStack(spacing: 0) {
                    Spacer(minLength: 4)
                    chairs
                    Spacer(minLength: 4)
                }
                .padding(.leading, 8)
                .padding(.trailing, trailingClearance)
            }

            zoomableCrosswordBoard(baseSide: boardSide)

            Spacer(minLength: 2)

            if snapshot.finished && showBoardAfterFinish {
                postFinishInspectionBar(compact: profile.isCompact, vertical: false)
                    .padding(.horizontal, 14)
                    .padding(.bottom, profile.isCompact ? 10 : 16)
            } else {
                // Bottom Self-Chair + Action Bar + Dynamically Fitted Walnut Tile Rack
                VStack(spacing: profile.isCompact ? 6 : 10) {
                    HStack(alignment: .center, spacing: 8) {
                        TableSeatPod(
                            name: tableSeats.displayName(seatID, selfSeatID: seatID),
                            videoState: presence.selfVideoState(isActiveTurn: isMyTurn),
                            seatID: seatID,
                            isSelf: true,
                            stat: "\(snapshot.scores[seatID] ?? 0) pts",
                            isActiveTurn: isMyTurn,
                            turnLabel: myTurnLabel,
                            beaconDirection: .up,
                            compact: profile.isCompact
                        )
                        Spacer(minLength: 4)
                        rackActionButtons(compact: profile.isCompact, vertical: false)
                    }
                    .padding(.horizontal, profile.isWide ? 24 : 10)

                    walnutRackRow(availableWidth: size.width, compact: profile.isCompact)
                }
                .padding(.bottom, profile.isCompact ? 8 : 14)
            }
        }
    }

    /// Prominent, impossible-to-miss bottom bar when inspecting the final board after finish.
    @ViewBuilder
    private func postFinishInspectionBar(compact: Bool, vertical: Bool) -> some View {
        let buttons = Group {
            Button {
                HouseHaptics.light()
                showBoardAfterFinish = false
            } label: {
                Label("Back to scores", systemImage: "list.bullet.rectangle")
                    .frame(maxWidth: vertical ? .infinity : nil)
            }
            .buttonStyle(IvoryCommitButtonStyle(compact: false))

            if let restart = menuExtras?.onStartNewGame {
                Button {
                    HouseHaptics.medium()
                    showBoardAfterFinish = false
                    restart()
                } label: {
                    Text("Play again")
                        .frame(maxWidth: vertical ? .infinity : nil)
                }
                .buttonStyle(FeltRaisedButtonStyle())
            }
        }

        Group {
            if vertical {
                VStack(spacing: 10) { buttons }
            } else {
                HStack(spacing: 10) { buttons }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
    }

    private func opponentPod(
        _ opp: String,
        direction: BeaconLightDirection,
        compact: Bool,
        horizontalCompact: Bool = false
    ) -> some View {
        let active = snapshot.activeSeats.contains(opp)
        return TableSeatPod(
            name: tableSeats.displayName(opp, selfSeatID: seatID),
            videoState: presence.videoState(for: opp, isActiveTurn: active),
            seatID: opp,
            isSelf: false,
            stat: "\(snapshot.scores[opp] ?? 0) pts · \(state.rackCounts[opp] ?? 7) tiles",
            isActiveTurn: active,
            turnLabel: state.pendingChallenge == nil ? "PLAYING" : "REVIEW",
            beaconDirection: direction,
            compact: compact,
            horizontalCompact: horizontalCompact
        )
    }

    // MARK: - Pinch-Zoomable 15×15 Crossword Board (ZERO Live Validity Checking!)

    private func zoomableCrosswordBoard(baseSide: CGFloat) -> some View {
        let zoom = effectiveZoom
        let scaledSide = baseSide * zoom
        let magnify = MagnificationGesture()
            .updating($pinchScale) { value, state, _ in
                state = value
            }
            .onEnded { value in
                let next = boardZoom * value
                withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                    boardZoom = next < 1.08 ? 1.0 : min(1.9, next)
                }
            }

        return ScrollView([.horizontal, .vertical], showsIndicators: zoom > 1.02) {
            crosswordBoard(side: scaledSide)
        }
        .scrollDisabled(zoom <= 1.02)
        .frame(width: baseSide, height: baseSide)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: Color.black.opacity(0.42), radius: 8, y: 4)
        .simultaneousGesture(magnify)
    }

    private func crosswordBoard(side: CGFloat) -> some View {
        let cellSide = (side - 22) / 15.0
        let stagedByCoord = Dictionary(uniqueKeysWithValues: staged.map { ("\($0.row)_\($0.col)", $0) })
        let returned = selectedRackTileID == nil && staged.isEmpty ? state.returnedTiles : []

        return VStack(spacing: 1) {
            ForEach(0..<15, id: \.self) { row in
                HStack(spacing: 1) {
                    ForEach(0..<15, id: \.self) { col in
                        let cell = (row < state.board.count && col < state.board[row].count) ? state.board[row][col] : nil
                        let draft = stagedByCoord["\(row)_\(col)"]
                        let trace = returned.first { $0.row == row && $0.col == col }
                        boardCellView(cell: cell, draft: draft, returned: trace, row: row, col: col, size: cellSide)
                    }
                }
            }
        }
        .padding(4)
        .background(HousePalette.walnutDark, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(HousePalette.dealerDiscBorder.opacity(0.32), lineWidth: 1.5)
        )
        .onTapGesture {
            clearTransientSelection()
        }
    }

    private func bonusAccessibilityName(_ bonus: TilesBonusSquareWire) -> String {
        switch bonus {
        case .none: return ""
        case .start: return "Center star, double word"
        case .dl: return "Double letter"
        case .tl: return "Triple letter"
        case .dw: return "Double word"
        case .tw: return "Triple word"
        }
    }

    private func boardCellAccessibilityLabel(
        cell: TilesBoardCellWire?,
        draft: StagedPlacement?,
        returned: TilesReturnedTileWire?,
        row: Int,
        col: Int,
        bonus: TilesBonusSquareWire
    ) -> String {
        let coord = "Row \(row + 1), Column \(col + 1)"
        let bonusText = bonusAccessibilityName(bonus)
        if let placed = cell?.tile {
            let tileDesc = placed.isBlank
                ? "Blank \(placed.letter.uppercased()), 0 points"
                : "\(placed.letter.uppercased()), \(placed.points) \(placed.points == 1 ? "point" : "points")"
            return "\(tileDesc), \(coord)"
        }
        if let draft {
            let tileDesc = draft.tile.isBlank
                ? "Staged blank \(draft.assignedLetter.uppercased())"
                : "Staged \(draft.assignedLetter.uppercased()), \(draft.tile.points) points"
            return bonusText.isEmpty ? "\(tileDesc), \(coord)" : "\(tileDesc), \(coord), \(bonusText)"
        }
        let square = bonusText.isEmpty ? coord : "\(coord), \(bonusText)"
        if let returned {
            let letter = returned.isBlank ? "blank as \(returned.letter)" : returned.letter
            return "\(square), empty, returned \(letter)"
        }
        return square
    }

    private func boardCellView(
        cell: TilesBoardCellWire?,
        draft: StagedPlacement?,
        returned: TilesReturnedTileWire?,
        row: Int,
        col: Int,
        size: CGFloat
    ) -> some View {
        let bonus = cell?.bonus ?? .none
        let occupied = cell?.tile != nil
        let canDropEmpty = !occupied && draft == nil && state.legal.canPlayTiles && !exchangeMode && !snapshot.finished && !isActionLocked && selectedRackTileID != nil
        let canAct = draft != nil || canDropEmpty
        let cellFace = ZStack {
            if let placed = cell?.tile {
                let isLastMove = state.moveNumber > 0 && placed.moveNumber == state.moveNumber
                boardTileFace(
                    letter: placed.letter,
                    points: placed.points,
                    isBlank: placed.isBlank,
                    isStaged: false,
                    isLastMove: isLastMove,
                    underBonus: isLastMove ? bonus : .none,
                    size: size
                )
            } else if let draft {
                boardTileFace(
                    letter: draft.assignedLetter,
                    points: draft.tile.points,
                    isBlank: draft.tile.isBlank,
                    isStaged: true,
                    isLastMove: false,
                    underBonus: bonus,
                    size: size
                )
            } else if let returned {
                returnedLetter(returned, size: size)
            } else {
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(bonusBackground(bonus))
                if !bonus.badgeLabel.isEmpty {
                    Text(bonus.badgeLabel)
                        .font(.system(size: max(6.5, size * 0.34), weight: .heavy))
                        .foregroundStyle(bonusForeground(bonus))
                }
            }

            if canDropEmpty {
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .strokeBorder(CardHandTone.blue.opacity(0.35), lineWidth: 0.9)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: size, height: size)

        let a11yLabel = boardCellAccessibilityLabel(cell: cell, draft: draft, returned: returned, row: row, col: col, bonus: bonus)

        return Group {
            if canAct {
                Button {
                    handleBoardCellTap(row: row, col: col, occupied: occupied, draft: draft)
                } label: {
                    cellFace
                        .contentShape(Rectangle())
                }
                .buttonStyle(DirectTableButtonStyle())
                .accessibilityLabel(a11yLabel)
            } else {
                cellFace
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(a11yLabel)
            }
        }
    }

    private func returnedLetter(_ tile: TilesReturnedTileWire, size: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 2.5, style: .continuous)
        return ZStack {
            shape.fill(Color(red: 0.95, green: 0.80, blue: 0.73))
            shape.inset(by: 1).strokeBorder(
                Color(red: 0.65, green: 0.30, blue: 0.25),
                style: StrokeStyle(lineWidth: 1, dash: [3, 2])
            )
            Text(tile.letter)
                .font(.system(size: size * 0.56, weight: .bold, design: .rounded).italic())
        }
        .overlay(alignment: .bottomTrailing) {
            if tile.isBlank {
                RoundedRectangle(cornerRadius: 1).strokeBorder(lineWidth: 1)
                    .frame(width: size * 0.15, height: size * 0.15)
                    .padding(size * 0.11)
            }
        }
        .foregroundStyle(Color(red: 0.50, green: 0.18, blue: 0.16))
    }

    private func boardTileFace(
        letter: String,
        points: Int,
        isBlank: Bool,
        isStaged: Bool,
        isLastMove: Bool,
        underBonus: TilesBonusSquareWire,
        size: CGFloat
    ) -> some View {
        let tileRadius = max(2.5, size * 0.14)
        let strokeColor: Color = {
            if isStaged { return CardHandTone.blue }
            if isLastMove { return HousePalette.cardLiftRim }
            return HousePalette.dealerDiscBorder
        }()
        return ZStack {
            RoundedRectangle(cornerRadius: tileRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: isStaged
                            ? [CardHandTone.stock, HousePalette.cardIvoryBottom]
                            : (isLastMove
                                ? [HousePalette.trumpParchmentTop, HousePalette.trumpParchmentBottom]
                                : [HousePalette.cardIvory, HousePalette.parchmentChip]),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            if underBonus != .none && !underBonus.badgeLabel.isEmpty {
                VStack {
                    HStack {
                        Text(underBonus.badgeLabel)
                            .font(.system(size: max(5.2, size * 0.22), weight: .heavy))
                            .foregroundStyle(bonusForeground(underBonus))
                            .padding(.horizontal, max(1.2, size * 0.05))
                            .padding(.vertical, 0.5)
                            .background(
                                bonusBackground(underBonus),
                                in: RoundedRectangle(cornerRadius: max(1.5, size * 0.08), style: .continuous)
                            )
                            .padding(.leading, max(1, size * 0.04))
                            .padding(.top, max(1, size * 0.04))
                        Spacer(minLength: 0)
                    }
                    Spacer(minLength: 0)
                }
            }

            Text(letter.uppercased())
                .font(.system(size: max(10, size * 0.55), weight: .black, design: .rounded))
                .foregroundStyle(isBlank ? HousePalette.cardCrimson : HousePalette.parchmentInk)
                .offset(x: -size * 0.04, y: underBonus != .none ? size * 0.04 : -size * 0.03)

            if !isBlank && points > 0 {
                VStack {
                    Spacer(minLength: 0)
                    HStack {
                        Spacer(minLength: 0)
                        Text("\(points)")
                            .font(.system(size: max(6.2, size * 0.27), weight: .heavy).monospacedDigit())
                            .foregroundStyle(HousePalette.parchmentInk.opacity(0.88))
                            .padding(.trailing, max(1, size * 0.06))
                            .padding(.bottom, max(0.5, size * 0.03))
                    }
                }
            }

            RoundedRectangle(cornerRadius: tileRadius, style: .continuous)
                .strokeBorder(
                    strokeColor,
                    style: isStaged
                        ? StrokeStyle(lineWidth: 1.6, dash: [3, 2])
                        : StrokeStyle(lineWidth: isLastMove ? 1.8 : 0.75)
                )
            if isStaged {
                Capsule().fill(CardHandTone.blue.opacity(0.82))
                    .frame(width: size * 0.50, height: 1.8)
                    .offset(y: size * 0.4)
            }
        }
        .shadow(
            color: isStaged
                ? Color.black.opacity(0.32)
                : (isLastMove ? HousePalette.cardLiftRim.opacity(0.36) : .clear),
            radius: isStaged ? 2.5 : (isLastMove ? 2.0 : 0),
            y: isStaged ? 1.5 : 0
        )
    }

    private func bonusBackground(_ bonus: TilesBonusSquareWire) -> Color {
        switch bonus {
        case .none: return Color(red: 215.0 / 255.0, green: 205.0 / 255.0, blue: 185.0 / 255.0)
        case .start, .dw: return Color(red: 218.0 / 255.0, green: 148.0 / 255.0, blue: 142.0 / 255.0)
        case .tw: return Color(red: 184.0 / 255.0, green: 58.0 / 255.0, blue: 58.0 / 255.0)
        case .dl: return Color(red: 158.0 / 255.0, green: 196.0 / 255.0, blue: 214.0 / 255.0)
        case .tl: return Color(red: 46.0 / 255.0, green: 108.0 / 255.0, blue: 158.0 / 255.0)
        }
    }

    private func bonusForeground(_ bonus: TilesBonusSquareWire) -> Color {
        switch bonus {
        case .tw, .tl: return HousePalette.cardIvory
        default: return HousePalette.parchmentInk.opacity(0.84)
        }
    }

    // MARK: - Dynamically Fitted Single-Row Sculpted Walnut Tile Rack (Zero 375pt Overflow!)

    private func walnutRackRow(availableWidth: CGFloat, compact: Bool) -> some View {
        let outerPad: CGFloat = compact ? 8 : 14
        let controlW: CGFloat = compact ? 36 : 40
        let rowSpacing: CGFloat = compact ? 5 : 10
        let rackInnerPad: CGFloat = compact ? 7 : 12
        let tileGap: CGFloat = compact ? 4 : 7
        let hasRecall = !staged.isEmpty
        let slotCount = max(1, hasRecall ? max(6, orderedVisibleRack.count) : max(7, orderedVisibleRack.count))
        let fixedReserve = outerPad * 2
            + controlW + rowSpacing
            + (hasRecall ? (controlW + rowSpacing) : 0)
            + rackInnerPad * 2
            + CGFloat(max(0, slotCount - 1)) * tileGap
        let maxTileSide: CGFloat = compact ? 42 : 52
        let fittedSide = floor((availableWidth - fixedReserve) / CGFloat(slotCount))
        let tileSide = max(26, min(maxTileSide, fittedSide))
        let controlH = max(38, tileSide)
        let letterSize = max(14, round(tileSide * 0.52))
        let pointsSize = max(7.5, round(tileSide * 0.22))
        let activeRack = canInteractWithRack
        let canShuffle = orderedVisibleRack.count > 1 && !snapshot.finished

        return HStack(spacing: rowSpacing) {
            Button {
                guard canShuffle else { return }
                HouseHaptics.light()
                shuffleRack()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: compact ? 13 : 15, weight: .bold))
                    .foregroundStyle(HousePalette.parchmentChip)
                    .frame(width: controlW, height: controlH)
                    .background(HousePalette.chromeBg, in: Capsule())
                    .overlay(Capsule().strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                    .contentShape(Capsule())
            }
            .buttonStyle(TableControlButtonStyle(cornerRadius: controlH / 2))
            .disabled(!canShuffle)
            .accessibilityLabel("Shuffle rack")

            // Sculpted single-row walnut groove holding up to 7 tiles (gently shaded & locked off-turn!)
            HStack(spacing: tileGap) {
                ForEach(orderedVisibleRack) { tile in
                    let isSelected = activeRack && (exchangeMode
                        ? exchangeTileIDs.contains(tile.id)
                        : selectedRackTileID == tile.id)
                    let tileAccessibility: String = {
                        if let letter = tile.letter {
                            return "\(letter.uppercased()), \(tile.points) \(tile.points == 1 ? "point" : "points")"
                        }
                        return "Blank tile"
                    }()
                    let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
                    let tileFace = ZStack {
                        shape
                            .fill(
                                LinearGradient(
                                    colors: [CardHandTone.stock, HousePalette.parchmentChip],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        if let letter = tile.letter {
                            Text(letter.uppercased())
                                .font(.system(size: letterSize, weight: .black, design: .rounded))
                                .foregroundStyle(HousePalette.parchmentInk)
                                .offset(x: -1.5, y: activeRack && !isSelected ? 1 : -1.5)
                            VStack {
                                Spacer(minLength: 0)
                                HStack {
                                    Spacer(minLength: 0)
                                    Text("\(tile.points)")
                                        .font(.system(size: pointsSize, weight: .heavy).monospacedDigit())
                                        .foregroundStyle(HousePalette.parchmentInk.opacity(0.84))
                                        .padding(.trailing, 3)
                                        .padding(.bottom, 1.5)
                                }
                            }
                        }

                        // Pitch-aligned focus treatment: blue top rim when active, gentle 0.145 resting shade off-turn!
                        if !activeRack {
                            shape.fill(Color.black.opacity(0.145))
                                .allowsHitTesting(false)
                        } else if !isSelected {
                            VStack(spacing: 0) {
                                CardHandTone.blueHighlight.frame(height: 1)
                                CardHandTone.blue.frame(height: 3)
                                Spacer(minLength: 0)
                            }
                            .clipShape(shape)
                            .allowsHitTesting(false)
                        }

                        shape.strokeBorder(
                            isSelected ? CardHandTone.blue : HousePalette.dealerDiscBorder,
                            lineWidth: isSelected ? 2.4 : 1
                        )
                    }
                    .saturation(activeRack ? 1 : 0.94)
                    .frame(width: tileSide, height: tileSide)
                    .shadow(color: Color.black.opacity(activeRack ? 0.36 : 0.22), radius: 3, y: 2)
                    .offset(y: isSelected ? -8 : 0)

                    if activeRack {
                        Button {
                            HouseHaptics.selection()
                            confirmingPass = false
                            if exchangeMode {
                                if exchangeTileIDs.contains(tile.id) {
                                    exchangeTileIDs.remove(tile.id)
                                } else {
                                    exchangeTileIDs.insert(tile.id)
                                }
                            } else {
                                selectedRackTileID = (selectedRackTileID == tile.id) ? nil : tile.id
                            }
                        } label: {
                            tileFace
                                .contentShape(shape)
                        }
                        .buttonStyle(DirectTableButtonStyle())
                        .accessibilityLabel(tileAccessibility)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    } else {
                        tileFace
                            .contentShape(Rectangle())
                            .onTapGesture {
                                clearTransientSelection()
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(tileAccessibility)
                    }
                }
            }
            .padding(.horizontal, rackInnerPad)
            .padding(.vertical, compact ? 6 : 9)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [HousePalette.walnutLight, HousePalette.walnutDark],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(HousePalette.dealerDiscBorder.opacity(0.35), lineWidth: 1.2)
            )
            .shadow(color: Color.black.opacity(0.40), radius: 5, y: 3)

            if hasRecall {
                Button {
                    HouseHaptics.light()
                    staged.removeAll()
                } label: {
                    Image(systemName: "arrow.uturn.down")
                        .font(.system(size: compact ? 13 : 15, weight: .bold))
                        .foregroundStyle(HousePalette.parchmentChip)
                        .frame(width: controlW, height: controlH)
                        .background(HousePalette.chromeBg, in: Capsule())
                        .overlay(Capsule().strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                        .contentShape(Capsule())
                }
                .buttonStyle(TableControlButtonStyle(cornerRadius: controlH / 2))
                .accessibilityLabel("Recall tiles")
            }
        }
        .padding(.horizontal, outerPad)
    }

    @ViewBuilder
    private func rackActionButtons(compact: Bool, vertical: Bool) -> some View {
        let content = Group {
            if exchangeMode {
                Button("Swap \(exchangeTileIDs.count)") {
                    guard !exchangeTileIDs.isEmpty, !isActionLocked else { return }
                    HouseHaptics.medium()
                    submittedVersion = snapshot.version
                    let ids = Array(exchangeTileIDs)
                    // Keep exchange selection visible until engine confirms via snapshot.version advance!
                    onAction(["action": "exchange", "tile_ids": .array(ids.map { .from($0) })])
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: compact))
                .disabled(exchangeTileIDs.isEmpty || isActionLocked)

                Button("Cancel") {
                    HouseHaptics.light()
                    exchangeMode = false
                    exchangeTileIDs.removeAll()
                }
                .buttonStyle(FeltRaisedButtonStyle())
            } else if confirmingPass {
                Button("Confirm Pass") {
                    guard !isActionLocked else { return }
                    HouseHaptics.medium()
                    submittedVersion = snapshot.version
                    staged.removeAll()
                    confirmingPass = false
                    onAction(["action": "pass"])
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: compact))
                .disabled(isActionLocked)

                Button("Cancel") {
                    HouseHaptics.light()
                    confirmingPass = false
                }
                .buttonStyle(FeltRaisedButtonStyle())
            } else {
                Button {
                    submitStagedWord()
                } label: {
                    ViewThatFits(in: .horizontal) {
                        Text("Play Word")
                        Text("Play")
                    }
                }
                .accessibilityLabel("Play word")
                .buttonStyle(IvoryCommitButtonStyle(compact: compact))
                .disabled(!state.legal.canPlayTiles || staged.isEmpty || isActionLocked)

                if state.legal.canExchange && staged.isEmpty {
                    Button("Swap") {
                        HouseHaptics.light()
                        confirmingPass = false
                        exchangeMode = true
                        exchangeTileIDs.removeAll()
                    }
                    .buttonStyle(FeltRaisedButtonStyle())
                }

                if state.legal.canPass {
                    Button("Pass") {
                        HouseHaptics.light()
                        confirmingPass = true
                    }
                    .buttonStyle(FeltRaisedButtonStyle())
                }
            }
        }

        if vertical {
            VStack(spacing: 8) { content }
        } else {
            HStack(spacing: 7) { content }
        }
    }

    private func dictionaryCheckToastBar(_ check: TilesDictionaryCheckWire, profile: TableLayoutProfile) -> some View {
        let requester = tableSeats.displayName(check.requestedBy, selfSeatID: seatID)
        return Button {
            HouseHaptics.light()
            visibleDictionaryCheckKey = nil
        } label: {
            HStack(spacing: 8) {
                Image(systemName: check.valid ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(check.valid ? CardHandTone.feltMint : HousePalette.alertCoral)
                Text("\(requester) checked \(check.word.uppercased()) · \(check.valid ? "Valid" : "Not in dictionary")")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(HousePalette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        check.valid ? CardHandTone.feltMint.opacity(0.45) : HousePalette.alertCoral.opacity(0.55),
                        lineWidth: 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(FeltChromePressStyle(cornerRadius: 11))
    }

    private func lastChallengeLookupBar(_ lookup: TilesChallengeLookupWire, profile: TableLayoutProfile) -> some View {
        let isValidPlay = lookup.outcome == "valid_play"
        let who = tableSeats.displayName(lookup.playedBy, selfSeatID: seatID)
        let verdict = isValidPlay
            ? "+\(lookup.totalPoints) pts"
            : (profile.isCompact ? "Tiles returned" : "Returned to rack · turn passed")

        return HStack(spacing: 8) {
            Text(who)
                .font(.caption.weight(.bold))
                .foregroundStyle(HousePalette.textPrimary)
                .lineLimit(1)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(Array(lookup.words.enumerated()), id: \.offset) { _, wordItem in
                        HStack(spacing: 3) {
                            Text(wordItem.word.uppercased())
                                .font(.system(size: profile.isCompact ? 11 : 12, weight: .heavy, design: .rounded))
                            Text(wordItem.valid ? "✓" : "✕")
                                .font(.system(size: profile.isCompact ? 10.5 : 11.5, weight: .black))
                        }
                        .foregroundStyle(wordItem.valid ? CardHandTone.feltMint : Color(red: 1, green: 0.65, blue: 0.59))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(
                            (wordItem.valid ? CardHandTone.feltMint : HousePalette.alertCoral).opacity(0.16),
                            in: Capsule()
                        )
                    }
                }
            }

            Text(verdict)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(HousePalette.textSecondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(
                    isValidPlay ? HousePalette.chromeHairline : HousePalette.alertCoral.opacity(0.55),
                    lineWidth: 1
                )
        )
    }

    private func pendingChallengeBar(_ pending: TilesPendingChallengeWire, profile: TableLayoutProfile) -> some View {
        let wordList = pending.words.map(\.word).joined(separator: ", ")
        let canOpenCheckSheet = state.legal.canLookupWord || state.legal.canChallenge
        let summary = VStack(alignment: .leading, spacing: 1) {
            Text("\(tableSeats.displayName(pending.playedBy, selfSeatID: seatID)) played \(wordList) (+\(pending.totalPoints))")
                .font(.caption.weight(.bold))
                .foregroundStyle(HousePalette.textPrimary)
            Text(canOpenCheckSheet ? "Free challenges — accept or check the word" : "Waiting for table review")
                .font(.caption2)
                .foregroundStyle(HousePalette.textSecondary)
        }
        let actions = HStack(spacing: 7) {
            if canOpenCheckSheet {
                Button("Check Word") {
                    HouseHaptics.light()
                    showLookupSheet = true
                }
                .buttonStyle(FeltRaisedButtonStyle())
            }

            if state.legal.canChallenge {
                Button("Challenge") {
                    guard !isActionLocked else { return }
                    HouseHaptics.warning()
                    submittedVersion = snapshot.version
                    onAction(["action": "challenge"])
                }
                .buttonStyle(FeltRaisedButtonStyle())
                .disabled(isActionLocked)
            }
            if state.legal.canAccept {
                Button("Accept") {
                    guard !isActionLocked else { return }
                    HouseHaptics.medium()
                    submittedVersion = snapshot.version
                    onAction(["action": "accept"])
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: true))
                .disabled(isActionLocked)
            }
        }

        return Group {
            if profile.isCompact && (canOpenCheckSheet || state.legal.canAccept || state.legal.canChallenge) {
                VStack(alignment: .leading, spacing: 8) {
                    summary
                    actions
                }
            } else {
                HStack(spacing: 10) {
                    summary
                    Spacer(minLength: 4)
                    actions
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
    }

    // MARK: - Board & Rack Interaction Helpers

    private func handleBoardCellTap(row: Int, col: Int, occupied: Bool, draft: StagedPlacement?) {
        if let draft {
            HouseHaptics.light()
            confirmingPass = false
            staged.removeAll(where: { $0.tile.id == draft.tile.id })
            selectedRackTileID = draft.tile.id
            return
        }
        guard !occupied, state.legal.canPlayTiles, !exchangeMode, !snapshot.finished else { return }
        guard let selectedID = selectedRackTileID,
              let tile = state.myRack.first(where: { $0.id == selectedID })
        else { return }

        confirmingPass = false
        if tile.isBlank {
            pendingBlankTarget = (tile: tile, row: row, col: col)
        } else {
            HouseHaptics.light()
            staged.append(StagedPlacement(tile: tile, row: row, col: col, assignedLetter: tile.letter ?? "A"))
            selectedRackTileID = nil
        }
    }

    private func submitStagedWord() {
        guard !staged.isEmpty, !isActionLocked else { return }
        HouseHaptics.medium()
        submittedVersion = snapshot.version
        confirmingPass = false
        let placementsJSON: [JSONValue] = staged.map { item in
            var obj: [String: JSONValue] = [
                "tile_id": .from(item.tile.id),
                "row": .from(item.row),
                "col": .from(item.col),
            ]
            if item.tile.isBlank {
                obj["assigned_letter"] = .string(item.assignedLetter.uppercased())
            }
            return .object(obj)
        }
        onAction([
            "action": "play_tiles",
            "placements": .array(placementsJSON),
        ])
    }

    private func syncRackOrder(_ ids: [UInt32]) {
        let kept = rackOrder.filter { ids.contains($0) }
        let added = ids.filter { !kept.contains($0) }
        rackOrder = kept + added
    }

    private func clearDraft() {
        staged.removeAll()
        selectedRackTileID = nil
        pendingBlankTarget = nil
        exchangeTileIDs.removeAll()
        exchangeMode = false
        confirmingPass = false
    }

    private func shuffleRack() {
        var visible = orderedVisibleRack.map(\.id)
        visible.shuffle()
        let hidden = rackOrder.filter { !visible.contains($0) }
        rackOrder = visible + hidden
    }

    /// Warm carved-wood blank letter tile picker legible in BOTH Light `Room.sheet` and Dark `Room.sheet`!
    private var blankLetterPickerSheet: some View {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init)
        let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: 6)
        let woodTileFill = Color(red: 0.94, green: 0.89, blue: 0.78)
        let woodTileBorder = Color(red: 0.45, green: 0.34, blue: 0.22).opacity(0.65)
        return RoomSheet(title: "Blank Letter", action: "Cancel", onFinish: { pendingBlankTarget = nil }) {
            Text("Choose which letter this blank tile stands for.")
                .font(.subheadline)
                .foregroundStyle(Room.muted)
                .padding(.top, 16)
                .padding(.bottom, 14)
            LazyVGrid(columns: cols, spacing: 8) {
                ForEach(letters, id: \.self) { ch in
                    Button {
                        if let target = pendingBlankTarget {
                            HouseHaptics.medium()
                            staged.append(StagedPlacement(tile: target.tile, row: target.row, col: target.col, assignedLetter: ch))
                            selectedRackTileID = nil
                            pendingBlankTarget = nil
                        }
                    } label: {
                        Text(ch)
                            .font(.title3.weight(.black))
                            .foregroundStyle(HousePalette.cardCrimson)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(woodTileFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(woodTileBorder, lineWidth: 1.2)
                            )
                            .shadow(color: Color.black.opacity(0.14), radius: 2, y: 1)
                            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(DirectTableButtonStyle())
                    .accessibilityLabel("Assign blank as \(ch)")
                }
            }
            .padding(.bottom, 8)
        }
    }

    private func tilesFinishedPadView(profile: TableLayoutProfile) -> some View {
        let built = MultiRoundPadBuilders.tilesWordPad(state: state, scores: snapshot.scores, seatID: seatID, isFinished: true, tableSeats: tableSeats)
        return ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                Text("Tiles Match Complete")
                    .font(.system(size: profile.isCompact ? 20 : 24, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)

                PaperScorePadView(
                    title: "",
                    subtitle: nil,
                    columns: built.columns,
                    rows: built.rows,
                    emptyPrompt: "No words played.",
                    compact: profile.isCompact,
                    showSpareLines: false,
                    marginColumnWidth: 36
                )

                // Render endgame rack adjustments cleanly!
                if !state.endgameAdjustments.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Leftover Rack Adjustments")
                            .font(.system(size: profile.isCompact ? 14 : 15.5, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)

                        ForEach(Array(state.endgameAdjustments.enumerated()), id: \.offset) { _, adj in
                            let name = tableSeats.displayName(adj.seat, selfSeatID: seatID)
                            let deltaText = adj.scoreDelta >= 0 ? "+\(adj.scoreDelta)" : "\(adj.scoreDelta)"
                            HStack(spacing: 8) {
                                Text(name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(HousePalette.textPrimary)
                                Spacer(minLength: 4)
                                Text(adj.remainingPoints == 0 ? "Empty rack" : "\(adj.remainingPoints) pts left")
                                    .font(.caption.weight(.medium).monospacedDigit())
                                    .foregroundStyle(HousePalette.textSecondary)
                                Text(deltaText)
                                    .font(.subheadline.weight(.black).monospacedDigit())
                                    .foregroundStyle(adj.scoreDelta >= 0 ? CardHandTone.feltMint : HousePalette.alertCoral)
                                    .frame(minWidth: 40, alignment: .trailing)
                            }
                        }
                    }
                    .padding(12)
                    .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                }

                HStack(spacing: 10) {
                    Button("Inspect Final Board") {
                        HouseHaptics.light()
                        showBoardAfterFinish = true
                    }
                    .buttonStyle(FeltRaisedButtonStyle())

                    if let restart = menuExtras?.onStartNewGame {
                        Button("Play again") { HouseHaptics.medium(); restart() }
                            .buttonStyle(IvoryCommitButtonStyle(compact: false))
                    }
                }
            }
            .frame(maxWidth: 560)
            .padding(profile.isWide ? 22 : 14)
        }
    }
}

struct TileWordLookup: View {
    let state: TilesSeatState
    let name: (String) -> String
    let onAction: (JSONValue) -> Void
    @State private var lookupWordInput = ""
    @Environment(\.dismiss) private var dismiss

    private func submitDictionaryLookup() {
        let cleaned = lookupWordInput.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard cleaned.count >= 2 else { return }
        HouseHaptics.light()
        onAction(["action": "lookup_word", "word": .string(cleaned)])
        lookupWordInput = ""
    }

    var body: some View {
        let cleanedInput = lookupWordInput.trimmingCharacters(in: .whitespacesAndNewlines)
        return RoomSheet(title: "Check a word") {
            VStack(alignment: .leading, spacing: 16) {
                if state.legal.canLookupWord {
                    TextField(
                        "",
                        text: $lookupWordInput,
                        prompt: Text("Type a word").foregroundStyle(Room.muted)
                    )
                    .font(.system(size: 18, weight: .semibold, design: .serif))
                    .foregroundStyle(Room.ink)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Room.ground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Room.rule, lineWidth: 1)
                    )
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.characters)
                    #endif
                    .submitLabel(.search)
                    .onSubmit {
                        submitDictionaryLookup()
                    }

                    Button("Check Word") {
                        submitDictionaryLookup()
                    }
                    .buttonStyle(RoomButton(expanded: true))
                    .disabled(cleanedInput.count < 2)
                } else if let pending = state.pendingChallenge {
                    let words = pending.words.map(\.word).joined(separator: ", ")
                    VStack(alignment: .leading, spacing: 10) {
                        Text("\(name(pending.playedBy)) played \(words)")
                            .font(.system(size: 18, weight: .bold, design: .serif))
                            .foregroundStyle(Room.ink)
                        Text("Challenge checks the played word directly against the table dictionary.")
                            .font(.subheadline)
                            .foregroundStyle(Room.muted)

                        if state.legal.canChallenge {
                            Button("Challenge & Check \(words)") {
                                HouseHaptics.medium()
                                onAction(["action": "challenge"])
                                dismiss()
                            }
                            .buttonStyle(RoomButton(expanded: true))
                        }
                    }
                }

                if let check = state.lastDictionaryCheck {
                    RoomLine()
                    HStack(spacing: 8) {
                        Text(check.word.uppercased())
                            .font(.system(size: 20, weight: .bold, design: .serif))
                            .foregroundStyle(Room.ink)
                        Text("·")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(Room.muted)
                        Text(check.valid ? "Valid" : "Not in dictionary")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(check.valid ? Room.accent : Room.warning)
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 4)
                }
            }
            .padding(.top, 20)
        }
    }
}
