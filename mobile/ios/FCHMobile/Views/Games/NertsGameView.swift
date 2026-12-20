import SwiftUI
import FCHMobileCore

/// Native SwiftUI game table for simultaneous real-time Nerts.
/// Compact 3-band tabletop (Opponent Race Strip, Shared Center Ace Piles, Personal Nerts + Draw-3 Stock/Waste,
/// and 4 Alternating-Color Work Columns) engineered to fit cleanly on iPhone (393x852) and expand on iPad (834x1194).
struct NertsGameView: View {
    let snapshot: SeatViewSnapshot
    let state: NertsSeatState
    let seatID: String
    let isSolo: Bool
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

    private var opponents: [NertsPlayerBoardWire] {
        state.players.filter { $0.seatID != (myBoard?.seatID ?? seatID) }
    }

    var body: some View {
        GeometryReader { geo in
            let isWide = geo.size.width >= 620
            Group {
                if snapshot.phase == "round_summary" {
                    roundSummaryStage(isWide: isWide)
                } else if let board = myBoard {
                    playingStage(board: board, size: geo.size, isWide: isWide)
                } else {
                    Text("Preparing Nerts table…")
                        .font(.subheadline)
                        .foregroundStyle(HousePalette.textSecondary)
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

    // MARK: - Playing Stage (3-Band Layout)

    private func playingStage(board: NertsPlayerBoardWire, size: CGSize, isWide: Bool) -> some View {
        let selectedFoundationPlays = legalFoundationPlays(for: selection)
        let selectedWorkMoves = legalWorkMoves(for: selection)
        let legalFoundationIndices = Set(selectedFoundationPlays.compactMap(\.foundationIndex))
        let legalDestCols = Set(selectedWorkMoves.map(\.destCol))
        let anyAcePlayable = state.legal.foundationPlays.contains { $0.foundationIndex == nil }
        let selectedCanStartAce = selectedFoundationPlays.contains { $0.foundationIndex == nil }
        let cardSize: PlayingCardView.CardSize = isWide ? .preview : .table

        return VStack(spacing: isWide ? 12 : 7) {
            // Opponent Race Strip
            opponentRaceStrip(myBoard: board, isWide: isWide)

            // Band 1 — Shared Center Ace Piles
            sharedAcePilesBand(
                legalIndices: legalFoundationIndices,
                anyAcePlayable: anyAcePlayable,
                selectedCanStartAce: selectedCanStartAce,
                cardSize: isWide ? .table : .crest,
                isWide: isWide
            )
            .padding(.horizontal, isWide ? 24 : 12)

            // 1-Line Plain-Language Helper + 1-Tap Send to Center Shortcut
            helperBar(
                board: board,
                selectedFoundationPlays: selectedFoundationPlays,
                isWide: isWide
            )
            .padding(.horizontal, isWide ? 24 : 12)

            // Band 2 — Your Nerts Pile + Draw-3 Stock & Waste + Stuck?
            nertsAndStockBand(
                board: board,
                cardSize: cardSize,
                isWide: isWide
            )
            .padding(.horizontal, isWide ? 24 : 12)

            // Band 3 — 4 Work Columns (Alternating Colors, Descending)
            workColumnsBand(
                board: board,
                legalDestCols: legalDestCols,
                cardSize: cardSize,
                availableHeight: size.height,
                isWide: isWide
            )
            .padding(.horizontal, isWide ? 24 : 12)
            .padding(.bottom, isWide ? 12 : 6)
        }
        .frame(maxWidth: isWide ? 820 : .infinity)
    }

    // MARK: - Top Opponent Race Strip

    private func opponentRaceStrip(myBoard: NertsPlayerBoardWire, isWide: Bool) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: isWide ? 10 : 6) {
                ForEach(opponents) { opp in
                    let isClose = opp.nertsCount <= 3
                    HStack(spacing: 4) {
                        if isSolo {
                            Image(systemName: "cpu")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(HousePalette.textMuted)
                        }
                        Text(opp.seatID)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(HousePalette.textPrimary)
                            .lineLimit(1)

                        Text("\(opp.nertsCount) left")
                            .font(.caption2.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(isClose ? HousePalette.brassInk : HousePalette.textPrimary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule().fill(isClose ? HousePalette.alertCoral : HousePalette.raised)
                            )

                        if opp.stuckVoted {
                            Text("Stuck")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(HousePalette.brass)
                        }
                    }
                    .padding(.horizontal, isWide ? 10 : 7)
                    .padding(.vertical, 5)
                    .background(HousePalette.well.opacity(0.76), in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(
                            isClose ? HousePalette.alertCoral.opacity(0.65) : HousePalette.hairline,
                            lineWidth: 1
                        )
                    )
                }

                // Compact personal match score pill
                Text("Score: \(myBoard.score)")
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(HousePalette.brass)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(HousePalette.well.opacity(0.70), in: Capsule())
                    .overlay(Capsule().strokeBorder(HousePalette.brass.opacity(0.35), lineWidth: 1))
            }
            .padding(.horizontal, isWide ? 24 : 12)
        }
    }

    // MARK: - Band 1: Shared Center Ace Piles

    private func sharedAcePilesBand(
        legalIndices: Set<Int>,
        anyAcePlayable: Bool,
        selectedCanStartAce: Bool,
        cardSize: PlayingCardView.CardSize,
        isWide: Bool
    ) -> some View {
        let slotW: CGFloat = isWide ? 68 : 52
        let slotH: CGFloat = slotW * 1.40

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Shared Ace Piles")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HousePalette.textPrimary)

                Spacer(minLength: 6)

                Text(
                    state.foundations.isEmpty
                        ? "Build A → K together (+1 pt each)"
                        : "\(state.foundations.count) active · +1 pt each"
                )
                .font(.caption2.weight(.semibold))
                .foregroundStyle(HousePalette.textMuted)
                .monospacedDigit()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: isWide ? 12 : 8) {
                    // Always keep a clear Ace destination slot visible (pulsing brass when you hold an Ace)
                    playAceSlot(
                        isActive: anyAcePlayable,
                        isSelectedMatch: selectedCanStartAce,
                        width: max(slotW + 14, isWide ? 82 : 70),
                        height: slotH
                    )

                    // Active shared Ace piles (avoid `.disabled(true)` on PlayingCardView so ivory stock stays crisp!)
                    ForEach(state.foundations) { pile in
                        let isSelectedDest = legalIndices.contains(pile.index)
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

                            // Crisp stack count badge
                            Text("\(pile.count)")
                                .font(.system(size: 10, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(isSelectedDest ? HousePalette.brassInk : HousePalette.textPrimary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(
                                    Capsule().fill(isSelectedDest ? HousePalette.brass : HousePalette.well.opacity(0.92))
                                )
                                .overlay(
                                    Capsule().strokeBorder(
                                        isSelectedDest ? Color.white.opacity(0.3) : HousePalette.hairlineStrong,
                                        lineWidth: 0.8
                                    )
                                )
                                .offset(x: 4, y: -4)
                        }
                        .padding(4)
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
                                    lineWidth: isSelectedDest ? 2.4 : 1.2
                                )
                        )
                        .shadow(
                            color: isSelectedDest ? HousePalette.brass.opacity(0.42) : .clear,
                            radius: isSelectedDest ? 8 : 0,
                            x: 0,
                            y: 0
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
                }
                .padding(.vertical, 5)
                .padding(.horizontal, 3)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(HousePalette.well.opacity(0.70), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    (selectedCanStartAce || !legalIndices.isEmpty)
                        ? HousePalette.brass.opacity(0.55)
                        : HousePalette.hairline,
                    lineWidth: 1
                )
        )
    }

    private func playAceSlot(isActive: Bool, isSelectedMatch: Bool, width: CGFloat, height: CGFloat) -> some View {
        let glow = isSelectedMatch || isActive

        return Button {
            handleNewAceSlotTap()
        } label: {
            VStack(spacing: 4) {
                Image(systemName: glow ? "plus.circle.fill" : "suit.spade")
                    .font(.system(size: glow ? 19 : 16, weight: .bold))
                    .foregroundStyle(glow ? HousePalette.brass : HousePalette.textMuted)

                Text(glow ? "+ Play Ace Here" : "Ace Starts Pile")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(glow ? HousePalette.brass : HousePalette.textMuted)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, 4)
            }
            .frame(width: width, height: height)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        glow
                            ? HousePalette.brass.opacity(acePulse ? 0.24 : 0.13)
                            : HousePalette.baizeEdge.opacity(0.45)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(
                        glow ? HousePalette.brass : HousePalette.hairlineStrong,
                        style: StrokeStyle(lineWidth: glow ? 2.2 : 1, dash: glow ? [] : [4, 4])
                    )
            )
            .shadow(
                color: glow ? HousePalette.brass.opacity(acePulse ? 0.45 : 0.18) : .clear,
                radius: glow ? 8 : 0,
                x: 0,
                y: 0
            )
        }
        .buttonStyle(.plain)
        .disabled(!isActive)
        .accessibilityLabel(isActive ? "Play Ace here to start a new shared Ace pile" : "Empty Ace slot")
    }

