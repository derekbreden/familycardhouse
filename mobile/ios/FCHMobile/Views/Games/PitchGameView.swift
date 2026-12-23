import SwiftUI
import FCHMobileCore

struct PitchLiveFinishAction {
    let title: String
    let subtitle: String
    let perform: () -> Void
}

struct PitchGameView: View {
    @Environment(\.tableSeats) private var tableSeats
    let snapshot: SeatViewSnapshot
    let state: PitchSeatState
    let seatID: String
    let isSolo: Bool
    let presence: TablePresenceContext
    let prefs: PersonalPrefs
    var onReviewTrick: ((PitchCompletedTrickWire) -> Void)? = nil
    var liveFinishAction: PitchLiveFinishAction? = nil
    let onAction: (JSONValue) -> Void

    @Environment(TableMenuExtras.self) private var menuExtras: TableMenuExtras?
    @Environment(TableToastCenter.self) private var toastCenter: TableToastCenter?

    @State private var trumpChoice = TrumpDeclarationState()
    @State private var selectedDiscardIDs: Set<UInt32> = []
    @State private var inspectedCardID: UInt32? = nil
    @State private var submitted: UInt64?
    @State private var swipingCardID: UInt32?
    @State private var swipe: PitchSwipe?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var trickClosing = TrickClosingState()
    private var showingTrick: PitchCompletedTrickWire? {
        guard state.currentTrick.isEmpty, state.laidHands.isEmpty, state.showingOff == nil,
              let last = state.lastTrick, last.number != trickClosing.collected else { return nil }
        return last
    }
    @State private var presentation: PitchPresentation?
    @State private var openingFinished: Date?
    @State private var trickBookSelection: TrickBookSelection?
    @State private var tallyReviewOpen = false
    @GestureState private var holdingScore = false
    @Namespace private var turnSpot
    @State private var autoPreselectedHand: Int = -1

    // Parlor Medallion connected lifecycle state
    private enum SummaryChoreographyPhase: Equatable {
        case idle
        case converging
        case peeling
        case counting
        case shortPause
        case verdict
        case sweepingBack
        case pileToCenter
        case shufflingNext
        case gameWon
    }

    private enum WonPilePose: Equatable {
        case hidden
        case leftEdge
        case converged
        case centerDeck
    }

    @State private var medallionLifted = false
    @State private var medallionSheenToken = 0
    @State private var medallionVerdictBloomToken = 0
    @State private var medallionGlideDuration: Double = ParlorMotion.morphDuration
    @State private var lastMedallionStage: String = ""
    @State private var medallionTransitionGeneration: Int = 0
    @State private var preContractLiftOrigin: CGPoint? = nil
    @State private var contractDockReadyKey: String = ""
    @State private var lastStage3DockPoint: CGPoint? = nil
    @State private var lastCollectedTrickPoint: CGPoint? = nil
    @State private var contractSlotAnchor: CGPoint? = nil

    @State private var summaryPhase: SummaryChoreographyPhase = .idle
    @State private var scoringGeneration: Int = 0
    @State private var finalChairScoresSyncedGeneration: Int = -1
    @State private var landedPointKeys: Set<String> = []
    @State private var countingPointKey: String? = nil
    @State private var countedPointKeys: Set<String> = []
    @State private var runningBidPoints: Int = 0
    @State private var runningGroupTotals: [Int: Int] = [:]
    @State private var muteBiddersForSet = false
    @State private var showScoringMat = false
    @State private var showGroupChrome = false
    @State private var wonPilePose: WonPilePose = .hidden
    @State private var wonPileLifted = false
    @State private var flyingCards: [ParlorFlyingCardItem] = []
    @State private var floatChips: [ParlorFloatChipItem] = []
    @State private var pointCardFrames: [String: CGRect] = [:]
    @State private var animatedChairScores: [String: Int] = [:]
    @State private var chairScorePulses: [String: ParlorScorePulse] = [:]
    @State private var settleProgress: Double = 0
    @State private var skipSettleRequested = false
    @State private var firedNextHandKey: String? = nil
    @State private var nextHandNeedsRetry = false
    @State private var matTallyContentHeight: CGFloat = 0

    private struct TrumpDeclarationState {
        var preview: WireSuit? = nil
        var selected: WireSuit? = nil
        var partnerStepActive: Bool = false
        var selectedPartnerRank: String? = nil

        mutating func beginDeclaration() {
            selected = preview
            partnerStepActive = false
            selectedPartnerRank = nil
        }

        mutating func reset() {
            preview = nil
            selected = nil
            partnerStepActive = false
            selectedPartnerRank = nil
        }
    }

    private struct TrickClosingState {
        var revealed: Int? = nil
        var sweeping: Int? = nil
        var collected: Int? = nil
        var shownPlace: (CGPoint, CGFloat)? = nil

        mutating func reset() {
            revealed = nil
            sweeping = nil
            collected = nil
            shownPlace = nil
        }
    }

    private struct TrickBookSelection: Identifiable {
        let trickNumber: Int
        var id: Int { trickNumber }
    }

    private struct SnapshotMotionKey: Equatable {
        let table: PitchOpening.Position.Table
        let version: UInt64
        let phase: String
    }

    private var pointsMode: String { state.rules.pointsMode }
    private var maxBidPoints: Int { state.rules.maxBid }
    private var clockwiseOpponents: [String] {
        guard let myIdx = state.seats.firstIndex(of: seatID) else {
            return state.seats.filter { $0 != seatID }
        }
        var ordered: [String] = []
        for step in 1..<state.seats.count {
            ordered.append(state.seats[(myIdx + step) % state.seats.count])
        }
        return ordered
    }

    private func displayedSeats(short: Bool) -> [String] {
        snapshot.seat == seatID ? clockwiseOpponents + [seatID] : clockwiseOpponents
    }

    private var isMyTurn: Bool {
        snapshot.phase != "hand_summary" && !snapshot.finished && snapshot.activeSeats.contains(seatID)
    }

    private var activeSortTrump: WireSuit? {
        if let declared = state.trump { return declared }
        if (snapshot.phase == "choose_trump" || snapshot.phase == "choose_trump_and_partner") && state.legal.canChooseTrump {
            return trumpChoice.selected ?? trumpChoice.preview
        }
        return trumpChoice.preview
    }

    private var orderedHand: [OrderedHandCard] {
        CardHandOrdering.orderPitchHand(
            state.yourHand,
            trump: activeSortTrump,
            pointsMode: pointsMode
        )
    }

    private var exchangePartition: PitchExchangePartition {
        CardHandOrdering.pitchExchangePartition(
            state.yourHand,
            trump: state.trump,
            pointsMode: pointsMode
        )
    }

    private var discardableIDSet: Set<UInt32> {
        Set(state.legal.discardableCardIDs)
    }

    private var mandatoryDiscardIDSet: Set<UInt32> {
        Set(state.legal.mandatoryDiscardCardIDs)
    }

    private var mandatoryKeeperIDs: Set<UInt32> {
        guard snapshot.phase == "exchange" && state.legal.canDiscard else { return [] }
        return Set(state.yourHand.map(\.id)).subtracting(discardableIDSet)
    }

    private var requiredMinDiscard: Int {
        state.legal.discardMinCards ?? max(0, state.yourHand.count - state.rules.keepCards)
    }

    private var requiredMaxDiscard: Int {
        state.legal.discardMaxCards ?? state.legal.discardableCardIDs.count
    }

