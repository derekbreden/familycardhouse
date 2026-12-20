import SwiftUI
import FCHMobileCore

/// Phase 2 Sunday Parlor Arc — Cribbage.
/// Full-bleed radial baize, symmetric 4:3 Opponent & Self chairs wearing the ONE exclusive
/// `#F4B942` Turn Beacon (ZERO competing peg-color rings around video frames!), sculpted
/// 2-peg leapfrog walnut 121-hole board in 5-hole streets, Starter card ON TOP of the Stock Deck,
/// Crib physically beside the Dealer's chair, owner-offset pegging cards (ZERO gold glows!),
/// and strict Ace-Low ascending (`A=1 .. K=13`) Bicycle/Kem Jumbo hand fan.
struct CribbageGameView: View {
    let snapshot: SeatViewSnapshot
    let state: CribbageSeatState
    let seatID: String
    let isSolo: Bool
    let presence: TablePresenceContext
    let prefs: PersonalPrefs
    let onAction: (JSONValue) -> Void

    @Environment(TableMenuExtras.self) private var menuExtras: TableMenuExtras?

    @State private var selectedDiscardIDs: Set<UInt32> = []
    @State private var inspectedCardID: UInt32? = nil
    @State private var claimedPoints: Int = 0
    @State private var showPegLogSheet = false

    private var opponents: [String] {
        state.seats.filter { $0 != seatID }
    }

