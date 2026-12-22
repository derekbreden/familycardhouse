import SwiftUI
import FCHMobileCore

/// Phase 2 Sunday Parlor Arc — Rolling Green Shuffle.
/// Full-bleed radial parlor baize, softly lit communal wash pool with all 8 distinct illustrated
/// PDF card backs + finger-aligned swirl physics + living-table wash push residue, horizontally
/// scrollable 5–8P opponent chairs, Pitch-elevated warm-stock hand fan with CardHandTone +
/// unambiguous swipe/2nd-tap play + multi-select melds, stable-height action bar, interactive
/// meld drop affordances, revealed hands + `End session` in summary, and iPhone Landscape support.
struct RollingGreenGameView: View {
    @Environment(\.tableSeats) private var tableSeats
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
    @State private var submittedVersion: UInt64? = nil
    @State private var showScoreSheet = false
    @State private var lastDragNormalized: CGPoint? = nil

    private var isActionLocked: Bool {
        submittedVersion == snapshot.version
    }

    private func submitLockedAction(_ payload: JSONValue) {
        guard !isActionLocked else { return }
        submittedVersion = snapshot.version
        onAction(payload)
    }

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

    private var canActOnHand: Bool {
        snapshot.phase == "play"
            && (!state.rules.turnBasedPlay || isMyTurn)
            && (state.legal.playToCenter || state.legal.playMeld || state.legal.discard)
    }

    /// When only one single-card hand action is legal, 2nd tap or upward swipe commits it directly!
    private var unambiguousSingleAction: (label: String, actionName: String)? {
        guard canActOnHand else { return nil }
        if state.legal.playToCenter && !state.legal.discard && !state.legal.playMeld {
            return ("Center", "play_to_center")
        }
        if state.legal.discard && !state.legal.playToCenter && !state.legal.playMeld {
            return ("Discard", "discard")
        }
        return nil
    }

    private var swipeQuickActionName: String? {
        guard canActOnHand else { return nil }
        if state.legal.playToCenter { return "play_to_center" }
        if state.legal.discard { return "discard" }
        return nil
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

    private func commitSingleCard(_ card: WireCard, actionName: String) {
        guard canActOnHand, !isActionLocked else { return }
        HouseHaptics.medium()
        selectedCardIDs.removeAll()
        submitLockedAction(["action": .string(actionName), "card_id": .from(card.id)])
    }

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if !selectedCardIDs.isEmpty {
                            selectedCardIDs.removeAll()
                        }
                    }

