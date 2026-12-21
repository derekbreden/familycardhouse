import Foundation

/// Standard playing card suits used across card faces, suit accents, and accessibility labels.
public enum PlayingSuit: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    case hearts
    case diamonds
    case clubs
    case spades

    public var symbol: String {
        switch self {
        case .hearts: return "♥"
        case .diamonds: return "♦"
        case .clubs: return "♣"
        case .spades: return "♠"
        }
    }

    public var sfSymbolName: String {
        switch self {
        case .hearts: return "suit.heart.fill"
        case .diamonds: return "suit.diamond.fill"
        case .clubs: return "suit.club.fill"
        case .spades: return "suit.spade.fill"
        }
    }

    public var spokenName: String {
        switch self {
        case .hearts: return "hearts"
        case .diamonds: return "diamonds"
        case .clubs: return "clubs"
        case .spades: return "spades"
        }
    }

    public var isRedStandard: Bool {
        self == .hearts || self == .diamonds
    }
}

/// 54-card display face model (standard 52 cards plus High Joker and Low Joker)
/// used by `PlayingCardView`, `PlayingCardPrint`, and deck previews.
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
}
