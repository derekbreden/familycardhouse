import Foundation

/// Natural visual parting gap inserted *before* a card in a fanned hand.
public enum HandPartingGap: Equatable, Hashable, Sendable {
    case none
    /// Between adjacent off-suits (e.g. Spades → Hearts).
    case suitBoundary
    /// Wider natural pause separating Trump (or Jokers pre-trump) from Off-Suits.
    case trumpToOffSuit
}

/// Semantic role of a card in Pitch so the Jumbo corner edge can communicate
/// trump membership, Off-Jack/Off-Three promotion, and 3-point cards without ugly tags.
public enum PitchCardVisualRole: Equatable, Hashable, Sendable {
    case naturalTrump
    case highJoker
    case lowJoker
    case offJack(effectiveTrump: PlayingSuit)
    case onThree(effectiveTrump: PlayingSuit)
    case offThree(effectiveTrump: PlayingSuit)
    case offSuit

    public var isTrump: Bool {
        self != .offSuit
    }

    public var isThreePointCard: Bool {
        switch self {
        case .onThree, .offThree: return true
        default: return false
        }
    }

    public var isOffSuitPromoted: Bool {
        switch self {
        case .offJack, .offThree: return true
        default: return false
        }
    }
}

/// One positioned card in a game-authentic held hand, carrying its natural parting gap
/// before the card and optional Pitch visual role metadata.
public struct OrderedHandCard: Identifiable, Equatable, Hashable, Sendable {
    public let card: WireCard
    public let gapBefore: HandPartingGap
    public let pitchRole: PitchCardVisualRole

    public var id: UInt32 { card.id }

    public init(
        card: WireCard,
        gapBefore: HandPartingGap = .none,
        pitchRole: PitchCardVisualRole = .offSuit
    ) {
        self.card = card
        self.gapBefore = gapBefore
        self.pitchRole = pitchRole
    }
}

/// Two-tier Pitch exchange partition: Trump keepers (upper/back tier) vs Off-Suit pool (lower/front tier).
public struct PitchExchangePartition: Equatable, Sendable {
    public let trumpKeepers: [OrderedHandCard]
    public let offSuitPool: [OrderedHandCard]

    public init(trumpKeepers: [OrderedHandCard], offSuitPool: [OrderedHandCard]) {
        self.trumpKeepers = trumpKeepers
        self.offSuitPool = offSuitPool
    }
}

/// One vertical column of the exposed 4-column Bridge Dummy.
public struct BridgeDummyColumn: Identifiable, Equatable, Sendable {
    public let suit: WireSuit
    public let isTrump: Bool
    /// Strictly high-to-low (`A K Q ... 2`) for top-to-bottom vertical cascade.
    public let cards: [WireCard]

    public var id: WireSuit { suit }

    public init(suit: WireSuit, isTrump: Bool, cards: [WireCard]) {
        self.suit = suit
        self.isTrump = isTrump
        self.cards = cards
    }
}

/// Local sort mode for Rolling Green Shuffle's held hand fan (`Suit | Rank`).
public enum RollingGreenHandSort: String, CaseIterable, Equatable, Hashable, Sendable {
    case bySuit
    case byRank

    public var label: String {
        switch self {
        case .bySuit: return "Suit"
        case .byRank: return "Rank"
        }
    }
}

/// Authoritative game-authentic hand ordering engine matching real Sunday card-table habits
/// across Pitch (13-pt / 10-pt / 3-pt), Bridge, Cribbage, and Rolling Green Shuffle.
public enum CardHandOrdering {

    // MARK: - Void-Aware Red/Black Alternating Suit Order

    /// Returns suits in a void-aware alternating red/black sequence so two same-color suits
    /// never touch whenever an alternating arrangement exists.
    ///
    /// Examples:
    /// - All 4 suits present → `[♠, ♥, ♣, ♦]`
    /// - Void `♣` (`♠, ♥, ♦`) → `[♥, ♠, ♦]` (red–black–red!)
    /// - Void `♥` (`♠, ♣, ♦`) → `[♠, ♦, ♣]` (black–red–black!)
    /// - With `leadingSuit` (e.g. Trump `♥` in Bridge): places `leadingSuit` leftmost,
    ///   then alternates the remaining present suits starting with the opposite color (`♥, ♠, ♦, ♣`).
    public static func alternatingSuitOrder(
        presentSuits: Set<WireSuit>,
        leadingSuit: WireSuit? = nil
    ) -> [WireSuit] {
        let canonicalAll: [WireSuit] = [.spades, .hearts, .clubs, .diamonds]

        if let lead = leadingSuit, presentSuits.contains(lead) {
            var remaining = presentSuits
            remaining.remove(lead)
            let tail = alternatingRemaining(remaining, preferRedFirst: !lead.isRed)
            return [lead] + tail
        }

        let present = canonicalAll.filter { presentSuits.contains($0) }
        guard present.count >= 2 else { return present }

        let reds = [WireSuit.hearts, .diamonds].filter { presentSuits.contains($0) }
        let blacks = [WireSuit.spades, .clubs].filter { presentSuits.contains($0) }

        // If one color strictly outnumbers the other (e.g. 2 red + 1 black when void a black suit),
        // start with the majority color so we get R-B-R or B-R-B with ZERO same-color neighbors.
        let startRed = reds.count > blacks.count
        return alternatingRemaining(presentSuits, preferRedFirst: startRed)
    }

