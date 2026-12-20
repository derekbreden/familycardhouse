import SwiftUI
import FCHMobileCore

/// Phase 2 Sunday Parlor Arc — Bridge (4-player partnerships, Bidding Box, 4-Column Exposed Dummy).
/// Full-bleed radial baize, compass parlor ring, symmetric 4:3 Self-Chair wearing the exclusive
/// `#F4B942` Turn Beacon, single-row void-aware alternating 13-card Jumbo fan, visual Vulnerability
/// Compass, permanent X/XX Bidding Box, and 4-column `.cascadeTopStrip` Dummy.
struct BridgeGameView: View {
    let snapshot: SeatViewSnapshot
    let state: BridgeSeatState
    let seatID: String
    let isSolo: Bool
    let presence: TablePresenceContext
    let prefs: PersonalPrefs
    let onAction: (JSONValue) -> Void

    @State private var selectedLevel: Int = 1
    @State private var inspectedCardID: UInt32? = nil
    @State private var showScoreSheet = false
    @State private var showAuctionSheet = false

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

    private func displaySeatLabel(seat: String, compass: String) -> String {
        let short = shortCompass(compass)
        let full: String = {
            switch short {
            case "N": return "North"
            case "E": return "East"
            case "S": return "South"
            case "W": return "West"
            default: return short
            }
        }()
        if seat.caseInsensitiveCompare(short) == .orderedSame || seat.caseInsensitiveCompare(full) == .orderedSame {
            return full
        }
        return "\(seat) (\(short))"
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
        if snapshot.phase == "play" {
            return state.legal.playFromSeat ?? state.turnHandSeat ?? snapshot.activeSeats.first
        }
        return snapshot.activeSeats.first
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
        case "play": return "YOUR TURN"
        default: return "YOUR TURN"
        }
    }

    private var legalBidSet: Set<BridgeBidOption> {
        Set(state.legal.legalBids)
    }

    private var minLegalLevel: Int {
        state.legal.legalBids.map(\.level).min() ?? 1
    }

    private var mySideScoreText: String {
        let ns = snapshot.scores[state.compassSeats["N"] ?? "North"] ?? 0
        let ew = snapshot.scores[state.compassSeats["E"] ?? "East"] ?? 0
        return "Score NS \(ns) · EW \(ew)"
    }

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            VStack(spacing: 0) {
                floatingStatusBar(profile: profile)

                if let claim = state.pendingClaim {
                    proposalBanner(
                        text: "\(claim.proposer) claims \(claim.tricksClaimed) of \(claim.remainingTricks) tricks",
                        canAccept: state.legal.canAcceptClaim,
                        canReject: state.legal.canRejectClaim,
                        onAccept: { onAction(["action": "accept_claim"]) },
                        onReject: { onAction(["action": "reject_claim"]) }
                    )
                    .padding(.horizontal, profile.isWide ? 20 : 12)
                    .padding(.top, 4)
                } else if let undo = state.pendingUndo {
                    proposalBanner(
                        text: "\(undo.proposer) asked to undo the last card",
                        canAccept: state.legal.canApproveUndo,
                        canReject: state.legal.canRejectUndo,
                        onAccept: { onAction(["action": "approve_undo"]) },
                        onReject: { onAction(["action": "reject_undo"]) }
                    )
                    .padding(.horizontal, profile.isWide ? 20 : 12)
                    .padding(.top, 4)
                }

                switch snapshot.phase {
                case "hand_summary", "game_over":
                    summaryPhase(profile: profile)
                default:
                    activeBridgeTable(size: geo.size, profile: profile)
                }
            }
        }
        .onChange(of: minLegalLevel) { _, newMin in
            if selectedLevel < newMin {
                selectedLevel = newMin
            }
        }
        .onAppear {
            selectedLevel = max(1, minLegalLevel)
        }
        .sheet(isPresented: $showScoreSheet) {
            BridgeScoreSheet(state: state, scores: snapshot.scores)
                .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showAuctionSheet) {
            BridgeAuctionHistorySheet(history: state.auction.history)
                .preferredColorScheme(.dark)
        }
    }

    // MARK: - Quiet Top Floating Bar (Borderless Contract Metadata + Clickable Capsule Controls Only!)

    private func floatingStatusBar(profile: TableLayoutProfile) -> some View {
        HStack(spacing: 8) {
            if let contract = state.contract {
                HStack(spacing: 6) {
                    Text(contract.label)
                        .font(.system(size: profile.isCompact ? 13 : 14.5, weight: .black))
                        .foregroundStyle(
                            (contract.strain == .hearts || contract.strain == .diamonds)
                                ? Color(red: 245.0 / 255.0, green: 128.0 / 255.0, blue: 136.0 / 255.0)
                                : HousePalette.textPrimary
                        )
                    Text("by \(contract.declarer == seatID ? "You" : contract.declarer)")
                        .font(.system(size: profile.isCompact ? 12 : 13.5, weight: .semibold))
                        .foregroundStyle(HousePalette.textSecondary)
                    Text("·")
                        .foregroundStyle(HousePalette.textMuted)
                    Text("Tricks NS \(state.tricksWon.ns) · EW \(state.tricksWon.ew)")
                        .font(.system(size: profile.isCompact ? 12 : 13.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(HousePalette.textPrimary)
                }
                .padding(.leading, 2)
            } else {
                Text("Deal \(state.dealNumber)")
                    .font(.system(size: profile.isCompact ? 12 : 13.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(HousePalette.textSecondary)
                    .padding(.leading, 2)
            }

            Spacer(minLength: 6)

            if !state.auction.history.isEmpty {
                Button {
                    HouseHaptics.light()
                    showAuctionSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "list.number")
                            .font(.system(size: 11, weight: .semibold))
                        if profile.isWide {
                            Text("Auction")
                                .font(.caption.weight(.semibold))
                        }
                    }
                    .foregroundStyle(HousePalette.textSecondary)
                    .padding(.horizontal, profile.isWide ? 11 : 10)
                    .frame(height: profile.isCompact ? 30 : 34)
                    .background(HousePalette.chromeBg, in: Capsule(style: .circular))
                    .overlay(Capsule(style: .circular).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            TableScorePill(
                text: mySideScoreText,
                compact: profile.isCompact,
                action: { showScoreSheet = true }
            )
        }
        .padding(.horizontal, profile.isWide ? 18 : 12)
        .padding(.top, 2)
        .padding(.bottom, 4)
    }

    // MARK: - Active Full-Bleed Compass Table

    private func activeBridgeTable(size: CGSize, profile: TableLayoutProfile) -> some View {
        let fanBudgetWidth: CGFloat = profile.isCompact
            ? size.width - 6
            : max(460, size.width - (profile.isLandscape ? 270 : 210))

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
                    BridgeDummyColumnsView(
                        columns: dummyColumns,
                        prefs: prefs,
                        profile: profile,
                        playableIDs: Set(state.legal.playableCardIDs),
                        isDeclarerTurn: state.legal.playFromSeat == partnerSeat.seat,
                        onCardTap: { card in
                            onAction(["action": "play_card", "card_id": .from(card.id)])
                        }
                    )
                }

                // Middle Arena: West chair | Center Stage (Bidding Box / Trick + Vulnerability Compass) | East chair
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
                selfStat: "\(state.yourHand.count) cards",
                isDealer: state.dealer == seatID,
                isActiveTurn: isMySelfTurn,
                turnLabel: myTurnLabel,
                selfCallout: seatCallout(for: seatID),
                utility: {
                    vulnerabilityCompass(compact: profile.isCompact)
                },
                fan: {
                    let canPlayOwn = snapshot.phase == "play" && state.legal.playFromSeat == seatID
                    HeldCardFan(
                        cards: orderedHand,
                        prefs: prefs,
                        profile: profile,
                        availableWidth: fanBudgetWidth,
                        playableIDs: canPlayOwn ? Set(state.legal.playableCardIDs) : [],
                        selectedIDs: inspectedCardID.map { [$0] } ?? [],
                        dimNonPlayable: canPlayOwn || isControllingDummyNow,
                        onCardTap: { card in
                            if canPlayOwn && state.legal.playableCardIDs.contains(card.id) {
                                inspectedCardID = nil
                                onAction(["action": "play_card", "card_id": .from(card.id)])
                            } else {
                                inspectedCardID = (inspectedCardID == card.id) ? nil : card.id
                            }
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
            if isDummy && state.controllingSeat == seatID { return "PLAY DUMMY" }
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
                // If an opponent (West/East) is Dummy, show their 4-column exposed Dummy cleanly beside the trick!
                if state.dummyExposed,
                   let dummySeat = state.contract?.dummy,
                   dummySeat != partnerSeat.seat,
                   dummySeat != seatID,
                   !dummyColumns.isEmpty
                {
                    BridgeDummyColumnsView(
                        columns: dummyColumns,
                        prefs: prefs,
                        profile: profile,
                        playableIDs: Set(state.legal.playableCardIDs),
                        isDeclarerTurn: state.legal.playFromSeat == dummySeat,
                        onCardTap: { card in
                            onAction(["action": "play_card", "card_id": .from(card.id)])
                        }
                    )
                }
                trickCompassCluster(profile: profile)
            }
        default:
            EmptyView()
        }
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
            } else {
                vulnerabilityCompass(compact: false)
            }
        }
    }

    /// Physical duplicate/rubber Bridge Vulnerability Compass rotated dynamically to match viewer's seat!
    private func vulnerabilityCompass(compact: Bool) -> some View {
        let side: CGFloat = compact ? 44 : 54
        let topComp = partnerSeat.compass
        let botComp = myCompass
        let leftComp = leftSeat.compass
        let rightComp = rightSeat.compass
        let colorFor: (String) -> Color = { comp in
            let isVul = (comp == "N" || comp == "S") ? state.vulnerability.ns : state.vulnerability.ew
            return isVul ? HousePalette.alertCoral : HousePalette.raised.opacity(0.9)
        }

        return VStack(spacing: 3) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(HousePalette.chromeBg)
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))

                // Top & Bottom bars aligned with table chairs
                VStack {
                    Text(topComp)
                        .font(.system(size: compact ? 9 : 10, weight: .black))
                        .foregroundStyle(HousePalette.textPrimary)
                        .frame(width: side * 0.52, height: compact ? 11.5 : 13.5)
                        .background(colorFor(topComp), in: RoundedRectangle(cornerRadius: 3))
                    Spacer(minLength: 0)
                    Text(botComp)
                        .font(.system(size: compact ? 9 : 10, weight: .black))
                        .foregroundStyle(HousePalette.textPrimary)
                        .frame(width: side * 0.52, height: compact ? 11.5 : 13.5)
                        .background(colorFor(botComp), in: RoundedRectangle(cornerRadius: 3))
                }
                .padding(.vertical, 3)

                // Left & Right bars aligned with table chairs
                HStack {
                    Text(leftComp)
                        .font(.system(size: compact ? 9 : 10, weight: .black))
                        .foregroundStyle(HousePalette.textPrimary)
                        .frame(width: compact ? 11.5 : 13.5, height: side * 0.44)
                        .background(colorFor(leftComp), in: RoundedRectangle(cornerRadius: 3))
                    Spacer(minLength: 0)
                    Text(rightComp)
                        .font(.system(size: compact ? 9 : 10, weight: .black))
                        .foregroundStyle(HousePalette.textPrimary)
                        .frame(width: compact ? 11.5 : 13.5, height: side * 0.44)
                        .background(colorFor(rightComp), in: RoundedRectangle(cornerRadius: 3))
                }
                .padding(.horizontal, 3)
            }
            .frame(width: side, height: side)

            let vulText: String = {
                switch (state.vulnerability.ns, state.vulnerability.ew) {
                case (true, true): return "All Vul"
                case (true, false): return "NS Vul"
                case (false, true): return "EW Vul"
                case (false, false): return "None Vul"
                }
            }()
            Text(vulText)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(HousePalette.textSecondary)
        }
    }

    private func trickCompassCluster(profile: TableLayoutProfile) -> some View {
        let cardW: CGFloat = profile.isCompact ? 56 : (profile.isLandscape ? 78 : 70)
        let sx: CGFloat = profile.isCompact ? 34 : (profile.isLandscape ? 66 : 52)
        let sy: CGFloat = profile.isCompact ? 22 : (profile.isLandscape ? 38 : 30)

        return ZStack {
            if state.currentTrick.isEmpty {
                Text("Trick \(state.trickNumber)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(HousePalette.textSecondary.opacity(0.82))
            } else {
                ForEach(Array(state.currentTrick.enumerated()), id: \.element.id) { idx, play in
                    let offset: (CGFloat, CGFloat) = {
                        if play.seat == seatID { return (0, sy) }
                        if play.seat == partnerSeat.seat { return (0, -sy) }
                        if play.seat == leftSeat.seat { return (-sx, 0) }
                        return (sx, 0)
                    }()
                    PlayingCardView(
                        card: play.card.toPitchCard(),
                        prefs: prefs,
                        size: .table,
                        explicitWidth: cardW
                    )
                    .offset(x: offset.0, y: offset.1)
                    .zIndex(Double(idx))
                }
            }
        }
        .frame(
            width: profile.isCompact ? 160 : (profile.isLandscape ? 280 : 230),
            height: profile.isCompact ? 118 : (profile.isLandscape ? 176 : 154)
        )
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
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                if let breakdown = state.lastBreakdown {
                    VStack(alignment: .leading, spacing: 10) {
                        let headline = breakdown.passedOut
                            ? "Passed Out"
                            : "\(breakdown.contract?.label ?? "Contract") · \(breakdown.made ? "Made" : "Down \(breakdown.undertricks)")"
                        Text(headline)
                            .font(.system(size: 20, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)

                        Text("NS \(breakdown.nsDelta >= 0 ? "+\(breakdown.nsDelta)" : "\(breakdown.nsDelta)") · EW \(breakdown.ewDelta >= 0 ? "+\(breakdown.ewDelta)" : "\(breakdown.ewDelta)")")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(HousePalette.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
                    .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                }

                if state.legal.canNextHand {
                    Button {
                        HouseHaptics.medium()
                        onAction(["action": "next_hand"])
                    } label: {
                        Text("Deal Next Deal")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(IvoryCommitButtonStyle(compact: false))
                }
            }
            .frame(maxWidth: 500)
            .padding(20)
        }
    }
}

private struct BridgeScoreSheet: View {
    let state: BridgeSeatState
    let scores: [String: Int]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackgroundView()
                VStack(spacing: 14) {
                    HStack {
                        Text("North / South")
                            .font(.headline)
                            .foregroundStyle(HousePalette.textPrimary)
                        Spacer()
                        Text("\(scores[state.compassSeats["N"] ?? "North"] ?? 0)")
                            .font(.title3.weight(.bold).monospacedDigit())
                            .foregroundStyle(HousePalette.textPrimary)
                    }
                    .padding()
                    .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 12))

                    HStack {
                        Text("East / West")
                            .font(.headline)
                            .foregroundStyle(HousePalette.textPrimary)
                        Spacer()
                        Text("\(scores[state.compassSeats["E"] ?? "East"] ?? 0)")
                            .font(.title3.weight(.bold).monospacedDigit())
                            .foregroundStyle(HousePalette.textPrimary)
                    }
                    .padding()
                    .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 12))
                    Spacer()
                }
                .padding()
            }
            .navigationTitle("Bridge Score")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct BridgeAuctionHistorySheet: View {
    let history: [BridgeAuctionRecordWire]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackgroundView()
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(Array(history.enumerated()), id: \.offset) { _, entry in
                            HStack {
                                Text("\(entry.seat) (\(entry.compass))")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(HousePalette.textPrimary)
                                Spacer()
                                SeatCalloutChip(callout: entry.call == .pass ? .subtle("Pass") : .brass(entry.call.label))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("Auction History")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
