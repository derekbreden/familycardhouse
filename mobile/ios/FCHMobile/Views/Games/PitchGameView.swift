import SwiftUI
import FCHMobileCore

struct PitchGameView: View {
    @Environment(\.tableSeats) private var tableSeats
    let snapshot: SeatViewSnapshot
    let state: PitchSeatState
    let seatID: String
    let isSolo: Bool
    let presence: TablePresenceContext
    let prefs: PersonalPrefs
    var onReviewTrick: ((PitchCompletedTrickWire) -> Void)? = nil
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
                withAnimation(.easeInOut(duration: Double(PitchPace.sweep) / 1000)) {
                    trickClosing.sweeping = showingTrick.number
                }
                try await Task.sleep(for: .milliseconds(PitchPace.sweep))
                if snapshot.phase != "play" {
                    try await Task.sleep(for: .milliseconds(PitchPace.linger))
                }
                withAnimation(.easeOut(duration: 0.22)) {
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

    @ViewBuilder
    private func chair(_ seat: String, width: CGFloat, height: CGFloat, back: CGFloat,
                       belowH: CGFloat, tuckPx: CGFloat, useDock: Bool, scoring: Bool,
                       opening: PitchOpening?, fromStock: CGSize) -> some View {
        let count = state.handCounts[seat] ?? 0
        let exchange = exchangeVisible || opening?.play != nil ? state.seatExchange[seat] : nil
        let turnText = turnLabel(for: seat, during: opening)
        let local = seat == seatID
        let isOut = !local && state.outHands.contains(where: { $0.seat == seat }) && snapshot.phase == "play"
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
                useDock: true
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
                    turn: local ? nil : turnText, width: width, height: height
                )
                .shadow(color: .black.opacity(0.32), radius: 5, x: 0, y: 3)
                .zIndex(2)
            }
            .frame(width: width, height: height + belowH, alignment: .top)
        }
    }

    private func yourSeat(width: CGFloat, back: CGFloat, vertical: Bool, small: Bool, count: Int) -> some View {
        let owner = state.auction.highBidder == seatID
        let size = min(back, vertical ? (small ? 20 : 25) : (small ? 16 : 21))
        let span = vertical ? width - 37 : owner ? width * 0.38 : min(124, width)
        let group = vertical ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 6))
        let chair = vertical ? AnyLayout(HStackLayout(spacing: 4)) : AnyLayout(VStackLayout(spacing: 1))
        return group {
            if owner { bidInfo(seatID, small: small) }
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
        let tight = hasBid && ((threeDeep && snapshot.phase != "auction") || (play && stacked && h - margin - naturalHeight - totalHeaderH < 292))
        let infoH: CGFloat = snapshot.phase == "auction" ? 26 : (row || rails) && hasBid && !tight ? (stacked || rails ? 42 : 54) : 0
        let controlTop = rails ? 0 : totalHeaderH + (scoring ? 0 : infoH) + 10
        let handWidth = rails ? w - rail * 2 - (sixRails ? 28 : 16) : w
        let declaring = state.legal.canChooseTrump && isMyTurn && !play
        let choices = declaring && trumpChoice.partnerStepActive && state.legal.callPartnerRequired
            ? trumpChoice.selected.map(partnerCardOptions) : nil
        let minimumStep = min(naturalStep, ceil(card * 0.69))
        let aboveHand = h - controlTop - margin - above - visible
        let call = PitchCallLayout(width: row ? w - 20 : rails ? handWidth : w * 0.51,
                                   available: max(1, aboveHand - minimumStep), options: choices?.count)
        let stepY = declaring ? min(naturalStep, max(minimumStep, aboveHand - call.height)) : naturalStep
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
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.34), value: bidMotion != nil ? actor : nil)
                if seat != seatID && !scoring && !tight {
                    let below = row || rails || snapshot.phase == "auction"
                    let slipX = below || side ? x : x + (left ? -1 : 1) * (camera/2 + 98)
                    let slipY = below ? top + chairH + infoH/2 + 1 : side ? top - 31 : 39
                    let inset: CGFloat = snapshot.phase == "auction" ? 31 : stacked || rails ? 76 : 99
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
                PitchOpeningCards(opening: motion, current: now, peers: peers, space: stage, piles: piles,
                                  discardLabel: discardLabel, handPosition: handPosition,
                                  paper: { paper($0, width: $1, onTable: $2) })
            }
            if showingOpening {
                EmptyView()
            } else if scoring {
                let sheetWidth = row ? w : (short ? handWidth : w * 0.53)
                let sheetTop = short || !state.outHands.isEmpty ? controlTop : max(0, controlTop - belowH)
                let sheet = CGSize(width: sheetWidth, height: h - sheetTop)
                summaryPhase(size: sheet, profile: profile, release: release, sourceFor: handPosition)
                    .frame(width: sheetWidth, height: sheet.height)
                    .position(x: w / 2, y: (h + sheetTop) / 2)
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
                .position(x: w / 2, y: controlTop + controlHeight / 2)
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
                auctionCenterTray(width: stage.width, height: stage.height)
                    .position(x: stage.midX, y: stage.midY)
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
                        if tight, let bidder = state.auction.highBidder {
                            bidInfo(bidder, small: true, named: true, maxWidth: min(168, handWidth * 0.44))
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
                        if tight, let bidder = state.auction.highBidder {
                            let bidCap = max(72, signalWidth - (selfTurn != nil ? 86 : 4))
                            bidInfo(bidder, small: true, named: true, maxWidth: bidCap)
                        } else if !showSeat {
                            bidInfo(seatID, small: small, maxWidth: max(72, signalWidth - 8))
                        }
                    }
                }
                .frame(width: showingTrick == nil ? signalWidth : max(80, handWidth - 12))
                .position(x: showingTrick != nil ? w / 2 : signalX, y: actorY)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.34), value: bidMotion != nil ? actor : nil)
                if showSeat && showingTrick == nil {
                    Group {
                        if let motion, showingOpening || playingHere {
                            TimelineView(.animation(minimumInterval: 1.0 / 20)) { tick in
                                let room = motion.before.layout.top - turnSpace / 2 - 8
                                let from = CGPoint(x: seatX, y: min(actorY, room))
                                let point = playingHere
                                    ? motion.before.seatCenter.moved(to: now.seatCenter, by: motion.closeHand(tick.date))
                                    : from.moved(to: now.seatCenter, by: motion.progress(tick.date, 0.03, 0.96))
                                yourSeat(width: seatWidth, back: back, vertical: upright, small: small,
                                         count: motion.localCount(in: now, at: tick.date))
                                    .position(point)
                            }
                        } else {
                            yourSeat(width: seatWidth, back: back, vertical: upright, small: small, count: count)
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
        }
        .frame(width: w, height: h)
        .coordinateSpace(name: "pitchTable")
        .onChange(of: snapshotKey, initial: true) { _, _ in
            let committed = PitchPresentation(now, after: presentation, swipe: swipe, start: .now)
            presentation = committed
            if reduceMotion { openingFinished = committed.motion?.start }
        }
        .onChange(of: size) { oldSize, newSize in
            guard oldSize != .zero, oldSize != newSize else { return }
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

    private func summaryPhase(size: CGSize, profile: TableLayoutProfile, release: PitchRelease?,
                              sourceFor: @escaping (String) -> CGPoint) -> some View {
        let built = PitchScorePadBuilder.rows(for: state, seatID: seatID, tableSeats: tableSeats, summary: true)
        let moonColID = PitchScorePadBuilder.moonShotColumnID(for: state, seatID: seatID, tableSeats: tableSeats)
        let history = state.completedTricks
        let compact = size.width < 510 || size.height < 510
        let tight = size.height < 475 || (built.columns.count == 3 && size.height < 610)
        let split = (size.width >= 735 && size.height < 580) || (size.width >= 490 && size.height < 360)
        let sheetWidth = max(1, min(split ? 990 : 540, size.width - 24))
        let content = VStack(spacing: tight ? 6 : 12) {
            PaperScorePadView(
                title: "Pitch Score Pad",
                subtitle: nil,
                columns: built.columns,
                rows: built.rows,
                compact: compact || split,
                moonShotColumnID: moonColID,
                pitchSummary: true
            )
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 600, maximumDistance: 24)
                    .updating($holdingScore) { pressing, state, _ in
                        state = pressing
                    }
            )
            if !snapshot.finished && state.legal.canNextHand && showingTrick == nil {
                BetweenHandsDealerStrip(
                    transitionKey: "pitch:h\(state.handNumber):v\(snapshot.version)",
                    nextHeadline: nextDealerHeadline,
                    settleDuration: 5.2,
                    shuffleDuration: 2.2,
                    isPaused: isAnyOverlayOpen,
                    onAdvance: {
                        guard submitted != snapshot.version else { return }
                        submitted = snapshot.version
                        onAction(["action": "next_hand"])
                    }
                )
            } else if snapshot.finished || state.winner != nil {
                if let restart = menuExtras?.onStartNewGame {
                    DealAgainButton(restart: restart)
                }
                if snapshot.finished {
                    WhileWeVisitView(compact: true)
                }
            }
        }
        let layout = split ? AnyLayout(HStackLayout(spacing: 22)) : AnyLayout(VStackLayout(spacing: tight ? 7 : 13))
        let summaryCenter = VStack(spacing: tight ? 6 : 12) {
            if let winner = built.columns.first(where: \.isWinner) {
                let rawNames = (winner.subtitle ?? winner.title).components(separatedBy: " · ")
                let names = rawNames.count <= 2
                    ? rawNames.joined(separator: " & ")
                    : rawNames.dropLast().joined(separator: ", ") + " & " + (rawNames.last ?? "")
                Text("\(names) won the game")
                    .multilineTextAlignment(.center)
                    .font(.system(size: profile.isCompact ? 22 : 26, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)
            }
            layout {
                if let ledger = state.lastLedger {
                    PitchHandTallySlipView(
                        state: state, ledger: ledger,
                        tricks: history.isEmpty ? (state.lastTrick.map { [$0] } ?? []) : history,
                        seatID: seatID, prefs: prefs, compact: compact || split, tight: tight,
                        countWidth: split ? (sheetWidth - 22) / 2 : sheetWidth,
                        arrival: release.map { motion in
                            { seat, card in motion.source(card, seat: seat, chair: sourceFor(seat)) }
                        },
                        onReviewPresentedChanged: { tallyReviewOpen = $0 }
                    )
                    .frame(maxWidth: .infinity)
                }
                content.frame(maxWidth: .infinity)
            }
        }
        return ScrollView {
            summaryCenter
                .frame(width: sheetWidth)
                .padding(.vertical, tight ? 5 : 12)
                .frame(maxWidth: .infinity, minHeight: size.height)
        }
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