    private var effectiveDiscardIDs: Set<UInt32> {
        if snapshot.phase == "exchange" && state.legal.canDiscard && autoPreselectedHand != state.handNumber && selectedDiscardIDs.isEmpty {
            return computeDefaultOffSuitDiscards()
        }
        return selectedDiscardIDs
    }

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            if geo.size.width > 0 && geo.size.height > 0,
               snapshot.seat == seatID || snapshot.seat == nil {
                activeTablePhase(size: geo.size, profile: profile)
            }
        }
        .environment(\.pitchTurnSpot, reduceMotion ? nil : turnSpot)
        .onChange(of: reduceMotion) { _, enabled in if enabled { openingFinished = presentation?.motion?.start } }
        .onChange(of: isMyTurn) { _, _ in inspectedCardID = nil }
        .onChange(of: snapshot.version) { _, _ in
            swipingCardID = nil
            swipe = nil
            syncPitchMenuActions()
            postPitchToast()
        }
        .onChange(of: selectedDiscardIDs) { _, _ in
            syncPitchMenuActions()
        }
        .onChange(of: state.trickNumber) { _, _ in inspectedCardID = nil }
        .task(id: showingTrick?.number) {
            guard let showingTrick else { return }
            do {
                if reduceMotion {
                    trickClosing.revealed = showingTrick.number
                    postTrickToast(showingTrick)
                    try await Task.sleep(for: .milliseconds(snapshot.phase == "play" ? 1200 : 1600))
                    trickClosing.sweeping = showingTrick.number
                    trickClosing.collected = showingTrick.number
                    return
                }
                let landing = showingTrick.plays.last?.burnedCards.isEmpty == false ? PitchPace.burn : PitchPace.land
                try await Task.sleep(for: .milliseconds(landing))
                trickClosing.revealed = showingTrick.number
                postTrickToast(showingTrick)
                try await Task.sleep(for: .milliseconds(PitchPace.land + PitchPace.read - landing))
                withAnimation(ParlorMotion.packetSweep(duration: Double(PitchPace.sweep) / 1000, reduceMotion: reduceMotion)) {
                    trickClosing.sweeping = showingTrick.number
                }
                try await Task.sleep(for: .milliseconds(PitchPace.sweep))
                if snapshot.phase != "play" {
                    try await Task.sleep(for: .milliseconds(PitchPace.linger))
                }
                withAnimation(ParlorMotion.cardToss(duration: 0.24, reduceMotion: reduceMotion)) {
                    trickClosing.collected = showingTrick.number
                }
            } catch { return }
        }
        .task(id: submitted) {
            guard submitted != nil else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled {
                submitted = nil
                swipe = nil
                swipingCardID = nil
            }
        }
        .sheet(item: $trickBookSelection) { selection in
            let history = state.completedTricks.isEmpty ? (state.lastTrick.map { [$0] } ?? []) : state.completedTricks
            let nextFallback = state.currentTrick.first?.seat
                ?? (snapshot.phase == "play" ? snapshot.activeSeats.first : nil)
            PitchTrickBookView(
                handNumber: state.handNumber,
                tricks: history,
                initialTrickNumber: selection.trickNumber,
                seatID: seatID,
                prefs: prefs,
                equalJokers: state.rules.firstJokerHigh,
                ledger: snapshot.phase == "hand_summary" || snapshot.phase == "game_over" ? state.lastLedger : nil,
                nextLeaderFallback: nextFallback,
                name: name
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .environment(\.equalPitchJokers, state.rules.firstJokerHigh)
        .onChange(of: snapshot.phase) { _, newPhase in
            inspectedCardID = nil
            if newPhase == "choose_trump" || newPhase == "choose_trump_and_partner" {
                trumpChoice.beginDeclaration()
            }
            if newPhase == "exchange" {
                autoPrestageOffSuitDiscards()
            } else {
                selectedDiscardIDs.removeAll()
                if newPhase == "play" {
                    trumpChoice.preview = nil
                }
            }
        }
        .onChange(of: state.handNumber) { _, _ in
            trickClosing.reset()
            trumpChoice.reset()
            submitted = nil
            swipe = nil
            swipingCardID = nil
            trickBookSelection = nil
            tallyReviewOpen = false
            selectedDiscardIDs.removeAll()
            inspectedCardID = nil
            autoPreselectedHand = -1
            resetSummaryChoreography()
        }
        .onChange(of: trickBookSelection != nil || tallyReviewOpen, initial: true) { _, isOpen in
            menuExtras?.isLocalOverlayPresented = isOpen
        }
        .onChange(of: menuExtras?.actionFailureNonce ?? 0) { _, _ in
            handleActionFailureRecovery()
        }
        .onAppear {
            if trickClosing.collected == nil { trickClosing.collected = state.lastTrick?.number }
            if snapshot.phase == "exchange" {
                autoPrestageOffSuitDiscards()
            }
            if snapshot.phase == "choose_trump" || snapshot.phase == "choose_trump_and_partner" {
                trumpChoice.beginDeclaration()
            }
            syncPitchMenuActions()
            postPitchToast()
        }
        .onDisappear {
            menuExtras?.gameActions = []
            menuExtras?.isLocalOverlayPresented = false
            scoringGeneration += 1
            medallionTransitionGeneration += 1
        }
    }

    private func syncPitchMenuActions() {
        guard let extras = menuExtras else { return }
        var actions: [TableMenuAction] = []
        if snapshot.phase == "exchange" && state.legal.canDiscard {
            let differs = effectiveDiscardIDs != computeDefaultOffSuitDiscards()
            if differs {
                actions.append(TableMenuAction(
                    id: "pitch.resetOffSuit",
                    title: "Reset off-suit discards",
                    icon: "arrow.uturn.backward",
                    detail: "Restore default off-suit discards"
                ) {
                    HouseHaptics.selection()
                    autoPrestageOffSuitDiscards()
                })
            }
        }
        extras.gameActions = actions
    }

    private func postTrickToast(_ trick: PitchCompletedTrickWire) {
        guard let toastCenter, let final = trick.plays.last else { return }
        let card = state.rules.firstJokerHigh && final.card.joker != nil ? "Joker" : final.card.displayShortLabel
        let title = final.seat == trick.winner
            ? "\(name(trick.winner)) won with \(card)"
            : "\(name(trick.winner)) won the trick"
        let detail = final.seat == trick.winner ? nil : "\(name(final.seat)) played \(card)"
        toastCenter.post(
            key: "pitch:trick:\(state.handNumber):\(trick.number)",
            title: title,
            detail: detail,
            duration: 3.4
        )
    }

    private func postPitchToast() {
        guard let toastCenter else { return }
        if snapshot.phase == "cut" && !state.legal.canCut && !state.legal.canDecline {
            toastCenter.post(
                key: "pitch:cut:\(state.handNumber):\(state.cutter)",
                title: "\(name(state.cutter)) to cut",
                duration: 3.6
            )
        } else if snapshot.phase == "exchange" {
            if !state.legal.canDiscard {
                toastCenter.post(
                    key: "pitch:discwait:\(state.handNumber)",
                    title: "Waiting for other players to discard",
                    duration: 3.4
                )
            } else if state.goingAlone,
                      state.auction.highBidder == seatID,
                      let called = state.calledPartnerLabel,
                      !called.isEmpty,
                      called.lowercased() != "going alone" {
                toastCenter.post(
                    key: "pitch:alone:\(state.handNumber)",
                    title: "\(PlayingSuit.applyingTextPresentation(to: called)) was in the kitty",
                    detail: "Playing alone",
                    tone: .warning,
                    duration: 4.5
                )
            }
        } else if (snapshot.phase == "kitty" || beforeFirstLead), let pass = state.recentKittyPass {
            let who = pass.from == seatID ? "You" : name(pass.from)
            let to = pass.to == seatID ? "you" : name(pass.to)
            let kept = pass.kept > 0 ? " kept \(pass.kept) and" : ""
            toastCenter.post(
                key: "pitch:kpass:\(state.handNumber):\(state.kittyPasses.count):\(pass.from):\(pass.to)",
                title: "\(who)\(kept) passed to \(to)",
                detail: state.stockCount > 0 ? "\(state.stockCount) left in kitty" : nil,
                duration: 3.8
            )
        }
    }

    private var turn: String {
        switch snapshot.phase {
        case "cut": "cut"
        case "auction": "bid"
        case "choose_trump", "choose_trump_and_partner": "trump"
        case "kitty": "kitty"
        case "exchange": "discard"
        case "play": state.showingOff != nil ? "turn" : state.currentTrick.isEmpty ? "lead" : "play"
        default: "turn"
        }
    }

    private var bidMotion: Animation? {
        reduceMotion || !(snapshot.phase == "auction" || snapshot.phase.hasPrefix("choose_trump")) ? nil :
            .easeInOut(duration: 0.34)
    }

    private var actor: String? {
        if showingTrick != nil || submitted == snapshot.version ||
           snapshot.phase == "hand_summary" || snapshot.finished { return nil }
        return isMyTurn ? seatID : snapshot.activeSeats.first
    }

    private func name(_ seat: String) -> String {
        seat == seatID ? "You" : tableSeats.displayName(seat, selfSeatID: seatID)
    }

    private func turnLabel(for seat: String, during motion: PitchOpening?) -> String? {
        if let motion {
            guard motion.play == nil else { return nil }
            let receiving = motion.kind == .handoff ? state.kittyPasses.last?.to : motion.before.holder
            guard (state.kitty.holder ?? receiving) == seat else { return nil }
            return tableSeats.possessive(seat, selfSeatID: seatID, noun: "kitty")
        }
        return actor == seat ? tableSeats.possessive(seat, selfSeatID: seatID, noun: turn) : nil
    }

    private func paper(_ card: WireCard, width: CGFloat, onTable: Bool = false) -> PitchPaper {
        PitchPaper(card: card, prefs: prefs, equalJokers: state.rules.firstJokerHigh, width: width, onTable: onTable)
    }

    private func paperSuitInk(for label: String) -> Color {
        if label.contains("♥") { return HousePalette.suitColor(for: .hearts, highContrast: prefs.highContrast) }
        if label.contains("♦") { return HousePalette.suitColor(for: .diamonds, highContrast: prefs.highContrast) }
        if label.contains("♣") { return HousePalette.suitColor(for: .clubs, highContrast: prefs.highContrast) }
        if label.contains("♠") { return HousePalette.suitColor(for: .spades, highContrast: prefs.highContrast) }
        return ScorePadPalette.inkHeader
    }

    @ViewBuilder
    private func bidInfo(_ seat: String, small: Bool, named: Bool = false, maxWidth: CGFloat? = nil) -> some View {
        if snapshot.phase == "auction" {
            if let entry = state.auction.history.last(where: { $0.seat == seat }) {
                let leading = state.auction.highBidder == seat
                let value = switch entry.bid {
                case .pass: "Pass"
                case .moon: "Moon"
                case .bid(let amount): leading ? "High \(amount)" : "Bid \(amount)"
                }
                Text(value)
                    .font(.system(size: small ? 13 : 17, weight: leading ? .bold : .medium))
                    .foregroundStyle(leading ? ScorePadPalette.inkHeader : HousePalette.textSecondary)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(leading ? ScorePadPalette.paperTop : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                    .accessibilityLabel(name(seat) + ", " + value)
                    .transition(reduceMotion ? .identity : .offset(y: -10).combined(with: .opacity))
            }
        } else if state.auction.highBidder == seat {
            let size: CGFloat = small ? 10 : 14
            let bidderName = name(seat)
            let bidderHeadingSize = named ? CGFloat(PlayerName.displayFontSize(for: bidderName, preferred: Double(size))) : size
            let bidderMinScale = named ? CGFloat(PlayerName.minimumScaleFactor(for: bidderName, nominalSize: Double(bidderHeadingSize))) : 0.68
            let extraTeammates = state.partnerRevealed && state.biddingTeam.count > 2
                ? state.biddingTeam.filter { $0 != seat }.map(name)
                : []
            let revealedPartner = state.partnerRevealed ? state.partnerSeat : nil
            let revealedPartners: [String] = state.goingAlone
                ? []
                : (!extraTeammates.isEmpty ? extraTeammates : (revealedPartner.map { [name($0)] } ?? []))
            let dividerHeight: CGFloat = revealedPartners.count > 1 ? size * 3.4 : size * 2.6
            HStack(spacing: size * 0.4) {
                VStack(spacing: 2) {
                    Text(named ? "\(bidderName)’s bid" : "Bid")
                        .font(.system(size: bidderHeadingSize, weight: .medium))
                        .lineLimit(1).minimumScaleFactor(bidderMinScale)
                    Text(state.auction.highBidMoon ? "Moon" : "\(state.auction.highBid ?? 0)")
                        .font(.system(size: size * 1.4, weight: .bold))
                        .overlay(Ellipse().stroke(lineWidth: 1.3).padding(.horizontal, -3).rotationEffect(.degrees(-9)))
                }
                if let trump = state.trump {
                    Divider().frame(height: dividerHeight)
                    VStack(spacing: 2) {
                        Text("Trump").lineLimit(1).minimumScaleFactor(0.75)
                        Image(systemName: trump.playingSuit.sfSymbolName)
                            .font(.system(size: size * 1.5))
                            .foregroundStyle(HousePalette.suitColor(for: trump.playingSuit, highContrast: prefs.highContrast))
                            .accessibilityLabel(trump.rawValue)
                    }
                }
                if state.goingAlone || !revealedPartners.isEmpty || state.calledPartnerLabel != nil {
                    Divider().frame(height: dividerHeight)
                    VStack(spacing: 2) {
                        Text(state.goingAlone ? "Play" : revealedPartners.isEmpty ? "Call" : "With").lineLimit(1)
                        if !revealedPartners.isEmpty {
                            VStack(spacing: 1) {
                                ForEach(Array(revealedPartners.enumerated()), id: \.offset) { _, teammate in
                                    let pSize = CGFloat(PlayerName.displayFontSize(for: teammate, preferred: Double(size * 1.3)))
                                    let pMinScale = CGFloat(PlayerName.minimumScaleFactor(for: teammate, nominalSize: Double(pSize)))
                                    Text(teammate)
                                        .font(.system(size: pSize, weight: .bold))
                                        .foregroundStyle(ScorePadPalette.inkHeader)
                                        .lineLimit(1)
                                        .minimumScaleFactor(pMinScale)
                                }
                            }
                            .frame(minWidth: 74)
                        } else if state.goingAlone {
                            Text("Alone")
                                .font(.system(size: size * 1.3, weight: .bold))
                                .foregroundStyle(ScorePadPalette.inkHeader)
                                .lineLimit(1).minimumScaleFactor(0.68)
                                .frame(maxWidth: max(size * 6.5, 76))
                        } else if let raw = state.calledPartnerLabel, let parsed = InlineCardToken.parseLabel(raw) {
                            let ink = HousePalette.suitColor(for: parsed.suit, highContrast: prefs.highContrast)
                            InlineCardToken(
                                rank: parsed.rank,
                                suit: parsed.suit,
                                fontSize: size * 1.3,
                                weight: .bold,
                                suitSpacing: 1.75,
                                rankColor: ink,
                                suitColor: ink
                            )
                            .minimumScaleFactor(0.68)
                            .frame(maxWidth: max(size * 6.5, 76))
                        } else {
                            let value = PlayingSuit.applyingTextPresentation(to: state.calledPartnerLabel ?? "")
                            Text(value)
                                .font(.system(size: size * 1.3, weight: .bold))
                                .foregroundStyle(paperSuitInk(for: value))
                                .lineLimit(1).minimumScaleFactor(0.68)
                                .frame(maxWidth: max(size * 6.5, 76))
                        }
                    }
                }
            }
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(ScorePadPalette.inkHeader)
            .padding(.vertical, 4).padding(.horizontal, 6)
            .background(ScorePadPalette.paperTop, in: RoundedRectangle(cornerRadius: 5))
            .frame(maxWidth: maxWidth ?? (small ? 216 : 290))
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var beforeFirstLead: Bool {
        snapshot.phase == "play" && state.lastTrick == nil && state.currentTrick.isEmpty
    }

    private var exchangeVisible: Bool {
        snapshot.seat == seatID && state.rules.effectiveTrumpOnly && !state.exchangeLog.isEmpty &&
            state.lastTrick == nil && (snapshot.phase == "play" || snapshot.phase == "kitty" || snapshot.phase == "exchange")
    }

    private var peerExchanges: [PitchPeerExchange] {
        guard exchangeVisible else { return [] }
        return clockwiseOpponents.compactMap { seat in
            guard let summary = state.seatExchange[seat],
                  summary.drewFromKitty > 0 || summary.burnedTrumps > 0 || summary.kittyCardsLooked > 0
            else { return nil }
            return PitchPeerExchange(
                id: seat,
                name: name(seat),
                draws: summary.drewFromKitty,
                burns: summary.burnedTrumps,
                looked: summary.kittyCardsLooked
            )
        }
    }

    private var nextDealer: String? {
        guard let dealer = state.seats.firstIndex(of: state.dealer) else { return nil }
        return state.seats[(dealer + 1) % state.seats.count]
    }

    private var nextDealerHeadline: String {
        let nextHand = state.handNumber + 1
        let next = nextDealer ?? state.seats.first ?? seatID
        return next == seatID
            ? "You deal Hand \(nextHand)"
            : "\(tableSeats.displayName(next, selfSeatID: seatID)) deals Hand \(nextHand)"
    }

    private var isAnyOverlayOpen: Bool {
        trickBookSelection != nil || tallyReviewOpen || holdingScore || (menuExtras?.isOverlayPresented ?? false)
    }

    private func authoritativeScore(for seat: String) -> Int {
        if let direct = snapshot.scores[seat] { return direct }
        if let fromLedger = state.lastLedger?.cumulativeScores[seat] { return fromLedger }
        let built = PitchScorePadBuilder.columns(for: state, seatID: seatID, tableSeats: tableSeats)
        if let col = built.columns.first(where: { built.teamMembers[$0.id]?.contains(seat) == true }),
           let rep = built.teamMembers[col.id]?.first {
            return snapshot.scores[rep] ?? state.lastLedger?.cumulativeScores[rep] ?? 0
        }
        return 0
    }

    private func displayChairScore(for seat: String) -> Int {
        if let animated = animatedChairScores[seat] {
            return animated
        }
        return authoritativeScore(for: seat)
    }

    private func chairPulse(for seat: String) -> ParlorScorePulse {
        if let active = chairScorePulses[seat], active != .none {
            return active
        }
        if snapshot.finished || state.winner != nil {
            let built = PitchScorePadBuilder.columns(for: state, seatID: seatID, tableSeats: tableSeats)
            if let winnerCol = built.columns.first(where: \.isWinner),
               built.teamMembers[winnerCol.id]?.contains(seat) == true {
                return .winner
            }
        }
        return .none
    }

    private func resetSummaryChoreography() {
        scoringGeneration += 1
        finalChairScoresSyncedGeneration = -1
        summaryPhase = .idle
        landedPointKeys = []
        countingPointKey = nil
        countedPointKeys = []
        runningBidPoints = 0
        runningGroupTotals = [:]
        muteBiddersForSet = false
        showScoringMat = false
        showGroupChrome = false
        wonPilePose = .hidden
        wonPileLifted = false
        flyingCards = []
        floatChips = []
        animatedChairScores = [:]
        chairScorePulses = [:]
        settleProgress = 0
        skipSettleRequested = false
        firedNextHandKey = nil
        nextHandNeedsRetry = false
        matTallyContentHeight = 0
        medallionLifted = false
        contractDockReadyKey = ""
        pointCardFrames = [:]
        contractSlotAnchor = nil
        lastStage3DockPoint = nil
        lastCollectedTrickPoint = nil
        preContractLiftOrigin = nil
    }

    private func parlorCallDisplay(for bidder: String) -> ParlorCallDisplay {
        if state.goingAlone { return .alone }
        let extraTeammates = state.partnerRevealed && state.biddingTeam.count > 2
            ? state.biddingTeam.filter { $0 != bidder }.map(name)
            : []
        let revealedPartner = state.partnerRevealed ? state.partnerSeat : nil
        let revealedPartners: [String] = !extraTeammates.isEmpty
            ? extraTeammates
            : (revealedPartner.map { [name($0)] } ?? [])
        if !revealedPartners.isEmpty {
            return .partners(revealedPartners)
        }
        if let raw = state.calledPartnerLabel, !raw.isEmpty {
            return .call(raw)
        }
        return .none
    }

    private var winningHeadline: String? {
        guard snapshot.finished || state.winner != nil else { return nil }
        let built = PitchScorePadBuilder.columns(for: state, seatID: seatID, tableSeats: tableSeats)
        guard let winner = built.columns.first(where: \.isWinner) else { return nil }
        let rawNames = (winner.subtitle ?? winner.title).components(separatedBy: " · ")
        let joined = rawNames.count <= 2
            ? rawNames.joined(separator: " & ")
            : rawNames.dropLast().joined(separator: ", ") + " & " + (rawNames.last ?? "")
        return "\(joined) won the game"
    }

    private var gameWinMedallionInfo: (title: String, subtitle: String, perform: (() -> Void)?) {
        if let liveFinishAction {
            return (liveFinishAction.title, liveFinishAction.subtitle, liveFinishAction.perform)
        }
        if let restart = menuExtras?.onStartNewGame {
            return ("Play again", "\(state.seats.count)-handed Pitch", restart)
        }
        return ("Game over", "\(state.seats.count)-handed Pitch", nil)
    }

    @ViewBuilder
    private func chair(_ seat: String, width: CGFloat, height: CGFloat, back: CGFloat,
                       belowH: CGFloat, tuckPx: CGFloat, useDock: Bool, scoring: Bool,
                       opening: PitchOpening?, fromStock: CGSize) -> some View {
        let count = state.handCounts[seat] ?? 0
        let exchange = exchangeVisible || opening?.play != nil ? state.seatExchange[seat] : nil
        let turnText = turnLabel(for: seat, during: opening)
        let local = seat == seatID
        let isOut = !local && state.outHands.contains(where: { $0.seat == seat }) && snapshot.phase == "play"
        let liveScore = displayChairScore(for: seat)
        let pulse = chairPulse(for: seat)
        if useDock {
            let showDockCards = !local && !scoring
            PitchCamera(
                name: name(seat), seat: seat, isSelf: local,
                video: local ? presence.selfVideoState() : presence.videoState(for: seat),
                turn: local ? nil : turnText, width: width, height: height,
                dockOut: showDockCards && isOut,
                dockCount: showDockCards && !isOut ? count : 0,
                dockSummary: exchange,
                dockOpening: showDockCards ? opening : nil,
                dockFromStock: fromStock,
                useDock: true,
                score: liveScore,
                scorePulse: pulse
            )
        } else {
            ZStack(alignment: .top) {
                if !local && !scoring {
                    if isOut {
                        Text("Out")
                            .font(.system(size: min(16, back * 0.85), weight: .medium, design: .serif).italic())
                            .foregroundStyle(.white)
                            .frame(width: width, height: belowH)
                            .offset(y: height)
                            .accessibilityLabel("\(name(seat)) is out, 0 cards left")
                            .zIndex(1)
                    } else if count > 0 || opening != nil {
                        PitchBacks(seat: seat, name: name(seat), count: count, summary: exchange,
                                   opening: opening, width: width, back: back, fromStock: fromStock)
                            .offset(y: height - tuckPx)
                            .zIndex(1)
                    }
                }
                PitchCamera(
                    name: name(seat), seat: seat, isSelf: local,
                    video: local ? presence.selfVideoState() : presence.videoState(for: seat),
                    turn: local ? nil : turnText, width: width, height: height,
                    score: liveScore,
                    scorePulse: pulse
                )
                .shadow(color: .black.opacity(0.32), radius: 5, x: 0, y: 3)
                .zIndex(2)
            }
            .frame(width: width, height: height + belowH, alignment: .top)
        }
    }

    private func yourSeat(width: CGFloat, back: CGFloat, vertical: Bool, small: Bool, count: Int,
                          medallionReserve: CGSize? = nil) -> some View {
        let owner = state.auction.highBidder == seatID
        let size = min(back, vertical ? (small ? 20 : 25) : (small ? 16 : 21))
        let hasHorizontalReserve = !vertical && owner && medallionReserve != nil
        let horizontalChairBudget = hasHorizontalReserve
            ? max(36, width - (medallionReserve?.width ?? 0) - 6)
            : width
        let span = vertical
            ? max(36, width - 37)
            : owner ? min(width * 0.38, horizontalChairBudget) : min(124, width)
        let group = vertical ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 6))
        let chair = vertical ? AnyLayout(HStackLayout(spacing: 4)) : AnyLayout(VStackLayout(spacing: 1))
        return group {
            if owner, let reserve = medallionReserve {
                Color.clear
                    .frame(width: min(reserve.width, width), height: reserve.height)
                    .background {
                        GeometryReader { geo in
                            let f = geo.frame(in: .named("pitchTable"))
                            Color.clear.preference(
                                key: ParlorContractSlotKey.self,
                                value: CGPoint(x: f.midX, y: f.midY)
                            )
                        }
                    }
            }
            chair {
                Text("You")
                    .font(.system(size: CGFloat(PlayerName.displayFontSize(for: "You", preferred: small ? 16 : 17)), weight: .semibold))
                    .lineLimit(1)
                    .foregroundStyle(.white)
                if count > 0 {
                    PitchBacks(seat: seatID, name: "You", count: count, summary: nil, opening: nil,
                               width: min(span, size * (1.32 + CGFloat(count - 1) * 0.66)), back: size, fromStock: .zero)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: hasHorizontalReserve ? horizontalChairBudget : nil)
        }
        .frame(width: width)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(yourSeatDescription(count: count))
        .allowsHitTesting(false)
    }

    private func yourSeatDescription(count: Int) -> String {
        var result = "You have \(count) " + (count == 1 ? "card" : "cards")
        if state.auction.highBidder == seatID {
            result += state.auction.highBidMoon ? ", shot the moon" : ", bid \(state.auction.highBid ?? 0)"
            if let trump = state.trump { result += ", \(trump.rawValue) trump" }
            if state.goingAlone { result += ", playing alone" }
            else if state.partnerRevealed {
                let partners = state.biddingTeam.filter { $0 != seatID }.map(name).joined(separator: " and ")
                if !partners.isEmpty { result += ", with " + partners }
            } else if let call = state.calledPartnerLabel { result += ", called " + call }
        }
        return result
    }

    private func trickPaper(
        _ play: PitchTrickPlayWire, index: Int, layout: PitchTrickPlaces, scale: CGFloat, angle: Angle,
        position: CGPoint, won: Bool, gathered: Bool, motion: PitchOpening?, source: CGPoint, hand: PitchOpening.Position
    ) -> some View {
        let depth: Double = gathered && won ? 9 : Double(index)
        let verb = index == 0 ? "led" : "played"
        let burned = play.burnedCards.map { paper($0, width: layout.card).spokenName }
        let spoken = "\(name(play.seat)) \(verb) \(play.card.shortLabel)" +
            (burned.isEmpty ? "" : ", burned " + burned.joined(separator: ", "))
        return PitchPlayStack(play: play, paper: { paper($0, width: $1, onTable: $2) }, opening: motion,
                              source: source, width: layout.card, tuck: layout.tuck, center: position,
                              angle: angle, won: won, gathered: gathered, scale: scale, hand: hand)
            .zIndex(depth)
            .transition(.identity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
    }

    private func playCards(_ trick: PitchTrickLayout, width: CGFloat, top: CGFloat, bottom: CGFloat, row: Bool, short: Bool,
                           motion: PitchOpening?, hand: PitchOpening.Position, release: PitchRelease?,
                           sourceFor: @escaping (String) -> CGPoint) -> some View {
        let previous = state.currentTrick.isEmpty && state.showingOff == nil ? state.lastTrick : nil
        let closing = showingTrick ?? previous
        let plays = trick.plays
        let result = closing != nil && (trickClosing.revealed == closing?.number || showingTrick == nil)
        let gathered = result && (trickClosing.sweeping == closing?.number || showingTrick == nil)
        let lane = width * (row ? 0.95 : short ? 0.59 : 0.51)
        let room = max(64, bottom - top)
        let label: CGFloat = width < 740 || short ? 22 : 27
        let maxCard = min((room - label - 6) / 1.46, lane * 0.35, 160)
        let places = trick.burns.count
        let layout = PitchTrickPlaces(lane: lane, maxCard: maxCard, places: places, burns: trick.burns)
        let card = layout.card
        let step = layout.step
        let small = min(card * 0.62, width < 740 ? 47 : 63)
        let seats = displayedSeats(short: short)
        let winner = closing?.winner ?? ""
        let seatCount = CGFloat(max(1, seats.count))
        let recipient = seats.firstIndex(of: winner).map { (CGFloat($0) + 0.5) / seatCount } ?? 0.5
        let swing = max(0, lane / 2 - small / 2 - 11)
        let offset = min(swing, max(-swing, (recipient - 0.5) * (row ? width : lane)))
        let x = width / 2 + offset
        let pileHalfH = small * 0.7
        let captionH = label * 1.7 + 4
        let fitsStackedCaption = small * 1.4 + captionH + 8 <= room
        let minPileY = top + pileHalfH + 4
        let maxPileY = fitsStackedCaption
            ? max(minPileY, bottom - pileHalfH - captionH - 4)
            : max(minPileY, bottom - pileHalfH - 4)
        let y: CGFloat = if !fitsStackedCaption {
            (top + bottom) / 2
        } else if winner == seatID {
            maxPileY
        } else {
            minPileY
        }
        let center = (top + bottom - label) / 2
        let count = CGFloat(places)
        let scale: CGFloat = gathered ? small / card : 1
        let rotation: Double = gathered ? 4 : 1.4
        let size = gathered ? small : card
        return ZStack {
            ForEach(Array(plays.enumerated()), id: \.element.id) { i, play in
                let delta = CGFloat(i) - (count - 1) / 2
                let won = result && play.seat == winner
                let paperX: CGFloat = gathered ? x + delta * 3 : width / 2 + layout.offset(i)
                let point = CGPoint(x: paperX, y: gathered ? y : center)
                let angle = Angle.degrees(Double(delta) * rotation)
                trickPaper(play, index: i, layout: layout, scale: scale, angle: angle,
                           position: point, won: won, gathered: gathered, motion: motion,
                           source: sourceFor(play.seat), hand: hand)
                if !gathered && motion?.play != play {
                    let tucked = CGFloat(play.burnedCards.count) * layout.tuck
                    let slot = (i == places - 1 ? size : min(size, step)) + tucked
                    let seatLabel = name(play.seat)
                    let captionSize = CGFloat(PlayerName.displayFontSize(for: seatLabel, preferred: Double(label * 0.69)))
                    let captionMinScale = CGFloat(PlayerName.minimumScaleFactor(for: seatLabel, nominalSize: Double(captionSize)))
                    let captionWidth = max(slot - 2, won ? 84 : 74)
                    let rawX = paperX - (size - slot) / 2 - tucked
                    let captionX = min(max(captionWidth / 2 + 4, rawX), width - captionWidth / 2 - 4)
                    let captionY = center + size * 0.72 + label / 2
                    VStack(spacing: 0) {
                        HStack(spacing: 2) {
                            if won {
                                Text("✓")
                                    .font(.system(size: max(11, captionSize * 0.88), weight: .bold))
                            }
                            Text(seatLabel)
                                .font(.system(size: captionSize, weight: .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(captionMinScale)
                        }
                        if i == 0 && !won {
                            Text("led")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.76))
                                .lineLimit(1)
                        }
                    }
                    .foregroundStyle(won ? CardHandTone.feltMint : Color.white)
                    .frame(width: captionWidth, alignment: tucked > 0 ? .trailing : .center)
                    .position(x: captionX, y: captionY)
                    .accessibilityHidden(true)
                }
            }
            if let shown = state.showingOff, places > plays.count {
                let aim = CGPoint(x: width / 2 + layout.offset(plays.count), y: center)
                let from = release?.source(shown.card, seat: shown.seat, chair: sourceFor(shown.seat))
                let face = paper(shown.card, width: card, onTable: true)
                let shownLabel = name(shown.seat)
                let shownSize = CGFloat(PlayerName.displayFontSize(for: shownLabel, preferred: Double(label * 0.69)))
                let shownMinScale = CGFloat(PlayerName.minimumScaleFactor(for: shownLabel, nominalSize: Double(shownSize)))
                PitchFaceUpCard(paper: face, origin: from, center: aim, degrees: 5)
                    .accessibilityLabel("\(shownLabel) showing \(face.spokenName)")
                    .onChange(of: aim, initial: true) { _, point in trickClosing.shownPlace = (point, card) }
                    .zIndex(9)
                Text(shownLabel)
                    .font(.system(size: shownSize, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(shownMinScale)
                    .frame(width: max(card, 74))
                    .position(x: aim.x, y: center + card * 0.73 + label / 2)
                    .accessibilityHidden(true)
            }
            if gathered, let closing {
                Button {
                    HouseHaptics.light()
                    trickBookSelection = TrickBookSelection(trickNumber: closing.number)
                } label: {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.white.opacity(0.001))
                        .frame(width: max(52, small + 22), height: max(48, small * 1.5 + 6))
                        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(FeltChromePressStyle(cornerRadius: 10))
                .accessibilityLabel("Review trick \(closing.number), won by \(name(closing.winner))")
                .position(x: x, y: y)
                .onChange(of: CGPoint(x: x, y: y), initial: true) { _, pt in
                    lastCollectedTrickPoint = pt
                }
                .zIndex(10)
            }
        }
    }

    private func turnedHands(at point: CGPoint, width: CGFloat, release: PitchRelease?,
                             sourceFor: @escaping (String) -> CGPoint) -> some View {
        let hands = state.outHands
        let cards = hands.flatMap { hand in hand.cards.map { (seat: hand.seat, card: $0) } }
        let arriving = release.map { hands.dropFirst($0.before.outCount).flatMap(\.cards) } ?? []
        let start = max(0, cards.count - arriving.count - 5)
        let spoken = hands.map { hand in
            name(hand.seat) + " put down " + hand.cards.map { paper($0, width: width).spokenName }.joined(separator: ", ")
        }.joined(separator: ". ")
        return ZStack {
            ForEach(Array(cards.dropFirst(start).enumerated()), id: \.element.card.id) { i, item in
                let fromAce = release?.before.showingOff?.card == item.card
                let origin = arriving.contains(item.card)
                    ? fromAce ? trickClosing.shownPlace : release?.source(item.card, seat: item.seat, chair: sourceFor(item.seat))
                    : nil
                let delta = CGFloat((start + i) % 4) - 1.5
                let destination = CGPoint(x: point.x + delta * 2.7, y: point.y + (i.isMultiple(of: 2) ? -2 : 2))
                PitchFaceUpCard(paper: paper(item.card, width: width, onTable: true),
                                origin: origin, center: destination, degrees: Double(delta) * 6)
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Face up by " + (nextDealer.map(name) ?? "the next dealer") + ". " + spoken)
    }

    private func placeCards(_ hand: PitchOpening.Position, label: CGFloat, choices: Set<UInt32>, isLocked: Bool) -> some View {
        let cards = hand.hand
        let places = hand.layout
        let burns = hand.setAside
        let size = places.card
        let preview = cards.filter { burns.contains($0.id) }.map { paper($0, width: size).spokenName }
        return ZStack(alignment: .topLeading) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { index, item in
                let upper = index < places.first
                let span = places.exposed(index, count: cards.count)
                let burn = burns.contains(item.id)
                let drawn = hand.raised(item)
                let held = swipe?.card == item.id && submitted == snapshot.version ? swipe?.offset ?? 0 : 0
                let tone = PitchHandTone(item.id, choices: choices, setAside: burn)
                let playable = tone == .choice
                let showOnly = state.legal.showOffCardIDs.contains(item.id)
                let onTable = state.showingOff?.card.id == item.id
                let selected = inspectedCardID == item.id && swipingCardID == nil && playable && !isLocked
                PitchHeldCard(paper: paper(item, width: size), selected: selected,
                              tone: tone, showOnly: showOnly, isLocked: isLocked,
                              labelHeight: label, span: span, tracking: { dragging in
                    if dragging && playable && !isLocked { swipingCardID = item.id }
                    else if swipingCardID == item.id { swipingCardID = nil }
                }, select: {
                    guard !isLocked else { return }
                    HouseHaptics.selection()
                    inspectedCardID = item.id
                }, onInertTap: {
                    if inspectedCardID != nil {
                        inspectedCardID = nil
                    }
                }, heldOffset: held, play: { offset in
                    guard submitted != snapshot.version, playable, showingTrick == nil else { return }
                    swipe = offset < 0 ? PitchSwipe(card: item.id, offset: offset) : nil
                    submitted = snapshot.version
                    inspectedCardID = nil
                    HouseHaptics.medium()
                    onAction(["action": showOnly ? "show_off_card" : "play_card", "card_id": .from(item.id)])
                })
                .opacity(onTable ? 0 : 1)
                .accessibilityHidden(onTable)
                .allowsHitTesting(!onTable)
                .accessibilityHint(showOnly ? "Show this ace and wait before saying you’re out." : "")
                .accessibilityValue(selected && !preview.isEmpty ?
                    "Playing this card burns " + preview.joined(separator: ", ") : burn ? "Set aside to burn under your first play" : drawn ? "Drawn from the kitty" : "")
                .position(hand.center(index))
                .zIndex(held < 0 || swipingCardID == item.id ? 2 : upper ? 0 : 1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func accessibleHandOverlay(_ hand: PitchOpening.Position) -> some View {
        let cards = hand.hand
        let places = hand.layout
        return ZStack(alignment: .topLeading) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { index, item in
                let burn = hand.setAside.contains(item.id)
                let drawn = hand.raised(item)
                Color.white.opacity(0.001)
                    .frame(width: places.card, height: places.card * 1.4)
                    .position(hand.center(index))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(paper(item, width: places.card).spokenName)
                    .accessibilityValue(burn ? "Set aside to burn under your first play" : drawn ? "Drawn from the kitty" : "")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private func activeTablePhase(size: CGSize, profile: TableLayoutProfile) -> some View {
        let w = size.width, h = size.height
        let short = h < 470 && w > h
        let stacked = !short && (w < 740 || w < 965 && h > w * 1.24)
        let scoring = showingTrick == nil && (snapshot.phase == "hand_summary" || snapshot.phase == "game_over" || snapshot.finished)
        let play = snapshot.phase == "play" || showingTrick != nil
        let exchanging = snapshot.phase == "exchange" && state.legal.canDiscard
        let count = orderedHand.count
        let phone = stacked && w < 620
        let cropped = phone || short || (!stacked && h < 950 && play)
        let first = stacked && count > 6 ? count / 2 : 0
        let target = stacked ? min(w < 620 ? 116 : 150, h * (h < 700 ? 0.14 : 0.165)) :
            short ? min(108, h * 0.26) : min(150, max(h * 0.17, w * 0.13), h * 0.19)
        let card = max(24, floor(min(target, stacked ? (w - 36) / 3 : (w - 68) / 6)))
        let label = max(44, round(card * 0.35))
        let margin: CGFloat = cropped && !exchanging ? 0 : short || stacked ? 9 : 20
        let visible = card * (cropped ? 0.96 : 1.4)
        let peers = peerExchanges
        let closingTrick = showingTrick ?? (state.currentTrick.isEmpty && state.showingOff == nil ? state.lastTrick : nil)
        let trickResult = closingTrick != nil && (trickClosing.revealed == closingTrick?.number || showingTrick == nil)
        let trickGathered = trickResult && (trickClosing.sweeping == closingTrick?.number || showingTrick == nil)
        let trick = PitchTrickLayout(state, viewer: seatID, gathered: trickGathered)
        let reserveLane = play && (!state.currentTrick.isEmpty || state.lastTrick == nil || showingTrick != nil)
        let lift = reserveLane && trick.reserveDrawLift ? PitchHandPlaces.drawLift(card) : 0
        let above: CGFloat = play ? label + 6 + lift : snapshot.phase == "auction" ? 48 : snapshot.phase == "kitty" ? 28 : 8
        let rowTab: CGFloat = play ? label + 6 : snapshot.phase == "kitty" ? 27 : 0
        let rowStep: CGFloat = cropped ? ceil(card * 0.74) + rowTab : card * 1.4 + max(9, rowTab)
        let naturalStep: CGFloat = first == 0 ? 0 : rowStep
        let opponents = clockwiseOpponents
        let chairs = displayedSeats(short: short)
        let sixRails = !short && chairs.count >= 6 && w >= 920 && h >= 620
        let rails = short || sixRails
        let twoRowSeats = !rails && stacked && chairs.count >= 6
        let row = !rails && (stacked || chairs.count > 3)
        let leftRailCount = chairs.count / 2
        let rightRailCount = chairs.count - leftRailCount
        let maxRailCount = max(leftRailCount, rightRailCount)
        let threeDeep = rails && maxRailCount >= 3
        let middle = leftRailCount
        let n = CGFloat(max(1, chairs.count))
        let rail = sixRails ? min(244, w * 0.194) : min(w * 0.17, h * 0.37)
        let gap: CGFloat = phone ? 4 : 6
        let baseCamera = max(
            24,
            rails ? rail
                : twoRowSeats ? floor((w - 24) / 3)
                : row ? min((w - (n + 1) * gap) / n, h * 0.31, 340)
                : min(w * 0.222, h * 0.32, 352)
        )
        let isNarrowSeat = twoRowSeats || stacked || short
        let useDock = baseCamera >= 210 || (row && !isNarrowSeat && (w - (n + 1) * gap) / n >= 210)
        let baseCardGap = min(16, max(4, baseCamera * (sixRails || twoRowSeats ? 0.03 : 0.06)))
        let baseBack = max(
            12,
            min(
                baseCamera * (sixRails ? 0.16 : 0.235),
                h * (twoRowSeats ? 0.021 : stacked ? 0.029 : sixRails ? 0.028 : threeDeep ? 0.034 : short ? 0.043 : 0.048),
                sixRails ? 24 : 46
            )
        )
        let baseBelowH = baseCardGap + baseBack * 1.55
        let tuckMult: CGFloat = isNarrowSeat ? 0.56 : 0.70
        let belowH: CGFloat = useDock ? 0 : max(12, baseBack * (1.55 - tuckMult))
        let saved = max(0, baseBelowH - belowH)
        let camera = max(
            24,
            rails ? rail
                : twoRowSeats ? floor((w - 24) / 3)
                : row ? min((w - (n + 1) * gap) / n, h * (useDock ? 0.33 : 0.31), 340)
                : min(w * (useDock ? 0.24 : 0.222), h * (useDock ? 0.34 : 0.32), 352)
        )
        let back = max(
            12,
            min(
                camera * (sixRails ? 0.16 : 0.235),
                h * (twoRowSeats ? 0.021 : stacked ? 0.029 : sixRails ? 0.028 : threeDeep ? 0.034 : short ? 0.043 : 0.048),
                sixRails ? 24 : 46
            )
        )
        let tuckPx = useDock ? 0 : max(0, back * 1.55 - belowH)
        let baseRailFilm = max(38, (threeDeep ? h / CGFloat(maxRailCount) - (sixRails ? 14 : 29) : h / 2 - 47) - baseBelowH)
        let railFilm = max(38, (threeDeep ? h / CGFloat(maxRailCount) - (sixRails ? (useDock ? 32 : 14) : 29) : h / 2 - 47) - belowH)
        let baseFilm = sixRails ? min(baseCamera * 0.75, baseRailFilm, 183)
            : twoRowSeats ? min(baseCamera * 0.85, h * 0.125)
            : stacked ? min(baseCamera * 1.6, h * 0.195)
            : short ? min(baseCamera * 0.78, h * 0.25, baseRailFilm)
            : min(baseCamera * 0.78, h * 0.235)
        let film = sixRails ? min(camera * 0.90, railFilm, 224)
            : twoRowSeats ? min(camera * 1.04, baseFilm + saved)
            : stacked ? min(camera * 1.72, baseFilm + saved)
            : short ? min(camera * 0.82, baseFilm + saved, railFilm)
            : min(camera * 0.95, baseFilm + saved)
        let chairH = film + belowH
        let twoRowPitch = chairH + 8
        let totalHeaderH = twoRowSeats ? twoRowPitch * 2 : chairH
        let hasBid = state.auction.highBidder != nil && state.auction.highBidder != seatID
        let fieldStep = reserveLane && stacked && trick.handCount > 6 ? rowStep : naturalStep
        let naturalHeight = visible + fieldStep + above
        let bidderInTopGridRow = twoRowSeats && snapshot.phase != "auction" && (
            state.auction.highBidder.flatMap { chairs.firstIndex(of: $0) }.map { $0 < 3 } ?? false
        )
        let tight = hasBid && (
            bidderInTopGridRow
            || (threeDeep && snapshot.phase != "auction")
            || (play && stacked && h - margin - naturalHeight - totalHeaderH < 292)
        )
        let infoH: CGFloat = snapshot.phase == "auction" ? 26 : (row || rails) && hasBid && !tight ? (stacked || rails ? 42 : 54) : 0
        let controlTop = rails ? 0 : totalHeaderH + (scoring ? 0 : infoH) + 10
        let handWidth = rails ? w - rail * 2 - (sixRails ? 28 : 16) : w
        let declaring = state.legal.canChooseTrump && isMyTurn && !play
        let choices = declaring && trumpChoice.partnerStepActive && state.legal.callPartnerRequired
            ? trumpChoice.selected.map(partnerCardOptions) : nil
        let minimumStep = min(naturalStep, ceil(card * 0.69))
        let aboveHand = h - controlTop - margin - above - visible
        let canCrownCall = declaring && (aboveHand - minimumStep) >= 248
        let crownReserve: CGFloat = canCrownCall ? 44 : 0
        let call = PitchCallLayout(width: row ? w - 20 : rails ? handWidth : w * 0.51,
                                   available: max(1, aboveHand - minimumStep - crownReserve), options: choices?.count)
        let stepY = declaring ? min(naturalStep, max(minimumStep, aboveHand - crownReserve - call.height)) : naturalStep
        let handHeight = exchanging ? min(h * 0.42, 290) : visible + (play ? fieldStep : stepY) + above
        let field = scoring ? h : max(1, h - margin - handHeight)
        let kitty = snapshot.phase == "kitty"
        let showSeat = play || kitty
        let small = stacked || short
        let ownBid = state.auction.highBidder == seatID
        let singleRowRoom = h - margin - visible - label - 6 - controlTop
        let upright = play && !short && ownBid && singleRowRoom >= (small ? 154 : 300)
        let fanWidth = tight ? max(48, back * (1.32 + CGFloat(max(0, count - 1)) * 0.66)) : 118
        let seatWidth = upright ? (small ? 150.0 : 212.0) : ownBid ? min(handWidth * 0.54, small ? 214 : 300) : min(fanWidth, handWidth * 0.28)
        let turnSpace: CGFloat = declaring ? 0 : snapshot.phase == "auction" ? 35 :
            upright ? (small ? 82 : 104) : small ? 44 : 54
        // A seventh trump opens a second row without shifting the next tap.
        let reserve = kitty && stacked ? rowStep - stepY : 0
        let controlHeight = max(1, field - controlTop - turnSpace - reserve)
        let places = PitchHandPlaces(width: handWidth, card: card, first: first, stepY: stepY,
                                     lowCenter: CGPoint(x: w / 2, y: h - margin - visible + card * 0.7),
                                     left: prefs.handedness == .left)
        let stageWidth = row ? w - 16 : rails ? handWidth - 16 : w * 0.51
        let stageHeight = kitty ? min(opponents.count > 4 ? 160 : 110, max(46, controlHeight - 30)) : controlHeight
        let stageY = controlTop + (controlHeight - stageHeight + (kitty ? 30 : 0)) / 2
        let stage = CGRect(x: (w - stageWidth) / 2, y: stageY, width: stageWidth, height: stageHeight)
        let corner = CGPoint(x: rails ? rail + 16 : 14, y: field - 24)
        let piles = PitchPiles(stage, discardCorner: play && state.stockCount == 0 ? corner : nil)
        let actorY = field - turnSpace / 2
        let pileAtHome = !state.outHands.isEmpty && nextDealer == seatID && !chairs.contains(seatID)
        let homeInset: CGFloat = pileAtHome && !scoring ? 34 : 0
        let seatX = (w + handWidth) / 2 - seatWidth / 2 - 9 - homeInset
        let tableKey = PitchOpening.Position.Table(
            seat: seatID, viewer: snapshot.seat, players: state.seats, hand: state.handNumber, dealer: state.dealer
        )
        let carriedDiscard = presentation?.position.table == tableKey ? presentation?.position.initialDiscard : nil
        let now = PitchOpening.Position(snapshot, state, viewer: seatID, cards: orderedHand.map(\.card),
                                        layout: places, back: back, discard: piles.discard,
                                        seatCenter: CGPoint(x: seatX, y: actorY),
                                        initialDiscard: carriedDiscard)
        let snapshotKey = SnapshotMotionKey(table: now.table, version: now.version, phase: now.phase)
        let presented: PitchPresentation = {
            if let existing = presentation, existing.position.table == now.table, existing.position.version == now.version {
                return existing
            }
            return PitchPresentation(now, after: presentation, swipe: swipe, start: .distantFuture)
        }()
        let sequence = presented.motion
        let motion = reduceMotion || sequence?.start == openingFinished ? nil : sequence
        let isSubmitting = submitted == snapshot.version
        let canPlay = isMyTurn && snapshot.phase == "play" && showingTrick == nil && motion == nil
        let playableIDs = canPlay ? Set(state.legal.playableCardIDs + state.legal.showOffCardIDs).subtracting(now.setAside) : []
        let release = reduceMotion ? nil : presented.release
        let playingHere = motion?.play?.seat == seatID
        let showingOpening = motion != nil && motion?.play == nil
        let discardLabel = snapshot.phase == "kitty" && state.kitty.holder != seatID ? "Your discard" : "Discard"
        let topDiscard = now.lastMiss ?? sequence?.discarded(in: now).last ?? presented.position.initialDiscard
        let occupied = beforeFirstLead && topDiscard != nil ? piles.size * 1.32 + 9 : 0
        let signalWidth = max(48, showSeat ? handWidth - seatWidth - 24 - occupied - homeInset : handWidth)
        let signalX = showSeat ? w / 2 - (seatWidth + homeInset - occupied) / 2 : w / 2
        func chairTop(_ i: Int) -> CGPoint {
            let side = i == 0 || i == chairs.count - 1
            let left = i < middle
            let colCount = left ? leftRailCount : rightRailCount
            let colIdx = left ? i : i - leftRailCount
            let gridCol = i % 3
            let gridRow = i / 3
            let desktopX = side ? (left ? 0.125 : 0.875) : 0.5 + (CGFloat(i) - (n - 1) / 2) * 0.25
            let x = rails ? (left ? rail / 2 + (sixRails ? 10 : 4) : w - rail / 2 - (sixRails ? 10 : 4))
                : twoRowSeats ? w * (CGFloat(gridCol) + 0.5) / 3.0
                : row ? w * (CGFloat(i) + 0.5) / n : w * desktopX
            let railY: CGFloat = colCount >= 3
                ? 2 + CGFloat(colIdx) * (h / CGFloat(colCount))
                : (colCount == 2 ? (colIdx == 0 ? 2 : h * 0.5) : h * 0.25)
            let top = rails ? railY : twoRowSeats ? 4 + CGFloat(gridRow) * twoRowPitch : row || !side ? 4 : h * 0.19
            return CGPoint(x: x, y: top)
        }
        func handPosition(_ seat: String) -> CGPoint {
            guard seat != seatID, let i = chairs.firstIndex(of: seat) else {
                return CGPoint(x: seatX, y: actorY)
            }
            let point = chairTop(i)
            return CGPoint(
                x: useDock ? point.x + camera * 0.16 : point.x,
                y: useDock ? point.y + film - 14 : point.y + chairH - back * 0.775
            )
        }
        let pileWidth = min(45, max(21, min(camera * 0.36, film * 0.58)))
        func pileLocation() -> CGPoint {
            if let dealer = nextDealer, let index = chairs.firstIndex(of: dealer) {
                let point = chairTop(index)
                return CGPoint(x: point.x - camera * 0.5 + pileWidth * 0.6 + 3,
                               y: point.y + pileWidth * 0.69 + 2)
            }
            if scoring {
                return CGPoint(x: w - pileWidth * 0.7 - 5, y: short ? h * 0.45 : chairH - pileWidth * 0.85)
            }
            return CGPoint(x: (w + handWidth) / 2 - 20, y: actorY)
        }
        func seatScoreAnchor(_ seat: String) -> CGPoint {
            guard let idx = chairs.firstIndex(of: seat) else {
                return CGPoint(x: w / 2, y: 24)
            }
            let pt = chairTop(idx)
            let inDock = camera >= 118
            if inDock {
                return CGPoint(x: pt.x + camera / 2 - 20, y: pt.y + film - 14)
            }
            return CGPoint(x: pt.x + camera / 2 - 14, y: pt.y + 14)
        }

        // Parlor Scoring Mat & Convergence anchors
        let sheetWidth = row ? w : (short ? handWidth : w * 0.62)
        let sheetTop = short || !state.outHands.isEmpty ? controlTop : max(0, controlTop - belowH)
        let sheetHeight = max(160, h - sheetTop)
        let matW = max(240, min(576, sheetWidth - 20))
        let matTopInset: CGFloat = short ? 4 : 8
        let matTop = sheetTop + matTopInset
        let matAvailH = max(160, h - matTop - (short ? 6 : 12))
        let wonPileW: CGFloat = short ? 36 : 42
        let wonPileTotalH = ParlorWonTricksStackView.totalHeight(cardWidth: wonPileW)
        let wonPileDeckCenterOffset = ParlorWonTricksStackView.deckCenterOffsetFromTop(cardWidth: wonPileW)
        let headerTopPad: CGFloat = short ? 6 : 10
        let headerBottomPad: CGFloat = short ? 4 : 8
        let scoringMedW = min(252, max(168, matW - (short ? 76 : 92)))
        let scoringMedH: CGFloat = short ? 44 : 52
        let scoringHeaderSpace = ceil(max(scoringMedH + headerTopPad + headerBottomPad, wonPileTotalH + headerTopPad + headerBottomPad))
        let pairGap: CGFloat = short ? 12 : 18
        let totalPairW = scoringMedW + pairGap + wonPileW
        let minMedY = matTop + headerTopPad + scoringMedH / 2
        let maxMedY = matTop + scoringHeaderSpace - headerBottomPad - scoringMedH / 2
        let scoringHeaderY = min(max(minMedY, matTop + headerTopPad + wonPileDeckCenterOffset), max(minMedY, maxMedY))
        let convergeMedX = w / 2 - totalPairW / 2 + scoringMedW / 2
        let convergePileX = w / 2 + totalPairW / 2 - wonPileW / 2
        let minPileY = matTop + headerTopPad + wonPileTotalH / 2
        let maxPileY = matTop + scoringHeaderSpace - headerBottomPad - wonPileTotalH / 2
        let idealPileY = matTop + scoringHeaderSpace / 2
        let clampedPileY = min(max(minPileY, idealPileY), max(minPileY, maxPileY))
        let convergePilePoint = CGPoint(x: convergePileX, y: clampedPileY)
        let convergeDeckCenter = CGPoint(x: convergePileX, y: clampedPileY - wonPileTotalH / 2 + wonPileDeckCenterOffset)
        let leftPilePoint = lastCollectedTrickPoint ?? CGPoint(x: rails ? rail + 38 : 42, y: matTop + matAvailH * 0.44)
        let centerDeckPoint = CGPoint(x: w / 2, y: matTop + matAvailH * 0.48)
        let gameWinDiameter = min(158, max(106, min(matW * 0.46, matAvailH - 116)))
        let gameWinMinY = matTop + gameWinDiameter / 2 + 44
        let gameWinMaxY = max(gameWinMinY, matTop + matAvailH - gameWinDiameter / 2 - 58)
        let gameWinCenter = CGPoint(x: w / 2, y: min(gameWinMaxY, max(gameWinMinY, matTop + matAvailH * 0.50)))

        // Stage 2 Auction Medallion dimensions
        let hasMyBidControls = snapshot.phase == "auction" && (state.legal.canBid || state.legal.canPass || state.legal.canMoon)
        let showAuctionKitty = !hasMyBidControls && state.stockCount > 0 && stage.height >= 156
        let auctionGap: CGFloat = stage.height < 185 ? 6 : 10
        let auctionMedH: CGFloat = {
            if hasMyBidControls {
                let maxForBids = max(40, stage.height - 92 - auctionGap)
                let preferred: CGFloat = stage.height < 185 ? 46 : (stage.height < 235 ? 64 : 84)
                return min(maxForBids, preferred)
            }
            if showAuctionKitty {
                return min(84, max(58, stage.height * 0.44))
            }
            return min(92, max(64, stage.height * 0.52))
        }()
        let auctionKittyH: CGFloat = showAuctionKitty
            ? min(84, max(48, stage.height - auctionMedH - auctionGap - 8))
            : 0
        let auctionMedW: CGFloat = min(286, max(196, stage.width - 16))

        // Stage 3 Contract Medallion dimensions & docking anchor
        let highBidder = state.auction.highBidder
        let activeCallDisplay = highBidder.map { parlorCallDisplay(for: $0) } ?? .none
        let hasCallSegment = activeCallDisplay != .none
        let contractMedH: CGFloat = small ? 34 : 38
        let selfTurnCue = showingTrick == nil && !declaring
            && ((canPlay && !isSubmitting && state.legal.canAnnounceOut) || turnLabel(for: seatID, during: motion) != nil)
        let leftCueReserve: CGFloat = selfTurnCue ? (canPlay && state.legal.canAnnounceOut ? 98 : 84) : 0
        let tightAvailW = showingTrick != nil ? max(80, handWidth - 12) : signalWidth
        let tightMaxForCue = max(84, tightAvailW - leftCueReserve - (selfTurnCue ? 6 : 0))
        let chairReserve: CGFloat = upright ? 4 : (small ? 66 : 78)
        let ownContractW: CGFloat = min(hasCallSegment ? (small ? 148 : 192) : (small ? 96 : 116), max(84, seatWidth - chairReserve))
        let peerContractW: CGFloat = min(hasCallSegment ? (small ? 168 : 206) : (small ? 104 : 128), max(112, w * 0.46))
        let tightContractW: CGFloat = min(hasCallSegment ? 184 : 132, max(84, min(handWidth * 0.46, tightMaxForCue)))

        let stage3DockPoint: CGPoint = {
            guard let bidder = highBidder else { return CGPoint(x: stage.midX, y: stage.midY) }
            if tight {
                if let measured = contractSlotAnchor {
                    return CGPoint(
                        x: min(max(tightContractW / 2 + 6, measured.x), w - tightContractW / 2 - 6),
                        y: measured.y
                    )
                }
                let statusCenterX = showingTrick != nil ? w / 2 : signalX
                let hasLeftCue = showingTrick == nil && ((canPlay && !isSubmitting && state.legal.canAnnounceOut) || turnLabel(for: seatID, during: motion) != nil)
                let shiftX: CGFloat = hasLeftCue ? min(54, signalWidth * 0.22) : 0
                return CGPoint(
                    x: min(max(tightContractW / 2 + 6, statusCenterX + shiftX), w - tightContractW / 2 - 6),
                    y: actorY
                )
            }
            if bidder == seatID {
                if let measured = contractSlotAnchor {
                    return CGPoint(
                        x: min(max(ownContractW / 2 + 6, measured.x), w - ownContractW / 2 - 6),
                        y: measured.y
                    )
                }
                if upright {
                    return CGPoint(x: now.seatCenter.x, y: now.seatCenter.y - (small ? 14 : 18))
                }
                let x = now.seatCenter.x - seatWidth / 2 + ownContractW / 2 + 2
                return CGPoint(x: min(max(ownContractW / 2 + 6, x), w - ownContractW / 2 - 6), y: now.seatCenter.y)
            }
            if let idx = chairs.firstIndex(of: bidder) {
                let side = idx == 0 || idx == chairs.count - 1
                let left = idx < (threeDeep ? 2 : middle)
                let pt = chairTop(idx)
                let below = row || rails
                let rawX = below || side ? pt.x : pt.x + (left ? -1 : 1) * (camera / 2 + peerContractW / 2 + 10)
                let clampedX = min(max(peerContractW / 2 + 6, rawX), w - peerContractW / 2 - 6)
                let dockY = below
                    ? pt.y + chairH + max(infoH / 2, contractMedH / 2 + 2)
                    : (side ? pt.y - contractMedH / 2 - 6 : pt.y + contractMedH / 2 + 4)
                return CGPoint(x: clampedX, y: dockY)
            }
            return CGPoint(x: stage.midX, y: controlTop + contractMedH / 2 + 4)
        }()

        let currentContractKey = "\(state.handNumber):\(highBidder ?? ""):\(state.trump?.rawValue ?? "")"
        let awaitingContractLift = !reduceMotion
            && contractDockReadyKey != currentContractKey
            && (lastMedallionStage == "bidding" || lastMedallionStage == "trump" || lastMedallionStage == "trump-hidden")

        // Compute the ONE persistent ParlorMedallionView pose & coordinates across all stages
        struct PersistentMedallionSpec {
            let visible: Bool
            let stageKey: String
            let pose: ParlorMedallionPose
            let center: CGPoint
            let width: CGFloat
            let height: CGFloat
            let cornerRadius: CGFloat
            let onTap: (() -> Void)?
            let a11y: String?
        }

        let dealerIdx = state.seats.firstIndex(of: state.dealer) ?? 0
        let biddingOrder = (1...max(1, state.seats.count)).map { state.seats[(dealerIdx + $0) % state.seats.count] }
        let auctionActiveDot = state.auction.turn.flatMap { biddingOrder.firstIndex(of: $0) }
        let bidderDot = highBidder.flatMap { biddingOrder.firstIndex(of: $0) }

        let medallionSpec: PersistentMedallionSpec = {
            if showingOpening && motion?.kind == .deal {
                let dia = min(176, max(124, min(stage.width * 0.50, stage.height * 0.88)))
                return PersistentMedallionSpec(
                    visible: true,
                    stageKey: "dealing",
                    pose: .dealing(seatCount: state.seats.count, headline: "Dealing \(state.seats.count) hands", deckActive: true),
                    center: CGPoint(x: stage.midX, y: stage.midY),
                    width: dia,
                    height: dia,
                    cornerRadius: dia / 2,
                    onTap: nil,
                    a11y: "Dealing \(state.seats.count) hands"
                )
            }

            let isGameOverState = snapshot.finished || state.winner != nil || snapshot.phase == "game_over"
            if scoring && (summaryPhase == .gameWon || (isGameOverState && state.lastLedger == nil)) {
                let info = gameWinMedallionInfo
                return PersistentMedallionSpec(
                    visible: true,
                    stageKey: "gameWon",
                    pose: .deal(title: info.title, subtitle: info.subtitle),
                    center: gameWinCenter,
                    width: gameWinDiameter,
                    height: gameWinDiameter,
                    cornerRadius: gameWinDiameter / 2,
                    onTap: info.perform,
                    a11y: info.subtitle.isEmpty ? info.title : "\(info.title), \(info.subtitle)"
                )
            }

            if scoring, let ledger = state.lastLedger {
                if summaryPhase == .shufflingNext {
                    let dia = min(176, max(130, min(matW * 0.48, matAvailH * 0.66)))
                    if nextHandNeedsRetry && !isGameOverState && state.legal.canNextHand {
                        let nextNum = state.handNumber + 1
                        return PersistentMedallionSpec(
                            visible: true,
                            stageKey: "shufflingNext-retry",
                            pose: .deal(title: "Deal", subtitle: "Hand \(nextNum)"),
                            center: centerDeckPoint,
                            width: dia,
                            height: dia,
                            cornerRadius: dia / 2,
                            onTap: { fireNextHandOnce() },
                            a11y: "Deal Hand \(nextNum)"
                        )
                    }
                    return PersistentMedallionSpec(
                        visible: true,
                        stageKey: "shufflingNext",
                        pose: .dealing(seatCount: state.seats.count, headline: "Riffling · Hand \(state.handNumber + 1)", deckActive: true),
                        center: centerDeckPoint,
                        width: dia,
                        height: dia,
                        cornerRadius: dia / 2,
                        onTap: nil,
                        a11y: "Shuffling Hand \(state.handNumber + 1)"
                    )
                }

                // Stage 4 Scoring header pose (starts from docked position on initial converging frame, then converges atop mat!)
                let contractStr = ledger.bidMoon ? "Moon" : "\(ledger.bidAmount)"
                let bidderName = name(ledger.highBidder)
                let bidderDelta = ledger.scoreDeltas[ledger.highBidder] ?? 0
                let scoringPose: ParlorMedallionPose = {
                    switch summaryPhase {
                    case .shortPause:
                        return .scoring(
                            leadText: "\(bidderName) · \(contractStr)",
                            suit: ledger.trump,
                            pillText: "Only \(ledger.biddingTeamPoints)",
                            verdict: .short
                        )
                    case .verdict, .sweepingBack, .pileToCenter:
                        if ledger.bidMade {
                            return .scoring(
                                leadText: "\(bidderName) · \(contractStr)",
                                suit: ledger.trump,
                                leadSuffix: "✓ Made",
                                pillText: PitchScorePadBuilder.signed(bidderDelta),
                                verdict: .made
                            )
                        } else {
                            return .scoring(
                                leadText: "\(bidderName) · \(contractStr)",
                                suit: ledger.trump,
                                pillText: "Set \(PitchScorePadBuilder.signed(bidderDelta))",
                                verdict: .set
                            )
                        }
                    default:
                        let targetPoints = ledger.bidMoon ? state.rules.maxBid : ledger.bidAmount
                        return .scoring(
                            leadText: "\(bidderName) · Bid \(contractStr)",
                            suit: ledger.trump,
                            pillText: "\(runningBidPoints) / \(targetPoints)",
                            verdict: .counting
                        )
                    }
                }()

                let atDock = !reduceMotion && (summaryPhase == .idle || (summaryPhase == .converging && wonPilePose == .leftEdge))
                if atDock, let bidder = highBidder {
                    let bidStr = state.auction.highBidMoon ? "Moon" : "\(state.auction.highBid ?? 0)"
                    let dockedW = tight ? tightContractW : (bidder == seatID ? ownContractW : peerContractW)
                    return PersistentMedallionSpec(
                        visible: true,
                        stageKey: "scoring-dock-start",
                        pose: .contract(
                            bidderName: tight ? name(bidder) : nil,
                            bidText: bidStr,
                            trump: state.trump,
                            call: activeCallDisplay,
                            compact: small || tight
                        ),
                        center: lastStage3DockPoint ?? stage3DockPoint,
                        width: dockedW,
                        height: contractMedH,
                        cornerRadius: contractMedH / 2,
                        onTap: nil,
                        a11y: nil
                    )
                }

                return PersistentMedallionSpec(
                    visible: true,
                    stageKey: "scoring",
                    pose: scoringPose,
                    center: CGPoint(x: convergeMedX, y: scoringHeaderY),
                    width: scoringMedW,
                    height: scoringMedH,
                    cornerRadius: scoringMedH / 2,
                    onTap: nil,
                    a11y: nil
                )
            }

            if !showingOpening && snapshot.phase == "auction" {
                let mainText: String
                let holder: String?
                if let highBidder {
                    mainText = state.auction.highBidMoon ? "Moon" : "High \(state.auction.highBid ?? 0)"
                    holder = name(highBidder)
                } else {
                    mainText = "Open bid"
                    holder = nil
                }
                let centerY: CGFloat = {
                    if hasMyBidControls {
                        return stage.minY + auctionMedH / 2
                    }
                    if showAuctionKitty {
                        let pairTop = stage.midY - (auctionMedH + auctionGap + auctionKittyH) / 2
                        return pairTop + auctionMedH / 2
                    }
                    return stage.midY
                }()
                return PersistentMedallionSpec(
                    visible: true,
                    stageKey: "bidding",
                    pose: .bidding(
                        kicker: "Bidding",
                        mainText: mainText,
                        suit: nil,
                        holder: holder,
                        seatCount: state.seats.count,
                        doneCount: state.auction.history.count,
                        activeIndex: auctionActiveDot
                    ),
                    center: CGPoint(x: stage.midX, y: centerY),
                    width: auctionMedW,
                    height: auctionMedH,
                    cornerRadius: auctionMedH / 2,
                    onTap: nil,
                    a11y: nil
                )
            }

            if !showingOpening && (snapshot.phase == "choose_trump" || snapshot.phase == "choose_trump_and_partner") {
                let bidStr = state.auction.highBidMoon ? "Moon" : "Bid \(state.auction.highBid ?? 0)"
                if declaring {
                    if canCrownCall {
                        let crownW = min(236, call.width)
                        return PersistentMedallionSpec(
                            visible: true,
                            stageKey: "trump",
                            pose: .bidding(
                                kicker: "Trump",
                                mainText: bidStr,
                                suit: trumpChoice.selected,
                                holder: nil,
                                seatCount: 0,
                                doneCount: 0,
                                activeIndex: nil
                            ),
                            center: CGPoint(x: w / 2, y: controlTop + 19),
                            width: crownW,
                            height: 36,
                            cornerRadius: 18,
                            onTap: nil,
                            a11y: "Choose trump, \(bidStr)"
                        )
                    }
                    return PersistentMedallionSpec(
                        visible: false,
                        stageKey: "trump-hidden",
                        pose: .bidding(kicker: "Trump", mainText: bidStr, suit: nil, holder: nil, seatCount: 0, doneCount: 0, activeIndex: nil),
                        center: preContractLiftOrigin ?? CGPoint(x: w / 2, y: controlTop + 28),
                        width: 220,
                        height: 44,
                        cornerRadius: 22,
                        onTap: nil,
                        a11y: nil
                    )
                }
                let waitW = min(282, max(196, stage.width - 16))
                let waitH = min(92, max(66, stage.height * 0.50))
                let who = highBidder.map(name) ?? "Bidder"
                return PersistentMedallionSpec(
                    visible: true,
                    stageKey: "trump",
                    pose: .bidding(
                        kicker: "Trump",
                        mainText: "\(who) · \(bidStr)",
                        suit: nil,
                        holder: nil,
                        seatCount: state.seats.count,
                        doneCount: state.seats.count,
                        activeIndex: bidderDot
                    ),
                    center: CGPoint(x: stage.midX, y: stage.midY),
                    width: waitW,
                    height: waitH,
                    cornerRadius: waitH / 2,
                    onTap: nil,
                    a11y: "\(who) choosing trump for \(bidStr)"
                )
            }

            if let bidder = highBidder, state.trump != nil || play || kitty || snapshot.phase == "exchange" {
                let bidStr = state.auction.highBidMoon ? "Moon" : "\(state.auction.highBid ?? 0)"
                let dockedW = tight ? tightContractW : (bidder == seatID ? ownContractW : peerContractW)
                return PersistentMedallionSpec(
                    visible: true,
                    stageKey: "contract",
                    pose: .contract(
                        bidderName: tight ? name(bidder) : nil,
                        bidText: bidStr,
                        trump: state.trump,
                        call: activeCallDisplay,
                        compact: small || tight
                    ),
                    center: awaitingContractLift
                        ? (preContractLiftOrigin ?? CGPoint(x: stage.midX, y: stage.midY))
                        : stage3DockPoint,
                    width: dockedW,
                    height: contractMedH,
                    cornerRadius: contractMedH / 2,
                    onTap: nil,
                    a11y: nil
                )
            }

            return PersistentMedallionSpec(
                visible: false,
                stageKey: "none",
                pose: .deal(title: "Deal", subtitle: ""),
                center: CGPoint(x: stage.midX, y: stage.midY),
                width: 140,
                height: 140,
                cornerRadius: 70,
                onTap: nil,
                a11y: nil
            )
        }()

        let wonPileCurrentPoint: CGPoint = {
            switch wonPilePose {
            case .hidden, .leftEdge: return leftPilePoint
            case .converged:         return convergePilePoint
            case .centerDeck:        return centerDeckPoint
            }
        }()

        let ledgerSig: String = {
            guard let l = state.lastLedger else { return "none" }
            return "\(l.handNumber):\(l.highBidder):\(l.bidAmount):\(l.bidMoon ? 1 : 0):\(l.awards.count):\(l.totalAwardedPoints):\(l.bidMade ? 1 : 0)"
        }()
        let scoringRunKey = scoring
            ? "\(state.handNumber):\(snapshot.phase):\(snapshot.finished ? 1 : 0):\(reduceMotion ? 1 : 0):\(ledgerSig)"
            : ""

        struct MedallionAnimKey: Equatable {
            let visible: Bool
            let stageKey: String
            let pose: ParlorMedallionPose
            let awaitingLift: Bool
            let x: Int
            let y: Int
            let w: Int
            let h: Int
        }
        let medallionAnimKey = MedallionAnimKey(
            visible: medallionSpec.visible,
            stageKey: medallionSpec.stageKey,
            pose: medallionSpec.pose,
            awaitingLift: awaitingContractLift,
            x: Int(medallionSpec.center.x.rounded()),
            y: Int(medallionSpec.center.y.rounded()),
            w: Int(medallionSpec.width.rounded()),
            h: Int(medallionSpec.height.rounded())
        )

        return ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle()).onTapGesture { inspectedCardID = nil }
            ForEach(Array(chairs.enumerated()), id: \.element) { i, seat in
                let side = i == 0 || i == chairs.count - 1
                let left = i < (threeDeep ? 2 : middle)
                let point = chairTop(i)
                let x = point.x, top = point.y
                let from = motion?.kind == .deal ? CGPoint(x: stage.midX, y: stage.midY) : piles.stock
                let handAnchorX = useDock ? x + camera * 0.16 : x
                let handAnchorY = useDock ? top + film - 14 : top + chairH - back * 0.775
                let fromStock = CGSize(width: from.x - handAnchorX, height: from.y - handAnchorY)
                chair(seat, width: camera, height: film, back: back,
                      belowH: belowH, tuckPx: tuckPx, useDock: useDock, scoring: scoring,
                      opening: motion, fromStock: fromStock)
                    .position(x: x, y: top + chairH / 2)
                    .animation(ParlorMotion.cardToss(duration: 0.34, reduceMotion: reduceMotion), value: bidMotion != nil ? actor : nil)
                if seat != seatID && !scoring && !tight && snapshot.phase == "auction" {
                    let below = row || rails || snapshot.phase == "auction"
                    let slipX = below || side ? x : x + (left ? -1 : 1) * (camera/2 + 98)
                    let slipY = below ? top + chairH + infoH/2 + 1 : side ? top - 31 : 39
                    let inset: CGFloat = 31
                    bidInfo(seat, small: stacked || rails)
                        .position(x: min(max(inset, slipX), w-inset), y: slipY)
                        .animation(bidMotion, value: state.auction.history.count)
                }
            }
            if !state.outHands.isEmpty {
                turnedHands(at: pileLocation(), width: pileAtHome ? 23 : pileWidth, release: release, sourceFor: handPosition)
                    .zIndex(5)
            }
            if let motion, showingOpening {
                if motion.kind == .deal {
                    ParlorDealFlightsLayer(
                        opening: motion,
                        current: now,
                        deckOrigin: CGPoint(x: stage.midX, y: stage.midY),
                        paper: { paper($0, width: $1, onTable: $2) }
                    )
                    .zIndex(18)
                } else {
                    PitchOpeningCards(opening: motion, current: now, peers: peers, space: stage, piles: piles,
                                      discardLabel: discardLabel, handPosition: handPosition,
                                      paper: { paper($0, width: $1, onTable: $2) })
                }
            }
            if showingOpening {
                EmptyView()
            } else if scoring {
                let sheet = CGSize(width: sheetWidth, height: sheetHeight)
                parlorSummaryStage(
                    size: sheet,
                    matWidth: matW,
                    matTopInset: matTopInset,
                    headerSpace: scoringHeaderSpace,
                    profile: profile,
                    release: release,
                    sourceFor: handPosition,
                    gameWinCenter: gameWinCenter,
                    gameWinDiameter: gameWinDiameter,
                    sheetTop: sheetTop
                )
                .frame(width: sheetWidth, height: sheet.height)
                .position(x: w / 2, y: (h + sheetTop) / 2)
                .zIndex(6)
            } else if declaring {
                PitchCall(layout: call,
                          bid: state.auction.highBidMoon ? "Moon" : "Bid \(state.auction.highBid ?? 0)",
                          options: choices, needsCall: state.legal.callPartnerRequired,
                          fourColor: prefs.highContrast, busy: submitted == snapshot.version,
                          trump: $trumpChoice.selected, calling: $trumpChoice.partnerStepActive, selected: $trumpChoice.selectedPartnerRank) { suit, rank in
                    guard submitted != snapshot.version, state.legal.canChooseTrump else { return }
                    submitted = snapshot.version
                    var action: [String: JSONValue] = ["action": "choose_trump", "suit": .string(suit.rawValue)]
                    if let rank { action["call_partner_rank"] = .string(rank) }
                    onAction(.object(action))
                }
                .position(x: w / 2, y: controlTop + crownReserve + (controlHeight - crownReserve) / 2)
            } else if play {
                if beforeFirstLead && exchangeVisible {
                    PitchRestingExchange(top: topDiscard, peers: peers, stock: now.kitty, piles: piles,
                                         discardLabel: discardLabel,
                                         paper: { paper($0, width: $1, onTable: true) })
                }
                playCards(trick, width: w, top: controlTop, bottom: stage.maxY, row: row, short: short,
                          motion: motion, hand: now, release: release, sourceFor: handPosition)
                    .zIndex(motion?.play == nil ? 0 : 2)
            } else if snapshot.phase == "auction" {
                let bidsTop = stage.minY + auctionMedH + auctionGap
                let bidsH = max(84, stage.height - auctionMedH - auctionGap)
                if hasMyBidControls {
                    auctionCenterTray(width: stage.width, height: bidsH)
                        .position(x: stage.midX, y: min(stage.maxY - bidsH / 2 + 2, bidsTop + bidsH / 2))
                } else if showAuctionKitty {
                    let pairTop = stage.midY - (auctionMedH + auctionGap + auctionKittyH) / 2
                    auctionKittyNote(height: auctionKittyH)
                        .position(x: stage.midX, y: pairTop + auctionMedH + auctionGap + auctionKittyH / 2)
                }
            } else if snapshot.phase == "kitty" {
                let actions = piles.remaining
                let waiting = !state.legal.canKittyDraw && !state.legal.canKittyPass
                PitchRestingExchange(top: topDiscard, peers: waiting ? peers : [], stock: now.kitty, piles: piles,
                                     discardLabel: discardLabel,
                                     paper: { paper($0, width: $1, onTable: true) })
                PitchKitty(state: state, width: actions.width, height: actions.height, name: name, submit: submitTurn)
                    .disabled(submitted == snapshot.version)
                    .position(x: actions.midX, y: actions.midY)
            } else {
                let trayWidth = row ? w - 16 : w * (short ? 0.62 : 0.52)
                ViewThatFits(in: .vertical) {
                    centerFeltStage(size: size, profile: profile).fixedSize(horizontal: false, vertical: true)
                    ScrollView { centerFeltStage(size: size, profile: profile) }
                }
                .frame(width: trayWidth, height: controlHeight)
                .position(x: w / 2, y: controlTop + controlHeight / 2)
            }
            if !scoring {
                HStack(spacing: 6) {
                    if showingTrick != nil {
                        if tight, highBidder != nil {
                            Color.clear
                                .frame(width: tightContractW, height: contractMedH)
                                .background {
                                    GeometryReader { geo in
                                        let f = geo.frame(in: .named("pitchTable"))
                                        Color.clear.preference(key: ParlorContractSlotKey.self, value: CGPoint(x: f.midX, y: f.midY))
                                    }
                                }
                        }
                    } else if !declaring {
                        let selfTurn = turnLabel(for: seatID, during: motion)
                        if canPlay && !isSubmitting && state.legal.canAnnounceOut {
                            Button {
                                submitTurn(["action": "announce_out"])
                            } label: {
                                PitchTurn(label: "I’m out", size: small ? 16 : 19)
                                    .padding(.horizontal, 10)
                                    .frame(minHeight: 44)
                                    .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 9))
                                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.78)))
                                    .contentShape(RoundedRectangle(cornerRadius: 9))
                            }
                            .buttonStyle(FeltChromePressStyle(cornerRadius: 9))
                            .accessibilityHint("Lay your remaining cards face up by the next dealer.")
                            .layoutPriority(1)
                        } else if let label = selfTurn {
                            PitchTurn(label: label, size: small ? 15 : 19, wraps: tight)
                                .layoutPriority(1)
                                .transition(reduceMotion ? .identity : .opacity)
                        }
                        if tight, highBidder != nil {
                            Color.clear
                                .frame(width: tightContractW, height: contractMedH)
                                .background {
                                    GeometryReader { geo in
                                        let f = geo.frame(in: .named("pitchTable"))
                                        Color.clear.preference(key: ParlorContractSlotKey.self, value: CGPoint(x: f.midX, y: f.midY))
                                    }
                                }
                        } else if !showSeat && snapshot.phase == "auction" {
                            bidInfo(seatID, small: small, maxWidth: max(72, signalWidth - 8))
                        }
                    }
                }
                .frame(width: showingTrick == nil ? signalWidth : max(80, handWidth - 12))
                .position(x: showingTrick != nil ? w / 2 : signalX, y: actorY)
                .animation(ParlorMotion.cardToss(duration: 0.34, reduceMotion: reduceMotion), value: bidMotion != nil ? actor : nil)
                if showSeat && showingTrick == nil {
                    let selfMedReserve: CGSize? = (ownBid && !tight) ? CGSize(width: ownContractW, height: contractMedH) : nil
                    Group {
                        if let motion, showingOpening || playingHere {
                            TimelineView(.animation(minimumInterval: 1.0 / 20)) { tick in
                                let room = motion.before.layout.top - turnSpace / 2 - 8
                                let from = CGPoint(x: seatX, y: min(actorY, room))
                                let point = playingHere
                                    ? motion.before.seatCenter.moved(to: now.seatCenter, by: motion.closeHand(tick.date))
                                    : from.moved(to: now.seatCenter, by: motion.progress(tick.date, 0.03, 0.96))
                                yourSeat(width: seatWidth, back: back, vertical: upright, small: small,
                                         count: motion.localCount(in: now, at: tick.date),
                                         medallionReserve: selfMedReserve)
                                    .position(point)
                            }
                        } else {
                            yourSeat(width: seatWidth, back: back, vertical: upright, small: small,
                                     count: count, medallionReserve: selfMedReserve)
                                .position(now.seatCenter)
                        }
                    }
                    .transition(reduceMotion ? .identity : .opacity)
                }
                if exchanging && motion == nil {
                    twoTierExchangeFan(availableWidth: w - 20, profile: profile)
                        .frame(width: w - 20, height: handHeight)
                        .position(x: w / 2, y: field + handHeight / 2)
                } else if !showingOpening && !playingHere {
                    if snapshot.phase == "auction" {
                        candidateTrumpPreviewBar(profile: profile).position(x: w / 2, y: field + above / 2)
                    }
                    placeCards(now, label: label, choices: playableIDs, isLocked: isSubmitting)
                } else {
                    accessibleHandOverlay(now)
                }
            }

            // Persistent Physical Won Tricks Stack (Stages 4 & 5)
            if scoring && wonPilePose != .hidden {
                let canSkipToNext = summaryPhase == .verdict
                    && !snapshot.finished
                    && state.legal.canNextHand
                    && (!skipSettleRequested || nextHandNeedsRetry)
                let pileDur = wonPilePose == .centerDeck ? ParlorMotion.pileCenterDuration : ParlorMotion.convergeDuration
                ParlorWonTricksStackView(
                    cardWidth: wonPileW,
                    isLifted: wonPileLifted,
                    showCaption: wonPilePose != .centerDeck,
                    caption: "Won tricks",
                    progress: canSkipToNext && !nextHandNeedsRetry ? settleProgress : nil,
                    isPaused: isAnyOverlayOpen,
                    hintText: canSkipToNext ? (holdingScore ? "Paused" : "Tap to deal") : nil,
                    onTap: canSkipToNext ? {
                        if nextHandNeedsRetry {
                            fireNextHandOnce()
                        } else {
                            skipSettleRequested = true
                        }
                    } : nil
                )
                .position(wonPileCurrentPoint)
                .animation(ParlorMotion.connectedGlide(duration: pileDur, reduceMotion: reduceMotion), value: wonPilePose)
                .zIndex(14)
            }

            // ONE Persistent Heirloom Brushed-Brass Parlor Medallion across Stages 1..5
            ParlorMedallionView(
                pose: medallionSpec.pose,
                width: medallionSpec.width,
                height: medallionSpec.height,
                cornerRadius: medallionSpec.cornerRadius,
                highContrast: prefs.highContrast,
                isLifted: medallionLifted,
                sheenToken: medallionSheenToken,
                verdictBloomToken: medallionVerdictBloomToken,
                accessibilityLabelOverride: medallionSpec.a11y,
                onTap: medallionSpec.visible ? medallionSpec.onTap : nil
            )
            .opacity(medallionSpec.visible ? 1 : 0)
            .allowsHitTesting(medallionSpec.visible && medallionSpec.onTap != nil)
            .accessibilityHidden(!medallionSpec.visible)
            .position(medallionSpec.center)
            .animation(ParlorMotion.connectedGlide(duration: medallionGlideDuration, reduceMotion: reduceMotion), value: medallionAnimKey)
            .zIndex(16)

            // 3D Physical Card Flights (Stage 4 Peel-Out & Stage 5 Sweep-Back)
            if !flyingCards.isEmpty {
                ParlorCardFlightOverlay(
                    items: flyingCards,
                    prefs: prefs,
                    equalJokers: state.rules.firstJokerHigh,
                    landedKeys: landedPointKeys
                )
                .zIndex(24)
            }

            // Buoyant Floating Score Chips (+3 / +1 / −N / Made +N)
            if !floatChips.isEmpty {
                ParlorScoreFloatOverlay(chips: floatChips)
                    .zIndex(26)
            }
        }
        .frame(width: w, height: h)
        .coordinateSpace(name: "pitchTable")
        .onPreferenceChange(ParlorPointCardFrameKey.self) { frames in
            if !frames.isEmpty {
                pointCardFrames = frames
            }
        }
        .onPreferenceChange(ParlorContractSlotKey.self) { slot in
            if let slot {
                contractSlotAnchor = slot
            }
        }
        .onChange(of: stage3DockPoint, initial: true) { _, pt in
            if !scoring && medallionSpec.stageKey == "contract" {
                lastStage3DockPoint = pt
            }
        }
        .onChange(of: medallionSpec.center, initial: true) { _, pt in
            if medallionSpec.stageKey == "bidding" || medallionSpec.stageKey == "trump" {
                preContractLiftOrigin = pt
            }
        }
        .onChange(of: medallionSpec.stageKey, initial: true) { oldKey, newKey in
            if lastMedallionStage.isEmpty {
                lastMedallionStage = newKey
                if newKey == "contract" {
                    contractDockReadyKey = currentContractKey
                }
                return
            }
            handleMedallionStageTransition(from: oldKey, to: newKey, contractKey: currentContractKey)
        }
        .task(id: scoringRunKey) {
            guard scoring else {
                if summaryPhase != .idle {
                    resetSummaryChoreography()
                }
                return
            }
            await runParlorSummaryChoreography(
                convergePilePoint: convergeDeckCenter,
                medallionCenter: CGPoint(x: convergeMedX, y: scoringHeaderY),
                matCenter: CGPoint(x: w / 2, y: matTop + matAvailH * 0.56),
                pileCardWidth: wonPileW,
                scoreAnchorFor: seatScoreAnchor
            )
        }
        .onChange(of: snapshotKey, initial: true) { _, _ in
            let committed = PitchPresentation(now, after: presentation, swipe: swipe, start: .now)
            presentation = committed
            if reduceMotion { openingFinished = committed.motion?.start }
        }
        .onChange(of: size) { oldSize, newSize in
            guard oldSize != .zero, oldSize != newSize else { return }
            contractSlotAnchor = nil
            lastStage3DockPoint = nil
            lastCollectedTrickPoint = nil
            preContractLiftOrigin = nil
            let carried = presentation?.position.table == now.table ? presentation?.position.initialDiscard : nil
            let reset = PitchPresentation(now.withInitialDiscard(carried), after: nil, start: .distantPast)
            presentation = reset
            openingFinished = reset.motion?.start
        }
        .task(id: motion?.start == .distantFuture ? nil : motion?.start) {
            guard let motion, motion.start != .distantFuture else { return }
            let elapsed = Int(Date.now.timeIntervalSince(motion.start) * 1000)
            do { try await Task.sleep(for: .milliseconds(max(0, motion.duration - elapsed))) } catch { return }
            if presentation?.motion?.start == motion.start { openingFinished = motion.start }
        }
    }

    private func handleMedallionStageTransition(from oldKey: String, to newKey: String, contractKey: String) {
        guard oldKey != newKey else { return }
        medallionTransitionGeneration += 1
        let transGen = medallionTransitionGeneration

        if newKey == "contract" && (oldKey == "bidding" || oldKey == "trump" || oldKey == "trump-hidden") {
            guard !reduceMotion else {
                lastMedallionStage = newKey
                contractDockReadyKey = contractKey
                medallionGlideDuration = ParlorMotion.dockDuration
                medallionLifted = false
                return
            }
            // Keep awaitingContractLift true during the 0.20s elevation cue + brass sheen BEFORE 1.65s glide!
            medallionLifted = true
            medallionSheenToken += 1
            medallionGlideDuration = ParlorMotion.dockDuration
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(Int(ParlorMotion.liftDuration * 1000)))
                guard medallionTransitionGeneration == transGen else { return }
                lastMedallionStage = newKey
                contractDockReadyKey = contractKey
                try? await Task.sleep(for: .milliseconds(Int((ParlorMotion.dockDuration - 0.16) * 1000)))
                guard medallionTransitionGeneration == transGen, lastMedallionStage == "contract" else { return }
                medallionLifted = false
            }
            return
        }

        lastMedallionStage = newKey
        if newKey == "contract" {
            contractDockReadyKey = contractKey
            medallionGlideDuration = ParlorMotion.morphDuration
            medallionLifted = false
        } else if newKey == "bidding" || newKey == "dealing" || newKey == "trump" {
            medallionGlideDuration = ParlorMotion.morphDuration
            medallionLifted = false
            if !reduceMotion {
                medallionSheenToken += 1
            }
        } else if newKey == "scoring" {
            medallionGlideDuration = ParlorMotion.convergeDuration
        } else if newKey == "gameWon" {
            medallionGlideDuration = ParlorMotion.returnDuration
        } else if newKey == "shufflingNext" || newKey == "shufflingNext-retry" {
            medallionGlideDuration = 0.90
        }
    }

    @ViewBuilder
    private func auctionKittyNote(height: CGFloat) -> some View {
        let size = floor(min(48, max(22, (height - 22) / 1.45)))
        VStack(spacing: 5) {
            ZStack {
                CardBackView(width: size).rotationEffect(.degrees(-6)).offset(x: -2, y: 2)
                CardBackView(width: size).rotationEffect(.degrees(2))
            }
            Text(pointsMode == "three" ? "\(state.stockCount) undealt" : "\(state.stockCount) in the kitty")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(HousePalette.textSecondary)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func centerFeltStage(size: CGSize, profile: TableLayoutProfile) -> some View {
        switch snapshot.phase {
        case "cut":
            cutRitualTray(profile: profile)
        case "exchange":
            exchangeCenterCue(profile: profile)
        default:
            EmptyView()
        }
    }

    private func submitTurn(_ action: JSONValue) {
        guard submitted != snapshot.version, snapshot.seat == seatID, isMyTurn,
              snapshot.phase == "auction" || snapshot.phase == "kitty"
                || snapshot.phase == "play" && state.legal.canAnnounceOut && action["action"] == "announce_out" else { return }
        submitted = snapshot.version
        HouseHaptics.medium()
        onAction(action)
    }

    @ViewBuilder
    private func cutRitualTray(profile: TableLayoutProfile) -> some View {
        if state.legal.canCut || state.legal.canDecline {
            VStack(spacing: 12) {
                ZStack {
                    CardBackView(width: profile.isCompact ? 54 : 68)
                        .offset(x: -5, y: 2)
                        .rotationEffect(.degrees(-4))
                    CardBackView(width: profile.isCompact ? 54 : 68)
                        .offset(x: 5, y: -2)
                        .rotationEffect(.degrees(3))
                }

                HStack(spacing: 10) {
                    if state.legal.canCut {
                        Button {
                            guard submitted != snapshot.version else { return }
                            submitted = snapshot.version
                            HouseHaptics.medium()
                            onAction(["action": "cut", "top_half_toward_dealer": true])
                        } label: {
                            Label("Cut Deck", systemImage: "scissors")
                        }
                        .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                        .disabled(submitted == snapshot.version)
                    }
                    if state.legal.canDecline {
                        Button {
                            guard submitted != snapshot.version else { return }
                            submitted = snapshot.version
                            HouseHaptics.light()
                            onAction(["action": "decline"])
                        } label: {
                            Text("Tap (No Cut)")
                        }
                        .buttonStyle(FeltRaisedButtonStyle())
                        .disabled(submitted == snapshot.version)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(HousePalette.chromeHairline, lineWidth: 1)
            )
        }
    }

    @ViewBuilder private func auctionCenterTray(width: CGFloat, height: CGFloat) -> some View {
        let legal = state.legal
        if legal.canBid || legal.canPass || legal.canMoon {
            let least = legal.minBid ?? state.rules.minBid
            let most = legal.maxBid ?? maxBidPoints
            let bids = legal.canBid && least <= most ? Array(least...most) : []
            PitchBids(bids: bids, pass: legal.canPass, moon: legal.canMoon,
                      width: width, height: height, submit: submitTurn)
                .disabled(submitted == snapshot.version)
        } else if state.stockCount > 0 {
            let size = floor(min(68, max(22, (height - 30) / 1.45)))
            VStack(spacing: 7) {
                ZStack {
                    CardBackView(width: size).rotationEffect(.degrees(-6)).offset(x: -2, y: 2)
                    CardBackView(width: size).rotationEffect(.degrees(2))
                }
                Text(pointsMode == "three" ? "\(state.stockCount) undealt" : "\(state.stockCount) in the kitty")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(HousePalette.textSecondary)
            }
        }
    }

    /// Quiet compact center control during 18-card / 9-card Exchange — the actual cards live privately
    /// in your 2-tier fan below (ZERO 3-row center spreadsheet grid and ZERO `"Pick Weakest"` button!).
    @ViewBuilder
    private func exchangeCenterCue(profile: TableLayoutProfile) -> some View {
        if state.legal.canDiscard {
            let activeDiscards = effectiveDiscardIDs
            let count = activeDiscards.count
            let remainingAfterDiscard = state.yourHand.count - count
            let canConfirm = state.legal.canDiscard && count >= requiredMinDiscard && count <= requiredMaxDiscard
            let keepTargetVal = state.legal.discardKeepCards ?? state.rules.keepCards
            let drawCount = min(state.stockCount, max(0, state.rules.keepCards - remainingAfterDiscard))

            VStack(spacing: profile.isCompact ? 8 : 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Keep \(remainingAfterDiscard) · Discard \(count)")
                        .font(.system(size: profile.isCompact ? 14.5 : 16, weight: .bold).monospacedDigit())
                        .foregroundStyle(HousePalette.textPrimary)
                    if drawCount > 0 {
                        Text("Draw \(drawCount) from kitty (\(state.stockCount) left)")
                            .font(.caption)
                            .foregroundStyle(HousePalette.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    guard submitted != snapshot.version else { return }
                    submitted = snapshot.version
                    HouseHaptics.medium()
                    let ordered = state.yourHand.map(\.id).filter { activeDiscards.contains($0) }
                    onAction([
                        "action": "discard",
                        "card_ids": .array(ordered.map { .from($0) }),
                    ])
                } label: {
                    let btnTitle: String = {
                        if count == 0 { return "Keep All \(state.yourHand.count)" }
                        if drawCount > 0 { return "Discard \(count) & Draw \(drawCount)" }
                        if remainingAfterDiscard == 0 { return "Discard All (No Trump)" }
                        if state.rules.effectiveTrumpOnly && remainingAfterDiscard < state.rules.keepCards {
                            return "Confirm \(remainingAfterDiscard) \(remainingAfterDiscard == 1 ? "Trump" : "Trumps")"
                        }
                        return "Confirm \(keepTargetVal)-Card Hand"
                    }()
                    Text(btnTitle)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                .disabled(!canConfirm || submitted == snapshot.version)
            }
            .padding(.horizontal, profile.isCompact ? 13 : 16)
            .padding(.vertical, profile.isCompact ? 10 : 12)
            .frame(maxWidth: profile.isCompact ? 320 : 380)
            .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(HousePalette.chromeHairline, lineWidth: 1)
            )
        }
    }

    private func candidateTrumpPreviewBar(profile: TableLayoutProfile) -> some View {
        HStack(spacing: 0) {
            Text("Sort as")
                .font(.system(size: profile.isCompact ? 14 : 16, weight: .medium))
                .foregroundStyle(HousePalette.textSecondary).padding(.trailing, 7)
            ForEach([WireSuit.spades, .hearts, .clubs, .diamonds], id: \.self) { suit in
                let active = trumpChoice.preview == suit
                Button {
                    HouseHaptics.selection()
                    trumpChoice.preview = active ? nil : suit
                } label: {
                    Image(systemName: suit.playingSuit.sfSymbolName)
                        .font(.system(size: profile.isCompact ? 19 : 21, weight: .semibold))
                        .foregroundStyle(suit.feltTint(highContrast: prefs.highContrast))
                        .frame(width: 44, height: 44)
                        .overlay(alignment: .bottom) {
                            if active { Rectangle().fill(.white).frame(width: 24, height: 2).offset(y: -5) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(FeltChromePressStyle(cornerRadius: 8))
                .accessibilityLabel("Preview \(suit.playingSuit.spokenName) as trump")
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }

    /// Private 2-Tier Exchange Fan:
    /// - Upper/Back tier: Trump Keepers in exact 17-card Pitch order (zero loud `🔒 KEPT` tags).
    /// - Lower/Front tier: Off-Suit Discard Pool pre-staged cleanly under your thumb.
    private func twoTierExchangeFan(availableWidth: CGFloat, profile: TableLayoutProfile) -> some View {
        let part = exchangePartition
        let marked = effectiveDiscardIDs
        let available = marked.count < requiredMaxDiscard ? discardableIDSet : marked
        let choices = submitted == snapshot.version ? [] : available.subtracting(mandatoryDiscardIDSet)
        return VStack(spacing: profile.isCompact ? -18 : -24) {
            if !part.trumpKeepers.isEmpty {
                VStack(spacing: 2) {
                    Text("TRUMP (\(part.trumpKeepers.count))")
                        .font(.system(size: 9.5, weight: .heavy))
                        .tracking(0.6)
                        .foregroundStyle(HousePalette.textSecondary)
                    HeldCardFan(
                        cards: part.trumpKeepers,
                        prefs: prefs,
                        profile: profile,
                        availableWidth: availableWidth,
                        trumpSuitForAccent: state.trump?.playingSuit,
                        playableIDs: choices,
                        markedDiscardIDs: marked,
                        mandatoryKeeperIDs: mandatoryKeeperIDs,
                        isPitchExchange: true,
                        onCardTap: { card in toggleDiscard(card) }
                    )
                }
                .zIndex(1)
            }

            if !part.offSuitPool.isEmpty {
                VStack(spacing: 2) {
                    HeldCardFan(
                        cards: part.offSuitPool,
                        prefs: prefs,
                        profile: profile,
                        availableWidth: availableWidth,
                        trumpSuitForAccent: state.trump?.playingSuit,
                        playableIDs: choices,
                        markedDiscardIDs: marked,
                        isPitchExchange: true,
                        onCardTap: { card in toggleDiscard(card) }
                    )
                }
                .zIndex(2)
            }
        }
    }

    private func toggleDiscard(_ card: WireCard) {
        if autoPreselectedHand != state.handNumber && selectedDiscardIDs.isEmpty {
            selectedDiscardIDs = computeDefaultOffSuitDiscards()
            autoPreselectedHand = state.handNumber
        }
        guard discardableIDSet.contains(card.id) else {
            HouseHaptics.warning()
            return
        }
        if selectedDiscardIDs.contains(card.id) {
            if mandatoryDiscardIDSet.contains(card.id) {
                HouseHaptics.warning()
                return
            }
            selectedDiscardIDs.remove(card.id)
        } else if selectedDiscardIDs.count < requiredMaxDiscard {
            selectedDiscardIDs.insert(card.id)
        } else {
            HouseHaptics.warning()
        }
    }

    private func computeDefaultOffSuitDiscards() -> Set<UInt32> {
        let discardable = state.yourHand.filter { discardableIDSet.contains($0.id) }
        var picks: [UInt32] = []
        var pickedSet: Set<UInt32> = []

        // 1. Always stage mandatory discards (all off-suits in trump-only mode).
        for card in discardable where mandatoryDiscardIDSet.contains(card.id) {
            picks.append(card.id)
            pickedSet.insert(card.id)
        }

        // 2. Stage remaining off-suit cards (weakest first).
        let offSuits = discardable
            .filter {
                !pickedSet.contains($0.id)
                    && CardHandOrdering.pitchRole($0, trump: state.trump, pointsMode: pointsMode) == .offSuit
            }
            .sorted { ($0.rank?.numericRank ?? 0) < ($1.rank?.numericRank ?? 0) }
        let targetOff = max(requiredMinDiscard, min(requiredMaxDiscard, picks.count + offSuits.count))
        for card in offSuits where picks.count < targetOff {
            picks.append(card.id)
            pickedSet.insert(card.id)
        }

        // 3. Stage excess trumps strictly: non-point trumps (K, Q, 9..4) weakest first,
        //    then point trumps (A, J, Off-J, Jokers, 10, 3, Off-3, 2) ONLY as enforced last resort (1-pt before 3-pt).
        if picks.count < requiredMinDiscard, let trump = state.trump {
            let remainingTrumps = discardable
                .filter { !pickedSet.contains($0.id) }
                .sorted { lhs, rhs in
                    let p0 = CardHandOrdering.pitchPointValue(lhs, trump: trump, pointsMode: pointsMode)
                    let p1 = CardHandOrdering.pitchPointValue(rhs, trump: trump, pointsMode: pointsMode)
                    if p0 != p1 { return p0 < p1 }
                    let s0 = CardHandOrdering.pitchTrumpStrength(lhs, trump: trump, pointsMode: pointsMode) ?? 0
                    let s1 = CardHandOrdering.pitchTrumpStrength(rhs, trump: trump, pointsMode: pointsMode) ?? 0
                    if s0 != s1 { return s0 < s1 }
                    return lhs.id < rhs.id
                }
            for card in remainingTrumps where picks.count < requiredMinDiscard {
                picks.append(card.id)
                pickedSet.insert(card.id)
            }
        }
        return Set(picks)
    }

    private func autoPrestageOffSuitDiscards() {
        guard state.legal.canDiscard else { return }
        selectedDiscardIDs = computeDefaultOffSuitDiscards()
        autoPreselectedHand = state.handNumber
    }

    // MARK: - Stages 4 & 5: Parlor Scoring Mat & Unbroken Circle Choreography

    private func parlorSummaryStage(
        size: CGSize,
        matWidth: CGFloat,
        matTopInset: CGFloat,
        headerSpace: CGFloat,
        profile: TableLayoutProfile,
        release: PitchRelease?,
        sourceFor: @escaping (String) -> CGPoint,
        gameWinCenter: CGPoint,
        gameWinDiameter: CGFloat,
        sheetTop: CGFloat
    ) -> some View {
        let history = state.completedTricks.isEmpty ? (state.lastTrick.map { [$0] } ?? []) : state.completedTricks
        let compact = matWidth < 460 || size.height < 430
        let tight = size.height < 360
        let isGameOverState = snapshot.finished || state.winner != nil || snapshot.phase == "game_over"
        let showGameWonStage = summaryPhase == .gameWon || (isGameOverState && state.lastLedger == nil)
        let maxMatHeight = max(headerSpace + 84, size.height - matTopInset - 10)
        let maxScrollBodyHeight = max(84, maxMatHeight - headerSpace)
        let scrollBodyHeight = matTallyContentHeight > 1
            ? min(maxScrollBodyHeight, matTallyContentHeight)
            : maxScrollBodyHeight

        return ZStack(alignment: .top) {
            // Stage 4 Parlor Scoring Mat (fixed top header band + clipped scrollable point-card body)
            if let ledger = state.lastLedger, summaryPhase != .shufflingNext && !showGameWonStage {
                let plan = ParlorScoringPlan.build(
                    state: state,
                    ledger: ledger,
                    tricks: history,
                    seatID: seatID,
                    tableSeats: tableSeats
                )
                VStack(spacing: 0) {
                    // Fixed non-scrolling top header band where persistent Brass Medallion & Won tricks converge
                    Color.clear
                        .frame(height: headerSpace)

                    ScrollView {
                        PitchHandTallySlipView(
                            state: state,
                            ledger: ledger,
                            tricks: history,
                            seatID: seatID,
                            prefs: prefs,
                            compact: compact,
                            tight: tight,
                            countWidth: max(200, matWidth - 28),
                            arrival: release.map { motion in
                                { seat, card in motion.source(card, seat: seat, chair: sourceFor(seat)) }
                            },
                            onReviewPresentedChanged: { tallyReviewOpen = $0 },
                            embedInParlorMat: true,
                            planOverride: plan,
                            landedCardKeys: reduceMotion ? nil : landedPointKeys,
                            countingCardKey: countingPointKey,
                            countedCardKeys: countedPointKeys,
                            muteBiddersForSet: muteBiddersForSet,
                            runningGroupTotals: reduceMotion ? nil : runningGroupTotals,
                            showGroupChrome: showGroupChrome
                        )
                        .padding(.horizontal, 14)
                        .padding(.bottom, tight ? 10 : 16)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { newH in
                            if newH > 1, abs(newH - matTallyContentHeight) > 0.5 {
                                matTallyContentHeight = newH
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.hidden)
                    .frame(height: scrollBodyHeight)
                    .clipped()
                }
                .frame(width: matWidth)
                .background {
                    ParlorScoringMatBackdrop()
                        .opacity(showScoringMat ? 1 : 0)
                        .scaleEffect(showScoringMat ? 1 : 0.96)
                        .animation(ParlorMotion.connectedGlide(duration: ParlorMotion.matDuration, reduceMotion: reduceMotion), value: showScoringMat)
                }
                .padding(.top, matTopInset)
                .padding(.bottom, 10)
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 600, maximumDistance: 24)
                        .updating($holdingScore) { pressing, state, _ in
                            state = pressing
                        }
                )
            }

            // Stage 5 Game Win calm gold victory headline + readable final-hand review pill
            if showGameWonStage {
                let localWinY = gameWinCenter.y - sheetTop
                let headlineY = max(22, min(localWinY - gameWinDiameter / 2 - 26, localWinY - gameWinDiameter / 2 - 34))
                let minReviewY = localWinY + gameWinDiameter / 2 + 30
                let reviewY = max(minReviewY, min(size.height - 24, localWinY + gameWinDiameter / 2 + 34))
                ZStack {
                    if let headline = winningHeadline {
                        Text(headline)
                            .font(.system(size: profile.isCompact ? 16 : 19, weight: .bold, design: .serif))
                            .foregroundStyle(Color(red: 1, green: 232 / 255, blue: 168 / 255))
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 7)
                            .background(Color(red: 7 / 255, green: 25 / 255, blue: 19 / 255).opacity(0.84), in: Capsule(style: .circular))
                            .overlay(
                                Capsule(style: .circular)
                                    .strokeBorder(ParlorMedallionPalette.pulseGold.opacity(0.42), lineWidth: 1)
                            )
                            .shadow(color: .black.opacity(0.32), radius: 8, y: 3)
                            .position(x: size.width / 2, y: headlineY)
                            .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: 6)))
                    }

                    if let lastTrick = history.last {
                        Button {
                            HouseHaptics.light()
                            trickBookSelection = TrickBookSelection(trickNumber: lastTrick.number)
                        } label: {
                            Label("Review final hand", systemImage: "rectangle.stack")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(Color(red: 247 / 255, green: 241 / 255, blue: 226 / 255))
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .background(Color(red: 7 / 255, green: 25 / 255, blue: 19 / 255).opacity(0.84), in: Capsule(style: .circular))
                                .overlay(
                                    Capsule(style: .circular)
                                        .strokeBorder(Color(red: 245 / 255, green: 239 / 255, blue: 228 / 255).opacity(0.28), lineWidth: 1)
                                )
                                .shadow(color: .black.opacity(0.28), radius: 6, y: 2)
                                .contentShape(Capsule(style: .circular))
                        }
                        .buttonStyle(FeltChromePressStyle(cornerRadius: 22))
                        .position(x: size.width / 2, y: reviewY)
                    }
                }
                .frame(width: size.width, height: size.height)
            }
        }
    }

    @MainActor
    private func handleActionFailureRecovery() {
        guard firedNextHandKey != nil || summaryPhase == .shufflingNext else { return }
        firedNextHandKey = nil
        submitted = nil
        if summaryPhase == .shufflingNext || (summaryPhase == .verdict && !snapshot.finished && state.legal.canNextHand) {
            nextHandNeedsRetry = true
        }
    }

    @MainActor
    private func waitWhileSummaryPaused() async throws {
        while isAnyOverlayOpen {
            try await Task.sleep(for: .milliseconds(60))
        }
    }

    @MainActor
    private func fireNextHandOnce() {
        let key = "pitch:h\(state.handNumber):v\(snapshot.version)"
        guard firedNextHandKey != key, submitted != snapshot.version else { return }
        let gen = scoringGeneration
        firedNextHandKey = key
        submitted = snapshot.version
        nextHandNeedsRetry = false
        onAction(["action": "next_hand"])
        // Watchdog so a silent live socket stall never traps the table on "Riffling · Hand N+1"
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(4500))
            guard scoringGeneration == gen, firedNextHandKey == key else { return }
            firedNextHandKey = nil
            submitted = nil
            nextHandNeedsRetry = true
        }
    }

    @MainActor
    private func pulseChairScore(seat: String, delta: Int, finalTarget: Int? = nil, generation gen: Int) {
        guard scoringGeneration == gen else { return }
        if let finalTarget {
            animatedChairScores[seat] = finalTarget
        } else {
            animatedChairScores[seat] = (animatedChairScores[seat] ?? authoritativeScore(for: seat)) + delta
        }
        chairScorePulses[seat] = delta >= 0 ? .up : .down
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(520))
            guard scoringGeneration == gen else { return }
            if chairScorePulses[seat] == .up || chairScorePulses[seat] == .down {
                chairScorePulses.removeValue(forKey: seat)
            }
        }
    }

    @MainActor
    private func runParlorSummaryChoreography(
        convergePilePoint: CGPoint,
        medallionCenter: CGPoint,
        matCenter: CGPoint,
        pileCardWidth: CGFloat,
        scoreAnchorFor: @escaping (String) -> CGPoint
    ) async {
        scoringGeneration += 1
        let gen = scoringGeneration
        finalChairScoresSyncedGeneration = -1
        nextHandNeedsRetry = false

        let isGameOver = snapshot.finished || state.winner != nil || snapshot.phase == "game_over"
        guard let ledger = state.lastLedger else {
            if isGameOver {
                showScoringMat = false
                wonPilePose = .hidden
                flyingCards = []
                floatChips = []
                summaryPhase = .gameWon
            }
            return
        }

        let history = state.completedTricks.isEmpty ? (state.lastTrick.map { [$0] } ?? []) : state.completedTricks
        let plan = ParlorScoringPlan.build(
            state: state,
            ledger: ledger,
            tricks: history,
            seatID: seatID,
            tableSeats: tableSeats
        )
        let allFinalTotals = Dictionary(uniqueKeysWithValues: plan.groups.map { ($0.id, $0.totalPoints) })
        let allLaidKeys = Set(plan.groups.flatMap(\.laidHands).flatMap(\.cards).map(\.key))
        let allRenderedKeys = Set(plan.peelOrder.map(\.key)).union(allLaidKeys)

        // Instant-settle Reduce Motion parity
        if reduceMotion {
            animatedChairScores = [:]
            chairScorePulses = [:]
            landedPointKeys = allRenderedKeys
            countingPointKey = nil
            countedPointKeys = Set(plan.countOrder.map(\.key))
            runningBidPoints = ledger.biddingTeamPoints
            runningGroupTotals = allFinalTotals
            muteBiddersForSet = !ledger.bidMade
            showScoringMat = true
            showGroupChrome = true
            wonPilePose = .converged
            wonPileLifted = false
            medallionLifted = false
            flyingCards = []
            floatChips = []
            summaryPhase = .verdict

            do {
                if !isGameOver && state.legal.canNextHand {
                    try await runSettleCountdown(duration: 4.8)
                    try await waitWhileSummaryPaused()
                    guard scoringGeneration == gen else { return }
                    fireNextHandOnce()
                } else if isGameOver {
                    var elapsed = 0.0
                    while elapsed < 3.2 {
                        try await Task.sleep(for: .milliseconds(60))
                        guard scoringGeneration == gen else { return }
                        if !isAnyOverlayOpen {
                            elapsed += 0.06
                        }
                    }
                    try await waitWhileSummaryPaused()
                    guard scoringGeneration == gen else { return }
                    showScoringMat = false
                    wonPilePose = .hidden
                    summaryPhase = .gameWon
                }
            } catch {
                return
            }
            return
        }

        // Full Calm Table (1×) Connected Lifecycle Choreography
        do {
            // 0. Initialize pre-hand chair scores so buoyant chips visibly tick them up (or down on Set!)
            var startScores: [String: Int] = [:]
            for s in state.seats {
                let afterVal = ledger.cumulativeScores[s] ?? authoritativeScore(for: s)
                let delta = ledger.scoreDeltas[s] ?? 0
                startScores[s] = afterVal - delta
            }
            animatedChairScores = startScores
            chairScorePulses = [:]
            landedPointKeys = allLaidKeys
            countingPointKey = nil
            countedPointKeys = []
            runningBidPoints = 0
            runningGroupTotals = Dictionary(uniqueKeysWithValues: plan.groups.map { ($0.id, 0) })
            muteBiddersForSet = false
            showGroupChrome = false
            flyingCards = []
            floatChips = []
            settleProgress = 0
            skipSettleRequested = false

            // Beat 4a: Place Won tricks at resting edge -> 0.20s Lift + Brass Sheen -> 1.50s Simultaneous Dual Convergence!
            wonPilePose = .leftEdge
            summaryPhase = .converging
            medallionGlideDuration = ParlorMotion.convergeDuration
            try await Task.sleep(for: .milliseconds(50))
            guard scoringGeneration == gen else { return }

            showScoringMat = true
            medallionLifted = true
            wonPileLifted = true
            medallionSheenToken += 1
            try await Task.sleep(for: .milliseconds(Int(ParlorMotion.liftDuration * 1000)))
            guard scoringGeneration == gen else { return }

            wonPilePose = .converged
            try await Task.sleep(for: .milliseconds(Int((ParlorMotion.convergeDuration - 0.16) * 1000)))
            guard scoringGeneration == gen else { return }
            medallionLifted = false
            wonPileLifted = false
            try await Task.sleep(for: .milliseconds(220))
            guard scoringGeneration == gen else { return }

            // Beat 4b: Peel point cards face-up directly out of converged Won tricks (0.72s deckPeel, 0.14s stagger)
            try await waitWhileSummaryPaused()
            guard scoringGeneration == gen else { return }
            medallionGlideDuration = 0.45
            summaryPhase = .peeling
            showGroupChrome = true
            try await Task.sleep(for: .milliseconds(60))
            guard scoringGeneration == gen else { return }

            let peelDur = 0.72
            let peelStaggerMs = 140
            for entry in plan.peelOrder {
                try Task.checkCancellation()
                try await waitWhileSummaryPaused()
                guard scoringGeneration == gen else { return }
                if let rect = pointCardFrames[entry.key], rect.width > 1 {
                    let flightID = "peel-\(gen)-\(entry.key)"
                    let keyToLand = entry.key
                    let item = ParlorFlyingCardItem(
                        id: flightID,
                        card: entry.card,
                        fallbackLabel: entry.fallbackLabel,
                        from: convergePilePoint,
                        to: CGPoint(x: rect.midX, y: rect.midY),
                        fromWidth: pileCardWidth,
                        toWidth: rect.width,
                        flipFrom: 180,
                        flipTo: 0,
                        launchDate: .now,
                        duration: peelDur,
                        curve: .deckPeel,
                        landedKey: keyToLand
                    )
                    flyingCards.append(item)
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(Int(peelDur * 1000)))
                        guard scoringGeneration == gen else { return }
                        landedPointKeys.insert(keyToLand)
                        flyingCards.removeAll { $0.id == flightID }
                    }
                } else {
                    landedPointKeys.insert(entry.key)
                }
                try await Task.sleep(for: .milliseconds(peelStaggerMs))
            }
            if !plan.peelOrder.isEmpty {
                try await Task.sleep(for: .milliseconds(Int(peelDur * 1000) + 80))
            }
            guard scoringGeneration == gen else { return }
            landedPointKeys = allRenderedKeys
            flyingCards.removeAll()

            // Beat 4c: Sequential Unhurried Point Count + Buoyant Score Chips (1.50s scoreBuoyancy)
            summaryPhase = .counting
            let countStepMs = 760
            let countStaggerMs = 85
            let chipDuration = 1.50
            let maxCountTargetCount = max(1, plan.countOrder.map(\.members.count).max() ?? 1)
            for entry in plan.countOrder {
                try await waitWhileSummaryPaused()
                guard scoringGeneration == gen else { return }
                countingPointKey = entry.key
                runningGroupTotals[entry.groupIndex, default: 0] += entry.points
                if entry.isBiddingSide {
                    runningBidPoints += entry.points
                }

                let origin: CGPoint = {
                    if let r = pointCardFrames[entry.key], r.width > 1 {
                        return CGPoint(x: r.midX, y: r.midY)
                    }
                    return matCenter
                }()
                let variant: ParlorFloatChipItem.Variant = entry.points >= 3 ? .plus3 : .plus1
                for (sIdx, targetSeat) in entry.members.enumerated() {
                    let delayMs = sIdx * countStaggerMs
                    let dest = scoreAnchorFor(targetSeat)
                    let pts = entry.points
                    Task { @MainActor in
                        if delayMs > 0 {
                            try? await Task.sleep(for: .milliseconds(delayMs))
                        }
                        guard scoringGeneration == gen else { return }
                        let chipID = UUID()
                        let chip = ParlorFloatChipItem(
                            id: chipID,
                            text: "+\(pts)",
                            variant: variant,
                            from: origin,
                            to: dest,
                            seatID: targetSeat,
                            delta: pts,
                            launchDate: .now,
                            duration: chipDuration
                        )
                        floatChips.append(chip)
                        try? await Task.sleep(for: .milliseconds(Int(chipDuration * 740)))
                        guard scoringGeneration == gen else { return }
                        if finalChairScoresSyncedGeneration != gen {
                            pulseChairScore(seat: targetSeat, delta: pts, generation: gen)
                        }
                        try? await Task.sleep(for: .milliseconds(Int(chipDuration * 300)))
                        guard scoringGeneration == gen else { return }
                        floatChips.removeAll { $0.id == chipID }
                    }
                }

                try await Task.sleep(for: .milliseconds(countStepMs))
                guard scoringGeneration == gen else { return }
                countedPointKeys.insert(entry.key)
            }
            countingPointKey = nil
            runningGroupTotals = allFinalTotals
            let afterCountWaitMs: Int = plan.countOrder.isEmpty
                ? 420
                : max(420, (maxCountTargetCount - 1) * countStaggerMs + Int(chipDuration * 740) + 120 - countStepMs)
            try await Task.sleep(for: .milliseconds(afterCountWaitMs))
            guard scoringGeneration == gen else { return }

            // Beat 4d: Weighted Verdict Morph (Burnished Gold Made vs Warning Amber -> Crimson Set)
            try await waitWhileSummaryPaused()
            guard scoringGeneration == gen else { return }
            let biddingSeats = plan.groups.first?.members ?? [ledger.highBidder]
            let bidderDelta = ledger.scoreDeltas[ledger.highBidder] ?? 0
            medallionGlideDuration = 0.52

            if ledger.bidMade {
                summaryPhase = .verdict
                medallionVerdictBloomToken += 1
                medallionSheenToken += 1
                // Sync to authoritative post-hand totals after ALL count chips have landed (covers Moon bonuses cleanly)
                finalChairScoresSyncedGeneration = gen
                for s in state.seats {
                    animatedChairScores[s] = ledger.cumulativeScores[s] ?? authoritativeScore(for: s)
                }
                for (sIdx, targetSeat) in biddingSeats.enumerated() {
                    let delayMs = sIdx * 105
                    let dest = scoreAnchorFor(targetSeat)
                    Task { @MainActor in
                        if delayMs > 0 { try? await Task.sleep(for: .milliseconds(delayMs)) }
                        guard scoringGeneration == gen else { return }
                        let chipID = UUID()
                        floatChips.append(ParlorFloatChipItem(
                            id: chipID,
                            text: "Made \(PitchScorePadBuilder.signed(bidderDelta))",
                            variant: .celebrate,
                            from: medallionCenter,
                            to: dest,
                            seatID: targetSeat,
                            delta: 0,
                            launchDate: .now,
                            duration: 1.55
                        ))
                        try? await Task.sleep(for: .milliseconds(1620))
                        guard scoringGeneration == gen else { return }
                        floatChips.removeAll { $0.id == chipID }
                    }
                }
            } else {
                // Warning amber pause (0.95s) while bidders' cards softly mute
                muteBiddersForSet = true
                summaryPhase = .shortPause
                try await Task.sleep(for: .milliseconds(950))
                try await waitWhileSummaryPaused()
                guard scoringGeneration == gen else { return }

                // Crimson enamel morph + buoyant crimson −N chips ticking bidding chairs down
                summaryPhase = .verdict
                medallionVerdictBloomToken += 1
                medallionSheenToken += 1
                let setText = PitchScorePadBuilder.signed(bidderDelta)
                let setDur = 1.55
                let setStaggerMs = 115
                for (sIdx, targetSeat) in biddingSeats.enumerated() {
                    let delayMs = sIdx * setStaggerMs
                    let dest = scoreAnchorFor(targetSeat)
                    let targetScore = ledger.cumulativeScores[targetSeat] ?? authoritativeScore(for: targetSeat)
                    Task { @MainActor in
                        if delayMs > 0 { try? await Task.sleep(for: .milliseconds(delayMs)) }
                        guard scoringGeneration == gen else { return }
                        let chipID = UUID()
                        floatChips.append(ParlorFloatChipItem(
                            id: chipID,
                            text: setText,
                            variant: .minus,
                            from: medallionCenter,
                            to: dest,
                            seatID: targetSeat,
                            delta: bidderDelta,
                            launchDate: .now,
                            duration: setDur
                        ))
                        try? await Task.sleep(for: .milliseconds(Int(setDur * 740)))
                        guard scoringGeneration == gen else { return }
                        if finalChairScoresSyncedGeneration != gen {
                            pulseChairScore(seat: targetSeat, delta: bidderDelta, finalTarget: targetScore, generation: gen)
                        }
                        try? await Task.sleep(for: .milliseconds(Int(setDur * 300)))
                        guard scoringGeneration == gen else { return }
                        floatChips.removeAll { $0.id == chipID }
                    }
                }
                let setWaitMs = max(1200, (max(1, biddingSeats.count) - 1) * setStaggerMs + Int(setDur * 740) + 120)
                try await Task.sleep(for: .milliseconds(setWaitMs))
                guard scoringGeneration == gen else { return }
                finalChairScoresSyncedGeneration = gen
                for s in state.seats {
                    animatedChairScores[s] = ledger.cumulativeScores[s] ?? authoritativeScore(for: s)
                }
            }

            // Stage 5: Unbroken Circle Complete!
            if !isGameOver && state.legal.canNextHand {
                try await runSettleCountdown(duration: 4.8)
                try await waitWhileSummaryPaused()
                guard scoringGeneration == gen else { return }
                try await sweepPointCardsBack(plan: plan, to: convergePilePoint, pileCardWidth: pileCardWidth, generation: gen)
                guard scoringGeneration == gen else { return }

                summaryPhase = .pileToCenter
                showScoringMat = false
                wonPilePose = .centerDeck
                try await Task.sleep(for: .milliseconds(420))
                guard scoringGeneration == gen else { return }

                medallionLifted = true
                medallionSheenToken += 1
                medallionGlideDuration = 0.90
                try await Task.sleep(for: .milliseconds(160))
                guard scoringGeneration == gen else { return }

                summaryPhase = .shufflingNext
                wonPilePose = .hidden
                try await Task.sleep(for: .milliseconds(420))
                guard scoringGeneration == gen else { return }
                medallionLifted = false
                try await Task.sleep(for: .milliseconds(850))
                try await waitWhileSummaryPaused()
                guard scoringGeneration == gen else { return }
                fireNextHandOnce()
            } else if isGameOver {
                // Hold a calm beat so the family takes in the final score & glowing winners
                var elapsed = 0.0
                while elapsed < 2.1 {
                    try await Task.sleep(for: .milliseconds(60))
                    guard scoringGeneration == gen else { return }
                    if !isAnyOverlayOpen {
                        elapsed += 0.06
                    }
                }
                try await waitWhileSummaryPaused()
                guard scoringGeneration == gen else { return }
                try await sweepPointCardsBack(plan: plan, to: convergePilePoint, pileCardWidth: pileCardWidth, generation: gen)
                guard scoringGeneration == gen else { return }

                summaryPhase = .pileToCenter
                showScoringMat = false
                wonPilePose = .centerDeck
                try await Task.sleep(for: .milliseconds(360))
                guard scoringGeneration == gen else { return }

                medallionLifted = true
                medallionSheenToken += 1
                medallionGlideDuration = ParlorMotion.returnDuration
                try await Task.sleep(for: .milliseconds(180))
                guard scoringGeneration == gen else { return }

                summaryPhase = .gameWon
                wonPilePose = .hidden
                try await Task.sleep(for: .milliseconds(Int((ParlorMotion.returnDuration - 0.18) * 1000)))
                guard scoringGeneration == gen else { return }
                medallionLifted = false
            }
        } catch {
            return
        }
    }

    @MainActor
    private func runSettleCountdown(duration: Double) async throws {
        let clock = ContinuousClock()
        var lastTick = clock.now
        var elapsed = 0.0
        settleProgress = 0
        while elapsed < duration && !skipSettleRequested {
            try await Task.sleep(for: .milliseconds(40))
            let now = clock.now
            let raw = lastTick.duration(to: now)
            let dt = min(0.12, max(0, Double(raw.components.seconds) + Double(raw.components.attoseconds) / 1e18))
            lastTick = now
            if !isAnyOverlayOpen {
                elapsed += dt
                settleProgress = min(1, elapsed / duration)
            }
        }
        settleProgress = 1
    }

    @MainActor
    private func sweepPointCardsBack(
        plan: ParlorScoringPlan,
        to pilePoint: CGPoint,
        pileCardWidth: CGFloat,
        generation gen: Int
    ) async throws {
        guard scoringGeneration == gen else { return }
        summaryPhase = .sweepingBack
        showGroupChrome = false
        let sweepDur = 0.78
        let staggerMs = 45
        let cardsToSweep = plan.groups.flatMap(\.allRenderedCards).filter { landedPointKeys.contains($0.key) }
        for (idx, entry) in cardsToSweep.enumerated() {
            try Task.checkCancellation()
            guard scoringGeneration == gen else { return }
            landedPointKeys.remove(entry.key)
            if let rect = pointCardFrames[entry.key], rect.width > 1 {
                let item = ParlorFlyingCardItem(
                    id: "sweep-\(gen)-\(entry.key)-\(idx)",
                    card: entry.card,
                    fallbackLabel: entry.fallbackLabel,
                    from: CGPoint(x: rect.midX, y: rect.midY),
                    to: pilePoint,
                    fromWidth: rect.width,
                    toWidth: pileCardWidth,
                    flipFrom: 0,
                    flipTo: 180,
                    launchDate: .now,
                    duration: sweepDur,
                    curve: .packetSweep
                )
                flyingCards.append(item)
            }
            if idx < cardsToSweep.count - 1 {
                try await Task.sleep(for: .milliseconds(staggerMs))
            }
        }
        if !cardsToSweep.isEmpty {
            try await Task.sleep(for: .milliseconds(Int(sweepDur * 1000) + 40))
        }
        guard scoringGeneration == gen else { return }
        flyingCards.removeAll()
    }

    private func partnerCardOptions(for trump: WireSuit) -> [PitchCallChoice] {
        var cards = [PitchCallChoice]()
        func add(_ rank: WireRank, _ text: String, off: Bool = false) {
            let suit = off ? trump.sameColorPartner : trump
            guard !state.yourHand.contains(where: { $0.suit == suit && $0.rank == rank }) else { return }
            let id = (off ? "off_" : "") + rank.rawValue
            cards.append(PitchCallChoice(id: id, rank: text, suit: suit, label: text + suit.textPresentationSymbol,
                                         spoken: "\(rank.rawValue) of \(suit.rawValue)"))
        }
        add(.ace, "A")
        add(.king, "K")
        add(.queen, "Q")
        add(.jack, "J")
        if pointsMode != "three" {
            add(.jack, "J", off: true)
            if state.legal.allowCallJoker {
                if state.rules.firstJokerHigh {
                    if state.yourHand.filter({ $0.joker != nil }).count < 2 {
                        cards.append(.init(id: "joker", rank: "", suit: nil, label: "Joker", spoken: "joker"))
                    }
                } else {
                    for kind in [WireJokerKind.high, .low] where !state.yourHand.contains(where: { $0.joker == kind }) {
                        let high = kind == .high
                        let name = high ? "High Joker" : "Low Joker"
                        cards.append(.init(id: high ? "high_joker" : "low_joker", rank: "",
                                           suit: nil, label: name, spoken: name))
                    }
                }
            }
        }
        add(.ten, "10")
        add(.nine, "9")
        add(.eight, "8")
        add(.seven, "7")
        add(.six, "6")
        add(.five, "5")
        add(.four, "4")
        add(.three, "3")
        if pointsMode == "thirteen" { add(.three, "3", off: true) }
        add(.two, "2")
        return cards
    }
}
