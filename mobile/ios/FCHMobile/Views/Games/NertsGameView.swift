import SwiftUI
import FCHMobileCore

/// Phase 2 Sunday Parlor Arc — Nerts (Real-Time Multiplayer Solitaire).
/// ZERO turn beacon (simultaneous play!), opponent 4:3 chairs showing deck-back color swatch
/// + bold Nerts countdown badge (`13` → `1` crimson), shared center Ace foundation rivers,
/// personal Nerts pile, 4 `.cascadeTopStrip` vertical work columns, and 3-card overlapped
/// horizontal Waste fan beside your symmetric 4:3 Self-Chair.
struct NertsGameView: View {
    let snapshot: SeatViewSnapshot
    let state: NertsSeatState
    let seatID: String
    let isSolo: Bool
    let presence: TablePresenceContext
    let prefs: PersonalPrefs
    let onAction: (JSONValue) -> Void

    private enum NertsSelection: Equatable {
        case nerts
        case waste
        case work(col: Int, count: Int)
    }

    @State private var selection: NertsSelection? = nil
    @State private var showScoreSheet = false

    private var myBoard: NertsPlayerBoardWire? {
        state.board(for: seatID)
    }

    private var opponentBoards: [NertsPlayerBoardWire] {
        state.players.filter { $0.seatID != seatID }
    }

