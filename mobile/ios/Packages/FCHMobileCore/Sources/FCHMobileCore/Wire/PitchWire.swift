import Foundation

// MARK: - Pitch Typed Seat State

public struct PitchRulesWire: Codable, Equatable, Sendable {
    public let pointsMode: String
    public let targetScore: Int
    public let dealCards: Int
    public let keepCards: Int
    public let minBid: Int
    public let maxBid: Int
    public let allowMoon: Bool
    public let stickDealer: Bool
    public let sixPlayerTeams: String
    public let lowToCaptor: Bool
    public let firstJokerHigh: Bool
    public let allowCallJoker: Bool
    public let mustBidToWin: Bool
    public let autoDiscard: Bool
    public let callPartner: Bool
    public let revealPartnerImmediately: Bool
    public let enableCutRitual: Bool
    public let trumpOnly: Bool
    public let awardGamePoint: Bool
    public let allowRewind: Bool

    public var effectiveTrumpOnly: Bool {
        trumpOnly && pointsMode.lowercased() != "three"
    }

    public enum CodingKeys: String, CodingKey {
        case pointsMode = "points_mode"
        case targetScore = "target_score"
        case dealCards = "deal_cards"
        case keepCards = "keep_cards"
        case minBid = "min_bid"
        case maxBid = "max_bid"
        case allowMoon = "allow_moon"
        case stickDealer = "stick_dealer"
        case sixPlayerTeams = "six_player_teams"
        case lowToCaptor = "low_to_captor"
        case firstJokerHigh = "first_joker_high"
        case allowCallJoker = "allow_call_joker"
        case mustBidToWin = "must_bid_to_win"
        case autoDiscard = "auto_discard"
        case callPartner = "call_partner"
        case revealPartnerImmediately = "reveal_partner_immediately"
        case enableCutRitual = "enable_cut_ritual"
        case trumpOnly = "trump_only"
        case awardGamePoint = "award_game_point"
        case allowRewind = "allow_rewind"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pointsMode = try c.decode(String.self, forKey: .pointsMode)
        targetScore = try c.decode(Int.self, forKey: .targetScore)
        dealCards = try c.decode(Int.self, forKey: .dealCards)
        keepCards = try c.decode(Int.self, forKey: .keepCards)
        minBid = try c.decode(Int.self, forKey: .minBid)
        maxBid = try c.decode(Int.self, forKey: .maxBid)
        allowMoon = try c.decode(Bool.self, forKey: .allowMoon)
        stickDealer = try c.decode(Bool.self, forKey: .stickDealer)
        sixPlayerTeams = try c.decodeIfPresent(String.self, forKey: .sixPlayerTeams) ?? "3v3"
        lowToCaptor = try c.decodeIfPresent(Bool.self, forKey: .lowToCaptor) ?? false
        firstJokerHigh = try c.decodeIfPresent(Bool.self, forKey: .firstJokerHigh) ?? true
        allowCallJoker = try c.decodeIfPresent(Bool.self, forKey: .allowCallJoker) ?? false
        mustBidToWin = try c.decodeIfPresent(Bool.self, forKey: .mustBidToWin) ?? true
        autoDiscard = try c.decodeIfPresent(Bool.self, forKey: .autoDiscard) ?? true
        callPartner = try c.decode(Bool.self, forKey: .callPartner)
        revealPartnerImmediately = try c.decode(Bool.self, forKey: .revealPartnerImmediately)
        enableCutRitual = try c.decode(Bool.self, forKey: .enableCutRitual)
        trumpOnly = try c.decodeIfPresent(Bool.self, forKey: .trumpOnly) ?? (pointsMode.lowercased() != "three")
        awardGamePoint = try c.decode(Bool.self, forKey: .awardGamePoint)
        allowRewind = try c.decode(Bool.self, forKey: .allowRewind)
    }
}

public enum PitchAuctionBidWire: Codable, Equatable, Sendable {
    case pass
    case bid(Int)
    case moon