    private static func alternatingRemaining(
        _ suits: Set<WireSuit>,
        preferRedFirst: Bool
    ) -> [WireSuit] {
        var reds = [WireSuit.hearts, .diamonds].filter { suits.contains($0) }
        var blacks = [WireSuit.spades, .clubs].filter { suits.contains($0) }

        // If the preferred color is strictly smaller than the other color and would create
        // an avoidable same-color adjacency at the end (e.g. 1 black + 2 red), we still respect
        // preferRedFirst when anchoring after a trump suit of opposite color, because the anchor
        // itself provides color contrast against the first item.
        var result: [WireSuit] = []
        var wantRed = preferRedFirst

        while !reds.isEmpty || !blacks.isEmpty {
            if wantRed {
                if !reds.isEmpty {
                    result.append(reds.removeFirst())
                } else if !blacks.isEmpty {
                    result.append(blacks.removeFirst())
                }
            } else {
                if !blacks.isEmpty {
                    result.append(blacks.removeFirst())
                } else if !reds.isEmpty {
                    result.append(reds.removeFirst())
                }
            }
            wantRed.toggle()
        }
        return result
    }

    // MARK: - Pitch Ruleset-Aware Ordering & Role Classification

    public static func pitchHasOffJack(pointsMode: String) -> Bool {
        pointsMode.lowercased() != "three"
    }

    public static func pitchHasJokers(pointsMode: String) -> Bool {
        pointsMode.lowercased() != "three"
    }

    public static func pitchHasOffThree(pointsMode: String) -> Bool {
        pointsMode.lowercased() == "thirteen"
    }

    /// Point value of `card` in Pitch (`3` for 3/Off-3 in 13-pt or 3 in 10-pt; `1` for A, J, Off-J,
    /// Jokers, 10, and 2 of trump; `0` for non-point cards). Mirrors `pitch.rs::is_point_trump_card`.
    public static func pitchPointValue(
        _ card: WireCard,
        trump: WireSuit,
        pointsMode: String = "thirteen"
    ) -> Int {
        let mode = pointsMode.lowercased()
        switch card.face {
        case .joker:
            return mode == "three" ? 0 : 1
        case let .standard(suit, rank) where suit == trump:
            switch rank {
            case .three:
                return mode == "three" ? 0 : 3
            case .ace, .jack, .two:
                return 1
            case .ten:
                return mode == "three" ? 0 : 1
            default:
                return 0
            }
        case let .standard(suit, rank) where suit == trump.sameColorPartner:
            if rank == .jack && mode != "three" { return 1 }
            if rank == .three && mode == "thirteen" { return 3 }
            return 0
        default:
            return 0
        }
    }

    /// Whether `card` is a point-bearing trump card whose discard is an enforced last resort.
    public static func isPitchPointCard(
        _ card: WireCard,
        trump: WireSuit,
        pointsMode: String = "thirteen"
    ) -> Bool {
        pitchPointValue(card, trump: trump, pointsMode: pointsMode) > 0
    }

    /// Ruleset-aware trump strength matching `crates/fch-games/src/pitch.rs::trump_strength_with_rules`:
    /// Under default `firstJokerHigh == true`, both jokers share strength 11 (first played beats second):
    /// `A(17) > K(16) > Q(15) > J(14) > Off-J(13) > Joker(11) == Joker(11) > 10(10) > ... > 3(3) > Off-3(2) > 2(1)`.
    public static func pitchTrumpStrength(
        _ card: WireCard,
        trump: WireSuit,
        pointsMode: String = "thirteen",
        firstJokerHigh: Bool = true
    ) -> Int? {
        switch card.face {
        case .joker(.high):
            return pitchHasJokers(pointsMode: pointsMode) ? (firstJokerHigh ? 11 : 12) : nil
        case .joker(.low):
            return pitchHasJokers(pointsMode: pointsMode) ? 11 : nil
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
            if rank == .jack && pitchHasOffJack(pointsMode: pointsMode) {
                return 13
            }
            if rank == .three && pitchHasOffThree(pointsMode: pointsMode) {
                return 2
            }
            return nil
        default:
            return nil
        }
    }

