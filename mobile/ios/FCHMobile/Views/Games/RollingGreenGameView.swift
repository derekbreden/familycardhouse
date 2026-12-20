import SwiftUI
import FCHMobileCore

/// Phase 2 Sunday Parlor Arc — Rolling Green Shuffle.
/// Full-bleed radial parlor baize, softly lit communal wash pool (no hard box border!),
/// symmetric 4:3 Opponent & Self chairs wearing the ONE exclusive `#F4B942` Turn Beacon,
/// Bicycle/Kem Jumbo-Index central hand fan, and ceramic-ivory `Suit | Rank` sort toggle.
struct RollingGreenGameView: View {
    let snapshot: SeatViewSnapshot
    let state: RollingGreenSeatState
    let seatID: String
    let isSolo: Bool
    let presence: TablePresenceContext
    let prefs: PersonalPrefs
    let onAction: (JSONValue) -> Void

    @Environment(TableMenuExtras.self) private var menuExtras: TableMenuExtras?

    @State private var handSort: RollingGreenHandSort = .bySuit
    @State private var selectedCardIDs: Set<UInt32> = []
    @State private var showScoreSheet = false
    @State private var showEndRoundConfirm = false
    @State private var lastDragNormalized: CGPoint? = nil

    private var opponents: [RollingGreenPlayerWire] {
        state.players.filter { $0.seatID != seatID }
    }

    private var myPlayer: RollingGreenPlayerWire? {
        state.players.first(where: { $0.seatID == seatID })
    }

    /// In simultaneous open play (`!turnBasedPlay`), NEVER light all 4 chairs with `#F4B942`!
    private var usesTurnBeacon: Bool {
        snapshot.phase != "wash" && state.rules.turnBasedPlay
    }

    private var isMyTurn: Bool {
        usesTurnBeacon && snapshot.activeSeats.contains(seatID)
    }

    private var orderedHand: [OrderedHandCard] {
        CardHandOrdering.orderRollingGreenHand(state.yourHand, mode: handSort)
    }

