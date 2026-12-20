import SwiftUI
import FCHMobileCore

/// Native SwiftUI 4-player Partnership Bridge table driven directly by the authoritative Rust engine.
/// Handles `auction` (4-column W|N|E|S history + legal-only bidding box), `play` (exposed Dummy grouped
/// by suit, unmistakable Declarer-playing-Dummy brass glow & banner, 4-seat trick compass, readable 13-card
/// hand), and `hand_summary` (full Chicago / Rubber scoring breakdown).
struct BridgeGameView: View {
    let snapshot: SeatViewSnapshot
    let state: BridgeSeatState
    let seatID: String
    let isSolo: Bool
    let prefs: PersonalPrefs
    let onAction: (JSONValue) -> Void

    @State private var selectedBidLevel: Int = 1
    @State private var showScoreSheet: Bool = false

    private static let auctionColumns: [String] = ["west", "north", "east", "south"]
    private static let compassOrder: [String] = ["north", "east", "south", "west"]

    // MARK: - Perspective & Compass Geometry

    private var bottomCompass: String {
        state.yourCompass?.lowercased() ?? "south"
    }

    private var leftCompass: String { compassRelative(offset: 1) }
    private var topCompass: String { compassRelative(offset: 2) }
    private var rightCompass: String { compassRelative(offset: 3) }

    private func compassRelative(offset: Int) -> String {
        guard let idx = Self.compassOrder.firstIndex(of: bottomCompass) else {
            return Self.compassOrder[(2 + offset) % 4]
        }
        return Self.compassOrder[(idx + offset) % 4]
    }

    private func seatName(forCompass compass: String) -> String {
        state.compassSeats[compass.lowercased()] ?? compassTitle(compass)
    }

    private func compassForSeat(_ seat: String) -> String? {
        state.compassSeats.first(where: { $0.value == seat })?.key.lowercased()
    }

    private func compassTitle(_ compass: String) -> String {
        switch compass.lowercased() {
        case "north": return "North"
        case "east": return "East"
        case "south": return "South"
        case "west": return "West"
        default: return compass.capitalized
        }
    }

    private func compassShort(_ compass: String) -> String {
        switch compass.lowercased() {
        case "north": return "N"
        case "east": return "E"
        case "south": return "S"
        case "west": return "W"
        default: return String(compass.prefix(1)).uppercased()
        }
    }

    private var legalLevels: [Int] {
        Array(Set(state.legal.legalBids.map(\.level))).sorted()
    }

    private var effectiveBidLevel: Int {
        if legalLevels.contains(selectedBidLevel) {
            return selectedBidLevel
        }
        return legalLevels.first ?? 1
    }

    private var isPlayingFromDummy: Bool {
        guard let dummy = state.contract?.dummy,
              dummy != seatID,
              state.legal.playFromSeat == dummy,
              !state.legal.playableCardIDs.isEmpty
        else { return false }
        return true
    }

    private var isPlayingFromOwnHand: Bool {
        state.legal.playFromSeat == seatID && !state.legal.playableCardIDs.isEmpty
    }

    private var sortedYourHand: [WireCard] {
        Self.sortBridgeHand(state.yourHand, trump: state.contract?.strain.trumpSuit, prefs: prefs)
    }

    private var handHCP: Int {
        state.yourHand.reduce(0) { $0 + ($1.rank?.highCardPoints ?? 0) }
    }

    private var winningTrickPlayID: String? {
        guard let first = state.currentTrick.first else { return nil }
        let ledSuit = first.card.suit
        let trump = state.contract?.strain.trumpSuit
        var best = first
        for play in state.currentTrick.dropFirst() {
            if Self.beats(candidate: play.card, over: best.card, ledSuit: ledSuit, trump: trump) {
                best = play
            }
        }
        return best.id
    }

