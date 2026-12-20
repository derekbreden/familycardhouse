import SwiftUI
import FCHMobileCore

/// 100%-native SwiftUI 15×15 Tiles (crossword) table for Family Card House.
/// Seats opponents around the board with small video presence frames, a two-column
/// iPad Landscape tabletop layout, interactive pinch-zoom & pan bonus grid, tactile
/// wooden 7-tile rack with shuffle, blank-tile A–Z picker, and shared word lookup.
struct TilesGameView: View {
    let snapshot: SeatViewSnapshot
    let state: TilesSeatState
    let seatID: String
    let isSolo: Bool
    var presence: TablePresenceContext = .solo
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
    @State private var rackOrder: [UInt32] = []
    @State private var isExchangeMode: Bool = false
    @State private var selectedExchangeIDs: Set<UInt32> = []
    @State private var blankPickerTarget: BlankPickerTarget? = nil

    @State private var showLookupSheet: Bool = false
    @State private var lookupInput: String = ""
    @State private var showPassConfirm: Bool = false

    // Pinch-zoom & pan state for comfortable tapping on 393pt iPhone and 834pt iPad
    @State private var zoomScale: CGFloat = 1.0
    @State private var gestureMagnification: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var dragTranslation: CGSize = .zero

    // MARK: - Derived Helpers

    private var isMyTurn: Bool {
        !snapshot.finished && state.currentTurn == seatID && state.legal.canPlayTiles
    }

    private var myScore: Int {
        snapshot.scores[seatID] ?? 0
    }

    private var opponentSeats: [String] {
        guard !state.seats.isEmpty else { return [] }
        if let idx = state.seats.firstIndex(of: seatID) {
            return (1..<state.seats.count).map { state.seats[(idx + $0) % state.seats.count] }
        }
        return state.seats.filter { $0 != seatID }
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

    private var orderedRackTiles: [TilesRackTileWire] {
        let byID = Dictionary(uniqueKeysWithValues: state.myRack.map { ($0.id, $0) })
        var result: [TilesRackTileWire] = []
        result.reserveCapacity(state.myRack.count)
        var seen: Set<UInt32> = []
        for id in rackOrder {
            if let tile = byID[id], seen.insert(id).inserted {
                result.append(tile)
            }
        }
        for tile in state.myRack where seen.insert(tile.id).inserted {
            result.append(tile)
        }
        return result
    }

    private var availableRackTiles: [TilesRackTileWire] {
        orderedRackTiles.filter { !stagedTileIDs.contains($0.id) }
    }

    private var isBoardEmpty: Bool {
        for row in state.board {
            for cell in row {
                if cell.tile != nil { return false }
            }
        }
        return true
    }

    private var isCenterStarUncovered: Bool {
        isBoardEmpty && stagedByCoord[7 * 15 + 7] == nil
    }

    private var effectiveZoom: CGFloat {
        min(2.6, max(1.0, zoomScale * gestureMagnification))
    }

    private var isZoomedIn: Bool {
        zoomScale > 1.05
    }

    private var isFinished: Bool {
        snapshot.finished || snapshot.phase == "finished"
    }

    private func displayName(for seat: String) -> String {
        seat == seatID ? "You" : seat
    }

    // MARK: - Root Body

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)

