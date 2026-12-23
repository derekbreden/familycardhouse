import SwiftUI
import FCHMobileCore

/// Nerts (Real-Time Multiplayer Solitaire, 2–8 players).
/// Simultaneous play (zero turn beacon), opponent 4:3 chairs with deck-back swatches
/// and bold Nerts countdown badges (`13` → `1` crimson), shared center Ace foundation rivers
/// with corner deck-back marks and collapsed `A..K` King stacks, Brand's unbroken continuous-edge
/// warm-gold `Play` tab framing primed cards with zero gap/seam/clipping, clean losing-race
/// rebound on contested foundations, and end-of-round Foundation Homecoming.
struct NertsGameView: View {
    @Environment(\.tableSeats) private var tableSeats
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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

    private struct PendingFoundationAttempt: Equatable {
        let source: NertsSelection
        let cardID: UInt32
        let cardLabel: String
        let foundationIndex: Int?
        let submittedAtVersion: UInt64
    }

    @State private var selection: NertsSelection? = nil
    @State private var primedFoundationTargets: Set<Int?> = []
    @State private var pendingAttempt: PendingFoundationAttempt? = nil
    @State private var reboundingCardID: UInt32? = nil
    @State private var reboundPhaseOffset: CGFloat = 0
    @State private var reboundSettleGlow = false
    @State private var reboundTask: Task<Void, Never>? = nil
    @State private var submittedVersion: UInt64? = nil
    @State private var showScoreSheet = false

    private var isActionLocked: Bool {
        submittedVersion == snapshot.version
    }

    private var isAnyOverlayOpen: Bool {
        showScoreSheet || (menuExtras?.isOverlayPresented ?? false)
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
                        clearSelection()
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
        .task(id: pendingAttempt) {
            guard let attempt = pendingAttempt else { return }
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled, pendingAttempt == attempt else { return }
            pendingAttempt = nil
            if cardAt(attempt.source)?.id == attempt.cardID {
                let winnerSeat = contestedWinnerSeat(for: attempt.foundationIndex)
                clearSelection()
                triggerRaceRebound(cardID: attempt.cardID, cardLabel: attempt.cardLabel, winnerSeat: winnerSeat)
            }
        }
        .onChange(of: snapshot.version) { _, _ in
            submittedVersion = nil
            reconcileAfterStateUpdate()
        }
        .onChange(of: snapshot.phase) { _, newPhase in
            resetTransientState()
            if newPhase == "round_summary" || newPhase == "game_over" {
                showScoreSheet = false
            }
        }
        .onChange(of: state.round) { _, _ in
            resetTransientState()
        }
        .onChange(of: selectedCards) { previous, current in
            if previous.source == current.source && previous.ids != current.ids {
                clearSelection()
            }
        }
        .onChange(of: stuckVoteCount) { _, _ in
            postStuckToastIfNeeded()
        }
        .onAppear {
            postStuckToastIfNeeded()
        }
        .onDisappear {
            reboundTask?.cancel()
            reboundTask = nil
        }
    }

    // MARK: - Selection & Contested-Race Reconciliation

    private func setSelection(_ newSelection: NertsSelection?) {
        selection = newSelection
        if let newSelection {
            primedFoundationTargets = Set(foundationPlays(for: newSelection).map(\.foundationIndex))
        } else {
            primedFoundationTargets = []
        }
    }

    private func clearSelection() {
        selection = nil
        primedFoundationTargets = []
    }

    private func resetTransientState() {
        clearSelection()
        pendingAttempt = nil
        submittedVersion = nil
        reboundTask?.cancel()
        reboundTask = nil
        reboundingCardID = nil
        reboundPhaseOffset = 0
        reboundSettleGlow = false
    }

    private func cardAt(_ source: NertsSelection) -> WireCard? {
        switch source {
        case .nerts:
            return myBoard?.nertsTop
        case .waste:
            return myBoard?.wasteFan.last
        case let .work(col, count):
            guard let piles = myBoard?.workPiles, piles.indices.contains(col), count > 0 else { return nil }
            let pile = piles[col]
            let idx = pile.count - count
            return pile.indices.contains(idx) ? pile[idx] : nil
        }
    }

    private func contestedWinnerSeat(for targetIndex: Int?) -> String? {
        if let last = state.lastFoundationPlay, last.seatID != seatID {
            if targetIndex == nil || last.foundationIndex == targetIndex {
                return last.seatID
            }
        }
        if let idx = targetIndex,
           let pile = state.foundations.first(where: { $0.index == idx }),
           let topOwner = pile.cards.last?.ownerSeat,
           topOwner != seatID {
            return topOwner
        }
        return nil
    }

    private func reconcileAfterStateUpdate() {
        // 1. Check an in-flight foundation commit (2nd tap / swipe-up / target tap)
        if let attempt = pendingAttempt {
            let stillAtSource = cardAt(attempt.source)?.id == attempt.cardID
            if !stillAtSource {
                pendingAttempt = nil
            } else {
                let targetStillLegal = state.legal.foundationPlays.contains {
                    matchesSource($0.source, attempt.source) && $0.foundationIndex == attempt.foundationIndex
                }
                if !targetStillLegal {
                    pendingAttempt = nil
                    clearSelection()
                    let winner = contestedWinnerSeat(for: attempt.foundationIndex)
                    triggerRaceRebound(cardID: attempt.cardID, cardLabel: attempt.cardLabel, winnerSeat: winner)
                    return
                }
            }
        }

        // 2. Check a currently primed card whose contested foundation target was just taken by another chair
        if let sel = selection {
            let currentTargets = Set(foundationPlays(for: sel).map(\.foundationIndex))
            if !primedFoundationTargets.isEmpty && currentTargets.isEmpty {
                let lostCard = cardAt(sel)
                let contestedIdx = primedFoundationTargets.compactMap { $0 }.first
                clearSelection()
                if let lostCard {
                    let winner = contestedWinnerSeat(for: contestedIdx)
                    triggerRaceRebound(cardID: lostCard.id, cardLabel: lostCard.displayShortLabel, winnerSeat: winner)
                }
                return
            }
            if !hasAnyLegalMove(for: sel) {
                clearSelection()
            } else {
                primedFoundationTargets = currentTargets
            }
        }
    }