    private enum CodingKeys: String, CodingKey { case kind, amount }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decode(String.self, forKey: .kind)
        switch kind {
        case "pass": self = .pass
        case "bid": self = .bid(try c.decode(Int.self, forKey: .amount))
        case "moon": self = .moon
        default:
            throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "Unknown Pitch bid kind '\(kind)'")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .pass: try c.encode("pass", forKey: .kind)
        case .bid(let amt):
            try c.encode("bid", forKey: .kind)
            try c.encode(amt, forKey: .amount)
        case .moon: try c.encode("moon", forKey: .kind)
        }
    }

    public var label: String {
        switch self {
        case .pass: return "Pass"
        case .bid(let n): return "\(n)"
        case .moon: return "Moon"
        }
    }
}

public struct PitchAuctionEntryWire: Codable, Equatable, Sendable {
    public let seat: String
    public let bid: PitchAuctionBidWire
}

public struct PitchAuctionWire: Codable, Equatable, Sendable {
    public let history: [PitchAuctionEntryWire]
    public let highBidder: String?
    public let highBid: Int?
    public let highBidMoon: Bool
    public let turn: String?

    public enum CodingKeys: String, CodingKey {
        case history
        case highBidder = "high_bidder"
        case highBid = "high_bid"
        case highBidMoon = "high_bid_moon"
        case turn
    }
}

public struct PitchTrickPlayWire: Codable, Equatable, Identifiable, Sendable {
    public let seat: String
    public let card: WireCard
    public let burnedCards: [WireCard]

    public var id: String { "\(seat)_\(card.id)" }

    public enum CodingKeys: String, CodingKey {
        case seat, card
        case burnedCards = "burned_cards"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        seat = try c.decode(String.self, forKey: .seat)
        card = try c.decode(WireCard.self, forKey: .card)
        burnedCards = try c.decodeIfPresent([WireCard].self, forKey: .burnedCards) ?? []
    }
}

public struct PitchShownCardWire: Codable, Equatable, Sendable {
    public let seat: String
    public let card: WireCard
}

public struct PitchShownHandWire: Codable, Equatable, Sendable {
    public let seat: String
    public let cards: [WireCard]
}

public struct PitchCompletedTrickWire: Codable, Equatable, Sendable {
    public let number: Int
    public let ledSuit: WireSuit
    public let plays: [PitchTrickPlayWire]
    public let winner: String

    public enum CodingKeys: String, CodingKey {
        case number
        case ledSuit = "led_suit"
        case plays
        case winner
    }
}

public struct PitchPointAwardWire: Codable, Equatable, Sendable {
    public let category: String
    public let label: String
    public let points: Int
    public let card: WireCard?
    public let playedBy: String?
    public let wonBy: String?
    public let team: String?

    public enum CodingKeys: String, CodingKey {
        case category, label, points, card, team
        case playedBy = "played_by"
        case wonBy = "won_by"
    }
}

public struct PitchHandLedgerWire: Codable, Equatable, Sendable {
    public let handNumber: Int
    public let dealer: String
    public let highBidder: String
    public let bidAmount: Int
    public let bidMoon: Bool
    public let trump: WireSuit
    public let partner: String?
    public let goingAlone: Bool
    public let awards: [PitchPointAwardWire]
    public let totalAwardedPoints: Int
    public let biddingTeamPoints: Int
    public let defendingTeamPoints: Int
    public let bidMade: Bool
    public let scoreDeltas: [String: Int]
    public let cumulativeScores: [String: Int]

    public enum CodingKeys: String, CodingKey {
        case dealer, trump, partner, awards
        case handNumber = "hand_number"
        case highBidder = "high_bidder"
        case bidAmount = "bid_amount"
        case bidMoon = "bid_moon"
        case goingAlone = "going_alone"
        case totalAwardedPoints = "total_awarded_points"
        case biddingTeamPoints = "bidding_team_points"
        case defendingTeamPoints = "defending_team_points"
        case bidMade = "bid_made"
        case scoreDeltas = "score_deltas"
        case cumulativeScores = "cumulative_scores"
    }
}

public struct PitchRewindProposalWire: Codable, Equatable, Sendable {
    public let proposer: String
    public let reason: String?
    public let approvals: [String]
}

public struct PitchKittyStateWire: Codable, Equatable, Sendable {
    public let holder: String?
    public let partner: String?
    public let partners: [String]
    public let remaining: Int
    public let currentRunMisses: Int

