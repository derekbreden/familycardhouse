import SwiftUI
import FCHMobileCore

/// Phase 2 Sunday Parlor Arc — Tiles (15×15 Crossword Board).
/// Full-bleed radial baize, symmetric 4:3 Opponent & Self chairs wearing the ONE exclusive
/// `#F4B942` Turn Beacon, crisp 15×15 tabletop board, single-row sculpted walnut rack with
/// `Shuffle` & `Recall`, clean smooth 0-pt blank tiles (burgundy ink on board), ZERO live
/// validity checking, and shared table dictionary lookup.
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
    @State private var showPassConfirm = false
    @State private var showLookupSheet = false
    @State private var showScoreSheet = false
    @State private var showBoardAfterFinish = false
    @State private var lookupWordInput: String = ""

    private var opponents: [String] {
        state.seats.filter { $0 != seatID }
    }

    private var isMyTurn: Bool {
        snapshot.activeSeats.contains(seatID)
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

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            VStack(spacing: 0) {
                floatingStatusBar(profile: profile)

                if let pending = state.pendingChallenge {
                    pendingChallengeBar(pending, profile: profile)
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
                } else if profile.isLandscape {
                    landscapeLayout(size: geo.size, profile: profile)
                } else {
                    portraitLayout(size: geo.size, profile: profile)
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
                    title: "Tiles Score Pad",
                    subtitle: "Word Tally",
                    columns: built.columns,
                    rows: built.rows,
                    emptyPrompt: "Each word and running total will appear here as you play.",
                    compact: profile.isCompact,
                    showSpareLines: !snapshot.finished,
                    marginColumnWidth: 36
                )
            }
        }
        .onChange(of: state.moveNumber) { _, _ in
            clearDraft()
        }
        .onChange(of: state.currentTurn) { _, _ in
            clearDraft()
        }
        .onChange(of: state.challengeHistory.count) { _, _ in
            clearDraft()
        }
        .onChange(of: snapshot.phase) { _, _ in
            clearDraft()
            syncMenuExtras()
        }
        .onChange(of: snapshot.finished) { _, finished in
            if finished {
                showScoreSheet = false
            }
            syncMenuExtras()
        }
        .onChange(of: state.legal.canLookupWord) { _, _ in
            syncMenuExtras()
        }
        .onChange(of: state.pendingChallenge != nil) { _, _ in
            syncMenuExtras()
        }
        .onChange(of: state.myRack.map(\.id)) { _, newIDs in
            syncRackOrder(newIDs)
            clearDraft()
        }
        .onAppear {
            syncRackOrder(state.myRack.map(\.id))
            syncMenuExtras()
        }
        .onDisappear {
            menuExtras?.items.removeAll { $0.id == "tiles_lookup_word" }
        }
        .confirmationDialog("Pass Your Turn?", isPresented: $showPassConfirm, titleVisibility: .visible) {
            Button("Pass Turn", role: .destructive) {
                staged.removeAll()
                onAction(["action": "pass"])
            }
            Button("Keep Playing", role: .cancel) {}
        } message: {
            Text("You won't score points this turn, and play moves to the next player.")
        }
        .sheet(isPresented: $showLookupSheet) {
            dictionaryLookupSheet
        }
        .sheet(isPresented: Binding(
            get: { pendingBlankTarget != nil },
            set: { if !$0 { pendingBlankTarget = nil } }
        )) {
            blankLetterPickerSheet
        }
    }

    private func syncMenuExtras() {
        guard let menuExtras else { return }
        if state.legal.canLookupWord || state.pendingChallenge != nil {
            menuExtras.items = [
                TableMenuExtraItem(
                    id: "tiles_lookup_word",
                    icon: "book.closed.fill",
                    title: "Check a Word",
                    subtitle: "Look up a word in the table dictionary",
                    isDestructive: false,
                    action: { showLookupSheet = true }
                )
            ]
        } else {
            menuExtras.items.removeAll { $0.id == "tiles_lookup_word" }
        }
    }

    // MARK: - Quiet Top Floating Bar (Borderless Tile Bag Count Only — Peeking Score Sheet Owns Right Edge!)

    private func floatingStatusBar(profile: TableLayoutProfile) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "bag.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(HousePalette.textSecondary)
                Text("\(state.bagCount) left")
                    .font(.system(size: profile.isCompact ? 12 : 13.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(HousePalette.textPrimary)
            }
            .padding(.leading, 2)

            Spacer(minLength: 6)
        }
        .padding(.horizontal, profile.isWide ? 18 : 12)
        .padding(.top, 2)
        .padding(.bottom, 4)
    }

    // MARK: - Responsive Board + Chairs + Single-Row Walnut Rack

    private func landscapeLayout(size: CGSize, profile: TableLayoutProfile) -> some View {
        let boardSide = min(size.height - 178, size.width * 0.56)

        return VStack(spacing: 8) {
            HStack(alignment: .center, spacing: 20) {
                // Left Opponent Column
                VStack(spacing: 16) {
                    ForEach(opponents, id: \.self) { opp in
                        opponentPod(opp, direction: .trailing, compact: false)
                    }
                }
                .frame(width: 120)

                Spacer(minLength: 6)

                crosswordBoard(side: max(280, boardSide))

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

                    rackActionButtons(compact: false, vertical: true)
                }
                .frame(width: 154)
            }
            .padding(.horizontal, 20)
            .frame(maxHeight: .infinity)

            walnutRackRow(compact: false)
                .padding(.bottom, 10)
        }
    }

    private func portraitLayout(size: CGSize, profile: TableLayoutProfile) -> some View {
        let boardSide = min(size.width - (profile.isCompact ? 16 : 56), size.height * (profile.isCompact ? 0.50 : 0.56))

        return VStack(spacing: profile.isCompact ? 6 : 10) {
            // Top Opponent Chairs
            HStack(spacing: profile.isCompact ? 16 : 32) {
                Spacer(minLength: 4)
                ForEach(opponents, id: \.self) { opp in
                    opponentPod(opp, direction: .down, compact: profile.isCompact)
                }
                Spacer(minLength: 4)
            }

            crosswordBoard(side: max(250, boardSide))

            Spacer(minLength: 2)

            // Bottom Self-Chair + Action Bar + Single-Row Walnut Tile Rack
            VStack(spacing: profile.isCompact ? 6 : 10) {
                HStack(alignment: .center, spacing: 10) {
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
                .padding(.horizontal, profile.isWide ? 24 : 12)

                walnutRackRow(compact: profile.isCompact)
            }
            .padding(.bottom, profile.isCompact ? 8 : 14)
        }
    }

    private func opponentPod(_ opp: String, direction: BeaconLightDirection, compact: Bool) -> some View {
        let active = snapshot.activeSeats.count == 1 && snapshot.activeSeats.contains(opp)
        return TableSeatPod(
            name: tableSeats.displayName(opp, selfSeatID: seatID),
            videoState: presence.videoState(for: opp, isActiveTurn: active),
            seatID: opp,
            isSelf: false,
            stat: "\(snapshot.scores[opp] ?? 0) pts · \(state.rackCounts[opp] ?? 7) tiles",
            isActiveTurn: active,
            turnLabel: state.pendingChallenge == nil ? "PLAYING" : "REVIEW",
            beaconDirection: direction,
            compact: compact
        )
    }

    // MARK: - 15×15 Crossword Board (ZERO Live Validity Checking!)

    private func crosswordBoard(side: CGFloat) -> some View {
        let cellSide = (side - 18) / 15.0
        let stagedByCoord = Dictionary(uniqueKeysWithValues: staged.map { ("\($0.row)_\($0.col)", $0) })

        return VStack(spacing: 1) {
            ForEach(0..<15, id: \.self) { row in
                HStack(spacing: 1) {
                    ForEach(0..<15, id: \.self) { col in
                        let cell = (row < state.board.count && col < state.board[row].count) ? state.board[row][col] : nil
                        let draft = stagedByCoord["\(row)_\(col)"]
                        boardCellView(cell: cell, draft: draft, row: row, col: col, size: cellSide)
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
        .shadow(color: Color.black.opacity(0.42), radius: 8, y: 4)
    }

    private func boardCellView(
        cell: TilesBoardCellWire?,
        draft: StagedPlacement?,
        row: Int,
        col: Int,
        size: CGFloat
    ) -> some View {
        let bonus = cell?.bonus ?? .none
        return Button {
            handleBoardCellTap(row: row, col: col, occupied: cell?.tile != nil, draft: draft)
        } label: {
            ZStack {
                if let placed = cell?.tile {
                    let isLastMove = state.moveNumber > 0 && placed.moveNumber == state.moveNumber
                    // Committed wood tile (blanks show carved burgundy ink so everyone spots the wildcard)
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
                } else {
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(bonusBackground(bonus))
                    if !bonus.badgeLabel.isEmpty {
                        Text(bonus.badgeLabel)
                            .font(.system(size: max(6.5, size * 0.34), weight: .heavy))
                            .foregroundStyle(bonusForeground(bonus))
                    }
                }
            }
            .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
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
            if isStaged { return HousePalette.selectedChipInk.opacity(0.88) }
            if isLastMove { return HousePalette.cardLiftRim }
            return HousePalette.dealerDiscBorder
        }()
        return ZStack {
            RoundedRectangle(cornerRadius: tileRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: isStaged
                            ? [HousePalette.cardIvory, HousePalette.cardIvoryBottom]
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
                            .font(.system(size: max(4.8, size * 0.21), weight: .heavy))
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
                .font(.system(size: max(10, size * 0.56), weight: .black, design: .rounded))
                .foregroundStyle(isBlank ? HousePalette.cardCrimson : HousePalette.parchmentInk)
                .offset(x: -size * 0.03, y: underBonus != .none ? size * 0.03 : -size * 0.03)

            if !isBlank && points > 0 {
                VStack {
                    Spacer(minLength: 0)
                    HStack {
                        Spacer(minLength: 0)
                        Text("\(points)")
                            .font(.system(size: max(5.5, size * 0.25), weight: .bold).monospacedDigit())
                            .foregroundStyle(HousePalette.parchmentInk.opacity(0.78))
                            .padding(.trailing, max(1, size * 0.07))
                            .padding(.bottom, max(0.5, size * 0.04))
                    }
                }
            }

            RoundedRectangle(cornerRadius: tileRadius, style: .continuous)
                .strokeBorder(
                    strokeColor,
                    style: isStaged
                        ? StrokeStyle(lineWidth: 1.5, dash: [3, 2])
                        : StrokeStyle(lineWidth: isLastMove ? 1.8 : 0.75)
                )
            if isStaged {
                Capsule().fill(HousePalette.walnutDark.opacity(0.75))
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
        default: return HousePalette.parchmentInk.opacity(0.78)
        }
    }

    // MARK: - Single-Row Sculpted Walnut Tile Rack (Smooth 0-pt Blanks + Shuffle + Recall!)

    private func walnutRackRow(compact: Bool) -> some View {
        let tileSide: CGFloat = compact ? 42 : 52

        return HStack(spacing: compact ? 6 : 10) {
            Button {
                HouseHaptics.light()
                shuffleRack()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: compact ? 13 : 15, weight: .bold))
                    .foregroundStyle(HousePalette.parchmentChip)
                    .frame(width: compact ? 32 : 38, height: tileSide)
                    .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Shuffle rack")

            // Sculpted single-row walnut groove holding up to 7 tiles
            HStack(spacing: compact ? 5 : 7) {
                ForEach(orderedVisibleRack) { tile in
                    let isSelected = exchangeMode
                        ? exchangeTileIDs.contains(tile.id)
                        : selectedRackTileID == tile.id
                    Button {
                        HouseHaptics.selection()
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
                        // Clean smooth blank 0-pt tile on rack (no "?" clutter!)
                        ZStack {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [HousePalette.cardIvory, HousePalette.parchmentChip],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                            if let letter = tile.letter {
                                Text(letter.uppercased())
                                    .font(.system(size: compact ? 22 : 27, weight: .black, design: .rounded))
                                    .foregroundStyle(HousePalette.parchmentInk)
                                    .offset(x: -2, y: -2)
                                VStack {
                                    Spacer(minLength: 0)
                                    HStack {
                                        Spacer(minLength: 0)
                                        Text("\(tile.points)")
                                            .font(.system(size: compact ? 9 : 10.5, weight: .bold).monospacedDigit())
                                            .foregroundStyle(HousePalette.parchmentInk.opacity(0.76))
                                            .padding(.trailing, 4)
                                            .padding(.bottom, 2)
                                    }
                                }
                            }
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(
                                    isSelected ? HousePalette.cardLiftRim : HousePalette.dealerDiscBorder,
                                    lineWidth: isSelected ? 2.4 : 1
                                )
                        }
                        .frame(width: tileSide, height: tileSide)
                        .shadow(color: Color.black.opacity(0.35), radius: 3, y: 2)
                        .offset(y: isSelected ? -8 : 0)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, compact ? 10 : 14)
            .padding(.vertical, compact ? 7 : 9)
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

            if !staged.isEmpty {
                Button {
                    HouseHaptics.light()
                    staged.removeAll()
                } label: {
                    Image(systemName: "arrow.uturn.down")
                        .font(.system(size: compact ? 13 : 15, weight: .bold))
                        .foregroundStyle(HousePalette.parchmentChip)
                        .frame(width: compact ? 32 : 38, height: tileSide)
                        .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Recall tiles")
            }
        }
        .padding(.horizontal, 10)
    }

    @ViewBuilder
    private func rackActionButtons(compact: Bool, vertical: Bool) -> some View {
        let content = Group {
            if exchangeMode {
                Button("Swap \(exchangeTileIDs.count)") {
                    HouseHaptics.medium()
                    let ids = Array(exchangeTileIDs)
                    onAction(["action": "exchange", "tile_ids": .array(ids.map { .from($0) })])
                    exchangeMode = false
                    exchangeTileIDs.removeAll()
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: compact))
                .disabled(exchangeTileIDs.isEmpty)

                Button("Cancel") {
                    exchangeMode = false
                    exchangeTileIDs.removeAll()
                }
                .buttonStyle(FeltRaisedButtonStyle())
            } else {
                Button("Play Word") {
                    submitStagedWord()
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: compact))
                .disabled(!state.legal.canPlayTiles || staged.isEmpty)

                if state.legal.canExchange && staged.isEmpty {
                    Button("Swap") {
                        HouseHaptics.light()
                        exchangeMode = true
                        exchangeTileIDs.removeAll()
                    }
                    .buttonStyle(FeltRaisedButtonStyle())
                }

                if state.legal.canPass {
                    Button("Pass") {
                        HouseHaptics.light()
                        showPassConfirm = true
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

    private func lastChallengeLookupBar(_ lookup: TilesChallengeLookupWire, profile: TableLayoutProfile) -> some View {
        let isValidPlay = lookup.outcome == "valid_play"
        let who = tableSeats.displayName(lookup.playedBy, selfSeatID: seatID)
        let verdict = isValidPlay
            ? "+\(lookup.totalPoints) pts"
            : "Returned to rack · turn passed"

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
                        .foregroundStyle(wordItem.valid ? HousePalette.liveEmerald : HousePalette.alertCoral)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(
                            (wordItem.valid ? HousePalette.liveEmerald : HousePalette.alertCoral).opacity(0.14),
                            in: Capsule()
                        )
                    }
                }
            }

            Text(verdict)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(isValidPlay ? HousePalette.textSecondary : HousePalette.alertCoral)
                .lineLimit(1)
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
        let summary = VStack(alignment: .leading, spacing: 1) {
            Text("\(tableSeats.displayName(pending.playedBy, selfSeatID: seatID)) played \(wordList) (+\(pending.totalPoints))")
                .font(.caption.weight(.bold))
                .foregroundStyle(HousePalette.textPrimary)
            Text("Free challenges — accept or check the word")
                .font(.caption2)
                .foregroundStyle(HousePalette.textSecondary)
        }
        let actions = HStack(spacing: 7) {
            Button("Check Word") {
                HouseHaptics.light()
                showLookupSheet = true
            }
            .buttonStyle(FeltRaisedButtonStyle())

            if state.legal.canChallenge {
                Button("Challenge") {
                    HouseHaptics.warning()
                    onAction(["action": "challenge"])
                }
                .buttonStyle(FeltRaisedButtonStyle())
            }
            if state.legal.canAccept {
                Button("Accept") {
                    HouseHaptics.medium()
                    onAction(["action": "accept"])
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: true))
            }
        }

        return Group {
            if profile.isCompact {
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
            staged.removeAll(where: { $0.tile.id == draft.tile.id })
            selectedRackTileID = draft.tile.id
            return
        }
        guard !occupied, state.legal.canPlayTiles, !exchangeMode else { return }
        guard let selectedID = selectedRackTileID,
              let tile = state.myRack.first(where: { $0.id == selectedID })
        else { return }

        if tile.isBlank {
            pendingBlankTarget = (tile: tile, row: row, col: col)
        } else {
            HouseHaptics.light()
            staged.append(StagedPlacement(tile: tile, row: row, col: col, assignedLetter: tile.letter ?? "A"))
            selectedRackTileID = nil
        }
    }

    private func submitStagedWord() {
        guard !staged.isEmpty else { return }
        HouseHaptics.medium()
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
        // Keep staged tiles in place until the engine advances moveNumber / turn / rack
        // so geometry errors never wipe a laid-out word.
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
        showPassConfirm = false
    }

    private func shuffleRack() {
        var visible = orderedVisibleRack.map(\.id)
        visible.shuffle()
        let hidden = rackOrder.filter { !visible.contains($0) }
        rackOrder = visible + hidden
    }

    private var blankLetterPickerSheet: some View {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init)
        let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: 6)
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
                            .font(.title3.weight(.bold))
                            .foregroundStyle(HousePalette.cardCrimson)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(HousePalette.cardIvory, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(Room.rule, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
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
                    title: "Tiles Score Pad",
                    subtitle: "Word Tally",
                    columns: built.columns,
                    rows: built.rows,
                    emptyPrompt: "No words played.",
                    compact: profile.isCompact,
                    showSpareLines: false,
                    marginColumnWidth: 36
                )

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

    private func submitDictionaryLookup() {
        let cleaned = lookupWordInput.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard cleaned.count >= 2 else { return }
        HouseHaptics.light()
        onAction(["action": "lookup_word", "word": .string(cleaned)])
        lookupWordInput = ""
    }

    private var dictionaryLookupSheet: some View {
        let cleanedInput = lookupWordInput.trimmingCharacters(in: .whitespacesAndNewlines)
        return RoomSheet(title: "Check a Word", action: "Done", onFinish: { showLookupSheet = false }) {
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
                        Text("\(tableSeats.displayName(pending.playedBy, selfSeatID: seatID)) played \(words)")
                            .font(.system(size: 18, weight: .bold, design: .serif))
                            .foregroundStyle(Room.ink)
                        Text("Challenge checks the played word directly against the table dictionary.")
                            .font(.subheadline)
                            .foregroundStyle(Room.muted)

                        if state.legal.canChallenge {
                            Button("Challenge & Check \(words)") {
                                HouseHaptics.medium()
                                onAction(["action": "challenge"])
                                showLookupSheet = false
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
