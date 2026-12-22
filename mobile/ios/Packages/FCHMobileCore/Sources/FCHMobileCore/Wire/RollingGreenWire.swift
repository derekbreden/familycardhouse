import Foundation

// MARK: - Rolling Green Shuffle Client-Side Rules & Validation (1:1 with Rust engine)

public enum RollingGreenMeldKind: String, Codable, Equatable, Sendable {
    case set
    case run
}

public struct RollingGreenValidatedGroup: Equatable, Sendable {
    public let kind: RollingGreenMeldKind
    public let orderedCards: [WireCard]

    public init(kind: RollingGreenMeldKind, orderedCards: [WireCard]) {
        self.kind = kind
        self.orderedCards = orderedCards
    }
}

public enum RollingGreenValidation {
    public static let minRoundRank = 3
    public static let maxRoundRank = 13

    public static func roundName(for roundRank: Int) -> String {
        switch roundRank {
        case 3: return "Threes"
        case 4: return "Fours"
        case 5: return "Fives"
        case 6: return "Sixes"
        case 7: return "Sevens"
        case 8: return "Eights"
        case 9: return "Nines"
        case 10: return "Tens"
        case 11: return "Jacks"
        case 12: return "Queens"
        case 13: return "Kings"
        default: return "Round"
        }
    }

    public static func roundMultiplier(for roundRank: Int) -> Int {
        switch roundRank {
        case 12: return 2
        case 13: return 3
        default: return 1
        }
    }

    public static func isWild(_ card: WireCard, roundRank: Int) -> Bool {
        if card.joker != nil { return true }
        return card.rank?.orderAceLow == roundRank
    }

    /// Penalty value of a card left in hand at round end:
    /// Wilds (Jokers + current round rank) = 50, Ace = 1, 2–10 = face value, J/Q/K = 10.
    public static func cardPenalty(_ card: WireCard, roundRank: Int) -> Int {
        if isWild(card, roundRank: roundRank) {
            return 50
        }
        guard let rank = card.rank else { return 50 }
        return min(rank.orderAceLow, 10)
    }

    /// Total penalty for a remaining hand including Queens ×2 and Kings ×3 multipliers.
    public static func handPenalty(_ hand: [WireCard], roundRank: Int) -> Int {
        let base = hand.reduce(0) { $0 + cardPenalty($1, roundRank: roundRank) }
        return base * roundMultiplier(for: roundRank)
    }

    /// Validates a 3+ card group: either 3+ of one rank (repeated suits allowed across decks),
    /// or 3+ consecutive cards of one suit with Ace running low only (`A-2-3`, never `Q-K-A`).
    /// Returns canonical display order when valid.
    public static func validateGroup(cards: [WireCard], roundRank: Int) -> RollingGreenValidatedGroup? {
        guard cards.count >= 3 else { return nil }
        var seenIDs = Set<UInt32>()
        seenIDs.reserveCapacity(cards.count)
        for card in cards {
            guard seenIDs.insert(card.id).inserted else { return nil }
        }

        let fixed = cards.filter { !isWild($0, roundRank: roundRank) }
        var wilds = cards.filter { isWild($0, roundRank: roundRank) }

        // 1. Set: 3+ of one rank (all-wild is also legal).
        if fixed.isEmpty || fixed.allSatisfy({ $0.rank == fixed[0].rank }) {
            return RollingGreenValidatedGroup(kind: .set, orderedCards: cards)
        }

        // 2. Straight flush (run in one suit), Ace low only (A=1..K=13).
        guard cards.count <= 13,
              let suit = fixed[0].suit,
              fixed.allSatisfy({ $0.suit == suit })
        else {
            return nil
        }

        var byRank: [Int: WireCard] = [:]
        byRank.reserveCapacity(fixed.count)
        for card in fixed {
            guard let num = card.rank?.orderAceLow, byRank[num] == nil else {
                return nil
            }
            byRank[num] = card
        }

        guard let lo = byRank.keys.min(),
              let hi = byRank.keys.max(),
              (hi - lo) < cards.count
        else {
            return nil
        }

        let start = min(lo, max(1, 14 - cards.count))
        var ordered: [WireCard] = []
        ordered.reserveCapacity(cards.count)
        for offset in 0..<cards.count {
            let slot = start + offset
            if let natural = byRank.removeValue(forKey: slot) {
                ordered.append(natural)
            } else if !wilds.isEmpty {
                ordered.append(wilds.removeFirst())
            } else {
                return nil
            }
        }
        return RollingGreenValidatedGroup(kind: .run, orderedCards: ordered)
    }

