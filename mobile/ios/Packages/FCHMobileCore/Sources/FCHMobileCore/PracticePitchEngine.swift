import Foundation

/// Standard playing card suits used in the native offline practice hand and live setup preview.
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

    /// Canonical sort order when organizing by suit (`trumpFirst` elevates the trump suit).
    public func sortPriority(trump: PlayingSuit?) -> Int {
        if let trump, self == trump {
            return 0
        }
        switch self {
        case .spades: return 1
        case .hearts: return 2
        case .clubs: return 3
        case .diamonds: return 4
        }
    }
}

/// Playing card model for the offline 2-trick Pitch practice hand and personal setup preview.
public struct PracticeCard: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let suit: PlayingSuit
    /// Numeric rank: 2...10, 11 = J, 12 = Q, 13 = K, 14 = A.
    public let rank: Int

    public var id: String { "\(rank)_\(suit.rawValue)" }

    public init(suit: PlayingSuit, rank: Int) {
        self.suit = suit
        self.rank = rank
    }

    public var rankLabel: String {
        switch rank {
        case 14: return "A"
        case 13: return "K"
        case 12: return "Q"
        case 11: return "J"
        default: return String(rank)
        }
    }

    public var spokenRank: String {
        switch rank {
        case 14: return "Ace"
        case 13: return "King"
        case 12: return "Queen"
        case 11: return "Jack"
        default: return String(rank)
        }
    }

    public var accessibleName: String {
        "\(spokenRank) of \(suit.spokenName)"
    }

    public var shortLabel: String {
        "\(rankLabel)\(suit.symbol)"
    }

    /// Sorts and orders a hand according to `PersonalPrefs.cardSort` and `PersonalPrefs.handedness`.
    /// Left-handed players get the visual fan reversed so their thumb reaches high cards naturally.
    public static func orderedHand(
        _ cards: [PracticeCard],
        prefs: PersonalPrefs,
        trump: PlayingSuit = .hearts
    ) -> [PracticeCard] {
        let sorted: [PracticeCard]
        switch prefs.cardSort {
        case .manual:
            sorted = cards
        case .trumpFirst:
            sorted = cards.sorted { lhs, rhs in
                let lp = lhs.suit.sortPriority(trump: trump)
                let rp = rhs.suit.sortPriority(trump: trump)
                if lp != rp { return lp < rp }
                return lhs.rank > rhs.rank
            }
        case .suitThenRank:
            sorted = cards.sorted { lhs, rhs in
                let lp = lhs.suit.sortPriority(trump: nil)
                let rp = rhs.suit.sortPriority(trump: nil)
                if lp != rp { return lp < rp }
                return lhs.rank > rhs.rank
            }
        case .rankThenSuit:
            sorted = cards.sorted { lhs, rhs in
                if lhs.rank != rhs.rank { return lhs.rank > rhs.rank }
                return lhs.suit.sortPriority(trump: trump) < rhs.suit.sortPriority(trump: trump)
            }
        }

        return prefs.handedness == .left ? Array(sorted.reversed()) : sorted
    }

    /// Multi-suit sample hand demonstrating card sorting, handedness, index scale, and 4-color contrast.
    public static let stylePreviewSample: [PracticeCard] = [
        PracticeCard(suit: .clubs, rank: 11),
        PracticeCard(suit: .hearts, rank: 14),
        PracticeCard(suit: .diamonds, rank: 13),
        PracticeCard(suit: .spades, rank: 10),
        PracticeCard(suit: .hearts, rank: 4),
    ]
}

/// Seat around the 5-handed Pitch practice table.
public enum PracticeSeat: Int, CaseIterable, Codable, Equatable, Hashable, Sendable {
    case grandpa = 0
    case may = 1
    case frank = 2
    case jo = 3
    case you = 4

    public var defaultName: String {
        switch self {
        case .grandpa: return "Grandpa"
        case .may: return "May"
        case .frank: return "Frank"
        case .jo: return "Jo"
        case .you: return "You"
        }
    }

    public func displayName(playerName: String) -> String {
        if self == .you {
            let trimmed = PersonalPrefs.sanitizeDisplayName(playerName)
            return trimmed.isEmpty ? "You" : trimmed
        }
        return defaultName
    }

    public static let tableOpponents: [PracticeSeat] = [.grandpa, .may, .frank, .jo]
}

/// One card laid on the felt during a trick.
public struct PracticeTrickPlay: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let seat: PracticeSeat
    public let card: PracticeCard

    public var id: String { "\(seat.rawValue)_\(card.id)" }

    public init(seat: PracticeSeat, card: PracticeCard) {
        self.seat = seat
        self.card = card
    }
}

/// Completed trick summary shown in the recap strip.
public struct PracticeTrickRecap: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let trickNumber: Int
    public let plays: [PracticeTrickPlay]
    public let winner: PracticeSeat

    public var id: Int { trickNumber }

    public init(trickNumber: Int, plays: [PracticeTrickPlay], winner: PracticeSeat) {
        self.trickNumber = trickNumber
        self.plays = plays
        self.winner = winner
    }
}

/// Phase of the offline 2-trick 5-handed Pitch exercise.
public enum PracticePitchPhase: Equatable, Sendable {
    case trickOneChoice
    case trickTwoAfterGrandpaWon
    case trickTwoAfterYouWon
    case completeWonBoth
    case completeSplit
}

