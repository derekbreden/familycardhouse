import Foundation

// MARK: - Tiles Typed Seat State

public enum TilesBonusSquareWire: String, Codable, Equatable, Hashable, Sendable {
    case none
    case start
    case dl
    case tl
    case dw
    case tw

    public var badgeLabel: String {
        switch self {
        case .none: return ""
        case .start: return "★"
        case .dl: return "2L"
        case .tl: return "3L"
        case .dw: return "2W"
        case .tw: return "3W"
        }
    }
}

public struct TilesRulesWire: Codable, Equatable, Sendable {
    public let autoChallengeAllWords: Bool
    public let freeChallenges: Bool
    public let extraHighValueTiles: Int
    public let extraQ: Int
    public let extraZ: Int
    public let extraX: Int
    // Only the local engine sees the house dictionary. Live players receive the public rules.
    private let houseWords: [String]?
    public var allowCustomHouseWords: [String] { houseWords ?? [] }
    public let rackSize: Int
    public let bingoBonus: Int

    public enum CodingKeys: String, CodingKey {
        case autoChallengeAllWords = "auto_challenge_all_words"
        case freeChallenges = "free_challenges"
        case extraHighValueTiles = "extra_high_value_tiles"
        case extraQ = "extra_q"
        case extraZ = "extra_z"
        case extraX = "extra_x"
        case houseWords = "allow_custom_house_words"
        case rackSize = "rack_size"
        case bingoBonus = "bingo_bonus"
    }
}

public struct TilesPlacedTileWire: Codable, Equatable, Identifiable, Sendable {
    public let tileID: UInt32
    public let letter: String
    public let points: Int
    public let isBlank: Bool
    public let placedBy: String
    public let moveNumber: UInt64

    public var id: UInt32 { tileID }

    public enum CodingKeys: String, CodingKey {
        case letter, points
        case tileID = "tile_id"
        case isBlank = "is_blank"
        case placedBy = "placed_by"
        case moveNumber = "move_number"
    }
}

public struct TilesReturnedTileWire: Codable, Equatable, Sendable {
    public let row: Int
    public let col: Int
    public let letter: String
    public let isBlank: Bool

    enum CodingKeys: String, CodingKey {
        case row, col, letter
        case isBlank = "is_blank"
    }
}

public struct TilesBoardCellWire: Codable, Equatable, Identifiable, Sendable {
    public let row: Int
    public let col: Int
    public let bonus: TilesBonusSquareWire
    public let tile: TilesPlacedTileWire?

    public var id: Int { row * 15 + col }
}

public struct TilesRackTileWire: Codable, Equatable, Identifiable, Sendable {
    public let id: UInt32
    /// `nil` indicates a blank wildcard tile.
    public let letter: String?
    public let points: Int

    public var isBlank: Bool { letter == nil }
}

public struct TilesWordScoreWire: Codable, Equatable, Sendable {
    public let word: String
    public let points: Int
}

public struct TilesWordLookupResultWire: Codable, Equatable, Sendable {
    public let word: String
    public let valid: Bool
    public let points: Int
}

public struct TilesPendingChallengeWire: Codable, Equatable, Sendable {
    public let moveNumber: UInt64
    public let playedBy: String
    public let words: [TilesWordScoreWire]
    public let totalPoints: Int
    public let bingoBonus: Int
    public let wouldEndGame: Bool

    public enum CodingKeys: String, CodingKey {
        case words
        case moveNumber = "move_number"
        case playedBy = "played_by"
        case totalPoints = "total_points"
        case bingoBonus = "bingo_bonus"
        case wouldEndGame = "would_end_game"
    }
}

public struct TilesChallengeLookupWire: Codable, Equatable, Sendable {
    public let moveNumber: UInt64
    public let playedBy: String
    public let challengedBy: String?
    public let autoChallenged: Bool
    public let words: [TilesWordLookupResultWire]
    public let totalPoints: Int
    public let bingoBonus: Int
    public let outcome: String

    public enum CodingKeys: String, CodingKey {
        case words, outcome
        case moveNumber = "move_number"
        case playedBy = "played_by"
        case challengedBy = "challenged_by"
        case autoChallenged = "auto_challenged"
        case totalPoints = "total_points"
        case bingoBonus = "bingo_bonus"
    }
}

public struct TilesDictionaryCheckWire: Codable, Equatable, Sendable {
    public let requestedBy: String
    public let word: String
    public let valid: Bool

    public enum CodingKeys: String, CodingKey {
        case word, valid
        case requestedBy = "requested_by"
    }
}

public struct TilesEndgameAdjustmentWire: Codable, Equatable, Sendable {
    public let seat: String
    public let remainingPoints: Int
    public let scoreDelta: Int

    public enum CodingKeys: String, CodingKey {
        case seat
        case remainingPoints = "remaining_points"
        case scoreDelta = "score_delta"
    }
}

public struct TilesScoreEntryWire: Codable, Equatable, Sendable {
    public let moveNumber: UInt64
    public let seat: String
    public let words: [String]
    public let points: Int
    public let cumulativeScore: Int
    public let cumulativeScores: [String: Int]
    public let writtenTotal: Int?
    public let isEndgame: Bool

