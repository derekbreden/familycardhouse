import Foundation

// MARK: - Bridge Typed Seat State

public enum BridgeStrainWire: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    case clubs
    case diamonds
    case hearts
    case spades
    case notrump

    public var symbol: String {
        switch self {
        case .clubs: return "♣"
        case .diamonds: return "♦"
        case .hearts: return "♥"
        case .spades: return "♠"
        case .notrump: return "NT"
        }
    }

    public var textPresentationSymbol: String {
        switch self {
        case .notrump: return "NT"
        default: return symbol + "\u{FE0E}"
        }
    }

    public var trumpSuit: WireSuit? {
        switch self {
        case .clubs: return .clubs
        case .diamonds: return .diamonds
        case .hearts: return .hearts
        case .spades: return .spades
        case .notrump: return nil
        }
    }
}

public struct BridgeRulesWire: Codable, Equatable, Sendable {
    public let scoringMode: String
    public let allowUndoAgreement: Bool
    public let dealsPerMatch: Int?

    public enum CodingKeys: String, CodingKey {
        case scoringMode = "scoring_mode"
        case allowUndoAgreement = "allow_undo_agreement"
        case dealsPerMatch = "deals_per_match"
    }
}

public struct BridgeVulnerabilityWire: Codable, Equatable, Sendable {
    public let ns: Bool
    public let ew: Bool
}

public enum BridgeAuctionCallWire: Codable, Equatable, Sendable {
    case pass
    case bid(level: Int, strain: BridgeStrainWire)
    case double
    case redouble

    private enum CodingKeys: String, CodingKey { case call, level, strain }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let call = try c.decode(String.self, forKey: .call)
        switch call {
        case "pass": self = .pass
        case "bid":
            self = .bid(
                level: try c.decode(Int.self, forKey: .level),
                strain: try c.decode(BridgeStrainWire.self, forKey: .strain)
            )
        case "double": self = .double
        case "redouble": self = .redouble
        default:
            throw DecodingError.dataCorruptedError(forKey: .call, in: c, debugDescription: "Unknown Bridge call '\(call)'")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .pass: try c.encode("pass", forKey: .call)
        case let .bid(level, strain):
            try c.encode("bid", forKey: .call)
            try c.encode(level, forKey: .level)
            try c.encode(strain, forKey: .strain)
        case .double: try c.encode("double", forKey: .call)
        case .redouble: try c.encode("redouble", forKey: .call)
        }
    }

    public var label: String {
        switch self {
        case .pass: return "Pass"
        case let .bid(level, strain): return "\(level)\(strain.symbol)"
        case .double: return "X"
        case .redouble: return "XX"
        }
    }
}

public struct BridgeAuctionRecordWire: Codable, Equatable, Sendable {
    public let seat: String
    public let compass: String
    public let call: BridgeAuctionCallWire
}

public struct BridgeHighBidWire: Codable, Equatable, Sendable {
    public let seat: String
    public let level: Int
    public let strain: BridgeStrainWire
}

public struct BridgeAuctionWire: Codable, Equatable, Sendable {
    public let history: [BridgeAuctionRecordWire]
    public let highBid: BridgeHighBidWire?
    public let doubling: String
    public let consecutivePasses: Int

    public enum CodingKeys: String, CodingKey {
        case history, doubling
        case highBid = "high_bid"
        case consecutivePasses = "consecutive_passes"
    }
}

public struct BridgeContractWire: Codable, Equatable, Sendable {
    public let level: Int
    public let strain: BridgeStrainWire
    public let doubling: String
    public let declarer: String
    public let declarerIdx: Int
    public let dummy: String
    public let dummyIdx: Int
    public let declaringSide: String
    public let vulnerable: Bool

    public enum CodingKeys: String, CodingKey {
        case level, strain, doubling, declarer, dummy, vulnerable
        case declarerIdx = "declarer_idx"
        case dummyIdx = "dummy_idx"
        case declaringSide = "declaring_side"
    }

