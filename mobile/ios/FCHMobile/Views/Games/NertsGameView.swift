import SwiftUI
import FCHMobileCore

/// Phase 2 Sunday Parlor Arc — Nerts (Real-Time Multiplayer Solitaire).
/// ZERO turn beacon (simultaneous play!), opponent 4:3 chairs showing deck-back color swatch
/// + bold Nerts countdown badge (`13` → `1` crimson), shared center Ace foundation rivers with
/// collapsed `A..K` King stacks, Pitch-elevated warm-stock playable rim ONLY on cards with a real
/// legal move, 2nd-tap & swipe-up instant foundation commit, full-column work drop targets,
/// adaptive work-column cascade preventing dock collisions, and compact iPhone Landscape layout.
struct NertsGameView: View {
    @Environment(\.tableSeats) private var tableSeats
    let snapshot: SeatViewSnapshot
    let state: NertsSeatState
    let seatID: String
    let isSolo: Bool
    let presence: TablePresenceContext
    let prefs: PersonalPrefs
    let onAction: (JSONValue) -> Void

    @Environment(TableMenuExtras.self) private var menuExtras: TableMenuExtras?
    @Environment(TableToastCenter.self) private var toastCenter: TableToastCenter?

    private enum NertsSelection: Equatable {
        case nerts
        case waste
        case work(col: Int, count: Int)
    }

    @State private var selection: NertsSelection? = nil
    @State private var submittedVersion: UInt64? = nil
    @State private var showScoreSheet = false

    private var isActionLocked: Bool {
        submittedVersion == snapshot.version
    }

    private var myBoard: NertsPlayerBoardWire? {
        state.board(for: seatID)
    }

    private var opponentBoards: [NertsPlayerBoardWire] {
        state.players.filter { $0.seatID != seatID }
    }

    private var showPeekingScore: Bool {
        !(snapshot.phase == "round_summary" || snapshot.phase == "game_over" || snapshot.finished)
    }

    private var activeFoundations: [NertsFoundationPileWire] {
        state.foundations.filter { !isCompletedFoundation($0) }
    }

    private var completedFoundations: [NertsFoundationPileWire] {
        state.foundations.filter { isCompletedFoundation($0) }
    }