    public static func pitchRole(
        _ card: WireCard,
        trump: WireSuit?,
        pointsMode: String = "thirteen"
    ) -> PitchCardVisualRole {
        switch card.face {
        case .joker(.high):
            return pitchHasJokers(pointsMode: pointsMode) ? .highJoker : .offSuit
        case .joker(.low):
            return pitchHasJokers(pointsMode: pointsMode) ? .lowJoker : .offSuit
        case let .standard(suit, rank):
            guard let trump else { return .offSuit }
            if suit == trump {
                if rank == .three && pitchHasOffThree(pointsMode: pointsMode) {
                    return .onThree(effectiveTrump: trump.playingSuit)
                }
                return .naturalTrump
            }
            if suit == trump.sameColorPartner {
                if rank == .jack && pitchHasOffJack(pointsMode: pointsMode) {
                    return .offJack(effectiveTrump: trump.playingSuit)
                }
                if rank == .three && pitchHasOffThree(pointsMode: pointsMode) {
                    return .offThree(effectiveTrump: trump.playingSuit)
                }
            }
            return .offSuit
        }
    }

    /// Orders a Pitch hand authentically:
    /// - **When `trump` (or candidate auction preview suit) is set**:
    ///   All trump cards leftmost in exact 17/16/13-card Pitch order (`A K Q J Off-J HI★ LO☆ 10..4 3 Off-3 2`),
    ///   then a `.trumpToOffSuit` parting gap, then off-suit cards in void-aware red/black alternating order (high-to-low).
    /// - **Pre-trump (auction without candidate preview)**:
    ///   `[HI★, LO☆]` leftmost, then `.trumpToOffSuit` parting gap, then all 4 suits in void-aware red/black
    ///   alternating order (`♠ ♥ ♣ ♦`), high-to-low within each suit.
    public static func orderPitchHand(
        _ cards: [WireCard],
        trump: WireSuit?,
        pointsMode: String = "thirteen"
    ) -> [OrderedHandCard] {
        guard !cards.isEmpty else { return [] }

        if let trump {
            var trumps: [(WireCard, Int)] = []
            var offSuits: [WireCard] = []

            for card in cards {
                if let strength = pitchTrumpStrength(card, trump: trump, pointsMode: pointsMode) {
                    trumps.append((card, strength))
                } else {
                    offSuits.append(card)
                }
            }

            trumps.sort {
                if $0.1 != $1.1 { return $0.1 > $1.1 }
                return $0.0.id < $1.0.id
            }

            let offSuitSet = Set(offSuits.compactMap(\.suit))
            // Start off-suits with the opposite color of trump for effortless visual separation.
            let orderedOffSuits = alternatingRemaining(offSuitSet, preferRedFirst: !trump.isRed)
            let suitRank = Dictionary(uniqueKeysWithValues: orderedOffSuits.enumerated().map { ($1, $0) })

            offSuits.sort { lhs, rhs in
                let ls = lhs.suit.flatMap { suitRank[$0] } ?? 99
                let rs = rhs.suit.flatMap { suitRank[$0] } ?? 99
                if ls != rs { return ls < rs }
                let lr = lhs.rank?.numericRank ?? 0
                let rr = rhs.rank?.numericRank ?? 0
                if lr != rr { return lr > rr }
                return lhs.id < rhs.id
            }

            var out: [OrderedHandCard] = []
            out.reserveCapacity(cards.count)

            for (card, _) in trumps {
                out.append(OrderedHandCard(
                    card: card,
                    gapBefore: .none,
                    pitchRole: pitchRole(card, trump: trump, pointsMode: pointsMode)
                ))
            }

            var prevOffSuit: WireSuit? = nil
            for (idx, card) in offSuits.enumerated() {
                let gap: HandPartingGap
                if idx == 0 && !trumps.isEmpty {
                    gap = .trumpToOffSuit
                } else if let prev = prevOffSuit, prev != card.suit {
                    gap = .suitBoundary
                } else {
                    gap = .none
                }
                prevOffSuit = card.suit
                out.append(OrderedHandCard(
                    card: card,
                    gapBefore: gap,
                    pitchRole: .offSuit
                ))
            }
            return out
        } else {
            // Pre-trump auction: Jokers leftmost (HI★ then LO☆), wide gap, then alternating suits high-to-low.
            var jokers: [WireCard] = []
            var suited: [WireCard] = []
            for card in cards {
                if card.joker != nil {
                    jokers.append(card)
                } else {
                    suited.append(card)
                }
            }
            jokers.sort { lhs, rhs in
                let lw = lhs.joker == .high ? 2 : 1
                let rw = rhs.joker == .high ? 2 : 1
                if lw != rw { return lw > rw }
                return lhs.id < rhs.id
            }

            let suitOrder = alternatingSuitOrder(presentSuits: Set(suited.compactMap(\.suit)))
            let suitRank = Dictionary(uniqueKeysWithValues: suitOrder.enumerated().map { ($1, $0) })
            suited.sort { lhs, rhs in
                let ls = lhs.suit.flatMap { suitRank[$0] } ?? 99
                let rs = rhs.suit.flatMap { suitRank[$0] } ?? 99
                if ls != rs { return ls < rs }
                let lr = lhs.rank?.numericRank ?? 0
                let rr = rhs.rank?.numericRank ?? 0
                if lr != rr { return lr > rr }
                return lhs.id < rhs.id
            }

            var out: [OrderedHandCard] = []
            out.reserveCapacity(cards.count)
            for joker in jokers {
                out.append(OrderedHandCard(
                    card: joker,
                    gapBefore: .none,
                    pitchRole: pitchRole(joker, trump: nil, pointsMode: pointsMode)
                ))
            }
            var prevSuit: WireSuit? = nil
            for (idx, card) in suited.enumerated() {
                let gap: HandPartingGap
                if idx == 0 && !jokers.isEmpty {
                    gap = .trumpToOffSuit
                } else if let prev = prevSuit, prev != card.suit {
                    gap = .suitBoundary
                } else {
                    gap = .none
                }
                prevSuit = card.suit
                out.append(OrderedHandCard(
                    card: card,
                    gapBefore: gap,
                    pitchRole: .offSuit
                ))
            }
            return out
        }
    }

