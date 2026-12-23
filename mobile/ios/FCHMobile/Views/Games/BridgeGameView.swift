import SwiftUI
import FCHMobileCore

// MARK: - Brand Bridge Visual Tokens

private enum BridgePalette {
    /// Warm gold (`#FFDA8B`) — Brand's traveling active dot, active turn text, and fixed `Play 9♦` button fill.
    static let warmGold = Color(red: 255.0 / 255.0, green: 218.0 / 255.0, blue: 139.0 / 255.0)
    /// Deep parlor-teal button ink (`#143632`) on `#FFDA8B` fixed Play button.
    static let buttonInk = Color(red: 20.0 / 255.0, green: 54.0 / 255.0, blue: 50.0 / 255.0)
    /// Deep crimson suit pip (`#9C241E`) on `#FFDA8B` fixed Play button.
    static let buttonRed = Color(red: 156.0 / 255.0, green: 36.0 / 255.0, blue: 30.0 / 255.0)
    /// High-contrast 4-color inks legible on `#FFDA8B`.
    static let buttonDiamondHC = Color(red: 20.0 / 255.0, green: 72.0 / 255.0, blue: 143.0 / 255.0)
    static let buttonClubHC = Color(red: 14.0 / 255.0, green: 90.0 / 255.0, blue: 50.0 / 255.0)

    /// Crisp warm ivory (`#FFF9EA`) primary felt typography.
    static let ivory = Color(red: 255.0 / 255.0, green: 249.0 / 255.0, blue: 234.0 / 255.0)
    /// Quiet sage (`#D3E3D8`) secondary labels (roles, vulnerability, trick count).
    static let quietSage = Color(red: 211.0 / 255.0, green: 227.0 / 255.0, blue: 216.0 / 255.0)
    /// Subtle warm blush (`#FFCEBA`) italic status note (`Led` / `Won`) on side chairs.
    static let sideNote = Color(red: 255.0 / 255.0, green: 206.0 / 255.0, blue: 186.0 / 255.0)

    /// Warm-gold playable card rim (`#F6D08C`) & subtle warm bevel (`#EFBC66`).
    static let liveRim = Color(red: 246.0 / 255.0, green: 208.0 / 255.0, blue: 140.0 / 255.0)
    static let liveBevel = Color(red: 239.0 / 255.0, green: 188.0 / 255.0, blue: 102.0 / 255.0)

    /// Selected / primed card ring (`#FFCE66`) framed by crisp dark parlor outline (`#092819`).
    static let selectedRing = Color(red: 255.0 / 255.0, green: 206.0 / 255.0, blue: 102.0 / 255.0)
    static let selectedFrame = Color(red: 9.0 / 255.0, green: 40.0 / 255.0, blue: 25.0 / 255.0)

    /// Winning card rim (`#FFCF73`) on the lingering completed trick.
    static let takenRim = Color(red: 255.0 / 255.0, green: 207.0 / 255.0, blue: 115.0 / 255.0)
    static let dotGlow = Color(red: 255.0 / 255.0, green: 207.0 / 255.0, blue: 110.0 / 255.0)

    /// Warm-cream tabletop Bidding Box (`#FFFAF0`) with beveled `#D8CCB4` lip & parlor calls.
    static let boxCream = Color(red: 255.0 / 255.0, green: 250.0 / 255.0, blue: 240.0 / 255.0)
    static let boxCardFace = Color(red: 255.0 / 255.0, green: 253.0 / 255.0, blue: 247.0 / 255.0)
    static let boxLip = Color(red: 216.0 / 255.0, green: 204.0 / 255.0, blue: 180.0 / 255.0)
    static let boxBorder = Color(red: 196.0 / 255.0, green: 181.0 / 255.0, blue: 152.0 / 255.0)
    static let boxInk = Color(red: 22.0 / 255.0, green: 44.0 / 255.0, blue: 38.0 / 255.0)
    static let boxDisabledBg = Color(red: 236.0 / 255.0, green: 227.0 / 255.0, blue: 210.0 / 255.0)
    static let boxDisabledInk = Color(red: 138.0 / 255.0, green: 129.0 / 255.0, blue: 114.0 / 255.0)
    static let passParlor = Color(red: 10.0 / 255.0, green: 65.0 / 255.0, blue: 65.0 / 255.0)
    static let passParlorLip = Color(red: 6.0 / 255.0, green: 40.0 / 255.0, blue: 40.0 / 255.0)
    static let doubleCrimson = Color(red: 184.0 / 255.0, green: 29.0 / 255.0, blue: 44.0 / 255.0)
    static let doubleCrimsonLip = Color(red: 130.0 / 255.0, green: 18.0 / 255.0, blue: 29.0 / 255.0)
    static let redoubleBlue = Color(red: 26.0 / 255.0, green: 83.0 / 255.0, blue: 166.0 / 255.0)
    static let redoubleBlueLip = Color(red: 17.0 / 255.0, green: 56.0 / 255.0, blue: 116.0 / 255.0)
    static let goldLip = Color(red: 210.0 / 255.0, green: 162.0 / 255.0, blue: 70.0 / 255.0)
    static let plaqueTop = Color(red: 14.0 / 255.0, green: 56.0 / 255.0, blue: 44.0 / 255.0)
    static let plaqueBot = Color(red: 8.0 / 255.0, green: 36.0 / 255.0, blue: 28.0 / 255.0)
    static let vulActiveRed = Color(red: 196.0 / 255.0, green: 48.0 / 255.0, blue: 46.0 / 255.0)

    static func buttonSuitColor(_ suit: PlayingSuit, highContrast: Bool) -> Color {
        if highContrast {
            switch suit {
            case .hearts: return buttonRed
            case .diamonds: return buttonDiamondHC
            case .clubs: return buttonClubHC
            case .spades: return buttonInk
            }
        }
        return suit.isRedStandard ? buttonRed : buttonInk
    }
}

/// Bridge table — Brand-redesigned full-table layout with dynamic 4-column exposed dummy,
/// single-row arched 13-card own hand, warm-gold selection ring + nearby fixed `Play` button,
/// calm bare-felt contract header & trick seat labels, one traveling warm-gold turn dot,
/// always-present video frames for all 4 compass seats, and Menu-tucked secondary tools.
struct BridgeGameView: View {
    @Environment(\.tableSeats) private var tableSeats
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let snapshot: SeatViewSnapshot
    let state: BridgeSeatState
    let seatID: String
    let isSolo: Bool
    let presence: TablePresenceContext
    let prefs: PersonalPrefs
    let onAction: (JSONValue) -> Void

    @Environment(TableMenuExtras.self) private var menuExtras: TableMenuExtras?
    @Environment(TableToastCenter.self) private var toastCenter: TableToastCenter?

    @Namespace private var turnDotSpot

    @State private var selectedLevel: Int = 1
    @State private var inspectedCardID: UInt32? = nil
    @State private var submittedVersion: UInt64? = nil
    @State private var showLastTrickSheet = false
    @State private var showClaimSheet = false
    @GestureState private var holdingScore = false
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