    public var targetTricks: Int { 6 + level }

    public var label: String {
        let suffix: String
        switch doubling {
        case "doubled": suffix = "X"
        case "redoubled": suffix = "XX"
        default: suffix = ""
        }
        return "\(level)\(strain.symbol)\(suffix)"
    }
}

public struct BridgeTrickPlayWire: Codable, Equatable, Identifiable, Sendable {
    public let seat: String
    public let compass: String
    public let playedBy: String
    public let card: WireCard

    public var id: String { "\(seat)_\(card.id)" }

    public enum CodingKeys: String, CodingKey {
        case seat, compass, card
        case playedBy = "played_by"
    }
}

public struct BridgeCompletedTrickWire: Codable, Equatable, Sendable {
    public let number: Int
    public let ledSuit: WireSuit
    public let plays: [BridgeTrickPlayWire]
    public let winner: String
    public let winnerSide: String

    public enum CodingKeys: String, CodingKey {
        case number, plays, winner
        case ledSuit = "led_suit"
        case winnerSide = "winner_side"
    }
}

public struct BridgeTricksWonWire: Codable, Equatable, Sendable {
    public let ns: Int
    public let ew: Int

    public enum CodingKeys: String, CodingKey {
        case ns = "NS"
        case ew = "EW"
    }
}

public struct BridgeRubberTrackWire: Codable, Equatable, Sendable {
    public let nsGames: Int
    public let ewGames: Int
    public let nsPartScore: Int
    public let ewPartScore: Int
    public let nsRubbers: Int
    public let ewRubbers: Int
    public let nsBelowTotal: Int
    public let ewBelowTotal: Int
    public let nsAboveTotal: Int
    public let ewAboveTotal: Int

    public enum CodingKeys: String, CodingKey {
        case nsGames = "ns_games"
        case ewGames = "ew_games"
        case nsPartScore = "ns_part_score"
        case ewPartScore = "ew_part_score"
        case nsRubbers = "ns_rubbers"
        case ewRubbers = "ew_rubbers"
        case nsBelowTotal = "ns_below_total"
        case ewBelowTotal = "ew_below_total"
        case nsAboveTotal = "ns_above_total"
        case ewAboveTotal = "ew_above_total"
    }
}

public struct BridgeScoreBreakdownWire: Codable, Equatable, Sendable {
    public let dealNumber: Int
    public let dealer: String
    public let vulnerability: BridgeVulnerabilityWire
    public let passedOut: Bool
    public let contract: BridgeContractWire?
    public let declarerTricks: Int
    public let defenderTricks: Int
    public let claimed: Bool
    public let made: Bool
    public let overtricks: Int
    public let undertricks: Int
    public let contractTrickScore: Int
    public let overtrickScore: Int
    public let undertrickPenalty: Int
    public let gameBonus: Int
    public let partScoreBonus: Int
    public let slamBonus: Int
    public let insultBonus: Int
    public let rubberBonus: Int
    public let awardedTo: String?
    public let nsDelta: Int
    public let ewDelta: Int
    public let cumulativeScores: [String: Int]

    public enum CodingKeys: String, CodingKey {
        case dealer, vulnerability, contract, claimed, made, overtricks, undertricks
        case dealNumber = "deal_number"
        case passedOut = "passed_out"
        case declarerTricks = "declarer_tricks"
        case defenderTricks = "defender_tricks"
        case contractTrickScore = "contract_trick_score"
        case overtrickScore = "overtrick_score"
        case undertrickPenalty = "undertrick_penalty"
        case gameBonus = "game_bonus"
        case partScoreBonus = "part_score_bonus"
        case slamBonus = "slam_bonus"
        case insultBonus = "insult_bonus"
        case rubberBonus = "rubber_bonus"
        case awardedTo = "awarded_to"
        case nsDelta = "ns_delta"
        case ewDelta = "ew_delta"
        case cumulativeScores = "cumulative_scores"
    }
}