    private func triggerRaceRebound(cardID: UInt32, cardLabel: String, winnerSeat: String?) {
        reboundTask?.cancel()
        HouseHaptics.soft()

        if let winnerSeat {
            let winner = tableSeats.displayName(winnerSeat, selfSeatID: seatID)
            toastCenter?.post(
                key: "nerts:race:\(snapshot.version):\(cardID):\(winnerSeat)",
                title: "\(winner) got there first",
                detail: "\(cardLabel) stayed in place",
                tone: .info,
                duration: 2.2
            )
        } else {
            toastCenter?.post(
                key: "nerts:race:\(snapshot.version):\(cardID)",
                title: "That pile moved on",
                detail: "\(cardLabel) stayed in place",
                tone: .info,
                duration: 2.0
            )
        }

        reboundingCardID = cardID
        reboundSettleGlow = true
        if reduceMotion {
            reboundPhaseOffset = 0
            reboundTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(550))
                guard !Task.isCancelled else { return }
                reboundSettleGlow = false
                if reboundingCardID == cardID { reboundingCardID = nil }
            }
            return
        }

        reboundPhaseOffset = -18
        reboundTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(35))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.36, dampingFraction: 0.74)) {
                reboundPhaseOffset = 0
            }
            try? await Task.sleep(for: .milliseconds(460))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.24)) {
                reboundSettleGlow = false
            }
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled else { return }
            if reboundingCardID == cardID {
                reboundingCardID = nil
            }
        }
    }

    // MARK: - Active Real-Time Nerts Parlor Table (Uniform Max Videos: Wide 3-Col Perimeter / Portrait Grid)

    private func nertsUniformPod(board: NertsPlayerBoardWire, videoSize: CGSize, compact: Bool) -> some View {
        let isLocal = board.seatID == seatID
        return TableSeatPod(
            name: tableSeats.displayName(board.seatID, selfSeatID: seatID),
            videoState: isLocal
                ? presence.selfVideoState(isActiveTurn: false)
                : presence.videoState(for: board.seatID, isActiveTurn: false),
            seatID: board.seatID,
            isSelf: isLocal,
            stat: "\(board.score) pts",
            isActiveTurn: false,
            nertsCount: isLocal ? nil : board.nertsCount,
            deckSwatch: board.deckBack,
            callout: (!isLocal && board.stuckVoted) ? .subtle("Stuck") : nil,
            calloutPlacement: .below,
            compact: compact,
            videoSize: videoSize
        )
    }

    private func activeNertsArena(board: NertsPlayerBoardWire, size: CGSize, profile: TableLayoutProfile) -> some View {
        let allBoards = opponentBoards + [board]
        let totalSeats = max(1, allBoards.count)
        let isWinged = size.width >= 920 && size.height >= 540

        if isWinged {
            let leftBoards: [NertsPlayerBoardWire]
            let topBoards: [NertsPlayerBoardWire]
            let rightBoards: [NertsPlayerBoardWire]
            switch opponentBoards.count {
            case 0...1:
                leftBoards = [board]
                topBoards = []
                rightBoards = opponentBoards
            case 2:
                leftBoards = [opponentBoards[0], board]
                topBoards = []
                rightBoards = [opponentBoards[1]]
            case 3:
                leftBoards = [opponentBoards[0], board]
                topBoards = []
                rightBoards = [opponentBoards[1], opponentBoards[2]]
            case 4:
                leftBoards = [opponentBoards[0], opponentBoards[1], board]
                topBoards = []
                rightBoards = [opponentBoards[2], opponentBoards[3]]
            case 5:
                leftBoards = [opponentBoards[0], opponentBoards[1], board]
                topBoards = []
                rightBoards = [opponentBoards[2], opponentBoards[3], opponentBoards[4]]
            case 6:
                leftBoards = [opponentBoards[0], opponentBoards[1], board]
                topBoards = [opponentBoards[2]]
                rightBoards = [opponentBoards[3], opponentBoards[4], opponentBoards[5]]
            default:
                leftBoards = [opponentBoards[0], opponentBoards[1], board]
                topBoards = Array(opponentBoards[2..<min(4, opponentBoards.count)])
                rightBoards = Array(opponentBoards.dropFirst(min(4, opponentBoards.count)))
            }
            let maxRows = CGFloat(max(1, max(leftBoards.count, rightBoards.count)))
            let capW: CGFloat = totalSeats >= 7 ? 220 : totalSeats >= 5 ? 232 : 252
            let maxWByH = floor((size.height - 64 - (maxRows - 1) * 18) / maxRows) * (4.0 / 3.0)
            let camW = max(156, min(capW, floor((size.width - 440) / 2), floor(maxWByH)))
            let camSize = CGSize(width: camW, height: round(camW * 0.75))
            let centerW = max(360, size.width - (camW + 24) * 2)
            let colSpacing: CGFloat = 14
            let cardW = max(50, min(80, floor((centerW - 24 - colSpacing * 4) / 5.0)))
            let baseCascadeStep: CGFloat = 24
            let headerH: CGFloat = 16
            let headerGap: CGFloat = 10
            let tabReserve: CGFloat = 30

            return AnyView(
                HStack(spacing: 12) {
                    VStack(spacing: 10) {
                        ForEach(leftBoards) { b in
                            Spacer(minLength: 0)
                            nertsUniformPod(board: b, videoSize: camSize, compact: false)
                            Spacer(minLength: 0)
                        }
                    }
                    .frame(width: camW + 12)
                    .padding(.leading, 10)

                    VStack(spacing: 6) {
                        if !topBoards.isEmpty {
                            HStack(spacing: 24) {
                                ForEach(topBoards) { b in
                                    nertsUniformPod(board: b, videoSize: camSize, compact: false)
                                }
                            }
                            .padding(.top, 4)
                        }

                        sharedFoundationsStrip(profile: profile, width: centerW)
                            .padding(.vertical, 6)

                        GeometryReader { tableauGeo in
                            let maxPileLen = max(1, board.workPiles.map(\.count).max() ?? 1)
                            let cardH = cardW * 1.404
                            let usableH = max(cardH + 18, tableauGeo.size.height - headerH - headerGap - tabReserve - 10)
                            let adaptiveStep: CGFloat = maxPileLen <= 1
                                ? baseCascadeStep
                                : min(baseCascadeStep, max(13, floor((usableH - cardH) / CGFloat(maxPileLen - 1))))
                            let maxStackH = headerH + headerGap + cardH + CGFloat(max(0, maxPileLen - 1)) * adaptiveStep + tabReserve + 12

                            let row = HStack(alignment: .top, spacing: colSpacing) {
                                personalNertsPile(board: board, cardW: cardW, headerH: headerH, headerGap: headerGap, profile: profile)
                                    .zIndex(selection == .nerts ? 60 : 1)

                                ForEach(0..<min(4, board.workPiles.count), id: \.self) { col in
                                    let colSelected: Bool = {
                                        if case let .work(sCol, _) = selection { return sCol == col }
                                        return false
                                    }()
                                    workColumn(col: col, pile: board.workPiles[col], cardW: cardW, step: adaptiveStep, headerH: headerH, headerGap: headerGap, profile: profile)
                                        .zIndex(colSelected ? 60 : 1)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.top, 4)
                            .padding(.bottom, tabReserve + 6)
                            .frame(maxWidth: .infinity, alignment: .center)

                            if maxStackH > tableauGeo.size.height {
                                ScrollView(.vertical, showsIndicators: false) { row }
                            } else {
                                row
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        stockAndWasteFan(board: board, cardW: 72, profile: profile)
                            .padding(.bottom, 10)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    VStack(spacing: 10) {
                        ForEach(rightBoards) { b in
                            Spacer(minLength: 0)
                            nertsUniformPod(board: b, videoSize: camSize, compact: false)
                            Spacer(minLength: 0)
                        }
                    }
                    .frame(width: camW + 12)
                    .padding(.trailing, 10)
                }
            )
        } else {
            let cols: Int = totalSeats <= 2 ? 2 : totalSeats == 3 ? 3 : totalSeats == 4 ? 2 : totalSeats <= 6 ? 3 : 4
            let rows = (totalSeats + cols - 1) / cols
            let gapX: CGFloat = profile.isCompact ? (cols == 4 ? 5 : 8) : 14
            let camW = min(profile.isCompact ? 178 : 260, floor((size.width - 16 - gapX * CGFloat(cols - 1)) / CGFloat(cols)))
            let camH: CGFloat = profile.isCompact
                ? max(78, min(cols == 4 ? 100 : (rows == 2 ? 104 : 122), size.height * (rows == 2 ? 0.12 : 0.145)))
                : min(172, round(camW * 0.72))
            let camSize = CGSize(width: camW, height: camH)
            let gridCols = Array(repeating: GridItem(.fixed(camW), spacing: gapX), count: cols)

            let hPad: CGFloat = profile.isCompact ? 10 : 20
            let colSpacing: CGFloat = profile.isCompact ? 7 : 16
            let baseCardW: CGFloat = profile.isCompact ? 62 : 74
            let cardW = max(46, min(baseCardW, floor((size.width - hPad * 2 - colSpacing * 4) / 5.0)))
            let baseCascadeStep: CGFloat = profile.isCompact ? 22 : 24
            let headerH: CGFloat = 16
            let headerGap: CGFloat = profile.isCompact ? 9 : 12
            let tabReserve: CGFloat = profile.isCompact ? 24 : 30

            return AnyView(
                VStack(spacing: 0) {
                    LazyVGrid(columns: gridCols, spacing: profile.isCompact ? 8 : 12) {
                        ForEach(allBoards) { b in
                            nertsUniformPod(board: b, videoSize: camSize, compact: profile.isCompact)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.top, 4)

                    sharedFoundationsStrip(profile: profile, width: size.width)
                        .padding(.vertical, profile.isCompact ? 5 : 10)

                    GeometryReader { tableauGeo in
                        let maxPileLen = max(1, board.workPiles.map(\.count).max() ?? 1)
                        let cardH = cardW * 1.404
                        let usableH = max(cardH + 18, tableauGeo.size.height - headerH - headerGap - tabReserve - 12)
                        let adaptiveStep: CGFloat = maxPileLen <= 1
                            ? baseCascadeStep
                            : min(baseCascadeStep, max(13, floor((usableH - cardH) / CGFloat(maxPileLen - 1))))
                        let maxStackH = headerH + headerGap + cardH + CGFloat(max(0, maxPileLen - 1)) * adaptiveStep + tabReserve + 14

                        let row = HStack(alignment: .top, spacing: colSpacing) {
                            personalNertsPile(board: board, cardW: cardW, headerH: headerH, headerGap: headerGap, profile: profile)
                                .zIndex(selection == .nerts ? 60 : 1)

                            ForEach(0..<min(4, board.workPiles.count), id: \.self) { col in
                                let colSelected: Bool = {
                                    if case let .work(sCol, _) = selection { return sCol == col }
                                    return false
                                }()
                                workColumn(col: col, pile: board.workPiles[col], cardW: cardW, step: adaptiveStep, headerH: headerH, headerGap: headerGap, profile: profile)
                                    .zIndex(colSelected ? 60 : 1)
                            }
                        }
                        .padding(.horizontal, hPad)
                        .padding(.top, 6)
                        .padding(.bottom, tabReserve + 8)
                        .frame(maxWidth: .infinity, alignment: .center)

                        if maxStackH > tableauGeo.size.height {
                            ScrollView(.vertical, showsIndicators: false) { row }
                        } else {
                            row
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    stockAndWasteFan(board: board, cardW: profile.isCompact ? 58 : 74, profile: profile)
                        .padding(.bottom, profile.isWide ? 14 : 8)
                }
            )
        }
    }

    // MARK: - Compact iPhone Landscape Layout (`size.height < 470 && width > height`)

    private func phoneLandscapeNertsArena(board: NertsPlayerBoardWire, size: CGSize, profile: TableLayoutProfile) -> some View {
        let rightRailW: CGFloat = min(228, max(188, size.width * 0.28))
        let leftAreaW = max(280, size.width - rightRailW - 24)
        let colSpacing: CGFloat = 6
        let cardW = max(44, min(54, floor((leftAreaW - colSpacing * 4 - 12) / 5.0)))
        let headerH: CGFloat = 14
        let headerGap: CGFloat = 8
        let tabReserve: CGFloat = 24

        return VStack(spacing: 4) {
            opponentChairsStrip(profile: profile)

            HStack(alignment: .top, spacing: 10) {
                // Left Main Zone: Shared Foundations + 5-Column Personal Tableau
                VStack(spacing: 6) {
                    sharedFoundationsStrip(profile: profile, width: leftAreaW)

                    GeometryReader { tableauGeo in
                        let maxPileLen = max(1, board.workPiles.map(\.count).max() ?? 1)
                        let cardH = cardW * 1.404
                        let usableH = max(cardH + 14, tableauGeo.size.height - headerH - headerGap - tabReserve - 10)
                        let adaptiveStep: CGFloat = maxPileLen <= 1
                            ? 18
                            : min(18, max(11, floor((usableH - cardH) / CGFloat(maxPileLen - 1))))
                        let maxStackH = headerH + headerGap + cardH + CGFloat(max(0, maxPileLen - 1)) * adaptiveStep + tabReserve + 10

                        let row = HStack(alignment: .top, spacing: colSpacing) {
                            personalNertsPile(board: board, cardW: cardW, headerH: headerH, headerGap: headerGap, profile: profile)
                                .zIndex(selection == .nerts ? 60 : 1)

                            ForEach(0..<min(4, board.workPiles.count), id: \.self) { col in
                                let colSelected: Bool = {
                                    if case let .work(sCol, _) = selection { return sCol == col }
                                    return false
                                }()
                                workColumn(col: col, pile: board.workPiles[col], cardW: cardW, step: adaptiveStep, headerH: headerH, headerGap: headerGap, profile: profile)
                                    .zIndex(colSelected ? 60 : 1)
                            }
                        }
                        .padding(.horizontal, 4)
                        .padding(.top, 4)
                        .padding(.bottom, tabReserve + 6)
                        .frame(maxWidth: .infinity, alignment: .center)

                        if maxStackH > tableauGeo.size.height {
                            ScrollView(.vertical, showsIndicators: false) {
                                row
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
                        horizontalCompact: true,
                        videoSize: CGSize(width: 82, height: 56)
                    )

                    Spacer(minLength: 2)

                    stockAndWasteFan(board: board, cardW: 46, profile: profile)
                }
                .frame(width: rightRailW)
                .padding(.bottom, 6)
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
                    horizontalCompact: profile.isPhoneLandscape,
                    videoSize: profile.isPhoneLandscape ? CGSize(width: 82, height: 56) : nil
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
        let inset: CGFloat = profile.isWide ? 22 : 10
        let gap: CGFloat = profile.isCompact ? 6 : 11
        let target: CGFloat = profile.isPhoneLandscape ? 42 : (profile.isCompact ? 50 : (profile.isLandscape ? 66 : 60))
        // Guarantees 4 open piles + "+ Ace" slot (= 5 slots) fit side-by-side even on a 320px narrow phone!
        let cardW = min(target, max(40, floor((width - 2 * inset - 4 * gap) / 5)))
        let canLaunchNewAce = foundationMove(to: nil) != nil

        let river = HStack(spacing: gap) {
            // Dedicated "+ Ace" slot whenever an Ace can start a new river
            let aceSlot = RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(canLaunchNewAce ? NertsBrand.gold.opacity(0.18) : HousePalette.chromeBg)
                .frame(width: cardW, height: cardW * 1.404)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(
                            canLaunchNewAce ? NertsBrand.gold : HousePalette.chromeHairline,
                            style: StrokeStyle(lineWidth: canLaunchNewAce ? 2.0 : 1, dash: [4, 3])
                        )
                )
                .overlay(
                    VStack(spacing: 2) {
                        Text("A")
                            .font(.system(size: profile.isPhoneLandscape ? 15 : (profile.isCompact ? 18 : 22), weight: .heavy, design: .rounded))
                        Text(canLaunchNewAce ? "Here" : "NEW")
                            .font(.system(size: 8.5, weight: .bold))
                    }
                    .foregroundStyle(canLaunchNewAce ? NertsBrand.gold : HousePalette.textMuted)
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
                        clearSelection()
                    }
                    .accessibilityLabel("New foundation slot")
            }

            // Active open foundation piles
            ForEach(activeFoundations) { pile in
                let accepts = foundationMove(to: pile.index) != nil
                if let top = pile.cards.last {
                    let justLanded = justPlayed(on: pile)
                    let radius = max(5, cardW * 0.096)
                    let cardView = ZStack {
                        NertsCardFaceSurface(
                            card: top.card,
                            prefs: prefs,
                            displayMode: .fanSideIndex,
                            cardWidth: cardW,
                            cornerRadius: radius
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: radius, style: .continuous)
                                .strokeBorder(
                                    justLanded
                                        ? HousePalette.cardLiftRim
                                        : Color(red: 28.0 / 255.0, green: 34.0 / 255.0, blue: 30.0 / 255.0).opacity(0.22),
                                    lineWidth: justLanded ? 2.2 : 0.85
                                )
                        )
                        .shadow(
                            color: justLanded ? HousePalette.cardLiftRim.opacity(0.45) : Color.black.opacity(0.38),
                            radius: justLanded ? 5 : 4,
                            y: 2
                        )
                        .overlay(alignment: .topTrailing) {
                            CardBackView(nerts: top.deckBack, width: min(17, cardW * 0.30))
                                .padding(3)
                                .allowsHitTesting(false)
                        }
                    }
                    .overlay {
                        if accepts {
                            // Brand's outset dashed warm-gold target outline — zero clipping of rank or corner back mark!
                            RoundedRectangle(cornerRadius: radius + 3, style: .continuous)
                                .strokeBorder(NertsBrand.gold, style: StrokeStyle(lineWidth: 2, dash: [5, 3.5]))
                                .padding(-3.5)
                                .allowsHitTesting(false)
                        }
                    }

                    if accepts {
                        Button {
                            playToFoundation(pile.index)
                        } label: {
                            cardView
                                .contentShape(RoundedRectangle(cornerRadius: radius + 3, style: .continuous))
                        }
                        .buttonStyle(DirectTableButtonStyle())
                        .accessibilityLabel(foundationLabel(top))
                        .accessibilityHint("Play selected card here")
                        .accessibilityValue(justLanded ? "Just played" : "")
                    } else {
                        cardView
                            .contentShape(Rectangle())
                            .onTapGesture {
                                clearSelection()
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(foundationLabel(top))
                            .accessibilityValue(justLanded ? "Just played" : "")
                    }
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
                            InlineCardToken(
                                rank: "K",
                                suit: pile.suit.playingSuit,
                                fontSize: profile.isCompact ? 11.5 : 13,
                                weight: .black,
                                design: .rounded,
                                suitSpacing: 1.5,
                                rankColor: suitColor,
                                suitColor: suitColor
                            )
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
        .padding(.vertical, 4)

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

    // MARK: - Legal Move Queries for Playable Rim vs. Resting Shade

    private func workMoves(for source: NertsSelection) -> [NertsWorkMoveOption] {
        switch source {
        case .nerts:
            return state.legal.workMoves.filter { $0.source == .nerts }
        case .waste:
            return state.legal.workMoves.filter { $0.source == .waste }
        case let .work(col, count):
            return state.legal.workMoves.filter { $0.source == .work(col: col, count: count) }
        }
    }

    private func uniqueWorkMove(for source: NertsSelection) -> NertsWorkMoveOption? {
        let moves = workMoves(for: source)
        return moves.count == 1 ? moves.first : nil
    }

    private func hasAnyLegalMove(for source: NertsSelection) -> Bool {
        if !foundationPlays(for: source).isEmpty { return true }
        return !workMoves(for: source).isEmpty
    }

    private func foundationPlays(for source: NertsSelection) -> [NertsFoundationPlayOption] {
        state.legal.foundationPlays.filter { matchesSource($0.source, source) }
    }

    private func preferredFoundationPlay(for source: NertsSelection) -> NertsFoundationPlayOption? {
        let plays = foundationPlays(for: source)
        guard !plays.isEmpty else { return nil }
        return plays.first(where: { $0.foundationIndex == nil }) ?? plays.first
    }

    private func hasDirectCommitAction(for source: NertsSelection) -> Bool {
        preferredFoundationPlay(for: source) != nil || uniqueWorkMove(for: source) != nil
    }

    private func fireFoundationPlay(_ play: NertsFoundationPlayOption, from source: NertsSelection) {
        let card = cardAt(source)
        clearSelection()
        if let card {
            pendingAttempt = PendingFoundationAttempt(
                source: source,
                cardID: card.id,
                cardLabel: card.displayShortLabel,
                foundationIndex: play.foundationIndex,
                submittedAtVersion: snapshot.version
            )
        }
        HouseHaptics.medium()
        onAction(play.actionJSON())
    }

    private func fireWorkMove(_ move: NertsWorkMoveOption) {
        clearSelection()
        HouseHaptics.medium()
        onAction(move.actionJSON())
    }

    private func personalNertsPile(
        board: NertsPlayerBoardWire,
        cardW: CGFloat,
        headerH: CGFloat,
        headerGap: CGFloat,
        profile: TableLayoutProfile
    ) -> some View {
        let isSelected = selection == .nerts
        let canMove = hasAnyLegalMove(for: .nerts)
        let quickFoundation = preferredFoundationPlay(for: .nerts)
        let canCommitOnSecondTap = hasDirectCommitAction(for: .nerts)

        return VStack(spacing: headerGap) {
            // Nerts countdown sits cleanly ABOVE the pile so the bottom Play tab never covers it!
            Text("Nerts \(board.nertsCount)")
                .font(.system(size: profile.isPhoneLandscape ? 9.5 : 10.5, weight: .black).monospacedDigit())
                .foregroundStyle(board.nertsCount <= 3 ? HousePalette.alertCoral : HousePalette.textSecondary)
                .lineLimit(1)
                .frame(height: headerH)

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
                        isPlayable: canMove,
                        isInteractive: canMove || isSelected,
                        isSelected: isSelected,
                        showPlayTab: isSelected && canCommitOnSecondTap,
                        canSwipeUp: quickFoundation != nil,
                        isPendingFlight: pendingAttempt?.cardID == top.id,
                        reboundOffset: reboundingCardID == top.id ? reboundPhaseOffset : 0,
                        showReboundSettle: reboundingCardID == top.id && reboundSettleGlow,
                        onTap: {
                            handleSourceTap(.nerts, canMove: canMove)
                        },
                        onSwipeUp: {
                            if let play = preferredFoundationPlay(for: .nerts) {
                                fireFoundationPlay(play, from: .nerts)
                            }
                        },
                        onRaceLostWhileDragging: {
                            clearSelection()
                            triggerRaceRebound(cardID: top.id, cardLabel: top.displayShortLabel, winnerSeat: contestedWinnerSeat(for: nil))
                        },
                        onInertTap: {
                            clearSelection()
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
        }
    }

    private func workColumn(
        col: Int,
        pile: [WireCard],
        cardW: CGFloat,
        step: CGFloat,
        headerH: CGFloat,
        headerGap: CGFloat,
        profile: TableLayoutProfile
    ) -> some View {
        let cardH = cardW * 1.404
        let stackH = cardH + CGFloat(max(0, pile.count - 1)) * step
        let acceptsDrop = selection.flatMap { sel in matchingWorkMove(from: sel, toCol: col) } != nil
        let cardRadius: CGFloat = profile.isCompact ? 6.5 : 8
        // Clamp primed upward lift on multi-card cascades so the card above's rank/suit strip stays 100% uncovered.
        let safeCascadeLift: CGFloat = pile.count > 1
            ? min(NertsBrand.primedLift(for: cardH), max(2.0, step * 0.22))
            : NertsBrand.primedLift(for: cardH)

        let selectedSubstackRange: (startIdx: Int, count: Int)? = {
            if case let .work(sCol, sCount) = selection, sCol == col, sCount > 1, pile.count >= sCount {
                return (pile.count - sCount, sCount)
            }
            return nil
        }()

        return VStack(spacing: headerGap) {
            Color.clear
                .frame(width: cardW, height: headerH)
                .allowsHitTesting(false)

            if pile.isEmpty {
                let emptySlot = RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                    .fill(acceptsDrop ? NertsBrand.gold.opacity(0.16) : HousePalette.chromeBg)
                    .frame(width: cardW, height: cardH)
                    .overlay(
                        RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                            .strokeBorder(
                                acceptsDrop ? NertsBrand.gold : HousePalette.chromeHairline,
                                style: StrokeStyle(lineWidth: acceptsDrop ? 2.0 : 1, dash: [4.5, 3.5])
                            )
                    )
                    .overlay {
                        if acceptsDrop {
                            Text("Here")
                                .font(.system(size: min(14, max(10.5, cardW * 0.21)), weight: .bold))
                                .foregroundStyle(NertsBrand.gold)
                                .allowsHitTesting(false)
                        }
                    }

                if acceptsDrop {
                    Button {
                        handleWorkTap(col: col, cardIndex: nil, pile: pile)
                    } label: {
                        emptySlot
                            .contentShape(RoundedRectangle(cornerRadius: cardRadius, style: .continuous))
                    }
                    .buttonStyle(DirectTableButtonStyle())
                    .accessibilityLabel("Move selected card to empty column \(col + 1)")
                } else {
                    emptySlot
                        .contentShape(Rectangle())
                        .onTapGesture {
                            clearSelection()
                        }
                        .accessibilityLabel("Empty column \(col + 1)")
                }
            } else {
                ZStack(alignment: .top) {
                    // Unified continuous-edge gold outer frame when a multi-card sub-stack (count > 1) is primed!
                    if let sub = selectedSubstackRange {
                        let subSource = NertsSelection.work(col: col, count: sub.count)
                        let subMove = uniqueWorkMove(for: subSource)
                        let rim = NertsBrand.frameRim(for: cardW)
                        let tabBand = NertsBrand.playTabHeight(for: cardW)
                        let lift = sub.startIdx > 0 ? safeCascadeLift : NertsBrand.primedLift(for: cardH)
                        let subStackH = cardH + CGFloat(sub.count - 1) * step
                        let outerW = cardW + rim * 2
                        let outerH = rim + subStackH + (subMove != nil ? tabBand : rim)
                        let outerRadius = cardRadius + rim

                        Button {
                            if let move = subMove {
                                fireWorkMove(move)
                            } else {
                                HouseHaptics.selection()
                                clearSelection()
                            }
                        } label: {
                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                                    .fill(NertsBrand.goldEdge)
                                    .offset(y: 2)
                                RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                                    .fill(NertsBrand.gold)
                                if subMove != nil {
                                    Text("Play")
                                        .font(.system(size: NertsBrand.playFontSize(for: cardW), weight: .bold))
                                        .foregroundStyle(NertsBrand.playInk)
                                        .frame(height: tabBand)
                                }
                            }
                            .frame(width: outerW, height: outerH)
                            .shadow(color: Color.black.opacity(0.36), radius: 9, y: 5)
                            .contentShape(RoundedRectangle(cornerRadius: outerRadius, style: .continuous))
                        }
                        .buttonStyle(DirectTableButtonStyle())
                        .frame(width: cardW, height: subStackH, alignment: .top)
                        .offset(y: CGFloat(sub.startIdx) * step - rim - lift)
                        .zIndex(Double(sub.startIdx) + 39)
                        .accessibilityLabel(subMove != nil ? "Play selected cards" : "Selected cards")
                    }

                    ForEach(Array(pile.enumerated()), id: \.element.id) { idx, card in
                        let isTop = idx == pile.count - 1
                        let countFromBottom = pile.count - idx
                        let source = NertsSelection.work(col: col, count: countFromBottom)
                        let isInSelectedSubstack: Bool = {
                            if let sub = selectedSubstackRange {
                                return idx >= sub.startIdx
                            }
                            return false
                        }()
                        let isSingleSelected: Bool = {
                            if case let .work(sCol, sCount) = selection, sCol == col, sCount == 1 {
                                return isTop
                            }
                            return false
                        }()
                        let canMove = hasAnyLegalMove(for: source)
                        let quickFoundation = isTop ? preferredFoundationPlay(for: source) : nil
                        let canCommitOnSecondTap = isTop && hasDirectCommitAction(for: source)
                        let isInteractive = canMove || isSingleSelected || isInSelectedSubstack || acceptsDrop
                        let subLift = (selectedSubstackRange?.startIdx ?? 0) > 0 ? safeCascadeLift : NertsBrand.primedLift(for: cardH)
                        let liftY: CGFloat = isInSelectedSubstack ? -subLift : 0

                        NertsSwipeableCard(
                            card: card,
                            prefs: prefs,
                            displayMode: .cascadeTopStrip,
                            cardWidth: cardW,
                            cornerRadius: cardRadius,
                            isPlayable: canMove,
                            isDropTarget: isTop && acceptsDrop,
                            isInteractive: isInteractive,
                            isSelected: isSingleSelected,
                            isSubstackMember: isInSelectedSubstack,
                            showPlayTab: isSingleSelected && canCommitOnSecondTap,
                            canSwipeUp: quickFoundation != nil,
                            primedLiftOverride: idx > 0 ? safeCascadeLift : nil,
                            isPendingFlight: pendingAttempt?.cardID == card.id,
                            reboundOffset: reboundingCardID == card.id ? reboundPhaseOffset : 0,
                            showReboundSettle: reboundingCardID == card.id && reboundSettleGlow,
                            onTap: {
                                handleWorkTap(col: col, cardIndex: idx, pile: pile)
                            },
                            onSwipeUp: {
                                if let play = preferredFoundationPlay(for: source) {
                                    fireFoundationPlay(play, from: source)
                                }
                            },
                            onRaceLostWhileDragging: {
                                clearSelection()
                                triggerRaceRebound(cardID: card.id, cardLabel: card.displayShortLabel, winnerSeat: contestedWinnerSeat(for: nil))
                            },
                            onInertTap: {
                                clearSelection()
                            }
                        )
                        .offset(y: CGFloat(idx) * step + liftY)
                        .zIndex(isSingleSelected ? Double(idx) + 50 : (isInSelectedSubstack ? Double(idx) + 40 : Double(idx)))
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
        let wasteCanCommit = hasDirectCommitAction(for: .waste)
        let labelGap: CGFloat = profile.isCompact ? 9 : 12
        let bottomTabClearance: CGFloat = profile.isPhoneLandscape ? 16 : (profile.isCompact ? 18 : 22)

        return HStack(alignment: .top, spacing: profile.isCompact ? 10 : 14) {
            // Flip Stock (label sits ABOVE card so waste Play tab sits cleanly below with zero collision!)
            Button {
                guard state.legal.canFlipStock else { return }
                HouseHaptics.light()
                clearSelection()
                onAction(["action": "flip_stock"])
            } label: {
                VStack(spacing: labelGap) {
                    Text("Stock \(board.stockCount)")
                        .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(HousePalette.textSecondary)
                        .lineLimit(1)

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
                }
                .opacity(state.legal.canFlipStock ? 1.0 : 0.45)
                .contentShape(Rectangle())
            }
            .buttonStyle(DirectTableButtonStyle())
            .disabled(!state.legal.canFlipStock)

            // 3-Card Overlapped Horizontal Waste Fan
            VStack(spacing: labelGap) {
                Text("Waste \(board.wasteCount)")
                    .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(HousePalette.textSecondary)
                    .lineLimit(1)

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
                                    isPlayable: wasteCanMove,
                                    isInteractive: wasteCanMove || selection == .waste,
                                    isSelected: selection == .waste,
                                    showPlayTab: selection == .waste && wasteCanCommit,
                                    canSwipeUp: wasteQuickFoundation != nil,
                                    directionalShadowX: -4,
                                    isPendingFlight: pendingAttempt?.cardID == card.id,
                                    reboundOffset: reboundingCardID == card.id ? reboundPhaseOffset : 0,
                                    showReboundSettle: reboundingCardID == card.id && reboundSettleGlow,
                                    onTap: {
                                        handleSourceTap(.waste, canMove: wasteCanMove)
                                    },
                                    onSwipeUp: {
                                        if let play = preferredFoundationPlay(for: .waste) {
                                            fireFoundationPlay(play, from: .waste)
                                        }
                                    },
                                    onRaceLostWhileDragging: {
                                        clearSelection()
                                        triggerRaceRebound(cardID: card.id, cardLabel: card.displayShortLabel, winnerSeat: contestedWinnerSeat(for: nil))
                                    },
                                    onInertTap: {
                                        clearSelection()
                                    }
                                )
                                .offset(x: CGFloat(idx) * fanStep)
                                .zIndex(selection == .waste ? 50 : Double(idx))
                            } else {
                                NertsCardFaceSurface(
                                    card: card,
                                    prefs: prefs,
                                    displayMode: .fanSideIndex,
                                    cardWidth: cardW,
                                    cornerRadius: profile.isCompact ? 6.5 : 8
                                )
                                .saturation(0.94)
                                .overlay {
                                    RoundedRectangle(cornerRadius: profile.isCompact ? 6.5 : 8, style: .continuous)
                                        .fill(Color.black.opacity(0.11))
                                        .allowsHitTesting(false)
                                }
                                .overlay(
                                    RoundedRectangle(cornerRadius: profile.isCompact ? 6.5 : 8, style: .continuous)
                                        .strokeBorder(Color(red: 28.0 / 255.0, green: 34.0 / 255.0, blue: 30.0 / 255.0).opacity(0.24), lineWidth: 0.85)
                                )
                                .shadow(color: Color.black.opacity(0.38), radius: 4, x: -4, y: 2)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    clearSelection()
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(card.accessibleName)
                                .offset(x: CGFloat(idx) * fanStep)
                                .zIndex(Double(idx))
                            }
                        }
                    }
                }
                .frame(width: max(cardW, fanW), height: cardW * 1.404, alignment: .leading)
            }
        }
        .padding(.bottom, bottomTabClearance)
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

    /// 2nd tap auto-commits an unambiguous foundation play OR single unambiguous work move!
    /// If destination is ambiguous (multiple work columns, no foundation), 2nd tap deselects cleanly.
    private func handleSourceTap(_ source: NertsSelection, canMove: Bool) {
        if selection == source {
            if let play = preferredFoundationPlay(for: source) {
                fireFoundationPlay(play, from: source)
            } else if let move = uniqueWorkMove(for: source) {
                fireWorkMove(move)
            } else {
                HouseHaptics.selection()
                clearSelection()
            }
            return
        }
        guard canMove else {
            clearSelection()
            return
        }
        HouseHaptics.selection()
        setSelection(source)
    }

    private func foundationMove(to index: Int?) -> NertsFoundationPlayOption? {
        guard let selection else { return nil }
        return state.legal.foundationPlays.first { $0.foundationIndex == index && matchesSource($0.source, selection) }
    }

    private func playToFoundation(_ index: Int?) {
        guard let selection, let play = foundationMove(to: index) else { return }
        fireFoundationPlay(play, from: selection)
    }

    /// When a card is already selected and can legally drop onto `col`, tapping ANY card
    /// in `col` (or empty `col`) executes the work drop instead of abandoning the pick!
    private func handleWorkTap(col: Int, cardIndex: Int?, pile: [WireCard]) {
        if let sel = selection,
           let move = matchingWorkMove(from: sel, toCol: col) {
            fireWorkMove(move)
            return
        }
        guard let cardIndex, !pile.isEmpty else {
            clearSelection()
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

    // MARK: - Round Summary & Foundation Homecoming

    private var hasPlayedFoundationCards: Bool {
        state.foundations.contains { !$0.cards.isEmpty }
    }

    private func summaryHeadline(profile: TableLayoutProfile) -> some View {
        let preferred: CGFloat = profile.isCompact ? 20 : 24
        return Group {
            if snapshot.finished {
                let topScore = state.players.map(\.score).max() ?? 0
                let winnerNames = state.players
                    .filter { $0.score == topScore }
                    .map { tableSeats.displayName($0.seatID, selfSeatID: seatID) }
                let headline = (winnerNames.count > 1 && winnerNames.count == state.players.count)
                    ? "Match tied · \(topScore)"
                    : "\(winnerNames.joined(separator: " & ")) won · \(topScore)"

                VStack(spacing: 4) {
                    Text(headline)
                        .font(.custom("Georgia-Bold", size: profile.isCompact ? 22 : 26))
                        .foregroundStyle(Color(red: 255.0 / 255.0, green: 218.0 / 255.0, blue: 139.0 / 255.0))
                        .shadow(color: Color.black.opacity(0.38), radius: 3, y: 1)
                        .multilineTextAlignment(.center)
                    if let summary = state.lastRoundSummary {
                        let caller = tableSeats.displayName(summary.callerSeat, selfSeatID: seatID)
                        Text("Round \(summary.round) · \(caller) called Nerts")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(HousePalette.textSecondary)
                    }
                }
            } else if let summary = state.lastRoundSummary {
                let caller = tableSeats.displayName(summary.callerSeat, selfSeatID: seatID)
                let callerSize = CGFloat(PlayerName.displayFontSize(for: caller, preferred: Double(preferred)))
                let minScale = CGFloat(PlayerName.minimumScaleFactor(for: caller, nominalSize: Double(callerSize)))
                HStack(spacing: 0) {
                    playerNameGroupText([caller], preferred: preferred, weight: .bold, design: .serif)
                    Text(" Called Nerts!")
                        .font(.system(size: callerSize, weight: .bold, design: .serif))
                }
                .lineLimit(1)
                .minimumScaleFactor(minScale)
                .foregroundStyle(HousePalette.textPrimary)
            }
        }
    }

    private func summaryPhase(profile: TableLayoutProfile) -> some View {
        let built = MultiRoundPadBuilders.nertsPad(state: state, seatID: seatID, tableSeats: tableSeats)
        let roundKey = "\(state.round):\(snapshot.phase)"
        let showHomecoming = hasPlayedFoundationCards

        return VStack(spacing: 6) {
            // Always-present video frames for every seated chair (peers + self)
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
                VStack(spacing: profile.isCompact ? 12 : 16) {
                    summaryHeadline(profile: profile)

                    if profile.isLandscape && showHomecoming {
                        // Wide iPad Landscape: Foundation Homecoming right alongside the Paper Score Pad!
                        HStack(alignment: .top, spacing: 18) {
                            NertsFoundationHomecomingView(
                                foundations: state.foundations,
                                players: state.players,
                                roundKey: roundKey,
                                seatID: seatID,
                                tableSeats: tableSeats,
                                prefs: prefs,
                                profile: profile
                            )
                            .frame(maxWidth: .infinity)

                            PaperScorePadView(
                                title: "",
                                subtitle: "Round \(state.round)",
                                columns: built.columns,
                                rows: built.rows,
                                targetLabel: "to \(state.rules.targetScore)",
                                emptyPrompt: "Scores will be tallied here when someone calls Nerts.",
                                compact: false,
                                showSpareLines: !snapshot.finished,
                                marginColumnWidth: 34
                            )
                            .frame(maxWidth: .infinity)
                        }
                    } else {
                        if showHomecoming {
                            NertsFoundationHomecomingView(
                                foundations: state.foundations,
                                players: state.players,
                                roundKey: roundKey,
                                seatID: seatID,
                                tableSeats: tableSeats,
                                prefs: prefs,
                                profile: profile
                            )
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
                    }

                    if state.legal.canNextRound && !snapshot.finished {
                        BetweenHandsDealerStrip(
                            transitionKey: "nerts:r\(state.round):v\(snapshot.version)",
                            nextHeadline: "Round \(state.round + 1)",
                            settleDuration: 6.0,
                            shuffleDuration: 2.2,
                            isPaused: isAnyOverlayOpen,
                            deckBackIndex: myBoard?.deckIndex ?? 0,
                            onAdvance: {
                                guard !isActionLocked else { return }
                                submittedVersion = snapshot.version
                                onAction(["action": "next_round"])
                            }
                        )
                        .padding(.top, 4)
                    } else if snapshot.finished {
                        if let restart = menuExtras?.onStartNewGame {
                            DealAgainButton(restart: restart)
                        }
                        WhileWeVisitView(compact: true, deckBackIndex: myBoard?.deckIndex)
                            .padding(.top, 4)
                    }
                }
                .frame(maxWidth: profile.isLandscape && showHomecoming ? 1040 : (state.players.count >= 6 ? 760 : 580))
                .padding(profile.isWide ? 20 : 12)
            }
        }
    }
}

// MARK: - Brand Warm-Gold Nerts Tokens & Shared Face Surface

private enum NertsBrand {
    static let gold = Color(red: 1.0, green: 218.0 / 255.0, blue: 135.0 / 255.0)         // #FFDA87
    static let goldEdge = Color(red: 151.0 / 255.0, green: 104.0 / 255.0, blue: 48.0 / 255.0) // #976830
    static let playInk = Color(red: 21.0 / 255.0, green: 55.0 / 255.0, blue: 49.0 / 255.0) // #153731
    static let settleSage = Color(red: 199.0 / 255.0, green: 217.0 / 255.0, blue: 211.0 / 255.0) // #C7D9D3

    static func frameRim(for cardWidth: CGFloat) -> CGFloat {
        min(4.0, max(2.6, cardWidth * 0.048))
    }

    static func playTabHeight(for cardWidth: CGFloat) -> CGFloat {
        min(30.0, max(19.0, cardWidth * 0.30))
    }

    static func playFontSize(for cardWidth: CGFloat) -> CGFloat {
        min(16.0, max(11.0, cardWidth * 0.21))
    }

    static func primedLift(for cardHeight: CGFloat) -> CGFloat {
        min(8.0, max(4.5, cardHeight * 0.068))
    }
}

/// Clean warm-stock vector card face using `CardPaperView`, with zero forced border or inner shadow
/// so it nests flush inside Brand's continuous-edge warm-gold outer frame with zero gap or seam.
private struct NertsCardFaceSurface: View {
    let card: WireCard
    let prefs: PersonalPrefs
    let displayMode: CardDisplayMode
    let cardWidth: CGFloat
    let cornerRadius: CGFloat

    private var face: PitchCard { card.toPitchCard() }

    private var suitInk: Color {
        switch face {
        case let .standard(suit, _):
            return HousePalette.suitColor(for: suit, highContrast: prefs.highContrast)
        case .highJoker:
            return HousePalette.jokerHighPlum
        case .lowJoker:
            return HousePalette.jokerLowTeal
        }
    }

    var body: some View {
        ZStack {
            CardPaperView(
                face: face,
                prefs: prefs,
                stock: .warm,
                cornerRadius: cornerRadius,
                cascade: displayMode == .cascadeTopStrip,
                reserveTopEdge: false
            )

            if displayMode == .cascadeTopStrip {
                let stripRank = max(12.5, cardWidth * 0.245)
                let stripPip = stripRank * 0.80
                let isTen = face.rankLabel == "10"

                VStack(spacing: 0) {
                    HStack(spacing: 2) {
                        Text(face.rankLabel)
                            .font(.system(size: stripRank, weight: .heavy, design: .rounded))
                            .tracking(isTen ? -1.8 : -0.2)
                            .scaleEffect(x: isTen ? 0.84 : 0.95, y: 1.0, anchor: .leading)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        if case let .standard(suit, _) = face {
                            Image(systemName: suit.sfSymbolName)
                                .font(.system(size: stripPip, weight: .bold))
                        }
                    }
                    .foregroundStyle(suitInk)
                    .padding(.horizontal, max(5, cardWidth * 0.09))
                    .padding(.top, max(3, cardWidth * 0.048))

                    Spacer(minLength: 0)
                }
            }
        }
        .frame(width: cardWidth, height: cardWidth * 1.404)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

// MARK: - Nerts Unbroken Continuous-Edge Playable Card (Tap, 2nd-Tap, Swipe-Up, Rebound)

private struct NertsSwipeableCard: View {
    let card: WireCard
    let prefs: PersonalPrefs
    let displayMode: CardDisplayMode
    let cardWidth: CGFloat
    let cornerRadius: CGFloat
    let isPlayable: Bool
    var isDropTarget: Bool = false
    let isInteractive: Bool
    let isSelected: Bool
    var isSubstackMember: Bool = false
    let showPlayTab: Bool
    let canSwipeUp: Bool
    var primedLiftOverride: CGFloat? = nil
    var directionalShadowX: CGFloat = 0
    var isPendingFlight: Bool = false
    var reboundOffset: CGFloat = 0
    var showReboundSettle: Bool = false
    let onTap: () -> Void
    let onSwipeUp: () -> Void
    let onRaceLostWhileDragging: () -> Void
    let onInertTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var isGestureActive = false
    @State private var dragOffset: CGFloat = 0
    @State private var isSwipingUp = false
    @State private var suppressNextTap = false

    private var cardHeight: CGFloat { cardWidth * 1.404 }
    private var rim: CGFloat { NertsBrand.frameRim(for: cardWidth) }
    private var tabBand: CGFloat { NertsBrand.playTabHeight(for: cardWidth) }

    private func isUpwardSwipe(_ t: CGSize) -> Bool {
        -t.height > abs(t.width) * 1.15 && t.height < -14
    }

    private func commitsSwipe(_ t: CGSize) -> Bool {
        -t.height > max(36, abs(t.width) * 1.15)
    }

    private var activeYOffset: CGFloat {
        if canSwipeUp && isSwipingUp {
            return dragOffset
        }
        if isPendingFlight {
            return reduceMotion ? 0 : -14
        }
        return reboundOffset
    }

    private var activeTiltDegrees: Double {
        guard !reduceMotion else { return 0 }
        if canSwipeUp && isSwipingUp {
            return Double(max(-3.0, min(3.0, dragOffset * 0.04)))
        }
        if reboundOffset < -2 {
            return 3.0
        }
        return 0
    }

    @ViewBuilder
    private var restingOrPlayableFace: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let cardFace = NertsCardFaceSurface(
            card: card,
            prefs: prefs,
            displayMode: displayMode,
            cardWidth: cardWidth,
            cornerRadius: cornerRadius
        )

        if isSubstackMember {
            // Enclosed by parent column's single continuous gold sub-stack sleeve
            cardFace
                .shadow(color: Color.black.opacity(0.22), radius: 2.5, y: -1)
        } else if showReboundSettle {
            // Calm sage settle cue while a losing-race card returns to rest — zero dead gold prompt!
            let settleRadius = cornerRadius + 2.2
            ZStack {
                RoundedRectangle(cornerRadius: settleRadius, style: .continuous)
                    .fill(NertsBrand.settleSage)
                    .frame(width: cardWidth + 4.4, height: cardHeight + 4.4)
                cardFace
            }
            .frame(width: cardWidth, height: cardHeight)
            .shadow(color: Color.black.opacity(0.32), radius: 5, x: directionalShadowX, y: 3)
        } else if isPlayable && !isSwipingUp && !isPendingFlight {
            // Brand's unprimed playable warm-gold outer halo (zero top clipping, zero blue bar)
            let haloRim: CGFloat = min(3.0, max(2.2, cardWidth * 0.04))
            let outerRadius = cornerRadius + haloRim
            ZStack {
                RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                    .fill(NertsBrand.goldEdge)
                    .frame(width: cardWidth + haloRim * 2, height: cardHeight + haloRim * 2)
                    .offset(y: 2.0)
                RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                    .fill(NertsBrand.gold)
                    .frame(width: cardWidth + haloRim * 2, height: cardHeight + haloRim * 2)
                cardFace
            }
            .frame(width: cardWidth, height: cardHeight)
            .shadow(color: Color.black.opacity(0.38), radius: 5, x: directionalShadowX, y: 3)
        } else {
            let shaded = !isPlayable && !isDropTarget && !isSwipingUp && !isPendingFlight
            cardFace
                .saturation(shaded ? 0.94 : 1.0)
                .overlay {
                    if shaded {
                        shape.fill(Color.black.opacity(0.115))
                            .allowsHitTesting(false)
                    }
                }
                .overlay {
                    shape.strokeBorder(
                        Color(red: 28.0 / 255.0, green: 34.0 / 255.0, blue: 30.0 / 255.0).opacity(0.24),
                        lineWidth: 0.85
                    )
                    .allowsHitTesting(false)
                }
                .shadow(
                    color: Color.black.opacity(isSwipingUp || isPendingFlight ? 0.48 : 0.36),
                    radius: isSwipingUp || isPendingFlight ? 11 : 4.5,
                    x: directionalShadowX,
                    y: isSwipingUp || isPendingFlight ? 8 : 2.5
                )
        }
    }

    /// Brand's unbroken continuous-edge outer gold sleeve wrapping BOTH the card AND its bottom `Play` tab
    /// with ZERO gap, ZERO inner seam border, and ZERO clipping of rank/suit.
    private var primedUnifiedSleeve: some View {
        let showBottomTab = showPlayTab && !isSwipingUp && !isPendingFlight
        let outerW = cardWidth + rim * 2
        let outerH = rim + cardHeight + (showBottomTab ? tabBand : rim)
        let outerRadius = cornerRadius + rim
        let lift = primedLiftOverride ?? NertsBrand.primedLift(for: cardHeight)

        return ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                .fill(NertsBrand.goldEdge)
                .frame(width: outerW, height: outerH)
                .offset(y: 2.0)

            RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                .fill(NertsBrand.gold)
                .frame(width: outerW, height: outerH)

            VStack(spacing: 0) {
                NertsCardFaceSurface(
                    card: card,
                    prefs: prefs,
                    displayMode: displayMode,
                    cardWidth: cardWidth,
                    cornerRadius: cornerRadius
                )
                .padding(.top, rim)

                if showBottomTab {
                    Text("Play")
                        .font(.system(size: NertsBrand.playFontSize(for: cardWidth), weight: .bold))
                        .foregroundStyle(NertsBrand.playInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(width: cardWidth, height: tabBand)
                }
            }
        }
        .frame(width: outerW, height: outerH, alignment: .top)
        .shadow(color: Color.black.opacity(0.42), radius: 10, x: directionalShadowX, y: 6)
        .contentShape(RoundedRectangle(cornerRadius: outerRadius, style: .continuous))
        .offset(y: -(rim + lift))
    }

    var body: some View {
        let showPrimedFrame = isSelected && !isSubstackMember && !isSwipingUp && !isPendingFlight

        Group {
            if isInteractive {
                Button {
                    if suppressNextTap {
                        suppressNextTap = false
                        return
                    }
                    onTap()
                } label: {
                    Group {
                        if showPrimedFrame {
                            primedUnifiedSleeve
                        } else {
                            restingOrPlayableFace
                                .overlay {
                                    if isDropTarget {
                                        RoundedRectangle(cornerRadius: cornerRadius + 3, style: .continuous)
                                            .strokeBorder(NertsBrand.gold, style: StrokeStyle(lineWidth: 2, dash: [5, 3.5]))
                                            .padding(-3.5)
                                            .allowsHitTesting(false)
                                    }
                                }
                                .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                        }
                    }
                }
                .buttonStyle(DirectTableButtonStyle())
                .accessibilityLabel(accessibilityCardLabel)
                .accessibilityAddTraits(isSelected || isSubstackMember ? .isSelected : [])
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
                                    withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.82)) {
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
                                withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.82)) {
                                    dragOffset = 0
                                }
                            }
                            Task { @MainActor in
                                suppressNextTap = false
                            }
                        },
                    including: canSwipeUp ? .all : .subviews
                )
                .onChange(of: isGestureActive) { _, active in
                    if !active && (isSwipingUp || dragOffset != 0) {
                        isSwipingUp = false
                        withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.82)) {
                            dragOffset = 0
                        }
                        Task { @MainActor in
                            suppressNextTap = false
                        }
                    }
                }
                .rotationEffect(.degrees(activeTiltDegrees))
                .offset(y: activeYOffset)
                .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.82), value: showPrimedFrame)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isPendingFlight)
                .frame(width: cardWidth, height: cardHeight, alignment: .top)
            } else {
                restingOrPlayableFace
                    .rotationEffect(.degrees(activeTiltDegrees))
                    .offset(y: activeYOffset)
                    .contentShape(Rectangle())
                    .onTapGesture { onInertTap() }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(card.accessibleName)
                    .frame(width: cardWidth, height: cardHeight, alignment: .top)
            }
        }
        .onChange(of: canSwipeUp) { wasAble, canSwipe in
            if wasAble && !canSwipe && (isSwipingUp || dragOffset < -10) {
                isSwipingUp = false
                suppressNextTap = false
                withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.76)) {
                    dragOffset = 0
                }
                onRaceLostWhileDragging()
            } else if !canSwipe && (isSwipingUp || dragOffset != 0 || suppressNextTap) {
                isSwipingUp = false
                dragOffset = 0
                suppressNextTap = false
            }
        }
        .onChange(of: isInteractive) { _, interactive in
            if !interactive && (isSwipingUp || dragOffset != 0 || suppressNextTap) {
                isSwipingUp = false
                withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.80)) {
                    dragOffset = 0
                }
                suppressNextTap = false
            }
        }
    }

    private var accessibilityCardLabel: String {
        if isSelected && showPlayTab {
            return "Play \(card.accessibleName)"
        }
        if isDropTarget {
            return "\(card.accessibleName), drop selected card here"
        }
        return card.accessibleName
    }
}

