import SwiftUI
import FCHMobileCore

/// Native SwiftUI 5-handed (or 4/6-handed) Pitch table driven directly by the authoritative Rust engine.
/// Handles every phase (`cut`, `auction`, `choose_trump_and_partner`, `exchange`, `play`, `hand_summary`)
/// with unambiguous turn cues, `TRUMP` pills on Jokers and Off-Jack/Off-Three, and responsive iPhone/iPad ergonomics.
struct PitchGameView: View {
    let snapshot: SeatViewSnapshot
    let state: PitchSeatState
    let seatID: String
    let isSolo: Bool
    let prefs: PersonalPrefs
    let onAction: (JSONValue) -> Void

    @State private var selectedTrump: WireSuit = .hearts
    @State private var selectedPartnerRank: String = "ace"
    @State private var selectedDiscardIDs: Set<UInt32> = []
    @State private var showScorecardSheet: Bool = false

    private struct PartnerOption: Identifiable, Hashable {
        let rankKey: String
        let title: String
        var id: String { rankKey }
    }

    private var pointsMode: String { state.rules.pointsMode }

    private var maxHandPoints: Int {
        switch pointsMode {
        case "thirteen": return 13
        case "ten": return 10
        case "three": return state.rules.awardGamePoint ? 4 : 3
        default: return 13
        }
    }

    private var myScore: Int {
        snapshot.scores[seatID] ?? 0
    }

    private var opponentSeats: [String] {
        guard !state.seats.isEmpty else { return [] }
        if let idx = state.seats.firstIndex(of: seatID) {
            var ordered: [String] = []
            for offset in 1..<state.seats.count {
                ordered.append(state.seats[(idx + offset) % state.seats.count])
            }
            return ordered
        }
        return state.seats.filter { $0 != seatID }
    }

    private var orderedHand: [WireCard] {
        Self.orderHand(state.yourHand, trump: state.trump, prefs: prefs)
    }

    private var winningTrickPlayID: String? {
        guard let first = state.currentTrick.first, let trump = state.trump else { return nil }
        let ledSuit = Self.effectiveSuit(first.card, trump: trump, mode: pointsMode)
        var best = first
        for play in state.currentTrick.dropFirst() {
            if Self.beats(candidate: play.card, over: best.card, ledSuit: ledSuit, trump: trump, mode: pointsMode) {
                best = play
            }
        }
        return best.id
    }

    private var currentLedSuit: WireSuit? {
        guard let first = state.currentTrick.first, let trump = state.trump else { return nil }
        return Self.effectiveSuit(first.card, trump: trump, mode: pointsMode)
    }

