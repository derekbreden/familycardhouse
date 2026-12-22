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

struct PitchHandTallySlipView: View {
    @Environment(\.tableSeats) private var tableSeats
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var counted = false
    @State private var countedThrough = 0
    @State private var review: Selection?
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
    @State private var handsDown = false

    private var familyCount: Bool { state.seats.count == 5 && state.rules.pointsMode == "thirteen" }
    private var followsCount: Bool { familyCount && arrival != nil && !reduceMotion }
    private var countCardWidth: CGFloat { tight ? 40 : compact ? 46 : 58 }

    private struct Selection: Identifiable {
        let trick: PitchCompletedTrickWire
        let card: WireCard
        var id: UInt32 { card.id }
    }

    private func name(_ id: String) -> String {
        id == seatID ? "You" : tableSeats.displayName(id, selfSeatID: seatID)
    }

    private func names(_ ids: [String]) -> String {
        let words = ids.map(name)
        if words.count < 3 { return words.joined(separator: " & ") }
        return words.dropLast().joined(separator: ", ") + " & " + (words.last ?? "")
    }

    private var groups: [[String]] {
        let teams = PitchScorePadBuilder.columns(for: state, seatID: seatID, tableSeats: tableSeats)
        let ids = teams.columns.compactMap { teams.teamMembers[$0.id] }
        let bidder = ledger.highBidder
        let partners = state.seats.count == 5 ? [ledger.partner].compactMap { $0 }
            : (ids.first { $0.contains(bidder) } ?? []).filter { $0 != bidder }
        let bidders = [bidder] + partners
        let other = ids.filter { !$0.contains(where: bidders.contains) }
        return [bidders] + (state.seats.count == 5 ? [other.flatMap { $0 }] : other)
    }

    private func pips(for members: [String]) -> Int? {
        guard !tricks.isEmpty, ledger.awards.contains(where: { $0.category == "game" }) else { return nil }
        let plays = tricks.filter { members.contains($0.winner) }.flatMap(\.plays)
        let values: [WireRank: Int] = [.ten: 10, .ace: 4, .king: 3, .queen: 2, .jack: 1]
        return plays.reduce(0) { total, play in
            total + (play.card.rank.flatMap { values[$0] } ?? 0)
        }
    }

    private func points(_ n: Int) -> String { "\(n) " + (n == 1 ? "point" : "points") }