    private var activeTurnLabel: String {
        snapshot.phase == "wash" ? "" : "PLAYING"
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
                case "wash":
                    washPhase(size: geo.size, profile: profile)
                default:
                    playPhase(size: geo.size, profile: profile)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                if showPeekingScore {
                    PeekingScoreSheetEdge(
                        preview: MultiRoundPadBuilders.rollingGreenPeek(state: state, scores: snapshot.scores, seatID: seatID),
                        compact: profile.isCompact
                    ) {
                        showScoreSheet = true
                    }
                    .padding(.top, profile.isCompact ? 4 : 8)
                }
            }
            .peekingPaperOverlay(isPresented: $showScoreSheet) {
                let built = MultiRoundPadBuilders.rollingGreenPad(state: state, seatID: seatID, isFinished: snapshot.finished)
                PaperScorePadView(
                    title: "Rolling Green Score Pad",
                    subtitle: "Round \(state.round)",
                    columns: built.columns,
                    rows: built.rows,
                    targetLabel: state.rules.targetScore.map { "to \($0)" },
                    emptyPrompt: "Scores will be tallied here after Round 1.",
                    compact: profile.isCompact,
                    showSpareLines: !snapshot.finished,
                    marginColumnWidth: 34
                )
            }
        }
        .onAppear {
            syncMenuExtras()
        }
        .onDisappear {
            menuExtras?.items.removeAll { $0.id == "rg_end_round" }
        }
        .onChange(of: snapshot.phase) { _, newPhase in
            selectedCardIDs.removeAll()
            if newPhase == "round_summary" || newPhase == "game_over" {
                showScoreSheet = false
            }
            syncMenuExtras()
        }
        .onChange(of: state.legal.endRound) { _, _ in
            syncMenuExtras()
        }
        .onChange(of: state.yourHand.map(\.id)) { _, ids in
            selectedCardIDs.formIntersection(ids)
            showEndRoundConfirm = false
        }
        .confirmationDialog("End This Round?", isPresented: $showEndRoundConfirm, titleVisibility: .visible) {
            Button("Score & End Round", role: .destructive) {
                onAction(["action": "end_round"])
            }
            Button("Keep Playing", role: .cancel) {}
        } message: {
            Text("Scores everyone's melds and remaining hand cards, then washes for the next round.")
        }
    }

    private func syncMenuExtras() {
        guard let menuExtras else { return }
        if snapshot.phase == "play" && state.legal.endRound {
            menuExtras.items = [
                TableMenuExtraItem(
                    id: "rg_end_round",
                    icon: "flag.checkered",
                    title: "End Round & Score",
                    subtitle: "Tally melds and remaining hands, then wash",
                    isDestructive: true,
                    action: { showEndRoundConfirm = true }
                )
            ]
        } else {
            menuExtras.items.removeAll { $0.id == "rg_end_round" }
        }
    }

    // MARK: - Wash Phase (Softly Lit Full-Bleed Communal Wash Pool!)

    private func washPhase(size: CGSize, profile: TableLayoutProfile) -> some View {
        let poolDiameter = min(
            size.width - (profile.isCompact ? 32 : 120),
            size.height * (profile.isCompact ? 0.48 : (profile.isLandscape ? 0.44 : 0.52))
        )
        let washRatio = state.washEnergyTarget > 0 ? min(1.0, Double(state.washEnergy) / Double(state.washEnergyTarget)) : 1.0

        return VStack(spacing: profile.isCompact ? 8 : 12) {
            opponentStrip(profile: profile, showTurnBeacon: false)

            Spacer(minLength: 4)

            // Softly lit communal wash pool directly on the continuous baize (ZERO hard rectangle border!)
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                HousePalette.baizeGlow.opacity(0.45),
                                HousePalette.baizeCenter.opacity(0.18),
                                Color.clear,
                            ],
                            center: .center,
                            startRadius: 10,
                            endRadius: poolDiameter * 0.52
                        )
                    )
                    .frame(width: poolDiameter, height: poolDiameter)

                Canvas { ctx, cSize in
                    let center = CGPoint(x: cSize.width / 2, y: cSize.height / 2)
                    let radius = min(cSize.width, cSize.height) * 0.44
                    let cardW: CGFloat = profile.isCompact ? 26 : 36
                    let cardH: CGFloat = cardW * 1.404
                    let styles: [DeckBackStyle] = [.burgundy, .midnight, .pine, .ochre]

                    for (idx, item) in state.circle.prefix(120).enumerated() {
                        let px = center.x + CGFloat(item.x / max(0.01, state.arenaRadius)) * radius
                        let py = center.y + CGFloat(item.y / max(0.01, state.arenaRadius)) * radius
                        let rect = CGRect(x: -cardW / 2, y: -cardH / 2, width: cardW, height: cardH)
                        let backColor = HousePalette.deckBackColor(for: styles[idx % styles.count])

                        ctx.drawLayer { layer in
                            layer.translateBy(x: px, y: py)
                            layer.rotate(by: .radians(item.angle))
                            let outer = Path(roundedRect: rect, cornerRadius: 3.5)
                            layer.fill(outer, with: .color(HousePalette.cardIvory))
                            let inner = Path(roundedRect: rect.insetBy(dx: 1.8, dy: 1.8), cornerRadius: 2.2)
                            layer.fill(inner, with: .color(backColor))
                        }
                    }
                }
                .frame(width: poolDiameter, height: poolDiameter)
                .contentShape(Circle())
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { value in
                            guard state.legal.pushWash else { return }
                            let nx = Double((value.location.x / max(1, poolDiameter)) * 2.0 - 1.0)
                            let ny = Double((value.location.y / max(1, poolDiameter)) * 2.0 - 1.0)
                            if let prev = lastDragNormalized {
                                let dx = nx - prev.x
                                let dy = ny - prev.y
                                if hypot(dx, dy) >= 0.08 {
                                    lastDragNormalized = CGPoint(x: nx, y: ny)
                                    onAction([
                                        "action": "push_wash",
                                        "x": .double(nx),
                                        "y": .double(ny),
                                        "dx": .double(dx),
                                        "dy": .double(dy),
                                    ])
                                }
                            } else {
                                lastDragNormalized = CGPoint(x: nx, y: ny)
                            }
                        }
                        .onEnded { _ in
                            lastDragNormalized = nil
                        }
                )
            }

            // Wash Controls
            HStack(spacing: 10) {
                if state.legal.quickWash {
                    Button {
                        HouseHaptics.medium()
                        onAction(["action": "quick_wash"])
                    } label: {
                        Label("Swirl Wash", systemImage: "tornado")
                    }
                    .buttonStyle(FeltRaisedButtonStyle())
                }

                if state.legal.startDeal {
                    Button {
                        HouseHaptics.medium()
                        onAction(["action": "start_deal"])
                    } label: {
                        Label(washRatio >= 1.0 ? "Deal Hands" : "Deal Now", systemImage: "rectangle.stack.fill")
                    }
                    .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                }
            }

            Spacer(minLength: 4)

            ParlorPlayerDock(
                profile: profile,
                handedness: prefs.handedness,
                selfName: seatID,
                selfVideoState: presence.selfVideoState(isActiveTurn: false),
                selfSeatID: seatID,
                selfStat: "\(myPlayer?.score ?? 0) pts",
                isActiveTurn: false,
                utility: { EmptyView() },
                fan: { EmptyView() }
            )
            .padding(.bottom, profile.isLandscape ? 16 : 18)
        }
    }

    // MARK: - Play Phase (Circle Draw + Center Pile + Melds + Jumbo Hand Fan with `Suit | Rank` Toggle)

    private func playPhase(size: CGSize, profile: TableLayoutProfile) -> some View {
        let fanBudgetWidth: CGFloat = profile.isCompact
            ? size.width - 10
            : max(200, size.width - 380)
        let pileCardW: CGFloat = profile.isCompact ? 56 : 72
        let pileCardH: CGFloat = pileCardW * 1.404
        let pileCornerR: CGFloat = max(5, pileCardW * 0.096)
        let canDrawCircle = state.legal.drawFromCircle

        return VStack(spacing: 0) {
            opponentStrip(profile: profile, showTurnBeacon: usesTurnBeacon)
                .padding(.top, 2)

            // Center Baize Stage: Circle Draw Pile | Center Play Stack | Discard Pile + Melds
            VStack(spacing: profile.isCompact ? 8 : 12) {
                HStack(alignment: .center, spacing: profile.isCompact ? 14 : 28) {
                    // Draw from Circle (tactile ivory rim lift when drawable — no redundant Draw Card button!)
                    Button {
                        guard canDrawCircle else { return }
                        HouseHaptics.medium()
                        onAction(["action": "draw_from_circle"])
                    } label: {
                        VStack(spacing: 4) {
                            ZStack {
                                CardBackView(style: .pine, width: pileCardW)
                                    .offset(x: -3, y: 2)
                                    .rotationEffect(.degrees(-4))
                                CardBackView(style: .burgundy, width: pileCardW)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: max(4, pileCardW * 0.12), style: .continuous)
                                            .strokeBorder(
                                                canDrawCircle ? HousePalette.selectedChipBg.opacity(0.92) : Color.clear,
                                                lineWidth: 2
                                            )
                                    )
                                    .shadow(
                                        color: canDrawCircle ? HousePalette.selectedChipBg.opacity(0.28) : .clear,
                                        radius: 6,
                                        y: -1
                                    )
                                    .offset(x: 2, y: canDrawCircle ? -4 : -1)
                            }
                            Text("Circle (\(state.circleCount))")
                                .font(.system(size: 10, weight: canDrawCircle ? .bold : .semibold).monospacedDigit())
                                .foregroundStyle(canDrawCircle ? HousePalette.textPrimary : HousePalette.textSecondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(!canDrawCircle)
                    .accessibilityLabel("Draw from Circle, \(state.circleCount) cards remaining")

                    // Center Shared Play Stack (explicit ascending zIndex + directional shadow + readable stagger!)
                    VStack(spacing: 4) {
                        ZStack {
                            if state.centerCards.isEmpty {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(HousePalette.chromeHairline, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                                    .frame(width: pileCardW, height: pileCardH)
                            } else {
                                let visibleCenter = Array(state.centerCards.suffix(3))
                                let centerStepX: CGFloat = profile.isCompact ? 16 : 22
                                let centerW = pileCardW + CGFloat(max(0, visibleCenter.count - 1)) * centerStepX
                                ZStack(alignment: .leading) {
                                    ForEach(Array(visibleCenter.enumerated()), id: \.element.id) { idx, item in
                                        PlayingCardView(
                                            card: item.card.toPitchCard(),
                                            prefs: prefs,
                                            size: .table,
                                            explicitWidth: pileCardW,
                                            directionalShadowX: -4
                                        )
                                        .offset(x: CGFloat(idx) * centerStepX, y: CGFloat(-idx) * 2)
                                        .zIndex(Double(idx))
                                    }
                                }
                                .frame(width: centerW, height: pileCardH + 4, alignment: .leading)
                            }
                        }
                        if state.legal.claimCenter {
                            Button("Claim (\(state.centerCards.count))") {
                                HouseHaptics.medium()
                                onAction(["action": "claim_center"])
                            }
                            .buttonStyle(IvoryCommitButtonStyle(compact: true))
                        } else {
                            Text(state.centerCards.isEmpty ? "Center" : "Center (\(state.centerCards.count))")
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .foregroundStyle(HousePalette.textSecondary)
                        }
                    }

                    // Discard Pile (subtle 1-card edge peek underneath when count > 1; single quiet "Discard" when empty!)
                    Button {
                        guard state.legal.drawFromDiscard else { return }
                        HouseHaptics.medium()
                        onAction(["action": "draw_from_discard"])
                    } label: {
                        VStack(spacing: 4) {
                            if let top = state.discardTop {
                                ZStack {
                                    if state.discardCount > 1 {
                                        RoundedRectangle(cornerRadius: pileCornerR, style: .continuous)
                                            .fill(
                                                LinearGradient(
                                                    colors: [HousePalette.cardIvory, HousePalette.cardIvoryBottom],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                )
                                            )
                                            .overlay(
                                                RoundedRectangle(cornerRadius: pileCornerR, style: .continuous)
                                                    .strokeBorder(
                                                        Color(red: 28.0 / 255.0, green: 34.0 / 255.0, blue: 30.0 / 255.0).opacity(0.24),
                                                        lineWidth: 0.85
                                                    )
                                            )
                                            .frame(width: pileCardW, height: pileCardH)
                                            .shadow(color: Color.black.opacity(0.32), radius: 3, y: 2)
                                            .offset(x: -4, y: 3)
                                            .rotationEffect(.degrees(-2.5))
                                    }
                                    PlayingCardView(
                                        card: top.toPitchCard(),
                                        prefs: prefs,
                                        size: .table,
                                        explicitWidth: pileCardW,
                                        directionalShadowX: state.discardCount > 1 ? -4 : 0
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: pileCornerR, style: .continuous)
                                            .strokeBorder(
                                                state.legal.drawFromDiscard ? HousePalette.selectedChipBg.opacity(0.92) : Color.clear,
                                                lineWidth: 2
                                            )
                                    )
                                }
                            } else {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(HousePalette.chromeHairline, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                                    .frame(width: pileCardW, height: pileCardH)
                            }
                            Text(
                                state.legal.drawFromDiscard
                                    ? "Draw discard"
                                    : (state.discardCount == 0 ? "Discard" : "Discard (\(state.discardCount))")
                            )
                            .font(.system(size: 10, weight: state.legal.drawFromDiscard ? .bold : .semibold).monospacedDigit())
                            .foregroundStyle(state.legal.drawFromDiscard ? HousePalette.textPrimary : HousePalette.textSecondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(!state.legal.drawFromDiscard)
                }

                // Active Melds Strip (resting directly on the green baize — ZERO dark bordered box!)
                if !state.melds.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            Spacer(minLength: 0)
                            ForEach(state.melds) { meld in
                                Button {
                                    guard state.legal.playMeld, !selectedCardIDs.isEmpty else { return }
                                    let ids = state.yourHand.map(\.id).filter { selectedCardIDs.contains($0) }
                                    onAction([
                                        "action": "play_meld",
                                        "card_ids": .array(ids.map { .from($0) }),
                                        "target_meld_id": .from(meld.id),
                                        "shared": .bool(meld.shared),
                                    ])
                                    selectedCardIDs.removeAll()
                                } label: {
                                    HStack(spacing: profile.isCompact ? -18 : -22) {
                                        ForEach(Array(meld.cards.enumerated()), id: \.element.id) { cIdx, c in
                                            PlayingCardView(
                                                card: c.toPitchCard(),
                                                prefs: prefs,
                                                size: .mini,
                                                explicitWidth: profile.isCompact ? 42 : 50,
                                                directionalShadowX: -3
                                            )
                                            .zIndex(Double(cIdx))
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(minWidth: profile.isWide ? 480 : 300)
                        .padding(.horizontal, 16)
                    }
                }

                // Compact Action Strip for Selected Cards
                playActionButtons(profile: profile)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Bottom Player Dock: Symmetric 4:3 Self-Chair + Jumbo Fan + `Suit | Rank` Ceramic-Ivory Toggle
            ParlorPlayerDock(
                profile: profile,
                handedness: prefs.handedness,
                selfName: seatID,
                selfVideoState: presence.selfVideoState(isActiveTurn: isMyTurn),
                selfSeatID: seatID,
                selfStat: "\(myPlayer?.score ?? 0) pts",
                isActiveTurn: isMyTurn,
                turnLabel: "YOUR TURN",
                utility: {
                    suitRankToggle(compact: profile.isCompact)
                },
                fan: {
                    HeldCardFan(
                        cards: orderedHand,
                        prefs: prefs,
                        profile: profile,
                        availableWidth: fanBudgetWidth,
                        playableIDs: Set(state.yourHand.map(\.id)),
                        selectedIDs: selectedCardIDs,
                        onCardTap: { card in
                            if selectedCardIDs.contains(card.id) {
                                selectedCardIDs.remove(card.id)
                            } else {
                                selectedCardIDs.insert(card.id)
                            }
                        }
                    )
                }
            )
            .padding(.bottom, profile.isLandscape ? 8 : (profile.isWide ? 14 : 6))
        }
    }

    /// Ceramic-ivory `Suit | Rank` toggle pill right beside your Rolling Green hand fan!
    private func suitRankToggle(compact: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(RollingGreenHandSort.allCases, id: \.self) { mode in
                let active = handSort == mode
                Button {
                    HouseHaptics.selection()
                    handSort = mode
                } label: {
                    Text(mode.label)
                        .font(.system(size: compact ? 10.5 : 11.5, weight: .bold))
                        .foregroundStyle(active ? HousePalette.selectedChipInk : HousePalette.textSecondary)
                        .padding(.horizontal, compact ? 8 : 10)
                        .frame(height: compact ? 24 : 28)
                        .background(
                            active ? HousePalette.selectedChipBg : Color.clear,
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2.5)
        .background(HousePalette.chromeBg, in: Capsule())
        .overlay(Capsule().strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
    }

    @ViewBuilder
    private func playActionButtons(profile: TableLayoutProfile) -> some View {
        let count = selectedCardIDs.count
        let selected = state.yourHand.first { selectedCardIDs.contains($0.id) }
        HStack(spacing: 8) {
            if state.legal.playToCenter && count == 1, let selected {
                Button("Center \(selected.buttonLabel)") {
                    HouseHaptics.medium()
                    onAction(["action": "play_to_center", "card_id": .from(selected.id)])
                    selectedCardIDs.removeAll()
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
            }

            if state.legal.playMeld && count >= 3 {
                Button("Lay Meld (\(count))") {
                    HouseHaptics.medium()
                    let ids = state.yourHand.map(\.id).filter { selectedCardIDs.contains($0) }
                    onAction([
                        "action": "play_meld",
                        "card_ids": .array(ids.map { .from($0) }),
                        "shared": false,
                    ])
                    selectedCardIDs.removeAll()
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
            }

            if state.legal.discard && count == 1, let selected {
                Button("Discard \(selected.buttonLabel)") {
                    HouseHaptics.medium()
                    onAction(["action": "discard", "card_id": .from(selected.id)])
                    selectedCardIDs.removeAll()
                }
                .buttonStyle(FeltRaisedButtonStyle())
            }
        }
    }

    private func opponentStrip(profile: TableLayoutProfile, showTurnBeacon: Bool) -> some View {
        HStack(spacing: profile.isCompact ? 14 : 36) {
            Spacer(minLength: 4)
            ForEach(opponents) { opp in
                let active = showTurnBeacon && snapshot.activeSeats.contains(opp.seatID)
                TableSeatPod(
                    name: opp.seatID,
                    videoState: presence.videoState(for: opp.seatID, isActiveTurn: active),
                    seatID: opp.seatID,
                    isSelf: false,
                    stat: "\(opp.score) pts",
                    cardCount: snapshot.phase == "wash" ? nil : opp.handCount,
                    isActiveTurn: active,
                    turnLabel: activeTurnLabel,
                    beaconDirection: .down,
                    compact: profile.isCompact
                )
            }
            Spacer(minLength: 4)
        }
    }

    private func summaryPhase(profile: TableLayoutProfile) -> some View {
        let built = MultiRoundPadBuilders.rollingGreenPad(state: state, seatID: seatID, isFinished: snapshot.finished)
        return ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                if let summary = state.lastRoundSummary {
                    Text(snapshot.finished ? "Rolling Green Complete" : "Round \(summary.round) Complete")
                        .font(.system(size: profile.isCompact ? 20 : 24, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)
                }

                PaperScorePadView(
                    title: "Rolling Green Score Pad",
                    subtitle: "Round \(state.round)",
                    columns: built.columns,
                    rows: built.rows,
                    targetLabel: state.rules.targetScore.map { "to \($0)" },
                    emptyPrompt: "Scores will be tallied here after Round 1.",
                    compact: profile.isCompact,
                    showSpareLines: !snapshot.finished,
                    marginColumnWidth: 34
                )

                if state.legal.nextWash {
                    Button {
                        HouseHaptics.medium()
                        onAction(["action": "next_wash"])
                    } label: {
                        Text("Wash Next Round")
                            .frame(maxWidth: profile.isCompact ? .infinity : 260)
                    }
                    .buttonStyle(IvoryCommitButtonStyle(compact: false))
                } else if snapshot.finished {
                    Button {
                        HouseHaptics.medium()
                        if let restart = menuExtras?.onStartNewGame {
                            restart()
                        } else {
                            onAction(["action": "next_wash"])
                        }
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
