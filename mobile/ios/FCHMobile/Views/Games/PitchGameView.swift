import SwiftUI
import FCHMobileCore

/// Phase 2 Sunday Parlor Arc — Pitch (54-card 13-point / 10-point / 3-point).
/// Full-bleed radial parlor baize, clockwise family video ring, symmetric 4:3 Self-Chair wearing
/// the ONE exclusive `#F4B942` Turn Beacon, Bicycle/Kem Jumbo-Index central hand fan in exact
/// 17-card Pitch order, pre-trump candidate-suit preview, and private 2-tier 18-card exchange.
struct PitchGameView: View {
    let snapshot: SeatViewSnapshot
    let state: PitchSeatState
    let seatID: String
    let isSolo: Bool
    let presence: TablePresenceContext
    let prefs: PersonalPrefs
    let onAction: (JSONValue) -> Void

    @State private var previewTrump: WireSuit? = nil
    @State private var selectedTrump: WireSuit = .hearts
    // Golden — see FOR-GOLDEN/README.md at the repo root for the default ace and Q♦ → Q♥ self-call. Remove this note and the pack after reading.
    @State private var selectedPartnerRank: String = "ace"
    @State private var selectedDiscardIDs: Set<UInt32> = []
    @State private var inspectedCardID: UInt32? = nil
    @State private var showScoreSheet = false
    @State private var showLastTrickSheet = false
    @State private var autoPreselectedHand: Int = -1

    private var pointsMode: String { state.rules.pointsMode }
    private var maxBidPoints: Int { state.rules.maxBid }
    private var myScore: Int { snapshot.scores[seatID] ?? 0 }

    /// Opponents ordered clockwise starting to your left (Grandpa → May → Frank → Jo).
    private var clockwiseOpponents: [String] {
        guard let myIdx = state.seats.firstIndex(of: seatID) else {
            return state.seats.filter { $0 != seatID }
        }
        var ordered: [String] = []
        for step in 1..<state.seats.count {
            ordered.append(state.seats[(myIdx + step) % state.seats.count])
        }
        return ordered
    }

    private var isMyTurn: Bool {
        snapshot.activeSeats.contains(seatID)
    }

    private var activeTurnLabel: String {
        switch snapshot.phase {
        case "cut": return "CUT"
        case "auction": return "BIDDING"
        case "choose_trump", "choose_trump_and_partner": return "TRUMP"
        case "exchange": return "DISCARD"
        case "play": return "PLAYING"
        default: return "TURN"
        }
    }

    private var myTurnLabel: String {
        switch snapshot.phase {
        case "cut": return "YOUR CUT"
        case "auction": return "YOUR BID"
        case "choose_trump", "choose_trump_and_partner": return "NAME TRUMP"
        case "exchange": return "DISCARD"
        case "play": return "YOUR TURN"
        default: return "YOUR TURN"
        }
    }

    private var activeSortTrump: WireSuit? {
        if let declared = state.trump { return declared }
        if (snapshot.phase == "choose_trump" || snapshot.phase == "choose_trump_and_partner") && state.legal.canChooseTrump {
            return selectedTrump
        }
        return previewTrump
    }

    private var orderedHand: [OrderedHandCard] {
        CardHandOrdering.orderPitchHand(
            state.yourHand,
            trump: activeSortTrump,
            pointsMode: pointsMode
        )
    }

    private var exchangePartition: PitchExchangePartition {
        CardHandOrdering.pitchExchangePartition(
            state.yourHand,
            trump: state.trump,
            pointsMode: pointsMode
        )
    }

    private var discardableIDSet: Set<UInt32> {
        Set(state.legal.discardableCardIDs)
    }

    private var mandatoryKeeperIDs: Set<UInt32> {
        guard snapshot.phase == "exchange" && state.legal.canDiscard else { return [] }
        return Set(state.yourHand.map(\.id)).subtracting(discardableIDSet)
    }

    private var requiredMinDiscard: Int {
        state.legal.discardMinCards ?? max(0, state.yourHand.count - state.rules.keepCards)
    }

    private var requiredMaxDiscard: Int {
        state.legal.discardMaxCards ?? state.legal.discardableCardIDs.count
    }

