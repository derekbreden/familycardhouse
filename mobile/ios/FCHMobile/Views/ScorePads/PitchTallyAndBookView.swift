import SwiftUI
import FCHMobileCore

// MARK: - Pitch Hand Tally & Laid-Hands Count

struct PitchCount {
    let ordered: [PitchPointAwardWire]

    init(_ awards: [PitchPointAwardWire], members: [String]) {
        var seen = Set<UInt32>()
        ordered = awards.filter { award in
            guard let owner = award.wonBy, members.contains(owner), let id = award.card?.id else { return false }
            return seen.insert(id).inserted
        }.sorted { $0.points > $1.points }
    }

    func total(through count: Int) -> Int {
        ordered.prefix(count).reduce(0) { $0 + $1.points }
    }
}

// MARK: - Parlor Scoring Plan (All Modes: 4p, 5p + Laid Hands, 6p 3v3, 6p 2v2v2; 13pt / 10pt / 4pt)

struct ParlorScoringCardEntry: Identifiable, Equatable {
    let key: String
    let groupIndex: Int
    let isBiddingSide: Bool
    let members: [String]
    let card: WireCard?
    let fallbackLabel: String
    let points: Int
    let isLaidHand: Bool
    let laidSeat: String?
    let trickNumber: Int?
    let category: String

    var id: String { key }
}

struct ParlorLaidHandGroup: Identifiable, Equatable {
    let seat: String
    let displayName: String
    let cards: [ParlorScoringCardEntry]

    var id: String { seat }
}

struct ParlorScoringGroup: Identifiable, Equatable {
    let id: Int
    let isBiddingSide: Bool
    let members: [String]
    let title: String
    let takenCards: [ParlorScoringCardEntry]
    let laidHands: [ParlorLaidHandGroup]
    let totalPoints: Int
    let detailNote: String?

    var allPeelCards: [ParlorScoringCardEntry] { takenCards }
    var allPointCards: [ParlorScoringCardEntry] {
        takenCards + laidHands.flatMap { $0.cards.filter { $0.points > 0 } }
    }
    var allRenderedCards: [ParlorScoringCardEntry] {
        takenCards + laidHands.flatMap(\.cards)
    }
}

struct ParlorScoringPlan: Equatable {
    let groups: [ParlorScoringGroup]
    let deadLabels: [String]
    let peelOrder: [ParlorScoringCardEntry]
    let countOrder: [ParlorScoringCardEntry]