    // MARK: - 1-Line Contextual Helper Bar

    private func helperBar(
        board: NertsPlayerBoardWire,
        selectedFoundationPlays: [NertsFoundationPlayOption],
        isWide: Bool
    ) -> some View {
        let selectedLabel = selectedCard(in: board)?.shortLabel

        return HStack(spacing: 8) {
            if state.legal.canCallNerts {
                Image(systemName: "sparkles")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HousePalette.brass)
                Text("Your Nerts pile is empty — tap CALL NERTS! now")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HousePalette.brass)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } else if let label = selectedLabel {
                Image(systemName: "hand.tap.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HousePalette.brass)
                Text("Tap a glowing pile to move \(label)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(HousePalette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Spacer(minLength: 4)

                if let quickPlay = selectedFoundationPlays.first {
                    Button {
                        HouseHaptics.medium()
                        clearSelection()
                        onAction(quickPlay.actionJSON())
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.caption2.weight(.bold))
                            Text("Send to Center")
                                .font(.caption.weight(.bold))
                        }
                        .foregroundStyle(HousePalette.brassInk)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(HousePalette.brass, in: Capsule())
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        HouseHaptics.light()
                        clearSelection()
                    } label: {
                        Text("Cancel")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(HousePalette.textSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(HousePalette.raised, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text("Tap a card, then tap any glowing destination — empty your Nerts pile first")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(HousePalette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }

            if selectedLabel == nil {
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(HousePalette.well.opacity(0.76), in: Capsule())
        .overlay(
            Capsule().strokeBorder(
                (selectedLabel != nil || state.legal.canCallNerts)
                    ? HousePalette.brass.opacity(0.45)
                    : HousePalette.hairline,
                lineWidth: 1
            )
        )
    }

    // MARK: - Band 2: Your Nerts Pile + Draw-3 Stock & Waste + Stuck?

    private func nertsAndStockBand(
        board: NertsPlayerBoardWire,
        cardSize: PlayingCardView.CardSize,
        isWide: Bool
    ) -> some View {
        let deckBack = deckBackStyle(for: board)
        let nertsSelected = (selection == .nerts)
        let wasteSelected = (selection == .waste)
        let nertsHasMove = state.legal.foundationPlays.contains { $0.source == .nerts }
            || state.legal.workMoves.contains { $0.source == .nerts }
        let wasteHasMove = state.legal.foundationPlays.contains { $0.source == .waste }
            || state.legal.workMoves.contains { $0.source == .waste }
        let stockCardW: CGFloat = isWide ? 72 : 64
        let nertsBackW: CGFloat = isWide ? 72 : 66
        let stuckCount = state.players.filter(\.stuckVoted).count

        return HStack(alignment: .center, spacing: isWide ? 16 : 8) {
            // Left: Personal Nerts Pile (or glowing CALL NERTS! button)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("Nerts Pile")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(HousePalette.textPrimary)

                    Text("\(board.nertsCount) left")
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(board.nertsCount <= 3 ? HousePalette.brassInk : HousePalette.brass)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(
                            Capsule().fill(
                                board.nertsCount <= 3 ? HousePalette.brass : HousePalette.raised
                            )
                        )
                }

                if state.legal.canCallNerts {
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
                        }
                        .foregroundStyle(HousePalette.brassInk)
                        .frame(width: isWide ? 150 : 116, height: isWide ? 98 : 90)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(HousePalette.brass)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.40), lineWidth: 1.5)
                        )
                        .shadow(color: HousePalette.brass.opacity(acePulse ? 0.60 : 0.28), radius: 14, x: 0, y: 4)
                    }
                    .buttonStyle(.plain)
                } else {
                    HStack(spacing: isWide ? 12 : 8) {
                        Button {
                            handleNertsTap(board: board)
                        } label: {
                            ZStack {
                                if board.nertsCount > 2 {
                                    PlayingCardBackView(style: deckBack, width: nertsBackW)
                                        .offset(x: -6, y: 5)
                                }
                                if board.nertsCount > 1 {
                                    PlayingCardBackView(style: deckBack, width: nertsBackW)
                                        .offset(x: -3, y: 2.5)
                                }
                                if let top = board.nertsTop {
                                    PlayingCardView(
                                        card: top.toPitchCard(),
                                        prefs: prefs,
                                        size: cardSize,
                                        isWinnerHighlighted: nertsSelected
                                    )
                                    .offset(y: nertsSelected ? -4 : 0)
                                }
                            }
                            .padding(.leading, 6)
                            .padding(.bottom, 5)
                            .overlay(alignment: .topLeading) {
                                if nertsHasMove && !nertsSelected {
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

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Empty to win")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(HousePalette.textSecondary)
                                .fixedSize(horizontal: true, vertical: false)
                            if nertsHasMove {
                                Text("Playable")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(HousePalette.brass)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, isWide ? 16 : 9)
            .padding(.vertical, 8)
            .frame(maxWidth: isWide ? .infinity : nil, alignment: .leading)
            .background(HousePalette.well.opacity(0.68), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        (nertsSelected || state.legal.canCallNerts)
                            ? HousePalette.brass
                            : HousePalette.hairline,
                        lineWidth: (nertsSelected || state.legal.canCallNerts) ? 1.8 : 1
                    )
            )

            if !isWide {
                Spacer(minLength: 0)
            }

            // Right: Stock (Draw 3) + Waste Fan + Stuck? Pill
            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 6) {
                    Text("Stock & Waste")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(HousePalette.textPrimary)

                    // Compact Stuck? vote pill
                    Button {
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
                        .padding(.vertical, 3)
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

                HStack(alignment: .center, spacing: isWide ? 16 : 9) {
                    // Draw-3 Stock pile with crisp single-line Draw pill + top-right count badge
                    Button {
                        guard state.legal.canFlipStock else { return }
                        HouseHaptics.light()
                        clearSelection()
                        onAction(["action": "flip_stock"])
                    } label: {
                        ZStack {
                            if board.stockCount > 0 {
                                PlayingCardBackView(style: deckBack, width: stockCardW)
                            } else {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(
                                        state.legal.canFlipStock ? HousePalette.brass : HousePalette.hairlineStrong,
                                        style: StrokeStyle(lineWidth: 1.4, dash: [4, 4])
                                    )
                                    .frame(width: stockCardW, height: stockCardW * 1.40)
                                    .overlay(
                                        VStack(spacing: 3) {
                                            Image(systemName: "arrow.clockwise")
                                                .font(.subheadline.weight(.bold))
                                                .foregroundStyle(
                                                    state.legal.canFlipStock ? HousePalette.brass : HousePalette.textMuted
                                                )
                                            Text(board.wasteCount > 0 ? "Recycle" : "Empty")
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(
                                                    state.legal.canFlipStock ? HousePalette.brass : HousePalette.textMuted
                                                )
                                        }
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
                                    .background(HousePalette.brass, in: Capsule())
                                    .offset(x: 4, y: -4)
                            }
                        }
                        .overlay(alignment: .bottom) {
                            if board.stockCount > 0 {
                                Text("Draw \(state.rules.flipCount)")
                                    .font(.system(size: 10, weight: .bold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(HousePalette.textPrimary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(HousePalette.well.opacity(0.94), in: Capsule())
                                    .overlay(Capsule().strokeBorder(HousePalette.brass.opacity(0.55), lineWidth: 0.8))
                                    .offset(y: 5)
                            }
                        }
                        .padding(.bottom, 5)
                    }
                    .buttonStyle(.plain)
                    .disabled(!state.legal.canFlipStock)
                    .accessibilityLabel(
                        board.stockCount > 0
                            ? "Stock pile, \(board.stockCount) cards. Tap to draw \(state.rules.flipCount)."
                            : "Recycle waste pile back into stock"
                    )

                    // Fanned Waste pile (up to 3 visible cards, top card selectable)
                    wasteFanView(
                        board: board,
                        cardSize: cardSize,
                        isSelected: wasteSelected,
                        hasMove: wasteHasMove,
                        isWide: isWide
                    )
                }
            }
            .padding(.horizontal, isWide ? 16 : 9)
            .padding(.vertical, 8)
            .frame(maxWidth: isWide ? .infinity : nil, alignment: .trailing)
            .background(HousePalette.well.opacity(0.68), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(wasteSelected ? HousePalette.brass : HousePalette.hairline, lineWidth: wasteSelected ? 1.8 : 1)
            )
        }
    }

    private func wasteFanView(
        board: NertsPlayerBoardWire,
        cardSize: PlayingCardView.CardSize,
        isSelected: Bool,
        hasMove: Bool,
        isWide: Bool
    ) -> some View {
        let visibleFan = Array(board.wasteFan.suffix(3))
        let fanStep: CGFloat = isWide ? 18 : 13
        let baseW: CGFloat = isWide ? 70 : 66
        let baseH: CGFloat = baseW * 1.40

        return Button {
            handleWasteTap(board: board)
        } label: {
            if visibleFan.isEmpty {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        HousePalette.hairline,
                        style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                    )
                    .frame(width: baseW, height: baseH)
                    .overlay(
                        Text("Waste")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(HousePalette.textMuted)
                    )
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
                    width: baseW + CGFloat(max(0, visibleFan.count - 1)) * fanStep,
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

    // MARK: - Band 3: 4 Work Columns

    private func workColumnsBand(
        board: NertsPlayerBoardWire,
        legalDestCols: Set<Int>,
        cardSize: PlayingCardView.CardSize,
        availableHeight: CGFloat,
        isWide: Bool
    ) -> some View {
        let maxPileLen = board.workPiles.map(\.count).max() ?? 1
        // Adaptive vertical cascade so rank + suit corner indices stay clear on iPhone and iPad.
        let cardStepY: CGFloat = {
            if isWide {
                return maxPileLen > 7 ? 26 : 33
            }
            if maxPileLen > 8 { return 21 }
            if maxPileLen > 6 { return 24 }
            return 29
        }()

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Work Columns")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HousePalette.textPrimary)
                Spacer()
                Text("Alternating colors · Descending")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(HousePalette.textMuted)
            }

            ScrollView(.vertical, showsIndicators: false) {
                HStack(alignment: .top, spacing: isWide ? 16 : 8) {
                    ForEach(0..<4, id: \.self) { col in
                        let pile = board.workPiles.indices.contains(col) ? board.workPiles[col] : []
                        let isDest = legalDestCols.contains(col)
                        workColumnView(
                            col: col,
                            pile: pile,
                            isLegalDestination: isDest,
                            cardSize: cardSize,
                            cardStepY: cardStepY,
                            isWide: isWide
                        )
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 10)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func workColumnView(
        col: Int,
        pile: [WireCard],
        isLegalDestination: Bool,
        cardSize: PlayingCardView.CardSize,
        cardStepY: CGFloat,
        isWide: Bool
    ) -> some View {
        let estCardH: CGFloat = (cardSize == .preview ? 96 : 92) * (prefs.indexSize == .extraLarge ? 1.09 : 1.03)
        let stackHeight: CGFloat = pile.isEmpty
            ? estCardH
            : estCardH + CGFloat(max(0, pile.count - 1)) * cardStepY

        return VStack(spacing: 5) {
            ZStack(alignment: .top) {
                if pile.isEmpty {
                    Button {
                        handleWorkCardTap(col: col, cardIndex: nil, pile: pile)
                    } label: {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(
                                isLegalDestination
                                    ? HousePalette.brass.opacity(0.18)
                                    : HousePalette.well.opacity(0.48)
                            )
                            .frame(maxWidth: isWide ? 96 : 74)
                            .frame(height: estCardH)
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(
                                        isLegalDestination ? HousePalette.brass : HousePalette.hairline,
                                        style: StrokeStyle(lineWidth: isLegalDestination ? 2.2 : 1, dash: isLegalDestination ? [] : [5, 5])
                                    )
                            )
                            .overlay(
                                Text(isLegalDestination ? "Place Here" : "Open")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(isLegalDestination ? HousePalette.brass : HousePalette.textMuted)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(!isLegalDestination)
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
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(isLegalDestination ? HousePalette.brassSoft.opacity(0.65) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(
                                isLegalDestination ? HousePalette.brass : Color.clear,
                                lineWidth: isLegalDestination ? 2.4 : 0
                            )
                    )
                    .shadow(
                        color: isLegalDestination ? HousePalette.brass.opacity(0.35) : .clear,
                        radius: isLegalDestination ? 8 : 0,
                        x: 0,
                        y: 0
                    )
                }
            }

            if isLegalDestination && !pile.isEmpty {
                Button {
                    handleWorkCardTap(col: col, cardIndex: pile.count - 1, pile: pile)
                } label: {
                    Text("Move Here")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(HousePalette.brassInk)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(HousePalette.brass, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Round Summary Stage

    private func roundSummaryStage(isWide: Bool) -> some View {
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
                    .font(.system(size: isWide ? 30 : 24, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)
                    .multilineTextAlignment(.center)

                    if let caller = summary?.callerSeat {
                        Text("\(caller) called NERTS! · Center cards +1, leftover Nerts −2")
                            .font(.subheadline)
                            .foregroundStyle(HousePalette.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.top, 12)

                // Scoring Ledger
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
                        let isBot = isSolo && !isSelf
                        let nertsPenalty = -2 * row.remainingNerts

                        HStack(spacing: 6) {
                            HStack(spacing: 5) {
                                if idx == 0 {
                                    Image(systemName: "crown.fill")
                                        .font(.caption2)
                                        .foregroundStyle(HousePalette.brass)
                                }
                                if isBot {
                                    Image(systemName: "cpu")
                                        .font(.caption2)
                                        .foregroundStyle(HousePalette.textMuted)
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

                Text("Playing to \(state.rules.targetScore) points")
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
            .padding(.horizontal, isWide ? 36 : 16)
            .padding(.bottom, 24)
            .frame(maxWidth: 580)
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
            // Second tap on top work card with a single legal center play sends it right up!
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
            return "Voted Stuck (\(stuckCount)/\(state.players.count))"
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
