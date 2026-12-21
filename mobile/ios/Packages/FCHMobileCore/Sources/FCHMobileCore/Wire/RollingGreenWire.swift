import Foundation

// MARK: - Rolling Green Shuffle Typed Seat State

public struct RollingGreenRulesWire: Codable, Equatable, Sendable {
    public let deckCount: Int
    public let includeJokers: Bool
    public let handSize: Int
    public let washEnergyTarget: Int
    public let turnBasedPlay: Bool
    public let targetScore: Int?

    public enum CodingKeys: String, CodingKey {
        case deckCount = "deck_count"
        case includeJokers = "include_jokers"
        case handSize = "hand_size"
        case washEnergyTarget = "wash_energy_target"
        case turnBasedPlay = "turn_based_play"
        case targetScore = "target_score"
    }
}

public struct RollingGreenCircleCardWire: Codable, Equatable, Identifiable, Sendable {
    public let id: UInt32
    public let deckIndex: UInt8
    public let x: Double
    public let y: Double
    public let angle: Double
    public let zOrder: UInt64

    public enum CodingKeys: String, CodingKey {
        case id, x, y, angle
        case deckIndex = "deck_index"
        case zOrder = "z_order"
    }

    public init(id: UInt32, deckIndex: UInt8 = 0, x: Double, y: Double, angle: Double, zOrder: UInt64) {
        self.id = id
        self.deckIndex = deckIndex
        self.x = x
        self.y = y
        self.angle = angle
        self.zOrder = zOrder
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UInt32.self, forKey: .id)
        deckIndex = try c.decodeIfPresent(UInt8.self, forKey: .deckIndex) ?? 0
        x = try c.decode(Double.self, forKey: .x)
        y = try c.decode(Double.self, forKey: .y)
        angle = try c.decode(Double.self, forKey: .angle)
        zOrder = try c.decode(UInt64.self, forKey: .zOrder)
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
    public let capturedCount: Int
    public let washPushes: Int
    public let score: Int

    public var id: String { seatID }

    public enum CodingKeys: String, CodingKey {
        case seatID = "seat_id"
        case handCount = "hand_count"
        case capturedCount = "captured_count"
        case washPushes = "wash_pushes"
        case score
    }
}

public struct RollingGreenMeldWire: Codable, Equatable, Identifiable, Sendable {
    public let id: UInt64
    public let ownerSeat: String
    public let shared: Bool
    public let cards: [WireCard]

    public enum CodingKeys: String, CodingKey {
        case id, shared, cards
        case ownerSeat = "owner_seat"
    }
}

public struct RollingGreenCenterCardWire: Codable, Equatable, Identifiable, Sendable {
    public let card: WireCard
    public let playedBy: String

    public var id: UInt32 { card.id }

    public enum CodingKeys: String, CodingKey {
        case card
        case playedBy = "played_by"
    }
}

public struct RollingGreenRoundSummaryWire: Codable, Equatable, Sendable {
    public let round: Int
    public let endedBy: String
    public let wentOutSeat: String?
    public let roundScores: [String: Int]
    public let cumulativeScores: [String: Int]

    public enum CodingKeys: String, CodingKey {
        case round
        case endedBy = "ended_by"
        case wentOutSeat = "went_out_seat"
        case roundScores = "round_scores"
        case cumulativeScores = "cumulative_scores"
    }
}

public struct RollingGreenLegalActions: Equatable, Sendable {
    public var pushWash: Bool = false
    public var quickWash: Bool = false
    public var startDeal: Bool = false
    public var drawFromCircle: Bool = false
    public var drawFromDiscard: Bool = false
    public var playMeld: Bool = false
    public var playToCenter: Bool = false
    public var claimCenter: Bool = false
    public var discard: Bool = false
    public var endRound: Bool = false
    public var nextWash: Bool = false
    public var finishSession: Bool = false

    public static let empty = RollingGreenLegalActions()

