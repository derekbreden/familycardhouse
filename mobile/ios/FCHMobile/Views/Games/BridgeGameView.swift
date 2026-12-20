import SwiftUI
import FCHMobileCore

/// Native SwiftUI 4-player Partnership Bridge table driven directly by the authoritative Rust engine.
/// West, North, and East sit physically around a parlor baize table (`TableFeltRim` + `TableSeatPod`
/// video windows), adapting seamlessly across iPhone Portrait, iPad Portrait, and iPad Landscape.
struct BridgeGameView: View {
    let snapshot: SeatViewSnapshot
    let state: BridgeSeatState
    let seatID: String
    let isSolo: Bool
    var presence: TablePresenceContext = .solo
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

    private func seatDisplayLabel(forCompass compass: String) -> String {
        let seat = seatName(forCompass: compass)
        let title = compassTitle(compass)
        if seat.lowercased() == title.lowercased() {
            return title
        }
        return "\(seat) (\(compassShort(compass)))"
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
            let profile = TableLayoutProfile(size: geo.size)

            VStack(spacing: profile.isLandscape ? 5 : 6) {
                topContextBar(profile: profile)

                if let claim = state.pendingClaim {
                    pendingClaimBanner(claim, profile: profile)
                }

                if let undo = state.pendingUndo {
                    pendingUndoBanner(undo, profile: profile)
                }

                switch snapshot.phase {
                case "auction":
                    auctionPhaseContent(width: geo.size.width, profile: profile)
                case "play":
                    playPhaseContent(width: geo.size.width, profile: profile)
                case "hand_summary":
                    handSummaryContent(profile: profile)
                default:
                    if state.lastBreakdown != nil {
                        handSummaryContent(profile: profile)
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

    // MARK: - Ultra-Compact Top Context Bar

    private func topContextBar(profile: TableLayoutProfile) -> some View {
        let vulLabel: String
        let vulAlert: Bool
        switch (state.vulnerability.ns, state.vulnerability.ew) {
        case (false, false):
            vulLabel = profile.isWide ? "Not Vulnerable" : "None Vul"
            vulAlert = false
        case (true, false):
            vulLabel = profile.isWide ? "NS Vulnerable" : "NS Vul"
            vulAlert = true
        case (false, true):
            vulLabel = profile.isWide ? "EW Vulnerable" : "EW Vul"
            vulAlert = true
        case (true, true):
            vulLabel = profile.isWide ? "Both Vulnerable" : "Both Vul"
            vulAlert = true
        }

        let nsScore = snapshot.scores["NS"] ?? 0
        let ewScore = snapshot.scores["EW"] ?? 0

        return HStack(spacing: profile.isCompact ? 8 : 14) {
            Spacer(minLength: 2)

            // Borderless tabletop context typography (never looks clickable)
            HStack(spacing: profile.isCompact ? 4 : 6) {
                Text("Deal \(state.dealNumber)")
                    .font(.system(size: profile.isCompact ? 11.5 : 13, weight: .bold).monospacedDigit())
                    .foregroundStyle(HousePalette.textPrimary)

                Text("·")
                    .foregroundStyle(HousePalette.textMuted)

                Text(vulLabel)
                    .font(.system(size: profile.isCompact ? 11.5 : 12.5, weight: .semibold))
                    .foregroundStyle(vulAlert ? HousePalette.alertCoral : HousePalette.textSecondary)

                Text("·")
                    .foregroundStyle(HousePalette.textMuted)

                if let contract = state.contract {
                    let decCompass = compassForSeat(contract.declarer).map(compassTitle) ?? contract.declarer
                    Text("\(contract.label) \(decCompass) (\(contract.targetTricks))")
                        .font(.system(size: profile.isCompact ? 11.5 : 13, weight: .bold).monospacedDigit())
                        .foregroundStyle(HousePalette.brass)
                } else {
                    Text("Auction")
                        .font(.system(size: profile.isCompact ? 11.5 : 13, weight: .bold))
                        .foregroundStyle(HousePalette.brass)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.82)

            Button {
                HouseHaptics.light()
                showScoreSheet = true
            } label: {
                HStack(spacing: 4) {
                    Text("NS \(nsScore) · EW \(ewScore)")
                        .font(.system(size: profile.isCompact ? 11 : 12.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(HousePalette.textPrimary)
                        .lineLimit(1)
                        .fixedSize()
                    Image(systemName: "chart.bar.doc.horizontal")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(HousePalette.brass)
                }
                .padding(.horizontal, profile.isCompact ? 8 : 11)
                .padding(.vertical, 4.5)
                .background(HousePalette.well.opacity(0.86), in: Capsule())
                .overlay(Capsule().strokeBorder(HousePalette.brass.opacity(0.45), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Bridge score NS \(nsScore), EW \(ewScore). Tap for scorecard.")

            Spacer(minLength: 2)
        }
        .padding(.horizontal, profile.isCompact ? 8 : 18)
    }

    // MARK: - Pending Claim & Undo Banners

    private func pendingClaimBanner(_ claim: BridgeClaimProposalWire, profile: TableLayoutProfile) -> some View {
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
        .padding(.vertical, 7)
        .background(HousePalette.well.opacity(0.94), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(HousePalette.brass, lineWidth: 1.3))
        .padding(.horizontal, profile.isCompact ? 12 : 24)
        .frame(maxWidth: profile.isLandscape ? 680 : .infinity)
    }

    private func pendingUndoBanner(_ undo: BridgeUndoProposalWire, profile: TableLayoutProfile) -> some View {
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
        .padding(.horizontal, profile.isCompact ? 12 : 24)
        .frame(maxWidth: profile.isLandscape ? 680 : .infinity)
    }

    // MARK: - Unified Bridge TableSeatPod (West, North, East)

    private func bridgeSeatPod(
        compass: String,
        calloutPlacement: SeatCalloutPlacement,
        compact: Bool,
        horizontalCompact: Bool = false,
        showCallout: Bool = true
    ) -> some View {
        let seat = seatName(forCompass: compass)
        let isTurn = state.turnHandSeat == seat && !snapshot.finished && snapshot.phase != "hand_summary"
        let count = state.handCounts[seat] ?? 0
        let isDeclarer = state.contract?.declarer == seat
        let isDummy = state.contract?.dummy == seat

        let statText: String? = {
            if snapshot.phase == "play" {
                return "\(count) \(count == 1 ? "card" : "cards")"
            }
            return nil
        }()

        let callout: SeatCallout? = {
            guard showCallout else { return nil }
            if snapshot.phase == "auction" {
                if let hb = state.auction.highBid, hb.seat == seat {
                    return .brass("\(hb.level)\(hb.strain.symbol)")
                }
                if let last = state.auction.history.last(where: { $0.seat == seat }) {
                    switch last.call {
                    case .pass: return .subtle("Pass")
                    case .bid(let l, let s): return .subtle("\(l)\(s.symbol)")
                    case .double: return .alert("X")
                    case .redouble: return .brass("XX")
                    }
                }
                return nil
            }
            if isDeclarer {
                return .brass("Declarer")
            }
            if isDummy {
                return .subtle("Dummy")
            }
            return nil
        }()

        let partnerAccent: Color? = {
            guard snapshot.phase == "play" else { return nil }
            if isDeclarer || (isDummy && state.contract?.declarer == seatID) {
                return HousePalette.brass.opacity(0.68)
            }
            return nil
        }()

        return TableSeatPod(
            name: seatDisplayLabel(forCompass: compass),
            videoState: presence.videoState(for: seat, isActiveTurn: isTurn),
            seatID: seat,
            stat: statText,
            isActiveTurn: isTurn,
            isDealer: state.dealer == seat,
            accentRing: partnerAccent,
            callout: callout,
            calloutPlacement: calloutPlacement,
            compact: compact,
            horizontalCompact: horizontalCompact
        )
    }

    // MARK: - Phase 1: Auction (W|N|E|S History + Bidding Box Framed Around the Parlor Table)

    private func auctionPhaseContent(width: CGFloat, profile: TableLayoutProfile) -> some View {
        let canBidNow = state.legal.canPass || !state.legal.legalBids.isEmpty || state.legal.canDouble || state.legal.canRedouble

        return VStack(spacing: profile.isLandscape ? 5 : 6) {
            if profile.isLandscape {
                // iPad Landscape (1194x834): North top, West & East flanking side-by-side History + Your Call
                ZStack {
                    TableFeltRim(cornerRadius: 48)
                        .padding(.horizontal, 44)
                        .padding(.top, 26)
                        .padding(.bottom, 4)

                    VStack(spacing: 8) {
                        bridgeSeatPod(compass: topCompass, calloutPlacement: .below, compact: false)

                        HStack(alignment: .center, spacing: 14) {
                            bridgeSeatPod(compass: leftCompass, calloutPlacement: .below, compact: false)
                                .frame(minWidth: 86)

                            HStack(alignment: .top, spacing: 14) {
                                auctionHistoryTable(profile: profile)
                                    .frame(maxWidth: 380)

                                auctionDecisionColumn(canBidNow: canBidNow, profile: profile)
                                    .frame(maxWidth: 400)
                            }
                            .frame(maxWidth: .infinity)

                            bridgeSeatPod(compass: rightCompass, calloutPlacement: .below, compact: false)
                                .frame(minWidth: 86)
                        }
                        .frame(maxHeight: .infinity)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }
                .frame(maxWidth: 1000)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if profile.isWide {
                // iPad Portrait (834x1194): North top, West & East flanking stacked History + Your Call
                ZStack {
                    TableFeltRim(cornerRadius: 40)
                        .padding(.horizontal, 36)
                        .padding(.top, 26)
                        .padding(.bottom, 4)

                    VStack(spacing: 10) {
                        bridgeSeatPod(compass: topCompass, calloutPlacement: .below, compact: false)

                        HStack(alignment: .center, spacing: 10) {
                            bridgeSeatPod(compass: leftCompass, calloutPlacement: .below, compact: false)
                                .frame(minWidth: 82)

                            VStack(spacing: 12) {
                                auctionHistoryTable(profile: profile)
                                auctionDecisionColumn(canBidNow: canBidNow, profile: profile)
                            }
                            .frame(maxWidth: 540)
                            .frame(maxWidth: .infinity)

                            bridgeSeatPod(compass: rightCompass, calloutPlacement: .below, compact: false)
                                .frame(minWidth: 82)
                        }
                        .frame(maxHeight: .infinity)
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                }
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // iPhone Portrait (393x852): Curved W / N / E perimeter above History + Your Call
                ZStack {
                    TableFeltRim(cornerRadius: 32)
                        .padding(.horizontal, 10)
                        .padding(.top, 18)
                        .padding(.bottom, 2)

                    VStack(spacing: 6) {
                        HStack(alignment: .top, spacing: 0) {
                            bridgeSeatPod(compass: leftCompass, calloutPlacement: .below, compact: true, horizontalCompact: true)
                                .padding(.top, 16)
                            Spacer(minLength: 6)
                            bridgeSeatPod(compass: topCompass, calloutPlacement: .below, compact: true, horizontalCompact: true)
                            Spacer(minLength: 6)
                            bridgeSeatPod(compass: rightCompass, calloutPlacement: .below, compact: true, horizontalCompact: true)
                                .padding(.top, 16)
                        }
                        .padding(.horizontal, 10)

                        VStack(spacing: 6) {
                            auctionHistoryTable(profile: profile)
                            auctionDecisionColumn(canBidNow: canBidNow, profile: profile)
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 6)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            // Your 13-card South hand with HCP tucked cleanly into SelfSeatAnchorRow
            ownHandSection(
                width: width,
                profile: profile,
                isHighlighted: false,
                isSubtlyDimmed: false,
                playableIDs: [],
                dimNonPlayable: false,
                showHCP: true,
                turnBadge: nil
            )
            .padding(.bottom, profile.isLandscape ? 10 : 16)
        }
    }

    @ViewBuilder
    private func auctionDecisionColumn(canBidNow: Bool, profile: TableLayoutProfile) -> some View {
        if canBidNow {
            biddingBox(profile: profile)
        } else {
            let activeName = state.turnHandSeat ?? "table"
            let activeCompass = state.turnHandSeat.flatMap(compassForSeat).map(compassTitle) ?? ""
            let suffix = (!activeCompass.isEmpty && activeCompass.lowercased() != activeName.lowercased())
                ? " (\(activeCompass))"
                : ""
            FeltWell(cornerRadius: 16, padding: profile.isWide ? 16 : 12) {
                HStack(spacing: 8) {
                    Image(systemName: "clock")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HousePalette.brass)
                    Text("Waiting for \(activeName)\(suffix)")
                        .font(.system(size: profile.isWide ? 16 : 14, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, profile.isWide ? 12 : 4)
            }
        }
    }

    private func auctionHistoryTable(profile: TableLayoutProfile) -> some View {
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
        let visibleStartRow = max(0, rowCount - (profile.isWide ? 5 : 3))

        return FeltWell(cornerRadius: 16, padding: profile.isWide ? 13 : 9) {
            VStack(spacing: 6) {
                // Header: West | North | East | You
                HStack(spacing: 4) {
                    ForEach(Self.auctionColumns, id: \.self) { comp in
                        let seat = seatName(forCompass: comp)
                        let isTurn = state.turnHandSeat == seat
                        let isMe = seat == seatID
                        let isDealer = state.dealer == seat
                        VStack(spacing: 3) {
                            HStack(spacing: 4) {
                                Text(isMe ? "You" : seat)
                                    .font(.system(size: profile.isCompact ? 11.5 : 12.5, weight: .bold))
                                    .foregroundStyle(isTurn ? HousePalette.brass : (isMe ? HousePalette.textPrimary : HousePalette.textSecondary))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.82)
                                if isDealer {
                                    DealerPuckView(size: 13)
                                }
                            }
                            Rectangle()
                                .fill(isTurn ? HousePalette.brass : Color.clear)
                                .frame(height: 2)
                                .padding(.horizontal, 10)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 2)
                    }
                }

                Divider().overlay(HousePalette.hairline)

                if state.auction.history.isEmpty {
                    Text("\(state.dealer) opens")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(HousePalette.textMuted)
                        .padding(.vertical, profile.isWide ? 8 : 3)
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

    private func biddingBox(profile: TableLayoutProfile) -> some View {
        let availableLevels = Set(legalLevels)
        let chosenLevel = effectiveBidLevel
        let legalStrainsSet = Set(
            state.legal.legalBids
                .filter { $0.level == chosenLevel }
                .map(\.strain)
        )

        return FeltWell(cornerRadius: 16, padding: profile.isWide ? 14 : 10) {
            VStack(spacing: profile.isWide ? 9 : 7) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Your Call")
                        .font(.system(size: profile.isWide ? 18 : 15.5, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)
                    Spacer(minLength: 4)
                    if let high = state.auction.highBid {
                        Text("High \(high.level)\(high.strain.symbol)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(HousePalette.brass)
                    }
                }

                if !availableLevels.isEmpty {
                    // Row 1: Fixed 1–7 level rail (unavailable lower levels recessed on dark felt with legible muted ivory)
                    HStack(spacing: 5) {
                        ForEach(1...7, id: \.self) { level in
                            let isLegal = availableLevels.contains(level)
                            let selected = isLegal && level == chosenLevel
                            Button {
                                guard isLegal else { return }
                                HouseHaptics.selection()
                                selectedBidLevel = level
                            } label: {
                                Text("\(level)")
                                    .font(.system(size: 14, weight: .bold).monospacedDigit())
                                    .foregroundStyle(
                                        selected
                                            ? HousePalette.brassInk
                                            : (isLegal ? HousePalette.textPrimary : HousePalette.textMuted.opacity(0.84))
                                    )
                                    .frame(maxWidth: .infinity)
                                    .frame(height: profile.isWide ? 34 : 31)
                                    .background(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .fill(
                                                selected
                                                    ? HousePalette.brass
                                                    : (isLegal ? HousePalette.raised : HousePalette.well.opacity(0.72))
                                            )
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .strokeBorder(
                                                selected
                                                    ? Color.white.opacity(0.32)
                                                    : (isLegal ? HousePalette.hairlineStrong : HousePalette.hairline),
                                                lineWidth: 1
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                            .disabled(!isLegal)
                        }
                    }

                    // Row 2: Fixed ♣ ♦ ♥ ♠ NT strain rail for chosen level
                    HStack(spacing: 5) {
                        ForEach(BridgeStrainWire.allCases, id: \.self) { strain in
                            let isLegal = legalStrainsSet.contains(strain)
                            Button {
                                guard isLegal else { return }
                                HouseHaptics.medium()
                                onAction([
                                    "action": "bid",
                                    "level": .from(chosenLevel),
                                    "strain": .string(strain.rawValue),
                                ])
                            } label: {
                                HStack(spacing: 1.5) {
                                    Text("\(chosenLevel)")
                                        .font(.system(size: 14.5, weight: .bold).monospacedDigit())
                                        .foregroundStyle(isLegal ? HousePalette.cardInk : HousePalette.textMuted.opacity(0.84))
                                    Text(strain.symbol)
                                        .font(.system(size: 14.5, weight: .bold))
                                        .foregroundStyle(isLegal ? strainInkOnIvory(strain) : HousePalette.textMuted.opacity(0.84))
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: profile.isWide ? 40 : 36)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(isLegal ? HousePalette.cardIvory : HousePalette.well.opacity(0.72))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(
                                            isLegal ? HousePalette.brass.opacity(0.65) : HousePalette.hairline,
                                            lineWidth: 1
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                            .disabled(!isLegal)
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
                                .frame(height: profile.isWide ? 40 : 36)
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
                                .frame(height: profile.isWide ? 40 : 36)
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
                                .frame(height: profile.isWide ? 40 : 36)
                                .background(HousePalette.backMidnight, in: RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Phase 2: Play (North Dummy Rail + TableFeltRim Compass Trick + South Hand)

    private func playPhaseContent(width: CGFloat, profile: TableLayoutProfile) -> some View {
        let playableSet = Set(state.legal.playableCardIDs)
        let showExposedDummyAtTop = state.dummyExposed && state.dummyHand != nil && state.contract?.dummy != seatID

        return VStack(spacing: profile.isLandscape ? 6 : 6) {
            // Top Area: Exposed Dummy spanning top with North's TableSeatPod anchored at its left end,
            // or North's standalone TableSeatPod before the opening lead exposes Dummy.
            if showExposedDummyAtTop, let dummyCards = state.dummyHand {
                exposedDummyTray(
                    dummyCards: dummyCards,
                    width: width,
                    profile: profile,
                    playableIDs: isPlayingFromDummy ? playableSet : []
                )
            } else {
                bridgeSeatPod(
                    compass: topCompass,
                    calloutPlacement: .below,
                    compact: profile.isCompact,
                    horizontalCompact: profile.isCompact
                )
            }

            // Center 4-Seat Trick Compass inside TableFeltRim flanked by West & East TableSeatPods
            trickCompassArena(profile: profile)
                .frame(maxHeight: .infinity)

            // Your South Hand (subtly dims when playing from Dummy; crisp prompt badge when playing own hand)
            ownHandSection(
                width: width,
                profile: profile,
                isHighlighted: isPlayingFromOwnHand,
                isSubtlyDimmed: isPlayingFromDummy,
                playableIDs: isPlayingFromOwnHand ? playableSet : [],
                dimNonPlayable: isPlayingFromOwnHand,
                showHCP: false,
                turnBadge: ownHandPlayTurnBadge()
            )
            .padding(.bottom, profile.isLandscape ? 10 : 16)
        }
    }

    /// Single concise Dummy play badge placed right on Dummy's rail (zero duplicate floating banners).
    private func dummyPlayCueText(dummyCards: [WireCard], playableIDs: Set<UInt32>) -> String {
        if let led = state.currentTrick.first?.card.suit {
            let mustFollow = dummyCards.contains { playableIDs.contains($0.id) && $0.suit == led }
            return mustFollow ? "Play \(led.symbol) from Dummy" : "Play Any from Dummy"
        }
        return "Lead from Dummy"
    }

    /// Single terse status badge paired beside South's `SelfSeatAnchorRow` (omitted during Dummy play
    /// so Dummy's rail badge is the ONE unambiguous focus).
    private func ownHandPlayTurnBadge() -> (text: String, isActionable: Bool)? {
        if isPlayingFromDummy {
            return nil
        }
        if isPlayingFromOwnHand {
            if let led = state.currentTrick.first?.card.suit {
                let playableSet = Set(state.legal.playableCardIDs)
                let mustFollow = state.yourHand.contains { playableSet.contains($0.id) && $0.suit == led }
                return (mustFollow ? "Follow \(led.symbol)" : "Play Any Card", true)
            }
            return ("Your Lead", true)
        }
        if state.contract?.dummy == seatID {
            let dec = state.contract?.declarer ?? "Declarer"
            return ("Dummy · \(dec) plays", false)
        }
        let controller = state.controllingSeat ?? state.turnHandSeat ?? "table"
        return ("Waiting for \(controller)", false)
    }

    private func exposedDummyTray(
        dummyCards: [WireCard],
        width: CGFloat,
        profile: TableLayoutProfile,
        playableIDs: Set<UInt32>
    ) -> some View {
        let dummySeat = state.contract?.dummy ?? seatName(forCompass: topCompass)
        let dummyCompass = compassForSeat(dummySeat).map(compassTitle) ?? compassTitle(topCompass)
        let activeGlow = isPlayingFromDummy
        let orderedSuits = bridgeSuitOrder(trump: state.contract?.strain.trumpSuit)
        let grouped: [(WireSuit, [WireCard])] = orderedSuits.map { suit in
            let cards = dummyCards
                .filter { $0.suit == suit }
                .sorted { ($0.rank?.numericRank ?? 0) > ($1.rank?.numericRank ?? 0) }
            return (suit, cards)
        }

        let maxTrayWidth: CGFloat = profile.isLandscape ? min(width - 32, 980) : (profile.isWide ? min(width - 28, 800) : width - 16)
        let podWidthEstimate: CGFloat = profile.isCompact ? 62 : 82
        let suitsAreaWidth = max(180, maxTrayWidth - podWidthEstimate - (profile.isWide ? 44 : 28))
        let colsCount = profile.isWide ? 4 : 2
        let colSpacing: CGFloat = profile.isLandscape ? 10 : (profile.isWide ? 8 : 6)
        let clusterWidth = (suitsAreaWidth - CGFloat(colsCount - 1) * colSpacing) / CGFloat(colsCount)
        let cols = Array(repeating: GridItem(.flexible(), spacing: colSpacing), count: colsCount)

        let dummyTitle = (dummySeat.lowercased() == dummyCompass.lowercased())
            ? "\(dummyCompass) · Dummy"
            : "\(dummySeat) (\(dummyCompass)) · Dummy"

        return HStack(alignment: .center, spacing: profile.isWide ? 14 : 8) {
            // North's small video TableSeatPod anchored neatly at the left end of Dummy's rail
            bridgeSeatPod(
                compass: topCompass,
                calloutPlacement: .below,
                compact: profile.isCompact,
                horizontalCompact: profile.isCompact,
                showCallout: false
            )

            VStack(spacing: profile.isWide ? 6 : 5) {
                HStack(spacing: 6) {
                    Text(dummyTitle)
                        .font(.system(size: profile.isWide ? 12.5 : 11, weight: .bold))
                        .foregroundStyle(activeGlow ? HousePalette.brass : HousePalette.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)

                    Spacer(minLength: 4)

                    if activeGlow {
                        // Borderless directional brass cue right above glowing Dummy cards (never reads like a button)
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.down")
                                .font(.system(size: profile.isWide ? 11 : 10, weight: .bold))
                            Text(dummyPlayCueText(dummyCards: dummyCards, playableIDs: playableIDs))
                                .font(.system(size: profile.isWide ? 13 : 12, weight: .bold))
                        }
                        .foregroundStyle(HousePalette.brass)
                        .lineLimit(1)
                        .fixedSize()
                    }
                }

                LazyVGrid(columns: cols, spacing: profile.isWide ? 8 : 5) {
                    ForEach(grouped, id: \.0) { suit, cards in
                        dummySuitCluster(
                            suit: suit,
                            cards: cards,
                            maxWidth: clusterWidth,
                            profile: profile,
                            playableIDs: playableIDs,
                            dimNonPlayable: activeGlow
                        )
                    }
                }
            }
        }
        .padding(.horizontal, profile.isWide ? 14 : 9)
        .padding(.vertical, profile.isWide ? 10 : 7)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(activeGlow ? HousePalette.raised.opacity(0.56) : HousePalette.well.opacity(0.76))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(activeGlow ? HousePalette.brass : HousePalette.hairlineStrong, lineWidth: activeGlow ? 1.8 : 1)
        )
        .shadow(color: activeGlow ? HousePalette.brass.opacity(0.26) : .clear, radius: 10, x: 0, y: 2)
        .padding(.horizontal, profile.isLandscape ? 16 : (profile.isWide ? 14 : 8))
        .frame(maxWidth: profile.isLandscape ? 1000 : (profile.isWide ? 820 : .infinity))
    }

    private func dummySuitCluster(
        suit: WireSuit,
        cards: [WireCard],
        maxWidth: CGFloat,
        profile: TableLayoutProfile,
        playableIDs: Set<UInt32>,
        dimNonPlayable: Bool
    ) -> some View {
        // Larger `.crest` cards on iPhone Dummy so tapping Dummy suits is genuinely comfortable
        let cardSize: PlayingCardView.CardSize = .crest
        let cardW = cardSize.baseWidth
        let suitHeaderW: CGFloat = profile.isWide ? 18 : 16
        let usable = max(cardW, maxWidth - suitHeaderW - 10)
        let spacing: CGFloat = {
            guard cards.count > 1 else { return 0 }
            let naturalGap: CGFloat = profile.isLandscape ? -4 : (profile.isWide ? -10 : -14)
            let naturalWidth = CGFloat(cards.count) * cardW + CGFloat(cards.count - 1) * naturalGap
            if naturalWidth <= usable {
                return naturalGap
            }
            let step = max(17, (usable - cardW) / CGFloat(cards.count - 1))
            return step - cardW
        }()

        return HStack(spacing: 4) {
            Image(systemName: suit.playingSuit.sfSymbolName)
                .font(.system(size: profile.isWide ? 11.5 : 10, weight: .bold))
                .foregroundStyle(HousePalette.suitColor(for: suit.playingSuit, highContrast: prefs.highContrast))
                .frame(width: suitHeaderW, height: suitHeaderW)
                .background(HousePalette.cardIvory.opacity(cards.isEmpty ? 0.25 : 0.95), in: Circle())

            if cards.isEmpty {
                Text("Void")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(HousePalette.textMuted.opacity(0.55))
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
                            isWinnerHighlighted: isPlayable,
                            action: isPlayable ? {
                                HouseHaptics.medium()
                                onAction(["action": "play_card", "card_id": .from(card.id)])
                            } : nil
                        )
                        // PlayingCardView lifts playable cards -5pt; add -2pt for crisp -7pt Dummy lift
                        .offset(y: isPlayable ? -2 : 0)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, profile.isWide ? 10 : 8)
        .padding(.bottom, profile.isWide ? 10 : 8)
        .frame(maxWidth: .infinity, minHeight: profile.isWide ? 86 : 62, alignment: .leading)
        .background(HousePalette.well.opacity(0.52), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(HousePalette.hairline, lineWidth: 0.75)
        )
    }

    private func trickCompassArena(profile: TableLayoutProfile) -> some View {
        let winnerID = winningTrickPlayID
        let cardSize: PlayingCardView.CardSize = profile.isCompact ? .crest : .table
        let sideWidth: CGFloat = profile.isLandscape ? 92 : (profile.isWide ? 82 : 60)

        return HStack(alignment: .center, spacing: profile.isLandscape ? 16 : (profile.isWide ? 10 : 6)) {
            bridgeSeatPod(
                compass: leftCompass,
                calloutPlacement: .below,
                compact: profile.isCompact,
                horizontalCompact: profile.isCompact
            )
            .frame(minWidth: sideWidth)

            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                let cardW = estimatedCardWidth(for: cardSize)
                let cardH = cardW * 1.40
                let dx = min(max(cardW * 0.88, w * 0.24), max(cardW * 0.88, (w - cardW) * 0.5 - 24))
                let dy = min(max(cardH * 0.44, h * 0.22), max(cardH * 0.44, (h - cardH) * 0.5 - 20))

                ZStack {
                    TableFeltRim(cornerRadius: profile.isLandscape ? 44 : (profile.isWide ? 36 : 26))

                    // Subtle compass markers tucked just inside the stitched brass rail
                    compassGuideLabel(compassShort(topCompass), offset: CGSize(width: 0, height: -(h * 0.5 - 18)))
                    compassGuideLabel(compassShort(bottomCompass), offset: CGSize(width: 0, height: (h * 0.5 - 18)))
                    compassGuideLabel(compassShort(leftCompass), offset: CGSize(width: -(w * 0.5 - 18), height: 0))
                    compassGuideLabel(compassShort(rightCompass), offset: CGSize(width: (w * 0.5 - 18), height: 0))

                    if state.currentTrick.isEmpty {
                        VStack(spacing: 4) {
                            Text("Trick \(max(1, min(state.trickNumber, 13))) of 13")
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(HousePalette.textSecondary)
                            Text("Tricks NS \(state.tricksWon.ns) · EW \(state.tricksWon.ew)")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(HousePalette.brass.opacity(0.90))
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
                .frame(width: w, height: h)
            }
            .frame(maxWidth: profile.isLandscape ? 760 : .infinity, minHeight: profile.isCompact ? 170 : 210)

            bridgeSeatPod(
                compass: rightCompass,
                calloutPlacement: .below,
                compact: profile.isCompact,
                horizontalCompact: profile.isCompact
            )
            .frame(minWidth: sideWidth)
        }
        .padding(.horizontal, profile.isLandscape ? 16 : (profile.isWide ? 14 : 6))
        .frame(maxWidth: profile.isLandscape ? 1000 : (profile.isWide ? 820 : .infinity))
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

    // MARK: - Your 13-Card South Hand

    private func ownHandSection(
        width: CGFloat,
        profile: TableLayoutProfile,
        isHighlighted: Bool,
        isSubtlyDimmed: Bool,
        playableIDs: Set<UInt32>,
        dimNonPlayable: Bool,
        showHCP: Bool,
        turnBadge: (text: String, isActionable: Bool)?
    ) -> some View {
        let cards = sortedYourHand
        let usableWidth: CGFloat = {
            if profile.isLandscape { return min(width - 56, 960) }
            if profile.isWide { return min(width - 48, 760) }
            return width - 24
        }()

        let roleTag: SeatCallout? = {
            if state.contract?.declarer == seatID { return .cue("Declarer") }
            if state.contract?.dummy == seatID { return .subtle("Dummy") }
            return nil
        }()

        let anchorTrailing: String? = {
            if showHCP {
                return profile.isWide ? "\(handHCP) High-Card Pts" : "\(handHCP) HCP"
            }
            return nil
        }()

        return VStack(spacing: 4) {
            HStack(spacing: 8) {
                SelfSeatAnchorRow(
                    label: "You (\(compassTitle(bottomCompass)))",
                    isDealer: state.dealer == seatID,
                    roleTag: roleTag,
                    trailingText: anchorTrailing,
                    compact: profile.isCompact,
                    showSelfPreview: !presence.isSolo
                )

                if let turnBadge {
                    Text(turnBadge.text)
                        .font(.system(size: profile.isCompact ? 11.5 : 13, weight: turnBadge.isActionable ? .bold : .medium))
                        .foregroundStyle(turnBadge.isActionable ? HousePalette.brass : HousePalette.textSecondary)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .padding(.horizontal, profile.isWide ? 10 : 6)

            Group {
                if profile.isCompact && cards.count > 7 {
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
                    let cardSize: PlayingCardView.CardSize = (profile.isWide || cards.count <= 6) ? .hand : .table
                    handCardRow(
                        cards: cards,
                        availableWidth: usableWidth,
                        cardSize: cardSize,
                        playableIDs: playableIDs,
                        dimNonPlayable: dimNonPlayable
                    )
                }
            }
            .padding(.top, 12)
            .padding(.bottom, 6)
            .compositingGroup()
            .opacity(isSubtlyDimmed ? 0.64 : 1.0)
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 4)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(isHighlighted ? HousePalette.raised.opacity(0.26) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isHighlighted ? HousePalette.brass.opacity(0.85) : Color.clear, lineWidth: isHighlighted ? 1.8 : 0)
        )
        .shadow(color: isHighlighted ? HousePalette.brass.opacity(0.20) : .clear, radius: 10, x: 0, y: 2)
        .padding(.horizontal, profile.isLandscape ? 20 : (profile.isWide ? 16 : 8))
        .frame(maxWidth: profile.isLandscape ? 1000 : (profile.isWide ? 820 : .infinity))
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
                .offset(y: isPlayable ? -5 : 0)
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

    private func handSummaryContent(profile: TableLayoutProfile) -> some View {
        VStack(spacing: profile.isLandscape ? 8 : 10) {
            if profile.isWide {
                bridgeSeatPod(
                    compass: topCompass,
                    calloutPlacement: .below,
                    compact: false,
                    showCallout: false
                )

                HStack(alignment: .center, spacing: profile.isLandscape ? 16 : 10) {
                    bridgeSeatPod(
                        compass: leftCompass,
                        calloutPlacement: .below,
                        compact: false,
                        showCallout: false
                    )
                    .frame(minWidth: 86)

                    handSummaryCardScroll(profile: profile)
                        .frame(maxWidth: 580)
                        .frame(maxWidth: .infinity)

                    bridgeSeatPod(
                        compass: rightCompass,
                        calloutPlacement: .below,
                        compact: false,
                        showCallout: false
                    )
                    .frame(minWidth: 86)
                }
                .frame(maxHeight: .infinity)
            } else {
                HStack(alignment: .top, spacing: 0) {
                    bridgeSeatPod(compass: leftCompass, calloutPlacement: .below, compact: true, horizontalCompact: true, showCallout: false)
                    Spacer(minLength: 6)
                    bridgeSeatPod(compass: topCompass, calloutPlacement: .below, compact: true, horizontalCompact: true, showCallout: false)
                    Spacer(minLength: 6)
                    bridgeSeatPod(compass: rightCompass, calloutPlacement: .below, compact: true, horizontalCompact: true, showCallout: false)
                }
                .padding(.horizontal, 14)

                handSummaryCardScroll(profile: profile)
                    .frame(maxHeight: .infinity)
            }

            if !presence.isSolo {
                SelfSeatAnchorRow(
                    label: "You (\(compassTitle(bottomCompass)))",
                    isDealer: state.dealer == seatID,
                    compact: profile.isCompact,
                    showSelfPreview: true
                )
                .padding(.horizontal, profile.isWide ? 24 : 14)
                .padding(.bottom, profile.isLandscape ? 8 : 12)
            }
        }
        .padding(.horizontal, profile.isLandscape ? 16 : (profile.isWide ? 14 : 0))
        .frame(maxWidth: profile.isLandscape ? 1000 : (profile.isWide ? 820 : .infinity))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func handSummaryCardScroll(profile: TableLayoutProfile) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                if let breakdown = state.lastBreakdown {
                    FeltWell(cornerRadius: 18, padding: profile.isWide ? 20 : 16) {
                        VStack(alignment: .leading, spacing: 14) {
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
            .padding(.horizontal, profile.isWide ? 4 : 14)
            .padding(.bottom, 16)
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