    /// Detects an invalid same-suit selection containing both an Ace and a King so the UI
    /// can gently remind the player: "The ace goes before the two."
    public static func isAceHighAttempt(cards: [WireCard], roundRank: Int) -> Bool {
        guard cards.count >= 3, validateGroup(cards: cards, roundRank: roundRank) == nil else {
            return false
        }
        let fixed = cards.filter { !isWild($0, roundRank: roundRank) }
        guard fixed.count >= 2,
              let suit = fixed[0].suit,
              fixed.allSatisfy({ $0.suit == suit })
        else {
            return false
        }
        let hasAce = fixed.contains { $0.rank == .ace }
        let hasKing = fixed.contains { $0.rank == .king }
        return hasAce && hasKing
    }
}

// MARK: - Rolling Green Shuffle Typed Seat State

public struct RollingGreenRulesWire: Codable, Equatable, Sendable {
    public let deckCount: Int
    public let includeJokers: Bool
    public let drawOnKnock: Bool

    public enum CodingKeys: String, CodingKey {
        case deckCount = "deck_count"
        case includeJokers = "include_jokers"
        case drawOnKnock = "draw_on_knock"
    }

    public init(deckCount: Int = 4, includeJokers: Bool = true, drawOnKnock: Bool = false) {
        self.deckCount = deckCount
        self.includeJokers = includeJokers
        self.drawOnKnock = drawOnKnock
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        deckCount = try c.decodeIfPresent(Int.self, forKey: .deckCount) ?? 4
        includeJokers = try c.decodeIfPresent(Bool.self, forKey: .includeJokers) ?? true
        drawOnKnock = try c.decodeIfPresent(Bool.self, forKey: .drawOnKnock) ?? false
    }
}

public struct RollingGreenCircleCardWire: Codable, Equatable, Identifiable, Sendable {
    public let id: UInt32
    public let deckIndex: UInt8
    public let ringAngle: Double
    public let ringRadius: Double
    public let tilt: Double
    public let x: Double
    public let y: Double
    public let angle: Double
    public let zOrder: UInt64

    public enum CodingKeys: String, CodingKey {
        case id, tilt, x, y, angle
        case deckIndex = "deck_index"
        case ringAngle = "ring_angle"
        case ringRadius = "ring_radius"
        case zOrder = "z_order"
    }

    public init(
        id: UInt32,
        deckIndex: UInt8 = 0,
        ringAngle: Double = 0,
        ringRadius: Double = 1.0,
        tilt: Double = 0,
        x: Double = 0,
        y: Double = 0,
        angle: Double? = nil,
        zOrder: UInt64 = 0
    ) {
        self.id = id
        self.deckIndex = deckIndex
        self.ringAngle = ringAngle
        self.ringRadius = ringRadius
        self.tilt = tilt
        self.x = x
        self.y = y
        self.angle = angle ?? tilt
        self.zOrder = zOrder
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UInt32.self, forKey: .id)
        deckIndex = try c.decodeIfPresent(UInt8.self, forKey: .deckIndex) ?? 0
        x = try c.decodeIfPresent(Double.self, forKey: .x) ?? 0
        y = try c.decodeIfPresent(Double.self, forKey: .y) ?? 0
        let decodedAngle = try c.decodeIfPresent(Double.self, forKey: .angle) ?? 0
        ringAngle = try c.decodeIfPresent(Double.self, forKey: .ringAngle) ?? atan2(y, x)
        ringRadius = try c.decodeIfPresent(Double.self, forKey: .ringRadius) ?? max(0.84, min(1.16, hypot(x, y)))
        tilt = try c.decodeIfPresent(Double.self, forKey: .tilt) ?? decodedAngle
        angle = decodedAngle
        zOrder = try c.decodeIfPresent(UInt64.self, forKey: .zOrder) ?? 0
    }
}

