import SwiftUI
import FCHMobileCore

/// Phase 2 Sunday Parlor Arc — Cribbage.
/// Full-bleed radial baize, symmetric 4:3 Opponent & Self chairs wearing the ONE exclusive
/// `#F4B942` Turn Beacon (ZERO competing peg-color rings around video frames!), sculpted
/// 2-peg leapfrog walnut 121-hole board in 5-hole streets, Starter card ON TOP of the Stock Deck,
/// Crib physically beside the Dealer's chair, owner-offset pegging cards with adaptive spacing,
/// Pitch-elevated warm-stock Ace-Low hand fan with blue top rim + attached Play tab + swipe-up,
/// interactive Show combo card highlights + CountAloud/Muggins clarity, and iPhone Landscape support.
struct CribbageGameView: View {
    @Environment(\.tableSeats) private var tableSeats
    let snapshot: SeatViewSnapshot
    let state: CribbageSeatState
    let seatID: String
    let isSolo: Bool
    let presence: TablePresenceContext
    let prefs: PersonalPrefs
    let onAction: (JSONValue) -> Void

    @Environment(TableMenuExtras.self) private var menuExtras: TableMenuExtras?
    @Environment(TableToastCenter.self) private var toastCenter: TableToastCenter?

    @State private var selectedDiscardIDs: Set<UInt32> = []
    @State private var inspectedCardID: UInt32? = nil
    @State private var claimedPoints: Int = 0
    @State private var showPegLogSheet = false
    @State private var submittedVersion: UInt64? = nil
    @State private var inspectedShowIndex: Int? = nil
    @State private var highlightedComboKey: String? = nil

    /// Clockwise seating order starting from the seat to your left.
    private var opponents: [String] {
        guard let myIdx = state.seats.firstIndex(of: seatID) else {
            return state.seats.filter { $0 != seatID }
        }
        return (1..<state.seats.count).map { step in
            state.seats[(myIdx + step) % state.seats.count]
        }
    }

    private var isMyTurn: Bool {
        snapshot.activeSeats.contains(seatID)
    }

    private var isActionLocked: Bool {
        submittedVersion == snapshot.version
    }

    private var orderedHand: [OrderedHandCard] {
        CardHandOrdering.orderCribbageHand(state.myHand)
    }

    private var activeTurnLabel: String {
        switch snapshot.phase {
        case "cut_for_dealer": return "CUTTING"
        case "discard_to_crib": return "TO CRIB"
        case "cut_starter": return "CUTTING"
        case "pegging": return "PEGGING"
        case "show": return "COUNTING"
        default: return "TURN"
        }
    }

    private var myTurnLabel: String {
        switch snapshot.phase {
        case "cut_for_dealer": return "YOUR CUT"
        case "discard_to_crib": return "TO CRIB"
        case "cut_starter": return "CUT DECK"
        case "pegging": return "YOUR TURN"
        case "show": return "COUNT"
        default: return "YOUR TURN"
        }
    }

    static func trackPegColor(for index: Int) -> Color {
        switch index {
        case 0:
            return HousePalette.alertCoral
        case 1:
            return HousePalette.selectedChipBg
        case 2:
            return Color(red: 96.0 / 255.0, green: 165.0 / 255.0, blue: 250.0 / 255.0)
        default:
            return HousePalette.liveEmerald
        }
    }

    private func pegDotColor(for seat: String) -> Color {
        if let idx = state.tracks.firstIndex(where: { $0.members.contains(seat) }) {
            return Self.trackPegColor(for: idx)
        }
        return seat == seatID ? HousePalette.alertCoral : HousePalette.selectedChipBg
    }

    private var showResetKey: String {
        "\(state.handNumber)|\(snapshot.phase)|\(state.currentShow?.owner ?? "")|\(state.currentShow?.isCrib ?? false)"
    }