    static func build(
        state: PitchSeatState,
        ledger: PitchHandLedgerWire,
        tricks: [PitchCompletedTrickWire],
        seatID: String,
        tableSeats: TableSeatFormatting
    ) -> ParlorScoringPlan {
        func seatName(_ id: String) -> String {
            id == seatID ? "You" : tableSeats.displayName(id, selfSeatID: seatID)
        }

        func joinNames(_ ids: [String]) -> String {
            let words = ids.map(seatName)
            if words.count < 3 { return words.joined(separator: " & ") }
            return words.dropLast().joined(separator: ", ") + " & " + (words.last ?? "")
        }

        func pips(for members: [String]) -> Int? {
            guard !tricks.isEmpty, ledger.awards.contains(where: { $0.category == "game" }) else { return nil }
            let plays = tricks.filter { members.contains($0.winner) }.flatMap(\.plays)
            let values: [WireRank: Int] = [.ten: 10, .ace: 4, .king: 3, .queen: 2, .jack: 1]
            return plays.reduce(0) { total, play in
                total + (play.card.rank.flatMap { values[$0] } ?? 0)
            }
        }

        let teams = PitchScorePadBuilder.columns(for: state, seatID: seatID, tableSeats: tableSeats)
        let teamArrays = teams.columns.compactMap { teams.teamMembers[$0.id] }
        let bidder = ledger.highBidder
        let partners = state.seats.count == 5
            ? [ledger.partner].compactMap { $0 }
            : (teamArrays.first { $0.contains(bidder) } ?? []).filter { $0 != bidder }
        let bidders = [bidder] + partners
        let others = teamArrays.filter { !$0.contains(where: bidders.contains) }
        let rawGroups: [[String]] = [bidders] + (state.seats.count == 5 ? [others.flatMap { $0 }] : others)

        let categoryRank = ["three", "off_three", "high", "jack", "off_jack", "high_joker", "low_joker", "ten", "low", "game"]
        func sortOrder(_ award: PitchPointAwardWire) -> (Int, Int) {
            let idx = categoryRank.firstIndex(of: award.category) ?? 99
            return (-award.points, idx)
        }

        var builtGroups: [ParlorScoringGroup] = []
        for (groupIdx, members) in rawGroups.enumerated() {
            let isBid = groupIdx == 0
            let memberAwards = ledger.awards
                .filter { $0.wonBy.map(members.contains) == true }
                .sorted { sortOrder($0) < sortOrder($1) }

            let groupLaidHands = state.laidHands.filter { members.contains($0.seat) }
            let laidCardIDs = Set(groupLaidHands.flatMap(\.cards).map(\.id))

            // Deduplicate awards sharing one physical card (e.g. classic 4-point High + Jack)
            var seenCardIDs = Set<UInt32>()
            var takenEntries: [ParlorScoringCardEntry] = []
            var pointsByCardID: [UInt32: (points: Int, category: String)] = [:]

            for award in memberAwards {
                if let cid = award.card?.id {
                    let prev = pointsByCardID[cid]
                    pointsByCardID[cid] = ((prev?.points ?? 0) + award.points, prev?.category ?? award.category)
                }
            }

            for award in memberAwards {
                if let card = award.card {
                    guard seenCardIDs.insert(card.id).inserted else { continue }
                    guard !laidCardIDs.contains(card.id) else { continue }
                    let combinedPts = pointsByCardID[card.id]?.points ?? award.points
                    let trickNum = tricks.first(where: { $0.plays.contains(where: { $0.card.id == card.id }) })?.number
                    takenEntries.append(ParlorScoringCardEntry(
                        key: "g\(groupIdx)-c\(card.id)",
                        groupIndex: groupIdx,
                        isBiddingSide: isBid,
                        members: members,
                        card: card,
                        fallbackLabel: award.label,
                        points: combinedPts,
                        isLaidHand: false,
                        laidSeat: nil,
                        trickNumber: trickNum,
                        category: award.category
                    ))
                } else {
                    takenEntries.append(ParlorScoringCardEntry(
                        key: "g\(groupIdx)-cat-\(award.category)",
                        groupIndex: groupIdx,
                        isBiddingSide: isBid,
                        members: members,
                        card: nil,
                        fallbackLabel: award.label,
                        points: award.points,
                        isLaidHand: false,
                        laidSeat: nil,
                        trickNumber: nil,
                        category: award.category
                    ))
                }
            }

            // Re-sort taken entries strictly by combined point value desc (3-pt first!)
            takenEntries.sort { lhs, rhs in
                if lhs.points != rhs.points { return lhs.points > rhs.points }
                let li = categoryRank.firstIndex(of: lhs.category) ?? 99
                let ri = categoryRank.firstIndex(of: rhs.category) ?? 99
                return li < ri
            }

            let laidGroups: [ParlorLaidHandGroup] = groupLaidHands.map { hand in
                let entries = hand.cards.map { card in
                    let info = pointsByCardID[card.id]
                    return ParlorScoringCardEntry(
                        key: "g\(groupIdx)-laid-\(hand.seat)-c\(card.id)",
                        groupIndex: groupIdx,
                        isBiddingSide: isBid,
                        members: members,
                        card: card,
                        fallbackLabel: "",
                        points: info?.points ?? 0,
                        isLaidHand: true,
                        laidSeat: hand.seat,
                        trickNumber: nil,
                        category: info?.category ?? "laid"
                    )
                }
                return ParlorLaidHandGroup(seat: hand.seat, displayName: seatName(hand.seat), cards: entries)
            }

            let totalPts = memberAwards.reduce(0) { $0 + $1.points }
            let lowOwner = memberAwards.first { $0.category == "low" }?.wonBy
            let lowText = lowOwner.map { seatName($0) + (state.rules.lowToCaptor ? " took the two" : " kept the two") }
            let pipText = pips(for: members).map { "\($0) " + ($0 == 1 ? "pip" : "pips") }
            let note = [lowText, pipText].compactMap { $0 }.joined(separator: " · ")

            builtGroups.append(ParlorScoringGroup(
                id: groupIdx,
                isBiddingSide: isBid,
                members: members,
                title: joinNames(members),
                takenCards: takenEntries,
                laidHands: laidGroups,
                totalPoints: totalPts,
                detailNote: note.isEmpty ? nil : note
            ))
        }

        let dead = ledger.awards.filter { $0.wonBy == nil }.map { "\($0.label) (\($0.points))" }
        let peel = builtGroups.flatMap(\.allPeelCards)

        // Made: count bidding side first, then defenders.
        // Set: count defenders first (bidding side stays uncounted and mutes in warning amber -> Set).
        let countSeq: [ParlorScoringCardEntry] = {
            if ledger.bidMade {
                return builtGroups.flatMap { group in
                    group.allPointCards.sorted { $0.points > $1.points }
                }
            } else {
                return builtGroups.filter { !$0.isBiddingSide }.flatMap { group in
                    group.allPointCards.sorted { $0.points > $1.points }
                }
            }
        }()

        return ParlorScoringPlan(
            groups: builtGroups,
            deadLabels: dead,
            peelOrder: peel,
            countOrder: countSeq
        )
    }
}

// MARK: - Real House Deck Point Cards Mat (Replaces Flat Chips Across All Modes)

struct PitchHandTallySlipView: View {
    @Environment(\.tableSeats) private var tableSeats
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var review: Selection?
    @State private var handsDown = false

