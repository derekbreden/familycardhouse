import SwiftUI
import FCHMobileCore

/// Native SwiftUI Rolling Green Shuffle tabletop matching Brand's open-ring design:
/// - Persistent face-down multi-deck open ring across `wash`, `play`, and `round_summary`
/// - Continuous polar wash drag + solo `Shuffle with Grandpa` / live `Swirl ring`
/// - Exact z-order ring card hit-testing with 1.55× lifted gold halo + `‹ | Draw this card | ›`
/// - Middle hollow discard stack + your laid-down groups right beside it
/// - Clean felt chairs (wide left/top/right on iPad/landscape, compact top row on portrait phone)
///   with multi-deck `handBacks` fans, one traveling gold `▶` triangle, and double gold knock ripple
/// - Responsive 3–13 card illustrated House Deck hand with gold selection border, drawn-card gap,
///   2nd-tap & upward-swipe commit, exact Brand validation hints, and live round-summary reveal.
struct RollingGreenGameView: View {
    @Environment(\.tableSeats) private var tableSeats
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(TableMenuExtras.self) private var menuExtras: TableMenuExtras?
    @Environment(TableToastCenter.self) private var toastCenter: TableToastCenter?

    let snapshot: SeatViewSnapshot
    let state: RollingGreenSeatState
    let seatID: String
    let isSolo: Bool
    let presence: TablePresenceContext
    let prefs: PersonalPrefs
    let onAction: (JSONValue) -> Void

    @State private var handSort: RollingGreenHandSort = .bySuit
    @State private var selectedCardIDs: Set<UInt32> = []
    @State private var primedRingCardID: UInt32? = nil
    @State private var primedDiscard: Bool = false
    @State private var submittedVersion: UInt64? = nil
    @State private var showScoreSheet = false
    @State private var inspectedSeat: InspectedSeat? = nil
    @State private var isShufflingWithGrandpa = false
    @State private var lastSeenActionSeq: UInt64 = 0
    @State private var knockRippleSeat: String? = nil
    @State private var knockRippleToken = UUID()

    private struct InspectedSeat: Identifiable, Equatable {
        let id: String
    }

    // MARK: - Derived Table State

    private var isWash: Bool { snapshot.phase == "wash" }
    private var isPlay: Bool { snapshot.phase == "play" }
    private var isSummary: Bool { snapshot.phase == "round_summary" || snapshot.phase == "game_over" }
    private var isActionLocked: Bool { submittedVersion == snapshot.version }
    private var isMyTurn: Bool { isPlay && state.turnSeat == seatID }
    private var showPeekingScore: Bool { !isSummary && !snapshot.finished }

    private var mySeatIndex: Int {
        state.players.firstIndex(where: { $0.seatID == seatID }) ?? 0
    }

    /// Rotates ring angles so `seatID` always sits at the bottom (6 o'clock, `π/2`).
    private var ringAngleOffset: Double {
        let count = max(1, state.players.count)
        guard mySeatIndex != 0 else { return 0 }
        return -2.0 * .pi * Double(mySeatIndex) / Double(count)
    }

    /// Opponents ordered strictly clockwise starting immediately left of `seatID`.
    private var clockwiseOpponents: [RollingGreenPlayerWire] {
        guard !state.players.isEmpty else { return [] }
        let count = state.players.count
        var result: [RollingGreenPlayerWire] = []
        result.reserveCapacity(max(0, count - 1))
        for offset in 1..<count {
            let p = state.players[(mySeatIndex + offset) % count]
            if p.seatID != seatID {
                result.append(p)
            }
        }
        return result
    }

    private var myPlayer: RollingGreenPlayerWire? {
        state.players.first(where: { $0.seatID == seatID })
    }

    /// Hand shown at the bottom: during play it is `yourHand` (with any freshly drawn card
    /// isolated on the trailing edge); during round summary it is your revealed leftover cards.
    private var displayHandCards: [WireCard] {
        let raw = isSummary ? (state.revealedHands?[seatID] ?? state.yourHand) : state.yourHand
        guard !raw.isEmpty else { return [] }
        let drawnID = isPlay ? state.drawnCardID : nil
        let main = raw.filter { $0.id != drawnID }
        let sortedMain = CardHandOrdering.orderRollingGreenHand(main, mode: handSort).map(\.card)
        if let drawnID, let drawnCard = raw.first(where: { $0.id == drawnID }) {
            return sortedMain + [drawnCard]
        }
        return sortedMain
    }

    private var selectedCardsInOrder: [WireCard] {
        displayHandCards.filter { selectedCardIDs.contains($0.id) }
    }

    private var canInteractWithHand: Bool {
        isPlay && isMyTurn && !isActionLocked && (state.legal.layDown || state.legal.discard)
    }

    private var isValidGroupSelection: Bool {
        guard state.legal.layDown else { return false }
        let picked = selectedCardsInOrder
        guard RollingGreenValidation.validateGroup(cards: picked, roundRank: state.roundRank) != nil else {
            return false
        }
        if state.legal.discard && picked.count >= state.yourHand.count {
            return false
        }
        return true
    }

    private var roundBadgeText: String {
        var parts = [state.roundName]
        if state.multiplier == 2 {
            parts.append("×2")
        } else if state.multiplier == 3 {
            parts.append("×3")
        }
        if isPlay && state.knocker != nil {
            parts.append("After a knock")
        }
        return parts.joined(separator: " · ")
    }

    private func submitLockedAction(_ payload: JSONValue) {
        guard !isActionLocked else { return }
        submittedVersion = snapshot.version
        onAction(payload)
    }

    private func clearLocalSelection() {
        selectedCardIDs.removeAll()
        primedRingCardID = nil
        primedDiscard = false
    }

    private func commitLayDown(_ cards: [WireCard]) {
        guard !isActionLocked, state.legal.layDown else { return }
        HouseHaptics.medium()
        clearLocalSelection()
        submitLockedAction([
            "action": "lay_down",
            "card_ids": .array(cards.map { .from($0.id) }),
        ])
    }

    private func commitDiscard(_ card: WireCard) {
        guard !isActionLocked, state.legal.discard else { return }
        HouseHaptics.medium()
        clearLocalSelection()
        submitLockedAction([
            "action": "discard",
            "card_id": .from(card.id),
        ])
    }

    private func commitDrawRing(cardID: UInt32) {
        guard !isActionLocked, state.legal.drawFromCircle else { return }
        HouseHaptics.medium()
        clearLocalSelection()
        submitLockedAction([
            "action": "draw_from_circle",
            "card_id": .from(cardID),
        ])
    }

    private func commitDrawDiscard() {
        guard !isActionLocked, state.legal.drawFromDiscard else { return }
        HouseHaptics.medium()
        clearLocalSelection()
        submitLockedAction(["action": "draw_from_discard"])
    }

    private func cyclePrimedRingCard(delta: Int) {
        guard !state.circle.isEmpty else { return }
        let sorted = state.circle.sorted {
            RollingGreenRingMath.normalizeAngle($0.ringAngle + ringAngleOffset)
                < RollingGreenRingMath.normalizeAngle($1.ringAngle + ringAngleOffset)
        }
        guard !sorted.isEmpty else { return }
        HouseHaptics.selection()
        if let cur = primedRingCardID, let idx = sorted.firstIndex(where: { $0.id == cur }) {
            let nextIdx = (idx + delta + sorted.count) % sorted.count
            primedRingCardID = sorted[nextIdx].id
        } else {
            primedRingCardID = sorted[0].id
        }
        selectedCardIDs.removeAll()
        primedDiscard = false
    }