    private func commitPegCard(_ card: WireCard) {
        guard snapshot.phase == "pegging",
              isMyTurn,
              !isActionLocked,
              state.legal.playableCardIDs.contains(card.id)
        else { return }
        inspectedCardID = nil
        submittedVersion = snapshot.version
        HouseHaptics.medium()
        onAction(["action": "play_card", "card_id": .from(card.id)])
    }

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if inspectedCardID != nil {
                            inspectedCardID = nil
                        }
                        if highlightedComboKey != nil {
                            highlightedComboKey = nil
                        }
                    }

                if snapshot.finished {
                    summaryPhase(profile: profile)
                } else {
                    switch snapshot.phase {
                    case "hand_summary", "game_over", "finished":
                        summaryPhase(profile: profile)
                    default:
                        if profile.isPhoneLandscape {
                            phoneLandscapeCribbageTable(size: geo.size, profile: profile)
                        } else {
                            activeCribbageTable(size: geo.size, profile: profile)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .peekingPaperOverlay(isPresented: $showPegLogSheet) {
                let built = MultiRoundPadBuilders.cribbagePegPad(state: state, seatID: seatID, tableSeats: tableSeats)
                PaperScorePadView(
                    title: "Cribbage Peg Tally",
                    subtitle: "Hand \(state.handNumber)",
                    columns: built.columns,
                    rows: built.rows,
                    targetLabel: "to \(state.rules.targetScore)",
                    emptyPrompt: "Pegging and Show points will be recorded here.",
                    compact: profile.isCompact,
                    showSpareLines: state.winnerTeam == nil,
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
            postCribbageToast()
        }
        .onAppear {
            postCribbageToast()
        }
        .onChange(of: isMyTurn) { _, _ in
            inspectedCardID = nil
        }
        .onChange(of: state.runningCount) { _, _ in
            inspectedCardID = nil
        }
        .onChange(of: snapshot.phase) { _, _ in
            selectedDiscardIDs.removeAll()
            inspectedCardID = nil
            inspectedShowIndex = nil
            highlightedComboKey = nil
        }
        .onChange(of: state.handNumber) { _, _ in
            selectedDiscardIDs.removeAll()
            inspectedCardID = nil
            inspectedShowIndex = nil
            highlightedComboKey = nil
        }
        .onChange(of: state.scoredShows.count) { _, newCount in
            if newCount > 0 {
                inspectedShowIndex = newCount - 1
                highlightedComboKey = nil
            }
        }
        .onChange(of: showResetKey) { _, _ in
            claimedPoints = 0
        }
    }

    private func postCribbageToast() {
        guard let toastCenter else { return }
        switch snapshot.phase {
        case "discard_to_crib":
            if state.handNumber == 1, !state.lastCutResult.isEmpty {
                let pieces = state.lastCutResult.map { rec in
                    "\(tableSeats.displayName(rec.seat, selfSeatID: seatID)) \(rec.card.shortLabel)"
                }.joined(separator: " · ")
                let dealerText = state.dealer == seatID
                    ? "You deal"
                    : "\(tableSeats.displayName(state.dealer ?? "", selfSeatID: seatID)) deals"
                toastCenter.post(
                    key: "crib:cutres:\(state.handNumber):\(pieces)",
                    title: dealerText,
                    detail: "Cut: \(pieces)",
                    duration: 4.4
                )
            }
            if !state.legal.canDiscard {
                toastCenter.post(
                    key: "crib:discwait:\(state.handNumber)",
                    title: "Waiting for others to discard to crib",
                    duration: 3.4
                )
            }
        case "pegging":
            if let heels = state.hisHeelsEvent {
                let dealerName = tableSeats.displayName(heels.dealer, selfSeatID: seatID)
                toastCenter.post(
                    key: "crib:heels:\(state.handNumber)",
                    title: "His Heels +\(heels.points)",
                    detail: dealerName,
                    tone: .warning,
                    duration: 4.2
                )
            } else if state.peggingPile.isEmpty, let residue = state.lastPeggingSequence, !residue.plays.isEmpty {
                let who = tableSeats.displayName(residue.winnerSeat, selfSeatID: seatID)
                let detail = residue.reasons.isEmpty
                    ? "Count \(residue.count)"
                    : residue.reasons.joined(separator: " · ")
                toastCenter.post(
                    key: "crib:res:\(state.handNumber):\(residue.winnerSeat):\(residue.count):\(residue.plays.count)",
                    title: "\(who) · \(detail)",
                    duration: 3.2
                )
            } else if state.peggingPile.isEmpty && isMyTurn {
                toastCenter.post(
                    key: "crib:lead:\(state.handNumber):\(state.runningCount)",
                    title: "Lead any card",
                    duration: 2.8
                )
            }
        case "show":
            if let show = state.currentShow, let pts = show.claimedPoints {
                let who = show.owner == seatID ? "You" : tableSeats.displayName(show.owner, selfSeatID: seatID)
                toastCenter.post(
                    key: "crib:claim:\(state.handNumber):\(show.owner):\(show.isCrib):\(pts)",
                    title: "\(who) claimed \(pts) \(pts == 1 ? "point" : "points")",
                    detail: show.isCrib ? "For the crib" : "For this hand",
                    duration: 4.0
                )
            }
        default:
            break
        }
    }

    // MARK: - Active Full-Bleed Cribbage Parlor Table (Portrait + iPad)

    private func activeCribbageTable(size: CGSize, profile: TableLayoutProfile) -> some View {
        let fanBudgetWidth: CGFloat = profile.isCompact
            ? size.width - 10
            : max(200, size.width - 455)
        let dealerIsOpponent = state.dealer != nil && state.dealer != seatID

        return VStack(spacing: 0) {
            // Top Zone: Opponent Chair(s) rotated clockwise + Crib tucked beside Dealer when Opponent deals
            HStack(alignment: .center, spacing: profile.isCompact ? 12 : 24) {
                Spacer(minLength: 4)
                ForEach(opponents, id: \.self) { opp in
                    let isActive = snapshot.activeSeats.contains(opp)
                    HStack(alignment: .center, spacing: profile.isCompact ? 8 : 16) {
                        TableSeatPod(
                            name: tableSeats.displayName(opp, selfSeatID: seatID),
                            videoState: presence.videoState(for: opp, isActiveTurn: isActive),
                            seatID: opp,
                            isSelf: false,
                            cardCount: state.handCounts[opp],
                            isActiveTurn: isActive,
                            turnLabel: activeTurnLabel,
                            beaconDirection: .down,
                            isDealer: state.dealer == opp,
                            accentRing: pegDotColor(for: opp),
                            callout: opponentCallout(for: opp),
                            calloutPlacement: .below,
                            compact: profile.isCompact
                        )

                        if dealerIsOpponent && state.dealer == opp && state.cribCount > 0 {
                            cribPileToken(owner: opp, compact: profile.isCompact)
                        }
                    }
                }
                Spacer(minLength: 4)
            }
            .padding(.top, profile.isCompact ? 2 : 6)

            // Center Arena: 2-Peg Leapfrog Walnut 121-Hole Board + Deck/Starter + Active Phase Felt
            VStack(spacing: profile.isCompact ? 8 : 14) {
                tappableWalnutBoard(compact: profile.isCompact)
                    .padding(.horizontal, profile.isWide ? 28 : 8)

                centerCribbagePlayFelt(tableWidth: size.width, profile: profile)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Bottom Player Dock: Symmetric 4:3 Self-Chair + Crib right beside your elbow when You deal + Ace-Low Fan
            ParlorPlayerDock(
                profile: profile,
                handedness: prefs.handedness,
                selfName: tableSeats.displayName(seatID, selfSeatID: seatID),
                selfVideoState: presence.selfVideoState(isActiveTurn: isMyTurn),
                selfSeatID: seatID,
                isDealer: state.dealer == seatID,
                isActiveTurn: isMyTurn,
                turnLabel: myTurnLabel,
                selfCallout: (state.dealer == seatID && state.cribCount == 0) ? .subtle("Your crib") : nil,
                accentRing: pegDotColor(for: seatID),
                selfCompanion: (state.dealer == seatID && state.cribCount > 0)
                    ? AnyView(cribPileToken(owner: seatID, compact: profile.isCompact))
                    : nil,
                utility: { EmptyView() },
                fan: {
                    cribbageHandFan(availableWidth: fanBudgetWidth, profile: profile)
                }
            )
            .padding(.bottom, profile.isLandscape ? 8 : (profile.isWide ? 14 : 6))
        }
    }

    // MARK: - Compact iPhone Landscape Table (`size.height < 470 && width > height`)

    private func phoneLandscapeCribbageTable(size: CGSize, profile: TableLayoutProfile) -> some View {
        let dealerIsOpponent = state.dealer != nil && state.dealer != seatID
        let fanBudgetWidth = max(240, size.width - 176)

        return VStack(spacing: 4) {
            // Top Row: Opponents + Sculpted Walnut Board side-by-side!
            HStack(alignment: .center, spacing: 10) {
                HStack(spacing: 8) {
                    ForEach(opponents, id: \.self) { opp in
                        let isActive = snapshot.activeSeats.contains(opp)
                        HStack(spacing: 6) {
                            TableSeatPod(
                                name: tableSeats.displayName(opp, selfSeatID: seatID),
                                videoState: presence.videoState(for: opp, isActiveTurn: isActive),
                                seatID: opp,
                                isSelf: false,
                                cardCount: state.handCounts[opp],
                                isActiveTurn: isActive,
                                turnLabel: activeTurnLabel,
                                beaconDirection: .down,
                                isDealer: state.dealer == opp,
                                accentRing: pegDotColor(for: opp),
                                callout: opponentCallout(for: opp),
                                calloutPlacement: .below,
                                compact: true,
                                horizontalCompact: true
                            )
                            if dealerIsOpponent && state.dealer == opp && state.cribCount > 0 {
                                cribPileToken(owner: opp, compact: true)
                            }
                        }
                    }
                }

                tappableWalnutBoard(compact: true)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 10)
            .padding(.top, 2)

            // Center Felt Stage
            centerCribbagePlayFelt(tableWidth: size.width, profile: profile)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Bottom Horizontal Row: Compact Self-Chair + Crib + Single-Row Hand Fan
            HStack(alignment: .bottom, spacing: 10) {
                if prefs.handedness == .left {
                    Spacer(minLength: 4)
                    cribbageHandFan(availableWidth: fanBudgetWidth, profile: profile)
                    Spacer(minLength: 4)
                    landscapeSelfChair
                } else {
                    landscapeSelfChair
                    Spacer(minLength: 4)
                    cribbageHandFan(availableWidth: fanBudgetWidth, profile: profile)
                    Spacer(minLength: 4)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 4)
        }
    }

    private var landscapeSelfChair: some View {
        HStack(alignment: .bottom, spacing: 6) {
            TableSeatPod(
                name: tableSeats.displayName(seatID, selfSeatID: seatID),
                videoState: presence.selfVideoState(isActiveTurn: isMyTurn),
                seatID: seatID,
                isSelf: true,
                isActiveTurn: isMyTurn,
                turnLabel: myTurnLabel,
                beaconDirection: .up,
                isDealer: state.dealer == seatID,
                accentRing: pegDotColor(for: seatID),
                callout: (state.dealer == seatID && state.cribCount == 0) ? .subtle("Your crib") : nil,
                calloutPlacement: .above,
                compact: true,
                horizontalCompact: true
            )
            if state.dealer == seatID && state.cribCount > 0 {
                cribPileToken(owner: seatID, compact: true)
            }
        }
    }

    // MARK: - Pitch-Elevated Cribbage Hand Fan (Pegging Focus vs. Multi-Select Crib Discard)

    @ViewBuilder
    private func cribbageHandFan(availableWidth: CGFloat, profile: TableLayoutProfile) -> some View {
        if orderedHand.isEmpty {
            EmptyView()
        } else if snapshot.phase == "discard_to_crib" {
            let canDiscard = state.legal.canDiscard && !isActionLocked
            let requiredDiscards = max(1, state.legal.requiredDiscards)
            CribbageDiscardFanView(
                cards: orderedHand,
                prefs: prefs,
                profile: profile,
                availableWidth: availableWidth,
                canDiscard: canDiscard,
                requiredDiscards: requiredDiscards,
                selectedIDs: canDiscard ? selectedDiscardIDs : [],
                onToggleCard: { card in
                    guard canDiscard else { return }
                    toggleCribDiscard(card)
                }
            )
        } else {
            let canPegNow = snapshot.phase == "pegging" && isMyTurn && !isActionLocked
            let playableSet: Set<UInt32> = canPegNow ? Set(state.legal.playableCardIDs) : []
            let activeSelection: Set<UInt32> = {
                guard canPegNow, let id = inspectedCardID, playableSet.contains(id) else { return [] }
                return [id]
            }()
            HeldCardFan(
                cards: orderedHand,
                prefs: prefs,
                profile: profile,
                availableWidth: availableWidth,
                playableIDs: playableSet,
                selectedIDs: activeSelection,
                usePitchFocus: true,
                actionLabel: { "Play \($0.shortLabel)" },
                onSwipeCommit: { card in
                    commitPegCard(card)
                },
                onCardTap: { card in
                    guard canPegNow, playableSet.contains(card.id) else { return }
                    inspectedCardID = card.id
                },
                onInertTap: {
                    if inspectedCardID != nil {
                        inspectedCardID = nil
                    }
                }
            )
        }
    }

    private func opponentCallout(for seat: String) -> SeatCallout? {
        if let last = state.peggingLog.last, last.seat == seat, last.pointsScored > 0, snapshot.phase == "pegging" {
            return .brass("+\(last.pointsScored)")
        }
        if snapshot.phase == "discard_to_crib" && (state.discarded[seat] ?? false) {
            return .subtle("Ready")
        }
        return nil
    }

    private func tappableWalnutBoard(compact: Bool) -> some View {
        Button {
            HouseHaptics.light()
            showPegLogSheet = true
        } label: {
            WalnutCribbageBoardView(
                tracks: state.tracks,
                targetScore: state.rules.targetScore,
                selfSeatID: seatID,
                compact: compact
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(TableControlButtonStyle(scale: 0.99, cornerRadius: 14, pressFill: Color.white.opacity(0.05)))
        .accessibilityHint("Opens pegging history")
    }

    // MARK: - Center Cribbage Felt (Cut, Discard Action, Starter on Stock + Pegging Stream, Show)

    @ViewBuilder
    private func centerCribbagePlayFelt(tableWidth: CGFloat, profile: TableLayoutProfile) -> some View {
        switch snapshot.phase {
        case "cut_for_dealer":
            cutFanTray(title: "Cut for Dealer", subtitle: "Low card deals first", actionName: "cut_for_dealer", enabled: state.legal.canCutForDealer && !isActionLocked, profile: profile)

        case "cut_starter":
            cutFanTray(title: "Cut the Starter Card", subtitle: "Tap anywhere in the deck", actionName: "cut_starter", enabled: state.legal.canCutStarter && !isActionLocked, profile: profile)

        case "discard_to_crib":
            let needed = max(1, state.legal.requiredDiscards)
            let stack = Group {
                if !profile.isPhoneLandscape {
                    stockDeckWithStarter(profile: profile)
                }
                if state.legal.canDiscard {
                    Button {
                        guard !isActionLocked, selectedDiscardIDs.count == needed else { return }
                        HouseHaptics.medium()
                        submittedVersion = snapshot.version
                        let ids = state.myHand.map(\.id).filter { selectedDiscardIDs.contains($0) }
                        onAction(["action": "discard_to_crib", "card_ids": .array(ids.map { .from($0) })])
                        selectedDiscardIDs.removeAll()
                    } label: {
                        let cribOwner = tableSeats.possessive(state.dealer ?? "Dealer", selfSeatID: seatID, noun: "Crib")
                        Text("Send \(selectedDiscardIDs.count)/\(needed) to \(cribOwner)")
                    }
                    .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                    .disabled(selectedDiscardIDs.count != needed || isActionLocked)
                }
            }
            if profile.isPhoneLandscape {
                HStack(spacing: 14) {
                    stockDeckWithStarter(profile: profile)
                    stack
                }
            } else {
                VStack(spacing: 8) { stack }
            }

        case "pegging":
            peggingFeltRow(tableWidth: tableWidth, profile: profile)

        case "show":
            showCountingStage(profile: profile)

        default:
            stockDeckWithStarter(profile: profile)
        }
    }

    /// Physical Stock Deck with the Cut Starter card sitting cleanly ON TOP of the stock!
    private func stockDeckWithStarter(profile: TableLayoutProfile, highlightedStarterIDs: Set<UInt32> = []) -> some View {
        let cardW: CGFloat = profile.isPhoneLandscape ? 46 : (profile.isCompact ? 54 : 72)
        let starterLit = state.starter.map { highlightedStarterIDs.contains($0.id) } ?? false
        return VStack(spacing: 3.5) {
            ZStack {
                CardBackView(width: cardW)
                    .offset(x: -3, y: 3)
                CardBackView(width: cardW)
                if let starter = state.starter {
                    PlayingCardView(
                        card: starter.toPitchCard(),
                        prefs: prefs,
                        size: .table,
                        isWinnerHighlighted: starterLit,
                        explicitWidth: cardW,
                        useWarmStock: starterLit
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: max(5, cardW * 0.096), style: .continuous)
                            .strokeBorder(starterLit ? CardHandTone.blueHighlight : Color.clear, lineWidth: 2.2)
                    )
                    .offset(x: 4, y: -4)
                }
            }
            Text(state.starter != nil ? "Starter" : "Deck (\(state.deckCount))")
                .font(.system(size: profile.isCompact ? 10.5 : 12.5, weight: .bold))
                .foregroundStyle(HousePalette.textPrimary.opacity(0.92))
        }
    }

    /// Physical face-down Crib pile placed beside the Dealer's chair, showing whose crib it is.
    private func cribPileToken(owner: String, compact: Bool) -> some View {
        let ownerName = owner == seatID ? "You" : tableSeats.displayName(owner, selfSeatID: seatID)
        let cribFloor = CGFloat(PlayerName.fontSize(for: ownerName))
        let cribSize = CGFloat(PlayerName.displayFontSize(for: ownerName, preferred: compact ? 11 : 12))
        let cribLabel = tableSeats.possessive(owner, selfSeatID: seatID, noun: "crib")
        return VStack(spacing: 3) {
            ZStack {
                ForEach(0..<min(4, max(1, state.cribCount)), id: \.self) { i in
                    CardBackView(width: compact ? 32 : 44)
                        .rotationEffect(.degrees(Double(i - 1) * 4))
                        .offset(x: CGFloat(i) * 2.5, y: CGFloat(-i) * 1.2)
                }
            }
            Text("\(cribLabel) (\(state.cribCount))")
                .font(.system(size: cribSize, weight: .bold))
                .foregroundStyle(HousePalette.textPrimary.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(cribFloor / cribSize)
        }
    }

    /// Pegging Stream: Stock/Starter on left, owner-offset played cards across center with adaptive
    /// step sizing for long low-card runs (even 9-10 cards on 375pt iPhones!), quiet Count Dial + `Say Go`.
    private func peggingFeltRow(tableWidth: CGFloat, profile: TableLayoutProfile) -> some View {
        let residue = state.peggingPile.isEmpty ? state.lastPeggingSequence : nil
        let visiblePlays: [CribbagePegPlayCardWire] = !state.peggingPile.isEmpty
            ? state.peggingPile
            : (residue?.plays ?? [])
        let playCount = visiblePlays.count
        let cardW: CGFloat = {
            if profile.isPhoneLandscape { return playCount >= 8 ? 44 : 50 }
            if profile.isCompact { return playCount >= 8 ? 48 : 56 }
            return profile.isLandscape ? 78 : 70
        }()
        let baseOverlapStep: CGFloat = profile.isPhoneLandscape ? 22 : (profile.isCompact ? 26 : 36)
        let hPadding: CGFloat = profile.isCompact ? 8 : 12
        let rowSpacing: CGFloat = profile.isCompact ? 8 : 22
        let stockFootprint: CGFloat = profile.isPhoneLandscape ? 54 : (profile.isCompact ? 62 : 79)
        let dialWidth: CGFloat = profile.isPhoneLandscape ? 52 : (profile.isCompact ? 54 : 70)
        let availableWidth = max(cardW + 24, tableWidth - (hPadding * 2) - (rowSpacing * 2) - stockFootprint - dialWidth)
        let overlapStep: CGFloat = {
            guard playCount > 1 else { return baseOverlapStep }
            let adaptive = floor((availableWidth - cardW) / CGFloat(playCount - 1))
            return min(baseOverlapStep, max(12, adaptive))
        }()
        let streamW = cardW + CGFloat(max(0, playCount - 1)) * overlapStep
        let needsHorizontalScroll = streamW > availableWidth + 1

        return VStack(spacing: profile.isPhoneLandscape ? 4 : (profile.isCompact ? 8 : 10)) {
            HStack(alignment: .center, spacing: rowSpacing) {
                stockDeckWithStarter(profile: profile)

                // Owner-offset played cards stream (never pushes Stock or Count Dial off screen!)
                Group {
                    if !state.peggingPile.isEmpty {
                        let stack = peggingCardStrip(plays: state.peggingPile, cardW: cardW, step: overlapStep)
                        if needsHorizontalScroll {
                            ScrollView(.horizontal, showsIndicators: false) { stack }
                                .frame(maxWidth: availableWidth)
                        } else {
                            stack
                        }
                    } else if let residue, !residue.plays.isEmpty {
                        let stack = peggingCardStrip(plays: residue.plays, cardW: cardW, step: overlapStep)
                            .opacity(0.86)
                        if needsHorizontalScroll {
                            ScrollView(.horizontal, showsIndicators: false) { stack }
                                .frame(maxWidth: availableWidth)
                        } else {
                            stack
                        }
                    } else {
                        Color.clear
                            .frame(minWidth: profile.isCompact ? 96 : 180, minHeight: 1, maxHeight: 1)
                    }
                }
                .frame(maxWidth: availableWidth)

                // Quiet smoked-baize Count Dial (NO gold border or glow!)
                VStack(spacing: 1) {
                    Text("COUNT")
                        .font(.system(size: 8.5, weight: .heavy))
                        .tracking(0.8)
                        .foregroundStyle(HousePalette.textMuted)
                    Text("\(state.runningCount)")
                        .font(.system(size: profile.isPhoneLandscape ? 20 : (profile.isCompact ? 24 : 30), weight: .black, design: .rounded).monospacedDigit())
                        .foregroundStyle(HousePalette.textPrimary)
                    Text("of 31")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(HousePalette.textSecondary)
                }
                .frame(width: dialWidth, height: profile.isPhoneLandscape ? 54 : (profile.isCompact ? 62 : 76))
                .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                .layoutPriority(1)
            }

            if state.legal.canGo {
                Button {
                    guard !isActionLocked else { return }
                    HouseHaptics.medium()
                    submittedVersion = snapshot.version
                    onAction(["action": "go"])
                } label: {
                    Label("Say Go", systemImage: "hand.raised.fill")
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                .disabled(isActionLocked)
            }
        }
        .padding(.horizontal, hPadding)
    }

    private func peggingCardStrip(plays: [CribbagePegPlayCardWire], cardW: CGFloat, step: CGFloat) -> some View {
        let count = plays.count
        let streamW = cardW + CGFloat(max(0, count - 1)) * step
        return ZStack(alignment: .leading) {
            ForEach(Array(plays.enumerated()), id: \.element.id) { idx, item in
                let isMine = item.seat == seatID
                PlayingCardView(
                    card: item.card.toPitchCard(),
                    prefs: prefs,
                    size: .table,
                    explicitWidth: cardW,
                    directionalShadowX: -4
                )
                .offset(x: CGFloat(idx) * step, y: isMine ? 9 : -9)
                .zIndex(Double(idx))
            }
        }
        .frame(width: streamW, height: cardW * 1.404 + 22, alignment: .leading)
    }

    private func cutFanTray(
        title: String,
        subtitle: String,
        actionName: String,
        enabled: Bool,
        profile: TableLayoutProfile
    ) -> some View {
        let slices = profile.isCompact ? 7 : 11
        let expectedDeckCount: Int = {
            if actionName == "cut_starter" {
                let dealt = state.seats.count * (state.seats.count == 2 ? 6 : 5) + (state.seats.count == 3 ? 1 : 0)
                return max(1, 52 - dealt)
            }
            return 52
        }()
        let maxDeckCount = max(1, state.deckCount > 0 ? min(state.deckCount, expectedDeckCount) : expectedDeckCount)
        let maxCutIndex = max(0, maxDeckCount - 1)
        let shownCuts = actionName == "cut_for_dealer"
            ? (!state.currentCuts.isEmpty ? state.currentCuts : state.lastCutResult)
            : []

        return VStack(spacing: profile.isPhoneLandscape ? 6 : 10) {
            VStack(spacing: 2) {
                Text(title)
                    .font(.system(size: profile.isCompact ? 15 : 19, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(HousePalette.textSecondary)
            }

            if !shownCuts.isEmpty {
                HStack(spacing: profile.isCompact ? 10 : 16) {
                    ForEach(Array(shownCuts.enumerated()), id: \.offset) { _, cut in
                        VStack(spacing: 3) {
                            PlayingCardView(
                                card: cut.card.toPitchCard(),
                                prefs: prefs,
                                size: .table,
                                explicitWidth: profile.isCompact ? 40 : 52
                            )
                            let cutName = tableSeats.displayName(cut.seat, selfSeatID: seatID)
                            let cutFloor = CGFloat(PlayerName.fontSize(for: cutName))
                            let cutSize = CGFloat(PlayerName.displayFontSize(for: cutName, preferred: 12))
                            Text(cutName)
                                .font(.system(size: cutSize, weight: .semibold))
                                .foregroundStyle(HousePalette.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(cutFloor / cutSize)
                        }
                    }
                }
            }

            HStack(spacing: profile.isCompact ? -26 : -24) {
                let cutCardW: CGFloat = profile.isPhoneLandscape ? 40 : (profile.isCompact ? 46 : 58)
                ForEach(0..<slices, id: \.self) { i in
                    let rawIdx = maxCutIndex == 0
                        ? 0
                        : Int(round(Double(i + 1) * Double(maxCutIndex) / Double(slices + 1)))
                    let idx = min(maxCutIndex, max(0, rawIdx))
                    if enabled {
                        Button {
                            HouseHaptics.medium()
                            submittedVersion = snapshot.version
                            onAction(["action": .string(actionName), "index": .from(idx)])
                        } label: {
                            CardBackView(width: cutCardW)
                        }
                        .buttonStyle(DirectTableButtonStyle())
                    } else {
                        CardBackView(width: cutCardW)
                    }
                }
            }
        }
        .padding(profile.isPhoneLandscape ? 9 : (profile.isCompact ? 12 : 16))
        .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
    }

    // MARK: - Show Counting Stage (Combo Card Highlights + Custom High-Contrast Stepper + Muggins/Claim)

    private func showCountingStage(profile: TableLayoutProfile) -> some View {
        let cardW: CGFloat = profile.isPhoneLandscape ? 46 : (profile.isCompact ? 52 : 72)
        let activeScored: CribbageScoredShowWire? = {
            guard !state.scoredShows.isEmpty else { return nil }
            if let idx = inspectedShowIndex, state.scoredShows.indices.contains(idx) {
                return state.scoredShows[idx]
            }
            return state.scoredShows.last
        }()

        return ScrollView(showsIndicators: false) {
            VStack(spacing: profile.isPhoneLandscape ? 6 : (profile.isCompact ? 9 : 13)) {
                if let show = state.currentShow {
                    let title = tableSeats.possessive(show.owner, selfSeatID: seatID, noun: show.isCrib ? "Crib" : "Hand")
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.system(size: profile.isCompact ? 16 : 19, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)

                        if let claimed = show.claimedPoints {
                            Text("Claimed \(claimed)")
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(HousePalette.selectedChipInk)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(HousePalette.parchmentChip, in: Capsule())
                        }
                    }

                    // Lay the 4 active show cards + Starter directly on the green baize
                    HStack(alignment: .center, spacing: profile.isCompact ? 6 : 10) {
                        if let cards = show.cards, !cards.isEmpty {
                            let ordered = CardHandOrdering.orderCribbageHand(cards)
                            HStack(spacing: profile.isCompact ? 4 : 8) {
                                ForEach(ordered) { item in
                                    PlayingCardView(
                                        card: item.card.toPitchCard(),
                                        prefs: prefs,
                                        size: .table,
                                        explicitWidth: cardW,
                                        useWarmStock: true
                                    )
                                }
                            }
                        }
                        if state.starter != nil {
                            Rectangle()
                                .fill(HousePalette.hairlineStrong)
                                .frame(width: 1, height: cardW * 1.1)
                                .padding(.horizontal, 2)
                            stockDeckWithStarter(profile: profile)
                        }
                    }

                    if state.legal.canClaimCount {
                        // Custom high-contrast stepper (`>= 44pt` hit targets, crisp in BOTH Light & Dark!)
                        HStack(spacing: 10) {
                            HStack(spacing: 6) {
                                Button {
                                    HouseHaptics.selection()
                                    claimedPoints = max(0, claimedPoints - 1)
                                } label: {
                                    Image(systemName: "minus")
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(claimedPoints > 0 ? HousePalette.selectedChipInk : HousePalette.disabledInk)
                                        .frame(width: 44, height: 44)
                                        .background(
                                            claimedPoints > 0 ? HousePalette.selectedChipBg : HousePalette.disabledSurface,
                                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(HousePalette.dealerDiscBorder.opacity(0.7), lineWidth: 1)
                                        )
                                        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                                .buttonStyle(TableControlButtonStyle(cornerRadius: 10))
                                .disabled(claimedPoints <= 0)
                                .accessibilityLabel("Decrease claimed points")

                                Text("\(claimedPoints) pts")
                                    .font(.system(size: 17, weight: .black, design: .rounded).monospacedDigit())
                                    .foregroundStyle(CardHandTone.feltMint)
                                    .frame(minWidth: 66)

                                Button {
                                    HouseHaptics.selection()
                                    claimedPoints = min(29, claimedPoints + 1)
                                } label: {
                                    Image(systemName: "plus")
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(claimedPoints < 29 ? HousePalette.selectedChipInk : HousePalette.disabledInk)
                                        .frame(width: 44, height: 44)
                                        .background(
                                            claimedPoints < 29 ? HousePalette.selectedChipBg : HousePalette.disabledSurface,
                                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(HousePalette.dealerDiscBorder.opacity(0.7), lineWidth: 1)
                                        )
                                        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                                .buttonStyle(TableControlButtonStyle(cornerRadius: 10))
                                .disabled(claimedPoints >= 29)
                                .accessibilityLabel("Increase claimed points")
                            }
                            .padding(4)
                            .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))

                            Button("Claim") {
                                guard !isActionLocked else { return }
                                HouseHaptics.medium()
                                submittedVersion = snapshot.version
                                onAction(["action": "claim_count", "points": .from(claimedPoints)])
                            }
                            .buttonStyle(IvoryCommitButtonStyle(compact: false))
                            .disabled(isActionLocked)
                        }
                    } else if state.legal.canAcceptCount || state.legal.canMuggins {
                        HStack(spacing: 10) {
                            if state.legal.canAcceptCount {
                                Button("Accept \(show.claimedPoints ?? 0)") {
                                    guard !isActionLocked else { return }
                                    HouseHaptics.medium()
                                    submittedVersion = snapshot.version
                                    onAction(["action": "accept_count"])
                                }
                                .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                                .disabled(isActionLocked)
                            }
                            if state.legal.canMuggins {
                                Button("Muggins!") {
                                    guard !isActionLocked else { return }
                                    HouseHaptics.warning()
                                    submittedVersion = snapshot.version
                                    onAction(["action": "muggins"])
                                }
                                .buttonStyle(FeltRaisedButtonStyle())
                                .disabled(isActionLocked)
                            }
                        }
                    } else if state.legal.canAdvanceShow {
                        Button("Count \(title)") {
                            guard !isActionLocked else { return }
                            HouseHaptics.medium()
                            submittedVersion = snapshot.version
                            onAction(["action": "advance_show"])
                        }
                        .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                        .disabled(isActionLocked)
                    }
                } else if state.legal.canAdvanceShow {
                    Button("Count Hands") {
                        guard !isActionLocked else { return }
                        HouseHaptics.medium()
                        submittedVersion = snapshot.version
                        onAction(["action": "advance_show"])
                    }
                    .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                    .disabled(isActionLocked)
                }

                // Horizontally scrollable scored shows strip (4P can have 5 capsules: 4 hands + crib!)
                if !state.scoredShows.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(state.scoredShows.enumerated()), id: \.offset) { idx, scored in
                                let lbl = tableSeats.possessive(scored.owner, selfSeatID: seatID, noun: scored.isCrib ? "Crib" : "Hand")
                                let isInspected = activeScored == scored
                                Button {
                                    guard !isInspected else { return }
                                    HouseHaptics.selection()
                                    inspectedShowIndex = idx
                                    highlightedComboKey = nil
                                } label: {
                                    HStack(spacing: 4) {
                                        Text("\(lbl): \(scored.awardedPoints)")
                                            .font(.caption.weight(.bold).monospacedDigit())
                                        if scored.mugginsPoints > 0 {
                                            Text("· Mug +\(scored.mugginsPoints)")
                                                .font(.caption2.weight(.heavy).monospacedDigit())
                                                .foregroundStyle(HousePalette.alertCoral)
                                        }
                                    }
                                    .foregroundStyle(isInspected ? Color.white : ScorePadPalette.inkPrimary)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 36)
                                    .background(
                                        isInspected ? CardHandTone.blue : ScorePadPalette.paperTop.opacity(0.92),
                                        in: Capsule()
                                    )
                                    .contentShape(Capsule())
                                }
                                .buttonStyle(RoomChoicePressStyle(isSelected: isInspected, cornerRadius: 18))
                                .accessibilityAddTraits(isInspected ? .isSelected : [])
                            }
                        }
                        .padding(.horizontal, 4)
                    }

                    // Show combo card highlights & Muggins/Claim breakdown for the latest/selected scored show!
                    if let scored = activeScored {
                        scoredShowBreakdownCard(
                            scored: scored,
                            showKey: "live_\(scored.owner)_\(scored.isCrib)",
                            cardW: min(cardW, profile.isCompact ? 42 : 52),
                            profile: profile,
                            showCardsInline: state.currentShow == nil || inspectedShowIndex != nil
                        )
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        }
    }

    private func scoredShowBreakdownCard(
        scored: CribbageScoredShowWire,
        showKey: String,
        cardW: CGFloat,
        profile: TableLayoutProfile,
        showCardsInline: Bool
    ) -> some View {
        let ownerLabel = tableSeats.possessive(scored.owner, selfSeatID: seatID, noun: scored.isCrib ? "Crib" : "Hand")
        let allScoringCardIDs = Set(scored.score.items.flatMap(\.cardIDs))
        let activeCardIDs: Set<UInt32> = {
            for (idx, item) in scored.score.items.enumerated() {
                if highlightedComboKey == "\(showKey)_\(idx)" {
                    return Set(item.cardIDs)
                }
            }
            return allScoringCardIDs
        }()

        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(ownerLabel)
                    .font(.system(size: profile.isCompact ? 14 : 16, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)
                Text("·")
                    .font(.system(size: profile.isCompact ? 14 : 15, weight: .bold))
                    .foregroundStyle(HousePalette.textMuted)
                Text(scored.awardedPoints > 0 ? "+\(scored.awardedPoints)" : "0")
                    .font(.system(size: profile.isCompact ? 14.5 : 16.5, weight: .black, design: .rounded).monospacedDigit())
                    .foregroundStyle(scored.awardedPoints > 0 ? CardHandTone.feltMint : HousePalette.textSecondary)

                if let claimed = scored.claimedPoints {
                    Text("Claimed \(claimed)")
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .foregroundStyle(HousePalette.parchmentInk)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(HousePalette.parchmentChip, in: Capsule())
                }

                if let mugger = scored.mugginsBy, scored.mugginsPoints > 0 {
                    let muggerName = tableSeats.displayName(mugger, selfSeatID: seatID)
                    Text("Muggins +\(scored.mugginsPoints) · \(muggerName)")
                        .font(.caption2.weight(.heavy).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(HousePalette.alertCoral, in: Capsule())
                }

                Spacer(minLength: 0)
            }

            if showCardsInline {
                HStack(alignment: .center, spacing: profile.isCompact ? 4 : 7) {
                    ForEach(CardHandOrdering.orderCribbageHand(scored.cards)) { item in
                        let lit = activeCardIDs.contains(item.card.id)
                        PlayingCardView(
                            card: item.card.toPitchCard(),
                            prefs: prefs,
                            size: .table,
                            explicitWidth: cardW,
                            useWarmStock: true,
                            handTone: allScoringCardIDs.isEmpty ? nil : (lit ? .choice : .resting)
                        )
                    }
                    Rectangle()
                        .fill(HousePalette.hairlineStrong)
                        .frame(width: 1, height: cardW * 1.05)
                        .padding(.horizontal, profile.isCompact ? 2 : 4)
                    let starterLit = activeCardIDs.contains(scored.starter.id)
                    PlayingCardView(
                        card: scored.starter.toPitchCard(),
                        prefs: prefs,
                        size: .table,
                        explicitWidth: cardW,
                        useWarmStock: true,
                        handTone: allScoringCardIDs.isEmpty ? nil : (starterLit ? .choice : .resting)
                    )
                }
            }

            // Interactive combo breakdown chips reading `CribbageScoreItemWire.cardIDs`!
            if !scored.score.items.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(scored.score.items.enumerated()), id: \.offset) { idx, item in
                            let key = "\(showKey)_\(idx)"
                            let selected = highlightedComboKey == key
                            Button {
                                HouseHaptics.selection()
                                highlightedComboKey = selected ? nil : key
                            } label: {
                                Text("\(item.label) +\(item.points)")
                                    .font(.system(size: profile.isCompact ? 11.5 : 12.5, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(selected ? Color.white : HousePalette.textPrimary)
                                    .padding(.horizontal, 11)
                                    .frame(minHeight: 36)
                                    .background(
                                        selected ? CardHandTone.blue : HousePalette.raised.opacity(0.92),
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule().strokeBorder(
                                            selected ? CardHandTone.blueHighlight : HousePalette.hairlineStrong,
                                            lineWidth: 1
                                        )
                                    )
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(TableControlButtonStyle(cornerRadius: 18))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }
            } else {
                Text(scored.score.breakdown.isEmpty ? "Nineteen (0 points)" : scored.score.breakdown.joined(separator: " · "))
                    .font(.system(size: profile.isCompact ? 11.5 : 12.5, weight: .medium))
                    .foregroundStyle(HousePalette.textSecondary)
            }
        }
    }

    private func toggleCribDiscard(_ card: WireCard) {
        let needed = max(1, state.legal.requiredDiscards)
        if selectedDiscardIDs.contains(card.id) {
            selectedDiscardIDs.remove(card.id)
            HouseHaptics.selection()
        } else if needed == 1 {
            selectedDiscardIDs = [card.id]
            HouseHaptics.selection()
        } else if selectedDiscardIDs.count < needed {
            selectedDiscardIDs.insert(card.id)
            HouseHaptics.selection()
        }
    }

    private func summaryPhase(profile: TableLayoutProfile) -> some View {
        let cardW: CGFloat = profile.isCompact ? 46 : (profile.isLandscape ? 50 : 56)
        return VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: profile.isWide ? 28 : 12) {
                    ForEach(opponents, id: \.self) { opp in
                        TableSeatPod(
                            name: tableSeats.displayName(opp, selfSeatID: seatID),
                            videoState: presence.videoState(for: opp, isActiveTurn: false),
                            seatID: opp,
                            isSelf: false,
                            isDealer: state.dealer == opp,
                            accentRing: pegDotColor(for: opp),
                            compact: !profile.isWide || profile.isLandscape,
                            horizontalCompact: profile.isPhoneLandscape
                        )
                    }
                    TableSeatPod(
                        name: tableSeats.displayName(seatID, selfSeatID: seatID),
                        videoState: presence.selfVideoState(isActiveTurn: false),
                        seatID: seatID,
                        isSelf: true,
                        isDealer: state.dealer == seatID,
                        accentRing: pegDotColor(for: seatID),
                        compact: !profile.isWide || profile.isLandscape,
                        horizontalCompact: profile.isPhoneLandscape
                    )
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 4)
            }
            .frame(maxWidth: .infinity)

            ScrollView(showsIndicators: false) {
                VStack(spacing: profile.isCompact ? 12 : (profile.isLandscape ? 10 : 14)) {
                    if snapshot.finished || state.winnerTeam != nil {
                        let winTrack = state.tracks.first(where: { $0.teamID == state.winnerTeam })
                        let winnerNames: String = {
                            guard let members = winTrack?.members, !members.isEmpty else {
                                return state.winnerTeam ?? "Game Over"
                            }
                            return members
                                .map { tableSeats.displayName($0, selfSeatID: seatID) }
                                .joined(separator: " & ")
                        }()
                        let losingTracks = state.tracks.filter { $0.teamID != state.winnerTeam }
                        let skunkText: String? = {
                            if losingTracks.contains(where: { $0.skunkStatus == "double_skunk" }) {
                                return "Double Skunk"
                            }
                            if losingTracks.contains(where: { $0.skunkStatus == "skunk" }) {
                                return "Skunk"
                            }
                            return nil
                        }()

                        VStack(spacing: 4) {
                            Text("\(winnerNames) Won")
                                .font(.system(size: profile.isCompact ? 20 : 24, weight: .bold, design: .serif))
                                .foregroundStyle(HousePalette.textPrimary)

                            HStack(spacing: 8) {
                                Text("Reached \(state.rules.targetScore)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(HousePalette.textSecondary)
                                if let skunkText {
                                    Text(skunkText)
                                        .font(.caption.weight(.heavy))
                                        .foregroundStyle(Color.white)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 3)
                                        .background(HousePalette.alertCoral, in: Capsule())
                                }
                            }
                        }
                    }

                    tappableWalnutBoard(compact: profile.isCompact)

                    // Bare-felt Cribbage hand show with interactive combo highlights + CountAloud/Muggins display
                    VStack(alignment: .leading, spacing: profile.isCompact ? 12 : (profile.isLandscape ? 10 : 15)) {
                        ForEach(Array(state.scoredShows.enumerated()), id: \.offset) { idx, scored in
                            scoredShowBreakdownCard(
                                scored: scored,
                                showKey: "sum_\(idx)",
                                cardW: cardW,
                                profile: profile,
                                showCardsInline: true
                            )
                        }
                    }
                    .padding(.horizontal, 4)

                    if state.legal.canNextHand && !snapshot.finished {
                        Button {
                            guard !isActionLocked else { return }
                            HouseHaptics.medium()
                            submittedVersion = snapshot.version
                            onAction(["action": "next_hand"])
                        } label: {
                            Text("Deal Next Hand")
                                .frame(maxWidth: profile.isCompact ? .infinity : 260)
                        }
                        .buttonStyle(IvoryCommitButtonStyle(compact: false))
                        .disabled(isActionLocked)
                    } else if snapshot.finished || state.winnerTeam != nil {
                        if let restart = menuExtras?.onStartNewGame {
                            DealAgainButton(restart: restart)
                        }
                    }
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, profile.isWide ? 22 : 12)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity)
            }

            if profile.isWide {
                HStack {
                    TableSeatPod(
                        name: tableSeats.displayName(seatID, selfSeatID: seatID),
                        videoState: presence.selfVideoState(isActiveTurn: false),
                        seatID: seatID,
                        isSelf: true,
                        isDealer: state.dealer == seatID,
                        accentRing: pegDotColor(for: seatID),
                        compact: profile.isLandscape
                    )
                    Spacer()
                }
                .padding(.horizontal, profile.isLandscape ? 24 : 16)
                .padding(.bottom, 8)
            }
        }
    }
}

// MARK: - Pitch-Elevated Multi-Select Cribbage Crib Discard Fan

private struct CribbageDiscardFanView: View {
    let cards: [OrderedHandCard]
    let prefs: PersonalPrefs
    let profile: TableLayoutProfile
    let availableWidth: CGFloat
    let canDiscard: Bool
    let requiredDiscards: Int
    let selectedIDs: Set<UInt32>
    let onToggleCard: (WireCard) -> Void

    private var isLeftHanded: Bool { prefs.handedness == .left }

    var body: some View {
        let layout = HeldHandLayout(
            gaps: cards.map(\.gapBefore),
            availableWidth: max(80, availableWidth),
            compact: profile.isCompact,
            tier: false,
            leftHanded: isLeftHanded
        )
        let reachedMax = requiredDiscards > 1 && selectedIDs.count >= requiredDiscards
        ZStack(alignment: .topLeading) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { idx, item in
                let position = layout.positions[idx]
                let isSelected = canDiscard && selectedIDs.contains(item.card.id)
                let isCardPlayable = canDiscard && (isSelected || !reachedMax)
                let tone: CardHandTone = isCardPlayable ? .choice : .resting
                Group {
                    if isCardPlayable {
                        PlayingCardView(
                            card: item.card.toPitchCard(),
                            prefs: prefs,
                            size: .hand,
                            displayMode: .fanSideIndex,
                            isPlayable: true,
                            isDimmed: false,
                            isSelected: isSelected,
                            explicitWidth: layout.cardWidth,
                            mirrorIndexRight: isLeftHanded,
                            useWarmStock: true,
                            handTone: tone,
                            directionalShadowX: isLeftHanded ? 4.5 : -4.5,
                            action: { onToggleCard(item.card) }
                        )
                    } else {
                        PlayingCardView(
                            card: item.card.toPitchCard(),
                            prefs: prefs,
                            size: .hand,
                            displayMode: .fanSideIndex,
                            isPlayable: false,
                            isDimmed: false,
                            isSelected: false,
                            explicitWidth: layout.cardWidth,
                            mirrorIndexRight: isLeftHanded,
                            useWarmStock: true,
                            handTone: .resting,
                            directionalShadowX: isLeftHanded ? 4.5 : -4.5,
                            action: nil
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {}
                    }
                }
                .offset(y: isSelected ? -10 : 0)
                .rotationEffect(.degrees(position.degrees), anchor: .bottom)
                .position(x: position.x, y: position.y)
                .zIndex(Double(idx))
            }
        }
        .frame(width: layout.width, height: layout.height)
        .animation(.spring(response: 0.22, dampingFraction: 0.80), value: selectedIDs)
    }
}

// MARK: - Sculpted 2-Peg Leapfrog Walnut 121-Hole Board (Grouped into 5-Hole Streets!)

struct WalnutCribbageBoardView: View {
    @Environment(\.tableSeats) private var tableSeats
    let tracks: [CribbagePegTrackWire]
    let targetScore: Int
    var selfSeatID: String = ""
    var compact: Bool = false

    private var boardMax: Int { max(61, targetScore) }
    private var hasGameHole: Bool { boardMax % 5 == 1 }
    private var streetHoleCount: Int { hasGameHole ? (boardMax - 1) : boardMax }
    private var streetCount: Int { max(1, streetHoleCount / 5) }

    private var nameColWidth: CGFloat { compact ? 54 : 78 }
    private var scoreColWidth: CGFloat { compact ? 24 : 34 }
    private var startBoxWidth: CGFloat { compact ? 20 : 32 }
    private var gameHoleZone: CGFloat { hasGameHole ? (compact ? 6.5 : 11.0) : 0 }
    private var laneTrailingInset: CGFloat { compact ? 5 : 8 }

    private func streetsSpanWidth(laneWidth w: CGFloat) -> CGFloat {
        max(1, w - startBoxWidth - laneTrailingInset - gameHoleZone)
    }

    private func streetBoundaryX(afterStreet streetIdx: Int, laneWidth w: CGFloat) -> CGFloat {
        let totalW = streetsSpanWidth(laneWidth: w)
        return startBoxWidth + (CGFloat(streetIdx) / CGFloat(streetCount)) * totalW
    }

    private func gameHoleX(laneWidth w: CGFloat) -> CGFloat {
        startBoxWidth + streetsSpanWidth(laneWidth: w) + gameHoleZone * 0.62
    }

    private func holeX(hole: Int, laneWidth w: CGFloat) -> CGFloat {
        let clamped = min(boardMax, max(1, hole))
        if hasGameHole && clamped == boardMax {
            return gameHoleX(laneWidth: w)
        }
        let streetW = streetsSpanWidth(laneWidth: w) / CGFloat(streetCount)
        let streetIdx = min(streetCount - 1, (clamped - 1) / 5)
        let inStreetIdx = (clamped - 1) % 5
        let edgeInset = streetW * (compact ? 0.165 : 0.175)
        let innerSpan = max(1, streetW - edgeInset * 2)
        let streetOrigin = startBoxWidth + CGFloat(streetIdx) * streetW
        return streetOrigin + edgeInset + (CGFloat(inStreetIdx) / 4.0) * innerSpan
    }

    private func pegX(score: Int, laneWidth w: CGFloat, isBackAtZero: Bool) -> CGFloat {
        if score <= 0 {
            return isBackAtZero ? (compact ? 5.5 : 9) : (compact ? 13.5 : 21)
        }
        return holeX(hole: score, laneWidth: w)
    }

    private func trackDisplayLabel(_ track: CribbagePegTrackWire) -> String {
        track.members
            .map { tableSeats.displayName($0, selfSeatID: selfSeatID) }
            .joined(separator: "/")
    }

    var body: some View {
        VStack(spacing: compact ? 5 : 7) {
            // Geometrically exact street header aligned over the exact 0 / 30 / 60 / 90 / 121 street dividers!
            HStack(spacing: compact ? 6 : 8) {
                Color.clear.frame(width: nameColWidth, height: 14)

                GeometryReader { hdrGeo in
                    let w = hdrGeo.size.width
                    let isShortBoard = boardMax <= 65
                    let skunkMarkVal = isShortBoard ? 30 : 90
                    let marks: [(Int, String, Color, CGFloat)] = {
                        var list: [(Int, String, Color, CGFloat)] = [
                            (0, "START", HousePalette.parchmentChip.opacity(0.90), startBoxWidth),
                        ]
                        if isShortBoard {
                            list.append((15, "15", HousePalette.parchmentChip.opacity(0.92), streetBoundaryX(afterStreet: min(streetCount, 3), laneWidth: w)))
                            list.append((30, compact ? "30 · S" : "30 · Skunk", Color(red: 1.0, green: 122.0 / 255.0, blue: 114.0 / 255.0), streetBoundaryX(afterStreet: min(streetCount, 6), laneWidth: w)))
                            list.append((45, "45", HousePalette.parchmentChip.opacity(0.92), streetBoundaryX(afterStreet: min(streetCount, 9), laneWidth: w)))
                        } else {
                            if boardMax > 45 {
                                list.append((30, "30", HousePalette.parchmentChip.opacity(0.92), streetBoundaryX(afterStreet: min(streetCount, 6), laneWidth: w)))
                            }
                            if boardMax > 75 {
                                list.append((60, "60", HousePalette.parchmentChip.opacity(0.92), streetBoundaryX(afterStreet: min(streetCount, 12), laneWidth: w)))
                            }
                            if boardMax > 105 {
                                list.append((90, compact ? "90 · S" : "90 · Skunk", Color(red: 1.0, green: 122.0 / 255.0, blue: 114.0 / 255.0), streetBoundaryX(afterStreet: min(streetCount, 18), laneWidth: w)))
                            }
                        }
                        list.append((boardMax, "\(boardMax)", HousePalette.parchmentChip, hasGameHole ? gameHoleX(laneWidth: w) : streetBoundaryX(afterStreet: streetCount, laneWidth: w)))
                        return list
                    }()
                    ZStack {
                        ForEach(marks, id: \.0) { val, text, color, rawX in
                            Text(text)
                                .font(.system(size: compact ? 9.5 : 11, weight: val == skunkMarkVal ? .black : .bold).monospacedDigit())
                                .foregroundStyle(color)
                                .fixedSize()
                                .position(x: min(w - 10, max(16, rawX)), y: 7)
                        }
                    }
                }
                .frame(height: 14)

                Color.clear.frame(width: scoreColWidth, height: 14)
            }

            // Walnut peg lanes with resolved display names (never raw seat IDs!)
            VStack(spacing: compact ? 6 : 8) {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                    let pegColor: Color = CribbageGameView.trackPegColor(for: idx)
                    let memberNames = track.members.map { tableSeats.displayName($0, selfSeatID: selfSeatID) }
                    HStack(spacing: compact ? 6 : 8) {
                        playerNameGroupText(
                            memberNames,
                            separator: " / ",
                            preferred: compact ? 12 : 13.5,
                            weight: .bold
                        )
                            .foregroundStyle(HousePalette.parchmentChip)
                            .frame(width: nameColWidth, alignment: .leading)
                            .lineLimit(memberNames.count > 1 ? 2 : 1)

                        GeometryReader { laneGeo in
                            let w = laneGeo.size.width
                            let h = laneGeo.size.height

                            let bx = pegX(score: track.backPeg, laneWidth: w, isBackAtZero: true)
                            let rawFx = pegX(score: track.frontPeg, laneWidth: w, isBackAtZero: false)
                            let fx = (track.frontPeg > 0 && track.frontPeg == track.backPeg)
                                ? min(w - 5, rawFx + (compact ? 6 : 8))
                                : rawFx

                            ZStack(alignment: .leading) {
                                Capsule(style: .circular)
                                    .fill(HousePalette.walnutGroove)
                                    .frame(height: compact ? 12 : 14)
                                    .overlay(
                                        Capsule(style: .circular)
                                            .strokeBorder(Color(red: 226.0 / 255.0, green: 204.0 / 255.0, blue: 170.0 / 255.0).opacity(0.14), lineWidth: 0.7)
                                    )

                                Canvas { ctx, size in
                                    let midY = size.height / 2
                                    let brassHighlight = Color(red: 242.0 / 255.0, green: 232.0 / 255.0, blue: 210.0 / 255.0)
                                    let brassRim = Color(red: 226.0 / 255.0, green: 196.0 / 255.0, blue: 146.0 / 255.0)

                                    let startHoleXs: [CGFloat] = [compact ? 5.5 : 9, compact ? 13.5 : 21]
                                    let startPitR: CGFloat = compact ? 1.15 : 1.5
                                    for sx in startHoleXs {
                                        ctx.fill(
                                            Path(ellipseIn: CGRect(x: sx - startPitR - 0.45, y: midY - startPitR - 0.45, width: (startPitR + 0.45) * 2, height: (startPitR + 0.45) * 2)),
                                            with: .color(brassRim.opacity(0.32))
                                        )
                                        ctx.fill(
                                            Path(ellipseIn: CGRect(x: sx - startPitR, y: midY - startPitR, width: startPitR * 2, height: startPitR * 2)),
                                            with: .color(Color.black.opacity(0.84))
                                        )
                                    }

                                    var startLine = Path()
                                    startLine.move(to: CGPoint(x: startBoxWidth, y: midY - 6.5))
                                    startLine.addLine(to: CGPoint(x: startBoxWidth, y: midY + 6.5))
                                    ctx.stroke(
                                        startLine,
                                        with: .color(brassHighlight.opacity(0.86)),
                                        lineWidth: 1.4
                                    )

                                    let majorStep = boardMax <= 65 ? 15 : 30
                                    for g in 1...streetCount {
                                        let holeVal = g * 5
                                        let x = streetBoundaryX(afterStreet: g, laneWidth: size.width)
                                        let isMajor = holeVal % majorStep == 0
                                        var tick = Path()
                                        let halfH: CGFloat = isMajor ? 6.5 : (compact ? 3.8 : 4.6)
                                        tick.move(to: CGPoint(x: x, y: midY - halfH))
                                        tick.addLine(to: CGPoint(x: x, y: midY + halfH))
                                        ctx.stroke(
                                            tick,
                                            with: .color(
                                                isMajor
                                                    ? brassHighlight.opacity(0.92)
                                                    : brassRim.opacity(0.46)
                                            ),
                                            lineWidth: isMajor ? 1.45 : (compact ? 0.7 : 0.95)
                                        )
                                    }

                                    let streetW = streetsSpanWidth(laneWidth: size.width) / CGFloat(streetCount)
                                    let pitDiameter = min(compact ? 1.12 : 1.95, max(0.95, streetW * 0.115))
                                    let pitR = pitDiameter / 2.0
                                    let rimR = pitR + (compact ? 0.25 : 0.42)

                                    for hole in 1...streetHoleCount {
                                        let x = holeX(hole: hole, laneWidth: size.width)
                                        ctx.fill(
                                            Path(ellipseIn: CGRect(x: x - rimR, y: midY - rimR, width: rimR * 2, height: rimR * 2)),
                                            with: .color(brassRim.opacity(0.32))
                                        )
                                        ctx.fill(
                                            Path(ellipseIn: CGRect(x: x - pitR, y: midY - pitR, width: pitDiameter, height: pitDiameter)),
                                            with: .color(Color.black.opacity(0.86))
                                        )
                                    }

                                    if hasGameHole {
                                        let gx = gameHoleX(laneWidth: size.width)
                                        let gPitR: CGFloat = compact ? 1.35 : 1.9
                                        let gRimR: CGFloat = gPitR + (compact ? 0.65 : 0.85)
                                        ctx.fill(
                                            Path(ellipseIn: CGRect(x: gx - gRimR, y: midY - gRimR, width: gRimR * 2, height: gRimR * 2)),
                                            with: .color(brassHighlight.opacity(0.55))
                                        )
                                        ctx.fill(
                                            Path(ellipseIn: CGRect(x: gx - gPitR, y: midY - gPitR, width: gPitR * 2, height: gPitR * 2)),
                                            with: .color(Color.black.opacity(0.90))
                                        )
                                    }
                                }

                                Circle()
                                    .fill(pegColor.opacity(0.76))
                                    .frame(width: compact ? 8.5 : 10.5, height: compact ? 8.5 : 10.5)
                                    .overlay(Circle().strokeBorder(Color.black.opacity(0.55), lineWidth: 1.1))
                                    .position(x: bx, y: h / 2)

                                Circle()
                                    .fill(pegColor)
                                    .frame(width: compact ? 11 : 13.5, height: compact ? 11 : 13.5)
                                    .overlay(Circle().strokeBorder(Color.black.opacity(0.60), lineWidth: 1.3))
                                    .shadow(color: Color.black.opacity(0.55), radius: 2, y: 1)
                                    .position(x: fx, y: h / 2)
                            }
                        }
                        .frame(height: compact ? 16 : 20)

                        Text("\(track.frontPeg)")
                            .font(.system(size: compact ? 12 : 14, weight: .black).monospacedDigit())
                            .foregroundStyle(HousePalette.parchmentChip)
                            .frame(width: scoreColWidth, alignment: .trailing)
                    }
                }
            }
        }
        .padding(.horizontal, compact ? 8 : 14)
        .padding(.vertical, compact ? 8 : 11)
        .frame(maxWidth: 640)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [HousePalette.walnutLight, HousePalette.walnutDark],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(HousePalette.dealerDiscBorder.opacity(0.32), lineWidth: 1.2)
        )
        .shadow(color: Color.black.opacity(0.38), radius: 6, y: 3)
    }
}