public struct RollingGreenWashPushResidueWire: Codable, Equatable, Sendable {
    public let seatID: String
    public let x: Double
    public let y: Double
    public let dx: Double
    public let dy: Double
    public let seq: UInt64

    public enum CodingKeys: String, CodingKey {
        case x, y, dx, dy, seq
        case seatID = "seat_id"
    }
}

public struct RollingGreenPlayerWire: Codable, Equatable, Identifiable, Sendable {
    public let seatID: String
    public let handCount: Int
    public let handBacks: [UInt8]
    public let washPushes: Int
    public let score: Int
    public let knocked: Bool
    public let isDealer: Bool
    public let doneLastTurn: Bool

    public var id: String { seatID }

    public enum CodingKeys: String, CodingKey {
        case seatID = "seat_id"
        case handCount = "hand_count"
        case handBacks = "hand_backs"
        case washPushes = "wash_pushes"
        case score
        case knocked
        case isDealer = "is_dealer"
        case doneLastTurn = "done_last_turn"
    }

    public init(
        seatID: String,
        handCount: Int,
        handBacks: [UInt8] = [],
        washPushes: Int = 0,
        score: Int = 0,
        knocked: Bool = false,
        isDealer: Bool = false,
        doneLastTurn: Bool = false
    ) {
        self.seatID = seatID
        self.handCount = handCount
        self.handBacks = handBacks
        self.washPushes = washPushes
        self.score = score
        self.knocked = knocked
        self.isDealer = isDealer
        self.doneLastTurn = doneLastTurn
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        seatID = try c.decode(String.self, forKey: .seatID)
        handCount = try c.decodeIfPresent(Int.self, forKey: .handCount) ?? 0
        handBacks = try c.decodeIfPresent([UInt8].self, forKey: .handBacks) ?? []
        washPushes = try c.decodeIfPresent(Int.self, forKey: .washPushes) ?? 0
        score = try c.decodeIfPresent(Int.self, forKey: .score) ?? 0
        knocked = try c.decodeIfPresent(Bool.self, forKey: .knocked) ?? false
        isDealer = try c.decodeIfPresent(Bool.self, forKey: .isDealer) ?? false
        doneLastTurn = try c.decodeIfPresent(Bool.self, forKey: .doneLastTurn) ?? false
    }
}

public struct RollingGreenMeldWire: Codable, Equatable, Identifiable, Sendable {
    public let id: UInt64
    public let ownerSeat: String
    public let kind: String
    public let shared: Bool
    public let cards: [WireCard]

    public enum CodingKeys: String, CodingKey {
        case id, kind, shared, cards
        case ownerSeat = "owner_seat"
    }

    public init(id: UInt64, ownerSeat: String, kind: String = "set", shared: Bool = false, cards: [WireCard]) {
        self.id = id
        self.ownerSeat = ownerSeat
        self.kind = kind
        self.shared = shared
        self.cards = cards
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UInt64.self, forKey: .id)
        ownerSeat = try c.decode(String.self, forKey: .ownerSeat)
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "set"
        shared = try c.decodeIfPresent(Bool.self, forKey: .shared) ?? false
        cards = try c.decode([WireCard].self, forKey: .cards)
    }
}

public struct RollingGreenLastActionWire: Codable, Equatable, Sendable {
    public let seq: UInt64
    public let seatID: String
    public let kind: String
    public let count: Int?
    public let card: WireCard?
    public let deckIndex: UInt8?
    public let fromAngle: Double?
    public let fromRadius: Double?

    public enum CodingKeys: String, CodingKey {
        case seq, kind, count, card
        case seatID = "seat_id"
        case deckIndex = "deck_index"
        case fromAngle = "from_angle"
        case fromRadius = "from_radius"
    }
}

public struct RollingGreenRoundSummaryWire: Codable, Equatable, Sendable {
    public let round: Int
    public let roundRank: Int
    public let roundName: String
    public let multiplier: Int
    public let knockedBy: String?
    public let endedBy: String
    public let wentOutSeat: String?
    public let roundScores: [String: Int]
    public let cumulativeScores: [String: Int]

