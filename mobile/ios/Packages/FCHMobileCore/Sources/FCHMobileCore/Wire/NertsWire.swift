import Foundation

// MARK: - Nerts Typed Seat State

public struct NertsRulesWire: Codable, Equatable, Sendable {
    public let nertsPileSize: Int
    public let targetScore: Int
    public let flipCount: Int

    public enum CodingKeys: String, CodingKey {
        case nertsPileSize = "nerts_pile_size"
        case targetScore = "target_score"
        case flipCount = "flip_count"
    }
}

public struct NertsFoundationCardWire: Codable, Equatable, Identifiable, Sendable {
    public let card: WireCard
    public let ownerSeat: String
    public let deckBack: String

    public var id: UInt32 { card.id }

    public enum CodingKeys: String, CodingKey {
        case card
        case ownerSeat = "owner_seat"
        case deckBack = "deck_back"
    }
}

public struct NertsFoundationPileWire: Codable, Equatable, Identifiable, Sendable {
    public let index: Int
    public let suit: WireSuit
    public let topRank: WireRank?
    public let count: Int
    public let cards: [NertsFoundationCardWire]

    public var id: Int { index }

    public enum CodingKeys: String, CodingKey {
        case index, suit, count, cards
        case topRank = "top_rank"
    }
}

public struct NertsPlayerBoardWire: Codable, Equatable, Identifiable, Sendable {
    public let seatID: String
    public let deckIndex: Int
    public let deckBack: String
    public let nertsCount: Int
    public let nertsTop: WireCard?
    public let workPiles: [[WireCard]]
    public let stockCount: Int
    public let wasteCount: Int
    public let wasteTop: WireCard?
    public let wasteFan: [WireCard]
    public let stuckVoted: Bool
    public let canCallNerts: Bool
    public let score: Int

    public var id: String { seatID }

    public enum CodingKeys: String, CodingKey {
        case score
        case seatID = "seat_id"
        case deckIndex = "deck_index"
        case deckBack = "deck_back"
        case nertsCount = "nerts_count"
        case nertsTop = "nerts_top"
        case workPiles = "work_piles"
        case stockCount = "stock_count"
        case wasteCount = "waste_count"
        case wasteTop = "waste_top"
        case wasteFan = "waste_fan"
        case stuckVoted = "stuck_voted"
        case canCallNerts = "can_call_nerts"
    }
}

public struct NertsSeatRoundScoreWire: Codable, Equatable, Sendable {
    public let seatID: String
    public let foundationCards: Int
    public let remainingNerts: Int
    public let roundDelta: Int
    public let cumulativeScore: Int

    public enum CodingKeys: String, CodingKey {
        case seatID = "seat_id"
        case foundationCards = "foundation_cards"
        case remainingNerts = "remaining_nerts"
        case roundDelta = "round_delta"
        case cumulativeScore = "cumulative_score"
    }
}

public struct NertsRoundSummaryWire: Codable, Equatable, Sendable {
    public let round: Int
    public let callerSeat: String
    public let seatScores: [NertsSeatRoundScoreWire]
    public let winners: [String]

    public enum CodingKeys: String, CodingKey {
        case round, winners
        case callerSeat = "caller_seat"
        case seatScores = "seat_scores"
    }
}

public enum NertsFoundationSourceWire: Equatable, Hashable, Sendable {
    case nerts
    case waste
    case work(Int)

    public var jsonValue: JSONValue {
        switch self {
        case .nerts: return .string("nerts")
        case .waste: return .string("waste")
        case .work(let col): return ["work": .from(col)]
        }
    }

    public static func parse(_ value: JSONValue?) -> NertsFoundationSourceWire? {
        guard let value else { return nil }
        if let str = value.stringValue {
            if str == "nerts" { return .nerts }
            if str == "waste" { return .waste }
        }
        if let col = value["work"]?.intValue {
            return .work(col)
        }
        return nil
    }
}

public enum NertsWorkSourceWire: Equatable, Hashable, Sendable {
    case nerts
    case waste
    case work(col: Int, count: Int)

    public var jsonValue: JSONValue {
        switch self {
        case .nerts: return .string("nerts")
        case .waste: return .string("waste")
        case let .work(col, count): return ["work": .from(col), "count": .from(count)]
        }
    }

    public static func parse(_ value: JSONValue?) -> NertsWorkSourceWire? {
        guard let value else { return nil }
        if let str = value.stringValue {
            if str == "nerts" { return .nerts }
            if str == "waste" { return .waste }
        }
        if let col = value["work"]?.intValue {
            return .work(col: col, count: value["count"]?.intValue ?? 1)
        }
        return nil
    }
}

public struct NertsFoundationPlayOption: Equatable, Hashable, Sendable {
    public let source: NertsFoundationSourceWire
    public let foundationIndex: Int?