    private func handleTapHandCard(_ card: WireCard) {
        if isSummary {
            HouseHaptics.light()
            inspectedSeat = InspectedSeat(id: seatID)
            return
        }
        guard canInteractWithHand else { return }
        primedRingCardID = nil
        primedDiscard = false

        if selectedCardIDs.contains(card.id) {
            if isValidGroupSelection {
                commitLayDown(selectedCardsInOrder)
                return
            }
            if state.legal.discard && selectedCardIDs.count == 1 {
                commitDiscard(card)
                return
            }
            HouseHaptics.selection()
            selectedCardIDs.remove(card.id)
        } else if state.legal.layDown && (!state.legal.discard || state.yourHand.count > 3) {
            HouseHaptics.selection()
            selectedCardIDs.insert(card.id)
        } else if state.legal.discard {
            HouseHaptics.selection()
            selectedCardIDs = [card.id]
        }
    }

    private func handleSwipeUpHandCard(_ card: WireCard) {
        guard canInteractWithHand else { return }
        primedRingCardID = nil
        primedDiscard = false

        let picked = selectedCardsInOrder
        if selectedCardIDs.count > 1 || (selectedCardIDs.count == 1 && !selectedCardIDs.contains(card.id) && state.legal.layDown) {
            let trial = selectedCardIDs.contains(card.id) ? picked : (picked + [card])
            let valid = state.legal.layDown
                && RollingGreenValidation.validateGroup(cards: trial, roundRank: state.roundRank) != nil
                && (!state.legal.discard || trial.count < state.yourHand.count)
            if valid {
                commitLayDown(trial)
            } else {
                HouseHaptics.selection()
                selectedCardIDs = Set(trial.map(\.id))
            }
            return
        }
        if state.legal.discard {
            commitDiscard(card)
            return
        }
        if !selectedCardIDs.contains(card.id) {
            handleTapHandCard(card)
        }
    }