// MARK: - Brand End-of-Round Foundation Homecoming (Flip & Sort by Back)

private struct NertsFoundationHomecomingView: View {
    let foundations: [NertsFoundationPileWire]
    let players: [NertsPlayerBoardWire]
    let roundKey: String
    let seatID: String
    let tableSeats: TableSeatFormatting
    let prefs: PersonalPrefs
    let profile: TableLayoutProfile

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private enum Stage: Int, Equatable {
        case faces
        case flipped
        case gathered
    }

    private struct VisualCard: Identifiable, Equatable {
        let id: UInt32
        let card: WireCard
        let ownerSeat: String
        let deckBack: String
        let ownerIndex: Int
        let stackOrder: Int
    }

    private struct OwnerSummary: Identifiable {
        let id: String
        let seatID: String
        let displayName: String
        let deckBack: String
        let count: Int
    }

    @State private var stage: Stage = .faces
    @State private var hasUserInteracted = false
    @State private var manualStepTask: Task<Void, Never>? = nil

    private var allFoundationCards: [NertsFoundationCardWire] {
        foundations.flatMap(\.cards)
    }

    private var ownerSummaries: [OwnerSummary] {
        var counts: [String: Int] = [:]
        for fc in allFoundationCards {
            counts[fc.ownerSeat, default: 0] += 1
        }
        return players.map { player in
            OwnerSummary(
                id: player.seatID,
                seatID: player.seatID,
                displayName: tableSeats.displayName(player.seatID, selfSeatID: seatID),
                deckBack: player.deckBack,
                count: counts[player.seatID] ?? 0
            )
        }
    }

