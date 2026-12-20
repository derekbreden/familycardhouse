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

/// One card played to the center felt during a Pitch trick.
public struct PitchTrickPlay: Identifiable, Equatable, Hashable, Sendable {
    public let seat: PracticeSeat
    public let card: PitchCard

    public var id: String { "\(seat.rawValue)_\(card.id)" }

    public init(seat: PracticeSeat, card: PitchCard) {
        self.seat = seat
        self.card = card
    }
}

/// One scoring line in the 13-point 54-card Pitch hand breakdown.
public struct PitchPointAward: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let points: Int
    public let cardLabel: String
    public let toOurTeam: Bool

    public init(id: String, label: String, points: Int, cardLabel: String, toOurTeam: Bool) {
        self.id = id
        self.label = label
        self.points = points
        self.cardLabel = cardLabel
        self.toOurTeam = toOurTeam
    }
}

/// End-of-hand 13-point breakdown.
public struct PitchHandSummary: Equatable, Sendable {
    public let bid: Int
    public let ourTeamBid: Bool
    public let ourRawPoints: Int
    public let theirRawPoints: Int
    public let ourDelta: Int
    public let theirDelta: Int
    public let madeBid: Bool
    public let awards: [PitchPointAward]
}

/// Complete, playable 5-handed 13-point 54-card Pitch table engine for offline iPhone play.
public struct PitchTableState: Equatable, Sendable {
    public let handNumber: Int
    public let trump: PlayingSuit
    public let bid: Int
    public let bidder: PracticeSeat
    public let partner: PracticeSeat
    public let calledCard: PitchCard
    public let hands: [PracticeSeat: [PitchCard]]
    public let currentTrick: [PitchTrickPlay]
    public let leadSeat: PracticeSeat
    public let turnSeat: PracticeSeat
    public let trickNumber: Int
    public let lastTrickWinner: PracticeSeat?
    public let capturedCards: [PracticeSeat: [PitchCard]]
    public let tricksWonBySeat: [PracticeSeat: Int]
    public let ourMatchScore: Int
    public let theirMatchScore: Int
    public let summary: PitchHandSummary?

    public static let seatOrder: [PracticeSeat] = [.you, .may, .grandpa, .frank, .jo]

    public var isHandFinished: Bool { summary != nil }

    public var ourTeamSeats: Set<PracticeSeat> {
        [bidder, partner]
    }

    public func isOnOurTeam(_ seat: PracticeSeat) -> Bool {
        if ourTeamSeats.contains(.you) {
            return ourTeamSeats.contains(seat)
        }
        return !ourTeamSeats.contains(seat)
    }

    public var ourTricksWon: Int {
        Self.seatOrder.filter { isOnOurTeam($0) }.reduce(0) { $0 + (tricksWonBySeat[$1] ?? 0) }
    }

    public var theirTricksWon: Int {
        Self.seatOrder.filter { !isOnOurTeam($0) }.reduce(0) { $0 + (tricksWonBySeat[$1] ?? 0) }
    }

    public var yourHand: [PitchCard] {
        hands[.you] ?? []
    }

    public var ledSuit: PlayingSuit? {
        currentTrick.first?.card.effectiveSuit(trump: trump)
    }

    /// Legal cards for `seat` to play right now (in Pitch, follow led suit or play trump; anything if void).
    public func legalCards(for seat: PracticeSeat) -> [PitchCard] {
        let hand = hands[seat] ?? []
        guard !isHandFinished, seat == turnSeat else { return [] }
        guard let led = ledSuit else { return hand }

        let matching = hand.filter { $0.effectiveSuit(trump: trump) == led }
        if matching.isEmpty {
            return hand
        }
        // Standard Pitch rule: you may follow suit OR trump in at any time.
        if led == trump {
            return matching
        }
        let trumps = hand.filter { $0.isTrump(for: trump) }
        var allowed = matching
        for c in trumps where !allowed.contains(c) {
            allowed.append(c)
        }
        return allowed
    }

    public func isLegalToPlay(_ card: PitchCard, by seat: PracticeSeat = .you) -> Bool {
        legalCards(for: seat).contains(card)
    }

    public func playedCard(for seat: PracticeSeat) -> PitchCard? {
        currentTrick.first(where: { $0.seat == seat })?.card
    }