    /// Partitions a Pitch exchange hand into the upper Trump Keepers fan (exact Pitch order)
    /// and the lower Off-Suit Discard Pool fan (void-aware alternating off-suits).
    public static func pitchExchangePartition(
        _ cards: [WireCard],
        trump: WireSuit?,
        pointsMode: String = "thirteen"
    ) -> PitchExchangePartition {
        let ordered = orderPitchHand(cards, trump: trump, pointsMode: pointsMode)
        var keepers: [OrderedHandCard] = []
        var offPool: [OrderedHandCard] = []

        for item in ordered {
            if item.pitchRole.isTrump {
                keepers.append(OrderedHandCard(
                    card: item.card,
                    gapBefore: .none,
                    pitchRole: item.pitchRole
                ))
            } else {
                let gap: HandPartingGap
                if let prev = offPool.last?.card.suit, prev != item.card.suit {
                    gap = .suitBoundary
                } else {
                    gap = .none
                }
                offPool.append(OrderedHandCard(
                    card: item.card,
                    gapBefore: gap,
                    pitchRole: .offSuit
                ))
            }
        }
        return PitchExchangePartition(trumpKeepers: keepers, offSuitPool: offPool)
    }

    // MARK: - Bridge Authentic Ordering (Void-Aware Alternating + 4-Column Dummy)

    /// Orders a Bridge hand in strict void-aware red/black alternating suit order,
    /// placing the trump suit leftmost during Play (or standard alternating during Auction/NT),
    /// high-to-low (`A K Q J 10 ... 2`) within each suit, with `.suitBoundary` parting gaps.
    public static func orderBridgeHand(
        _ cards: [WireCard],
        trump: WireSuit? = nil
    ) -> [OrderedHandCard] {
        guard !cards.isEmpty else { return [] }
        let present = Set(cards.compactMap(\.suit))
        let suitOrder = alternatingSuitOrder(presentSuits: present, leadingSuit: trump)
        let suitRank = Dictionary(uniqueKeysWithValues: suitOrder.enumerated().map { ($1, $0) })

        let sorted = cards.sorted { lhs, rhs in
            let ls = lhs.suit.flatMap { suitRank[$0] } ?? 99
            let rs = rhs.suit.flatMap { suitRank[$0] } ?? 99
            if ls != rs { return ls < rs }
            let lr = lhs.rank?.numericRank ?? 0
            let rr = rhs.rank?.numericRank ?? 0
            if lr != rr { return lr > rr }
            return lhs.id < rhs.id
        }

        var out: [OrderedHandCard] = []
        out.reserveCapacity(sorted.count)
        var prevSuit: WireSuit? = nil
        for card in sorted {
            let gap: HandPartingGap
            if let prev = prevSuit, prev != card.suit {
                gap = (trump != nil && prev == trump) ? .trumpToOffSuit : .suitBoundary
            } else {
                gap = .none
            }
            prevSuit = card.suit
            out.append(OrderedHandCard(card: card, gapBefore: gap, pitchRole: .offSuit))
        }
        return out
    }

