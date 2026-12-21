import Foundation

// MARK: - Cribbage Typed Seat State

public struct CribbageRulesWire: Codable, Equatable, Sendable {
    public let targetScore: Int
    public let scoringMode: String
    public let enableSkunkTracking: Bool

    public enum CodingKeys: String, CodingKey {
        case targetScore = "target_score"
        case scoringMode = "scoring_mode"
        case enableSkunkTracking = "enable_skunk_tracking"
    }
}

public struct CribbagePegTrackWire: Codable, Equatable, Identifiable, Sendable {
    public let teamID: String
    public let members: [String]
    public let frontPeg: Int
    public let backPeg: Int
    public let skunkStatus: String

    public var id: String { teamID }

    public enum CodingKeys: String, CodingKey {
        case members
        case teamID = "team_id"
        case frontPeg = "front_peg"
        case backPeg = "back_peg"
        case skunkStatus = "skunk_status"
    }
}

public struct CribbageCutRecordWire: Codable, Equatable, Sendable {
    public let seat: String
    public let card: WireCard
}

public struct CribbagePegPlayCardWire: Codable, Equatable, Identifiable, Sendable {
    public let seat: String
    public let card: WireCard

    public var id: String { "\(seat)_\(card.id)" }
}

public struct CribbagePegPlayRecordWire: Codable, Equatable, Sendable {
    public let seat: String
    public let card: WireCard
    public let runningCount: Int
    public let pointsScored: Int
    public let reasons: [String]

    public enum CodingKeys: String, CodingKey {
        case seat, card, reasons
        case runningCount = "running_count"
        case pointsScored = "points_scored"
    }
}

public struct CribbageLastPeggingSequenceWire: Codable, Equatable, Sendable {
    public let plays: [CribbagePegPlayCardWire]
    public let count: Int
    public let winnerSeat: String
    public let points: Int
    public let reasons: [String]

    public enum CodingKeys: String, CodingKey {
        case plays, count, points, reasons
        case winnerSeat = "winner_seat"
    }
}

public struct CribbageHisHeelsEventWire: Codable, Equatable, Sendable {
    public let dealer: String
    public let starter: WireCard
    public let points: Int
}

public struct CribbageScoreItemWire: Codable, Equatable, Sendable {
    public let category: String
    public let points: Int
    public let label: String
    public let cardIDs: [UInt32]

    public enum CodingKeys: String, CodingKey {
        case category, points, label
        case cardIDs = "card_ids"
    }
}

public struct CribbageHandScoreWire: Codable, Equatable, Sendable {
    public let total: Int
    public let items: [CribbageScoreItemWire]
    public let breakdown: [String]
}

public struct CribbageCurrentShowWire: Codable, Equatable, Sendable {
    public let owner: String
    public let isCrib: Bool
    public let cards: [WireCard]?
    public let claimedPoints: Int?

    public enum CodingKeys: String, CodingKey {
        case owner, cards
        case isCrib = "is_crib"
        case claimedPoints = "claimed_points"
    }
}

public struct CribbageScoredShowWire: Codable, Equatable, Sendable {
    public let owner: String
    public let isCrib: Bool
    public let cards: [WireCard]
    public let starter: WireCard
    public let score: CribbageHandScoreWire
    public let awardedPoints: Int
    public let claimedPoints: Int?
    public let mugginsBy: String?
    public let mugginsPoints: Int

    public enum CodingKeys: String, CodingKey {
        case owner, cards, starter, score
        case isCrib = "is_crib"
        case awardedPoints = "awarded_points"
        case claimedPoints = "claimed_points"
        case mugginsBy = "muggins_by"
        case mugginsPoints = "muggins_points"
    }
}

public struct CribbagePegEventWire: Codable, Equatable, Sendable {
    public let teamID: String
    public let seat: String
    public let points: Int
    public let fromScore: Int
    public let toScore: Int
    public let reason: String

    public enum CodingKeys: String, CodingKey {
        case seat, points, reason
        case teamID = "team_id"
        case fromScore = "from_score"
        case toScore = "to_score"
    }
}

public struct CribbageLegalActions: Equatable, Sendable {
    public var actions: [String] = []
    public var canCutForDealer: Bool = false
    public var canDiscard: Bool = false
    public var requiredDiscards: Int = 0
    public var canCutStarter: Bool = false
    public var playableCardIDs: [UInt32] = []
    public var canGo: Bool = false
    public var canAdvanceShow: Bool = false
    public var canClaimCount: Bool = false
    public var canAcceptCount: Bool = false
    public var canMuggins: Bool = false
    public var canNextHand: Bool = false

    public static let empty = CribbageLegalActions()