/// Deterministic offline 2-trick 5-handed Pitch engine matching the classic Family Card House hand.
/// Grandpa called the Ace of Hearts — you hold A♥ and 4♥ as his partner.
public struct PracticePitchState: Equatable, Sendable {
    public let phase: PracticePitchPhase
    public let tablePlays: [PracticeTrickPlay]
    public let yourHand: [PracticeCard]
    public let completedTricks: [PracticeTrickRecap]

    public static let trumpSuit: PlayingSuit = .hearts

    private static let trickOneLead: [PracticeTrickPlay] = [
        PracticeTrickPlay(seat: .grandpa, card: PracticeCard(suit: .hearts, rank: 13)),
        PracticeTrickPlay(seat: .may, card: PracticeCard(suit: .hearts, rank: 10)),
        PracticeTrickPlay(seat: .frank, card: PracticeCard(suit: .hearts, rank: 8)),
        PracticeTrickPlay(seat: .jo, card: PracticeCard(suit: .hearts, rank: 6)),
    ]

    private static let trickTwoFollowUps: [PracticeTrickPlay] = [
        PracticeTrickPlay(seat: .grandpa, card: PracticeCard(suit: .hearts, rank: 9)),
        PracticeTrickPlay(seat: .may, card: PracticeCard(suit: .hearts, rank: 5)),
        PracticeTrickPlay(seat: .frank, card: PracticeCard(suit: .hearts, rank: 12)),
        PracticeTrickPlay(seat: .jo, card: PracticeCard(suit: .hearts, rank: 7)),
    ]

    public static let aceOfHearts = PracticeCard(suit: .hearts, rank: 14)
    public static let fourOfHearts = PracticeCard(suit: .hearts, rank: 4)

    public static var initial: PracticePitchState {
        PracticePitchState(
            phase: .trickOneChoice,
            tablePlays: trickOneLead,
            yourHand: [aceOfHearts, fourOfHearts],
            completedTricks: []
        )
    }

    public var isFinished: Bool {
        phase == .completeWonBoth || phase == .completeSplit
    }

    public var partnershipWonBoth: Bool {
        phase == .completeWonBoth
    }

    public var headline: String {
        switch phase {
        case .trickOneChoice:
            return "Grandpa called the Ace. You're his partner."
        case .trickTwoAfterGrandpaWon:
            return "Grandpa took the first trick."
        case .trickTwoAfterYouWon:
            return "You took the first trick."
        case .completeWonBoth:
            return "You got both tricks!"
        case .completeSplit:
            return "One trick each."
        }
    }

    public var promptText: String {
        switch phase {
        case .trickOneChoice:
            return "Can you win both tricks together? Hearts are trump — highest heart wins."
        case .trickTwoAfterGrandpaWon:
            return "Grandpa led the 9♥ and Frank's Queen is high. Your play to close it out."
        case .trickTwoAfterYouWon:
            return "You lead the last trick. Only the 4♥ is left in your hand."
        case .completeWonBoth:
            return "You let Grandpa's King stand on trick one, and your Ace took the last trick."
        case .completeSplit:
            return "Your Ace beat your partner's King on trick one, so Frank's Queen took the last trick."
        }
    }

    public var actionButtonTitle: String {
        partnershipWonBoth ? "Deal Again" : "Try the Other Card"
    }

    /// Plays a card from `yourHand` and returns the next state. Returns `nil` if the card isn't legal now.
    public func playing(_ card: PracticeCard) -> PracticePitchState? {
        guard yourHand.contains(card) else { return nil }

        switch phase {
        case .trickOneChoice:
            let trickOnePlays = Self.trickOneLead + [PracticeTrickPlay(seat: .you, card: card)]
            if card == Self.fourOfHearts {
                let recap1 = PracticeTrickRecap(trickNumber: 1, plays: trickOnePlays, winner: .grandpa)
                return PracticePitchState(
                    phase: .trickTwoAfterGrandpaWon,
                    tablePlays: Self.trickTwoFollowUps,
                    yourHand: [Self.aceOfHearts],
                    completedTricks: [recap1]
                )
            } else if card == Self.aceOfHearts {
                let recap1 = PracticeTrickRecap(trickNumber: 1, plays: trickOnePlays, winner: .you)
                return PracticePitchState(
                    phase: .trickTwoAfterYouWon,
                    tablePlays: [],
                    yourHand: [Self.fourOfHearts],
                    completedTricks: [recap1]
                )
            }
            return nil

        case .trickTwoAfterGrandpaWon:
            guard card == Self.aceOfHearts else { return nil }
            let trickTwoPlays = Self.trickTwoFollowUps + [PracticeTrickPlay(seat: .you, card: card)]
            let recap2 = PracticeTrickRecap(trickNumber: 2, plays: trickTwoPlays, winner: .you)
            return PracticePitchState(
                phase: .completeWonBoth,
                tablePlays: trickTwoPlays,
                yourHand: [],
                completedTricks: completedTricks + [recap2]
            )

        case .trickTwoAfterYouWon:
            guard card == Self.fourOfHearts else { return nil }
            let trickTwoPlays = [PracticeTrickPlay(seat: .you, card: card)] + Self.trickTwoFollowUps
            let recap2 = PracticeTrickRecap(trickNumber: 2, plays: trickTwoPlays, winner: .frank)
            return PracticePitchState(
                phase: .completeSplit,
                tablePlays: trickTwoPlays,
                yourHand: [],
                completedTricks: completedTricks + [recap2]
            )

        case .completeWonBoth, .completeSplit:
            return nil
        }
    }

    public func playedCard(for seat: PracticeSeat) -> PracticeCard? {
        tablePlays.first(where: { $0.seat == seat })?.card
    }
}
