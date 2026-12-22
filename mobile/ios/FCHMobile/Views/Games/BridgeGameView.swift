import SwiftUI
import FCHMobileCore

/// Phase 2 Sunday Parlor Arc — Bridge (4-player partnerships, Bidding Box, 4-Column Exposed Dummy).
/// Full-bleed radial baize, compass parlor ring, symmetric 4:3 Self-Chair wearing the exclusive
/// `#F4B942` Turn Beacon, Pitch-elevated warm-stock Jumbo hand fan with blue playable top rim,
/// stationary attached Play tab, tap-tap & swipe-up commit, elevated 4-column Dummy, permanent
/// X/XX Bidding Box with double-tap lock, overlapping play-order trick cascade with last-trick
/// review sheet, claim negotiation, and compact iPhone Landscape layout.
struct BridgeGameView: View {
    @Environment(\.tableSeats) private var tableSeats
    let snapshot: SeatViewSnapshot
    let state: BridgeSeatState
    let seatID: String
    let isSolo: Bool
    let presence: TablePresenceContext
    let prefs: PersonalPrefs
    let onAction: (JSONValue) -> Void

    @Environment(TableMenuExtras.self) private var menuExtras: TableMenuExtras?
    @Environment(TableToastCenter.self) private var toastCenter: TableToastCenter?

    @State private var selectedLevel: Int = 1
    @State private var inspectedCardID: UInt32? = nil
    @State private var submittedVersion: UInt64? = nil
    @State private var showScoreSheet = false
    @State private var scoreOverlayShowsAuction = false
    @State private var showLastTrickSheet = false
    @State private var showClaimSheet = false
    @State private var claimTricksCount: Int = 1

    private var compassOrder: [String] { ["N", "E", "S", "W"] }

    private func shortCompass(_ raw: String) -> String {
        switch raw.lowercased() {
        case "north", "n": return "N"
        case "east", "e": return "E"
        case "south", "s": return "S"
        case "west", "w": return "W"
        default: return raw.uppercased()
        }
    }

    private func fullCompassName(_ raw: String) -> String {
        switch shortCompass(raw) {
        case "N": return "North"
        case "E": return "East"
        case "S": return "South"
        case "W": return "West"
        default: return raw
        }
    }

    private func seatDisplayName(_ rawSeat: String) -> String {
        tableSeats.displayName(rawSeat, selfSeatID: seatID)
    }

    private func compassForSeat(_ rawSeat: String) -> String {
        if let found = state.compassSeats.first(where: { $0.value == rawSeat })?.key {
            return shortCompass(found)
        }
        if let idx = state.seats.firstIndex(of: rawSeat), compassOrder.indices.contains(idx) {
            return compassOrder[idx]
        }
        return ""
    }

    private func displaySeatLabel(seat: String, compass: String) -> String {
        let short = shortCompass(compass)
        let full = fullCompassName(short)
        let resolved = seatDisplayName(seat)
        if resolved.caseInsensitiveCompare(short) == .orderedSame || resolved.caseInsensitiveCompare(full) == .orderedSame {
            return full
        }
        return "\(resolved) (\(short))"
    }

    private var myCompass: String {
        if let explicit = state.yourCompass { return shortCompass(explicit) }
        if let found = state.compassSeats.first(where: { $0.value == seatID })?.key {
            return shortCompass(found)
        }
        return "S"
    }

    private func seatAtRelativeOffset(_ offset: Int) -> (compass: String, seat: String) {
        let baseIdx = compassOrder.firstIndex(of: myCompass) ?? 2
        let comp = compassOrder[(baseIdx + offset) % 4]
        let seat = state.compassSeats.first(where: { shortCompass($0.key) == comp })?.value ?? comp
        return (comp, seat)
    }

    private var leftSeat: (compass: String, seat: String) { seatAtRelativeOffset(1) }
    private var partnerSeat: (compass: String, seat: String) { seatAtRelativeOffset(2) }
    private var rightSeat: (compass: String, seat: String) { seatAtRelativeOffset(3) }

    private var playTrumpSuit: WireSuit? {
        guard snapshot.phase == "play" || snapshot.phase == "hand_summary" else { return nil }
        return state.contract?.strain.trumpSuit
    }

    private var orderedHand: [OrderedHandCard] {
        CardHandOrdering.orderBridgeHand(state.yourHand, trump: playTrumpSuit)
    }

    private var dummyColumns: [BridgeDummyColumn] {
        guard state.dummyExposed, let dummyCards = state.dummyHand else { return [] }
        return CardHandOrdering.bridgeDummyColumns(dummyCards, trump: playTrumpSuit)
    }

    /// Which physical chair(s) currently hold the ONE `#F4B942` Turn Beacon.
    /// During `pendingClaim`, the beacon points to defenders in `snapshot.activeSeats` (NOT Declarer).
    private func isSeatActiveBeacon(_ seat: String) -> Bool {
        if state.pendingClaim != nil {
            return snapshot.activeSeats.contains(seat)
        }
        if snapshot.phase == "play" {
            return state.controllingSeat == seat
        }
        return snapshot.activeSeats.count == 1 && snapshot.activeSeats.first == seat
    }

    private var isMySelfTurn: Bool {
        isSeatActiveBeacon(seatID)
    }

    private var isActionLocked: Bool {
        submittedVersion == snapshot.version
    }

    private var isControllingDummyNow: Bool {
        snapshot.phase == "play"
            && state.pendingClaim == nil
            && state.controllingSeat == seatID
            && state.legal.playFromSeat != nil
            && state.legal.playFromSeat != seatID
    }

    private var canPlayOwnHandNow: Bool {
        snapshot.phase == "play"
            && state.pendingClaim == nil
            && !iAmExposedDummy
            && !isActionLocked
            && state.legal.playFromSeat == seatID
            && !state.legal.playableCardIDs.isEmpty
    }

    private var iAmExposedDummy: Bool {
        snapshot.phase == "play"
            && state.dummyExposed
            && state.contract?.dummy == seatID
    }

    private var canProposeClaimNow: Bool {
        snapshot.phase == "play"
            && state.pendingClaim == nil
            && !iAmExposedDummy
            && (state.legal.maxClaimTricks ?? 0) > 0
    }

    private var activeTurnLabel: String {
        if state.pendingClaim != nil { return "CLAIM" }
        switch snapshot.phase {
        case "auction": return "BIDDING"
        case "play": return "PLAYING"
        default: return "TURN"
        }
    }

    private var myTurnLabel: String {
        if state.pendingClaim != nil { return "REVIEW CLAIM" }
        switch snapshot.phase {
        case "auction": return "YOUR BID"
        case "play": return isControllingDummyNow ? "PLAY DUMMY" : "YOUR TURN"
        default: return "YOUR TURN"
        }
    }

    private var legalBidSet: Set<BridgeBidOption> {
        Set(state.legal.legalBids)
    }

    private var minLegalLevel: Int {
        state.legal.legalBids.map(\.level).min() ?? 1
    }

    private var viewerIsNS: Bool {
        if let nsSeats = state.partnerships["NS"] {
            return nsSeats.contains(seatID)
        }
        let northSeat = state.compassSeats["N"] ?? state.compassSeats["north"] ?? "North"
        let southSeat = state.compassSeats["S"] ?? state.compassSeats["south"] ?? "South"
        return northSeat == seatID || southSeat == seatID
    }

    private var weSide: String { viewerIsNS ? "NS" : "EW" }
    private var theySide: String { viewerIsNS ? "EW" : "NS" }