public struct BridgeClaimProposalWire: Codable, Equatable, Sendable {
    public let proposer: String
    public let proposerSide: String
    public let tricksClaimed: Int
    public let remainingTricks: Int
    public let note: String?
    public let acceptances: [String]

    public enum CodingKeys: String, CodingKey {
        case proposer, note, acceptances
        case proposerSide = "proposer_side"
        case tricksClaimed = "tricks_claimed"
        case remainingTricks = "remaining_tricks"
    }
}

public struct BridgeUndoProposalWire: Codable, Equatable, Sendable {
    public let proposer: String
    public let reason: String?
    public let approvals: [String]
}

public struct BridgeBidOption: Equatable, Hashable, Sendable {
    public let level: Int
    public let strain: BridgeStrainWire

    public init(level: Int, strain: BridgeStrainWire) {
        self.level = level
        self.strain = strain
    }

    public var label: String { "\(level)\(strain.symbol)" }
}

public struct BridgeLegalActions: Equatable, Sendable {
    public var canPass: Bool = false
    public var legalBids: [BridgeBidOption] = []
    public var canDouble: Bool = false
    public var canRedouble: Bool = false
    public var playFromSeat: String? = nil
    public var playableCardIDs: [UInt32] = []
    public var maxClaimTricks: Int? = nil
    public var canAcceptClaim: Bool = false
    public var canRejectClaim: Bool = false
    public var canNextHand: Bool = false
    public var canProposeUndo: Bool = false
    public var canApproveUndo: Bool = false
    public var canRejectUndo: Bool = false

    public static let empty = BridgeLegalActions()

    public static func parse(from legalJSON: JSONValue) -> BridgeLegalActions {
        var out = BridgeLegalActions()
        guard let allowed = legalJSON["allowed"]?.arrayValue else { return out }
        for item in allowed {
            guard let action = item["action"]?.stringValue else { continue }
            switch action {
            case "pass": out.canPass = true
            case "bid":
                out.legalBids = (item["options"]?.arrayValue ?? []).compactMap { opt in
                    guard let level = opt["level"]?.intValue,
                          let strainStr = opt["strain"]?.stringValue,
                          let strain = BridgeStrainWire(rawValue: strainStr)
                    else { return nil }
                    return BridgeBidOption(level: level, strain: strain)
                }
            case "double": out.canDouble = true
            case "redouble": out.canRedouble = true
            case "play_card":
                out.playFromSeat = item["from_seat"]?.stringValue
                out.playableCardIDs = (item["playable_card_ids"]?.arrayValue ?? []).compactMap(\.uint32Value)
            case "propose_claim": out.maxClaimTricks = item["max_tricks"]?.intValue
            case "accept_claim": out.canAcceptClaim = true
            case "reject_claim": out.canRejectClaim = true
            case "next_hand": out.canNextHand = true
            case "propose_undo": out.canProposeUndo = true
            case "approve_undo": out.canApproveUndo = true
            case "reject_undo": out.canRejectUndo = true
            default: break
            }
        }
        return out
    }
}

public struct BridgeSeatState: Codable, Equatable, Sendable {
    public let dealNumber: Int
    public let seats: [String]
    public let compassSeats: [String: String]
    public let partnerships: [String: [String]]
    public let dealer: String
    public let vulnerability: BridgeVulnerabilityWire
    public let rules: BridgeRulesWire
    public let yourHand: [WireCard]
    public let yourCompass: String?
    public let handCounts: [String: Int]
    public let auction: BridgeAuctionWire
    public let contract: BridgeContractWire?
    public let dummyExposed: Bool
    public let dummyHand: [WireCard]?
    public let turnHandSeat: String?
    public let controllingSeat: String?
    public let trickNumber: Int
    public let currentTrick: [BridgeTrickPlayWire]
    public let lastTrick: BridgeCompletedTrickWire?
    public let tricksWon: BridgeTricksWonWire
    public let rubber: BridgeRubberTrackWire
    public let lastBreakdown: BridgeScoreBreakdownWire?
    public let dealHistory: [BridgeScoreBreakdownWire]
    public let pendingClaim: BridgeClaimProposalWire?
    public let pendingUndo: BridgeUndoProposalWire?
    public let canUndo: Bool
    public let chatter: [String]
    public var legal: BridgeLegalActions = .empty