            Group {
                if profile.isLandscape {
                    landscapeTwoColumnLayout(profile: profile)
                } else {
                    portraitStackedLayout(profile: profile)
                }
            }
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
            rackOrder.removeAll { !rackIDs.contains($0) }
            for tile in newRack where !rackOrder.contains(tile.id) {
                rackOrder.append(tile.id)
            }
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
        .alert("Pass Your Turn?", isPresented: $showPassConfirm) {
            Button("Pass Turn", role: .destructive) {
                HouseHaptics.medium()
                stagedPlacements = []
                selectedRackTileID = nil
                onAction(["action": "pass"])
            }
            Button("Keep Playing", role: .cancel) {}
        } message: {
            Text("You won’t score points this turn, and play moves to the next player.")
        }
    }

    // MARK: - iPad Landscape Two-Column Tabletop Layout (1194×834)

    private func landscapeTwoColumnLayout(profile: TableLayoutProfile) -> some View {
        HStack(spacing: 16) {
            // Left/Center: Full-Height 15×15 Interactive Bonus Board Framed in Parlor Felt
            ZStack {
                TableFeltRim(cornerRadius: 28)
                boardStage(profile: profile)
                    .padding(10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Right Column (~332pt): Seated Opponents · Utility & Banners · Rack & Actions
            VStack(spacing: 12) {
                // Top: Seated Opponents + Compact You Score & Bag Count Pills
                VStack(spacing: 10) {
                    opponentSeatStrip(
                        compact: opponentSeats.count > 2,
                        horizontalCompact: opponentSeats.count > 2
                    )

                    HStack(spacing: 8) {
                        selfScorePill(compact: false)
                        bagCountPill(compact: false)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(HousePalette.well.opacity(0.66))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(HousePalette.hairline, lineWidth: 1)
                )

                // Middle: Utility Controls + Any Active Challenge / Dictionary Check Banner
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        zoomTogglePill(expand: true)
                        lookupWordPill(expand: true)
                    }

                    activeStatusBanners(profile: profile)
                }

                Spacer(minLength: 4)

                // Bottom: Tactile Wooden 7-Tile Rack + Cleanly Stacked Action Buttons
                if isFinished {
                    endgameSummaryCard(profile: profile)
                } else {
                    VStack(spacing: 10) {
                        rackStatusHeader(compact: false)
                        woodenRackRail(maxTileWidth: 44, height: 64, gap: 4)
                        landscapeStackedActions
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(HousePalette.well.opacity(0.62))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(HousePalette.hairline, lineWidth: 1)
                    )
                }
            }
            .frame(width: 332)
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 18)
        .padding(.top, 2)
        .padding(.bottom, 12)
        .frame(maxWidth: 1180, maxHeight: .infinity)
    }

    // MARK: - iPhone Portrait (393×852) & iPad Portrait (834×1194) Layout

    private func portraitStackedLayout(profile: TableLayoutProfile) -> some View {
        VStack(spacing: profile.isWide ? 10 : 7) {
            portraitTopBar(profile: profile)

            activeStatusBanners(profile: profile)

            // Center: Full-Width Crisp Square 15×15 Bonus Board hugged tightly by Parlor Felt Rim
            boardStage(profile: profile)
                .padding(profile.isWide ? 10 : 6)
                .background(TableFeltRim(cornerRadius: profile.isWide ? 24 : 16))
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Bottom: Wooden 7-Tile Rack + Clean Action Row (or Endgame Summary)
            if isFinished {
                endgameSummaryCard(profile: profile)
            } else {
                VStack(spacing: profile.isWide ? 9 : 6) {
                    rackStatusHeader(compact: profile.isCompact)
                    woodenRackRail(
                        maxTileWidth: profile.isWide ? 56 : 47,
                        height: profile.isWide ? 74 : 62,
                        gap: profile.isWide ? 8 : 5
                    )
                    portraitActionRow(profile: profile)
                }
            }
        }
        .padding(.horizontal, profile.isWide ? 20 : 8)
        .padding(.top, 2)
        .padding(.bottom, profile.isWide ? 18 : 12)
        .frame(maxWidth: profile.isWide ? 780 : .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func portraitTopBar(profile: TableLayoutProfile) -> some View {
        let splitRows = profile.isCompact && opponentSeats.count >= 3

        if splitRows {
            VStack(spacing: 6) {
                opponentSeatStrip(compact: true, horizontalCompact: true)

                HStack(spacing: 6) {
                    selfScorePill(compact: true)
                    bagCountPill(compact: true)
                    Spacer(minLength: 2)
                    zoomTogglePill(expand: false)
                    lookupWordPill(expand: false)
                }
            }
        } else {
            HStack(alignment: .center, spacing: profile.isWide ? 14 : 8) {
                opponentSeatStrip(
                    compact: profile.isCompact,
                    horizontalCompact: profile.isCompact && opponentSeats.count > 1
                )

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 6) {
                    HStack(spacing: 6) {
                        selfScorePill(compact: profile.isCompact)
                        bagCountPill(compact: profile.isCompact)
                    }
                    HStack(spacing: 6) {
                        zoomTogglePill(expand: false)
                        lookupWordPill(expand: false)
                    }
                }
            }
            .padding(.horizontal, 2)
        }
    }

    // MARK: - Seated Opponent Pods & Utility Pills

    private func opponentSeatStrip(compact: Bool, horizontalCompact: Bool) -> some View {
        HStack(spacing: compact ? 8 : 14) {
            ForEach(opponentSeats, id: \.self) { opp in
                let score = snapshot.scores[opp] ?? 0
                let isTurn = !isFinished && state.currentTurn == opp
                TableSeatPod(
                    name: displayName(for: opp),
                    videoState: presence.videoState(for: opp, isActiveTurn: isTurn),
                    seatID: opp,
                    stat: "\(score) pts",
                    isActiveTurn: isTurn,
                    compact: compact,
                    horizontalCompact: horizontalCompact
                )
            }
        }
    }

    private func selfScorePill(compact: Bool) -> some View {
        // Clean plain borderless score readout (zero overloaded dot, never looks like a button)
        Text("You: \(myScore)")
            .font(.system(size: compact ? 13 : 14, weight: .bold).monospacedDigit())
            .foregroundStyle(HousePalette.textPrimary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 4)
            .padding(.vertical, 3)
    }

    private func bagCountPill(compact: Bool) -> some View {
        // Clean plain borderless bag counter
        Text("\(state.bagCount) in bag")
            .font(.system(size: compact ? 12 : 13, weight: .semibold).monospacedDigit())
            .foregroundStyle(HousePalette.textSecondary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 4)
            .padding(.vertical, 3)
    }

    private func zoomTogglePill(expand: Bool) -> some View {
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
                Text(isZoomedIn ? "Reset Zoom" : "Zoom In")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isZoomedIn ? HousePalette.brassInk : HousePalette.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: expand ? .infinity : nil)
            .background(
                isZoomedIn ? HousePalette.brass : HousePalette.well.opacity(0.84),
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(isZoomedIn ? Color.clear : HousePalette.hairlineStrong, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func lookupWordPill(expand: Bool) -> some View {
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
                    .lineLimit(1)
            }
            .foregroundStyle(state.legal.canLookupWord ? HousePalette.brass : HousePalette.disabledInk)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: expand ? .infinity : nil)
            .background(HousePalette.well.opacity(0.84), in: Capsule())
            .overlay(
                Capsule().strokeBorder(
                    state.legal.canLookupWord ? HousePalette.brass.opacity(0.45) : HousePalette.hairline,
                    lineWidth: 1
                )
            )
        }
        .buttonStyle(.plain)
        .opacity(state.legal.canLookupWord ? 1.0 : 0.42)
        .disabled(!state.legal.canLookupWord)
    }

    // MARK: - Contextual Banners (Pending Challenge, Dictionary Check, Last Play)

    @ViewBuilder
    private func activeStatusBanners(profile: TableLayoutProfile) -> some View {
        if let pending = state.pendingChallenge,
           state.legal.canAccept || state.legal.canChallenge
        {
            pendingChallengeBanner(pending, profile: profile)
        }

        if let check = state.lastDictionaryCheck {
            dictionaryCheckBanner(check, bordered: false)
        } else if let lookup = state.lastChallengeLookup,
                  state.pendingChallenge == nil,
                  !isFinished
        {
            lastPlayLookupBanner(lookup)
        }
    }

    private func dictionaryCheckBanner(_ check: TilesDictionaryCheckWire, bordered: Bool = true) -> some View {
        HStack(spacing: 7) {
            Image(systemName: check.valid ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(check.valid ? HousePalette.liveEmerald : HousePalette.alertCoral)

            Text("‘\(check.word)’ — \(check.valid ? "Valid" : "Not in dictionary")")
                .font(.caption.weight(.semibold))
                .foregroundStyle(HousePalette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.82)

            Spacer(minLength: 2)

            Text(displayName(for: check.requestedBy))
                .font(.caption2.weight(.medium))
                .foregroundStyle(HousePalette.textMuted)
        }
        .padding(.horizontal, bordered ? 11 : 4)
        .padding(.vertical, bordered ? 6 : 2)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(bordered ? HousePalette.well.opacity(0.86) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    bordered
                        ? (check.valid ? HousePalette.liveEmerald : HousePalette.alertCoral).opacity(0.45)
                        : Color.clear,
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
                return "\(displayName(for: lookup.playedBy))’s play returned (\(bad.isEmpty ? wordsSummary : bad))"
            }
            let bingo = lookup.bingoBonus > 0 ? " · Bingo!" : ""
            return "\(displayName(for: lookup.playedBy)): \(wordsSummary) (+\(lookup.totalPoints)\(bingo))"
        }()

        // Clean borderless tabletop log typography (zero capsule, border, or badge icon)
        return Text(label)
            .font(.caption.weight(invalid ? .semibold : .medium))
            .foregroundStyle(invalid ? HousePalette.alertCoral : HousePalette.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.82)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
    }

    private func pendingChallengeBanner(
        _ pending: TilesPendingChallengeWire,
        profile: TableLayoutProfile
    ) -> some View {
        let wordsText = pending.words.map(\.word).joined(separator: ", ")
        let challengeTitle = state.rules.freeChallenges ? "Challenge (Free)" : "Challenge"
        let primaryWord = pending.words.first?.word ?? ""

        let challengeButton = Group {
            if state.legal.canChallenge {
                Button {
                    HouseHaptics.warning()
                    onAction(["action": "challenge"])
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "hand.raised.fill")
                            .font(.caption.weight(.bold))
                        Text(challengeTitle)
                            .font(profile.isCompact ? .caption.weight(.bold) : .subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 40)
                    .padding(.horizontal, 8)
                }
                .buttonStyle(TilesSecondaryButtonStyle())
            }
        }

        let lookupButton = Group {
            if state.legal.canLookupWord {
                Button {
                    HouseHaptics.light()
                    lookupInput = primaryWord
                    showLookupSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass")
                            .font(.caption.weight(.bold))
                        Text("Look Up")
                            .font(profile.isCompact ? .caption.weight(.bold) : .subheadline.weight(.semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(HousePalette.brass)
                    .frame(minWidth: profile.isCompact ? 76 : 88)
                    .frame(minHeight: 40)
                    .padding(.horizontal, 10)
                }
                .buttonStyle(TilesSecondaryButtonStyle())
                .accessibilityLabel(primaryWord.isEmpty ? "Look up word in shared dictionary" : "Look up \(primaryWord) in shared dictionary")
            }
        }

        let acceptButton = Group {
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

            if profile.isLandscape {
                VStack(spacing: 8) {
                    if state.legal.canChallenge || state.legal.canLookupWord {
                        HStack(spacing: 8) {
                            challengeButton
                            lookupButton
                        }
                    }
                    acceptButton
                }
            } else {
                HStack(spacing: 6) {
                    challengeButton
                    lookupButton
                    acceptButton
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

    private func boardStage(profile: TableLayoutProfile) -> some View {
        GeometryReader { geo in
            let side = max(180, min(geo.size.width, geo.size.height))
            let frameInset: CGFloat = profile.isWide ? 6 : 4.5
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
                RoundedRectangle(cornerRadius: profile.isWide ? 14 : 10, style: .continuous)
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
                        RoundedRectangle(cornerRadius: profile.isWide ? 14 : 10, style: .continuous)
                            .strokeBorder(HousePalette.brass.opacity(0.42), lineWidth: 1.1)
                    )
                    .shadow(color: .black.opacity(0.45), radius: 8, y: 4)

                // Clipped 15×15 interactive grid
                boardGrid(cellSize: cellSize)
                    .frame(width: innerSide, height: innerSide)
                    .scaleEffect(scale)
                    .offset(clampedOffset)
                    .frame(width: innerSide, height: innerSide)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: profile.isWide ? 9 : 6.5, style: .continuous))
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
        let highlightCenterStar = isCenterStarUncovered && isMyTurn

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
                        let isStarHighlight = highlightCenterStar && r == 7 && c == 7

                        TilesBoardSquareView(
                            bonus: bonus,
                            placedTile: placed,
                            stagedLetter: staged?.assignedLetter,
                            stagedPoints: staged?.points,
                            stagedIsBlank: staged?.isBlank ?? false,
                            isLatestMoveTile: (placed != nil && state.moveNumber > 0 && placed?.moveNumber == state.moveNumber),
                            isTargetReady: hasSelectedTile && placed == nil && staged == nil,
                            pulseStar: isStarHighlight,
                            cellSize: cellSize
                        )
                        .zIndex(isStarHighlight ? 2 : 0)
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
        // 1. Tapping a staged draft tile immediately recalls it to your rack
        if let staged {
            HouseHaptics.light()
            stagedPlacements.removeAll { $0.tileID == staged.tileID }
            selectedRackTileID = staged.tileID
            return
        }

        // 2. Empty square + selected rack tile -> place it (or open A-Z picker for blank)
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

    // MARK: - Quiet Rack Status Header & Tactile Wooden 7-Tile Rack

    @ViewBuilder
    private func rackStatusHeader(compact: Bool) -> some View {
        if isExchangeMode {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 10.5, weight: .bold))
                    Text("Pick tiles to trade · ends turn")
                        .font(.system(size: compact ? 11 : 12, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                }
                .foregroundStyle(HousePalette.brass)
                .padding(.horizontal, 10)
                .padding(.vertical, 3.5)
                .background(HousePalette.brassSoft, in: Capsule())
                .overlay(Capsule().strokeBorder(HousePalette.brass.opacity(0.45), lineWidth: 1))

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 2)
        } else {
            let turnTag: SeatCallout = isMyTurn
                ? .cue("Your Turn")
                : .subtle("\(displayName(for: state.currentTurn ?? "Opponent"))’s Turn")
            let showTileCue = selectedRackTileID != nil && isMyTurn
            let trailing: String? = {
                if showTileCue { return nil }
                if !stagedPlacements.isEmpty { return "\(stagedPlacements.count) staged" }
                return nil
            }()

            HStack(spacing: 8) {
                SelfSeatAnchorRow(
                    label: "You",
                    roleTag: turnTag,
                    trailingText: trailing,
                    compact: compact,
                    showSelfPreview: !presence.isSolo
                )

                // Quiet flat brass cue ONLY when a rack tile is actively lifted
                if showTileCue {
                    Text(isCenterStarUncovered ? "Place on ★" : "Tap a square")
                        .font(.system(size: compact ? 11 : 12, weight: .semibold))
                        .foregroundStyle(HousePalette.brass)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private func woodenRackRail(maxTileWidth: CGFloat, height: CGFloat, gap: CGFloat) -> some View {
        let slotCount = max(state.rules.rackSize, state.myRack.count, 7)

        return GeometryReader { geo in
            let availW = max(180, geo.size.width - 16)
            let tileW = min(maxTileWidth, (availW - gap * CGFloat(max(1, slotCount - 1))) / CGFloat(max(1, slotCount)))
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

                // Rack tiles (unplaced tiles stay cleanly laid out in user's order)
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

                    // Soft empty wooden slot rests for staged tiles so the rack rail feels grounded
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
                .padding(.bottom, 6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .frame(height: height)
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

    private func shuffleAvailableRack() {
        let availIDs = availableRackTiles.map(\.id)
        guard availIDs.count > 1 else { return }
        HouseHaptics.light()
        var shuffled = availIDs.shuffled()
        if shuffled == availIDs, shuffled.count > 1 {
            shuffled.swapAt(0, shuffled.count - 1)
        }
        let stagedIDs = orderedRackTiles.map(\.id).filter { stagedTileIDs.contains($0) }
        withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
            rackOrder = shuffled + stagedIDs
        }
    }

    // MARK: - Action Controls (Portrait Row & Landscape Stacked Deck)

    @ViewBuilder
    private func portraitActionRow(profile: TableLayoutProfile) -> some View {
        if isExchangeMode {
            exchangeActionRow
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
                    .frame(minWidth: profile.isWide ? 110 : 88)
                    .frame(minHeight: 44)
                    .padding(.horizontal, 10)
                }
                .buttonStyle(TilesSecondaryButtonStyle())

                Button {
                    shuffleAvailableRack()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "shuffle")
                        if profile.isWide {
                            Text("Shuffle")
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(minWidth: profile.isWide ? 104 : 46)
                    .frame(minHeight: 44)
                    .padding(.horizontal, profile.isWide ? 10 : 8)
                }
                .buttonStyle(TilesSecondaryButtonStyle())
                .disabled(availableRackTiles.count < 2)
                .accessibilityLabel("Shuffle rack")

                Button {
                    submitStagedWord()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                        Text("Play Word")
                    }
                }
                .buttonStyle(CompactBrassButtonStyle())
                .disabled(stagedPlacements.isEmpty || !state.legal.canPlayTiles)
            }
        } else {
            HStack(spacing: 8) {
                Button {
                    shuffleAvailableRack()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "shuffle")
                        Text("Shuffle")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 44)
                }
                .buttonStyle(TilesSecondaryButtonStyle())
                .disabled(availableRackTiles.count < 2)

                if state.legal.canExchange {
                    Button {
                        HouseHaptics.light()
                        selectedRackTileID = nil
                        selectedExchangeIDs = []
                        isExchangeMode = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                            Text("Swap")
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(TilesSecondaryButtonStyle())
                }

                if state.legal.canPass {
                    Button {
                        HouseHaptics.light()
                        showPassConfirm = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "forward.end.fill")
                            Text("Pass")
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(TilesSecondaryButtonStyle())
                }
            }
        }
    }

    @ViewBuilder
    private var landscapeStackedActions: some View {
        if isExchangeMode {
            exchangeActionRow
        } else {
            VStack(spacing: 8) {
                // Primary Action: Play Word (brushed-brass when tiles staged, recessed flat well when 0 staged)
                Button {
                    submitStagedWord()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                        Text("Play Word")
                    }
                }
                .buttonStyle(CompactBrassButtonStyle())
                .disabled(stagedPlacements.isEmpty || !state.legal.canPlayTiles)

                // Rack Tools Row: Recall + Shuffle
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
                        .frame(minHeight: 40)
                    }
                    .buttonStyle(TilesSecondaryButtonStyle())
                    .disabled(stagedPlacements.isEmpty)

                    Button {
                        shuffleAvailableRack()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "shuffle")
                            Text("Shuffle")
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 40)
                    }
                    .buttonStyle(TilesSecondaryButtonStyle())
                    .disabled(availableRackTiles.count < 2)
                }

                // Turn Alternatives Row: Swap + Pass
                if state.legal.canExchange || state.legal.canPass {
                    HStack(spacing: 8) {
                        if state.legal.canExchange {
                            Button {
                                HouseHaptics.light()
                                stagedPlacements = []
                                selectedRackTileID = nil
                                selectedExchangeIDs = []
                                isExchangeMode = true
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                    Text("Swap")
                                }
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 40)
                            }
                            .buttonStyle(TilesSecondaryButtonStyle())
                        }

                        if state.legal.canPass {
                            Button {
                                HouseHaptics.light()
                                showPassConfirm = true
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "forward.end.fill")
                                    Text("Pass")
                                }
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 40)
                            }
                            .buttonStyle(TilesSecondaryButtonStyle())
                        }
                    }
                }
            }
        }
    }

    private var exchangeActionRow: some View {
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
            .buttonStyle(TilesSecondaryButtonStyle())

            Button {
                guard !selectedExchangeIDs.isEmpty else { return }
                HouseHaptics.medium()
                let ids = orderedRackTiles.filter { selectedExchangeIDs.contains($0.id) }.map(\.id)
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

    private func endgameSummaryCard(profile: TableLayoutProfile) -> some View {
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
                    .font(.system(size: profile.isWide ? 22 : 19, weight: .bold, design: .serif))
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
                            Text("(\(adj.remainingPoints) left · \(deltaText))")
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
            } else if !snapshot.summary.isEmpty {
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
                        Text("Choose A–Z · 0 pts")
                            .font(.subheadline)
                            .foregroundStyle(HousePalette.textSecondary)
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
                        Text("\(state.dictionaryWordCount.formatted())-word table dictionary · visible to all seats")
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

                // Gentle warm brass highlight ring on the opening center ★ square
                if pulseStar {
                    let ringR = max(2.5, cellSize * 0.14)
                    ZStack {
                        RoundedRectangle(cornerRadius: ringR, style: .continuous)
                            .fill(HousePalette.brass.opacity(0.24))
                        RoundedRectangle(cornerRadius: ringR, style: .continuous)
                            .strokeBorder(HousePalette.brass, lineWidth: max(1.8, cellSize * 0.08))
                        RoundedRectangle(cornerRadius: ringR + 1.5, style: .continuous)
                            .stroke(HousePalette.brass.opacity(0.50), lineWidth: 1.2)
                            .padding(-1.5)
                    }
                    .shadow(color: HousePalette.brass.opacity(0.72), radius: max(4, cellSize * 0.20))
                } else if isTargetReady {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .strokeBorder(HousePalette.brass.opacity(0.26), lineWidth: 0.65)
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
                .offset(x: -cellSize * 0.06, y: -cellSize * 0.04)

            VStack {
                Spacer(minLength: 0)
                HStack {
                    Spacer(minLength: 0)
                    Text("\(isBlank ? 0 : points)")
                        .font(.system(size: max(5.2, cellSize * 0.24), weight: .bold).monospacedDigit())
                        .foregroundStyle(isBlank ? letterColor.opacity(0.85) : HousePalette.cardInk.opacity(0.76))
                        .padding(.trailing, max(1, cellSize * 0.07))
                        .padding(.bottom, max(0.5, cellSize * 0.04))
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
                        .font(.system(size: width * 0.28, weight: .bold))
                        .foregroundStyle(Color(red: 158.0 / 255.0, green: 98.0 / 255.0, blue: 16.0 / 255.0))
                    Text("ANY")
                        .font(.system(size: max(7.5, width * 0.16), weight: .heavy))
                        .foregroundStyle(Color(red: 158.0 / 255.0, green: 98.0 / 255.0, blue: 16.0 / 255.0))
                }
                .offset(x: -width * 0.05, y: -height * 0.04)

                VStack {
                    Spacer(minLength: 0)
                    HStack {
                        Spacer(minLength: 0)
                        Text("0")
                            .font(.system(size: max(9, width * 0.23), weight: .bold).monospacedDigit())
                            .foregroundStyle(Color(red: 158.0 / 255.0, green: 98.0 / 255.0, blue: 16.0 / 255.0).opacity(0.85))
                            .padding(.trailing, 4)
                            .padding(.bottom, 2.5)
                    }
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
            .foregroundStyle(isEnabled ? HousePalette.brassInk : HousePalette.textMuted)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 44)
            .padding(.horizontal, 14)
            .background(
                RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous)
                    .fill(isEnabled ? HousePalette.brass : HousePalette.well.opacity(0.60))
            )
            .overlay(
                RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous)
                    .strokeBorder(
                        isEnabled ? Color.white.opacity(0.28) : HousePalette.hairline,
                        lineWidth: 1
                    )
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.92 : 1.0) : 0.42)
            .scaleEffect(configuration.isPressed && isEnabled ? 0.98 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.78), value: configuration.isPressed)
    }
}

private struct TilesSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isEnabled ? HousePalette.textPrimary : HousePalette.textMuted)
            .background(
                RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous)
                    .fill(
                        isEnabled
                            ? (configuration.isPressed ? HousePalette.raisedPressed : HousePalette.raised)
                            : HousePalette.well.opacity(0.55)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous)
                    .strokeBorder(
                        isEnabled ? HousePalette.hairlineStrong : HousePalette.hairline,
                        lineWidth: 1
                    )
            )
            .opacity(isEnabled ? 1.0 : 0.42)
            .scaleEffect(configuration.isPressed && isEnabled ? 0.985 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.8), value: configuration.isPressed)
    }
}