    public enum CodingKeys: String, CodingKey {
        case holder, partner, partners, remaining
        case currentRunMisses = "current_run_misses"
    }

    public init(holder: String? = nil, partner: String? = nil, partners: [String] = [], remaining: Int = 0, currentRunMisses: Int = 0) {
        self.holder = holder
        self.partner = partner
        self.partners = partners
        self.remaining = remaining
        self.currentRunMisses = currentRunMisses
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        holder = try c.decodeIfPresent(String.self, forKey: .holder)
        partner = try c.decodeIfPresent(String.self, forKey: .partner)
        partners = try c.decodeIfPresent([String].self, forKey: .partners) ?? (partner.map { [$0] } ?? [])
        remaining = try c.decodeIfPresent(Int.self, forKey: .remaining) ?? 0
        currentRunMisses = try c.decodeIfPresent(Int.self, forKey: .currentRunMisses) ?? 0
    }
}

public struct PitchKittyPassTarget: Equatable, Sendable, Identifiable {
    public let seat: String
    public let handCount: Int
    public var id: String { seat }

    public init(seat: String, handCount: Int) {
        self.seat = seat
        self.handCount = handCount
    }
}

public struct PitchKittyPass: Equatable, Sendable {
    public let from: String
    public let to: String
    public let remaining: Int
    public let kept: Int
    public let returned: Bool
}

public struct PitchSeatExchangeSummaryWire: Codable, Equatable, Sendable {
    public let keptInitial: Int
    public let discardedOffsuit: Int
    public let drewFromKitty: Int
    public let kittyCardsLooked: Int
    public let burnedTrumps: Int
    public let summary: String

    public enum CodingKeys: String, CodingKey {
        case summary
        case keptInitial = "kept_initial"
        case discardedOffsuit = "discarded_offsuit"
        case drewFromKitty = "drew_from_kitty"
        case kittyCardsLooked = "kitty_cards_looked"
        case burnedTrumps = "burned_trumps"
    }
}

public struct PitchPrivateKittyFlipWire: Codable, Equatable, Sendable {
    public let card: WireCard
    public let keptTrump: Bool
    public let attemptInRun: Int

    public enum CodingKeys: String, CodingKey {
        case card
        case keptTrump = "kept_trump"
        case attemptInRun = "attempt_in_run"
    }
}

public struct PitchPrivateSeatExchangeWire: Codable, Equatable, Sendable {
    public let kittyCards: [WireCard]
    public let drawnCardIDs: [UInt32]
    public let drawnTrumps: [WireCard]
    public let setAsideCardIDs: [UInt32]
    public let burnedCards: [WireCard]
    public let lastKittyFlip: PitchPrivateKittyFlipWire?

    public enum CodingKeys: String, CodingKey {
        case kittyCards = "kitty_cards"
        case drawnCardIDs = "drawn_card_ids"
        case drawnTrumps = "drawn_trumps"
        case setAsideCardIDs = "set_aside_card_ids"
        case burnedCards = "burned_cards"
        case lastKittyFlip = "last_kitty_flip"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kittyCards = try c.decodeIfPresent([WireCard].self, forKey: .kittyCards) ?? []
        drawnCardIDs = try c.decode([UInt32].self, forKey: .drawnCardIDs)
        drawnTrumps = try c.decode([WireCard].self, forKey: .drawnTrumps)
        setAsideCardIDs = try c.decodeIfPresent([UInt32].self, forKey: .setAsideCardIDs) ?? []
        burnedCards = try c.decode([WireCard].self, forKey: .burnedCards)
        lastKittyFlip = try c.decodeIfPresent(PitchPrivateKittyFlipWire.self, forKey: .lastKittyFlip)
    }
}