    public enum CodingKeys: String, CodingKey {
        case round, multiplier
        case roundRank = "round_rank"
        case roundName = "round_name"
        case knockedBy = "knocked_by"
        case endedBy = "ended_by"
        case wentOutSeat = "went_out_seat"
        case roundScores = "round_scores"
        case cumulativeScores = "cumulative_scores"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        round = try c.decode(Int.self, forKey: .round)
        let rank = try c.decodeIfPresent(Int.self, forKey: .roundRank) ?? min(13, max(3, round + 2))
        roundRank = rank
        roundName = try c.decodeIfPresent(String.self, forKey: .roundName) ?? RollingGreenValidation.roundName(for: rank)
        multiplier = try c.decodeIfPresent(Int.self, forKey: .multiplier) ?? RollingGreenValidation.roundMultiplier(for: rank)
        knockedBy = try c.decodeIfPresent(String.self, forKey: .knockedBy)
        endedBy = try c.decode(String.self, forKey: .endedBy)
        wentOutSeat = try c.decodeIfPresent(String.self, forKey: .wentOutSeat)
        roundScores = try c.decode([String: Int].self, forKey: .roundScores)
        cumulativeScores = try c.decode([String: Int].self, forKey: .cumulativeScores)
    }
}

public struct RollingGreenLegalActions: Equatable, Sendable {
    public var pushWash: Bool = false
    public var quickWash: Bool = false
    public var startDeal: Bool = false
    public var drawFromCircle: Bool = false
    public var drawFromDiscard: Bool = false
    public var layDown: Bool = false
    public var knock: Bool = false
    public var discard: Bool = false
    public var endRound: Bool = false
    public var nextWash: Bool = false
    public var finishSession: Bool = false

    public static let empty = RollingGreenLegalActions()

    public static func parse(from legalJSON: JSONValue) -> RollingGreenLegalActions {
        let canLay = (legalJSON["lay_down"]?.boolValue ?? false) || (legalJSON["play_meld"]?.boolValue ?? false)
        return RollingGreenLegalActions(
            pushWash: legalJSON["push_wash"]?.boolValue ?? false,
            quickWash: legalJSON["quick_wash"]?.boolValue ?? false,
            startDeal: legalJSON["start_deal"]?.boolValue ?? false,
            drawFromCircle: legalJSON["draw_from_circle"]?.boolValue ?? false,
            drawFromDiscard: legalJSON["draw_from_discard"]?.boolValue ?? false,
            layDown: canLay,
            knock: legalJSON["knock"]?.boolValue ?? false,
            discard: legalJSON["discard"]?.boolValue ?? false,
            endRound: legalJSON["end_round"]?.boolValue ?? false,
            nextWash: legalJSON["next_wash"]?.boolValue ?? false,
            finishSession: legalJSON["finish_session"]?.boolValue ?? false
        )
    }
}

public struct RollingGreenSeatState: Codable, Equatable, Sendable {
    public let round: Int
    public let roundRank: Int
    public let roundName: String
    public let multiplier: Int
    public let rules: RollingGreenRulesWire
    public let dealerSeat: String
    public let turnSeat: String?
    public let turnStage: String
    public let knocker: String?
    public let isLastTurn: Bool
    public let passedSeats: [String]
    public let arenaRadius: Double
    public let washEnergy: Int
    public let circleCount: Int
    public let circle: [RollingGreenCircleCardWire]
    public let players: [RollingGreenPlayerWire]
    public let yourHand: [WireCard]
    public let drawnCardID: UInt32?
    public let melds: [RollingGreenMeldWire]
    public let discardCount: Int
    public let discardTop: WireCard?
    public let discardPreview: [WireCard]
    public let lastRoundSummary: RollingGreenRoundSummaryWire?
    public let roundHistory: [RollingGreenRoundSummaryWire]
    public let lastWashPush: RollingGreenWashPushResidueWire?
    public let lastAction: RollingGreenLastActionWire?
    public let lastEvent: String
    public let revealedHands: [String: [WireCard]]?
    public var legal: RollingGreenLegalActions = .empty