    private func deckStyle(for name: String) -> DeckBackStyle {
        switch name.lowercased() {
        case "midnight", "blue", "navy": return .midnight
        case "pine", "green", "emerald": return .pine
        case "ochre", "gold", "amber": return .ochre
        default: return .burgundy
        }
    }

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            VStack(spacing: 0) {
                floatingStatusBar(profile: profile)

                switch snapshot.phase {
                case "round_summary", "game_over":
                    summaryPhase(profile: profile)
                default:
                    if let board = myBoard {
                        activeNertsArena(board: board, size: geo.size, profile: profile)
                    }
                }
            }
        }
        .sheet(isPresented: $showScoreSheet) {
            NertsScoreSheet(state: state, seatID: seatID)
                .preferredColorScheme(.dark)
        }
    }

    // MARK: - Quiet Floating Top Status Strip (ZERO Gold Border!)

    private func floatingStatusBar(profile: TableLayoutProfile) -> some View {
        HStack(spacing: 8) {
            Text("Round \(state.round) · Simultaneous")
                .font(.system(size: profile.isCompact ? 12 : 13.5, weight: .semibold))
                .foregroundStyle(HousePalette.textSecondary)
                .padding(.leading, 2)

            Spacer(minLength: 6)

            if let board = myBoard, state.legal.canVoteStuck {
                Button {
                    HouseHaptics.light()
                    onAction(["action": "vote_stuck"])
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: board.stuckVoted ? "hand.raised.fill" : "hand.raised")
                            .font(.system(size: 10.5, weight: .bold))
                        Text(board.stuckVoted ? "Stuck ✓" : "Stuck?")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(board.stuckVoted ? HousePalette.selectedChipInk : HousePalette.textSecondary)
                    .padding(.horizontal, 10)
                    .frame(height: profile.isCompact ? 30 : 34)
                    .background(board.stuckVoted ? HousePalette.selectedChipBg : HousePalette.chromeBg, in: Capsule())
                    .overlay(Capsule().strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            TableScorePill(
                text: "Score \(myBoard?.score ?? (snapshot.scores[seatID] ?? 0))",
                compact: profile.isCompact,
                action: { showScoreSheet = true }
            )
        }
        .padding(.horizontal, profile.isWide ? 18 : 12)
        .padding(.top, 2)
        .padding(.bottom, 4)
    }

    // MARK: - Active Real-Time Nerts Parlor Table (ZERO Turn Beacon!)

    private func activeNertsArena(board: NertsPlayerBoardWire, size: CGSize, profile: TableLayoutProfile) -> some View {
        let cardW: CGFloat = profile.isCompact ? 62 : (profile.isLandscape ? 82 : 74)
        let cascadeStep: CGFloat = profile.isCompact ? 22 : (profile.isLandscape ? 26 : 24)

        return VStack(spacing: 0) {
            // Top Opponent Chairs (ZERO turn beacon! Each wears deck swatch + Nerts countdown badge!)
            HStack(spacing: profile.isCompact ? 14 : 36) {
                Spacer(minLength: 4)
                ForEach(opponentBoards) { opp in
                    TableSeatPod(
                        name: opp.seatID,
                        videoState: presence.videoState(for: opp.seatID, isActiveTurn: false),
                        seatID: opp.seatID,
                        isSelf: false,
                        stat: "\(opp.score) pts",
                        isActiveTurn: false,
                        nertsCount: opp.nertsCount,
                        deckSwatch: HousePalette.deckBackColor(for: deckStyle(for: opp.deckBack)),
                        callout: opp.stuckVoted ? .subtle("Stuck") : nil,
                        calloutPlacement: .below,
                        compact: profile.isCompact
                    )
                }
                Spacer(minLength: 4)
            }
            .padding(.top, 2)

            // Shared Center Ace Foundation Rivers
            sharedFoundationsStrip(profile: profile)
                .padding(.vertical, profile.isCompact ? 8 : 12)

            // Personal Nerts Tableau: Nerts Pile + 4 Vertical `.cascadeTopStrip` Work Columns
            HStack(alignment: .top, spacing: profile.isCompact ? 6 : 16) {
                // Personal Nerts Pile (leftmost)
                personalNertsPile(board: board, cardW: cardW, profile: profile)

                // 4 Vertical Cascade Work Columns (`.cascadeTopStrip`!)
                ForEach(0..<min(4, board.workPiles.count), id: \.self) { col in
                    workColumn(col: col, pile: board.workPiles[col], cardW: cardW, step: cascadeStep, profile: profile)
                }
            }
            .padding(.horizontal, profile.isCompact ? 8 : 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            // Bottom Dock: Symmetric 4:3 Self-Chair (NO Turn Beacon!) + Stock + 3-Card Overlapped Waste Fan
            HStack(alignment: .bottom, spacing: profile.isCompact ? 10 : 24) {
                TableSeatPod(
                    name: seatID,
                    videoState: presence.selfVideoState(isActiveTurn: false),
                    seatID: seatID,
                    isSelf: true,
                    stat: "\(board.score) pts",
                    isActiveTurn: false,
                    nertsCount: board.nertsCount,
                    deckSwatch: HousePalette.deckBackColor(for: deckStyle(for: board.deckBack)),
                    compact: profile.isCompact
                )

                Spacer(minLength: 4)

                // Stock Flip Pile + 3-Card Overlapped Horizontal Waste Fan
                stockAndWasteFan(board: board, cardW: profile.isCompact ? 58 : 74, profile: profile)

                Spacer(minLength: 4)

                if state.legal.canCallNerts || board.canCallNerts {
                    Button {
                        HouseHaptics.success()
                        onAction(["action": "call_nerts"])
                    } label: {
                        Label("NERTS!", systemImage: "star.fill")
                    }
                    .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                } else if let sel = selection, let fPlay = matchingFoundationPlay(for: sel) {
                    Button("→ Center") {
                        HouseHaptics.medium()
                        onAction(fPlay.actionJSON())
                        selection = nil
                    }
                    .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                }
            }
            .padding(.horizontal, profile.isWide ? 24 : 12)
            .padding(.bottom, profile.isLandscape ? 10 : 12)
        }
    }

    private func sharedFoundationsStrip(profile: TableLayoutProfile) -> some View {
        let cardW: CGFloat = profile.isCompact ? 50 : (profile.isLandscape ? 66 : 60)
        let canLaunchNewAce = state.legal.foundationPlays.contains(where: { $0.foundationIndex == nil })

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: profile.isCompact ? 7 : 11) {
                // Dedicated "+ Ace" slot whenever an Ace can start a new river
                Button {
                    handleNewAceTap()
                } label: {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(canLaunchNewAce ? HousePalette.selectedChipBg.opacity(0.16) : HousePalette.chromeBg)
                        .frame(width: cardW, height: cardW * 1.404)
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(
                                    canLaunchNewAce ? HousePalette.cardLiftRim : HousePalette.chromeHairline,
                                    style: StrokeStyle(lineWidth: canLaunchNewAce ? 1.8 : 1, dash: [4, 3])
                                )
                        )
                        .overlay(
                            VStack(spacing: 2) {
                                Text("A")
                                    .font(.system(size: profile.isCompact ? 18 : 22, weight: .heavy, design: .rounded))
                                Text("NEW")
                                    .font(.system(size: 8.5, weight: .bold))
                            }
                            .foregroundStyle(canLaunchNewAce ? HousePalette.textPrimary : HousePalette.textMuted)
                        )
                }
                .buttonStyle(.plain)

                ForEach(state.foundations) { pile in
                    let accepts = state.legal.foundationPlays.contains(where: { $0.foundationIndex == pile.index })
                    Button {
                        handleFoundationTap(pileIndex: pile.index)
                    } label: {
                        if let top = pile.cards.last {
                            PlayingCardView(
                                card: top.card.toPitchCard(),
                                prefs: prefs,
                                size: .table,
                                isSelected: false,
                                isWinnerHighlighted: accepts,
                                explicitWidth: cardW
                            )
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, profile.isWide ? 24 : 12)
            .frame(maxWidth: .infinity)
        }
    }

    private func personalNertsPile(board: NertsPlayerBoardWire, cardW: CGFloat, profile: TableLayoutProfile) -> some View {
        let isSelected = selection == .nerts
        return VStack(spacing: 4) {
            Text("NERTS · \(board.nertsCount)")
                .font(.system(size: 9.5, weight: .black).monospacedDigit())
                .foregroundStyle(board.nertsCount <= 3 ? HousePalette.alertCoral : HousePalette.textSecondary)

            if let top = board.nertsTop {
                PlayingCardView(
                    card: top.toPitchCard(),
                    prefs: prefs,
                    size: .table,
                    displayMode: .fanSideIndex,
                    isPlayable: true,
                    isSelected: isSelected,
                    explicitWidth: cardW,
                    action: { handleNertsTap() }
                )
            } else {
                Button {
                    onAction(["action": "call_nerts"])
                } label: {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(HousePalette.selectedChipBg)
                        .frame(width: cardW, height: cardW * 1.404)
                        .overlay(
                            Text("NERTS!")
                                .font(.caption.weight(.black))
                                .foregroundStyle(HousePalette.selectedChipInk)
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func workColumn(
        col: Int,
        pile: [WireCard],
        cardW: CGFloat,
        step: CGFloat,
        profile: TableLayoutProfile
    ) -> some View {
        let cardH = cardW * 1.404
        let stackH = cardH + CGFloat(max(0, pile.count - 1)) * step
        let acceptsDrop = selection.flatMap { sel in matchingWorkMove(from: sel, toCol: col) } != nil

        return VStack(spacing: 4) {
            Text("Col \(col + 1)")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(HousePalette.textMuted)

            if pile.isEmpty {
                Button {
                    handleWorkTap(col: col, cardIndex: nil, pile: pile)
                } label: {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(acceptsDrop ? HousePalette.cardLiftRim.opacity(0.24) : HousePalette.chromeBg)
                        .frame(width: cardW, height: cardH)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(
                                    acceptsDrop ? HousePalette.cardLiftRim : HousePalette.chromeHairline,
                                    style: StrokeStyle(lineWidth: acceptsDrop ? 1.8 : 1, dash: [4, 3])
                                )
                        )
                }
                .buttonStyle(.plain)
            } else {
                ZStack(alignment: .top) {
                    ForEach(Array(pile.enumerated()), id: \.element.id) { idx, card in
                        let isTop = idx == pile.count - 1
                        let isSelected: Bool = {
                            if case let .work(sCol, sCount) = selection, sCol == col {
                                return idx >= pile.count - sCount
                            }
                            return false
                        }()
                        PlayingCardView(
                            card: card.toPitchCard(),
                            prefs: prefs,
                            size: .table,
                            displayMode: .cascadeTopStrip,
                            isPlayable: true,
                            isSelected: isSelected,
                            isWinnerHighlighted: isTop && acceptsDrop,
                            explicitWidth: cardW,
                            explicitCornerRadius: profile.isCompact ? 6.5 : 8,
                            action: { handleWorkTap(col: col, cardIndex: idx, pile: pile) }
                        )
                        .offset(y: CGFloat(idx) * step)
                        .zIndex(Double(idx))
                    }
                }
                .frame(width: cardW, height: stackH, alignment: .top)
            }
        }
    }

    /// Stock Flip Deck + authentic 3-Card Overlapped Horizontal Waste Fan!
    private func stockAndWasteFan(board: NertsPlayerBoardWire, cardW: CGFloat, profile: TableLayoutProfile) -> some View {
        let style = deckStyle(for: board.deckBack)
        let fanCards = Array(board.wasteFan.suffix(3))
        let fanStep: CGFloat = profile.isCompact ? 18 : 24
        let fanW = cardW + CGFloat(max(0, fanCards.count - 1)) * fanStep

        return HStack(alignment: .center, spacing: profile.isCompact ? 10 : 14) {
            // Flip Stock
            Button {
                HouseHaptics.light()
                selection = nil
                onAction(["action": "flip_stock"])
            } label: {
                VStack(spacing: 3) {
                    if board.stockCount > 0 {
                        CardBackView(style: style, width: cardW)
                    } else {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(HousePalette.chromeHairline, style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                            .frame(width: cardW, height: cardW * 1.404)
                            .overlay(
                                Image(systemName: "arrow.clockwise")
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(HousePalette.textSecondary)
                            )
                    }
                    Text("Stock \(board.stockCount)")
                        .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(HousePalette.textSecondary)
                }
            }
            .buttonStyle(.plain)
            .disabled(!state.legal.canFlipStock)

            // 3-Card Overlapped Horizontal Waste Fan
            VStack(spacing: 3) {
                ZStack(alignment: .leading) {
                    if fanCards.isEmpty {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(HousePalette.chromeHairline, lineWidth: 1)
                            .frame(width: cardW, height: cardW * 1.404)
                    } else {
                        ForEach(Array(fanCards.enumerated()), id: \.element.id) { idx, card in
                            let isTop = idx == fanCards.count - 1
                            PlayingCardView(
                                card: card.toPitchCard(),
                                prefs: prefs,
                                size: .table,
                                displayMode: .fanSideIndex,
                                isPlayable: isTop,
                                isSelected: isTop && selection == .waste,
                                explicitWidth: cardW,
                                directionalShadowX: -4,
                                action: isTop ? { handleWasteTap() } : nil
                            )
                            .offset(x: CGFloat(idx) * fanStep)
                            .zIndex(Double(idx))
                        }
                    }
                }
                .frame(width: max(cardW, fanW), height: cardW * 1.404, alignment: .leading)

                Text("Waste \(board.wasteCount)")
                    .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(HousePalette.textSecondary)
            }
        }
    }

    // MARK: - Nerts Fast-Tap Interactions

    private func matchingFoundationPlay(for sel: NertsSelection) -> NertsFoundationPlayOption? {
        switch sel {
        case .nerts:
            return state.legal.foundationPlays.first(where: { $0.source == .nerts })
        case .waste:
            return state.legal.foundationPlays.first(where: { $0.source == .waste })
        case .work(let col, let count) where count == 1:
            return state.legal.foundationPlays.first(where: { $0.source == .work(col) })
        default:
            return nil
        }
    }

    private func matchingWorkMove(from sel: NertsSelection, toCol: Int) -> NertsWorkMoveOption? {
        switch sel {
        case .nerts:
            return state.legal.workMoves.first(where: { $0.source == .nerts && $0.destCol == toCol })
        case .waste:
            return state.legal.workMoves.first(where: { $0.source == .waste && $0.destCol == toCol })
        case .work(let srcCol, let count):
            return state.legal.workMoves.first(where: { $0.source == .work(col: srcCol, count: count) && $0.destCol == toCol })
        }
    }

    private func handleNertsTap() {
        if selection == .nerts {
            if let play = state.legal.foundationPlays.first(where: { $0.source == .nerts }) {
                HouseHaptics.medium()
                onAction(play.actionJSON())
            }
            selection = nil
            return
        }
        // Fast one-tap auto-launch if playable directly to center foundation!
        if let play = state.legal.foundationPlays.first(where: { $0.source == .nerts }) {
            HouseHaptics.medium()
            onAction(play.actionJSON())
            selection = nil
        } else {
            HouseHaptics.selection()
            selection = .nerts
        }
    }

    private func handleWasteTap() {
        if selection == .waste {
            selection = nil
            return
        }
        if let play = state.legal.foundationPlays.first(where: { $0.source == .waste }) {
            HouseHaptics.medium()
            onAction(play.actionJSON())
            selection = nil
        } else {
            HouseHaptics.selection()
            selection = .waste
        }
    }

    private func handleNewAceTap() {
        if let sel = selection,
           let play = state.legal.foundationPlays.first(where: { $0.foundationIndex == nil && matchesSource($0.source, sel) })
        {
            HouseHaptics.medium()
            onAction(play.actionJSON())
            selection = nil
            return
        }
        if let anyAce = state.legal.foundationPlays.first(where: { $0.foundationIndex == nil }) {
            HouseHaptics.medium()
            onAction(anyAce.actionJSON())
            selection = nil
        }
    }

    private func handleFoundationTap(pileIndex: Int) {
        if let sel = selection,
           let play = state.legal.foundationPlays.first(where: { $0.foundationIndex == pileIndex && matchesSource($0.source, sel) })
        {
            HouseHaptics.medium()
            onAction(play.actionJSON())
            selection = nil
            return
        }
        if let direct = state.legal.foundationPlays.first(where: { $0.foundationIndex == pileIndex }) {
            HouseHaptics.medium()
            onAction(direct.actionJSON())
            selection = nil
        }
    }

    private func handleWorkTap(col: Int, cardIndex: Int?, pile: [WireCard]) {
        if let sel = selection, let move = matchingWorkMove(from: sel, toCol: col) {
            HouseHaptics.medium()
            onAction(move.actionJSON())
            selection = nil
            return
        }
        guard let cardIndex, !pile.isEmpty else {
            selection = nil
            return
        }
        let count = pile.count - cardIndex
        if count == 1, let play = state.legal.foundationPlays.first(where: { $0.source == .work(col) }) {
            HouseHaptics.medium()
            onAction(play.actionJSON())
            selection = nil
            return
        }
        HouseHaptics.selection()
        let nextSel = NertsSelection.work(col: col, count: count)
        selection = (selection == nextSel) ? nil : nextSel
    }

    private func matchesSource(_ source: NertsFoundationSourceWire, _ sel: NertsSelection) -> Bool {
        switch (source, sel) {
        case (.nerts, .nerts), (.waste, .waste): return true
        case let (.work(c1), .work(c2, count)): return c1 == c2 && count == 1
        default: return false
        }
    }

    private func summaryPhase(profile: TableLayoutProfile) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                if let summary = state.lastRoundSummary {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Round \(summary.round) · \(summary.callerSeat) called Nerts!")
                            .font(.system(size: 20, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)
                        ForEach(summary.seatScores, id: \.seatID) { row in
                            HStack {
                                Text(row.seatID == seatID ? "\(row.seatID) (You)" : row.seatID)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(HousePalette.textPrimary)
                                Spacer()
                                Text("+\(row.foundationCards) / -\(row.remainingNerts * 2)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(HousePalette.textSecondary)
                                Text("\(row.cumulativeScore)")
                                    .font(.subheadline.weight(.bold).monospacedDigit())
                                    .foregroundStyle(HousePalette.textPrimary)
                                    .frame(width: 44, alignment: .trailing)
                            }
                        }
                    }
                    .padding(18)
                    .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                }

                if state.legal.canNextRound {
                    Button {
                        HouseHaptics.medium()
                        onAction(["action": "next_round"])
                    } label: {
                        Text("Deal Next Round")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(IvoryCommitButtonStyle(compact: false))
                }
            }
            .frame(maxWidth: 480)
            .padding(20)
        }
    }
}

private struct NertsScoreSheet: View {
    let state: NertsSeatState
    let seatID: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackgroundView()
                VStack(spacing: 10) {
                    ForEach(state.players) { p in
                        HStack {
                            Text(p.seatID == seatID ? "\(p.seatID) (You)" : p.seatID)
                                .font(.headline)
                                .foregroundStyle(HousePalette.textPrimary)
                            Spacer()
                            Text("\(p.score) / \(state.rules.targetScore)")
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(HousePalette.textSecondary)
                        }
                        .padding(14)
                        .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 12))
                    }
                    Spacer()
                }
                .padding()
            }
            .navigationTitle("Nerts Scores")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