    public func actionJSON() -> JSONValue {
        if let foundationIndex {
            return [
                "action": "play_to_foundation",
                "source": source.jsonValue,
                "foundation_index": .from(foundationIndex),
            ]
        }
        return [
            "action": "play_to_foundation",
            "source": source.jsonValue,
            "foundation_index": .null,
        ]
    }
}

public struct NertsWorkMoveOption: Equatable, Hashable, Sendable {
    public let source: NertsWorkSourceWire
    public let destCol: Int

    public func actionJSON() -> JSONValue {
        [
            "action": "move_work",
            "source": source.jsonValue,
            "dest_col": .from(destCol),
        ]
    }
}

public struct NertsLegalActions: Equatable, Sendable {
    public var canCallNerts: Bool = false
    public var canFlipStock: Bool = false
    public var canVoteStuck: Bool = false
    public var canNextRound: Bool = false
    public var foundationPlays: [NertsFoundationPlayOption] = []
    public var workMoves: [NertsWorkMoveOption] = []

    public static let empty = NertsLegalActions()

    public static func parse(from legalJSON: JSONValue) -> NertsLegalActions {
        var out = NertsLegalActions()
        out.canCallNerts = legalJSON["can_call_nerts"]?.boolValue ?? false
        out.canFlipStock = legalJSON["can_flip_stock"]?.boolValue ?? false
        out.canVoteStuck = legalJSON["can_vote_stuck"]?.boolValue ?? false
        out.canNextRound = legalJSON["next_round"]?.boolValue ?? false

        if let fPlays = legalJSON["foundation_plays"]?.arrayValue {
            out.foundationPlays = fPlays.compactMap { entry in
                guard let src = NertsFoundationSourceWire.parse(entry["source"]) else { return nil }
                return NertsFoundationPlayOption(
                    source: src,
                    foundationIndex: entry["foundation_index"]?.intValue
                )
            }
        }
        if let wMoves = legalJSON["work_moves"]?.arrayValue {
            out.workMoves = wMoves.compactMap { entry in
                guard let src = NertsWorkSourceWire.parse(entry["source"]),
                      let dest = entry["dest_col"]?.intValue
                else { return nil }
                return NertsWorkMoveOption(source: src, destCol: dest)
            }
        }
        return out
    }
}

public struct NertsLastFoundationPlayWire: Codable, Equatable, Sendable {
    public let foundationIndex: Int
    public let seatID: String
    public let cardID: UInt32
    public let seq: UInt64

    public enum CodingKeys: String, CodingKey {
        case seq
        case foundationIndex = "foundation_index"
        case seatID = "seat_id"
        case cardID = "card_id"
    }
}

public struct NertsSeatState: Codable, Equatable, Sendable {
    public let round: Int
    public let rules: NertsRulesWire
    public let foundations: [NertsFoundationPileWire]
    public let lastFoundationPlay: NertsLastFoundationPlayWire?
    public let players: [NertsPlayerBoardWire]
    public let lastRoundSummary: NertsRoundSummaryWire?
    public let roundHistory: [NertsRoundSummaryWire]
    public let winners: [String]
    public let lastEvent: String
    public var legal: NertsLegalActions = .empty

    public enum CodingKeys: String, CodingKey {
        case round, rules, foundations, players, winners
        case lastFoundationPlay = "last_foundation_play"
        case lastRoundSummary = "last_round_summary"
        case roundHistory = "round_history"
        case lastEvent = "last_event"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        round = try c.decode(Int.self, forKey: .round)
        rules = try c.decode(NertsRulesWire.self, forKey: .rules)
        foundations = try c.decode([NertsFoundationPileWire].self, forKey: .foundations)
        lastFoundationPlay = try c.decodeIfPresent(NertsLastFoundationPlayWire.self, forKey: .lastFoundationPlay)
        players = try c.decode([NertsPlayerBoardWire].self, forKey: .players)
        lastRoundSummary = try c.decodeIfPresent(NertsRoundSummaryWire.self, forKey: .lastRoundSummary)
        roundHistory = try c.decodeIfPresent([NertsRoundSummaryWire].self, forKey: .roundHistory) ?? (lastRoundSummary.map { [$0] } ?? [])
        winners = try c.decode([String].self, forKey: .winners)
        lastEvent = try c.decode(String.self, forKey: .lastEvent)
        legal = .empty
    }

    public func board(for seatID: String) -> NertsPlayerBoardWire? {
        players.first(where: { $0.seatID == seatID })
    }
}

extension SeatViewSnapshot {
    public func nertsState() -> NertsSeatState? {
        guard kind == .nerts, var parsed = try? state.decode(NertsSeatState.self) else { return nil }
        parsed.legal = NertsLegalActions.parse(from: legalActions)
        return parsed
    }
}