    public enum CodingKeys: String, CodingKey {
        case round, multiplier, rules, knocker, circle, players, melds
        case roundRank = "round_rank"
        case roundName = "round_name"
        case dealerSeat = "dealer_seat"
        case turnSeat = "turn_seat"
        case turnStage = "turn_stage"
        case isLastTurn = "is_last_turn"
        case passedSeats = "passed_seats"
        case arenaRadius = "arena_radius"
        case washEnergy = "wash_energy"
        case circleCount = "circle_count"
        case yourHand = "your_hand"
        case drawnCardID = "drawn_card_id"
        case discardCount = "discard_count"
        case discardTop = "discard_top"
        case discardPreview = "discard_preview"
        case lastRoundSummary = "last_round_summary"
        case roundHistory = "round_history"
        case lastWashPush = "last_wash_push"
        case lastAction = "last_action"
        case lastEvent = "last_event"
        case revealedHands = "revealed_hands"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        round = try c.decodeIfPresent(Int.self, forKey: .round) ?? 1
        let decodedRank = try c.decodeIfPresent(Int.self, forKey: .roundRank) ?? min(13, max(3, round + 2))
        roundRank = decodedRank
        roundName = try c.decodeIfPresent(String.self, forKey: .roundName) ?? RollingGreenValidation.roundName(for: decodedRank)
        multiplier = try c.decodeIfPresent(Int.self, forKey: .multiplier) ?? RollingGreenValidation.roundMultiplier(for: decodedRank)
        rules = try c.decodeIfPresent(RollingGreenRulesWire.self, forKey: .rules) ?? RollingGreenRulesWire()
        players = try c.decode([RollingGreenPlayerWire].self, forKey: .players)
        dealerSeat = try c.decodeIfPresent(String.self, forKey: .dealerSeat) ?? players.first(where: \.isDealer)?.seatID ?? ""
        turnSeat = try c.decodeIfPresent(String.self, forKey: .turnSeat)
        turnStage = try c.decodeIfPresent(String.self, forKey: .turnStage) ?? "wash"
        knocker = try c.decodeIfPresent(String.self, forKey: .knocker)
        isLastTurn = try c.decodeIfPresent(Bool.self, forKey: .isLastTurn) ?? false
        passedSeats = try c.decodeIfPresent([String].self, forKey: .passedSeats) ?? []
        arenaRadius = try c.decodeIfPresent(Double.self, forKey: .arenaRadius) ?? 1.0
        washEnergy = try c.decodeIfPresent(Int.self, forKey: .washEnergy) ?? 0
        circle = try c.decodeIfPresent([RollingGreenCircleCardWire].self, forKey: .circle) ?? []
        circleCount = try c.decodeIfPresent(Int.self, forKey: .circleCount) ?? circle.count
        yourHand = try c.decodeIfPresent([WireCard].self, forKey: .yourHand) ?? []
        drawnCardID = try c.decodeIfPresent(UInt32.self, forKey: .drawnCardID)
        melds = try c.decodeIfPresent([RollingGreenMeldWire].self, forKey: .melds) ?? []
        discardCount = try c.decodeIfPresent(Int.self, forKey: .discardCount) ?? 0
        discardTop = try c.decodeIfPresent(WireCard.self, forKey: .discardTop)
        discardPreview = try c.decodeIfPresent([WireCard].self, forKey: .discardPreview) ?? (discardTop.map { [$0] } ?? [])
        lastRoundSummary = try c.decodeIfPresent(RollingGreenRoundSummaryWire.self, forKey: .lastRoundSummary)
        roundHistory = try c.decodeIfPresent([RollingGreenRoundSummaryWire].self, forKey: .roundHistory) ?? (lastRoundSummary.map { [$0] } ?? [])
        lastWashPush = try c.decodeIfPresent(RollingGreenWashPushResidueWire.self, forKey: .lastWashPush)
        lastAction = try c.decodeIfPresent(RollingGreenLastActionWire.self, forKey: .lastAction)
        lastEvent = try c.decodeIfPresent(String.self, forKey: .lastEvent) ?? ""
        revealedHands = try c.decodeIfPresent([String: [WireCard]].self, forKey: .revealedHands)
        legal = .empty
    }
}

extension SeatViewSnapshot {
    public func rollingGreenState() -> RollingGreenSeatState? {
        guard kind == .rollingGreen, var parsed = try? state.decode(RollingGreenSeatState.self) else { return nil }
        parsed.legal = RollingGreenLegalActions.parse(from: legalActions)
        return parsed
    }
}
