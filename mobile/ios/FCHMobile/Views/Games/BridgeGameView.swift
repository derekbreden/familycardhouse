import SwiftUI
import FCHMobileCore

/// Phase 2 Sunday Parlor Arc — Bridge (4-player partnerships, Bidding Box, 4-Column Exposed Dummy).
/// Full-bleed radial baize, compass parlor ring, symmetric 4:3 Self-Chair wearing the exclusive
/// `#F4B942` Turn Beacon, single-row void-aware alternating 13-card Jumbo fan, permanent X/XX
/// Bidding Box, overlapping play-order trick cascade, peeking T-Pad, and 4-column `.cascadeTopStrip` Dummy.
struct BridgeGameView: View {
    let snapshot: SeatViewSnapshot
    let state: BridgeSeatState
    let seatID: String
    let isSolo: Bool
    let presence: TablePresenceContext
    let prefs: PersonalPrefs
    let onAction: (JSONValue) -> Void

    @Environment(TableMenuExtras.self) private var menuExtras: TableMenuExtras?

    @State private var selectedLevel: Int = 1
    @State private var inspectedCardID: UInt32? = nil
    @State private var showScoreSheet = false
    @State private var showAuctionSheet = false
    @State private var scoreOverlayShowsAuction = false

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

    private func isOpaqueHostSeatID(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard lower.hasPrefix("seat_") else { return false }
        let suffix = lower.dropFirst(5)
        return suffix.count >= 4 && suffix.allSatisfy { $0.isHexDigit || $0 == "-" || $0 == "_" }
    }