    public static func parse(from legalJSON: JSONValue) -> CribbageLegalActions {
        CribbageLegalActions(
            actions: (legalJSON["actions"]?.arrayValue ?? []).compactMap(\.stringValue),
            canCutForDealer: legalJSON["can_cut_for_dealer"]?.boolValue ?? false,
            canDiscard: legalJSON["can_discard"]?.boolValue ?? false,
            requiredDiscards: legalJSON["required_discards"]?.intValue ?? 0,
            canCutStarter: legalJSON["can_cut_starter"]?.boolValue ?? false,
            playableCardIDs: (legalJSON["playable_card_ids"]?.arrayValue ?? []).compactMap(\.uint32Value),
            canGo: legalJSON["can_go"]?.boolValue ?? false,
            canAdvanceShow: legalJSON["can_advance_show"]?.boolValue ?? false,
            canClaimCount: legalJSON["can_claim_count"]?.boolValue ?? false,
            canAcceptCount: legalJSON["can_accept_count"]?.boolValue ?? false,
            canMuggins: legalJSON["can_muggins"]?.boolValue ?? false,
            canNextHand: legalJSON["can_next_hand"]?.boolValue ?? false
        )
    }
}

public struct CribbageSeatState: Codable, Equatable, Sendable {
    public let rules: CribbageRulesWire
    public let seats: [String]
    public let tracks: [CribbagePegTrackWire]
    public let handNumber: Int
    public let dealer: String?
    public let deckCount: Int
    public let cribCount: Int
    public let starter: WireCard?
    public let myHand: [WireCard]
    public let handCounts: [String: Int]
    public let discarded: [String: Bool]
    public let currentCuts: [CribbageCutRecordWire]
    public let lastCutResult: [CribbageCutRecordWire]
    public let runningCount: Int
    public let peggingPile: [CribbagePegPlayCardWire]
    public let peggingLog: [CribbagePegPlayRecordWire]
    public let lastPeggingSequence: CribbageLastPeggingSequenceWire?
    public let hisHeelsEvent: CribbageHisHeelsEventWire?
    public let currentShow: CribbageCurrentShowWire?
    public let scoredShows: [CribbageScoredShowWire]
    public let recentPegEvents: [CribbagePegEventWire]
    public let winnerTeam: String?
    public var legal: CribbageLegalActions = .empty

    public enum CodingKeys: String, CodingKey {
        case rules, seats, tracks, dealer, starter, discarded
        case handNumber = "hand_number"
        case deckCount = "deck_count"
        case cribCount = "crib_count"
        case myHand = "my_hand"
        case handCounts = "hand_counts"
        case currentCuts = "current_cuts"
        case lastCutResult = "last_cut_result"
        case runningCount = "running_count"
        case peggingPile = "pegging_pile"
        case peggingLog = "pegging_log"
        case lastPeggingSequence = "last_pegging_sequence"
        case hisHeelsEvent = "his_heels_event"
        case currentShow = "current_show"
        case scoredShows = "scored_shows"
        case recentPegEvents = "recent_peg_events"
        case winnerTeam = "winner_team"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rules = try c.decode(CribbageRulesWire.self, forKey: .rules)
        seats = try c.decode([String].self, forKey: .seats)
        tracks = try c.decode([CribbagePegTrackWire].self, forKey: .tracks)
        handNumber = try c.decode(Int.self, forKey: .handNumber)
        dealer = try c.decodeIfPresent(String.self, forKey: .dealer)
        deckCount = try c.decode(Int.self, forKey: .deckCount)
        cribCount = try c.decode(Int.self, forKey: .cribCount)
        starter = try c.decodeIfPresent(WireCard.self, forKey: .starter)
        myHand = try c.decodeIfPresent([WireCard].self, forKey: .myHand) ?? []
        handCounts = try c.decode([String: Int].self, forKey: .handCounts)
        discarded = try c.decode([String: Bool].self, forKey: .discarded)
        currentCuts = try c.decode([CribbageCutRecordWire].self, forKey: .currentCuts)
        lastCutResult = try c.decode([CribbageCutRecordWire].self, forKey: .lastCutResult)
        runningCount = try c.decode(Int.self, forKey: .runningCount)
        peggingPile = try c.decode([CribbagePegPlayCardWire].self, forKey: .peggingPile)
        peggingLog = try c.decode([CribbagePegPlayRecordWire].self, forKey: .peggingLog)
        lastPeggingSequence = try c.decodeIfPresent(CribbageLastPeggingSequenceWire.self, forKey: .lastPeggingSequence)
        hisHeelsEvent = try c.decodeIfPresent(CribbageHisHeelsEventWire.self, forKey: .hisHeelsEvent)
        currentShow = try c.decodeIfPresent(CribbageCurrentShowWire.self, forKey: .currentShow)
        scoredShows = try c.decode([CribbageScoredShowWire].self, forKey: .scoredShows)
        recentPegEvents = try c.decode([CribbagePegEventWire].self, forKey: .recentPegEvents)
        winnerTeam = try c.decodeIfPresent(String.self, forKey: .winnerTeam)
        legal = .empty
    }
}

extension SeatViewSnapshot {
    public func cribbageState() -> CribbageSeatState? {
        guard kind == .cribbage, var parsed = try? state.decode(CribbageSeatState.self) else { return nil }
        parsed.legal = CribbageLegalActions.parse(from: legalActions)
        return parsed
    }
}