    var body: some View {
        GeometryReader { geo in
            let isWide = geo.size.width >= 600

            VStack(spacing: isWide ? 10 : 6) {
                topInfoStrip(isWide: isWide)

                if let pendingRewind = state.pendingRewind {
                    rewindBanner(pendingRewind)
                }

                if snapshot.phase == "hand_summary" || snapshot.finished {
                    handSummaryContent(isWide: isWide)
                } else {
                    opponentsArc(width: geo.size.width, isWide: isWide)

                    switch snapshot.phase {
                    case "cut":
                        cutPhaseContent(width: geo.size.width, isWide: isWide)
                    case "auction":
                        auctionPhaseContent(width: geo.size.width, isWide: isWide)
                    case "choose_trump_and_partner":
                        chooseTrumpPhaseContent(width: geo.size.width, isWide: isWide)
                    case "exchange":
                        exchangePhaseContent(width: geo.size.width, isWide: isWide)
                    case "play":
                        playPhaseContent(width: geo.size.width, isWide: isWide)
                    default:
                        fallbackPhaseContent(width: geo.size.width, isWide: isWide)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .onChange(of: snapshot.phase) { _, newPhase in
            selectedDiscardIDs.removeAll()
            if newPhase == "choose_trump_and_partner" {
                syncDefaultTrumpAndPartner()
            }
        }
        .onChange(of: state.handNumber) { _, _ in
            selectedDiscardIDs.removeAll()
        }
        .onChange(of: selectedTrump) { _, _ in
            if snapshot.phase == "choose_trump_and_partner" && state.legal.callPartnerRequired {
                syncDefaultPartnerForSelectedTrump()
            }
        }
        .onAppear {
            if snapshot.phase == "choose_trump_and_partner" {
                syncDefaultTrumpAndPartner()
            }
        }
        .sheet(isPresented: $showScorecardSheet) {
            scorecardSheet
                .preferredColorScheme(.dark)
                .tint(HousePalette.brass)
        }
    }

    // MARK: - Top Compact Info Strip

    private func topInfoStrip(isWide: Bool) -> some View {
        HStack(spacing: isWide ? 10 : 6) {
            if let trump = state.trump {
                HStack(spacing: 4) {
                    suitGlyphBadge(trump, size: isWide ? 13 : 11)
                    Text(isWide ? "\(trump.playingSuit.spokenName.capitalized) Trump" : trump.playingSuit.spokenName.capitalized)
                        .font(.system(size: isWide ? 13 : 12, weight: .bold))
                        .foregroundStyle(HousePalette.textPrimary)
                        .lineLimit(1)
                }
                .padding(.horizontal, isWide ? 10 : 8)
                .padding(.vertical, 5)
                .background(HousePalette.well.opacity(0.84), in: Capsule())
                .overlay(Capsule().strokeBorder(HousePalette.brass.opacity(0.45), lineWidth: 1))
            } else {
                Text("Hand \(state.handNumber)")
                    .font(.system(size: isWide ? 13 : 12, weight: .bold))
                    .foregroundStyle(HousePalette.textPrimary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(HousePalette.well.opacity(0.78), in: Capsule())
                    .overlay(Capsule().strokeBorder(HousePalette.hairline, lineWidth: 1))
            }

            if let bidder = state.auction.highBidder {
                let bidValue = state.auction.highBidMoon ? "Moon" : "\(state.auction.highBid ?? 0) pts"
                let label = bidder == seatID
                    ? "Your Bid: \(bidValue)"
                    : (isWide ? "\(bidder) bid \(bidValue)" : "\(bidder) bid \(bidValue)")
                Text(label)
                    .font(.system(size: isWide ? 13 : 11.5, weight: .semibold))
                    .foregroundStyle(HousePalette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, isWide ? 10 : 8)
                    .padding(.vertical, 5)
                    .background(HousePalette.well.opacity(0.72), in: Capsule())
                    .overlay(Capsule().strokeBorder(HousePalette.hairline, lineWidth: 1))
            } else {
                Text("\(maxHandPoints)-pt Hand")
                    .font(.system(size: isWide ? 13 : 11.5, weight: .semibold))
                    .foregroundStyle(HousePalette.textSecondary)
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(HousePalette.well.opacity(0.72), in: Capsule())
                    .overlay(Capsule().strokeBorder(HousePalette.hairline, lineWidth: 1))
            }

            Spacer(minLength: 2)

            if snapshot.phase == "play" {
                Text("Trick \(max(1, min(state.trickNumber, state.rules.keepCards)))/\(state.rules.keepCards)")
                    .font(.system(size: isWide ? 12.5 : 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(HousePalette.textSecondary)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, isWide ? 9 : 7)
                    .padding(.vertical, 5)
                    .background(HousePalette.well.opacity(0.72), in: Capsule())
                    .overlay(Capsule().strokeBorder(HousePalette.hairline, lineWidth: 1))
            }

            Button {
                HouseHaptics.light()
                showScorecardSheet = true
            } label: {
                HStack(spacing: 4) {
                    Text("Score: \(myScore)")
                        .font(.system(size: isWide ? 13 : 12, weight: .bold).monospacedDigit())
                        .foregroundStyle(HousePalette.brass)
                        .lineLimit(1)
                        .fixedSize()
                    Image(systemName: "list.number")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(HousePalette.brass.opacity(0.85))
                }
                .padding(.horizontal, isWide ? 10 : 8)
                .padding(.vertical, 5)
                .background(HousePalette.well.opacity(0.86), in: Capsule())
                .overlay(Capsule().strokeBorder(HousePalette.brass.opacity(0.50), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Score \(myScore). Tap to view all players' scores.")
        }
        .padding(.horizontal, isWide ? 20 : 12)
        .frame(maxWidth: isWide ? 780 : .infinity)
    }

    // MARK: - Pending Rewind Banner

    private func rewindBanner(_ proposal: PitchRewindProposalWire) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.uturn.backward.circle.fill")
                .foregroundStyle(HousePalette.brass)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(proposal.proposer) proposed a rewind")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HousePalette.textPrimary)
                if let reason = proposal.reason, !reason.isEmpty {
                    Text(reason)
                        .font(.caption2)
                        .foregroundStyle(HousePalette.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if state.legal.canApproveRewind {
                Button("Approve") {
                    HouseHaptics.medium()
                    onAction(["action": "approve_rewind"])
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(HousePalette.brassInk)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(HousePalette.brass, in: Capsule())
                .buttonStyle(.plain)
            }
            if state.legal.canRejectRewind {
                Button("Decline") {
                    HouseHaptics.light()
                    onAction(["action": "reject_rewind"])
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
        .background(HousePalette.well.opacity(0.92), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(HousePalette.brass.opacity(0.55), lineWidth: 1))
        .padding(.horizontal, 12)
    }

    // MARK: - Opponents Arc

    private func opponentsArc(width: CGFloat, isWide: Bool) -> some View {
        let opponents = opponentSeats
        return HStack(spacing: isWide ? 14 : 6) {
            ForEach(Array(opponents.enumerated()), id: \.element) { idx, seat in
                let isOuter = opponents.count >= 3 && (idx == 0 || idx == opponents.count - 1)
                opponentChip(seat: seat, isWide: isWide)
                    .offset(y: isOuter ? (isWide ? 8 : 5) : 0)
            }
        }
        .padding(.horizontal, isWide ? 24 : 10)
        .padding(.bottom, opponents.count >= 3 ? 6 : 0)
        .frame(maxWidth: isWide ? 760 : .infinity)
    }

    private func opponentChip(seat: String, isWide: Bool) -> some View {
        let isActive = snapshot.activeSeats.contains(seat)
        let isBidder = state.auction.highBidder == seat
        let isRevealedPartner = state.partnerRevealed && state.partnerSeat == seat
        let isDealer = state.dealer == seat
        let subtitle = opponentSubtitle(for: seat)

        return VStack(spacing: 3) {
            HStack(spacing: 3) {
                if isActive {
                    Circle()
                        .fill(HousePalette.brass)
                        .frame(width: 6, height: 6)
                }
                Text(seat)
                    .font(.system(size: isWide ? 13 : 11.5, weight: .bold))
                    .foregroundStyle(isActive ? HousePalette.brass : HousePalette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if isSolo {
                    Image(systemName: "cpu")
                        .font(.system(size: isWide ? 10 : 9, weight: .semibold))
                        .foregroundStyle(HousePalette.textMuted)
                        .accessibilityLabel("Computer player")
                }
            }

            Text(subtitle)
                .font(.system(size: isWide ? 11 : 10, weight: .medium))
                .foregroundStyle(HousePalette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            HStack(spacing: 3) {
                if isBidder {
                    roleBadge("Bidder", fill: HousePalette.brass, ink: HousePalette.brassInk)
                }
                if isRevealedPartner {
                    let partnerLabel: String = {
                        if state.auction.highBidder == seatID {
                            return "Your Partner"
                        }
                        if let b = state.auction.highBidder {
                            return "\(b)’s Partner"
                        }
                        return "Bidder’s Partner"
                    }()
                    roleBadge(partnerLabel, fill: HousePalette.liveEmerald.opacity(0.92), ink: HousePalette.brassInk)
                }
                if isDealer && !isBidder && !isRevealedPartner {
                    roleBadge("Dealer", fill: HousePalette.raised, ink: HousePalette.textSecondary)
                }
            }
            .frame(minHeight: 15)
        }
        .padding(.horizontal, isWide ? 12 : 6)
        .padding(.vertical, isWide ? 8 : 6)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isActive ? HousePalette.raised.opacity(0.75) : HousePalette.well.opacity(0.76))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isActive ? HousePalette.brass : (isRevealedPartner ? HousePalette.liveEmerald.opacity(0.60) : HousePalette.hairline),
                    lineWidth: isActive ? 1.5 : 1
                )
        )
    }

    private func opponentSubtitle(for seat: String) -> String {
        switch snapshot.phase {
        case "cut":
            if seat == state.cutter { return "Cutting..." }
            if seat == state.dealer { return "Dealing" }
            return "Ready"
        case "auction":
            if let lastBid = state.auction.history.last(where: { $0.seat == seat }) {
                switch lastBid.bid {
                case .pass: return "Passed"
                case .bid(let n): return "Bid \(n)"
                case .moon: return "Moon!"
                }
            }
            return state.auction.turn == seat ? "Bidding..." : "Waiting"
        case "choose_trump_and_partner":
            return seat == state.auction.highBidder ? "Picking trump" : "Waiting"
        case "exchange":
            return (state.exchangeDone[seat] == true) ? "Ready" : "Discarding"
        case "play":
            let cards = state.handCounts[seat] ?? 0
            let tricks = state.tricksWon[seat] ?? 0
            if tricks > 0 {
                return "\(cards) cards · \(tricks) \(tricks == 1 ? "trick" : "tricks")"
            }
            return "\(cards) \(cards == 1 ? "card" : "cards")"
        default:
            return "\(snapshot.scores[seat] ?? 0) pts"
        }
    }

    private func roleBadge(_ text: String, fill: Color, ink: Color) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(ink)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(fill, in: Capsule())
    }

    // MARK: - Phase 1: Cut the Deck

    private func cutPhaseContent(width: CGFloat, isWide: Bool) -> some View {
        VStack(spacing: 18) {
            Spacer(minLength: 10)

            FeltWell(cornerRadius: 20, padding: isWide ? 28 : 20) {
                VStack(spacing: 18) {
                    // Tactile stacked guilloché deck
                    ZStack {
                        PlayingCardBackView(style: .pine, width: isWide ? 76 : 64)
                            .rotationEffect(.degrees(-8))
                            .offset(x: -16, y: 4)
                        PlayingCardBackView(style: .midnight, width: isWide ? 76 : 64)
                            .rotationEffect(.degrees(7))
                            .offset(x: 16, y: 4)
                        PlayingCardBackView(style: .burgundy, width: isWide ? 80 : 68)
                            .offset(y: -4)
                    }
                    .frame(height: isWide ? 124 : 108)

                    VStack(spacing: 6) {
                        Text(state.legal.canCut || state.legal.canDecline
                             ? "Your turn to cut the deck"
                             : "Waiting for \(state.cutter) to cut")
                            .font(.system(size: isWide ? 24 : 20, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)
                            .multilineTextAlignment(.center)

                        Text("\(state.dealer) is dealing Hand \(state.handNumber). Cut the deck or tap to keep the shuffle.")
                            .font(.subheadline)
                            .foregroundStyle(HousePalette.textSecondary)
                            .multilineTextAlignment(.center)
                    }

                    if state.legal.canCut || state.legal.canDecline {
                        VStack(spacing: 10) {
                            if state.legal.canCut {
                                Button {
                                    HouseHaptics.medium()
                                    onAction(["action": "cut", "top_half_toward_dealer": true])
                                } label: {
                                    Label("Cut the Deck", systemImage: "scissors")
                                }
                                .buttonStyle(BrassPrimaryButtonStyle())
                            }

                            if state.legal.canDecline {
                                Button {
                                    HouseHaptics.light()
                                    onAction(["action": "decline"])
                                } label: {
                                    Text("Tap Deck (No Cut)")
                                        .font(.system(.subheadline, design: .default, weight: .semibold))
                                        .frame(maxWidth: .infinity)
                                        .frame(minHeight: 46)
                                }
                                .buttonStyle(FeltRaisedButtonStyle())
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, isWide ? 40 : 16)
            .frame(maxWidth: 480)

            Spacer(minLength: 10)
        }
    }

    // MARK: - Phase 2: Auction

    private func auctionPhaseContent(width: CGFloat, isWide: Bool) -> some View {
        let canAct = state.legal.canPass || state.legal.canBid || state.legal.canMoon
        return VStack(spacing: isWide ? 14 : 8) {
            Spacer(minLength: 2)

            FeltWell(cornerRadius: 18, padding: isWide ? 18 : 13) {
                VStack(spacing: 10) {
                    VStack(spacing: 3) {
                        Text(auctionHeadline)
                            .font(.system(size: isWide ? 20 : 17, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)
                            .multilineTextAlignment(.center)

                        Text("Bid how many of the \(maxHandPoints) points you can win.")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(HousePalette.textSecondary)
                            .multilineTextAlignment(.center)
                    }

                    if canAct {
                        auctionControls(isWide: isWide)
                    } else {
                        HStack(spacing: 6) {
                            Image(systemName: "clock")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(HousePalette.brass)
                            Text("Waiting for \(state.auction.turn ?? "next player") to bid...")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(HousePalette.textSecondary)
                        }
                        .padding(.vertical, 6)
                    }
                }
            }
            .padding(.horizontal, isWide ? 24 : 12)
            .frame(maxWidth: isWide ? 620 : .infinity)

            Spacer(minLength: 2)

            playerStatusRow(isWide: isWide)

            handDisplay(
                cards: orderedHand,
                width: width,
                isWide: isWide,
                interactiveIDs: [],
                selectedIDs: [],
                dimNonInteractive: false,
                onTapCard: nil
            )
            .padding(.bottom, isWide ? 20 : 18)
        }
    }

    private var auctionHeadline: String {
        if let bidder = state.auction.highBidder {
            let speaker = bidder == seatID ? "You" : bidder
            if state.auction.highBidMoon {
                return "\(speaker) bid Moon"
            }
            if let bid = state.auction.highBid {
                return "\(speaker) bid \(bid)"
            }
        }
        return "Open auction · \(maxHandPoints) pts per hand"
    }

    private func auctionControls(isWide: Bool) -> some View {
        let bidRange: [Int] = {
            if let lo = state.legal.minBid, let hi = state.legal.maxBid, lo <= hi {
                return Array(lo...hi)
            }
            return []
        }()

        return VStack(spacing: 8) {
            if !bidRange.isEmpty {
                let cols = Array(
                    repeating: GridItem(.flexible(), spacing: 6),
                    count: isWide ? min(bidRange.count, 9) : min(bidRange.count, 5)
                )
                LazyVGrid(columns: cols, spacing: 6) {
                    ForEach(bidRange, id: \.self) { amount in
                        Button {
                            HouseHaptics.medium()
                            onAction(["action": "bid", "amount": .from(amount)])
                        } label: {
                            Text("\(amount)")
                                .font(.system(size: 16, weight: .bold).monospacedDigit())
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 40)
                        }
                        .buttonStyle(FeltRaisedButtonStyle())
                    }
                }
            }

            HStack(spacing: 8) {
                if state.legal.canPass {
                    Button {
                        HouseHaptics.light()
                        onAction(["action": "pass"])
                    } label: {
                        Text("Pass")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 42)
                    }
                    .buttonStyle(FeltRaisedButtonStyle())
                }

                if state.legal.canMoon {
                    Button {
                        HouseHaptics.medium()
                        onAction(["action": "moon"])
                    } label: {
                        Label("Shoot the Moon", systemImage: "moon.stars")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(HousePalette.brass)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 42)
                    }
                    .buttonStyle(FeltRaisedButtonStyle())
                }
            }

            if !state.legal.canPass && state.legal.canBid {
                Text("Dealer is stuck and must open the bid.")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(HousePalette.brass)
            }
        }
    }

    // MARK: - Phase 3: Choose Trump & Partner

    private var partnerOptions: [PartnerOption] {
        var opts: [PartnerOption] = [
            PartnerOption(rankKey: "ace", title: "Ace"),
            PartnerOption(rankKey: "king", title: "King"),
            PartnerOption(rankKey: "queen", title: "Queen"),
            PartnerOption(rankKey: "jack", title: "Jack"),
        ]
        if pointsMode != "three" {
            opts.append(PartnerOption(rankKey: "off_jack", title: "Off-Jack"))
            opts.append(PartnerOption(rankKey: "high_joker", title: "High Joker"))
            opts.append(PartnerOption(rankKey: "low_joker", title: "Low Joker"))
        }
        opts.append(PartnerOption(rankKey: "ten", title: "Ten"))
        opts.append(PartnerOption(rankKey: "three", title: "Three"))
        if pointsMode == "thirteen" {
            opts.append(PartnerOption(rankKey: "off_three", title: "Off-Three"))
        }
        opts.append(PartnerOption(rankKey: "two", title: "Two"))
        opts.append(PartnerOption(rankKey: "alone", title: "Go Alone"))
        return opts
    }

    private func chooseTrumpPhaseContent(width: CGFloat, isWide: Bool) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: isWide ? 14 : 10) {
                if state.legal.canChooseTrump {
                    FeltWell(cornerRadius: 18, padding: isWide ? 18 : 14) {
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                let bidStr = state.auction.highBidMoon ? "Moon" : "\(state.auction.highBid ?? 0)"
                                Text("You won the bid (\(bidStr)) · Name Trump")
                                    .font(.system(size: isWide ? 20 : 17, weight: .bold, design: .serif))
                                    .foregroundStyle(HousePalette.textPrimary)
                                Text("Pick your trump suit\(state.legal.callPartnerRequired ? " and call a secret partner card" : "").")
                                    .font(.caption)
                                    .foregroundStyle(HousePalette.textSecondary)
                            }

                            let suitCols = Array(repeating: GridItem(.flexible(), spacing: 8), count: isWide ? 4 : 2)
                            LazyVGrid(columns: suitCols, spacing: 8) {
                                ForEach(WireSuit.allCases, id: \.self) { suit in
                                    let selected = selectedTrump == suit
                                    Button {
                                        HouseHaptics.selection()
                                        selectedTrump = suit
                                    } label: {
                                        HStack(spacing: 8) {
                                            suitGlyphBadge(suit, size: 15)
                                            Text(suit.playingSuit.spokenName.capitalized)
                                                .font(.subheadline.weight(.bold))
                                                .foregroundStyle(selected ? HousePalette.brassInk : HousePalette.textPrimary)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .frame(minHeight: 44)
                                        .background(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(selected ? HousePalette.brass : HousePalette.raised)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .strokeBorder(selected ? Color.white.opacity(0.35) : HousePalette.hairlineStrong, lineWidth: selected ? 1.5 : 1)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            if state.legal.callPartnerRequired {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Call the card held by your secret partner")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(HousePalette.brass)

                                    let partnerCols = Array(repeating: GridItem(.flexible(), spacing: 6), count: isWide ? 4 : 3)
                                    LazyVGrid(columns: partnerCols, spacing: 6) {
                                        ForEach(partnerOptions) { option in
                                            let isPicked = selectedPartnerRank == option.rankKey
                                            let inMyHand = playerHoldsPartnerCall(option.rankKey, trump: selectedTrump)
                                            Button {
                                                HouseHaptics.selection()
                                                selectedPartnerRank = option.rankKey
                                            } label: {
                                                VStack(spacing: 1) {
                                                    Text(option.title)
                                                        .font(.caption.weight(.bold))
                                                        .foregroundStyle(isPicked ? HousePalette.brassInk : (inMyHand ? HousePalette.textMuted : HousePalette.textPrimary))
                                                        .lineLimit(1)
                                                        .minimumScaleFactor(0.8)
                                                    if inMyHand {
                                                        Text("In hand")
                                                            .font(.system(size: 9, weight: .semibold))
                                                            .foregroundStyle(isPicked ? HousePalette.brassInk.opacity(0.8) : HousePalette.textMuted)
                                                    }
                                                }
                                                .frame(maxWidth: .infinity)
                                                .frame(minHeight: 36)
                                                .padding(.horizontal, 4)
                                                .background(
                                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                        .fill(isPicked ? HousePalette.brass : HousePalette.well.opacity(0.88))
                                                )
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                        .strokeBorder(isPicked ? Color.white.opacity(0.3) : HousePalette.hairline, lineWidth: 1)
                                                )
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }

                            Button {
                                HouseHaptics.medium()
                                var payload: [String: JSONValue] = [
                                    "action": "choose_trump",
                                    "suit": .string(selectedTrump.rawValue),
                                ]
                                if state.legal.callPartnerRequired {
                                    payload["call_partner_rank"] = .string(selectedPartnerRank)
                                }
                                onAction(.object(payload))
                            } label: {
                                Text("Confirm Trump")
                            }
                            .buttonStyle(BrassPrimaryButtonStyle())
                        }
                    }
                    .padding(.horizontal, isWide ? 24 : 12)
                    .frame(maxWidth: isWide ? 640 : .infinity)
                } else {
                    FeltWell(cornerRadius: 16, padding: 18) {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkles")
                                .foregroundStyle(HousePalette.brass)
                            Text("Waiting for \(state.auction.highBidder ?? "high bidder") to name trump...")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(HousePalette.textPrimary)
                        }
                    }
                    .padding(.horizontal, 16)
                }

                VStack(spacing: 4) {
                    Text("Your Hand (preview with \(selectedTrump.symbol) trump)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HousePalette.textMuted)

                    handDisplay(
                        cards: Self.orderHand(state.yourHand, trump: state.legal.canChooseTrump ? selectedTrump : nil, prefs: prefs),
                        width: width,
                        isWide: isWide,
                        interactiveIDs: [],
                        selectedIDs: [],
                        dimNonInteractive: false,
                        previewTrump: state.legal.canChooseTrump ? selectedTrump : nil,
                        onTapCard: nil
                    )
                }
                .padding(.bottom, 14)
            }
        }
    }

    // MARK: - Phase 4: Exchange / Discard

    private var discardValidationMessage: String? {
        guard state.legal.canDiscard, let trump = state.trump else { return nil }
        let selectedCards = state.yourHand.filter { selectedDiscardIDs.contains($0.id) }
        let keptCards = state.yourHand.filter { !selectedDiscardIDs.contains($0.id) }

        let discardedAnyTrump = selectedCards.contains { Self.isTrump($0, trump: trump, mode: pointsMode) }
        let keptAnyNonTrump = keptCards.contains { !Self.isTrump($0, trump: trump, mode: pointsMode) }
        if discardedAnyTrump && keptAnyNonTrump {
            return "Discard all non-trump cards before discarding any trump."
        }

        let discardedNamedPoint = selectedCards.contains { Self.isNamedPointCard($0, trump: trump, mode: pointsMode) }
        let keptNonPointTrump = keptCards.contains {
            Self.isTrump($0, trump: trump, mode: pointsMode) && !Self.isNamedPointCard($0, trump: trump, mode: pointsMode)
        }
        if discardedNamedPoint && keptNonPointTrump {
            return "Discard non-point trump cards before discarding point trump."
        }
        return nil
    }

    private func exchangePhaseContent(width: CGFloat, isWide: Bool) -> some View {
        let legal = state.legal
        let discardableSet = Set(legal.discardableCardIDs)
        let keepCount = legal.discardKeepCards ?? state.rules.keepCards
        let minD = legal.discardMinCards ?? 0
        let maxD = legal.discardMaxCards ?? minD
        let activeSelection = selectedDiscardIDs.intersection(discardableSet)
        let countValid = activeSelection.count >= minD && activeSelection.count <= maxD
        let ruleIssue = discardValidationMessage
        let canSubmit = legal.canDiscard && countValid && ruleIssue == nil

        return VStack(spacing: isWide ? 10 : 8) {
            if legal.canDiscard {
                FeltWell(cornerRadius: 16, padding: isWide ? 14 : 11) {
                    VStack(spacing: 6) {
                        HStack(alignment: .center, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Discard down to \(keepCount) cards")
                                    .font(.system(size: isWide ? 18 : 15.5, weight: .bold, design: .serif))
                                    .foregroundStyle(HousePalette.textPrimary)
                                if let called = state.calledPartnerLabel, !called.isEmpty {
                                    Text("Called partner: \(called)")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(HousePalette.textSecondary)
                                }
                            }

                            Spacer(minLength: 4)

                            let countText = minD == maxD
                                ? "Selected \(activeSelection.count) of \(minD)"
                                : "Selected \(activeSelection.count) of \(minD)–\(maxD)"
                            Text(countText)
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(countValid && ruleIssue == nil ? HousePalette.brassInk : HousePalette.brass)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    (countValid && ruleIssue == nil ? HousePalette.brass : HousePalette.raised),
                                    in: Capsule()
                                )
                        }

                        if let issue = ruleIssue {
                            HStack(spacing: 5) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.caption2)
                                Text(issue)
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(HousePalette.alertCoral)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        } else if activeSelection.count > maxD {
            HStack(spacing: 5) {
                Image(systemName: "info.circle.fill")
                    .font(.caption2)
                Text("Deselect \(activeSelection.count - maxD) \(activeSelection.count - maxD == 1 ? "card" : "cards") to keep at least \(keepCount).")
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(HousePalette.alertCoral)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if legal.stockAvailableForDiscard > 0 && maxD > minD {
                            Text("Tap cards to discard. You can toss extra non-trump to draw from the stock (\(legal.stockAvailableForDiscard) left).")
                                .font(.caption)
                                .foregroundStyle(HousePalette.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            Text("Tap cards below to discard. Protected trump cards stay dimmed in your hand.")
                                .font(.caption)
                                .foregroundStyle(HousePalette.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.horizontal, isWide ? 20 : 12)
                .frame(maxWidth: isWide ? 740 : .infinity)

                ScrollView(showsIndicators: false) {
                    exchangeCardGrid(
                        cards: orderedHand,
                        width: width,
                        isWide: isWide,
                        discardableSet: discardableSet,
                        selectedSet: activeSelection
                    )
                    .padding(.vertical, 14)
                }

                HStack(spacing: 10) {
                    Button {
                        HouseHaptics.light()
                        autoSelectWeakestDiscards(minDiscard: minD, discardableSet: discardableSet)
                    } label: {
                        Text("Pick Weakest")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 50)
                    }
                    .buttonStyle(FeltRaisedButtonStyle())

                    Button {
                        HouseHaptics.medium()
                        let orderedIDs = state.yourHand
                            .map(\.id)
                            .filter { activeSelection.contains($0) }
                        onAction([
                            "action": "discard",
                            "card_ids": .array(orderedIDs.map { .from($0) }),
                        ])
                        selectedDiscardIDs.removeAll()
                    } label: {
                        Text(activeSelection.isEmpty && minD == 0 ? "Keep All Cards" : "Discard Selected (\(activeSelection.count))")
                    }
                    .buttonStyle(BrassPrimaryButtonStyle())
                    .disabled(!canSubmit)
                }
                .padding(.horizontal, isWide ? 24 : 12)
                .padding(.bottom, isWide ? 14 : 8)
                .frame(maxWidth: isWide ? 600 : .infinity)
            } else {
                Spacer(minLength: 10)
                FeltWell(cornerRadius: 16, padding: 16) {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(HousePalette.liveEmerald)
                        Text("Your hand is set · Waiting for others to finish discarding...")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(HousePalette.textPrimary)
                    }
                }
                .padding(.horizontal, 16)

                Spacer(minLength: 10)

                playerStatusRow(isWide: isWide)

                handDisplay(
                    cards: orderedHand,
                    width: width,
                    isWide: isWide,
                    interactiveIDs: [],
                    selectedIDs: [],
                    dimNonInteractive: false,
                    onTapCard: nil
                )
                .padding(.bottom, 10)
            }
        }
    }

    private func exchangeCardGrid(
        cards: [WireCard],
        width: CGFloat,
        isWide: Bool,
        discardableSet: Set<UInt32>,
        selectedSet: Set<UInt32>
    ) -> some View {
        // High bidder can hold up to 18 cards during exchange (9 dealt + 9 stock);
        // responsive rows keep every single card spacious, legible, and easy to tap.
        let cardSize: PlayingCardView.CardSize = (isWide && cards.count <= 12) ? .hand : .table
        let perRow = isWide ? min(cards.count, 6) : (cards.count > 12 ? 6 : min(max(cards.count, 1), 5))
        let rows = chunked(cards, size: max(1, perRow))

        return VStack(spacing: 14) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, rowCards in
                overlappingCardRow(
                    cards: rowCards,
                    availableWidth: min(width - (isWide ? 48 : 24), isWide ? 720 : width - 24),
                    cardSize: cardSize,
                    interactiveIDs: discardableSet,
                    selectedIDs: selectedSet,
                    dimNonInteractive: true,
                    trump: state.trump,
                    showDiscardCheck: true
                ) { card in
                    HouseHaptics.selection()
                    if selectedDiscardIDs.contains(card.id) {
                        selectedDiscardIDs.remove(card.id)
                    } else {
                        selectedDiscardIDs.insert(card.id)
                    }
                }
            }
        }
        .padding(.horizontal, isWide ? 24 : 12)
    }

    // MARK: - Phase 5: Play Tricks

    private func playPhaseContent(width: CGFloat, isWide: Bool) -> some View {
        let playableSet = Set(state.legal.playableCardIDs)
        let isMyTurn = !playableSet.isEmpty

        return VStack(spacing: isWide ? 10 : 6) {
            // Center felt trick area
            trickArena(width: width, isWide: isWide)
                .frame(maxHeight: .infinity)

            // Unmistakable turn & trump-follow guidance banner
            turnPromptBanner(isMyTurn: isMyTurn, isWide: isWide)

            // Player role row (High Bidder / Secret Partner (You) / Called card)
            playerStatusRow(isWide: isWide)

            // Player's fanned interactive hand
            handDisplay(
                cards: orderedHand,
                width: width,
                isWide: isWide,
                interactiveIDs: playableSet,
                selectedIDs: [],
                dimNonInteractive: isMyTurn,
                onTapCard: { card in
                    guard playableSet.contains(card.id) else { return }
                    HouseHaptics.medium()
                    onAction(["action": "play_card", "card_id": .from(card.id)])
                }
            )
            .padding(.bottom, isWide ? 20 : 18)
        }
    }

    private func trickArena(width: CGFloat, isWide: Bool) -> some View {
        let winnerID = winningTrickPlayID
        return ZStack {
            // Subtle stitched baize ring defining the center trick felt
            RoundedRectangle(cornerRadius: isWide ? 36 : 28, style: .continuous)
                .fill(HousePalette.well.opacity(0.32))
                .overlay(
                    RoundedRectangle(cornerRadius: isWide ? 36 : 28, style: .continuous)
                        .strokeBorder(HousePalette.hairline, lineWidth: 1)
                )
                .padding(.horizontal, isWide ? 34 : 14)

            if state.currentTrick.isEmpty {
                VStack(spacing: 6) {
                    if let last = state.lastTrick {
                        let winCard = last.plays.first(where: { $0.seat == last.winner })?.card.shortLabel ?? ""
                        Text("Last trick won by \(last.winner == seatID ? "You" : last.winner)\(winCard.isEmpty ? "" : " (\(winCard))")")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(HousePalette.textSecondary)
                    } else if let trump = state.trump {
                        HStack(spacing: 6) {
                            suitGlyphBadge(trump, size: 15)
                            Text("\(trump.playingSuit.spokenName.capitalized) are trump")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(HousePalette.textPrimary)
                        }
                    }

                    if let called = state.calledPartnerLabel, !called.isEmpty {
                        Text("Called card: \(called)")
                            .font(.caption)
                            .foregroundStyle(HousePalette.textMuted)
                    }
                }
                .padding(16)
            } else {
                let plays = state.currentTrick
                let cardSize: PlayingCardView.CardSize = isWide ? .table : (plays.count >= 5 ? .crest : .table)
                HStack(spacing: isWide ? 14 : (plays.count >= 5 ? 4 : 8)) {
                    ForEach(plays) { play in
                        let isWinning = (play.id == winnerID)
                        let showTrumpPill = state.trump.map { Self.isSpecialTrump(play.card, trump: $0, mode: pointsMode) } ?? false
                        VStack(spacing: 5) {
                            PlayingCardView(
                                card: play.card.toPitchCard(),
                                prefs: prefs,
                                size: cardSize,
                                isWinnerHighlighted: isWinning
                            )
                            .overlay(alignment: .topTrailing) {
                                if showTrumpPill {
                                    trumpBadgePill(compact: cardSize == .crest)
                                        .padding(.top, 2)
                                        .padding(.trailing, 2)
                                        .allowsHitTesting(false)
                                }
                            }

                            HStack(spacing: 3) {
                                if isWinning {
                                    Image(systemName: "crown.fill")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(HousePalette.brassInk)
                                }
                                Text(play.seat == seatID ? "You" : play.seat)
                                    .font(.system(size: isWide ? 11.5 : 10, weight: .bold))
                                    .foregroundStyle(isWinning ? HousePalette.brassInk : HousePalette.textPrimary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .frame(maxWidth: cardSize == .crest ? 62 : 78)
                            .background(
                                (isWinning ? HousePalette.brass : HousePalette.well.opacity(0.86)),
                                in: Capsule()
                            )
                        }
                    }
                }
                .padding(.horizontal, isWide ? 24 : 12)
            }
        }
        .overlay(alignment: .bottom) {
            if let note = specialTrumpTrickNote {
                Text(note)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(HousePalette.brass)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(HousePalette.well.opacity(0.86), in: Capsule())
                    .overlay(Capsule().strokeBorder(HousePalette.brass.opacity(0.32), lineWidth: 0.8))
                    .padding(.bottom, 8)
            }
        }
        .frame(maxWidth: isWide ? 760 : .infinity, minHeight: isWide ? 190 : 146)
    }

    private var specialTrumpTrickNote: String? {
        guard let trump = state.trump else { return nil }
        for play in state.currentTrick {
            guard Self.isSpecialTrump(play.card, trump: trump, mode: pointsMode) else { continue }
            switch play.card.face {
            case .joker(.high):
                return "High Joker counts as \(trump.symbol) trump this hand"
            case .joker(.low):
                return "Low Joker counts as \(trump.symbol) trump this hand"
            case let .standard(_, rank) where rank == .jack:
                return "\(play.card.shortLabel) is Off-Jack — counts as \(trump.symbol) trump"
            case let .standard(_, rank) where rank == .three:
                return "\(play.card.shortLabel) is Off-Three — counts as \(trump.symbol) trump (+3 pts)"
            default:
                break
            }
        }
        return nil
    }

    private func turnPromptBanner(isMyTurn: Bool, isWide: Bool) -> some View {
        let text: String
        let icon: String
        if isMyTurn {
            if let led = currentLedSuit, let trump = state.trump {
                let playableSet = Set(state.legal.playableCardIDs)
                let playableCards = state.yourHand.filter { playableSet.contains($0.id) }
                let hasLedSuit = playableCards.contains { Self.effectiveSuit($0, trump: trump, mode: pointsMode) == led }
                let hasSpecialTrump = playableCards.contains { Self.isSpecialTrump($0, trump: trump, mode: pointsMode) }

                if !hasLedSuit {
                    let ledLabel = (led == trump) ? "\(trump.symbol) Trump" : "\(led.symbol) \(led.playingSuit.spokenName.capitalized)"
                    text = "Trump led · No \(ledLabel) in hand — play any card"
                    icon = "hand.tap.fill"
                } else if led == trump {
                    text = hasSpecialTrump
                        ? "Your turn · Follow \(trump.symbol) Trump (Jokers & Off-J/3 count)"
                        : "Your turn · Follow \(trump.symbol) Trump"
                    icon = "sparkles"
                } else {
                    text = "Your turn · Follow \(led.symbol) \(led.playingSuit.spokenName.capitalized) or play \(trump.symbol) Trump"
                    icon = "hand.tap.fill"
                }
            } else {
                text = "Your turn · Tap a card to lead"
                icon = "hand.tap.fill"
            }
        } else {
            let waiting = snapshot.activeSeats.first ?? "table"
            text = "Waiting for \(waiting) to play..."
            icon = "clock"
        }

        return HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: isWide ? 13 : 12, weight: .bold))
                .foregroundStyle(isMyTurn ? HousePalette.brassInk : HousePalette.brass)
            Text(text)
                .font(.system(size: isWide ? 13.5 : 12, weight: .bold))
                .foregroundStyle(isMyTurn ? HousePalette.brassInk : HousePalette.textSecondary)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .multilineTextAlignment(.leading)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 7)
        .background(
            (isMyTurn ? HousePalette.brass : HousePalette.well.opacity(0.84)),
            in: Capsule()
        )
        .overlay(
            Capsule()
                .strokeBorder(isMyTurn ? Color.white.opacity(0.28) : HousePalette.hairline, lineWidth: 1)
        )
        .padding(.horizontal, 12)
    }

    private func playerStatusRow(isWide: Bool) -> some View {
        HStack(spacing: 6) {
            Text("You")
                .font(.caption.weight(.bold))
                .foregroundStyle(HousePalette.textPrimary)

            if state.dealer == seatID {
                roleBadge("Dealer", fill: HousePalette.raised, ink: HousePalette.textSecondary)
            }

            if state.auction.highBidder == seatID {
                roleBadge("High Bidder", fill: HousePalette.brass, ink: HousePalette.brassInk)
            }

            if state.youArePartner {
                roleBadge(
                    state.partnerRevealed ? "Partner (You)" : "Secret Partner (You)",
                    fill: HousePalette.liveEmerald.opacity(0.92),
                    ink: HousePalette.brassInk
                )
            }

            if state.goingAlone && state.auction.highBidder == seatID {
                roleBadge("Going Alone", fill: HousePalette.raised, ink: HousePalette.brass)
            }

            Spacer(minLength: 4)

            if state.partnerRevealed, let partner = state.partnerSeat, let bidder = state.auction.highBidder, state.trump != nil {
                if state.youArePartner {
                    Text("Your Partner: \(bidder)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(HousePalette.liveEmerald)
                        .lineLimit(1)
                } else if bidder == seatID {
                    Text("Your Partner: \(partner)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(HousePalette.liveEmerald)
                        .lineLimit(1)
                } else {
                    Text("Defending vs \(bidder) & \(partner)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(HousePalette.textSecondary)
                        .lineLimit(1)
                }
            } else if let called = state.calledPartnerLabel, !called.isEmpty, state.trump != nil {
                Text("Partner card: \(called)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(HousePalette.textMuted)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, isWide ? 24 : 14)
        .frame(maxWidth: isWide ? 760 : .infinity)
    }

    // MARK: - Hand Display (Fanned / Responsive Rows with TRUMP Pills)

    private func handDisplay(
        cards: [WireCard],
        width: CGFloat,
        isWide: Bool,
        interactiveIDs: Set<UInt32>,
        selectedIDs: Set<UInt32>,
        dimNonInteractive: Bool,
        previewTrump: WireSuit? = nil,
        onTapCard: ((WireCard) -> Void)?
    ) -> some View {
        let effectiveTrump = previewTrump ?? state.trump
        let usableWidth = min(width - (isWide ? 48 : 20), isWide ? 740 : width - 20)

        return Group {
            if !isWide && cards.count > 7 {
                // 9-card auction / trump-choice hand on iPhone: split into 2 airy, easy-to-read rows
                let split = (cards.count + 1) / 2
                let topRow = Array(cards.prefix(split))
                let bottomRow = Array(cards.dropFirst(split))
                VStack(spacing: -10) {
                    overlappingCardRow(
                        cards: topRow,
                        availableWidth: usableWidth,
                        cardSize: .table,
                        interactiveIDs: interactiveIDs,
                        selectedIDs: selectedIDs,
                        dimNonInteractive: dimNonInteractive,
                        trump: effectiveTrump,
                        showDiscardCheck: false,
                        onTapCard: onTapCard
                    )
                    overlappingCardRow(
                        cards: bottomRow,
                        availableWidth: usableWidth,
                        cardSize: .table,
                        interactiveIDs: interactiveIDs,
                        selectedIDs: selectedIDs,
                        dimNonInteractive: dimNonInteractive,
                        trump: effectiveTrump,
                        showDiscardCheck: false,
                        onTapCard: onTapCard
                    )
                }
            } else {
                let size: PlayingCardView.CardSize = (cards.count <= 6 || isWide) ? .hand : .table
                overlappingCardRow(
                    cards: cards,
                    availableWidth: usableWidth,
                    cardSize: size,
                    interactiveIDs: interactiveIDs,
                    selectedIDs: selectedIDs,
                    dimNonInteractive: dimNonInteractive,
                    trump: effectiveTrump,
                    showDiscardCheck: false,
                    onTapCard: onTapCard
                )
            }
        }
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private func overlappingCardRow(
        cards: [WireCard],
        availableWidth: CGFloat,
        cardSize: PlayingCardView.CardSize,
        interactiveIDs: Set<UInt32>,
        selectedIDs: Set<UInt32>,
        dimNonInteractive: Bool,
        trump: WireSuit?,
        showDiscardCheck: Bool,
        onTapCard: ((WireCard) -> Void)?
    ) -> some View {
        let cardW = estimatedCardWidth(for: cardSize)
        let count = max(1, cards.count)
        let spacing: CGFloat = {
            guard count > 1 else { return 0 }
            let naturalGap: CGFloat = 6
            let needed = CGFloat(count) * cardW + CGFloat(count - 1) * naturalGap
            if needed <= availableWidth {
                return naturalGap
            }
            let step = max(24, (availableWidth - cardW) / CGFloat(count - 1))
            return step - cardW
        }()

        return HStack(spacing: spacing) {
            ForEach(cards) { card in
                let isPlayable = interactiveIDs.contains(card.id)
                let isSelected = selectedIDs.contains(card.id)
                let isDimmed = dimNonInteractive && !isPlayable
                let showTrump = trump.map { Self.isSpecialTrump(card, trump: $0, mode: pointsMode) } ?? false
                let yOffset = cardVerticalOffset(isPlayable: isPlayable, isDimmed: isDimmed, isSelected: isSelected)

                PlayingCardView(
                    card: card.toPitchCard(),
                    prefs: prefs,
                    size: cardSize,
                    isPlayable: isPlayable,
                    isDimmed: isDimmed,
                    isSelected: isSelected,
                    action: onTapCard.map { handler in { handler(card) } }
                )
                .overlay(alignment: .topTrailing) {
                    if showTrump {
                        trumpBadgePill(compact: cardSize == .crest || cardSize == .mini)
                            .padding(.top, 3)
                            .padding(.trailing, 3)
                            .offset(y: yOffset)
                            .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .bottom) {
                    if showDiscardCheck && isSelected {
                        Text("DISCARD")
                            .font(.system(size: 8.5, weight: .heavy))
                            .foregroundStyle(HousePalette.brassInk)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(HousePalette.brass, in: Capsule())
                            .padding(.bottom, 4)
                            .offset(y: yOffset)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func trumpBadgePill(compact: Bool) -> some View {
        Text("TRUMP")
            .font(.system(size: compact ? 7 : 8, weight: .black))
            .tracking(0.3)
            .foregroundStyle(HousePalette.brassInk)
            .padding(.horizontal, compact ? 3.5 : 4.5)
            .padding(.vertical, 1.5)
            .background(HousePalette.brass, in: Capsule())
            .overlay(Capsule().strokeBorder(HousePalette.brassInk.opacity(0.22), lineWidth: 0.5))
    }

    // MARK: - Phase 6: 13-Point Hand Summary Ledger

    private func handSummaryContent(isWide: Bool) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                if let winner = state.winner {
                    FeltWell(cornerRadius: 18, padding: 18) {
                        VStack(spacing: 6) {
                            Image(systemName: "trophy.fill")
                                .font(.title)
                                .foregroundStyle(HousePalette.brass)
                            Text(winner == seatID ? "You Won the Game!" : "\(winner) Wins the Game!")
                                .font(.system(size: 24, weight: .bold, design: .serif))
                                .foregroundStyle(HousePalette.textPrimary)
                            Text("Target score \(state.rules.targetScore) reached.")
                                .font(.subheadline)
                                .foregroundStyle(HousePalette.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }

                if let ledger = state.lastLedger {
                    FeltWell(cornerRadius: 18, padding: isWide ? 20 : 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(alignment: .center, spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Hand \(ledger.handNumber) Ledger")
                                        .font(.system(size: 20, weight: .bold, design: .serif))
                                        .foregroundStyle(HousePalette.textPrimary)
                                    let bidTxt = ledger.bidMoon ? "Moon" : "\(ledger.bidAmount)"
                                    Text("\(ledger.highBidder) bid \(bidTxt) in \(ledger.trump.symbol) \(ledger.trump.playingSuit.spokenName.capitalized)")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(HousePalette.textSecondary)
                                }

                                Spacer(minLength: 4)

                                Text(ledger.bidMade ? "Bid Made" : "Bid Set")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(HousePalette.brassInk)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        ledger.bidMade ? HousePalette.liveEmerald : HousePalette.alertCoral,
                                        in: Capsule()
                                    )
                            }

                            if ledger.goingAlone {
                                Text("\(ledger.highBidder) went alone.")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(HousePalette.brass)
                            } else if let partner = ledger.partner {
                                Text("Bidding team: \(ledger.highBidder) & \(partner)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(HousePalette.brass)
                            }

                            // Bidding vs Defending totals
                            HStack(spacing: 10) {
                                summaryStatBox(
                                    title: "Bidding Team",
                                    value: "\(ledger.biddingTeamPoints) pts",
                                    highlight: ledger.bidMade
                                )
                                summaryStatBox(
                                    title: "Defending Team",
                                    value: "\(ledger.defendingTeamPoints) pts",
                                    highlight: !ledger.bidMade
                                )
                            }

                            // Every awarded point
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(ledger.totalAwardedPoints)-Point Breakdown")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(HousePalette.textMuted)
                                    .textCase(.uppercase)

                                ForEach(Array(ledger.awards.enumerated()), id: \.offset) { _, award in
                                    HStack(spacing: 8) {
                                        Text(award.label)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(HousePalette.textPrimary)
                                        if let card = award.card {
                                            Text(card.shortLabel)
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(HousePalette.brass)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(HousePalette.raised, in: Capsule())
                                        }
                                        Spacer(minLength: 4)
                                        if let wonBy = award.wonBy {
                                            Text(wonBy == seatID ? "You" : wonBy)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(HousePalette.textSecondary)
                                        }
                                        Text("+\(award.points)")
                                            .font(.subheadline.weight(.bold).monospacedDigit())
                                            .foregroundStyle(HousePalette.brass)
                                            .frame(minWidth: 28, alignment: .trailing)
                                    }
                                    .padding(.vertical, 3)
                                    if award != ledger.awards.last {
                                        Divider().overlay(HousePalette.hairline)
                                    }
                                }
                            }

                            Divider().overlay(HousePalette.hairlineStrong)

                            // Cumulative scores for all players
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Table Standings (to \(state.rules.targetScore))")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(HousePalette.textMuted)
                                    .textCase(.uppercase)

                                ForEach(state.seats, id: \.self) { seat in
                                    let delta = ledger.scoreDeltas[seat] ?? 0
                                    let total = ledger.cumulativeScores[seat] ?? snapshot.scores[seat] ?? 0
                                    HStack {
                                        HStack(spacing: 5) {
                                            Text(seat == seatID ? "\(seat) (You)" : seat)
                                                .font(.subheadline.weight(seat == seatID ? .bold : .medium))
                                                .foregroundStyle(seat == seatID ? HousePalette.brass : HousePalette.textPrimary)
                                            if isSolo && seat != seatID {
                                                Image(systemName: "cpu")
                                                    .font(.caption2)
                                                    .foregroundStyle(HousePalette.textMuted)
                                            }
                                        }
                                        Spacer()
                                        Text(delta >= 0 ? "+\(delta)" : "\(delta)")
                                            .font(.caption.weight(.bold).monospacedDigit())
                                            .foregroundStyle(delta > 0 ? HousePalette.liveEmerald : (delta < 0 ? HousePalette.alertCoral : HousePalette.textMuted))
                                            .frame(width: 44, alignment: .trailing)
                                        Text("\(total)")
                                            .font(.subheadline.weight(.bold).monospacedDigit())
                                            .foregroundStyle(HousePalette.textPrimary)
                                            .frame(width: 40, alignment: .trailing)
                                    }
                                }
                            }
                        }
                    }
                }

                if state.legal.canNextHand && !snapshot.finished {
                    Button {
                        HouseHaptics.medium()
                        onAction(["action": "next_hand"])
                    } label: {
                        Text("Deal Next Hand")
                    }
                    .buttonStyle(BrassPrimaryButtonStyle())
                }
            }
            .padding(.horizontal, isWide ? 24 : 14)
            .padding(.bottom, 20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
    }

    private func summaryStatBox(title: String, value: String, highlight: Bool) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(HousePalette.textSecondary)
            Text(value)
                .font(.system(size: 18, weight: .bold).monospacedDigit())
                .foregroundStyle(highlight ? HousePalette.brass : HousePalette.textPrimary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(HousePalette.raised.opacity(highlight ? 0.80 : 0.45), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(highlight ? HousePalette.brass.opacity(0.6) : HousePalette.hairline, lineWidth: 1)
        )
    }

    private func fallbackPhaseContent(width: CGFloat, isWide: Bool) -> some View {
        VStack(spacing: 12) {
            Spacer()
            FeltWell {
                Text(snapshot.summary)
                    .font(.subheadline)
                    .foregroundStyle(HousePalette.textPrimary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 16)
            Spacer()
        }
    }

    // MARK: - All-Players Scorecard Sheet

    private var scorecardSheet: some View {
        NavigationStack {
            ZStack {
                FeltBackgroundView()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        FeltWell(cornerRadius: 16, padding: 16) {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("All Players")
                                        .font(.system(size: 18, weight: .bold, design: .serif))
                                        .foregroundStyle(HousePalette.textPrimary)
                                    Spacer()
                                    Text("Goal: \(state.rules.targetScore) pts")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(HousePalette.brass)
                                }

                                let ranked = state.seats.sorted {
                                    (snapshot.scores[$0] ?? 0) > (snapshot.scores[$1] ?? 0)
                                }
                                ForEach(ranked, id: \.self) { seat in
                                    let score = snapshot.scores[seat] ?? 0
                                    HStack(spacing: 8) {
                                        Text(seat == seatID ? "\(seat) (You)" : seat)
                                            .font(.subheadline.weight(seat == seatID ? .bold : .semibold))
                                            .foregroundStyle(seat == seatID ? HousePalette.brass : HousePalette.textPrimary)
                                        if isSolo && seat != seatID {
                                            Image(systemName: "cpu")
                                                .font(.caption2)
                                                .foregroundStyle(HousePalette.textMuted)
                                        }
                                        if seat == state.auction.highBidder {
                                            roleBadge("Bidder", fill: HousePalette.brass, ink: HousePalette.brassInk)
                                        }
                                        if state.partnerRevealed && seat == state.partnerSeat {
                                            roleBadge("Partner", fill: HousePalette.liveEmerald, ink: HousePalette.brassInk)
                                        } else if seat == seatID && state.youArePartner {
                                            roleBadge("Secret Partner", fill: HousePalette.liveEmerald, ink: HousePalette.brassInk)
                                        }
                                        Spacer()
                                        Text("\(score)")
                                            .font(.system(size: 17, weight: .bold).monospacedDigit())
                                            .foregroundStyle(HousePalette.textPrimary)
                                    }
                                    .padding(.vertical, 4)
                                    if seat != ranked.last {
                                        Divider().overlay(HousePalette.hairline)
                                    }
                                }
                            }
                        }

                        if let trump = state.trump {
                            FeltWell(cornerRadius: 16, padding: 14) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Current Hand \(state.handNumber)")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(HousePalette.textMuted)
                                        .textCase(.uppercase)
                                    HStack(spacing: 6) {
                                        suitGlyphBadge(trump, size: 14)
                                        Text("\(trump.playingSuit.spokenName.capitalized) Trump")
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(HousePalette.textPrimary)
                                    }
                                    if let called = state.calledPartnerLabel, !called.isEmpty {
                                        Text("Called partner card: \(called)")
                                            .font(.caption)
                                            .foregroundStyle(HousePalette.textSecondary)
                                    }
                                    if pointsMode != "three" {
                                        let offSuit = trump.sameColorPartner
                                        Text("Special trump this hand: High Joker, Low Joker, J\(offSuit.symbol)\(pointsMode == "thirteen" ? ", and 3\(offSuit.symbol)" : "").")
                                            .font(.caption)
                                            .foregroundStyle(HousePalette.textSecondary)
                                    }
                                }
                            }
                        }
                    }
                    .padding(18)
                }
            }
            .navigationTitle("Pitch Scorecard")
            #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showScorecardSheet = false }
                        .foregroundStyle(HousePalette.brass)
                }
            }
        }
    }

    // MARK: - Suit Pill & Pure Helpers

    private func suitGlyphBadge(_ suit: WireSuit, size: CGFloat) -> some View {
        let color = HousePalette.suitColor(for: suit.playingSuit, highContrast: prefs.highContrast)
        return Image(systemName: suit.playingSuit.sfSymbolName)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(color)
            .frame(width: size + 9, height: size + 9)
            .background(HousePalette.cardIvory, in: Circle())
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

    private func cardVerticalOffset(isPlayable: Bool, isDimmed: Bool, isSelected: Bool) -> CGFloat {
        if isSelected { return -16 }
        if isDimmed { return 11 }
        if isPlayable { return -5 }
        return 0
    }

    private func chunked<T>(_ items: [T], size: Int) -> [[T]] {
        guard size > 0, !items.isEmpty else { return [] }
        return stride(from: 0, to: items.count, by: size).map {
            Array(items[$0..<min($0 + size, items.count)])
        }
    }

    private func syncDefaultTrumpAndPartner() {
        var bestSuit: WireSuit = .hearts
        var bestCount = -1
        for suit in WireSuit.allCases {
            let count = state.yourHand.filter { Self.isTrump($0, trump: suit, mode: pointsMode) }.count
            if count > bestCount {
                bestCount = count
                bestSuit = suit
            }
        }
        selectedTrump = bestSuit
        syncDefaultPartnerForSelectedTrump()
    }

    private func syncDefaultPartnerForSelectedTrump() {
        if let firstMissing = partnerOptions.first(where: {
            $0.rankKey != "alone" && !playerHoldsPartnerCall($0.rankKey, trump: selectedTrump)
        }) {
            selectedPartnerRank = firstMissing.rankKey
        } else {
            selectedPartnerRank = "alone"
        }
    }

    private func playerHoldsPartnerCall(_ rankKey: String, trump: WireSuit) -> Bool {
        let offSuit = trump.sameColorPartner
        switch rankKey {
        case "ace": return state.yourHand.contains { $0.suit == trump && $0.rank == .ace }
        case "king": return state.yourHand.contains { $0.suit == trump && $0.rank == .king }
        case "queen": return state.yourHand.contains { $0.suit == trump && $0.rank == .queen }
        case "jack": return state.yourHand.contains { $0.suit == trump && $0.rank == .jack }
        case "off_jack": return state.yourHand.contains { $0.suit == offSuit && $0.rank == .jack }
        case "high_joker": return state.yourHand.contains { $0.joker == .high }
        case "low_joker": return state.yourHand.contains { $0.joker == .low }
        case "ten": return state.yourHand.contains { $0.suit == trump && $0.rank == .ten }
        case "three": return state.yourHand.contains { $0.suit == trump && $0.rank == .three }
        case "off_three": return state.yourHand.contains { $0.suit == offSuit && $0.rank == .three }
        case "two": return state.yourHand.contains { $0.suit == trump && $0.rank == .two }
        default: return false
        }
    }

    private func autoSelectWeakestDiscards(minDiscard: Int, discardableSet: Set<UInt32>) {
        guard let trump = state.trump else { return }
        let candidates = state.yourHand.filter { discardableSet.contains($0.id) }
        let sorted = candidates.sorted { a, b in
            let ba = Self.discardBucket(a, trump: trump, mode: pointsMode)
            let bb = Self.discardBucket(b, trump: trump, mode: pointsMode)
            if ba != bb { return ba < bb }
            let sa = Self.trumpStrength(a, trump: trump, mode: pointsMode) ?? (a.rank?.numericRank ?? 0)
            let sb = Self.trumpStrength(b, trump: trump, mode: pointsMode) ?? (b.rank?.numericRank ?? 0)
            if sa != sb { return sa < sb }
            return a.id < b.id
        }
        selectedDiscardIDs = Set(sorted.prefix(min(minDiscard, sorted.count)).map(\.id))
    }

    // MARK: - Authoritative Pitch Rules Logic (Matching crates/fch-games/src/pitch.rs)

    private static func isTrump(_ card: WireCard, trump: WireSuit, mode: String) -> Bool {
        switch card.face {
        case .joker:
            return mode != "three"
        case let .standard(suit, rank):
            if suit == trump { return true }
            if suit == trump.sameColorPartner {
                if rank == .jack && mode != "three" { return true }
                if rank == .three && mode == "thirteen" { return true }
            }
            return false
        }
    }

    /// True for Jokers, Off-Jack, and Off-Three — cards that count as trump even though
    /// their printed suit does not match the trump suit.
    private static func isSpecialTrump(_ card: WireCard, trump: WireSuit, mode: String) -> Bool {
        switch card.face {
        case .joker:
            return mode != "three"
        case let .standard(suit, rank):
            guard suit == trump.sameColorPartner else { return false }
            if rank == .jack && mode != "three" { return true }
            if rank == .three && mode == "thirteen" { return true }
            return false
        }
    }

    private static func isNamedPointCard(_ card: WireCard, trump: WireSuit, mode: String) -> Bool {
        switch card.face {
        case .joker:
            return mode != "three"
        case let .standard(suit, rank):
            if suit == trump {
                if mode == "three" { return rank == .jack }
                return rank == .jack || rank == .ten || rank == .three
            }
            if suit == trump.sameColorPartner {
                if mode == "thirteen" { return rank == .jack || rank == .three }
                if mode == "ten" { return rank == .jack }
            }
            return false
        }
    }

    private static func discardBucket(_ card: WireCard, trump: WireSuit, mode: String) -> Int {
        if !isTrump(card, trump: trump, mode: mode) { return 0 }
        if !isNamedPointCard(card, trump: trump, mode: mode) { return 1 }
        return 2
    }

    private static func trumpStrength(_ card: WireCard, trump: WireSuit, mode: String) -> Int? {
        guard isTrump(card, trump: trump, mode: mode) else { return nil }
        switch card.face {
        case .joker(.high): return 12
        case .joker(.low): return 11
        case let .standard(suit, rank) where suit == trump:
            switch rank {
            case .ace: return 17
            case .king: return 16
            case .queen: return 15
            case .jack: return 14
            case .ten: return 10
            case .nine: return 9
            case .eight: return 8
            case .seven: return 7
            case .six: return 6
            case .five: return 5
            case .four: return 4
            case .three: return 3
            case .two: return 1
            }
        case let .standard(suit, rank) where suit == trump.sameColorPartner:
            if rank == .jack { return 13 }
            if rank == .three { return 2 }
            return nil
        default:
            return nil
        }
    }

    private static func effectiveSuit(_ card: WireCard, trump: WireSuit, mode: String) -> WireSuit {
        if isTrump(card, trump: trump, mode: mode) { return trump }
        return card.suit ?? trump
    }

    private static func beats(candidate: WireCard, over best: WireCard, ledSuit: WireSuit, trump: WireSuit, mode: String) -> Bool {
        let candT = trumpStrength(candidate, trump: trump, mode: mode)
        let bestT = trumpStrength(best, trump: trump, mode: mode)
        switch (bestT, candT) {
        case let (b?, c?): return c > b
        case (nil, _?): return true
        case (_?, nil): return false
        case (nil, nil):
            let candSuit = effectiveSuit(candidate, trump: trump, mode: mode)
            let bestSuit = effectiveSuit(best, trump: trump, mode: mode)
            if candSuit == ledSuit && bestSuit != ledSuit { return true }
            if candSuit == ledSuit && bestSuit == ledSuit {
                return (candidate.rank?.numericRank ?? 0) > (best.rank?.numericRank ?? 0)
            }
            return false
        }
    }

    /// Sorts `WireCard` items using `PitchCard.orderedHand` order when trump is set (preserving `WireCard.id`),
    /// and cleanly by suit/rank when trump has not yet been selected.
    private static func orderHand(_ cards: [WireCard], trump: WireSuit?, prefs: PersonalPrefs) -> [WireCard] {
        guard !cards.isEmpty else { return [] }
        if let trump {
            let orderedFaces = PitchCard.orderedHand(
                cards.map { $0.toPitchCard() },
                prefs: prefs,
                trump: trump.playingSuit
            )
            var remaining = cards
            var result: [WireCard] = []
            result.reserveCapacity(cards.count)
            for pitchCard in orderedFaces {
                if let idx = remaining.firstIndex(where: { $0.toPitchCard() == pitchCard }) {
                    result.append(remaining.remove(at: idx))
                }
            }
            result.append(contentsOf: remaining)
            return result
        }

        // Before trump is chosen: keep Jokers together without pulling off-suit Jacks/Threes prematurely.
        let sorted: [WireCard]
        switch prefs.cardSort {
        case .manual:
            sorted = cards
        case .rankThenSuit:
            sorted = cards.sorted { lhs, rhs in
                let lr = lhs.joker == .high ? 16 : (lhs.joker == .low ? 15 : (lhs.rank?.numericRank ?? 0))
                let rr = rhs.joker == .high ? 16 : (rhs.joker == .low ? 15 : (rhs.rank?.numericRank ?? 0))
                if lr != rr { return lr > rr }
                let lp = lhs.suit?.playingSuit.sortPriority(trump: nil) ?? 0
                let rp = rhs.suit?.playingSuit.sortPriority(trump: nil) ?? 0
                return lp < rp
            }
        case .suitThenRank, .trumpFirst:
            sorted = cards.sorted { lhs, rhs in
                let lp = lhs.suit?.playingSuit.sortPriority(trump: nil) ?? 0
                let rp = rhs.suit?.playingSuit.sortPriority(trump: nil) ?? 0
                if lp != rp { return lp < rp }
                let lr = lhs.joker == .high ? 16 : (lhs.joker == .low ? 15 : (lhs.rank?.numericRank ?? 0))
                let rr = rhs.joker == .high ? 16 : (rhs.joker == .low ? 15 : (rhs.rank?.numericRank ?? 0))
                return lr > rr
            }
        }
        return prefs.handedness == .left ? Array(sorted.reversed()) : sorted
    }
}
