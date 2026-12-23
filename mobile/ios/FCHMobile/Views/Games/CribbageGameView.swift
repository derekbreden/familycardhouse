import SwiftUI
import FCHMobileCore

// MARK: - Brand Cribbage Table Tokens

private enum CribbageBrandTone {
    static let ivory = Color(red: 1.0, green: 248.0 / 255.0, blue: 231.0 / 255.0)               // #FFF8E7
    static let sideLabel = Color(red: 225.0 / 255.0, green: 236.0 / 255.0, blue: 223.0 / 255.0) // #E1ECDF
    static let gold = Color(red: 1.0, green: 218.0 / 255.0, blue: 136.0 / 255.0)                // #FFDA88
    static let scoredGold = Color(red: 1.0, green: 217.0 / 255.0, blue: 109.0 / 255.0)          // #FFD96D
    static let scoredGoldEdge = Color(red: 195.0 / 255.0, green: 137.0 / 255.0, blue: 41.0 / 255.0) // #C38929
    static let rimBlue = Color(red: 76.0 / 255.0, green: 183.0 / 255.0, blue: 1.0)              // #4CB7FF
    static let playTabFill = Color(red: 210.0 / 255.0, green: 239.0 / 255.0, blue: 1.0)         // #D2EFFF
    static let playTabInk = Color(red: 8.0 / 255.0, green: 57.0 / 255.0, blue: 90.0 / 255.0)    // #08395A
    static let playTabRed = Color(red: 163.0 / 255.0, green: 23.0 / 255.0, blue: 36.0 / 255.0)  // #A31724
    static let rimShadow = Color(red: 4.0 / 255.0, green: 64.0 / 255.0, blue: 105.0 / 255.0)    // #044069
    static let feltShade = Color(red: 1.0 / 255.0, green: 30.0 / 255.0, blue: 33.0 / 255.0)     // #011E21
    static let feltTextShadow = Color(red: 6.0 / 255.0, green: 41.0 / 255.0, blue: 31.0 / 255.0).opacity(0.45)

    static func playTabSuitColor(_ suit: PlayingSuit, highContrast: Bool) -> Color {
        if highContrast {
            switch suit {
            case .hearts: return playTabRed
            case .diamonds: return Color(red: 16.0 / 255.0, green: 68.0 / 255.0, blue: 148.0 / 255.0)
            case .clubs: return Color(red: 14.0 / 255.0, green: 92.0 / 255.0, blue: 52.0 / 255.0)
            case .spades: return playTabInk
            }
        }
        return suit.isRedStandard ? playTabRed : playTabInk
    }
}

/// Brand-redesigned Cribbage table on iOS/iPadOS:
/// - Always-present video frames (`TableSeatPod`) for every seated chair (peers & self)
/// - Lacquered honey-birch curved U-turn Cribbage board ("Round the bend") with 3D leaping pegs
/// - Calm felt-integrated Georgia `Count` typography + italic gold scoring callouts
/// - Quiet borderless `• Your turn` cue alongside the held hand
/// - Unified `#4CB7FF` unbroken continuous border enclosing BOTH the lighter `#D2EFFF` Play tab
///   and the primed card face (tap-tap + upward swipe, `DirectTableButtonStyle`)
/// - Paced animated Show counting ("Three kings for six") with warm `#FFD96D` gold subset highlights
///   while preserving `count_aloud` manual claiming & Muggins 100%.
struct CribbageGameView: View {
    @Environment(\.tableSeats) private var tableSeats
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
    @State private var over31Hint: String? = nil
    @State private var claimedPoints: Int = 0
    @State private var showPegLogSheet = false
    @GestureState private var holdingScore = false
    @State private var submittedVersion: UInt64? = nil
    @State private var inspectedShowIndex: Int? = nil
    @State private var highlightedComboKey: String? = nil

    // Paced animated Show walkthrough state
    @State private var pacingShowKey: String? = nil
    @State private var pacingBeatIndex: Int? = nil
    @State private var userLockedInspection: Bool = false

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

    private var isAnyOverlayOpen: Bool {
        showPegLogSheet || holdingScore || (menuExtras?.isOverlayPresented ?? false)
    }