    // MARK: - Main Body

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let profile = TableLayoutProfile(size: size)
            let isShort = profile.isPhoneLandscape
            let isStack = !isShort && (size.width <= 660 || size.width / max(1, size.height) < 0.99)

            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if !selectedCardIDs.isEmpty || primedRingCardID != nil || primedDiscard {
                            clearLocalSelection()
                        }
                    }

                if isStack {
                    stackedPortraitLayout(size: size, profile: profile)
                } else {
                    wideTableLayout(size: size, profile: profile, isShort: isShort)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                floatingCommitBar(compact: profile.isCompact || isShort, isShort: isShort)
            }
            .overlay(alignment: .topLeading) {
                roundIndicatorPill(compact: profile.isCompact)
                    .padding(.leading, profile.isWide ? 18 : 12)
                    .padding(.top, isShort ? 2 : (profile.isCompact ? 6 : 8))
            }
            .overlay(alignment: .topTrailing) {
                if showPeekingScore {
                    PeekingScoreSheetEdge(
                        preview: MultiRoundPadBuilders.rollingGreenPeek(
                            state: state,
                            scores: snapshot.scores,
                            seatID: seatID,
                            tableSeats: tableSeats
                        ),
                        compact: profile.isCompact
                    ) {
                        showScoreSheet = true
                    }
                    .padding(.top, profile.isCompact ? 2 : 6)
                }
            }
            .peekingPaperOverlay(isPresented: $showScoreSheet) {
                let built = MultiRoundPadBuilders.rollingGreenPad(
                    state: state,
                    seatID: seatID,
                    isFinished: snapshot.finished,
                    tableSeats: tableSeats
                )
                let wildSummary: String = {
                    let multText = state.multiplier > 1 ? " · ×\(state.multiplier) hand" : ""
                    let jokerText = state.rules.includeJokers ? " & jokers" : ""
                    return "\(state.roundName)\(jokerText) wild (50 pts)\(multText) · Lowest total after kings wins"
                }()
                PaperScorePadView(
                    title: "",
                    subtitle: wildSummary,
                    columns: built.columns,
                    rows: built.rows,
                    targetLabel: nil,
                    emptyPrompt: "Scores will be tallied here after Threes.",
                    compact: profile.isCompact,
                    showSpareLines: !snapshot.finished,
                    marginColumnWidth: 34
                )
            }
        }
        .environment(\.equalPitchJokers, true)
        .sheet(item: $inspectedSeat) { target in
            RollingGreenGroupInspectSheet(
                seatName: tableSeats.displayName(target.id, selfSeatID: seatID),
                isSelf: target.id == seatID,
                melds: state.melds.filter { $0.ownerSeat == target.id },
                revealedHand: isSummary ? (state.revealedHands?[target.id] ?? []) : [],
                roundRank: state.roundRank,
                roundScore: state.lastRoundSummary?.roundScores[target.id],
                prefs: prefs
            )
        }
        .task(id: submittedVersion) {
            guard submittedVersion != nil else { return }
            try? await Task.sleep(for: .milliseconds(1600))
            if !Task.isCancelled {
                submittedVersion = nil
            }
        }
        .task(id: isShufflingWithGrandpa) {
            guard isShufflingWithGrandpa, isSolo, isWash else { return }
            var step = 0
            while !Task.isCancelled && isShufflingWithGrandpa && isWash {
                let a = -.pi / 2.0 + 1.1 * sin(0.24 * Double(step))
                step += 1
                let da = 0.34 * cos(0.24 * Double(step))
                let dr = 0.15 * sin(Double(step) * 0.5)
                onAction([
                    "action": "push_wash",
                    "angle": .double(RollingGreenRingMath.normalizeAngle(a - ringAngleOffset)),
                    "delta_angle": .double(da),
                    "delta_radius": .double(dr),
                    "radius": .double(0.68),
                ])
                try? await Task.sleep(for: .milliseconds(185))
            }
        }
        .onChange(of: snapshot.version) { _, _ in
            submittedVersion = nil
            checkKnockRipple()
            syncRollingGreenMenuActions()
            postRollingGreenToast()
        }
        .onChange(of: snapshot.phase) { _, newPhase in
            clearLocalSelection()
            submittedVersion = nil
            toastCenter?.clear()
            if newPhase != "wash" {
                isShufflingWithGrandpa = false
            }
            if newPhase == "round_summary" || newPhase == "game_over" {
                showScoreSheet = false
            }
            syncRollingGreenMenuActions()
            postRollingGreenToast()
        }
        .onChange(of: isShufflingWithGrandpa) { _, active in
            syncRollingGreenMenuActions()
            if isWash {
                toastCenter?.post(
                    key: "rg:grandpa:\(active):\(Date().timeIntervalSinceReferenceDate)",
                    title: active ? "Grandpa is helping swirl the cards" : "Grandpa is resting",
                    duration: 2.4
                )
            }
        }
        .onChange(of: handSort) { _, _ in
            syncRollingGreenMenuActions()
        }
        .onChange(of: selectedCardIDs) { _, _ in
            postSelectionToastIfNeeded()
        }
        .onChange(of: state.turnSeat) { _, _ in
            clearLocalSelection()
        }
        .onChange(of: state.turnStage) { _, _ in
            primedRingCardID = nil
            primedDiscard = false
        }
        .onChange(of: state.yourHand.map(\.id)) { _, ids in
            selectedCardIDs.formIntersection(ids)
        }
        .onAppear {
            if let seq = state.lastAction?.seq {
                lastSeenActionSeq = seq
            }
            syncRollingGreenMenuActions()
            postRollingGreenToast()
        }
        .onDisappear {
            menuExtras?.gameActions = []
        }
    }

    private func syncRollingGreenMenuActions() {
        guard let extras = menuExtras else { return }
        var actions: [TableMenuAction] = []
        if isWash {
            if isSolo && state.legal.pushWash {
                actions.append(TableMenuAction(
                    id: "rg.grandpa",
                    title: isShufflingWithGrandpa ? "Stop washing" : "Wash together",
                    icon: "shuffle",
                    detail: isShufflingWithGrandpa ? "Pause shared ring wash" : "Swirl the ring together"
                ) {
                    HouseHaptics.selection()
                    isShufflingWithGrandpa.toggle()
                })
            } else if state.legal.quickWash {
                actions.append(TableMenuAction(
                    id: "rg.swirl",
                    title: "Swirl ring",
                    icon: "arrow.triangle.2.circlepath",
                    detail: "Give the ring a spin"
                ) {
                    HouseHaptics.medium()
                    onAction(["action": "quick_wash"])
                })
            }
        }
        if isPlay && state.yourHand.count >= 4 {
            let bySuit = handSort == .bySuit
            actions.append(TableMenuAction(
                id: "rg.sort",
                title: bySuit ? "Sort hand by rank" : "Sort hand by suit",
                icon: "arrow.up.arrow.down",
                detail: bySuit ? "Currently sorted by suit" : "Currently sorted by rank"
            ) {
                HouseHaptics.selection()
                handSort = bySuit ? .byRank : .bySuit
            })
        }
        if isSummary && !snapshot.finished && state.legal.finishSession {
            actions.append(TableMenuAction(
                id: "rg.finish",
                title: "Finish table early",
                icon: "flag",
                detail: "Lock final standings after \(state.roundName)",
                confirmTitle: "Finish table now?",
                confirmMessage: "Lock the final standings after \(state.roundName). Lowest total wins.",
                confirmActionLabel: "Finish table"
            ) {
                HouseHaptics.medium()
                submitLockedAction(["action": "finish_session"])
            })
        }
        extras.gameActions = actions
    }

    private func postRollingGreenToast() {
        guard let toastCenter else { return }
        if isSummary {
            if let banner = finalWinnerBanner {
                toastCenter.post(
                    key: "rg:done:\(snapshot.version)",
                    title: banner,
                    detail: "Lowest score wins",
                    duration: 5.0
                )
            }
            return
        }
        if isWash {
            toastCenter.post(
                key: "rg:wash:\(state.round):\(state.roundRank)",
                title: "Swirl the ring, then deal",
                duration: 3.6
            )
            return
        }
        guard isPlay else { return }
        if !isMyTurn {
            if let action = state.lastAction, action.seatID != seatID, action.kind != "wash" {
                let line = handoffStatusLine
                if !line.isEmpty {
                    toastCenter.post(
                        key: "rg:act:\(action.seq)",
                        title: line,
                        tone: action.kind == "knock" ? .warning : .info,
                        duration: action.kind == "knock" ? 4.0 : 2.8
                    )
                }
            }
            return
        }
        if state.isLastTurn, let knocker = state.knocker, knocker != seatID {
            let who = tableSeats.displayName(knocker, selfSeatID: seatID)
            toastCenter.post(
                key: "rg:last:\(state.round):\(knocker)",
                title: "\(who) knocked",
                detail: "Your last turn",
                tone: .warning,
                duration: 4.2
            )
        } else if let action = state.lastAction, action.seatID != seatID, action.kind != "wash" {
            let who = tableSeats.displayName(action.seatID, selfSeatID: seatID)
            if action.kind == "discard", let card = action.card {
                toastCenter.post(
                    key: "rg:turn:\(action.seq):\(state.turnStage)",
                    title: "\(who) discarded \(RollingGreenRingMath.rgCardText(card))",
                    detail: calmTurnPrompt,
                    duration: 3.2
                )
            } else if action.kind == "deal" {
                toastCenter.post(
                    key: "rg:deal:\(state.round):\(action.seq)",
                    title: "\(state.roundName) · \(state.roundRank) cards each",
                    detail: calmTurnPrompt,
                    duration: 3.2
                )
            }
        }
    }

    private func postSelectionToastIfNeeded() {
        guard isMyTurn, !selectedCardIDs.isEmpty, let toastCenter else { return }
        let picked = selectedCardsInOrder
        if isValidGroupSelection { return }
        if state.legal.discard && picked.count == 1 {
            if state.legal.layDown && state.yourHand.count > 3 {
                toastCenter.post(
                    key: "rg:pick-one:\(picked[0].id):\(snapshot.version)",
                    title: "Select more to lay down, or discard",
                    duration: 2.4
                )
            }
            return
        }
        let idsKey = picked.map { String($0.id) }.joined(separator: ",")
        toastCenter.post(
            key: "rg:hint:\(idsKey):\(snapshot.version)",
            title: selectionHintText,
            duration: 2.8
        )
    }

    private func checkKnockRipple() {
        guard let action = state.lastAction, action.seq > lastSeenActionSeq else { return }
        lastSeenActionSeq = action.seq
        if action.kind == "knock" {
            let token = UUID()
            knockRippleSeat = action.seatID
            knockRippleToken = token
            HouseHaptics.medium()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(175))
                HouseHaptics.medium()
                try? await Task.sleep(for: .milliseconds(650))
                if knockRippleToken == token {
                    knockRippleSeat = nil
                }
            }
        }
    }

    // MARK: - Subtle Tappable Round & Wild Reminder Pill

    private func roundIndicatorPill(compact: Bool) -> some View {
        Button {
            HouseHaptics.light()
            showScoreSheet = true
        } label: {
            Text(roundBadgeText)
                .font(.system(size: compact ? 12.5 : 14, weight: .semibold))
                .foregroundStyle(RollingGreenPalette.cream.opacity(0.94))
                .padding(.horizontal, compact ? 10 : 12)
                .padding(.vertical, compact ? 4.5 : 5.5)
                .background(HousePalette.well.opacity(0.42), in: Capsule(style: .circular))
                .overlay(Capsule(style: .circular).strokeBorder(HousePalette.chromeHairline, lineWidth: 0.9))
                .lineLimit(1)
        }
        .buttonStyle(FeltChromePressStyle(cornerRadius: 16))
        .accessibilityLabel("\(roundBadgeText). \(state.roundName) and jokers are wild. Open score sheet.")
    }

    // MARK: - Portrait Stacked Layout (iPhone Portrait & Narrow Split View — matches five-queens.png & brand_rg_knock.jpg)

    private func stackedPortraitLayout(size: CGSize, profile: TableLayoutProfile) -> some View {
        let W = size.width
        let H = size.height
        let compact = profile.isCompact
        let hasHand = !isWash && !displayHandCards.isEmpty
        let useTwoRows = hasHand && W <= 540 && displayHandCards.count >= 9
        let handMetrics = handCardMetrics(width: W, height: H, cardCount: displayHandCards.count, isStack: true, isShort: false)
        let twoRowCardW: CGFloat = useTwoRows ? min(80, H * 0.122, (W * 0.92) / (1.0 + 0.54 * CGFloat(max(0, (displayHandCards.count + 1) / 2 - 1)))) : 0
        let bottomReserve: CGFloat = isWash ? 66 : 10
        let topBarClearance: CGFloat = showPeekingScore ? (compact ? 46 : 52) : (compact ? 34 : 40)
        let peerCardW = min(max(24, W * 0.095), H * 0.072, compact ? 42 : 58)
        let peerRowH: CGFloat = isWash ? (compact ? 42 : 52) : (peerCardW * 1.42 + (compact ? 46 : 56))
        let selfSeatH: CGFloat = compact ? 38 : 48
        let handSectionH: CGFloat = !hasHand
            ? 0
            : (useTwoRows ? (twoRowCardW * 1.404 + twoRowCardW * 0.68 + 26) : (handMetrics.cardWidth * 1.404 + 28))
        let ringFreeH = max(126, H - topBarClearance - peerRowH - selfSeatH - handSectionH - bottomReserve - 8)
        let rx = isWash
            ? min(W * 0.375, ringFreeH * 0.43)
            : min(W * 0.378, ringFreeH * 0.48)
        let ry = min(ringFreeH * 0.365, rx * 1.15)
        let ringCardW = max(25, min(rx * 0.21, ry * 0.25, isWash ? (compact ? 50 : 64) : (compact ? 42 : 54)))
        let mainCardW = max(36, min(rx * 0.54, ry * 0.76, compact ? 86 : 112))

        return VStack(spacing: 0) {
            Spacer().frame(height: topBarClearance)

            compactTopPeersStrip(width: W, cardWidth: peerCardW, compact: compact)
                .frame(height: peerRowH)

            RollingGreenRingArena(
                state: state,
                phase: snapshot.phase,
                seatID: seatID,
                prefs: prefs,
                compact: compact,
                rx: rx,
                ry: ry,
                ringCardWidth: ringCardW,
                mainCardWidth: mainCardW,
                angleOffset: ringAngleOffset,
                isActionLocked: isActionLocked,
                isCounting: isSummary,
                primedRingCardID: primedRingCardID,
                primedDiscard: primedDiscard,
                onPushWash: sendWashPush,
                onPrimeRingCard: { id in
                    primedRingCardID = id
                    primedDiscard = false
                    selectedCardIDs.removeAll()
                },
                onCommitRingDraw: commitDrawRing,
                onTapDiscard: handleTapDiscard,
                onSwipeCommitDiscard: commitDrawDiscard,
                onInspectMyMelds: { inspectedSeat = InspectedSeat(id: seatID) },
                onClearSelection: clearLocalSelection
            )
            .frame(maxWidth: .infinity)
            .frame(height: ringFreeH)

            selfSeatRow(compact: compact, isShort: false)
                .frame(height: selfSeatH)

            if hasHand {
                if useTwoRows {
                    twoRowPortraitHand(width: W, cardWidth: max(50, twoRowCardW))
                        .frame(height: handSectionH)
                } else {
                    playerHandRow(metrics: handMetrics, isShort: false)
                        .frame(height: handSectionH)
                }
            }

            Spacer().frame(height: bottomReserve)
        }
    }

    // MARK: - Wide / iPad & iPhone Landscape Layout (matches brand_rolling_green.png!)

    private func wideTableLayout(size: CGSize, profile: TableLayoutProfile, isShort: Bool) -> some View {
        let W = size.width
        let H = size.height
        let opps = clockwiseOpponents

        let leftPeer: RollingGreenPlayerWire? = opps.count >= 2 ? opps[0] : nil
        let rightPeer: RollingGreenPlayerWire? = opps.count >= 2 ? opps[opps.count - 1] : nil
        let topPeers: [RollingGreenPlayerWire] = {
            if opps.count == 1 { return [opps[0]] }
            if opps.count >= 3 { return Array(opps[1..<(opps.count - 1)]) }
            return []
        }()

        let hasHand = !isWash && !displayHandCards.isEmpty
        let handMetrics = handCardMetrics(width: W, height: H, cardCount: displayHandCards.count, isStack: false, isShort: isShort)
        let bottomReserve: CGFloat = isWash ? (isShort ? 52 : 66) : (isShort ? 4 : 8)
        let peerCardW: CGFloat = isShort ? min(32, H * 0.095) : min(W * 0.056, H * 0.092, 58)
        let topRowH: CGFloat = topPeers.isEmpty
            ? (isShort ? 26 : 38)
            : (isWash ? (isShort ? 40 : 52) : max(isShort ? 48 : 76, peerCardW * 1.48 + (isShort ? 8 : 16)))
        let selfSeatH: CGFloat = isShort ? 38 : 48
        let handSectionH: CGFloat = hasHand ? (handMetrics.cardWidth * 1.404 + (isShort ? 12 : 24)) : 0
        let middleH = max(120, H - topRowH - selfSeatH - handSectionH - bottomReserve - 4)
        let sideWidth: CGFloat = (leftPeer != nil || rightPeer != nil)
            ? (isShort ? min(132, W * 0.17) : min(210, W * 0.19))
            : 24
        let centerAreaW = max(180, W - sideWidth * 2)
        let rx = isWash
            ? min(centerAreaW * (isShort ? 0.45 : 0.43), middleH * (isShort ? 1.12 : 0.56))
            : min(centerAreaW * (isShort ? 0.46 : 0.44), middleH * (isShort ? 1.24 : 0.72))
        let ry = min(middleH * (isShort ? 0.31 : 0.375), rx * (isShort ? 0.56 : 0.74))
        let ringCardW = max(24, min(rx * (isShort ? 0.145 : 0.165), ry * (isShort ? 0.36 : 0.25), isWash ? 60 : (isShort ? 40 : 52)))
        let mainCardW = max(36, min(rx * 0.48, ry * (isShort ? 0.90 : 0.74), isShort ? 54 : 106))

        return VStack(spacing: 0) {
            // Top Across Seat(s) (Grandpa in 4P, or top row in 5-8P)
            HStack(spacing: 0) {
                Spacer(minLength: isShort ? 96 : 140)
                if topPeers.count == 1, let across = topPeers.first {
                    wideAcrossPeerSeat(across, cardWidth: peerCardW, isShort: isShort)
                } else if topPeers.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: isShort ? 14 : 24) {
                            ForEach(topPeers) { peer in
                                compactPeerColumn(peer, cardWidth: peerCardW * 0.85, maxWidth: 150, compact: isShort)
                            }
                        }
                        .padding(.horizontal, 8)
                    }
                }
                Spacer(minLength: showPeekingScore ? (isShort ? 72 : 96) : 20)
            }
            .frame(height: topRowH)

            // Middle Band: Left Chair | Persistent Open Ring | Right Chair
            ZStack {
                RollingGreenRingArena(
                    state: state,
                    phase: snapshot.phase,
                    seatID: seatID,
                    prefs: prefs,
                    compact: isShort,
                    rx: rx,
                    ry: ry,
                    ringCardWidth: ringCardW,
                    mainCardWidth: mainCardW,
                    angleOffset: ringAngleOffset,
                    isActionLocked: isActionLocked,
                    isCounting: isSummary,
                    primedRingCardID: primedRingCardID,
                    primedDiscard: primedDiscard,
                    onPushWash: sendWashPush,
                    onPrimeRingCard: { id in
                        primedRingCardID = id
                        primedDiscard = false
                        selectedCardIDs.removeAll()
                    },
                    onCommitRingDraw: commitDrawRing,
                    onTapDiscard: handleTapDiscard,
                    onSwipeCommitDiscard: commitDrawDiscard,
                    onInspectMyMelds: { inspectedSeat = InspectedSeat(id: seatID) },
                    onClearSelection: clearLocalSelection
                )
                .frame(width: centerAreaW + sideWidth * 0.55, height: middleH)

                HStack(spacing: 0) {
                    if let leftPeer {
                        wideSidePeerSeat(leftPeer, cardWidth: peerCardW, maxWidth: sideWidth - 10, maxHeight: middleH, isShort: isShort)
                            .frame(width: sideWidth, height: middleH)
                    }
                    Spacer(minLength: 0)
                    if let rightPeer {
                        wideSidePeerSeat(rightPeer, cardWidth: peerCardW, maxWidth: sideWidth - 10, maxHeight: middleH, isShort: isShort)
                            .frame(width: sideWidth, height: middleH)
                    }
                }
                .padding(.horizontal, isShort ? 6 : 12)
            }
            .frame(height: middleH)

            selfSeatRow(compact: isShort, isShort: isShort)
                .frame(height: selfSeatH)

            if hasHand {
                playerHandRow(metrics: handMetrics, isShort: isShort)
                    .frame(height: handSectionH)
            }

            Spacer().frame(height: bottomReserve)
        }
    }

    private func sendWashPush(angle: Double, deltaAngle: Double, deltaRadius: Double, radius: Double) {
        guard isWash, state.legal.pushWash else { return }
        onAction([
            "action": "push_wash",
            "angle": .double(angle),
            "delta_angle": .double(deltaAngle),
            "delta_radius": .double(deltaRadius),
            "radius": .double(radius),
        ])
    }

    private func handleTapDiscard() {
        guard isPlay, state.legal.drawFromDiscard, !isActionLocked else { return }
        if primedDiscard {
            commitDrawDiscard()
        } else {
            HouseHaptics.selection()
            primedDiscard = true
            primedRingCardID = nil
            selectedCardIDs.removeAll()
        }
    }

    // MARK: - Clean Felt Seat Views (Peer & Self)

    private func seatStatusInfo(for player: RollingGreenPlayerWire, isSelf: Bool) -> (text: String, isGold: Bool) {
        if isSummary {
            let pts = state.lastRoundSummary?.roundScores[player.seatID]
                ?? RollingGreenValidation.handPenalty(state.revealedHands?[player.seatID] ?? [], roundRank: state.roundRank)
            if pts == 0 && (player.knocked || state.knocker == player.seatID) {
                return ("Knocked · 0", true)
            }
            return ("\(pts) \(pts == 1 ? "pt" : "pts")", pts == 0)
        }
        if player.knocked {
            return ("Knocked", true)
        }
        if isSelf && isPlay && state.isLastTurn && state.turnSeat == seatID {
            return ("Last turn", false)
        }
        if player.isDealer {
            return ("Dealer", false)
        }
        if !isSelf && player.doneLastTurn {
            return ("Done", false)
        }
        return ("", false)
    }

    private func seatVideo(for player: RollingGreenPlayerWire, compact: Bool) -> some View {
        let seat = player.seatID
        let local = seat == seatID
        let name = tableSeats.displayName(seat, selfSeatID: seatID)
        let active = isPlay && state.turnSeat == seat
        let status = seatStatusInfo(for: player, isSelf: local)
        let video = local
            ? presence.selfVideoState(isActiveTurn: active)
            : presence.videoState(for: seat, isActiveTurn: active)
        return HStack(spacing: compact ? 5 : 8) {
            TableCamera(
                seatID: seat, isSelf: local, videoState: video,
                width: compact ? 76 : 96, height: compact ? 40 : 48,
                typeSize: compact ? 12 : 15, playerName: name,
                highlight: active ? RollingGreenPalette.gold : nil
            ) {
                HStack(spacing: 3) {
                    if active { RollingGreenTurnTriangle(compact: true) }
                    Text(name).foregroundStyle(RollingGreenPalette.cream)
                }
            }
            .shadow(color: Color.black.opacity(0.28), radius: 2.5, y: 1)
            .overlay {
                if knockRippleSeat == seat {
                    RollingGreenKnockRippleView().id(knockRippleToken)
                }
            }
            if !status.text.isEmpty {
                Text(status.text)
                    .font(.system(size: compact ? 11.5 : 14, weight: status.isGold ? .bold : .medium))
                    .foregroundStyle(status.isGold ? RollingGreenPalette.gold : RollingGreenPalette.subtleSage)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([name, active ? "Current turn" : "", status.text].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    private func compactTopPeersStrip(width: CGFloat, cardWidth: CGFloat, compact: Bool) -> some View {
        let opps = clockwiseOpponents
        let slotWidth = opps.count <= 3 ? (width - 16) / CGFloat(max(1, opps.count)) : max(112, (width - 24) / 3.2)

        return Group {
            if opps.count >= 4 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(opps) { opp in
                            compactPeerColumn(opp, cardWidth: cardWidth, maxWidth: slotWidth, compact: compact)
                        }
                    }
                    .padding(.horizontal, 10)
                }
            } else {
                HStack(alignment: .top, spacing: 4) {
                    ForEach(opps) { opp in
                        compactPeerColumn(opp, cardWidth: cardWidth, maxWidth: slotWidth, compact: compact)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 8)
            }
        }
    }

    private func compactPeerColumn(_ opp: RollingGreenPlayerWire, cardWidth: CGFloat, maxWidth: CGFloat, compact: Bool) -> some View {
        let melds = state.melds.filter { $0.ownerSeat == opp.seatID }
        let revealed = isSummary ? (state.revealedHands?[opp.seatID] ?? []) : []

        return VStack(spacing: 4) {
            seatVideo(for: opp, compact: compact)

            if !isWash {
                let hasHand = isSummary ? !revealed.isEmpty : opp.handCount > 0
                let hasMelds = !melds.isEmpty
                HStack(spacing: 5) {
                    if hasHand {
                        peerHandFan(
                            player: opp,
                            revealedCards: revealed,
                            cardWidth: cardWidth,
                            maxSpan: hasMelds ? maxWidth * 0.46 : maxWidth * 0.88
                        )
                    }
                    if hasMelds {
                        Button {
                            HouseHaptics.light()
                            inspectedSeat = InspectedSeat(id: opp.seatID)
                        } label: {
                            RollingGreenMeldClusterView(
                                melds: melds,
                                prefs: prefs,
                                maxWidth: hasHand ? maxWidth * 0.48 : maxWidth * 0.90,
                                maxHeight: cardWidth * 1.44,
                                maxCardWidth: cardWidth,
                                maxRows: 1,
                                isDimmed: isSummary
                            )
                        }
                        .buttonStyle(DirectTableButtonStyle())
                        .accessibilityLabel("\(tableSeats.displayName(opp.seatID, selfSeatID: seatID))’s laid-down groups")
                    }
                }
                .frame(height: cardWidth * 1.42)
            }
        }
    }

    private func wideAcrossPeerSeat(_ opp: RollingGreenPlayerWire, cardWidth: CGFloat, isShort: Bool) -> some View {
        let melds = state.melds.filter { $0.ownerSeat == opp.seatID }
        let revealed = isSummary ? (state.revealedHands?[opp.seatID] ?? []) : []
        let hasHand = isSummary ? !revealed.isEmpty : opp.handCount > 0

        return HStack(alignment: .center, spacing: isShort ? 10 : 18) {
            seatVideo(for: opp, compact: isShort)

            if !isWash && (hasHand || !melds.isEmpty) {
                HStack(spacing: isShort ? 8 : 14) {
                    if hasHand {
                        peerHandFan(
                            player: opp,
                            revealedCards: revealed,
                            cardWidth: cardWidth,
                            maxSpan: isShort ? 130 : 210
                        )
                    }
                    if !melds.isEmpty {
                        Button {
                            HouseHaptics.light()
                            inspectedSeat = InspectedSeat(id: opp.seatID)
                        } label: {
                            RollingGreenMeldClusterView(
                                melds: melds,
                                prefs: prefs,
                                maxWidth: isShort ? 140 : 230,
                                maxHeight: cardWidth * 1.45,
                                maxCardWidth: cardWidth,
                                maxRows: 1,
                                isDimmed: isSummary
                            )
                        }
                        .buttonStyle(DirectTableButtonStyle())
                        .accessibilityLabel("\(tableSeats.displayName(opp.seatID, selfSeatID: seatID))’s laid-down groups")
                    }
                }
            }
        }
    }

    private func wideSidePeerSeat(
        _ opp: RollingGreenPlayerWire,
        cardWidth: CGFloat,
        maxWidth: CGFloat,
        maxHeight: CGFloat,
        isShort: Bool
    ) -> some View {
        let melds = state.melds.filter { $0.ownerSeat == opp.seatID }
        let revealed = isSummary ? (state.revealedHands?[opp.seatID] ?? []) : []
        let hasHand = isSummary ? !revealed.isEmpty : opp.handCount > 0

        return VStack(spacing: isShort ? 5 : 10) {
            seatVideo(for: opp, compact: isShort)

            if !isWash && hasHand {
                peerHandFan(
                    player: opp,
                    revealedCards: revealed,
                    cardWidth: cardWidth,
                    maxSpan: maxWidth
                )
            }

            if !isWash && !melds.isEmpty {
                Button {
                    HouseHaptics.light()
                    inspectedSeat = InspectedSeat(id: opp.seatID)
                } label: {
                    RollingGreenMeldClusterView(
                        melds: melds,
                        prefs: prefs,
                        maxWidth: maxWidth,
                        maxHeight: max(cardWidth * 1.4, maxHeight - (hasHand ? cardWidth * 1.9 : 56)),
                        maxCardWidth: cardWidth * 1.18,
                        maxRows: 2,
                        isDimmed: isSummary
                    )
                }
                .buttonStyle(DirectTableButtonStyle())
                .accessibilityLabel("\(tableSeats.displayName(opp.seatID, selfSeatID: seatID))’s laid-down groups")
            }
        }
    }

    @ViewBuilder
    private func peerHandFan(
        player: RollingGreenPlayerWire,
        revealedCards: [WireCard],
        cardWidth: CGFloat,
        maxSpan: CGFloat
    ) -> some View {
        if isSummary {
            let count = revealedCards.count
            let stepRatio: CGFloat = 0.36
            let w = min(cardWidth, maxSpan / max(1, 1 + CGFloat(max(0, count - 1)) * stepRatio))
            let step = count > 1 ? min(w * stepRatio, (maxSpan - w) / CGFloat(count - 1)) : 0
            let totalW = w + CGFloat(max(0, count - 1)) * step

            Button {
                HouseHaptics.light()
                inspectedSeat = InspectedSeat(id: player.seatID)
            } label: {
                ZStack(alignment: .leading) {
                    ForEach(Array(revealedCards.enumerated()), id: \.element.id) { idx, card in
                        PlayingCardView(
                            card: card.toPitchCard(),
                            prefs: prefs,
                            size: .mini,
                            explicitWidth: w,
                            useWarmStock: true,
                            directionalShadowX: -2.5
                        )
                        .offset(x: CGFloat(idx) * step)
                        .zIndex(Double(idx))
                    }
                }
                .frame(width: totalW, height: w * 1.404, alignment: .leading)
            }
            .buttonStyle(DirectTableButtonStyle())
            .accessibilityLabel("\(tableSeats.displayName(player.seatID, selfSeatID: seatID))’s remaining hand, \(count) cards. Tap to view.")
        } else {
            let backs = player.handBacks.isEmpty
                ? Array(repeating: UInt8(0), count: player.handCount)
                : player.handBacks
            let count = backs.count
            let stepRatio: CGFloat = 0.19
            let w = min(cardWidth, maxSpan / max(1, 1 + CGFloat(max(0, count - 1)) * 0.15))
            let step = count > 1 ? min(w * stepRatio, (maxSpan - w) / CGFloat(count - 1)) : 0
            let totalW = w + CGFloat(max(0, count - 1)) * step

            ZStack(alignment: .leading) {
                ForEach(Array(backs.enumerated()), id: \.offset) { idx, deckIdx in
                    let centerOff = CGFloat(idx) - CGFloat(count - 1) / 2.0
                    let ratio = centerOff / max(1, CGFloat(count - 1) * 0.5)
                    CardBackView(nerts: CardBackView.nertsDecks[Int(deckIdx) % 8], width: w)
                        .rotationEffect(.radians(Double(ratio) * 0.04))
                        .offset(x: CGFloat(idx) * step, y: abs(ratio) * w * 0.03)
                        .zIndex(Double(idx))
                }
            }
            .frame(width: totalW, height: w * 1.42, alignment: .leading)
            .accessibilityLabel("\(count) face-down \(count == 1 ? "card" : "cards")")
        }
    }

    private func selfSeatRow(compact: Bool, isShort: Bool) -> some View {
        let player = myPlayer ?? RollingGreenPlayerWire(seatID: seatID, handCount: state.yourHand.count)
        return seatVideo(for: player, compact: compact || isShort)
    }

    // MARK: - Responsive Player Hand Fan (3–13 Cards, Gold Selection, Drawn-Card Gap, 2nd-Tap & Swipe-Up)

    private struct HandMetrics {
        let cardWidth: CGFloat
        let stepX: CGFloat
        let drawnGap: CGFloat
        let totalWidth: CGFloat
    }

    private func handCardMetrics(
        width: CGFloat,
        height: CGFloat,
        cardCount: Int,
        isStack: Bool,
        isShort: Bool
    ) -> HandMetrics {
        let count = max(1, cardCount)
        let n = max(count, 4)
        let maxSpan = width * (isStack ? 0.93 : 0.86)
        let maxCap: CGFloat = isShort ? 64 : (isStack ? 98 : 122)
        var cardW = min(
            maxCap,
            height * (isShort ? 0.21 : (isStack ? 0.175 : 0.185)),
            maxSpan / min(5.2, 1.14 + CGFloat(n - 1) * 0.50)
        )
        cardW = min(cardW, maxSpan / (1.0 + 0.343 * CGFloat(max(0, count - 1))))
        cardW = max(isShort ? 44 : 48, cardW)

        let rawStep = count > 1 ? min(cardW * 1.055, (maxSpan - cardW) / CGFloat(count - 1)) : 0
        let hasDrawn = isPlay && state.drawnCardID != nil && count > 1 && displayHandCards.last?.id == state.drawnCardID
        let spare = max(0, maxSpan - (cardW + rawStep * CGFloat(max(0, count - 1))))
        let drawnGap: CGFloat = hasDrawn ? min(cardW * 0.16, max(8, spare)) : 0
        let step = (hasDrawn && spare < drawnGap && count > 1)
            ? max(cardW * 0.30, (maxSpan - cardW - drawnGap) / CGFloat(count - 1))
            : rawStep
        let totalW = cardW + step * CGFloat(max(0, count - 1)) + drawnGap
        return HandMetrics(cardWidth: cardW, stepX: step, drawnGap: drawnGap, totalWidth: totalW)
    }

    private func playerHandRow(metrics: HandMetrics, isShort: Bool) -> some View {
        let cards = displayHandCards
        let cardW = metrics.cardWidth
        let cardH = cardW * 1.404
        let lift: CGFloat = min(isShort ? 12 : 22, cardW * 0.21)

        return ZStack(alignment: .bottomLeading) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { idx, card in
                let centered = CGFloat(idx) - CGFloat(cards.count - 1) / 2.0
                let k = centered / max(1, CGFloat(cards.count) / 2.0)
                let isDrawnTail = isPlay && state.drawnCardID == card.id && idx == cards.count - 1 && metrics.drawnGap > 0
                let x = CGFloat(idx) * metrics.stepX + (isDrawnTail ? metrics.drawnGap : 0)
                let archY = k * k * cardW * 0.06
                let isSelected = canInteractWithHand && selectedCardIDs.contains(card.id)
                let degrees = Double(k) * 3.8

                RollingGreenHandCardView(
                    card: card,
                    prefs: prefs,
                    cardWidth: cardW,
                    isSelected: isSelected,
                    isInteractive: canInteractWithHand || isSummary,
                    canSwipeUp: canInteractWithHand,
                    isJustDrawn: isDrawnTail,
                    liftAmount: lift,
                    onTap: { handleTapHandCard(card) },
                    onSwipeUp: { handleSwipeUpHandCard(card) }
                )
                .rotationEffect(.degrees(degrees), anchor: .bottom)
                .offset(x: x, y: archY)
                .zIndex(Double(idx))
            }
        }
        .frame(width: metrics.totalWidth, height: cardH + lift + 4, alignment: .bottomLeading)
        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.80), value: selectedCardIDs)
    }

    private func portraitHandSubRow(
        _ rowCards: [WireCard],
        cardWidth: CGFloat,
        rowSpan: CGFloat,
        lift: CGFloat,
        zOffset: Double
    ) -> some View {
        let n = rowCards.count
        let cardH = cardWidth * 1.404
        let step: CGFloat = n > 1 ? min(cardWidth * 1.02, (rowSpan - cardWidth) / CGFloat(n - 1)) : 0
        let totalW: CGFloat = cardWidth + step * CGFloat(max(0, n - 1))
        return ZStack(alignment: .bottomLeading) {
            ForEach(Array(rowCards.enumerated()), id: \.element.id) { idx, card in
                let centered = CGFloat(idx) - CGFloat(n - 1) / 2.0
                let k = centered / max(1, CGFloat(n) / 2.0)
                let isSelected = canInteractWithHand && selectedCardIDs.contains(card.id)
                let isDrawnTail = isPlay && state.drawnCardID == card.id
                RollingGreenHandCardView(
                    card: card,
                    prefs: prefs,
                    cardWidth: cardWidth,
                    isSelected: isSelected,
                    isInteractive: canInteractWithHand || isSummary,
                    canSwipeUp: canInteractWithHand,
                    isJustDrawn: isDrawnTail,
                    liftAmount: lift,
                    onTap: { handleTapHandCard(card) },
                    onSwipeUp: { handleSwipeUpHandCard(card) }
                )
                .rotationEffect(.degrees(Double(k) * 2.8), anchor: .bottom)
                .offset(x: CGFloat(idx) * step, y: k * k * cardWidth * 0.04)
                .zIndex(zOffset + Double(idx))
            }
        }
        .frame(width: totalW, height: cardH + lift, alignment: .bottomLeading)
    }

    private func twoRowPortraitHand(width: CGFloat, cardWidth: CGFloat) -> some View {
        let cards = displayHandCards
        let split = cards.count / 2
        let topCards = Array(cards.prefix(split))
        let bottomCards = Array(cards.dropFirst(split))
        let cardH = cardWidth * 1.404
        let lift: CGFloat = min(18, cardWidth * 0.21)
        let rowSpan: CGFloat = width * 0.92
        let rowOffsetY: CGFloat = -(cardWidth * 0.68)
        let totalH: CGFloat = cardH + cardWidth * 0.68 + lift + 4
        let anim: Animation? = reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.80)

        return ZStack(alignment: .bottom) {
            portraitHandSubRow(topCards, cardWidth: cardWidth, rowSpan: rowSpan, lift: lift, zOffset: 0)
                .offset(y: rowOffsetY)
                .zIndex(1)
            portraitHandSubRow(bottomCards, cardWidth: cardWidth, rowSpan: rowSpan, lift: lift, zOffset: 20)
                .zIndex(2)
        }
        .frame(maxWidth: .infinity)
        .frame(height: totalH, alignment: .bottom)
        .animation(anim, value: selectedCardIDs)
    }

    // MARK: - Fixed-Height Bottom Action Bar (Exact Brand Copy)

    private var handoffStatusLine: String {
        guard let action = state.lastAction, action.seatID != seatID else {
            if let turn = state.turnSeat {
                let name = tableSeats.displayName(turn, selfSeatID: seatID)
                return "\(name)’s turn."
            }
            return ""
        }
        let who = tableSeats.displayName(action.seatID, selfSeatID: seatID)
        switch action.kind {
        case "knock":
            return "\(who) knocks."
        case "lay_down":
            return "\(who) lays down \(action.count ?? 3)."
        case "draw_discard":
            if let card = action.card {
                return "\(who) takes \(RollingGreenRingMath.rgCardText(card))."
            }
            return "\(who) takes the top card."
        case "draw_ring":
            return "\(who) draws from the ring."
        case "discard":
            if let card = action.card {
                return "\(who) discards \(RollingGreenRingMath.rgCardText(card))."
            }
            return "\(who) discards."
        default:
            if let turn = state.turnSeat {
                return "\(tableSeats.displayName(turn, selfSeatID: seatID))’s turn."
            }
            return ""
        }
    }

    private var selectionHintText: String {
        let picked = selectedCardsInOrder
        if picked.count == 1 {
            return "Select three or more."
        }
        if picked.count == 2 {
            return "Pick one more."
        }
        if state.legal.discard && picked.count >= state.yourHand.count {
            return "Keep one to discard."
        }
        if RollingGreenValidation.isAceHighAttempt(cards: picked, roundRank: state.roundRank) {
            return "The ace goes before the two."
        }
        return "Same rank or a run in one suit."
    }

    private var calmTurnPrompt: String {
        if state.legal.discard {
            if state.isLastTurn && state.yourHand.count >= 4 {
                return "Lay down or discard one."
            }
            return "Discard one."
        }
        if state.turnStage == "draw" {
            return "Draw once, then discard."
        }
        if state.yourHand.isEmpty {
            return "Draw one for your discard."
        }
        if state.yourHand.count < 3 {
            return "Take the top card or any card in the ring."
        }
        return "Lay down a group or draw a card."
    }

    private var finalWinnerBanner: String? {
        guard snapshot.finished || state.roundRank >= RollingGreenValidation.maxRoundRank else { return nil }
        guard let minScore = state.players.map(\.score).min() else { return nil }
        let winners = state.players
            .filter { $0.score == minScore }
            .map { tableSeats.displayName($0.seatID, selfSeatID: seatID) }
        guard !winners.isEmpty else { return nil }
        return "\(winners.joined(separator: " & ")) · \(minScore) overall"
    }

    // MARK: - Non-Reflowing Floating Active-Choice Commit Pill (zero reserved height at rest)

    private var hasFloatingCommitBar: Bool {
        if isWash { return state.legal.startDeal }
        if isSummary {
            return (state.legal.nextWash && !snapshot.finished)
                || (snapshot.finished && menuExtras?.onStartNewGame != nil)
        }
        guard isMyTurn else { return false }
        if state.legal.knock { return true }
        if primedRingCardID != nil && state.legal.drawFromCircle { return true }
        if primedDiscard && state.discardTop != nil && state.legal.drawFromDiscard { return true }
        if !selectedCardIDs.isEmpty {
            return isValidGroupSelection || (state.legal.discard && selectedCardsInOrder.count == 1)
        }
        return false
    }

    @ViewBuilder
    private func floatingCommitBar(compact: Bool, isShort: Bool) -> some View {
        if hasFloatingCommitBar {
            let btnSpacing: CGFloat = compact ? 8 : 10
            HStack(spacing: btnSpacing) {
                if isWash {
                    if state.legal.startDeal {
                        Button("Deal \(state.roundRank) each") {
                            HouseHaptics.medium()
                            isShufflingWithGrandpa = false
                            submitLockedAction(["action": "start_deal"])
                        }
                        .buttonStyle(RollingGreenPrimaryButtonStyle(compact: compact))
                        .disabled(isActionLocked)
                    }
                } else if isSummary {
                    if state.legal.nextWash && !snapshot.finished {
                        let nextName = RollingGreenValidation.roundName(for: state.roundRank + 1).lowercased()
                        Button("Gather for \(nextName)") {
                            HouseHaptics.medium()
                            submitLockedAction(["action": "next_wash"])
                        }
                        .buttonStyle(RollingGreenPrimaryButtonStyle(compact: compact))
                        .disabled(isActionLocked)
                    } else if snapshot.finished, let restart = menuExtras?.onStartNewGame {
                        Button("Play again") {
                            HouseHaptics.medium()
                            restart()
                        }
                        .buttonStyle(RollingGreenPrimaryButtonStyle(compact: compact))
                    }
                } else if state.legal.knock {
                    Button("Knock") {
                        HouseHaptics.medium()
                        clearLocalSelection()
                        submitLockedAction(["action": "knock"])
                    }
                    .buttonStyle(RollingGreenPrimaryButtonStyle(compact: compact))
                    .disabled(isActionLocked)
                } else if let targetID = primedRingCardID, state.legal.drawFromCircle {
                    Button("Draw this card") {
                        commitDrawRing(cardID: targetID)
                    }
                    .buttonStyle(RollingGreenPrimaryButtonStyle(compact: compact))
                    .disabled(isActionLocked)
                } else if primedDiscard, let top = state.discardTop, state.legal.drawFromDiscard {
                    Button("Take \(RollingGreenRingMath.rgCardText(top))") {
                        commitDrawDiscard()
                    }
                    .buttonStyle(RollingGreenPrimaryButtonStyle(compact: compact))
                    .disabled(isActionLocked)
                } else if !selectedCardIDs.isEmpty {
                    let picked = selectedCardsInOrder
                    if isValidGroupSelection {
                        Button("Lay down \(picked.count)") {
                            commitLayDown(picked)
                        }
                        .buttonStyle(RollingGreenPrimaryButtonStyle(compact: compact))
                        .disabled(isActionLocked)
                    } else if state.legal.discard && picked.count == 1, let single = picked.first {
                        Button("Discard \(RollingGreenRingMath.rgCardText(single))") {
                            commitDiscard(single)
                        }
                        .buttonStyle(RollingGreenPrimaryButtonStyle(compact: compact))
                        .disabled(isActionLocked)
                    }
                }
            }
            .padding(.horizontal, isShort ? 8 : 10)
            .padding(.vertical, isShort ? 5 : 6)
            .background(HousePalette.well.opacity(0.88), in: Capsule(style: .circular))
            .overlay(Capsule(style: .circular).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
            .shadow(color: Color.black.opacity(0.40), radius: 12, y: 4)
            .padding(.bottom, isShort ? 6 : 10)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hasFloatingCommitBar)
        }
    }
}