    private func isCompletedFoundation(_ pile: NertsFoundationPileWire) -> Bool {
        pile.count >= 13 || pile.topRank == .king
    }

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if selection != nil {
                            selection = nil
                        }
                    }

                switch snapshot.phase {
                case "round_summary", "game_over":
                    summaryPhase(profile: profile)
                default:
                    if let board = myBoard {
                        if profile.isPhoneLandscape {
                            phoneLandscapeNertsArena(board: board, size: geo.size, profile: profile)
                        } else {
                            activeNertsArena(board: board, size: geo.size, profile: profile)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                if showPeekingScore {
                    PeekingScoreSheetEdge(
                        preview: MultiRoundPadBuilders.nertsPeek(state: state, scores: snapshot.scores, seatID: seatID, tableSeats: tableSeats),
                        compact: profile.isCompact
                    ) {
                        showScoreSheet = true
                    }
                    .padding(.top, profile.isCompact ? 4 : 8)
                }
            }
            .peekingPaperOverlay(isPresented: $showScoreSheet) {
                let built = MultiRoundPadBuilders.nertsPad(state: state, seatID: seatID, tableSeats: tableSeats)
                PaperScorePadView(
                    title: "",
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
        .task(id: submittedVersion) {
            guard submittedVersion != nil else { return }
            try? await Task.sleep(for: .milliseconds(1800))
            if !Task.isCancelled {
                submittedVersion = nil
            }
        }
        .onChange(of: snapshot.version) { _, _ in
            submittedVersion = nil
            if let sel = selection, !hasAnyLegalMove(for: sel) {
                selection = nil
            }
        }
        .onChange(of: snapshot.phase) { _, newPhase in
            selection = nil
            submittedVersion = nil
            if newPhase == "round_summary" || newPhase == "game_over" {
                showScoreSheet = false
            }
        }
        .onChange(of: state.round) { _, _ in
            selection = nil
            submittedVersion = nil
        }
        .onChange(of: selectedCards) { previous, current in
            if previous.source == current.source && previous.ids != current.ids { selection = nil }
        }
        .onChange(of: stuckVoteCount) { _, _ in
            postStuckToastIfNeeded()
        }
        .onAppear {
            postStuckToastIfNeeded()
        }
    }

    // MARK: - Active Real-Time Nerts Parlor Table (Portrait & iPad)

    private func activeNertsArena(board: NertsPlayerBoardWire, size: CGSize, profile: TableLayoutProfile) -> some View {
        let hPad: CGFloat = profile.isCompact ? 8 : 20
        let colSpacing: CGFloat = profile.isCompact ? 6 : 16
        let baseCardW: CGFloat = profile.isCompact ? 62 : (profile.isLandscape ? 82 : 74)
        let cardW = max(46, min(baseCardW, floor((size.width - hPad * 2 - colSpacing * 4) / 5.0)))
        let baseCascadeStep: CGFloat = profile.isCompact ? 22 : (profile.isLandscape ? 26 : 24)

        return VStack(spacing: 0) {
            // Top Opponent Chairs (ZERO turn beacon! Top inset protects NertsCountdownBadge, trailing clears peeking score!)
            opponentChairsStrip(profile: profile)
                .padding(.top, 2)

            // Shared Center Ace Foundation Rivers (completed A..K piles collapsed cleanly!)
            sharedFoundationsStrip(profile: profile, width: size.width)
                .padding(.vertical, profile.isCompact ? 6 : 12)

            // Personal Nerts Tableau: dynamically compressed cascadeStep + scroll fallback so 8-12 cards NEVER collide with dock!
            GeometryReader { tableauGeo in
                let maxPileLen = max(1, board.workPiles.map(\.count).max() ?? 1)
                let cardH = cardW * 1.404
                let usableH = max(cardH + 20, tableauGeo.size.height - 34)
                let adaptiveStep: CGFloat = maxPileLen <= 1
                    ? baseCascadeStep
                    : min(baseCascadeStep, max(13, floor((usableH - cardH) / CGFloat(maxPileLen - 1))))
                let maxStackH = cardH + CGFloat(max(0, maxPileLen - 1)) * adaptiveStep + 44

                let row = HStack(alignment: .top, spacing: colSpacing) {
                    personalNertsPile(board: board, cardW: cardW, profile: profile)

                    ForEach(0..<min(4, board.workPiles.count), id: \.self) { col in
                        workColumn(col: col, pile: board.workPiles[col], cardW: cardW, step: adaptiveStep, profile: profile)
                    }
                }
                .padding(.horizontal, hPad)
                .frame(maxWidth: .infinity, alignment: .center)

                if maxStackH > tableauGeo.size.height {
                    ScrollView(.vertical, showsIndicators: false) {
                        row
                            .padding(.top, 26)
                            .padding(.bottom, 8)
                    }
                } else {
                    row
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Bottom Dock: Symmetric 4:3 Self-Chair + Stock/Waste (Stuck lives inside Menu)
            ParlorPlayerDock(
                profile: profile,
                handedness: prefs.handedness,
                selfName: tableSeats.displayName(seatID, selfSeatID: seatID),
                selfVideoState: presence.selfVideoState(isActiveTurn: false),
                selfSeatID: seatID,
                selfStat: "\(board.score) pts",
                isActiveTurn: false,
                nertsCount: nil,
                deckSwatch: board.deckBack,
                utility: {
                    EmptyView()
                },
                fan: {
                    stockAndWasteFan(board: board, cardW: profile.isCompact ? 56 : 74, profile: profile)
                }
            )
            .padding(.bottom, profile.isLandscape ? 10 : (profile.isWide ? 14 : 8))
        }
    }

    // MARK: - Compact iPhone Landscape Layout (`size.height < 470 && width > height`)

    private func phoneLandscapeNertsArena(board: NertsPlayerBoardWire, size: CGSize, profile: TableLayoutProfile) -> some View {
        let rightRailW: CGFloat = min(228, max(188, size.width * 0.28))
        let leftAreaW = max(280, size.width - rightRailW - 24)
        let colSpacing: CGFloat = 5
        let cardW = max(44, min(54, floor((leftAreaW - colSpacing * 4 - 8) / 5.0)))

        return VStack(spacing: 4) {
            opponentChairsStrip(profile: profile)

            HStack(alignment: .top, spacing: 10) {
                // Left Main Zone: Shared Foundations + 5-Column Personal Tableau
                VStack(spacing: 6) {
                    sharedFoundationsStrip(profile: profile, width: leftAreaW)

                    GeometryReader { tableauGeo in
                        let maxPileLen = max(1, board.workPiles.map(\.count).max() ?? 1)
                        let cardH = cardW * 1.404
                        let usableH = max(cardH + 16, tableauGeo.size.height - 32)
                        let adaptiveStep: CGFloat = maxPileLen <= 1
                            ? 18
                            : min(18, max(11, floor((usableH - cardH) / CGFloat(maxPileLen - 1))))
                        let maxStackH = cardH + CGFloat(max(0, maxPileLen - 1)) * adaptiveStep + 42

                        let row = HStack(alignment: .top, spacing: colSpacing) {
                            personalNertsPile(board: board, cardW: cardW, profile: profile)
                            ForEach(0..<min(4, board.workPiles.count), id: \.self) { col in
                                workColumn(col: col, pile: board.workPiles[col], cardW: cardW, step: adaptiveStep, profile: profile)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .center)

                        if maxStackH > tableauGeo.size.height {
                            ScrollView(.vertical, showsIndicators: false) {
                                row
                                    .padding(.top, 26)
                                    .padding(.bottom, 6)
                            }
                        } else {
                            row
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity)

                // Right Rail: Compact Self-Chair + Stock/Waste Fan (Stuck lives inside Menu)
                VStack(alignment: .center, spacing: 8) {
                    TableSeatPod(
                        name: tableSeats.displayName(seatID, selfSeatID: seatID),
                        videoState: presence.selfVideoState(isActiveTurn: false),
                        seatID: seatID,
                        isSelf: true,
                        stat: "\(board.score) pts",
                        isActiveTurn: false,
                        nertsCount: nil,
                        deckSwatch: board.deckBack,
                        compact: true,
                        horizontalCompact: true
                    )

                    Spacer(minLength: 2)

                    stockAndWasteFan(board: board, cardW: 46, profile: profile)
                }
                .frame(width: rightRailW)
                .padding(.bottom, 4)
            }
            .padding(.horizontal, 10)
            .frame(maxHeight: .infinity)
        }
    }

    private var stuckVoteCount: Int {
        state.players.filter(\.stuckVoted).count
    }

    private func postStuckToastIfNeeded() {
        guard stuckVoteCount > 0, snapshot.phase == "playing" else { return }
        let selfVoted = myBoard?.stuckVoted ?? false
        toastCenter?.post(
            key: "nerts:stuck:\(state.round):\(stuckVoteCount):\(selfVoted)",
            title: "\(stuckVoteCount) of \(state.players.count) voted stuck",
            detail: selfVoted ? "Waiting for the rest of the table" : "Open Menu if you’re stuck too",
            tone: .warning,
            duration: 3.6
        )
    }

    @ViewBuilder
    private func opponentChairsStrip(profile: TableLayoutProfile) -> some View {
        let trailingClearance: CGFloat = showPeekingScore ? (profile.isCompact ? 76 : 96) : (profile.isWide ? 24 : 12)
        let chairs = HStack(spacing: profile.isPhoneLandscape ? 10 : (profile.isCompact ? 14 : (state.players.count > 4 ? 20 : 36))) {
            ForEach(opponentBoards) { opp in
                TableSeatPod(
                    name: tableSeats.displayName(opp.seatID, selfSeatID: seatID),
                    videoState: presence.videoState(for: opp.seatID, isActiveTurn: false),
                    seatID: opp.seatID,
                    isSelf: false,
                    stat: "\(opp.score) pts",
                    isActiveTurn: false,
                    nertsCount: opp.nertsCount,
                    deckSwatch: opp.deckBack,
                    callout: opp.stuckVoted ? .subtle("Stuck") : nil,
                    calloutPlacement: .below,
                    compact: profile.isCompact,
                    horizontalCompact: profile.isPhoneLandscape
                )
            }
        }
        // Top inset ensures NertsCountdownBadge (`offset y: -7`) is NEVER clipped inside ScrollView!
        .padding(.top, 8)

        if state.players.count > 4 || (profile.isCompact && opponentBoards.count >= 3) {
            ScrollView(.horizontal, showsIndicators: false) {
                chairs
                    .padding(.leading, profile.isWide ? 24 : 12)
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
    }

    private func sharedFoundationsStrip(profile: TableLayoutProfile, width: CGFloat) -> some View {
        let inset: CGFloat = profile.isWide ? 24 : 12
        let gap: CGFloat = profile.isCompact ? 7 : 11
        let target: CGFloat = profile.isPhoneLandscape ? 42 : (profile.isCompact ? 50 : (profile.isLandscape ? 66 : 60))
        let cardW = min(target, max(42, floor((width - 2 * inset - 4 * gap) / 5)))
        let canLaunchNewAce = foundationMove(to: nil) != nil

        let river = HStack(spacing: gap) {
            // Dedicated "+ Ace" slot whenever an Ace can start a new river
            let aceSlot = RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(canLaunchNewAce ? CardHandTone.blue.opacity(0.24) : HousePalette.chromeBg)
                .frame(width: cardW, height: cardW * 1.404)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(
                            canLaunchNewAce ? CardHandTone.blueHighlight : HousePalette.chromeHairline,
                            style: StrokeStyle(lineWidth: canLaunchNewAce ? 2.0 : 1, dash: [4, 3])
                        )
                )
                .overlay(
                    VStack(spacing: 2) {
                        Text("A")
                            .font(.system(size: profile.isPhoneLandscape ? 15 : (profile.isCompact ? 18 : 22), weight: .heavy, design: .rounded))
                        Text("NEW")
                            .font(.system(size: 8.5, weight: .bold))
                    }
                    .foregroundStyle(canLaunchNewAce ? Color.white : HousePalette.textMuted)
                )

            if canLaunchNewAce {
                Button {
                    playToFoundation(nil)
                } label: {
                    aceSlot
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(DirectTableButtonStyle())
                .accessibilityLabel("Start a foundation with an ace")
            } else {
                aceSlot
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if selection != nil {
                            selection = nil
                        }
                    }
                    .accessibilityLabel("New foundation slot")
            }

            // Active open foundation piles
            ForEach(activeFoundations) { pile in
                let accepts = foundationMove(to: pile.index) != nil
                if let top = pile.cards.last {
                    let justLanded = justPlayed(on: pile)
                    PlayingCardView(
                        card: top.card.toPitchCard(),
                        prefs: prefs,
                        size: .table,
                        isPlayable: accepts,
                        explicitWidth: cardW,
                        useWarmStock: accepts,
                        handTone: accepts ? .choice : nil,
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
                        CardBackView(nerts: top.deckBack, width: min(17, cardW * 0.30))
                            .padding(3)
                            .allowsHitTesting(false)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if accepts { dropMark.accessibilityHidden(true) }
                    }
                    .accessibilityLabel(foundationLabel(top))
                    .accessibilityValue(justLanded ? "Just played" : "")
                }
            }

            // Collapsed finished A..K (13-card) foundation piles so 8-player lanes stay scannable!
            if !completedFoundations.isEmpty {
                HStack(spacing: 5) {
                    ForEach(completedFoundations) { pile in
                        let suitColor = pile.suit.feltTint(highContrast: prefs.highContrast)
                        let justLanded = justPlayed(on: pile)
                        VStack(spacing: 2) {
                            HStack(spacing: 3) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: profile.isCompact ? 10 : 11.5, weight: .bold))
                                    .foregroundStyle(CardHandTone.feltMint)
                                if let top = pile.cards.last {
                                    CardBackView(nerts: top.deckBack, width: profile.isCompact ? 12 : 15)
                                }
                            }
                            Text("K\(pile.suit.symbol)")
                                .font(.system(size: profile.isCompact ? 11.5 : 13, weight: .black, design: .rounded))
                                .foregroundStyle(suitColor)
                        }
                        .frame(width: profile.isCompact ? 34 : 40, height: cardW * 1.15)
                        .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(justLanded ? HousePalette.cardLiftRim : CardHandTone.feltMint.opacity(0.45),
                                              lineWidth: justLanded ? 2.2 : 1)
                        )
                        .shadow(color: justLanded ? HousePalette.cardLiftRim.opacity(0.45) : .clear, radius: 5)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Completed foundation, " + (pile.cards.last.map(foundationLabel) ?? pile.suit.rawValue))
                        .accessibilityValue(justLanded ? "Just played" : "")
                    }
                }
                .padding(.leading, 4)
            }
        }
        .padding(.horizontal, inset)

        return ViewThatFits(in: .horizontal) {
            river
            ScrollView(.horizontal, showsIndicators: false) { river }
        }
    }

    private func justPlayed(on pile: NertsFoundationPileWire) -> Bool {
        guard let last = state.lastFoundationPlay else { return false }
        return last.foundationIndex == pile.index && last.cardID == pile.cards.last?.card.id
    }

    private func foundationLabel(_ top: NertsFoundationCardWire) -> String {
        let owner = tableSeats.displayName(top.ownerSeat, selfSeatID: seatID)
        return "\(top.card.accessibleName), played by \(owner)"
    }

    private var dropMark: some View {
        Image(systemName: "arrow.down.circle.fill")
            .font(.system(size: 20, weight: .bold))
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, CardHandTone.blue)
            .padding(3)
            .allowsHitTesting(false)
    }

    // MARK: - Legal Move Queries for Playable Rim vs. Resting Shade

    private func hasAnyLegalMove(for source: NertsSelection) -> Bool {
        if !foundationPlays(for: source).isEmpty { return true }
        switch source {
        case .nerts:
            return state.legal.workMoves.contains { $0.source == .nerts }
        case .waste:
            return state.legal.workMoves.contains { $0.source == .waste }
        case let .work(col, count):
            return state.legal.workMoves.contains { $0.source == .work(col: col, count: count) }
        }
    }

    private func foundationPlays(for source: NertsSelection) -> [NertsFoundationPlayOption] {
        state.legal.foundationPlays.filter { matchesSource($0.source, source) }
    }

    private func preferredFoundationPlay(for source: NertsSelection) -> NertsFoundationPlayOption? {
        let plays = foundationPlays(for: source)
        guard !plays.isEmpty else { return nil }
        return plays.first(where: { $0.foundationIndex == nil }) ?? plays.first
    }

    private func fireFoundationPlay(_ play: NertsFoundationPlayOption) {
        selection = nil
        HouseHaptics.medium()
        onAction(play.actionJSON())
    }

    private func personalNertsPile(board: NertsPlayerBoardWire, cardW: CGFloat, profile: TableLayoutProfile) -> some View {
        let isSelected = selection == .nerts
        let canMove = hasAnyLegalMove(for: .nerts)
        let quickFoundation = preferredFoundationPlay(for: .nerts)

        return VStack(spacing: 4) {
            if let top = board.nertsTop {
                ZStack {
                    if board.nertsCount > 2 {
                        CardBackView(nerts: board.deckBack, width: cardW)
                            .offset(x: -3.5, y: 3.5)
                            .allowsHitTesting(false)
                    }
                    if board.nertsCount > 1 {
                        CardBackView(nerts: board.deckBack, width: cardW)
                            .offset(x: -1.8, y: 1.8)
                            .allowsHitTesting(false)
                    }
                    NertsSwipeableCard(
                        card: top,
                        prefs: prefs,
                        displayMode: .fanSideIndex,
                        cardWidth: cardW,
                        cornerRadius: profile.isCompact ? 6.5 : 8,
                        tone: canMove ? .choice : .resting,
                        isInteractive: canMove || isSelected,
                        isSelected: isSelected,
                        showFoundationHint: isSelected && quickFoundation != nil,
                        canSwipeUp: quickFoundation != nil,
                        onTap: {
                            handleSourceTap(.nerts, canMove: canMove)
                        },
                        onSwipeUp: {
                            if let play = preferredFoundationPlay(for: .nerts) {
                                fireFoundationPlay(play)
                            }
                        },
                        onInertTap: {
                            if selection != nil {
                                selection = nil
                            }
                        }
                    )
                }
            } else {
                let canShout = state.legal.canCallNerts || board.canCallNerts
                Button {
                    guard canShout, !isActionLocked else { return }
                    submittedVersion = snapshot.version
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
                        .shadow(color: Color.black.opacity(canShout ? 0.32 : 0), radius: 5, y: 2)
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(TableControlButtonStyle(cornerRadius: 8))
                .disabled(!canShout || isActionLocked)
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
                let emptySlot = RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(acceptsDrop ? CardHandTone.blue.opacity(0.24) : HousePalette.chromeBg)
                    .frame(width: cardW, height: cardH)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                acceptsDrop ? CardHandTone.blueHighlight : HousePalette.chromeHairline,
                                style: StrokeStyle(lineWidth: acceptsDrop ? 2.0 : 1, dash: [4, 3])
                            )
                    )
                    .overlay {
                        if acceptsDrop { dropMark }
                    }

                if acceptsDrop {
                    Button {
                        handleWorkTap(col: col, cardIndex: nil, pile: pile)
                    } label: {
                        emptySlot
                            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(DirectTableButtonStyle())
                } else {
                    emptySlot
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if selection != nil {
                                selection = nil
                            }
                        }
                }
            } else {
                ZStack(alignment: .top) {
                    ForEach(Array(pile.enumerated()), id: \.element.id) { idx, card in
                        let isTop = idx == pile.count - 1
                        let countFromBottom = pile.count - idx
                        let source = NertsSelection.work(col: col, count: countFromBottom)
                        let isSelected: Bool = {
                            if case let .work(sCol, sCount) = selection, sCol == col {
                                return idx >= pile.count - sCount
                            }
                            return false
                        }()
                        let isSelectionHead: Bool = {
                            if case let .work(sCol, sCount) = selection, sCol == col {
                                return idx == pile.count - sCount
                            }
                            return false
                        }()
                        let canMove = hasAnyLegalMove(for: source)
                        let quickFoundation = isTop ? preferredFoundationPlay(for: source) : nil
                        let isInteractive = canMove || isSelected || acceptsDrop
                        let cardTone: CardHandTone? = canMove ? .choice : (acceptsDrop ? nil : .resting)

                        NertsSwipeableCard(
                            card: card,
                            prefs: prefs,
                            displayMode: .cascadeTopStrip,
                            cardWidth: cardW,
                            cornerRadius: profile.isCompact ? 6.5 : 8,
                            tone: cardTone,
                            isInteractive: isInteractive,
                            isSelected: isSelected,
                            showFoundationHint: isSelectionHead && isTop && quickFoundation != nil,
                            canSwipeUp: quickFoundation != nil,
                            onTap: {
                                handleWorkTap(col: col, cardIndex: idx, pile: pile)
                            },
                            onSwipeUp: {
                                if let play = preferredFoundationPlay(for: source) {
                                    fireFoundationPlay(play)
                                }
                            },
                            onInertTap: {
                                if selection != nil {
                                    selection = nil
                                }
                            }
                        )
                        .overlay(alignment: .bottomTrailing) {
                            if isTop && acceptsDrop { dropMark }
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: profile.isCompact ? 6.5 : 8, style: .continuous)
                                .strokeBorder(isTop && acceptsDrop ? CardHandTone.blueHighlight : Color.clear, lineWidth: 2)
                                .allowsHitTesting(false)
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
        let fanCards = Array(board.wasteFan.suffix(3))
        let fanStep: CGFloat = profile.isPhoneLandscape ? 18 : (profile.isCompact ? 22 : 30)
        let fanW = cardW + CGFloat(max(0, fanCards.count - 1)) * fanStep
        let wasteCanMove = hasAnyLegalMove(for: .waste)
        let wasteQuickFoundation = preferredFoundationPlay(for: .waste)

        return HStack(alignment: .center, spacing: profile.isCompact ? 10 : 14) {
            // Flip Stock
            Button {
                guard state.legal.canFlipStock else { return }
                HouseHaptics.light()
                selection = nil
                onAction(["action": "flip_stock"])
            } label: {
                VStack(spacing: 3) {
                    if board.stockCount > 0 {
                        CardBackView(nerts: board.deckBack, width: cardW)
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
                .opacity(state.legal.canFlipStock ? 1.0 : 0.45)
                .contentShape(Rectangle())
            }
            .buttonStyle(DirectTableButtonStyle())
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
                            if isTop {
                                NertsSwipeableCard(
                                    card: card,
                                    prefs: prefs,
                                    displayMode: .fanSideIndex,
                                    cardWidth: cardW,
                                    cornerRadius: profile.isCompact ? 6.5 : 8,
                                    tone: wasteCanMove ? .choice : .resting,
                                    isInteractive: wasteCanMove || selection == .waste,
                                    isSelected: selection == .waste,
                                    showFoundationHint: selection == .waste && wasteQuickFoundation != nil,
                                    canSwipeUp: wasteQuickFoundation != nil,
                                    directionalShadowX: -4,
                                    onTap: {
                                        handleSourceTap(.waste, canMove: wasteCanMove)
                                    },
                                    onSwipeUp: {
                                        if let play = preferredFoundationPlay(for: .waste) {
                                            fireFoundationPlay(play)
                                        }
                                    },
                                    onInertTap: {
                                        if selection != nil {
                                            selection = nil
                                        }
                                    }
                                )
                                .offset(x: CGFloat(idx) * fanStep)
                                .zIndex(Double(idx))
                            } else {
                                PlayingCardView(
                                    card: card.toPitchCard(),
                                    prefs: prefs,
                                    size: .table,
                                    displayMode: .fanSideIndex,
                                    isPlayable: false,
                                    explicitWidth: cardW,
                                    useWarmStock: true,
                                    handTone: .resting,
                                    directionalShadowX: -4
                                )
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    if selection != nil {
                                        selection = nil
                                    }
                                }
                                .offset(x: CGFloat(idx) * fanStep)
                                .zIndex(Double(idx))
                            }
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

    // MARK: - Nerts Fast-Tap & Swipe-Up Interactions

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

    /// 2nd tap auto-commits an unambiguous Ace-to-new-foundation or open-foundation play!
    /// If no foundation play exists, 2nd tap deselects cleanly.
    private func handleSourceTap(_ source: NertsSelection, canMove: Bool) {
        if selection == source {
            if let play = preferredFoundationPlay(for: source) {
                fireFoundationPlay(play)
            } else {
                HouseHaptics.selection()
                selection = nil
            }
            return
        }
        guard canMove else {
            selection = nil
            return
        }
        HouseHaptics.selection()
        selection = source
    }

    private func foundationMove(to index: Int?) -> NertsFoundationPlayOption? {
        guard let selection else { return nil }
        return state.legal.foundationPlays.first { $0.foundationIndex == index && matchesSource($0.source, selection) }
    }

    private func playToFoundation(_ index: Int?) {
        guard let play = foundationMove(to: index) else { return }
        fireFoundationPlay(play)
    }

    /// When a card is already selected and can legally drop onto `col`, tapping ANY card
    /// in `col` (or empty `col`) executes the work drop instead of abandoning the pick!
    private func handleWorkTap(col: Int, cardIndex: Int?, pile: [WireCard]) {
        if let sel = selection,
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
        let source = NertsSelection.work(col: col, count: pile.count - cardIndex)
        handleSourceTap(source, canMove: hasAnyLegalMove(for: source))
    }

    private func matchesSource(_ source: NertsFoundationSourceWire, _ sel: NertsSelection) -> Bool {
        switch (source, sel) {
        case (.nerts, .nerts), (.waste, .waste): return true
        case let (.work(c1), .work(c2, count)): return c1 == c2 && count == 1
        default: return false
        }
    }

    private func summaryPhase(profile: TableLayoutProfile) -> some View {
        let built = MultiRoundPadBuilders.nertsPad(state: state, seatID: seatID, tableSeats: tableSeats)
        return VStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: profile.isCompact ? 10 : 18) {
                    ForEach(opponentBoards) { opp in
                        TableSeatPod(
                            name: tableSeats.displayName(opp.seatID, selfSeatID: seatID),
                            videoState: presence.videoState(for: opp.seatID, isActiveTurn: false),
                            seatID: opp.seatID,
                            isSelf: false,
                            stat: "\(opp.score) pts",
                            isActiveTurn: false,
                            nertsCount: nil,
                            deckSwatch: opp.deckBack,
                            compact: true,
                            horizontalCompact: profile.isPhoneLandscape
                        )
                    }
                    if let board = myBoard {
                        TableSeatPod(
                            name: tableSeats.displayName(seatID, selfSeatID: seatID),
                            videoState: presence.selfVideoState(isActiveTurn: false),
                            seatID: seatID,
                            isSelf: true,
                            stat: "\(board.score) pts",
                            isActiveTurn: false,
                            nertsCount: nil,
                            deckSwatch: board.deckBack,
                            compact: true,
                            horizontalCompact: profile.isPhoneLandscape
                        )
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    if let summary = state.lastRoundSummary {
                        let caller = tableSeats.displayName(summary.callerSeat, selfSeatID: seatID)
                        Text(snapshot.finished ? "Nerts Match Complete" : "\(caller) Called Nerts!")
                            .font(.system(size: profile.isCompact ? 20 : 24, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)
                    }

                    PaperScorePadView(
                        title: "",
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
                            guard !isActionLocked else { return }
                            submittedVersion = snapshot.version
                            HouseHaptics.medium()
                            onAction(["action": "next_round"])
                        } label: {
                            Text("Deal Next Round")
                                .frame(maxWidth: profile.isCompact ? .infinity : 260)
                        }
                        .buttonStyle(IvoryCommitButtonStyle(compact: false))
                        .disabled(isActionLocked)
                    } else if snapshot.finished, let restart = menuExtras?.onStartNewGame {
                        DealAgainButton(restart: restart)
                    }
                }
                .frame(maxWidth: state.players.count >= 6 ? 760 : 560)
                .padding(profile.isWide ? 22 : 14)
            }
        }
    }
}

// MARK: - Nerts Pitch-Elevated Card (Zero -6pt Shift, Playable Rim, Swipe-Up Foundation Commit)

private struct NertsSwipeableCard: View {
    let card: WireCard
    let prefs: PersonalPrefs
    let displayMode: CardDisplayMode
    let cardWidth: CGFloat
    let cornerRadius: CGFloat
    let tone: CardHandTone?
    let isInteractive: Bool
    let isSelected: Bool
    let showFoundationHint: Bool
    let canSwipeUp: Bool
    var directionalShadowX: CGFloat = 0
    let onTap: () -> Void
    let onSwipeUp: () -> Void
    let onInertTap: () -> Void

    @GestureState private var isGestureActive = false
    @State private var dragOffset: CGFloat = 0
    @State private var isSwipingUp = false
    @State private var suppressNextTap = false

    private var cardHeight: CGFloat { cardWidth * 1.404 }
    private var tabHeight: CGFloat { 23 }

    private func isUpwardSwipe(_ t: CGSize) -> Bool {
        -t.height > abs(t.width) * 1.15 && t.height < -14
    }

    private func commitsSwipe(_ t: CGSize) -> Bool {
        -t.height > max(36, abs(t.width) * 1.15)
    }

    var body: some View {
        let showTab = showFoundationHint && !isSwipingUp
        let marked = isSelected || (canSwipeUp && isSwipingUp && -dragOffset > 36)
        let tabRadius = min(7, cardWidth * 0.12)

        Group {
            if isInteractive {
                Button {
                    if suppressNextTap {
                        suppressNextTap = false
                        return
                    }
                    onTap()
                } label: {
                    VStack(spacing: -2) {
                        if showTab {
                            Text("↑ Play")
                                .font(.system(size: min(12, max(9.5, cardWidth * 0.21)), weight: .bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                                .foregroundStyle(.white)
                                .frame(width: cardWidth, height: tabHeight)
                                .background(
                                    UnevenRoundedRectangle(
                                        topLeadingRadius: tabRadius,
                                        bottomLeadingRadius: 0,
                                        bottomTrailingRadius: 0,
                                        topTrailingRadius: tabRadius,
                                        style: .continuous
                                    )
                                    .fill(CardHandTone.blue)
                                )
                        }

                        PlayingCardView(
                            card: card.toPitchCard(),
                            prefs: prefs,
                            size: .table,
                            displayMode: displayMode,
                            isPlayable: tone == .choice,
                            isDimmed: false,
                            isSelected: marked,
                            explicitWidth: cardWidth,
                            explicitCornerRadius: cornerRadius,
                            useWarmStock: true,
                            handTone: tone,
                            directionalShadowX: directionalShadowX
                        )
                    }
                    .contentShape(
                        CardWithTabShape(
                            cardWidth: cardWidth,
                            cardHeight: cardHeight,
                            tabWidth: showTab ? cardWidth : 0,
                            tabHeight: showTab ? tabHeight : 0,
                            alignTrailing: false
                        )
                    )
                }
                .buttonStyle(DirectTableButtonStyle())
                .simultaneousGesture(
                    DragGesture(minimumDistance: 14, coordinateSpace: .global)
                        .updating($isGestureActive) { _, active, _ in active = true }
                        .onChanged { value in
                            let t = value.translation
                            if isUpwardSwipe(t) {
                                if !isSwipingUp {
                                    isSwipingUp = true
                                    suppressNextTap = true
                                }
                                dragOffset = t.height
                            } else if isSwipingUp {
                                if t.height < -6 && -t.height > abs(t.width) * 0.85 {
                                    dragOffset = t.height
                                } else {
                                    isSwipingUp = false
                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                                        dragOffset = 0
                                    }
                                }
                            }
                        }
                        .onEnded { value in
                            let committed = isSwipingUp && commitsSwipe(value.translation)
                            isSwipingUp = false
                            if committed {
                                dragOffset = 0
                                onSwipeUp()
                            } else {
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                                    dragOffset = 0
                                }
                            }
                            DispatchQueue.main.async {
                                suppressNextTap = false
                            }
                        },
                    including: canSwipeUp ? .all : .subviews
                )
                .onChange(of: isGestureActive) { _, active in
                    if !active && (isSwipingUp || dragOffset != 0) {
                        isSwipingUp = false
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            dragOffset = 0
                        }
                        DispatchQueue.main.async {
                            suppressNextTap = false
                        }
                    }
                }
                .offset(y: canSwipeUp ? dragOffset : 0)
                .frame(width: cardWidth, height: cardHeight, alignment: .bottom)
            } else {
                PlayingCardView(
                    card: card.toPitchCard(),
                    prefs: prefs,
                    size: .table,
                    displayMode: displayMode,
                    isPlayable: false,
                    isDimmed: false,
                    isSelected: false,
                    explicitWidth: cardWidth,
                    explicitCornerRadius: cornerRadius,
                    useWarmStock: true,
                    handTone: tone,
                    directionalShadowX: directionalShadowX
                )
                .contentShape(Rectangle())
                .onTapGesture { onInertTap() }
                .frame(width: cardWidth, height: cardHeight, alignment: .bottom)
            }
        }
        .onChange(of: canSwipeUp) { _, canSwipe in
            if !canSwipe && (isSwipingUp || dragOffset != 0 || suppressNextTap) {
                isSwipingUp = false
                dragOffset = 0
                suppressNextTap = false
            }
        }
        .onChange(of: isInteractive) { _, interactive in
            if !interactive && (isSwipingUp || dragOffset != 0 || suppressNextTap) {
                isSwipingUp = false
                dragOffset = 0
                suppressNextTap = false
            }
        }
    }
}