public struct PitchLegalActions: Equatable, Sendable {
    public var canCut: Bool = false
    public var canDecline: Bool = false
    public var canPass: Bool = false
    public var minBid: Int? = nil
    public var maxBid: Int? = nil
    public var canMoon: Bool = false
    public var canChooseTrump: Bool = false
    public var callPartnerRequired: Bool = false
    public var firstJokerHigh: Bool = true
    public var allowCallJoker: Bool = false
    public var canKittyDraw: Bool = false
    public var canKittyPass: Bool = false
    public var canKittyDone: Bool = false
    public var kittyRemaining: Int = 0
    public var kittyPassTo: String? = nil
    public var kittyPartnerHandCount: Int = 0
    public var kittyPassTargets: [PitchKittyPassTarget] = []
    public var discardMinCards: Int? = nil
    public var discardMaxCards: Int? = nil
    public var discardKeepCards: Int? = nil
    public var stockAvailableForDiscard: Int = 0
    public var discardableCardIDs: [UInt32] = []
    public var mandatoryDiscardCardIDs: [UInt32] = []
    public var playableCardIDs: [UInt32] = []
    public var canAnnounceOut = false
    public var showOffCardIDs: [UInt32] = []
    public var burnsByPlay: [UInt32: [UInt32]] = [:]
    public var canNextHand: Bool = false
    public var canProposeRewind: Bool = false
    public var canApproveRewind: Bool = false
    public var canRejectRewind: Bool = false

    public static let empty = PitchLegalActions()

    public var canBid: Bool { minBid != nil && maxBid != nil }
    public var canDiscard: Bool { discardMinCards != nil }

    public static func parse(from legalJSON: JSONValue) -> PitchLegalActions {
        var out = PitchLegalActions()
        guard let allowed = legalJSON["allowed"]?.arrayValue else { return out }
        for item in allowed {
            guard let action = item["action"]?.stringValue else { continue }
            switch action {
            case "cut": out.canCut = true
            case "decline": out.canDecline = true
            case "pass": out.canPass = true
            case "bid":
                out.minBid = item["min_amount"]?.intValue
                out.maxBid = item["max_amount"]?.intValue
            case "moon": out.canMoon = true
            case "choose_trump":
                out.canChooseTrump = true
                out.callPartnerRequired = item["call_partner"]?.boolValue ?? false
                out.firstJokerHigh = item["first_joker_high"]?.boolValue ?? true
                out.allowCallJoker = item["allow_call_joker"]?.boolValue ?? false
            case "kitty_draw":
                out.canKittyDraw = true
                out.kittyRemaining = item["kitty_remaining"]?.intValue ?? out.kittyRemaining
            case "kitty_pass":
                out.canKittyPass = true
                out.kittyPassTo = item["to"]?.stringValue
                out.kittyPartnerHandCount = item["partner_hand_count"]?.intValue ?? 0
                out.kittyRemaining = item["kitty_remaining"]?.intValue ?? out.kittyRemaining
                if let rawTargets = item["targets"]?.arrayValue, !rawTargets.isEmpty {
                    out.kittyPassTargets = rawTargets.compactMap { entry in
                        guard let seat = entry["seat"]?.stringValue else { return nil }
                        return PitchKittyPassTarget(seat: seat, handCount: entry["hand_count"]?.intValue ?? 0)
                    }
                } else if let seat = out.kittyPassTo {
                    out.kittyPassTargets = [PitchKittyPassTarget(seat: seat, handCount: out.kittyPartnerHandCount)]
                }
            case "kitty_done":
                out.canKittyDone = true
                out.kittyRemaining = item["kitty_remaining"]?.intValue ?? out.kittyRemaining
            case "discard":
                out.discardMinCards = item["min_cards"]?.intValue ?? 0
                out.discardMaxCards = item["max_cards"]?.intValue ?? 0
                out.discardKeepCards = item["keep_cards"]?.intValue ?? 6
                out.stockAvailableForDiscard = item["stock_available"]?.intValue ?? 0
                out.discardableCardIDs = (item["discardable_card_ids"]?.arrayValue ?? []).compactMap(\.uint32Value)
                out.mandatoryDiscardCardIDs = (item["mandatory_discard_card_ids"]?.arrayValue ?? []).compactMap(\.uint32Value)
            case "announce_out":
                out.canAnnounceOut = true
            case "show_off_card":
                out.showOffCardIDs = (item["card_ids"]?.arrayValue ?? []).compactMap(\.uint32Value)
            case "play_card":
                out.playableCardIDs = (item["playable_card_ids"]?.arrayValue ?? []).compactMap(\.uint32Value)
                if let predictions = item["burns_by_play"]?.objectValue {
                    for card in out.playableCardIDs {
                        if let burns = predictions[String(card)]?.arrayValue {
                            out.burnsByPlay[card] = burns.compactMap(\.uint32Value)
                        }
                    }
                }
            case "next_hand": out.canNextHand = true
            case "propose_rewind": out.canProposeRewind = true
            case "approve_rewind": out.canApproveRewind = true
            case "reject_rewind": out.canRejectRewind = true
            default: break
            }
        }
        return out
    }
}