                switch snapshot.phase {
                case "round_summary", "game_over":
                    summaryPhase(profile: profile)
                case "wash":
                    if profile.isPhoneLandscape {
                        phoneLandscapeWashPhase(size: geo.size, profile: profile)
                    } else {
                        washPhase(size: geo.size, profile: profile)
                    }
                default:
                    if profile.isPhoneLandscape {
                        phoneLandscapePlayPhase(size: geo.size, profile: profile)
                    } else {
                        playPhase(size: geo.size, profile: profile)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                if showPeekingScore {
                    PeekingScoreSheetEdge(
                        preview: MultiRoundPadBuilders.rollingGreenPeek(state: state, scores: snapshot.scores, seatID: seatID, tableSeats: tableSeats),
                        compact: profile.isCompact
                    ) {
                        showScoreSheet = true
                    }
                    .padding(.top, profile.isCompact ? 4 : 8)
                }
            }
            .peekingPaperOverlay(isPresented: $showScoreSheet) {
                let built = MultiRoundPadBuilders.rollingGreenPad(state: state, seatID: seatID, isFinished: snapshot.finished, tableSeats: tableSeats)
                PaperScorePadView(
                    title: "",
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
        .task(id: submittedVersion) {
            guard submittedVersion != nil else { return }
            try? await Task.sleep(for: .milliseconds(1800))
            if !Task.isCancelled {
                submittedVersion = nil
            }
        }
        .onChange(of: snapshot.version) { _, _ in
            submittedVersion = nil
        }
        .onChange(of: snapshot.phase) { _, newPhase in
            selectedCardIDs.removeAll()
            submittedVersion = nil
            if newPhase == "round_summary" || newPhase == "game_over" {
                showScoreSheet = false
            }
        }
        .onChange(of: canActOnHand) { _, canAct in
            if !canAct { selectedCardIDs.removeAll() }
        }
        .onChange(of: state.yourHand.map(\.id)) { _, ids in
            selectedCardIDs.formIntersection(ids)
        }
    }

    // MARK: - Wash Phase (8-Deck Illustrated PDF Backs + Aligned Swirl Drag + Living Wash Residue)

    private func washPhase(size: CGSize, profile: TableLayoutProfile) -> some View {
        let poolDiameter = max(
            180,
            min(
                size.width - (profile.isCompact ? 32 : 120),
                profile.isCompact ? min(size.height * 0.46, size.height - 320)
                                  : size.height * (profile.isLandscape ? 0.44 : 0.50)
            )
        )

        return VStack(spacing: profile.isCompact ? 8 : 12) {
            opponentStrip(profile: profile, showTurnBeacon: false)

            Spacer(minLength: 4)

            washPoolCanvas(poolDiameter: poolDiameter, profile: profile)

            washPushCaption

            washControlButtons(profile: profile)

            Spacer(minLength: 4)

            ParlorPlayerDock(
                profile: profile,
                handedness: prefs.handedness,
                selfName: tableSeats.displayName(seatID, selfSeatID: seatID),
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

    private func phoneLandscapeWashPhase(size: CGSize, profile: TableLayoutProfile) -> some View {
        let poolDiameter = max(160, min(size.height - 108, size.width * 0.36))

        return VStack(spacing: 4) {
            opponentStrip(profile: profile, showTurnBeacon: false)

            HStack(alignment: .center, spacing: 18) {
                Spacer(minLength: 8)
                washPoolCanvas(poolDiameter: poolDiameter, profile: profile)

                VStack(spacing: 10) {
                    washPushCaption
                    washControlButtons(profile: profile)
                    TableSeatPod(
                        name: tableSeats.displayName(seatID, selfSeatID: seatID),
                        videoState: presence.selfVideoState(isActiveTurn: false),
                        seatID: seatID,
                        isSelf: true,
                        stat: "\(myPlayer?.score ?? 0) pts",
                        isActiveTurn: false,
                        compact: true,
                        horizontalCompact: true
                    )
                }
                Spacer(minLength: 8)
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func washPoolCanvas(poolDiameter: CGFloat, profile: TableLayoutProfile) -> some View {
        let backW: CGFloat = profile.isPhoneLandscape ? 20 : (profile.isCompact ? 24 : 36)
        let arenaR = max(0.01, state.arenaRadius)

        return ZStack {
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

            Canvas { ctx, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = min(size.width, size.height) * 0.44
                let backs = (0..<8).map { ctx.resolveSymbol(id: "back_\($0)") }

                for item in state.circle {
                    guard let back = backs[Int(item.deckIndex) % 8] else { continue }
                    let px = center.x + CGFloat(item.x / arenaR) * radius
                    let py = center.y + CGFloat(item.y / arenaR) * radius
                    var card = ctx
                    card.translateBy(x: px, y: py)
                    card.rotate(by: .radians(item.angle))
                    card.draw(back, at: .zero)
                }

                // Subtle living-table swirl ripple where the last wash push occurred
                if let push = state.lastWashPush {
                    let px = center.x + CGFloat(push.x / arenaR) * radius
                    let py = center.y + CGFloat(push.y / arenaR) * radius
                    let tipX = px + CGFloat(push.dx / arenaR) * radius * 0.85
                    let tipY = py + CGFloat(push.dy / arenaR) * radius * 0.85
                    let rippleR = radius * 0.20
                    ctx.stroke(
                        Path(ellipseIn: CGRect(x: px - rippleR, y: py - rippleR, width: rippleR * 2, height: rippleR * 2)),
                        with: .color(CardHandTone.feltMint.opacity(0.32)),
                        style: StrokeStyle(lineWidth: 1.4, dash: [4, 4])
                    )
                    var swipePath = Path()
                    swipePath.move(to: CGPoint(x: px, y: py))
                    swipePath.addLine(to: CGPoint(x: tipX, y: tipY))
                    ctx.stroke(
                        swipePath,
                        with: .color(CardHandTone.feltMint.opacity(0.55)),
                        style: StrokeStyle(lineWidth: 2, lineCap: .round)
                    )
                }
            } symbols: {
                ForEach(0..<8, id: \.self) { i in
                    CardBackView(nerts: CardBackView.nertsDecks[i], width: backW)
                        .tag("back_\(i)")
                }
            }
            .frame(width: poolDiameter, height: poolDiameter)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { value in
                        guard state.legal.pushWash else { return }
                        // Align drag coordinate normalization 1:1 with the `0.44 * poolDiameter` render radius!
                        let drawRadius = max(1.0, poolDiameter * 0.44)
                        var nx = Double((value.location.x - poolDiameter / 2.0) / drawRadius) * arenaR
                        var ny = Double((value.location.y - poolDiameter / 2.0) / drawRadius) * arenaR
                        let dist = hypot(nx, ny)
                        let maxDist = arenaR * 1.9
                        if dist > maxDist {
                            nx = nx / dist * maxDist
                            ny = ny / dist * maxDist
                        }
                        if let prev = lastDragNormalized {
                            let dx = nx - prev.x
                            let dy = ny - prev.y
                            if hypot(dx, dy) >= 0.08 * arenaR {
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
    }

    @ViewBuilder
    private var washPushCaption: some View {
        Group {
            if let push = state.lastWashPush {
                let who = tableSeats.displayName(push.seatID, selfSeatID: seatID)
                Text("\(who) swirled the pile")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(CardHandTone.feltMint.opacity(0.92))
            } else {
                Text("Drag across the cards to wash the decks together")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(HousePalette.textSecondary)
            }
        }
        .frame(minHeight: 16)
    }

    private func washControlButtons(profile: TableLayoutProfile) -> some View {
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
                    guard !isActionLocked else { return }
                    HouseHaptics.medium()
                    submitLockedAction(["action": "start_deal"])
                } label: {
                    Label("Practice deal", systemImage: "rectangle.stack.fill")
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                .disabled(isActionLocked)
            }
        }
    }

    // MARK: - Play Phase (Portrait & iPad)

    private func playPhase(size: CGSize, profile: TableLayoutProfile) -> some View {
        let fanBudgetWidth: CGFloat = profile.isCompact
            ? size.width - 10
            : max(200, size.width - 380)

        return VStack(spacing: 0) {
            opponentStrip(profile: profile, showTurnBeacon: usesTurnBeacon)
                .padding(.top, 2)

            VStack(spacing: profile.isCompact ? 8 : 12) {
                centerPilesRow(profile: profile)
                meldsStrip(profile: profile)
                playActionButtons(profile: profile)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            ParlorPlayerDock(
                profile: profile,
                handedness: prefs.handedness,
                selfName: tableSeats.displayName(seatID, selfSeatID: seatID),
                selfVideoState: presence.selfVideoState(isActiveTurn: isMyTurn),
                selfSeatID: seatID,
                selfStat: "\(myPlayer?.score ?? 0) pts",
                isActiveTurn: isMyTurn,
                turnLabel: "YOUR TURN",
                utility: {
                    suitRankToggle(compact: profile.isCompact)
                },
                fan: {
                    rollingGreenHandFan(availableWidth: fanBudgetWidth, profile: profile)
                }
            )
            .padding(.bottom, profile.isLandscape ? 8 : (profile.isWide ? 14 : 6))
        }
    }

    // MARK: - Compact iPhone Landscape Play Phase

    private func phoneLandscapePlayPhase(size: CGSize, profile: TableLayoutProfile) -> some View {
        let fanBudgetWidth = max(240, size.width - 210)

        return VStack(spacing: 2) {
            opponentStrip(profile: profile, showTurnBeacon: usesTurnBeacon)

            VStack(spacing: 4) {
                HStack(alignment: .center, spacing: 14) {
                    centerPilesRow(profile: profile)
                    if !state.melds.isEmpty {
                        meldsStrip(profile: profile)
                            .frame(maxWidth: 280)
                    }
                }
                playActionButtons(profile: profile)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(alignment: .bottom, spacing: 8) {
                if prefs.handedness == .left {
                    suitRankToggle(compact: true)
                    Spacer(minLength: 4)
                    rollingGreenHandFan(availableWidth: fanBudgetWidth, profile: profile)
                    Spacer(minLength: 4)
                    landscapeSelfChair
                } else {
                    landscapeSelfChair
                    Spacer(minLength: 4)
                    rollingGreenHandFan(availableWidth: fanBudgetWidth, profile: profile)
                    Spacer(minLength: 4)
                    suitRankToggle(compact: true)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
        }
    }

    private var landscapeSelfChair: some View {
        TableSeatPod(
            name: tableSeats.displayName(seatID, selfSeatID: seatID),
            videoState: presence.selfVideoState(isActiveTurn: isMyTurn),
            seatID: seatID,
            isSelf: true,
            stat: "\(myPlayer?.score ?? 0) pts",
            isActiveTurn: isMyTurn,
            turnLabel: "YOUR TURN",
            beaconDirection: .up,
            compact: true,
            horizontalCompact: true
        )
    }

    private func centerPilesRow(profile: TableLayoutProfile) -> some View {
        let pileCardW: CGFloat = profile.isPhoneLandscape ? 44 : (profile.isCompact ? 56 : 72)
        let pileCardH: CGFloat = pileCardW * 1.404
        let pileCornerR: CGFloat = max(5, pileCardW * 0.096)
        let canDrawCircle = state.legal.drawFromCircle

        return HStack(alignment: .center, spacing: profile.isPhoneLandscape ? 12 : (profile.isCompact ? 14 : 28)) {
            // Draw from Circle
            let circlePileLabel = VStack(spacing: 3) {
                ZStack {
                    CardBackView(width: pileCardW)
                        .offset(x: -3, y: 2)
                        .rotationEffect(.degrees(-4))
                    CardBackView(width: pileCardW)
                        .overlay(
                            RoundedRectangle(cornerRadius: max(4, pileCardW * 0.12), style: .continuous)
                                .strokeBorder(
                                    canDrawCircle ? CardHandTone.blueHighlight : Color.clear,
                                    lineWidth: 2
                                )
                        )
                        .shadow(
                            color: canDrawCircle ? CardHandTone.blue.opacity(0.35) : .clear,
                            radius: 6,
                            y: -1
                        )
                        .offset(x: 2, y: canDrawCircle ? -4 : -1)
                }
                Text("Circle (\(state.circleCount))")
                    .font(.system(size: 10, weight: canDrawCircle ? .bold : .semibold).monospacedDigit())
                    .foregroundStyle(canDrawCircle ? HousePalette.textPrimary : HousePalette.textSecondary)
            }
            if canDrawCircle {
                Button {
                    guard !isActionLocked else { return }
                    HouseHaptics.medium()
                    submitLockedAction(["action": "draw_from_circle"])
                } label: {
                    circlePileLabel
                        .contentShape(Rectangle())
                }
                .buttonStyle(DirectTableButtonStyle())
                .disabled(isActionLocked)
                .accessibilityLabel("Draw from Circle, \(state.circleCount) cards remaining")
            } else {
                circlePileLabel
                    .accessibilityLabel("Circle, \(state.circleCount) cards remaining")
            }

            // Center Shared Play Stack
            VStack(spacing: 3) {
                ZStack {
                    if state.centerCards.isEmpty {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(HousePalette.chromeHairline, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .frame(width: pileCardW, height: pileCardH)
                    } else {
                        let visibleCenter = Array(state.centerCards.suffix(3))
                        let centerStepX: CGFloat = profile.isPhoneLandscape ? 13 : (profile.isCompact ? 16 : 22)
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
                        guard !isActionLocked else { return }
                        HouseHaptics.medium()
                        submitLockedAction(["action": "claim_center"])
                    }
                    .buttonStyle(IvoryCommitButtonStyle(compact: true))
                    .disabled(isActionLocked)
                } else {
                    Text(state.centerCards.isEmpty ? "Center" : "Center (\(state.centerCards.count))")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(HousePalette.textSecondary)
                }
            }

            // Discard Pile
            let discardPileLabel = VStack(spacing: 3) {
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
                            useWarmStock: state.legal.drawFromDiscard,
                            handTone: state.legal.drawFromDiscard ? .choice : nil,
                            directionalShadowX: state.discardCount > 1 ? -4 : 0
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
            if state.legal.drawFromDiscard {
                Button {
                    guard !isActionLocked else { return }
                    HouseHaptics.medium()
                    submitLockedAction(["action": "draw_from_discard"])
                } label: {
                    discardPileLabel
                        .contentShape(Rectangle())
                }
                .buttonStyle(DirectTableButtonStyle())
                .disabled(isActionLocked)
            } else {
                discardPileLabel
            }
        }
    }

    @ViewBuilder
    private func meldsStrip(profile: TableLayoutProfile) -> some View {
        if !state.melds.isEmpty {
            let canAddToMeld = canActOnHand && state.legal.playMeld && !selectedCardIDs.isEmpty
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    Spacer(minLength: 0)
                    ForEach(state.melds) { meld in
                        let ownerLabel = tableSeats.displayName(meld.ownerSeat, selfSeatID: seatID)
                        let meldBody = VStack(spacing: 3) {
                            HStack(spacing: profile.isCompact ? -18 : -22) {
                                ForEach(Array(meld.cards.enumerated()), id: \.element.id) { cIdx, c in
                                    PlayingCardView(
                                        card: c.toPitchCard(),
                                        prefs: prefs,
                                        size: .mini,
                                        explicitWidth: profile.isPhoneLandscape ? 34 : (profile.isCompact ? 42 : 50),
                                        directionalShadowX: -3
                                    )
                                    .zIndex(Double(cIdx))
                                }
                            }
                            HStack(spacing: 4) {
                                Text(meld.shared ? "Shared" : ownerLabel)
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(HousePalette.textSecondary)
                                if canAddToMeld {
                                    Text("+ Add")
                                        .font(.system(size: 9.5, weight: .heavy))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(CardHandTone.blue, in: Capsule())
                                }
                            }
                        }
                        .padding(.horizontal, canAddToMeld ? 7 : 2)
                        .padding(.vertical, canAddToMeld ? 5 : 2)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(canAddToMeld ? CardHandTone.blue.opacity(0.16) : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(
                                    canAddToMeld ? CardHandTone.blueHighlight : Color.clear,
                                    style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])
                                )
                        )

                        if canAddToMeld {
                            Button {
                                guard !isActionLocked else { return }
                                HouseHaptics.medium()
                                let ids = state.yourHand.map(\.id).filter { selectedCardIDs.contains($0) }
                                submitLockedAction([
                                    "action": "play_meld",
                                    "card_ids": .array(ids.map { .from($0) }),
                                    "target_meld_id": .from(meld.id),
                                    "shared": .bool(meld.shared),
                                ])
                                selectedCardIDs.removeAll()
                            } label: {
                                meldBody
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(DirectTableButtonStyle())
                            .disabled(isActionLocked)
                            .accessibilityLabel("Add selected cards to \(ownerLabel)'s meld")
                        } else {
                            meldBody
                                .accessibilityLabel("\(ownerLabel)'s meld")
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(minWidth: profile.isWide ? 480 : 260)
                .padding(.horizontal, 12)
            }
        }
    }

    @ViewBuilder
    private func rollingGreenHandFan(availableWidth: CGFloat, profile: TableLayoutProfile) -> some View {
        RollingGreenFocusHandFan(
            cards: orderedHand,
            prefs: prefs,
            profile: profile,
            availableWidth: availableWidth,
            canAct: canActOnHand,
            isLocked: isActionLocked,
            selectedIDs: canActOnHand ? selectedCardIDs : [],
            unambiguousLabel: unambiguousSingleAction?.label,
            canSwipeCommit: swipeQuickActionName != nil && selectedCardIDs.count <= 1,
            onTapCard: { card in
                guard canActOnHand, !isActionLocked else { return }
                if selectedCardIDs == [card.id], let single = unambiguousSingleAction {
                    commitSingleCard(card, actionName: single.actionName)
                    return
                }
                HouseHaptics.selection()
                if selectedCardIDs.contains(card.id) {
                    selectedCardIDs.remove(card.id)
                } else {
                    selectedCardIDs.insert(card.id)
                }
            },
            onSwipeCommit: { card in
                guard !isActionLocked, let actionName = swipeQuickActionName else { return }
                commitSingleCard(card, actionName: actionName)
            },
            onInertTap: {
                if !selectedCardIDs.isEmpty {
                    selectedCardIDs.removeAll()
                }
            }
        )
    }

    /// Ceramic-ivory `Suit | Rank` toggle pill right beside your Rolling Green hand fan!
    private func suitRankToggle(compact: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(RollingGreenHandSort.allCases, id: \.self) { mode in
                let active = handSort == mode
                Button {
                    guard !active else { return }
                    HouseHaptics.selection()
                    handSort = mode
                } label: {
                    Text(mode.label)
                        .font(.system(size: compact ? 11 : 12, weight: .bold))
                        .foregroundStyle(active ? HousePalette.selectedChipInk : HousePalette.textSecondary)
                        .padding(.horizontal, compact ? 10 : 12)
                        .frame(minHeight: compact ? 34 : 38)
                        .background(
                            active ? HousePalette.selectedChipBg : Color.clear,
                            in: Capsule()
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(RoomChoicePressStyle(isSelected: active, cornerRadius: 19))
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(2.5)
        .background(HousePalette.chromeBg, in: Capsule())
        .overlay(Capsule().strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
    }

    /// Fixed-height action strip so selecting/deselecting cards NEVER jumps the vertical layout!
    private func playActionButtons(profile: TableLayoutProfile) -> some View {
        let count = selectedCardIDs.count
        let selected = state.yourHand.first { selectedCardIDs.contains($0.id) }
        let reservedHeight: CGFloat = profile.isPhoneLandscape ? 36 : (profile.isCompact ? 42 : 46)

        return HStack(spacing: 8) {
            if canActOnHand && state.legal.playToCenter && count == 1, let selected {
                Button("Center \(selected.buttonLabel)") {
                    commitSingleCard(selected, actionName: "play_to_center")
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                .disabled(isActionLocked)
            }

            if canActOnHand && state.legal.playMeld && count >= 3 {
                Button("Lay Meld (\(count))") {
                    guard !isActionLocked else { return }
                    HouseHaptics.medium()
                    let ids = state.yourHand.map(\.id).filter { selectedCardIDs.contains($0) }
                    submitLockedAction([
                        "action": "play_meld",
                        "card_ids": .array(ids.map { .from($0) }),
                        "shared": false,
                    ])
                    selectedCardIDs.removeAll()
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                .disabled(isActionLocked)
            }

            if canActOnHand && state.legal.discard && count == 1, let selected {
                Button("Discard \(selected.buttonLabel)") {
                    commitSingleCard(selected, actionName: "discard")
                }
                .buttonStyle(FeltRaisedButtonStyle())
                .disabled(isActionLocked)
            }

            if canActOnHand && count == 2 {
                Text(
                    state.legal.playMeld && !state.melds.isEmpty
                        ? "Pick 1 more card for a new meld, or tap a meld above"
                        : "Pick 1 more card for a meld, or 1 card to play/discard"
                )
                .font(.caption.weight(.medium))
                .foregroundStyle(HousePalette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            } else if canActOnHand && count == 0 {
                Text(state.legal.drawFromCircle ? "Tap Circle to draw, or pick cards from your hand" : "Pick 1 card to play/discard, or 3+ for a meld")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(HousePalette.textSecondary.opacity(0.86))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } else if !canActOnHand {
                Text("Waiting for turn")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(HousePalette.textMuted)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: reservedHeight)
    }

    @ViewBuilder
    private func opponentStrip(profile: TableLayoutProfile, showTurnBeacon: Bool) -> some View {
        let trailingClearance: CGFloat = showPeekingScore ? (profile.isCompact ? 76 : 96) : (profile.isWide ? 24 : 12)
        let chairs = HStack(spacing: profile.isPhoneLandscape ? 10 : (profile.isCompact ? 14 : (opponents.count >= 4 ? 20 : 36))) {
            ForEach(opponents) { opp in
                let active = showTurnBeacon && snapshot.activeSeats.contains(opp.seatID)
                TableSeatPod(
                    name: tableSeats.displayName(opp.seatID, selfSeatID: seatID),
                    videoState: presence.videoState(for: opp.seatID, isActiveTurn: active),
                    seatID: opp.seatID,
                    isSelf: false,
                    stat: "\(opp.score) pts",
                    cardCount: snapshot.phase == "wash" ? nil : opp.handCount,
                    isActiveTurn: active,
                    turnLabel: activeTurnLabel,
                    beaconDirection: .down,
                    compact: profile.isCompact,
                    horizontalCompact: profile.isPhoneLandscape
                )
            }
        }
        .padding(.top, 4)

        if opponents.count >= 4 || (profile.isCompact && opponents.count >= 3) {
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

    private func summaryPhase(profile: TableLayoutProfile) -> some View {
        let built = MultiRoundPadBuilders.rollingGreenPad(state: state, seatID: seatID, isFinished: snapshot.finished, tableSeats: tableSeats)
        return ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                if let summary = state.lastRoundSummary {
                    Text(snapshot.finished ? "Rolling Green Complete" : "Round \(summary.round) Complete")
                        .font(.system(size: profile.isCompact ? 20 : 24, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)
                }

                PaperScorePadView(
                    title: "",
                    subtitle: "Round \(state.round)",
                    columns: built.columns,
                    rows: built.rows,
                    targetLabel: state.rules.targetScore.map { "to \($0)" },
                    emptyPrompt: "Scores will be tallied here after Round 1.",
                    compact: profile.isCompact,
                    showSpareLines: !snapshot.finished,
                    marginColumnWidth: 34
                )

                // Revealed leftover hands at round end
                if let revealed = state.revealedHands, !revealed.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Remaining Hands")
                            .font(.system(size: profile.isCompact ? 14 : 16, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)

                        ForEach(state.players) { player in
                            if let cards = revealed[player.seatID] {
                                let name = tableSeats.displayName(player.seatID, selfSeatID: seatID)
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(name)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(HousePalette.textPrimary)
                                        Text(cards.isEmpty ? "Out!" : "\(cards.count) \(cards.count == 1 ? "card" : "cards") left")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(cards.isEmpty ? CardHandTone.feltMint : HousePalette.textSecondary)
                                    }
                                    if !cards.isEmpty {
                                        ScrollView(.horizontal, showsIndicators: false) {
                                            HStack(spacing: profile.isCompact ? -16 : -18) {
                                                ForEach(Array(CardHandOrdering.orderRollingGreenHand(cards, mode: .bySuit).enumerated()), id: \.element.id) { idx, item in
                                                    PlayingCardView(
                                                        card: item.card.toPitchCard(),
                                                        prefs: prefs,
                                                        size: .mini,
                                                        explicitWidth: profile.isCompact ? 40 : 48,
                                                        useWarmStock: true,
                                                        directionalShadowX: -3
                                                    )
                                                    .zIndex(Double(idx))
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                }

                // Round continuation & open-ended Finish Session action
                if !snapshot.finished && (state.legal.nextWash || state.legal.finishSession) {
                    HStack(spacing: 10) {
                        if state.legal.nextWash {
                            Button {
                                guard !isActionLocked else { return }
                                HouseHaptics.medium()
                                submitLockedAction(["action": "next_wash"])
                            } label: {
                                Text("Wash Next Round")
                                    .frame(maxWidth: profile.isCompact ? .infinity : 220)
                            }
                            .buttonStyle(IvoryCommitButtonStyle(compact: false))
                            .disabled(isActionLocked)
                        }

                        if state.legal.finishSession {
                            Button {
                                guard !isActionLocked else { return }
                                HouseHaptics.medium()
                                submitLockedAction(["action": "finish_session"])
                            } label: {
                                Text("End session")
                            }
                            .buttonStyle(FeltRaisedButtonStyle())
                            .disabled(isActionLocked)
                        }
                    }
                } else if snapshot.finished, let restart = menuExtras?.onStartNewGame {
                    DealAgainButton(restart: restart)
                }
            }
            .frame(maxWidth: state.players.count >= 6 ? 760 : 560)
            .padding(profile.isWide ? 22 : 14)
        }
    }
}

// MARK: - Rolling Green Pitch-Elevated Hand Fan (Warm Paper + CardHandTone + Swipe/Multi-Select)

private struct RollingGreenFocusHandFan: View {
    let cards: [OrderedHandCard]
    let prefs: PersonalPrefs
    let profile: TableLayoutProfile
    let availableWidth: CGFloat
    let canAct: Bool
    let isLocked: Bool
    let selectedIDs: Set<UInt32>
    let unambiguousLabel: String?
    let canSwipeCommit: Bool
    let onTapCard: (WireCard) -> Void
    let onSwipeCommit: (WireCard) -> Void
    let onInertTap: () -> Void

    @State private var swipingCardID: UInt32? = nil

    private var isLeftHanded: Bool { prefs.handedness == .left }

    var body: some View {
        let layout = HeldHandLayout(
            gaps: cards.map(\.gapBefore),
            availableWidth: max(80, availableWidth),
            compact: profile.isCompact,
            tier: profile.isPhoneLandscape,
            leftHanded: isLeftHanded
        )
        let tabHeight: CGFloat = unambiguousLabel != nil ? max(26, round(layout.cardWidth * 0.32)) : 0
        let extraTop: CGFloat = unambiguousLabel != nil ? max(0, tabHeight - 12) : 0

        ZStack(alignment: .topLeading) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { idx, item in
                let position = layout.positions[idx]
                let isSelected = canAct && selectedIDs.contains(item.card.id)
                let showUnambiguousTab = isSelected && selectedIDs.count == 1 && unambiguousLabel != nil
                let tone: CardHandTone = canAct ? .choice : .resting
                let elevatedZ: Double = {
                    if swipingCardID == item.card.id { return Double(cards.count) + 10 }
                    if isSelected && selectedIDs.count == 1 { return Double(cards.count) + 5 }
                    return Double(idx)
                }()

                RollingGreenHandCard(
                    card: item.card,
                    prefs: prefs,
                    cardWidth: layout.cardWidth,
                    isLeftHanded: isLeftHanded,
                    tone: tone,
                    isLocked: isLocked,
                    isSelected: isSelected,
                    tabTitle: showUnambiguousTab ? "\(unambiguousLabel ?? "Play") \(item.card.shortLabel)" : nil,
                    tabHeight: tabHeight,
                    canSwipeCommit: canSwipeCommit && (selectedIDs.isEmpty || selectedIDs == [item.card.id]),
                    onDraggingChanged: { dragging in
                        if dragging { swipingCardID = item.card.id }
                        else if swipingCardID == item.card.id { swipingCardID = nil }
                    },
                    onTap: { onTapCard(item.card) },
                    onSwipeCommit: { onSwipeCommit(item.card) },
                    onInertTap: onInertTap
                )
                .rotationEffect(.degrees(position.degrees), anchor: .bottom)
                .position(x: position.x, y: position.y + extraTop)
                .zIndex(elevatedZ)
            }
        }
        .frame(width: layout.width, height: layout.height + extraTop)
        .animation(.spring(response: 0.22, dampingFraction: 0.80), value: selectedIDs)
    }
}

private struct RollingGreenHandCard: View {
    let card: WireCard
    let prefs: PersonalPrefs
    let cardWidth: CGFloat
    let isLeftHanded: Bool
    let tone: CardHandTone
    let isLocked: Bool
    let isSelected: Bool
    let tabTitle: String?
    let tabHeight: CGFloat
    let canSwipeCommit: Bool
    let onDraggingChanged: (Bool) -> Void
    let onTap: () -> Void
    let onSwipeCommit: () -> Void
    let onInertTap: () -> Void

    @GestureState private var isGestureActive = false
    @State private var dragOffset: CGFloat = 0
    @State private var isSwipingUp = false

    private var isPlayable: Bool { tone == .choice }
    private var interactive: Bool { isPlayable && !isLocked }
    private var cardHeight: CGFloat { cardWidth * 1.404 }

    private func isUpwardSwipe(_ t: CGSize) -> Bool {
        -t.height > abs(t.width) * 1.15 && t.height < -14
    }

    private func commitsSwipe(_ t: CGSize) -> Bool {
        -t.height > max(44, abs(t.width) * 1.15)
    }

    var body: some View {
        let showTab = tabTitle != nil && interactive && !isSwipingUp
        let marked = isSelected || (interactive && canSwipeCommit && isSwipingUp && -dragOffset > 44)
        let tabRadius = min(7, cardWidth * 0.08)

        let cardContent = VStack(alignment: isLeftHanded ? .trailing : .leading, spacing: -2) {
            if let tabTitle, showTab {
                Text(tabTitle)
                    .font(.system(size: min(14, max(10, cardWidth * 0.16)), weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.58)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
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
                size: .hand,
                displayMode: .fanSideIndex,
                isPlayable: isPlayable,
                isDimmed: false,
                isSelected: marked,
                explicitWidth: cardWidth,
                mirrorIndexRight: isLeftHanded,
                useWarmStock: true,
                handTone: tone,
                directionalShadowX: isLeftHanded ? 4.5 : -4.5
            )
        }

        Group {
            if interactive {
                Button(action: onTap) {
                    cardContent
                        .contentShape(
                            CardWithTabShape(
                                cardWidth: cardWidth,
                                cardHeight: cardHeight,
                                tabWidth: showTab ? cardWidth : 0,
                                tabHeight: showTab ? tabHeight : 0,
                                alignTrailing: isLeftHanded
                            )
                        )
                }
                .buttonStyle(DirectTableButtonStyle())
                .accessibilityLabel(card.accessibleName)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .highPriorityGesture(
                    DragGesture(minimumDistance: 12, coordinateSpace: .global)
                        .updating($isGestureActive) { _, active, _ in active = true }
                        .onChanged { value in
                            let t = value.translation
                            if isUpwardSwipe(t) {
                                if !isSwipingUp {
                                    isSwipingUp = true
                                    onDraggingChanged(true)
                                }
                                dragOffset = t.height
                            } else if isSwipingUp {
                                if t.height < -6 && -t.height > abs(t.width) * 0.85 {
                                    dragOffset = t.height
                                } else {
                                    isSwipingUp = false
                                    onDraggingChanged(false)
                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                                        dragOffset = 0
                                    }
                                }
                            }
                        }
                        .onEnded { value in
                            let committed = isSwipingUp && commitsSwipe(value.translation)
                            isSwipingUp = false
                            onDraggingChanged(false)
                            if committed {
                                dragOffset = 0
                                onSwipeCommit()
                            } else {
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                                    dragOffset = 0
                                }
                            }
                        },
                    including: canSwipeCommit ? .all : .subviews
                )
                .onChange(of: isGestureActive) { _, active in
                    if !active && (isSwipingUp || dragOffset != 0) {
                        isSwipingUp = false
                        onDraggingChanged(false)
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            dragOffset = 0
                        }
                    }
                }
                .offset(y: isSelected && tabTitle == nil ? -10 : 0)
                .offset(y: canSwipeCommit ? dragOffset : 0)
                .frame(width: cardWidth, height: cardHeight, alignment: .bottom)
            } else {
                cardContent
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if !isLocked {
                            onInertTap()
                        }
                    }
                    .accessibilityLabel(card.accessibleName)
                    .offset(y: isSelected && tabTitle == nil ? -10 : 0)
                    .frame(width: cardWidth, height: cardHeight, alignment: .bottom)
            }
        }
        .onChange(of: interactive) { _, canAct in
            if !canAct && (isSwipingUp || dragOffset != 0) {
                isSwipingUp = false
                dragOffset = 0
                onDraggingChanged(false)
            }
        }
        .onChange(of: canSwipeCommit) { _, canSwipe in
            if !canSwipe && (isSwipingUp || dragOffset != 0) {
                isSwipingUp = false
                dragOffset = 0
                onDraggingChanged(false)
            }
        }
    }
}