    public enum CodingKeys: String, CodingKey {
        case seats, partnerships, dealer, vulnerability, rules, auction, contract, rubber, chatter
        case dealNumber = "deal_number"
        case compassSeats = "compass_seats"
        case yourHand = "your_hand"
        case yourCompass = "your_compass"
        case handCounts = "hand_counts"
        case dummyExposed = "dummy_exposed"
        case dummyHand = "dummy_hand"
        case turnHandSeat = "turn_hand_seat"
        case controllingSeat = "controlling_seat"
        case trickNumber = "trick_number"
        case currentTrick = "current_trick"
        case lastTrick = "last_trick"
        case tricksWon = "tricks_won"
        case lastBreakdown = "last_breakdown"
        case dealHistory = "deal_history"
        case pendingClaim = "pending_claim"
        case pendingUndo = "pending_undo"
        case canUndo = "can_undo"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dealNumber = try c.decode(Int.self, forKey: .dealNumber)
        seats = try c.decode([String].self, forKey: .seats)
        compassSeats = try c.decode([String: String].self, forKey: .compassSeats)
        partnerships = try c.decode([String: [String]].self, forKey: .partnerships)
        dealer = try c.decode(String.self, forKey: .dealer)
        vulnerability = try c.decode(BridgeVulnerabilityWire.self, forKey: .vulnerability)
        rules = try c.decode(BridgeRulesWire.self, forKey: .rules)
        yourHand = try c.decodeIfPresent([WireCard].self, forKey: .yourHand) ?? []
        yourCompass = try c.decodeIfPresent(String.self, forKey: .yourCompass)
        handCounts = try c.decode([String: Int].self, forKey: .handCounts)
        auction = try c.decode(BridgeAuctionWire.self, forKey: .auction)
        contract = try c.decodeIfPresent(BridgeContractWire.self, forKey: .contract)
        dummyExposed = try c.decode(Bool.self, forKey: .dummyExposed)
        dummyHand = try c.decodeIfPresent([WireCard].self, forKey: .dummyHand)
        turnHandSeat = try c.decodeIfPresent(String.self, forKey: .turnHandSeat)
        controllingSeat = try c.decodeIfPresent(String.self, forKey: .controllingSeat)
        trickNumber = try c.decode(Int.self, forKey: .trickNumber)
        currentTrick = try c.decode([BridgeTrickPlayWire].self, forKey: .currentTrick)
        lastTrick = try c.decodeIfPresent(BridgeCompletedTrickWire.self, forKey: .lastTrick)
        tricksWon = try c.decode(BridgeTricksWonWire.self, forKey: .tricksWon)
        rubber = try c.decode(BridgeRubberTrackWire.self, forKey: .rubber)
        lastBreakdown = try c.decodeIfPresent(BridgeScoreBreakdownWire.self, forKey: .lastBreakdown)
        dealHistory = try c.decodeIfPresent([BridgeScoreBreakdownWire].self, forKey: .dealHistory) ?? (lastBreakdown.map { [$0] } ?? [])
        pendingClaim = try c.decodeIfPresent(BridgeClaimProposalWire.self, forKey: .pendingClaim)
        pendingUndo = try c.decodeIfPresent(BridgeUndoProposalWire.self, forKey: .pendingUndo)
        canUndo = try c.decode(Bool.self, forKey: .canUndo)
        chatter = try c.decode([String].self, forKey: .chatter)
        legal = .empty
    }
}

extension SeatViewSnapshot {
    public func bridgeState() -> BridgeSeatState? {
        guard kind == .bridge, var parsed = try? state.decode(BridgeSeatState.self) else { return nil }
        parsed.legal = BridgeLegalActions.parse(from: legalActions)
        return parsed
    }
}