public struct PitchSeatState: Codable, Equatable, Sendable {
    public let handNumber: Int
    public let seats: [String]
    public let dealer: String
    public let cutter: String
    public let rules: PitchRulesWire
    public let yourHand: [WireCard]
    public let handCounts: [String: Int]
    public let stockCount: Int
    public let discardCount: Int
    public let auction: PitchAuctionWire
    public let trump: WireSuit?
    public let calledPartnerLabel: String?
    public let partnerRevealed: Bool
    public let partnerSeat: String?
    public let biddingTeam: [String]
    public let youArePartner: Bool
    public let goingAlone: Bool
    public let exchangeDone: [String: Bool]
    public let kitty: PitchKittyStateWire
    public let exchangeLog: [JSONValue]
    public let seatExchange: [String: PitchSeatExchangeSummaryWire]
    public let yourExchange: PitchPrivateSeatExchangeWire?
    public let trickNumber: Int
    public let currentTrick: [PitchTrickPlayWire]
    public let showingOff: PitchShownCardWire?
    public let outHands: [PitchShownHandWire]
    public let laidHands: [PitchShownHandWire]
    public let lastTrick: PitchCompletedTrickWire?
    public let completedTricks: [PitchCompletedTrickWire]
    public let tricksWon: [String: Int]
    public let lastLedger: PitchHandLedgerWire?
    public let ledgerHistory: [PitchHandLedgerWire]
    public let winner: String?
    public let pendingRewind: PitchRewindProposalWire?
    public let canRewind: Bool
    public let chatter: [String]
    public var legal: PitchLegalActions = .empty

    /// The public log starts over each hand. In three-a-side play a different
    /// teammate may return the kitty than the one who first received it.
    public var kittyPasses: [PitchKittyPass] {
        var sent = Set<String>()
        var kept = 0
        return exchangeLog.compactMap { entry in
            switch entry["kind"] {
            case "kitty_auto_fill":
                kept += entry["drew_trumps"]?.intValue ?? 0
            case "kitty_look":
                if entry["found_trump"] == true { kept += 1 }
            case "kitty_pass":
                guard let from = entry["from"]?.stringValue, let to = entry["to"]?.stringValue,
                      let remaining = entry["kitty_remaining"]?.intValue else { return nil }
                let pass = PitchKittyPass(from: from, to: to, remaining: remaining,
                                          kept: kept, returned: sent.contains(to))
                sent.insert(from)
                kept = 0
                return pass
            default: break
            }
            return nil
        }
    }

    /// Manual misses are grouped into the log only when a run ends.
    public var recentKittyPass: PitchKittyPass? {
        guard kitty.currentRunMisses == 0, let kind = exchangeLog.last?["kind"],
              kind == "kitty_pass" || kind == "kitty_auto_fill" else { return nil }
        return kittyPasses.last
    }