// MARK: - Held Hand Card (Gold Selection Border + Upward Swipe Commit)

private struct RollingGreenHandCardView: View {
    let card: WireCard
    let prefs: PersonalPrefs
    let cardWidth: CGFloat
    let isSelected: Bool
    let isInteractive: Bool
    let canSwipeUp: Bool
    let isJustDrawn: Bool
    let liftAmount: CGFloat
    let onTap: () -> Void
    let onSwipeUp: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var isGestureActive = false
    @State private var dragOffset: CGFloat = 0
    @State private var isSwipingUp = false

    private var cardHeight: CGFloat { cardWidth * 1.404 }
    private var cornerRadius: CGFloat { max(5, cardWidth * 0.096) }

    private func isUpwardDominant(_ t: CGSize) -> Bool {
        -t.height > abs(t.width) * 1.15 && t.height < -14
    }

    private func commitsSwipe(_ t: CGSize) -> Bool {
        -t.height > max(36, abs(t.width) * 1.15)
    }

    var body: some View {
        let highlighted = isSelected || (canSwipeUp && isSwipingUp && -dragOffset > 30)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        let visual = PlayingCardView(
            card: card.toPitchCard(),
            prefs: prefs,
            size: .hand,
            displayMode: .fanSideIndex,
            isPlayable: false,
            isDimmed: false,
            isSelected: false,
            explicitWidth: cardWidth,
            mirrorIndexRight: prefs.handedness == .left,
            useWarmStock: true,
            handTone: nil,
            directionalShadowX: prefs.handedness == .left ? 4 : -4
        )
        .overlay {
            if highlighted {
                shape
                    .strokeBorder(RollingGreenPalette.darkSelectionRim, lineWidth: 2.5)
                    .overlay(
                        shape
                            .inset(by: -1.7)
                            .stroke(RollingGreenPalette.gold, lineWidth: 3.4)
                    )
            }
        }
        .shadow(
            color: highlighted ? Color.black.opacity(0.55) : .clear,
            radius: highlighted ? 12 : 0,
            y: highlighted ? 7 : 0
        )

        Group {
            if isInteractive {
                Button(action: onTap) {
                    visual
                        .contentShape(Rectangle())
                }
                .buttonStyle(DirectTableButtonStyle())
                .accessibilityLabel(card.accessibleName + (isJustDrawn ? ", just drawn" : ""))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .highPriorityGesture(
                    DragGesture(minimumDistance: 12, coordinateSpace: .global)
                        .updating($isGestureActive) { _, active, _ in active = true }
                        .onChanged { value in
                            let t = value.translation
                            if isUpwardDominant(t) {
                                isSwipingUp = true
                                dragOffset = max(-64, t.height)
                            } else if isSwipingUp {
                                if t.height < -6 && -t.height > abs(t.width) * 0.85 {
                                    dragOffset = max(-64, t.height)
                                } else {
                                    isSwipingUp = false
                                    withAnimation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.82)) {
                                        dragOffset = 0
                                    }
                                }
                            }
                        }
                        .onEnded { value in
                            let shouldCommit = isSwipingUp && commitsSwipe(value.translation)
                            isSwipingUp = false
                            if shouldCommit {
                                dragOffset = 0
                                onSwipeUp()
                            } else {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.82)) {
                                    dragOffset = 0
                                }
                            }
                        },
                    including: canSwipeUp ? .all : .subviews
                )
                .onChange(of: isGestureActive) { _, active in
                    if !active && (isSwipingUp || dragOffset != 0) {
                        isSwipingUp = false
                        withAnimation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.82)) {
                            dragOffset = 0
                        }
                    }
                }
            } else {
                visual
                    .accessibilityLabel(card.accessibleName)
            }
        }
        .offset(y: (isSelected ? -liftAmount : 0) + (canSwipeUp ? dragOffset : 0))
        .frame(width: cardWidth, height: cardHeight, alignment: .bottom)
    }
}