    public var statusCue: String {
        if let summary {
            if summary.ourTeamBid {
                return summary.madeBid
                    ? "Made the \(summary.bid) bid — +\(summary.ourDelta) points"
                    : "Set on \(summary.bid) — \(summary.ourDelta) points"
            } else {
                return summary.madeBid
                    ? "They made \(summary.bid) — you took +\(summary.ourDelta)"
                    : "Set them! You took +\(summary.ourDelta)"
            }
        }
        if currentTrick.count == 5, let winner = lastTrickWinner {
            return winner == .you ? "You took the trick" : "\(winner.defaultName) took the trick"
        }
        if turnSeat == .you {
            if currentTrick.isEmpty {
                return "Your lead"
            }
            if let led = ledSuit {
                let hasLed = yourHand.contains { $0.effectiveSuit(trump: trump) == led }
                if led == trump {
                    return hasLed ? "Follow \(trump.spokenName)" : "Play any card"
                }
                return hasLed ? "Follow \(led.spokenName), or trump" : "Play any card"
            }
            return "Your play"
        }
        return "\(turnSeat.defaultName)’s turn"
    }

    /// Hand 1 curated opening deal: exciting 6-card 5-handed Hearts hand where Grandpa bid 7
    /// and called your Ace of Hearts, so you sit straight down into Trick 1 with zero delay.
    public static var openingDeal: PitchTableState {
        let trump: PlayingSuit = .hearts
        let hands: [PracticeSeat: [PitchCard]] = [
            .you: [
                .standard(suit: .hearts, rank: 14),
                .standard(suit: .hearts, rank: 11),
                .highJoker,
                .standard(suit: .hearts, rank: 4),
                .standard(suit: .spades, rank: 13),
                .standard(suit: .clubs, rank: 10),
            ],
            .may: [
                .standard(suit: .hearts, rank: 10),
                .standard(suit: .hearts, rank: 6),
                .standard(suit: .spades, rank: 14),
                .standard(suit: .spades, rank: 9),
                .standard(suit: .clubs, rank: 12),
                .standard(suit: .diamonds, rank: 8),
            ],
            .grandpa: [
                .standard(suit: .hearts, rank: 13),
                .standard(suit: .diamonds, rank: 11), // Off-Jack!
                .standard(suit: .hearts, rank: 3),
                .standard(suit: .hearts, rank: 2),
                .standard(suit: .spades, rank: 7),
                .standard(suit: .clubs, rank: 14),
            ],
            .frank: [
                .standard(suit: .hearts, rank: 12),
                .lowJoker,
                .standard(suit: .diamonds, rank: 3), // Off-Three!
                .standard(suit: .spades, rank: 12),
                .standard(suit: .clubs, rank: 9),
                .standard(suit: .diamonds, rank: 10),
            ],
            .jo: [
                .standard(suit: .hearts, rank: 9),
                .standard(suit: .hearts, rank: 5),
                .standard(suit: .spades, rank: 10),
                .standard(suit: .clubs, rank: 13),
                .standard(suit: .diamonds, rank: 14),
                .standard(suit: .diamonds, rank: 7),
            ],
        ]
        // Grandpa leads King of Hearts on Trick 1, then Frank & Jo play, leaving the action right on You!
        var state = PitchTableState(
            handNumber: 1,
            trump: trump,
            bid: 7,
            bidder: .grandpa,
            partner: .you,
            calledCard: .standard(suit: .hearts, rank: 14),
            hands: hands,
            currentTrick: [],
            leadSeat: .grandpa,
            turnSeat: .grandpa,
            trickNumber: 1,
            lastTrickWinner: nil,
            capturedCards: Dictionary(uniqueKeysWithValues: Self.seatOrder.map { ($0, []) }),
            tricksWonBySeat: Dictionary(uniqueKeysWithValues: Self.seatOrder.map { ($0, 0) }),
            ourMatchScore: 0,
            theirMatchScore: 0,
            summary: nil
        )
        // Advance Grandpa -> Frank -> Jo so you open right onto an active trick awaiting your play.
        for _ in 0..<3 {
            if state.turnSeat != .you, let next = state.playBestAICard() {
                state = next
            }
        }
        return state
    }

