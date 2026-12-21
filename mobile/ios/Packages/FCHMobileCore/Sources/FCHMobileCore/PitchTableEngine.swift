import Foundation

/// Full 54-card Pitch card (standard 52 cards plus High Joker and Low Joker).
public enum PitchCard: Identifiable, Codable, Equatable, Hashable, Sendable {
    case standard(suit: PlayingSuit, rank: Int) // 2...14 (11=J, 12=Q, 13=K, 14=A)
    case highJoker
    case lowJoker

    public var id: String {
        switch self {
        case let .standard(suit, rank): return "\(rank)_\(suit.rawValue)"
        case .highJoker: return "joker_high"
        case .lowJoker: return "joker_low"
        }
    }

    public var suit: PlayingSuit? {
        switch self {
        case let .standard(suit, _): return suit
        case .highJoker, .lowJoker: return nil
        }
    }

    public var rank: Int? {
        switch self {
        case let .standard(_, rank): return rank
        case .highJoker, .lowJoker: return nil
        }
    }

    public var rankLabel: String {
        switch self {
        case let .standard(_, rank):
            switch rank {
            case 14: return "A"
            case 13: return "K"
            case 12: return "Q"
            case 11: return "J"
            default: return String(rank)
            }
        case .highJoker: return "HI"
        case .lowJoker: return "LO"
        }
    }

    public var shortLabel: String {
        switch self {
        case let .standard(suit, _): return "\(rankLabel)\(suit.symbol)"
        case .highJoker: return "Hi★"
        case .lowJoker: return "Lo☆"
        }
    }

    public var accessibleName: String {
        switch self {
        case let .standard(suit, rank):
            let name: String
            switch rank {
            case 14: name = "Ace"
            case 13: name = "King"
            case 12: name = "Queen"
            case 11: name = "Jack"
            default: name = String(rank)
            }
            return "\(name) of \(suit.spokenName)"
        case .highJoker: return "High Joker"
        case .lowJoker: return "Low Joker"
        }
    }

    public var gamePointsValue: Int {
        switch self {
        case let .standard(_, rank):
            switch rank {
            case 14: return 4
            case 13: return 3
            case 12: return 2
            case 11: return 1
            case 10: return 10
            default: return 0
            }
        case .highJoker, .lowJoker:
            return 0
        }
    }

    public static func offSuit(for trump: PlayingSuit) -> PlayingSuit {
        switch trump {
        case .hearts: return .diamonds
        case .diamonds: return .hearts
        case .spades: return .clubs
        case .clubs: return .spades
        }
    }

    /// True if this card belongs to the 17-card trump suit (including Off-Jack, both Jokers, and Off-Three).
    public func isTrump(for trump: PlayingSuit) -> Bool {
        switch self {
        case .highJoker, .lowJoker:
            return true
        case let .standard(suit, rank):
            if suit == trump { return true }
            if suit == Self.offSuit(for: trump) && (rank == 11 || rank == 3) { return true }
            return false
        }
    }

    /// Effective suit when determining follow-suit legality.
    public func effectiveSuit(trump: PlayingSuit) -> PlayingSuit {
        if isTrump(for: trump) { return trump }
        return suit ?? trump
    }

    /// Strict 17-card trump power ranking (higher wins):
    /// A(17), K(16), Q(15), J(14), Off-J(13), Hi★(12), Lo☆(11), 10(10), 9(9), 8(8), 7(7), 6(6), 5(5), 4(4), 3(3), Off-3(2), 2(1).
    public func trumpStrength(for trump: PlayingSuit) -> Int? {
        let off = Self.offSuit(for: trump)
        switch self {
        case .highJoker: return 12
        case .lowJoker: return 11
        case let .standard(suit, rank) where suit == trump:
            switch rank {
            case 14: return 17
            case 13: return 16
            case 12: return 15
            case 11: return 14
            case 10: return 10
            case 9: return 9
            case 8: return 8
            case 7: return 7
            case 6: return 6
            case 5: return 5
            case 4: return 4
            case 3: return 3
            case 2: return 1
            default: return nil
            }
        case let .standard(suit, rank) where suit == off:
            if rank == 11 { return 13 }
            if rank == 3 { return 2 }
            return nil
        default:
            return nil
        }
    }

    public static var full54Deck: [PitchCard] {
        var deck: [PitchCard] = []
        deck.reserveCapacity(54)
        for suit in PlayingSuit.allCases {
            for rank in 2...14 {
                deck.append(.standard(suit: suit, rank: rank))
            }
        }
        deck.append(.highJoker)
        deck.append(.lowJoker)
        return deck
    }

    /// Sorts a player's hand according to `PersonalPrefs.cardSort` and `PersonalPrefs.handedness`.
    public static func orderedHand(
        _ cards: [PitchCard],
        prefs: PersonalPrefs,
        trump: PlayingSuit
    ) -> [PitchCard] {
        let sorted: [PitchCard]
        switch prefs.cardSort {
        case .manual:
            sorted = cards
        case .trumpFirst:
            sorted = cards.sorted { lhs, rhs in
                let lt = lhs.trumpStrength(for: trump)
                let rt = rhs.trumpStrength(for: trump)
                switch (lt, rt) {
                case let (a?, b?): return a > b
                case (_?, nil): return true
                case (nil, _?): return false
                case (nil, nil):
                    let lp = (lhs.suit ?? trump).sortPriority(trump: nil)
                    let rp = (rhs.suit ?? trump).sortPriority(trump: nil)
                    if lp != rp { return lp < rp }
                    return (lhs.rank ?? 0) > (rhs.rank ?? 0)
                }
            }
        case .suitThenRank:
            sorted = cards.sorted { lhs, rhs in
                let lp = lhs.effectiveSuit(trump: trump).sortPriority(trump: nil)
                let rp = rhs.effectiveSuit(trump: trump).sortPriority(trump: nil)
                if lp != rp { return lp < rp }
                let lt = lhs.trumpStrength(for: trump) ?? (lhs.rank ?? 0)
                let rt = rhs.trumpStrength(for: trump) ?? (rhs.rank ?? 0)
                return lt > rt
            }
        case .rankThenSuit:
            sorted = cards.sorted { lhs, rhs in
                let lr = lhs.trumpStrength(for: trump) ?? (lhs.rank ?? 0)
                let rr = rhs.trumpStrength(for: trump) ?? (rhs.rank ?? 0)
                if lr != rr { return lr > rr }
                return lhs.effectiveSuit(trump: trump).sortPriority(trump: trump)
                    < rhs.effectiveSuit(trump: trump).sortPriority(trump: trump)
            }
        }
        return prefs.handedness == .left ? Array(sorted.reversed()) : sorted
    }
}

/// Deterministic fast PRNG for reproducible deals & physics.
public struct SplitMix64: Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        self.state = seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    public mutating func nextUnitDouble() -> Double {
        Double(next() >> 11) / Double(1 << 53)
    }
}
