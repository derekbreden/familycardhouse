import SwiftUI
import FCHMobileCore

/// Native SwiftUI game table for simultaneous real-time Nerts.
/// Seats opponents around the Shared Ace Piles using `TableSeatPod` and `TableFeltRim`,
/// replaces instructional text with pure visual affordances (recessed brass `A` slot,
/// glowing legal-destination halos, contextual `→ Center` pill, and `CALL NERTS!`),
/// and adapts cleanly across iPhone Portrait, iPad Portrait, and iPad Landscape.
struct NertsGameView: View {
    let snapshot: SeatViewSnapshot
    let state: NertsSeatState
    let seatID: String
    let isSolo: Bool
    var presence: TablePresenceContext = .solo
    let prefs: PersonalPrefs
    let onAction: (JSONValue) -> Void

    @State private var selection: NertsSelection?
    @State private var selectedCardID: UInt32?
    @State private var acePulse: Bool = false

    private enum NertsSelection: Equatable, Hashable {
        case nerts
        case waste
        case work(col: Int, count: Int)
    }

    private var myBoard: NertsPlayerBoardWire? {
        state.board(for: seatID) ?? state.players.first
    }

    /// Clockwise opponents starting immediately to the left of `seatID`.
    private var opponents: [NertsPlayerBoardWire] {
        let mySeat = myBoard?.seatID ?? seatID
        guard let selfIdx = state.players.firstIndex(where: { $0.seatID == mySeat }) else {
            return state.players.filter { $0.seatID != mySeat }
        }
        let after = state.players[(selfIdx + 1)...]
        let before = state.players[..<selfIdx]
        return Array(after) + Array(before)
    }

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            Group {
                if snapshot.phase == "round_summary" {
                    roundSummaryStage(profile: profile)
                } else if let board = myBoard {
                    playingStage(board: board, size: geo.size, profile: profile)
                } else {
                    ProgressView()
                        .tint(HousePalette.brass)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) {
                acePulse = true
            }
        }
        .onChange(of: snapshot.version) { _, _ in
            reconcileSelection()
        }
        .onChange(of: snapshot.phase) { _, _ in
            clearSelection()
        }
    }

    // MARK: - Responsive Playing Stage

    private func playingStage(
        board: NertsPlayerBoardWire,
        size: CGSize,
        profile: TableLayoutProfile
    ) -> some View {
        let selectedFoundationPlays = legalFoundationPlays(for: selection)
        let selectedWorkMoves = legalWorkMoves(for: selection)
        let legalFoundationIndices = Set(selectedFoundationPlays.compactMap(\.foundationIndex))
        let legalDestCols = Set(selectedWorkMoves.map(\.destCol))
        let anyAcePlayable = state.legal.foundationPlays.contains { $0.foundationIndex == nil }
        let selectedCanStartAce = selectedFoundationPlays.contains { $0.foundationIndex == nil }
        let quickCenterPlay = selectedFoundationPlays.first

        return Group {
            if profile.isLandscape {
                landscapePlayingStage(
                    board: board,
                    size: size,
                    legalFoundationIndices: legalFoundationIndices,
                    legalDestCols: legalDestCols,
                    anyAcePlayable: anyAcePlayable,
                    selectedCanStartAce: selectedCanStartAce,
                    quickCenterPlay: quickCenterPlay
                )
            } else {
                portraitPlayingStage(
                    board: board,
                    size: size,
                    profile: profile,
                    legalFoundationIndices: legalFoundationIndices,
                    legalDestCols: legalDestCols,
                    anyAcePlayable: anyAcePlayable,
                    selectedCanStartAce: selectedCanStartAce,
                    quickCenterPlay: quickCenterPlay
                )
            }
        }
    }

    // MARK: - iPad Landscape Two-Zone Tabletop Layout

    private func landscapePlayingStage(
        board: NertsPlayerBoardWire,
        size: CGSize,
        legalFoundationIndices: Set<Int>,
        legalDestCols: Set<Int>,
        anyAcePlayable: Bool,
        selectedCanStartAce: Bool,
        quickCenterPlay: NertsFoundationPlayOption?
    ) -> some View {
        let railWidth = min(338, max(296, size.width * 0.28))

        // Symmetrical around-the-table seating for Shared Ace Piles:
        // 3 opponents -> Left (0), Top center (1), Right (2);
        // 2 opponents -> Left (0), Right (1); 4+ -> Left, Top row, Right.
        let leftOpps: [NertsPlayerBoardWire]
        let topOpps: [NertsPlayerBoardWire]
        let rightOpps: [NertsPlayerBoardWire]
        switch opponents.count {
        case 3:
            leftOpps = [opponents[0]]
            topOpps = [opponents[1]]
            rightOpps = [opponents[2]]
        case 2:
            leftOpps = [opponents[0]]
            topOpps = []
            rightOpps = [opponents[1]]
        case 4...:
            leftOpps = [opponents[0]]
            topOpps = Array(opponents.dropFirst().dropLast())
            rightOpps = [opponents[opponents.count - 1]]
        default:
            leftOpps = []
            topOpps = opponents
            rightOpps = []
        }

        return VStack(spacing: 10) {
            if !topOpps.isEmpty {
                HStack(spacing: 28) {
                    ForEach(topOpps) { opp in
                        opponentSeatPod(opp, compact: false)
                    }
                }
                .padding(.top, 2)
            }

            // Top Band: Left & Right Opponents flanking compact Shared Ace Piles tray
            HStack(alignment: .center, spacing: 14) {
                if !leftOpps.isEmpty {
                    HStack(spacing: 12) {
                        ForEach(leftOpps) { opp in
                            opponentSeatPod(opp, compact: false)
                        }
                    }
                }

                sharedAcePilesTray(
                    myScore: board.score,
                    legalIndices: legalFoundationIndices,
                    anyAcePlayable: anyAcePlayable,
                    selectedCanStartAce: selectedCanStartAce,
                    cardSize: .table,
                    profile: .padLandscape
                )
                .frame(maxWidth: .infinity)

                if !rightOpps.isEmpty {
                    HStack(spacing: 12) {
                        ForEach(rightOpps) { opp in
                            opponentSeatPod(opp, compact: false)
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, topOpps.isEmpty ? 2 : 0)

            // Main Lower Tabletop: Left Rail (Nerts + Stock/Waste + Stuck/Call Nerts) | Right (4 spacious Work Columns)
            HStack(alignment: .top, spacing: 16) {
                landscapeLeftRail(
                    board: board,
                    quickCenterPlay: quickCenterPlay
                )
                .frame(width: railWidth)

                ZStack {
                    TableFeltRim(cornerRadius: 34)

                    workColumnsBand(
                        board: board,
                        legalDestCols: legalDestCols,
                        cardSize: .hand,
                        profile: .padLandscape
                    )
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 12)
            .frame(maxHeight: .infinity)
        }
    }

    private func landscapeLeftRail(
        board: NertsPlayerBoardWire,
        quickCenterPlay: NertsFoundationPlayOption?
    ) -> some View {
        let deckBack = deckBackStyle(for: board)
        let nertsSelected = (selection == .nerts)
        let wasteSelected = (selection == .waste)
        let nertsHasMove = state.legal.foundationPlays.contains { $0.source == .nerts }
            || state.legal.workMoves.contains { $0.source == .nerts }
        let wasteHasMove = state.legal.foundationPlays.contains { $0.source == .waste }
            || state.legal.workMoves.contains { $0.source == .waste }

        return VStack(spacing: 12) {
            // Hero Nerts Pile Panel (or CALL NERTS! button)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text("Nerts")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(HousePalette.textPrimary)

                    nertsCountBadge(count: board.nertsCount)

                    Spacer(minLength: 4)

                    if let quickCenterPlay {
                        sendToCenterPill(play: quickCenterPlay, compact: false)
                    }
                }

                if state.legal.canCallNerts || board.nertsCount == 0 {
                    callNertsHeroButton(height: 112, fullWidth: true)
                } else {
                    HStack {
                        Spacer(minLength: 0)
                        nertsPileStackButton(
                            board: board,
                            deckBack: deckBack,
                            cardSize: .hand,
                            backWidth: 82,
                            isSelected: nertsSelected,
                            hasMove: nertsHasMove
                        )
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(HousePalette.well.opacity(0.72), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        (nertsSelected || state.legal.canCallNerts)
                            ? HousePalette.brass
                            : HousePalette.hairline,
                        lineWidth: (nertsSelected || state.legal.canCallNerts) ? 1.8 : 1
                    )
            )

            // Draw-3 Stock & Fanned Waste Panel
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text("Stock & Waste")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(HousePalette.textPrimary)

                    Spacer(minLength: 4)

                    stuckVoteButton(board: board)
                }

                HStack(alignment: .center, spacing: 18) {
                    stockPileButton(
                        board: board,
                        deckBack: deckBack,
                        cardWidth: 74
                    )

                    wasteFanView(
                        board: board,
                        cardSize: .preview,
                        fanStep: 19,
                        baseWidth: 70,
                        isSelected: wasteSelected,
                        hasMove: wasteHasMove
                    )

                    Spacer(minLength: 0)
                }
                .padding(.vertical, 2)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(HousePalette.well.opacity(0.72), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        wasteSelected ? HousePalette.brass : HousePalette.hairline,
                        lineWidth: wasteSelected ? 1.8 : 1
                    )
            )

            Spacer(minLength: 0)

            // Quiet self-seat rail at the bottom of your personal rail
            SelfSeatAnchorRow(
                label: displayName(for: board.seatID),
                roleTag: board.stuckVoted ? .subtle("Stuck") : nil,
                trailingText: "\(board.nertsCount) in Nerts",
                compact: false
            )
            .padding(.horizontal, 6)
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: - iPad Portrait & iPhone Portrait Layout

    private func portraitPlayingStage(
        board: NertsPlayerBoardWire,
        size: CGSize,
        profile: TableLayoutProfile,
        legalFoundationIndices: Set<Int>,
        legalDestCols: Set<Int>,
        anyAcePlayable: Bool,
        selectedCanStartAce: Bool,
        quickCenterPlay: NertsFoundationPlayOption?
    ) -> some View {
        let isCompact = profile.isCompact
        let hPad: CGFloat = isCompact ? 10 : 20
        let workCardSize: PlayingCardView.CardSize = isCompact ? .table : .preview
        let foundationCardSize: PlayingCardView.CardSize = isCompact ? .crest : .table

        return VStack(spacing: isCompact ? 7 : 12) {
            // Curved opponent arc around the top edge of the Shared Ace Piles
            if !opponents.isEmpty {
                portraitOpponentArc(compact: isCompact)
                    .padding(.horizontal, hPad)
            }

            // Shared Ace Piles inside crisp TableFeltRim tray (with Score pill tucked in header)
            sharedAcePilesTray(
                myScore: board.score,
                legalIndices: legalFoundationIndices,
                anyAcePlayable: anyAcePlayable,
                selectedCanStartAce: selectedCanStartAce,
                cardSize: foundationCardSize,
                profile: profile
            )
            .padding(.horizontal, hPad)

            // Personal Nerts Pile + Draw-3 Stock & Waste + Contextual `→ Center` + Stuck?
            portraitNertsAndStockBar(
                board: board,
                quickCenterPlay: quickCenterPlay,
                cardSize: workCardSize,
                profile: profile
            )
            .padding(.horizontal, hPad)

            // 4 Work Columns below with zero bottom clipping
            workColumnsBand(
                board: board,
                legalDestCols: legalDestCols,
                cardSize: workCardSize,
                profile: profile
            )
            .padding(.horizontal, hPad)
            .padding(.bottom, isCompact ? 6 : 10)
            .frame(maxHeight: .infinity)

            if !isCompact {
                SelfSeatAnchorRow(
                    label: displayName(for: board.seatID),
                    roleTag: board.stuckVoted ? .subtle("Stuck") : nil,
                    trailingText: "Score: \(board.score)",
                    compact: false
                )
                .padding(.horizontal, hPad + 2)
                .padding(.bottom, 10)
            }
        }
        .frame(maxWidth: isCompact ? .infinity : 820)
    }

    private func portraitOpponentArc(compact: Bool) -> some View {
        let count = opponents.count
        return HStack(alignment: .bottom, spacing: compact ? (count >= 4 ? 6 : 16) : 28) {
            ForEach(Array(opponents.enumerated()), id: \.element.id) { idx, opp in
                let arcDrop: CGFloat = {
                    guard count >= 3 else { return 0 }
                    let mid = Double(count - 1) * 0.5
                    let norm = abs(Double(idx) - mid) / max(1.0, mid)
                    return CGFloat(norm * norm) * (compact ? 7 : 10)
                }()
                opponentSeatPod(opp, compact: compact)
                    .offset(y: arcDrop)
            }
        }
        .padding(.bottom, count >= 3 ? (compact ? 6 : 8) : 0)
    }

    private func opponentSeatPod(_ opp: NertsPlayerBoardWire, compact: Bool) -> some View {
        let isUrgent = opp.nertsCount <= 3
        let callout: SeatCallout = isUrgent
            ? .alert("\(opp.nertsCount) left")
            : .subtle("\(opp.nertsCount) left")
        let statText: String? = {
            if opp.stuckVoted {
                return opp.score != 0 ? "Stuck · \(opp.score)" : "Stuck"
            }
            return opp.score != 0 ? "\(opp.score) pts" : nil
        }()

        return TableSeatPod(
            name: opp.seatID,
            videoState: presence.videoState(for: opp.seatID, isActiveTurn: false),
            stat: statText,
            isActiveTurn: false,
            accentRing: isUrgent ? HousePalette.alertCoral : (opp.stuckVoted ? HousePalette.brass.opacity(0.6) : nil),
            callout: callout,
            calloutPlacement: .below,
            compact: compact,
            horizontalCompact: compact && opponents.count >= 4
        )
    }

    // MARK: - Shared Ace Piles Tray (TableFeltRim + Recessed Brass `A` Starter Slot)

    private func sharedAcePilesTray(
        myScore: Int,
        legalIndices: Set<Int>,
        anyAcePlayable: Bool,
        selectedCanStartAce: Bool,
        cardSize: PlayingCardView.CardSize,
        profile: TableLayoutProfile
    ) -> some View {
        let slotW: CGFloat = profile.isCompact ? 50 : 64
        let slotH: CGFloat = slotW * 1.40
        let cornerR: CGFloat = profile.isCompact ? 20 : 26

        return VStack(alignment: .leading, spacing: profile.isCompact ? 4 : 6) {
            HStack(spacing: 8) {
                Text("Shared Ace Piles")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HousePalette.textPrimary)

                if !state.foundations.isEmpty {
                    Text("\(state.foundations.count)")
                        .font(.system(size: 10.5, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(HousePalette.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(HousePalette.well.opacity(0.75), in: Capsule())
                }

                Spacer(minLength: 4)

                // Quiet borderless personal Score readout (never looks like a button)
                Text("Score \(myScore)")
                    .font(.system(size: profile.isCompact ? 12 : 13, weight: .bold).monospacedDigit())
                    .foregroundStyle(HousePalette.brass)
                    .lineLimit(1)
                    .fixedSize()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: profile.isCompact ? 8 : 11) {
                    // Always-visible recessed brass-outlined `A` starter slot
                    aceStarterSlot(
                        isActive: anyAcePlayable,
                        isSelectedMatch: selectedCanStartAce,
                        width: slotW,
                        height: slotH
                    )

                    // Active shared Ace piles (never apply `.disabled(true)` to PlayingCardView)
                    ForEach(state.foundations) { pile in
                        foundationPileView(
                            pile: pile,
                            isSelectedDest: legalIndices.contains(pile.index),
                            cardSize: cardSize,
                            slotW: slotW,
                            slotH: slotH
                        )
                    }
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 3)
            }
        }
        .padding(.horizontal, profile.isCompact ? 12 : 16)
        .padding(.vertical, profile.isCompact ? 8 : 10)
        .background(TableFeltRim(cornerRadius: cornerR))
        .overlay(
            RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                .strokeBorder(
                    (selectedCanStartAce || !legalIndices.isEmpty)
                        ? HousePalette.brass.opacity(0.65)
                        : Color.clear,
                    lineWidth: 1.5
                )
        )
    }

    private func aceStarterSlot(
        isActive: Bool,
        isSelectedMatch: Bool,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        let glow = isSelectedMatch || isActive
        let radius: CGFloat = max(6.5, width * 0.13)

        return Button {
            handleNewAceSlotTap()
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(
                        glow
                            ? HousePalette.brass.opacity(acePulse ? 0.24 : 0.12)
                            : HousePalette.well.opacity(0.56)
                    )

                // Recessed inner filigree frame
                RoundedRectangle(cornerRadius: max(4, radius - 2.5), style: .continuous)
                    .strokeBorder(
                        HousePalette.brass.opacity(glow ? 0.55 : 0.20),
                        lineWidth: 0.8
                    )
                    .padding(3.5)

                Text("A")
                    .font(.system(size: width * 0.44, weight: .bold, design: .serif))
                    .foregroundStyle(glow ? HousePalette.brass : HousePalette.brass.opacity(0.55))
            }
            .frame(width: width, height: height)
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        glow ? HousePalette.brass : HousePalette.brass.opacity(0.38),
                        style: StrokeStyle(lineWidth: glow ? 2.2 : 1.1, dash: glow ? [] : [4, 3])
                    )
            )
            .overlay(alignment: .topTrailing) {
                if glow {
                    dropPlusHalo(size: 18)
                        .offset(x: 4, y: -4)
                }
            }
            .shadow(
                color: glow ? HousePalette.brass.opacity(acePulse ? 0.48 : 0.20) : .clear,
                radius: glow ? 9 : 0
            )
        }
        .buttonStyle(.plain)
        .disabled(!isActive)
        .accessibilityLabel(isActive ? "Play Ace to start a new shared Ace pile" : "Ace starter slot")
    }

    @ViewBuilder
    private func foundationPileView(
        pile: NertsFoundationPileWire,
        isSelectedDest: Bool,
        cardSize: PlayingCardView.CardSize,
        slotW: CGFloat,
        slotH: CGFloat
    ) -> some View {
        let directPlays = state.legal.foundationPlays.filter { $0.foundationIndex == pile.index }
        let canTapDirect = selection == nil && directPlays.count == 1
        let isInteractive = isSelectedDest || canTapDirect

        let pileCard = ZStack(alignment: .topTrailing) {
            if let topCard = pile.cards.last?.card {
                PlayingCardView(
                    card: topCard.toPitchCard(),
                    prefs: prefs,
                    size: cardSize,
                    isWinnerHighlighted: isSelectedDest
                )
            } else {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(HousePalette.well)
                    .frame(width: slotW, height: slotH)
            }

            if isSelectedDest {
                dropPlusHalo(size: 18)
                    .offset(x: 5, y: -5)
            } else {
                Text("\(pile.count)")
                    .font(.system(size: 10, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(HousePalette.textPrimary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(HousePalette.well.opacity(0.92)))
                    .overlay(Capsule().strokeBorder(HousePalette.hairlineStrong, lineWidth: 0.8))
                    .offset(x: 4, y: -4)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelectedDest ? HousePalette.brassSoft : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    isSelectedDest
                        ? HousePalette.brass
                        : (canTapDirect ? HousePalette.brass.opacity(0.55) : Color.clear),
                    lineWidth: isSelectedDest ? 2.2 : 1.1
                )
        )
        .shadow(
            color: isSelectedDest ? HousePalette.brass.opacity(0.42) : .clear,
            radius: isSelectedDest ? 8 : 0
        )

        if isInteractive {
            Button {
                handleFoundationTap(pileIndex: pile.index)
            } label: {
                pileCard
            }
            .buttonStyle(.plain)
            .accessibilityLabel(foundationAccessibilityLabel(pile: pile, isLegalTarget: true))
        } else {
            pileCard
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(foundationAccessibilityLabel(pile: pile, isLegalTarget: false))
        }
    }

    // MARK: - Portrait Nerts Pile + Draw-3 Stock & Waste Bar

    private func portraitNertsAndStockBar(
        board: NertsPlayerBoardWire,
        quickCenterPlay: NertsFoundationPlayOption?,
        cardSize: PlayingCardView.CardSize,
        profile: TableLayoutProfile
    ) -> some View {
        let isCompact = profile.isCompact
        let deckBack = deckBackStyle(for: board)
        let nertsSelected = (selection == .nerts)
        let wasteSelected = (selection == .waste)
        let nertsHasMove = state.legal.foundationPlays.contains { $0.source == .nerts }
            || state.legal.workMoves.contains { $0.source == .nerts }
        let wasteHasMove = state.legal.foundationPlays.contains { $0.source == .waste }
            || state.legal.workMoves.contains { $0.source == .waste }
        let stockCardW: CGFloat = isCompact ? 56 : 70
        let nertsBackW: CGFloat = isCompact ? 64 : 68

        return VStack(spacing: 6) {
            HStack(alignment: .center, spacing: isCompact ? 8 : 14) {
                // Left: Your Nerts Pile (or unmistakable CALL NERTS! button)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Text("Nerts")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(HousePalette.textPrimary)

                        nertsCountBadge(count: board.nertsCount)
                    }

                    if state.legal.canCallNerts || board.nertsCount == 0 {
                        callNertsHeroButton(
                            height: isCompact ? 88 : 96,
                            fullWidth: !isCompact
                        )
                        .frame(minWidth: isCompact ? 104 : 156)
                    } else {
                        nertsPileStackButton(
                            board: board,
                            deckBack: deckBack,
                            cardSize: cardSize,
                            backWidth: nertsBackW,
                            isSelected: nertsSelected,
                            hasMove: nertsHasMove
                        )
                    }
                }
                .padding(.horizontal, isCompact ? 10 : 14)
                .padding(.vertical, 8)
                .frame(maxWidth: isCompact ? nil : .infinity, alignment: .leading)
                .background(HousePalette.well.opacity(0.68), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(
                            (nertsSelected || state.legal.canCallNerts)
                                ? HousePalette.brass
                                : HousePalette.hairline,
                            lineWidth: (nertsSelected || state.legal.canCallNerts) ? 1.8 : 1
                        )
                )

                // Contextual `→ Center` brass pill right beside Nerts / Stock when legal (iPad Portrait inline)
                if !isCompact, let quickCenterPlay {
                    sendToCenterPill(play: quickCenterPlay, compact: false)
                        .transition(.scale.combined(with: .opacity))
                } else if isCompact {
                    Spacer(minLength: 0)
                }

                // Right: Draw-3 Stock & Fanned Waste + Stuck?
                VStack(alignment: .trailing, spacing: 6) {
                    HStack(spacing: 6) {
                        if isCompact, let quickCenterPlay {
                            sendToCenterPill(play: quickCenterPlay, compact: true)
                        } else {
                            Text("Stock")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(HousePalette.textPrimary)
                        }

                        stuckVoteButton(board: board)
                    }

                    HStack(alignment: .center, spacing: isCompact ? 8 : 14) {
                        stockPileButton(
                            board: board,
                            deckBack: deckBack,
                            cardWidth: stockCardW
                        )

                        wasteFanView(
                            board: board,
                            cardSize: cardSize,
                            fanStep: isCompact ? 15 : 18,
                            baseWidth: isCompact ? 62 : 68,
                            isSelected: wasteSelected,
                            hasMove: wasteHasMove
                        )
                    }
                }
                .padding(.horizontal, isCompact ? 10 : 14)
                .padding(.vertical, 8)
                .frame(maxWidth: isCompact ? nil : .infinity, alignment: .trailing)
                .background(HousePalette.well.opacity(0.68), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(
                            wasteSelected ? HousePalette.brass : HousePalette.hairline,
                            lineWidth: wasteSelected ? 1.8 : 1
                        )
                )
            }
        }
        .animation(.spring(response: 0.24, dampingFraction: 0.8), value: quickCenterPlay != nil)
    }

    // MARK: - Shared Personal Pile Controls

    private func nertsCountBadge(count: Int) -> some View {
        let isClose = count <= 3
        return Text("\(count)")
            .font(.caption.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(isClose ? HousePalette.brassInk : HousePalette.brass)
            .padding(.horizontal, 7)
            .padding(.vertical, 1.5)
            .background(
                Capsule().fill(isClose ? HousePalette.brass : HousePalette.raised)
            )
    }

    private func sendToCenterPill(play: NertsFoundationPlayOption, compact: Bool) -> some View {
        Button {
            HouseHaptics.medium()
            clearSelection()
            onAction(play.actionJSON())
        } label: {
            Text("→ Center")
                .font(.system(size: compact ? 11 : 12, weight: .bold))
                .foregroundStyle(HousePalette.brassInk)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, compact ? 9 : 11)
                .padding(.vertical, compact ? 4 : 5)
                .background(HousePalette.brass, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.9))
                .shadow(color: HousePalette.brass.opacity(0.36), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play selected card to center Ace pile")
    }

    private func callNertsHeroButton(height: CGFloat, fullWidth: Bool) -> some View {
        Button {
            HouseHaptics.success()
            clearSelection()
            onAction(["action": "call_nerts"])
        } label: {
            VStack(spacing: 5) {
                Image(systemName: "star.fill")
                    .font(.title3.weight(.bold))
                Text("CALL NERTS!")
                    .font(.system(.subheadline, design: .serif, weight: .black))
                    .tracking(0.5)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(HousePalette.brassInk)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(height: height)
            .padding(.horizontal, 12)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(HousePalette.brass)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.45), lineWidth: 1.5)
            )
            .shadow(color: HousePalette.brass.opacity(acePulse ? 0.62 : 0.28), radius: 14, y: 4)
        }
        .buttonStyle(.plain)
        .disabled(!state.legal.canCallNerts)
        .accessibilityLabel("Call Nerts to win the round")
    }

    private func nertsPileStackButton(
        board: NertsPlayerBoardWire,
        deckBack: DeckBackStyle,
        cardSize: PlayingCardView.CardSize,
        backWidth: CGFloat,
        isSelected: Bool,
        hasMove: Bool
    ) -> some View {
        Button {
            handleNertsTap(board: board)
        } label: {
            ZStack {
                if board.nertsCount > 2 {
                    PlayingCardBackView(style: deckBack, width: backWidth)
                        .offset(x: -6, y: 5)
                }
                if board.nertsCount > 1 {
                    PlayingCardBackView(style: deckBack, width: backWidth)
                        .offset(x: -3, y: 2.5)
                }
                if let top = board.nertsTop {
                    PlayingCardView(
                        card: top.toPitchCard(),
                        prefs: prefs,
                        size: cardSize,
                        isWinnerHighlighted: isSelected
                    )
                    .offset(y: isSelected ? -4 : 0)
                }
            }
            .padding(.leading, 6)
            .padding(.bottom, 5)
            .overlay(alignment: .topLeading) {
                if hasMove && !isSelected {
                    Circle()
                        .fill(HousePalette.brass)
                        .frame(width: 9, height: 9)
                        .overlay(Circle().strokeBorder(HousePalette.well, lineWidth: 1.5))
                        .offset(x: 2, y: -3)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(board.nertsTop == nil)
        .accessibilityLabel(
            board.nertsTop.map { "Nerts pile top card \($0.accessibleName), \(board.nertsCount) left" }
                ?? "Nerts pile empty"
        )
    }

    private func stockPileButton(
        board: NertsPlayerBoardWire,
        deckBack: DeckBackStyle,
        cardWidth: CGFloat
    ) -> some View {
        Button {
            guard state.legal.canFlipStock else { return }
            HouseHaptics.light()
            clearSelection()
            onAction(["action": "flip_stock"])
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    if board.stockCount > 0 {
                        PlayingCardBackView(style: deckBack, width: cardWidth)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(HousePalette.brass.opacity(state.legal.canFlipStock ? 0.55 : 0.15), lineWidth: 1.2)
                            )
                    } else {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                state.legal.canFlipStock ? HousePalette.brass : HousePalette.hairlineStrong,
                                style: StrokeStyle(lineWidth: 1.4, dash: [4, 4])
                            )
                            .frame(width: cardWidth, height: cardWidth * 1.40)
                            .overlay(
                                Image(systemName: "arrow.clockwise")
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(
                                        state.legal.canFlipStock ? HousePalette.brass : HousePalette.textMuted
                                    )
                            )
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if board.stockCount > 0 {
                        Text("\(board.stockCount)")
                            .font(.system(size: 10, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(HousePalette.brassInk)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(HousePalette.brass, in: Capsule(style: .circular))
                            .offset(x: 4, y: -4)
                    }
                }

                // Clear interactive label cleanly below the deck (never obscures card back)
                Text(board.stockCount > 0 ? "Draw \(state.rules.flipCount)" : "Reset")
                    .font(.system(size: 11, weight: .bold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(state.legal.canFlipStock ? HousePalette.brass : HousePalette.textMuted)
            }
        }
        .buttonStyle(.plain)
        .disabled(!state.legal.canFlipStock)
        .accessibilityLabel(
            board.stockCount > 0
                ? "Stock pile, \(board.stockCount) cards. Tap to draw \(state.rules.flipCount)."
                : "Recycle waste pile back into stock"
        )
    }

    private func wasteFanView(
        board: NertsPlayerBoardWire,
        cardSize: PlayingCardView.CardSize,
        fanStep: CGFloat,
        baseWidth: CGFloat,
        isSelected: Bool,
        hasMove: Bool
    ) -> some View {
        let visibleFan = Array(board.wasteFan.suffix(3))
        let baseH: CGFloat = baseWidth * 1.40

        return Button {
            handleWasteTap(board: board)
        } label: {
            if visibleFan.isEmpty {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        HousePalette.hairline,
                        style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                    )
                    .frame(width: baseWidth, height: baseH)
            } else {
                ZStack(alignment: .leading) {
                    ForEach(Array(visibleFan.enumerated()), id: \.element.id) { idx, card in
                        let isTop = (idx == visibleFan.count - 1)
                        PlayingCardView(
                            card: card.toPitchCard(),
                            prefs: prefs,
                            size: cardSize,
                            isWinnerHighlighted: isTop && isSelected
                        )
                        .opacity(isTop ? 1.0 : 0.90)
                        .offset(
                            x: CGFloat(idx) * fanStep,
                            y: (isTop && isSelected) ? -4 : 0
                        )
                        .zIndex(Double(idx))
                    }
                }
                .frame(
                    width: baseWidth + CGFloat(max(0, visibleFan.count - 1)) * fanStep,
                    height: baseH,
                    alignment: .leading
                )
                .overlay(alignment: .topTrailing) {
                    if hasMove && !isSelected {
                        Circle()
                            .fill(HousePalette.brass)
                            .frame(width: 9, height: 9)
                            .overlay(Circle().strokeBorder(HousePalette.well, lineWidth: 1.5))
                            .offset(x: 3, y: -3)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(board.wasteTop == nil)
        .accessibilityLabel(
            board.wasteTop.map { "Waste pile top card \($0.accessibleName)" } ?? "Waste pile empty"
        )
    }

    private func stuckVoteButton(board: NertsPlayerBoardWire) -> some View {
        let stuckCount = state.players.filter(\.stuckVoted).count
        return Button {
            HouseHaptics.light()
            onAction(["action": "vote_stuck"])
        } label: {
            HStack(spacing: 4) {
                Image(systemName: board.stuckVoted ? "checkmark.circle.fill" : "arrow.2.squarepath")
                    .font(.system(size: 10, weight: .bold))
                Text(stuckButtonLabel(board: board, stuckCount: stuckCount))
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .foregroundStyle(board.stuckVoted ? HousePalette.brass : HousePalette.textSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(
                Capsule().fill(
                    board.stuckVoted ? HousePalette.brassSoft : HousePalette.raised.opacity(0.85)
                )
            )
            .overlay(
                Capsule().strokeBorder(
                    (board.stuckVoted || stuckCount > 0)
                        ? HousePalette.brass.opacity(0.55)
                        : HousePalette.hairline,
                    lineWidth: 1
                )
            )
        }
        .buttonStyle(.plain)
        .disabled(!state.legal.canVoteStuck)
    }

    // MARK: - 4 Work Columns

    private func workColumnsBand(
        board: NertsPlayerBoardWire,
        legalDestCols: Set<Int>,
        cardSize: PlayingCardView.CardSize,
        profile: TableLayoutProfile
    ) -> some View {
        let maxPileLen = board.workPiles.map(\.count).max() ?? 1
        let cardStepY: CGFloat = {
            switch profile {
            case .padLandscape:
                if maxPileLen > 10 { return 26 }
                return maxPileLen > 7 ? 31 : 36
            case .padPortrait:
                return maxPileLen > 7 ? 26 : 33
            case .compactPortrait:
                if maxPileLen > 8 { return 21 }
                if maxPileLen > 6 { return 24 }
                return 28
            }
        }()

        return ScrollView(.vertical, showsIndicators: false) {
            HStack(alignment: .top, spacing: profile.isLandscape ? 20 : (profile.isCompact ? 6 : 16)) {
                ForEach(0..<4, id: \.self) { col in
                    let pile = board.workPiles.indices.contains(col) ? board.workPiles[col] : []
                    let isDest = legalDestCols.contains(col)
                    workColumnView(
                        col: col,
                        pile: pile,
                        isLegalDestination: isDest,
                        cardSize: cardSize,
                        cardStepY: cardStepY,
                        profile: profile
                    )
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 16)
        }
        .frame(maxHeight: .infinity)
    }

    private func workColumnView(
        col: Int,
        pile: [WireCard],
        isLegalDestination: Bool,
        cardSize: PlayingCardView.CardSize,
        cardStepY: CGFloat,
        profile: TableLayoutProfile
    ) -> some View {
        let baseCardW: CGFloat = {
            let factor: CGFloat = {
                switch prefs.indexSize {
                case .standard: return 1.0
                case .large: return 1.06
                case .extraLarge: return 1.12
                }
            }()
            return cardSize.baseWidth * factor
        }()
        let estCardH = baseCardW * 1.40
        let stackHeight: CGFloat = pile.isEmpty
            ? estCardH
            : estCardH + CGFloat(max(0, pile.count - 1)) * cardStepY

        return ZStack(alignment: .top) {
            if pile.isEmpty {
                Button {
                    handleWorkCardTap(col: col, cardIndex: nil, pile: pile)
                } label: {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            isLegalDestination
                                ? HousePalette.brass.opacity(0.18)
                                : HousePalette.well.opacity(0.44)
                        )
                        .frame(width: baseCardW, height: estCardH)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(
                                    isLegalDestination ? HousePalette.brass : HousePalette.hairline,
                                    style: StrokeStyle(
                                        lineWidth: isLegalDestination ? 2.2 : 1,
                                        dash: isLegalDestination ? [] : [5, 5]
                                    )
                                )
                        )
                        .overlay {
                            if isLegalDestination {
                                dropPlusHalo(size: profile.isCompact ? 24 : 28)
                            }
                        }
                        .shadow(
                            color: isLegalDestination ? HousePalette.brass.opacity(0.38) : .clear,
                            radius: isLegalDestination ? 9 : 0
                        )
                }
                .buttonStyle(.plain)
                .disabled(!isLegalDestination)
                .accessibilityLabel(isLegalDestination ? "Move to empty column \(col + 1)" : "Empty column \(col + 1)")
            } else {
                ZStack(alignment: .top) {
                    ForEach(Array(pile.enumerated()), id: \.element.id) { idx, card in
                        let isCardInSelectedRun = isCardSelectedInWork(col: col, cardIndex: idx, pileCount: pile.count)
                        Button {
                            handleWorkCardTap(col: col, cardIndex: idx, pile: pile)
                        } label: {
                            PlayingCardView(
                                card: card.toPitchCard(),
                                prefs: prefs,
                                size: cardSize,
                                isWinnerHighlighted: isCardInSelectedRun
                            )
                        }
                        .buttonStyle(.plain)
                        .offset(y: CGFloat(idx) * cardStepY + (isCardInSelectedRun ? -3 : 0))
                        .zIndex(Double(idx))
                        .accessibilityLabel("\(card.accessibleName) in column \(col + 1)")
                    }
                }
                .frame(height: stackHeight, alignment: .top)
                .padding(3)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isLegalDestination ? HousePalette.brassSoft.opacity(0.55) : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            isLegalDestination ? HousePalette.brass : Color.clear,
                            lineWidth: isLegalDestination ? 2.2 : 0
                        )
                )
                .overlay(alignment: .bottom) {
                    if isLegalDestination {
                        Button {
                            handleWorkCardTap(col: col, cardIndex: pile.count - 1, pile: pile)
                        } label: {
                            dropPlusHalo(size: profile.isCompact ? 22 : 26)
                        }
                        .buttonStyle(.plain)
                        .offset(y: 11)
                        .accessibilityLabel("Move selected card to column \(col + 1)")
                    }
                }
                .shadow(
                    color: isLegalDestination ? HousePalette.brass.opacity(0.36) : .clear,
                    radius: isLegalDestination ? 8 : 0
                )
            }
        }
    }

    private func dropPlusHalo(size: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(HousePalette.brass.opacity(0.24))
                .frame(width: size + 8, height: size + 8)
            Circle()
                .fill(HousePalette.brass)
                .frame(width: size, height: size)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.40), lineWidth: 1))
                .shadow(color: HousePalette.brass.opacity(0.45), radius: 5, y: 1)
            Image(systemName: "plus")
                .font(.system(size: size * 0.48, weight: .black))
                .foregroundStyle(HousePalette.brassInk)
        }
    }

    // MARK: - Round Summary Stage

    private func roundSummaryStage(profile: TableLayoutProfile) -> some View {
        let summary = state.lastRoundSummary
        let rows = (summary?.seatScores ?? []).sorted { a, b in
            if a.cumulativeScore != b.cumulativeScore {
                return a.cumulativeScore > b.cumulativeScore
            }
            return a.seatID < b.seatID
        }
        let hasWinner = !state.winners.isEmpty || snapshot.finished

        return ScrollView(showsIndicators: false) {
            VStack(spacing: 16) {
                VStack(spacing: 6) {
                    if hasWinner {
                        Image(systemName: "trophy.fill")
                            .font(.title)
                            .foregroundStyle(HousePalette.brass)
                    }

                    Text(
                        hasWinner
                            ? "Match Won by \(state.winners.joined(separator: ", "))"
                            : "Round \(summary?.round ?? state.round) Complete"
                    )
                    .font(.system(size: profile.isWide ? 30 : 24, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)
                    .multilineTextAlignment(.center)

                    if let caller = summary?.callerSeat {
                        Text("\(caller) called NERTS!")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(HousePalette.brass)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.top, 12)

                // Clean Scoring Ledger (zero cpu icons)
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        Text("Player")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text("Center")
                            .frame(width: 52, alignment: .trailing)
                        Text("Left")
                            .frame(width: 52, alignment: .trailing)
                        Text("Round")
                            .frame(width: 56, alignment: .trailing)
                        Text("Total")
                            .frame(width: 58, alignment: .trailing)
                    }
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HousePalette.textMuted)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(HousePalette.baizeEdge.opacity(0.68))

                    ForEach(Array(rows.enumerated()), id: \.element.seatID) { idx, row in
                        let isSelf = row.seatID == seatID
                        let nertsPenalty = -2 * row.remainingNerts

                        HStack(spacing: 6) {
                            HStack(spacing: 5) {
                                if idx == 0 {
                                    Image(systemName: "crown.fill")
                                        .font(.caption2)
                                        .foregroundStyle(HousePalette.brass)
                                }
                                Text(displayName(for: row.seatID))
                                    .font(.subheadline.weight(isSelf ? .bold : .semibold))
                                    .foregroundStyle(isSelf ? HousePalette.brass : HousePalette.textPrimary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            Text("+\(row.foundationCards)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(HousePalette.liveEmerald)
                                .monospacedDigit()
                                .frame(width: 52, alignment: .trailing)

                            Text(nertsPenalty == 0 ? "0" : "\(nertsPenalty)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(nertsPenalty < 0 ? HousePalette.alertCoral : HousePalette.textMuted)
                                .monospacedDigit()
                                .frame(width: 52, alignment: .trailing)

                            Text(row.roundDelta > 0 ? "+\(row.roundDelta)" : "\(row.roundDelta)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(
                                    row.roundDelta > 0
                                        ? HousePalette.liveEmerald
                                        : (row.roundDelta < 0 ? HousePalette.alertCoral : HousePalette.textMuted)
                                )
                                .monospacedDigit()
                                .frame(width: 56, alignment: .trailing)

                            Text("\(row.cumulativeScore)")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(HousePalette.textPrimary)
                                .monospacedDigit()
                                .frame(width: 58, alignment: .trailing)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 11)
                        .background(isSelf ? HousePalette.brassSoft.opacity(0.32) : Color.clear)

                        if idx < rows.count - 1 {
                            Rectangle()
                                .fill(HousePalette.hairline)
                                .frame(height: 1)
                                .padding(.horizontal, 12)
                        }
                    }
                }
                .background(HousePalette.well.opacity(0.84), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(HousePalette.hairlineStrong, lineWidth: 1)
                )

                Text("Target: \(state.rules.targetScore) pts")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(HousePalette.textMuted)
                    .monospacedDigit()

                if state.legal.canNextRound && !snapshot.finished {
                    Button {
                        HouseHaptics.success()
                        onAction(["action": "next_round"])
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "rectangle.stack.fill")
                                .font(.subheadline.weight(.bold))
                            Text("Deal Next Round")
                        }
                    }
                    .buttonStyle(BrassPrimaryButtonStyle())
                    .padding(.top, 4)
                }
            }
            .padding(.horizontal, profile.isWide ? 36 : 16)
            .padding(.bottom, 24)
            .frame(maxWidth: profile.isLandscape ? 640 : 580)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Interaction Handlers

    private func handleNertsTap(board: NertsPlayerBoardWire) {
        guard let top = board.nertsTop else { return }
        if selection == .nerts {
            let plays = legalFoundationPlays(for: .nerts)
            if plays.count == 1 {
                HouseHaptics.medium()
                clearSelection()
                onAction(plays[0].actionJSON())
            } else {
                HouseHaptics.light()
                clearSelection()
            }
        } else {
            HouseHaptics.selection()
            selection = .nerts
            selectedCardID = top.id
        }
    }

    private func handleWasteTap(board: NertsPlayerBoardWire) {
        guard let top = board.wasteTop else { return }
        if selection == .waste {
            let plays = legalFoundationPlays(for: .waste)
            if plays.count == 1 {
                HouseHaptics.medium()
                clearSelection()
                onAction(plays[0].actionJSON())
            } else {
                HouseHaptics.light()
                clearSelection()
            }
        } else {
            HouseHaptics.selection()
            selection = .waste
            selectedCardID = top.id
        }
    }

    private func handleNewAceSlotTap() {
        if let current = selection,
           let play = legalFoundationPlays(for: current).first(where: { $0.foundationIndex == nil })
        {
            HouseHaptics.medium()
            clearSelection()
            onAction(play.actionJSON())
            return
        }

        // If no selection yet, immediately launch the best available Ace (Nerts -> Work -> Waste).
        let acePlays = state.legal.foundationPlays.filter { $0.foundationIndex == nil }
        let preferred = acePlays.sorted { a, b in
            foundationSourcePriority(a.source) < foundationSourcePriority(b.source)
        }.first
        if let preferred {
            HouseHaptics.medium()
            clearSelection()
            onAction(preferred.actionJSON())
        }
    }

    private func handleFoundationTap(pileIndex: Int) {
        if let current = selection {
            if let play = legalFoundationPlays(for: current).first(where: { $0.foundationIndex == pileIndex }) {
                HouseHaptics.medium()
                clearSelection()
                onAction(play.actionJSON())
            }
            return
        }

        let directPlays = state.legal.foundationPlays.filter { $0.foundationIndex == pileIndex }
        if directPlays.count == 1 {
            HouseHaptics.medium()
            clearSelection()
            onAction(directPlays[0].actionJSON())
        }
    }

    private func handleWorkCardTap(col: Int, cardIndex: Int?, pile: [WireCard]) {
        // 1. If a source is already selected and this column is a legal destination, move immediately!
        if let current = selection,
           let move = legalWorkMoves(for: current).first(where: { $0.destCol == col })
        {
            HouseHaptics.medium()
            clearSelection()
            onAction(move.actionJSON())
            return
        }

        // 2. Otherwise select a face-up card / run in this column.
        guard let idx = cardIndex, pile.indices.contains(idx) else {
            clearSelection()
            return
        }

        let requestedCount = pile.count - idx
        let canMoveRequestedRun = requestedCount == 1
            || state.legal.workMoves.contains { $0.source == .work(col: col, count: requestedCount) }
        let finalCount = canMoveRequestedRun ? requestedCount : 1
        let targetSelection = NertsSelection.work(col: col, count: finalCount)

        if selection == targetSelection {
            if finalCount == 1 {
                let plays = legalFoundationPlays(for: targetSelection)
                if plays.count == 1 {
                    HouseHaptics.medium()
                    clearSelection()
                    onAction(plays[0].actionJSON())
                    return
                }
            }
            HouseHaptics.light()
            clearSelection()
        } else {
            let leadIdx = pile.count - finalCount
            HouseHaptics.selection()
            selection = targetSelection
            selectedCardID = pile.indices.contains(leadIdx) ? pile[leadIdx].id : nil
        }
    }

    // MARK: - Legal Move Queries & Helpers

    private func legalFoundationPlays(for sel: NertsSelection?) -> [NertsFoundationPlayOption] {
        guard let sel else { return [] }
        switch sel {
        case .nerts:
            return state.legal.foundationPlays.filter { $0.source == .nerts }
        case .waste:
            return state.legal.foundationPlays.filter { $0.source == .waste }
        case let .work(col, count):
            guard count == 1 else { return [] }
            return state.legal.foundationPlays.filter { $0.source == .work(col) }
        }
    }

    private func legalWorkMoves(for sel: NertsSelection?) -> [NertsWorkMoveOption] {
        guard let sel else { return [] }
        switch sel {
        case .nerts:
            return state.legal.workMoves.filter { $0.source == .nerts }
        case .waste:
            return state.legal.workMoves.filter { $0.source == .waste }
        case let .work(col, count):
            return state.legal.workMoves.filter { $0.source == .work(col: col, count: count) }
        }
    }

    private func selectedCard(in board: NertsPlayerBoardWire) -> WireCard? {
        guard let selection else { return nil }
        switch selection {
        case .nerts:
            return board.nertsTop
        case .waste:
            return board.wasteTop
        case let .work(col, count):
            guard board.workPiles.indices.contains(col) else { return nil }
            let pile = board.workPiles[col]
            let idx = pile.count - count
            guard count >= 1, pile.indices.contains(idx) else { return nil }
            return pile[idx]
        }
    }

    private func isCardSelectedInWork(col: Int, cardIndex: Int, pileCount: Int) -> Bool {
        guard case let .work(selectedCol, count) = selection, selectedCol == col else {
            return false
        }
        return cardIndex >= pileCount - count
    }

    private func reconcileSelection() {
        guard let board = myBoard, let expectedID = selectedCardID else {
            clearSelection()
            return
        }
        if selectedCard(in: board)?.id != expectedID {
            clearSelection()
        }
    }

    private func clearSelection() {
        selection = nil
        selectedCardID = nil
    }

    private func foundationSourcePriority(_ source: NertsFoundationSourceWire) -> Int {
        switch source {
        case .nerts: return 0
        case .work: return 1
        case .waste: return 2
        }
    }

    private func deckBackStyle(for board: NertsPlayerBoardWire) -> DeckBackStyle {
        switch board.deckBack.lowercased() {
        case "crimson", "plum": return .burgundy
        case "navy", "slate": return .midnight
        case "forest", "teal": return .pine
        case "amber", "copper": return .ochre
        default: return DeckBackStyle(rawValue: board.deckIndex % 4) ?? .burgundy
        }
    }

    private func stuckButtonLabel(board: NertsPlayerBoardWire, stuckCount: Int) -> String {
        if board.stuckVoted {
            return "Stuck (\(stuckCount)/\(state.players.count))"
        }
        if stuckCount > 0 {
            return "Stuck? (\(stuckCount)/\(state.players.count))"
        }
        return "Stuck?"
    }

    private func displayName(for id: String) -> String {
        guard id == seatID else { return id }
        return id.caseInsensitiveCompare("You") == .orderedSame ? "You" : "\(id) (You)"
    }

    private func foundationAccessibilityLabel(pile: NertsFoundationPileWire, isLegalTarget: Bool) -> String {
        let top = pile.cards.last?.card.accessibleName ?? pile.suit.playingSuit.spokenName
        let suffix = isLegalTarget ? ". Legal destination." : ""
        return "Shared Ace pile, top card \(top), \(pile.count) cards\(suffix)"
    }
}