    private var nextDealerHeadline: String {
        let nextHand = state.handNumber + 1
        let nextSeat: String
        if !state.seats.isEmpty {
            let dealerIdx = state.dealer.flatMap { state.seats.firstIndex(of: $0) }
            let nextIdx = dealerIdx.map { ($0 + 1) % state.seats.count } ?? 0
            nextSeat = state.seats[nextIdx]
        } else {
            nextSeat = seatID
        }
        return nextSeat == seatID
            ? "You deal Hand \(nextHand)"
            : "\(tableSeats.displayName(nextSeat, selfSeatID: seatID)) deals Hand \(nextHand)"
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

    private var quietTurnCueText: String {
        switch snapshot.phase {
        case "cut_for_dealer": return "Your cut"
        case "discard_to_crib": return "To crib"
        case "cut_starter": return "Cut deck"
        case "show": return "Your count"
        default: return "Your turn"
        }
    }

    static func trackPegColor(for index: Int) -> Color {
        CribbageTrackTone.forIndex(index).chairDot
    }

    private func pegDotColor(for seat: String) -> Color {
        if let idx = state.tracks.firstIndex(where: { $0.members.contains(seat) }) {
            return Self.trackPegColor(for: idx)
        }
        return seat == seatID ? Self.trackPegColor(for: 1) : Self.trackPegColor(for: 0)
    }

    private var showResetKey: String {
        "\(state.handNumber)|\(snapshot.phase)|\(state.currentShow?.owner ?? "")|\(state.currentShow?.isCrib ?? false)"
    }

    private var pacedShowTrigger: String {
        guard state.rules.scoringMode == "verified_auto", !state.scoredShows.isEmpty else { return "" }
        guard snapshot.phase == "show" || snapshot.phase == "hand_summary" || snapshot.finished else { return "" }
        let idx = state.scoredShows.count - 1
        let latest = state.scoredShows[idx]
        return "\(state.handNumber)|\(snapshot.phase)|\(idx)|\(latest.owner)|\(latest.isCrib)|\(latest.awardedPoints)"
    }

    private func commitPegCard(_ card: WireCard) {
        guard snapshot.phase == "pegging",
              isMyTurn,
              !isActionLocked,
              state.legal.playableCardIDs.contains(card.id)
        else { return }
        inspectedCardID = nil
        over31Hint = nil
        submittedVersion = snapshot.version
        HouseHaptics.medium()
        onAction(["action": "play_card", "card_id": .from(card.id)])
    }

    private func noteOver31CardTap(_ card: WireCard) {
        if inspectedCardID != nil {
            inspectedCardID = nil
        }
        guard snapshot.phase == "pegging", isMyTurn, !isActionLocked else {
            over31Hint = nil
            return
        }
        if let rank = card.rank {
            let projected = state.runningCount + rank.pipValueAceLow
            if projected > 31 {
                over31Hint = "\(CribbageShowNarrator.rankSingularTitle(rank)) makes \(projected)"
                return
            }
        }
        over31Hint = nil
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
                        if over31Hint != nil {
                            over31Hint = nil
                        }
                        if highlightedComboKey != nil || userLockedInspection {
                            highlightedComboKey = nil
                            userLockedInspection = false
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
        .task(id: pacedShowTrigger) {
            await runPacedShowWalkthrough()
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
            over31Hint = nil
        }
        .onChange(of: state.runningCount) { _, _ in
            inspectedCardID = nil
            over31Hint = nil
        }
        .onChange(of: snapshot.phase) { _, _ in
            selectedDiscardIDs.removeAll()
            inspectedCardID = nil
            over31Hint = nil
            inspectedShowIndex = nil
            highlightedComboKey = nil
            pacingShowKey = nil
            pacingBeatIndex = nil
            userLockedInspection = false
        }
        .onChange(of: state.handNumber) { _, _ in
            selectedDiscardIDs.removeAll()
            inspectedCardID = nil
            over31Hint = nil
            inspectedShowIndex = nil
            highlightedComboKey = nil
            pacingShowKey = nil
            pacingBeatIndex = nil
            userLockedInspection = false
        }
        .onChange(of: state.scoredShows.count) { _, newCount in
            if newCount > 0 {
                inspectedShowIndex = newCount - 1
                highlightedComboKey = nil
                userLockedInspection = false
            }
        }
        .onChange(of: showResetKey) { _, _ in
            claimedPoints = 0
        }
    }

    @MainActor
    private func runPacedShowWalkthrough() async {
        guard !pacedShowTrigger.isEmpty,
              !reduceMotion,
              !userLockedInspection,
              let idx = state.scoredShows.indices.last
        else {
            pacingShowKey = nil
            pacingBeatIndex = nil
            return
        }

        let latest = state.scoredShows[idx]
        let narration = CribbageShowNarrator.narrate(latest)
        guard !narration.beats.isEmpty else {
            pacingShowKey = nil
            pacingBeatIndex = nil
            return
        }

        let targetKey = showKey(for: latest, index: idx)
        try? await Task.sleep(for: .milliseconds(260))
        guard !Task.isCancelled, !userLockedInspection else { return }

        for beatIdx in narration.beats.indices {
            guard !Task.isCancelled, !userLockedInspection else { break }
            withAnimation(.easeInOut(duration: 0.24)) {
                pacingShowKey = targetKey
                pacingBeatIndex = beatIdx
            }
            try? await Task.sleep(for: .milliseconds(1180))
        }

        guard !Task.isCancelled, !userLockedInspection else { return }
        withAnimation(.easeInOut(duration: 0.28)) {
            pacingShowKey = nil
            pacingBeatIndex = nil
        }
    }

    private func showKey(for scored: CribbageScoredShowWire, index: Int) -> String {
        "\(snapshot.phase)_\(index)_\(scored.owner)_\(scored.isCrib)"
    }

    private func postCribbageToast() {
        guard let toastCenter else { return }
        switch snapshot.phase {
        case "discard_to_crib":
            if state.handNumber == 1, !state.lastCutResult.isEmpty {
                let pieces = state.lastCutResult.map { rec in
                    "\(tableSeats.displayName(rec.seat, selfSeatID: seatID)) \(rec.card.displayShortLabel)"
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
                let callout = CribbagePegCalloutFormatter.format(
                    reasons: residue.reasons,
                    runningCount: residue.count,
                    points: residue.points
                ) ?? "Count \(residue.count)"
                toastCenter.post(
                    key: "crib:res:\(state.handNumber):\(residue.winnerSeat):\(residue.count):\(residue.plays.count)",
                    title: "\(who) · \(callout)",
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

    // MARK: - Active Full-Bleed Cribbage Parlor Table (Uniform Max Videos: Wide Wings / Portrait Grid)

    private func cribbageSeatPod(seat: String, videoSize: CGSize, compact: Bool) -> some View {
        let isLocal = seat == seatID
        let isActive = isLocal ? isMyTurn : snapshot.activeSeats.contains(seat)
        let isDealer = state.dealer == seat
        let callout: SeatCallout? = isLocal
            ? ((isDealer && state.cribCount == 0) ? .subtle("Your crib") : nil)
            : opponentCallout(for: seat)
        return VStack(spacing: 4) {
            TableSeatPod(
                name: tableSeats.displayName(seat, selfSeatID: seatID),
                videoState: isLocal
                    ? presence.selfVideoState(isActiveTurn: isActive)
                    : presence.videoState(for: seat, isActiveTurn: isActive),
                seatID: seat,
                isSelf: isLocal,
                cardCount: isLocal ? nil : state.handCounts[seat],
                isActiveTurn: isActive,
                turnLabel: isLocal ? myTurnLabel : activeTurnLabel,
                beaconDirection: .down,
                isDealer: isDealer,
                accentRing: pegDotColor(for: seat),
                callout: callout,
                calloutPlacement: .below,
                compact: compact,
                videoSize: videoSize
            )
            if isDealer && state.cribCount > 0 {
                cribPileToken(owner: seat, compact: compact)
            }
        }
    }

    private func activeCribbageTable(size: CGSize, profile: TableLayoutProfile) -> some View {
        let allSeats = opponents + [seatID]
        let isWinged = size.width >= 900 && size.height >= 520

        if isWinged {
            let leftSeats: [String]
            let rightSeats: [String]
            switch allSeats.count {
            case 2:
                leftSeats = [seatID]
                rightSeats = opponents
            case 3:
                leftSeats = [opponents[0], seatID]
                rightSeats = [opponents[1]]
            default:
                leftSeats = [opponents[0], seatID]
                rightSeats = Array(opponents.dropFirst(1))
            }
            let maxRows = CGFloat(max(1, max(leftSeats.count, rightSeats.count)))
            let maxWByH = floor((size.height - 80 - (maxRows - 1) * 20) / maxRows) * (4.0 / 3.0)
            let camW = max(176, min(272, floor(size.width * 0.215), floor(maxWByH)))
            let camSize = CGSize(width: camW, height: round(camW * 0.75))
            let centerW = max(320, size.width - (camW + 24) * 2)

            return AnyView(
                HStack(spacing: 14) {
                    VStack(spacing: 16) {
                        ForEach(leftSeats, id: \.self) { seat in
                            Spacer(minLength: 0)
                            cribbageSeatPod(seat: seat, videoSize: camSize, compact: false)
                            Spacer(minLength: 0)
                        }
                    }
                    .frame(width: camW + 10)
                    .padding(.leading, 12)

                    VStack(spacing: 10) {
                        tappableWoodBoard(profile: profile)
                            .padding(.top, 6)

                        centerCribbagePlayFelt(tableWidth: centerW, profile: profile)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        VStack(spacing: 6) {
                            if isMyTurn && !isActionLocked {
                                quietYourTurnCue(compact: false)
                            }
                            cribbageHandFan(availableWidth: centerW - 12, profile: profile)
                        }
                        .padding(.bottom, 10)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    VStack(spacing: 16) {
                        ForEach(rightSeats, id: \.self) { seat in
                            Spacer(minLength: 0)
                            cribbageSeatPod(seat: seat, videoSize: camSize, compact: false)
                            Spacer(minLength: 0)
                        }
                    }
                    .frame(width: camW + 10)
                    .padding(.trailing, 12)
                }
            )
        } else {
            let cols = allSeats.count == 3 ? 3 : 2
            let rows = (allSeats.count + cols - 1) / cols
            let gapX: CGFloat = profile.isCompact ? 10 : 16
            let camW = min(profile.isCompact ? 178 : 260, floor((size.width - 20 - gapX * CGFloat(cols - 1)) / CGFloat(cols)))
            let maxH: CGFloat = profile.isCompact
                ? (rows > 1 ? min(112, size.height * 0.132) : min(130, size.height * 0.155))
                : min(186, round(camW * 0.72))
            let camSize = CGSize(width: camW, height: max(84, maxH))
            let gridCols = Array(repeating: GridItem(.fixed(camW), spacing: gapX), count: cols)

            return AnyView(
                VStack(spacing: profile.isCompact ? 6 : 12) {
                    tappableWoodBoard(profile: profile)
                        .padding(.horizontal, profile.isWide ? 24 : 8)
                        .padding(.top, profile.isCompact ? 2 : 6)

                    LazyVGrid(columns: gridCols, spacing: profile.isCompact ? 10 : 14) {
                        ForEach(allSeats, id: \.self) { seat in
                            cribbageSeatPod(seat: seat, videoSize: camSize, compact: profile.isCompact)
                        }
                    }
                    .padding(.horizontal, 8)

                    centerCribbagePlayFelt(tableWidth: size.width, profile: profile)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    VStack(spacing: 4) {
                        if isMyTurn && !isActionLocked {
                            quietYourTurnCue(compact: profile.isCompact)
                        }
                        cribbageHandFan(availableWidth: size.width - 12, profile: profile)
                    }
                    .padding(.bottom, profile.isWide ? 14 : 6)
                }
            )
        }
    }

    // MARK: - Compact iPhone Landscape Table (`size.height < 470 && width > height`)

    private func phoneLandscapeCribbageTable(size: CGSize, profile: TableLayoutProfile) -> some View {
        let dealerIsOpponent = state.dealer != nil && state.dealer != seatID
        let fanBudgetWidth = max(180, size.width - 340)

        return VStack(spacing: 3) {
            // Top Row: Opponents + Lacquered Wood Board side-by-side
            HStack(alignment: .center, spacing: 10) {
                HStack(spacing: 6) {
                    ForEach(opponents, id: \.self) { opp in
                        let isActive = snapshot.activeSeats.contains(opp)
                        HStack(spacing: 5) {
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
                                horizontalCompact: true,
                                videoSize: CGSize(width: 92, height: 60)
                            )
                            if dealerIsOpponent && state.dealer == opp && state.cribCount > 0 {
                                cribPileToken(owner: opp, compact: true)
                            }
                        }
                    }
                }

                tappableWoodBoard(profile: profile)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 10)
            .padding(.top, 2)

            // Center Felt Stage
            centerCribbagePlayFelt(tableWidth: size.width, profile: profile)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Bottom Horizontal Row: Compact Self-Chair + Crib + Hand Fan + Quiet `• Your turn`
            HStack(alignment: .bottom, spacing: 10) {
                if prefs.handedness == .left {
                    if isMyTurn && !isActionLocked {
                        quietYourTurnCue(compact: true)
                            .padding(.bottom, 8)
                    }
                    Spacer(minLength: 4)
                    cribbageHandFan(availableWidth: fanBudgetWidth, profile: profile)
                    Spacer(minLength: 4)
                    landscapeSelfChair
                } else {
                    landscapeSelfChair
                    Spacer(minLength: 4)
                    cribbageHandFan(availableWidth: fanBudgetWidth, profile: profile)
                    Spacer(minLength: 4)
                    if isMyTurn && !isActionLocked {
                        quietYourTurnCue(compact: true)
                            .padding(.bottom, 8)
                    }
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
                horizontalCompact: true,
                videoSize: CGSize(width: 92, height: 60)
            )
            if state.dealer == seatID && state.cribCount > 0 {
                cribPileToken(owner: seatID, compact: true)
            }
        }
    }

    /// Brand's calm, borderless `• Your turn` cue sitting directly on the felt beside your hand.
    private func quietYourTurnCue(compact: Bool) -> some View {
        HStack(spacing: compact ? 5 : 6.5) {
            Circle()
                .fill(CribbageBrandTone.gold)
                .frame(width: compact ? 8 : 10, height: compact ? 8 : 10)
                .overlay(
                    Circle()
                        .stroke(CribbageBrandTone.gold.opacity(0.24), lineWidth: 2.5)
                )
                .shadow(color: Color(red: 41.0 / 255.0, green: 28.0 / 255.0, blue: 10.0 / 255.0).opacity(0.45), radius: 1.5, y: 0.5)
            Text(quietTurnCueText)
                .font(.system(size: compact ? 13.5 : 16, weight: .semibold))
                .foregroundStyle(CribbageBrandTone.gold)
                .shadow(color: CribbageBrandTone.feltTextShadow, radius: 3, y: 1)
                .lineLimit(1)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    // MARK: - Cribbage Hand Fan (Unified `#4CB7FF` Lighter-Face Play Tab vs. Multi-Select Crib Discard)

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
            let activePrimedID: UInt32? = {
                guard canPegNow, let id = inspectedCardID, playableSet.contains(id) else { return nil }
                return id
            }()
            CribbagePeggingHandFan(
                cards: orderedHand,
                prefs: prefs,
                profile: profile,
                availableWidth: availableWidth,
                playableIDs: playableSet,
                primedCardID: activePrimedID,
                onPrimeCard: { card in
                    guard canPegNow, playableSet.contains(card.id) else { return }
                    over31Hint = nil
                    HouseHaptics.selection()
                    inspectedCardID = card.id
                },
                onCommitCard: { card in
                    commitPegCard(card)
                },
                onInertCardTap: { card in
                    noteOver31CardTap(card)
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

    private func tappableWoodBoard(profile: TableLayoutProfile) -> some View {
        Button {
            HouseHaptics.light()
            showPegLogSheet = true
        } label: {
            CribbageWoodBoardView(
                tracks: state.tracks,
                targetScore: state.rules.targetScore,
                selfSeatID: seatID,
                compact: profile.isCompact,
                landscapeCompact: profile.isPhoneLandscape
            )
            .contentShape(RoundedRectangle(cornerRadius: profile.isCompact ? 10 : 14, style: .continuous))
        }
        .buttonStyle(DirectTableButtonStyle())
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

    /// Physical Stock Deck with the Cut Starter card sitting cleanly ON TOP of the stock.
    private func stockDeckWithStarter(
        profile: TableLayoutProfile,
        highlightedStarterIDs: Set<UInt32> = [],
        dimStarter: Bool = false
    ) -> some View {
        let cardW: CGFloat = profile.isPhoneLandscape ? 46 : (profile.isCompact ? 54 : 72)
        let starterLit = state.starter.map { highlightedStarterIDs.contains($0.id) } ?? false
        return VStack(spacing: 3.5) {
            ZStack {
                CardBackView(width: cardW)
                    .offset(x: -3, y: 3)
                CardBackView(width: cardW)
                if let starter = state.starter {
                    cribbageShowCardFace(
                        card: starter,
                        width: cardW,
                        isGoldLit: starterLit,
                        isShaded: dimStarter && !starterLit
                    )
                    .offset(x: 4, y: -4)
                }
            }
            Text(state.starter != nil ? "Starter" : "Deck (\(state.deckCount))")
                .font(.system(size: profile.isCompact ? 11 : 13, weight: .semibold))
                .foregroundStyle(CribbageBrandTone.sideLabel)
                .shadow(color: CribbageBrandTone.feltTextShadow, radius: 3, y: 1)
        }
    }

    /// Physical face-down Crib pile placed beside the Dealer's chair, showing whose crib it is.
    private func cribPileToken(owner: String, compact: Bool) -> some View {
        let ownerName = owner == seatID ? "You" : tableSeats.displayName(owner, selfSeatID: seatID)
        let cribFloor = CGFloat(PlayerName.fontSize(for: ownerName))
        let cribSize = CGFloat(PlayerName.displayFontSize(for: ownerName, preferred: compact ? 11 : 12.5))
        let cribLabel = tableSeats.possessive(owner, selfSeatID: seatID, noun: "crib")
        let labelText = state.cribCount == 4 ? cribLabel : "\(cribLabel) (\(state.cribCount))"
        return VStack(spacing: 3) {
            ZStack {
                ForEach(0..<min(4, max(1, state.cribCount)), id: \.self) { i in
                    CardBackView(width: compact ? 32 : 44)
                        .rotationEffect(.degrees(Double(i - 1) * 4))
                        .offset(x: CGFloat(i) * 2.5, y: CGFloat(-i) * 1.2)
                }
            }
            Text(labelText)
                .font(.system(size: cribSize, weight: .semibold))
                .foregroundStyle(CribbageBrandTone.sideLabel)
                .shadow(color: CribbageBrandTone.feltTextShadow, radius: 3, y: 1)
                .lineLimit(1)
                .minimumScaleFactor(cribFloor / cribSize)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    /// Pegging Stream: Stock/Starter on left, owner-offset played cards across center with adaptive
    /// step sizing, and Brand's calm felt-integrated Georgia `Count` + italic gold callout on the right.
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
        let hPadding: CGFloat = profile.isCompact ? 8 : 14
        let rowSpacing: CGFloat = profile.isCompact ? 8 : 22
        let stockFootprint: CGFloat = profile.isPhoneLandscape ? 54 : (profile.isCompact ? 62 : 79)
        let countColumnWidth: CGFloat = profile.isPhoneLandscape ? 66 : (profile.isCompact ? 76 : 112)
        let availableWidth = max(cardW + 24, tableWidth - (hPadding * 2) - (rowSpacing * 2) - stockFootprint - countColumnWidth)
        let overlapStep: CGFloat = {
            guard playCount > 1 else { return baseOverlapStep }
            let adaptive = floor((availableWidth - cardW) / CGFloat(playCount - 1))
            return min(baseOverlapStep, max(12, adaptive))
        }()
        let streamW = cardW + CGFloat(max(0, playCount - 1)) * overlapStep
        let needsHorizontalScroll = streamW > availableWidth + 1

        // Calm felt Count state: live running count or resting residue beat + italic gold callout
        let displayedCount: Int = {
            if !state.peggingPile.isEmpty { return state.runningCount }
            if let residue, !residue.plays.isEmpty { return residue.count }
            return state.runningCount
        }()
        let countCallout: (text: String?, isScored: Bool) = {
            if let over31Hint {
                return (over31Hint, false)
            }
            if !state.peggingPile.isEmpty, let last = state.peggingLog.last, last.pointsScored > 0 {
                let text = CribbagePegCalloutFormatter.format(
                    reasons: last.reasons,
                    runningCount: last.runningCount,
                    points: last.pointsScored
                )
                return (text, true)
            }
            if state.peggingPile.isEmpty, let residue, !residue.plays.isEmpty {
                let text = CribbagePegCalloutFormatter.format(
                    reasons: residue.reasons,
                    runningCount: residue.count,
                    points: residue.points
                )
                return (text, residue.points > 0)
            }
            return (nil, false)
        }()

        return VStack(spacing: profile.isPhoneLandscape ? 4 : (profile.isCompact ? 8 : 10)) {
            HStack(alignment: .center, spacing: rowSpacing) {
                stockDeckWithStarter(profile: profile)

                // Owner-offset played cards stream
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
                            .opacity(0.84)
                        if needsHorizontalScroll {
                            ScrollView(.horizontal, showsIndicators: false) { stack }
                                .frame(maxWidth: availableWidth)
                        } else {
                            stack
                        }
                    } else {
                        Color.clear
                            .frame(minWidth: profile.isCompact ? 84 : 160, minHeight: 1, maxHeight: 1)
                    }
                }
                .frame(maxWidth: availableWidth)

                // Brand's calm felt-integrated Count typography (ZERO box, ZERO border, ZERO "of 31")
                feltCountReadout(
                    value: displayedCount,
                    detail: countCallout.text,
                    isScored: countCallout.isScored,
                    profile: profile
                )
                .frame(width: countColumnWidth)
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

    /// Felt-integrated serif `Count` + large Georgia tabular numeral + italic gold scoring callout.
    private func feltCountReadout(
        value: Int,
        detail: String?,
        isScored: Bool,
        profile: TableLayoutProfile
    ) -> some View {
        let labelSize: CGFloat = profile.isPhoneLandscape ? 12 : (profile.isCompact ? 13.5 : 17)
        let numeralSize: CGFloat = profile.isPhoneLandscape ? 36 : (profile.isCompact ? 46 : 66)
        let detailSize: CGFloat = profile.isPhoneLandscape ? 11.5 : (profile.isCompact ? 13 : 16.5)

        return VStack(spacing: 0) {
            Text("Count")
                .font(.custom("Georgia", size: labelSize))
                .foregroundStyle(CribbageBrandTone.ivory.opacity(0.90))
                .shadow(color: CribbageBrandTone.feltTextShadow, radius: 3, y: 1)

            Text("\(value)")
                .font(.custom("Georgia", size: numeralSize).monospacedDigit())
                .tracking(-1.2)
                .foregroundStyle(isScored ? CribbageBrandTone.gold : CribbageBrandTone.ivory)
                .shadow(color: CribbageBrandTone.feltTextShadow, radius: 4, y: 1.5)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(.custom("Georgia-Italic", size: detailSize))
                    .foregroundStyle(CribbageBrandTone.gold)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .shadow(color: CribbageBrandTone.feltTextShadow, radius: 3, y: 1)
                    .padding(.top, 1)
                    .transition(reduceMotion ? .identity : .opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: detail)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(detail.map { "Count \(value), \($0)" } ?? "Count \(value)")
    }

    private func peggingCardStrip(plays: [CribbagePegPlayCardWire], cardW: CGFloat, step: CGFloat) -> some View {
        let count = plays.count
        let streamW = cardW + CGFloat(max(0, count - 1)) * step
        let tilts: [Double] = [-3.6, 2.4, -1.8, -2.8, 3.4, 2.0]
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
                .rotationEffect(.degrees(tilts[idx % tilts.count]))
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
        let slices = profile.isCompact ? 9 : 13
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
        let mid = Double(slices - 1) / 2.0
        let cutCardW: CGFloat = profile.isPhoneLandscape ? 42 : (profile.isCompact ? 50 : 62)

        return VStack(spacing: profile.isPhoneLandscape ? 8 : 12) {
            if !shownCuts.isEmpty {
                HStack(spacing: profile.isCompact ? 10 : 16) {
                    ForEach(Array(shownCuts.enumerated()), id: \.offset) { _, cut in
                        VStack(spacing: 3) {
                            PlayingCardView(
                                card: cut.card.toPitchCard(),
                                prefs: prefs,
                                size: .table,
                                explicitWidth: profile.isCompact ? 42 : 54
                            )
                            let cutName = tableSeats.displayName(cut.seat, selfSeatID: seatID)
                            let cutFloor = CGFloat(PlayerName.fontSize(for: cutName))
                            let cutSize = CGFloat(PlayerName.displayFontSize(for: cutName, preferred: 12))
                            Text(cutName)
                                .font(.system(size: cutSize, weight: .semibold))
                                .foregroundStyle(CribbageBrandTone.sideLabel)
                                .lineLimit(1)
                                .minimumScaleFactor(cutFloor / cutSize)
                        }
                    }
                }
            }

            VStack(spacing: 3) {
                Text(title)
                    .font(.custom("Georgia-Bold", size: profile.isCompact ? 18 : 22))
                    .foregroundStyle(CribbageBrandTone.ivory)
                    .shadow(color: CribbageBrandTone.feltTextShadow, radius: 3, y: 1)
                Text(subtitle)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(CribbageBrandTone.sideLabel)
            }

            HStack(spacing: profile.isPhoneLandscape ? -26 : (profile.isCompact ? -30 : -32)) {
                ForEach(0..<slices, id: \.self) { i in
                    let norm = mid > 0 ? (Double(i) - mid) / mid : 0
                    let angle = norm * (profile.isCompact ? 13.0 : 16.0)
                    let archY = CGFloat(norm * norm) * (profile.isCompact ? 10.0 : 14.0)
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
                                .shadow(color: Color.black.opacity(0.42), radius: 5, y: 3)
                        }
                        .buttonStyle(DirectTableButtonStyle())
                        .rotationEffect(.degrees(angle))
                        .offset(y: archY)
                        .accessibilityLabel("\(title), card \(i + 1) of \(slices)")
                        .accessibilityHint("Tap to cut here")
                    } else {
                        CardBackView(width: cutCardW)
                            .shadow(color: Color.black.opacity(0.32), radius: 4, y: 2)
                            .rotationEffect(.degrees(angle))
                            .offset(y: archY)
                            .opacity(0.86)
                    }
                }
            }
            .padding(.top, 6)
            .padding(.bottom, profile.isCompact ? 12 : 16)
        }
        .padding(.horizontal, 8)
    }

    // MARK: - Paced Animated Show Counting Stage + CountAloud / Muggins

    private func showCountingStage(profile: TableLayoutProfile) -> some View {
        let cardW: CGFloat = profile.isPhoneLandscape ? 46 : (profile.isCompact ? 52 : 70)
        let activeIdx: Int? = {
            guard !state.scoredShows.isEmpty else { return nil }
            if let idx = inspectedShowIndex, state.scoredShows.indices.contains(idx) {
                return idx
            }
            return state.scoredShows.count - 1
        }()

        return ScrollView(showsIndicators: false) {
            VStack(spacing: profile.isPhoneLandscape ? 6 : (profile.isCompact ? 10 : 14)) {
                if let show = state.currentShow {
                    let ownerName = show.owner == seatID ? "You" : tableSeats.displayName(show.owner, selfSeatID: seatID)
                    let title = tableSeats.possessive(show.owner, selfSeatID: seatID, noun: show.isCrib ? "Crib" : "Hand")
                    let titleSize = CGFloat(PlayerName.displayFontSize(for: ownerName, preferred: profile.isCompact ? 16 : 20))
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.custom("Georgia-Bold", size: titleSize))
                            .foregroundStyle(CribbageBrandTone.ivory)
                            .shadow(color: CribbageBrandTone.feltTextShadow, radius: 3, y: 1)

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
                                    cribbageShowCardFace(
                                        card: item.card,
                                        width: cardW,
                                        isGoldLit: false,
                                        isShaded: false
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
                        countAloudClaimStepper(profile: profile)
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

                // Horizontally scrollable scored shows strip (4P has up to 5 shows: 4 hands + crib)
                if !state.scoredShows.isEmpty {
                    if state.scoredShows.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Array(state.scoredShows.enumerated()), id: \.offset) { idx, scored in
                                    let lbl = tableSeats.possessive(scored.owner, selfSeatID: seatID, noun: scored.isCrib ? "Crib" : "Hand")
                                    let isInspected = activeIdx == idx
                                    Button {
                                        guard !isInspected else { return }
                                        HouseHaptics.selection()
                                        inspectedShowIndex = idx
                                        highlightedComboKey = nil
                                        userLockedInspection = true
                                        pacingShowKey = nil
                                        pacingBeatIndex = nil
                                    } label: {
                                        HStack(spacing: 4) {
                                            Text("\(lbl) · \(scored.awardedPoints)")
                                                .font(.caption.weight(.bold).monospacedDigit())
                                            if scored.mugginsPoints > 0 {
                                                Text("· Mug +\(scored.mugginsPoints)")
                                                    .font(.caption2.weight(.heavy).monospacedDigit())
                                                    .foregroundStyle(HousePalette.alertCoral)
                                            }
                                        }
                                        .foregroundStyle(isInspected ? CribbageBrandTone.playTabInk : ScorePadPalette.inkPrimary)
                                        .padding(.horizontal, 12)
                                        .frame(minHeight: 36)
                                        .background(
                                            isInspected ? CribbageBrandTone.playTabFill : ScorePadPalette.paperTop.opacity(0.92),
                                            in: Capsule()
                                        )
                                        .overlay(
                                            Capsule().strokeBorder(
                                                isInspected ? CribbageBrandTone.rimBlue : Color.clear,
                                                lineWidth: 1.5
                                            )
                                        )
                                        .contentShape(Capsule())
                                    }
                                    .buttonStyle(RoomChoicePressStyle(isSelected: isInspected, cornerRadius: 18))
                                    .accessibilityAddTraits(isInspected ? .isSelected : [])
                                }
                            }
                            .padding(.horizontal, 4)
                        }
                    }

                    if let idx = activeIdx, state.scoredShows.indices.contains(idx) {
                        let scored = state.scoredShows[idx]
                        scoredShowBreakdownRow(
                            scored: scored,
                            showKey: showKey(for: scored, index: idx),
                            cardW: min(cardW, profile.isCompact ? 46 : 58),
                            profile: profile,
                            showCardsInline: true
                        )
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        }
    }

    private func countAloudClaimStepper(profile: TableLayoutProfile) -> some View {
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
                    .foregroundStyle(CribbageBrandTone.gold)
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
    }

    /// Brand-inspired bare-felt Show hand row:
    /// - 4 hand cards + Starter laid cleanly on the baize
    /// - Warm `#FFD96D` gold ring + gentle lift on active beat's scoring card subset
    /// - Calm `#011E21` shade on non-scoring cards during beat walkthrough or chip inspection
    /// - Plain-English callout ("Three kings for six", "Two fifteens and a pair") + tappable combo chips
    func scoredShowBreakdownRow(
        scored: CribbageScoredShowWire,
        showKey: String,
        cardW: CGFloat,
        profile: TableLayoutProfile,
        showCardsInline: Bool,
        forcedBeatIndex: Int? = nil
    ) -> some View {
        let narration = CribbageShowNarrator.narrate(scored)
        let ownerName = scored.owner == seatID ? "You" : tableSeats.displayName(scored.owner, selfSeatID: seatID)
        let rowTitle: String = {
            if scored.isCrib {
                return tableSeats.possessive(scored.owner, selfSeatID: seatID, noun: "crib")
            }
            return ownerName
        }()
        let titleSize = CGFloat(PlayerName.displayFontSize(for: ownerName, preferred: profile.isCompact ? 15.5 : 19))

        // Determine active beat: manual chip inspection wins, otherwise active paced beat, otherwise settled
        let inspectedBeat: CribbageShowBeat? = {
            if let forced = forcedBeatIndex, narration.beats.indices.contains(forced) {
                return narration.beats[forced]
            }
            for beat in narration.beats {
                if highlightedComboKey == "\(showKey)_\(beat.id)" {
                    return beat
                }
            }
            return nil
        }()
        let activePacedBeat: CribbageShowBeat? = {
            guard inspectedBeat == nil,
                  pacingShowKey == showKey,
                  let idx = pacingBeatIndex,
                  narration.beats.indices.contains(idx)
            else { return nil }
            return narration.beats[idx]
        }()
        let liveBeat = inspectedBeat ?? activePacedBeat
        let isHighlightingSubset = liveBeat != nil
        let litIDs: Set<UInt32> = liveBeat?.cardIDs ?? []

        let headerTitle = liveBeat != nil ? rowTitle : "\(rowTitle) · \(scored.awardedPoints)"
        let subtitleCallout = liveBeat?.callout ?? narration.summary

        return VStack(alignment: .leading, spacing: profile.isCompact ? 7 : 9) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(headerTitle)
                            .font(.custom("Georgia-Bold", size: titleSize))
                            .foregroundStyle(isHighlightingSubset ? CribbageBrandTone.gold : CribbageBrandTone.ivory)
                            .shadow(color: CribbageBrandTone.feltTextShadow, radius: 3, y: 1)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)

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
                    }

                    Text(subtitleCallout)
                        .font(
                            isHighlightingSubset
                                ? .custom("Georgia-Italic", size: profile.isCompact ? 13.5 : 15.5)
                                : .system(size: profile.isCompact ? 12.5 : 14, weight: .medium)
                        )
                        .foregroundStyle(isHighlightingSubset ? CribbageBrandTone.gold : CribbageBrandTone.sideLabel)
                        .shadow(color: CribbageBrandTone.feltTextShadow, radius: 2, y: 1)
                }
                Spacer(minLength: 0)
            }

            if showCardsInline {
                let ordered = CardHandOrdering.orderCribbageHand(scored.cards)
                let tilts: [Double] = [-2.5, -0.8, 0.8, 2.5]
                HStack(alignment: .center, spacing: profile.isCompact ? 4.5 : 7) {
                    ForEach(Array(ordered.enumerated()), id: \.element.id) { idx, item in
                        let lit = litIDs.contains(item.card.id)
                        cribbageShowCardFace(
                            card: item.card,
                            width: cardW,
                            isGoldLit: lit,
                            isShaded: isHighlightingSubset && !lit
                        )
                        .rotationEffect(.degrees(tilts[idx % tilts.count]))
                        .offset(y: (lit && !reduceMotion) ? -6 : 0)
                        .zIndex(lit ? 10 : Double(idx))
                    }

                    Rectangle()
                        .fill(HousePalette.hairlineStrong)
                        .frame(width: 1, height: cardW * 1.05)
                        .padding(.horizontal, profile.isCompact ? 2 : 4)

                    let starterLit = litIDs.contains(scored.starter.id)
                    VStack(spacing: 2) {
                        cribbageShowCardFace(
                            card: scored.starter,
                            width: cardW,
                            isGoldLit: starterLit,
                            isShaded: isHighlightingSubset && !starterLit
                        )
                        .rotationEffect(.degrees(3.0))
                        .offset(y: (starterLit && !reduceMotion) ? -6 : 0)
                        .zIndex(starterLit ? 10 : 5)
                    }
                }
                .padding(.top, 5)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: litIDs)
            }

            // Tappable combo chips (every beat can be inspected manually!)
            if !narration.beats.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(narration.beats) { beat in
                            let key = "\(showKey)_\(beat.id)"
                            let isPinned = highlightedComboKey == key
                            let isPacedActive = liveBeat?.id == beat.id && !isPinned
                            let active = isPinned || isPacedActive

                            Button {
                                HouseHaptics.selection()
                                if isPinned {
                                    highlightedComboKey = nil
                                    userLockedInspection = false
                                } else {
                                    userLockedInspection = true
                                    pacingShowKey = nil
                                    pacingBeatIndex = nil
                                    highlightedComboKey = key
                                }
                            } label: {
                                Text(beat.chipLabel)
                                    .font(.system(size: profile.isCompact ? 11.5 : 12.5, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(active ? HousePalette.beaconInk : CribbageBrandTone.ivory)
                                    .padding(.horizontal, 11)
                                    .frame(minHeight: 34)
                                    .background(
                                        active ? CribbageBrandTone.scoredGold : HousePalette.raised.opacity(0.90),
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule().strokeBorder(
                                            active ? CribbageBrandTone.scoredGoldEdge : HousePalette.hairlineStrong,
                                            lineWidth: active ? 1.4 : 1
                                        )
                                    )
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(TableControlButtonStyle(cornerRadius: 17))
                            .accessibilityLabel("\(beat.callout). Tap to highlight cards.")
                            .accessibilityAddTraits(isPinned ? .isSelected : [])
                        }
                    }
                }
            }
        }
    }

    /// Clean warm-stock Show card with Brand's warm gold (`#FFD96D`) subset highlight & `#011E21` shade.
    private func cribbageShowCardFace(
        card: WireCard,
        width: CGFloat,
        isGoldLit: Bool,
        isShaded: Bool
    ) -> some View {
        let radius = max(5, width * 0.088)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return CardPaperView(
            face: card.toPitchCard(),
            prefs: prefs,
            stock: .warm,
            cornerRadius: radius,
            mirrorIndexRight: false,
            reserveTopEdge: false
        )
        .frame(width: width, height: width * 1.404)
        .overlay {
            if isShaded {
                shape.fill(CribbageBrandTone.feltShade.opacity(0.32))
                    .allowsHitTesting(false)
            }
        }
        .overlay {
            shape.strokeBorder(
                isGoldLit
                    ? CribbageBrandTone.scoredGold
                    : Color(red: 28.0 / 255.0, green: 34.0 / 255.0, blue: 30.0 / 255.0).opacity(0.24),
                lineWidth: isGoldLit ? 2.8 : 0.85
            )
            .allowsHitTesting(false)
        }
        .compositingGroup()
        .shadow(
            color: isGoldLit ? CribbageBrandTone.scoredGoldEdge.opacity(0.85) : Color.black.opacity(0.32),
            radius: isGoldLit ? 0.5 : 3.5,
            x: 0,
            y: isGoldLit ? 3 : 2
        )
        .shadow(
            color: isGoldLit ? Color.black.opacity(0.42) : .clear,
            radius: isGoldLit ? 8 : 0,
            x: 0,
            y: isGoldLit ? 6 : 0
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.accessibleName)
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

    // MARK: - Hand Summary & Game Over Phase (Always-Present Video Frames + Brand Bare-Felt Shows)

    private func summaryPhase(profile: TableLayoutProfile) -> some View {
        let cardW: CGFloat = profile.isCompact ? 46 : (profile.isLandscape ? 52 : 58)
        return VStack(spacing: 0) {
            // Top Video Strip: Opponents always here; Self sits here on compact/phone, or at bottom on wide iPad!
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: profile.isWide ? 28 : 10) {
                    ForEach(opponents, id: \.self) { opp in
                        TableSeatPod(
                            name: tableSeats.displayName(opp, selfSeatID: seatID),
                            videoState: presence.videoState(for: opp, isActiveTurn: false),
                            seatID: opp,
                            isSelf: false,
                            isDealer: state.dealer == opp,
                            accentRing: pegDotColor(for: opp),
                            compact: !profile.isWide || profile.isLandscape,
                            horizontalCompact: profile.isPhoneLandscape || (profile.isCompact && opponents.count >= 3)
                        )
                    }
                    if !profile.isWide {
                        TableSeatPod(
                            name: tableSeats.displayName(seatID, selfSeatID: seatID),
                            videoState: presence.selfVideoState(isActiveTurn: false),
                            seatID: seatID,
                            isSelf: true,
                            isDealer: state.dealer == seatID,
                            accentRing: pegDotColor(for: seatID),
                            compact: true,
                            horizontalCompact: profile.isPhoneLandscape || opponents.count >= 3
                        )
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 4)
            }
            .frame(maxWidth: .infinity)

            ScrollView(showsIndicators: false) {
                VStack(spacing: profile.isCompact ? 12 : (profile.isLandscape ? 10 : 15)) {
                    if snapshot.finished || state.winnerTeam != nil {
                        let winTrack = state.tracks.first(where: { $0.teamID == state.winnerTeam })
                        let winnerNamesList: [String] = {
                            guard let members = winTrack?.members, !members.isEmpty else {
                                return [state.winnerTeam ?? "Game Over"]
                            }
                            return members.map { tableSeats.displayName($0, selfSeatID: seatID) }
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
                            HStack(spacing: 5) {
                                playerNameGroupText(
                                    winnerNamesList,
                                    separator: " & ",
                                    preferred: profile.isCompact ? 20 : 24,
                                    weight: .bold,
                                    design: .serif
                                )
                                Text("Won")
                                    .font(.custom("Georgia-Bold", size: profile.isCompact ? 20 : 24))
                            }
                            .foregroundStyle(CribbageBrandTone.ivory)
                            .shadow(color: CribbageBrandTone.feltTextShadow, radius: 3, y: 1)

                            HStack(spacing: 8) {
                                Text("Reached \(state.rules.targetScore)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(CribbageBrandTone.sideLabel)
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

                    tappableWoodBoard(profile: profile)

                    // Bare-felt Cribbage hand show with paced gold highlights + interactive chips
                    VStack(alignment: .leading, spacing: profile.isCompact ? 14 : (profile.isLandscape ? 12 : 16)) {
                        ForEach(Array(state.scoredShows.enumerated()), id: \.offset) { idx, scored in
                            scoredShowBreakdownRow(
                                scored: scored,
                                showKey: showKey(for: scored, index: idx),
                                cardW: cardW,
                                profile: profile,
                                showCardsInline: true
                            )
                        }
                    }
                    .padding(.horizontal, 4)
                    .simultaneousGesture(
                        LongPressGesture(minimumDuration: 600, maximumDistance: 24)
                            .updating($holdingScore) { pressing, state, _ in
                                state = pressing
                            }
                    )

                    if !snapshot.finished && state.legal.canNextHand {
                        BetweenHandsDealerStrip(
                            transitionKey: "crib:h\(state.handNumber):v\(snapshot.version)",
                            nextHeadline: nextDealerHeadline,
                            settleDuration: 5.0,
                            shuffleDuration: 2.2,
                            isPaused: isAnyOverlayOpen,
                            onAdvance: {
                                guard !isActionLocked else { return }
                                submittedVersion = snapshot.version
                                onAction(["action": "next_hand"])
                            }
                        )
                    } else if snapshot.finished || state.winnerTeam != nil {
                        if let restart = menuExtras?.onStartNewGame {
                            DealAgainButton(restart: restart)
                        }
                        if snapshot.finished {
                            WhileWeVisitView(compact: true)
                        }
                    }
                }
                .frame(maxWidth: 620)
                .padding(.horizontal, profile.isWide ? 22 : 12)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity)
            }

            // Wide iPad Self Video Chair anchored at bottom-left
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

// MARK: - Unified Lighter-Face Play Tab Cribbage Pegging Hand Fan

/// Renders Cribbage held cards with ONE seamless continuous `#4CB7FF` rounded frame enclosing
/// BOTH the primed card face AND the lighter ice-blue (`#D2EFFF`, ink `#08395A`) `↑ Play` tab,
/// with zero double-border gap or awkward overlap, supporting tap-tap AND upward swipe.
struct CribbagePeggingHandFan: View {
    let cards: [OrderedHandCard]
    let prefs: PersonalPrefs
    let profile: TableLayoutProfile
    let availableWidth: CGFloat
    let playableIDs: Set<UInt32>
    let primedCardID: UInt32?
    let onPrimeCard: (WireCard) -> Void
    let onCommitCard: (WireCard) -> Void
    let onInertCardTap: (WireCard) -> Void

    @State private var swipingCardID: UInt32? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isLeftHanded: Bool { prefs.handedness == .left }

    var body: some View {
        let layout = HeldHandLayout(
            gaps: cards.map(\.gapBefore),
            availableWidth: max(80, availableWidth),
            compact: profile.isCompact,
            tier: profile.isPhoneLandscape,
            leftHanded: isLeftHanded
        )
        let tabHeight: CGFloat = profile.isPhoneLandscape ? 24 : max(26, round(layout.cardWidth * 0.31))
        let liftHeight: CGFloat = profile.isPhoneLandscape ? 6 : (profile.isCompact ? 10 : 14)
        let extraTop: CGFloat = max(0, tabHeight + liftHeight - 14)
        let minCardX = layout.positions.map(\.x).min() ?? (layout.width / 2)
        let maxCardX = layout.positions.map(\.x).max() ?? (layout.width / 2)
        let tightWidth = min(layout.width, max(layout.cardWidth + 16, (maxCardX - minCardX) + layout.cardWidth + 18))
        let shiftX = (tightWidth - layout.width) / 2.0

        ZStack(alignment: .topLeading) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { idx, item in
                let position = layout.positions[idx]
                let isPlayable = playableIDs.contains(item.card.id)
                let isPrimed = isPlayable && primedCardID == item.card.id && swipingCardID == nil

                CribbagePeggingCardTile(
                    card: item.card,
                    prefs: prefs,
                    cardWidth: layout.cardWidth,
                    tabHeight: tabHeight,
                    liftHeight: liftHeight,
                    isPlayable: isPlayable,
                    isPrimed: isPrimed,
                    isLeftHanded: isLeftHanded,
                    onDraggingChanged: { dragging in
                        if dragging { swipingCardID = item.card.id }
                        else if swipingCardID == item.card.id { swipingCardID = nil }
                    },
                    onPrime: { onPrimeCard(item.card) },
                    onCommit: { onCommitCard(item.card) },
                    onInertTap: { onInertCardTap(item.card) }
                )
                .rotationEffect(.degrees(isPrimed ? 0 : position.degrees), anchor: .bottom)
                .position(x: position.x + shiftX, y: position.y + extraTop)
                .zIndex(
                    swipingCardID == item.card.id
                        ? Double(cards.count + 20)
                        : (isPrimed ? Double(cards.count + 10) : Double(idx))
                )
            }
        }
        .frame(width: tightWidth, height: layout.height + extraTop)
        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.82), value: primedCardID)
    }
}

private struct CribbagePeggingCardTile: View {
    let card: WireCard
    let prefs: PersonalPrefs
    let cardWidth: CGFloat
    let tabHeight: CGFloat
    let liftHeight: CGFloat
    let isPlayable: Bool
    let isPrimed: Bool
    let isLeftHanded: Bool
    let onDraggingChanged: (Bool) -> Void
    let onPrime: () -> Void
    let onCommit: () -> Void
    let onInertTap: () -> Void

    @State private var dragOffset: CGFloat = 0
    @State private var isDraggingUp = false
    @GestureState private var gestureActive = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var cardHeight: CGFloat { cardWidth * 1.404 }
    private var cardRadius: CGFloat { max(6, cardWidth * 0.088) }
    private var frameEdge: CGFloat { cardWidth < 80 ? 3.0 : 3.5 }

    private func isUpwardDominant(_ t: CGSize) -> Bool {
        -t.height > abs(t.width) * 1.15 && t.height < -14
    }

    private func commitsSwipe(_ t: CGSize) -> Bool {
        -t.height > max(42, abs(t.width) * 1.15)
    }

    private func resetDrag() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.82)) {
            dragOffset = 0
        }
        if isDraggingUp {
            isDraggingUp = false
            onDraggingChanged(false)
        }
    }

    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($gestureActive) { _, state, _ in state = true }
            .onChanged { value in
                let t = value.translation
                if isUpwardDominant(t) {
                    if !isDraggingUp {
                        isDraggingUp = true
                        onDraggingChanged(true)
                    }
                    dragOffset = min(0, t.height + 14)
                } else if isDraggingUp {
                    if t.height >= -14 || abs(t.width) > abs(t.height) * 1.15 {
                        resetDrag()
                    } else {
                        dragOffset = min(0, t.height + 14)
                    }
                }
            }
            .onEnded { value in
                if isDraggingUp && commitsSwipe(value.translation) {
                    dragOffset = 0
                    isDraggingUp = false
                    onDraggingChanged(false)
                    onCommit()
                } else {
                    resetDrag()
                }
            }
    }

    var body: some View {
        Group {
            if !isPlayable {
                // Silent shaded resting card — zero flash, scale, dim, or haptic on tap (Tactile Honesty Contract)
                let shape = RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                CardPaperView(
                    face: card.toPitchCard(),
                    prefs: prefs,
                    stock: .warm,
                    cornerRadius: cardRadius,
                    mirrorIndexRight: isLeftHanded,
                    reserveTopEdge: false
                )
                .frame(width: cardWidth, height: cardHeight)
                .overlay {
                    shape.fill(CribbageBrandTone.feltShade.opacity(0.28))
                        .allowsHitTesting(false)
                }
                .overlay {
                    shape.strokeBorder(Color(red: 28.0 / 255.0, green: 34.0 / 255.0, blue: 30.0 / 255.0).opacity(0.24), lineWidth: 0.85)
                        .allowsHitTesting(false)
                }
                .shadow(color: Color.black.opacity(0.32), radius: 4, x: isLeftHanded ? 3.5 : -3.5, y: 2.5)
                .contentShape(shape)
                .onTapGesture {
                    onInertTap()
                }
                .frame(width: cardWidth, height: cardHeight, alignment: .bottom)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(card.accessibleName)
            } else {
                let showUnifiedTab = isPrimed && !isDraggingUp
                let swipePrimed = isDraggingUp && -dragOffset > 30
                let baseTabFont = min(15.5, max(11.5, cardWidth * 0.165))
                let fitTabFont = min(baseTabFont, max(11, (cardWidth - 8) / (card.rank == .ten ? 6.2 : 5.6)))
                let tabSuitColor = card.suit.map {
                    CribbageBrandTone.playTabSuitColor($0.playingSuit, highContrast: prefs.highContrast)
                } ?? CribbageBrandTone.playTabInk

                Button {
                    if isPrimed { onCommit() } else { onPrime() }
                } label: {
                    if showUnifiedTab {
                        // ONE seamless continuous `#4CB7FF` rounded frame enclosing BOTH `#D2EFFF` Play tab + card face!
                        let outerRadius = cardRadius + frameEdge
                        let outerShape = RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                        let bottomCardClip = UnevenRoundedRectangle(
                            topLeadingRadius: 0,
                            bottomLeadingRadius: cardRadius,
                            bottomTrailingRadius: cardRadius,
                            topTrailingRadius: 0,
                            style: .continuous
                        )

                        VStack(spacing: 0) {
                            Group {
                                if cardWidth >= 88 {
                                    CardActionLabel(
                                        verb: "↑ Play",
                                        card: card,
                                        fontSize: fitTabFont,
                                        weight: .bold,
                                        suitSpacing: 1.75,
                                        verbColor: CribbageBrandTone.playTabInk,
                                        rankColor: CribbageBrandTone.playTabInk,
                                        suitColor: tabSuitColor
                                    )
                                } else {
                                    Text("↑ Play")
                                        .font(.system(size: baseTabFont, weight: .bold))
                                        .foregroundStyle(CribbageBrandTone.playTabInk)
                                }
                            }
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                            .padding(.horizontal, 4)
                            .frame(width: cardWidth, height: tabHeight)

                            CardPaperView(
                                face: card.toPitchCard(),
                                prefs: prefs,
                                stock: .warm,
                                cornerRadius: 0,
                                mirrorIndexRight: isLeftHanded,
                                reserveTopEdge: false
                            )
                            .frame(width: cardWidth, height: cardHeight)
                            .clipShape(bottomCardClip)
                        }
                        .padding(frameEdge)
                        .background(CribbageBrandTone.playTabFill, in: outerShape)
                        .overlay {
                            outerShape
                                .strokeBorder(CribbageBrandTone.rimBlue, lineWidth: frameEdge)
                                .allowsHitTesting(false)
                        }
                        .compositingGroup()
                        .shadow(color: CribbageBrandTone.rimShadow.opacity(0.88), radius: 0.5, x: 0, y: 2.5)
                        .shadow(color: Color.black.opacity(0.46), radius: 9, x: 0, y: 6)
                        .contentShape(outerShape)
                    } else {
                        // Playable ready card wearing `#4CB7FF` crisp playable rim (zero double border!)
                        let shape = RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                        CardPaperView(
                            face: card.toPitchCard(),
                            prefs: prefs,
                            stock: .warm,
                            cornerRadius: cardRadius,
                            mirrorIndexRight: isLeftHanded,
                            reserveTopEdge: false
                        )
                        .frame(width: cardWidth, height: cardHeight)
                        .overlay {
                            shape.strokeBorder(CribbageBrandTone.rimBlue, lineWidth: swipePrimed ? 3.2 : 2.5)
                                .allowsHitTesting(false)
                        }
                        .compositingGroup()
                        .shadow(color: CribbageBrandTone.rimShadow.opacity(0.85), radius: 0.5, x: 0, y: 2.5)
                        .shadow(color: Color.black.opacity(0.42), radius: isDraggingUp ? 12 : 5, x: isLeftHanded ? 3.5 : -3.5, y: isDraggingUp ? 10 : 3.5)
                        .contentShape(shape)
                    }
                }
                .buttonStyle(DirectTableButtonStyle())
                .accessibilityLabel((isPrimed ? "Play " : "Select ") + card.accessibleName)
                .accessibilityAddTraits(isPrimed ? .isSelected : [])
                .highPriorityGesture(swipeGesture)
                .onChange(of: gestureActive) { _, active in
                    if !active && (isDraggingUp || dragOffset != 0) {
                        resetDrag()
                    }
                }
                .offset(y: min(showUnifiedTab ? -liftHeight : 0, dragOffset))
                .frame(width: cardWidth, height: cardHeight, alignment: .bottom)
            }
        }
        .onChange(of: isPlayable) { _, playable in
            if !playable && (isDraggingUp || dragOffset != 0) {
                dragOffset = 0
                isDraggingUp = false
                onDraggingChanged(false)
            }
        }
        .onDisappear {
            if isDraggingUp {
                isDraggingUp = false
                onDraggingChanged(false)
            }
        }
    }
}

// MARK: - Multi-Select Cribbage Crib Discard Fan

private struct CribbageDiscardFanView: View {
    let cards: [OrderedHandCard]
    let prefs: PersonalPrefs
    let profile: TableLayoutProfile
    let availableWidth: CGFloat
    let canDiscard: Bool
    let requiredDiscards: Int
    let selectedIDs: Set<UInt32>
    let onToggleCard: (WireCard) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var isLeftHanded: Bool { prefs.handedness == .left }

    var body: some View {
        let layout = HeldHandLayout(
            gaps: cards.map(\.gapBefore),
            availableWidth: max(80, availableWidth),
            compact: profile.isCompact,
            tier: profile.isPhoneLandscape,
            leftHanded: isLeftHanded
        )
        let reachedMax = requiredDiscards > 1 && selectedIDs.count >= requiredDiscards
        let cardH = layout.cardWidth * 1.404
        let cardR = max(6, layout.cardWidth * 0.088)
        let shape = RoundedRectangle(cornerRadius: cardR, style: .continuous)
        let minCardX = layout.positions.map(\.x).min() ?? (layout.width / 2)
        let maxCardX = layout.positions.map(\.x).max() ?? (layout.width / 2)
        let tightWidth = min(layout.width, max(layout.cardWidth + 16, (maxCardX - minCardX) + layout.cardWidth + 18))
        let shiftX = (tightWidth - layout.width) / 2.0

        ZStack(alignment: .topLeading) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { idx, item in
                let position = layout.positions[idx]
                let isSelected = canDiscard && selectedIDs.contains(item.card.id)
                let isCardInteractive = canDiscard && (isSelected || !reachedMax)

                Group {
                    if isCardInteractive {
                        Button {
                            onToggleCard(item.card)
                        } label: {
                            CardPaperView(
                                face: item.card.toPitchCard(),
                                prefs: prefs,
                                stock: .warm,
                                cornerRadius: cardR,
                                mirrorIndexRight: isLeftHanded,
                                reserveTopEdge: false
                            )
                            .frame(width: layout.cardWidth, height: cardH)
                            .overlay {
                                shape.strokeBorder(
                                    isSelected ? CribbageBrandTone.rimBlue : CribbageBrandTone.rimBlue.opacity(0.65),
                                    lineWidth: isSelected ? 3.0 : 1.6
                                )
                                .allowsHitTesting(false)
                            }
                            .compositingGroup()
                            .shadow(
                                color: isSelected ? CribbageBrandTone.rimShadow.opacity(0.85) : Color.black.opacity(0.36),
                                radius: isSelected ? 7 : 4,
                                x: isLeftHanded ? 3.5 : -3.5,
                                y: isSelected ? 6 : 3
                            )
                            .contentShape(shape)
                        }
                        .buttonStyle(DirectTableButtonStyle())
                        .accessibilityLabel(item.card.accessibleName)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    } else {
                        CardPaperView(
                            face: item.card.toPitchCard(),
                            prefs: prefs,
                            stock: .warm,
                            cornerRadius: cardR,
                            mirrorIndexRight: isLeftHanded,
                            reserveTopEdge: false
                        )
                        .frame(width: layout.cardWidth, height: cardH)
                        .overlay {
                            shape.fill(CribbageBrandTone.feltShade.opacity(0.28))
                                .allowsHitTesting(false)
                        }
                        .overlay {
                            shape.strokeBorder(Color(red: 28.0 / 255.0, green: 34.0 / 255.0, blue: 30.0 / 255.0).opacity(0.24), lineWidth: 0.85)
                                .allowsHitTesting(false)
                        }
                        .shadow(color: Color.black.opacity(0.28), radius: 3.5, x: isLeftHanded ? 3 : -3, y: 2)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(item.card.accessibleName)
                    }
                }
                .offset(y: isSelected ? -12 : 0)
                .rotationEffect(.degrees(position.degrees), anchor: .bottom)
                .position(x: position.x + shiftX, y: position.y)
                .zIndex(isSelected ? Double(cards.count + idx) : Double(idx))
            }
        }
        .frame(width: tightWidth, height: layout.height)
        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.80), value: selectedIDs)
    }
}

// MARK: - Plain-English Show & Pegging Callout Narrators

private struct CribbageShowBeat: Identifiable, Equatable, Sendable {
    let id: String
    let callout: String
    let chipLabel: String
    let cardIDs: Set<UInt32>
    let points: Int
    let runningTotal: Int
}

private struct CribbageShowNarration: Equatable, Sendable {
    let beats: [CribbageShowBeat]
    let summary: String
}

private enum CribbageShowNarrator {
    static func narrate(_ scored: CribbageScoredShowWire) -> CribbageShowNarration {
        let allCards = scored.cards + [scored.starter]
        let cardByID = Dictionary(uniqueKeysWithValues: allCards.map { ($0.id, $0) })

        let fifteenItems = scored.score.items.filter { $0.category == "fifteen" }
        let pairItems = scored.score.items.filter { $0.category == "pair" }
        let runItems = scored.score.items.filter { $0.category == "run" }
        let flushItems = scored.score.items.filter { $0.category == "flush" }
        let nobsItems = scored.score.items.filter { $0.category == "nobs" }

        var beats: [CribbageShowBeat] = []
        var running = 0

        // 1. Fifteens: "Fifteen-two", "Fifteen-four", ...
        for (idx, item) in fifteenItems.enumerated() {
            running += item.points
            beats.append(CribbageShowBeat(
                id: "15_\(idx)",
                callout: "Fifteen-\(numberWord(running))",
                chipLabel: "15-\(running)",
                cardIDs: Set(item.cardIDs),
                points: item.points,
                runningTotal: running
            ))
        }

        // 2. Group pairs by rank so 3 of a kind reads "Three kings for six" & 4 of a kind "Four fives for twelve"!
        var pairCardsByRank: [WireRank: Set<UInt32>] = [:]
        for item in pairItems {
            if let firstID = item.cardIDs.first, let rank = cardByID[firstID]?.rank {
                pairCardsByRank[rank, default: []].formUnion(item.cardIDs)
            }
        }
        let sortedRankGroups = pairCardsByRank.sorted { $0.key.orderAceLow < $1.key.orderAceLow }
        for (rank, ids) in sortedRankGroups {
            let count = ids.count
            let pts: Int = count >= 4 ? 12 : (count == 3 ? 6 : 2)
            running += pts
            let plural = rankPlural(rank)
            let callout: String
            let chip: String
            if count >= 4 {
                callout = "Four \(plural) for \(numberWord(running))"
                chip = "Four \(plural) +12"
            } else if count == 3 {
                callout = "Three \(plural) for \(numberWord(running))"
                chip = "Three \(plural) +6"
            } else {
                callout = running == 2
                    ? "Pair of \(plural) for two"
                    : "Pair for \(numberWord(running))"
                chip = "Pair +2"
            }
            beats.append(CribbageShowBeat(
                id: "pair_\(rank.rawValue)",
                callout: callout,
                chipLabel: chip,
                cardIDs: ids,
                points: pts,
                runningTotal: running
            ))
        }

        // 3. Runs
        for (idx, item) in runItems.enumerated() {
            running += item.points
            beats.append(CribbageShowBeat(
                id: "run_\(idx)",
                callout: "Run of \(numberWord(item.points)) for \(numberWord(running))",
                chipLabel: "Run of \(item.points) +\(item.points)",
                cardIDs: Set(item.cardIDs),
                points: item.points,
                runningTotal: running
            ))
        }

        // 4. Flush
        for (idx, item) in flushItems.enumerated() {
            running += item.points
            beats.append(CribbageShowBeat(
                id: "flush_\(idx)",
                callout: "Flush of \(numberWord(item.points)) for \(numberWord(running))",
                chipLabel: "Flush +\(item.points)",
                cardIDs: Set(item.cardIDs),
                points: item.points,
                runningTotal: running
            ))
        }

        // 5. His Nobs
        for (idx, item) in nobsItems.enumerated() {
            running += item.points
            let callout = running == 1
                ? "One for his nobs"
                : "His nobs for \(numberWord(running))"
            beats.append(CribbageShowBeat(
                id: "nobs_\(idx)",
                callout: callout,
                chipLabel: "His nobs +1",
                cardIDs: Set(item.cardIDs),
                points: item.points,
                runningTotal: running
            ))
        }

        let summary = buildSummary(
            fifteenCount: fifteenItems.count,
            rankGroups: sortedRankGroups,
            runItems: runItems,
            flushItems: flushItems,
            hasNobs: !nobsItems.isEmpty
        )

        return CribbageShowNarration(beats: beats, summary: summary)
    }

    private static func buildSummary(
        fifteenCount: Int,
        rankGroups: [(key: WireRank, value: Set<UInt32>)],
        runItems: [CribbageScoreItemWire],
        flushItems: [CribbageScoreItemWire],
        hasNobs: Bool
    ) -> String {
        var clauses: [String] = []

        if fifteenCount == 1 {
            clauses.append("a fifteen")
        } else if fifteenCount > 1 {
            clauses.append("\(numberWord(fifteenCount)) fifteens")
        }

        let hasOtherClauses = fifteenCount > 0 || !runItems.isEmpty || !flushItems.isEmpty || hasNobs
        let pairsOnly = rankGroups.filter { $0.value.count == 2 }
        let tripsOrQuads = rankGroups.filter { $0.value.count >= 3 }

        for (rank, ids) in tripsOrQuads {
            let word = ids.count >= 4 ? "four" : "three"
            clauses.append("\(word) \(rankPlural(rank))")
        }

        if pairsOnly.count == 1 {
            if !hasOtherClauses && tripsOrQuads.isEmpty {
                clauses.append("two \(rankPlural(pairsOnly[0].key))")
            } else {
                clauses.append("a pair")
            }
        } else if pairsOnly.count == 2 {
            clauses.append("two pairs")
        }

        if !runItems.isEmpty {
            let len = runItems[0].points
            switch runItems.count {
            case 1: clauses.append("a run of \(numberWord(len))")
            case 2: clauses.append("a double run of \(numberWord(len))")
            case 3: clauses.append("a triple run of \(numberWord(len))")
            case 4: clauses.append("a double-double run of \(numberWord(len))")
            default: clauses.append("\(numberWord(runItems.count)) runs of \(numberWord(len))")
            }
        }

        if let flush = flushItems.first {
            clauses.append("a flush of \(numberWord(flush.points))")
        }

        if hasNobs {
            clauses.append("his nobs")
        }

        guard !clauses.isEmpty else { return "No points" }

        let joined: String
        switch clauses.count {
        case 1:
            joined = clauses[0]
        case 2:
            joined = "\(clauses[0]) and \(clauses[1])"
        default:
            let head = clauses.dropLast().joined(separator: ", ")
            joined = "\(head), and \(clauses.last!)"
        }

        // Strip leading "a " when a single clause opens the sentence ("A flush of four" -> "Flush of four")
        let trimmed = clauses.count == 1 && joined.hasPrefix("a ") ? String(joined.dropFirst(2)) : joined
        return trimmed.prefix(1).uppercased() + trimmed.dropFirst()
    }

    static func rankSingularTitle(_ rank: WireRank) -> String {
        switch rank {
        case .ace: return "Ace"
        case .two: return "Two"
        case .three: return "Three"
        case .four: return "Four"
        case .five: return "Five"
        case .six: return "Six"
        case .seven: return "Seven"
        case .eight: return "Eight"
        case .nine: return "Nine"
        case .ten: return "Ten"
        case .jack: return "Jack"
        case .queen: return "Queen"
        case .king: return "King"
        }
    }

    static func rankPlural(_ rank: WireRank) -> String {
        switch rank {
        case .ace: return "aces"
        case .two: return "twos"
        case .three: return "threes"
        case .four: return "fours"
        case .five: return "fives"
        case .six: return "sixes"
        case .seven: return "sevens"
        case .eight: return "eights"
        case .nine: return "nines"
        case .ten: return "tens"
        case .jack: return "jacks"
        case .queen: return "queens"
        case .king: return "kings"
        }
    }

    static func numberWord(_ n: Int) -> String {
        switch n {
        case 0: return "zero"
        case 1: return "one"
        case 2: return "two"
        case 3: return "three"
        case 4: return "four"
        case 5: return "five"
        case 6: return "six"
        case 7: return "seven"
        case 8: return "eight"
        case 9: return "nine"
        case 10: return "ten"
        case 11: return "eleven"
        case 12: return "twelve"
        case 13: return "thirteen"
        case 14: return "fourteen"
        case 15: return "fifteen"
        case 16: return "sixteen"
        case 17: return "seventeen"
        case 18: return "eighteen"
        case 19: return "nineteen"
        case 20: return "twenty"
        case 21...29: return "twenty-\(numberWord(n - 20))"
        default: return "\(n)"
        }
    }
}

private enum CribbagePegCalloutFormatter {
    static func format(reasons: [String], runningCount: Int, points: Int) -> String? {
        guard points > 0 || !reasons.isEmpty else { return nil }
        if reasons.count == 1 {
            let r = reasons[0]
            if r.hasPrefix("Thirty-One") && runningCount == 31 {
                return "for two"
            }
            if r.hasPrefix("Fifteen") && runningCount == 15 {
                return "for two"
            }
            if r.hasPrefix("Last Card") {
                return "Last card for one"
            }
            if r.hasPrefix("Go") {
                return "Go for one"
            }
            if r.hasPrefix("Double Pair Royal") {
                return "Four of a kind for twelve"
            }
            if r.hasPrefix("Pair Royal") {
                return "Three of a kind for six"
            }
            if r.hasPrefix("Pair") {
                return "Pair for two"
            }
            if r.hasPrefix("Run of ") {
                let tail = r.dropFirst("Run of ".count)
                let lenStr = tail.prefix { $0.isNumber }
                if let len = Int(lenStr) {
                    return "Run of \(CribbageShowNarrator.numberWord(len))"
                }
            }
        }

        let compactParts: [String] = reasons.map { r in
            if r.hasPrefix("Thirty-One") { return "31" }
            if r.hasPrefix("Fifteen") { return "15" }
            if r.hasPrefix("Last Card") { return "Last card" }
            if r.hasPrefix("Go") { return "Go" }
            if r.hasPrefix("Double Pair Royal") { return "Four of a kind" }
            if r.hasPrefix("Pair Royal") { return "Three of a kind" }
            if r.hasPrefix("Pair") { return "Pair" }
            if r.hasPrefix("Run of ") {
                let lenStr = r.dropFirst("Run of ".count).prefix { $0.isNumber }
                if let len = Int(lenStr) { return "Run of \(len)" }
            }
            return r
        }
        guard !compactParts.isEmpty else { return nil }
        return "\(compactParts.joined(separator: " & ")) for \(CribbageShowNarrator.numberWord(points))"
    }
}