    private var weScore: Int {
        if let direct = snapshot.scores[weSide] { return direct }
        if let rep = state.partnerships[weSide]?.first, let s = snapshot.scores[rep] { return s }
        return viewerIsNS
            ? (state.rubber.nsBelowTotal + state.rubber.nsAboveTotal)
            : (state.rubber.ewBelowTotal + state.rubber.ewAboveTotal)
    }

    private var theyScore: Int {
        if let direct = snapshot.scores[theySide] { return direct }
        if let rep = state.partnerships[theySide]?.first, let s = snapshot.scores[rep] { return s }
        return viewerIsNS
            ? (state.rubber.ewBelowTotal + state.rubber.ewAboveTotal)
            : (state.rubber.nsBelowTotal + state.rubber.nsAboveTotal)
    }

    private var vulnerabilityLabel: String? {
        switch (state.vulnerability.ns, state.vulnerability.ew) {
        case (true, true): return "Both Vul"
        case (true, false): return "NS Vul"
        case (false, true): return "EW Vul"
        case (false, false): return nil
        }
    }

    private var bridgePeekDetail: (text: String?, isRed: Bool) {
        if snapshot.phase == "play", let contract = state.contract {
            let weTricks = viewerIsNS ? state.tricksWon.ns : state.tricksWon.ew
            let theyTricks = viewerIsNS ? state.tricksWon.ew : state.tricksWon.ns
            let red = contract.strain == .hearts || contract.strain == .diamonds
            return ("\(contract.label) · \(weTricks)–\(theyTricks)", red)
        }
        if let vul = vulnerabilityLabel {
            return (vul, true)
        }
        return (nil, false)
    }

    private func submitLockedAction(_ payload: JSONValue) {
        guard submittedVersion != snapshot.version else { return }
        submittedVersion = snapshot.version
        onAction(payload)
    }

