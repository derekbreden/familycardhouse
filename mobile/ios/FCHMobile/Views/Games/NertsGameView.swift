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

    @Environment(TableMenuExtras.self) private var menuExtras: TableMenuExtras?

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

    private func deckColor(for name: String) -> Color {
        HousePalette.deckBackColor(forName: name)
    }

    private var showPeekingScore: Bool {
        !(snapshot.phase == "round_summary" || snapshot.phase == "game_over" || snapshot.finished)
    }

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            ZStack {
                switch snapshot.phase {
                case "round_summary", "game_over":
                    summaryPhase(profile: profile)
                default:
                    if let board = myBoard {
                        activeNertsArena(board: board, size: geo.size, profile: profile)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                if showPeekingScore {
                    PeekingScoreSheetEdge(
                        preview: MultiRoundPadBuilders.nertsPeek(state: state, scores: snapshot.scores, seatID: seatID),
                        compact: profile.isCompact
                    ) {
                        showScoreSheet = true
                    }
                    .padding(.top, profile.isCompact ? 4 : 8)
                }
            }
            .peekingPaperOverlay(isPresented: $showScoreSheet) {
                let built = MultiRoundPadBuilders.nertsPad(state: state, seatID: seatID)
                PaperScorePadView(
                    title: "Nerts Score Pad",
                    subtitle: "Round \(state.round)",
                    columns: built.columns,
                    rows: built.rows,
                    targetLabel: "to \(state.rules.targetScore)",
                    emptyPrompt: "Scores will be tallied here after Round 1.",
                    compact: profile.isCompact,
                    showSpareLines: state.winners.isEmpty,
                    marginColumnWidth: 34
                )
            }
        }
        .onChange(of: snapshot.phase) { _, newPhase in
            selection = nil
            if newPhase == "round_summary" || newPhase == "game_over" {
                showScoreSheet = false
            }
        }
        .onChange(of: state.round) { _, _ in selection = nil }
        .onChange(of: selectedCards) { previous, current in
            if previous.source == current.source && previous.ids != current.ids { selection = nil }
        }
    }

    // MARK: - Active Real-Time Nerts Parlor Table (ZERO Turn Beacon!)

    private func activeNertsArena(board: NertsPlayerBoardWire, size: CGSize, profile: TableLayoutProfile) -> some View {
        let cardW: CGFloat = profile.isCompact ? 62 : (profile.isLandscape ? 82 : 74)
        let cascadeStep: CGFloat = profile.isCompact ? 22 : (profile.isLandscape ? 26 : 24)

        return VStack(spacing: 0) {
            // Top Opponent Chairs (ZERO turn beacon! Each wears distinct 8-deck swatch + Nerts countdown badge!)
            opponentChairsStrip(profile: profile)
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

            // Bottom Dock: Symmetric 4:3 Self-Chair (NO Turn Beacon, NO duplicate Nerts badge!) + Stock/Waste + Stuck?
            ParlorPlayerDock(
                profile: profile,
                handedness: prefs.handedness,
                selfName: seatID,
                selfVideoState: presence.selfVideoState(isActiveTurn: false),
                selfSeatID: seatID,
                selfStat: "\(board.score) pts",
                isActiveTurn: false,
                nertsCount: nil,
                deckSwatch: deckColor(for: board.deckBack),
                utility: {
                    VStack(alignment: prefs.handedness == .left ? .leading : .trailing, spacing: 6) {
                        if board.stuckVoted {
                            HStack(spacing: 4) {
                                Image(systemName: "hand.raised.fill")
                                    .font(.system(size: 10.5, weight: .bold))
                                Text("Stuck ✓")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(HousePalette.selectedChipInk)
                            .padding(.horizontal, 10)
                            .frame(height: profile.isCompact ? 32 : 34)
                            .background(HousePalette.selectedChipBg, in: Capsule())
                            .overlay(Capsule().strokeBorder(HousePalette.dealerDiscBorder, lineWidth: 1))
                            .accessibilityLabel("Voted stuck")
                        } else if state.legal.canVoteStuck {
                            Button {
                                HouseHaptics.light()
                                onAction(["action": "vote_stuck"])
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "hand.raised")
                                        .font(.system(size: 10.5, weight: .bold))
                                    Text("Stuck?")
                                        .font(.caption.weight(.semibold))
                                }
                                .foregroundStyle(HousePalette.textSecondary)
                                .padding(.horizontal, 10)
                                .frame(height: profile.isCompact ? 32 : 34)
                                .background(HousePalette.chromeBg, in: Capsule())
                                .overlay(Capsule().strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                },
                fan: {
                    stockAndWasteFan(board: board, cardW: profile.isCompact ? 58 : 74, profile: profile)
                }
            )
            .padding(.bottom, profile.isLandscape ? 10 : (profile.isWide ? 14 : 8))
        }
    }

    @ViewBuilder
    private func opponentChairsStrip(profile: TableLayoutProfile) -> some View {
        let chairs = HStack(spacing: profile.isCompact ? 14 : (state.players.count > 4 ? 20 : 36)) {
            ForEach(opponentBoards) { opp in
                TableSeatPod(
                    name: opp.seatID,
                    videoState: presence.videoState(for: opp.seatID, isActiveTurn: false),
                    seatID: opp.seatID,
                    isSelf: false,
                    stat: "\(opp.score) pts",
                    isActiveTurn: false,
                    nertsCount: opp.nertsCount,
                    deckSwatch: deckColor(for: opp.deckBack),
                    callout: opp.stuckVoted ? .subtle("Stuck") : nil,
                    calloutPlacement: .below,
                    compact: profile.isCompact
                )
            }
        }

        if state.players.count > 4 {
            ScrollView(.horizontal, showsIndicators: false) {
                chairs
                    .padding(.horizontal, profile.isWide ? 24 : 12)
            }
        } else {
            HStack(spacing: 0) {
                Spacer(minLength: 4)
                chairs
                Spacer(minLength: 4)
            }
        }
    }

    private func sharedFoundationsStrip(profile: TableLayoutProfile) -> some View {
        let cardW: CGFloat = profile.isCompact ? 50 : (profile.isLandscape ? 66 : 60)
        let canLaunchNewAce = foundationMove(to: nil) != nil

        let river = HStack(spacing: profile.isCompact ? 7 : 11) {
            // Dedicated "+ Ace" slot whenever an Ace can start a new river
            Button {
                playToFoundation(nil)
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
            .disabled(!canLaunchNewAce)

            ForEach(state.foundations) { pile in
                let accepts = foundationMove(to: pile.index) != nil
                if let top = pile.cards.last {
                    let justLanded = state.lastFoundationPlay?.foundationIndex == pile.index
                        && state.lastFoundationPlay?.cardID == top.card.id
                    PlayingCardView(
                        card: top.card.toPitchCard(),
                        prefs: prefs,
                        size: .table,
                        isPlayable: accepts,
                        explicitWidth: cardW,
                        action: accepts ? { playToFoundation(pile.index) } : nil
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: max(5, cardW * 0.10), style: .continuous)
                            .strokeBorder(
                                justLanded ? HousePalette.cardLiftRim : Color.clear,
                                lineWidth: justLanded ? 2.2 : 0
                            )
                    )
                    .shadow(
                        color: justLanded ? HousePalette.cardLiftRim.opacity(0.45) : .clear,
                        radius: justLanded ? 5 : 0
                    )
                    .overlay(alignment: .topTrailing) {
                        if justLanded {
                            Circle()
                                .fill(deckColor(for: top.deckBack))
                                .frame(width: 9, height: 9)
                                .overlay(Circle().strokeBorder(HousePalette.cardIvory, lineWidth: 1.2))
                                .padding(3)
                                .allowsHitTesting(false)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if accepts { dropMark }
                    }
                }
            }
        }
        .padding(.horizontal, profile.isWide ? 24 : 12)
        return ViewThatFits(in: .horizontal) {
            river
            ScrollView(.horizontal, showsIndicators: false) { river }
        }
    }

    private var dropMark: some View {
        Image(systemName: "arrow.down.circle.fill")
            .font(.system(size: 22, weight: .bold))
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, HousePalette.well)
            .padding(3)
            .allowsHitTesting(false)
    }

    private func personalNertsPile(board: NertsPlayerBoardWire, cardW: CGFloat, profile: TableLayoutProfile) -> some View {
        let isSelected = selection == .nerts
        return VStack(spacing: 4) {
            if let top = board.nertsTop {
                let backColor = deckColor(for: board.deckBack)
                ZStack {
                    if board.nertsCount > 2 {
                        NertsCardBackView(color: backColor, width: cardW)
                            .offset(x: -3.5, y: 3.5)
                            .allowsHitTesting(false)
                    }
                    if board.nertsCount > 1 {
                        NertsCardBackView(color: backColor, width: cardW)
                            .offset(x: -1.8, y: 1.8)
                            .allowsHitTesting(false)
                    }
                    PlayingCardView(
                        card: top.toPitchCard(),
                        prefs: prefs,
                        size: .table,
                        displayMode: .fanSideIndex,
                        isPlayable: true,
                        isSelected: isSelected,
                        explicitWidth: cardW,
                        action: { toggle(.nerts) }
                    )
                }
            } else {
                let canShout = state.legal.canCallNerts || board.canCallNerts
                Button {
                    HouseHaptics.success()
                    onAction(["action": "call_nerts"])
                } label: {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(HousePalette.selectedChipBg)
                        .frame(width: cardW, height: cardW * 1.404)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(HousePalette.dealerDiscBorder, lineWidth: 1.2)
                        )
                        .overlay(
                            VStack(spacing: 3) {
                                Image(systemName: "star.fill")
                                    .font(.system(size: profile.isCompact ? 13 : 16, weight: .bold))
                                Text("NERTS!")
                                    .font(.caption.weight(.black))
                            }
                            .foregroundStyle(HousePalette.selectedChipInk)
                        )
                        .shadow(color: Color.black.opacity(0.32), radius: 5, y: 2)
                }
                .buttonStyle(.plain)
                .disabled(!canShout)
            }

            Text("NERTS · \(board.nertsCount)")
                .font(.system(size: 9.5, weight: .black).monospacedDigit())
                .foregroundStyle(board.nertsCount <= 3 ? HousePalette.alertCoral : HousePalette.textSecondary)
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

        return Group {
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
                            explicitWidth: cardW,
                            explicitCornerRadius: profile.isCompact ? 6.5 : 8,
                            action: { handleWorkTap(col: col, cardIndex: idx, pile: pile) }
                        )
                        .overlay(alignment: .bottomTrailing) {
                            if isTop && acceptsDrop { dropMark }
                        }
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
        let backColor = deckColor(for: board.deckBack)
        let fanCards = Array(board.wasteFan.suffix(3))
        let fanStep: CGFloat = profile.isCompact ? 23 : 30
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
                        NertsCardBackView(color: backColor, width: cardW)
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
                                action: isTop ? { toggle(.waste) } : nil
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

    private struct Pick: Equatable {
        let source: NertsSelection?
        let ids: [UInt32]
    }

    private var selectedCards: Pick {
        let cards: [WireCard]
        switch selection {
        case .nerts: cards = [myBoard?.nertsTop].compactMap { $0 }
        case .waste: cards = [myBoard?.wasteFan.last].compactMap { $0 }
        case let .work(col, count):
            let piles = myBoard?.workPiles ?? []
            cards = piles.indices.contains(col) ? Array(piles[col].suffix(count)) : []
        case nil: cards = []
        }
        return Pick(source: selection, ids: cards.map(\.id))
    }

    private func toggle(_ source: NertsSelection) {
        HouseHaptics.selection()
        selection = selection == source ? nil : source
    }

    private func foundationMove(to index: Int?) -> NertsFoundationPlayOption? {
        guard let selection else { return nil }
        return state.legal.foundationPlays.first { $0.foundationIndex == index && matchesSource($0.source, selection) }
    }

    private func playToFoundation(_ index: Int?) {
        guard let play = foundationMove(to: index) else { return }
        selection = nil
        HouseHaptics.medium()
        onAction(play.actionJSON())
    }

    private func handleWorkTap(col: Int, cardIndex: Int?, pile: [WireCard]) {
        if let sel = selection, cardIndex == pile.indices.last,
           let move = matchingWorkMove(from: sel, toCol: col) {
            HouseHaptics.medium()
            onAction(move.actionJSON())
            selection = nil
            return
        }
        guard let cardIndex, !pile.isEmpty else {
            selection = nil
            return
        }
        toggle(.work(col: col, count: pile.count - cardIndex))
    }

    private func matchesSource(_ source: NertsFoundationSourceWire, _ sel: NertsSelection) -> Bool {
        switch (source, sel) {
        case (.nerts, .nerts), (.waste, .waste): return true
        case let (.work(c1), .work(c2, count)): return c1 == c2 && count == 1
        default: return false
        }
    }

    private func summaryPhase(profile: TableLayoutProfile) -> some View {
        let built = MultiRoundPadBuilders.nertsPad(state: state, seatID: seatID)
        return ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                if let summary = state.lastRoundSummary {
                    let caller = TableSeatFormatting.displayName(summary.callerSeat, selfSeatID: seatID)
                    Text(snapshot.finished ? "Nerts Match Complete" : "\(caller) Called Nerts!")
                        .font(.system(size: profile.isCompact ? 20 : 24, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)
                }

                PaperScorePadView(
                    title: "Nerts Score Pad",
                    subtitle: "Round \(state.round)",
                    columns: built.columns,
                    rows: built.rows,
                    targetLabel: "to \(state.rules.targetScore)",
                    emptyPrompt: "Scores will be tallied here when someone calls Nerts.",
                    compact: profile.isCompact,
                    showSpareLines: !snapshot.finished,
                    marginColumnWidth: 34
                )

                if state.legal.canNextRound && !snapshot.finished {
                    Button {
                        HouseHaptics.medium()
                        onAction(["action": "next_round"])
                    } label: {
                        Text("Deal Next Round")
                            .frame(maxWidth: profile.isCompact ? .infinity : 260)
                    }
                    .buttonStyle(IvoryCommitButtonStyle(compact: false))
                } else if snapshot.finished, let restart = menuExtras?.onStartNewGame {
                    Button {
                        HouseHaptics.medium()
                        restart()
                    } label: {
                        Text("Play Again")
                            .frame(maxWidth: profile.isCompact ? .infinity : 260)
                    }
                    .buttonStyle(IvoryCommitButtonStyle(compact: false))
                }
            }
            .frame(maxWidth: 560)
            .padding(profile.isWide ? 22 : 14)
        }
    }
}

/// Engraved card back matching `CardBackView` across all 8 distinct Nerts player deck colors.
private struct NertsCardBackView: View {
    let color: Color
    var width: CGFloat = 58

    private var height: CGFloat { width * 1.404 }
    private var radius: CGFloat { max(4, width * 0.12) }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(HousePalette.cardIvory)

            RoundedRectangle(cornerRadius: max(2.5, radius - 2.2), style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [color, color.opacity(0.76)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .padding(max(2.2, width * 0.055))

            RoundedRectangle(cornerRadius: max(2, radius - 3.6), style: .continuous)
                .strokeBorder(HousePalette.cardIvory.opacity(0.55), lineWidth: 0.85)
                .padding(max(4, width * 0.10))

            Canvas { ctx, size in
                let inset = max(5, size.width * 0.13)
                let rect = CGRect(
                    x: inset,
                    y: inset,
                    width: max(4, size.width - inset * 2),
                    height: max(4, size.height - inset * 2)
                )
                let step = max(6, size.width * 0.16)
                var lattice = Path()
                var x = rect.minX - rect.height
                while x < rect.maxX + rect.height {
                    lattice.move(to: CGPoint(x: x, y: rect.minY))
                    lattice.addLine(to: CGPoint(x: x + rect.height, y: rect.maxY))
                    lattice.move(to: CGPoint(x: x + rect.height, y: rect.minY))
                    lattice.addLine(to: CGPoint(x: x, y: rect.maxY))
                    x += step
                }
                ctx.clip(to: Path(roundedRect: rect, cornerRadius: max(2, radius - 4)))
                ctx.stroke(lattice, with: .color(HousePalette.cardIvory.opacity(0.24)), lineWidth: 0.65)
            }

            ZStack {
                Circle()
                    .fill(color)
                    .frame(width: width * 0.34, height: width * 0.34)
                Circle()
                    .strokeBorder(HousePalette.cardIvory.opacity(0.72), lineWidth: 0.9)
                    .frame(width: width * 0.34, height: width * 0.34)
                Image(systemName: "suit.spade.fill")
                    .font(.system(size: width * 0.14, weight: .bold))
                    .foregroundStyle(HousePalette.cardIvory.opacity(0.88))
            }
        }
        .frame(width: width, height: height)
        .shadow(color: Color.black.opacity(0.32), radius: 3, y: 2)
    }
}