// MARK: - Full-Size Laid-Down Group & Revealed Hand Inspector Sheet

private struct RollingGreenGroupInspectSheet: View {
    let seatName: String
    let isSelf: Bool
    let melds: [RollingGreenMeldWire]
    let revealedHand: [WireCard]
    let roundRank: Int
    let roundScore: Int?
    let prefs: PersonalPrefs
    @Environment(\.dismiss) private var dismiss

    private var title: String {
        isSelf ? "Your cards" : "\(seatName)’s cards"
    }

    private var remainingPoints: Int {
        roundScore ?? RollingGreenValidation.handPenalty(revealedHand, roundRank: roundRank)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(title)
                    .font(.system(.title2, design: .serif, weight: .bold))
                    .foregroundStyle(RollingGreenPalette.cream)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Button("Done") {
                    HouseHaptics.light()
                    dismiss()
                }
                .buttonStyle(RollingGreenSecondaryButtonStyle(compact: true))
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 14)

            Divider().overlay(HousePalette.chromeHairline)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if !melds.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Laid down")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(RollingGreenPalette.subtleSage)
                            ForEach(melds) { meld in
                                cardSpread(meld.cards)
                            }
                        }
                    }

                    if !revealedHand.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Still in hand · \(remainingPoints) \(remainingPoints == 1 ? "pt" : "pts")")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(RollingGreenPalette.gold)
                            cardSpread(revealedHand)
                            let mult = RollingGreenValidation.roundMultiplier(for: roundRank)
                            let sumTerms = revealedHand.map { "\(RollingGreenValidation.cardPenalty($0, roundRank: roundRank))" }.joined(separator: " + ")
                            let formula = mult > 1
                                ? (revealedHand.count > 1 ? "(\(sumTerms)) × \(mult) = \(remainingPoints)" : "\(sumTerms) × \(mult) = \(remainingPoints)")
                                : (revealedHand.count > 1 ? "\(sumTerms) = \(remainingPoints)" : "\(remainingPoints) \(remainingPoints == 1 ? "pt" : "pts")")
                            Text(formula)
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(RollingGreenPalette.cream.opacity(0.88))
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(RollingGreenPalette.inspectSheetBg.ignoresSafeArea())
        .environment(\.equalPitchJokers, true)
        #if os(iOS)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        #endif
    }

    private func cardSpread(_ cards: [WireCard]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(cards) { card in
                    PlayingCardView(
                        card: card.toPitchCard(),
                        prefs: prefs,
                        size: .table,
                        explicitWidth: 78,
                        useWarmStock: true
                    )
                }
            }
            .padding(.vertical, 4)
        }
    }
}