    let state: PitchSeatState
    let ledger: PitchHandLedgerWire
    let tricks: [PitchCompletedTrickWire]
    let seatID: String
    let prefs: PersonalPrefs
    let compact: Bool
    let tight: Bool
    let countWidth: CGFloat
    let arrival: ((String, WireCard) -> (CGPoint, CGFloat))?
    var onReviewPresentedChanged: ((Bool) -> Void)? = nil

    // Optional Parlor Medallion Stage 4 orchestration hooks
    var embedInParlorMat: Bool = false
    var planOverride: ParlorScoringPlan? = nil
    var landedCardKeys: Set<String>? = nil
    var countingCardKey: String? = nil
    var countedCardKeys: Set<String> = []
    var muteBiddersForSet: Bool = false
    var runningGroupTotals: [Int: Int]? = nil
    var showGroupChrome: Bool = true

    private struct Selection: Identifiable {
        let trick: PitchCompletedTrickWire
        let card: WireCard
        var id: UInt32 { card.id }
    }

    private var plan: ParlorScoringPlan {
        planOverride ?? ParlorScoringPlan.build(
            state: state,
            ledger: ledger,
            tricks: tricks,
            seatID: seatID,
            tableSeats: tableSeats
        )
    }

    private func name(_ id: String) -> String {
        id == seatID ? "You" : tableSeats.displayName(id, selfSeatID: seatID)
    }

    private var cardWidth: CGFloat {
        if tight { return 44 }
        if compact { return 48 }
        return 54
    }

    private var sideBySide: Bool {
        guard plan.groups.count == 2 else { return false }
        let hasLaid = plan.groups.contains { !$0.laidHands.isEmpty }
        guard !hasLaid else { return false }
        let totalCards = plan.groups.reduce(0) { $0 + $1.takenCards.count }
        let needed = CGFloat(max(1, totalCards)) * (cardWidth + 5) + 44
        return countWidth >= max(336, needed)
    }