    private var visualCards: [VisualCard] {
        let maxVisual = profile.isCompact ? 18 : 24
        let ownerIndexMap = Dictionary(uniqueKeysWithValues: players.enumerated().map { ($0.element.seatID, $0.offset) })
        let raw = allFoundationCards
        guard !raw.isEmpty else { return [] }

        let chosen: [NertsFoundationCardWire]
        if raw.count <= maxVisual {
            chosen = raw
        } else {
            // Guarantee every scoring seat appears, then fill proportionally across the center piles
            var selectedIndices = Set<Int>()
            var seenOwners = Set<String>()
            for (idx, fc) in raw.enumerated().reversed() where !seenOwners.contains(fc.ownerSeat) {
                selectedIndices.insert(idx)
                seenOwners.insert(fc.ownerSeat)
            }
            if selectedIndices.count < maxVisual {
                let strideStep = Double(raw.count) / Double(maxVisual)
                var cursor = 0.0
                while selectedIndices.count < maxVisual && Int(cursor) < raw.count {
                    selectedIndices.insert(Int(cursor))
                    cursor += strideStep
                }
                if selectedIndices.count < maxVisual {
                    for idx in raw.indices where selectedIndices.count < maxVisual {
                        selectedIndices.insert(idx)
                    }
                }
            }
            chosen = selectedIndices.sorted().map { raw[$0] }
        }

        var perOwnerStackOrder: [String: Int] = [:]
        return chosen.compactMap { fc in
            guard let ownerIdx = ownerIndexMap[fc.ownerSeat] else { return nil }
            let order = perOwnerStackOrder[fc.ownerSeat, default: 0]
            perOwnerStackOrder[fc.ownerSeat] = order + 1
            return VisualCard(
                id: fc.id,
                card: fc.card,
                ownerSeat: fc.ownerSeat,
                deckBack: fc.deckBack,
                ownerIndex: ownerIdx,
                stackOrder: order
            )
        }
    }

