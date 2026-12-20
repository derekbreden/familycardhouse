import SwiftUI
import FCHMobileCore

/// Native SwiftUI 5-handed (or 4/6-handed) Pitch table driven directly by the authoritative Rust engine.
/// Players sit physically around a parlor baize table (`TableFeltRim` + `TableSeatPod` video windows),
/// adapting across iPhone Portrait, iPad Portrait, and iPad Landscape with zero dead side margins.
struct PitchGameView: View {
    let snapshot: SeatViewSnapshot
    let state: PitchSeatState
    let seatID: String
    let isSolo: Bool
    var presence: TablePresenceContext = .solo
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

    private var auctionOpenMin: Int {
        if state.rules.minBid > 0 { return state.rules.minBid }
        switch pointsMode {
        case "thirteen": return 6
        case "ten": return 5
        default: return 2
        }
    }

    private var myScore: Int {
        snapshot.scores[seatID] ?? 0
    }

    /// Opponents ordered clockwise starting from the seat immediately to your left.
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
            let profile = TableLayoutProfile(size: geo.size)

            VStack(spacing: profile.isLandscape ? 4 : 6) {
                topContextBar(profile: profile)

                if let pendingRewind = state.pendingRewind {
                    rewindBanner(pendingRewind, profile: profile)
                }

                if snapshot.phase == "hand_summary" || snapshot.finished {
                    handSummaryContent(profile: profile)
                } else {
                    switch snapshot.phase {
                    case "cut":
                        cutPhaseContent(profile: profile)
                    case "auction":
                        auctionPhaseContent(size: geo.size, profile: profile)
                    case "choose_trump_and_partner":
                        chooseTrumpPhaseContent(size: geo.size, profile: profile)
                    case "exchange":
                        exchangePhaseContent(size: geo.size, profile: profile)
                    case "play":
                        playPhaseContent(size: geo.size, profile: profile)
                    default:
                        fallbackPhaseContent(profile: profile)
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

    // MARK: - Quiet Single-Row Top Context

    private func topContextBar(profile: TableLayoutProfile) -> some View {
        let isPlayOrExchange = snapshot.phase == "play" || snapshot.phase == "exchange"

        return HStack(spacing: profile.isCompact ? 8 : 12) {
            Spacer(minLength: 4)

            if isPlayOrExchange, let trump = state.trump {
                // Borderless tabletop context typography (never looks like a button; clearly labels Trump & Trick)
                HStack(spacing: 5) {
                    suitGlyphBadge(trump, size: profile.isCompact ? 10.5 : 11.5)
                    Text("Trump")
                        .font(.system(size: profile.isCompact ? 12 : 13, weight: .bold))
                        .foregroundStyle(HousePalette.textPrimary)

                    if let highBid = state.auction.highBid {
                        Text("·")
                            .foregroundStyle(HousePalette.textMuted)
                        Text(state.auction.highBidMoon ? "Moon" : "Bid \(highBid)")
                            .font(.system(size: profile.isCompact ? 12 : 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(HousePalette.brass)
                    } else if state.auction.highBidMoon {
                        Text("·")
                            .foregroundStyle(HousePalette.textMuted)
                        Text("Moon")
                            .font(.system(size: profile.isCompact ? 12 : 13, weight: .semibold))
                            .foregroundStyle(HousePalette.brass)
                    }

                    if snapshot.phase == "play" {
                        Text("·")
                            .foregroundStyle(HousePalette.textMuted)
                        Text("Trick \(max(1, min(state.trickNumber, state.rules.keepCards)))/\(state.rules.keepCards)")
                            .font(.system(size: profile.isCompact ? 12 : 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(HousePalette.textSecondary)
                    }
                }
                .lineLimit(1)
                .fixedSize()
            } else {
                // Auction / cut / choose-trump: quiet borderless game & hand label
                Text("Pitch · Hand \(state.handNumber)")
                    .font(.system(size: profile.isCompact ? 12.5 : 13.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(HousePalette.textSecondary)
                    .lineLimit(1)
                    .fixedSize()
            }

            // Clearly tactile tappable Score button (distinct from borderless info beside it)
            Button {
                HouseHaptics.light()
                showScorecardSheet = true
            } label: {
                HStack(spacing: 5) {
                    Text("Score \(myScore)")
                        .font(.system(size: profile.isCompact ? 11.5 : 12.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(HousePalette.brass)
                        .lineLimit(1)
                        .fixedSize()
                    Image(systemName: "list.bullet.rectangle.portrait")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(HousePalette.brass.opacity(0.90))
                }
                .padding(.horizontal, profile.isCompact ? 10 : 12)
                .padding(.vertical, 5)
                .background(HousePalette.raised.opacity(0.68), in: Capsule(style: .circular))
                .overlay(Capsule(style: .circular).strokeBorder(HousePalette.brass.opacity(0.55), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Score \(myScore). Tap to view all players' scores.")

            Spacer(minLength: 4)
        }
        .padding(.horizontal, profile.isCompact ? 10 : 18)
    }

    // MARK: - Pending Rewind Banner

    private func rewindBanner(_ proposal: PitchRewindProposalWire, profile: TableLayoutProfile) -> some View {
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
        .padding(.vertical, 7)
        .background(HousePalette.well.opacity(0.92), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(HousePalette.brass.opacity(0.55), lineWidth: 1))
        .padding(.horizontal, profile.isCompact ? 12 : 24)
        .frame(maxWidth: profile.isLandscape ? 680 : .infinity)
    }

    // MARK: - Spatial Parlor Table Perimeter (All 3 Viewports, 4/5/6-Handed)

    private func displaySeatLabel(_ seat: String) -> String {
        guard seat == seatID else { return seat }
        return seat.caseInsensitiveCompare("You") == .orderedSame ? "You" : "\(seat) (You)"
    }

    private func tablePerimeter<CenterContent: View>(
        profile: TableLayoutProfile,
        @ViewBuilder centerContent: () -> CenterContent
    ) -> some View {
        let opponents = opponentSeats

        return Group {
            if profile.isWide {
                wideTablePerimeter(opponents: opponents, profile: profile, centerContent: centerContent)
            } else {
                compactHorseshoePerimeter(opponents: opponents, centerContent: centerContent)
            }
        }
        .frame(maxWidth: profile.isLandscape ? 1000 : (profile.isWide ? 800 : .infinity))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func wideTablePerimeter<CenterContent: View>(
        opponents: [String],
        profile: TableLayoutProfile,
        @ViewBuilder centerContent: () -> CenterContent
    ) -> some View {
        let sideRailMinWidth: CGFloat = profile.isLandscape ? 134 : 112

        return ZStack {
            // Physical felt contour inset so seats sit cleanly around the parlor rim
            TableFeltRim(cornerRadius: profile.isLandscape ? 48 : 40)
                .padding(.horizontal, profile.isLandscape ? 42 : 34)
                .padding(.top, 24)
                .padding(.bottom, 4)

            VStack(spacing: profile.isLandscape ? 6 : 8) {
                wideTopOpponentsRow(opponents: opponents, profile: profile)

                HStack(alignment: .center, spacing: profile.isLandscape ? 10 : 8) {
                    wideLeftOpponentsColumn(opponents: opponents)
                        .frame(minWidth: sideRailMinWidth, alignment: .leading)

                    centerContent()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    wideRightOpponentsColumn(opponents: opponents)
                        .frame(minWidth: sideRailMinWidth, alignment: .trailing)
                }
                .frame(maxHeight: .infinity)
            }
            .padding(.horizontal, profile.isLandscape ? 14 : 10)
            .padding(.bottom, 6)
        }
    }

    @ViewBuilder
    private func wideTopOpponentsRow(opponents: [String], profile: TableLayoutProfile) -> some View {
        switch opponents.count {
        case 4:
            // 5-handed Pitch: May at Top-Left, Frank at Top-Right (top-aligned so video frames sit on the exact same rail line!)
            HStack(alignment: .top, spacing: profile.isLandscape ? 136 : 88) {
                seatPod(for: opponents[1], calloutPlacement: .below, compact: false)
                seatPod(for: opponents[2], calloutPlacement: .below, compact: false)
            }
            .frame(maxWidth: .infinity)
        case 3:
            // 4-handed Pitch: single opponent at Top center
            seatPod(for: opponents[1], calloutPlacement: .below, compact: false)
                .frame(maxWidth: .infinity)
        case 5:
            // 6-handed Pitch: single opponent at Top center
            seatPod(for: opponents[2], calloutPlacement: .below, compact: false)
                .frame(maxWidth: .infinity)
        default:
            HStack(spacing: 20) {
                ForEach(opponents, id: \.self) { seat in
                    seatPod(for: seat, calloutPlacement: .below, compact: false)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func wideLeftOpponentsColumn(opponents: [String]) -> some View {
        switch opponents.count {
        case 4, 3:
            seatPod(for: opponents[0], calloutPlacement: .trailing, compact: false)
        case 5:
            // Clockwise: Left-High (opponents[1]) above Left-Low (opponents[0])
            VStack(alignment: .leading, spacing: 26) {
                seatPod(for: opponents[1], calloutPlacement: .trailing, compact: false)
                seatPod(for: opponents[0], calloutPlacement: .trailing, compact: false)
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func wideRightOpponentsColumn(opponents: [String]) -> some View {
        switch opponents.count {
        case 4:
            seatPod(for: opponents[3], calloutPlacement: .leading, compact: false)
        case 3:
            seatPod(for: opponents[2], calloutPlacement: .leading, compact: false)
        case 5:
            // Clockwise: Right-High (opponents[3]) above Right-Low (opponents[4])
            VStack(alignment: .trailing, spacing: 26) {
                seatPod(for: opponents[3], calloutPlacement: .leading, compact: false)
                seatPod(for: opponents[4], calloutPlacement: .leading, compact: false)
            }
        default:
            EmptyView()
        }
    }

    /// Curved horseshoe perimeter on 393pt iPhone Portrait:
    /// Outer left/right seats step noticeably lower (~34pt) around the upper felt rim
    /// so the center arena remains spacious (~230pt+ for tricks, full width for auction).
    private func compactHorseshoePerimeter<CenterContent: View>(
        opponents: [String],
        @ViewBuilder centerContent: () -> CenterContent
    ) -> some View {
        ZStack {
            TableFeltRim(cornerRadius: 34)
                .padding(.horizontal, 10)
                .padding(.top, 20)
                .padding(.bottom, 2)

            VStack(spacing: 4) {
                compactOpponentsHorseshoe(opponents: opponents)

                centerContent()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
            }
        }
    }

    @ViewBuilder
    private func compactOpponentsHorseshoe(opponents: [String]) -> some View {
        switch opponents.count {
        case 4:
            // 5-handed curved horseshoe: Grandpa (left, +34pt), May & Frank (top center), Jo (right, +34pt)
            HStack(alignment: .top, spacing: 0) {
                seatPod(for: opponents[0], calloutPlacement: .below, compact: true, horizontalCompact: true)
                    .padding(.top, 34)
                Spacer(minLength: 4)
                HStack(alignment: .top, spacing: 26) {
                    seatPod(for: opponents[1], calloutPlacement: .below, compact: true, horizontalCompact: true)
                    seatPod(for: opponents[2], calloutPlacement: .below, compact: true, horizontalCompact: true)
                }
                Spacer(minLength: 4)
                seatPod(for: opponents[3], calloutPlacement: .below, compact: true, horizontalCompact: true)
                    .padding(.top, 34)
            }
            .padding(.horizontal, 6)

        case 3:
            HStack(alignment: .top, spacing: 0) {
                seatPod(for: opponents[0], calloutPlacement: .below, compact: true, horizontalCompact: true)
                    .padding(.top, 28)
                Spacer(minLength: 8)
                seatPod(for: opponents[1], calloutPlacement: .below, compact: true, horizontalCompact: true)
                Spacer(minLength: 8)
                seatPod(for: opponents[2], calloutPlacement: .below, compact: true, horizontalCompact: true)
                    .padding(.top, 28)
            }
            .padding(.horizontal, 8)

        case 5:
            HStack(alignment: .top, spacing: 2) {
                seatPod(for: opponents[0], calloutPlacement: .below, compact: true, horizontalCompact: true)
                    .padding(.top, 34)
                Spacer(minLength: 2)
                seatPod(for: opponents[1], calloutPlacement: .below, compact: true, horizontalCompact: true)
                    .padding(.top, 12)
                Spacer(minLength: 2)
                seatPod(for: opponents[2], calloutPlacement: .below, compact: true, horizontalCompact: true)
                Spacer(minLength: 2)
                seatPod(for: opponents[3], calloutPlacement: .below, compact: true, horizontalCompact: true)
                    .padding(.top, 12)
                Spacer(minLength: 2)
                seatPod(for: opponents[4], calloutPlacement: .below, compact: true, horizontalCompact: true)
                    .padding(.top, 34)
            }
            .padding(.horizontal, 4)

        default:
            HStack(spacing: 10) {
                ForEach(opponents, id: \.self) { seat in
                    seatPod(for: seat, calloutPlacement: .below, compact: true, horizontalCompact: true)
                }
            }
            .padding(.horizontal, 10)
        }
    }

    private func seatPod(
        for seat: String,
        calloutPlacement: SeatCalloutPlacement,
        compact: Bool,
        horizontalCompact: Bool = false
    ) -> some View {
        let isActive = snapshot.activeSeats.contains(seat)
        // Reserve the bright turn halo strictly for waiting on another chair —
        // during simultaneous exchange while YOU still need to discard, keep opponent frames calm.
        let suppressSimultaneousHalo = (snapshot.phase == "exchange" && state.legal.canDiscard)
        let showTurnHalo = isActive && !suppressSimultaneousHalo

        let turnLabel: String = {
            switch snapshot.phase {
            case "auction": return "TO BID"
            case "cut": return "TO CUT"
            case "choose_trump_and_partner": return "TRUMP"
            default: return "TURN"
            }
        }()

        return TableSeatPod(
            name: seat,
            videoState: presence.videoState(for: seat, isActiveTurn: showTurnHalo),
            seatID: seat,
            stat: seatStat(for: seat, compact: compact),
            isActiveTurn: showTurnHalo,
            turnLabel: turnLabel,
            isDealer: state.dealer == seat,
            accentRing: nil,
            callout: seatCallout(for: seat),
            calloutPlacement: calloutPlacement,
            compact: compact,
            horizontalCompact: horizontalCompact
        )
    }

    private func seatStat(for seat: String, compact: Bool) -> String? {
        switch snapshot.phase {
        case "cut":
            if seat == state.cutter { return "Cutting" }
            if seat == state.dealer { return "Dealing" }
            return nil
        case "auction":
            return nil
        case "choose_trump_and_partner":
            return seat == state.auction.highBidder ? "Picking" : nil
        case "exchange":
            return (state.exchangeDone[seat] == true) ? "Ready" : "Discarding"
        case "play":
            let cards = state.handCounts[seat] ?? 0
            let tricks = state.tricksWon[seat] ?? 0
            if tricks > 0 {
                return compact
                    ? "\(cards) cards · \(tricks) won"
                    : "\(cards) cards · \(tricks) \(tricks == 1 ? "trick" : "tricks")"
            }
            return "\(cards) \(cards == 1 ? "card" : "cards")"
        default:
            return "\(snapshot.scores[seat] ?? 0) pts"
        }
    }

    private func seatCallout(for seat: String) -> SeatCallout? {
        switch snapshot.phase {
        case "auction":
            if state.auction.highBidder == seat {
                if state.auction.highBidMoon {
                    return .brass("Moon")
                }
                if let bid = state.auction.highBid {
                    return .brass("Bid \(bid)")
                }
            }
            if let lastBid = state.auction.history.last(where: { $0.seat == seat }) {
                switch lastBid.bid {
                case .pass: return .subtle("Pass")
                case .bid(let n): return .subtle("Bid \(n)")
                case .moon: return .brass("Moon")
                }
            }
            return nil

        case "choose_trump_and_partner", "exchange", "play":
            if state.auction.highBidder == seat {
                return .brass("Bidder")
            }
            if state.partnerRevealed && state.partnerSeat == seat {
                if state.auction.highBidder == seatID {
                    return .partner("Your Partner")
                }
                if let bidder = state.auction.highBidder {
                    return .partner("\(bidder)’s Partner")
                }
                return .partner("Partner")
            }
            return nil

        default:
            return nil
        }
    }

    // MARK: - Self Seat Anchor Row (Bottom Rail Paired With Terse Hand Prompt)

    private func selfAnchorRow(
        profile: TableLayoutProfile,
        turnBadge: (text: String, isActionable: Bool)? = nil,
        trailingText: String? = nil
    ) -> some View {
        let roleTag: SeatCallout? = {
            guard snapshot.phase != "cut" else { return nil }
            if state.auction.highBidder == seatID {
                if snapshot.phase == "auction" {
                    let bidLabel = state.auction.highBidMoon ? "Moon" : "Bid \(state.auction.highBid ?? 0)"
                    return .brass(bidLabel)
                }
                return .brass(state.goingAlone ? "Bidder · Alone" : "Bidder")
            }
            if state.youArePartner && state.trump != nil {
                return .partner(state.partnerRevealed ? "Partner" : "Secret Partner")
            }
            return nil
        }()

        let myTurnActive = turnBadge?.isActionable == true
        let quietTrailing: String? = myTurnActive
            ? trailingText
            : (turnBadge?.text ?? trailingText)

        return SelfSeatAnchorRow(
            label: "You",
            isDealer: state.dealer == seatID,
            isActiveTurn: myTurnActive,
            turnLabel: myTurnActive ? turnBadge?.text : nil,
            roleTag: roleTag,
            trailingText: quietTrailing,
            compact: profile.isCompact,
            showSelfPreview: !presence.isSolo
        )
        .padding(.horizontal, profile.isLandscape ? 28 : (profile.isWide ? 24 : 14))
        .frame(maxWidth: profile.isLandscape ? 940 : (profile.isWide ? 760 : .infinity))
    }

    // MARK: - Phase 1: Cut the Deck

    private func cutPhaseContent(profile: TableLayoutProfile) -> some View {
        let canAct = state.legal.canCut || state.legal.canDecline
        return VStack(spacing: profile.isLandscape ? 8 : 10) {
            tablePerimeter(profile: profile) {
                VStack(spacing: 14) {
                    ZStack {
                        PlayingCardBackView(style: .pine, width: profile.isWide ? 70 : 58)
                            .rotationEffect(.degrees(-8))
                            .offset(x: -14, y: 4)
                        PlayingCardBackView(style: .midnight, width: profile.isWide ? 70 : 58)
                            .rotationEffect(.degrees(7))
                            .offset(x: 14, y: 4)
                        PlayingCardBackView(style: .burgundy, width: profile.isWide ? 74 : 62)
                            .offset(y: -4)
                    }
                    .frame(height: profile.isWide ? 112 : 96)

                    Text(canAct ? "Cut the Deck" : "Waiting for \(state.cutter)")
                        .font(.system(size: profile.isWide ? 22 : 18, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)

                    if canAct {
                        HStack(spacing: 10) {
                            if state.legal.canCut {
                                Button {
                                    HouseHaptics.medium()
                                    onAction(["action": "cut", "top_half_toward_dealer": true])
                                } label: {
                                    Label("Cut", systemImage: "scissors")
                                }
                                .buttonStyle(BrassPrimaryButtonStyle())
                            }

                            if state.legal.canDecline {
                                Button {
                                    HouseHaptics.light()
                                    onAction(["action": "decline"])
                                } label: {
                                    Text("Tap (No Cut)")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .frame(minHeight: 50)
                                }
                                .buttonStyle(FeltRaisedButtonStyle())
                            }
                        }
                        .frame(maxWidth: 340)
                    }
                }
                .padding(.horizontal, 14)
            }

            selfAnchorRow(
                profile: profile,
                turnBadge: canAct ? ("Your Cut", true) : nil,
                trailingText: state.dealer == seatID ? "Dealing" : "\(state.dealer) dealing"
            )
            .padding(.bottom, profile.isCompact ? 16 : 18)
        }
    }

    // MARK: - Phase 2: Auction (Spatial Bid Ladder Centered in the Parlor Table)

    private func auctionPhaseContent(size: CGSize, profile: TableLayoutProfile) -> some View {
        let canAct = state.legal.canPass || state.legal.canBid || state.legal.canMoon

        return VStack(spacing: profile.isLandscape ? 4 : 6) {
            tablePerimeter(profile: profile) {
                auctionCenterPanel(canAct: canAct, profile: profile)
            }

            selfAnchorRow(
                profile: profile,
                turnBadge: canAct
                    ? ("Your Bid", true)
                    : snapshot.activeSeats.first.map { ("\($0) bidding", false) },
                trailingText: nil
            )

            handDisplay(
                cards: orderedHand,
                width: size.width,
                profile: profile,
                interactiveIDs: [],
                selectedIDs: [],
                dimNonInteractive: false,
                onTapCard: nil
            )
            .padding(.bottom, profile.isLandscape ? 10 : 16)
        }
    }

    private func auctionCenterPanel(canAct: Bool, profile: TableLayoutProfile) -> some View {
        let legalLadder: [Int] = {
            guard canAct, state.legal.canBid, let lo = state.legal.minBid, let hi = state.legal.maxBid, lo <= hi else {
                return []
            }
            return Array(lo...hi)
        }()
        let currentHighBid = state.auction.highBidMoon ? nil : state.auction.highBid
        let highBidderName: String? = state.auction.highBidder.map { $0 == seatID ? "You" : $0 }

        return FeltWell(cornerRadius: 18, padding: profile.isWide ? 16 : 12) {
            VStack(spacing: profile.isWide ? 12 : 9) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if canAct {
                        Text("Your Bid")
                            .font(.system(size: profile.isWide ? 20 : 17, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)
                        Text("out of \(maxHandPoints)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(HousePalette.textMuted)
                    } else {
                        Text("Waiting for \(state.auction.turn ?? "next player")")
                            .font(.system(size: profile.isWide ? 18 : 16, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textSecondary)
                    }
                    Spacer(minLength: 4)
                    if canAct && !state.legal.canPass && state.legal.canBid {
                        Text("Dealer stuck")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(HousePalette.brass)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(HousePalette.brassSoft, in: Capsule())
                    } else if state.auction.highBidMoon, let bidder = highBidderName {
                        Text("High: Moon (\(bidder))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(HousePalette.brass)
                            .lineLimit(1)
                    } else if let high = currentHighBid, let bidder = highBidderName {
                        Text("High: \(high) (\(bidder))")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(HousePalette.textSecondary)
                            .lineLimit(1)
                    }
                }

                // Legal bid buttons only — every button in this row is directly tappable.
                if !legalLadder.isEmpty {
                    bidLadderView(
                        ladder: legalLadder,
                        profile: profile
                    )
                }

                if canAct {
                    HStack(spacing: 10) {
                        if state.legal.canPass {
                            Button {
                                HouseHaptics.light()
                                onAction(["action": "pass"])
                            } label: {
                                Text("Pass")
                                    .font(.subheadline.weight(.bold))
                                    .frame(maxWidth: .infinity)
                                    .frame(minHeight: profile.isWide ? 42 : 40)
                            }
                            .buttonStyle(FeltRaisedButtonStyle())
                        }

                        if state.rules.allowMoon || state.legal.canMoon || state.auction.highBidMoon {
                            moonActionControl(profile: profile, highBidderName: highBidderName)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: profile.isLandscape ? 540 : (profile.isWide ? 500 : .infinity))
    }

    @ViewBuilder
    private func bidLadderView(
        ladder: [Int],
        profile: TableLayoutProfile
    ) -> some View {
        let tileHeight: CGFloat = profile.isWide ? 48 : 44

        if profile.isWide {
            HStack(spacing: profile.isLandscape ? 8 : 6) {
                ForEach(ladder, id: \.self) { amount in
                    bidButton(amount: amount, height: tileHeight)
                }
            }
        } else {
            let colCount = ladder.count > 8 ? 5 : min(max(ladder.count, 1), 4)
            let cols = Array(repeating: GridItem(.flexible(), spacing: 6), count: colCount)
            LazyVGrid(columns: cols, spacing: 7) {
                ForEach(ladder, id: \.self) { amount in
                    bidButton(amount: amount, height: tileHeight)
                }
            }
        }
    }

    private func bidButton(amount: Int, height: CGFloat) -> some View {
        Button {
            HouseHaptics.medium()
            onAction(["action": "bid", "amount": .from(amount)])
        } label: {
            Text("\(amount)")
                .font(.system(size: 16, weight: .bold).monospacedDigit())
                .frame(maxWidth: .infinity)
                .frame(height: height)
        }
        .buttonStyle(FeltRaisedButtonStyle())
        .accessibilityLabel("Bid \(amount)")
    }

    @ViewBuilder
    private func moonActionControl(profile: TableLayoutProfile, highBidderName: String?) -> some View {
        if state.legal.canMoon {
            // Subordinated risky special bid so ordinary Pass clearly holds primacy
            Button {
                HouseHaptics.medium()
                onAction(["action": "moon"])
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "moon.stars")
                        .font(.caption.weight(.semibold))
                    Text("Shoot the Moon")
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .foregroundStyle(HousePalette.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: profile.isWide ? 42 : 40)
                .background(HousePalette.well.opacity(0.72), in: RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous)
                        .strokeBorder(HousePalette.hairlineStrong, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
        } else if state.auction.highBidMoon {
            HStack(spacing: 6) {
                Image(systemName: "moon.stars.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HousePalette.brass)
                Text("Moon")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(HousePalette.brass)
                if let bidder = highBidderName {
                    Text(bidder)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(HousePalette.brassInk)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(HousePalette.brass, in: Capsule())
                }
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: profile.isWide ? 42 : 40)
            .background(HousePalette.well.opacity(0.92), in: RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous))
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(HousePalette.brass)
                    .frame(height: 2.5)
            }
            .clipShape(RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous)
                    .strokeBorder(HousePalette.brass.opacity(0.45), lineWidth: 1)
            )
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
            let offSym = selectedTrump.sameColorPartner.symbol
            opts.append(PartnerOption(rankKey: "off_jack", title: "Off-Jack (J\(offSym))"))
            opts.append(PartnerOption(rankKey: "high_joker", title: "High Joker"))
            opts.append(PartnerOption(rankKey: "low_joker", title: "Low Joker"))
        }
        opts.append(PartnerOption(rankKey: "ten", title: "Ten"))
        opts.append(PartnerOption(rankKey: "three", title: "Three"))
        if pointsMode == "thirteen" {
            let offSym = selectedTrump.sameColorPartner.symbol
            opts.append(PartnerOption(rankKey: "off_three", title: "Off-Three (3\(offSym))"))
        }
        opts.append(PartnerOption(rankKey: "two", title: "Two"))
        opts.append(PartnerOption(rankKey: "alone", title: "Go Alone"))
        return opts
    }

    private func chooseTrumpPhaseContent(size: CGSize, profile: TableLayoutProfile) -> some View {
        VStack(spacing: profile.isLandscape ? 4 : 6) {
            tablePerimeter(profile: profile) {
                if state.legal.canChooseTrump {
                    ScrollView(showsIndicators: false) {
                        chooseTrumpPanel(profile: profile)
                            .padding(.vertical, 4)
                    }
                    .frame(maxWidth: profile.isLandscape ? 580 : (profile.isWide ? 540 : .infinity))
                } else {
                    FeltWell(cornerRadius: 16, padding: 16) {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkles")
                                .foregroundStyle(HousePalette.brass)
                            Text("Waiting for \(state.auction.highBidder ?? "bidder") to name trump")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(HousePalette.textPrimary)
                        }
                    }
                }
            }

            selfAnchorRow(
                profile: profile,
                turnBadge: state.legal.canChooseTrump
                    ? ("Name Trump", true)
                    : state.auction.highBidder.map { ("\($0) naming trump", false) },
                trailingText: nil
            )

            handDisplay(
                cards: Self.orderHand(state.yourHand, trump: state.legal.canChooseTrump ? selectedTrump : nil, prefs: prefs),
                width: size.width,
                profile: profile,
                interactiveIDs: [],
                selectedIDs: [],
                dimNonInteractive: false,
                previewTrump: state.legal.canChooseTrump ? selectedTrump : nil,
                onTapCard: nil
            )
            .padding(.bottom, profile.isLandscape ? 10 : 16)
        }
    }

    private func chooseTrumpPanel(profile: TableLayoutProfile) -> some View {
        let bidStr = state.auction.highBidMoon ? "Moon" : "Bid \(state.auction.highBid ?? 0)"
        let suitCols = Array(repeating: GridItem(.flexible(), spacing: 7), count: profile.isWide ? 4 : 2)
        let partnerCols = Array(repeating: GridItem(.flexible(), spacing: 6), count: profile.isWide ? 4 : 3)

        return FeltWell(cornerRadius: 18, padding: profile.isWide ? 16 : 12) {
            VStack(alignment: .leading, spacing: profile.isLandscape ? 10 : 11) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Name Trump")
                        .font(.system(size: profile.isWide ? 19 : 17, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)
                    Text(bidStr)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(HousePalette.brassInk)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(HousePalette.brass, in: Capsule())
                    Spacer(minLength: 4)
                }

                LazyVGrid(columns: suitCols, spacing: 7) {
                    ForEach(WireSuit.allCases, id: \.self) { suit in
                        let selected = selectedTrump == suit
                        Button {
                            HouseHaptics.selection()
                            selectedTrump = suit
                        } label: {
                            HStack(spacing: 6) {
                                suitGlyphBadge(suit, size: 13)
                                Text(suit.playingSuit.spokenName.capitalized)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(selected ? HousePalette.brassInk : HousePalette.textPrimary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 40)
                            .background(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(selected ? HousePalette.brass : HousePalette.raised)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(selected ? Color.white.opacity(0.35) : HousePalette.hairlineStrong, lineWidth: selected ? 1.5 : 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                if state.legal.callPartnerRequired {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Partner Card")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(HousePalette.brass)

                        LazyVGrid(columns: partnerCols, spacing: 5) {
                            ForEach(partnerOptions) { option in
                                let isPicked = selectedPartnerRank == option.rankKey
                                let inMyHand = playerHoldsPartnerCall(option.rankKey, trump: selectedTrump)
                                Button {
                                    HouseHaptics.selection()
                                    selectedPartnerRank = option.rankKey
                                } label: {
                                    VStack(spacing: 0.5) {
                                        Text(option.title)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(isPicked ? HousePalette.brassInk : (inMyHand ? HousePalette.textMuted : HousePalette.textPrimary))
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.78)
                                        if inMyHand {
                                            Text("In hand")
                                                .font(.system(size: 8.5, weight: .semibold))
                                                .foregroundStyle(isPicked ? HousePalette.brassInk.opacity(0.8) : HousePalette.textMuted)
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                    .frame(minHeight: 33)
                                    .padding(.horizontal, 4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .fill(
                                                isPicked
                                                    ? HousePalette.brass
                                                    : (inMyHand ? HousePalette.well.opacity(0.52) : HousePalette.raised.opacity(0.85))
                                            )
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .strokeBorder(
                                                isPicked
                                                    ? Color.white.opacity(0.3)
                                                    : (inMyHand ? HousePalette.hairline : HousePalette.hairlineStrong),
                                                style: inMyHand && !isPicked
                                                    ? StrokeStyle(lineWidth: 0.9, dash: [3, 2])
                                                    : StrokeStyle(lineWidth: 1)
                                            )
                                    )
                                    .opacity(inMyHand && !isPicked ? 0.62 : 1.0)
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
                    let suitName = selectedTrump.playingSuit.spokenName.capitalized
                    let confirmLabel: String = {
                        guard state.legal.callPartnerRequired else {
                            return "Confirm \(selectedTrump.symbol) \(suitName)"
                        }
                        if selectedPartnerRank == "alone" {
                            return "Confirm \(selectedTrump.symbol) \(suitName) · Go Alone"
                        }
                        let partnerTitle = partnerOptions.first(where: { $0.rankKey == selectedPartnerRank })?.title ?? "Partner"
                        return "Confirm \(selectedTrump.symbol) \(suitName) · Partner \(partnerTitle)"
                    }()
                    Text(confirmLabel)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                }
                .buttonStyle(BrassPrimaryButtonStyle())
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
            return "Discard non-trump before discarding trump."
        }

        let discardedNamedPoint = selectedCards.contains { Self.isNamedPointCard($0, trump: trump, mode: pointsMode) }
        let keptNonPointTrump = keptCards.contains {
            Self.isTrump($0, trump: trump, mode: pointsMode) && !Self.isNamedPointCard($0, trump: trump, mode: pointsMode)
        }
        if discardedNamedPoint && keptNonPointTrump {
            return "Discard non-point trump before point trump."
        }
        return nil
    }

    private func exchangePhaseContent(size: CGSize, profile: TableLayoutProfile) -> some View {
        let legal = state.legal
        let discardableSet = Set(legal.discardableCardIDs)
        let keepCount = legal.discardKeepCards ?? state.rules.keepCards
        let minD = legal.discardMinCards ?? 0
        let maxD = legal.discardMaxCards ?? minD
        let activeSelection = selectedDiscardIDs.intersection(discardableSet)
        let countValid = activeSelection.count >= minD && activeSelection.count <= maxD
        let ruleIssue = discardValidationMessage
        let canSubmit = legal.canDiscard && countValid && ruleIssue == nil

        return VStack(spacing: profile.isLandscape ? 6 : 8) {
            if legal.canDiscard {
                tablePerimeter(profile: profile) {
                    VStack(spacing: profile.isLandscape ? 8 : 10) {
                        FeltWell(cornerRadius: 15, padding: profile.isWide ? 12 : 10) {
                            VStack(spacing: 5) {
                                HStack(alignment: .center, spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        let heading: String = {
                                            if minD == 0 && maxD == 0 { return "Hand Ready" }
                                            if minD == 0 { return "Optional Discard" }
                                            if minD == maxD { return "Discard \(minD) \(minD == 1 ? "Card" : "Cards")" }
                                            return "Discard \(minD)–\(maxD) Cards"
                                        }()
                                        Text(heading)
                                            .font(.system(size: profile.isWide ? 17 : 15.5, weight: .bold, design: .serif))
                                            .foregroundStyle(HousePalette.textPrimary)

                                        let partnerNote: String? = {
                                            if state.goingAlone {
                                                return "Going alone"
                                            }
                                            if let called = state.calledPartnerLabel, !called.isEmpty {
                                                return "Partner: \(called)"
                                            }
                                            return nil
                                        }()
                                        let subParts: [String] = [
                                            "Keeping \(keepCount)",
                                            partnerNote,
                                        ].compactMap { $0 }
                                        Text(subParts.joined(separator: " · "))
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(HousePalette.textSecondary)
                                    }

                                    Spacer(minLength: 4)

                                    let countText = minD == maxD
                                        ? "\(activeSelection.count) / \(minD) to discard"
                                        : "\(activeSelection.count) / \(minD)–\(maxD) to discard"
                                    Text(countText)
                                        .font(.caption.weight(.bold).monospacedDigit())
                                        .foregroundStyle(countValid && ruleIssue == nil ? HousePalette.brassInk : HousePalette.brass)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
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
                                    let extra = activeSelection.count - maxD
                                    HStack(spacing: 5) {
                                        Image(systemName: "info.circle.fill")
                                            .font(.caption2)
                                        Text("Deselect \(extra) \(extra == 1 ? "card" : "cards")")
                                            .font(.caption.weight(.semibold))
                                    }
                                    .foregroundStyle(HousePalette.alertCoral)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                } else if legal.stockAvailableForDiscard > 0 && maxD > minD {
                                    Text("Stock: \(legal.stockAvailableForDiscard) left · toss extra non-trump to draw")
                                        .font(.caption)
                                        .foregroundStyle(HousePalette.textSecondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                        .frame(maxWidth: profile.isLandscape ? 580 : (profile.isWide ? 540 : .infinity))

                        ScrollView(showsIndicators: false) {
                            exchangeCardGrid(
                                cards: orderedHand,
                                width: size.width,
                                profile: profile,
                                discardableSet: discardableSet,
                                selectedSet: activeSelection
                            )
                            .padding(.vertical, 12)
                        }
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        HouseHaptics.light()
                        autoSelectWeakestDiscards(minDiscard: minD, discardableSet: discardableSet)
                    } label: {
                        Text("Pick Weakest")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 48)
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
                        Text(activeSelection.isEmpty && minD == 0 ? "Keep All" : "Discard (\(activeSelection.count))")
                    }
                    .buttonStyle(BrassPrimaryButtonStyle())
                    .disabled(!canSubmit)
                }
                .padding(.horizontal, profile.isCompact ? 12 : 24)
                .padding(.bottom, profile.isCompact ? 12 : 16)
                .frame(maxWidth: profile.isWide ? 540 : .infinity)
            } else {
                tablePerimeter(profile: profile) {
                    FeltWell(cornerRadius: 16, padding: 14) {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(HousePalette.liveEmerald)
                            Text("Hand set · Waiting on table")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(HousePalette.textPrimary)
                        }
                    }
                }

                selfAnchorRow(profile: profile, trailingText: "\(orderedHand.count) cards")

                handDisplay(
                    cards: orderedHand,
                    width: size.width,
                    profile: profile,
                    interactiveIDs: [],
                    selectedIDs: [],
                    dimNonInteractive: false,
                    onTapCard: nil
                )
                .padding(.bottom, profile.isLandscape ? 10 : 16)
            }
        }
    }

    private func exchangeCardGrid(
        cards: [WireCard],
        width: CGFloat,
        profile: TableLayoutProfile,
        discardableSet: Set<UInt32>,
        selectedSet: Set<UInt32>
    ) -> some View {
        let cardSize: PlayingCardView.CardSize = (profile.isLandscape && cards.count <= 12) ? .hand : .table
        let perRow = profile.isLandscape ? min(cards.count, 7) : (profile.isWide ? min(cards.count, 6) : (cards.count > 12 ? 6 : min(max(cards.count, 1), 5)))
        let rows = chunked(cards, size: max(1, perRow))
        let rowWidth = profile.isLandscape
            ? min(width - 360, 740)
            : (profile.isWide ? min(width - 280, 520) : width - 44)

        return VStack(spacing: 14) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, rowCards in
                overlappingCardRow(
                    cards: rowCards,
                    availableWidth: max(220, rowWidth),
                    cardSize: cardSize,
                    interactiveIDs: discardableSet,
                    selectedIDs: selectedSet,
                    dimNonInteractive: false,
                    trump: state.trump,
                    showDiscardCheck: true,
                    extraPlayableLift: 0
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
    }

    // MARK: - Phase 5: Play Tricks (Spatial Trick Formation + On-Card Suit-Colored Trump Badges)

    private func playPhaseContent(size: CGSize, profile: TableLayoutProfile) -> some View {
        let playableSet = Set(state.legal.playableCardIDs)
        let isMyTurn = !playableSet.isEmpty

        return VStack(spacing: profile.isLandscape ? 4 : 6) {
            tablePerimeter(profile: profile) {
                spatialTrickArena(profile: profile)
            }

            selfAnchorRow(
                profile: profile,
                turnBadge: tersePlayTurnBadge(isMyTurn: isMyTurn)
            )

            handDisplay(
                cards: orderedHand,
                width: size.width,
                profile: profile,
                interactiveIDs: playableSet,
                selectedIDs: [],
                dimNonInteractive: isMyTurn,
                extraPlayableLift: -5,
                onTapCard: { card in
                    guard playableSet.contains(card.id) else { return }
                    HouseHaptics.medium()
                    onAction(["action": "play_card", "card_id": .from(card.id)])
                }
            )
            .padding(.bottom, profile.isLandscape ? 10 : 16)
        }
    }

    /// Terse 2–4 word play prompt paired cleanly beside `SelfSeatAnchorRow`.
    private func tersePlayTurnBadge(isMyTurn: Bool) -> (text: String, isActionable: Bool) {
        if isMyTurn {
            if let led = currentLedSuit, let trump = state.trump {
                let playableSet = Set(state.legal.playableCardIDs)
                let playableCards = state.yourHand.filter { playableSet.contains($0.id) }
                let hasLedSuit = playableCards.contains { Self.effectiveSuit($0, trump: trump, mode: pointsMode) == led }
                if !hasLedSuit {
                    return ("Your turn", true)
                }
                return ("Follow \(led.symbol)", true)
            }
            return ("Your lead", true)
        }
        let waiting = snapshot.activeSeats.first ?? "table"
        return ("Waiting for \(waiting)", false)
    }

    /// Spatial trick layout placing each played card toward the player who played it,
    /// with zero overlapping ranks, brass winner glow, suit-colored on-card trump badges,
    /// and a crisp speaker name pill under each card.
    private func spatialTrickArena(profile: TableLayoutProfile) -> some View {
        let winnerID = winningTrickPlayID
        let opponents = opponentSeats

        return GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let cardSize: PlayingCardView.CardSize = profile.isCompact ? .crest : .table
            let cardW = estimatedCardWidth(for: cardSize)
            let cardH = cardW * 1.40 + 22 // card + speaker pill footprint

            ZStack {
                if state.currentTrick.isEmpty {
                    VStack(spacing: 5) {
                        if let last = state.lastTrick {
                            let winCard = last.plays.first(where: { $0.seat == last.winner })?.card.shortLabel ?? ""
                            let winnerName = last.winner == seatID ? "You" : last.winner
                            Text("Last trick · \(winnerName)\(winCard.isEmpty ? "" : " (\(winCard))")")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(HousePalette.textSecondary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(HousePalette.well.opacity(0.76), in: Capsule())
                        } else if let trump = state.trump {
                            HStack(spacing: 6) {
                                suitGlyphBadge(trump, size: 13)
                                Text("\(trump.playingSuit.spokenName.capitalized) Trump")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(HousePalette.textPrimary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(HousePalette.well.opacity(0.72), in: Capsule())
                        }

                        if let called = state.calledPartnerLabel, !called.isEmpty, !state.partnerRevealed {
                            Text("Partner card: \(called)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(HousePalette.textMuted)
                        }
                    }
                } else {
                    ForEach(state.currentTrick) { play in
                        let isWinning = (play.id == winnerID)
                        let offset = spatialTrickOffset(
                            for: play.seat,
                            opponents: opponents,
                            arenaSize: CGSize(width: w, height: h),
                            cardFootprint: CGSize(width: cardW, height: cardH),
                            profile: profile
                        )
                        let trumpSuitForBadge: WireSuit? = {
                            guard let trump = state.trump,
                                  Self.isSpecialTrump(play.card, trump: trump, mode: pointsMode)
                            else { return nil }
                            return trump
                        }()

                        VStack(spacing: 4) {
                            PlayingCardView(
                                card: play.card.toPitchCard(),
                                prefs: prefs,
                                size: cardSize,
                                isWinnerHighlighted: isWinning
                            )
                            .overlay(alignment: .top) {
                                if let trumpSuit = trumpSuitForBadge {
                                    trumpBadgePill(trump: trumpSuit, compact: cardSize == .crest)
                                        .offset(y: -8)
                                        .allowsHitTesting(false)
                                }
                            }

                            Text(play.seat == seatID ? "You" : play.seat)
                                .font(.system(size: profile.isCompact ? 10.5 : 12, weight: isWinning ? .bold : .semibold))
                                .foregroundStyle(isWinning ? HousePalette.brass : HousePalette.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                                .shadow(color: Color.black.opacity(0.45), radius: 2, y: 1)
                        }
                        .offset(x: offset.width, y: offset.height)
                    }
                }
            }
            .frame(width: w, height: h)
        }
        .frame(minHeight: profile.isCompact ? 226 : (profile.isLandscape ? 250 : 280))
    }

    /// Computes non-overlapping spatial coordinates toward each seated player's table position.
    private func spatialTrickOffset(
        for seat: String,
        opponents: [String],
        arenaSize: CGSize,
        cardFootprint: CGSize,
        profile: TableLayoutProfile
    ) -> CGSize {
        let maxX = max(24, (arenaSize.width - cardFootprint.width) * 0.5 - 8)
        let maxY = max(24, (arenaSize.height - cardFootprint.height) * 0.5 - 6)

        func clamped(_ x: CGFloat, _ y: CGFloat) -> CGSize {
            CGSize(
                width: min(maxX, max(-maxX, x)),
                height: min(maxY, max(-maxY, y))
            )
        }

        // Bottom: Your played card
        if seat == seatID {
            let bottomY = min(maxY, cardFootprint.height * (profile.isCompact ? 0.82 : 0.90))
            return clamped(0, bottomY)
        }

        guard let oppIdx = opponents.firstIndex(of: seat) else {
            return .zero
        }

        switch opponents.count {
        case 4:
            // 5-handed Pitch pentagon: tighter centered grouping while preserving directional seat cues
            let topX = max(cardFootprint.width * 0.64, min(maxX * 0.38, profile.isLandscape ? 74 : (profile.isWide ? 66 : 48)))
            let topY = -min(maxY, cardFootprint.height * (profile.isCompact ? 0.66 : 0.70))
            let sideX = max(cardFootprint.width * 1.22, min(maxX * 0.70, profile.isLandscape ? 138 : (profile.isWide ? 122 : 92)))
            let sideY = min(maxY * 0.14, profile.isCompact ? 8 : 12)

            switch oppIdx {
            case 0: return clamped(-sideX, sideY)    // Grandpa (Left)
            case 1: return clamped(-topX, topY)      // May (Top-Left)
            case 2: return clamped(topX, topY)       // Frank (Top-Right)
            case 3: return clamped(sideX, sideY)     // Jo (Right)
            default: return .zero
            }

        case 3:
            // 4-handed diamond: Left, Top, Right, Bottom
            let sideX = max(cardFootprint.width * 1.15, min(maxX * 0.78, profile.isWide ? 148 : 96))
            let topY = -min(maxY, cardFootprint.height * 0.82)
            switch oppIdx {
            case 0: return clamped(-sideX, 0)
            case 1: return clamped(0, topY)
            case 2: return clamped(sideX, 0)
            default: return .zero
            }

        case 5:
            // 6-handed hexagon: Left-Low, Left-High, Top, Right-High, Right-Low, Bottom
            let sideX = max(cardFootprint.width * 1.35, min(maxX * 0.88, profile.isWide ? 176 : 108))
            let topY = -min(maxY, cardFootprint.height * 0.88)
            let highY = -min(maxY * 0.44, cardFootprint.height * 0.36)
            let lowY = min(maxY * 0.44, cardFootprint.height * 0.36)
            switch oppIdx {
            case 0: return clamped(-sideX, lowY)
            case 1: return clamped(-sideX, highY)
            case 2: return clamped(0, topY)
            case 3: return clamped(sideX, highY)
            case 4: return clamped(sideX, lowY)
            default: return .zero
            }

        default:
            let angle = (Double(oppIdx) / Double(max(1, opponents.count))) * .pi - .pi
            return clamped(CGFloat(cos(angle)) * maxX * 0.7, CGFloat(sin(angle)) * maxY * 0.7)
        }
    }

    // MARK: - Hand Display (Responsive Rows + Suit-Colored On-Card Trump Badges)

    private func handDisplay(
        cards: [WireCard],
        width: CGFloat,
        profile: TableLayoutProfile,
        interactiveIDs: Set<UInt32>,
        selectedIDs: Set<UInt32>,
        dimNonInteractive: Bool,
        previewTrump: WireSuit? = nil,
        extraPlayableLift: CGFloat = 0,
        onTapCard: ((WireCard) -> Void)?
    ) -> some View {
        let effectiveTrump = previewTrump ?? state.trump
        let usableWidth: CGFloat = {
            if profile.isLandscape { return min(width - 48, 960) }
            if profile.isWide { return min(width - 48, 760) }
            return width - 20
        }()

        return Group {
            if profile.isCompact && cards.count > 7 {
                let split = (cards.count + 1) / 2
                let topRow = Array(cards.prefix(split))
                let bottomRow = Array(cards.dropFirst(split))
                VStack(spacing: -14) {
                    overlappingCardRow(
                        cards: topRow,
                        availableWidth: usableWidth,
                        cardSize: .table,
                        interactiveIDs: interactiveIDs,
                        selectedIDs: selectedIDs,
                        dimNonInteractive: dimNonInteractive,
                        trump: effectiveTrump,
                        showDiscardCheck: false,
                        extraPlayableLift: extraPlayableLift,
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
                        extraPlayableLift: extraPlayableLift,
                        onTapCard: onTapCard
                    )
                }
            } else {
                let size: PlayingCardView.CardSize = (cards.count <= 6 || profile.isWide) ? .hand : .table
                overlappingCardRow(
                    cards: cards,
                    availableWidth: usableWidth,
                    cardSize: size,
                    interactiveIDs: interactiveIDs,
                    selectedIDs: selectedIDs,
                    dimNonInteractive: dimNonInteractive,
                    trump: effectiveTrump,
                    showDiscardCheck: false,
                    extraPlayableLift: extraPlayableLift,
                    onTapCard: onTapCard
                )
            }
        }
        .padding(.top, 14)
        .padding(.bottom, 6)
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
        extraPlayableLift: CGFloat,
        onTapCard: ((WireCard) -> Void)?
    ) -> some View {
        let cardW = estimatedCardWidth(for: cardSize)
        let count = max(1, cards.count)
        let spacing: CGFloat = {
            guard count > 1 else { return 0 }
            let naturalGap: CGFloat = 7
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
                let extraLift: CGFloat = (isPlayable && !isSelected) ? extraPlayableLift : 0
                let trumpSuitForBadge: WireSuit? = {
                    guard let trump, Self.isSpecialTrump(card, trump: trump, mode: pointsMode) else { return nil }
                    return trump
                }()
                let badgeYOffset = cardVerticalOffset(
                    isPlayable: isPlayable,
                    isDimmed: isDimmed,
                    isSelected: isSelected,
                    idlePlayableLift: showDiscardCheck ? 0 : -5
                )

                PlayingCardView(
                    card: card.toPitchCard(),
                    prefs: prefs,
                    size: cardSize,
                    isPlayable: isPlayable,
                    isDimmed: isDimmed,
                    isSelected: isSelected,
                    idlePlayableLift: showDiscardCheck ? 0 : -5,
                    action: onTapCard.map { handler in { handler(card) } }
                )
                .overlay(alignment: .top) {
                    if let trumpSuit = trumpSuitForBadge {
                        trumpBadgePill(trump: trumpSuit, compact: cardSize == .crest || cardSize == .mini)
                            .offset(y: badgeYOffset - 8)
                            .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .bottom) {
                    if showDiscardCheck && isSelected {
                        Text("DROP")
                            .font(.system(size: 8, weight: .heavy))
                            .foregroundStyle(HousePalette.cardIvory)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(HousePalette.alertCoral, in: Capsule())
                            .overlay(Capsule().strokeBorder(HousePalette.cardIvory.opacity(0.35), lineWidth: 0.6))
                            .shadow(color: Color.black.opacity(0.35), radius: 2, y: 1)
                            .offset(y: badgeYOffset + 8)
                            .allowsHitTesting(false)
                    } else if showDiscardCheck && !isPlayable {
                        HStack(spacing: 2) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 6.5, weight: .bold))
                            Text("KEPT")
                                .font(.system(size: 7.5, weight: .heavy))
                        }
                        .foregroundStyle(HousePalette.brassInk)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 2)
                        .background(HousePalette.brass, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.32), lineWidth: 0.6))
                        .shadow(color: Color.black.opacity(0.35), radius: 2, y: 1)
                        .offset(y: badgeYOffset + 8)
                        .allowsHitTesting(false)
                    }
                }
                .offset(y: extraLift)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// Suit-colored on-card badge (`♥ TRUMP`, `♦ TRUMP`, etc.) so Off-Jack, Off-Three, and Jokers
    /// directly show their effective trump suit without prose banners.
    private func trumpBadgePill(trump: WireSuit, compact: Bool) -> some View {
        let suitFill = HousePalette.suitColor(for: trump.playingSuit, highContrast: prefs.highContrast)
        return HStack(spacing: compact ? 1.5 : 2) {
            Image(systemName: trump.playingSuit.sfSymbolName)
                .font(.system(size: compact ? 6.5 : 7.5, weight: .bold))
            Text("TRUMP")
                .font(.system(size: compact ? 6.5 : 7.5, weight: .black))
                .tracking(0.25)
        }
        .foregroundStyle(HousePalette.cardIvory)
        .padding(.horizontal, compact ? 3.5 : 4.5)
        .padding(.vertical, compact ? 1.5 : 2)
        .background(suitFill, in: Capsule())
        .overlay(Capsule().strokeBorder(HousePalette.cardIvory.opacity(0.45), lineWidth: 0.6))
        .shadow(color: Color.black.opacity(0.28), radius: 1.5, y: 0.5)
    }

    // MARK: - Phase 6: 13-Point Hand Summary Ledger

    private func handSummaryContent(profile: TableLayoutProfile) -> some View {
        VStack(spacing: profile.isCompact ? 6 : 8) {
            // Keep family video seats visible between hands so conversation stays continuous.
            if !opponentSeats.isEmpty {
                HStack(alignment: .top, spacing: profile.isCompact ? 10 : 22) {
                    ForEach(opponentSeats, id: \.self) { seat in
                        TableSeatPod(
                            name: seat,
                            videoState: presence.videoState(for: seat),
                            seatID: seat,
                            stat: "\(snapshot.scores[seat] ?? 0) pts",
                            isDealer: state.dealer == seat,
                            compact: true,
                            horizontalCompact: profile.isCompact
                        )
                    }
                }
                .padding(.horizontal, profile.isCompact ? 8 : 20)
            }

            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    if let winner = state.winner {
                        FeltWell(cornerRadius: 18, padding: 16) {
                            VStack(spacing: 6) {
                                Image(systemName: "trophy.fill")
                                    .font(.title)
                                    .foregroundStyle(HousePalette.brass)
                                Text(winner == seatID ? "You Won the Game!" : "\(winner) Wins the Game!")
                                    .font(.system(size: 22, weight: .bold, design: .serif))
                                    .foregroundStyle(HousePalette.textPrimary)
                                Text("Target score \(state.rules.targetScore) reached.")
                                    .font(.subheadline)
                                    .foregroundStyle(HousePalette.textSecondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }

                    if let ledger = state.lastLedger {
                        FeltWell(cornerRadius: 18, padding: profile.isWide ? 16 : 14) {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(alignment: .center, spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Hand \(ledger.handNumber) Ledger")
                                            .font(.system(size: 19, weight: .bold, design: .serif))
                                            .foregroundStyle(HousePalette.textPrimary)
                                        let bidTxt = ledger.bidMoon ? "Moon" : "\(ledger.bidAmount)"
                                        let teamNote: String = ledger.goingAlone
                                            ? " · Going alone"
                                            : (ledger.partner.map { " · with \($0)" } ?? "")
                                        Text("\(ledger.highBidder) bid \(bidTxt) in \(ledger.trump.symbol) \(ledger.trump.playingSuit.spokenName.capitalized)\(teamNote)")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(HousePalette.textSecondary)
                                    }

                                    Spacer(minLength: 4)

                                    HStack(spacing: 4) {
                                        Image(systemName: ledger.bidMade ? "checkmark.circle.fill" : "xmark.circle.fill")
                                            .font(.subheadline.weight(.bold))
                                        Text(ledger.bidMade ? "Bid Made" : "Bid Set")
                                            .font(.subheadline.weight(.bold))
                                    }
                                    .foregroundStyle(ledger.bidMade ? HousePalette.liveEmerald : HousePalette.alertCoral)
                                }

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

                                VStack(alignment: .leading, spacing: 5) {
                                    Text("\(ledger.totalAwardedPoints)-Point Breakdown")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(HousePalette.textMuted)
                                        .textCase(.uppercase)

                                    if profile.isWide {
                                        LazyVGrid(
                                            columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)],
                                            spacing: 4
                                        ) {
                                            ForEach(Array(ledger.awards.enumerated()), id: \.offset) { _, award in
                                                ledgerAwardRow(award)
                                            }
                                        }
                                    } else {
                                        ForEach(Array(ledger.awards.enumerated()), id: \.offset) { _, award in
                                            ledgerAwardRow(award)
                                            if award != ledger.awards.last {
                                                Divider().overlay(HousePalette.hairline)
                                            }
                                        }
                                    }
                                }

                                Divider().overlay(HousePalette.hairlineStrong)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Table Standings (to \(state.rules.targetScore))")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(HousePalette.textMuted)
                                        .textCase(.uppercase)

                                    ForEach(state.seats, id: \.self) { seat in
                                        let delta = ledger.scoreDeltas[seat] ?? 0
                                        let total = ledger.cumulativeScores[seat] ?? snapshot.scores[seat] ?? 0
                                        HStack {
                                            Text(displaySeatLabel(seat))
                                                .font(.subheadline.weight(seat == seatID ? .bold : .medium))
                                                .foregroundStyle(seat == seatID ? HousePalette.brass : HousePalette.textPrimary)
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
                }
                .padding(.horizontal, profile.isWide ? 24 : 14)
                .padding(.bottom, 10)
                .frame(maxWidth: profile.isWide ? 660 : 580)
                .frame(maxWidth: .infinity)
            }
            .frame(maxHeight: .infinity)

            if state.legal.canNextHand && !snapshot.finished {
                Button {
                    HouseHaptics.medium()
                    onAction(["action": "next_hand"])
                } label: {
                    Text("Deal Next Hand")
                }
                .buttonStyle(BrassPrimaryButtonStyle())
                .frame(maxWidth: 420)
                .padding(.horizontal, profile.isCompact ? 16 : 24)
                .padding(.bottom, profile.isCompact ? 12 : 16)
            }
        }
    }

    private func ledgerAwardRow(_ award: PitchPointAwardWire) -> some View {
        HStack(spacing: 6) {
            Text(award.label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(HousePalette.textPrimary)
                .lineLimit(1)
            if let card = award.card {
                Text(card.shortLabel)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(HousePalette.brass)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(HousePalette.raised, in: Capsule())
            }
            Spacer(minLength: 4)
            if let wonBy = award.wonBy {
                Text(wonBy == seatID ? "You" : wonBy)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(HousePalette.textSecondary)
            }
            Text("+\(award.points)")
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(HousePalette.brass)
                .frame(minWidth: 24, alignment: .trailing)
        }
        .padding(.vertical, 2)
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

    private func fallbackPhaseContent(profile: TableLayoutProfile) -> some View {
        tablePerimeter(profile: profile) {
            FeltWell {
                Text(snapshot.summary)
                    .font(.subheadline)
                    .foregroundStyle(HousePalette.textPrimary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 16)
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
                                        if state.dealer == seat {
                                            DealerPuckView(size: 15)
                                        }
                                        Text(displaySeatLabel(seat))
                                            .font(.subheadline.weight(seat == seatID ? .bold : .semibold))
                                            .foregroundStyle(seat == seatID ? HousePalette.brass : HousePalette.textPrimary)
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

    private func roleBadge(_ text: String, fill: Color, ink: Color) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(ink)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(fill, in: Capsule())
    }

    private func suitGlyphBadge(_ suit: WireSuit, size: CGFloat) -> some View {
        let color = HousePalette.suitColor(for: suit.playingSuit, highContrast: prefs.highContrast)
        return Image(systemName: suit.playingSuit.sfSymbolName)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(color)
            .frame(width: size + 8, height: size + 8)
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

    private func cardVerticalOffset(isPlayable: Bool, isDimmed: Bool, isSelected: Bool, idlePlayableLift: CGFloat = -5) -> CGFloat {
        if isSelected { return -16 }
        if isDimmed { return 11 }
        if isPlayable { return idlePlayableLift }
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