    /// Groups the exposed Bridge Dummy into up to 4 vertical columns:
    /// Trump leftmost (when suited), alternating red/black across columns, high-to-low top-to-bottom.
    public static func bridgeDummyColumns(
        _ cards: [WireCard],
        trump: WireSuit?
    ) -> [BridgeDummyColumn] {
        let present = Set(cards.compactMap(\.suit))
        let suitOrder = alternatingSuitOrder(presentSuits: present, leadingSuit: trump)
        return suitOrder.compactMap { suit in
            let matching = cards
                .filter { $0.suit == suit }
                .sorted { ($0.rank?.numericRank ?? 0) > ($1.rank?.numericRank ?? 0) }
            guard !matching.isEmpty else { return nil }
            return BridgeDummyColumn(suit: suit, isTrump: suit == trump, cards: matching)
        }
    }

    // MARK: - Cribbage Authentic Ordering (Strict Ace-Low Ascending)

    /// Orders a Cribbage hand strictly Ace-Low ascending (`A=1, 2, 3, ..., 10, J=11, Q=12, K=13`)
    /// so runs (`A-2-3`, `4-5-6`), pairs (`5-5`), and fifteens (`7-8`, `5-10`) read instantaneously.
    public static func orderCribbageHand(_ cards: [WireCard]) -> [OrderedHandCard] {
        let suitOrder: [WireSuit: Int] = [.spades: 0, .hearts: 1, .clubs: 2, .diamonds: 3]
        let sorted = cards.sorted { lhs, rhs in
            let lr = lhs.rank?.orderAceLow ?? 99
            let rr = rhs.rank?.orderAceLow ?? 99
            if lr != rr { return lr < rr }
            let ls = lhs.suit.flatMap { suitOrder[$0] } ?? 9
            let rs = rhs.suit.flatMap { suitOrder[$0] } ?? 9
            if ls != rs { return ls < rs }
            return lhs.id < rhs.id
        }
        return sorted.map { OrderedHandCard(card: $0, gapBefore: .none, pitchRole: .offSuit) }
    }

    // MARK: - Rolling Green Shuffle Ordering (`Suit | Rank`)

    /// Orders a Rolling Green Shuffle rummy hand either:
    /// - `.bySuit`: Void-aware alternating suits, Ace-low ascending (`A 2 3 ... K`) for same-suit runs.
    /// - `.byRank`: Strict Ace-low ascending (`A 2 3 ... K`) grouped by rank for 3/4-of-a-kind sets.
    public static func orderRollingGreenHand(
        _ cards: [WireCard],
        mode: RollingGreenHandSort
    ) -> [OrderedHandCard] {
        guard !cards.isEmpty else { return [] }
        switch mode {
        case .byRank:
            return orderCribbageHand(cards)
        case .bySuit:
            let present = Set(cards.compactMap(\.suit))
            let suitOrder = alternatingSuitOrder(presentSuits: present)
            let suitRank = Dictionary(uniqueKeysWithValues: suitOrder.enumerated().map { ($1, $0) })

            let sorted = cards.sorted { lhs, rhs in
                let ls = lhs.suit.flatMap { suitRank[$0] } ?? 99
                let rs = rhs.suit.flatMap { suitRank[$0] } ?? 99
                if ls != rs { return ls < rs }
                let lr = lhs.rank?.orderAceLow ?? 99
                let rr = rhs.rank?.orderAceLow ?? 99
                if lr != rr { return lr < rr }
                return lhs.id < rhs.id
            }

            var out: [OrderedHandCard] = []
            out.reserveCapacity(sorted.count)
            var prevSuit: WireSuit? = nil
            for card in sorted {
                let gap: HandPartingGap = (prevSuit != nil && prevSuit != card.suit) ? .suitBoundary : .none
                prevSuit = card.suit
                out.append(OrderedHandCard(card: card, gapBefore: gap, pitchRole: .offSuit))
            }
            return out
        }
    }
}