    var body: some View {
        let scoringPlan = plan
        VStack(alignment: sideBySide ? .center : .leading, spacing: tight ? 8 : 12) {
            if !embedInParlorMat {
                standaloneHeader
            }

            if sideBySide, scoringPlan.groups.count == 2 {
                HStack(alignment: .bottom, spacing: compact ? 12 : 16) {
                    teamGroupView(scoringPlan.groups[0], availableWidth: (countWidth - 28) / 2, centered: true)
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [.clear, ParlorMedallionPalette.antiqueBorder.opacity(0.32), .clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 1, height: cardWidth * 1.4 + 14)
                        .padding(.bottom, 22)
                        .opacity(showGroupChrome ? 1 : 0)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.36), value: showGroupChrome)
                    teamGroupView(scoringPlan.groups[1], availableWidth: (countWidth - 28) / 2, centered: true)
                }
                .frame(maxWidth: .infinity)
            } else {
                VStack(alignment: .center, spacing: tight ? 10 : 14) {
                    ForEach(Array(scoringPlan.groups.enumerated()), id: \.element.id) { idx, group in
                        if idx > 0 {
                            Rectangle()
                                .fill(
                                    LinearGradient(
                                        colors: [.clear, ParlorMedallionPalette.antiqueBorder.opacity(0.28), .clear],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(height: 1)
                                .padding(.horizontal, 12)
                                .opacity(showGroupChrome ? 1 : 0)
                                .animation(reduceMotion ? nil : .easeInOut(duration: 0.34), value: showGroupChrome)
                        }
                        teamGroupView(group, availableWidth: countWidth, centered: true)
                    }
                }
                .frame(maxWidth: .infinity)
            }

            if !scoringPlan.deadLabels.isEmpty {
                Text("Unclaimed · " + scoringPlan.deadLabels.joined(separator: ", "))
                    .font(.system(size: compact ? 12 : 13.5, weight: .medium))
                    .foregroundStyle(HousePalette.textSecondary.opacity(0.86))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .opacity(showGroupChrome ? 1 : 0)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.32), value: showGroupChrome)
            }
        }
        .foregroundStyle(HousePalette.textPrimary)
        .onAppear {
            if arrival != nil && !reduceMotion {
                withAnimation(ParlorMotion.cardToss(duration: 0.65, reduceMotion: false)) {
                    handsDown = true
                }
            } else {
                handsDown = true
            }
        }
        .sheet(item: $review) { selected in
            PitchTrickBookView(
                handNumber: state.handNumber,
                tricks: tricks.isEmpty ? [selected.trick] : tricks,
                initialTrickNumber: selected.trick.number,
                selectedCardID: selected.card.id,
                seatID: seatID,
                prefs: prefs,
                equalJokers: state.rules.firstJokerHigh,
                ledger: ledger,
                name: name
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .onChange(of: review != nil) { _, isOpen in
            onReviewPresentedChanged?(isOpen)
        }
        .onDisappear {
            onReviewPresentedChanged?(false)
        }
    }

    private var standaloneHeader: some View {
        let bidder = ledger.highBidder
        let contract = ledger.bidMoon ? "Moon" : String(ledger.bidAmount)
        let delta = ledger.scoreDeltas[bidder] ?? 0
        return HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text("\(name(bidder)) bid \(contract)")
            Text(ledger.trump.textPresentationSymbol)
                .foregroundStyle(ledger.trump.feltTint(highContrast: prefs.highContrast))
                .accessibilityLabel("Trump \(ledger.trump.rawValue)")
            Spacer(minLength: 5)
            Text((ledger.bidMade ? "Made " : "Set ") + PitchScorePadBuilder.signed(delta))
                .foregroundStyle(ledger.bidMade ? Color(red: 1, green: 0.87, blue: 0.59) : Color(red: 1, green: 0.67, blue: 0.66))
                .fixedSize()
        }
        .font(.system(size: compact ? 19 : 24, weight: .bold, design: .serif))
        .accessibilityElement(children: .combine)
    }

    private func teamGroupView(_ group: ParlorScoringGroup, availableWidth: CGFloat, centered: Bool) -> some View {
        let displayedPoints: Int = {
            if let running = runningGroupTotals?[group.id] {
                return running
            }
            return group.totalPoints
        }()
        let ptsSuffix: String = {
            if muteBiddersForSet && group.isBiddingSide {
                return "Only \(group.totalPoints) " + (group.totalPoints == 1 ? "pt" : "pts")
            }
            return "\(displayedPoints) " + (displayedPoints == 1 ? "pt" : "pts")
        }()

        let hasTaken = !group.takenCards.isEmpty
        let hasLaid = !group.laidHands.isEmpty

        return VStack(alignment: centered ? .center : .leading, spacing: tight ? 10 : 14) {
            if hasTaken || hasLaid {
                let pilesWidth = max(cardWidth, availableWidth)
                if hasLaid {
                    VStack(alignment: .center, spacing: 10) {
                        if hasTaken {
                            cardsRow(group.takenCards, maxWidth: pilesWidth, showPipTags: true)
                        }
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(group.laidHands) { laid in
                                VStack(spacing: 4) {
                                    cardsRow(laid.cards, maxWidth: max(cardWidth, (pilesWidth - 12) / CGFloat(max(1, group.laidHands.count))), showPipTags: true)
                                    Text(laid.displayName)
                                        .font(.system(size: compact ? 11 : 12, weight: .semibold))
                                        .foregroundStyle(HousePalette.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                } else {
                    cardsRow(group.takenCards, maxWidth: pilesWidth, showPipTags: true)
                }
            } else {
                Text("No points")
                    .font(.system(size: compact ? 12 : 13, weight: .medium, design: .serif).italic())
                    .foregroundStyle(HousePalette.textMuted)
                    .frame(height: cardWidth * 1.4 * 0.55)
            }

            VStack(spacing: 2) {
                Text("\(group.title) · \(ptsSuffix)")
                    .font(.system(size: compact ? 11.5 : 12.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color(red: 244 / 255, green: 238 / 255, blue: 224 / 255).opacity(0.88))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.82)
                if let detail = group.detailNote, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: compact ? 10.5 : 11.5, weight: .medium))
                        .foregroundStyle(HousePalette.textSecondary.opacity(0.80))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }
            }
            .opacity(showGroupChrome ? 1 : 0)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.36), value: showGroupChrome)
        }
        .accessibilityElement(children: .contain)
    }

    private func cardsRow(_ entries: [ParlorScoringCardEntry], maxWidth: CGFloat, showPipTags: Bool) -> some View {
        let n = entries.count
        let naturalGap: CGFloat = 5
        let naturalW = CGFloat(n) * cardWidth + CGFloat(max(0, n - 1)) * naturalGap
        let singleRowStep: CGFloat = {
            if n <= 1 || naturalW <= maxWidth { return cardWidth + naturalGap }
            return (maxWidth - cardWidth) / CGFloat(n - 1)
        }()
        let shouldWrap = n > 2 && singleRowStep < cardWidth * 0.64
        let split = shouldWrap ? (n + 1) / 2 : n
        let firstRow = Array(entries.prefix(split))
        let secondRow = shouldWrap ? Array(entries.dropFirst(split)) : []

        return VStack(spacing: 4) {
            singleCardsRow(firstRow, maxWidth: maxWidth, showPipTags: showPipTags)
            if !secondRow.isEmpty {
                singleCardsRow(secondRow, maxWidth: maxWidth, showPipTags: showPipTags)
            }
        }
        .padding(.top, 11)
        .padding(.bottom, 2)
    }

    private func singleCardsRow(_ entries: [ParlorScoringCardEntry], maxWidth: CGFloat, showPipTags: Bool) -> some View {
        let n = entries.count
        let naturalGap: CGFloat = 5
        let naturalW = CGFloat(n) * cardWidth + CGFloat(max(0, n - 1)) * naturalGap
        let step: CGFloat = {
            if n <= 1 || naturalW <= maxWidth { return cardWidth + naturalGap }
            return max(cardWidth * 0.44, (maxWidth - cardWidth) / CGFloat(n - 1))
        }()
        let overlapSpacing = step - cardWidth

        return HStack(spacing: overlapSpacing) {
            ForEach(entries) { entry in
                pointCardSlot(entry, showPipTag: showPipTags && entry.points > 0)
            }
        }
    }

    @ViewBuilder
    private func pointCardSlot(_ entry: ParlorScoringCardEntry, showPipTag: Bool) -> some View {
        let isLanded = landedCardKeys == nil || (landedCardKeys?.contains(entry.key) == true)
        let isCounting = countingCardKey == entry.key
        let isMuted = muteBiddersForSet && entry.isBiddingSide
        let isDimWaiting = countingCardKey != nil && !isCounting && !countedCardKeys.contains(entry.key) && entry.points > 0
        let cardH = cardWidth * 1.4
        let radius = cardWidth * 0.08
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        let pipText: String = {
            if entry.isBiddingSide && !ledger.bidMade {
                return "\(entry.points)"
            }
            return "+\(entry.points)"
        }()

        let faceView = Group {
            if let card = entry.card {
                PitchPaper(
                    card: card,
                    prefs: prefs,
                    equalJokers: state.rules.firstJokerHigh,
                    width: cardWidth,
                    onTable: true
                )
            } else {
                ParlorGamePointCardView(label: entry.fallbackLabel, width: cardWidth)
            }
        }
        .overlay {
            shape.fill(Color.black.opacity(isDimWaiting && !isMuted ? 0.20 : 0.0))
                .allowsHitTesting(false)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.26), value: isDimWaiting)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.36), value: isMuted)
        }
        .overlay {
            if isCounting {
                shape.strokeBorder(ParlorMedallionPalette.pulseGold, lineWidth: 2.5)
                    .allowsHitTesting(false)
            } else if entry.trickNumber != nil {
                shape.strokeBorder(CardHandTone.feltMint.opacity(0.45), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .shadow(
            color: isCounting ? ParlorMedallionPalette.pulseGold.opacity(0.42) : .clear,
            radius: isCounting ? 10 : 0,
            y: isCounting ? 4 : 0
        )

        let slotWithTag = ZStack(alignment: .bottom) {
            faceView
                .frame(width: cardWidth, height: cardH)
                .background {
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: ParlorPointCardFrameKey.self,
                            value: [entry.key: geo.frame(in: .named("pitchTable"))]
                        )
                    }
                }
            if showPipTag {
                Text(pipText)
                    .font(.system(size: compact ? 9.5 : 10.5, weight: .heavy).monospacedDigit())
                    .foregroundStyle(
                        isCounting ? Color(red: 25 / 255, green: 18 / 255, blue: 6 / 255)
                            : isMuted ? Color(red: 1, green: 213 / 255, blue: 208 / 255)
                            : Color(red: 246 / 255, green: 238 / 255, blue: 220 / 255)
                    )
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        isCounting ? ParlorMedallionPalette.pulseGold
                            : isMuted ? Color(red: 112 / 255, green: 34 / 255, blue: 32 / 255).opacity(0.90)
                            : Color(red: 13 / 255, green: 43 / 255, blue: 32 / 255),
                        in: Capsule(style: .circular)
                    )
                    .overlay(
                        Capsule(style: .circular).strokeBorder(
                            isCounting ? Color(red: 1, green: 242 / 255, blue: 196 / 255)
                                : isMuted ? Color(red: 1, green: 175 / 255, blue: 168 / 255).opacity(0.35)
                                : Color(red: 1, green: 240 / 255, blue: 200 / 255).opacity(0.36),
                            lineWidth: 1
                        )
                    )
                    .shadow(color: .black.opacity(0.34), radius: 3, y: 1.5)
                    .scaleEffect(isCounting && !reduceMotion ? 1.14 : 1.0)
                    .offset(y: 9)
                    .animation(ParlorMotion.weightedVerdict(duration: 0.28, reduceMotion: reduceMotion), value: isCounting)
            }
        }
        .padding(.bottom, showPipTag ? 10 : 0)
        .scaleEffect(isCounting && !reduceMotion ? 1.08 : 1.0)
        .offset(y: isCounting ? -10 : 0)
        .animation(ParlorMotion.cardToss(duration: 0.34, reduceMotion: reduceMotion), value: isCounting)
        .saturation(isMuted ? 0.58 : 1.0)
        .opacity(isMuted ? 0.50 : 1.0)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.42), value: isMuted)
        .opacity(isLanded ? 1.0 : 0.0)
        .animation(nil, value: isLanded)
        .zIndex(isCounting ? 6 : 1)

        if let card = entry.card,
           let trickNumber = entry.trickNumber,
           let trick = tricks.first(where: { $0.number == trickNumber }) {
            Button {
                HouseHaptics.light()
                review = Selection(trick: trick, card: card)
            } label: {
                slotWithTag
                    .contentShape(Rectangle())
            }
            .buttonStyle(TableCardPressStyle(scale: 0.97, isInteractive: isLanded))
            .disabled(!isLanded)
            .allowsHitTesting(isLanded)
            .accessibilityHidden(!isLanded)
            .accessibilityLabel("\(PitchPaper(card: card, prefs: prefs, equalJokers: state.rules.firstJokerHigh, width: cardWidth).spokenName), \(entry.points) \(entry.points == 1 ? "point" : "points")")
            .accessibilityHint("Review trick \(trick.number)")
        } else {
            slotWithTag
                .allowsHitTesting(false)
                .accessibilityElement(children: .ignore)
                .accessibilityHidden(!isLanded)
                .accessibilityLabel(entry.card.map {
                    PitchPaper(card: $0, prefs: prefs, equalJokers: state.rules.firstJokerHigh, width: cardWidth).spokenName
                } ?? entry.fallbackLabel)
                .accessibilityValue(entry.points > 0 ? "\(entry.points) \(entry.points == 1 ? "point" : "points")" : "")
        }
    }
}