    var body: some View {
        GeometryReader { geo in
            let isWide = geo.size.width >= 600

            VStack(spacing: isWide ? 10 : 6) {
                topInfoStrip(isWide: isWide)

                if let claim = state.pendingClaim {
                    pendingClaimBanner(claim)
                }

                if let undo = state.pendingUndo {
                    pendingUndoBanner(undo)
                }

                switch snapshot.phase {
                case "auction":
                    auctionPhaseContent(width: geo.size.width, isWide: isWide)
                case "play":
                    playPhaseContent(width: geo.size.width, isWide: isWide)
                case "hand_summary":
                    handSummaryContent(isWide: isWide)
                default:
                    if state.lastBreakdown != nil {
                        handSummaryContent(isWide: isWide)
                    } else {
                        fallbackContent
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .onChange(of: state.legal.legalBids) { _, _ in
            if let first = legalLevels.first, !legalLevels.contains(selectedBidLevel) {
                selectedBidLevel = first
            }
        }
        .onAppear {
            if let first = legalLevels.first {
                selectedBidLevel = first
            }
        }
        .sheet(isPresented: $showScoreSheet) {
            bridgeScoreSheet
                .preferredColorScheme(.dark)
                .tint(HousePalette.brass)
        }
    }

    // MARK: - Top Compact Info Strip

    private func topInfoStrip(isWide: Bool) -> some View {
        let vulLabel: String
        let vulAlert: Bool
        switch (state.vulnerability.ns, state.vulnerability.ew) {
        case (false, false):
            vulLabel = "Not Vul"
            vulAlert = false
        case (true, false):
            vulLabel = "NS Vul"
            vulAlert = true
        case (false, true):
            vulLabel = "EW Vul"
            vulAlert = true
        case (true, true):
            vulLabel = "Both Vul"
            vulAlert = true
        }

        return HStack(spacing: isWide ? 10 : 5) {
            Text("Deal \(state.dealNumber)")
                .font(.system(size: isWide ? 13 : 11.5, weight: .bold).monospacedDigit())
                .foregroundStyle(HousePalette.textPrimary)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, isWide ? 10 : 7)
                .padding(.vertical, 5)
                .background(HousePalette.well.opacity(0.80), in: Capsule())
                .overlay(Capsule().strokeBorder(HousePalette.hairline, lineWidth: 1))

            Text(vulLabel)
                .font(.system(size: isWide ? 12 : 11, weight: .bold))
                .foregroundStyle(vulAlert ? HousePalette.alertCoral : HousePalette.textSecondary)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, isWide ? 9 : 7)
                .padding(.vertical, 5)
                .background(
                    (vulAlert ? HousePalette.backBurgundy.opacity(0.75) : HousePalette.well.opacity(0.72)),
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .strokeBorder(vulAlert ? HousePalette.alertCoral.opacity(0.45) : HousePalette.hairline, lineWidth: 1)
                )

            if let contract = state.contract {
                let decCompass = compassForSeat(contract.declarer).map(compassTitle) ?? contract.declarer
                let text = isWide
                    ? "\(contract.label) by \(decCompass) · Need \(contract.targetTricks) tricks"
                    : "\(contract.label) by \(decCompass) · \(contract.targetTricks) tricks"
                Text(text)
                    .font(.system(size: isWide ? 13 : 11.5, weight: .bold))
                    .foregroundStyle(HousePalette.brass)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, isWide ? 10 : 7)
                    .padding(.vertical, 5)
                    .background(HousePalette.well.opacity(0.86), in: Capsule())
                    .overlay(Capsule().strokeBorder(HousePalette.brass.opacity(0.45), lineWidth: 1))
            } else {
                Text("Auction")
                    .font(.system(size: isWide ? 13 : 11.5, weight: .bold))
                    .foregroundStyle(HousePalette.brass)
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(HousePalette.well.opacity(0.84), in: Capsule())
                    .overlay(Capsule().strokeBorder(HousePalette.brass.opacity(0.40), lineWidth: 1))
            }

            Spacer(minLength: 2)

            Button {
                HouseHaptics.light()
                showScoreSheet = true
            } label: {
                let metricText = snapshot.phase == "play"
                    ? "Tricks NS \(state.tricksWon.ns)·EW \(state.tricksWon.ew)"
                    : "NS \(snapshot.scores["NS"] ?? 0) · EW \(snapshot.scores["EW"] ?? 0)"
                HStack(spacing: 4) {
                    Text(metricText)
                        .font(.system(size: isWide ? 12.5 : 11, weight: .bold).monospacedDigit())
                        .foregroundStyle(HousePalette.textPrimary)
                        .lineLimit(1)
                        .fixedSize()
                    Image(systemName: "chart.bar.doc.horizontal")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(HousePalette.brass)
                }
                .padding(.horizontal, isWide ? 10 : 7)
                .padding(.vertical, 5)
                .background(HousePalette.well.opacity(0.84), in: Capsule())
                .overlay(Capsule().strokeBorder(HousePalette.hairlineStrong, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Bridge score and tricks. Tap for scorecard.")
        }
        .padding(.horizontal, isWide ? 20 : 10)
        .frame(maxWidth: isWide ? 800 : .infinity)
    }

    // MARK: - Pending Claim & Undo Banners

    private func pendingClaimBanner(_ claim: BridgeClaimProposalWire) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "flag.checkered")
                .foregroundStyle(HousePalette.brass)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(claim.proposer) claims \(claim.tricksClaimed) of \(claim.remainingTricks) tricks")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HousePalette.textPrimary)
                if let note = claim.note, !note.isEmpty {
                    Text(note)
                        .font(.caption2)
                        .foregroundStyle(HousePalette.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if state.legal.canAcceptClaim {
                Button("Accept") {
                    HouseHaptics.medium()
                    onAction(["action": "accept_claim"])
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(HousePalette.brassInk)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(HousePalette.brass, in: Capsule())
                .buttonStyle(.plain)
            }
            if state.legal.canRejectClaim {
                Button("Reject") {
                    HouseHaptics.light()
                    onAction(["action": "reject_claim"])
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(HousePalette.textPrimary)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(HousePalette.raised, in: Capsule())
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(HousePalette.well.opacity(0.94), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(HousePalette.brass, lineWidth: 1.3))
        .padding(.horizontal, 12)
    }

    private func pendingUndoBanner(_ undo: BridgeUndoProposalWire) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.uturn.backward.circle.fill")
                .foregroundStyle(HousePalette.brass)
            Text("\(undo.proposer) proposed an undo")
                .font(.caption.weight(.bold))
                .foregroundStyle(HousePalette.textPrimary)
            Spacer(minLength: 4)
            if state.legal.canApproveUndo {
                Button("Approve") {
                    HouseHaptics.medium()
                    onAction(["action": "approve_undo"])
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(HousePalette.brassInk)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(HousePalette.brass, in: Capsule())
                .buttonStyle(.plain)
            }
            if state.legal.canRejectUndo {
                Button("Decline") {
                    HouseHaptics.light()
                    onAction(["action": "reject_undo"])
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(HousePalette.textPrimary)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(HousePalette.raised, in: Capsule())
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(HousePalette.well.opacity(0.92), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(HousePalette.brass.opacity(0.55), lineWidth: 1))
        .padding(.horizontal, 12)
    }

    // MARK: - Phase 1: Auction (4-Column W | N | E | S + Legal-Only Bidding Box)

    private func auctionPhaseContent(width: CGFloat, isWide: Bool) -> some View {
        let canBidNow = state.legal.canPass || !state.legal.legalBids.isEmpty || state.legal.canDouble || state.legal.canRedouble

        return VStack(spacing: isWide ? 10 : 6) {
            // Compact 4-column Auction Table (W | N | E | S)
            auctionHistoryTable(isWide: isWide)

            // Legal-only Bidding Box (or calm waiting pill)
            if canBidNow {
                biddingBox(isWide: isWide)
            } else {
                let activeName = state.turnHandSeat ?? "table"
                let activeCompass = state.turnHandSeat.flatMap(compassForSeat).map(compassTitle) ?? ""
                HStack(spacing: 6) {
                    Image(systemName: "clock")
                        .foregroundStyle(HousePalette.brass)
                    Text("Waiting for \(activeName)\(activeCompass.isEmpty ? "" : " (\(activeCompass))") to bid...")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HousePalette.textSecondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(HousePalette.well.opacity(0.80), in: Capsule())
                .overlay(Capsule().strokeBorder(HousePalette.hairline, lineWidth: 1))
            }

            Spacer(minLength: 2)

            // Your 13-card South hand with HCP helper
            ownHandSection(
                width: width,
                isWide: isWide,
                isHighlighted: false,
                playableIDs: [],
                dimNonPlayable: false,
                showHCP: true
            )
            .padding(.bottom, isWide ? 20 : 18)
        }
    }

    private func auctionHistoryTable(isWide: Bool) -> some View {
        let dealerCompass = compassForSeat(state.dealer) ?? "north"
        let startCol = Self.auctionColumns.firstIndex(of: dealerCompass) ?? 1

        var cells: [BridgeAuctionCallWire?] = Array(repeating: nil, count: startCol)
        for record in state.auction.history {
            cells.append(record.call)
        }
        while cells.count % 4 != 0 {
            cells.append(nil)
        }
        let rowCount = max(1, cells.count / 4)
        let visibleStartRow = max(0, rowCount - (isWide ? 5 : 3))

        return FeltWell(cornerRadius: 16, padding: isWide ? 14 : 10) {
            VStack(spacing: 6) {
                // Header: W | N | E | S
                HStack(spacing: 4) {
                    ForEach(Self.auctionColumns, id: \.self) { comp in
                        let seat = seatName(forCompass: comp)
                        let isTurn = state.turnHandSeat == seat
                        let isMe = seat == seatID
                        let isDealer = state.dealer == seat
                        VStack(spacing: 1) {
                            HStack(spacing: 3) {
                                Text(compassShort(comp))
                                    .font(.caption.weight(.black))
                                    .foregroundStyle(isTurn ? HousePalette.brass : (isMe ? HousePalette.textPrimary : HousePalette.textSecondary))
                                if isSolo && !isMe {
                                    Image(systemName: "cpu")
                                        .font(.system(size: 8.5, weight: .semibold))
                                        .foregroundStyle(HousePalette.textMuted)
                                }
                                if isDealer {
                                    Text("Dealer")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(HousePalette.brassInk)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(HousePalette.brass.opacity(0.88), in: Capsule())
                                }
                            }
                            Text(isMe ? "You" : seat)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(HousePalette.textMuted)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isTurn ? HousePalette.raised.opacity(0.85) : Color.clear)
                        )
                    }
                }

                Divider().overlay(HousePalette.hairline)

                if state.auction.history.isEmpty {
                    Text("Dealer \(state.dealer) (\(compassTitle(dealerCompass))) opens the bidding.")
                        .font(.caption)
                        .foregroundStyle(HousePalette.textMuted)
                        .padding(.vertical, 4)
                } else {
                    VStack(spacing: 4) {
                        ForEach(visibleStartRow..<rowCount, id: \.self) { rowIdx in
                            HStack(spacing: 4) {
                                ForEach(0..<4, id: \.self) { colIdx in
                                    let idx = rowIdx * 4 + colIdx
                                    let call: BridgeAuctionCallWire? = idx < cells.count ? cells[idx] : nil
                                    auctionCallCell(call)
                                        .frame(maxWidth: .infinity)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, isWide ? 20 : 12)
        .frame(maxWidth: isWide ? 640 : .infinity)
    }

    @ViewBuilder
    private func auctionCallCell(_ call: BridgeAuctionCallWire?) -> some View {
        if let call {
            switch call {
            case .pass:
                Text("Pass")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(HousePalette.textMuted)
                    .padding(.vertical, 3)
            case let .bid(level, strain):
                HStack(spacing: 1) {
                    Text("\(level)")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(HousePalette.cardInk)
                    Text(strain.symbol)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(strainInkOnIvory(strain))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 2.5)
                .background(HousePalette.cardIvory, in: Capsule())
            case .double:
                Text("X")
                    .font(.caption.weight(.black))
                    .foregroundStyle(HousePalette.cardIvory)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(HousePalette.cardCrimson, in: Capsule())
            case .redouble:
                Text("XX")
                    .font(.caption.weight(.black))
                    .foregroundStyle(HousePalette.cardIvory)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(HousePalette.backMidnight, in: Capsule())
            }
        } else {
            Text("—")
                .font(.caption2)
                .foregroundStyle(HousePalette.textMuted.opacity(0.35))
                .padding(.vertical, 3)
        }
    }

    private func biddingBox(isWide: Bool) -> some View {
        let levels = legalLevels
        let chosenLevel = effectiveBidLevel
        let legalStrainsForLevel = BridgeStrainWire.allCases.filter { strain in
            state.legal.legalBids.contains(BridgeBidOption(level: chosenLevel, strain: strain))
        }

        return FeltWell(cornerRadius: 16, padding: isWide ? 14 : 11) {
            VStack(spacing: 8) {
                Text("Tap a bid (1♥ = 7 tricks, NT = No Trump) or Pass this round.")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(HousePalette.textSecondary)
                    .multilineTextAlignment(.center)

                // Row 1: Legal level pills (1..7 filtered to legal levels)
                if !levels.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(levels, id: \.self) { level in
                            let selected = level == chosenLevel
                            Button {
                                HouseHaptics.selection()
                                selectedBidLevel = level
                            } label: {
                                Text("\(level)")
                                    .font(.system(size: 14, weight: .bold).monospacedDigit())
                                    .foregroundStyle(selected ? HousePalette.brassInk : HousePalette.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 34)
                                    .background(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .fill(selected ? HousePalette.brass : HousePalette.raised)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .strokeBorder(selected ? Color.white.opacity(0.32) : HousePalette.hairline, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // Row 2: Strain buttons (♣ ♦ ♥ ♠ NT filtered to legal bids for chosen level)
                    HStack(spacing: 6) {
                        ForEach(legalStrainsForLevel, id: \.self) { strain in
                            Button {
                                HouseHaptics.medium()
                                onAction([
                                    "action": "bid",
                                    "level": .from(chosenLevel),
                                    "strain": .string(strain.rawValue),
                                ])
                            } label: {
                                HStack(spacing: 2) {
                                    Text("\(chosenLevel)")
                                        .font(.system(size: 15, weight: .bold).monospacedDigit())
                                        .foregroundStyle(HousePalette.cardInk)
                                    Text(strain.symbol)
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(strainInkOnIvory(strain))
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(HousePalette.cardIvory)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(HousePalette.brass.opacity(0.65), lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Bid \(chosenLevel) \(strainSpokenName(strain))")
                        }
                    }
                }

                // Row 3: Pass (+ X / XX only when legal)
                HStack(spacing: 8) {
                    if state.legal.canPass {
                        Button {
                            HouseHaptics.light()
                            onAction(["action": "pass"])
                        } label: {
                            Text("Pass")
                                .font(.subheadline.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                        }
                        .buttonStyle(FeltRaisedButtonStyle())
                    }

                    if state.legal.canDouble {
                        Button {
                            HouseHaptics.medium()
                            onAction(["action": "double"])
                        } label: {
                            Text("X Double")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(HousePalette.cardIvory)
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .background(HousePalette.cardCrimson, in: RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    if state.legal.canRedouble {
                        Button {
                            HouseHaptics.medium()
                            onAction(["action": "redouble"])
                        } label: {
                            Text("XX Redouble")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(HousePalette.cardIvory)
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .background(HousePalette.backMidnight, in: RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, isWide ? 20 : 12)
        .frame(maxWidth: isWide ? 640 : .infinity)
    }

    // MARK: - Phase 2: Play (Exposed Dummy + 4-Seat Trick Compass + Turn Banner + Your Hand)

    private func playPhaseContent(width: CGFloat, isWide: Bool) -> some View {
        let playableSet = Set(state.legal.playableCardIDs)
        let showExposedDummyAtTop = state.dummyExposed && state.dummyHand != nil && state.contract?.dummy != seatID

        return VStack(spacing: isWide ? 10 : 5) {
            // Top Area: Exposed Dummy Tray OR Partner Seat Pill
            if showExposedDummyAtTop, let dummyCards = state.dummyHand {
                exposedDummyTray(
                    dummyCards: dummyCards,
                    width: width,
                    isWide: isWide,
                    playableIDs: isPlayingFromDummy ? playableSet : []
                )
            } else {
                topPartnerSeatBadge(isWide: isWide)
            }

            // On iPad when playing from Dummy, keep the instruction right beneath Dummy's cards!
            if isWide && isPlayingFromDummy {
                playTurnCueBanner(isWide: isWide)
            }

            // Center 4-Seat Trick Compass (N / W / E / S)
            trickCompassArena(width: width, isWide: isWide)
                .frame(maxHeight: .infinity)

            // Unmistakable Turn Cue Banner (near bottom hand on iPhone or when playing South/waiting)
            if !(isWide && isPlayingFromDummy) {
                playTurnCueBanner(isWide: isWide)
            }

            // Your South Hand (with glowing brass border when playing from your own hand)
            ownHandSection(
                width: width,
                isWide: isWide,
                isHighlighted: isPlayingFromOwnHand,
                playableIDs: isPlayingFromOwnHand ? playableSet : [],
                dimNonPlayable: isPlayingFromOwnHand,
                showHCP: false
            )
            .padding(.bottom, isWide ? 20 : 18)
        }
    }

    private func topPartnerSeatBadge(isWide: Bool) -> some View {
        let partnerSeat = seatName(forCompass: topCompass)
        let isTurn = state.turnHandSeat == partnerSeat
        let count = state.handCounts[partnerSeat] ?? 0
        let isDummy = state.contract?.dummy == partnerSeat
        let isDeclarer = state.contract?.declarer == partnerSeat

        return HStack(spacing: 8) {
            if isTurn {
                Circle()
                    .fill(HousePalette.brass)
                    .frame(width: 7, height: 7)
            }
            Text("\(compassTitle(topCompass)) · \(partnerSeat)")
                .font(.caption.weight(.bold))
                .foregroundStyle(isTurn ? HousePalette.brass : HousePalette.textPrimary)
            if isSolo && partnerSeat != seatID {
                Image(systemName: "cpu")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(HousePalette.textMuted)
            }
            if isDummy && state.contract?.declarer == seatID {
                Text("Dummy · You play \(partnerSeat)")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(HousePalette.brassInk)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(HousePalette.brass, in: Capsule())
            } else if isDummy {
                Text("Dummy")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(HousePalette.brass)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(HousePalette.raised, in: Capsule())
            } else if isDeclarer {
                Text("Declarer")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(HousePalette.brass)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(HousePalette.raised, in: Capsule())
            }
            Text("· \(count) cards")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(HousePalette.textMuted)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(HousePalette.well.opacity(0.80), in: Capsule())
        .overlay(Capsule().strokeBorder(isTurn ? HousePalette.brass : HousePalette.hairline, lineWidth: isTurn ? 1.4 : 1))
    }

    private func exposedDummyTray(
        dummyCards: [WireCard],
        width: CGFloat,
        isWide: Bool,
        playableIDs: Set<UInt32>
    ) -> some View {
        let dummySeat = state.contract?.dummy ?? seatName(forCompass: topCompass)
        let dummyCompass = compassForSeat(dummySeat).map(compassTitle) ?? compassTitle(topCompass)
        let youControlDummy = state.contract?.declarer == seatID
        let activeGlow = isPlayingFromDummy
        let orderedSuits = bridgeSuitOrder(trump: state.contract?.strain.trumpSuit)
        let grouped: [(WireSuit, [WireCard])] = orderedSuits.map { suit in
            let cards = dummyCards
                .filter { $0.suit == suit }
                .sorted { ($0.rank?.numericRank ?? 0) > ($1.rank?.numericRank ?? 0) }
            return (suit, cards)
        }

        return VStack(spacing: isWide ? 8 : 5) {
            // Dummy Header Row
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    if activeGlow {
                        Image(systemName: "hand.tap.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(HousePalette.brass)
                    }
                    let dummyLabel = (dummySeat.lowercased() == dummyCompass.lowercased())
                        ? dummyCompass
                        : "\(dummySeat) (\(dummyCompass))"
                    Text(youControlDummy
                         ? "Your Partner · \(dummyLabel) Dummy (You play)"
                         : "Dummy · \(dummyLabel)")
                        .font(.system(size: isWide ? 13 : 11.5, weight: .bold))
                        .foregroundStyle(activeGlow ? HousePalette.brass : HousePalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                    if isSolo && !youControlDummy {
                        Image(systemName: "cpu")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(HousePalette.textMuted)
                    }
                }

                Spacer(minLength: 4)

                if activeGlow {
                    Text("TAP A CARD")
                        .font(.system(size: 9.5, weight: .black))
                        .foregroundStyle(HousePalette.brassInk)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(HousePalette.brass, in: Capsule())
                } else {
                    Text("\(dummyCards.count) cards")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(HousePalette.textMuted)
                }
            }

            // 4 Suit Clusters: 4 columns on iPad, clean 2×2 grid on iPhone so long 6–7 card suits never crunch
            let cols = Array(repeating: GridItem(.flexible(), spacing: isWide ? 10 : 8), count: isWide ? 4 : 2)
            let clusterWidth = isWide
                ? (min(width - 48, 760) - 30) / 4
                : (width - 44) / 2

            LazyVGrid(columns: cols, spacing: isWide ? 8 : 5) {
                ForEach(grouped, id: \.0) { suit, cards in
                    dummySuitCluster(
                        suit: suit,
                        cards: cards,
                        maxWidth: clusterWidth,
                        isWide: isWide,
                        playableIDs: playableIDs,
                        dimNonPlayable: activeGlow
                    )
                }
            }
        }
        .padding(.horizontal, isWide ? 14 : 10)
        .padding(.vertical, isWide ? 11 : 7)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(activeGlow ? HousePalette.raised.opacity(0.68) : HousePalette.well.opacity(0.80))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(activeGlow ? HousePalette.brass : HousePalette.hairlineStrong, lineWidth: activeGlow ? 2.2 : 1)
        )
        .shadow(color: activeGlow ? HousePalette.brass.opacity(0.32) : .clear, radius: 10, x: 0, y: 2)
        .padding(.horizontal, isWide ? 20 : 10)
        .frame(maxWidth: isWide ? 800 : .infinity)
    }

    private func dummySuitCluster(
        suit: WireSuit,
        cards: [WireCard],
        maxWidth: CGFloat,
        isWide: Bool,
        playableIDs: Set<UInt32>,
        dimNonPlayable: Bool
    ) -> some View {
        let cardSize: PlayingCardView.CardSize = isWide ? .crest : .mini
        let cardW = cardSize.baseWidth
        let suitHeaderW: CGFloat = 18
        let usable = max(cardW, maxWidth - suitHeaderW - 10)
        let spacing: CGFloat = {
            guard cards.count > 1 else { return 0 }
            let naturalGap: CGFloat = -10
            let naturalWidth = CGFloat(cards.count) * cardW + CGFloat(cards.count - 1) * naturalGap
            if naturalWidth <= usable {
                return naturalGap
            }
            let step = max(13, (usable - cardW) / CGFloat(cards.count - 1))
            return step - cardW
        }()

        return HStack(spacing: 4) {
            Image(systemName: suit.playingSuit.sfSymbolName)
                .font(.system(size: isWide ? 12 : 10.5, weight: .bold))
                .foregroundStyle(HousePalette.suitColor(for: suit.playingSuit, highContrast: prefs.highContrast))
                .frame(width: suitHeaderW, height: suitHeaderW)
                .background(HousePalette.cardIvory.opacity(cards.isEmpty ? 0.25 : 0.95), in: Circle())

            if cards.isEmpty {
                Text("Void")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(HousePalette.textMuted.opacity(0.6))
                Spacer(minLength: 0)
            } else {
                HStack(spacing: spacing) {
                    ForEach(cards) { card in
                        let isPlayable = playableIDs.contains(card.id)
                        let isDimmed = dimNonPlayable && !isPlayable
                        PlayingCardView(
                            card: card.toPitchCard(),
                            prefs: prefs,
                            size: cardSize,
                            isPlayable: isPlayable,
                            isDimmed: isDimmed,
                            action: isPlayable ? {
                                HouseHaptics.medium()
                                onAction(["action": "play_card", "card_id": .from(card.id)])
                            } : nil
                        )
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, isWide ? 8 : 6)
        .padding(.bottom, isWide ? 12 : 10)
        .frame(maxWidth: .infinity, minHeight: isWide ? 90 : 66, alignment: .leading)
        .background(HousePalette.well.opacity(0.55), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(HousePalette.hairline, lineWidth: 0.75)
        )
    }

    private func trickCompassArena(width: CGFloat, isWide: Bool) -> some View {
        let leftSeat = seatName(forCompass: leftCompass)
        let rightSeat = seatName(forCompass: rightCompass)
        let winnerID = winningTrickPlayID
        let cardSize: PlayingCardView.CardSize = isWide ? .table : .crest
        let dx: CGFloat = isWide ? 76 : 52
        let dy: CGFloat = isWide ? 44 : 26

        return HStack(spacing: isWide ? 14 : 6) {
            sideSeatBadge(compass: leftCompass, seat: leftSeat, isWide: isWide)

            ZStack {
                RoundedRectangle(cornerRadius: isWide ? 32 : 24, style: .continuous)
                    .fill(HousePalette.well.opacity(0.32))
                    .overlay(
                        RoundedRectangle(cornerRadius: isWide ? 32 : 24, style: .continuous)
                            .strokeBorder(HousePalette.hairline, lineWidth: 1)
                    )

                // Subtle compass markers for unoccupied slots
                compassGuideLabel(compassShort(topCompass), offset: CGSize(width: 0, height: -dy - (isWide ? 46 : 36)))
                compassGuideLabel(compassShort(bottomCompass), offset: CGSize(width: 0, height: dy + (isWide ? 46 : 36)))
                compassGuideLabel(compassShort(leftCompass), offset: CGSize(width: -dx - (isWide ? 42 : 31), height: 0))
                compassGuideLabel(compassShort(rightCompass), offset: CGSize(width: dx + (isWide ? 42 : 31), height: 0))

                if state.currentTrick.isEmpty {
                    VStack(spacing: 3) {
                        Text("Trick \(max(1, min(state.trickNumber, 13))) of 13")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(HousePalette.textSecondary)
                        if let last = state.lastTrick {
                            Text("Last: \(last.winner) (\(last.winnerSide))")
                                .font(.caption2)
                                .foregroundStyle(HousePalette.textMuted)
                        }
                    }
                } else {
                    ForEach(state.currentTrick) { play in
                        let comp = play.compass.lowercased()
                        let pos = trickOffset(forCompass: comp, dx: dx, dy: dy)
                        let isWinning = play.id == winnerID

                        PlayingCardView(
                            card: play.card.toPitchCard(),
                            prefs: prefs,
                            size: cardSize,
                            isWinnerHighlighted: isWinning
                        )
                        .offset(x: pos.width, y: pos.height)
                    }
                }
            }
            .frame(maxWidth: isWide ? 360 : .infinity, minHeight: isWide ? 196 : 142)

            sideSeatBadge(compass: rightCompass, seat: rightSeat, isWide: isWide)
        }
        .padding(.horizontal, isWide ? 24 : 8)
        .frame(maxWidth: isWide ? 760 : .infinity)
    }

    private func trickOffset(forCompass compass: String, dx: CGFloat, dy: CGFloat) -> CGSize {
        if compass == topCompass { return CGSize(width: 0, height: -dy) }
        if compass == bottomCompass { return CGSize(width: 0, height: dy) }
        if compass == leftCompass { return CGSize(width: -dx, height: 0) }
        if compass == rightCompass { return CGSize(width: dx, height: 0) }
        return .zero
    }

    private func compassGuideLabel(_ letter: String, offset: CGSize) -> some View {
        Text(letter)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(HousePalette.textMuted.opacity(0.45))
            .offset(offset)
    }

    private func sideSeatBadge(compass: String, seat: String, isWide: Bool) -> some View {
        let isTurn = state.turnHandSeat == seat
        let isDummy = state.contract?.dummy == seat
        let isDeclarer = state.contract?.declarer == seat
        let count = state.handCounts[seat] ?? 0

        return VStack(spacing: 3) {
            HStack(spacing: 3) {
                if isTurn {
                    Circle()
                        .fill(HousePalette.brass)
                        .frame(width: 6, height: 6)
                }
                Text(compassShort(compass))
                    .font(.caption.weight(.black))
                    .foregroundStyle(isTurn ? HousePalette.brass : HousePalette.textSecondary)
                if isSolo && seat != seatID {
                    Image(systemName: "cpu")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(HousePalette.textMuted)
                }
            }
            Text(seat)
                .font(.system(size: isWide ? 12 : 10.5, weight: .bold))
                .foregroundStyle(HousePalette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text("\(count) \(count == 1 ? "card" : "cards")")
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(HousePalette.textMuted)
            if isDeclarer {
                Text("Decl")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(HousePalette.brassInk)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(HousePalette.brass, in: Capsule())
            } else if isDummy {
                Text("Dummy")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(HousePalette.brass)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(HousePalette.raised, in: Capsule())
            }
        }
        .padding(.horizontal, isWide ? 10 : 6)
        .padding(.vertical, isWide ? 10 : 7)
        .frame(width: isWide ? 94 : 64)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isTurn ? HousePalette.raised.opacity(0.75) : HousePalette.well.opacity(0.76))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isTurn ? HousePalette.brass : HousePalette.hairline, lineWidth: isTurn ? 1.5 : 1)
        )
    }

    private func playTurnCueBanner(isWide: Bool) -> some View {
        let icon: String
        let text: String
        let isUrgentMyTurn: Bool

        if isPlayingFromDummy {
            let dummyCompass = state.contract.flatMap { compassForSeat($0.dummy) }.map(compassTitle) ?? "North"
            icon = "arrow.up.circle.fill"
            if let led = state.currentTrick.first?.card.suit {
                let dummyCards = state.dummyHand ?? []
                let playableSet = Set(state.legal.playableCardIDs)
                let mustFollow = dummyCards.contains { playableSet.contains($0.id) && $0.suit == led }
                text = mustFollow
                    ? "\(led.playingSuit.spokenName.capitalized) led · Play a \(led.symbol) from Dummy (\(dummyCompass))"
                    : "\(led.playingSuit.spokenName.capitalized) led · Out of \(led.symbol) — play any card from Dummy"
            } else {
                text = "Your turn · Lead a card from Dummy (\(dummyCompass)) above"
            }
            isUrgentMyTurn = true
        } else if isPlayingFromOwnHand {
            icon = "hand.tap.fill"
            if let led = state.currentTrick.first?.card.suit {
                let playableSet = Set(state.legal.playableCardIDs)
                let mustFollow = state.yourHand.contains { playableSet.contains($0.id) && $0.suit == led }
                text = mustFollow
                    ? "\(led.playingSuit.spokenName.capitalized) led · Play a \(led.symbol) from your hand"
                    : "\(led.playingSuit.spokenName.capitalized) led · Out of \(led.symbol) — play any card"
            } else {
                text = "Your turn · Lead from your hand (\(compassTitle(bottomCompass)))"
            }
            isUrgentMyTurn = true
        } else if state.contract?.dummy == seatID {
            let dec = state.contract?.declarer ?? "Declarer"
            icon = "eye.fill"
            text = "You are Dummy · \(dec) plays your cards"
            isUrgentMyTurn = false
        } else {
            let controller = state.controllingSeat ?? state.turnHandSeat ?? "table"
            if let dummy = state.contract?.dummy, state.turnHandSeat == dummy {
                icon = "clock"
                text = "Waiting for \(controller) to play from Dummy..."
            } else {
                icon = "clock"
                text = "Waiting for \(controller) to play..."
            }
            isUrgentMyTurn = false
        }

        return HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: isWide ? 14 : 12.5, weight: .bold))
                .foregroundStyle(isUrgentMyTurn ? HousePalette.brassInk : HousePalette.brass)
            Text(text)
                .font(.system(size: isWide ? 13.5 : 12, weight: .bold))
                .foregroundStyle(isUrgentMyTurn ? HousePalette.brassInk : HousePalette.textSecondary)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(
            (isUrgentMyTurn ? HousePalette.brass : HousePalette.well.opacity(0.84)),
            in: Capsule()
        )
        .overlay(
            Capsule()
                .strokeBorder(isUrgentMyTurn ? Color.white.opacity(0.30) : HousePalette.hairline, lineWidth: 1)
        )
        .padding(.horizontal, 12)
    }

    // MARK: - Your 13-Card South Hand (Clean 2-Row Split on iPhone, Sweeping Single Row on iPad)

    private func ownHandSection(
        width: CGFloat,
        isWide: Bool,
        isHighlighted: Bool,
        playableIDs: Set<UInt32>,
        dimNonPlayable: Bool,
        showHCP: Bool
    ) -> some View {
        let cards = sortedYourHand
        let usableWidth = min(width - (isWide ? 48 : 28), isWide ? 760 : width - 28)

        return VStack(spacing: 4) {
            HStack(spacing: 6) {
                Text("Your Hand (\(compassTitle(bottomCompass)))")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(isHighlighted ? HousePalette.brass : HousePalette.textSecondary)
                if state.contract?.declarer == seatID {
                    Text("Declarer")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(HousePalette.brassInk)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(HousePalette.brass, in: Capsule())
                }
                Spacer(minLength: 4)
                if showHCP {
                    Text("Hand strength: \(handHCP) pts · \(cards.count) cards")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(HousePalette.textMuted)
                } else {
                    Text("\(cards.count) \(cards.count == 1 ? "card" : "cards")")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(HousePalette.textMuted)
                }
            }
            .padding(.horizontal, 10)

            Group {
                if !isWide && cards.count > 7 {
                    // 2 balanced suit-sorted rows on iPhone 393pt so all 13 cards have generous corner indices & tap targets
                    let split = balancedSplitIndex(for: cards)
                    let topRow = Array(cards.prefix(split))
                    let bottomRow = Array(cards.dropFirst(split))
                    VStack(spacing: -20) {
                        handCardRow(
                            cards: topRow,
                            availableWidth: usableWidth,
                            cardSize: .table,
                            playableIDs: playableIDs,
                            dimNonPlayable: dimNonPlayable
                        )
                        handCardRow(
                            cards: bottomRow,
                            availableWidth: usableWidth,
                            cardSize: .table,
                            playableIDs: playableIDs,
                            dimNonPlayable: dimNonPlayable
                        )
                    }
                } else {
                    let cardSize: PlayingCardView.CardSize = (isWide || cards.count <= 6) ? .hand : .table
                    handCardRow(
                        cards: cards,
                        availableWidth: usableWidth,
                        cardSize: cardSize,
                        playableIDs: playableIDs,
                        dimNonPlayable: dimNonPlayable
                    )
                }
            }
            .padding(.top, 10)
            .padding(.bottom, 8)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(isHighlighted ? HousePalette.raised.opacity(0.32) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isHighlighted ? HousePalette.brass : Color.clear, lineWidth: isHighlighted ? 2.0 : 0)
        )
        .shadow(color: isHighlighted ? HousePalette.brass.opacity(0.24) : .clear, radius: 10, x: 0, y: 2)
        .padding(.horizontal, isWide ? 20 : 8)
        .frame(maxWidth: isWide ? 800 : .infinity)
    }

    private func handCardRow(
        cards: [WireCard],
        availableWidth: CGFloat,
        cardSize: PlayingCardView.CardSize,
        playableIDs: Set<UInt32>,
        dimNonPlayable: Bool
    ) -> some View {
        let cardW = estimatedCardWidth(for: cardSize)
        let count = max(1, cards.count)
        let spacing: CGFloat = {
            guard count > 1 else { return 0 }
            let naturalGap: CGFloat = 5
            let needed = CGFloat(count) * cardW + CGFloat(count - 1) * naturalGap
            if needed <= availableWidth {
                return naturalGap
            }
            let step = max(24, (availableWidth - cardW) / CGFloat(count - 1))
            return step - cardW
        }()

        return HStack(spacing: spacing) {
            ForEach(cards) { card in
                let isPlayable = playableIDs.contains(card.id)
                let isDimmed = dimNonPlayable && !isPlayable
                PlayingCardView(
                    card: card.toPitchCard(),
                    prefs: prefs,
                    size: cardSize,
                    isPlayable: isPlayable,
                    isDimmed: isDimmed,
                    action: isPlayable ? {
                        HouseHaptics.medium()
                        onAction(["action": "play_card", "card_id": .from(card.id)])
                    } : nil
                )
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// Splits a Bridge hand into two rows near the midpoint, preferring a suit boundary when nearby.
    private func balancedSplitIndex(for cards: [WireCard]) -> Int {
        let mid = (cards.count + 1) / 2
        guard cards.count > 7 else { return cards.count }
        for delta in 0...2 {
            let candidates = delta == 0 ? [mid] : [mid - delta, mid + delta]
            for idx in candidates where idx >= 4 && idx <= cards.count - 4 {
                if cards[idx - 1].suit != cards[idx].suit {
                    return idx
                }
            }
        }
        return mid
    }

    // MARK: - Phase 3: Hand Summary Breakdown

    private func handSummaryContent(isWide: Bool) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                if let breakdown = state.lastBreakdown {
                    FeltWell(cornerRadius: 18, padding: isWide ? 20 : 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            // Header + Result Badge
                            HStack(alignment: .center, spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Deal \(breakdown.dealNumber) Summary")
                                        .font(.system(size: 20, weight: .bold, design: .serif))
                                        .foregroundStyle(HousePalette.textPrimary)
                                    if breakdown.passedOut {
                                        Text("All four players passed.")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(HousePalette.textSecondary)
                                    } else if let c = breakdown.contract {
                                        let decComp = compassForSeat(c.declarer).map(compassTitle) ?? c.declarer
                                        Text("Contract \(c.label) by \(c.declarer) (\(decComp))\(breakdown.claimed ? " · Claimed" : "")")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(HousePalette.textSecondary)
                                    }
                                }

                                Spacer(minLength: 4)

                                summaryOutcomeBadge(breakdown)
                            }

                            if !breakdown.passedOut, let c = breakdown.contract {
                                HStack(spacing: 10) {
                                    summaryBox(
                                        title: "Declarer (\(c.declaringSide))",
                                        value: "\(breakdown.declarerTricks) tricks",
                                        sub: "Needed \(c.targetTricks)",
                                        highlight: breakdown.made
                                    )
                                    summaryBox(
                                        title: "Defenders",
                                        value: "\(breakdown.defenderTricks) tricks",
                                        sub: breakdown.made ? "Contract made" : "Set by \(breakdown.undertricks)",
                                        highlight: !breakdown.made
                                    )
                                }

                                // Scoring line items
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Scoring Breakdown")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(HousePalette.textMuted)
                                        .textCase(.uppercase)

                                    if breakdown.contractTrickScore > 0 {
                                        scoreLine("Contract trick points", points: breakdown.contractTrickScore)
                                    }
                                    if breakdown.overtrickScore > 0 {
                                        scoreLine("Overtricks (+\(breakdown.overtricks))", points: breakdown.overtrickScore)
                                    }
                                    if breakdown.undertrickPenalty > 0 {
                                        scoreLine("Undertrick penalty (-\(breakdown.undertricks))", points: breakdown.undertrickPenalty)
                                    }
                                    if breakdown.gameBonus > 0 {
                                        scoreLine("Game bonus", points: breakdown.gameBonus)
                                    }
                                    if breakdown.partScoreBonus > 0 {
                                        scoreLine("Part-score bonus", points: breakdown.partScoreBonus)
                                    }
                                    if breakdown.slamBonus > 0 {
                                        scoreLine("Slam bonus", points: breakdown.slamBonus)
                                    }
                                    if breakdown.insultBonus > 0 {
                                        scoreLine("Doubled contract bonus", points: breakdown.insultBonus)
                                    }
                                    if breakdown.rubberBonus > 0 {
                                        scoreLine("Rubber bonus", points: breakdown.rubberBonus)
                                    }
                                }
                            }

                            Divider().overlay(HousePalette.hairlineStrong)

                            // NS vs EW Delta & Cumulative Totals
                            HStack(spacing: 10) {
                                partnershipScoreCard(
                                    title: "North / South",
                                    delta: breakdown.nsDelta,
                                    total: breakdown.cumulativeScores["NS"] ?? snapshot.scores["NS"] ?? 0,
                                    isYours: bottomCompass == "south" || bottomCompass == "north"
                                )
                                partnershipScoreCard(
                                    title: "East / West",
                                    delta: breakdown.ewDelta,
                                    total: breakdown.cumulativeScores["EW"] ?? snapshot.scores["EW"] ?? 0,
                                    isYours: bottomCompass == "east" || bottomCompass == "west"
                                )
                            }

                            if state.rules.scoringMode == "rubber" {
                                rubberTrackCard
                            }
                        }
                    }
                }

                if state.legal.canNextHand && !snapshot.finished {
                    Button {
                        HouseHaptics.medium()
                        onAction(["action": "next_hand"])
                    } label: {
                        Text("Deal Next Deal")
                    }
                    .buttonStyle(BrassPrimaryButtonStyle())
                } else if snapshot.finished {
                    FeltWell(cornerRadius: 16, padding: 14) {
                        Text(snapshot.summary)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(HousePalette.brass)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.horizontal, isWide ? 24 : 14)
            .padding(.bottom, 20)
            .frame(maxWidth: 580)
            .frame(maxWidth: .infinity)
        }
    }

    private func summaryOutcomeBadge(_ breakdown: BridgeScoreBreakdownWire) -> some View {
        let label: String
        let fill: Color
        if breakdown.passedOut {
            label = "Passed Out"
            fill = HousePalette.raised
        } else if breakdown.made {
            let extra = breakdown.overtricks > 0 ? " +\(breakdown.overtricks)" : ""
            label = "Made \(breakdown.contract?.label ?? "")\(extra)"
            fill = HousePalette.liveEmerald
        } else {
            label = "Down \(breakdown.undertricks)"
            fill = HousePalette.alertCoral
        }
        return Text(label)
            .font(.caption.weight(.bold))
            .foregroundStyle(breakdown.passedOut ? HousePalette.textPrimary : HousePalette.brassInk)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(fill, in: Capsule())
    }

    private func summaryBox(title: String, value: String, sub: String, highlight: Bool) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(HousePalette.textSecondary)
            Text(value)
                .font(.system(size: 17, weight: .bold).monospacedDigit())
                .foregroundStyle(highlight ? HousePalette.brass : HousePalette.textPrimary)
            Text(sub)
                .font(.caption2)
                .foregroundStyle(HousePalette.textMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 9)
        .background(HousePalette.raised.opacity(highlight ? 0.72 : 0.42), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(highlight ? HousePalette.brass.opacity(0.55) : HousePalette.hairline, lineWidth: 1)
        )
    }

    private func scoreLine(_ label: String, points: Int) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(HousePalette.textPrimary)
            Spacer()
            Text("+\(points)")
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(HousePalette.brass)
        }
    }

    private func partnershipScoreCard(title: String, delta: Int, total: Int, isYours: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(isYours ? HousePalette.brass : HousePalette.textSecondary)
                if isYours {
                    Text("(You)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(HousePalette.brass)
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text("\(total)")
                    .font(.system(size: 22, weight: .bold).monospacedDigit())
                    .foregroundStyle(HousePalette.textPrimary)
                Spacer()
                if delta != 0 {
                    Text(delta > 0 ? "+\(delta)" : "\(delta)")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(delta > 0 ? HousePalette.liveEmerald : HousePalette.alertCoral)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HousePalette.well.opacity(0.84), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isYours ? HousePalette.brass.opacity(0.55) : HousePalette.hairline, lineWidth: 1)
        )
    }

    private var rubberTrackCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Rubber Progress")
                .font(.caption.weight(.bold))
                .foregroundStyle(HousePalette.textMuted)
                .textCase(.uppercase)
            HStack {
                Text("NS: \(state.rubber.nsGames) games · \(state.rubber.nsPartScore) part · \(state.rubber.nsRubbers) rubbers")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(HousePalette.textSecondary)
            }
            HStack {
                Text("EW: \(state.rubber.ewGames) games · \(state.rubber.ewPartScore) part · \(state.rubber.ewRubbers) rubbers")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(HousePalette.textSecondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HousePalette.raised.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var fallbackContent: some View {
        VStack {
            Spacer()
            FeltWell {
                Text(snapshot.summary)
                    .font(.subheadline)
                    .foregroundStyle(HousePalette.textPrimary)
                    .multilineTextAlignment(.center)
            }
            .padding(16)
            Spacer()
        }
    }

    // MARK: - Bridge Scorecard Sheet

    private var bridgeScoreSheet: some View {
        NavigationStack {
            ZStack {
                FeltBackgroundView()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        FeltWell(cornerRadius: 16, padding: 16) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Partnership Totals (\(state.rules.scoringMode.capitalized))")
                                    .font(.system(size: 18, weight: .bold, design: .serif))
                                    .foregroundStyle(HousePalette.textPrimary)

                                HStack(spacing: 10) {
                                    partnershipScoreCard(
                                        title: "North / South",
                                        delta: 0,
                                        total: snapshot.scores["NS"] ?? 0,
                                        isYours: bottomCompass == "south" || bottomCompass == "north"
                                    )
                                    partnershipScoreCard(
                                        title: "East / West",
                                        delta: 0,
                                        total: snapshot.scores["EW"] ?? 0,
                                        isYours: bottomCompass == "east" || bottomCompass == "west"
                                    )
                                }

                                if state.rules.scoringMode == "rubber" {
                                    rubberTrackCard
                                }
                            }
                        }

                        FeltWell(cornerRadius: 16, padding: 16) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Deal \(state.dealNumber) Details")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(HousePalette.textMuted)
                                    .textCase(.uppercase)
                                Text("Dealer: \(state.dealer)")
                                    .font(.subheadline)
                                    .foregroundStyle(HousePalette.textPrimary)
                                if let contract = state.contract {
                                    Text("Contract: \(contract.label) by \(contract.declarer) (Target \(contract.targetTricks) tricks)")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(HousePalette.brass)
                                    Text("Tricks won: NS \(state.tricksWon.ns) · EW \(state.tricksWon.ew)")
                                        .font(.subheadline.monospacedDigit())
                                        .foregroundStyle(HousePalette.textSecondary)
                                }
                            }
                        }
                    }
                    .padding(18)
                }
            }
            .navigationTitle("Bridge Scorecard")
            #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showScoreSheet = false }
                        .foregroundStyle(HousePalette.brass)
                }
            }
        }
    }

    // MARK: - Pure Suit & Card Helpers

    private func strainInkOnIvory(_ strain: BridgeStrainWire) -> Color {
        if let suit = strain.trumpSuit {
            return HousePalette.suitColor(for: suit.playingSuit, highContrast: prefs.highContrast)
        }
        return HousePalette.cardInk
    }

    private func strainSpokenName(_ strain: BridgeStrainWire) -> String {
        switch strain {
        case .clubs: return "Clubs"
        case .diamonds: return "Diamonds"
        case .hearts: return "Hearts"
        case .spades: return "Spades"
        case .notrump: return "No Trump"
        }
    }

    private func bridgeSuitOrder(trump: WireSuit?) -> [WireSuit] {
        // Alternating black/red order (♠ ♥ ♣ ♦), elevating trump first when suited.
        let base: [WireSuit] = [.spades, .hearts, .clubs, .diamonds]
        guard let trump else { return base }
        return [trump] + base.filter { $0 != trump }
    }

    private func estimatedCardWidth(for size: PlayingCardView.CardSize) -> CGFloat {
        let indexScale: CGFloat
        switch prefs.indexSize {
        case .standard: indexScale = 1.0
        case .large: indexScale = 1.14
        case .extraLarge: indexScale = 1.28
        }
        let prefFactor: CGFloat = (size == .crest || size == .mini) ? 1.0 : (1.0 + (indexScale - 1.0) * 0.42)
        return size.baseWidth * prefFactor
    }

    private static func sortBridgeHand(_ cards: [WireCard], trump: WireSuit?, prefs: PersonalPrefs) -> [WireCard] {
        guard !cards.isEmpty else { return [] }
        let sorted: [WireCard]
        switch prefs.cardSort {
        case .manual:
            sorted = cards
        case .rankThenSuit:
            sorted = cards.sorted { lhs, rhs in
                let lr = lhs.rank?.numericRank ?? 0
                let rr = rhs.rank?.numericRank ?? 0
                if lr != rr { return lr > rr }
                let lp = lhs.suit?.playingSuit.sortPriority(trump: trump?.playingSuit) ?? 9
                let rp = rhs.suit?.playingSuit.sortPriority(trump: trump?.playingSuit) ?? 9
                return lp < rp
            }
        case .suitThenRank:
            sorted = cards.sorted { lhs, rhs in
                let lp = lhs.suit?.playingSuit.sortPriority(trump: nil) ?? 9
                let rp = rhs.suit?.playingSuit.sortPriority(trump: nil) ?? 9
                if lp != rp { return lp < rp }
                return (lhs.rank?.numericRank ?? 0) > (rhs.rank?.numericRank ?? 0)
            }
        case .trumpFirst:
            sorted = cards.sorted { lhs, rhs in
                let lp = lhs.suit?.playingSuit.sortPriority(trump: trump?.playingSuit) ?? 9
                let rp = rhs.suit?.playingSuit.sortPriority(trump: trump?.playingSuit) ?? 9
                if lp != rp { return lp < rp }
                return (lhs.rank?.numericRank ?? 0) > (rhs.rank?.numericRank ?? 0)
            }
        }
        return prefs.handedness == .left ? Array(sorted.reversed()) : sorted
    }

    private static func beats(candidate: WireCard, over best: WireCard, ledSuit: WireSuit?, trump: WireSuit?) -> Bool {
        let candTrump = (trump != nil && candidate.suit == trump)
        let bestTrump = (trump != nil && best.suit == trump)
        if candTrump && !bestTrump { return true }
        if !candTrump && bestTrump { return false }
        if candTrump && bestTrump {
            return (candidate.rank?.numericRank ?? 0) > (best.rank?.numericRank ?? 0)
        }
        let candFollow = (candidate.suit == ledSuit)
        let bestFollow = (best.suit == ledSuit)
        if candFollow && !bestFollow { return true }
        if candFollow && bestFollow {
            return (candidate.rank?.numericRank ?? 0) > (best.rank?.numericRank ?? 0)
        }
        return false
    }
}