    private var columnsPerRow: Int {
        let count = max(1, players.count)
        if count <= 4 { return count }
        if profile.isWide { return count <= 6 ? count : 4 }
        return count <= 6 ? 3 : 4
    }

    private var rowCount: Int {
        let count = max(1, players.count)
        return (count + columnsPerRow - 1) / columnsPerRow
    }

    private var toggleLabel: String {
        switch stage {
        case .faces: return "Flip & sort by back"
        case .flipped: return "Sort by back"
        case .gathered: return "Show center cards"
        }
    }

    private var toggleSymbol: String {
        switch stage {
        case .faces, .flipped: return "rectangle.portrait.on.rectangle.portrait.angled"
        case .gathered: return "arrow.uturn.backward"
        }
    }

    private func handleToggle() {
        hasUserInteracted = true
        manualStepTask?.cancel()
        HouseHaptics.light()

        switch stage {
        case .faces:
            if reduceMotion {
                stage = .gathered
            } else {
                stage = .flipped
                manualStepTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(680))
                    guard !Task.isCancelled else { return }
                    stage = .gathered
                }
            }
        case .flipped:
            stage = .gathered
        case .gathered:
            stage = .faces
        }
    }

    var body: some View {
        let owners = ownerSummaries
        let items = visualCards
        let totalCount = allFoundationCards.count
        let cardW: CGFloat = profile.isCompact ? (players.count >= 7 ? 36 : 40) : (columnsPerRow >= 6 ? 42 : 48)
        let cardH = cardW * 1.404
        let arcBandH = cardH + (profile.isCompact ? 22 : 28)
        let ownerLabelH: CGFloat = profile.isCompact ? 34 : 38
        let gatheredRowH = cardH + 14 + ownerLabelH
        let stageH = max(
            arcBandH + CGFloat(rowCount) * (ownerLabelH + 22) + 12,
            CGFloat(rowCount) * gatheredRowH + (rowCount > 1 ? 16 : 22)
        )
        let wellFill = colorScheme == .light
            ? Color(red: 12.0 / 255.0, green: 42.0 / 255.0, blue: 32.0 / 255.0).opacity(0.42)
            : HousePalette.well.opacity(0.56)

        VStack(spacing: profile.isCompact ? 8 : 10) {
            HStack(spacing: 8) {
                Text("\(totalCount) center \(totalCount == 1 ? "card" : "cards")")
                    .font(.system(size: profile.isCompact ? 12.5 : 14, weight: .semibold).monospacedDigit())
                    .foregroundStyle(HousePalette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Spacer(minLength: 6)

                Button {
                    handleToggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: toggleSymbol)
                            .font(.system(size: profile.isCompact ? 11 : 12, weight: .bold))
                        Text(toggleLabel)
                            .font(.system(size: profile.isCompact ? 12 : 13, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundStyle(HousePalette.textPrimary)
                    .padding(.horizontal, profile.isCompact ? 10 : 12)
                    .padding(.vertical, profile.isCompact ? 6 : 7)
                    .background(HousePalette.raised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(HousePalette.hairlineStrong, lineWidth: 1)
                    )
                }
                .buttonStyle(TableControlButtonStyle(cornerRadius: 9))
            }

            GeometryReader { geo in
                let w = max(200, geo.size.width)
                let isGathered = stage == .gathered
                let isFlipped = stage != .faces

                ZStack(alignment: .topLeading) {
                    // Owner stack headers & +N foundation tallies
                    ForEach(Array(owners.enumerated()), id: \.element.id) { idx, owner in
                        let slot = ownerSlotMetrics(
                            index: idx,
                            totalOwners: owners.count,
                            width: w,
                            stageHeight: stageH,
                            arcBandHeight: arcBandH,
                            cardHeight: cardH,
                            labelHeight: ownerLabelH,
                            gathered: isGathered
                        )
                        let preferredName: CGFloat = profile.isCompact ? (columnsPerRow >= 4 ? 11.5 : 12.5) : 13.5
                        let resolvedName = CGFloat(PlayerName.displayFontSize(for: owner.displayName, preferred: Double(preferredName)))
                        let minScale = CGFloat(PlayerName.minimumScaleFactor(for: owner.displayName, nominalSize: Double(resolvedName)))

                        VStack(spacing: 2) {
                            if !isGathered || owner.count == 0 {
                                CardBackView(nerts: owner.deckBack, width: profile.isCompact ? 14 : 18)
                                    .opacity(isGathered ? 0.38 : 0.92)
                            }
                            Text(owner.displayName)
                                .font(.system(size: resolvedName, weight: .semibold))
                                .foregroundStyle(owner.seatID == seatID ? HousePalette.textPrimary : HousePalette.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(minScale)
                            Text(owner.count > 0 ? "+\(owner.count)" : "0")
                                .font(.system(size: profile.isCompact ? 12 : 13.5, weight: .heavy, design: .rounded).monospacedDigit())
                                .foregroundStyle(
                                    isGathered
                                        ? (owner.count > 0 ? NertsBrand.gold : HousePalette.textMuted)
                                        : HousePalette.textMuted
                                )
                                .opacity(isGathered ? 1.0 : 0.65)
                        }
                        .frame(width: slot.slotWidth)
                        .position(x: slot.x, y: slot.labelCenterY)
                        .animation(reduceMotion ? nil : .spring(response: 0.52, dampingFraction: 0.84), value: isGathered)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(owner.displayName), \(owner.count) center \(owner.count == 1 ? "card" : "cards")")
                    }

                    // Animated center cards: face-up spread -> 3D flip to distinct patterned backs -> gather into owner stacks!
                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                        let arcPoint = arcCardPlacement(index: idx, total: items.count, width: w, cardWidth: cardW, cardHeight: cardH)
                        let slot = ownerSlotMetrics(
                            index: item.ownerIndex,
                            totalOwners: owners.count,
                            width: w,
                            stageHeight: stageH,
                            arcBandHeight: arcBandH,
                            cardHeight: cardH,
                            labelHeight: ownerLabelH,
                            gathered: true
                        )
                        let stackLayer = min(item.stackOrder, 4)
                        let targetX = slot.x + CGFloat(stackLayer) * 1.4 - 2.0
                        let targetY = slot.stackCenterY - CGFloat(stackLayer) * 2.6
                        let flipDelay = reduceMotion ? 0 : Double(min(idx, 18)) * 0.030
                        let gatherDelay = reduceMotion ? 0 : Double(min(idx, 18)) * 0.022

                        NertsHomecomingFlipCard(
                            progress: isFlipped ? 1.0 : 0.0,
                            card: item.card,
                            deckBack: item.deckBack,
                            prefs: prefs,
                            width: cardW
                        )
                        .scaleEffect(isGathered ? 0.90 : 1.0)
                        .rotationEffect(.degrees(isGathered ? 0 : arcPoint.angle))
                        .position(
                            x: isGathered ? targetX : arcPoint.x,
                            y: isGathered ? targetY : arcPoint.y
                        )
                        .zIndex(isGathered ? Double(item.stackOrder + 20) : Double(idx))
                        .animation(
                            reduceMotion ? nil : .easeInOut(duration: 0.46).delay(flipDelay),
                            value: isFlipped
                        )
                        .animation(
                            reduceMotion ? nil : .spring(response: 0.54, dampingFraction: 0.84).delay(gatherDelay),
                            value: isGathered
                        )
                        .accessibilityHidden(true)
                    }
                }
            }
            .frame(height: stageH)
        }
        .padding(profile.isCompact ? 10 : 14)
        .background(wellFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(HousePalette.hairline, lineWidth: 1)
        )
        .task(id: roundKey) {
            hasUserInteracted = false
            manualStepTask?.cancel()
            if reduceMotion {
                stage = .gathered
                return
            }
            stage = .faces
            try? await Task.sleep(for: .milliseconds(850))
            guard !Task.isCancelled, !hasUserInteracted else { return }
            stage = .flipped
            try? await Task.sleep(for: .milliseconds(950))
            guard !Task.isCancelled, !hasUserInteracted else { return }
            stage = .gathered
        }
        .onDisappear {
            manualStepTask?.cancel()
            manualStepTask = nil
        }
    }

    private func arcCardPlacement(
        index: Int,
        total: Int,
        width: CGFloat,
        cardWidth: CGFloat,
        cardHeight: CGFloat
    ) -> (x: CGFloat, y: CGFloat, angle: Double) {
        let margin = cardWidth * 0.56 + 6
        let span = max(0, width - margin * 2)
        let t = total > 1 ? CGFloat(index) / CGFloat(total - 1) : 0.5
        let norm = Double(t * 2.0 - 1.0)
        let x = total > 1 ? margin + t * span : width * 0.5
        let baseY = cardHeight * 0.54 + 8
        let y = baseY + CGFloat(norm * norm) * (profile.isCompact ? 7 : 10)
        let angle = norm * (total > 8 ? 9.5 : 6.5)
        return (x, y, angle)
    }

    private func ownerSlotMetrics(
        index: Int,
        totalOwners: Int,
        width: CGFloat,
        stageHeight: CGFloat,
        arcBandHeight: CGFloat,
        cardHeight: CGFloat,
        labelHeight: CGFloat,
        gathered: Bool
    ) -> (x: CGFloat, stackCenterY: CGFloat, labelCenterY: CGFloat, slotWidth: CGFloat) {
        let row = index / columnsPerRow
        let col = index % columnsPerRow
        let rowStart = row * columnsPerRow
        let itemsInRow = min(columnsPerRow, max(1, totalOwners - rowStart))
        let slotW = max(56, (width - 8) / CGFloat(itemsInRow))
        let x = 4 + slotW * (CGFloat(col) + 0.5)

        if gathered {
            let rowBandH = stageHeight / CGFloat(max(1, rowCount))
            let rowTop = CGFloat(row) * rowBandH
            let stackCenterY = rowTop + max(cardHeight * 0.54 + 6, (rowBandH - labelHeight) * 0.54)
            let labelCenterY = min(rowTop + rowBandH - labelHeight * 0.45, stackCenterY + cardHeight * 0.5 + labelHeight * 0.44)
            return (x, stackCenterY, labelCenterY, slotW - 4)
        } else {
            let footerTop = arcBandHeight + 8
            let footerH = max(labelHeight + 16, stageHeight - footerTop)
            let rowBandH = footerH / CGFloat(max(1, rowCount))
            let labelCenterY = footerTop + rowBandH * (CGFloat(row) + 0.5)
            let stackCenterY = labelCenterY - cardHeight * 0.5
            return (x, stackCenterY, labelCenterY, slotW - 4)
        }
    }
}

/// Smooth 3D Y-axis flipping card swapping face-up to patterned deck back at exact 90°.
private struct NertsHomecomingFlipCard: View, Animatable {
    var progress: Double
    let card: WireCard
    let deckBack: String
    let prefs: PersonalPrefs
    let width: CGFloat

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let clamped = max(0, min(1, progress))
        let angle = clamped * 180.0
        let showBack = angle >= 90.0
        let radius = max(4, width * 0.09)

        ZStack {
            NertsCardFaceSurface(
                card: card,
                prefs: prefs,
                displayMode: .fanSideIndex,
                cardWidth: width,
                cornerRadius: radius
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color(red: 28.0 / 255.0, green: 34.0 / 255.0, blue: 30.0 / 255.0).opacity(0.22), lineWidth: 0.7)
            )
            .shadow(color: Color.black.opacity(0.32), radius: 3, y: 1.5)
            .opacity(showBack ? 0 : 1)
            .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.45)

            CardBackView(nerts: deckBack, width: width)
                .opacity(showBack ? 1 : 0)
                .rotation3DEffect(.degrees(angle - 180.0), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
        }
        .frame(width: width, height: width * 1.404)
    }
}