    private var effectiveDiscardIDs: Set<UInt32> {
        if snapshot.phase == "exchange" && state.legal.canDiscard && autoPreselectedHand != state.handNumber && selectedDiscardIDs.isEmpty {
            return computeDefaultOffSuitDiscards()
        }
        return selectedDiscardIDs
    }

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            ZStack {
                VStack(spacing: 0) {
                    floatingTableStatus(profile: profile)

                    if let rewind = state.pendingRewind {
                        rewindBanner(rewind, profile: profile)
                            .padding(.horizontal, profile.isWide ? 24 : 12)
                            .padding(.top, 4)
                    }

                    switch snapshot.phase {
                    case "hand_summary", "game_over":
                        summaryPhase(size: geo.size, profile: profile)
                    default:
                        activeTablePhase(size: geo.size, profile: profile)
                    }
                }
            }
        }
        .onChange(of: snapshot.phase) { _, newPhase in
            inspectedCardID = nil
            if newPhase == "exchange" {
                autoPrestageOffSuitDiscards()
            } else {
                selectedDiscardIDs.removeAll()
                if newPhase == "play" {
                    previewTrump = nil
                }
            }
        }
        .onChange(of: state.handNumber) { _, _ in
            previewTrump = nil
            selectedDiscardIDs.removeAll()
            inspectedCardID = nil
            autoPreselectedHand = -1
        }
        .onAppear {
            if snapshot.phase == "exchange" {
                autoPrestageOffSuitDiscards()
            }
            if snapshot.phase == "choose_trump" || snapshot.phase == "choose_trump_and_partner" {
                selectedTrump = strongestSuitInHand()
            }
        }
        .sheet(isPresented: $showScoreSheet) {
            PitchScoreboardSheet(state: state, scores: snapshot.scores, seatID: seatID)
                .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showLastTrickSheet) {
            if let last = state.lastTrick {
                PitchLastTrickSheet(trick: last, prefs: prefs)
                    .preferredColorScheme(.dark)
            }
        }
    }

    // MARK: - Quiet Floating Table Status Bar (Borderless Passive Metadata + Capsule Buttons Only!)

    private func floatingTableStatus(profile: TableLayoutProfile) -> some View {
        HStack(spacing: 8) {
            // Passive contract / hand metadata rendered borderless on felt (only clickable buttons wear capsules!)
            if let trump = state.trump {
                HStack(spacing: 6) {
                    HStack(spacing: 4) {
                        Image(systemName: trump.playingSuit.sfSymbolName)
                            .font(.system(size: profile.isCompact ? 12.5 : 14, weight: .bold))
                            .foregroundStyle(
                                trump.isRed
                                    ? Color(red: 245.0 / 255.0, green: 124.0 / 255.0, blue: 132.0 / 255.0)
                                    : HousePalette.textPrimary
                            )
                        Text(trump.playingSuit.spokenName.capitalized)
                            .font(.system(size: profile.isCompact ? 12.5 : 14, weight: .bold))
                            .foregroundStyle(HousePalette.textPrimary)
                    }

                    if let highBid = state.auction.highBid {
                        Text("·")
                            .foregroundStyle(HousePalette.textMuted)
                        Text(state.auction.highBidMoon ? "Moon" : "Bid \(highBid)")
                            .font(.system(size: profile.isCompact ? 12 : 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(HousePalette.textSecondary)
                    }

                    if state.goingAlone {
                        Text("· Alone")
                            .font(.system(size: profile.isCompact ? 12 : 13, weight: .semibold))
                            .foregroundStyle(HousePalette.textSecondary)
                    } else if let called = state.calledPartnerLabel, !called.isEmpty {
                        let labeled = called.lowercased().hasPrefix("partner") ? called : "Partner \(called)"
                        Text("· \(labeled)")
                            .font(.system(size: profile.isCompact ? 12 : 13, weight: .semibold))
                            .foregroundStyle(state.partnerRevealed ? HousePalette.liveEmerald : HousePalette.textSecondary)
                            .lineLimit(1)
                    }
                }
                .padding(.leading, 2)
            } else {
                Text("Hand \(state.handNumber)")
                    .font(.system(size: profile.isCompact ? 12 : 13.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(HousePalette.textSecondary)
                    .padding(.leading, 2)
            }

            Spacer(minLength: 6)

            if state.lastTrick != nil && snapshot.phase == "play" {
                Button {
                    HouseHaptics.light()
                    showLastTrickSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 11, weight: .semibold))
                        if profile.isWide {
                            Text("Last Trick")
                                .font(.caption.weight(.semibold))
                        }
                    }
                    .foregroundStyle(HousePalette.textSecondary)
                    .padding(.horizontal, profile.isWide ? 10 : 9)
                    .frame(height: profile.isCompact ? 30 : 34)
                    .background(HousePalette.chromeBg, in: Capsule(style: .circular))
                    .overlay(Capsule(style: .circular).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            if state.legal.canProposeRewind && state.pendingRewind == nil && profile.isWide {
                Button {
                    HouseHaptics.light()
                    onAction(["action": "propose_rewind"])
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Undo")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(HousePalette.textSecondary)
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(HousePalette.chromeBg, in: Capsule(style: .circular))
                    .overlay(Capsule(style: .circular).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            TableScorePill(
                text: "Score \(myScore)",
                compact: profile.isCompact,
                action: { showScoreSheet = true }
            )
        }
        .padding(.horizontal, profile.isWide ? 18 : 12)
        .padding(.top, 2)
        .padding(.bottom, 4)
    }

    // MARK: - Full-Bleed Sunday Parlor Ring + Center Felt + Bottom Player Dock

    private func activeTablePhase(size: CGSize, profile: TableLayoutProfile) -> some View {
        VStack(spacing: 0) {
            // Opponent Arc + Center Felt Stage (Full-bleed baize — zero inner box!)
            parlorArena(size: size, profile: profile)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Bottom Player Dock (Symmetric 4:3 Self-Chair + Tight Central Jumbo Fan / 2-Tier Exchange)
            bottomPlayerDock(size: size, profile: profile)
                .padding(.bottom, profile.isLandscape ? 20 : (profile.isWide ? 18 : 8))
        }
    }

    @ViewBuilder
    private func parlorArena(size: CGSize, profile: TableLayoutProfile) -> some View {
        let opps = clockwiseOpponents
        if profile.isCompact {
            // Mobile Portrait (<500pt): Balanced top arc (May & Frank across top, Grandpa & Jo wide on
            // outer shoulders) so the central Auction / Exchange / Trick stage gets full generous width!
            VStack(spacing: 6) {
                if opps.count >= 4 {
                    HStack(spacing: 28) {
                        opponentPod(opps[1], direction: .down, placement: .below, compact: true)
                        opponentPod(opps[2], direction: .down, placement: .below, compact: true)
                    }
                    .padding(.top, 2)

                    HStack(alignment: .top) {
                        opponentPod(opps[0], direction: .trailing, placement: .below, compact: true)
                        Spacer(minLength: 16)
                        opponentPod(opps[3], direction: .leading, placement: .below, compact: true)
                    }
                    .padding(.horizontal, 16)

                    Spacer(minLength: 2)
                    centerFeltStage(size: size, profile: profile)
                        .padding(.horizontal, 12)
                    Spacer(minLength: 2)
                } else {
                    HStack(spacing: 14) {
                        ForEach(opps, id: \.self) { opp in
                            opponentPod(opp, direction: .down, placement: .below, compact: true)
                        }
                    }
                    .padding(.top, 2)
                    Spacer(minLength: 4)
                    centerFeltStage(size: size, profile: profile)
                        .padding(.horizontal, 12)
                    Spacer(minLength: 4)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // iPad Portrait & Landscape: Authentic Parlor Arc — May & Frank across top, Grandpa left, Jo right
            VStack(spacing: profile.isLandscape ? 4 : 10) {
                if opps.count >= 4 {
                    HStack(spacing: profile.isLandscape ? 120 : 68) {
                        opponentPod(opps[1], direction: .down, placement: .below, compact: false)
                        opponentPod(opps[2], direction: .down, placement: .below, compact: false)
                    }
                    .padding(.top, profile.isLandscape ? 2 : 8)

                    HStack(alignment: .center, spacing: 12) {
                        opponentPod(opps[0], direction: .trailing, placement: .below, compact: false)
                            .padding(.leading, profile.isLandscape ? 22 : 12)

                        Spacer(minLength: 10)
                        centerFeltStage(size: size, profile: profile)
                            .layoutPriority(1)
                        Spacer(minLength: 10)

                        opponentPod(opps[3], direction: .leading, placement: .below, compact: false)
                            .padding(.trailing, profile.isLandscape ? 22 : 12)
                    }
                    .frame(maxHeight: .infinity)
                } else {
                    HStack(spacing: 48) {
                        ForEach(opps, id: \.self) { opp in
                            opponentPod(opp, direction: .down, placement: .below, compact: false)
                        }
                    }
                    .padding(.top, 6)
                    Spacer(minLength: 8)
                    centerFeltStage(size: size, profile: profile)
                    Spacer(minLength: 8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func opponentPod(
        _ opp: String,
        direction: BeaconLightDirection,
        placement: SeatCalloutPlacement,
        compact: Bool,
        horizontalCompact: Bool = false
    ) -> some View {
        // During simultaneous exchange, NEVER light all 5 opponent chairs in amber — keep ONE Turn Beacon!
        let isActive = snapshot.phase != "exchange" && snapshot.activeSeats.contains(opp)
        let scoreVal = snapshot.scores[opp] ?? 0
        let count = state.handCounts[opp] ?? 0
        let callout = opponentCallout(for: opp)

        return TableSeatPod(
            name: opp,
            videoState: presence.videoState(for: opp, isActiveTurn: isActive),
            seatID: opp,
            isSelf: false,
            stat: "\(scoreVal) pts",
            cardCount: snapshot.phase == "cut" ? nil : count,
            isActiveTurn: isActive,
            turnLabel: activeTurnLabel,
            beaconDirection: direction,
            isDealer: state.dealer == opp,
            callout: callout,
            calloutPlacement: placement,
            compact: compact,
            horizontalCompact: horizontalCompact
        )
    }

    private func opponentCallout(for seat: String) -> SeatCallout? {
        switch snapshot.phase {
        case "auction":
            if let lastBid = state.auction.history.last(where: { $0.seat == seat }) {
                switch lastBid.bid {
                case .pass: return .subtle("Pass")
                case .moon: return .brass("Moon")
                case .bid(let amt): return .brass("Bid \(amt)")
                }
            }
            return nil

        case "choose_trump", "choose_trump_and_partner", "exchange", "play":
            if state.auction.highBidder == seat {
                let bidTxt = state.auction.highBidMoon ? "Moon" : "Bid \(state.auction.highBid ?? 0)"
                return .brass(bidTxt)
            }
            if state.partnerRevealed && state.partnerSeat == seat {
                return .partner("Partner")
            }
            if snapshot.phase == "exchange" {
                return (state.exchangeDone[seat] ?? false) ? .subtle("Ready") : nil
            }
            let tricks = state.tricksWon[seat] ?? 0
            return tricks > 0 ? .subtle("\(tricks) \(tricks == 1 ? "trick" : "tricks")") : nil

        default:
            return nil
        }
    }

    private var selfCallout: SeatCallout? {
        switch snapshot.phase {
        case "auction":
            if let myBid = state.auction.history.last(where: { $0.seat == seatID }) {
                switch myBid.bid {
                case .pass: return .subtle("Pass")
                case .moon: return .brass("Moon")
                case .bid(let amt): return .brass("Bid \(amt)")
                }
            }
            return nil
        case "choose_trump", "choose_trump_and_partner", "play":
            if state.auction.highBidder == seatID {
                let bidTxt = state.auction.highBidMoon ? "Moon" : "Bid \(state.auction.highBid ?? 0)"
                return .brass(bidTxt)
            }
            if state.youArePartner {
                return .partner("Partner")
            }
            let tricks = state.tricksWon[seatID] ?? 0
            return tricks > 0 ? .subtle("\(tricks) \(tricks == 1 ? "trick" : "tricks")") : nil
        case "exchange":
            // Contract & winning bid are already displayed top-left; keep Self-Chair clean above DISCARD beacon!
            return nil
        default:
            return nil
        }
    }

    // MARK: - Center Felt Stage (Cut, Auction Tray, Choose Trump, Exchange Header, Play Trick)

    @ViewBuilder
    private func centerFeltStage(size: CGSize, profile: TableLayoutProfile) -> some View {
        switch snapshot.phase {
        case "cut":
            cutRitualTray(profile: profile)
        case "auction":
            auctionCenterTray(profile: profile)
        case "choose_trump", "choose_trump_and_partner":
            chooseTrumpCenterTray(profile: profile)
        case "exchange":
            exchangeCenterCue(profile: profile)
        case "play":
            playTrickCluster(profile: profile)
        default:
            EmptyView()
        }
    }

    private func cutRitualTray(profile: TableLayoutProfile) -> some View {
        VStack(spacing: 12) {
            ZStack {
                CardBackView(style: .burgundy, width: profile.isCompact ? 54 : 68)
                    .offset(x: -5, y: 2)
                    .rotationEffect(.degrees(-4))
                CardBackView(style: .burgundy, width: profile.isCompact ? 54 : 68)
                    .offset(x: 5, y: -2)
                    .rotationEffect(.degrees(3))
            }

            if state.legal.canCut || state.legal.canDecline {
                HStack(spacing: 10) {
                    if state.legal.canCut {
                        Button {
                            HouseHaptics.medium()
                            onAction(["action": "cut", "top_half_toward_dealer": true])
                        } label: {
                            Label("Cut Deck", systemImage: "scissors")
                        }
                        .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                    }
                    if state.legal.canDecline {
                        Button {
                            HouseHaptics.light()
                            onAction(["action": "decline"])
                        } label: {
                            Text("Tap (No Cut)")
                        }
                        .buttonStyle(FeltRaisedButtonStyle())
                    }
                }
            } else {
                Text("\(state.cutter) to cut")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(HousePalette.textSecondary)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(HousePalette.chromeHairline, lineWidth: 1)
        )
    }

    /// Sculpted compact smoked-baize Auction Tray (`Your Bid / out of 13`) —
    /// ZERO redundant `"High: 5 (Grandpa)"` prose (the bid chip lives on Grandpa's chair!).
    private func auctionCenterTray(profile: TableLayoutProfile) -> some View {
        let minAllowed = state.legal.minBid ?? state.rules.minBid
        let maxAllowed = state.legal.maxBid ?? maxBidPoints
        let allBids = Array(state.rules.minBid...maxBidPoints)

        return VStack(spacing: profile.isCompact ? 8 : 10) {
            if state.legal.canBid || state.legal.canPass {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text("Bid")
                        .font(.system(size: profile.isCompact ? 16 : 18, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)
                    if let standing = state.auction.highBid {
                        Text("to beat \(standing) · max \(maxBidPoints)")
                            .font(.system(size: profile.isCompact ? 12 : 13, weight: .medium).monospacedDigit())
                            .foregroundStyle(HousePalette.textSecondary)
                    } else {
                        Text("out of \(maxBidPoints)")
                            .font(.system(size: profile.isCompact ? 12 : 13, weight: .medium).monospacedDigit())
                            .foregroundStyle(HousePalette.textSecondary)
                    }
                    Spacer(minLength: 4)
                }

                let cols = Array(
                    repeating: GridItem(.flexible(), spacing: profile.isCompact ? 7 : 7),
                    count: profile.isCompact ? min(5, allBids.count) : min(9, allBids.count)
                )
                LazyVGrid(columns: cols, spacing: profile.isCompact ? 7 : 7) {
                    ForEach(allBids, id: \.self) { amount in
                        let enabled = state.legal.canBid && amount >= minAllowed && amount <= maxAllowed
                        Button {
                            HouseHaptics.medium()
                            onAction(["action": "bid", "amount": .from(amount)])
                        } label: {
                            Text("\(amount)")
                                .font(.system(size: profile.isCompact ? 15.5 : 16.5, weight: .bold).monospacedDigit())
                                .foregroundStyle(
                                    enabled
                                        ? HousePalette.selectedChipInk
                                        : Color(red: 172.0 / 255.0, green: 202.0 / 255.0, blue: 190.0 / 255.0).opacity(0.84)
                                )
                                .frame(maxWidth: .infinity)
                                .frame(height: profile.isCompact ? 42 : 42)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(enabled ? HousePalette.selectedChipBg : Color.white.opacity(0.08))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(
                                            enabled ? HousePalette.dealerDiscBorder : HousePalette.chromeHairline.opacity(0.75),
                                            lineWidth: 1
                                        )
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(!enabled)
                    }
                }

                // Bottom action row: Pass gets primary visual weight; Shoot the Moon sits compact & secondary!
                if state.legal.canPass || state.legal.canMoon {
                    HStack(spacing: 8) {
                        if state.legal.canPass {
                            Button {
                                HouseHaptics.light()
                                onAction(["action": "pass"])
                            } label: {
                                Text("Pass")
                                    .font(.system(size: profile.isCompact ? 14 : 15, weight: .bold))
                                    .foregroundStyle(HousePalette.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: profile.isCompact ? 38 : 40)
                                    .background(HousePalette.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(HousePalette.hairlineStrong, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                        }

                        if state.legal.canMoon {
                            Button {
                                HouseHaptics.medium()
                                onAction(["action": "moon"])
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "moon.stars.fill")
                                        .font(.system(size: 11.5, weight: .bold))
                                    Text("Shoot the Moon")
                                        .font(.system(size: profile.isCompact ? 12 : 13, weight: .semibold))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(HousePalette.textSecondary)
                                .padding(.horizontal, profile.isCompact ? 13 : 16)
                                .frame(height: profile.isCompact ? 38 : 40)
                                .background(HousePalette.well.opacity(0.55), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(HousePalette.chromeHairline, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } else {
                // Waiting on another bidder — quiet minimal deck stub on the baize (Turn Beacon sits on their chair!)
                VStack(spacing: 8) {
                    CardBackView(style: .burgundy, width: profile.isCompact ? 46 : 58)
                    Text("\(state.stockCount) in kitty")
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(HousePalette.textSecondary)
                }
            }
        }
        .padding(.horizontal, profile.isCompact ? 13 : 16)
        .padding(.vertical, profile.isCompact ? 11 : 13)
        .frame(maxWidth: profile.isCompact ? 344 : (profile.isLandscape ? 520 : 440))
        .background(
            (state.legal.canBid || state.legal.canPass) ? HousePalette.chromeBg : Color.clear,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    (state.legal.canBid || state.legal.canPass) ? HousePalette.chromeHairline : Color.clear,
                    lineWidth: 1
                )
        )
    }

    private func chooseTrumpCenterTray(profile: TableLayoutProfile) -> some View {
        Group {
            if state.legal.canChooseTrump {
                let partnerCols = Array(repeating: GridItem(.flexible(), spacing: 5), count: profile.isCompact ? 3 : 4)
                VStack(alignment: .leading, spacing: profile.isCompact ? 8 : 10) {
                    HStack(spacing: 8) {
                        Text("Name Trump")
                            .font(.system(size: profile.isCompact ? 15 : 18, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)
                        Spacer(minLength: 4)
                        if let highBid = state.auction.highBid {
                            SeatCalloutChip(callout: .brass(state.auction.highBidMoon ? "Moon" : "Bid \(highBid)"), compact: profile.isCompact)
                        }
                    }

                    HStack(spacing: 6) {
                        ForEach(WireSuit.allCases, id: \.self) { suit in
                            let isPicked = selectedTrump == suit
                            Button {
                                HouseHaptics.selection()
                                selectedTrump = suit
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: suit.playingSuit.sfSymbolName)
                                        .font(.system(size: profile.isCompact ? 13 : 15, weight: .bold))
                                        .foregroundStyle(
                                            isPicked
                                                ? HousePalette.suitColor(for: suit.playingSuit, highContrast: prefs.highContrast)
                                                : (suit.isRed ? Color(red: 245.0 / 255.0, green: 128.0 / 255.0, blue: 136.0 / 255.0) : HousePalette.textPrimary)
                                        )
                                    if !profile.isCompact {
                                        Text(suit.playingSuit.spokenName.capitalized)
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(isPicked ? HousePalette.selectedChipInk : HousePalette.textPrimary)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: profile.isCompact ? 36 : 40)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(isPicked ? HousePalette.selectedChipBg : HousePalette.raised)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(isPicked ? HousePalette.dealerDiscBorder : HousePalette.hairlineStrong, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if state.legal.callPartnerRequired {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Call Partner")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(HousePalette.textSecondary)

                            LazyVGrid(columns: partnerCols, spacing: 5) {
                                ForEach(partnerOptions) { option in
                                    let picked = selectedPartnerRank == option.rankKey
                                    Button {
                                        HouseHaptics.selection()
                                        selectedPartnerRank = option.rankKey
                                    } label: {
                                        Text(option.shortTitle)
                                            .font(.system(size: profile.isCompact ? 11 : 12, weight: .bold))
                                            .foregroundStyle(picked ? HousePalette.selectedChipInk : HousePalette.textPrimary)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.8)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: profile.isCompact ? 28 : 32)
                                            .background(
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .fill(picked ? HousePalette.selectedChipBg : HousePalette.raised.opacity(0.85))
                                            )
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .strokeBorder(picked ? HousePalette.dealerDiscBorder : HousePalette.hairline, lineWidth: 1)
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
                        let suitName = selectedTrump.playingSuit.spokenName.capitalized
                        Text("Confirm \(selectedTrump.symbol) \(suitName)")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                }
                .padding(profile.isCompact ? 11 : 15)
                .frame(maxWidth: profile.isCompact ? 280 : 480)
                .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(HousePalette.chromeHairline, lineWidth: 1)
                )
            } else {
                Text("\(state.auction.highBidder ?? "Bidder") is naming trump")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(HousePalette.textSecondary)
            }
        }
    }

    /// Quiet compact center control during 18-card / 9-card Exchange — the actual cards live privately
    /// in your 2-tier fan below (ZERO 3-row center spreadsheet grid and ZERO `"Pick Weakest"` button!).
    private func exchangeCenterCue(profile: TableLayoutProfile) -> some View {
        let activeDiscards = effectiveDiscardIDs
        let count = activeDiscards.count
        let remainingAfterDiscard = state.yourHand.count - count
        let canConfirm = state.legal.canDiscard && count >= requiredMinDiscard && count <= requiredMaxDiscard
        let keepTargetVal = state.legal.discardKeepCards ?? state.rules.keepCards
        let drawCount = max(0, keepTargetVal - remainingAfterDiscard)

        let defaultOffSuit = computeDefaultOffSuitDiscards()
        let differsFromDefault = activeDiscards != defaultOffSuit

        return VStack(spacing: profile.isCompact ? 8 : 10) {
            if state.legal.canDiscard {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Keep \(remainingAfterDiscard) · Discard \(count)")
                        .font(.system(size: profile.isCompact ? 14.5 : 16, weight: .bold).monospacedDigit())
                        .foregroundStyle(HousePalette.textPrimary)
                    if drawCount > 0 {
                        Text("Draw \(drawCount) from kitty (\(state.stockCount) left)")
                            .font(.caption)
                            .foregroundStyle(HousePalette.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Button {
                        HouseHaptics.medium()
                        let ordered = state.yourHand.map(\.id).filter { activeDiscards.contains($0) }
                        onAction([
                            "action": "discard",
                            "card_ids": .array(ordered.map { .from($0) }),
                        ])
                        selectedDiscardIDs.removeAll()
                    } label: {
                        let btnTitle: String = {
                            if count == 0 { return "Keep All \(state.yourHand.count)" }
                            if drawCount == 0 { return "Confirm \(keepTargetVal)-Card Hand" }
                            return "Discard \(count) & Draw \(drawCount)"
                        }()
                        Text(btnTitle)
                            .frame(maxWidth: differsFromDefault ? nil : .infinity)
                    }
                    .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                    .disabled(!canConfirm)

                    if differsFromDefault {
                        Button {
                            HouseHaptics.selection()
                            autoPrestageOffSuitDiscards()
                        } label: {
                            Text("Reset Off-Suit")
                                .font(.system(size: profile.isCompact ? 11.5 : 13, weight: .semibold))
                                .foregroundStyle(HousePalette.textSecondary)
                                .padding(.horizontal, 11)
                                .frame(height: profile.isCompact ? 34 : 40)
                                .background(HousePalette.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(HousePalette.hairlineStrong, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                Text("Waiting for other players to discard")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(HousePalette.textSecondary)
            }
        }
        .padding(.horizontal, profile.isCompact ? 13 : 16)
        .padding(.vertical, profile.isCompact ? 10 : 12)
        .frame(maxWidth: profile.isCompact ? 320 : 380)
        .background(
            state.legal.canDiscard ? HousePalette.chromeBg : Color.clear,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(state.legal.canDiscard ? HousePalette.chromeHairline : Color.clear, lineWidth: 1)
        )
    }

    /// Directional center baize trick cluster — each played card leans gently toward the seat that played it.
    private func playTrickCluster(profile: TableLayoutProfile) -> some View {
        let cardW: CGFloat = profile.isCompact ? 62 : (profile.isLandscape ? 84 : 76)
        let plays = state.currentTrick

        return ZStack {
            if plays.isEmpty {
                VStack(spacing: 5) {
                    if let trump = state.trump {
                        Image(systemName: trump.playingSuit.sfSymbolName)
                            .font(.system(size: profile.isCompact ? 22 : 28, weight: .regular))
                            .foregroundStyle(HousePalette.textMuted.opacity(0.28))
                    }
                    Text("Trick \(state.trickNumber)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HousePalette.textSecondary.opacity(0.82))
                }
            } else {
                ForEach(Array(plays.enumerated()), id: \.element.id) { idx, play in
                    let pos = trickOffset(for: play.seat, profile: profile)
                    let role = CardHandOrdering.pitchRole(play.card, trump: state.trump, pointsMode: pointsMode)
                    let labelAbove = pos.y < 0
                    VStack(spacing: 4) {
                        if labelAbove {
                            Text(play.seat == seatID ? "You" : play.seat)
                                .font(.system(size: profile.isCompact ? 9.5 : 11, weight: .semibold))
                                .foregroundStyle(HousePalette.textSecondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(HousePalette.well.opacity(0.82), in: Capsule())
                        }
                        PlayingCardView(
                            card: play.card.toPitchCard(),
                            prefs: prefs,
                            size: .table,
                            displayMode: .fanSideIndex,
                            pitchRole: role,
                            trumpSuitForAccent: state.trump?.playingSuit,
                            explicitWidth: cardW
                        )
                        if !labelAbove {
                            Text(play.seat == seatID ? "You" : play.seat)
                                .font(.system(size: profile.isCompact ? 9.5 : 11, weight: .semibold))
                                .foregroundStyle(HousePalette.textSecondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(HousePalette.well.opacity(0.82), in: Capsule())
                        }
                    }
                    .rotationEffect(.degrees(pos.angle))
                    .offset(x: pos.x, y: pos.y)
                    .zIndex(Double(idx))
                }
            }
        }
        .frame(
            width: profile.isCompact ? 210 : (profile.isLandscape ? 400 : 320),
            height: profile.isCompact ? 156 : (profile.isLandscape ? 240 : 206)
        )
    }

    private func trickOffset(for seat: String, profile: TableLayoutProfile) -> (x: CGFloat, y: CGFloat, angle: Double) {
        let sx: CGFloat = profile.isCompact ? 54 : (profile.isLandscape ? 104 : 80)
        let sy: CGFloat = profile.isCompact ? 34 : (profile.isLandscape ? 54 : 44)
        if seat == seatID {
            return (0, sy, 0)
        }
        let opps = clockwiseOpponents
        guard let idx = opps.firstIndex(of: seat) else { return (0, 0, 0) }
        switch (opps.count, idx) {
        case (4, 0): return (-sx, 8, -4)          // Grandpa (left)
        case (4, 1): return (-sx * 0.56, -sy, -2) // May (top-left)
        case (4, 2): return (sx * 0.56, -sy, 2)   // Frank (top-right)
        case (4, 3): return (sx, 8, 4)            // Jo (right)
        default:
            let spread = CGFloat(idx) - CGFloat(max(1, opps.count - 1)) / 2.0
            return (spread * sx * 0.72, -sy * 0.7, Double(spread) * 3.0)
        }
    }

    // MARK: - Bottom Player Dock (Symmetric 4:3 Self-Chair + HeldCardFan / 2-Tier Exchange)

    private func bottomPlayerDock(size: CGSize, profile: TableLayoutProfile) -> some View {
        let fanBudgetWidth: CGFloat = profile.isCompact
            ? size.width - 8
            : max(380, size.width - (profile.isLandscape ? 290 : 230))
        let isExchange = snapshot.phase == "exchange" && state.legal.canDiscard

        return ParlorPlayerDock(
            profile: profile,
            handedness: prefs.handedness,
            selfName: seatID,
            selfVideoState: presence.selfVideoState(isActiveTurn: isMyTurn),
            selfSeatID: seatID,
            selfStat: "\(myScore) pts",
            isDealer: state.dealer == seatID,
            isActiveTurn: isMyTurn,
            turnLabel: myTurnLabel,
            selfCallout: selfCallout,
            utility: {
                EmptyView()
            },
            fan: {
                if isExchange {
                    twoTierExchangeFan(availableWidth: fanBudgetWidth, profile: profile)
                } else {
                    VStack(spacing: profile.isCompact ? 4 : 6) {
                        if snapshot.phase == "auction" {
                            candidateTrumpPreviewBar(profile: profile)
                        }
                        HeldCardFan(
                            cards: orderedHand,
                            prefs: prefs,
                            profile: profile,
                            availableWidth: fanBudgetWidth,
                            trumpSuitForAccent: activeSortTrump?.playingSuit,
                            playableIDs: Set(state.legal.playableCardIDs),
                            selectedIDs: inspectedCardID.map { [$0] } ?? [],
                            dimNonPlayable: snapshot.phase == "play" && isMyTurn,
                            onCardTap: { card in
                                if snapshot.phase == "play", state.legal.playableCardIDs.contains(card.id) {
                                    inspectedCardID = nil
                                    onAction(["action": "play_card", "card_id": .from(card.id)])
                                } else {
                                    inspectedCardID = (inspectedCardID == card.id) ? nil : card.id
                                }
                            }
                        )
                    }
                }
            }
        )
    }

    /// Candidate-trump preview bar (`Sort as ♠ ♥ ♣ ♦`) anchored directly above your fanned hand
    /// during Auction with comfortable tap targets (`34–36pt`)!
    private func candidateTrumpPreviewBar(profile: TableLayoutProfile) -> some View {
        HStack(spacing: profile.isCompact ? 7 : 9) {
            Text("Sort as")
                .font(.system(size: profile.isCompact ? 11.5 : 12.5, weight: .semibold))
                .foregroundStyle(HousePalette.textSecondary)
            HStack(spacing: profile.isCompact ? 6 : 8) {
                ForEach([WireSuit.spades, .hearts, .clubs, .diamonds], id: \.self) { suit in
                    let active = previewTrump == suit
                    Button {
                        HouseHaptics.selection()
                        previewTrump = active ? nil : suit
                    } label: {
                        Image(systemName: suit.playingSuit.sfSymbolName)
                            .font(.system(size: profile.isCompact ? 14 : 15.5, weight: .bold))
                            .foregroundStyle(
                                active
                                    ? HousePalette.suitColor(for: suit.playingSuit, highContrast: prefs.highContrast)
                                    : (suit.isRed ? Color(red: 245.0 / 255.0, green: 124.0 / 255.0, blue: 132.0 / 255.0) : HousePalette.textPrimary)
                            )
                            .frame(width: profile.isCompact ? 34 : 36, height: profile.isCompact ? 34 : 36)
                            .background(
                                Circle()
                                    .fill(active ? HousePalette.selectedChipBg : HousePalette.chromeBg)
                            )
                            .overlay(
                                Circle()
                                    .strokeBorder(active ? HousePalette.dealerDiscBorder : HousePalette.chromeHairline, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Preview \(suit.playingSuit.spokenName) as trump")
                }
            }
        }
    }

    /// Private 2-Tier Exchange Fan:
    /// - Upper/Back tier: Trump Keepers in exact 17-card Pitch order (zero loud `🔒 KEPT` tags).
    /// - Lower/Front tier: Off-Suit Discard Pool pre-staged cleanly under your thumb.
    private func twoTierExchangeFan(availableWidth: CGFloat, profile: TableLayoutProfile) -> some View {
        let part = exchangePartition
        let marked = effectiveDiscardIDs
        return VStack(spacing: profile.isCompact ? -18 : -24) {
            if !part.trumpKeepers.isEmpty {
                VStack(spacing: 2) {
                    Text("TRUMP (\(part.trumpKeepers.count))")
                        .font(.system(size: 9.5, weight: .heavy))
                        .tracking(0.6)
                        .foregroundStyle(HousePalette.textSecondary)
                    HeldCardFan(
                        cards: part.trumpKeepers,
                        prefs: prefs,
                        profile: profile,
                        availableWidth: availableWidth,
                        trumpSuitForAccent: state.trump?.playingSuit,
                        playableIDs: discardableIDSet,
                        markedDiscardIDs: marked,
                        mandatoryKeeperIDs: mandatoryKeeperIDs,
                        isCompactTier: true,
                        onCardTap: { card in toggleDiscard(card) }
                    )
                }
                .zIndex(1)
            }

            if !part.offSuitPool.isEmpty {
                VStack(spacing: 2) {
                    HeldCardFan(
                        cards: part.offSuitPool,
                        prefs: prefs,
                        profile: profile,
                        availableWidth: availableWidth,
                        trumpSuitForAccent: state.trump?.playingSuit,
                        playableIDs: discardableIDSet,
                        markedDiscardIDs: marked,
                        isCompactTier: true,
                        onCardTap: { card in toggleDiscard(card) }
                    )
                }
                .zIndex(2)
            }
        }
    }

    private func toggleDiscard(_ card: WireCard) {
        if autoPreselectedHand != state.handNumber && selectedDiscardIDs.isEmpty {
            selectedDiscardIDs = computeDefaultOffSuitDiscards()
            autoPreselectedHand = state.handNumber
        }
        guard discardableIDSet.contains(card.id) else {
            HouseHaptics.warning()
            return
        }
        if selectedDiscardIDs.contains(card.id) {
            selectedDiscardIDs.remove(card.id)
        } else if selectedDiscardIDs.count < requiredMaxDiscard {
            selectedDiscardIDs.insert(card.id)
        } else {
            HouseHaptics.warning()
        }
    }

    private func computeDefaultOffSuitDiscards() -> Set<UInt32> {
        let discardable = state.yourHand.filter { discardableIDSet.contains($0.id) }
        let offSuits = discardable.filter {
            CardHandOrdering.pitchRole($0, trump: state.trump, pointsMode: pointsMode) == .offSuit
        }
        let sortedOff = offSuits.sorted { ($0.rank?.numericRank ?? 0) < ($1.rank?.numericRank ?? 0) }
        var picks: [UInt32] = []
        let targetDiscard = max(requiredMinDiscard, min(requiredMaxDiscard, sortedOff.count))
        for card in sortedOff.prefix(targetDiscard) {
            picks.append(card.id)
        }
        if picks.count < requiredMinDiscard {
            let remainingTrumps = discardable
                .filter { !picks.contains($0.id) }
                .sorted { lhs, rhs in
                    let s0 = state.trump.flatMap { CardHandOrdering.pitchTrumpStrength(lhs, trump: $0, pointsMode: pointsMode) } ?? 0
                    let s1 = state.trump.flatMap { CardHandOrdering.pitchTrumpStrength(rhs, trump: $0, pointsMode: pointsMode) } ?? 0
                    return s0 < s1
                }
            for card in remainingTrumps where picks.count < requiredMinDiscard {
                picks.append(card.id)
            }
        }
        return Set(picks)
    }

    private func autoPrestageOffSuitDiscards() {
        guard state.legal.canDiscard else { return }
        selectedDiscardIDs = computeDefaultOffSuitDiscards()
        autoPreselectedHand = state.handNumber
    }

    private func strongestSuitInHand() -> WireSuit {
        var best: WireSuit = .hearts
        var bestScore = -1
        for suit in WireSuit.allCases {
            let count = state.yourHand.filter {
                CardHandOrdering.pitchTrumpStrength($0, trump: suit, pointsMode: pointsMode) != nil
            }.count
            if count > bestScore {
                bestScore = count
                best = suit
            }
        }
        return best
    }

    // MARK: - Rewind Banner & Hand Summary

    private func rewindBanner(_ rewind: PitchRewindProposalWire, profile: TableLayoutProfile) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.uturn.backward.circle.fill")
                .foregroundStyle(HousePalette.textPrimary)
            Text("\(rewind.proposer) asked to undo the last card")
                .font(.caption.weight(.semibold))
                .foregroundStyle(HousePalette.textPrimary)
            Spacer(minLength: 4)
            if state.legal.canApproveRewind {
                Button("Approve") {
                    HouseHaptics.medium()
                    onAction(["action": "approve_rewind"])
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: true))
            }
            if state.legal.canRejectRewind {
                Button("Keep") {
                    HouseHaptics.light()
                    onAction(["action": "reject_rewind"])
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(HousePalette.textSecondary)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(HousePalette.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
    }

    private func summaryPhase(size: CGSize, profile: TableLayoutProfile) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                if let ledger = state.lastLedger {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(ledger.bidMade ? "Bid Made" : "Set")
                                .font(.system(size: 24, weight: .bold, design: .serif))
                                .foregroundStyle(HousePalette.textPrimary)
                            Spacer()
                            SeatCalloutChip(
                                callout: .brass("\(ledger.trump.symbol) \(ledger.bidMoon ? "Moon" : "Bid \(ledger.bidAmount)") · \(ledger.highBidder)"),
                                compact: false
                            )
                        }

                        Text("Bidding side \(ledger.biddingTeamPoints) · Defending side \(ledger.defendingTeamPoints)")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(HousePalette.textSecondary)

                        Divider().overlay(HousePalette.hairline)

                        ForEach(Array(ledger.awards.enumerated()), id: \.offset) { _, award in
                            HStack(spacing: 8) {
                                Text(award.label)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(HousePalette.textPrimary)
                                if let card = award.card {
                                    Text(card.shortLabel)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(HousePalette.textSecondary)
                                }
                                Spacer()
                                if let wonBy = award.wonBy {
                                    Text(wonBy)
                                        .font(.caption)
                                        .foregroundStyle(HousePalette.textSecondary)
                                }
                                Text("+\(award.points)")
                                    .font(.subheadline.weight(.bold).monospacedDigit())
                                    .foregroundStyle(HousePalette.liveEmerald)
                            }
                        }

                        Divider().overlay(HousePalette.hairline)

                        ForEach(state.seats, id: \.self) { s in
                            let total = ledger.cumulativeScores[s] ?? (snapshot.scores[s] ?? 0)
                            let delta = ledger.scoreDeltas[s] ?? 0
                            HStack {
                                Text(s == seatID ? "\(s) (You)" : s)
                                    .font(.subheadline.weight(s == seatID ? .bold : .medium))
                                    .foregroundStyle(HousePalette.textPrimary)
                                Spacer()
                                if delta != 0 {
                                    Text(delta > 0 ? "+\(delta)" : "\(delta)")
                                        .font(.caption.weight(.bold).monospacedDigit())
                                        .foregroundStyle(delta > 0 ? HousePalette.liveEmerald : HousePalette.alertCoral)
                                }
                                Text("\(total)")
                                    .font(.subheadline.weight(.bold).monospacedDigit())
                                    .foregroundStyle(HousePalette.textPrimary)
                                    .frame(width: 44, alignment: .trailing)
                            }
                        }
                    }
                    .padding(18)
                    .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                }

                if state.legal.canNextHand {
                    Button {
                        HouseHaptics.medium()
                        onAction(["action": "next_hand"])
                    } label: {
                        Text("Deal Next Hand")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(IvoryCommitButtonStyle(compact: false))
                }
            }
            .frame(maxWidth: 520)
            .padding(profile.isWide ? 24 : 14)
        }
    }

    private struct PartnerOption: Identifiable {
        let rankKey: String
        let shortTitle: String
        var id: String { rankKey }
    }

    private var partnerOptions: [PartnerOption] {
        var opts: [PartnerOption] = [
            PartnerOption(rankKey: "ace", shortTitle: "Ace"),
            PartnerOption(rankKey: "king", shortTitle: "King"),
            PartnerOption(rankKey: "queen", shortTitle: "Queen"),
            PartnerOption(rankKey: "jack", shortTitle: "Jack"),
        ]
        if pointsMode != "three" {
            let offSym = selectedTrump.sameColorPartner.symbol
            opts.append(PartnerOption(rankKey: "off_jack", shortTitle: "Off-J \(offSym)"))
            opts.append(PartnerOption(rankKey: "high_joker", shortTitle: "Hi ★"))
            opts.append(PartnerOption(rankKey: "low_joker", shortTitle: "Lo ☆"))
        }
        opts.append(PartnerOption(rankKey: "ten", shortTitle: "Ten"))
        opts.append(PartnerOption(rankKey: "three", shortTitle: "Three"))
        if pointsMode == "thirteen" {
            let offSym = selectedTrump.sameColorPartner.symbol
            opts.append(PartnerOption(rankKey: "off_three", shortTitle: "Off-3 \(offSym)"))
        }
        opts.append(PartnerOption(rankKey: "two", shortTitle: "Two"))
        opts.append(PartnerOption(rankKey: "alone", shortTitle: "Alone"))
        return opts
    }
}

// MARK: - Supporting Pitch Sheets

private struct PitchScoreboardSheet: View {
    let state: PitchSeatState
    let scores: [String: Int]
    let seatID: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackgroundView()
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(state.seats, id: \.self) { s in
                            HStack {
                                if state.dealer == s {
                                    DealerPuckView(size: 18)
                                }
                                Text(s == seatID ? "\(s) (You)" : s)
                                    .font(.headline)
                                    .foregroundStyle(HousePalette.textPrimary)
                                Spacer()
                                Text("\(scores[s] ?? 0) / \(state.rules.targetScore)")
                                    .font(.headline.monospacedDigit())
                                    .foregroundStyle(HousePalette.textSecondary)
                            }
                            .padding(14)
                            .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("Pitch Scores")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct PitchLastTrickSheet: View {
    let trick: PitchCompletedTrickWire
    let prefs: PersonalPrefs
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackgroundView()
                VStack(spacing: 16) {
                    Text("Trick \(trick.number) · Won by \(trick.winner)")
                        .font(.headline)
                        .foregroundStyle(HousePalette.textPrimary)
                    HStack(spacing: 10) {
                        ForEach(trick.plays) { play in
                            VStack(spacing: 4) {
                                PlayingCardView(
                                    card: play.card.toPitchCard(),
                                    prefs: prefs,
                                    size: .table,
                                    isWinnerHighlighted: play.seat == trick.winner,
                                    explicitWidth: 66
                                )
                                Text(play.seat)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(HousePalette.textSecondary)
                            }
                        }
                    }
                    Spacer()
                }
                .padding()
            }
            .navigationTitle("Last Trick")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