    /// Deals a fresh, fairly shuffled 54-card 5-handed Pitch hand, preserving match scores.
    public static func dealFreshHand(
        handNumber: Int,
        ourMatchScore: Int,
        theirMatchScore: Int,
        seed: UInt64
    ) -> PitchTableState {
        var rng = SplitMix64(seed: seed == 0 ? 0x5EED_CAFE : seed)
        var deck = PitchCard.full54Deck
        for i in stride(from: deck.count - 1, through: 1, by: -1) {
            let j = Int(rng.next() % UInt64(i + 1))
            deck.swapAt(i, j)
        }

        var hands: [PracticeSeat: [PitchCard]] = [:]
        for (idx, seat) in Self.seatOrder.enumerated() {
            hands[seat] = Array(deck[(idx * 6)..<(idx * 6 + 6)])
        }

        // Choose strongest natural trump suit for the alternating bidder (You on even hands, Grandpa on odd).
        let bidder: PracticeSeat = (handNumber % 2 == 0) ? .you : .grandpa
        let bidderHand = hands[bidder] ?? []
        let trump = PlayingSuit.allCases.max { a, b in
            let sa = bidderHand.filter { $0.isTrump(for: a) }.count
            let sb = bidderHand.filter { $0.isTrump(for: b) }.count
            return sa < sb
        } ?? .hearts

        // Bidder calls the highest missing trump card held by another seated player.
        let orderedTrumps: [PitchCard] = [
            .standard(suit: trump, rank: 14),
            .standard(suit: trump, rank: 13),
            .standard(suit: trump, rank: 12),
            .standard(suit: trump, rank: 11),
            .standard(suit: PitchCard.offSuit(for: trump), rank: 11),
            .highJoker,
            .lowJoker,
        ]
        var partner: PracticeSeat = (bidder == .you) ? .grandpa : .you
        var calledCard: PitchCard = .standard(suit: trump, rank: 14)
        for candidate in orderedTrumps {
            if !bidderHand.contains(candidate),
               let holder = Self.seatOrder.first(where: { $0 != bidder && (hands[$0]?.contains(candidate) ?? false) }) {
                partner = holder
                calledCard = candidate
                break
            }
        }

        let trumpCount = bidderHand.filter { $0.isTrump(for: trump) }.count
        let bid = min(10, max(6, 5 + trumpCount))

        return PitchTableState(
            handNumber: handNumber,
            trump: trump,
            bid: bid,
            bidder: bidder,
            partner: partner,
            calledCard: calledCard,
            hands: hands,
            currentTrick: [],
            leadSeat: bidder,
            turnSeat: bidder,
            trickNumber: 1,
            lastTrickWinner: nil,
            capturedCards: Dictionary(uniqueKeysWithValues: Self.seatOrder.map { ($0, []) }),
            tricksWonBySeat: Dictionary(uniqueKeysWithValues: Self.seatOrder.map { ($0, 0) }),
            ourMatchScore: ourMatchScore,
            theirMatchScore: theirMatchScore,
            summary: nil
        )
    }

    /// Plays one legal card for the current `turnSeat`. If it is the 5th card in the trick,
    /// records `lastTrickWinner` and holds the 5 cards on the felt until `collectCompletedTrick()` is called.
    public func playing(_ card: PitchCard) -> PitchTableState? {
        guard !isHandFinished, currentTrick.count < 5 else { return nil }
        guard isLegalToPlay(card, by: turnSeat) else { return nil }

        var nextHands = hands
        nextHands[turnSeat]?.removeAll(where: { $0 == card })

        let nextTrick = currentTrick + [PitchTrickPlay(seat: turnSeat, card: card)]
        let isTrickComplete = nextTrick.count == 5
        let winner = isTrickComplete ? Self.trickWinner(plays: nextTrick, trump: trump) : nil
        let nextTurn = isTrickComplete ? (winner ?? turnSeat) : Self.nextSeat(after: turnSeat)

        return PitchTableState(
            handNumber: handNumber,
            trump: trump,
            bid: bid,
            bidder: bidder,
            partner: partner,
            calledCard: calledCard,
            hands: nextHands,
            currentTrick: nextTrick,
            leadSeat: leadSeat,
            turnSeat: nextTurn,
            trickNumber: trickNumber,
            lastTrickWinner: winner,
            capturedCards: capturedCards,
            tricksWonBySeat: tricksWonBySeat,
            ourMatchScore: ourMatchScore,
            theirMatchScore: theirMatchScore,
            summary: nil
        )
    }