    private var isMyTurn: Bool {
        snapshot.activeSeats.contains(seatID)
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

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            ZStack {
                if snapshot.finished {
                    summaryPhase(profile: profile)
                } else {
                    switch snapshot.phase {
                    case "hand_summary", "game_over", "finished":
                        summaryPhase(profile: profile)
                    default:
                        activeCribbageTable(size: geo.size, profile: profile)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .peekingPaperOverlay(isPresented: $showPegLogSheet) {
                let built = MultiRoundPadBuilders.cribbagePegPad(state: state, seatID: seatID)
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
        .onChange(of: snapshot.phase) { _, _ in
            selectedDiscardIDs.removeAll()
            inspectedCardID = nil
        }
        .onChange(of: state.handNumber) { _, _ in
            selectedDiscardIDs.removeAll()
            inspectedCardID = nil
        }
        .onChange(of: showResetKey) { _, _ in
            claimedPoints = 0
        }
    }

    // MARK: - Active Full-Bleed Cribbage Parlor Table

    private func activeCribbageTable(size: CGSize, profile: TableLayoutProfile) -> some View {
        let fanBudgetWidth: CGFloat = profile.isCompact
            ? size.width - 10
            : max(200, size.width - 455)
        let dealerIsOpponent = state.dealer != nil && state.dealer != seatID

        return VStack(spacing: 0) {
            // Top Zone: Opponent Chair(s) + Crib tucked beside Dealer when Opponent deals
            HStack(alignment: .center, spacing: profile.isCompact ? 14 : 24) {
                Spacer(minLength: 4)
                ForEach(opponents, id: \.self) { opp in
                    let isActive = snapshot.activeSeats.count == 1 && snapshot.activeSeats.contains(opp)
                    HStack(alignment: .center, spacing: profile.isCompact ? 10 : 16) {
                        TableSeatPod(
                            name: opp,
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
                selfName: seatID,
                selfVideoState: presence.selfVideoState(isActiveTurn: isMyTurn),
                selfSeatID: seatID,
                isDealer: state.dealer == seatID,
                isActiveTurn: isMyTurn,
                turnLabel: myTurnLabel,
                selfCallout: (state.dealer == seatID && state.cribCount == 0) ? .subtle("Your Crib") : nil,
                accentRing: pegDotColor(for: seatID),
                selfCompanion: (state.dealer == seatID && state.cribCount > 0)
                    ? AnyView(cribPileToken(owner: "Your", compact: profile.isCompact))
                    : nil,
                utility: {
                    if snapshot.phase == "pegging", isMyTurn, !state.legal.playableCardIDs.isEmpty {
                        PlayCardButton(hand: state.myHand,
                                       playableIDs: state.legal.playableCardIDs,
                                       selection: $inspectedCardID, onAction: onAction)
                    }
                },
                fan: {
                    if !orderedHand.isEmpty {
                        let isDiscard = snapshot.phase == "discard_to_crib" && state.legal.canDiscard
                        let isPegPlay = snapshot.phase == "pegging" && !state.legal.playableCardIDs.isEmpty
                        HeldCardFan(
                            cards: orderedHand,
                            prefs: prefs,
                            profile: profile,
                            availableWidth: fanBudgetWidth,
                            playableIDs: isDiscard
                                ? Set(state.myHand.map(\.id))
                                : Set(state.legal.playableCardIDs),
                            selectedIDs: isDiscard
                                ? selectedDiscardIDs
                                : (inspectedCardID.map { [$0] } ?? []),
                            dimNonPlayable: isPegPlay,
                            onCardTap: { card in
                                if isDiscard {
                                    toggleCribDiscard(card)
                                } else {
                                    inspectedCardID = (inspectedCardID == card.id) ? nil : card.id
                                }
                            }
                        )
                    } else {
                        EmptyView()
                    }
                }
            )
            .padding(.bottom, profile.isLandscape ? 8 : (profile.isWide ? 14 : 6))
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
        WalnutCribbageBoardView(
            tracks: state.tracks,
            targetScore: state.rules.targetScore,
            compact: compact
        )
        .contentShape(Rectangle())
        .onTapGesture {
            HouseHaptics.light()
            showPegLogSheet = true
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens pegging history")
    }

    // MARK: - Center Cribbage Felt (Cut, Discard Action, Starter on Stock + Pegging Stream, Show)

    @ViewBuilder
    private func centerCribbagePlayFelt(tableWidth: CGFloat, profile: TableLayoutProfile) -> some View {
        switch snapshot.phase {
        case "cut_for_dealer":
            cutFanTray(title: "Cut for Dealer", subtitle: "Low card deals first", actionName: "cut_for_dealer", enabled: state.legal.canCutForDealer, profile: profile)

        case "cut_starter":
            cutFanTray(title: "Cut the Starter Card", subtitle: "Tap anywhere in the deck", actionName: "cut_starter", enabled: state.legal.canCutStarter, profile: profile)

        case "discard_to_crib":
            let needed = max(1, state.legal.requiredDiscards)
            VStack(spacing: 8) {
                stockDeckWithStarter(profile: profile)
                if state.legal.canDiscard {
                    Button {
                        HouseHaptics.medium()
                        let ids = state.myHand.map(\.id).filter { selectedDiscardIDs.contains($0) }
                        onAction(["action": "discard_to_crib", "card_ids": .array(ids.map { .from($0) })])
                        selectedDiscardIDs.removeAll()
                    } label: {
                        let cribOwner = state.dealer == seatID ? "Your Crib" : "\(state.dealer ?? "Dealer")'s Crib"
                        Text("Send \(selectedDiscardIDs.count)/\(needed) to \(cribOwner)")
                    }
                    .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                    .disabled(selectedDiscardIDs.count != needed)
                }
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
    private func stockDeckWithStarter(profile: TableLayoutProfile) -> some View {
        let cardW: CGFloat = profile.isCompact ? 56 : 72
        return VStack(spacing: 4) {
            ZStack {
                CardBackView(style: .burgundy, width: cardW)
                    .offset(x: -3, y: 3)
                CardBackView(style: .burgundy, width: cardW)
                if let starter = state.starter {
                    PlayingCardView(
                        card: starter.toPitchCard(),
                        prefs: prefs,
                        size: .table,
                        explicitWidth: cardW
                    )
                    .offset(x: 4, y: -4)
                }
            }
            Text(state.starter != nil ? "Starter" : "Deck (\(state.deckCount))")
                .font(.system(size: profile.isCompact ? 11 : 12.5, weight: .bold))
                .foregroundStyle(HousePalette.textPrimary.opacity(0.92))

            if let heels = state.hisHeelsEvent {
                let dealerName = TableSeatFormatting.displayName(heels.dealer, selfSeatID: seatID)
                Text("His Heels +\(heels.points) · \(dealerName)")
                    .font(.system(size: profile.isCompact ? 9.5 : 10.5, weight: .bold))
                    .foregroundStyle(HousePalette.selectedChipInk)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(HousePalette.parchmentChip, in: Capsule())
                    .lineLimit(1)
            }
        }
    }

    /// Physical face-down Crib pile placed beside the Dealer's chair.
    private func cribPileToken(owner: String, compact: Bool) -> some View {
        VStack(spacing: 3.5) {
            ZStack {
                ForEach(0..<min(4, max(1, state.cribCount)), id: \.self) { i in
                    CardBackView(style: .midnight, width: compact ? 34 : 44)
                        .rotationEffect(.degrees(Double(i - 1) * 4))
                        .offset(x: CGFloat(i) * 2.5, y: CGFloat(-i) * 1.2)
                }
            }
            Text("Crib (\(state.cribCount))")
                .font(.system(size: compact ? 10.5 : 11.5, weight: .bold))
                .foregroundStyle(HousePalette.textPrimary.opacity(0.92))
        }
    }

    /// Pegging Stream: Stock/Starter on left, owner-offset played cards across center
    /// (opponent cards nudged up, your cards nudged down — ZERO rogue gold glows!),
    /// quiet smoked-baize `COUNT / 31` dial + `Say Go` button when required.
    private func peggingFeltRow(tableWidth: CGFloat, profile: TableLayoutProfile) -> some View {
        let cardW: CGFloat = profile.isCompact ? 58 : (profile.isLandscape ? 78 : 70)
        let baseOverlapStep: CGFloat = profile.isCompact ? 26 : 36
        let hPadding: CGFloat = profile.isCompact ? 10 : 12
        let rowSpacing: CGFloat = profile.isCompact ? 10 : 22
        let stockFootprint: CGFloat = profile.isCompact ? 63 : 79
        let dialWidth: CGFloat = profile.isCompact ? 56 : 70
        let residue = state.peggingPile.isEmpty ? state.lastPeggingSequence : nil
        let visiblePlays: [CribbagePegPlayCardWire] = !state.peggingPile.isEmpty
            ? state.peggingPile
            : (residue?.plays ?? [])
        let availableWidth = max(cardW + 44, tableWidth - (hPadding * 2) - (rowSpacing * 2) - stockFootprint - dialWidth)
        let overlapStep: CGFloat = {
            if profile.isCompact && visiblePlays.count >= 6 {
                let adaptive = (availableWidth - cardW) / CGFloat(max(1, visiblePlays.count - 1))
                return min(baseOverlapStep, max(22, adaptive))
            }
            return baseOverlapStep
        }()

        return VStack(spacing: profile.isCompact ? 8 : 10) {
            HStack(alignment: .center, spacing: rowSpacing) {
                stockDeckWithStarter(profile: profile)

                // Owner-offset played cards stream (holds connected last-sequence residue after 31 / Go until next lead)
                ZStack(alignment: .leading) {
                    if !state.peggingPile.isEmpty {
                        let count = state.peggingPile.count
                        let streamW = cardW + CGFloat(max(0, count - 1)) * overlapStep
                        ZStack(alignment: .leading) {
                            ForEach(Array(state.peggingPile.enumerated()), id: \.element.id) { idx, item in
                                let isMine = item.seat == seatID
                                PlayingCardView(
                                    card: item.card.toPitchCard(),
                                    prefs: prefs,
                                    size: .table,
                                    explicitWidth: cardW,
                                    directionalShadowX: -4
                                )
                                .offset(x: CGFloat(idx) * overlapStep, y: isMine ? 10 : -10)
                                .zIndex(Double(idx))
                            }
                        }
                        .frame(width: streamW, height: cardW * 1.404 + 26, alignment: .leading)
                    } else if let residue, !residue.plays.isEmpty {
                        let count = residue.plays.count
                        let streamW = cardW + CGFloat(max(0, count - 1)) * overlapStep
                        let who = TableSeatFormatting.displayName(residue.winnerSeat, selfSeatID: seatID)
                        let detail = residue.reasons.isEmpty
                            ? "Count \(residue.count)"
                            : residue.reasons.joined(separator: " · ")
                        VStack(spacing: 4) {
                            ZStack(alignment: .leading) {
                                ForEach(Array(residue.plays.enumerated()), id: \.element.id) { idx, item in
                                    let isMine = item.seat == seatID
                                    PlayingCardView(
                                        card: item.card.toPitchCard(),
                                        prefs: prefs,
                                        size: .table,
                                        explicitWidth: cardW,
                                        directionalShadowX: -4
                                    )
                                    .offset(x: CGFloat(idx) * overlapStep, y: isMine ? 10 : -10)
                                    .zIndex(Double(idx))
                                }
                            }
                            .frame(width: streamW, height: cardW * 1.404 + 26, alignment: .leading)
                            .opacity(0.86)

                            Text("\(who) · \(detail)")
                                .font(.system(size: profile.isCompact ? 10.5 : 11.5, weight: .semibold))
                                .foregroundStyle(HousePalette.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    } else {
                        Text("Lead any card")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(HousePalette.textMuted.opacity(0.75))
                            .frame(minWidth: profile.isCompact ? 110 : 180)
                    }
                }

                // Quiet smoked-baize Count Dial (NO gold border or glow!)
                VStack(spacing: 1) {
                    Text("COUNT")
                        .font(.system(size: 9, weight: .heavy))
                        .tracking(0.8)
                        .foregroundStyle(HousePalette.textMuted)
                    Text("\(state.runningCount)")
                        .font(.system(size: profile.isCompact ? 24 : 30, weight: .black, design: .rounded).monospacedDigit())
                        .foregroundStyle(HousePalette.textPrimary)
                    Text("of 31")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(HousePalette.textSecondary)
                }
                .frame(width: dialWidth, height: profile.isCompact ? 62 : 76)
                .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                .layoutPriority(1)
            }

            if state.legal.canGo {
                Button {
                    HouseHaptics.medium()
                    onAction(["action": "go"])
                } label: {
                    Label("Say Go", systemImage: "hand.raised.fill")
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
            }
        }
        .padding(.horizontal, hPadding)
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

        return VStack(spacing: 10) {
            VStack(spacing: 2) {
                Text(title)
                    .font(.system(size: profile.isCompact ? 16 : 19, weight: .bold, design: .serif))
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
                                explicitWidth: profile.isCompact ? 42 : 52
                            )
                            Text(TableSeatFormatting.displayName(cut.seat, selfSeatID: seatID))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(HousePalette.textSecondary)
                        }
                    }
                }
            }

            HStack(spacing: profile.isCompact ? -26 : -24) {
                ForEach(0..<slices, id: \.self) { i in
                    let rawIdx = maxCutIndex == 0
                        ? 0
                        : Int(round(Double(i + 1) * Double(maxCutIndex) / Double(slices + 1)))
                    let idx = min(maxCutIndex, max(0, rawIdx))
                    Button {
                        HouseHaptics.medium()
                        onAction(["action": .string(actionName), "index": .from(idx)])
                    } label: {
                        CardBackView(style: .burgundy, width: profile.isCompact ? 46 : 58)
                    }
                    .buttonStyle(.plain)
                    .disabled(!enabled)
                }
            }
        }
        .padding(profile.isCompact ? 12 : 16)
        .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
    }

    private func showCountingStage(profile: TableLayoutProfile) -> some View {
        let cardW: CGFloat = profile.isCompact ? 56 : 74
        return VStack(spacing: profile.isCompact ? 10 : 14) {
            if let show = state.currentShow {
                let title = TableSeatFormatting.possessive(show.owner, selfSeatID: seatID, noun: show.isCrib ? "Crib" : "Hand")
                Text(title)
                    .font(.system(size: profile.isCompact ? 16 : 19, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)

                // Lay the 4 active show cards + Starter directly on the green baize (like a real Cribbage table!)
                HStack(alignment: .center, spacing: profile.isCompact ? 6 : 10) {
                    if let cards = show.cards, !cards.isEmpty {
                        let ordered = CardHandOrdering.orderCribbageHand(cards)
                        HStack(spacing: profile.isCompact ? 5 : 8) {
                            ForEach(ordered) { item in
                                PlayingCardView(
                                    card: item.card.toPitchCard(),
                                    prefs: prefs,
                                    size: .table,
                                    explicitWidth: cardW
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
                    HStack(spacing: 12) {
                        Stepper("Claim: \(claimedPoints)", value: $claimedPoints, in: 0...29)
                            .labelsHidden()
                        Text("\(claimedPoints) pts")
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(HousePalette.textPrimary)
                        Button("Claim") {
                            HouseHaptics.medium()
                            onAction(["action": "claim_count", "points": .from(claimedPoints)])
                        }
                        .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                    }
                } else if state.legal.canAcceptCount || state.legal.canMuggins {
                    HStack(spacing: 10) {
                        if state.legal.canAcceptCount {
                            Button("Accept \(show.claimedPoints ?? 0)") {
                                HouseHaptics.medium()
                                onAction(["action": "accept_count"])
                            }
                            .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                        }
                        if state.legal.canMuggins {
                            Button("Muggins!") {
                                HouseHaptics.warning()
                                onAction(["action": "muggins"])
                            }
                            .buttonStyle(FeltRaisedButtonStyle())
                        }
                    }
                } else if state.legal.canAdvanceShow {
                    Button("Count \(title)") {
                        HouseHaptics.medium()
                        onAction(["action": "advance_show"])
                    }
                    .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                }
            } else if state.legal.canAdvanceShow {
                Button("Count Hands") {
                    HouseHaptics.medium()
                    onAction(["action": "advance_show"])
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
            }

            if !state.scoredShows.isEmpty {
                HStack(spacing: 10) {
                    ForEach(Array(state.scoredShows.enumerated()), id: \.offset) { _, scored in
                        let lbl = TableSeatFormatting.possessive(scored.owner, selfSeatID: seatID, noun: scored.isCrib ? "Crib" : "Hand")
                        Text("\(lbl): \(scored.awardedPoints)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(ScorePadPalette.inkPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(ScorePadPalette.paperTop.opacity(0.92), in: Capsule())
                    }
                }
            }
        }
        .padding(.horizontal, 12)
    }

    private func toggleCribDiscard(_ card: WireCard) {
        let needed = max(1, state.legal.requiredDiscards)
        if selectedDiscardIDs.contains(card.id) {
            selectedDiscardIDs.remove(card.id)
        } else if selectedDiscardIDs.count < needed {
            selectedDiscardIDs.insert(card.id)
        } else {
            HouseHaptics.warning()
        }
    }

    private func summaryPhase(profile: TableLayoutProfile) -> some View {
        let cardW: CGFloat = profile.isCompact ? 46 : (profile.isLandscape ? 50 : 56)
        return VStack(spacing: 0) {
            if profile.isWide {
                HStack(spacing: 28) {
                    ForEach(opponents, id: \.self) { opp in
                        TableSeatPod(
                            name: opp,
                            videoState: presence.videoState(for: opp, isActiveTurn: false),
                            seatID: opp,
                            isSelf: false,
                            isDealer: state.dealer == opp,
                            accentRing: pegDotColor(for: opp),
                            compact: profile.isLandscape
                        )
                    }
                }
                .padding(.top, 2)
                .padding(.bottom, 4)
            }

            ScrollView(showsIndicators: false) {
                VStack(spacing: profile.isCompact ? 12 : (profile.isLandscape ? 10 : 14)) {
                    if snapshot.finished || state.winnerTeam != nil {
                        let winTrack = state.tracks.first(where: { $0.teamID == state.winnerTeam })
                        let winnerNames: String = {
                            guard let members = winTrack?.members, !members.isEmpty else {
                                return state.winnerTeam ?? "Game Over"
                            }
                            return members
                                .map { TableSeatFormatting.displayName($0, selfSeatID: seatID) }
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

                    // Bare-felt Cribbage hand show — cards rest directly on the green baize (no paper box or rules!)
                    VStack(alignment: .leading, spacing: profile.isCompact ? 12 : (profile.isLandscape ? 10 : 15)) {
                        ForEach(Array(state.scoredShows.enumerated()), id: \.offset) { _, scored in
                            let ownerLabel = TableSeatFormatting.possessive(
                                scored.owner,
                                selfSeatID: seatID,
                                noun: scored.isCrib ? "Crib" : "Hand"
                            )
                            let pointsText = scored.awardedPoints > 0 ? "+\(scored.awardedPoints)" : "0"

                            VStack(alignment: .leading, spacing: profile.isCompact ? 6 : 6) {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(ownerLabel)
                                        .font(.system(size: profile.isCompact ? 15 : 16.5, weight: .bold, design: .serif))
                                        .foregroundStyle(HousePalette.textPrimary)
                                    Text("·")
                                        .font(.system(size: profile.isCompact ? 14.5 : 16, weight: .bold))
                                        .foregroundStyle(HousePalette.textMuted)
                                    Text(pointsText)
                                        .font(.system(size: profile.isCompact ? 15.5 : 17.5, weight: .black, design: .rounded).monospacedDigit())
                                        .foregroundStyle(scored.awardedPoints > 0 ? HousePalette.parchmentChip : HousePalette.textSecondary)
                                    Spacer(minLength: 0)
                                }

                                HStack(alignment: .center, spacing: profile.isCompact ? 5 : 7) {
                                    ForEach(CardHandOrdering.orderCribbageHand(scored.cards)) { item in
                                        PlayingCardView(
                                            card: item.card.toPitchCard(),
                                            prefs: prefs,
                                            size: .table,
                                            explicitWidth: cardW
                                        )
                                    }
                                    Rectangle()
                                        .fill(HousePalette.hairlineStrong)
                                        .frame(width: 1, height: cardW * 1.05)
                                        .padding(.horizontal, profile.isCompact ? 2 : 4)
                                    PlayingCardView(
                                        card: scored.starter.toPitchCard(),
                                        prefs: prefs,
                                        size: .table,
                                        explicitWidth: cardW
                                    )
                                }

                                Text(scored.score.breakdown.isEmpty ? "Nineteen (0 points)" : scored.score.breakdown.joined(separator: " · "))
                                    .font(.system(size: profile.isCompact ? 11.5 : 12.5, weight: .medium))
                                    .foregroundStyle(HousePalette.textSecondary)
                            }
                        }
                    }
                    .padding(.horizontal, 4)

                    if state.legal.canNextHand && !snapshot.finished {
                        Button {
                            HouseHaptics.medium()
                            onAction(["action": "next_hand"])
                        } label: {
                            Text("Deal Next Hand")
                                .frame(maxWidth: profile.isCompact ? .infinity : 260)
                        }
                        .buttonStyle(IvoryCommitButtonStyle(compact: false))
                    } else if snapshot.finished || state.winnerTeam != nil {
                        if let restart = menuExtras?.onStartNewGame {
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
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, profile.isWide ? 22 : 12)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity)
            }

            if profile.isWide {
                HStack {
                    TableSeatPod(
                        name: TableSeatFormatting.displayName(seatID, selfSeatID: seatID),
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

// MARK: - Sculpted 2-Peg Leapfrog Walnut 121-Hole Board (Grouped into 5-Hole Streets!)

struct WalnutCribbageBoardView: View {
    let tracks: [CribbagePegTrackWire]
    let targetScore: Int
    var compact: Bool = false

    private var boardMax: Int { max(61, targetScore) }
    private var hasGameHole: Bool { boardMax % 5 == 1 }
    private var streetHoleCount: Int { hasGameHole ? (boardMax - 1) : boardMax }
    private var streetCount: Int { max(1, streetHoleCount / 5) }

    private var nameColWidth: CGFloat { compact ? 50 : 76 }
    private var scoreColWidth: CGFloat { compact ? 24 : 34 }
    private var startBoxWidth: CGFloat { compact ? 20 : 32 }
    private var gameHoleZone: CGFloat { hasGameHole ? (compact ? 6.5 : 11.0) : 0 }
    private var laneTrailingInset: CGFloat { compact ? 5 : 8 }

    private func streetsSpanWidth(laneWidth w: CGFloat) -> CGFloat {
        max(1, w - startBoxWidth - laneTrailingInset - gameHoleZone)
    }

    /// Exact x-coordinate of the divider line after street `streetIdx` (1-based: 1 = hole 5, 6 = hole 30, 24 = hole 120).
    private func streetBoundaryX(afterStreet streetIdx: Int, laneWidth w: CGFloat) -> CGFloat {
        let totalW = streetsSpanWidth(laneWidth: w)
        return startBoxWidth + (CGFloat(streetIdx) / CGFloat(streetCount)) * totalW
    }

    /// Exact x-coordinate of the winning game hole (`121` or `61`) past the final 5-hole street.
    private func gameHoleX(laneWidth w: CGFloat) -> CGFloat {
        startBoxWidth + streetsSpanWidth(laneWidth: w) + gameHoleZone * 0.62
    }

    /// Exact x-coordinate for hole `hole` (`1...boardMax`) inside its 5-hole street group.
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

    /// Exact x-coordinate along a lane of width `w`:
    /// - score 0 rests in the dedicated Start Box (`x < startBoxWidth`)
    /// - score 1..boardMax lands dead-center on its genuine drilled hole inside its 5-hole street!
    private func pegX(score: Int, laneWidth w: CGFloat, isBackAtZero: Bool) -> CGFloat {
        if score <= 0 {
            return isBackAtZero ? (compact ? 5.5 : 9) : (compact ? 13.5 : 21)
        }
        return holeX(hole: score, laneWidth: w)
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

            // Walnut peg lanes with Start Box + 5-hole streets + 2-peg positions (distinct peg color per track!)
            VStack(spacing: compact ? 6 : 8) {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                    let pegColor: Color = CribbageGameView.trackPegColor(for: idx)
                    HStack(spacing: compact ? 6 : 8) {
                        Text(track.members.joined(separator: "/"))
                            .font(.system(size: compact ? 11 : 12.5, weight: .bold))
                            .foregroundStyle(HousePalette.parchmentChip)
                            .frame(width: nameColWidth, alignment: .leading)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)

                        GeometryReader { laneGeo in
                            let w = laneGeo.size.width
                            let h = laneGeo.size.height

                            let bx = pegX(score: track.backPeg, laneWidth: w, isBackAtZero: true)
                            let rawFx = pegX(score: track.frontPeg, laneWidth: w, isBackAtZero: false)
                            let fx = (track.frontPeg > 0 && track.frontPeg == track.backPeg)
                                ? min(w - 5, rawFx + (compact ? 6 : 8))
                                : rawFx

                            ZStack(alignment: .leading) {
                                // Recessed walnut groove
                                Capsule(style: .circular)
                                    .fill(HousePalette.walnutGroove)
                                    .frame(height: compact ? 12 : 14)
                                    .overlay(
                                        Capsule(style: .circular)
                                            .strokeBorder(Color(red: 226.0 / 255.0, green: 204.0 / 255.0, blue: 170.0 / 255.0).opacity(0.14), lineWidth: 0.7)
                                    )

                                // Crisp Start Box + 5-hole street brass ticks + 120 genuine 5-hole street pinholes + 121 game hole
                                Canvas { ctx, size in
                                    let midY = size.height / 2
                                    let brassHighlight = Color(red: 242.0 / 255.0, green: 232.0 / 255.0, blue: 210.0 / 255.0)
                                    let brassRim = Color(red: 226.0 / 255.0, green: 196.0 / 255.0, blue: 146.0 / 255.0)

                                    // 2 recessed start-box pinholes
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

                                    // Start gate line (Hole 0 -> Hole 1)
                                    var startLine = Path()
                                    startLine.move(to: CGPoint(x: startBoxWidth, y: midY - 6.5))
                                    startLine.addLine(to: CGPoint(x: startBoxWidth, y: midY + 6.5))
                                    ctx.stroke(
                                        startLine,
                                        with: .color(brassHighlight.opacity(0.86)),
                                        lineWidth: 1.4
                                    )

                                    // 5-hole street dividers at 5, 10, ..., 120 (major ticks at 15s on 61-hole board, 30s on 121-hole)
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

                                    // Genuine 5-hole street groups (5 recessed pinholes per street with clear street gaps!)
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

                                    // Dedicated brass-rimmed 121st (or 61st) Game Hole at the end of the track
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

                                // Trailing Back Peg
                                Circle()
                                    .fill(pegColor.opacity(0.76))
                                    .frame(width: compact ? 8.5 : 10.5, height: compact ? 8.5 : 10.5)
                                    .overlay(Circle().strokeBorder(Color.black.opacity(0.55), lineWidth: 1.1))
                                    .position(x: bx, y: h / 2)

                                // Leading Front Peg (distinct position for 0 vs 2!)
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