// MARK: - Pitch Multi-Trick Book & Single-Trick Review

/// Tabbed multi-trick book matching Web's `pt-book`, wrapped in `RoomSheet` so Light & Dark
/// contrast and the `"Done"` button stay sharp in every appearance mode.
struct PitchTrickBookView: View {
    let handNumber: Int
    let tricks: [PitchCompletedTrickWire]
    let seatID: String
    let prefs: PersonalPrefs
    let equalJokers: Bool
    var ledger: PitchHandLedgerWire? = nil
    var nextLeaderFallback: String? = nil
    let name: (String) -> String

    @State private var currentNumber: Int
    @State private var highlightedCardID: UInt32?
    @State private var stageWidth: CGFloat = 0

    init(
        handNumber: Int,
        tricks: [PitchCompletedTrickWire],
        initialTrickNumber: Int? = nil,
        selectedCardID: UInt32? = nil,
        seatID: String,
        prefs: PersonalPrefs,
        equalJokers: Bool,
        ledger: PitchHandLedgerWire? = nil,
        nextLeaderFallback: String? = nil,
        name: @escaping (String) -> String
    ) {
        self.handNumber = handNumber
        self.tricks = tricks
        self.seatID = seatID
        self.prefs = prefs
        self.equalJokers = equalJokers
        self.ledger = ledger
        self.nextLeaderFallback = nextLeaderFallback
        self.name = name
        let start = initialTrickNumber ?? tricks.last?.number ?? 1
        _currentNumber = State(initialValue: start)
        _highlightedCardID = State(initialValue: selectedCardID)
    }