    public enum CodingKeys: String, CodingKey {
        case seats, dealer, cutter, rules, auction, trump, kitty, winner, chatter
        case handNumber = "hand_number"
        case yourHand = "your_hand"
        case handCounts = "hand_counts"
        case stockCount = "stock_count"
        case discardCount = "discard_count"
        case calledPartnerLabel = "called_partner_label"
        case partnerRevealed = "partner_revealed"
        case partnerSeat = "partner_seat"
        case biddingTeam = "bidding_team"
        case youArePartner = "you_are_partner"
        case goingAlone = "going_alone"
        case exchangeDone = "exchange_done"
        case exchangeLog = "exchange_log"
        case seatExchange = "seat_exchange"
        case yourExchange = "your_exchange"
        case trickNumber = "trick_number"
        case currentTrick = "current_trick"
        case showingOff = "showing_off"
        case outHands = "out_hands"
        case laidHands = "laid_hands"
        case lastTrick = "last_trick"
        case completedTricks = "completed_tricks"
        case tricksWon = "tricks_won"
        case lastLedger = "last_ledger"
        case ledgerHistory = "ledger_history"
        case pendingRewind = "pending_rewind"
        case canRewind = "can_rewind"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        handNumber = try c.decode(Int.self, forKey: .handNumber)
        seats = try c.decode([String].self, forKey: .seats)
        dealer = try c.decode(String.self, forKey: .dealer)
        cutter = try c.decode(String.self, forKey: .cutter)
        rules = try c.decode(PitchRulesWire.self, forKey: .rules)
        yourHand = try c.decodeIfPresent([WireCard].self, forKey: .yourHand) ?? []
        handCounts = try c.decode([String: Int].self, forKey: .handCounts)
        stockCount = try c.decode(Int.self, forKey: .stockCount)
        discardCount = try c.decode(Int.self, forKey: .discardCount)
        auction = try c.decode(PitchAuctionWire.self, forKey: .auction)
        trump = try c.decodeIfPresent(WireSuit.self, forKey: .trump)
        calledPartnerLabel = try c.decodeIfPresent(String.self, forKey: .calledPartnerLabel)
        partnerRevealed = try c.decode(Bool.self, forKey: .partnerRevealed)
        partnerSeat = try c.decodeIfPresent(String.self, forKey: .partnerSeat)
        biddingTeam = try c.decodeIfPresent([String].self, forKey: .biddingTeam) ?? []
        youArePartner = try c.decode(Bool.self, forKey: .youArePartner)
        goingAlone = try c.decode(Bool.self, forKey: .goingAlone)
        exchangeDone = try c.decode([String: Bool].self, forKey: .exchangeDone)
        kitty = try c.decodeIfPresent(PitchKittyStateWire.self, forKey: .kitty) ?? PitchKittyStateWire()
        exchangeLog = try c.decodeIfPresent([JSONValue].self, forKey: .exchangeLog) ?? []
        seatExchange = try c.decodeIfPresent([String: PitchSeatExchangeSummaryWire].self, forKey: .seatExchange) ?? [:]
        yourExchange = try c.decodeIfPresent(PitchPrivateSeatExchangeWire.self, forKey: .yourExchange)
        trickNumber = try c.decode(Int.self, forKey: .trickNumber)
        currentTrick = try c.decode([PitchTrickPlayWire].self, forKey: .currentTrick)
        showingOff = try c.decodeIfPresent(PitchShownCardWire.self, forKey: .showingOff)
        outHands = try c.decodeIfPresent([PitchShownHandWire].self, forKey: .outHands) ?? []
        laidHands = try c.decodeIfPresent([PitchShownHandWire].self, forKey: .laidHands) ?? []
        lastTrick = try c.decodeIfPresent(PitchCompletedTrickWire.self, forKey: .lastTrick)
        completedTricks = try c.decodeIfPresent([PitchCompletedTrickWire].self, forKey: .completedTricks) ?? (lastTrick.map { [$0] } ?? [])
        tricksWon = try c.decode([String: Int].self, forKey: .tricksWon)
        lastLedger = try c.decodeIfPresent(PitchHandLedgerWire.self, forKey: .lastLedger)
        ledgerHistory = try c.decodeIfPresent([PitchHandLedgerWire].self, forKey: .ledgerHistory) ?? (lastLedger.map { [$0] } ?? [])
        winner = try c.decodeIfPresent(String.self, forKey: .winner)
        pendingRewind = try c.decodeIfPresent(PitchRewindProposalWire.self, forKey: .pendingRewind)
        canRewind = try c.decode(Bool.self, forKey: .canRewind)
        chatter = try c.decode([String].self, forKey: .chatter)
        legal = .empty
    }
}

extension SeatViewSnapshot {
    public func pitchState() -> PitchSeatState? {
        guard kind == .pitch, var parsed = try? state.decode(PitchSeatState.self) else { return nil }
        parsed.legal = PitchLegalActions.parse(from: legalActions)
        return parsed
    }
}
