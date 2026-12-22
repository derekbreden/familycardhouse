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

    /// Plain-text suit glyph with Unicode Variation Selector-15 (`\u{FE0E}`) so iOS text surfaces
    /// never substitute Apple Color Emoji for card suits.
    public var textPresentationSymbol: String {
        symbol + "\u{FE0E}"
    }

    /// Appends `\u{FE0E}` after every suit glyph (`♥`, `♦`, `♣`, `♠`) in a plain-text string.
    public static func applyingTextPresentation(to text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var out = String()
        out.reserveCapacity(text.count + 4)
        var i = 0
        while i < scalars.count {
            let s = scalars[i]
            out.unicodeScalars.append(s)
            if s == "♥" || s == "♦" || s == "♣" || s == "♠" {
                let next = (i + 1 < scalars.count) ? scalars[i + 1] : nil
                if next == "\u{FE0E}" || next == "\u{FE0F}" {
                    out.unicodeScalars.append("\u{FE0E}")
                    i += 2
                    continue
                }
                out.unicodeScalars.append("\u{FE0E}")
            }
            i += 1
        }
        return out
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

    public var displayShortLabel: String {
        switch self {
        case let .standard(suit, _): return "\(rankLabel)\(suit.textPresentationSymbol)"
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