    private func selfSeatTitle(includeCompass: Bool) -> String {
        let resolved = seatDisplayName(seatID)
        let full = fullCompassName(myCompass)
        if resolved.caseInsensitiveCompare("you") == .orderedSame
            || resolved.caseInsensitiveCompare(myCompass) == .orderedSame
            || resolved.caseInsensitiveCompare(full) == .orderedSame
        {
            return includeCompass ? "You (\(myCompass))" : "You"
        }
        return includeCompass ? "\(resolved) (\(myCompass))" : resolved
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

    /// Which physical seat currently holds the ONE traveling warm-gold turn indicator.
    /// During play, this follows `turnHandSeat` so when Declarer plays from Dummy, the indicator
    /// lands directly beside Dummy's seat name (`• Your play from dummy` / `• [Play 9♦]`).
    private func isSeatActiveIndicator(_ seat: String) -> Bool {
        if state.pendingClaim != nil {
            return snapshot.activeSeats.contains(seat)
        }
        if snapshot.phase == "play" {
            if let handSeat = state.turnHandSeat {
                return handSeat == seat
            }
            return state.controllingSeat == seat
        }
        if snapshot.phase == "auction" {
            return snapshot.activeSeats.count == 1 && snapshot.activeSeats.first == seat
        }
        return false
    }

    private var isActionLocked: Bool {
        submittedVersion == snapshot.version
    }

    private var isAnyOverlayOpen: Bool {
        showLastTrickSheet || showClaimSheet || holdingScore || (menuExtras?.isOverlayPresented ?? false)
    }

    private var nextDealerHeadline: String {
        let nextDeal = state.dealNumber + 1
        let nextSeat: String
        if !state.seats.isEmpty {
            let dealerIdx = state.seats.firstIndex(of: state.dealer)
            let nextIdx = dealerIdx.map { ($0 + 1) % state.seats.count } ?? 0
            nextSeat = state.seats[nextIdx]
        } else {
            nextSeat = seatID
        }
        return nextSeat == seatID
            ? "You deal Deal \(nextDeal)"
            : "\(seatDisplayName(nextSeat)) deals Deal \(nextDeal)"
    }

    private var iAmExposedDummy: Bool {
        snapshot.phase == "play"
            && state.dummyExposed
            && state.contract?.dummy == seatID
    }

    private var isControllingDummyNow: Bool {
        snapshot.phase == "play"
            && state.pendingClaim == nil
            && state.controllingSeat == seatID
            && state.legal.playFromSeat != nil
            && state.legal.playFromSeat != seatID
    }

    private var canPlayDummyNow: Bool {
        isControllingDummyNow
            && !isActionLocked
            && !state.legal.playableCardIDs.isEmpty
    }

    private var canPlayOwnHandNow: Bool {
        snapshot.phase == "play"
            && state.pendingClaim == nil
            && !iAmExposedDummy
            && !isActionLocked
            && state.legal.playFromSeat == seatID
            && !state.legal.playableCardIDs.isEmpty
    }

    private var primedDummyCard: WireCard? {
        guard canPlayDummyNow,
              let id = inspectedCardID,
              state.legal.playableCardIDs.contains(id),
              let cards = state.dummyHand
        else { return nil }
        return cards.first(where: { $0.id == id })
    }

    private var primedOwnCard: WireCard? {
        guard canPlayOwnHandNow,
              let id = inspectedCardID,
              state.legal.playableCardIDs.contains(id)
        else { return nil }
        return state.yourHand.first(where: { $0.id == id })
    }

    private var canProposeClaimNow: Bool {
        snapshot.phase == "play"
            && state.pendingClaim == nil
            && !iAmExposedDummy
            && (state.legal.maxClaimTricks ?? 0) > 0
    }

    private func activeTurnText(for seat: String) -> String? {
        guard isSeatActiveIndicator(seat) else { return nil }
        if state.pendingClaim != nil {
            return seat == seatID ? "Review claim" : "Reviewing"
        }
        switch snapshot.phase {
        case "auction":
            return seat == seatID ? "Your bid" : "Bid"
        case "play":
            if canPlayDummyNow && state.legal.playFromSeat == seat {
                return "Your play from dummy"
            }
            if seat == seatID && canPlayOwnHandNow {
                return "Your play"
            }
            if iAmExposedDummy && seat == seatID {
                return "Partner plays"
            }
            return state.currentTrick.isEmpty ? "Lead" : "Play"
        default:
            return nil
        }
    }

    private func sideStatusNote(for seat: String) -> String? {
        guard snapshot.phase == "play", !isSeatActiveIndicator(seat) else { return nil }
        if state.currentTrick.isEmpty, let last = state.lastTrick, last.winner == seat {
            return "Won"
        }
        if let first = state.currentTrick.first, first.seat == seat {
            return "Led"
        }
        return nil
    }

    private var legalBidSet: Set<BridgeBidOption> {
        Set(state.legal.legalBids)
    }

    private var minLegalLevel: Int {
        state.legal.legalBids.map(\.level).min() ?? 1
    }

    private var fullVulnerabilityLabel: String {
        switch (state.vulnerability.ns, state.vulnerability.ew) {
        case (true, true): return "Both vulnerable"
        case (true, false): return "NS vulnerable"
        case (false, true): return "EW vulnerable"
        case (false, false): return "Neither vulnerable"
        }
    }

    private var shortVulnerabilityToast: String? {
        switch (state.vulnerability.ns, state.vulnerability.ew) {
        case (true, true): return "Both vulnerable"
        case (true, false): return "NS vulnerable"
        case (false, true): return "EW vulnerable"
        case (false, false): return nil
        }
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
                    .padding(.horizontal, profile.isWide ? 24 : 12)
                    .padding(.top, profile.isCompact ? 4 : 8)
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
            inspectedCardID = nil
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
                showClaimSheet = false
                showLastTrickSheet = false
            }
            syncBridgeMenuActions()
            postBridgeToast()
        }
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
        if isSolo && state.legal.canProposeUndo {
            actions.append(TableMenuAction(
                id: "bridge.takeback",
                title: "Request takeback",
                icon: "arrow.uturn.backward"
            ) {
                HouseHaptics.light()
                submitLockedAction(["action": "propose_undo"])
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
                    detail: shortVulnerabilityToast,
                    duration: 3.8
                )
            }
        } else if snapshot.phase == "auction", let vul = shortVulnerabilityToast {
            toastCenter.post(
                key: "bridge:vul:\(state.dealNumber):\(vul)",
                title: vul,
                duration: 3.2
            )
        }
    }

    // MARK: - Compact Brass-Rimmed Deal & Vulnerability Plaque

    private func vulnerabilityCompassPips(compact: Bool) -> some View {
        let fontSize: CGFloat = compact ? 9.5 : 10.5
        return HStack(spacing: 3) {
            vulCompassPip("NS", vulnerable: state.vulnerability.ns, fontSize: fontSize)
            vulCompassPip("EW", vulnerable: state.vulnerability.ew, fontSize: fontSize)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(fullVulnerabilityLabel)
    }

    private func vulCompassPip(_ label: String, vulnerable: Bool, fontSize: CGFloat) -> some View {
        Text(label)
            .font(.system(size: fontSize, weight: .heavy))
            .tracking(0.4)
            .foregroundStyle(vulnerable ? BridgePalette.ivory : BridgePalette.quietSage.opacity(0.68))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(vulnerable ? BridgePalette.vulActiveRed : Color.white.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(
                        vulnerable ? Color.white.opacity(0.28) : Color.white.opacity(0.14),
                        lineWidth: 0.7
                    )
            )
    }

    private var plaqueDivider: some View {
        Rectangle()
            .fill(ParlorMedallionPalette.antiqueBorder.opacity(0.36))
            .frame(width: 1, height: 13)
    }

    @ViewBuilder
    private func compactContractHeader(compact: Bool, phoneLandscape: Bool) -> some View {
        let baseFont: CGFloat = phoneLandscape ? 12.5 : (compact ? 13.5 : 15.5)
        let subFont: CGFloat = phoneLandscape ? 11 : (compact ? 11.5 : 13)
        let plaqueShape = Capsule(style: .continuous)

        Group {
            if let contract = state.contract, snapshot.phase == "play" {
                let declRaw = contract.declarer == seatID ? "You" : seatDisplayName(contract.declarer)
                let declFloor = CGFloat(PlayerName.fontSize(for: declRaw))
                let declSize = CGFloat(PlayerName.displayFontSize(for: declRaw, preferred: Double(baseFont)))
                HStack(spacing: compact ? 6 : 9) {
                    HStack(spacing: 4) {
                        contractBadgeText(contract, size: baseFont)
                        Text("by")
                            .font(.system(size: subFont, weight: .regular))
                            .foregroundStyle(BridgePalette.quietSage)
                        Text(declRaw)
                            .font(.system(size: declSize, weight: .semibold, design: .serif))
                            .foregroundStyle(BridgePalette.ivory)
                            .lineLimit(1)
                            .minimumScaleFactor(declFloor / declSize)
                    }
                    plaqueDivider
                    vulnerabilityCompassPips(compact: compact || phoneLandscape)
                    plaqueDivider
                    Text("NS \(state.tricksWon.ns) · EW \(state.tricksWon.ew)")
                        .font(.system(size: subFont, weight: .semibold).monospacedDigit())
                        .foregroundStyle(BridgePalette.ivory.opacity(0.95))
                        .lineLimit(1)
                }
            } else {
                HStack(spacing: compact ? 6 : 9) {
                    if let high = state.auction.highBid {
                        let suffix = state.auction.doubling == "redoubled" ? "XX" : (state.auction.doubling == "doubled" ? "X" : "")
                        HStack(spacing: 4) {
                            Text("Deal \(state.dealNumber)")
                                .font(.system(size: subFont, weight: .semibold, design: .serif))
                                .foregroundStyle(BridgePalette.quietSage)
                            strainText(level: high.level, strain: high.strain, suffix: suffix, size: baseFont)
                        }
                    } else {
                        Text("Deal \(state.dealNumber)")
                            .font(.system(size: baseFont, weight: .semibold, design: .serif))
                            .foregroundStyle(BridgePalette.ivory)
                    }
                    plaqueDivider
                    vulnerabilityCompassPips(compact: compact || phoneLandscape)
                    if !compact && !phoneLandscape {
                        Text(fullVulnerabilityLabel)
                            .font(.system(size: subFont, weight: .medium))
                            .foregroundStyle(
                                (state.vulnerability.ns || state.vulnerability.ew)
                                    ? Color(red: 1.0, green: 210.0 / 255.0, blue: 202.0 / 255.0)
                                    : BridgePalette.quietSage
                            )
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding(.horizontal, compact ? 10 : 14)
        .padding(.vertical, phoneLandscape ? 3.5 : (compact ? 4.5 : 5.5))
        .background(
            LinearGradient(
                colors: [BridgePalette.plaqueTop, BridgePalette.plaqueBot],
                startPoint: .top,
                endPoint: .bottom
            ),
            in: plaqueShape
        )
        .overlay(
            plaqueShape.strokeBorder(
                AngularGradient(
                    gradient: Gradient(stops: ParlorMedallionPalette.brassStops),
                    center: .center,
                    angle: .degrees(24)
                ),
                lineWidth: 1.4
            )
        )
        .shadow(color: Color.black.opacity(0.36), radius: 5, y: 2)
        .padding(.horizontal, 8)
        .allowsHitTesting(false)
    }

    private func contractBadgeText(_ contract: BridgeContractWire, size: CGFloat) -> some View {
        let suffix: String = {
            switch contract.doubling {
            case "doubled": return "X"
            case "redoubled": return "XX"
            default: return ""
            }
        }()
        return strainText(level: contract.level, strain: contract.strain, suffix: suffix, size: size)
    }

    @ViewBuilder
    private func strainText(level: Int, strain: BridgeStrainWire, suffix: String, size: CGFloat) -> some View {
        if let suit = strain.trumpSuit?.playingSuit {
            InlineCardToken(
                rank: "\(level)",
                suit: suit,
                fontSize: size,
                weight: .bold,
                design: .serif,
                suitSpacing: 1.75,
                rankColor: BridgePalette.ivory,
                suitColor: suit.feltTint(highContrast: prefs.highContrast),
                suffix: suffix.isEmpty ? nil : suffix,
                suffixColor: BridgePalette.sideNote
            )
        } else {
            HStack(spacing: 1.5) {
                Text("\(level)NT")
                    .font(.system(size: size, weight: .bold, design: .serif))
                    .foregroundStyle(BridgePalette.ivory)
                if !suffix.isEmpty {
                    Text(suffix)
                        .font(.system(size: size * 0.86, weight: .heavy))
                        .foregroundStyle(BridgePalette.sideNote)
                        .padding(.leading, 1.5)
                }
            }
        }
    }

    // MARK: - Active Full-Bleed Bridge Table (Uniform 4-Up Desktop/iPad Strip & 2x2 iPhone Top Grid)

    private func uniformBridgeChair(
        seat: String,
        compass: String,
        isSelf: Bool,
        camW: CGFloat,
        camH: CGFloat,
        compact: Bool
    ) -> some View {
        let isActive = isSeatActiveIndicator(seat)
        let floorName = seatDisplayName(seat)
        let label = isSelf ? selfSeatTitle(includeCompass: true) : displaySeatLabel(seat: seat, compass: compass)
        let role: String? = {
            if state.contract?.dummy == seat { return "Dummy" }
            if state.contract?.declarer == seat { return "Declarer" }
            return nil
        }()
        let count = state.handCounts[seat] ?? 0
        let auctionCall = auctionCalloutText(for: seat)
        let note = sideStatusNote(for: seat)
        let nameSize = min(15, max(10.5, floor(camW * 0.11)))

        return VStack(spacing: compact ? 2.5 : 4) {
            TableCamera(
                seatID: seat,
                isSelf: isSelf,
                videoState: isSelf
                    ? presence.selfVideoState(isActiveTurn: isActive)
                    : presence.videoState(for: seat, isActiveTurn: isActive),
                width: camW,
                height: camH,
                typeSize: nameSize,
                playerName: floorName,
                highlight: isActive ? BridgePalette.warmGold : nil
            ) {
                Text(floorName)
                    .foregroundStyle(isActive ? BridgePalette.warmGold : BridgePalette.ivory)
            }
            .shadow(color: isActive ? BridgePalette.warmGold.opacity(0.32) : Color.black.opacity(0.28),
                    radius: isActive ? 8 : 4, y: 1.5)

            HStack(spacing: 4) {
                if state.dealer == seat {
                    DealerPuckView(size: compact ? 13 : 15)
                }
                let compassTag = shortCompass(compass)
                if let role {
                    Text("\(compassTag) · \(role)")
                        .font(.system(size: compact ? 10 : 12, weight: .semibold))
                        .foregroundStyle(BridgePalette.quietSage)
                        .lineLimit(1)
                } else if snapshot.phase == "play" && count > 0 && !isSelf {
                    Text("\(compassTag) · \(count) cards")
                        .font(.system(size: compact ? 10 : 11.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(BridgePalette.quietSage.opacity(0.85))
                        .lineLimit(1)
                } else if !compassTag.isEmpty {
                    Text(compassTag)
                        .font(.system(size: compact ? 10 : 11.5, weight: .medium))
                        .foregroundStyle(BridgePalette.quietSage.opacity(0.85))
                        .lineLimit(1)
                }
                if let auctionCall {
                    auctionCallBadge(auctionCall, compact: compact)
                } else if let note {
                    Text(note)
                        .font(.system(size: compact ? 10 : 12, weight: .medium).italic())
                        .foregroundStyle(BridgePalette.sideNote)
                        .lineLimit(1)
                }
            }
            .frame(minHeight: compact ? 15 : 18)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(sideAccessibilitySummary(label: label, role: role, isDealer: state.dealer == seat, activeText: activeTurnText(for: seat), auctionCall: auctionCall, note: note))
    }

    private func activeBridgeTable(size: CGSize, profile: TableLayoutProfile) -> some View {
        let W = size.width
        let H = size.height
        let compact = profile.isCompact
        let isTinyH = H < 560
        let isWideStrip = W >= 860

        let partnerIsDummy = state.dummyExposed && state.contract?.dummy == partnerSeat.seat && !dummyColumns.isEmpty
        let sideIsDummy = state.dummyExposed
            && state.contract?.dummy != nil
            && state.contract?.dummy != partnerSeat.seat
            && state.contract?.dummy != seatID
            && !dummyColumns.isEmpty
        let anyTableDummy = partnerIsDummy || sideIsDummy

        let camW: CGFloat
        let camH: CGFloat
        if isWideStrip {
            let maxWByH = floor(max(112, H * 0.24) * (4.0 / 3.0))
            camW = max(156, min(286, floor((W - 60) / 4.0), maxWByH))
            camH = round(camW * 0.75)
        } else {
            let gapX: CGFloat = compact ? 10 : 14
            camW = min(compact ? 178 : 272, floor((W - 20 - gapX) / 2.0))
            camH = isTinyH ? 72 : (compact ? max(78, min(98, H * 0.116)) : min(180, round(camW * 0.72)))
        }

        let headerReserve: CGFloat = isTinyH ? 20 : (compact ? 24 : 30)
        let videoBandH: CGFloat = isWideStrip ? (camH + 26) : (camH * 2 + 46)
        let ownFanMaxH: CGFloat = {
            if isTinyH { return max(84, min(100, H * 0.20)) }
            if compact { return max(100, min(128, H * 0.19)) }
            if profile.isLandscape { return max(126, min(160, H * 0.225)) }
            return max(136, min(176, H * 0.18))
        }()
        let selfHeaderH: CGFloat = compact ? 28 : 32
        let bottomReserve = selfHeaderH + ownFanMaxH + (compact ? 10 : 16)
        let remainingCenterH = max(132, H - headerReserve - videoBandH - bottomReserve - (compact ? 10 : 18))
        let trickMinH: CGFloat = isTinyH ? 96 : (compact ? 116 : (profile.isLandscape ? 142 : 158))
        let dummyMaxH: CGFloat = anyTableDummy
            ? max(92, min(remainingCenterH - trickMinH - 6, H * (compact ? 0.36 : 0.40)))
            : 0
        let trickAvailH = max(88, remainingCenterH - (anyTableDummy ? dummyMaxH + 6 : 0))
        let centerStageMaxW = max(220, W - (compact ? 16 : 48))
        let northDummyMaxW = max(210, W - (compact ? 16 : 96))
        let ownFanAvailW = max(240, W - (compact ? 10 : 40))

        let seatOrder: [(compass: String, seat: String, isSelf: Bool)] = [
            (leftSeat.compass, leftSeat.seat, false),
            (partnerSeat.compass, partnerSeat.seat, false),
            (rightSeat.compass, rightSeat.seat, false),
            (myCompass, seatID, true),
        ]
        let gridCols = Array(repeating: GridItem(.fixed(camW), spacing: isWideStrip ? 14 : (compact ? 10 : 14)), count: isWideStrip ? 4 : 2)

        return VStack(spacing: 0) {
            compactContractHeader(compact: compact, phoneLandscape: false)
                .padding(.top, isTinyH ? 1 : (compact ? 2 : 4))
                .padding(.bottom, isTinyH ? 2 : 4)

            LazyVGrid(columns: gridCols, spacing: compact ? 8 : 10) {
                ForEach(seatOrder, id: \.seat) { item in
                    uniformBridgeChair(
                        seat: item.seat,
                        compass: item.compass,
                        isSelf: item.isSelf,
                        camW: camW,
                        camH: camH,
                        compact: compact
                    )
                }
            }
            .padding(.horizontal, compact ? 8 : 14)

            VStack(spacing: isTinyH ? 3 : (compact ? 5 : 8)) {
                if partnerIsDummy {
                    BridgeBrandDummyColumnsView(
                        columns: dummyColumns,
                        prefs: prefs,
                        compact: compact,
                        phoneLandscape: false,
                        maxWidth: northDummyMaxW,
                        maxHeight: dummyMaxH,
                        playableIDs: (canPlayDummyNow && state.legal.playFromSeat == partnerSeat.seat)
                            ? Set(state.legal.playableCardIDs) : [],
                        isDummyTurnActive: canPlayDummyNow && state.legal.playFromSeat == partnerSeat.seat,
                        isPlayPhase: snapshot.phase == "play",
                        selectedID: (canPlayDummyNow && state.legal.playFromSeat == partnerSeat.seat) ? inspectedCardID : nil,
                        onSelectCard: { card in
                            guard canPlayDummyNow, state.legal.playableCardIDs.contains(card.id) else { return }
                            HouseHaptics.selection()
                            inspectedCardID = card.id
                        },
                        onCommitCard: { card in
                            commitPlayCard(card, fromSeat: partnerSeat.seat)
                        },
                        onInertTap: {
                            if inspectedCardID != nil { inspectedCardID = nil }
                        }
                    )
                }

                centerStage(
                    profile: profile,
                    maxWidth: centerStageMaxW,
                    trickMaxHeight: trickAvailH,
                    sideDummyMaxHeight: sideIsDummy ? dummyMaxH : 0
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(spacing: compact ? 4 : 5) {
                ownSeatLabelRow(compact: compact, centered: true)
                ownHandFan(availableWidth: ownFanAvailW, maxHeight: ownFanMaxH, compact: compact, phoneLandscape: false)
            }
            .padding(.bottom, compact ? (isTinyH ? 2 : 5) : 10)
        }
    }

    // MARK: - Compact iPhone Landscape Layout (`size.height < 470 && width > height`)

    private func phoneLandscapeBridgeTable(size: CGSize, profile: TableLayoutProfile) -> some View {
        let W = size.width
        let H = size.height
        let sideCamW: CGFloat = 82
        let sideCamH: CGFloat = 56
        let sideRailW: CGFloat = 92
        let selfCamW: CGFloat = sideCamW
        let selfCamH: CGFloat = sideCamH

        let hasCenterDummy = state.dummyExposed && !dummyColumns.isEmpty && state.contract?.dummy != seatID
        let headerH: CGFloat = 20
        let ownFanMaxH: CGFloat = max(72, min(92, H * 0.28))
        let ownHeaderH: CGFloat = 24
        let midH = max(112, H - headerH - ownFanMaxH - ownHeaderH - 12)
        let centerMaxW = max(220, W - sideRailW * 2 - 16)
        let fanBudgetW = max(240, W - (selfCamW + 24) * 2)

        return VStack(spacing: 2) {
            compactContractHeader(compact: true, phoneLandscape: true)
                .frame(height: headerH)

            HStack(alignment: .center, spacing: 6) {
                sideSeatChair(leftSeat, camW: sideCamW, camH: sideCamH, compact: true)
                    .frame(width: sideRailW)

                Group {
                    if snapshot.phase == "auction" {
                        VStack(spacing: 4) {
                            partnerTopRow(camW: sideCamW, camH: sideCamH, compact: true, partnerIsDummy: false)
                            biddingBox(profile: profile, maxWidth: min(330, centerMaxW))
                        }
                    } else if hasCenterDummy, let dummySeat = state.contract?.dummy {
                        let dummyIsPartner = dummySeat == partnerSeat.seat
                        let dummyMaxW = max(164, centerMaxW * 0.56)
                        let trickMaxW = max(124, centerMaxW - dummyMaxW - 10)
                        HStack(alignment: .center, spacing: 10) {
                            VStack(spacing: 3) {
                                if dummyIsPartner {
                                    partnerTopRow(camW: sideCamW, camH: sideCamH, compact: true, partnerIsDummy: true)
                                } else {
                                    HStack(spacing: 6) {
                                        partnerTopRow(camW: sideCamW, camH: sideCamH, compact: true, partnerIsDummy: false)
                                    }
                                    sideDummyHeader(dummySeat: dummySeat, compact: true)
                                }
                                BridgeBrandDummyColumnsView(
                                    columns: dummyColumns,
                                    prefs: prefs,
                                    compact: true,
                                    phoneLandscape: true,
                                    maxWidth: dummyMaxW,
                                    maxHeight: max(84, midH - (dummyIsPartner ? 38 : 56)),
                                    playableIDs: (canPlayDummyNow && state.legal.playFromSeat == dummySeat)
                                        ? Set(state.legal.playableCardIDs) : [],
                                    isDummyTurnActive: canPlayDummyNow && state.legal.playFromSeat == dummySeat,
                                    isPlayPhase: true,
                                    selectedID: (canPlayDummyNow && state.legal.playFromSeat == dummySeat) ? inspectedCardID : nil,
                                    onSelectCard: { card in
                                        guard canPlayDummyNow, state.legal.playableCardIDs.contains(card.id) else { return }
                                        HouseHaptics.selection()
                                        inspectedCardID = card.id
                                    },
                                    onCommitCard: { card in
                                        commitPlayCard(card, fromSeat: dummySeat)
                                    },
                                    onInertTap: {
                                        if inspectedCardID != nil { inspectedCardID = nil }
                                    }
                                )
                            }
                            .frame(maxWidth: dummyMaxW)

                            trickCascadeCluster(
                                compact: true,
                                phoneLandscape: true,
                                maxWidth: trickMaxW,
                                maxHeight: midH - 8
                            )
                        }
                    } else {
                        VStack(spacing: 4) {
                            partnerTopRow(camW: sideCamW, camH: sideCamH, compact: true, partnerIsDummy: false)
                            trickCascadeCluster(
                                compact: true,
                                phoneLandscape: true,
                                maxWidth: centerMaxW,
                                maxHeight: max(88, midH - 40)
                            )
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: midH)
                .layoutPriority(1)

                sideSeatChair(rightSeat, camW: sideCamW, camH: sideCamH, compact: true)
                    .frame(width: sideRailW)
            }
            .padding(.horizontal, 6)

            // Bottom landscape dock: Self camera beside own hand + centered own seat label with fixed Play button
            HStack(alignment: .bottom, spacing: 8) {
                if prefs.handedness == .left {
                    Color.clear.frame(width: selfCamW, height: 1)
                    Spacer(minLength: 2)
                    VStack(spacing: 2) {
                        ownSeatLabelRow(compact: true, centered: true)
                        ownHandFan(availableWidth: fanBudgetW, maxHeight: ownFanMaxH, compact: true, phoneLandscape: true)
                    }
                    Spacer(minLength: 2)
                    selfVideoPod(width: selfCamW, height: selfCamH)
                } else {
                    selfVideoPod(width: selfCamW, height: selfCamH)
                    Spacer(minLength: 2)
                    VStack(spacing: 2) {
                        ownSeatLabelRow(compact: true, centered: true)
                        ownHandFan(availableWidth: fanBudgetW, maxHeight: ownFanMaxH, compact: true, phoneLandscape: true)
                    }
                    Spacer(minLength: 2)
                    Color.clear.frame(width: selfCamW, height: 1)
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 3)
        }
    }

    // MARK: - Quiet Always-Present Seat Chairs & Traveling Warm-Gold Indicator

    private func partnerTopRow(camW: CGFloat, camH: CGFloat, compact: Bool, partnerIsDummy: Bool) -> some View {
        let seat = partnerSeat.seat
        let isActive = isSeatActiveIndicator(seat)
        let role: String? = {
            if partnerIsDummy || state.contract?.dummy == seat { return "Dummy" }
            if state.contract?.declarer == seat { return "Declarer" }
            return nil
        }()
        let activeText = activeTurnText(for: seat)
        let primed: WireCard? = partnerIsDummy ? primedDummyCard : nil
        let showRole: Bool = {
            guard role != nil else { return false }
            // Match Brand: when `"Your play from dummy"` is showing without a selected card, omit redundant `Dummy`
            // on compact widths, and show `East · Dummy  •  [Play 9♦]` once a card is primed.
            if partnerIsDummy && isActive && primed == nil && activeText == "Your play from dummy" && compact {
                return false
            }
            return true
        }()
        let nameLabel = displaySeatLabel(seat: seat, compass: partnerSeat.compass)
        let floorName = seatDisplayName(seat)
        let auctionCall = auctionCalloutText(for: seat)

        return HStack(alignment: .center, spacing: compact ? 8 : 12) {
            TableCamera(
                seatID: seat,
                isSelf: false,
                videoState: presence.videoState(for: seat, isActiveTurn: isActive),
                width: camW,
                height: camH,
                typeSize: compact ? 11 : 13,
                playerName: floorName,
                highlight: isActive ? BridgePalette.warmGold : nil
            ) {
                Text(floorName)
                    .foregroundStyle(isActive ? BridgePalette.warmGold : BridgePalette.ivory)
            }
            .shadow(color: isActive ? BridgePalette.warmGold.opacity(0.32) : Color.black.opacity(0.28),
                    radius: isActive ? 8 : 4, y: 1.5)

            seatIdentityStrip(
                name: nameLabel,
                floorName: floorName,
                role: showRole ? role : nil,
                isDealer: state.dealer == seat,
                isActive: isActive,
                activeText: activeText,
                primedCard: primed,
                fromDummy: partnerIsDummy,
                auctionCall: auctionCall,
                statusNote: sideStatusNote(for: seat),
                compact: compact,
                centered: false
            ) {
                if let card = primed {
                    commitPlayCard(card, fromSeat: seat)
                }
            }
        }
        .accessibilityElement(children: primed != nil ? .contain : .combine)
    }

    private func sideDummyHeader(dummySeat: String, compact: Bool) -> some View {
        let compass = compassForSeat(dummySeat)
        let nameLabel = compass.isEmpty ? seatDisplayName(dummySeat) : displaySeatLabel(seat: dummySeat, compass: compass)
        let floorName = seatDisplayName(dummySeat)
        let isActive = isSeatActiveIndicator(dummySeat)
        let activeText = activeTurnText(for: dummySeat)
        return seatIdentityStrip(
            name: nameLabel,
            floorName: floorName,
            role: "Dummy",
            isDealer: false,
            isActive: isActive,
            activeText: activeText,
            primedCard: nil,
            fromDummy: true,
            auctionCall: nil,
            statusNote: nil,
            compact: compact,
            centered: true
        ) {}
    }

    private func sideSeatChair(
        _ pair: (compass: String, seat: String),
        camW: CGFloat,
        camH: CGFloat,
        compact: Bool
    ) -> some View {
        let seat = pair.seat
        let isActive = isSeatActiveIndicator(seat)
        let isExposedSideDummy = state.dummyExposed && state.contract?.dummy == seat && seat != partnerSeat.seat && seat != seatID
        let activeText = activeTurnText(for: seat)
        let floorName = seatDisplayName(seat)
        let label = displaySeatLabel(seat: seat, compass: pair.compass)
        let role: String? = {
            if state.contract?.dummy == seat { return "Dummy" }
            if state.contract?.declarer == seat { return "Declarer" }
            return nil
        }()
        let count = state.handCounts[seat] ?? 0
        let auctionCall = auctionCalloutText(for: seat)
        let note = sideStatusNote(for: seat)

        return VStack(spacing: compact ? 3 : 4.5) {
            TableCamera(
                seatID: seat,
                isSelf: false,
                videoState: presence.videoState(for: seat, isActiveTurn: isActive),
                width: camW,
                height: camH,
                typeSize: compact ? 10.5 : 13,
                playerName: floorName,
                highlight: isActive ? BridgePalette.warmGold : nil
            ) {
                Text(floorName)
                    .foregroundStyle(isActive ? BridgePalette.warmGold : BridgePalette.ivory)
            }
            .shadow(color: isActive ? BridgePalette.warmGold.opacity(0.32) : Color.black.opacity(0.28),
                    radius: isActive ? 8 : 4, y: 1.5)

            // Calm metadata / traveling warm-gold turn indicator directly on felt
            VStack(spacing: 2) {
                let compassTag = shortCompass(pair.compass)
                HStack(spacing: 3.5) {
                    if state.dealer == seat {
                        DealerPuckView(size: compact ? 13 : 16)
                    }
                    if let role {
                        Text("\(compassTag) · \(role)")
                            .font(.system(size: compact ? 10.5 : 12, weight: .medium))
                            .foregroundStyle(BridgePalette.quietSage)
                            .lineLimit(1)
                    } else if !state.dummyExposed && snapshot.phase == "play" && count > 0 {
                        Text("\(compassTag) · \(count)")
                            .font(.system(size: compact ? 10.5 : 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(BridgePalette.quietSage.opacity(0.85))
                            .lineLimit(1)
                    } else if !compassTag.isEmpty {
                        Text(compassTag)
                            .font(.system(size: compact ? 10.5 : 12, weight: .medium))
                            .foregroundStyle(BridgePalette.quietSage.opacity(0.85))
                            .lineLimit(1)
                    }
                }

                if isActive, let activeText, !isExposedSideDummy {
                    activeTurnInline(text: activeText, compact: compact)
                } else if let auctionCall {
                    auctionCallBadge(auctionCall, compact: compact)
                } else if let note {
                    Text(note)
                        .font(.system(size: compact ? 11 : 12.5, weight: .medium).italic())
                        .foregroundStyle(BridgePalette.sideNote)
                        .lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(sideAccessibilitySummary(label: label, role: role, isDealer: state.dealer == seat, activeText: activeText, auctionCall: auctionCall, note: note))
    }

    private func sideAccessibilitySummary(
        label: String,
        role: String?,
        isDealer: Bool,
        activeText: String?,
        auctionCall: BridgeAuctionCallWire?,
        note: String?
    ) -> String {
        var parts = [label]
        if let role { parts.append(role) }
        if isDealer { parts.append("Dealer") }
        if let activeText { parts.append(activeText) }
        if let auctionCall { parts.append(auctionCall.label) }
        if let note { parts.append(note) }
        return parts.joined(separator: ", ")
    }

    private func selfVideoPod(width: CGFloat, height: CGFloat) -> some View {
        let isActive = isSeatActiveIndicator(seatID)
        let floorName = seatDisplayName(seatID)
        return TableCamera(
            seatID: seatID,
            isSelf: true,
            videoState: presence.selfVideoState(isActiveTurn: isActive),
            width: width,
            height: height,
            typeSize: width < 68 ? 10.5 : 13,
            playerName: floorName,
            highlight: isActive ? BridgePalette.warmGold : nil
        ) {
            Text(floorName)
                .foregroundStyle(isActive ? BridgePalette.warmGold : BridgePalette.ivory)
        }
        .shadow(color: isActive ? BridgePalette.warmGold.opacity(0.32) : Color.black.opacity(0.28),
                radius: isActive ? 8 : 4, y: 1.5)
    }

    private func ownSeatLabelRow(compact: Bool, centered: Bool) -> some View {
        let isActive = isSeatActiveIndicator(seatID)
        let role: String? = {
            if state.contract?.declarer == seatID { return "Declarer" }
            if state.contract?.dummy == seatID { return "Dummy" }
            return nil
        }()
        let nameLabel = selfSeatTitle(includeCompass: role == nil)
        let floorName = seatDisplayName(seatID)
        let activeText = activeTurnText(for: seatID)
        let primed = primedOwnCard
        let auctionCall = auctionCalloutText(for: seatID)

        return seatIdentityStrip(
            name: nameLabel,
            floorName: floorName,
            role: role,
            isDealer: state.dealer == seatID,
            isActive: isActive,
            activeText: activeText,
            primedCard: primed,
            fromDummy: false,
            auctionCall: auctionCall,
            statusNote: sideStatusNote(for: seatID),
            compact: compact,
            centered: centered
        ) {
            if let card = primed {
                commitPlayCard(card, fromSeat: seatID)
            }
        }
    }

    @ViewBuilder
    private func ownHandDock(
        profile: TableLayoutProfile,
        compact: Bool,
        fanWidth: CGFloat,
        fanMaxHeight: CGFloat,
        selfCamW: CGFloat,
        selfCamH: CGFloat
    ) -> some View {
        if compact {
            VStack(spacing: 4) {
                HStack(alignment: .center, spacing: 8) {
                    if prefs.handedness == .left {
                        Spacer(minLength: 2)
                        ownSeatLabelRow(compact: true, centered: false)
                        selfVideoPod(width: selfCamW, height: selfCamH)
                    } else {
                        selfVideoPod(width: selfCamW, height: selfCamH)
                        ownSeatLabelRow(compact: true, centered: false)
                        Spacer(minLength: 2)
                    }
                }
                .padding(.horizontal, 10)

                ownHandFan(availableWidth: fanWidth, maxHeight: fanMaxHeight, compact: true, phoneLandscape: false)
            }
        } else {
            HStack(alignment: .bottom, spacing: profile.isLandscape ? 18 : 12) {
                if prefs.handedness == .left {
                    Color.clear.frame(width: selfCamW, height: 1)
                    Spacer(minLength: 4)
                    VStack(spacing: 5) {
                        ownSeatLabelRow(compact: false, centered: true)
                        ownHandFan(availableWidth: fanWidth, maxHeight: fanMaxHeight, compact: false, phoneLandscape: false)
                    }
                    Spacer(minLength: 4)
                    selfVideoPod(width: selfCamW, height: selfCamH)
                        .padding(.bottom, 6)
                } else {
                    selfVideoPod(width: selfCamW, height: selfCamH)
                        .padding(.bottom, 6)
                    Spacer(minLength: 4)
                    VStack(spacing: 5) {
                        ownSeatLabelRow(compact: false, centered: true)
                        ownHandFan(availableWidth: fanWidth, maxHeight: fanMaxHeight, compact: false, phoneLandscape: false)
                    }
                    Spacer(minLength: 4)
                    Color.clear.frame(width: selfCamW, height: 1)
                }
            }
            .padding(.horizontal, profile.isLandscape ? 22 : 16)
        }
    }

    /// Clean Brand-style seat label + role + traveling warm-gold dot + optional nearby fixed `Play 9♦` button.
    @ViewBuilder
    private func seatIdentityStrip(
        name: String,
        floorName: String,
        role: String?,
        isDealer: Bool,
        isActive: Bool,
        activeText: String?,
        primedCard: WireCard?,
        fromDummy: Bool,
        auctionCall: BridgeAuctionCallWire?,
        statusNote: String?,
        compact: Bool,
        centered: Bool,
        onCommitPrimed: @escaping () -> Void
    ) -> some View {
        let preferredNameSize: CGFloat = compact ? 15 : 18
        let nameFloor = CGFloat(PlayerName.fontSize(for: floorName))
        let nameSize = CGFloat(PlayerName.displayFontSize(for: floorName, preferred: Double(preferredNameSize)))
        let roleSize: CGFloat = compact ? 12 : 14

        let identity = HStack(spacing: compact ? 4 : 6) {
            Text(name)
                .font(.system(size: nameSize, weight: .semibold, design: .serif))
                .foregroundStyle(BridgePalette.ivory)
                .lineLimit(1)
                .minimumScaleFactor(nameFloor / nameSize)

            if isDealer {
                DealerPuckView(size: compact ? 14 : 17)
            }

            if let role {
                Text("·")
                    .font(.system(size: roleSize, weight: .medium))
                    .foregroundStyle(BridgePalette.quietSage.opacity(0.65))
                Text(role)
                    .font(.system(size: roleSize, weight: .medium))
                    .foregroundStyle(BridgePalette.quietSage)
                    .lineLimit(1)
            }
        }

        let actionCluster: AnyView? = {
            if isActive, let card = primedCard {
                return AnyView(
                    HStack(spacing: compact ? 6 : 8) {
                        travelingWarmGoldDot(size: compact ? 7.5 : 8.5)
                        BridgeFixedPlayButton(
                            card: card,
                            fromDummy: fromDummy,
                            highContrast: prefs.highContrast,
                            compact: compact,
                            action: onCommitPrimed
                        )
                    }
                )
            } else if isActive, let activeText {
                return AnyView(activeTurnInline(text: activeText, compact: compact))
            } else if let auctionCall {
                return AnyView(auctionCallBadge(auctionCall, compact: compact))
            } else if let statusNote {
                return AnyView(
                    Text(statusNote)
                        .font(.system(size: roleSize, weight: .medium).italic())
                        .foregroundStyle(BridgePalette.sideNote)
                        .lineLimit(1)
                )
            }
            return nil
        }()

        if let actionCluster {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: compact ? 7 : 10) {
                    identity
                    actionCluster
                }
                VStack(alignment: centered ? .center : .leading, spacing: 3) {
                    identity
                    actionCluster
                }
            }
            .shadow(color: Color.black.opacity(0.24), radius: 2, y: 1)
        } else {
            identity
                .shadow(color: Color.black.opacity(0.24), radius: 2, y: 1)
        }
    }

    private func travelingWarmGoldDot(size: CGFloat) -> some View {
        let dot = Circle()
            .fill(BridgePalette.warmGold)
            .frame(width: size, height: size)
            .shadow(color: BridgePalette.dotGlow.opacity(0.55), radius: 5, y: 0)
            .overlay(
                Circle()
                    .stroke(BridgePalette.warmGold.opacity(0.26), lineWidth: max(2, size * 0.28))
            )
            .accessibilityHidden(true)

        return Group {
            if reduceMotion || state.pendingClaim != nil {
                dot
            } else {
                dot.matchedGeometryEffect(id: "bridgeTurnDot", in: turnDotSpot, properties: .position)
            }
        }
    }

    private func activeTurnInline(text: String, compact: Bool) -> some View {
        HStack(spacing: compact ? 5 : 6) {
            travelingWarmGoldDot(size: compact ? 7 : 8)
            Text(text)
                .font(.system(size: compact ? 12 : 14, weight: .semibold))
                .foregroundStyle(BridgePalette.warmGold)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .shadow(color: Color.black.opacity(0.28), radius: 2, y: 1)
    }

    private func auctionCalloutText(for seat: String) -> BridgeAuctionCallWire? {
        guard snapshot.phase == "auction" else { return nil }
        return state.auction.history.last(where: { $0.seat == seat })?.call
    }

    @ViewBuilder
    private func auctionCallBadge(_ call: BridgeAuctionCallWire, compact: Bool) -> some View {
        switch call {
        case .pass:
            Text("Pass")
                .font(.system(size: compact ? 11.5 : 13, weight: .medium))
                .foregroundStyle(BridgePalette.quietSage.opacity(0.92))
                .lineLimit(1)
        case .double, .redouble:
            Text(call.label)
                .font(.system(size: compact ? 10.5 : 12, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, compact ? 7 : 9)
                .padding(.vertical, 2)
                .background(HousePalette.alertCoral, in: Capsule(style: .circular))
        case let .bid(level, strain):
            let badgeSize: CGFloat = compact ? 11 : 12.5
            Group {
                if let suit = strain.trumpSuit?.playingSuit {
                    InlineCardToken(
                        rank: "\(level)",
                        suit: suit,
                        fontSize: badgeSize,
                        weight: .bold,
                        suitSpacing: 1.5,
                        rankColor: HousePalette.parchmentInk,
                        suitColor: HousePalette.suitColor(for: suit, highContrast: prefs.highContrast)
                    )
                } else {
                    Text("\(level)NT")
                        .font(.system(size: badgeSize, weight: .bold))
                        .foregroundStyle(HousePalette.parchmentInk)
                }
            }
            .padding(.horizontal, compact ? 7 : 9)
            .padding(.vertical, 2)
            .background(HousePalette.parchmentChip, in: Capsule(style: .circular))
            .overlay(Capsule(style: .circular).strokeBorder(HousePalette.dealerDiscBorder, lineWidth: 0.9))
        }
    }

    // MARK: - Own 13-Card Hand Fan

    private func ownHandFan(
        availableWidth: CGFloat,
        maxHeight: CGFloat,
        compact: Bool,
        phoneLandscape: Bool
    ) -> some View {
        let playableSet: Set<UInt32> = canPlayOwnHandNow ? Set(state.legal.playableCardIDs) : []
        let activeSelectedID: UInt32? = {
            guard canPlayOwnHandNow, let id = inspectedCardID, playableSet.contains(id) else { return nil }
            return id
        }()

        return BridgeBrandOwnHandFan(
            cards: orderedHand,
            prefs: prefs,
            availableWidth: availableWidth,
            maxHeight: maxHeight,
            compact: compact,
            phoneLandscape: phoneLandscape,
            playableIDs: playableSet,
            selectedID: activeSelectedID,
            isPlayPhase: snapshot.phase == "play",
            isOwnTurnActive: canPlayOwnHandNow,
            onSelectCard: { card in
                guard canPlayOwnHandNow, playableSet.contains(card.id) else { return }
                HouseHaptics.selection()
                inspectedCardID = card.id
            },
            onCommitCard: { card in
                commitPlayCard(card, fromSeat: seatID)
            },
            onInertTap: {
                if inspectedCardID != nil {
                    inspectedCardID = nil
                }
            }
        )
    }

    // MARK: - Center Stage (Bidding Box OR Side Dummy + Trick)

    @ViewBuilder
    private func centerStage(
        profile: TableLayoutProfile,
        maxWidth: CGFloat,
        trickMaxHeight: CGFloat,
        sideDummyMaxHeight: CGFloat
    ) -> some View {
        switch snapshot.phase {
        case "auction":
            biddingBox(profile: profile, maxWidth: min(profile.isCompact ? 260 : 440, maxWidth))
        case "play":
            VStack(spacing: profile.isCompact ? 4 : 8) {
                if state.dummyExposed,
                   let dummySeat = state.contract?.dummy,
                   dummySeat != partnerSeat.seat,
                   dummySeat != seatID,
                   !dummyColumns.isEmpty,
                   sideDummyMaxHeight > 0
                {
                    VStack(spacing: 3) {
                        sideDummyHeader(dummySeat: dummySeat, compact: profile.isCompact)
                        BridgeBrandDummyColumnsView(
                            columns: dummyColumns,
                            prefs: prefs,
                            compact: profile.isCompact,
                            phoneLandscape: false,
                            maxWidth: maxWidth,
                            maxHeight: max(76, sideDummyMaxHeight - 22),
                            playableIDs: [],
                            isDummyTurnActive: false,
                            isPlayPhase: true,
                            selectedID: nil,
                            onSelectCard: { _ in },
                            onCommitCard: { _ in },
                            onInertTap: {
                                if inspectedCardID != nil { inspectedCardID = nil }
                            }
                        )
                    }
                }
                trickCascadeCluster(
                    compact: profile.isCompact,
                    phoneLandscape: false,
                    maxWidth: maxWidth,
                    maxHeight: trickMaxHeight
                )
            }
        default:
            EmptyView()
        }
    }

    /// Warm-cream (`#FFFAF0`) tactile Bridge Bidding Box with beveled `#D8CCB4` lip,
    /// warm-gold selected level (`1..7`), suit-colored bid tabs (`♣ ♦ ♥ ♠ NT`),
    /// deep `#0A4141` Pass pill, crimson `X`, and blue `XX`.
    private func biddingBox(profile: TableLayoutProfile, maxWidth: CGFloat) -> some View {
        let canAct = state.legal.canPass || !state.legal.legalBids.isEmpty || state.legal.canDouble || state.legal.canRedouble
        let compact = profile.isCompact
        let boxShape = RoundedRectangle(cornerRadius: 15, style: .continuous)

        return Group {
            if canAct {
                VStack(spacing: compact ? 6 : 8) {
                    // Level Selector (`1` through `7`)
                    HStack(spacing: compact ? 3.5 : 5) {
                        ForEach(1...7, id: \.self) { level in
                            let hasLegal = state.legal.legalBids.contains(where: { $0.level == level })
                            let active = selectedLevel == level
                            let tabShape = RoundedRectangle(cornerRadius: 8, style: .continuous)
                            Button {
                                guard !active, hasLegal, !isActionLocked else { return }
                                HouseHaptics.selection()
                                selectedLevel = level
                            } label: {
                                Text("\(level)")
                                    .font(.system(size: compact ? 13 : 15, weight: .heavy).monospacedDigit())
                                    .foregroundStyle(
                                        active
                                            ? BridgePalette.buttonInk
                                            : (hasLegal ? BridgePalette.boxInk : BridgePalette.boxDisabledInk)
                                    )
                                    .frame(maxWidth: .infinity)
                                    .frame(minHeight: profile.isPhoneLandscape ? 32 : (compact ? 36 : 40))
                                    .background {
                                        if active {
                                            tabShape.fill(BridgePalette.goldLip).offset(y: 2)
                                            tabShape.fill(BridgePalette.warmGold)
                                        } else if hasLegal {
                                            tabShape.fill(BridgePalette.boxLip).offset(y: 2)
                                            tabShape.fill(BridgePalette.boxCardFace)
                                        } else {
                                            tabShape.fill(BridgePalette.boxDisabledBg)
                                        }
                                    }
                                    .overlay(
                                        tabShape.strokeBorder(
                                            active ? BridgePalette.goldLip : (hasLegal ? BridgePalette.boxBorder : BridgePalette.boxLip.opacity(0.8)),
                                            lineWidth: 1
                                        )
                                    )
                                    .contentShape(tabShape)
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
                            let strainColor: Color = strain.trumpSuit.map {
                                HousePalette.suitColor(for: $0.playingSuit, highContrast: prefs.highContrast)
                            } ?? BridgePalette.boxInk
                            let cardShape = RoundedRectangle(cornerRadius: 9, style: .continuous)
                            Button {
                                guard legal, !isActionLocked else { return }
                                HouseHaptics.medium()
                                submitLockedAction([
                                    "action": "bid",
                                    "level": .from(selectedLevel),
                                    "strain": .string(strain.rawValue),
                                ])
                            } label: {
                                let btnSize: CGFloat = compact ? 13 : 15.5
                                Group {
                                    if let suit = strain.trumpSuit?.playingSuit {
                                        InlineCardToken(
                                            rank: "\(selectedLevel)",
                                            suit: suit,
                                            fontSize: btnSize,
                                            weight: .heavy,
                                            suitSpacing: 1.75,
                                            rankColor: legal ? BridgePalette.boxInk : BridgePalette.boxDisabledInk,
                                            suitColor: legal ? strainColor : BridgePalette.boxDisabledInk
                                        )
                                    } else {
                                        Text("\(selectedLevel)NT")
                                            .font(.system(size: btnSize, weight: .heavy))
                                            .foregroundStyle(legal ? BridgePalette.boxInk : BridgePalette.boxDisabledInk)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: profile.isPhoneLandscape ? 34 : (compact ? 38 : 42))
                                .background {
                                    if legal {
                                        cardShape.fill(BridgePalette.boxLip).offset(y: 2.5)
                                        cardShape.fill(BridgePalette.boxCardFace)
                                    } else {
                                        cardShape.fill(BridgePalette.boxDisabledBg)
                                    }
                                }
                                .overlay(
                                    cardShape.strokeBorder(
                                        legal ? BridgePalette.boxBorder : BridgePalette.boxLip.opacity(0.75),
                                        lineWidth: 1
                                    )
                                )
                                .contentShape(cardShape)
                            }
                            .buttonStyle(TableControlButtonStyle(cornerRadius: 9))
                            .disabled(!legal || isActionLocked)
                        }
                    }

                    // Permanent Call Slots: Deep #0A4141 Pass | Crimson X | Blue XX
                    HStack(spacing: compact ? 5 : 7) {
                        let passShape = RoundedRectangle(cornerRadius: 9, style: .continuous)
                        Button {
                            guard state.legal.canPass, !isActionLocked else { return }
                            HouseHaptics.light()
                            submitLockedAction(["action": "pass"])
                        } label: {
                            Text("Pass")
                                .font(.system(size: compact ? 13 : 14.5, weight: .bold))
                                .foregroundStyle(state.legal.canPass ? BridgePalette.boxCream : BridgePalette.boxDisabledInk)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: profile.isPhoneLandscape ? 32 : (compact ? 38 : 40))
                                .background {
                                    if state.legal.canPass {
                                        passShape.fill(BridgePalette.passParlorLip).offset(y: 2)
                                        passShape.fill(BridgePalette.passParlor)
                                    } else {
                                        passShape.fill(BridgePalette.boxDisabledBg)
                                    }
                                }
                                .overlay(
                                    passShape.strokeBorder(
                                        state.legal.canPass ? BridgePalette.passParlorLip : BridgePalette.boxLip.opacity(0.8),
                                        lineWidth: 1
                                    )
                                )
                                .contentShape(passShape)
                        }
                        .buttonStyle(TableControlButtonStyle(cornerRadius: 9))
                        .disabled(!state.legal.canPass || isActionLocked)

                        let dblShape = RoundedRectangle(cornerRadius: 9, style: .continuous)
                        Button {
                            guard state.legal.canDouble, !isActionLocked else { return }
                            HouseHaptics.medium()
                            submitLockedAction(["action": "double"])
                        } label: {
                            Text("X")
                                .font(.system(size: compact ? 13 : 14.5, weight: .black))
                                .foregroundStyle(state.legal.canDouble ? BridgePalette.boxCream : BridgePalette.boxDisabledInk)
                                .frame(width: compact ? 50 : 72)
                                .frame(minHeight: profile.isPhoneLandscape ? 32 : (compact ? 38 : 40))
                                .background {
                                    if state.legal.canDouble {
                                        dblShape.fill(BridgePalette.doubleCrimsonLip).offset(y: 2)
                                        dblShape.fill(BridgePalette.doubleCrimson)
                                    } else {
                                        dblShape.fill(BridgePalette.boxDisabledBg)
                                    }
                                }
                                .overlay(
                                    dblShape.strokeBorder(
                                        state.legal.canDouble ? BridgePalette.doubleCrimsonLip : BridgePalette.boxLip.opacity(0.8),
                                        lineWidth: 1
                                    )
                                )
                                .contentShape(dblShape)
                        }
                        .buttonStyle(TableControlButtonStyle(cornerRadius: 9))
                        .disabled(!state.legal.canDouble || isActionLocked)

                        let rdblShape = RoundedRectangle(cornerRadius: 9, style: .continuous)
                        Button {
                            guard state.legal.canRedouble, !isActionLocked else { return }
                            HouseHaptics.medium()
                            submitLockedAction(["action": "redouble"])
                        } label: {
                            Text("XX")
                                .font(.system(size: compact ? 13 : 14.5, weight: .black))
                                .foregroundStyle(state.legal.canRedouble ? BridgePalette.boxCream : BridgePalette.boxDisabledInk)
                                .frame(width: compact ? 52 : 74)
                                .frame(minHeight: profile.isPhoneLandscape ? 32 : (compact ? 38 : 40))
                                .background {
                                    if state.legal.canRedouble {
                                        rdblShape.fill(BridgePalette.redoubleBlueLip).offset(y: 2)
                                        rdblShape.fill(BridgePalette.redoubleBlue)
                                    } else {
                                        rdblShape.fill(BridgePalette.boxDisabledBg)
                                    }
                                }
                                .overlay(
                                    rdblShape.strokeBorder(
                                        state.legal.canRedouble ? BridgePalette.redoubleBlueLip : BridgePalette.boxLip.opacity(0.8),
                                        lineWidth: 1
                                    )
                                )
                                .contentShape(rdblShape)
                        }
                        .buttonStyle(TableControlButtonStyle(cornerRadius: 9))
                        .disabled(!state.legal.canRedouble || isActionLocked)
                    }
                }
                .padding(profile.isPhoneLandscape ? 8 : (compact ? 10 : 14))
                .frame(maxWidth: maxWidth)
                .background {
                    boxShape.fill(BridgePalette.boxLip).offset(y: 3.5)
                    boxShape.fill(BridgePalette.boxCream)
                }
                .overlay(boxShape.strokeBorder(BridgePalette.boxBorder, lineWidth: 1.1))
                .shadow(color: Color.black.opacity(0.36), radius: 12, y: 6)
            }
        }
    }

    // MARK: - Overlapping Play-Order Trick with Clean Bare-Felt Seat Labels Below Cards

    private func trickCascadeCluster(
        compact: Bool,
        phoneLandscape: Bool,
        maxWidth: CGFloat,
        maxHeight: CGFloat
    ) -> some View {
        let plays = state.currentTrick
        let lastTrick = plays.isEmpty ? state.lastTrick : nil

        let labelBandH: CGFloat = phoneLandscape ? 28 : (compact ? 31 : 36)
        let staggerY: CGFloat = phoneLandscape ? 3 : (compact ? 4 : 6)
        let baseCardW: CGFloat = phoneLandscape ? 54 : (compact ? 64 : 84)
        let heightLimitedW = floor(max(40, (maxHeight - labelBandH - staggerY * 2 - 4) / 1.404))
        // 4 overlapping cards take cardW + 3 * (0.58 * cardW) = 2.74 * cardW
        let widthLimitedW = floor(max(40, (maxWidth - 12) / 2.76))
        let cardW = max(40, min(baseCardW, heightLimitedW, widthLimitedW))
        let cardH = cardW * 1.404
        let stepX = round(cardW * 0.58)
        let containerW = cardW + 3 * stepX + 12
        let containerH = cardH + staggerY * 2 + labelBandH
        let angles: [Double] = [-2.4, 1.5, -1.2, 2.2]
        let labelMaxW = max(58, stepX * 2.0 - 6)

        @ViewBuilder
        func trickCardView(play: BridgeTrickPlayWire, idx: Int, isWinner: Bool) -> some View {
            let x = (CGFloat(idx) - 1.5) * stepX
            let yOffset: CGFloat = idx.isMultiple(of: 2) ? -staggerY : staggerY
            let label = play.seat == seatID ? "You" : seatDisplayName(play.seat)
            let nameFloor = CGFloat(PlayerName.fontSize(for: label))
            let nameSize = CGFloat(PlayerName.displayFontSize(for: label, preferred: phoneLandscape ? 10.5 : (compact ? 11.5 : 13)))
            let cornerR = max(5, cardW * 0.092)
            let tier1: CGFloat = phoneLandscape ? 8 : (compact ? 9 : 11)
            let tier2: CGFloat = phoneLandscape ? 19 : (compact ? 21 : 25)
            let labelDropY = cardH / 2 + staggerY + (idx.isMultiple(of: 2) ? tier1 : tier2)

            ZStack {
                PlayingCardView(
                    card: play.card.toPitchCard(),
                    prefs: prefs,
                    size: .table,
                    displayMode: .fanSideIndex,
                    explicitWidth: cardW,
                    explicitCornerRadius: cornerR,
                    useWarmStock: true,
                    directionalShadowX: -4.5
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                        .strokeBorder(isWinner ? BridgePalette.takenRim : Color.clear, lineWidth: 2.6)
                )
                .rotationEffect(.degrees(angles[idx % angles.count]))
                .offset(x: x, y: yOffset - labelBandH / 2)

                // Clean bare-felt seat label strictly below the trick card — zero dark pill box!
                Text(label)
                    .font(.system(size: nameSize, weight: isWinner ? .bold : .medium))
                    .foregroundStyle(isWinner ? BridgePalette.warmGold : BridgePalette.quietSage)
                    .lineLimit(1)
                    .minimumScaleFactor(nameFloor / nameSize)
                    .shadow(color: Color.black.opacity(0.42), radius: 2, y: 1)
                    .frame(maxWidth: labelMaxW)
                    .offset(x: x, y: labelDropY - labelBandH / 2)
            }
            .zIndex(Double(idx))
        }

        return ZStack {
            if !plays.isEmpty {
                ForEach(Array(plays.enumerated()), id: \.element.id) { idx, play in
                    trickCardView(play: play, idx: idx, isWinner: false)
                }
            } else if let last = lastTrick, !last.plays.isEmpty {
                Button {
                    HouseHaptics.light()
                    showLastTrickSheet = true
                } label: {
                    ZStack {
                        ForEach(Array(last.plays.enumerated()), id: \.element.id) { idx, play in
                            trickCardView(play: play, idx: idx, isWinner: play.seat == last.winner)
                        }
                    }
                    .opacity(0.94)
                    .frame(width: containerW, height: containerH)
                    .contentShape(Rectangle())
                }
                .buttonStyle(FeltChromePressStyle(cornerRadius: 12))
                .accessibilityLabel("Review Trick \(last.number), won by \(last.winner == seatID ? "You" : seatDisplayName(last.winner))")
            } else {
                Text(state.trickNumber <= 1 ? "Opening lead" : "Trick \(state.trickNumber)")
                    .font(.system(size: compact ? 12 : 13.5, weight: .medium))
                    .foregroundStyle(BridgePalette.quietSage.opacity(0.75))
            }
        }
        .frame(width: containerW, height: containerH)
    }

    // MARK: - Last Trick Review Sheet & Claim Sheet (RoomSheet — Crisp in Light & Dark)

    private func lastTrickReviewSheet(_ trick: BridgeCompletedTrickWire) -> some View {
        let winnerName = trick.winner == seatID ? "You" : seatDisplayName(trick.winner)
        return RoomSheet(
            title: "Trick \(trick.number)",
            subtitle: "Led \(trick.ledSuit.textPresentationSymbol) · Won by \(winnerName)"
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
                                    .strokeBorder(isWinner ? BridgePalette.takenRim : Color.clear, lineWidth: 2.4)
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

    // MARK: - Deal & Match Summary Phase (Chicago/Rubber T-Pad + All 4 Quiet Video Frames)

    private var matchWinnerHeadline: String? {
        guard snapshot.finished else { return nil }
        let viewerIsNS = myCompass == "N" || myCompass == "S"
        let weSide = viewerIsNS ? "NS" : "EW"
        let theySide = viewerIsNS ? "EW" : "NS"
        func sideTotal(_ side: String) -> Int {
            if let direct = snapshot.scores[side] { return direct }
            if let rep = state.partnerships[side]?.first, let s = snapshot.scores[rep] { return s }
            return side == "NS"
                ? (state.rubber.nsBelowTotal + state.rubber.nsAboveTotal)
                : (state.rubber.ewBelowTotal + state.rubber.ewAboveTotal)
        }
        let we = sideTotal(weSide)
        let they = sideTotal(theySide)
        if we == they { return "Match tied · \(we)" }
        return we > they ? "We won · \(we)" : "They won · \(they)"
    }

    private func summaryPhase(profile: TableLayoutProfile) -> some View {
        let centerPad = VStack(spacing: 14) {
            if let victory = matchWinnerHeadline {
                Text(victory)
                    .font(.custom("Georgia-Bold", size: profile.isCompact ? 22 : 26))
                    .foregroundStyle(BridgePalette.warmGold)
                    .shadow(color: Color.black.opacity(0.36), radius: 3, y: 1)
                    .multilineTextAlignment(.center)
            }

            if let breakdown = state.lastBreakdown {
                let headline = breakdown.passedOut
                    ? "Deal \(breakdown.dealNumber) · Passed Out"
                    : "Deal \(breakdown.dealNumber) · \(breakdown.contract?.label ?? "Contract") \(breakdown.made ? "Made" : "Down \(breakdown.undertricks)")"
                VStack(spacing: 3) {
                    Text(headline)
                        .font(.system(size: profile.isCompact ? 17 : 20, weight: .bold, design: .serif))
                        .foregroundStyle(BridgePalette.ivory)
                    if !breakdown.passedOut {
                        Text("Declarer won \(breakdown.declarerTricks) of 13 tricks")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(BridgePalette.quietSage)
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
                            let pName = play.seat == seatID ? "You" : seatDisplayName(play.seat)
                            let nameFloor = CGFloat(PlayerName.fontSize(for: pName))
                            let nameSize = CGFloat(PlayerName.displayFontSize(for: pName, preferred: 11.5))
                            VStack(spacing: 3) {
                                PlayingCardView(
                                    card: play.card.toPitchCard(),
                                    prefs: prefs,
                                    size: .table,
                                    explicitWidth: cardW
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: max(4, cardW * 0.10), style: .continuous)
                                        .strokeBorder(isWinner ? BridgePalette.takenRim : Color.clear, lineWidth: 2)
                                )
                                Text(pName)
                                    .font(.system(size: nameSize, weight: isWinner ? .bold : .medium))
                                    .foregroundStyle(isWinner ? BridgePalette.warmGold : BridgePalette.quietSage)
                                    .lineLimit(1)
                                    .minimumScaleFactor(nameFloor / nameSize)
                            }
                        }
                    }
                    Text("Trick \(last.number) · Won by \(winnerName)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(BridgePalette.quietSage)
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
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 600, maximumDistance: 24)
                    .updating($holdingScore) { pressing, state, _ in
                        state = pressing
                    }
            )

            if !snapshot.finished && state.legal.canNextHand {
                BetweenHandsDealerStrip(
                    transitionKey: "bridge:d\(state.dealNumber):v\(snapshot.version)",
                    nextHeadline: nextDealerHeadline,
                    settleDuration: 5.2,
                    shuffleDuration: 2.2,
                    isPaused: isAnyOverlayOpen,
                    onAdvance: {
                        submitLockedAction(["action": "next_hand"])
                    }
                )
            } else if snapshot.finished {
                if let restart = menuExtras?.onStartNewGame {
                    DealAgainButton(restart: restart)
                }
                WhileWeVisitView(compact: true)
            }
        }

        return Group {
            if profile.isWide {
                VStack(spacing: 0) {
                    partnerTopRow(camW: 82, camH: 58, compact: false, partnerIsDummy: false)
                        .padding(.top, 6)

                    HStack(alignment: .center, spacing: 14) {
                        sideSeatChair(leftSeat, camW: 82, camH: 58, compact: false)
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

                        sideSeatChair(rightSeat, camW: 82, camH: 58, compact: false)
                            .padding(.trailing, profile.isLandscape ? 22 : 12)
                    }
                    .frame(maxHeight: .infinity)

                    HStack {
                        selfVideoPod(width: 82, height: 58)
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
                            sideSeatChair(partnerSeat, camW: 60, camH: 42, compact: true)
                            sideSeatChair(leftSeat, camW: 60, camH: 42, compact: true)
                            sideSeatChair(rightSeat, camW: 60, camH: 42, compact: true)
                            selfVideoPod(width: 60, height: 42)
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

// MARK: - Brand Nearby Fixed Warm-Gold `Play 9♦` Button

private struct BridgeFixedPlayButton: View {
    let card: WireCard
    let fromDummy: Bool
    let highContrast: Bool
    let compact: Bool
    let action: () -> Void

    private var labelContent: some View {
        let size: CGFloat = compact ? 13 : 15
        let suitColor = card.suit.map {
            BridgePalette.buttonSuitColor($0.playingSuit, highContrast: highContrast)
        } ?? BridgePalette.buttonInk
        return CardActionLabel(
            verb: "Play",
            card: card,
            fontSize: size,
            weight: .bold,
            suitSpacing: 1.75,
            verbColor: BridgePalette.buttonInk,
            rankColor: BridgePalette.buttonInk,
            suitColor: suitColor
        )
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, compact ? 11 : 13)
        .frame(minHeight: compact ? 32 : 36)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(BridgePalette.warmGold)
        )
        .shadow(color: Color.black.opacity(0.28), radius: 3, y: 1.5)
    }

    var body: some View {
        Button(action: action) {
            labelContent
        }
        .buttonStyle(TableControlButtonStyle(cornerRadius: 7, pressFill: Color.white.opacity(0.24)))
        .accessibilityLabel("Play \(card.accessibleName) from \(fromDummy ? "dummy" : "your hand")")
    }
}

/// Extends hit testing cleanly across the trailing/bottom edge of a shifted or lifted selected card
/// so tapping the exact same spot twice always commits (matches Brand's `.selected:before` inset).
private struct BridgeShiftedHitRect: Shape {
    let extraLeading: CGFloat
    let extraBottom: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(CGRect(
            x: rect.minX - extraLeading,
            y: rect.minY,
            width: rect.width + extraLeading,
            height: rect.height + extraBottom
        ))
    }
}

// MARK: - Shared Brand Bridge Card Surface (Warm-Gold Live Rim, Selected Ring, Adaptive Dummy Index)

private struct BridgeBrandCardSurface: View {
    let card: WireCard
    let prefs: PersonalPrefs
    let cardWidth: CGFloat
    let cornerRadius: CGFloat
    let isPlayable: Bool
    let isSelected: Bool
    let shadeOpacity: Double
    var mirrorIndexRight: Bool = false
    var isCascadeCovered: Bool = false
    var cascadeStride: CGFloat = 24
    var directionalShadowX: CGFloat = 0

    private var cardHeight: CGFloat { cardWidth * 1.404 }

    var body: some View {
        let sheet = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            ZStack {
                CardPaperView(
                    face: card.toPitchCard(),
                    prefs: prefs,
                    stock: .warm,
                    cornerRadius: cornerRadius,
                    mirrorIndexRight: mirrorIndexRight,
                    cascade: isCascadeCovered,
                    reserveTopEdge: false
                )

                if isCascadeCovered {
                    cascadeTopIndexStrip
                }

                if shadeOpacity > 0 {
                    sheet.fill(Color.black.opacity(shadeOpacity))
                        .allowsHitTesting(false)
                }
            }
            .saturation(shadeOpacity > 0 ? 0.84 : 1.0)
            .brightness(shadeOpacity > 0.10 ? -0.05 : 0)

            // Crisp rim matching Brand's `.live` / `.selected` card styling
            if isSelected {
                sheet.strokeBorder(BridgePalette.selectedRing, lineWidth: max(2.8, cardWidth * 0.046))
            } else if isPlayable {
                sheet.strokeBorder(BridgePalette.liveRim, lineWidth: max(1.9, cardWidth * 0.032))
            } else {
                sheet.strokeBorder(Color(red: 28.0 / 255.0, green: 34.0 / 255.0, blue: 30.0 / 255.0).opacity(0.24), lineWidth: 0.85)
            }
        }
        .frame(width: cardWidth, height: cardHeight)
        .clipShape(sheet)
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: cornerRadius + 2.2, style: .continuous)
                    .stroke(BridgePalette.selectedFrame, lineWidth: 2.2)
                    .padding(-2.0)
                    .allowsHitTesting(false)
            }
        }
        .compositingGroup()
        .shadow(
            color: isSelected
                ? Color.black.opacity(0.50)
                : (isPlayable ? BridgePalette.liveBevel.opacity(0.35) : Color.black.opacity(0.34)),
            radius: isSelected ? 9 : (isPlayable ? 4 : 3.5),
            x: directionalShadowX,
            y: isSelected ? 5 : (isPlayable ? 2.5 : 2)
        )
        .shadow(
            color: isPlayable && !isSelected ? Color.black.opacity(0.32) : .clear,
            radius: 3.5,
            y: 3
        )
    }

    private var cascadeTopIndexStrip: some View {
        let pitchCard = card.toPitchCard()
        let stripH = max(14, min(cardWidth * 0.36, cascadeStride + 2.5))
        let rankSize = max(10, min(cardWidth * 0.25, cascadeStride * 0.72))
        let isTen = pitchCard.rankLabel == "10"
        let ink: Color = {
            if case let .standard(suit, _) = pitchCard {
                return HousePalette.suitColor(for: suit, highContrast: prefs.highContrast)
            }
            return HousePalette.cardInk
        }()

        return VStack(spacing: 0) {
            HStack(spacing: 1) {
                Text(pitchCard.rankLabel)
                    .font(.system(size: rankSize, weight: .heavy, design: .rounded))
                    .tracking(isTen ? -1.4 : -0.2)
                    .scaleEffect(x: isTen ? 0.86 : 0.96, y: 1.0, anchor: .leading)
                    .lineLimit(1)
                Spacer(minLength: 1)
                if case let .standard(suit, _) = pitchCard {
                    Image(systemName: suit.sfSymbolName)
                        .font(.system(size: rankSize * 0.80, weight: .bold))
                }
            }
            .foregroundStyle(ink)
            .padding(.horizontal, max(4, cardWidth * 0.085))
            .frame(height: stripH, alignment: .center)
            .background(CardHandTone.stock)

            Spacer(minLength: 0)
        }
    }
}

// MARK: - Dynamic 4-Column Exposed Dummy (Adapts Stride to Longest Suit up to 7–8+ Cards!)

private struct BridgeDummyMetrics {
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let columnSpacing: CGFloat
    let verticalStep: CGFloat
    let chosenShift: CGFloat
    let naturalHeight: CGFloat

    init(
        columnCount: Int,
        maxCards: Int,
        maxWidth: CGFloat,
        maxHeight: CGFloat,
        compact: Bool,
        phoneLandscape: Bool
    ) {
        let cols = max(1, columnCount)
        let rows = max(1, maxCards)
        columnSpacing = phoneLandscape ? 5 : (compact ? 7 : 14)

        let shiftRatio: CGFloat = 0.125
        let maxBaseW: CGFloat = phoneLandscape ? 58 : (compact ? 74 : 96)
        let fitW = floor((maxWidth - columnSpacing * CGFloat(cols - 1)) / (CGFloat(cols) + shiftRatio))
        let widthLimited = max(34, min(maxBaseW, fitW))

        // Scale card width slightly downward if a 7–8 card dummy suit needs extra vertical stride budget.
        let minStrideRatio: CGFloat = rows >= 7 ? 0.24 : 0.29
        let heightFactor = 1.404 + CGFloat(rows - 1) * minStrideRatio
        let heightLimited = floor(max(34, (maxHeight - 8) / heightFactor))

        cardWidth = max(34, min(widthLimited, heightLimited))
        cardHeight = cardWidth * 1.404
        chosenShift = round(cardWidth * shiftRatio)

        let idealStride = min(cardWidth * 0.44, phoneLandscape ? 22 : (compact ? 28 : 38))
        if rows <= 1 {
            verticalStep = 0
        } else {
            let availableSteps = max(0, maxHeight - cardHeight - 8)
            let fittingStride = floor(availableSteps / CGFloat(rows - 1))
            let minFloor: CGFloat = phoneLandscape ? 11 : (compact ? 12.5 : 16)
            verticalStep = min(idealStride, max(minFloor, fittingStride))
        }
        naturalHeight = cardHeight + CGFloat(max(0, rows - 1)) * verticalStep + 6
    }
}

private struct BridgeBrandDummyColumnsView: View {
    let columns: [BridgeDummyColumn]
    let prefs: PersonalPrefs
    let compact: Bool
    let phoneLandscape: Bool
    let maxWidth: CGFloat
    let maxHeight: CGFloat
    let playableIDs: Set<UInt32>
    let isDummyTurnActive: Bool
    let isPlayPhase: Bool
    let selectedID: UInt32?
    let onSelectCard: (WireCard) -> Void
    let onCommitCard: (WireCard) -> Void
    let onInertTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var swipingCardID: UInt32? = nil

    private var maxCardsInColumn: Int {
        max(1, columns.map(\.cards.count).max() ?? 1)
    }

    var body: some View {
        let m = BridgeDummyMetrics(
            columnCount: columns.count,
            maxCards: maxCardsInColumn,
            maxWidth: maxWidth,
            maxHeight: maxHeight,
            compact: compact,
            phoneLandscape: phoneLandscape
        )
        let cornerR = max(5, m.cardWidth * 0.088)

        let grid = HStack(alignment: .top, spacing: m.columnSpacing) {
            ForEach(columns) { col in
                let colHeight = m.cardHeight + CGFloat(max(0, col.cards.count - 1)) * m.verticalStep
                ZStack(alignment: .topLeading) {
                    ForEach(Array(col.cards.enumerated()), id: \.element.id) { idx, card in
                        let playable = isDummyTurnActive && playableIDs.contains(card.id)
                        let selected = playable && selectedID == card.id && swipingCardID == nil
                        let isCovered = idx < col.cards.count - 1
                        let shade: Double = {
                            guard isPlayPhase else { return 0 }
                            if playable { return 0 }
                            return isDummyTurnActive ? 0.16 : 0.06
                        }()

                        BridgeBrandDummyCard(
                            card: card,
                            prefs: prefs,
                            cardWidth: m.cardWidth,
                            cornerRadius: cornerR,
                            isPlayable: playable,
                            isSelected: selected,
                            shadeOpacity: shade,
                            isCovered: isCovered,
                            verticalStep: m.verticalStep,
                            chosenShift: m.chosenShift,
                            onDraggingChanged: { dragging in
                                if dragging { swipingCardID = card.id }
                                else if swipingCardID == card.id { swipingCardID = nil }
                            },
                            onSelect: { onSelectCard(card) },
                            onCommit: { onCommitCard(card) },
                            onInertTap: onInertTap
                        )
                        .offset(
                            x: selected ? m.chosenShift : 0,
                            y: CGFloat(idx) * m.verticalStep
                        )
                        .zIndex(swipingCardID == card.id ? 60 : Double(idx))
                    }
                }
                .frame(width: m.cardWidth, height: colHeight, alignment: .topLeading)
            }
        }
        .padding(.trailing, m.chosenShift)
        .padding(.vertical, 3)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: selectedID)

        if m.naturalHeight > maxHeight + 4 {
            ScrollView(.vertical, showsIndicators: false) {
                grid
            }
            .frame(maxHeight: maxHeight)
        } else {
            grid
        }
    }
}

private struct BridgeBrandDummyCard: View {
    let card: WireCard
    let prefs: PersonalPrefs
    let cardWidth: CGFloat
    let cornerRadius: CGFloat
    let isPlayable: Bool
    let isSelected: Bool
    let shadeOpacity: Double
    let isCovered: Bool
    let verticalStep: CGFloat
    let chosenShift: CGFloat
    let onDraggingChanged: (Bool) -> Void
    let onSelect: () -> Void
    let onCommit: () -> Void
    let onInertTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var isGestureActive = false
    @State private var dragOffset: CGSize = .zero
    @State private var isSwiping = false
    @State private var suppressNextTap = false

    private var cardHeight: CGFloat { cardWidth * 1.404 }

    private func isVerticalSwipe(_ t: CGSize) -> Bool {
        abs(t.height) > abs(t.width) * 1.1 && abs(t.height) > 14
    }

    private func commitsSwipe(_ t: CGSize) -> Bool {
        abs(t.height) > max(32, abs(t.width) * 1.1)
    }

    private func resetDrag() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.82)) {
            dragOffset = .zero
        }
        if isSwiping {
            isSwiping = false
            onDraggingChanged(false)
        }
    }

    var body: some View {
        let marked = isSelected || (isPlayable && isSwiping && abs(dragOffset.height) > 32)
        let face = BridgeBrandCardSurface(
            card: card,
            prefs: prefs,
            cardWidth: cardWidth,
            cornerRadius: cornerRadius,
            isPlayable: isPlayable,
            isSelected: marked,
            shadeOpacity: shadeOpacity,
            isCascadeCovered: isCovered,
            cascadeStride: verticalStep
        )

        Group {
            if isPlayable {
                Button {
                    if suppressNextTap {
                        suppressNextTap = false
                        return
                    }
                    if isSelected { onCommit() } else { onSelect() }
                } label: {
                    face
                        // Keep leading hit strip covered when shifted right (matches `#cards .dummy.selected:before { inset: 0 0 0 -14% }`).
                        .contentShape(
                            BridgeShiftedHitRect(extraLeading: isSelected ? chosenShift : 0, extraBottom: 0)
                        )
                }
                .buttonStyle(DirectTableButtonStyle())
                .accessibilityLabel((isSelected ? "Play from dummy, " : "Select from dummy, ") + card.accessibleName)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .simultaneousGesture(
                    DragGesture(minimumDistance: 12, coordinateSpace: .global)
                        .updating($isGestureActive) { _, active, _ in active = true }
                        .onChanged { value in
                            let t = value.translation
                            if isVerticalSwipe(t) {
                                if !isSwiping {
                                    isSwiping = true
                                    suppressNextTap = true
                                    onDraggingChanged(true)
                                }
                                dragOffset = CGSize(width: t.width * 0.25, height: t.height)
                            } else if isSwiping {
                                if abs(t.height) > 6 && abs(t.height) > abs(t.width) * 0.85 {
                                    dragOffset = CGSize(width: t.width * 0.25, height: t.height)
                                } else {
                                    resetDrag()
                                }
                            }
                        }
                        .onEnded { value in
                            let committed = isSwiping && commitsSwipe(value.translation)
                            isSwiping = false
                            onDraggingChanged(false)
                            if committed {
                                dragOffset = .zero
                                onCommit()
                            } else {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.82)) {
                                    dragOffset = .zero
                                }
                            }
                            DispatchQueue.main.async {
                                suppressNextTap = false
                            }
                        }
                )
                .onChange(of: isGestureActive) { _, active in
                    if !active && (isSwiping || dragOffset != .zero) {
                        resetDrag()
                        DispatchQueue.main.async {
                            suppressNextTap = false
                        }
                    }
                }
                .offset(dragOffset)
                .frame(width: cardWidth, height: cardHeight, alignment: .top)
            } else {
                face
                    .contentShape(Rectangle())
                    .onTapGesture { onInertTap() }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Dummy " + card.accessibleName)
                    .frame(width: cardWidth, height: cardHeight, alignment: .top)
            }
        }
        .onChange(of: isPlayable) { _, playable in
            if !playable && (isSwiping || dragOffset != .zero || suppressNextTap) {
                isSwiping = false
                dragOffset = .zero
                suppressNextTap = false
                onDraggingChanged(false)
            }
        }
    }
}

// MARK: - Brand Single-Row Arched Own 13-Card Hand Fan

private struct BridgeOwnHandMetrics {
    struct Placement {
        let x: CGFloat
        let y: CGFloat
        let degrees: Double
    }

    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let selectedLift: CGFloat
    let legalLift: CGFloat
    let totalWidth: CGFloat
    let totalHeight: CGFloat
    let placements: [Placement]

    init(
        cards: [OrderedHandCard],
        availableWidth: CGFloat,
        maxHeight: CGFloat,
        compact: Bool,
        phoneLandscape: Bool,
        leftHanded: Bool
    ) {
        let count = cards.count
        guard count > 0 else {
            cardWidth = 54
            cardHeight = 76
            selectedLift = 12
            legalLift = 4
            totalWidth = availableWidth
            totalHeight = 0
            placements = []
            return
        }

        let sidePad: CGFloat = compact ? 5 : 14
        let budget = max(60, availableWidth - sidePad * 2)
        let maxCardW: CGFloat = phoneLandscape ? 58 : (compact ? 76 : 106)
        let minCardW: CGFloat = phoneLandscape ? 42 : (compact ? 48 : 66)

        // Ensure height fits selectedLift (0.215 * W) + cardH (1.404 * W) + arcDrop (0.09 * W) + 8 <= maxHeight
        let heightLimitedW = floor(max(minCardW, (maxHeight - 8) / 1.72))

        let boundaries = cards.dropFirst().filter { $0.gapBefore != .none }.count
        let baseSuitGap: CGFloat = phoneLandscape ? 3 : (compact ? 4 : 8)
        let minCornerRatio: CGFloat = 0.38
        let widthLimitedW: CGFloat = count <= 1
            ? maxCardW
            : floor((budget - CGFloat(boundaries) * baseSuitGap) / (1.0 + CGFloat(count - 1) * minCornerRatio))

        cardWidth = max(minCardW, min(maxCardW, heightLimitedW, widthLimitedW))
        cardHeight = cardWidth * 1.404
        selectedLift = round(cardWidth * 0.215)
        legalLift = round(cardWidth * 0.072)

        let arcDrop: CGFloat = count <= 3 ? 2 : round(cardWidth * (phoneLandscape ? 0.05 : (compact ? 0.07 : 0.10)))
        let maxTilt: Double = count <= 3 ? 2.0 : (phoneLandscape ? 3.5 : (compact ? 5.0 : 8.0))

        let intervals = CGFloat(max(1, count - 1))
        let rawRoom = max(0, budget - cardWidth)
        let idealStep = count <= 4 ? cardWidth * 0.86 : cardWidth * (compact ? 0.48 : 0.54)
        let suitGap: CGFloat = count <= 1
            ? 0
            : min(baseSuitGap, max(0, (rawRoom - intervals * cardWidth * 0.34) / CGFloat(max(1, boundaries))))
        let step: CGFloat = count <= 1
            ? 0
            : min(idealStep, max(cardWidth * 0.31, (rawRoom - suitGap * CGFloat(boundaries)) / intervals))

        var xOffsets: [CGFloat] = []
        xOffsets.reserveCapacity(count)
        var cursor: CGFloat = 0
        for idx in 0..<count {
            if idx > 0 {
                cursor += step + (cards[idx].gapBefore != .none ? suitGap : 0)
            }
            xOffsets.append(cursor)
        }
        let span = xOffsets.last ?? 0
        let centerX = availableWidth / 2
        let baseCenterY = selectedLift + cardHeight / 2 + 2

        var out: [Placement] = []
        out.reserveCapacity(count)
        for idx in 0..<count {
            let rel = xOffsets[idx] - span / 2
            let q: Double = span > 0 ? Double((xOffsets[idx] / span) * 2 - 1) : 0
            let x = centerX + (leftHanded ? -rel : rel)
            let y = baseCenterY + CGFloat(q * q) * arcDrop
            let deg = (leftHanded ? -q : q) * maxTilt
            out.append(Placement(x: x, y: y, degrees: deg))
        }

        totalWidth = availableWidth
        totalHeight = selectedLift + cardHeight + arcDrop + 6
        placements = out
    }
}

private struct BridgeBrandOwnHandFan: View {
    let cards: [OrderedHandCard]
    let prefs: PersonalPrefs
    let availableWidth: CGFloat
    let maxHeight: CGFloat
    let compact: Bool
    let phoneLandscape: Bool
    let playableIDs: Set<UInt32>
    let selectedID: UInt32?
    let isPlayPhase: Bool
    let isOwnTurnActive: Bool
    let onSelectCard: (WireCard) -> Void
    let onCommitCard: (WireCard) -> Void
    let onInertTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var swipingCardID: UInt32? = nil

    private var isLeftHanded: Bool { prefs.handedness == .left }

    var body: some View {
        let m = BridgeOwnHandMetrics(
            cards: cards,
            availableWidth: max(120, availableWidth),
            maxHeight: max(70, maxHeight),
            compact: compact,
            phoneLandscape: phoneLandscape,
            leftHanded: isLeftHanded
        )
        let cornerR = max(5.5, m.cardWidth * 0.092)

        ZStack(alignment: .topLeading) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { idx, item in
                let place = m.placements[idx]
                let playable = isOwnTurnActive && playableIDs.contains(item.card.id)
                let selected = playable && selectedID == item.card.id && swipingCardID == nil
                let lift: CGFloat = selected ? m.selectedLift : (playable ? m.legalLift : 0)
                let shade: Double = {
                    guard isPlayPhase else { return 0 }
                    if playable { return 0 }
                    return isOwnTurnActive ? 0.16 : 0.07
                }()

                BridgeBrandOwnCard(
                    card: item.card,
                    prefs: prefs,
                    cardWidth: m.cardWidth,
                    cornerRadius: cornerR,
                    isPlayable: playable,
                    isSelected: selected,
                    shadeOpacity: shade,
                    isLeftHanded: isLeftHanded,
                    onDraggingChanged: { dragging in
                        if dragging { swipingCardID = item.card.id }
                        else if swipingCardID == item.card.id { swipingCardID = nil }
                    },
                    onSelect: { onSelectCard(item.card) },
                    onCommit: { onCommitCard(item.card) },
                    onInertTap: onInertTap
                )
                .rotationEffect(.degrees(place.degrees), anchor: .bottom)
                .position(x: place.x, y: place.y - lift)
                .zIndex(
                    swipingCardID == item.card.id
                        ? Double(cards.count + 20)
                        : Double(idx)
                )
            }
        }
        .frame(width: m.totalWidth, height: m.totalHeight)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: selectedID)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: playableIDs)
    }
}

private struct BridgeBrandOwnCard: View {
    let card: WireCard
    let prefs: PersonalPrefs
    let cardWidth: CGFloat
    let cornerRadius: CGFloat
    let isPlayable: Bool
    let isSelected: Bool
    let shadeOpacity: Double
    let isLeftHanded: Bool
    let onDraggingChanged: (Bool) -> Void
    let onSelect: () -> Void
    let onCommit: () -> Void
    let onInertTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var isGestureActive = false
    @State private var dragOffset: CGFloat = 0
    @State private var isDraggingUp = false
    @State private var suppressNextTap = false

    private var cardHeight: CGFloat { cardWidth * 1.404 }

    private func isUpwardDominant(_ t: CGSize) -> Bool {
        -t.height > abs(t.width) * 1.12 && t.height < -14
    }

    private func commitsSwipe(_ t: CGSize) -> Bool {
        -t.height > max(34, abs(t.width) * 1.12)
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

    var body: some View {
        let marked = isSelected || (isPlayable && isDraggingUp && -dragOffset > 30)
        let face = BridgeBrandCardSurface(
            card: card,
            prefs: prefs,
            cardWidth: cardWidth,
            cornerRadius: cornerRadius,
            isPlayable: isPlayable,
            isSelected: marked,
            shadeOpacity: shadeOpacity,
            mirrorIndexRight: isLeftHanded,
            directionalShadowX: isLeftHanded ? 4.5 : -4.5
        )

        Group {
            if isPlayable {
                Button {
                    if suppressNextTap {
                        suppressNextTap = false
                        return
                    }
                    if isSelected { onCommit() } else { onSelect() }
                } label: {
                    face
                        .contentShape(
                            BridgeShiftedHitRect(extraLeading: 0, extraBottom: isSelected ? cardHeight * 0.14 : 0)
                        )
                }
                .buttonStyle(DirectTableButtonStyle())
                .accessibilityLabel((isSelected ? "Play " : "Select ") + card.accessibleName)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .simultaneousGesture(
                    DragGesture(minimumDistance: 12, coordinateSpace: .global)
                        .updating($isGestureActive) { _, active, _ in active = true }
                        .onChanged { value in
                            let t = value.translation
                            if isUpwardDominant(t) {
                                if !isDraggingUp {
                                    isDraggingUp = true
                                    suppressNextTap = true
                                    onDraggingChanged(true)
                                }
                                dragOffset = min(0, t.height + 10)
                            } else if isDraggingUp {
                                if t.height < -10 && -t.height > abs(t.width) * 0.9 {
                                    dragOffset = min(0, t.height + 10)
                                } else {
                                    resetDrag()
                                }
                            }
                        }
                        .onEnded { value in
                            let committed = isDraggingUp && commitsSwipe(value.translation)
                            isDraggingUp = false
                            onDraggingChanged(false)
                            if committed {
                                dragOffset = 0
                                onCommit()
                            } else {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.82)) {
                                    dragOffset = 0
                                }
                            }
                            DispatchQueue.main.async {
                                suppressNextTap = false
                            }
                        }
                )
                .onChange(of: isGestureActive) { _, active in
                    if !active && (isDraggingUp || dragOffset != 0) {
                        resetDrag()
                        DispatchQueue.main.async {
                            suppressNextTap = false
                        }
                    }
                }
                .offset(y: min(0, dragOffset))
                .frame(width: cardWidth, height: cardHeight)
            } else {
                face
                    .contentShape(Rectangle())
                    .onTapGesture { onInertTap() }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(card.accessibleName)
                    .frame(width: cardWidth, height: cardHeight)
            }
        }
        .onChange(of: isPlayable) { _, playable in
            if !playable && (isDraggingUp || dragOffset != 0 || suppressNextTap) {
                isDraggingUp = false
                dragOffset = 0
                suppressNextTap = false
                onDraggingChanged(false)
            }
        }
    }
}