    /// Clears a completed 5-card trick into the winner's pile and either starts the next trick or scores the hand.
    public func collectCompletedTrick() -> PitchTableState {
        guard currentTrick.count == 5, let winner = lastTrickWinner else { return self }

        var nextCaptured = capturedCards
        nextCaptured[winner, default: []].append(contentsOf: currentTrick.map(\.card))

        var nextTricksWon = tricksWonBySeat
        nextTricksWon[winner, default: 0] += 1

        let handOver = trickNumber >= 6 || (hands[.you]?.isEmpty ?? true)
        if handOver {
            let summary = Self.scoreHand(
                trump: trump,
                bid: bid,
                ourTeamBid: ourTeamSeats.contains(.you),
                isOnOurTeam: { self.isOnOurTeam($0) },
                captured: nextCaptured
            )
            return PitchTableState(
                handNumber: handNumber,
                trump: trump,
                bid: bid,
                bidder: bidder,
                partner: partner,
                calledCard: calledCard,
                hands: hands,
                currentTrick: [],
                leadSeat: winner,
                turnSeat: winner,
                trickNumber: trickNumber,
                lastTrickWinner: winner,
                capturedCards: nextCaptured,
                tricksWonBySeat: nextTricksWon,
                ourMatchScore: ourMatchScore + summary.ourDelta,
                theirMatchScore: theirMatchScore + summary.theirDelta,
                summary: summary
            )
        }

        return PitchTableState(
            handNumber: handNumber,
            trump: trump,
            bid: bid,
            bidder: bidder,
            partner: partner,
            calledCard: calledCard,
            hands: hands,
            currentTrick: [],
            leadSeat: winner,
            turnSeat: winner,
            trickNumber: trickNumber + 1,
            lastTrickWinner: winner,
            capturedCards: nextCaptured,
            tricksWonBySeat: nextTricksWon,
            ourMatchScore: ourMatchScore,
            theirMatchScore: theirMatchScore,
            summary: nil
        )
    }

    /// Smart, natural table AI choice for whichever non-human seat has the turn.
    public func playBestAICard() -> PitchTableState? {
        guard !isHandFinished, currentTrick.count < 5, turnSeat != .you else { return nil }
        let legal = legalCards(for: turnSeat)
        guard !legal.isEmpty else { return nil }

        let chosen: PitchCard
        if currentTrick.isEmpty {
            // Lead strongest trump or highest off-suit ace/king.
            chosen = legal.max { cardLeadPriority($0) < cardLeadPriority($1) } ?? legal[0]
        } else {
            let currentBest = Self.trickWinner(plays: currentTrick, trump: trump)
            let partnerWinning = sameTeam(turnSeat, currentBest)
            if partnerWinning {
                // Feed a safe point card or shed lowest non-point card.
                chosen = legal.min { shedPriority($0) < shedPriority($1) } ?? legal[0]
            } else {
                // Try to win with the cheapest winning card; otherwise duck with lowest non-point card.
                let winners = legal.filter { candidate in
                    Self.trickWinner(
                        plays: currentTrick + [PitchTrickPlay(seat: turnSeat, card: candidate)],
                        trump: trump
                    ) == turnSeat
                }
                if let cheapWin = winners.min(by: { powerRank($0) < powerRank($1) }) {
                    chosen = cheapWin
                } else {
                    chosen = legal.min { shedPriority($0) < shedPriority($1) } ?? legal[0]
                }
            }
        }
        return playing(chosen)
    }

    private func sameTeam(_ a: PracticeSeat, _ b: PracticeSeat) -> Bool {
        ourTeamSeats.contains(a) == ourTeamSeats.contains(b)
    }

    private func cardLeadPriority(_ card: PitchCard) -> Int {
        if let ts = card.trumpStrength(for: trump) {
            return 100 + ts
        }
        return card.rank ?? 0
    }

    private func powerRank(_ card: PitchCard) -> Int {
        if let ts = card.trumpStrength(for: trump) {
            return 100 + ts
        }
        return card.rank ?? 0
    }

    private func shedPriority(_ card: PitchCard) -> Int {
        // Avoid shedding 3-point threes, Jacks, Jokers, or high trump when losing a trick.
        if let ts = card.trumpStrength(for: trump) {
            let pointPenalty = (ts == 2 || ts == 3 || ts == 11 || ts == 12 || ts == 13 || ts == 14) ? 80 : 30
            return pointPenalty + ts
        }
        return (card.rank ?? 0) + (card.gamePointsValue * 2)
    }

    public static func nextSeat(after seat: PracticeSeat) -> PracticeSeat {
        guard let idx = seatOrder.firstIndex(of: seat) else { return .you }
        return seatOrder[(idx + 1) % seatOrder.count]
    }