    var body: some View {
        let bidder = ledger.highBidder
        let contract = ledger.bidMoon ? "Moon" : String(ledger.bidAmount)
        let delta = ledger.scoreDeltas[bidder] ?? 0
        let dead = ledger.awards.filter { $0.wonBy == nil }.map { "\($0.label) (\($0.points))" }
        VStack(alignment: .leading, spacing: tight ? 5 : 8) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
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
            ForEach(Array(groups.enumerated()), id: \.offset) { i, members in
                Rectangle().fill(Color.white.opacity(0.24)).frame(height: 1)
                if familyCount {
                    countingSide(members)
                } else {
                    side(members)
                        .opacity(counted || reduceMotion ? 1 : 0.55)
                        .offset(y: counted || reduceMotion ? 0 : -4)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.36).delay(Double(i) * 0.22), value: counted)
                }
            }
            if !dead.isEmpty {
                Text("Unclaimed · " + dead.joined(separator: ", "))
                    .font(.system(size: compact ? 14 : 16, weight: .medium))
                    .foregroundStyle(HousePalette.textSecondary)
            }
        }
        .foregroundStyle(HousePalette.textPrimary)
        .onAppear {
            counted = true
            if followsCount {
                withAnimation(.easeInOut(duration: 0.65)) { handsDown = true }
            }
        }
        .task(id: review?.id) {
            guard followsCount, review == nil else { return }
            let longest = groups.map { PitchCount(ledger.awards, members: $0).ordered.count }.max() ?? 0
            while countedThrough < longest {
                do { try await Task.sleep(for: .milliseconds(countedThrough == 0 ? 1050 : 830)) }
                catch { return }
                countedThrough += 1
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

    private func countingSide(_ members: [String]) -> some View {
        let steps = PitchCount(ledger.awards, members: members)
        let progress = followsCount ? countedThrough : steps.ordered.count
        let moved = Set(steps.ordered.prefix(progress).compactMap { $0.card?.id })
        let complete = progress >= steps.ordered.count
        let awards = steps.ordered
        let hands = state.laidHands.filter { members.contains($0.seat) }
        let inHand = Set(hands.flatMap(\.cards).map(\.id))
        let taken = awards.compactMap(\.card).filter { !inHand.contains($0.id) }
        let low = awards.first { $0.category == "low" && !inHand.contains($0.card?.id ?? 0) }?.wonBy
        let lowName = low.map(name)
        let lowSuffix = state.rules.lowToCaptor ? "took the two" : "kept the two"
        let hasLabels = !hands.isEmpty || lowName != nil
        let groups = hands.count + (taken.isEmpty ? 0 : 1)
        let gaps = max(0, taken.count + hands.flatMap(\.cards).count - groups)
        let minPileW: CGFloat = hasLabels ? min(countWidth, 76) : countCardWidth
        let pileCardCounts: [Int] = (taken.isEmpty ? [] : [taken.count]) + hands.map(\.cards.count)
        let space = countWidth - CGFloat(groups) * countCardWidth - CGFloat(max(0, groups - 1)) * 12
        let step = min(countCardWidth + 3, floor(space / CGFloat(max(1, gaps))))
        let projectedRowWidth = pileCardCounts.reduce(CGFloat(0)) { acc, cnt in
            let cardsW = countCardWidth + CGFloat(max(0, cnt - 1)) * max(0, step)
            return acc + max(minPileW, cardsW)
        } + CGFloat(max(0, groups - 1)) * 12
        let separate = step < countCardWidth * 0.34 || projectedRowWidth > countWidth + 0.5
        let layout = separate ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                              : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        func pile(_ cards: [WireCard], caption: String?, subcaption: String? = nil, floorName: String?, seat: String?) -> some View {
            let stride = separate ? countCardWidth + 3 : max(0, step)
            let cardsSpan = countCardWidth + CGFloat(max(0, cards.count - 1)) * stride
            let minW: CGFloat = (hasLabels && caption != nil) ? min(countWidth, 76) : countCardWidth
            let span = min(countWidth, max(minW, cardsSpan))
            return countPile(cards, seat: seat, caption: caption, subcaption: subcaption, floorName: floorName, labels: hasLabels,
                             moved: moved, complete: complete)
                .frame(minWidth: minW, alignment: .leading)
                .frame(width: span, alignment: .leading)
        }
        return VStack(alignment: .leading, spacing: tight ? 3 : 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(names(members))
                Spacer(minLength: 2)
                Text(points(steps.total(through: progress)))
                    .bold().monospacedDigit().fixedSize()
            }
            .font(.system(size: compact ? 16 : 18, weight: .semibold))
            .accessibilityElement(children: .combine)
            layout {
                if !taken.isEmpty { pile(taken, caption: lowName, subcaption: lowName != nil ? lowSuffix : nil, floorName: lowName, seat: nil) }
                ForEach(hands, id: \.seat) { hand in
                    let seatName = name(hand.seat)
                    pile(hand.cards, caption: seatName, floorName: seatName, seat: hand.seat)
                }
            }
        }
    }

    private func countPile(_ cards: [WireCard], seat: String?, caption: String?, subcaption: String? = nil, floorName: String?, labels: Bool,
                           moved: Set<UInt32>, complete: Bool) -> some View {
        let width = countCardWidth
        let gaps = CGFloat(max(0, cards.count - 1))
        let rise: CGFloat = tight ? 6 : 9
        return VStack(alignment: .leading, spacing: 0) {
            GeometryReader { box in
                let step = min(width + 3, (box.size.width - width) / max(1, gaps))
                let corner = box.frame(in: .named("pitchTable")).origin
                ForEach(Array(cards.enumerated()), id: \.element.id) { i, card in
                    let movedCard = moved.contains(card.id)
                    let x = width / 2 + CGFloat(i) * step
                    let y = width * 0.7 + rise
                    let origin = handsDown ? nil : seat.flatMap { arrival?($0, card) }
                    let award = ledger.awards.first { $0.card?.id == card.id }
                    let face = PitchPaper(card: card, prefs: prefs, equalJokers: state.rules.firstJokerHigh,
                                          width: width, onTable: true)
                    let spoken = face.spokenName + (award.map { ", " + points($0.points) } ?? "")
                    let paper = face
                        .overlay(RoundedRectangle(cornerRadius: width * 0.08)
                            .fill(.black.opacity(complete || movedCard ? 0 : 0.26))
                            .transaction { $0.animation = nil })
                        .accessibilityLabel(spoken)
                    Group {
                        if let trick = tricks.first(where: { $0.plays.contains(where: { $0.card.id == card.id }) }) {
                            let shape = RoundedRectangle(cornerRadius: width * 0.08, style: .continuous)
                            Button {
                                HouseHaptics.light()
                                review = Selection(trick: trick, card: card)
                            } label: {
                                paper
                                    .overlay {
                                        VStack(spacing: 0) {
                                            Spacer(minLength: 0)
                                            CardHandTone.feltMint.opacity(0.88)
                                                .frame(height: 2.5)
                                        }
                                        .clipShape(shape)
                                        .allowsHitTesting(false)
                                    }
                                    .overlay(shape.strokeBorder(CardHandTone.feltMint.opacity(0.55), lineWidth: 1))
                            }
                            .buttonStyle(DirectTableButtonStyle())
                            .accessibilityHint("Review trick \(trick.number)")
                        } else {
                            paper.accessibilityValue("In hand, " + (caption ?? ""))
                        }
                    }
                    .rotationEffect(.degrees(Double((i % 3) - 1) * 2))
                    .offset(y: movedCard ? -rise : 0)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: movedCard)
                    .scaleEffect((origin?.1 ?? width) / width)
                    .position(x: origin.map { $0.0.x - corner.x } ?? x,
                              y: origin.map { $0.0.y - corner.y } ?? y)
                }
            }
            .frame(height: width * 1.4 + rise + 3)
            if labels {
                let captionText = caption ?? " "
                let basis = floorName ?? captionText
                let captionSize = floorName != nil
                    ? CGFloat(PlayerName.displayFontSize(for: basis, preferred: compact ? 13 : 15))
                    : (compact ? 13 : 15)
                let captionMinScale: CGFloat = floorName != nil
                    ? CGFloat(PlayerName.minimumScaleFactor(for: basis, nominalSize: Double(captionSize)))
                    : 1.0
                VStack(alignment: .leading, spacing: 0) {
                    Text(captionText)
                        .font(.system(size: captionSize, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(captionMinScale)
                        .foregroundStyle(HousePalette.textSecondary)
                    if let subcaption, !subcaption.isEmpty {
                        Text(subcaption)
                            .font(.system(size: compact ? 11 : 12, weight: .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .foregroundStyle(HousePalette.textSecondary.opacity(0.85))
                    }
                }
            }
        }
    }

    private func side(_ members: [String]) -> some View {
        let order = ["high", "jack", "off_jack", "high_joker", "low_joker", "ten", "three", "off_three", "low", "game"]
        let awards = ledger.awards.filter { $0.wonBy.map(members.contains) == true }
            .sorted { (order.firstIndex(of: $0.category) ?? 0) < (order.firstIndex(of: $1.category) ?? 0) }
        // In classic Pitch one card can earn both Jack and High or Low.
        let marks = Dictionary(grouping: awards) { $0.card?.id }
        let visible = awards.filter { marks[$0.card?.id]?.first == $0 }
        let total = awards.reduce(0) { $0 + $1.points }
        let low = awards.first { $0.category == "low" }?.wonBy
        let kept = low.map { name($0) + (state.rules.lowToCaptor ? " took Low" : " kept Low") }
        let count = pips(for: members).map { "\($0) " + ($0 == 1 ? "pip" : "pips") }
        let detail = [kept, count].compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: tight ? 3 : 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(names(members))
                Spacer(minLength: 2)
                Text(points(total)).bold().fixedSize()
            }
            .font(.system(size: compact ? 16 : 18, weight: .semibold))
            .accessibilityElement(children: .combine)
            if !awards.isEmpty {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(visible, id: \.category) { award in
                        let credits = marks[award.card?.id] ?? [award]
                        if let card = award.card,
                           let trick = tricks.first(where: { $0.plays.contains(where: { $0.card.id == card.id }) }) {
                            Button {
                                HouseHaptics.light()
                                review = Selection(trick: trick, card: card)
                            } label: {
                                mark(award, credits: credits, isInteractive: true)
                            }
                            .buttonStyle(TableControlButtonStyle(scale: 0.96, cornerRadius: 7))
                            .accessibilityHint("Review trick \(trick.number)")
                        } else {
                            mark(award, credits: credits, isInteractive: false)
                        }
                    }
                }
            }
            if !detail.isEmpty {
                let lowSize: CGFloat = low.map { CGFloat(PlayerName.displayFontSize(for: name($0), preferred: compact ? 14 : 16)) } ?? (compact ? 14 : 16)
                Text(detail)
                    .font(.system(size: lowSize, weight: .medium))
                    .foregroundStyle(HousePalette.textSecondary)
            }
        }
    }

    private func mark(_ award: PitchPointAwardWire, credits: [PitchPointAwardWire], isInteractive: Bool) -> some View {
        let classic = state.rules.pointsMode == "three"
        let size: CGFloat = tight ? 18 : compact ? 20 : 23
        let title = award.card.map { $0.joker != nil && state.rules.firstJokerHigh ? "Joker" : $0.accessibleName } ?? award.label
        let credit = award.wonBy.map { " to " + name($0) } ?? ""
        let combined = credits.count > 1
        let total = credits.reduce(0) { $0 + $1.points }
        let layout = combined ? AnyLayout(HStackLayout(spacing: 5)) : AnyLayout(VStackLayout(spacing: 3))
        let chipShape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        return layout {
            Group {
                if let card = award.card {
                    if let suit = card.suit, let rank = card.rank {
                        VStack(spacing: 0) {
                            Text(rank.label).font(.system(size: size, weight: .bold))
                            Image(systemName: suit.playingSuit.sfSymbolName).font(.system(size: size * 0.81))
                        }
                        .foregroundStyle(HousePalette.suitColor(for: suit.playingSuit, highContrast: prefs.highContrast))
                    } else {
                        let filled = state.rules.firstJokerHigh || card.joker == .high
                        VStack(spacing: 1) {
                            JesterHatIcon(isHigh: filled, size: size)
                            Image(systemName: filled ? "star.fill" : "star").font(.system(size: size * 0.77, weight: .bold))
                        }
                        .foregroundStyle(filled ? HousePalette.jokerHighPlum : HousePalette.jokerLowTeal)
                    }
                } else {
                    Text(award.label).font(.system(size: 14, weight: .bold)).foregroundStyle(ScorePadPalette.inkPrimary)
                }
            }
            .frame(maxWidth: combined ? 42 : .infinity)
            .frame(height: tight ? 42 : compact ? 48 : 56)
            .background(isInteractive ? ScorePadPalette.paperTop : ScorePadPalette.paperTop.opacity(0.88), in: chipShape)
            .overlay {
                if isInteractive {
                    chipShape.strokeBorder(CardHandTone.feltMint.opacity(0.72), lineWidth: 1.2)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(credits.enumerated()), id: \.element.category) { idx, item in
                    let value = classic && item.card != nil ? item.label + " " + String(item.points) : String(item.points)
                    HStack(spacing: 2) {
                        Text(value)
                            .font(.system(size: classic ? 14 : 16, weight: .semibold))
                            .underline(isInteractive && idx == 0, color: CardHandTone.feltMint.opacity(0.75))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        if isInteractive && idx == 0 {
                            Image(systemName: "chevron.forward")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(CardHandTone.feltMint)
                                .accessibilityHidden(true)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 2)
        .frame(maxWidth: combined ? 106 : classic ? 61 : compact ? 46 : 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(points(total))\(credit)")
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