    public static func parse(from legalJSON: JSONValue) -> RollingGreenLegalActions {
        RollingGreenLegalActions(
            pushWash: legalJSON["push_wash"]?.boolValue ?? false,
            quickWash: legalJSON["quick_wash"]?.boolValue ?? false,
            startDeal: legalJSON["start_deal"]?.boolValue ?? false,
            drawFromCircle: legalJSON["draw_from_circle"]?.boolValue ?? false,
            drawFromDiscard: legalJSON["draw_from_discard"]?.boolValue ?? false,
            playMeld: legalJSON["play_meld"]?.boolValue ?? false,
            playToCenter: legalJSON["play_to_center"]?.boolValue ?? false,
            claimCenter: legalJSON["claim_center"]?.boolValue ?? false,
            discard: legalJSON["discard"]?.boolValue ?? false,
            endRound: legalJSON["end_round"]?.boolValue ?? false,
            nextWash: legalJSON["next_wash"]?.boolValue ?? false,
            finishSession: legalJSON["finish_session"]?.boolValue ?? false
        )
    }
}

public struct RollingGreenSeatState: Codable, Equatable, Sendable {
    public let round: Int
    public let rules: RollingGreenRulesWire
    public let arenaRadius: Double
    public let washEnergy: Int
    public let washEnergyTarget: Int
    public let circleCount: Int
    public let circle: [RollingGreenCircleCardWire]
    public let players: [RollingGreenPlayerWire]
    public let yourHand: [WireCard]
    public let melds: [RollingGreenMeldWire]
    public let centerCards: [RollingGreenCenterCardWire]
    public let discardCount: Int
    public let discardTop: WireCard?
    public let lastRoundSummary: RollingGreenRoundSummaryWire?
    public let roundHistory: [RollingGreenRoundSummaryWire]
    public let lastWashPush: RollingGreenWashPushResidueWire?
    public let lastEvent: String
    public let revealedHands: [String: [WireCard]]?
    public var legal: RollingGreenLegalActions = .empty

    public enum CodingKeys: String, CodingKey {
        case round, rules, circle, players, melds
        case arenaRadius = "arena_radius"
        case washEnergy = "wash_energy"
        case washEnergyTarget = "wash_energy_target"
        case circleCount = "circle_count"
        case yourHand = "your_hand"
        case centerCards = "center_cards"
        case discardCount = "discard_count"
        case discardTop = "discard_top"
        case lastRoundSummary = "last_round_summary"
        case roundHistory = "round_history"
        case lastWashPush = "last_wash_push"
        case lastEvent = "last_event"
        case revealedHands = "revealed_hands"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        round = try c.decode(Int.self, forKey: .round)
        rules = try c.decode(RollingGreenRulesWire.self, forKey: .rules)
        arenaRadius = try c.decode(Double.self, forKey: .arenaRadius)
        washEnergy = try c.decode(Int.self, forKey: .washEnergy)
        washEnergyTarget = try c.decode(Int.self, forKey: .washEnergyTarget)
        circleCount = try c.decode(Int.self, forKey: .circleCount)
        circle = try c.decode([RollingGreenCircleCardWire].self, forKey: .circle)
        players = try c.decode([RollingGreenPlayerWire].self, forKey: .players)
        yourHand = try c.decodeIfPresent([WireCard].self, forKey: .yourHand) ?? []
        melds = try c.decode([RollingGreenMeldWire].self, forKey: .melds)
        centerCards = try c.decode([RollingGreenCenterCardWire].self, forKey: .centerCards)
        discardCount = try c.decode(Int.self, forKey: .discardCount)
        discardTop = try c.decodeIfPresent(WireCard.self, forKey: .discardTop)
        lastRoundSummary = try c.decodeIfPresent(RollingGreenRoundSummaryWire.self, forKey: .lastRoundSummary)
        roundHistory = try c.decodeIfPresent([RollingGreenRoundSummaryWire].self, forKey: .roundHistory) ?? (lastRoundSummary.map { [$0] } ?? [])
        lastWashPush = try c.decodeIfPresent(RollingGreenWashPushResidueWire.self, forKey: .lastWashPush)
        lastEvent = try c.decode(String.self, forKey: .lastEvent)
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