    private func commitPlayCard(_ card: WireCard, fromSeat expectedSeat: String) {
        guard snapshot.phase == "play",
              state.pendingClaim == nil,
              state.legal.playFromSeat == expectedSeat,
              state.legal.playableCardIDs.contains(card.id),
              submittedVersion != snapshot.version
        else { return }
        inspectedCardID = nil
        submittedVersion = snapshot.version
        HouseHaptics.medium()
        onAction(["action": "play_card", "card_id": .from(card.id)])
    }

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            let isSummary = snapshot.phase == "hand_summary" || snapshot.phase == "game_over" || snapshot.finished
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if inspectedCardID != nil {
                            inspectedCardID = nil
                        }
                    }

                if snapshot.finished {
                    summaryPhase(profile: profile)
                } else {
                    switch snapshot.phase {
                    case "hand_summary", "game_over":
                        summaryPhase(profile: profile)
                    default:
                        if profile.isPhoneLandscape {
                            phoneLandscapeBridgeTable(size: geo.size, profile: profile)
                        } else {
                            activeBridgeTable(size: geo.size, profile: profile)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) {
                if let claim = state.pendingClaim, !isSummary {
                    proposalBanner(
                        text: "\(seatDisplayName(claim.proposer)) claims \(claim.tricksClaimed) of \(claim.remainingTricks) tricks",
                        canAccept: state.legal.canAcceptClaim,
                        canReject: state.legal.canRejectClaim,
                        onAccept: {
                            HouseHaptics.medium()
                            submitLockedAction(["action": "accept_claim"])
                        },
                        onReject: {
                            HouseHaptics.light()
                            submitLockedAction(["action": "reject_claim"])
                        }
                    )
                    .padding(.leading, profile.isWide ? 20 : 12)
                    .padding(.trailing, profile.isCompact ? 80 : 98)
                    .padding(.top, profile.isCompact ? 4 : 8)
                }
            }
            .overlay(alignment: .topTrailing) {
                if !isSummary {
                    let peek = bridgePeekDetail
                    PeekingScoreSheetEdge(
                        preview: .bridgeTPad(weTotal: weScore, theyTotal: theyScore, detail: peek.text, detailRed: peek.isRed),
                        compact: profile.isCompact
                    ) {
                        scoreOverlayShowsAuction = false
                        showScoreSheet = true
                    }
                    .padding(.top, profile.isCompact ? 4 : 8)
                }
            }
            .peekingPaperOverlay(isPresented: $showScoreSheet) {
                VStack(spacing: 12) {
                    if !state.auction.history.isEmpty {
                        HStack(spacing: 4) {
                            bridgePaperToggleButton(title: "Score Pad", active: !scoreOverlayShowsAuction) {
                                scoreOverlayShowsAuction = false
                            }
                            bridgePaperToggleButton(title: "Auction Record", active: scoreOverlayShowsAuction) {
                                scoreOverlayShowsAuction = true
                            }
                        }
                        .padding(3)
                        .background(HousePalette.chromeBg, in: Capsule(style: .continuous))
                        .overlay(Capsule(style: .continuous).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                    }

                    if scoreOverlayShowsAuction && !state.auction.history.isEmpty {
                        BridgeCompassAuctionPadView(
                            history: state.auction.history,
                            compassSeats: state.compassSeats,
                            seatID: seatID,
                            compact: profile.isCompact
                        )
                    } else {
                        BridgePaperTPadView(
                            state: state,
                            scores: snapshot.scores,
                            seatID: seatID,
                            isFinished: snapshot.finished,
                            compact: profile.isCompact
                        )
                    }
                }
            }
        }
        .sheet(isPresented: $showLastTrickSheet) {
            if let last = state.lastTrick {
                lastTrickReviewSheet(last)
            }
        }
        .sheet(isPresented: $showClaimSheet) {
            claimTricksSheet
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
            syncBridgeMenuActions()
            postBridgeToast()
        }
        .onChange(of: state.dealNumber) { _, _ in
            selectedLevel = max(1, minLegalLevel)
            inspectedCardID = nil
            submittedVersion = nil
            showLastTrickSheet = false
            showClaimSheet = false
        }
        .onChange(of: snapshot.phase) { _, newPhase in
            inspectedCardID = nil
            submittedVersion = nil
            if newPhase == "auction" {
                selectedLevel = max(1, minLegalLevel)
            }
            if newPhase == "hand_summary" || newPhase == "game_over" {
                showScoreSheet = false
                showClaimSheet = false
                showLastTrickSheet = false
            }
            syncBridgeMenuActions()
            postBridgeToast()
        }
        .onChange(of: isMySelfTurn) { _, _ in inspectedCardID = nil }
        .onChange(of: state.trickNumber) { _, _ in inspectedCardID = nil }
        .onChange(of: state.pendingClaim) { _, _ in
            inspectedCardID = nil
            syncBridgeMenuActions()
        }
        .onChange(of: isControllingDummyNow) { _, _ in inspectedCardID = nil }
        .onChange(of: iAmExposedDummy) { _, exposed in
            if exposed { inspectedCardID = nil }
        }
        .onChange(of: minLegalLevel) { _, newMin in
            if selectedLevel < newMin {
                selectedLevel = newMin
            }
        }
        .onAppear {
            selectedLevel = max(1, minLegalLevel)
            syncBridgeMenuActions()
            postBridgeToast()
        }
        .onDisappear {
            menuExtras?.gameActions = []
        }
    }

    private func syncBridgeMenuActions() {
        guard let extras = menuExtras else { return }
        var actions: [TableMenuAction] = []
        if canProposeClaimNow, let maxTricks = state.legal.maxClaimTricks, maxTricks > 0 {
            actions.append(TableMenuAction(
                id: "bridge.claim",
                title: "Claim remaining tricks",
                icon: "hand.raised.fingers.spread",
                detail: "Up to \(maxTricks) remaining"
            ) {
                HouseHaptics.light()
                claimTricksCount = maxTricks
                showClaimSheet = true
            })
        }
        extras.gameActions = actions
    }

    private func postBridgeToast() {
        guard let toastCenter else { return }
        if snapshot.phase == "play" {
            if let last = state.lastTrick, !last.plays.isEmpty, state.currentTrick.isEmpty {
                let winnerName = last.winner == seatID ? "You" : seatDisplayName(last.winner)
                toastCenter.post(
                    key: "bridge:trick:\(state.dealNumber):\(last.number)",
                    title: "Trick \(last.number) · Won by \(winnerName)",
                    duration: 3.0
                )
            } else if let contract = state.contract {
                let declName = contract.declarer == seatID ? "You" : seatDisplayName(contract.declarer)
                toastCenter.post(
                    key: "bridge:contract:\(state.dealNumber):\(contract.label):\(contract.declarer)",
                    title: "\(contract.label) by \(declName)",
                    detail: vulnerabilityLabel,
                    duration: 4.2
                )
            }
        } else if snapshot.phase == "auction", let vul = vulnerabilityLabel {
            toastCenter.post(
                key: "bridge:vul:\(state.dealNumber):\(vul)",
                title: vul,
                duration: 3.4
            )
        }
    }

    private func bridgePaperToggleButton(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            guard !active else { return }
            HouseHaptics.selection()
            action()
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(active ? HousePalette.selectedChipInk : HousePalette.textSecondary)
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .background(
                    active ? HousePalette.selectedChipBg : Color.clear,
                    in: Capsule(style: .continuous)
                )
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(RoomChoicePressStyle(isSelected: active, cornerRadius: 18))
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    // MARK: - Active Full-Bleed Compass Table (Portrait + iPad)

    private func activeBridgeTable(size: CGSize, profile: TableLayoutProfile) -> some View {
        let fanBudgetWidth: CGFloat = profile.isCompact
            ? size.width - 6
            : max(200, size.width - 380)
        let partnerIsDummy = state.dummyExposed && state.contract?.dummy == partnerSeat.seat && !dummyColumns.isEmpty
        let sidePodReserve: CGFloat = profile.isCompact ? 150 : 256
        let centerStageMaxW = max(172, size.width - sidePodReserve)
        let northDummyMaxW = max(210, size.width - (profile.isCompact ? 24 : 160))
        let northDummyMaxH = max(112, size.height * (profile.isCompact ? 0.22 : 0.25))
        let sideDummyMaxH = max(108, size.height * (profile.isCompact ? 0.19 : 0.24))

        return VStack(spacing: 0) {
            // Partner (North) across top + exposed 4-column Dummy if North is Dummy
            VStack(spacing: profile.isCompact ? 4 : 8) {
                HStack(alignment: .top, spacing: 14) {
                    Spacer(minLength: 4)
                    seatPod(partnerSeat, direction: .down, placement: .trailing, compact: profile.isCompact)
                    Spacer(minLength: 4)
                }
                .padding(.top, profile.isLandscape ? 2 : 4)

                if partnerIsDummy {
                    exposedDummyBlock(
                        dummySeat: partnerSeat.seat,
                        profile: profile,
                        maxWidth: northDummyMaxW,
                        maxHeight: northDummyMaxH
                    )
                }

                // Middle Arena: West chair | Center Stage (Bidding Box / Overlapping Trick Cascade) | East chair
                HStack(alignment: .center, spacing: profile.isCompact ? 4 : 14) {
                    seatPod(leftSeat, direction: .trailing, placement: .below, compact: profile.isCompact, horizontalCompact: profile.isCompact)
                        .padding(.leading, profile.isWide ? 16 : 6)

                    Spacer(minLength: 2)
                    centerStage(
                        profile: profile,
                        maxWidth: centerStageMaxW,
                        sideDummyMaxHeight: sideDummyMaxH
                    )
                    .layoutPriority(1)
                    Spacer(minLength: 2)

                    seatPod(rightSeat, direction: .leading, placement: .below, compact: profile.isCompact, horizontalCompact: profile.isCompact)
                        .padding(.trailing, profile.isWide ? 16 : 6)
                }
                .frame(maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Bottom Player Dock: Symmetric 4:3 Self-Chair + Pitch-Elevated 13-Card Fan
            ParlorPlayerDock(
                profile: profile,
                handedness: prefs.handedness,
                selfName: displaySeatLabel(seat: seatID, compass: myCompass),
                selfVideoState: presence.selfVideoState(isActiveTurn: isMySelfTurn),
                selfFloorName: seatDisplayName(seatID),
                selfSeatID: seatID,
                selfStat: iAmExposedDummy ? "Dummy · Partner plays your hand" : "\(state.yourHand.count) cards",
                isDealer: state.dealer == seatID,
                isActiveTurn: isMySelfTurn,
                turnLabel: myTurnLabel,
                selfCallout: seatCallout(for: seatID),
                utility: {
                    EmptyView()
                },
                fan: {
                    ownHandFan(availableWidth: fanBudgetWidth, profile: profile)
                }
            )
            .padding(.bottom, profile.isLandscape ? 14 : (profile.isWide ? 14 : 6))
        }
    }

    // MARK: - Compact iPhone Landscape Layout (`size.height < 470 && width > height`)

    private func phoneLandscapeBridgeTable(size: CGSize, profile: TableLayoutProfile) -> some View {
        let sideRailW: CGFloat = 86
        let centerMaxW = max(240, size.width - sideRailW * 2 - 20)
        let fanBudgetWidth = max(240, size.width - 140)
        let hasDummy = state.dummyExposed && !dummyColumns.isEmpty && state.contract?.dummy != seatID

        return VStack(spacing: 2) {
            // Top Partner Pod centered neatly beside floating status & peeking score
            HStack {
                Spacer(minLength: 4)
                seatPod(partnerSeat, direction: .down, placement: .trailing, compact: true, horizontalCompact: true)
                Spacer(minLength: 4)
            }

            // Middle Row: West Pod | Center (Bidding Box OR Side-by-Side Dummy + Trick) | East Pod
            HStack(alignment: .center, spacing: 6) {
                seatPod(leftSeat, direction: .trailing, placement: .below, compact: true, horizontalCompact: true)
                    .frame(width: sideRailW)

                Group {
                    if snapshot.phase == "auction" {
                        biddingBox(profile: profile)
                    } else if snapshot.phase == "play" {
                        if hasDummy, let dummySeat = state.contract?.dummy {
                            HStack(alignment: .center, spacing: 10) {
                                exposedDummyBlock(
                                    dummySeat: dummySeat,
                                    profile: profile,
                                    maxWidth: max(168, centerMaxW * 0.54),
                                    maxHeight: max(108, size.height * 0.42)
                                )
                                trickCascadeCluster(profile: profile)
                            }
                        } else {
                            trickCascadeCluster(profile: profile)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .layoutPriority(1)

                seatPod(rightSeat, direction: .leading, placement: .below, compact: true, horizontalCompact: true)
                    .frame(width: sideRailW)
            }
            .padding(.horizontal, 6)
            .frame(maxHeight: .infinity)

            // Single horizontal bottom bar: Self-Chair + Hand Fan (Claim lives inside Menu)
            HStack(alignment: .bottom, spacing: 8) {
                if prefs.handedness == .left {
                    Spacer(minLength: 4)
                    ownHandFan(availableWidth: fanBudgetWidth, profile: profile)
                    Spacer(minLength: 4)
                    selfLandscapeChair
                } else {
                    selfLandscapeChair
                    Spacer(minLength: 4)
                    ownHandFan(availableWidth: fanBudgetWidth, profile: profile)
                    Spacer(minLength: 4)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
        }
    }

    private var selfLandscapeChair: some View {
        TableSeatPod(
            name: displaySeatLabel(seat: seatID, compass: myCompass),
            videoState: presence.selfVideoState(isActiveTurn: isMySelfTurn),
            floorName: seatDisplayName(seatID),
            seatID: seatID,
            isSelf: true,
            stat: iAmExposedDummy ? "Dummy" : "\(state.yourHand.count) cards",
            isActiveTurn: isMySelfTurn,
            turnLabel: myTurnLabel,
            beaconDirection: .up,
            isDealer: state.dealer == seatID,
            callout: seatCallout(for: seatID),
            calloutPlacement: .above,
            compact: true,
            horizontalCompact: true
        )
    }

    @ViewBuilder
    private func ownHandFan(availableWidth: CGFloat, profile: TableLayoutProfile) -> some View {
        let playableSet: Set<UInt32> = canPlayOwnHandNow ? Set(state.legal.playableCardIDs) : []
        let activeSelection: Set<UInt32> = {
            guard canPlayOwnHandNow, let id = inspectedCardID, playableSet.contains(id) else { return [] }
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
                commitPlayCard(card, fromSeat: seatID)
            },
            onCardTap: { card in
                guard canPlayOwnHandNow, playableSet.contains(card.id) else { return }
                inspectedCardID = card.id
            },
            onInertTap: {
                if inspectedCardID != nil {
                    inspectedCardID = nil
                }
            }
        )
    }

    private func seatPod(
        _ pair: (compass: String, seat: String),
        direction: BeaconLightDirection,
        placement: SeatCalloutPlacement,
        compact: Bool,
        horizontalCompact: Bool = false
    ) -> some View {
        let isActive = isSeatActiveBeacon(pair.seat)
        let isDummy = state.contract?.dummy == pair.seat && state.dummyExposed
        let turnLbl: String = {
            if state.pendingClaim != nil { return "CLAIM" }
            if state.dummyExposed, state.turnHandSeat == state.contract?.dummy { return "PLAYS DUMMY" }
            return activeTurnLabel
        }()
        let count = state.handCounts[pair.seat] ?? 0

        return TableSeatPod(
            name: displaySeatLabel(seat: pair.seat, compass: pair.compass),
            videoState: presence.videoState(for: pair.seat, isActiveTurn: isActive),
            floorName: seatDisplayName(pair.seat),
            seatID: pair.seat,
            isSelf: false,
            stat: isDummy ? "Dummy" : nil,
            cardCount: isDummy ? nil : count,
            isActiveTurn: isActive,
            turnLabel: turnLbl,
            beaconDirection: direction,
            isDealer: state.dealer == pair.seat,
            callout: seatCallout(for: pair.seat),
            calloutPlacement: placement,
            compact: compact,
            horizontalCompact: horizontalCompact
        )
    }

    private func seatCallout(for seat: String) -> SeatCallout? {
        if snapshot.phase == "auction" {
            if let last = state.auction.history.last(where: { $0.seat == seat }) {
                switch last.call {
                case .pass: return .subtle("Pass")
                case .double: return .alert("X")
                case .redouble: return .alert("XX")
                case .bid: return .brass(last.call.label)
                }
            }
            return nil
        }
        if let contract = state.contract {
            if contract.declarer == seat && seat != seatID { return .brass(contract.label) }
            if contract.dummy == seat && !state.dummyExposed { return .subtle("Dummy") }
        }
        return nil
    }

    // MARK: - Center Stage (Bidding Box OR Trick + Side Dummy)

    @ViewBuilder
    private func centerStage(
        profile: TableLayoutProfile,
        maxWidth: CGFloat,
        sideDummyMaxHeight: CGFloat
    ) -> some View {
        switch snapshot.phase {
        case "auction":
            biddingBox(profile: profile)
        case "play":
            VStack(spacing: profile.isCompact ? 6 : 8) {
                if state.dummyExposed,
                   let dummySeat = state.contract?.dummy,
                   dummySeat != partnerSeat.seat,
                   dummySeat != seatID,
                   !dummyColumns.isEmpty
                {
                    exposedDummyBlock(
                        dummySeat: dummySeat,
                        profile: profile,
                        maxWidth: maxWidth,
                        maxHeight: sideDummyMaxHeight
                    )
                }
                trickCascadeCluster(profile: profile)
            }
        default:
            EmptyView()
        }
    }

    private func exposedDummyBlock(
        dummySeat: String,
        profile: TableLayoutProfile,
        maxWidth: CGFloat,
        maxHeight: CGFloat
    ) -> some View {
        let compass = compassForSeat(dummySeat)
        let ownerLabel = compass.isEmpty
            ? seatDisplayName(dummySeat)
            : displaySeatLabel(seat: dummySeat, compass: compass)
        let activeDummy = isControllingDummyNow && state.legal.playFromSeat == dummySeat && !isActionLocked
        let heading = activeDummy ? "\(ownerLabel) · Play from Dummy" : "\(ownerLabel) · Dummy"
        let playableSet: Set<UInt32> = activeDummy ? Set(state.legal.playableCardIDs) : []

        let dummyName = dummySeat == seatID ? "You" : seatDisplayName(dummySeat)
        let dummyFloor = CGFloat(PlayerName.fontSize(for: dummyName))
        let dummySize = CGFloat(PlayerName.displayFontSize(for: dummyName, preferred: profile.isCompact ? 11 : 12.5))
        return VStack(spacing: profile.isCompact ? 3 : 5) {
            Text(heading)
                .font(.system(size: dummySize, weight: activeDummy ? .bold : .semibold))
                .foregroundStyle(activeDummy ? Color.white : HousePalette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(dummyFloor / dummySize)
                .padding(.horizontal, activeDummy ? 9 : 0)
                .padding(.vertical, activeDummy ? 2 : 0)
                .background(
                    activeDummy ? CardHandTone.blue.opacity(0.88) : Color.clear,
                    in: Capsule()
                )

            BridgeElevatedDummyColumnsView(
                columns: dummyColumns,
                prefs: prefs,
                profile: profile,
                maxWidth: max(144, maxWidth - (activeDummy ? 16 : 4)),
                maxHeight: max(84, maxHeight - 24),
                playableIDs: playableSet,
                isDeclarerTurn: activeDummy,
                selectedID: activeDummy ? inspectedCardID : nil,
                onSelectCard: { card in
                    guard activeDummy, playableSet.contains(card.id) else { return }
                    HouseHaptics.selection()
                    inspectedCardID = card.id
                },
                onCommitCard: { card in
                    commitPlayCard(card, fromSeat: dummySeat)
                },
                onInertTap: {
                    if inspectedCardID != nil {
                        inspectedCardID = nil
                    }
                }
            )
        }
        .padding(.horizontal, activeDummy ? (profile.isCompact ? 6 : 10) : 2)
        .padding(.vertical, activeDummy ? (profile.isCompact ? 5 : 7) : 2)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(activeDummy ? HousePalette.well.opacity(0.32) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(activeDummy ? CardHandTone.blueHighlight.opacity(0.75) : Color.clear, lineWidth: 1.6)
        )
        .frame(maxWidth: maxWidth)
    }

    /// Authentic Bridge Bidding Box: ceramic-ivory selected level (`1..7`, ZERO gold!),
    /// 5 strain cards (`♣ ♦ ♥ ♠ NT`), and permanent `Pass` / `Double (X)` / `Redouble (XX)` slots
    /// with strict double-tap version lock.
    private func biddingBox(profile: TableLayoutProfile) -> some View {
        let canAct = state.legal.canPass || !state.legal.legalBids.isEmpty || state.legal.canDouble || state.legal.canRedouble
        let compact = profile.isCompact

        return Group {
            if canAct {
                VStack(spacing: compact ? 5 : 8) {
                    // Level Selector (`1` through `7`) — ceramic ivory active chip!
                    HStack(spacing: compact ? 3.5 : 5) {
                        ForEach(1...7, id: \.self) { level in
                            let hasLegal = state.legal.legalBids.contains(where: { $0.level == level })
                            let active = selectedLevel == level
                            Button {
                                guard !active, hasLegal, !isActionLocked else { return }
                                HouseHaptics.selection()
                                selectedLevel = level
                            } label: {
                                Text("\(level)")
                                    .font(.system(size: compact ? 13 : 15, weight: .bold).monospacedDigit())
                                    .foregroundStyle(
                                        active
                                            ? HousePalette.selectedChipInk
                                            : (hasLegal ? HousePalette.textPrimary : HousePalette.textSecondary)
                                    )
                                    .frame(maxWidth: .infinity)
                                    .frame(minHeight: profile.isPhoneLandscape ? 32 : (compact ? 36 : 40))
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(active ? HousePalette.selectedChipBg : (hasLegal ? HousePalette.raised.opacity(0.9) : Color.white.opacity(0.16)))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(active ? HousePalette.dealerDiscBorder : HousePalette.hairline, lineWidth: 1)
                                    )
                                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(RoomChoicePressStyle(isSelected: active, cornerRadius: 8))
                            .disabled(!hasLegal || isActionLocked)
                            .accessibilityAddTraits(active ? .isSelected : [])
                        }
                    }

                    // Strain Row (`♣`, `♦`, `♥`, `♠`, `NT`)
                    HStack(spacing: compact ? 4 : 6) {
                        ForEach(BridgeStrainWire.allCases, id: \.self) { strain in
                            let option = BridgeBidOption(level: selectedLevel, strain: strain)
                            let legal = legalBidSet.contains(option)
                            let isRed = strain == .hearts || strain == .diamonds
                            Button {
                                guard legal, !isActionLocked else { return }
                                HouseHaptics.medium()
                                submitLockedAction([
                                    "action": "bid",
                                    "level": .from(selectedLevel),
                                    "strain": .string(strain.rawValue),
                                ])
                            } label: {
                                Text("\(selectedLevel)\(strain.symbol)")
                                    .font(.system(size: compact ? 13 : 15, weight: .heavy))
                                    .foregroundStyle(
                                        legal
                                            ? (isRed ? HousePalette.cardCrimson : HousePalette.parchmentInk)
                                            : HousePalette.textSecondary
                                    )
                                    .frame(maxWidth: .infinity)
                                    .frame(minHeight: profile.isPhoneLandscape ? 34 : (compact ? 38 : 42))
                                    .background(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .fill(legal ? HousePalette.parchmentChip : Color.white.opacity(0.16))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .strokeBorder(legal ? HousePalette.dealerDiscBorder : HousePalette.hairline, lineWidth: 1)
                                    )
                                    .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                            .buttonStyle(TableControlButtonStyle(cornerRadius: 9))
                            .disabled(!legal || isActionLocked)
                        }
                    }

                    // Permanent Call Slots: Pass | X Double | XX Redouble
                    HStack(spacing: compact ? 5 : 7) {
                        Button {
                            guard state.legal.canPass, !isActionLocked else { return }
                            HouseHaptics.light()
                            submitLockedAction(["action": "pass"])
                        } label: {
                            Text("Pass")
                                .font(.system(size: compact ? 12.5 : 14, weight: .bold))
                                .foregroundStyle(HousePalette.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: profile.isPhoneLandscape ? 32 : (compact ? 38 : 40))
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(Color(red: 28.0 / 255.0, green: 92.0 / 255.0, blue: 62.0 / 255.0).opacity(state.legal.canPass ? 0.95 : 0.65))
                                )
                                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(HousePalette.hairlineStrong, lineWidth: 1))
                                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        .buttonStyle(TableControlButtonStyle(cornerRadius: 9))
                        .disabled(!state.legal.canPass || isActionLocked)

                        Button {
                            guard state.legal.canDouble, !isActionLocked else { return }
                            HouseHaptics.medium()
                            submitLockedAction(["action": "double"])
                        } label: {
                            Text("X")
                                .font(.system(size: compact ? 12.5 : 14, weight: .black))
                                .foregroundStyle(state.legal.canDouble ? Color.white : HousePalette.textSecondary)
                                .frame(width: compact ? 52 : 72)
                                .frame(minHeight: profile.isPhoneLandscape ? 32 : (compact ? 38 : 40))
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(state.legal.canDouble ? HousePalette.cardCrimson : HousePalette.well.opacity(0.70))
                                )
                                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(HousePalette.hairline, lineWidth: 1))
                                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        .buttonStyle(TableControlButtonStyle(cornerRadius: 9))
                        .disabled(!state.legal.canDouble || isActionLocked)

                        Button {
                            guard state.legal.canRedouble, !isActionLocked else { return }
                            HouseHaptics.medium()
                            submitLockedAction(["action": "redouble"])
                        } label: {
                            Text("XX")
                                .font(.system(size: compact ? 12.5 : 14, weight: .black))
                                .foregroundStyle(state.legal.canRedouble ? Color.white : HousePalette.textSecondary)
                                .frame(width: compact ? 54 : 74)
                                .frame(minHeight: profile.isPhoneLandscape ? 32 : (compact ? 38 : 40))
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(state.legal.canRedouble ? HousePalette.contrastDiamond : HousePalette.well.opacity(0.70))
                                )
                                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(HousePalette.hairline, lineWidth: 1))
                                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        .buttonStyle(TableControlButtonStyle(cornerRadius: 9))
                        .disabled(!state.legal.canRedouble || isActionLocked)
                    }
                }
                .padding(profile.isPhoneLandscape ? 7 : (compact ? 9 : 13))
                .frame(maxWidth: profile.isPhoneLandscape ? 320 : (compact ? 250 : 440))
                .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
            }
        }
    }

    private func trickCascadeCluster(profile: TableLayoutProfile) -> some View {
        let plays = state.currentTrick
        let lastTrick = plays.isEmpty ? state.lastTrick : nil
        let metrics = TrickCascadeMetrics(
            profile: profile,
            totalSlots: 4,
            compactBetweenSideChairs: true
        )

        return VStack(spacing: 4) {
            ZStack {
                if !plays.isEmpty {
                    ForEach(Array(plays.enumerated()), id: \.element.id) { idx, play in
                        let pos = metrics.placement(for: idx, totalSlots: 4)
                        PlayingCardView(
                            card: play.card.toPitchCard(),
                            prefs: prefs,
                            size: .table,
                            displayMode: .fanSideIndex,
                            explicitWidth: metrics.cardWidth,
                            directionalShadowX: -5
                        )
                        .rotationEffect(.degrees(pos.angle))
                        .overlay(alignment: pos.labelAbove ? .top : .bottom) {
                            let label = play.seat == seatID ? "You" : seatDisplayName(play.seat)
                            let pillFloor = CGFloat(PlayerName.fontSize(for: label))
                            let pillSize = CGFloat(PlayerName.displayFontSize(for: label, preferred: profile.isCompact ? 11 : 12))
                            Text(label)
                                .font(.system(size: pillSize, weight: .semibold))
                                .foregroundStyle(HousePalette.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(pillFloor / pillSize)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(HousePalette.well.opacity(0.84), in: Capsule())
                                .frame(maxWidth: max(metrics.maxPillWidth, 72))
                                .offset(y: pos.labelAbove ? -(profile.isCompact ? 20 : 24) : (profile.isCompact ? 20 : 24))
                        }
                        .offset(x: pos.x, y: pos.y)
                        .zIndex(Double(idx))
                    }
                } else if let last = lastTrick, !last.plays.isEmpty {
                    Button {
                        HouseHaptics.light()
                        showLastTrickSheet = true
                    } label: {
                        ZStack {
                            ForEach(Array(last.plays.enumerated()), id: \.element.id) { idx, play in
                                let pos = metrics.placement(for: idx, totalSlots: 4)
                                let isWinner = play.seat == last.winner
                                PlayingCardView(
                                    card: play.card.toPitchCard(),
                                    prefs: prefs,
                                    size: .table,
                                    displayMode: .fanSideIndex,
                                    explicitWidth: metrics.cardWidth,
                                    directionalShadowX: -5
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: max(5, metrics.cardWidth * 0.10), style: .continuous)
                                        .strokeBorder(isWinner ? HousePalette.cardLiftRim : Color.clear, lineWidth: 2)
                                )
                                .rotationEffect(.degrees(pos.angle))
                                .overlay(alignment: pos.labelAbove ? .top : .bottom) {
                                    let label = play.seat == seatID ? "You" : seatDisplayName(play.seat)
                                    let pillFloor = CGFloat(PlayerName.fontSize(for: label))
                                    let pillSize = CGFloat(PlayerName.displayFontSize(for: label, preferred: profile.isCompact ? 11 : 12))
                                    Text(label)
                                        .font(.system(size: pillSize, weight: isWinner ? .bold : .semibold))
                                        .foregroundStyle(isWinner ? HousePalette.textPrimary : HousePalette.textSecondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(pillFloor / pillSize)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(HousePalette.well.opacity(0.84), in: Capsule())
                                        .frame(maxWidth: max(metrics.maxPillWidth, 72))
                                        .offset(y: pos.labelAbove ? -(profile.isCompact ? 20 : 24) : (profile.isCompact ? 20 : 24))
                                }
                                .offset(x: pos.x, y: pos.y)
                                .zIndex(Double(idx))
                            }
                        }
                        .opacity(0.90)
                        .frame(width: metrics.containerWidth, height: metrics.containerHeight)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(FeltChromePressStyle(cornerRadius: 12))
                    .accessibilityLabel("Review Trick \(last.number), won by \(last.winner == seatID ? "You" : seatDisplayName(last.winner))")
                } else {
                    Text("Trick \(state.trickNumber)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HousePalette.textSecondary.opacity(0.82))
                }
            }
            .frame(width: metrics.containerWidth, height: metrics.containerHeight)
        }
    }

    // MARK: - Last Trick Review Sheet & Claim Sheet (RoomSheet — Crisp in Light & Dark!)

    private func lastTrickReviewSheet(_ trick: BridgeCompletedTrickWire) -> some View {
        let winnerName = trick.winner == seatID ? "You" : seatDisplayName(trick.winner)
        return RoomSheet(
            title: "Trick \(trick.number)",
            subtitle: "Led \(trick.ledSuit.symbol) · Won by \(winnerName)"
        ) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(Array(trick.plays.enumerated()), id: \.element.id) { idx, play in
                        let isWinner = play.seat == trick.winner
                        let playerName = play.seat == seatID ? "You" : seatDisplayName(play.seat)
                        VStack(spacing: 6) {
                            PlayingCardView(
                                card: play.card.toPitchCard(),
                                prefs: prefs,
                                size: .table,
                                explicitWidth: 64
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                    .strokeBorder(isWinner ? CardHandTone.blue : Color.clear, lineWidth: 2.2)
                            )

                            VStack(spacing: 2) {
                                let sheetFloor = CGFloat(PlayerName.fontSize(for: playerName))
                                let sheetSize = CGFloat(PlayerName.displayFontSize(for: playerName, preferred: 13))
                                Text(playerName)
                                    .font(.system(size: sheetSize, weight: isWinner ? .bold : .semibold))
                                    .foregroundStyle(isWinner ? Room.accent : Room.ink)
                                    .lineLimit(1)
                                    .minimumScaleFactor(sheetFloor / sheetSize)
                                Text(idx == 0 ? "Led" : (isWinner ? "Won" : "#\(idx + 1)"))
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(isWinner ? Room.accent : Room.muted)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 18)
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private var claimTricksSheet: some View {
        let maxTricks = max(1, state.legal.maxClaimTricks ?? 1)
        let clamped = min(maxTricks, max(0, claimTricksCount))
        return RoomSheet(
            title: "Claim Tricks",
            subtitle: "\(maxTricks) \(maxTricks == 1 ? "trick" : "tricks") left in this deal",
            action: "Cancel",
            onFinish: { showClaimSheet = false }
        ) {
            VStack(alignment: .leading, spacing: 18) {
                Text("Opponents review and accept or play on.")
                    .font(.subheadline)
                    .foregroundStyle(Room.muted)
                    .padding(.top, 14)

                Button {
                    HouseHaptics.medium()
                    showClaimSheet = false
                    submitLockedAction([
                        "action": "propose_claim",
                        "tricks": .from(maxTricks),
                    ])
                } label: {
                    Text("Claim all \(maxTricks) remaining")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(RoomButton(expanded: true))

                RoomLine()

                VStack(alignment: .leading, spacing: 10) {
                    Text("Or claim a specific count")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Room.muted)

                    HStack(spacing: 14) {
                        Button {
                            HouseHaptics.selection()
                            claimTricksCount = max(0, clamped - 1)
                        } label: {
                            Image(systemName: "minus")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(Room.ink)
                                .frame(width: 44, height: 44)
                                .background(Room.ground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Room.rule, lineWidth: 1))
                                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(TableControlButtonStyle(cornerRadius: 10, pressFill: Room.accent.opacity(0.10)))
                        .disabled(clamped <= 0)
                        .accessibilityLabel("Decrease tricks claimed")

                        Text("\(clamped) of \(maxTricks)")
                            .font(.title3.weight(.bold).monospacedDigit())
                            .foregroundStyle(Room.ink)
                            .frame(minWidth: 86)

                        Button {
                            HouseHaptics.selection()
                            claimTricksCount = min(maxTricks, clamped + 1)
                        } label: {
                            Image(systemName: "plus")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(Room.ink)
                                .frame(width: 44, height: 44)
                                .background(Room.ground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Room.rule, lineWidth: 1))
                                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(TableControlButtonStyle(cornerRadius: 10, pressFill: Room.accent.opacity(0.10)))
                        .disabled(clamped >= maxTricks)
                        .accessibilityLabel("Increase tricks claimed")

                        Spacer(minLength: 4)

                        Button("Propose \(clamped)") {
                            HouseHaptics.medium()
                            showClaimSheet = false
                            submitLockedAction([
                                "action": "propose_claim",
                                "tricks": .from(clamped),
                            ])
                        }
                        .buttonStyle(RoomButton())
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private func proposalBanner(
        text: String,
        canAccept: Bool,
        canReject: Bool,
        onAccept: @escaping () -> Void,
        onReject: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Text(text)
                .font(.caption.weight(.semibold))
                .foregroundStyle(HousePalette.textPrimary)
            Spacer(minLength: 4)
            if canAccept {
                Button("Accept", action: onAccept)
                    .buttonStyle(IvoryCommitButtonStyle(compact: true))
                    .disabled(isActionLocked)
            }
            if canReject {
                Button(action: onReject) {
                    Text("Play On")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HousePalette.textSecondary)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 40)
                        .background(HousePalette.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(TableControlButtonStyle(cornerRadius: 8))
                .disabled(isActionLocked)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
    }

    private func summaryPhase(profile: TableLayoutProfile) -> some View {
        let centerPad = VStack(spacing: 14) {
            if let breakdown = state.lastBreakdown {
                let headline = breakdown.passedOut
                    ? "Deal \(breakdown.dealNumber) · Passed Out"
                    : "Deal \(breakdown.dealNumber) · \(breakdown.contract?.label ?? "Contract") \(breakdown.made ? "Made" : "Down \(breakdown.undertricks)")"
                VStack(spacing: 3) {
                    Text(headline)
                        .font(.system(size: profile.isCompact ? 19 : 22, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)
                    if !breakdown.passedOut {
                        Text("Declarer won \(breakdown.declarerTricks) of 13 tricks")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(HousePalette.textSecondary)
                    }
                }
            }

            if let last = state.lastTrick, !last.plays.isEmpty, !(state.lastBreakdown?.passedOut ?? false) {
                let cardW: CGFloat = profile.isCompact ? 42 : 50
                let winnerName = last.winner == seatID ? "You" : seatDisplayName(last.winner)
                VStack(spacing: 5) {
                    HStack(spacing: profile.isCompact ? 6 : 10) {
                        ForEach(last.plays) { play in
                            let isWinner = play.seat == last.winner
                            VStack(spacing: 3) {
                                PlayingCardView(
                                    card: play.card.toPitchCard(),
                                    prefs: prefs,
                                    size: .table,
                                    explicitWidth: cardW
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: max(4, cardW * 0.10), style: .continuous)
                                        .strokeBorder(isWinner ? HousePalette.cardLiftRim : Color.clear, lineWidth: 1.8)
                                )
                                Text(play.seat == seatID ? "You" : seatDisplayName(play.seat))
                                    .font(.caption2.weight(isWinner ? .bold : .medium))
                                    .foregroundStyle(isWinner ? HousePalette.textPrimary : HousePalette.textSecondary)
                            }
                        }
                    }
                    Text("Trick \(last.number) · Won by \(winnerName)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(HousePalette.textSecondary)
                }
                .padding(.vertical, 4)
            }

            BridgePaperTPadView(
                state: state,
                scores: snapshot.scores,
                seatID: seatID,
                isFinished: snapshot.finished,
                compact: profile.isCompact
            )

            if state.legal.canNextHand && !snapshot.finished {
                Button {
                    HouseHaptics.medium()
                    submitLockedAction(["action": "next_hand"])
                } label: {
                    Text("Next Deal")
                        .frame(maxWidth: profile.isCompact ? .infinity : 240)
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: false))
                .disabled(isActionLocked)
            } else if snapshot.finished, let restart = menuExtras?.onStartNewGame {
                DealAgainButton(restart: restart)
            }
        }

        return Group {
            if profile.isWide {
                VStack(spacing: 0) {
                    seatPod(partnerSeat, direction: .down, placement: .below, compact: false)
                        .padding(.top, 4)

                    HStack(alignment: .center, spacing: 14) {
                        seatPod(leftSeat, direction: .trailing, placement: .below, compact: false)
                            .padding(.leading, profile.isLandscape ? 22 : 12)

                        Spacer(minLength: 8)
                        ScrollView(showsIndicators: false) {
                            centerPad
                                .frame(maxWidth: 460)
                                .padding(.vertical, 8)
                        }
                        .frame(maxWidth: 480)
                        .layoutPriority(1)
                        Spacer(minLength: 8)

                        seatPod(rightSeat, direction: .leading, placement: .below, compact: false)
                            .padding(.trailing, profile.isLandscape ? 22 : 12)
                    }
                    .frame(maxHeight: .infinity)

                    HStack {
                        TableSeatPod(
                            name: displaySeatLabel(seat: seatID, compass: myCompass),
                            videoState: presence.selfVideoState(isActiveTurn: false),
                            floorName: seatDisplayName(seatID),
                            seatID: seatID,
                            isSelf: true,
                            isDealer: state.dealer == seatID,
                            compact: false
                        )
                        Spacer()
                    }
                    .padding(.horizontal, profile.isLandscape ? 24 : 16)
                    .padding(.bottom, 14)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 6) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            seatPod(partnerSeat, direction: .down, placement: .below, compact: true, horizontalCompact: profile.isPhoneLandscape)
                            seatPod(leftSeat, direction: .down, placement: .below, compact: true, horizontalCompact: profile.isPhoneLandscape)
                            seatPod(rightSeat, direction: .down, placement: .below, compact: true, horizontalCompact: profile.isPhoneLandscape)
                            TableSeatPod(
                                name: displaySeatLabel(seat: seatID, compass: myCompass),
                                videoState: presence.selfVideoState(isActiveTurn: false),
                                floorName: seatDisplayName(seatID),
                                seatID: seatID,
                                isSelf: true,
                                isDealer: state.dealer == seatID,
                                compact: true,
                                horizontalCompact: profile.isPhoneLandscape
                            )
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity)

                    ScrollView(showsIndicators: false) {
                        centerPad
                            .frame(maxWidth: 500)
                            .padding(14)
                    }
                }
            }
        }
    }
}

// MARK: - Pitch-Elevated Responsive 4-Column Exposed Dummy

private struct BridgeElevatedDummyColumnsView: View {
    let columns: [BridgeDummyColumn]
    let prefs: PersonalPrefs
    let profile: TableLayoutProfile
    let maxWidth: CGFloat
    let maxHeight: CGFloat
    let playableIDs: Set<UInt32>
    let isDeclarerTurn: Bool
    let selectedID: UInt32?
    let onSelectCard: (WireCard) -> Void
    let onCommitCard: (WireCard) -> Void
    let onInertTap: () -> Void

    @State private var swipingCardID: UInt32? = nil

    private var columnSpacing: CGFloat {
        if profile.isPhoneLandscape { return 4 }
        if profile.isCompact { return 5 }
        return 12
    }

    private var cardWidth: CGFloat {
        let base: CGFloat = profile.isPhoneLandscape ? 46 : (profile.isCompact ? 56 : (profile.isLandscape ? 74 : 66))
        let colCount = CGFloat(max(1, columns.count))
        let fitWidth = floor((maxWidth - columnSpacing * max(0, colCount - 1)) / colCount)
        return max(34, min(base, fitWidth))
    }

    private var cardHeight: CGFloat {
        cardWidth * 1.404
    }

    private var tabReserve: CGFloat {
        max(20, round(cardWidth * 0.36))
    }

    private var maxCardsInColumn: Int {
        max(1, columns.map(\.cards.count).max() ?? 1)
    }

    private var headerReserve: CGFloat { 18 }

    private var verticalStep: CGFloat {
        let base: CGFloat = profile.isPhoneLandscape ? 16 : (profile.isCompact ? 22 : (profile.isLandscape ? 30 : 26))
        guard maxCardsInColumn > 1 else { return base }
        let usable = max(cardHeight + 14, maxHeight - headerReserve - tabReserve - 4)
        let adaptive = floor((usable - cardHeight) / CGFloat(maxCardsInColumn - 1))
        let minReadable: CGFloat = profile.isCompact ? 14 : 18
        return min(base, max(minReadable, adaptive))
    }

    private var naturalHeight: CGFloat {
        headerReserve + cardHeight + CGFloat(max(0, maxCardsInColumn - 1)) * verticalStep + tabReserve + 4
    }

    var body: some View {
        let grid = HStack(alignment: .top, spacing: columnSpacing) {
            ForEach(columns) { col in
                let colHeight = cardHeight + CGFloat(max(0, col.cards.count - 1)) * verticalStep
                VStack(spacing: 3) {
                    HStack(spacing: 2.5) {
                        Image(systemName: col.suit.playingSuit.sfSymbolName)
                            .font(.system(size: profile.isCompact ? 9.5 : 11, weight: .bold))
                            .foregroundStyle(col.suit.feltTint(highContrast: prefs.highContrast))
                        if col.isTrump {
                            Text("T")
                                .font(.system(size: 8, weight: .heavy))
                                .foregroundStyle(HousePalette.selectedChipInk)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(HousePalette.selectedChipBg, in: Capsule())
                        }
                    }
                    .frame(height: 14)

                    ZStack(alignment: .top) {
                        ForEach(Array(col.cards.enumerated()), id: \.element.id) { idx, card in
                            let playable = isDeclarerTurn && playableIDs.contains(card.id)
                            let selected = playable && selectedID == card.id && swipingCardID == nil
                            let tone: CardHandTone = playable ? .choice : .resting
                            BridgeDummyFocusCard(
                                card: card,
                                prefs: prefs,
                                cardWidth: cardWidth,
                                cornerRadius: profile.isCompact ? 6 : 8,
                                tone: tone,
                                isSelected: selected,
                                onDraggingChanged: { dragging in
                                    if dragging { swipingCardID = card.id }
                                    else if swipingCardID == card.id { swipingCardID = nil }
                                },
                                onSelect: { onSelectCard(card) },
                                onCommit: { onCommitCard(card) },
                                onInertTap: onInertTap
                            )
                            .offset(y: CGFloat(idx) * verticalStep)
                            .zIndex(swipingCardID == card.id ? 60 : (selected ? 40 : Double(idx)))
                        }
                    }
                    .padding(.top, tabReserve)
                    .frame(width: cardWidth, height: colHeight + tabReserve, alignment: .top)
                }
            }
        }

        if naturalHeight > maxHeight + 4 {
            ScrollView(.vertical, showsIndicators: false) {
                grid
                    .padding(.bottom, 4)
            }
            .frame(maxHeight: maxHeight)
        } else {
            grid
        }
    }
}

private struct BridgeDummyFocusCard: View {
    let card: WireCard
    let prefs: PersonalPrefs
    let cardWidth: CGFloat
    let cornerRadius: CGFloat
    let tone: CardHandTone
    let isSelected: Bool
    let onDraggingChanged: (Bool) -> Void
    let onSelect: () -> Void
    let onCommit: () -> Void
    let onInertTap: () -> Void

    @GestureState private var isGestureActive = false
    @State private var dragOffset: CGFloat = 0
    @State private var isSwipingUp = false
    @State private var suppressNextTap = false

    private var isPlayable: Bool { tone == .choice }
    private var cardHeight: CGFloat { cardWidth * 1.404 }
    private var tabHeight: CGFloat { max(20, round(cardWidth * 0.36)) }

    private func isUpwardSwipe(_ t: CGSize) -> Bool {
        -t.height > abs(t.width) * 1.15 && t.height < -14
    }

    private func commitsSwipe(_ t: CGSize) -> Bool {
        -t.height > max(36, abs(t.width) * 1.15)
    }

    var body: some View {
        let showTab = isSelected && isPlayable && !isSwipingUp
        let marked = isSelected || (isPlayable && isSwipingUp && -dragOffset > 36)
        let tabRadius = min(7, cardWidth * 0.12)

        Group {
            if isPlayable {
                Button {
                    if suppressNextTap {
                        suppressNextTap = false
                        return
                    }
                    if isSelected { onCommit() } else { onSelect() }
                } label: {
                    VStack(spacing: -2) {
                        if showTab {
                            Text("Play \(card.shortLabel)")
                                .font(.system(size: min(12, max(9, cardWidth * 0.20)), weight: .bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.55)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 3)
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
                            size: .table,
                            displayMode: .cascadeTopStrip,
                            isPlayable: true,
                            isDimmed: false,
                            isSelected: marked,
                            explicitWidth: cardWidth,
                            explicitCornerRadius: cornerRadius,
                            useWarmStock: true,
                            handTone: tone
                        )
                    }
                    .contentShape(
                        CardWithTabShape(
                            cardWidth: cardWidth,
                            cardHeight: cardHeight,
                            tabWidth: showTab ? cardWidth : 0,
                            tabHeight: showTab ? tabHeight : 0,
                            alignTrailing: false
                        )
                    )
                }
                .buttonStyle(DirectTableButtonStyle())
                .accessibilityLabel((isSelected ? "Play from dummy, " : "Select from dummy, ") + card.accessibleName)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .simultaneousGesture(
                    DragGesture(minimumDistance: 14, coordinateSpace: .global)
                        .updating($isGestureActive) { _, active, _ in active = true }
                        .onChanged { value in
                            let t = value.translation
                            if isUpwardSwipe(t) {
                                if !isSwipingUp {
                                    isSwipingUp = true
                                    suppressNextTap = true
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
                                onCommit()
                            } else {
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                                    dragOffset = 0
                                }
                            }
                            DispatchQueue.main.async {
                                suppressNextTap = false
                            }
                        }
                )
                .onChange(of: isGestureActive) { _, active in
                    if !active && (isSwipingUp || dragOffset != 0) {
                        isSwipingUp = false
                        onDraggingChanged(false)
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            dragOffset = 0
                        }
                        DispatchQueue.main.async {
                            suppressNextTap = false
                        }
                    }
                }
                .offset(y: dragOffset)
                .frame(width: cardWidth, height: cardHeight, alignment: .bottom)
            } else {
                PlayingCardView(
                    card: card.toPitchCard(),
                    prefs: prefs,
                    size: .table,
                    displayMode: .cascadeTopStrip,
                    isPlayable: false,
                    isDimmed: false,
                    isSelected: false,
                    explicitWidth: cardWidth,
                    explicitCornerRadius: cornerRadius,
                    useWarmStock: true,
                    handTone: tone
                )
                .contentShape(Rectangle())
                .onTapGesture { onInertTap() }
                .accessibilityLabel("Dummy " + card.accessibleName)
                .frame(width: cardWidth, height: cardHeight, alignment: .bottom)
            }
        }
        .onChange(of: isPlayable) { _, playable in
            if !playable && (isSwipingUp || dragOffset != 0 || suppressNextTap) {
                isSwipingUp = false
                dragOffset = 0
                suppressNextTap = false
                onDraggingChanged(false)
            }
        }
    }
}
