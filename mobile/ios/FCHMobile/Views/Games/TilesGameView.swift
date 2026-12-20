import SwiftUI
import FCHMobileCore

/// 100%-native SwiftUI 15×15 Tiles (crossword) table for Family Card House.
/// Features an interactive pinch-zoomable & pannable bonus board, tactile wooden 7-tile rack,
/// blank-tile A–Z letter picker, shared dictionary lookup sheet, and free challenge banner.
struct TilesGameView: View {
    let snapshot: SeatViewSnapshot
    let state: TilesSeatState
    let seatID: String
    let isSolo: Bool
    let prefs: PersonalPrefs
    let onAction: (JSONValue) -> Void

    private struct StagedTilePlacement: Equatable, Identifiable, Sendable {
        let tileID: UInt32
        let row: Int
        let col: Int
        let assignedLetter: String
        let points: Int
        let isBlank: Bool

        var id: UInt32 { tileID }
    }

    private struct BlankPickerTarget: Identifiable, Equatable, Sendable {
        let id = UUID()
        let tile: TilesRackTileWire
        let row: Int
        let col: Int
    }

    @State private var stagedPlacements: [StagedTilePlacement] = []
    @State private var selectedRackTileID: UInt32? = nil
    @State private var isExchangeMode: Bool = false
    @State private var selectedExchangeIDs: Set<UInt32> = []
    @State private var blankPickerTarget: BlankPickerTarget? = nil

    @State private var showLookupSheet: Bool = false
    @State private var lookupInput: String = ""

    // Pinch-zoom & pan state for comfortable tapping on 393pt iPhone and 834pt iPad
    @State private var zoomScale: CGFloat = 1.0
    @State private var gestureMagnification: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var dragTranslation: CGSize = .zero

    // MARK: - Derived Helpers

    private var isMyTurn: Bool {
        !snapshot.finished && state.currentTurn == seatID && state.legal.canPlayTiles
    }

    private var stagedByCoord: [Int: StagedTilePlacement] {
        var map: [Int: StagedTilePlacement] = [:]
        map.reserveCapacity(stagedPlacements.count)
        for p in stagedPlacements {
            map[p.row * 15 + p.col] = p
        }
        return map
    }

    private var stagedTileIDs: Set<UInt32> {
        Set(stagedPlacements.map(\.tileID))
    }

    private var availableRackTiles: [TilesRackTileWire] {
        state.myRack.filter { !stagedTileIDs.contains($0.id) }
    }

    private var isBoardEmpty: Bool {
        for row in state.board {
            for cell in row {
                if cell.tile != nil { return false }
            }
        }
        return true
    }

    private var effectiveZoom: CGFloat {
        min(2.6, max(1.0, zoomScale * gestureMagnification))
    }

    private var isZoomedIn: Bool {
        zoomScale > 1.05
    }

    private func displayName(for seat: String) -> String {
        seat == seatID ? "You" : seat
    }

    // MARK: - Root Body