    public enum CodingKeys: String, CodingKey {
        case seat, words, points
        case moveNumber = "move_number"
        case cumulativeScore = "cumulative_score"
        case cumulativeScores = "cumulative_scores"
        case writtenTotal = "written_total"
        case isEndgame = "is_endgame"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        moveNumber = try c.decode(UInt64.self, forKey: .moveNumber)
        seat = try c.decode(String.self, forKey: .seat)
        words = try c.decode([String].self, forKey: .words)
        points = try c.decode(Int.self, forKey: .points)
        cumulativeScore = try c.decode(Int.self, forKey: .cumulativeScore)
        cumulativeScores = try c.decode([String: Int].self, forKey: .cumulativeScores)
        writtenTotal = try c.decodeIfPresent(Int.self, forKey: .writtenTotal)
        isEndgame = try c.decodeIfPresent(Bool.self, forKey: .isEndgame) ?? false
    }
}

public struct TilesLegalActions: Equatable, Sendable {
    public var actions: [String] = []
    public var canPlayTiles: Bool = false
    public var canExchange: Bool = false
    public var canPass: Bool = false
    public var canChallenge: Bool = false
    public var canAccept: Bool = false
    public var canLookupWord: Bool = false

    public static let empty = TilesLegalActions()

    public static func parse(from legalJSON: JSONValue) -> TilesLegalActions {
        TilesLegalActions(
            actions: (legalJSON["actions"]?.arrayValue ?? []).compactMap(\.stringValue),
            canPlayTiles: legalJSON["can_play_tiles"]?.boolValue ?? false,
            canExchange: legalJSON["can_exchange"]?.boolValue ?? false,
            canPass: legalJSON["can_pass"]?.boolValue ?? false,
            canChallenge: legalJSON["can_challenge"]?.boolValue ?? false,
            canAccept: legalJSON["can_accept"]?.boolValue ?? false,
            canLookupWord: legalJSON["can_lookup_word"]?.boolValue ?? false
        )
    }
}

public struct TilesSeatState: Codable, Equatable, Sendable {
    public let rules: TilesRulesWire
    public let seats: [String]
    public let currentTurn: String?
    public let moveNumber: UInt64
    public let bagCount: Int
    public let consecutivePasses: Int
    public let board: [[TilesBoardCellWire]]
    public let rackCounts: [String: Int]
    public let myRack: [TilesRackTileWire]
    public let pendingChallenge: TilesPendingChallengeWire?
    public let lastChallengeLookup: TilesChallengeLookupWire?
    public let returnedTiles: [TilesReturnedTileWire]
    public let challengeHistory: [TilesChallengeLookupWire]
    public let lastDictionaryCheck: TilesDictionaryCheckWire?
    public let endgameAdjustments: [TilesEndgameAdjustmentWire]
    public let scoreHistory: [TilesScoreEntryWire]
    public let dictionaryWordCount: Int
    public var legal: TilesLegalActions = .empty

    public enum CodingKeys: String, CodingKey {
        case rules, seats, board
        case currentTurn = "current_turn"
        case moveNumber = "move_number"
        case bagCount = "bag_count"
        case consecutivePasses = "consecutive_passes"
        case rackCounts = "rack_counts"
        case myRack = "my_rack"
        case pendingChallenge = "pending_challenge"
        case lastChallengeLookup = "last_challenge_lookup"
        case returnedTiles = "returned_tiles"
        case challengeHistory = "challenge_history"
        case lastDictionaryCheck = "last_dictionary_check"
        case endgameAdjustments = "endgame_adjustments"
        case scoreHistory = "score_history"
        case dictionaryWordCount = "dictionary_word_count"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rules = try c.decode(TilesRulesWire.self, forKey: .rules)
        seats = try c.decode([String].self, forKey: .seats)
        currentTurn = try c.decodeIfPresent(String.self, forKey: .currentTurn)
        moveNumber = try c.decode(UInt64.self, forKey: .moveNumber)
        bagCount = try c.decode(Int.self, forKey: .bagCount)
        consecutivePasses = try c.decode(Int.self, forKey: .consecutivePasses)
        board = try c.decode([[TilesBoardCellWire]].self, forKey: .board)
        rackCounts = try c.decode([String: Int].self, forKey: .rackCounts)
        myRack = try c.decodeIfPresent([TilesRackTileWire].self, forKey: .myRack) ?? []
        pendingChallenge = try c.decodeIfPresent(TilesPendingChallengeWire.self, forKey: .pendingChallenge)
        lastChallengeLookup = try c.decodeIfPresent(TilesChallengeLookupWire.self, forKey: .lastChallengeLookup)
        returnedTiles = try c.decodeIfPresent([TilesReturnedTileWire].self, forKey: .returnedTiles) ?? []
        challengeHistory = try c.decode([TilesChallengeLookupWire].self, forKey: .challengeHistory)
        lastDictionaryCheck = try c.decodeIfPresent(TilesDictionaryCheckWire.self, forKey: .lastDictionaryCheck)
        endgameAdjustments = try c.decode([TilesEndgameAdjustmentWire].self, forKey: .endgameAdjustments)
        scoreHistory = try c.decodeIfPresent([TilesScoreEntryWire].self, forKey: .scoreHistory) ?? []
        dictionaryWordCount = try c.decode(Int.self, forKey: .dictionaryWordCount)
        legal = .empty
    }
}

extension SeatViewSnapshot {
    public func tilesState() -> TilesSeatState? {
        guard kind == .tiles, var parsed = try? state.decode(TilesSeatState.self) else { return nil }
        parsed.legal = TilesLegalActions.parse(from: legalActions)
        return parsed
    }
}