    private func seatDisplayName(_ rawSeat: String) -> String {
        if rawSeat == seatID {
            if !isOpaqueHostSeatID(rawSeat) {
                return TableSeatFormatting.displayName(rawSeat, selfSeatID: seatID)
            }
            let local = PersonalPrefs.sanitizeDisplayName(prefs.displayName)
            return local.isEmpty ? "You" : local
        }
        if isOpaqueHostSeatID(rawSeat) {
            if let compassKey = state.compassSeats.first(where: { $0.value == rawSeat })?.key {
                return fullCompassName(compassKey)
            }
            if let idx = state.seats.firstIndex(of: rawSeat), compassOrder.indices.contains(idx) {
                return fullCompassName(compassOrder[idx])
            }
            return "Player"
        }
        return TableSeatFormatting.displayName(rawSeat, selfSeatID: seatID)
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

    /// Which physical chair is currently holding the ONE `#F4B942` Turn Beacon.
    private var activeBeaconSeat: String? {
        if snapshot.phase == "play" { return state.controllingSeat }
        return snapshot.activeSeats.count == 1 ? snapshot.activeSeats.first : nil
    }

    private var isMySelfTurn: Bool {
        activeBeaconSeat == seatID
    }

    private var isControllingDummyNow: Bool {
        snapshot.phase == "play"
            && state.controllingSeat == seatID
            && state.legal.playFromSeat != nil
            && state.legal.playFromSeat != seatID
    }

    private var iAmExposedDummy: Bool {
        snapshot.phase == "play"
            && state.dummyExposed
            && state.contract?.dummy == seatID
    }

    private var activeTurnLabel: String {
        switch snapshot.phase {
        case "auction": return "BIDDING"
        case "play": return "PLAYING"
        default: return "TURN"
        }
    }

    private var myTurnLabel: String {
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
        let nsSeats = state.partnerships["NS"] ?? [state.compassSeats["N"] ?? "North", state.compassSeats["S"] ?? "South"]
        return nsSeats.contains(seatID)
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

    private func syncMenuExtras() {
        guard let menuExtras else { return }
        if state.auction.history.isEmpty {
            menuExtras.items = []
        } else {
            let count = state.auction.history.count
            menuExtras.items = [
                TableMenuExtraItem(
                    id: "bridge_auction_record",
                    icon: "list.number",
                    title: "Auction Record",
                    subtitle: "\(count) \(count == 1 ? "call" : "calls") this deal",
                    action: {
                        showScoreSheet = false
                        showAuctionSheet = true
                    }
                ),
            ]
        }
    }

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            let isSummary = snapshot.phase == "hand_summary" || snapshot.phase == "game_over" || snapshot.finished
            VStack(spacing: 0) {
                floatingStatusBar(profile: profile)

                if let claim = state.pendingClaim {
                    proposalBanner(
                        text: "\(seatDisplayName(claim.proposer)) claims \(claim.tricksClaimed) of \(claim.remainingTricks) tricks",
                        canAccept: state.legal.canAcceptClaim,
                        canReject: state.legal.canRejectClaim,
                        onAccept: { onAction(["action": "accept_claim"]) },
                        onReject: { onAction(["action": "reject_claim"]) }
                    )
                    .padding(.horizontal, profile.isWide ? 20 : 12)
                    .padding(.top, 4)
                }

                if snapshot.finished {
                    summaryPhase(profile: profile)
                } else {
                    switch snapshot.phase {
                    case "hand_summary", "game_over":
                        summaryPhase(profile: profile)
                    default:
                        activeBridgeTable(size: geo.size, profile: profile)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                if !isSummary {
                    PeekingScoreSheetEdge(
                        preview: .bridgeTPad(weTotal: weScore, theyTotal: theyScore),
                        compact: profile.isCompact
                    ) {
                        scoreOverlayShowsAuction = false
                        showAuctionSheet = false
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
            .peekingPaperOverlay(isPresented: $showAuctionSheet) {
                BridgeCompassAuctionPadView(
                    history: state.auction.history,
                    compassSeats: state.compassSeats,
                    seatID: seatID,
                    compact: profile.isCompact
                )
            }
        }
        .onChange(of: state.dealNumber) { _, _ in
            selectedLevel = max(1, minLegalLevel)
            inspectedCardID = nil
            syncMenuExtras()
        }
        .onChange(of: snapshot.phase) { _, newPhase in
            inspectedCardID = nil
            if newPhase == "auction" {
                selectedLevel = max(1, minLegalLevel)
            }
            if newPhase == "hand_summary" || newPhase == "game_over" {
                showScoreSheet = false
                showAuctionSheet = false
            }
        }
        .onChange(of: state.auction.history.count) { _, _ in
            syncMenuExtras()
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
            syncMenuExtras()
        }
        .onDisappear {
            menuExtras?.items = []
        }
    }

    private func bridgePaperToggleButton(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            HouseHaptics.selection()
            action()
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(active ? HousePalette.selectedChipInk : HousePalette.textSecondary)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(
                    active ? HousePalette.selectedChipBg : Color.clear,
                    in: Capsule(style: .continuous)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Quiet Top Floating Bar (Borderless Contract & Vulnerability Only)

    @ViewBuilder
    private func floatingStatusBar(profile: TableLayoutProfile) -> some View {
        if state.contract != nil || vulnerabilityLabel != nil {
            HStack(spacing: 6) {
                if let contract = state.contract {
                    Text(contract.label)
                        .font(.system(size: profile.isCompact ? 13 : 14.5, weight: .black))
                        .foregroundStyle(
                            (contract.strain == .hearts || contract.strain == .diamonds)
                                ? Color(red: 245.0 / 255.0, green: 128.0 / 255.0, blue: 136.0 / 255.0)
                                : HousePalette.textPrimary
                        )
                    Text("by \(contract.declarer == seatID ? "You" : seatDisplayName(contract.declarer))")
                        .font(.system(size: profile.isCompact ? 12 : 13.5, weight: .semibold))
                        .foregroundStyle(HousePalette.textSecondary)
                    Text("·")
                        .foregroundStyle(HousePalette.textMuted)
                    Text("Tricks NS \(state.tricksWon.ns) · EW \(state.tricksWon.ew)")
                        .font(.system(size: profile.isCompact ? 12 : 13.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(HousePalette.textPrimary)
                }

                if let vul = vulnerabilityLabel {
                    if state.contract != nil {
                        Text("·")
                            .foregroundStyle(HousePalette.textMuted)
                    }
                    Text(vul)
                        .font(.system(size: profile.isCompact ? 12 : 13.5, weight: .semibold))
                        .foregroundStyle(Color(red: 245.0 / 255.0, green: 152.0 / 255.0, blue: 146.0 / 255.0))
                }

                Spacer(minLength: 6)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.82)
            .padding(.leading, (profile.isWide ? 18 : 12) + 2)
            .padding(.trailing, profile.isCompact ? 82 : 98)
            .padding(.top, 2)
            .padding(.bottom, 4)
        }
    }

    // MARK: - Active Full-Bleed Compass Table

    private func activeBridgeTable(size: CGSize, profile: TableLayoutProfile) -> some View {
        let fanBudgetWidth: CGFloat = profile.isCompact
            ? size.width - 6
            : max(200, size.width - 380)

        return VStack(spacing: 0) {
            // Partner (North) across top + exposed 4-column Dummy if North is Dummy
            VStack(spacing: profile.isCompact ? 4 : 8) {
                HStack(alignment: .top, spacing: 14) {
                    Spacer(minLength: 4)
                    seatPod(partnerSeat, direction: .down, placement: .trailing, compact: profile.isCompact)
                    Spacer(minLength: 4)
                }
                .padding(.top, profile.isLandscape ? 2 : 4)

                // If Partner is the exposed Dummy, fan out the 4 vertical columns right below Partner!
                if state.dummyExposed && state.contract?.dummy == partnerSeat.seat && !dummyColumns.isEmpty {
                    exposedDummyBlock(dummySeat: partnerSeat.seat, profile: profile)
                }

                // Middle Arena: West chair | Center Stage (Bidding Box / Overlapping Trick Cascade) | East chair
                HStack(alignment: .center, spacing: profile.isCompact ? 4 : 14) {
                    seatPod(leftSeat, direction: .trailing, placement: .below, compact: profile.isCompact, horizontalCompact: profile.isCompact)
                        .padding(.leading, profile.isWide ? 16 : 6)

                    Spacer(minLength: 4)
                    centerStage(profile: profile)
                        .layoutPriority(1)
                    Spacer(minLength: 4)

                    seatPod(rightSeat, direction: .leading, placement: .below, compact: profile.isCompact, horizontalCompact: profile.isCompact)
                        .padding(.trailing, profile.isWide ? 16 : 6)
                }
                .frame(maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Bottom Player Dock: Symmetric 4:3 Self-Chair + Single-Row 13-Card Void-Aware Fan
            ParlorPlayerDock(
                profile: profile,
                handedness: prefs.handedness,
                selfName: displaySeatLabel(seat: seatID, compass: myCompass),
                selfVideoState: presence.selfVideoState(isActiveTurn: isMySelfTurn),
                selfSeatID: seatID,
                selfStat: iAmExposedDummy ? "Dummy · Partner plays your hand" : "\(state.yourHand.count) cards",
                isDealer: state.dealer == seatID,
                isActiveTurn: isMySelfTurn,
                turnLabel: myTurnLabel,
                selfCallout: seatCallout(for: seatID),
                utility: {
                    if snapshot.phase == "play", !iAmExposedDummy, isMySelfTurn, !state.legal.playableCardIDs.isEmpty {
                        PlayCardButton(
                            hand: isControllingDummyNow ? (state.dummyHand ?? []) : state.yourHand,
                            playableIDs: state.legal.playableCardIDs,
                            selection: $inspectedCardID,
                            onAction: onAction
                        )
                    }
                },
                fan: {
                    let canPlayOwn = snapshot.phase == "play" && !iAmExposedDummy && state.legal.playFromSeat == seatID
                    HeldCardFan(
                        cards: orderedHand,
                        prefs: prefs,
                        profile: profile,
                        availableWidth: fanBudgetWidth,
                        playableIDs: canPlayOwn ? Set(state.legal.playableCardIDs) : [],
                        selectedIDs: iAmExposedDummy ? [] : (inspectedCardID.map { [$0] } ?? []),
                        dimNonPlayable: !iAmExposedDummy && (canPlayOwn || isControllingDummyNow),
                        onCardTap: (iAmExposedDummy || isControllingDummyNow) ? nil : { card in
                            inspectedCardID = inspectedCardID == card.id ? nil : card.id
                        }
                    )
                }
            )
            .padding(.bottom, profile.isLandscape ? 20 : (profile.isWide ? 18 : 8))
        }
    }

    private func seatPod(
        _ pair: (compass: String, seat: String),
        direction: BeaconLightDirection,
        placement: SeatCalloutPlacement,
        compact: Bool,
        horizontalCompact: Bool = false
    ) -> some View {
        let isActive = activeBeaconSeat == pair.seat
        let isDummy = state.contract?.dummy == pair.seat && state.dummyExposed
        let turnLbl: String = {
            if state.dummyExposed, state.turnHandSeat == state.contract?.dummy { return "PLAYS DUMMY" }
            return activeTurnLabel
        }()
        let count = state.handCounts[pair.seat] ?? 0

        return TableSeatPod(
            name: displaySeatLabel(seat: pair.seat, compass: pair.compass),
            videoState: presence.videoState(for: pair.seat, isActiveTurn: isActive),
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
            // Contract is already displayed top-left; show declarer badge only on non-self seat so Self-Chair stays clean!
            if contract.declarer == seat && seat != seatID { return .brass(contract.label) }
            if contract.dummy == seat && !state.dummyExposed { return .subtle("Dummy") }
        }
        return nil
    }

    // MARK: - Center Stage (Bidding Box OR Trick + Side Dummy)

    @ViewBuilder
    private func centerStage(profile: TableLayoutProfile) -> some View {
        switch snapshot.phase {
        case "auction":
            biddingBox(profile: profile)
        case "play":
            VStack(spacing: 8) {
                // If an opponent (West/East) is Dummy, show their labeled 4-column exposed Dummy cleanly beside the trick!
                if state.dummyExposed,
                   let dummySeat = state.contract?.dummy,
                   dummySeat != partnerSeat.seat,
                   dummySeat != seatID,
                   !dummyColumns.isEmpty
                {
                    exposedDummyBlock(dummySeat: dummySeat, profile: profile)
                }
                trickCascadeCluster(profile: profile)
            }
        default:
            EmptyView()
        }
    }

    private func exposedDummyBlock(dummySeat: String, profile: TableLayoutProfile) -> some View {
        let compass = compassForSeat(dummySeat)
        let ownerLabel = compass.isEmpty
            ? seatDisplayName(dummySeat)
            : displaySeatLabel(seat: dummySeat, compass: compass)
        let activeDummy = isControllingDummyNow && state.legal.playFromSeat == dummySeat
        let heading = activeDummy ? "\(ownerLabel) · Dummy · Play from Dummy" : "\(ownerLabel) · Dummy"

        return VStack(spacing: profile.isCompact ? 4 : 6) {
            Text(heading)
                .font(.system(size: profile.isCompact ? 10.5 : 12, weight: activeDummy ? .bold : .semibold))
                .foregroundStyle(activeDummy ? HousePalette.textPrimary : HousePalette.textSecondary)
                .padding(.horizontal, activeDummy ? 9 : 0)
                .padding(.vertical, activeDummy ? 2 : 0)
                .background(
                    activeDummy ? HousePalette.cardLiftRim.opacity(0.32) : Color.clear,
                    in: Capsule()
                )

            BridgeDummyColumnsView(
                columns: dummyColumns,
                prefs: prefs,
                profile: profile,
                playableIDs: Set(state.legal.playableCardIDs),
                isDeclarerTurn: state.legal.playFromSeat == dummySeat,
                selectedID: inspectedCardID,
                onCardTap: { card in
                    inspectedCardID = inspectedCardID == card.id ? nil : card.id
                }
            )
        }
        .padding(.horizontal, activeDummy ? (profile.isCompact ? 8 : 12) : 0)
        .padding(.vertical, activeDummy ? (profile.isCompact ? 6 : 8) : 0)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(activeDummy ? HousePalette.well.opacity(0.28) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(activeDummy ? HousePalette.cardLiftRim : Color.clear, lineWidth: 1.8)
        )
    }

    /// Authentic Bridge Bidding Box: ceramic-ivory selected level (`1..7`, ZERO gold!),
    /// 5 strain cards (`♣ ♦ ♥ ♠ NT`), and permanent `Pass` / `Double (X)` / `Redouble (XX)` slots.
    private func biddingBox(profile: TableLayoutProfile) -> some View {
        let canAct = state.legal.canPass || !state.legal.legalBids.isEmpty || state.legal.canDouble || state.legal.canRedouble

        return Group {
            if canAct {
                VStack(spacing: profile.isCompact ? 6 : 8) {
                    // Level Selector (`1` through `7`) — ceramic ivory active chip!
                    HStack(spacing: profile.isCompact ? 3.5 : 5) {
                        ForEach(1...7, id: \.self) { level in
                            let hasLegal = state.legal.legalBids.contains(where: { $0.level == level })
                            let active = selectedLevel == level
                            Button {
                                HouseHaptics.selection()
                                selectedLevel = level
                            } label: {
                                Text("\(level)")
                                    .font(.system(size: profile.isCompact ? 13 : 15, weight: .bold).monospacedDigit())
                                    .foregroundStyle(
                                        active
                                            ? HousePalette.selectedChipInk
                                            : (hasLegal ? HousePalette.textPrimary : Color(red: 172.0 / 255.0, green: 202.0 / 255.0, blue: 190.0 / 255.0).opacity(0.75))
                                    )
                                    .frame(maxWidth: .infinity)
                                    .frame(height: profile.isCompact ? 30 : 36)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(active ? HousePalette.selectedChipBg : (hasLegal ? HousePalette.raised.opacity(0.9) : Color.white.opacity(0.08)))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(active ? HousePalette.dealerDiscBorder : HousePalette.hairline, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                            .disabled(!hasLegal)
                        }
                    }

                    // Strain Row (`♣`, `♦`, `♥`, `♠`, `NT`)
                    HStack(spacing: profile.isCompact ? 4 : 6) {
                        ForEach(BridgeStrainWire.allCases, id: \.self) { strain in
                            let option = BridgeBidOption(level: selectedLevel, strain: strain)
                            let legal = legalBidSet.contains(option)
                            let isRed = strain == .hearts || strain == .diamonds
                            Button {
                                HouseHaptics.medium()
                                onAction([
                                    "action": "bid",
                                    "level": .from(selectedLevel),
                                    "strain": .string(strain.rawValue),
                                ])
                            } label: {
                                Text("\(selectedLevel)\(strain.symbol)")
                                    .font(.system(size: profile.isCompact ? 13 : 15, weight: .heavy))
                                    .foregroundStyle(
                                        legal
                                            ? (isRed ? HousePalette.cardCrimson : HousePalette.parchmentInk)
                                            : Color(red: 172.0 / 255.0, green: 202.0 / 255.0, blue: 190.0 / 255.0).opacity(0.82)
                                    )
                                    .frame(maxWidth: .infinity)
                                    .frame(height: profile.isCompact ? 34 : 40)
                                    .background(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .fill(legal ? HousePalette.parchmentChip : Color.white.opacity(0.08))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .strokeBorder(legal ? HousePalette.dealerDiscBorder : HousePalette.hairline.opacity(0.5), lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                            .disabled(!legal)
                        }
                    }

                    // Permanent Call Slots: Pass | X Double | XX Redouble
                    HStack(spacing: profile.isCompact ? 5 : 7) {
                        Button {
                            HouseHaptics.light()
                            onAction(["action": "pass"])
                        } label: {
                            Text("Pass")
                                .font(.system(size: profile.isCompact ? 12.5 : 14, weight: .bold))
                                .foregroundStyle(state.legal.canPass ? HousePalette.textPrimary : HousePalette.disabledInk.opacity(0.45))
                                .frame(maxWidth: .infinity)
                                .frame(height: profile.isCompact ? 32 : 36)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(Color(red: 28.0 / 255.0, green: 92.0 / 255.0, blue: 62.0 / 255.0).opacity(state.legal.canPass ? 0.95 : 0.35))
                                )
                                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(HousePalette.hairlineStrong, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(!state.legal.canPass)

                        Button {
                            HouseHaptics.medium()
                            onAction(["action": "double"])
                        } label: {
                            Text("X")
                                .font(.system(size: profile.isCompact ? 12.5 : 14, weight: .black))
                                .foregroundStyle(state.legal.canDouble ? Color.white : HousePalette.disabledInk.opacity(0.64))
                                .frame(width: profile.isCompact ? 52 : 72)
                                .frame(height: profile.isCompact ? 32 : 36)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(state.legal.canDouble ? HousePalette.cardCrimson : HousePalette.well.opacity(0.42))
                                )
                                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(HousePalette.hairline, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(!state.legal.canDouble)

                        Button {
                            HouseHaptics.medium()
                            onAction(["action": "redouble"])
                        } label: {
                            Text("XX")
                                .font(.system(size: profile.isCompact ? 12.5 : 14, weight: .black))
                                .foregroundStyle(state.legal.canRedouble ? Color.white : HousePalette.disabledInk.opacity(0.64))
                                .frame(width: profile.isCompact ? 54 : 74)
                                .frame(height: profile.isCompact ? 32 : 36)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(state.legal.canRedouble ? HousePalette.contrastDiamond : HousePalette.well.opacity(0.42))
                                )
                                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(HousePalette.hairline, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(!state.legal.canRedouble)
                    }
                }
                .padding(profile.isCompact ? 9 : 13)
                .frame(maxWidth: profile.isCompact ? 250 : 440)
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
                            Text(play.seat == seatID ? "You" : seatDisplayName(play.seat))
                                .font(.system(size: profile.isCompact ? 9.5 : 11, weight: .semibold))
                                .foregroundStyle(HousePalette.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(HousePalette.well.opacity(0.84), in: Capsule())
                                .frame(maxWidth: metrics.maxPillWidth)
                                .offset(y: pos.labelAbove ? -(profile.isCompact ? 22 : 24) : (profile.isCompact ? 22 : 24))
                        }
                        .offset(x: pos.x, y: pos.y)
                        .zIndex(Double(idx))
                    }
                } else if let last = lastTrick, !last.plays.isEmpty {
                    // Connected transient residue: Card 4 lingers cleanly until the next trick leads.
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
                            Text(play.seat == seatID ? "You" : seatDisplayName(play.seat))
                                .font(.system(size: profile.isCompact ? 9.5 : 11, weight: isWinner ? .bold : .semibold))
                                .foregroundStyle(isWinner ? HousePalette.textPrimary : HousePalette.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(HousePalette.well.opacity(0.84), in: Capsule())
                                .frame(maxWidth: metrics.maxPillWidth)
                                .offset(y: pos.labelAbove ? -(profile.isCompact ? 22 : 24) : (profile.isCompact ? 22 : 24))
                        }
                        .offset(x: pos.x, y: pos.y)
                        .zIndex(Double(idx))
                    }
                    .opacity(0.88)
                } else {
                    Text("Trick \(state.trickNumber)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HousePalette.textSecondary.opacity(0.82))
                }
            }
            .frame(width: metrics.containerWidth, height: metrics.containerHeight)

            if let last = lastTrick, !last.plays.isEmpty {
                let winnerName = last.winner == seatID ? "You" : seatDisplayName(last.winner)
                Text("Trick \(last.number) · Won by \(winnerName)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(HousePalette.textSecondary)
            }
        }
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
            }
            if canReject {
                Button("Play On", action: onReject)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(HousePalette.textSecondary)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(HousePalette.raised, in: RoundedRectangle(cornerRadius: 8))
                    .buttonStyle(.plain)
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
                    onAction(["action": "next_hand"])
                } label: {
                    Text("Next Deal")
                        .frame(maxWidth: profile.isCompact ? .infinity : 240)
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: false))
            } else if snapshot.finished, let restart = menuExtras?.onStartNewGame {
                Button {
                    HouseHaptics.medium()
                    restart()
                } label: {
                    Text("Play Again")
                        .frame(maxWidth: profile.isCompact ? .infinity : 240)
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: false))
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
                ScrollView(showsIndicators: false) {
                    centerPad
                        .frame(maxWidth: 500)
                        .padding(14)
                }
            }
        }
    }
}