    var body: some View {
        GeometryReader { geo in
            let isWide = geo.size.width >= 600
            VStack(spacing: isWide ? 10 : 7) {
                topScoreAndUtilityStrip(isWide: isWide)

                if let pending = state.pendingChallenge,
                   state.legal.canAccept || state.legal.canChallenge
                {
                    pendingChallengeBanner(pending)
                }

                if let check = state.lastDictionaryCheck {
                    dictionaryCheckBanner(check)
                } else if let lookup = state.lastChallengeLookup,
                          state.pendingChallenge == nil,
                          !snapshot.finished
                {
                    lastPlayLookupBanner(lookup)
                }

                // Center Interactive 15×15 Bonus Board
                boardStage(isWide: isWide)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Bottom Wooden Rack + Actions (or Finished Endgame Summary)
                if snapshot.finished || snapshot.phase == "finished" {
                    endgameSummaryCard(isWide: isWide)
                } else {
                    bottomRackAndActionPanel(isWide: isWide)
                }
            }
            .padding(.horizontal, isWide ? 20 : 10)
            .padding(.top, 2)
            .padding(.bottom, isWide ? 20 : 18)
            .frame(maxWidth: isWide ? 780 : .infinity, maxHeight: .infinity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: state.moveNumber) { _, _ in
            stagedPlacements = []
            selectedRackTileID = nil
            isExchangeMode = false
            selectedExchangeIDs = []
        }
        .onChange(of: state.myRack) { _, newRack in
            let rackIDs = Set(newRack.map(\.id))
            stagedPlacements.removeAll { !rackIDs.contains($0.tileID) }
            if let sel = selectedRackTileID, !rackIDs.contains(sel) {
                selectedRackTileID = nil
            }
            selectedExchangeIDs = selectedExchangeIDs.intersection(rackIDs)
        }
        .sheet(item: $blankPickerTarget) { target in
            blankLetterPickerSheet(target: target)
                .preferredColorScheme(.dark)
                .tint(HousePalette.brass)
        }
        .sheet(isPresented: $showLookupSheet) {
            wordLookupSheet
                .preferredColorScheme(.dark)
                .tint(HousePalette.brass)
        }
    }

    // MARK: - Top Compact Score & Utility Strip

    private func topScoreAndUtilityStrip(isWide: Bool) -> some View {
        VStack(spacing: 6) {
            // Row 1: Scores + Bag Count
            HStack(spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(state.seats, id: \.self) { seat in
                            let score = snapshot.scores[seat] ?? 0
                            let isTurn = (!snapshot.finished && state.currentTurn == seat)
                            let isMe = (seat == seatID)

                            HStack(spacing: 5) {
                                Circle()
                                    .fill(isTurn ? HousePalette.brass : HousePalette.textMuted.opacity(0.35))
                                    .frame(width: 7, height: 7)

                                if isSolo && !isMe {
                                    Image(systemName: "cpu")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(HousePalette.textMuted)
                                }

                                Text(displayName(for: seat))
                                    .font(.system(size: isWide ? 14 : 12.5, weight: .semibold))
                                    .foregroundStyle(isMe ? HousePalette.textPrimary : HousePalette.textSecondary)
                                    .lineLimit(1)

                                Text("\(score)")
                                    .font(.system(size: isWide ? 16 : 14.5, weight: .bold, design: .serif).monospacedDigit())
                                    .foregroundStyle(isTurn ? HousePalette.brass : HousePalette.textPrimary)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                Capsule().fill(isTurn ? HousePalette.raised.opacity(0.88) : HousePalette.well.opacity(0.76))
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    isTurn ? HousePalette.brass.opacity(0.65) : HousePalette.hairline,
                                    lineWidth: 1
                                )
                            )
                        }
                    }
                }

                // Bag count pill
                HStack(spacing: 4) {
                    Image(systemName: "bag.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(HousePalette.brass)
                    Text("\(state.bagCount) left in bag")
                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(HousePalette.textSecondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(HousePalette.well.opacity(0.80), in: Capsule())
                .overlay(Capsule().strokeBorder(HousePalette.hairline, lineWidth: 1))
            }

            // Row 2: Compact Controls (Turn status · Fit/2× Zoom · Look Up)
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: snapshot.finished ? "flag.checkered" : (isMyTurn ? "sparkles" : "clock"))
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(isMyTurn ? HousePalette.brass : HousePalette.textMuted)
                    Text(
                        snapshot.finished
                            ? "Game Complete"
                            : (isMyTurn ? "Your Turn" : "\(displayName(for: state.currentTurn ?? "Opponent"))’s Turn")
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isMyTurn ? HousePalette.brass : HousePalette.textSecondary)
                    .lineLimit(1)
                }

                Spacer(minLength: 4)

                // 1-Tap Fit / 2× Zoom Toggle
                Button {
                    HouseHaptics.light()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        if isZoomedIn {
                            zoomScale = 1.0
                            panOffset = .zero
                        } else {
                            zoomScale = 2.0
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: isZoomedIn ? "minus.magnifyingglass" : "plus.magnifyingglass")
                            .font(.system(size: 11, weight: .bold))
                        Text(isZoomedIn ? "Fit" : "2× Zoom")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(isZoomedIn ? HousePalette.brassInk : HousePalette.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        isZoomedIn ? HousePalette.brass : HousePalette.well.opacity(0.82),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule().strokeBorder(isZoomedIn ? Color.clear : HousePalette.hairlineStrong, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)

                // Shared Dictionary Look Up Pill
                Button {
                    HouseHaptics.light()
                    lookupInput = ""
                    showLookupSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11, weight: .bold))
                        Text("Look Up")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(state.legal.canLookupWord ? HousePalette.brass : HousePalette.disabledInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(HousePalette.well.opacity(0.82), in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(
                            state.legal.canLookupWord ? HousePalette.brass.opacity(0.42) : HousePalette.hairline,
                            lineWidth: 1
                        )
                    )
                }
                .buttonStyle(.plain)
                .disabled(!state.legal.canLookupWord)
            }
            .padding(.horizontal, 2)
        }
    }

    // MARK: - Contextual Banners (Dictionary Check, Auto-Lookup, Pending Challenge)

    private func dictionaryCheckBanner(_ check: TilesDictionaryCheckWire) -> some View {
        HStack(spacing: 7) {
            Image(systemName: check.valid ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(check.valid ? HousePalette.liveEmerald : HousePalette.alertCoral)

            Text("Dictionary: ‘\(check.word)’ — \(check.valid ? "Valid word" : "Not in dictionary")")
                .font(.caption.weight(.semibold))
                .foregroundStyle(HousePalette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.82)

            Spacer(minLength: 2)

            Text(displayName(for: check.requestedBy))
                .font(.caption2.weight(.medium))
                .foregroundStyle(HousePalette.textMuted)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(HousePalette.well.opacity(0.86))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    (check.valid ? HousePalette.liveEmerald : HousePalette.alertCoral).opacity(0.45),
                    lineWidth: 1
                )
        )
    }

    private func lastPlayLookupBanner(_ lookup: TilesChallengeLookupWire) -> some View {
        let invalid = lookup.outcome == "invalid_play_returned"
        let wordsSummary = lookup.words.map(\.word).joined(separator: ", ")
        let label: String = {
            if invalid {
                let bad = lookup.words.filter { !$0.valid }.map(\.word).joined(separator: ", ")
                return "\(displayName(for: lookup.playedBy))’s play returned — not in dictionary (\(bad.isEmpty ? wordsSummary : bad))"
            }
            let bingo = lookup.bingoBonus > 0 ? " · Bingo!" : ""
            return "\(displayName(for: lookup.playedBy)) played \(wordsSummary) (+\(lookup.totalPoints) pts\(bingo))"
        }()

        return HStack(spacing: 6) {
            Image(systemName: invalid ? "arrow.uturn.backward.circle.fill" : "checkmark.seal.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(invalid ? HousePalette.alertCoral : HousePalette.brass)
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(invalid ? HousePalette.textPrimary : HousePalette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.80)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(invalid ? HousePalette.backBurgundy.opacity(0.75) : HousePalette.well.opacity(0.70))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(invalid ? HousePalette.alertCoral.opacity(0.45) : HousePalette.hairline, lineWidth: 1)
        )
    }

    private func pendingChallengeBanner(_ pending: TilesPendingChallengeWire) -> some View {
        let wordsText = pending.words.map(\.word).joined(separator: ", ")
        let challengeTitle = state.rules.freeChallenges ? "Challenge (Free)" : "Challenge"

        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "questionmark.circle.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(HousePalette.brass)
                Text("\(displayName(for: pending.playedBy)) played \(wordsText) (+\(pending.totalPoints) pts)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HousePalette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                if state.legal.canChallenge {
                    Button {
                        HouseHaptics.warning()
                        onAction(["action": "challenge"])
                    } label: {
                        Text(challengeTitle)
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 40)
                    }
                    .buttonStyle(FeltRaisedButtonStyle())
                }

                if state.legal.canAccept {
                    Button {
                        HouseHaptics.success()
                        onAction(["action": "accept"])
                    } label: {
                        Text("Accept")
                    }
                    .buttonStyle(CompactBrassButtonStyle())
                }
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(HousePalette.well.opacity(0.92))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(HousePalette.brass.opacity(0.60), lineWidth: 1.2)
        )
    }

    // MARK: - Interactive Pinch-Zoomable & Pannable 15×15 Bonus Board

    private func boardStage(isWide: Bool) -> some View {
        GeometryReader { geo in
            let side = max(180, min(geo.size.width, geo.size.height))
            let frameInset: CGFloat = 5
            let innerSide = max(150, side - frameInset * 2)
            let cellSize = innerSide / 15.0
            let scale = effectiveZoom
            let maxPan = (innerSide * (scale - 1.0)) / 2.0
            let clampedOffset = CGSize(
                width: min(maxPan, max(-maxPan, panOffset.width + dragTranslation.width)),
                height: min(maxPan, max(-maxPan, panOffset.height + dragTranslation.height))
            )

            ZStack {
                // Carved walnut outer board surround
                RoundedRectangle(cornerRadius: isWide ? 14 : 11, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 58.0 / 255.0, green: 36.0 / 255.0, blue: 22.0 / 255.0),
                                Color(red: 36.0 / 255.0, green: 21.0 / 255.0, blue: 13.0 / 255.0),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: isWide ? 14 : 11, style: .continuous)
                            .strokeBorder(HousePalette.brass.opacity(0.40), lineWidth: 1.1)
                    )
                    .shadow(color: .black.opacity(0.45), radius: 8, y: 4)

                // Clipped 15×15 interactive grid
                boardGrid(cellSize: cellSize)
                    .frame(width: innerSide, height: innerSide)
                    .scaleEffect(scale)
                    .offset(clampedOffset)
                    .frame(width: innerSide, height: innerSide)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: isWide ? 9 : 7, style: .continuous))
                    .simultaneousGesture(
                        MagnificationGesture()
                            .onChanged { value in
                                gestureMagnification = value
                            }
                            .onEnded { value in
                                let target = min(2.6, max(1.0, zoomScale * value))
                                zoomScale = target
                                gestureMagnification = 1.0
                                if target <= 1.04 {
                                    withAnimation(.spring(response: 0.25, dampingFraction: 0.84)) {
                                        zoomScale = 1.0
                                        panOffset = .zero
                                    }
                                } else {
                                    let limit = (innerSide * (target - 1.0)) / 2.0
                                    panOffset = CGSize(
                                        width: min(limit, max(-limit, panOffset.width)),
                                        height: min(limit, max(-limit, panOffset.height))
                                    )
                                }
                            }
                    )
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 12)
                            .onChanged { value in
                                guard zoomScale > 1.04 else { return }
                                dragTranslation = value.translation
                            }
                            .onEnded { value in
                                guard zoomScale > 1.04 else {
                                    dragTranslation = .zero
                                    return
                                }
                                let limit = (innerSide * (zoomScale - 1.0)) / 2.0
                                panOffset = CGSize(
                                    width: min(limit, max(-limit, panOffset.width + value.translation.width)),
                                    height: min(limit, max(-limit, panOffset.height + value.translation.height))
                                )
                                dragTranslation = .zero
                            }
                    )
            }
            .frame(width: side, height: side)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }

    private func boardGrid(cellSize: CGFloat) -> some View {
        let stagedMap = stagedByCoord
        let hasSelectedTile = (selectedRackTileID != nil && isMyTurn && !isExchangeMode)
        let highlightCenterStar = isBoardEmpty && stagedMap[7 * 15 + 7] == nil && isMyTurn

        return VStack(spacing: 0) {
            ForEach(0..<15, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(0..<15, id: \.self) { c in
                        let cell: TilesBoardCellWire? = (r < state.board.count && c < state.board[r].count)
                            ? state.board[r][c]
                            : nil
                        let bonus = cell?.bonus ?? .none
                        let placed = cell?.tile
                        let staged = stagedMap[r * 15 + c]

                        TilesBoardSquareView(
                            bonus: bonus,
                            placedTile: placed,
                            stagedLetter: staged?.assignedLetter,
                            stagedPoints: staged?.points,
                            stagedIsBlank: staged?.isBlank ?? false,
                            isLatestMoveTile: (placed != nil && state.moveNumber > 0 && placed?.moveNumber == state.moveNumber),
                            isTargetReady: hasSelectedTile && placed == nil && staged == nil,
                            pulseStar: highlightCenterStar && r == 7 && c == 7,
                            cellSize: cellSize
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            handleBoardSquareTap(row: r, col: c, placed: placed, staged: staged)
                        }
                    }
                }
            }
        }
        .background(HousePalette.baizeEdge)
    }

    private func handleBoardSquareTap(
        row: Int,
        col: Int,
        placed: TilesPlacedTileWire?,
        staged: StagedTilePlacement?
    ) {
        // 1. Tapping a staged draft tile immediately recalls it to your rack!
        if let staged {
            HouseHaptics.light()
            stagedPlacements.removeAll { $0.tileID == staged.tileID }
            selectedRackTileID = staged.tileID
            return
        }

        // 2. Empty square + selected rack tile -> place it (or ask A-Z for blank)!
        guard placed == nil,
              isMyTurn,
              !isExchangeMode,
              let selID = selectedRackTileID,
              let tile = availableRackTiles.first(where: { $0.id == selID })
        else {
            return
        }

        if tile.isBlank {
            HouseHaptics.selection()
            blankPickerTarget = BlankPickerTarget(tile: tile, row: row, col: col)
        } else if let letter = tile.letter?.uppercased() {
            HouseHaptics.light()
            stagedPlacements.append(
                StagedTilePlacement(
                    tileID: tile.id,
                    row: row,
                    col: col,
                    assignedLetter: letter,
                    points: tile.points,
                    isBlank: false
                )
            )
            selectedRackTileID = nil
        }
    }

    // MARK: - Bottom Wooden 7-Tile Rack + Contextual Actions

    private func bottomRackAndActionPanel(isWide: Bool) -> some View {
        let cueText: String = {
            if isExchangeMode {
                return "Tap tiles below to swap with the bag (\(selectedExchangeIDs.count) selected)."
            }
            if !stagedPlacements.isEmpty {
                return "Tap Play Word to submit, or tap any glowing tile on the board to recall it."
            }
            if selectedRackTileID != nil {
                return isBoardEmpty
                    ? "Now tap an empty board square (opening word must cover ★)."
                    : "Now tap an empty board square to place your tile."
            }
            if isMyTurn {
                return isBoardEmpty
                    ? "Tap a tile, then a board square (start on ★ · all words must be valid)."
                    : "Tap a tile, then a board square · Every new word across or down must be valid."
            }
            if state.pendingChallenge != nil {
                return "Review the play above — Accept or Challenge."
            }
            return "Waiting for \(displayName(for: state.currentTurn ?? "opponent"))…"
        }()

        return VStack(spacing: isWide ? 10 : 7) {
            // Plain 1-line contextual cue
            Text(cueText)
                .font(.caption.weight(.medium))
                .foregroundStyle(
                    (selectedRackTileID != nil || !stagedPlacements.isEmpty || isExchangeMode)
                        ? HousePalette.brass
                        : HousePalette.textSecondary
                )
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .frame(maxWidth: .infinity)

            // Warm Walnut Wooden Rack Rail
            woodenRackRail(isWide: isWide)

            // Single Row of Clear Contextual Actions
            actionRow
        }
    }

    private func woodenRackRail(isWide: Bool) -> some View {
        let slotCount = max(state.rules.rackSize, state.myRack.count, 7)

        return GeometryReader { geo in
            let availW = max(200, geo.size.width - 20)
            let gap: CGFloat = isWide ? 8 : 5
            let maxTileW: CGFloat = isWide ? 56 : 47
            let tileW = min(maxTileW, (availW - gap * CGFloat(max(1, slotCount - 1))) / CGFloat(max(1, slotCount)))
            let tileH = tileW * 1.12

            ZStack(alignment: .bottom) {
                // Carved walnut rail shelf
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 76.0 / 255.0, green: 48.0 / 255.0, blue: 30.0 / 255.0),
                                Color(red: 46.0 / 255.0, green: 27.0 / 255.0, blue: 16.0 / 255.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(height: tileH * 0.72)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(HousePalette.brass.opacity(0.32), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.45), radius: 6, y: 3)

                // Rack tiles (unplaced tiles stay cleanly laid out)
                HStack(spacing: gap) {
                    ForEach(availableRackTiles) { tile in
                        let isSelectedForPlay = (!isExchangeMode && selectedRackTileID == tile.id)
                        let isSelectedForSwap = (isExchangeMode && selectedExchangeIDs.contains(tile.id))
                        let isLifted = isSelectedForPlay || isSelectedForSwap
                        let canTap = isExchangeMode || isMyTurn

                        Button {
                            handleRackTileTap(tile)
                        } label: {
                            TilesRackTileFace(
                                tile: tile,
                                width: tileW,
                                height: tileH,
                                isSelected: isLifted
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(!canTap)
                        .offset(y: isLifted ? -9 : 0)
                        .animation(.spring(response: 0.22, dampingFraction: 0.76), value: isLifted)
                    }

                    // Show soft empty wooden slot rests for staged tiles so the rack rail feels grounded
                    let missing = max(0, min(slotCount, state.myRack.count) - availableRackTiles.count)
                    ForEach(0..<missing, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(HousePalette.brass.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            .frame(width: tileW, height: tileH)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.black.opacity(0.16))
                            )
                    }
                }
                .padding(.bottom, 7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .frame(height: isWide ? 76 : 66)
    }

    private func handleRackTileTap(_ tile: TilesRackTileWire) {
        if isExchangeMode {
            HouseHaptics.selection()
            if selectedExchangeIDs.contains(tile.id) {
                selectedExchangeIDs.remove(tile.id)
            } else {
                selectedExchangeIDs.insert(tile.id)
            }
            return
        }
        guard isMyTurn else { return }
        HouseHaptics.selection()
        if selectedRackTileID == tile.id {
            selectedRackTileID = nil
        } else {
            selectedRackTileID = tile.id
        }
    }

    @ViewBuilder
    private var actionRow: some View {
        if isExchangeMode {
            HStack(spacing: 8) {
                Button {
                    HouseHaptics.light()
                    isExchangeMode = false
                    selectedExchangeIDs = []
                } label: {
                    Text("Cancel")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                }
                .buttonStyle(FeltRaisedButtonStyle())

                Button {
                    guard !selectedExchangeIDs.isEmpty else { return }
                    HouseHaptics.medium()
                    // Preserve rack order for deterministic payload
                    let ids = state.myRack.filter { selectedExchangeIDs.contains($0.id) }.map(\.id)
                    isExchangeMode = false
                    selectedExchangeIDs = []
                    onAction([
                        "action": "exchange",
                        "tile_ids": .array(ids.map { .from($0) }),
                    ])
                } label: {
                    Text("Swap \(selectedExchangeIDs.count) \(selectedExchangeIDs.count == 1 ? "Tile" : "Tiles")")
                }
                .buttonStyle(CompactBrassButtonStyle())
                .disabled(selectedExchangeIDs.isEmpty)
            }
        } else if !stagedPlacements.isEmpty {
            HStack(spacing: 8) {
                Button {
                    HouseHaptics.light()
                    stagedPlacements = []
                    selectedRackTileID = nil
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.uturn.backward")
                        Text("Recall")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 44)
                }
                .buttonStyle(FeltRaisedButtonStyle())

                Button {
                    submitStagedWord()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                        Text("Play Word")
                    }
                }
                .buttonStyle(CompactBrassButtonStyle())
                .disabled(!state.legal.canPlayTiles)
            }
        } else if state.legal.canExchange || state.legal.canPass {
            HStack(spacing: 8) {
                if state.legal.canExchange {
                    Button {
                        HouseHaptics.light()
                        selectedRackTileID = nil
                        selectedExchangeIDs = []
                        isExchangeMode = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                            Text("Swap (Ends Turn)")
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(FeltRaisedButtonStyle())
                }

                if state.legal.canPass {
                    Button {
                        HouseHaptics.medium()
                        onAction(["action": "pass"])
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "forward.end.fill")
                            Text("Pass Turn")
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(FeltRaisedButtonStyle())
                }
            }
        }
    }

    private func submitStagedWord() {
        guard !stagedPlacements.isEmpty, state.legal.canPlayTiles else { return }
        HouseHaptics.medium()
        let placementsJSON: [JSONValue] = stagedPlacements.map { p in
            var obj: [String: JSONValue] = [
                "tile_id": .from(p.tileID),
                "row": .from(p.row),
                "col": .from(p.col),
            ]
            if p.isBlank {
                obj["assigned_letter"] = .string(p.assignedLetter)
            }
            return .object(obj)
        }
        onAction([
            "action": "play_tiles",
            "placements": .array(placementsJSON),
        ])
    }

    // MARK: - Endgame Summary Card

    private func endgameSummaryCard(isWide: Bool) -> some View {
        let sortedSeats = state.seats.sorted {
            (snapshot.scores[$0] ?? 0) > (snapshot.scores[$1] ?? 0)
        }
        let topScore = sortedSeats.first.map { snapshot.scores[$0] ?? 0 } ?? 0
        let winners = sortedSeats.filter { (snapshot.scores[$0] ?? 0) == topScore }
        let winnerHeadline: String = {
            if winners.count > 1 {
                return "Tie Game!"
            }
            if winners.first == seatID {
                return "You Won!"
            }
            return "\(winners.first.map { displayName(for: $0) } ?? "Opponent") Won!"
        }()

        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: winners.contains(seatID) ? "trophy.fill" : "flag.checkered")
                    .font(.headline)
                    .foregroundStyle(HousePalette.brass)
                Text(winnerHeadline)
                    .font(.system(size: isWide ? 22 : 19, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)
                Spacer()
                Text("Final Scores")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(HousePalette.textMuted)
            }

            if !state.endgameAdjustments.isEmpty {
                VStack(spacing: 4) {
                    ForEach(state.endgameAdjustments, id: \.seat) { adj in
                        let finalScore = snapshot.scores[adj.seat] ?? 0
                        let deltaText = adj.scoreDelta >= 0 ? "+\(adj.scoreDelta)" : "\(adj.scoreDelta)"
                        HStack(spacing: 8) {
                            Text(displayName(for: adj.seat))
                                .font(.caption.weight(.bold))
                                .foregroundStyle(adj.seat == seatID ? HousePalette.brass : HousePalette.textPrimary)
                            Text("(\(adj.remainingPoints) left on rack · \(deltaText))")
                                .font(.caption2)
                                .foregroundStyle(HousePalette.textMuted)
                                .lineLimit(1)
                            Spacer()
                            Text("\(finalScore) pts")
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(HousePalette.textPrimary)
                        }
                    }
                }
            } else {
                Text(snapshot.summary)
                    .font(.caption)
                    .foregroundStyle(HousePalette.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(HousePalette.well.opacity(0.90))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(HousePalette.brass.opacity(0.55), lineWidth: 1.2)
        )
    }

    // MARK: - Native A–Z Blank Tile Letter Picker Sheet

    private func blankLetterPickerSheet(target: BlankPickerTarget) -> some View {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init)
        let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: 7)

        return NavigationStack {
            ZStack {
                FeltBackgroundView()
                VStack(spacing: 16) {
                    VStack(spacing: 4) {
                        Text("Assign Blank Tile")
                            .font(.system(size: 24, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)
                        Text("Pick any letter A–Z. Blank tiles score 0 points and appear in brass ink.")
                            .font(.subheadline)
                            .foregroundStyle(HousePalette.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 8)

                    LazyVGrid(columns: cols, spacing: 8) {
                        ForEach(letters, id: \.self) { letter in
                            Button {
                                HouseHaptics.medium()
                                stagedPlacements.append(
                                    StagedTilePlacement(
                                        tileID: target.tile.id,
                                        row: target.row,
                                        col: target.col,
                                        assignedLetter: letter,
                                        points: 0,
                                        isBlank: true
                                    )
                                )
                                selectedRackTileID = nil
                                blankPickerTarget = nil
                            } label: {
                                Text(letter)
                                    .font(.system(size: 20, weight: .bold, design: .serif))
                                    .foregroundStyle(Color(red: 152.0 / 255.0, green: 92.0 / 255.0, blue: 14.0 / 255.0))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 46)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(
                                                LinearGradient(
                                                    colors: [HousePalette.cardIvory, HousePalette.cardIvoryBottom],
                                                    startPoint: .top,
                                                    endPoint: .bottom
                                                )
                                            )
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(HousePalette.brass.opacity(0.75), lineWidth: 1.2)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Spacer()
                }
                .padding(18)
            }
            .navigationTitle("Blank Tile")
            #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        blankPickerTarget = nil
                    }
                    .foregroundStyle(HousePalette.brass)
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: - Shared Dictionary Word Lookup Sheet

    private var wordLookupSheet: some View {
        let cleaned = lookupInput
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
            .filter { $0.isASCII && $0.isLetter }
        let canSubmit = cleaned.count >= 2 && state.legal.canLookupWord

        return NavigationStack {
            ZStack {
                FeltBackgroundView()
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Shared Dictionary")
                            .font(.system(size: 24, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)
                        Text("Look up any word in the table’s \(state.dictionaryWordCount.formatted())-word list. Everyone at the table sees the check.")
                            .font(.subheadline)
                            .foregroundStyle(HousePalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    TextField("Enter word (e.g. QUARTZ)", text: $lookupInput)
                        .font(.system(size: 18, weight: .semibold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)
                        .autocorrectionDisabled(true)
                        #if os(iOS)
                        .textInputAutocapitalization(.characters)
                        #endif
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(HousePalette.well)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(HousePalette.brass.opacity(0.45), lineWidth: 1)
                        )
                        .onSubmit {
                            if canSubmit {
                                HouseHaptics.medium()
                                onAction(["action": "lookup_word", "word": .string(cleaned)])
                                showLookupSheet = false
                            }
                        }

                    if let latest = state.lastDictionaryCheck {
                        dictionaryCheckBanner(latest)
                    }

                    Button {
                        guard canSubmit else { return }
                        HouseHaptics.medium()
                        onAction(["action": "lookup_word", "word": .string(cleaned)])
                        showLookupSheet = false
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                            Text(cleaned.isEmpty ? "Check Word" : "Check ‘\(cleaned)’")
                        }
                    }
                    .buttonStyle(BrassPrimaryButtonStyle())
                    .disabled(!canSubmit)

                    Spacer()
                }
                .padding(20)
            }
            .navigationTitle("Look Up Word")
            #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        showLookupSheet = false
                    }
                    .foregroundStyle(HousePalette.brass)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Board Cell & Wooden Tile Subviews

private struct TilesBoardSquareView: View {
    let bonus: TilesBonusSquareWire
    let placedTile: TilesPlacedTileWire?
    let stagedLetter: String?
    let stagedPoints: Int?
    let stagedIsBlank: Bool
    let isLatestMoveTile: Bool
    let isTargetReady: Bool
    let pulseStar: Bool
    let cellSize: CGFloat

    private var emptyFill: Color {
        switch bonus {
        case .start:
            return Color(red: 176.0 / 255.0, green: 134.0 / 255.0, blue: 58.0 / 255.0)
        case .dl:
            return Color(red: 52.0 / 255.0, green: 112.0 / 255.0, blue: 146.0 / 255.0)
        case .tl:
            return Color(red: 33.0 / 255.0, green: 68.0 / 255.0, blue: 138.0 / 255.0)
        case .dw:
            return Color(red: 156.0 / 255.0, green: 72.0 / 255.0, blue: 86.0 / 255.0)
        case .tw:
            return Color(red: 162.0 / 255.0, green: 38.0 / 255.0, blue: 44.0 / 255.0)
        case .none:
            return Color(red: 12.0 / 255.0, green: 45.0 / 255.0, blue: 37.0 / 255.0)
        }
    }

    var body: some View {
        ZStack {
            Rectangle()
                .fill(emptyFill)

            if let stagedLetter {
                boardWoodTile(
                    letter: stagedLetter,
                    points: stagedPoints ?? 0,
                    isBlank: stagedIsBlank,
                    isStaged: true,
                    isLatest: false
                )
            } else if let placed = placedTile {
                boardWoodTile(
                    letter: placed.letter.uppercased(),
                    points: placed.points,
                    isBlank: placed.isBlank,
                    isStaged: false,
                    isLatest: isLatestMoveTile
                )
            } else {
                // Bonus label / Start star
                if bonus != .none {
                    Text(bonus.badgeLabel)
                        .font(.system(
                            size: bonus == .start ? max(10, cellSize * 0.56) : max(6.5, cellSize * 0.34),
                            weight: .bold
                        ))
                        .foregroundStyle(bonus == .start ? HousePalette.brassInk : HousePalette.textPrimary.opacity(0.92))
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                }

                if pulseStar {
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .strokeBorder(HousePalette.brass, lineWidth: 1.5)
                        .padding(0.8)
                } else if isTargetReady {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .strokeBorder(HousePalette.brass.opacity(0.24), lineWidth: 0.6)
                        .padding(0.5)
                }
            }
        }
        .frame(width: cellSize, height: cellSize)
        .overlay(
            Rectangle()
                .strokeBorder(Color.black.opacity(0.32), lineWidth: 0.5)
        )
    }

    private func boardWoodTile(
        letter: String,
        points: Int,
        isBlank: Bool,
        isStaged: Bool,
        isLatest: Bool
    ) -> some View {
        let radius = max(2, cellSize * 0.14)
        let letterColor: Color = isBlank
            ? Color(red: 156.0 / 255.0, green: 94.0 / 255.0, blue: 14.0 / 255.0)
            : HousePalette.cardInk

        return ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [HousePalette.cardIvory, HousePalette.cardIvoryBottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Text(letter)
                .font(.system(size: max(9, cellSize * 0.54), weight: .bold, design: .serif))
                .foregroundStyle(letterColor)
                .offset(x: isBlank ? 0 : -cellSize * 0.06, y: isBlank ? 0 : -cellSize * 0.04)

            if !isBlank {
                VStack {
                    Spacer(minLength: 0)
                    HStack {
                        Spacer(minLength: 0)
                        Text("\(points)")
                            .font(.system(size: max(5.2, cellSize * 0.24), weight: .bold).monospacedDigit())
                            .foregroundStyle(HousePalette.cardInk.opacity(0.76))
                            .padding(.trailing, max(1, cellSize * 0.07))
                            .padding(.bottom, max(0.5, cellSize * 0.04))
                    }
                }
            }

            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(
                    isStaged
                        ? HousePalette.brass
                        : (isLatest ? HousePalette.brass.opacity(0.78) : Color.black.opacity(0.26)),
                    lineWidth: isStaged ? 1.8 : (isLatest ? 1.2 : 0.6)
                )
        }
        .padding(max(0.6, cellSize * 0.04))
    }
}

private struct TilesRackTileFace: View {
    let tile: TilesRackTileWire
    let width: CGFloat
    let height: CGFloat
    let isSelected: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [HousePalette.cardIvory, HousePalette.cardIvoryBottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            if let letter = tile.letter?.uppercased() {
                Text(letter)
                    .font(.system(size: width * 0.52, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.cardInk)
                    .offset(x: -width * 0.06, y: -height * 0.04)

                VStack {
                    Spacer(minLength: 0)
                    HStack {
                        Spacer(minLength: 0)
                        Text("\(tile.points)")
                            .font(.system(size: max(9, width * 0.23), weight: .bold).monospacedDigit())
                            .foregroundStyle(HousePalette.cardInk.opacity(0.76))
                            .padding(.trailing, 4)
                            .padding(.bottom, 2.5)
                    }
                }
            } else {
                VStack(spacing: 1) {
                    Image(systemName: "star.fill")
                        .font(.system(size: width * 0.30, weight: .bold))
                        .foregroundStyle(Color(red: 158.0 / 255.0, green: 98.0 / 255.0, blue: 16.0 / 255.0))
                    Text("ANY")
                        .font(.system(size: max(7.5, width * 0.16), weight: .heavy))
                        .foregroundStyle(Color(red: 158.0 / 255.0, green: 98.0 / 255.0, blue: 16.0 / 255.0))
                }
            }

            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isSelected ? HousePalette.brass : Color.black.opacity(0.24),
                    lineWidth: isSelected ? 2.4 : 0.8
                )
        }
        .frame(width: width, height: height)
        .compositingGroup()
        .shadow(
            color: isSelected ? HousePalette.brass.opacity(0.45) : .black.opacity(0.38),
            radius: isSelected ? 7 : 2.5,
            y: isSelected ? 4 : 2
        )
    }
}

private struct CompactBrassButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline, design: .default, weight: .bold))
            .foregroundStyle(isEnabled ? HousePalette.brassInk : HousePalette.disabledInk)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 44)
            .padding(.horizontal, 14)
            .background(
                RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous)
                    .fill(isEnabled ? HousePalette.brass : HousePalette.disabledSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous)
                    .strokeBorder(
                        isEnabled ? Color.white.opacity(0.28) : HousePalette.hairlineStrong,
                        lineWidth: 1
                    )
            )
            .scaleEffect(configuration.isPressed && isEnabled ? 0.98 : 1.0)
            .opacity(configuration.isPressed && isEnabled ? 0.92 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.78), value: configuration.isPressed)
    }
}