    public static func trickWinner(plays: [PitchTrickPlay], trump: PlayingSuit) -> PracticeSeat {
        guard let first = plays.first else { return .you }
        let ledSuit = first.card.effectiveSuit(trump: trump)
        var best = first
        for play in plays.dropFirst() {
            let bestTrump = best.card.trumpStrength(for: trump)
            let candTrump = play.card.trumpStrength(for: trump)
            if let ct = candTrump {
                if let bt = bestTrump {
                    if ct > bt { best = play }
                } else {
                    best = play
                }
            } else if bestTrump == nil, play.card.effectiveSuit(trump: trump) == ledSuit {
                if (play.card.rank ?? 0) > (best.card.rank ?? 0) {
                    best = play
                }
            }
        }
        return best.seat
    }

    private static func scoreHand(
        trump: PlayingSuit,
        bid: Int,
        ourTeamBid: Bool,
        isOnOurTeam: (PracticeSeat) -> Bool,
        captured: [PracticeSeat: [PitchCard]]
    ) -> PitchHandSummary {
        var allPlayed: [(PitchCard, Bool)] = []
        for (seat, cards) in captured {
            let ours = isOnOurTeam(seat)
            for c in cards {
                allPlayed.append((c, ours))
            }
        }

        var awards: [PitchPointAward] = []

        // High & Low trump (among trump cards dealt/played)
        let trumps = allPlayed.compactMap { (card, ours) -> (PitchCard, Int, Bool)? in
            guard let s = card.trumpStrength(for: trump) else { return nil }
            return (card, s, ours)
        }
        if let high = trumps.max(by: { $0.1 < $1.1 }) {
            awards.append(PitchPointAward(id: "high", label: "High", points: 1, cardLabel: high.0.shortLabel, toOurTeam: high.2))
        }
        if let low = trumps.min(by: { $0.1 < $1.1 }) {
            awards.append(PitchPointAward(id: "low", label: "Low", points: 1, cardLabel: low.0.shortLabel, toOurTeam: low.2))
        }

        let off = PitchCard.offSuit(for: trump)
        let pointCards: [(String, String, PitchCard, Int)] = [
            ("jack", "Jack", .standard(suit: trump, rank: 11), 1),
            ("offjack", "Off-Jack", .standard(suit: off, rank: 11), 1),
            ("hijoker", "High Joker", .highJoker, 1),
            ("lojoker", "Low Joker", .lowJoker, 1),
            ("three", "Trump Three", .standard(suit: trump, rank: 3), 3),
            ("offthree", "Off-Three", .standard(suit: off, rank: 3), 3),
        ]
        for (id, label, target, pts) in pointCards {
            if let hit = allPlayed.first(where: { $0.0 == target }) {
                awards.append(PitchPointAward(id: id, label: label, points: pts, cardLabel: target.shortLabel, toOurTeam: hit.1))
            }
        }

        // Game point (10s=10, A=4, K=3, Q=2, J=1)
        let ourGame = allPlayed.filter(\.1).reduce(0) { $0 + $1.0.gamePointsValue }
        let theirGame = allPlayed.filter { !$0.1 }.reduce(0) { $0 + $1.0.gamePointsValue }
        if ourGame != theirGame {
            let ours = ourGame > theirGame
            awards.append(PitchPointAward(
                id: "game",
                label: "Game",
                points: 1,
                cardLabel: "\(ours ? ourGame : theirGame)–\(ours ? theirGame : ourGame)",
                toOurTeam: ours
            ))
        }

        let ourRaw = awards.filter(\.toOurTeam).reduce(0) { $0 + $1.points }
        let theirRaw = awards.filter { !$0.toOurTeam }.reduce(0) { $0 + $1.points }

        let madeBid = ourTeamBid ? (ourRaw >= bid) : (theirRaw >= bid)
        let ourDelta = ourTeamBid ? (madeBid ? ourRaw : -bid) : ourRaw
        let theirDelta = ourTeamBid ? theirRaw : (madeBid ? theirRaw : -bid)

        return PitchHandSummary(
            bid: bid,
            ourTeamBid: ourTeamBid,
            ourRawPoints: ourRaw,
            theirRawPoints: theirRaw,
            ourDelta: ourDelta,
            theirDelta: theirDelta,
            madeBid: madeBid,
            awards: awards
        )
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
