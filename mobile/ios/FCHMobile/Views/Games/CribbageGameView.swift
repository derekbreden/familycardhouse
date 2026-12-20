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

    @State private var selectedDiscardIDs: Set<UInt32> = []
    @State private var inspectedCardID: UInt32? = nil
    @State private var claimedPoints: Int = 0
    @State private var showScoreSheet = false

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

    private func pegDotColor(for seat: String) -> Color {
        if let idx = state.tracks.firstIndex(where: { $0.members.contains(seat) }) {
            return idx == 0 ? HousePalette.alertCoral : HousePalette.selectedChipBg
        }
        return seat == seatID ? HousePalette.alertCoral : HousePalette.selectedChipBg
    }

    private func scoreForSeat(_ seat: String) -> Int {
        state.tracks.first(where: { $0.members.contains(seat) })?.frontPeg ?? (snapshot.scores[seat] ?? 0)
    }

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            VStack(spacing: 0) {
                floatingStatusBar(profile: profile)

                switch snapshot.phase {
                case "hand_summary", "game_over":
                    summaryPhase(profile: profile)
                default:
                    activeCribbageTable(size: geo.size, profile: profile)
                }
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
        .onChange(of: state.currentShow?.owner) { _, _ in
            claimedPoints = 0
        }
        .sheet(isPresented: $showScoreSheet) {
            CribbagePegHistorySheet(state: state, seatID: seatID)
                .preferredColorScheme(.dark)
        }
    }

    // MARK: - Quiet Floating Top Status Strip (Borderless Hand Label + Peg Log Button — No Triple Score!)

    private func floatingStatusBar(profile: TableLayoutProfile) -> some View {
        HStack(spacing: 8) {
            Text("Hand \(state.handNumber)")
                .font(.system(size: profile.isCompact ? 12 : 13.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(HousePalette.textSecondary)
                .padding(.leading, 2)

            Spacer(minLength: 6)

            TableScorePill(
                text: "Peg Log",
                compact: profile.isCompact,
                action: { showScoreSheet = true }
            )
        }
        .padding(.horizontal, profile.isWide ? 18 : 12)
        .padding(.top, 2)
        .padding(.bottom, 4)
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
                            stat: "\(scoreForSeat(opp)) / \(state.rules.targetScore)",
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
                WalnutCribbageBoardView(
                    tracks: state.tracks,
                    targetScore: state.rules.targetScore,
                    compact: profile.isCompact
                )
                .padding(.horizontal, profile.isWide ? 28 : 12)

                centerCribbagePlayFelt(profile: profile)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Bottom Player Dock: Symmetric 4:3 Self-Chair + Crib right beside your elbow when You deal + Ace-Low Fan
            ParlorPlayerDock(
                profile: profile,
                handedness: prefs.handedness,
                selfName: seatID,
                selfVideoState: presence.selfVideoState(isActiveTurn: isMyTurn),
                selfSeatID: seatID,
                selfStat: "\(scoreForSeat(seatID)) / \(state.rules.targetScore)",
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

    // MARK: - Center Cribbage Felt (Cut, Discard Action, Starter on Stock + Pegging Stream, Show)

    @ViewBuilder
    private func centerCribbagePlayFelt(profile: TableLayoutProfile) -> some View {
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
            peggingFeltRow(profile: profile)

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
    private func peggingFeltRow(profile: TableLayoutProfile) -> some View {
        let cardW: CGFloat = profile.isCompact ? 58 : (profile.isLandscape ? 78 : 70)
        let overlapStep: CGFloat = profile.isCompact ? 26 : 36

        return VStack(spacing: profile.isCompact ? 8 : 10) {
            HStack(alignment: .center, spacing: profile.isCompact ? 12 : 22) {
                stockDeckWithStarter(profile: profile)

                // Owner-offset played cards stream
                ZStack(alignment: .leading) {
                    if state.peggingPile.isEmpty {
                        Text("Lead any card")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(HousePalette.textMuted.opacity(0.75))
                            .frame(minWidth: profile.isCompact ? 110 : 180)
                    } else {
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
                .frame(width: profile.isCompact ? 56 : 70, height: profile.isCompact ? 62 : 76)
                .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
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
        .padding(.horizontal, 12)
    }

    private func cutFanTray(
        title: String,
        subtitle: String,
        actionName: String,
        enabled: Bool,
        profile: TableLayoutProfile
    ) -> some View {
        let slices = profile.isCompact ? 7 : 11
        return VStack(spacing: 10) {
            VStack(spacing: 2) {
                Text(title)
                    .font(.system(size: profile.isCompact ? 16 : 19, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(HousePalette.textSecondary)
            }

            HStack(spacing: profile.isCompact ? -26 : -24) {
                ForEach(0..<slices, id: \.self) { i in
                    let idx = (i + 1) * 4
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
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                WalnutCribbageBoardView(tracks: state.tracks, targetScore: state.rules.targetScore, compact: profile.isCompact)

                // Warm-cream tabletop Cribbage counting slip (actual cards + human-readable breakdown!)
                VStack(spacing: 0) {
                    HStack {
                        Text("HAND \(state.handNumber) SHOW")
                            .font(.system(size: 11, weight: .black, design: .serif))
                            .tracking(1.4)
                            .foregroundStyle(ScorePadPalette.paperTop.opacity(0.95))
                        Spacer()
                        if let starter = state.starter {
                            Text("Cut \(starter.shortLabel)")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(ScorePadPalette.paperTop.opacity(0.88))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(ScorePadPalette.headerBinding)

                    ForEach(Array(state.scoredShows.enumerated()), id: \.offset) { idx, scored in
                        if idx > 0 {
                            Rectangle().fill(ScorePadPalette.horizontalRule).frame(height: 0.85)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(TableSeatFormatting.possessive(scored.owner, selfSeatID: seatID, noun: scored.isCrib ? "Crib" : "Hand"))
                                    .font(.system(size: 16, weight: .bold, design: .serif))
                                    .foregroundStyle(ScorePadPalette.inkPrimary)
                                Spacer()
                                Text("\(scored.awardedPoints)")
                                    .font(.system(size: 21, weight: .black, design: .rounded).monospacedDigit())
                                    .foregroundStyle(ScorePadPalette.inkPrimary)
                            }

                            HStack(spacing: 5) {
                                ForEach(CardHandOrdering.orderCribbageHand(scored.cards)) { item in
                                    PlayingCardView(
                                        card: item.card.toPitchCard(),
                                        prefs: prefs,
                                        size: .table,
                                        explicitWidth: profile.isCompact ? 42 : 48
                                    )
                                }
                                Rectangle()
                                    .fill(ScorePadPalette.verticalRule)
                                    .frame(width: 1, height: 42)
                                    .padding(.horizontal, 3)
                                PlayingCardView(
                                    card: scored.starter.toPitchCard(),
                                    prefs: prefs,
                                    size: .table,
                                    explicitWidth: profile.isCompact ? 42 : 48
                                )
                            }

                            Text(scored.score.breakdown.isEmpty ? "Nineteen (0 points)" : scored.score.breakdown.joined(separator: " · "))
                                .font(.system(size: 12, weight: .medium, design: .serif))
                                .foregroundStyle(ScorePadPalette.inkMuted)
                        }
                        .padding(14)
                    }
                }
                .background(
                    LinearGradient(
                        colors: [ScorePadPalette.paperTop, ScorePadPalette.paperBottom],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(ScorePadPalette.paperEdge, lineWidth: 1.2))
                .shadow(color: Color.black.opacity(0.38), radius: 12, y: 5)

                if state.legal.canNextHand {
                    Button {
                        HouseHaptics.medium()
                        onAction(["action": "next_hand"])
                    } label: {
                        Text("Deal Next Hand")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(IvoryCommitButtonStyle(compact: false))
                }
            }
            .frame(maxWidth: 560)
            .padding(profile.isWide ? 22 : 14)
        }
    }
}

// MARK: - Sculpted 2-Peg Leapfrog Walnut 121-Hole Board (Grouped into 5-Hole Streets!)

struct WalnutCribbageBoardView: View {
    let tracks: [CribbagePegTrackWire]
    let targetScore: Int
    var compact: Bool = false

    private var boardMax: Int { max(61, targetScore) }

    private var nameColWidth: CGFloat { compact ? 58 : 76 }
    private var scoreColWidth: CGFloat { compact ? 28 : 34 }
    private var startBoxWidth: CGFloat { compact ? 24 : 32 }

    /// Exact proportional x-coordinate along a lane of width `w`:
    /// - score 0 rests in the dedicated Start Box (`x < startBoxWidth`)
    /// - score 1..boardMax maps linearly from `startBoxWidth` to `w - 8` so `0` and `2` are visibly distinct!
    private func pegX(score: Int, laneWidth w: CGFloat, isBackAtZero: Bool) -> CGFloat {
        if score <= 0 {
            return isBackAtZero ? (compact ? 6 : 8) : (compact ? 15 : 20)
        }
        let trackStart = startBoxWidth
        let trackW = max(1, w - trackStart - 8)
        let frac = min(1.0, CGFloat(score) / CGFloat(boardMax))
        return trackStart + frac * trackW
    }

    var body: some View {
        VStack(spacing: compact ? 5 : 7) {
            // Geometrically exact street header aligned over the exact 0 / 30 / 60 / 90 / 121 street dividers!
            HStack(spacing: 8) {
                Color.clear.frame(width: nameColWidth, height: 14)

                GeometryReader { hdrGeo in
                    let w = hdrGeo.size.width
                    let trackStart = startBoxWidth
                    let trackW = max(1, w - trackStart - 8)
                    let marks: [(Int, String, Color)] = [
                        (0, "START", HousePalette.parchmentChip.opacity(0.90)),
                        (30, "30", HousePalette.parchmentChip.opacity(0.92)),
                        (60, "60", HousePalette.parchmentChip.opacity(0.92)),
                        (90, compact ? "90 · S" : "90 · Skunk", Color(red: 1.0, green: 122.0 / 255.0, blue: 114.0 / 255.0)),
                        (boardMax, "\(boardMax)", HousePalette.parchmentChip),
                    ]
                    ZStack {
                        ForEach(marks, id: \.0) { val, text, color in
                            let x = trackStart + (CGFloat(val) / CGFloat(boardMax)) * trackW
                            Text(text)
                                .font(.system(size: compact ? 9.5 : 11, weight: val >= 90 ? .black : .bold).monospacedDigit())
                                .foregroundStyle(color)
                                .fixedSize()
                                .position(x: min(w - 10, max(16, x)), y: 7)
                        }
                    }
                }
                .frame(height: 14)

                Color.clear.frame(width: scoreColWidth, height: 14)
            }

            // Walnut peg lanes with Start Box + crisp 5-hole streets + drilled holes + accurate 2-peg positions!
            VStack(spacing: compact ? 6 : 8) {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                    let pegColor: Color = idx == 0 ? HousePalette.alertCoral : HousePalette.selectedChipBg
                    HStack(spacing: 8) {
                        Text(track.members.joined(separator: "/"))
                            .font(.system(size: compact ? 11 : 12.5, weight: .bold))
                            .foregroundStyle(HousePalette.parchmentChip)
                            .frame(width: nameColWidth, alignment: .leading)
                            .lineLimit(1)

                        GeometryReader { laneGeo in
                            let w = laneGeo.size.width
                            let h = laneGeo.size.height
                            let trackStart = startBoxWidth
                            let trackW = max(1, w - trackStart - 8)
                            let streetGroups = max(1, boardMax / 5)

                            let bx = pegX(score: track.backPeg, laneWidth: w, isBackAtZero: true)
                            let rawFx = pegX(score: track.frontPeg, laneWidth: w, isBackAtZero: false)
                            let fx = (track.frontPeg > 0 && track.frontPeg == track.backPeg)
                                ? min(w - 6, rawFx + (compact ? 9 : 11))
                                : rawFx

                            ZStack(alignment: .leading) {
                                // Recessed walnut groove
                                Capsule(style: .circular)
                                    .fill(HousePalette.walnutGroove)
                                    .frame(height: compact ? 11 : 13)

                                // Crisp Start Box divider + 5-hole street brass ticks + highlighted drilled peg holes
                                Canvas { ctx, size in
                                    let midY = size.height / 2
                                    // Start line (Hole 0 -> Hole 1 gate)
                                    var startLine = Path()
                                    startLine.move(to: CGPoint(x: trackStart, y: midY - 6.5))
                                    startLine.addLine(to: CGPoint(x: trackStart, y: midY + 6.5))
                                    ctx.stroke(
                                        startLine,
                                        with: .color(Color(red: 242.0 / 255.0, green: 232.0 / 255.0, blue: 210.0 / 255.0).opacity(0.85)),
                                        lineWidth: 1.5
                                    )

                                    // 5-hole street dividers from 5..120
                                    for g in 1...streetGroups {
                                        let holeVal = g * 5
                                        if holeVal > boardMax { break }
                                        let x = trackStart + (CGFloat(holeVal) / CGFloat(boardMax)) * trackW
                                        let isMajor = holeVal % 30 == 0
                                        var tick = Path()
                                        tick.move(to: CGPoint(x: x, y: midY - (isMajor ? 6.5 : 4.2)))
                                        tick.addLine(to: CGPoint(x: x, y: midY + (isMajor ? 6.5 : 4.2)))
                                        ctx.stroke(
                                            tick,
                                            with: .color(
                                                isMajor
                                                    ? Color(red: 242.0 / 255.0, green: 232.0 / 255.0, blue: 210.0 / 255.0).opacity(0.95)
                                                    : Color(red: 232.0 / 255.0, green: 222.0 / 255.0, blue: 200.0 / 255.0).opacity(0.55)
                                            ),
                                            lineWidth: isMajor ? 1.6 : 1.0
                                        )
                                    }

                                    // Drilled peg holes with subtle warm rim so they read cleanly on walnut
                                    let holeStep = max(1, boardMax / 24)
                                    for hIdx in stride(from: 2, through: boardMax, by: holeStep) {
                                        let x = trackStart + (CGFloat(hIdx) / CGFloat(boardMax)) * trackW
                                        ctx.fill(
                                            Path(ellipseIn: CGRect(x: x - 1.8, y: midY - 1.8, width: 3.6, height: 3.6)),
                                            with: .color(Color(red: 232.0 / 255.0, green: 216.0 / 255.0, blue: 188.0 / 255.0).opacity(0.24))
                                        )
                                        ctx.fill(
                                            Path(ellipseIn: CGRect(x: x - 1.2, y: midY - 1.2, width: 2.4, height: 2.4)),
                                            with: .color(Color.black.opacity(0.78))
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
        .padding(.horizontal, compact ? 10 : 14)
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

private struct CribbagePegHistorySheet: View {
    let state: CribbageSeatState
    let seatID: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let built = MultiRoundPadBuilders.cribbagePegPad(state: state, seatID: seatID)
        TabletopPaperSheet(onDismiss: { dismiss() }) {
            VStack(spacing: 14) {
                WalnutCribbageBoardView(tracks: state.tracks, targetScore: state.rules.targetScore, compact: false)
                PaperScorePadView(
                    title: "Cribbage Peg Tally",
                    subtitle: "Hand \(state.handNumber)",
                    columns: built.columns,
                    rows: built.rows,
                    targetLabel: "to \(state.rules.targetScore)",
                    emptyPrompt: "Pegging and Show points will be recorded here.",
                    compact: false,
                    showSpareLines: state.winnerTeam == nil,
                    marginColumnWidth: 34
                )
            }
        }
    }
}