    private var activeTrick: PitchCompletedTrickWire? {
        tricks.first(where: { $0.number == currentNumber }) ?? tricks.last
    }

    private func nextLeader(after trick: PitchCompletedTrickWire) -> String? {
        if let following = tricks.first(where: { $0.number == trick.number + 1 })?.plays.first?.seat {
            return following
        }
        return nextLeaderFallback
    }

    private func trickFor(cardID: UInt32) -> PitchCompletedTrickWire? {
        tricks.first(where: { $0.plays.contains(where: { $0.card.id == cardID }) })
    }

    private func pointsText(_ n: Int) -> String {
        "\(n) " + (n == 1 ? "point" : "points")
    }

    var body: some View {
        let subtitle: String? = activeTrick.map { "Trick \($0.number) of \(max(tricks.count, $0.number))" }
        RoomSheet(title: "Hand \(handNumber)", subtitle: subtitle) {
            VStack(alignment: .leading, spacing: 14) {
                if tricks.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(tricks, id: \.number) { trick in
                                let selected = trick.number == activeTrick?.number
                                let pill = Text("Trick \(trick.number)")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(selected ? Room.onAccent : Room.accent)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 44)
                                    .background(
                                        selected ? Room.accent : Room.accent.opacity(0.10),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    )
                                if selected {
                                    pill
                                        .accessibilityElement(children: .ignore)
                                        .accessibilityLabel("Trick \(trick.number), won by \(name(trick.winner))")
                                        .accessibilityAddTraits(.isSelected)
                                } else {
                                    Button {
                                        HouseHaptics.selection()
                                        currentNumber = trick.number
                                        if let hid = highlightedCardID,
                                           !trick.plays.contains(where: { $0.card.id == hid }) {
                                            highlightedCardID = nil
                                        }
                                    } label: {
                                        pill
                                    }
                                    .buttonStyle(RoomChoicePressStyle(isSelected: false, cornerRadius: 10))
                                    .accessibilityLabel("Trick \(trick.number), won by \(name(trick.winner))")
                                }
                            }
                        }
                    }
                    .padding(.top, 14)
                }

                if let trick = activeTrick {
                    VStack(spacing: 14) {
                        Text("\(name(trick.winner)) won trick \(trick.number)")
                            .font(.system(size: 20, weight: .bold, design: .serif))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)

                        GeometryReader { box in
                            PitchScoreReviewPlays(
                                trick: trick,
                                selectedID: highlightedCardID ?? UInt32.max,
                                prefs: prefs,
                                equalJokers: equalJokers,
                                name: name,
                                width: max(120, box.size.width)
                            )
                            .frame(maxWidth: .infinity)
                        }
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                            if abs(width - stageWidth) > 0.5 {
                                stageWidth = width
                            }
                        }
                        .frame(height: trickStageHeight(for: trick))

                        if let next = nextLeader(after: trick), next != trick.winner {
                            let nextName = name(next)
                            Text("\(nextName) \(next == seatID ? "lead next" : "leads next")")
                                .font(.system(size: CGFloat(PlayerName.displayFontSize(for: nextName, preferred: 15)), weight: .semibold))
                                .foregroundStyle(CardHandTone.feltMint)
                        }

                        if let ledger {
                            let trickAwards = ledger.awards.filter { award in
                                if let hid = highlightedCardID, award.card?.id == hid { return true }
                                guard let cid = award.card?.id else { return false }
                                return trick.plays.contains(where: { $0.card.id == cid })
                            }
                            if !trickAwards.isEmpty {
                                VStack(spacing: 4) {
                                    ForEach(trickAwards, id: \.category) { award in
                                        let cardLabel = award.card.map {
                                            $0.joker != nil && equalJokers ? "Joker" : $0.displayShortLabel
                                        } ?? award.label
                                        let label = award.card != nil && award.card?.joker == nil
                                            ? "\(award.label) \(cardLabel)"
                                            : award.label
                                        let winnerName = name(award.wonBy ?? trick.winner)
                                        Text("\(label) · \(pointsText(award.points)) to \(winnerName)")
                                            .font(.system(size: CGFloat(PlayerName.displayFontSize(for: winnerName, preferred: 15)), weight: .semibold))
                                            .foregroundStyle(.white.opacity(0.94))
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity)
                    .background(
                        Color(red: 0.085, green: 0.314, blue: 0.25),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .padding(.top, tricks.count > 1 ? 0 : 14)
                }

                if let ledger, !ledger.awards.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Hand points")
                                .font(.system(.headline, design: .serif, weight: .semibold))
                            Spacer()
                            Text("Bidders \(ledger.biddingTeamPoints) · Defenders \(ledger.defendingTeamPoints)")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Room.muted)
                        }

                        VStack(spacing: 0) {
                            ForEach(Array(ledger.awards.enumerated()), id: \.element.category) { idx, award in
                                if idx > 0 { RoomLine() }
                                let found = award.card.flatMap { trickFor(cardID: $0.id) }
                                let isSelected = award.card?.id != nil && highlightedCardID == award.card?.id
                                let title = award.card.map { c in
                                    c.joker != nil ? award.label : "\(award.label) \(c.displayShortLabel)"
                                } ?? award.label
                                let row = HStack(spacing: 8) {
                                    Text(title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(isSelected ? Room.onAccent : Room.ink)
                                    Spacer(minLength: 4)
                                    let creditName = award.wonBy.map(name)
                                    let creditSize: CGFloat = creditName.map { CGFloat(PlayerName.displayFontSize(for: $0, preferred: 15)) } ?? 15
                                    let creditMinScale: CGFloat = creditName.map { CGFloat(PlayerName.minimumScaleFactor(for: $0, nominalSize: Double(creditSize))) } ?? 1.0
                                    Text(creditName ?? "Unclaimed")
                                        .font(.system(size: creditSize, weight: .medium))
                                        .lineLimit(1)
                                        .minimumScaleFactor(creditMinScale)
                                        .foregroundStyle(isSelected ? Room.onAccent.opacity(0.9) : Room.muted)
                                    Text(award.wonBy != nil ? "+\(award.points)" : "–")
                                        .font(.subheadline.bold().monospacedDigit())
                                        .foregroundStyle(isSelected ? Room.onAccent : Room.ink)
                                        .frame(minWidth: 26, alignment: .trailing)
                                    if let found {
                                        HStack(spacing: 3) {
                                            Text("T\(found.number)")
                                                .underline(!isSelected)
                                            Image(systemName: "chevron.forward")
                                                .font(.system(size: 10, weight: .bold))
                                        }
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(isSelected ? Room.onAccent : Room.accent)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .frame(minHeight: 44)
                                .background(isSelected ? Room.accent : Color.clear)
                                .contentShape(Rectangle())

                                if let found, let card = award.card {
                                    if isSelected {
                                        row
                                            .accessibilityElement(children: .combine)
                                            .accessibilityAddTraits(.isSelected)
                                    } else {
                                        Button {
                                            HouseHaptics.selection()
                                            currentNumber = found.number
                                            highlightedCardID = card.id
                                        } label: { row }
                                        .buttonStyle(RoomRowPressStyle(cornerRadius: 0))
                                    }
                                } else {
                                    row
                                }
                            }
                        }
                        .background(Room.ground.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
    }

    private func trickStageHeight(for trick: PitchCompletedTrickWire) -> CGFloat {
        let width = stageWidth > 0 ? stageWidth : 307
        let hasHighlight = highlightedCardID.map { id in
            trick.plays.contains(where: { $0.card.id == id })
        } ?? false
        return PitchScoreReviewPlays.metrics(for: trick, width: width, hasSelection: hasHighlight).totalHeight
    }
}

struct PitchScoreReviewPlays: View {
    struct LayoutMetrics {
        let split: Int
        let cardWidth: CGFloat
        let rowCount: Int
        let totalHeight: CGFloat
    }

    let trick: PitchCompletedTrickWire
    let selectedID: UInt32
    let prefs: PersonalPrefs
    let equalJokers: Bool
    let name: (String) -> String
    let width: CGFloat

    static func metrics(for trick: PitchCompletedTrickWire, width: CGFloat, hasSelection: Bool) -> LayoutMetrics {
        let plays = trick.plays
        let safeW = max(120, width)
        func cardW(for slice: ArraySlice<PitchTrickPlayWire>, cap: CGFloat) -> CGFloat {
            let extra = CGFloat(max(0, slice.count - 1)) * 6
            let span = slice.reduce(CGFloat.zero) { $0 + PitchReviewStack.span($1) }
            return max(1, min(cap, floor((safeW - extra) / max(1, span))))
        }
        let minCaptionRowW = CGFloat(plays.count) * 74 + CGFloat(max(0, plays.count - 1)) * 6
        let shouldSplit = cardW(for: plays[...], cap: 98) < 60 || minCaptionRowW > safeW
        let split = shouldSplit ? (plays.count + 1) / 2 : plays.count
        let first = plays.prefix(split)
        let last = plays.dropFirst(split)
        let cap: CGFloat = last.isEmpty ? 98 : 84
        let card = last.isEmpty ? cardW(for: first, cap: cap) : min(cardW(for: first, cap: cap), cardW(for: last, cap: cap))
        let rowCount = last.isEmpty ? 1 : 2
        let rowHeight = ceil(card * 1.4) + 6 + 24 + (hasSelection ? 22 : 0)
        let totalHeight = CGFloat(rowCount) * rowHeight + CGFloat(rowCount - 1) * 12
        return LayoutMetrics(split: split, cardWidth: card, rowCount: rowCount, totalHeight: totalHeight)
    }

    var body: some View {
        let plays = trick.plays
        let hasSelection = plays.contains(where: { $0.card.id == selectedID })
        let layout = Self.metrics(for: trick, width: width, hasSelection: hasSelection)
        let first = plays.prefix(layout.split)
        let last = plays.dropFirst(layout.split)
        VStack(spacing: 12) {
            row(first, width: layout.cardWidth)
            if !last.isEmpty { row(last, width: layout.cardWidth) }
        }
    }

    private func row(_ plays: ArraySlice<PitchTrickPlayWire>, width: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 6) {
            ForEach(plays) { play in
                let selected = selectedID == play.card.id
                VStack(alignment: .trailing, spacing: 6) {
                    PitchReviewStack(play: play, won: play.seat == trick.winner, prefs: prefs,
                                     equalJokers: equalJokers, width: width)
                    let seatLabel = name(play.seat)
                    let reviewSize = CGFloat(PlayerName.displayFontSize(for: seatLabel, preferred: 14))
                    let reviewMinScale = CGFloat(PlayerName.minimumScaleFactor(for: seatLabel, nominalSize: Double(reviewSize)))
                    Text(seatLabel).font(.system(size: reviewSize, weight: .semibold))
                        .foregroundStyle(play.seat == trick.winner ? CardHandTone.feltMint : .white)
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .minimumScaleFactor(reviewMinScale)
                        .frame(width: max(width, 74))
                    if selected {
                        Image(systemName: "arrow.up")
                            .foregroundStyle(CardHandTone.feltMint)
                            .frame(width: width).accessibilityHidden(true)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

struct PitchTrickReview: View, Identifiable {
    let trick: PitchCompletedTrickWire
    let prefs: PersonalPrefs
    let equalJokers: Bool
    let name: (String) -> String

    nonisolated var id: Int { trick.number }

    var body: some View {
        let widest = trick.plays.map { PitchReviewStack.span($0) }.max() ?? 1
        let cardWidth = min(62, 158 / widest)
        RoomSheet(title: "Trick \(trick.number)") {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(trick.plays) { play in
                    let won = play.seat == trick.winner
                    HStack(spacing: 16) {
                        PitchReviewStack(play: play, won: won, prefs: prefs, equalJokers: equalJokers, width: cardWidth)
                            .frame(width: widest * cardWidth, alignment: .trailing)
                        VStack(alignment: .leading, spacing: 3) {
                            let seatLabel = name(play.seat)
                            let labelSize = CGFloat(PlayerName.displayFontSize(for: seatLabel, preferred: 16))
                            Text(seatLabel)
                                .font(.system(size: labelSize, weight: .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(CGFloat(PlayerName.minimumScaleFactor(for: seatLabel, nominalSize: Double(labelSize))))
                            if won { Text("took the trick").foregroundStyle(Room.muted) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.top, 14)
        }
    }
}
