import FCHEngineFFI
import Foundation
import Observation

// MARK: - Authoritative ENABLE1 Word Validator (Backed by Bundled Rust Tiles Engine)

/// Thread-safe word validator backed by a private scratch `RustGameSession(.tiles)` so
/// AI word checks hit the exact bundled 172,800+ word ENABLE1 + modern crossword dictionary
/// without polluting the active game's `last_dictionary_check` or turn history.
public final class TilesDictionaryChecker: @unchecked Sendable {
    public static let shared = TilesDictionaryChecker()

    private let lock = NSLock()
    private var scratchHandle: UInt64 = 0
    private var cache: [String: Bool] = [:]

    private init() {}

    deinit {
        let h = lock.withLock {
            let old = scratchHandle
            scratchHandle = 0
            return old
        }
        if h != 0 {
            fch_ffi_destroy_game(h)
        }
    }

    private struct MinimalCreateResp: Decodable {
        let ok: Bool
        let handle: UInt64?
    }

    private struct MinimalLookupResp: Decodable {
        struct ViewBox: Decodable {
            struct StateBox: Decodable {
                struct CheckBox: Decodable {
                    let valid: Bool
                }
                let lastDictionaryCheck: CheckBox?
                enum CodingKeys: String, CodingKey {
                    case lastDictionaryCheck = "last_dictionary_check"
                }
            }
            let state: StateBox?
        }
        let ok: Bool
        let view: ViewBox?
    }

    /// Checks whether `word` is valid in the authoritative ENABLE1 dictionary or optional custom words.
    public func isValid(_ word: String, customWords: [String] = []) -> Bool {
        let normalized = word.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard normalized.count >= 2,
              normalized.unicodeScalars.allSatisfy({ $0.value >= 65 && $0.value <= 90 })
        else {
            return false
        }
        if customWords.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == normalized }) {
            return true
        }

        return lock.withLock {
            if let cached = cache[normalized] {
                return cached
            }
            if scratchHandle == 0 {
                let req = #"{"kind":"tiles","seat_ids":["dict_a","dict_b"]}"#
                if let ptr = req.withCString({ fch_ffi_create_game($0) }) {
                    defer { fch_ffi_free_string(ptr) }
                    let data = Data(bytes: ptr, count: strlen(ptr))
                    if let parsed = try? JSONDecoder().decode(MinimalCreateResp.self, from: data),
                       parsed.ok, let h = parsed.handle
                    {
                        scratchHandle = h
                    }
                }
            }
            guard scratchHandle != 0 else { return false }
            let action = #"{"action":"lookup_word","word":"\#(normalized)"}"#
            let valid: Bool = "dict_a".withCString { cSeat in
                action.withCString { cAction in
                    guard let ptr = fch_ffi_apply_action(scratchHandle, cSeat, cAction) else {
                        return false
                    }
                    defer { fch_ffi_free_string(ptr) }
                    let data = Data(bytes: ptr, count: strlen(ptr))
                    let decoded = try? JSONDecoder().decode(MinimalLookupResp.self, from: data)
                    return decoded?.view?.state?.lastDictionaryCheck?.valid ?? false
                }
            }
            cache[normalized] = valid
            return valid
        }
    }
}

// MARK: - Unified 6-Game AI Move Picker

/// Smart, strictly legal AI decision engine for all six Family Card House games.
public enum SoloGameBot {

    /// Chooses a smart, legal JSON action for `seatID` given its own strictly seat-filtered `SeatViewSnapshot`.
    /// Returns `nil` when the game is finished or no legal action is available for `seatID`.
    public static func chooseAction(
        for seatID: String,
        kind: GameKind,
        seatView: SeatViewSnapshot,
        humanSeatID: String? = nil
    ) -> JSONValue? {
        chooseAction(
            for: seatID,
            kind: kind,
            seatView: seatView,
            humanSeatID: humanSeatID,
            nertsFlipTracker: legacyStaticNertsFlipTracker
        )
    }

    /// Session-scoped overload accepting a per-session `NertsIdleFlipTracker` so concurrent or
    /// restarted `SoloTableSession` instances never share or leak Nerts idle-flip state.
    internal static func chooseAction(
        for seatID: String,
        kind: GameKind,
        seatView: SeatViewSnapshot,
        humanSeatID: String? = nil,
        nertsFlipTracker: NertsIdleFlipTracker
    ) -> JSONValue? {
        guard !seatView.finished else { return nil }
        switch kind {
        case .pitch:
            return choosePitchAction(seatID: seatID, view: seatView, humanSeatID: humanSeatID)
        case .rollingGreen:
            return chooseRollingGreenAction(seatID: seatID, view: seatView)
        case .nerts:
            return chooseNertsAction(seatID: seatID, view: seatView, tracker: nertsFlipTracker)
        case .cribbage:
            return chooseCribbageAction(seatID: seatID, view: seatView)
        case .bridge:
            return chooseBridgeAction(seatID: seatID, view: seatView)
        case .tiles:
            return chooseTilesAction(seatID: seatID, view: seatView)
        }
    }

    // MARK: 1. Pitch AI

    private static func choosePitchAction(seatID: String, view: SeatViewSnapshot, humanSeatID: String?) -> JSONValue? {
        guard let state = view.pitchState() else { return nil }
        let legal = state.legal

        switch view.phase {
        case "cut":
            if legal.canDecline && legal.canCut {
                return (state.handNumber % 2 == 0)
                    ? ["action": "cut", "top_half_toward_dealer": true]
                    : ["action": "decline"]
            }
            if legal.canDecline { return ["action": "decline"] }
            if legal.canCut { return ["action": "cut", "top_half_toward_dealer": true] }
            return nil

        case "auction":
            let mode = state.rules.pointsMode.lowercased()
            let (_, bestScore) = evaluateBestPitchSuit(
                hand: state.yourHand,
                mode: mode,
                awardGamePoint: state.rules.awardGamePoint,
                firstJokerHigh: state.rules.firstJokerHigh
            )
            let targetBid: Int
            if mode == "three" {
                let maxModeBid = state.rules.awardGamePoint ? 4 : 3
                if bestScore >= 7.8 {
                    targetBid = min(4, maxModeBid)
                } else if bestScore >= 6.2 {
                    targetBid = 3
                } else if bestScore >= 4.3 {
                    targetBid = 2
                } else {
                    targetBid = 0
                }
            } else {
                // Adjust expectations when there is no kitty pickup (6-player 9-each) or a smaller kitty / 2v2v2 table.
                let isSixHanded = state.seats.count == 6
                let isThreePairs = isSixHanded && state.rules.sixPlayerTeams == "2v2v2"
                let kittyPenalty: Double
                if state.stockCount == 0 {
                    kittyPenalty = isThreePairs ? 2.4 : 1.8
                } else if state.stockCount < 9 {
                    kittyPenalty = isThreePairs ? 1.2 : 0.6
                } else {
                    kittyPenalty = 0.0
                }
                let effectiveScore = bestScore - kittyPenalty
                let openingMin = legal.minBid ?? state.rules.minBid

                if mode == "ten" {
                    // Scale thresholds for 10 available points and honor legal.minBid (e.g. 4 in 6p 2v2v2).
                    if effectiveScore >= 13.5 {
                        targetBid = 7
                    } else if effectiveScore >= 10.8 {
                        targetBid = 6
                    } else if effectiveScore >= 7.5 {
                        targetBid = 5
                    } else if effectiveScore >= 5.5 && state.auction.highBid == nil {
                        if openingMin <= 4 || effectiveScore >= 6.5 {
                            targetBid = openingMin
                        } else {
                            targetBid = 0
                        }
                    } else {
                        targetBid = 0
                    }
                } else {
                    // In 5-handed 13-point Pitch the bidder picks up 9 stock cards + a called partner,
                    // so a hand scoring ~8+ warrants bidding 6–9.
                    if effectiveScore >= 13.5 {
                        targetBid = 9
                    } else if effectiveScore >= 11.0 {
                        targetBid = 8
                    } else if effectiveScore >= 9.0 {
                        targetBid = 7
                    } else if effectiveScore >= 7.0 {
                        targetBid = 6
                    } else if effectiveScore >= 5.5 && state.auction.highBid == nil {
                        if openingMin <= 5 || effectiveScore >= Double(openingMin) {
                            targetBid = openingMin
                        } else {
                            targetBid = 0
                        }
                    } else {
                        targetBid = 0
                    }
                }
            }

            if let minB = legal.minBid, let maxB = legal.maxBid {
                if !legal.canPass {
                    return ["action": "bid", "amount": .from(minB)]
                }
                if targetBid >= minB {
                    return ["action": "bid", "amount": .from(min(targetBid, maxB))]
                }
            }
            if legal.canPass {
                return ["action": "pass"]
            }
            if let minB = legal.minBid {
                return ["action": "bid", "amount": .from(minB)]
            }
            return nil

        case "choose_trump_and_partner":
            guard legal.canChooseTrump else { return nil }
            let mode = state.rules.pointsMode.lowercased()
            let (bestSuit, _) = evaluateBestPitchSuit(
                hand: state.yourHand,
                mode: mode,
                awardGamePoint: state.rules.awardGamePoint,
                firstJokerHigh: state.rules.firstJokerHigh
            )
            if legal.callPartnerRequired {
                let partnerRank = chooseBestPitchPartnerCall(
                    hand: state.yourHand,
                    trump: bestSuit,
                    mode: mode,
                    firstJokerHigh: state.rules.firstJokerHigh,
                    allowCallJoker: state.rules.allowCallJoker
                )
                return [
                    "action": "choose_trump",
                    "suit": .string(bestSuit.rawValue),
                    "call_partner_rank": .string(partnerRank),
                ]
            }
            return [
                "action": "choose_trump",
                "suit": .string(bestSuit.rawValue),
            ]

        case "kitty":
            let keepTarget = state.rules.keepCards
            if legal.canKittyPass {
                let targets = legal.kittyPassTargets
                if let needy = targets.filter({ $0.handCount < keepTarget }).min(by: { $0.handCount < $1.handCount }) {
                    return ["action": "kitty_pass", "to": .string(needy.seat)]
                }
                if targets.isEmpty && legal.kittyPartnerHandCount < keepTarget {
                    return ["action": "kitty_pass"]
                }
                if let humanSeatID, targets.contains(where: { $0.seat == humanSeatID }) {
                    let passes = state.kittyPasses
                    if let last = passes.last, last.to == seatID, state.stockCount < last.remaining,
                       passes.contains(where: { $0.from == humanSeatID }),
                       !passes.contains(where: { $0.to == humanSeatID }) {
                        return ["action": "kitty_pass", "to": .string(humanSeatID)]
                    }
                }
            }
            if legal.canKittyDraw { return ["action": "kitty_draw"] }
            if legal.canKittyPass {
                if let first = legal.kittyPassTargets.first {
                    return ["action": "kitty_pass", "to": .string(first.seat)]
                }
                return ["action": "kitty_pass"]
            }
            if legal.canKittyDone { return ["action": "kitty_done"] }
            return nil

        case "exchange":
            guard legal.canDiscard else { return nil }
            let trump = state.trump ?? .hearts
            let mode = state.rules.pointsMode
            let minDiscard = legal.discardMinCards ?? 0
            let maxDiscard = legal.discardMaxCards ?? minDiscard
            let discardableSet = Set(legal.discardableCardIDs)
            let candidates = state.yourHand.filter { discardableSet.contains($0.id) }

            // Strictly obey Rust validate_discard hierarchy:
            // Bucket 0: non-trump (discard weakest first)
            // Bucket 1: non-point trump (discard weakest trump first)
            // Bucket 2: point-bearing trump (enforced last resort — 1-pt before 3-pt)
            let mandatorySet = Set(legal.mandatoryDiscardCardIDs)
            let sortedCandidates = candidates.sorted { a, b in
                let ma = mandatorySet.contains(a.id) ? 0 : 1
                let mb = mandatorySet.contains(b.id) ? 0 : 1
                if ma != mb { return ma < mb }
                let ba = pitchDiscardBucket(a, trump: trump, mode: mode)
                let bb = pitchDiscardBucket(b, trump: trump, mode: mode)
                if ba != bb { return ba < bb }
                let pa = CardHandOrdering.pitchPointValue(a, trump: trump, pointsMode: mode)
                let pb = CardHandOrdering.pitchPointValue(b, trump: trump, pointsMode: mode)
                if pa != pb { return pa < pb }
                let sa = pitchCardKeepScore(a, trump: trump, mode: mode)
                let sb = pitchCardKeepScore(b, trump: trump, mode: mode)
                if sa != sb { return sa < sb }
                return a.id < b.id
            }

            let nonTrumpCount = sortedCandidates.filter { !pitchIsTrump($0, trump: trump, mode: mode) }.count
            // In trump-only mode minDiscard == maxDiscard == exact required discards;
            // in all-suits mode toss extra non-trump when stock cards remain.
            let desiredCount: Int
            if state.rules.effectiveTrumpOnly {
                desiredCount = minDiscard
            } else if legal.stockAvailableForDiscard > 0 {
                desiredCount = min(maxDiscard, max(minDiscard, nonTrumpCount))
            } else {
                desiredCount = minDiscard
            }
            let clampedCount = min(sortedCandidates.count, max(minDiscard, desiredCount))
            let chosenIDs = sortedCandidates.prefix(clampedCount).map { JSONValue.from($0.id) }
            return [
                "action": "discard",
                "card_ids": .array(chosenIDs),
            ]

        case "play":
            if legal.canAnnounceOut { return ["action": "announce_out"] }
            guard !legal.playableCardIDs.isEmpty else { return nil }
            let trump = state.trump ?? .hearts
            let mode = state.rules.pointsMode
            let playableSet = Set(legal.playableCardIDs)
            let legalCards = state.yourHand.filter { playableSet.contains($0.id) }
            guard !legalCards.isEmpty else {
                return ["action": "play_card", "card_id": .from(legal.playableCardIDs[0])]
            }

            let chosen = choosePitchPlayCard(
                seatID: seatID,
                legalCards: legalCards,
                state: state,
                trump: trump,
                mode: mode
            )
            return ["action": "play_card", "card_id": .from(chosen.id)]

        case "hand_summary":
            if legal.canNextHand {
                return ["action": "next_hand"]
            }
            return nil

        default:
            return nil
        }
    }

    private static func pitchIsTrump(_ card: WireCard, trump: WireSuit, mode: String) -> Bool {
        switch card.face {
        case .joker:
            return mode != "three"
        case let .standard(suit, rank):
            if suit == trump { return true }
            if suit == trump.sameColorPartner {
                if rank == .jack && mode != "three" { return true }
                if rank == .three && mode == "thirteen" { return true }
            }
            return false
        }
    }

    private static func pitchIsNamedPointCard(_ card: WireCard, trump: WireSuit, mode: String) -> Bool {
        CardHandOrdering.isPitchPointCard(card, trump: trump, pointsMode: mode)
    }

    private static func pitchTrumpStrength(
        _ card: WireCard,
        trump: WireSuit,
        mode: String,
        firstJokerHigh: Bool = true
    ) -> Int? {
        guard pitchIsTrump(card, trump: trump, mode: mode) else { return nil }
        switch card.face {
        case .joker(.high): return firstJokerHigh ? 11 : 12
        case .joker(.low): return 11
        case let .standard(suit, rank) where suit == trump:
            switch rank {
            case .ace: return 17
            case .king: return 16
            case .queen: return 15
            case .jack: return 14
            case .ten: return 10
            case .nine: return 9
            case .eight: return 8
            case .seven: return 7
            case .six: return 6
            case .five: return 5
            case .four: return 4
            case .three: return 3
            case .two: return 1
            }
        case let .standard(suit, rank) where suit == trump.sameColorPartner:
            if rank == .jack { return 13 }
            if rank == .three { return 2 }
            return nil
        default:
            return nil
        }
    }

    private static func pitchEffectiveSuit(_ card: WireCard, trump: WireSuit, mode: String) -> WireSuit {
        if pitchIsTrump(card, trump: trump, mode: mode) { return trump }
        return card.suit ?? trump
    }

    private static func pitchDiscardBucket(_ card: WireCard, trump: WireSuit, mode: String) -> Int {
        if !pitchIsTrump(card, trump: trump, mode: mode) { return 0 }
        if !pitchIsNamedPointCard(card, trump: trump, mode: mode) { return 1 }
        return 2
    }

    private static func pitchCardKeepScore(_ card: WireCard, trump: WireSuit, mode: String) -> Int {
        if let str = pitchTrumpStrength(card, trump: trump, mode: mode) {
            let pointBonus = pitchIsNamedPointCard(card, trump: trump, mode: mode) ? 20 : 0
            return 100 + pointBonus + str
        }
        return (card.rank?.numericRank ?? 0)
    }

    private static func evaluateBestPitchSuit(
        hand: [WireCard],
        mode: String,
        awardGamePoint: Bool = true,
        firstJokerHigh: Bool = true
    ) -> (WireSuit, Double) {
        let normalizedMode = mode.lowercased()
        var bestSuit: WireSuit = .hearts
        var bestScore: Double = -1.0

        if normalizedMode == "three" {
            for suit in WireSuit.allCases {
                var score = 0.0
                var trumpCount = 0
                for card in hand {
                    guard case let .standard(cardSuit, rank) = card.face else { continue }
                    if cardSuit == suit {
                        trumpCount += 1
                        switch rank {
                        case .ace: score += 2.2 // High + trick winner + 4 Game pips
                        case .king: score += 1.6 // High contender + 3 Game pips
                        case .queen: score += 1.1 // Winner + 2 Game pips
                        case .jack: score += 1.4 // Jack point + 1 Game pip
                        case .ten: score += awardGamePoint ? 1.1 : 0.7 // 10 Game pips
                        case .two: score += 1.2 // Low point
                        case .nine, .eight, .seven: score += 0.55
                        case .six, .five, .four, .three: score += 0.50 // 3 is worth 0 in 4-point Pitch
                        }
                    } else {
                        switch rank {
                        case .ace: score += awardGamePoint ? 0.60 : 0.35
                        case .king: score += awardGamePoint ? 0.25 : 0.15
                        case .ten: score += awardGamePoint ? 0.15 : 0.0
                        default: break
                        }
                    }
                }
                if trumpCount >= 3 {
                    score += 0.6 + Double(trumpCount - 3) * 1.0
                }
                if score > bestScore {
                    bestScore = score
                    bestSuit = suit
                }
            }
            return (bestSuit, bestScore)
        }

        for suit in WireSuit.allCases {
            var score = 0.0
            var trumpCount = 0
            for card in hand {
                if let str = pitchTrumpStrength(card, trump: suit, mode: normalizedMode, firstJokerHigh: firstJokerHigh) {
                    trumpCount += 1
                    switch str {
                    case 17: score += 2.6 // Ace
                    case 16: score += 2.0 // King
                    case 15: score += 1.4 // Queen
                    case 14: score += 1.7 // Jack (+1)
                    case 13: score += 1.5 // Off-Jack (+1)
                    case 12: score += 2.0 // High Joker (+1)
                    case 11: score += 1.7 // Low/Equal Joker (+1)
                    case 10: score += 1.2 // 10 (+1 + game)
                    case 3:  score += 1.3 // 3 (+3)
                    case 2:  score += 1.1 // Off-3 (+3)
                    case 1:  score += 0.9 // 2 (Low)
                    default: score += 0.65
                    }
                } else if card.rank == .ace {
                    score += 0.35
                }
            }
            if trumpCount >= 4 {
                score += Double(trumpCount - 3) * 0.9
            }
            if score > bestScore {
                bestScore = score
                bestSuit = suit
            }
        }
        return (bestSuit, bestScore)
    }

    private static func chooseBestPitchPartnerCall(
        hand: [WireCard],
        trump: WireSuit,
        mode: String,
        firstJokerHigh: Bool = true,
        allowCallJoker: Bool = false
    ) -> String {
        let offSuit = trump.sameColorPartner
        let hasStandard: (WireSuit, WireRank) -> Bool = { s, r in
            hand.contains { $0.suit == s && $0.rank == r }
        }
        let hasJoker: (WireJokerKind) -> Bool = { j in
            hand.contains { $0.joker == j }
        }
        let jokerCount = hand.filter { $0.joker != nil }.count

        if !hasStandard(trump, .ace) { return "ace" }
        if !hasStandard(trump, .king) { return "king" }
        if !hasStandard(trump, .queen) { return "queen" }
        if !hasStandard(trump, .jack) { return "jack" }
        if mode != "three" && !hasStandard(offSuit, .jack) { return "off_jack" }
        if mode != "three" {
            if firstJokerHigh {
                if allowCallJoker && jokerCount < 2 { return "joker" }
            } else {
                if !hasJoker(.high) { return "high_joker" }
                if !hasJoker(.low) { return "low_joker" }
            }
        }
        if !hasStandard(trump, .ten) { return "ten" }
        if !hasStandard(trump, .three) { return "three" }
        if mode == "thirteen" && !hasStandard(offSuit, .three) { return "off_three" }
        if !hasStandard(trump, .two) { return "two" }
        for (r, k) in [(WireRank.nine, "nine"), (.eight, "eight"), (.seven, "seven"), (.six, "six"), (.five, "five"), (.four, "four")] {
            if !hasStandard(trump, r) { return k }
        }
        return "alone"
    }

    private static func pitchBeats(
        candidate: WireCard,
        over currentBest: WireCard,
        ledSuit: WireSuit,
        trump: WireSuit,
        mode: String,
        firstJokerHigh: Bool = true
    ) -> Bool {
        let candT = pitchTrumpStrength(candidate, trump: trump, mode: mode, firstJokerHigh: firstJokerHigh)
        let bestT = pitchTrumpStrength(currentBest, trump: trump, mode: mode, firstJokerHigh: firstJokerHigh)
        switch (bestT, candT) {
        case let (b?, c?): return c > b
        case (nil, _?): return true
        case (_?, nil): return false
        case (nil, nil):
            let candSuit = pitchEffectiveSuit(candidate, trump: trump, mode: mode)
            let bestSuit = pitchEffectiveSuit(currentBest, trump: trump, mode: mode)
            if candSuit == ledSuit && bestSuit != ledSuit { return true }
            if candSuit == ledSuit && bestSuit == ledSuit {
                return (candidate.rank?.numericRank ?? 0) > (currentBest.rank?.numericRank ?? 0)
            }
            return false
        }
    }

    private static func choosePitchPlayCard(
        seatID: String,
        legalCards: [WireCard],
        state: PitchSeatState,
        trump: WireSuit,
        mode: String
    ) -> WireCard {
        let orderedHigh = legalCards.sorted { a, b in
            pitchCardKeepScore(a, trump: trump, mode: mode) > pitchCardKeepScore(b, trump: trump, mode: mode)
        }
        let orderedLow = orderedHigh.reversed()

        // Leading the trick
        guard let firstPlay = state.currentTrick.first else {
            let isBiddingSide = (seatID == state.auction.highBidder) || state.youArePartner
            if isBiddingSide, let top = orderedHigh.first, pitchTrumpStrength(top, trump: trump, mode: mode) != nil {
                return top
            }
            // Defending lead: lead a non-point card if possible, else highest safe card.
            if let safeLead = orderedHigh.first(where: { !pitchIsNamedPointCard($0, trump: trump, mode: mode) }) {
                return safeLead
            }
            return orderedHigh[0]
        }

        let firstJokerHigh = state.rules.firstJokerHigh
        let lowToCaptor = state.rules.lowToCaptor
        let ledSuit = pitchEffectiveSuit(firstPlay.card, trump: trump, mode: mode)
        var winningPlay = firstPlay
        for play in state.currentTrick.dropFirst() {
            if pitchBeats(candidate: play.card, over: winningPlay.card, ledSuit: ledSuit, trump: trump, mode: mode, firstJokerHigh: firstJokerHigh) {
                winningPlay = play
            }
        }

        // Check if our partner/teammate is currently winning (respects 4p 2v2, 5p called partner,
        // 6p 3v3, and 6p 2v2v2 where the two defending pairs are opponents to each other!).
        let partnerIsWinning: Bool
        let fixedTeams = !state.rules.callPartner && (state.seats.count == 4 || state.seats.count == 6)
        if fixedTeams,
           let myIdx = state.seats.firstIndex(of: seatID),
           let winIdx = state.seats.firstIndex(of: winningPlay.seat) {
            let mod = (state.seats.count == 6 && state.rules.sixPlayerTeams == "2v2v2") ? 3 : 2
            partnerIsWinning = winningPlay.seat != seatID && (myIdx % mod == winIdx % mod)
        } else if state.youArePartner && winningPlay.seat == state.auction.highBidder {
            partnerIsWinning = true
        } else if seatID == state.auction.highBidder && state.partnerRevealed && winningPlay.seat == state.partnerSeat {
            partnerIsWinning = true
        } else if seatID != state.auction.highBidder && !state.youArePartner && state.partnerRevealed {
            partnerIsWinning = (winningPlay.seat != state.auction.highBidder && winningPlay.seat != state.partnerSeat)
        } else {
            partnerIsWinning = false
        }

        if partnerIsWinning {
            // Account for seats that are out of trump / skipped (handCounts == 0), not just seats.count - 1.
            let alreadyPlayed = Set(state.currentTrick.map(\.seat))
            let isPlayingLast = !state.seats.contains { seat in
                seat != seatID && !alreadyPlayed.contains(seat) && (state.handCounts[seat] ?? 0) > 0
            }
            let partnerHoldsBossAce = winningPlay.card.suit == trump && winningPlay.card.rank == .ace
            if isPlayingLast || partnerHoldsBossAce {
                let feedable = legalCards.compactMap { card -> (WireCard, Int)? in
                    guard let priority = pitchFeedPriority(card, trump: trump, mode: mode, lowToCaptor: lowToCaptor) else {
                        return nil
                    }
                    return (card, priority)
                }
                if let bestFeed = feedable.max(by: { lhs, rhs in
                    if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
                    return pitchCardKeepScore(lhs.0, trump: trump, mode: mode) > pitchCardKeepScore(rhs.0, trump: trump, mode: mode)
                }) {
                    return bestFeed.0
                }
            }
            if let lowNonPoint = orderedLow.first(where: { !pitchIsNamedPointCard($0, trump: trump, mode: mode) }) {
                return lowNonPoint
            }
            return orderedLow.first!
        }

        // Opponent is currently winning: win with cheapest beating card if available.
        let winners = legalCards.filter {
            pitchBeats(candidate: $0, over: winningPlay.card, ledSuit: ledSuit, trump: trump, mode: mode, firstJokerHigh: firstJokerHigh)
        }.sorted { a, b in
            pitchCardKeepScore(a, trump: trump, mode: mode) < pitchCardKeepScore(b, trump: trump, mode: mode)
        }
        if let cheapestWinner = winners.first {
            return cheapestWinner
        }

        // Cannot beat: when "two takes itself" (!lowToCaptor), sloughing the 2 of trump keeps its point!
        if !lowToCaptor, let deuce = legalCards.first(where: { $0.suit == trump && $0.rank == .two }) {
            return deuce
        }
        if let cheapDump = orderedLow.first(where: { !pitchIsNamedPointCard($0, trump: trump, mode: mode) }) {
            return cheapDump
        }
        return orderedLow.first!
    }

    private static func pitchFeedPriority(
        _ card: WireCard,
        trump: WireSuit,
        mode: String,
        lowToCaptor: Bool
    ) -> Int? {
        // Never feed the boss Ace of trump onto partner's already-winning trick.
        if card.suit == trump && card.rank == .ace {
            return nil
        }
        let normalizedMode = mode.lowercased()
        if normalizedMode == "three" {
            if card.rank == .ten { return 30 }
            if card.suit == trump && card.rank == .jack { return 25 }
            if lowToCaptor && card.suit == trump && card.rank == .two { return 20 }
            return nil
        }
        let pts = CardHandOrdering.pitchPointValue(card, trump: trump, pointsMode: normalizedMode)
        if pts >= 3 { return 40 }
        if card.suit == trump && card.rank == .ten { return 30 }
        guard pts > 0 else { return nil }
        if card.suit == trump && card.rank == .two {
            return lowToCaptor ? 28 : 10
        }
        if card.suit == trump.sameColorPartner && card.rank == .jack { return 22 }
        if card.suit == trump && card.rank == .jack { return 18 }
        if card.joker != nil { return 15 }
        return 12
    }

    // MARK: 2. Rolling Green Shuffle AI

    private static func chooseRollingGreenAction(seatID: String, view: SeatViewSnapshot) -> JSONValue? {
        guard let state = view.rollingGreenState() else { return nil }
        let legal = state.legal

        switch view.phase {
        case "wash":
            if state.washEnergy < state.washEnergyTarget && legal.pushWash {
                let angle = Double((view.version * 53 + UInt64(seatID.hashValue.magnitude)) % 360) * .pi / 180.0
                let x = cos(angle) * 0.35
                let y = sin(angle) * 0.35
                let dx = -sin(angle) * 0.28
                let dy = cos(angle) * 0.28
                return [
                    "action": "push_wash",
                    "x": .double(x),
                    "y": .double(y),
                    "dx": .double(dx),
                    "dy": .double(dy),
                    "radius": 0.38,
                ]
            }
            if legal.startDeal {
                return ["action": "start_deal"]
            }
            if legal.quickWash {
                return ["action": "quick_wash"]
            }
            return nil

        case "play":
            if state.yourHand.count < 4 && legal.drawFromCircle {
                return ["action": "draw_from_circle"]
            }
            if legal.playMeld, let meldIDs = findRollingGreenMeld(in: state.yourHand) {
                return [
                    "action": "play_meld",
                    "card_ids": .array(meldIDs.map { .from($0) }),
                    "shared": false,
                ]
            }
            if state.centerCards.count >= 4 && legal.claimCenter {
                return ["action": "claim_center"]
            }
            if legal.playToCenter, let card = state.yourHand.first, state.centerCards.count < 4 {
                return ["action": "play_to_center", "card_id": .from(card.id)]
            }
            if legal.discard, let card = state.yourHand.last {
                return ["action": "discard", "card_id": .from(card.id)]
            }
            if legal.drawFromCircle {
                return ["action": "draw_from_circle"]
            }
            if legal.endRound {
                return ["action": "end_round"]
            }
            return nil

        case "round_summary":
            if legal.nextWash {
                return ["action": "next_wash"]
            }
            return nil

        default:
            return nil
        }
    }

    private static func findRollingGreenMeld(in hand: [WireCard]) -> [UInt32]? {
        // Prefer 3-of-a-kind sets of standard cards.
        var byRank: [WireRank: [UInt32]] = [:]
        for card in hand {
            if let rank = card.rank {
                byRank[rank, default: []].append(card.id)
            }
        }
        for rank in WireRank.allCases {
            if let set = byRank[rank], set.count >= 3 {
                return Array(set.prefix(3))
            }
        }
        // Check 3-card same-suit runs (supporting both Ace-low A-2-3 and Ace-high Q-K-A).
        var bySuit: [WireSuit: [(Int, UInt32)]] = [:]
        for card in hand {
            if let suit = card.suit, let rank = card.rank {
                if rank == .ace {
                    bySuit[suit, default: []].append((1, card.id))
                    bySuit[suit, default: []].append((14, card.id))
                } else {
                    bySuit[suit, default: []].append((rank.numericRank, card.id))
                }
            }
        }
        for suit in WireSuit.allCases {
            guard let cards = bySuit[suit], cards.count >= 3 else { continue }
            let sorted = cards.sorted { lhs, rhs in
                if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
                return lhs.1 < rhs.1
            }
            var run: [(Int, UInt32)] = []
            for item in sorted {
                if let last = run.last {
                    if item.0 == last.0 { continue }
                    if item.0 == last.0 + 1 {
                        run.append(item)
                    } else {
                        run = [item]
                    }
                } else {
                    run = [item]
                }
                if run.count >= 3 {
                    return run.map(\.1)
                }
            }
        }
        return nil
    }

    // MARK: 3. Nerts AI

    internal final class NertsIdleFlipTracker: @unchecked Sendable {
        private struct Entry {
            var flips: Int
            var round: Int
            var lastFoundationSeq: UInt64
        }

        private let lock = NSLock()
        private var entries: [String: Entry] = [:]

        internal init() {}

        func currentFlips(for seatID: String, round: Int, foundationSeq: UInt64) -> Int {
            lock.withLock {
                guard let entry = entries[seatID],
                      entry.round == round,
                      entry.lastFoundationSeq == foundationSeq
                else {
                    return 0
                }
                return entry.flips
            }
        }

        func recordFlip(for seatID: String, round: Int, foundationSeq: UInt64) {
            lock.withLock {
                if var entry = entries[seatID],
                   entry.round == round,
                   entry.lastFoundationSeq == foundationSeq
                {
                    entry.flips += 1
                    entries[seatID] = entry
                } else {
                    entries[seatID] = Entry(flips: 1, round: round, lastFoundationSeq: foundationSeq)
                }
            }
        }

        func reset(for seatID: String) {
            lock.withLock {
                _ = entries.removeValue(forKey: seatID)
            }
        }

        func resetAll() {
            lock.withLock {
                entries.removeAll()
            }
        }
    }

    // Legacy fallback used only by direct stateless `SoloGameBot.chooseAction` callers;
    // `SoloTableSession` owns an isolated per-session `NertsIdleFlipTracker` instance.
    private static let legacyStaticNertsFlipTracker = NertsIdleFlipTracker()

    internal static func resetNertsBotState() {
        legacyStaticNertsFlipTracker.resetAll()
    }

    private static func chooseNertsAction(
        seatID: String,
        view: SeatViewSnapshot,
        tracker: NertsIdleFlipTracker
    ) -> JSONValue? {
        guard let state = view.nertsState() else { return nil }
        let legal = state.legal

        if view.phase == "round_summary" {
            tracker.reset(for: seatID)
            return legal.canNextRound ? ["action": "next_round"] : nil
        }

        // 1. Immediately call Nerts whenever our pile hits 0!
        if legal.canCallNerts {
            tracker.reset(for: seatID)
            return ["action": "call_nerts"]
        }

        // 2. Always play to a shared foundation first — prioritize Nerts pile, then Aces, then work, then waste.
        if !legal.foundationPlays.isEmpty {
            tracker.reset(for: seatID)
            let prioritized = legal.foundationPlays.sorted { a, b in
                nertsFoundationPriority(a) < nertsFoundationPriority(b)
            }
            return prioritized[0].actionJSON()
        }

        let myBoard = state.board(for: seatID)
        let alreadyVotedStuck = myBoard?.stuckVoted == true

        // 3. If another player (such as the human!) already voted stuck and we have no foundation play, agree
        //    and hold our stuck vote without undoing it via work moves or stock flips.
        let someoneElseVotedStuck = state.players.contains { $0.seatID != seatID && $0.stuckVoted }
        if someoneElseVotedStuck {
            if legal.canVoteStuck {
                tracker.reset(for: seatID)
                return ["action": "vote_stuck"]
            }
            if alreadyVotedStuck {
                return nil
            }
        }

        // 4. Move cards from Nerts pile to work piles to uncover the next Nerts card!
        if let nertsToWork = legal.workMoves.first(where: { $0.source == .nerts }) {
            tracker.reset(for: seatID)
            return nertsToWork.actionJSON()
        }

        // 5. Move waste top to a work column if helpful.
        if let wasteToWork = legal.workMoves.first(where: { $0.source == .waste }) {
            tracker.reset(for: seatID)
            return wasteToWork.actionJSON()
        }

        // 6. Move a full work column onto another non-empty work column to free an empty slot for Nerts
        //    BEFORE flipping stock, so work-freeing moves actually execute.
        if let myBoard, myBoard.nertsCount > 0 {
            if let freeingMove = legal.workMoves.first(where: { move in
                guard case let .work(col, count) = move.source,
                      myBoard.workPiles.indices.contains(col),
                      myBoard.workPiles.indices.contains(move.destCol)
                else { return false }
                return count == myBoard.workPiles[col].count && !myBoard.workPiles[move.destCol].isEmpty
            }) {
                tracker.reset(for: seatID)
                return freeingMove.actionJSON()
            }
        }

        // 7. If we already voted stuck and no productive foundation/work move opened up, stay stuck!
        //    Falling through to flip_stock would clear `stuck_voted` in the Rust engine.
        if alreadyVotedStuck {
            return nil
        }

        // 8. Vote stuck if we cannot flip stock OR we have already cycled through our stock/waste
        //    with zero board or foundation progress (breaks infinite flip_stock loops).
        let foundationSeq = state.lastFoundationPlay?.seq ?? 0
        let idleFlips = tracker.currentFlips(for: seatID, round: state.round, foundationSeq: foundationSeq)
        let deckCards = (myBoard?.stockCount ?? 0) + (myBoard?.wasteCount ?? 0)
        let flipCount = max(1, state.rules.flipCount)
        let cycleThreshold = max(4, Int(ceil(Double(deckCards) / Double(flipCount))) + 1)

        if legal.canVoteStuck && (!legal.canFlipStock || idleFlips >= cycleThreshold) {
            tracker.reset(for: seatID)
            return ["action": "vote_stuck"]
        }

        // 9. Flip stock to bring new cards into waste.
        if legal.canFlipStock {
            tracker.recordFlip(for: seatID, round: state.round, foundationSeq: foundationSeq)
            return ["action": "flip_stock"]
        }

        return nil
    }

    private static func nertsFoundationPriority(_ play: NertsFoundationPlayOption) -> Int {
        var score = 0
        switch play.source {
        case .nerts: score += 0
        case .work: score += 10
        case .waste: score += 20
        }
        if play.foundationIndex == nil {
            score -= 5 // Aces start new rivers immediately!
        }
        return score
    }

    // MARK: 4. Cribbage AI

    private static func chooseCribbageAction(seatID: String, view: SeatViewSnapshot) -> JSONValue? {
        guard let state = view.cribbageState() else { return nil }
        let legal = state.legal

        switch view.phase {
        case "cut_for_dealer":
            guard legal.canCutForDealer else { return nil }
            let idx = Int((view.version * 11 + UInt64(seatID.hashValue.magnitude) + 7) % 40) + 4
            return ["action": "cut_for_dealer", "index": .from(idx)]

        case "discard_to_crib":
            guard legal.canDiscard, legal.requiredDiscards > 0 else { return nil }
            let isFriendlyCrib: Bool
            if let dealer = state.dealer {
                if dealer == seatID {
                    isFriendlyCrib = true
                } else if let myTrack = state.tracks.first(where: { $0.members.contains(seatID) }) {
                    isFriendlyCrib = myTrack.members.contains(dealer)
                } else {
                    isFriendlyCrib = false
                }
            } else {
                isFriendlyCrib = false
            }
            let discardIDs = chooseBestCribbageDiscards(
                hand: state.myHand,
                requiredDiscards: legal.requiredDiscards,
                isDealer: isFriendlyCrib
            )
            return [
                "action": "discard_to_crib",
                "card_ids": .array(discardIDs.map { .from($0) }),
            ]

        case "cut_starter":
            guard legal.canCutStarter else { return nil }
            let idx = max(1, min(max(1, state.deckCount - 1), state.deckCount / 2))
            return ["action": "cut_starter", "index": .from(idx)]

        case "pegging":
            if legal.playableCardIDs.isEmpty {
                return legal.canGo ? ["action": "go"] : nil
            }
            let playableSet = Set(legal.playableCardIDs)
            let playableCards = state.myHand.filter { playableSet.contains($0.id) }
            guard !playableCards.isEmpty else {
                return ["action": "play_card", "card_id": .from(legal.playableCardIDs[0])]
            }
            let bestCard = chooseBestCribbagePegCard(
                playableCards: playableCards,
                runningCount: state.runningCount,
                peggingPile: state.peggingPile.map(\.card)
            )
            return ["action": "play_card", "card_id": .from(bestCard.id)]

        case "show":
            if legal.canAdvanceShow {
                return ["action": "advance_show"]
            }
            if legal.canClaimCount {
                let cards = state.currentShow?.cards ?? state.myHand
                if let starter = state.starter, cards.count == 4 {
                    let isCrib = state.currentShow?.isCrib ?? false
                    let exact = scoreCribbageHand(hand: cards, starter: starter, isCrib: isCrib)
                    return ["action": "claim_count", "points": .from(exact)]
                }
                return ["action": "claim_count", "points": 0]
            }
            if legal.canMuggins,
               let show = state.currentShow,
               let cards = show.cards,
               let claimed = show.claimedPoints,
               let starter = state.starter,
               cards.count == 4
            {
                let exact = scoreCribbageHand(hand: cards, starter: starter, isCrib: show.isCrib)
                if claimed != exact {
                    return ["action": "muggins"]
                }
            }
            if legal.canAcceptCount {
                return ["action": "accept_count"]
            }
            return nil

        case "hand_summary":
            return legal.canNextHand ? ["action": "next_hand"] : nil

        default:
            return nil
        }
    }

    private static func chooseBestCribbageDiscards(
        hand: [WireCard],
        requiredDiscards: Int,
        isDealer: Bool
    ) -> [UInt32] {
        guard hand.count > requiredDiscards else {
            return hand.prefix(requiredDiscards).map(\.id)
        }
        let n = hand.count
        var bestScore = Double(-10_000)
        var bestDiscardIndices: [Int] = Array(0..<requiredDiscards)

        if requiredDiscards == 2 {
            for i in 0..<n {
                for j in (i + 1)..<n {
                    let kept = (0..<n).filter { $0 != i && $0 != j }.map { hand[$0] }
                    let tossed = [hand[i], hand[j]]
                    let eval = evaluateCribbageKeep(kept: kept, tossed: tossed, isDealer: isDealer)
                    if eval > bestScore {
                        bestScore = eval
                        bestDiscardIndices = [i, j]
                    }
                }
            }
        } else if requiredDiscards == 1 {
            for i in 0..<n {
                let kept = (0..<n).filter { $0 != i }.map { hand[$0] }
                let tossed = [hand[i]]
                let eval = evaluateCribbageKeep(kept: kept, tossed: tossed, isDealer: isDealer)
                if eval > bestScore {
                    bestScore = eval
                    bestDiscardIndices = [i]
                }
            }
        }
        return bestDiscardIndices.map { hand[$0].id }
    }

    private static func evaluateCribbageKeep(kept: [WireCard], tossed: [WireCard], isDealer: Bool) -> Double {
        var score = Double(scoreCribbageFourCards(kept))
        var cribValue = 0.0
        for card in tossed {
            if card.rank == .five { cribValue += 2.2 }
            if card.rank == .jack { cribValue += 0.4 }
        }
        if tossed.count == 2 {
            let p0 = tossed[0].rank?.pipValueAceLow ?? 0
            let p1 = tossed[1].rank?.pipValueAceLow ?? 0
            if p0 + p1 == 15 { cribValue += 2.0 }
            if tossed[0].rank == tossed[1].rank { cribValue += 2.0 }
            let o0 = tossed[0].rank?.orderAceLow ?? 0
            let o1 = tossed[1].rank?.orderAceLow ?? 0
            if abs(o0 - o1) == 1 { cribValue += 1.1 }
            if tossed[0].suit == tossed[1].suit { cribValue += 0.3 }
        }
        score += isDealer ? cribValue * 0.75 : -cribValue * 0.85
        return score
    }

    private static func scoreCribbageFourCards(_ cards: [WireCard]) -> Int {
        var pts = 0
        let count = cards.count
        // Fifteens
        for mask in 1..<(1 << count) {
            var sum = 0
            var bits = 0
            for idx in 0..<count where (mask & (1 << idx)) != 0 {
                sum += cards[idx].rank?.pipValueAceLow ?? 0
                bits += 1
            }
            if bits >= 2 && sum == 15 { pts += 2 }
        }
        // Pairs
        for i in 0..<count {
            for j in (i + 1)..<count where cards[i].rank == cards[j].rank {
                pts += 2
            }
        }
        // Runs (3 or 4)
        let orders = cards.compactMap { $0.rank?.orderAceLow }
        pts += cribbageRunPoints(orders: orders)
        // 4-card flush
        if count == 4, let firstSuit = cards.first?.suit, cards.allSatisfy({ $0.suit == firstSuit }) {
            pts += 4
        }
        return pts
    }

    /// Exact Cribbage 4-card hand + starter scorer (mirrors Rust `score_cribbage_hand`).
    public static func scoreCribbageHand(hand: [WireCard], starter: WireCard, isCrib: Bool) -> Int {
        guard hand.count == 4 else { return 0 }
        let all = hand + [starter]
        var pts = 0
        // 1. Fifteens
        for mask in 1..<32 {
            var sum = 0
            var bits = 0
            for idx in 0..<5 where (mask & (1 << idx)) != 0 {
                sum += all[idx].rank?.pipValueAceLow ?? 0
                bits += 1
            }
            if bits >= 2 && sum == 15 { pts += 2 }
        }
        // 2. Pairs
        for i in 0..<5 {
            for j in (i + 1)..<5 where all[i].rank == all[j].rank {
                pts += 2
            }
        }
        // 3. Runs
        pts += cribbageRunPoints(orders: all.compactMap { $0.rank?.orderAceLow })
        // 4. Flush
        if let handSuit = hand.first?.suit, hand.allSatisfy({ $0.suit == handSuit }) {
            if starter.suit == handSuit {
                pts += 5
            } else if !isCrib {
                pts += 4
            }
        }
        // 5. His Nobs
        if let starterSuit = starter.suit {
            for c in hand where c.rank == .jack && c.suit == starterSuit {
                pts += 1
            }
        }
        return pts
    }

    private static func cribbageRunPoints(orders: [Int]) -> Int {
        var counts: [Int: Int] = [:]
        for o in orders { counts[o, default: 0] += 1 }
        var total = 0
        var r = 1
        while r <= 13 {
            if counts[r, default: 0] > 0 {
                var end = r
                var mult = 1
                while counts[end, default: 0] > 0 {
                    mult *= counts[end, default: 0]
                    end += 1
                }
                let runLen = end - r
                if runLen >= 3 {
                    total += runLen * mult
                }
                r = end
            } else {
                r += 1
            }
        }
        return total
    }

    private static func chooseBestCribbagePegCard(
        playableCards: [WireCard],
        runningCount: Int,
        peggingPile: [WireCard]
    ) -> WireCard {
        var bestCard = playableCards[0]
        var bestValue = Double(-1_000)

        for card in playableCards {
            let pip = card.rank?.pipValueAceLow ?? 0
            let newCount = runningCount + pip
            var score = Double(immediateCribbagePegPoints(card: card, newCount: newCount, pile: peggingPile)) * 10.0

            // Tactical avoidance: don't lead 5 or leave count at 5 or 21!
            if newCount == 5 || newCount == 21 {
                score -= 4.5
            } else if runningCount == 0 && pip <= 4 {
                score += 1.5
            } else if newCount == 10 || newCount == 11 {
                score -= 1.0
            }
            // Prefer saving small cards (A, 2, 3, 4) for late 31s when no immediate points.
            score += Double(pip) * 0.1

            if score > bestValue {
                bestValue = score
                bestCard = card
            }
        }
        return bestCard
    }

    private static func immediateCribbagePegPoints(card: WireCard, newCount: Int, pile: [WireCard]) -> Int {
        var pts = 0
        if newCount == 15 || newCount == 31 { pts += 2 }

        let combined = pile + [card]
        let n = combined.count
        if n >= 2, let lastRank = card.rank {
            var same = 1
            var i = n - 2
            while i >= 0 {
                if combined[i].rank == lastRank {
                    same += 1
                } else {
                    break
                }
                i -= 1
            }
            if same == 2 { pts += 2 }
            else if same == 3 { pts += 6 }
            else if same >= 4 { pts += 12 }
        }

        if n >= 3 {
            for len in stride(from: n, through: 3, by: -1) {
                let suffix = combined[(n - len)..<n].compactMap { $0.rank?.orderAceLow }.sorted()
                guard suffix.count == len else { continue }
                var distinct = true
                for k in 0..<(len - 1) where suffix[k] == suffix[k + 1] {
                    distinct = false
                    break
                }
                if distinct && (suffix[len - 1] - suffix[0] + 1) == len {
                    pts += len
                    break
                }
            }
        }
        return pts
    }

    // MARK: 5. Bridge AI

    private static func chooseBridgeAction(seatID: String, view: SeatViewSnapshot) -> JSONValue? {
        guard let state = view.bridgeState() else { return nil }
        let legal = state.legal

        switch view.phase {
        case "auction":
            return chooseBridgeAuctionAction(seatID: seatID, state: state, legal: legal)

        case "play":
            if (legal.canAcceptClaim || legal.canRejectClaim), let claim = state.pendingClaim {
                if shouldAcceptBridgeClaim(seatID: seatID, state: state, claim: claim) {
                    if legal.canAcceptClaim { return ["action": "accept_claim"] }
                } else if legal.canRejectClaim {
                    return ["action": "reject_claim"]
                }
                return legal.canAcceptClaim ? ["action": "accept_claim"] : nil
            }
            guard !legal.playableCardIDs.isEmpty else { return nil }
            let pool = state.yourHand + (state.dummyHand ?? [])
            let legalSet = Set(legal.playableCardIDs)
            let legalCards = pool.filter { legalSet.contains($0.id) }
            guard !legalCards.isEmpty else {
                return ["action": "play_card", "card_id": .from(legal.playableCardIDs[0])]
            }
            let chosen = chooseBridgePlayCard(
                playingSeatID: legal.playFromSeat ?? seatID,
                legalCards: legalCards,
                state: state
            )
            return ["action": "play_card", "card_id": .from(chosen.id)]

        case "hand_summary":
            return legal.canNextHand ? ["action": "next_hand"] : nil

        default:
            return nil
        }
    }

    private static func chooseBridgeAuctionAction(
        seatID: String,
        state: BridgeSeatState,
        legal: BridgeLegalActions
    ) -> JSONValue? {
        let hand = state.yourHand
        let hcp = hand.reduce(0) { $0 + ($1.rank?.highCardPoints ?? 0) }
        var suitLengths: [WireSuit: Int] = [.clubs: 0, .diamonds: 0, .hearts: 0, .spades: 0]
        for card in hand {
            if let s = card.suit { suitLengths[s, default: 0] += 1 }
        }
        let lengthsSorted = suitLengths.values.sorted()
        let isBalanced = (lengthsSorted[0] >= 2) && (lengthsSorted.filter { $0 == 2 }.count <= 1)

        let longestSuit = WireSuit.allCases.max { a, b in
            let la = suitLengths[a, default: 0]
            let lb = suitLengths[b, default: 0]
            if la != lb { return la < lb }
            return bridgeSuitPriority(a) < bridgeSuitPriority(b)
        } ?? .spades
        let longestStrain = BridgeStrainWire(rawValue: longestSuit.rawValue) ?? .spades

        let legalOption: (Int, BridgeStrainWire) -> JSONValue? = { level, strain in
            guard legal.legalBids.contains(BridgeBidOption(level: level, strain: strain)) else { return nil }
            return ["action": "bid", "level": .from(level), "strain": .string(strain.rawValue)]
        }

        // 1. Opening bid (no high bid yet)
        if state.auction.highBid == nil {
            if (15...17).contains(hcp) && isBalanced, let nt = legalOption(1, .notrump) {
                return nt
            }
            if hcp >= 12 {
                // Prefer 5-card major over minor
                if suitLengths[.spades, default: 0] >= 5, let bid = legalOption(1, .spades) { return bid }
                if suitLengths[.hearts, default: 0] >= 5, let bid = legalOption(1, .hearts) { return bid }
                if let bid = legalOption(1, longestStrain) { return bid }
            }
            return legal.canPass ? ["action": "pass"] : nil
        }

        // 2. Responding or competing
        if let high = state.auction.highBid,
           let myIdx = state.seats.firstIndex(of: seatID),
           let highIdx = state.seats.firstIndex(of: high.seat)
        {
            let partnerBid = (myIdx % 2) == (highIdx % 2) && (myIdx != highIdx)
            if partnerBid {
                let isMajor = (high.strain == .hearts || high.strain == .spades)
                let isMinor = (high.strain == .clubs || high.strain == .diamonds)
                let hasShortness = lengthsSorted[0] <= 1

                if high.level == 1 {
                    if isMajor, let trumpSuit = high.strain.trumpSuit, suitLengths[trumpSuit, default: 0] >= 3 {
                        if hcp >= 13, let game = legalOption(4, high.strain) { return game }
                        if hcp >= 10, let invite = legalOption(3, high.strain) { return invite }
                        if hcp >= 6, let raise = legalOption(2, high.strain) { return raise }
                    }
                    if isMinor, let trumpSuit = high.strain.trumpSuit {
                        let trumpLen = suitLengths[trumpSuit, default: 0]
                        if hcp >= 13 && (isBalanced || (!hasShortness && trumpLen < 6)),
                           let gnt = legalOption(3, .notrump) {
                            return gnt
                        }
                        if ((trumpLen >= 6 && hcp >= 13) || (trumpLen >= 5 && hasShortness && hcp >= 15)),
                           let minorGame = legalOption(5, high.strain) {
                            return minorGame
                        }
                        if trumpLen >= 4 {
                            if hcp >= 10, let invite = legalOption(3, high.strain) { return invite }
                            if hcp >= 6, let raise = legalOption(2, high.strain) { return raise }
                        }
                    }
                    if hcp >= 13 && isBalanced, let gnt = legalOption(3, .notrump) { return gnt }
                    if hcp >= 6 && hcp <= 10, let rnt = legalOption(1, .notrump) { return rnt }
                    if hcp >= 10 && suitLengths[longestSuit, default: 0] >= 5 {
                        if let b1 = legalOption(1, longestStrain) { return b1 }
                        if let b2 = legalOption(2, longestStrain) { return b2 }
                    }
                } else if high.level == 2 && hcp >= 13 {
                    if isMajor, let trumpSuit = high.strain.trumpSuit, suitLengths[trumpSuit, default: 0] >= 3,
                       let game = legalOption(4, high.strain) {
                        return game
                    }
                    if isMinor, let trumpSuit = high.strain.trumpSuit {
                        let trumpLen = suitLengths[trumpSuit, default: 0]
                        let strongDistributionalFit =
                            (trumpLen >= 6) || (trumpLen >= 5 && hasShortness && hcp >= 15)
                        if strongDistributionalFit, let minorGame = legalOption(5, high.strain) {
                            return minorGame
                        }
                        if isBalanced || !hasShortness, let gnt = legalOption(3, .notrump) {
                            return gnt
                        }
                        if trumpLen >= 4, let invite = legalOption(3, high.strain) {
                            return invite
                        }
                    }
                    if isBalanced || !hasShortness, let gnt = legalOption(3, .notrump) { return gnt }
                }
            } else if myIdx != highIdx {
                // Modest overcall on a strong 5+ suit if level <= 2.
                if hcp >= 13 && suitLengths[longestSuit, default: 0] >= 5 && high.level <= 1 {
                    if let b1 = legalOption(1, longestStrain) { return b1 }
                    if hcp >= 15, let b2 = legalOption(2, longestStrain) { return b2 }
                }
            }
        }

        return legal.canPass ? ["action": "pass"] : nil
    }

    private static func shouldAcceptBridgeClaim(
        seatID: String,
        state: BridgeSeatState,
        claim: BridgeClaimProposalWire
    ) -> Bool {
        guard claim.tricksClaimed >= 0 && claim.tricksClaimed <= claim.remainingTricks else {
            return false
        }
        if claim.tricksClaimed == 0 {
            return true
        }
        let offeredToUs = claim.remainingTricks - claim.tricksClaimed
        let defensiveTricks = estimateBridgeDefensiveTricks(seatID: seatID, state: state)
        return defensiveTricks <= offeredToUs
    }

    private static func estimateBridgeDefensiveTricks(
        seatID: String,
        state: BridgeSeatState
    ) -> Int {
        let trumpSuit = state.contract?.strain.trumpSuit
        let dummyCards = state.dummyExposed ? (state.dummyHand ?? []) : nil
        let dummyTrumpCount = trumpSuit.flatMap { t in dummyCards?.filter { $0.suit == t }.count } ?? 0

        var tricks = 0
        var consumedTrickCardID: UInt32? = nil

        // 1. In-progress trick: count if our side is already locked into winning it, or we play 4th and can win it now.
        if let firstPlay = state.currentTrick.first {
            let ledSuit = firstPlay.card.suit
            var winningPlay = firstPlay
            for play in state.currentTrick.dropFirst() {
                if bridgeBeats(candidate: play.card, over: winningPlay.card, ledSuit: ledSuit, trump: trumpSuit) {
                    winningPlay = play
                }
            }
            let mySide = bridgeSide(for: seatID, seats: state.seats)
            let winnerSide = bridgeSide(for: winningPlay.seat, seats: state.seats)
            if mySide != nil && mySide == winnerSide {
                let isLockedWinner = (winningPlay.card.suit == trumpSuit && winningPlay.card.rank == .ace)
                    || (trumpSuit == nil && winningPlay.card.suit == ledSuit && winningPlay.card.rank == .ace)
                    || state.currentTrick.count == 4
                    || (winningPlay.card.suit == trumpSuit && state.currentTrick.count >= 3)
                if isLockedWinner {
                    tricks += 1
                }
            } else if state.currentTrick.count == 3,
                      !state.currentTrick.contains(where: { $0.seat == seatID })
            {
                let followers = state.yourHand.filter { $0.suit == ledSuit }
                let legalCandidates = followers.isEmpty ? state.yourHand : followers
                let cheapWinner = legalCandidates
                    .filter { bridgeBeats(candidate: $0, over: winningPlay.card, ledSuit: ledSuit, trump: trumpSuit) }
                    .min { ($0.rank?.numericRank ?? 0) < ($1.rank?.numericRank ?? 0) }
                if let winner = cheapWinner {
                    tricks += 1
                    consumedTrickCardID = winner.id
                }
            }
        }

        var bySuit: [WireSuit: [WireRank]] = [:]
        for card in state.yourHand where card.id != consumedTrickCardID {
            if let suit = card.suit, let rank = card.rank {
                bySuit[suit, default: []].append(rank)
            }
        }

        // 2. Trump winners and live trump stoppers in our hand.
        if let trump = trumpSuit, let ranks = bySuit[trump], !ranks.isEmpty {
            let rankSet = Set(ranks)
            let topOrder: [WireRank] = [.ace, .king, .queen, .jack, .ten]
            var contiguousTop = 0
            for r in topOrder {
                if rankSet.contains(r) {
                    contiguousTop += 1
                } else {
                    break
                }
            }
            var trumpTricks = contiguousTop
            if !rankSet.contains(.ace) && rankSet.contains(.king) && ranks.count >= 2 {
                trumpTricks += 1
            }
            if !rankSet.contains(.ace) && !rankSet.contains(.king) && rankSet.contains(.queen) && ranks.count >= 3 {
                trumpTricks += 1
            }
            if !rankSet.contains(.ace) && rankSet.contains(.king) && rankSet.contains(.queen) && rankSet.contains(.jack) && ranks.count >= 4 {
                trumpTricks = max(trumpTricks, 2)
            }
            tricks += trumpTricks
        }

        // 3. High-card winners and stoppers in non-trump suits (or all 4 suits in No-Trump).
        for suit in WireSuit.allCases where suit != trumpSuit {
            guard let ranks = bySuit[suit], !ranks.isEmpty else { continue }
            let rankSet = Set(ranks)
            let dummySuitCount = dummyCards?.filter { $0.suit == suit }.count
            let dummyCanRuffFirstRound = (trumpSuit != nil) && (dummySuitCount == 0) && (dummyTrumpCount > 0)

            if !dummyCanRuffFirstRound {
                if rankSet.contains(.ace) {
                    tricks += 1
                    let dummyCanRuffSecondRound = (trumpSuit != nil) && ((dummySuitCount ?? 2) <= 1) && (dummyTrumpCount > 0)
                    if rankSet.contains(.king) && !dummyCanRuffSecondRound {
                        tricks += 1
                        let dummyCanRuffThirdRound = (trumpSuit != nil) && ((dummySuitCount ?? 3) <= 2) && (dummyTrumpCount > 0)
                        if rankSet.contains(.queen) && !dummyCanRuffThirdRound {
                            tricks += 1
                        }
                    }
                } else if rankSet.contains(.king) && ranks.count >= 2 {
                    let dummyHasAce = dummyCards?.contains { $0.suit == suit && $0.rank == .ace } ?? false
                    if !dummyHasAce && (trumpSuit == nil || rankSet.contains(.queen)) {
                        tricks += 1
                    }
                }
            }
        }

        return min(tricks, state.yourHand.count + (state.currentTrick.isEmpty ? 0 : 1))
    }

    private static func bridgeSuitPriority(_ suit: WireSuit) -> Int {
        switch suit {
        case .clubs: return 0
        case .diamonds: return 1
        case .hearts: return 2
        case .spades: return 3
        }
    }

    private static func chooseBridgePlayCard(
        playingSeatID: String,
        legalCards: [WireCard],
        state: BridgeSeatState
    ) -> WireCard {
        let trumpSuit = state.contract?.strain.trumpSuit
        let orderedLow = legalCards.sorted { a, b in
            let at = (a.suit == trumpSuit) ? 1 : 0
            let bt = (b.suit == trumpSuit) ? 1 : 0
            if at != bt { return at < bt }
            return (a.rank?.numericRank ?? 0) < (b.rank?.numericRank ?? 0)
        }

        // Opening or fresh trick lead: lead top honor of non-trump longest suit, else high card.
        guard let firstPlay = state.currentTrick.first else {
            let nonTrumps = legalCards.filter { $0.suit != trumpSuit }
            let candidates = nonTrumps.isEmpty ? legalCards : nonTrumps
            return candidates.max { ($0.rank?.numericRank ?? 0) < ($1.rank?.numericRank ?? 0) } ?? legalCards[0]
        }

        let ledSuit = firstPlay.card.suit
        var winningPlay = firstPlay
        for play in state.currentTrick.dropFirst() {
            if bridgeBeats(candidate: play.card, over: winningPlay.card, ledSuit: ledSuit, trump: trumpSuit) {
                winningPlay = play
            }
        }

        // Check if partner is currently winning
        let mySide = bridgeSide(for: playingSeatID, seats: state.seats)
        let winnerSide = bridgeSide(for: winningPlay.seat, seats: state.seats)
        if mySide != nil && mySide == winnerSide {
            return orderedLow[0]
        }

        // Try cheapest winning card!
        let winners = legalCards.filter {
            bridgeBeats(candidate: $0, over: winningPlay.card, ledSuit: ledSuit, trump: trumpSuit)
        }.sorted { a, b in
            let at = (a.suit == trumpSuit) ? 1 : 0
            let bt = (b.suit == trumpSuit) ? 1 : 0
            if at != bt { return at < bt }
            return (a.rank?.numericRank ?? 0) < (b.rank?.numericRank ?? 0)
        }
        if let cheapestWin = winners.first {
            return cheapestWin
        }
        return orderedLow[0]
    }

    private static func bridgeSide(for seatID: String, seats: [String]) -> Int? {
        guard let idx = seats.firstIndex(of: seatID) else { return nil }
        return idx % 2
    }

    private static func bridgeBeats(
        candidate: WireCard,
        over best: WireCard,
        ledSuit: WireSuit?,
        trump: WireSuit?
    ) -> Bool {
        let candTrump = (trump != nil && candidate.suit == trump)
        let bestTrump = (trump != nil && best.suit == trump)
        if candTrump && !bestTrump { return true }
        if !candTrump && bestTrump { return false }
        if candTrump && bestTrump {
            return (candidate.rank?.numericRank ?? 0) > (best.rank?.numericRank ?? 0)
        }
        let candFollow = (candidate.suit == ledSuit)
        let bestFollow = (best.suit == ledSuit)
        if candFollow && !bestFollow { return true }
        if candFollow && bestFollow {
            return (candidate.rank?.numericRank ?? 0) > (best.rank?.numericRank ?? 0)
        }
        return false
    }

    // MARK: 6. Tiles AI (Authoritative ENABLE1 Word Builder)

    private struct TilesCandidatePlacement {
        let tileID: UInt32
        let row: Int
        let col: Int
        let assignedLetter: String
        let points: Int
        let isBlank: Bool
    }

    private struct TilesCandidateMove {
        let placements: [TilesCandidatePlacement]
        let score: Int
    }

    private static func chooseTilesAction(seatID: String, view: SeatViewSnapshot) -> JSONValue? {
        guard let state = view.tilesState() else { return nil }
        let legal = state.legal
        let customWords = state.rules.allowCustomHouseWords

        // 1. Handle manual challenge mode (auto-accept valid human words, challenge invalid words).
        if legal.canAccept, let pending = state.pendingChallenge {
            let allValid = pending.words.allSatisfy {
                TilesDictionaryChecker.shared.isValid($0.word, customWords: customWords)
            }
            if !allValid && legal.canChallenge {
                return ["action": "challenge"]
            }
            return ["action": "accept"]
        }

        // 2. Play a valid English word if it's our turn.
        guard legal.canPlayTiles else { return nil }
        if let move = findBestTilesMove(state: state) {
            let placementsJSON: [JSONValue] = move.placements.map { p in
                var obj: [String: JSONValue] = [
                    "tile_id": .from(p.tileID),
                    "row": .from(p.row),
                    "col": .from(p.col),
                ]
                if p.isBlank {
                    obj["assigned_letter"] = .string(p.assignedLetter)
                }
                return .object(obj)
            }
            return [
                "action": "play_tiles",
                "placements": .array(placementsJSON),
            ]
        }

        // 3. Exchange weakest non-blank tiles if bag allows (never sort 0-point blanks first!).
        if legal.canExchange && !state.myRack.isEmpty {
            let toSwap = state.myRack
                .sorted { ($0.letter == nil ? 1 : 0, $0.points, $0.id) < ($1.letter == nil ? 1 : 0, $1.points, $1.id) }
                .prefix(min(3, state.myRack.count))
                .map { JSONValue.from($0.id) }
            return [
                "action": "exchange",
                "tile_ids": .array(toSwap),
            ]
        }

        if legal.canPass {
            return ["action": "pass"]
        }
        return nil
    }

    private static func findBestTilesMove(state: TilesSeatState) -> TilesCandidateMove? {
        let rack = state.myRack
        guard !rack.isEmpty else { return nil }
        let board = state.board
        guard board.count == 15, board.allSatisfy({ $0.count == 15 }) else { return nil }
        let customWords = state.rules.allowCustomHouseWords

        // Collect all occupied cells on the 15x15 board.
        var occupied: [(Int, Int, String)] = []
        for r in 0..<15 {
            for c in 0..<15 {
                if let tile = board[r][c].tile {
                    occupied.append((r, c, tile.letter.uppercased()))
                }
            }
        }

        var bestMove: TilesCandidateMove? = nil

        // Precompute rack ASCII letter frequencies for O(1) candidate pruning.
        var rackFreq = [Int](repeating: 0, count: 26)
        var rackBlanks = 0
        for tile in rack {
            if let l = tile.letter?.uppercased().utf8.first, l >= 65, l <= 90 {
                rackFreq[Int(l - 65)] += 1
            } else {
                rackBlanks += 1
            }
        }
        let canPossiblyForm: (String, UInt8?) -> Bool = { word, anchorByte in
            var used = [Int](repeating: 0, count: 26)
            var blanksLeft = rackBlanks
            var usedAnchor = false
            for byte in word.utf8 {
                guard byte >= 65 && byte <= 90 else { return false }
                let idx = Int(byte - 65)
                if let anchorByte, byte == anchorByte && !usedAnchor {
                    usedAnchor = true
                    continue
                }
                if used[idx] < rackFreq[idx] {
                    used[idx] += 1
                } else if blanksLeft > 0 {
                    blanksLeft -= 1
                } else {
                    return false
                }
            }
            return true
        }

        if occupied.isEmpty {
            // Opening move MUST cover center star (7, 7) and have length >= 2.
            for word in curatedTilesWords {
                guard word.count >= 2 && word.count <= rack.count else { continue }
                guard isFamilySafeBotWord(word) else { continue }
                guard canPossiblyForm(word, nil) else { continue }
                guard let matched = matchRackLetters(for: word, rack: rack) else { continue }
                let startCol = max(0, min(7, 7 - (word.count / 2)))
                if startCol + word.count > 15 { continue }
                guard startCol <= 7 && (startCol + word.count - 1) >= 7 else { continue }
                guard TilesDictionaryChecker.shared.isValid(word, customWords: customWords) else { continue }

                var placements: [TilesCandidatePlacement] = []
                for (i, item) in matched.enumerated() {
                    placements.append(TilesCandidatePlacement(
                        tileID: item.tile.id,
                        row: 7,
                        col: startCol + i,
                        assignedLetter: item.letter,
                        points: item.tile.points,
                        isBlank: item.tile.isBlank
                    ))
                }
                let score = estimateTilesScore(placements: placements, board: board, rackSize: state.rules.rackSize, bingoBonus: state.rules.bingoBonus)
                if bestMove == nil || score > bestMove!.score {
                    bestMove = TilesCandidateMove(placements: placements, score: score)
                }
            }

            // Fallback: check all 2-letter rack permutations against authoritative ENABLE1!
            if bestMove == nil {
                bestMove = searchRackOpeningFallback(rack: rack, board: board, rules: state.rules)
            }
            return bestMove
        }

        // Non-empty board: sample frontier anchors evenly across the ENTIRE 15x15 board (rows 0–14)
        // so the top half is never ignored once >14 tiles are placed, while keeping turns fast.
        let deltas = [(-1, 0), (1, 0), (0, -1), (0, 1)]
        let frontier = occupied.filter { (r, c, _) in
            deltas.contains { dr, dc in
                let nr = r + dr
                let nc = c + dc
                return (0..<15).contains(nr) && (0..<15).contains(nc) && board[nr][nc].tile == nil
            }
        }
        let activeAnchors = frontier.isEmpty ? occupied : frontier
        let maxPrimaryAnchors = 24
        let primaryAnchors: [(Int, Int, String)]
        let fallbackAnchors: [(Int, Int, String)]
        if activeAnchors.count <= maxPrimaryAnchors {
            primaryAnchors = activeAnchors
            fallbackAnchors = []
        } else {
            var pickedIndices = Set<Int>()
            var primaryList: [(Int, Int, String)] = []
            primaryList.reserveCapacity(maxPrimaryAnchors)
            for i in 0..<maxPrimaryAnchors {
                let idx = (i * (activeAnchors.count - 1)) / (maxPrimaryAnchors - 1)
                if pickedIndices.insert(idx).inserted {
                    primaryList.append(activeAnchors[idx])
                }
            }
            var fallbackList: [(Int, Int, String)] = []
            for (idx, item) in activeAnchors.enumerated() where !pickedIndices.contains(idx) {
                fallbackList.append(item)
            }
            primaryAnchors = primaryList
            fallbackAnchors = fallbackList
        }

        let searchCuratedAnchors: ([(Int, Int, String)], Int) -> Void = { anchors, earlyStopScore in
            for (anchorR, anchorC, anchorLetter) in anchors {
                let anchorByte = anchorLetter.utf8.first
                let candidates = curatedWordsByLetter[anchorLetter] ?? []
                for word in candidates {
                    let len = word.utf8.count
                    guard len >= 2 && len <= rack.count + 1 else { continue }
                    guard canPossiblyForm(word, anchorByte) else { continue }
                    let chars = Array(word).map(String.init)

                    for (pos, ch) in chars.enumerated() where ch == anchorLetter {
                        // Horizontal placement along row = anchorR
                        let startC = anchorC - pos
                        if startC >= 0 && startC + len <= 15 {
                            if let move = validateWordPlacement(
                                chars: chars,
                                startRow: anchorR,
                                startCol: startC,
                                dr: 0,
                                dc: 1,
                                rack: rack,
                                board: board,
                                rules: state.rules
                            ) {
                                if bestMove == nil || move.score > bestMove!.score {
                                    bestMove = move
                                    if move.score >= earlyStopScore { return }
                                }
                            }
                        }

                        // Vertical placement along col = anchorC
                        let startR = anchorR - pos
                        if startR >= 0 && startR + len <= 15 {
                            if let move = validateWordPlacement(
                                chars: chars,
                                startRow: startR,
                                startCol: anchorC,
                                dr: 1,
                                dc: 0,
                                rack: rack,
                                board: board,
                                rules: state.rules
                            ) {
                                if bestMove == nil || move.score > bestMove!.score {
                                    bestMove = move
                                    if move.score >= earlyStopScore { return }
                                }
                            }
                        }
                    }
                }
            }
        }

        searchCuratedAnchors(primaryAnchors, 22)
        if bestMove == nil && !fallbackAnchors.isEmpty {
            searchCuratedAnchors(fallbackAnchors, 12)
        }

        // Also try single-tile hooks adjacent to existing tiles across the board.
        if bestMove == nil || bestMove!.score < 12 {
            var checkedCells = Set<Int>()
            let tryHookAnchors: ([(Int, Int, String)]) -> Void = { anchors in
                for (r, c, _) in anchors {
                    for (dr, dc) in deltas {
                        let nr = r + dr
                        let nc = c + dc
                        guard (0..<15).contains(nr), (0..<15).contains(nc), board[nr][nc].tile == nil else { continue }
                        let key = nr * 15 + nc
                        if !checkedCells.insert(key).inserted { continue }

                        var seenLetters = Set<String>()
                        for tile in rack {
                            let lettersToTry: [String]
                            if let l = tile.letter?.uppercased() {
                                lettersToTry = [l]
                            } else {
                                lettersToTry = ["S", "E", "A", "R", "T", "O"]
                            }
                            for letter in lettersToTry {
                                if !tile.isBlank && !seenLetters.insert(letter).inserted { continue }
                                let p = TilesCandidatePlacement(
                                    tileID: tile.id,
                                    row: nr,
                                    col: nc,
                                    assignedLetter: letter,
                                    points: tile.points,
                                    isBlank: tile.isBlank
                                )
                                if let move = validateExactPlacements(
                                    [p],
                                    board: board,
                                    rules: state.rules
                                ) {
                                    if bestMove == nil || move.score > bestMove!.score {
                                        bestMove = move
                                    }
                                }
                            }
                        }
                    }
                }
            }
            tryHookAnchors(primaryAnchors)
            if bestMove == nil && !fallbackAnchors.isEmpty {
                tryHookAnchors(fallbackAnchors)
            }
        }

        return bestMove
    }

    private static func searchRackOpeningFallback(
        rack: [TilesRackTileWire],
        board: [[TilesBoardCellWire]],
        rules: TilesRulesWire
    ) -> TilesCandidateMove? {
        // Try all 2-letter permutations from rack (at most 42 checks).
        let n = rack.count
        for i in 0..<n {
            for j in 0..<n where i != j {
                let li = rack[i].letter?.uppercased() ?? "A"
                let lj = rack[j].letter?.uppercased() ?? "E"
                let word = li + lj
                if isFamilySafeBotWord(word),
                   TilesDictionaryChecker.shared.isValid(word, customWords: rules.allowCustomHouseWords) {
                    let p0 = TilesCandidatePlacement(
                        tileID: rack[i].id, row: 7, col: 7,
                        assignedLetter: li, points: rack[i].points, isBlank: rack[i].isBlank
                    )
                    let p1 = TilesCandidatePlacement(
                        tileID: rack[j].id, row: 7, col: 8,
                        assignedLetter: lj, points: rack[j].points, isBlank: rack[j].isBlank
                    )
                    let score = estimateTilesScore(placements: [p0, p1], board: board, rackSize: rules.rackSize, bingoBonus: rules.bingoBonus)
                    return TilesCandidateMove(placements: [p0, p1], score: score)
                }
            }
        }
        return nil
    }

    private static func matchRackLetters(
        for word: String,
        rack: [TilesRackTileWire]
    ) -> [(tile: TilesRackTileWire, letter: String)]? {
        var remaining = rack
        var out: [(tile: TilesRackTileWire, letter: String)] = []
        for ch in word {
            let s = String(ch)
            if let idx = remaining.firstIndex(where: { $0.letter?.uppercased() == s }) {
                let tile = remaining.remove(at: idx)
                out.append((tile, s))
            } else if let blankIdx = remaining.firstIndex(where: { $0.isBlank }) {
                let tile = remaining.remove(at: blankIdx)
                out.append((tile, s))
            } else {
                return nil
            }
        }
        return out
    }

    private static func validateWordPlacement(
        chars: [String],
        startRow: Int,
        startCol: Int,
        dr: Int,
        dc: Int,
        rack: [TilesRackTileWire],
        board: [[TilesBoardCellWire]],
        rules: TilesRulesWire
    ) -> TilesCandidateMove? {
        let len = chars.count
        // Ensure no stray occupied tiles immediately before or after the word along its axis
        // (or if there are, our exact validator would catch it — fast reject keeps search snappy).
        let beforeR = startRow - dr
        let beforeC = startCol - dc
        if (0..<15).contains(beforeR), (0..<15).contains(beforeC), board[beforeR][beforeC].tile != nil {
            return nil
        }
        let afterR = startRow + dr * len
        let afterC = startCol + dc * len
        if (0..<15).contains(afterR), (0..<15).contains(afterC), board[afterR][afterC].tile != nil {
            return nil
        }

        var remaining = rack
        var placements: [TilesCandidatePlacement] = []

        for i in 0..<len {
            let r = startRow + dr * i
            let c = startCol + dc * i
            let wanted = chars[i]
            if let existing = board[r][c].tile {
                if existing.letter.uppercased() != wanted {
                    return nil
                }
            } else {
                if let idx = remaining.firstIndex(where: { $0.letter?.uppercased() == wanted }) {
                    let t = remaining.remove(at: idx)
                    placements.append(TilesCandidatePlacement(
                        tileID: t.id, row: r, col: c,
                        assignedLetter: wanted, points: t.points, isBlank: false
                    ))
                } else if let bIdx = remaining.firstIndex(where: { $0.isBlank }) {
                    let t = remaining.remove(at: bIdx)
                    placements.append(TilesCandidatePlacement(
                        tileID: t.id, row: r, col: c,
                        assignedLetter: wanted, points: t.points, isBlank: true
                    ))
                } else {
                    return nil
                }
            }
        }

        guard !placements.isEmpty else { return nil }
        return validateExactPlacements(placements, board: board, rules: rules)
    }

    private static func validateExactPlacements(
        _ placements: [TilesCandidatePlacement],
        board: [[TilesBoardCellWire]],
        rules: TilesRulesWire
    ) -> TilesCandidateMove? {
        guard !placements.isEmpty else { return nil }
        var placedMap: [Int: TilesCandidatePlacement] = [:]
        for p in placements {
            placedMap[p.row * 15 + p.col] = p
        }

        let letterAt: (Int, Int) -> String? = { r, c in
            guard (0..<15).contains(r), (0..<15).contains(c) else { return nil }
            if let p = placedMap[r * 15 + c] { return p.assignedLetter }
            return board[r][c].tile?.letter.uppercased()
        }

        let extractWord: (Int, Int, Int, Int) -> (String, Int)? = { sr, sc, dr, dc in
            var r = sr
            var c = sc
            while letterAt(r - dr, c - dc) != nil {
                r -= dr
                c -= dc
            }
            var letters = ""
            var sum = 0
            var wordMult = 1
            while let ch = letterAt(r, c) {
                letters.append(ch)
                if let p = placedMap[r * 15 + c] {
                    var pts = p.points
                    switch board[r][c].bonus {
                    case .dl: pts *= 2
                    case .tl: pts *= 3
                    case .dw, .start: wordMult *= 2
                    case .tw: wordMult *= 3
                    case .none: break
                    }
                    sum += pts
                } else if let existing = board[r][c].tile {
                    sum += existing.points
                }
                r += dr
                c += dc
            }
            return letters.count >= 2 ? (letters, sum * wordMult) : nil
        }

        var formedWords: [(String, Int)] = []
        if placements.count == 1 {
            let p = placements[0]
            if let h = extractWord(p.row, p.col, 0, 1) { formedWords.append(h) }
            if let v = extractWord(p.row, p.col, 1, 0) { formedWords.append(v) }
        } else {
            let sameRow = placements.allSatisfy { $0.row == placements[0].row }
            if sameRow {
                if let main = extractWord(placements[0].row, placements[0].col, 0, 1) {
                    formedWords.append(main)
                }
                for p in placements {
                    if let cross = extractWord(p.row, p.col, 1, 0) {
                        formedWords.append(cross)
                    }
                }
            } else {
                if let main = extractWord(placements[0].row, placements[0].col, 1, 0) {
                    formedWords.append(main)
                }
                for p in placements {
                    if let cross = extractWord(p.row, p.col, 0, 1) {
                        formedWords.append(cross)
                    }
                }
            }
        }

        guard !formedWords.isEmpty else { return nil }
        for (word, _) in formedWords {
            if !isFamilySafeBotWord(word) || !TilesDictionaryChecker.shared.isValid(word, customWords: rules.allowCustomHouseWords) {
                return nil
            }
        }

        let bingo = placements.count >= rules.rackSize ? rules.bingoBonus : 0
        let total = formedWords.reduce(0) { $0 + $1.1 } + bingo
        return TilesCandidateMove(placements: placements, score: total)
    }

    private static func estimateTilesScore(
        placements: [TilesCandidatePlacement],
        board: [[TilesBoardCellWire]],
        rackSize: Int,
        bingoBonus: Int
    ) -> Int {
        var sum = 0
        var wordMult = 1
        for p in placements {
            var pts = p.points
            switch board[p.row][p.col].bonus {
            case .dl: pts *= 2
            case .tl: pts *= 3
            case .dw, .start: wordMult *= 2
            case .tw: wordMult *= 3
            case .none: break
            }
            sum += pts
        }
        return sum * wordMult + (placements.count >= rackSize ? bingoBonus : 0)
    }

    /// Family-safe filter for Solo AI tile play (human dictionary lookups remain governed by ENABLE1).
    /// Blocks racial/ethnic/homophobic/ableist slurs, explicit profanity, and crude vulgar terms from
    /// ever being played by computer tablemates.
    private static let botBlockedExactWords: Set<String> = [
        "anal", "anus", "arse", "arsed", "arses", "ass", "asses", "bitch", "bitchy", "boob", "boobs",
        "booby", "boner", "chink", "chinks", "clit", "clits", "cock", "cocks", "cocky", "coon",
        "coons", "cox", "crap", "craps", "cunt", "cunts", "damn", "damns", "dago", "dagos", "dick",
        "dicks", "dicky", "dike", "dikes", "dildo", "dong", "dung", "dyke", "dykes", "fag", "fags",
        "faggy", "fagot", "fanny", "fart", "farts", "farty", "fuck", "fucks", "fucked", "fucker",
        "gimp", "gook", "gooks", "hell", "hells", "hick", "homo", "homos", "horny", "hump", "jap",
        "japs", "jism", "jizz", "kike", "kikes", "kinky", "kraut", "lewd", "lez", "lezzy", "lube",
        "mick", "micks", "milf", "minge", "muff", "muffs", "nazi", "nazis", "negro", "nigga",
        "nigger", "nips", "nooky", "nude", "orgy", "paki", "pakis", "peed", "penis", "perv", "pimp",
        "pimps", "pipi", "piss", "pissed", "pissy", "poof", "poon", "poop", "poops", "poos", "porn",
        "porno", "porns", "poxy", "prat", "prick", "pube", "pubes", "pubic", "puke", "pupu", "pus",
        "puss", "pussy", "putz", "queer", "rape", "raped", "raper", "rapes", "raping", "rapist",
        "rapists", "rectal", "scat", "screw", "semen", "sex", "sexed", "sexes", "sext", "sexy",
        "shag", "shags", "shat", "shit", "shits", "shitty", "shmo", "sissy", "skag", "skank",
        "slag", "slags", "slave", "slut", "sluts", "smut", "smuts", "snot", "spank", "spaz",
        "sperm", "spic", "spick", "spics", "spik", "spiks", "spunk", "suck", "sucks", "suks",
        "syph", "taint", "tard", "tards", "teat", "teats", "thong", "tit", "titi", "tits", "titty",
        "turd", "turds", "tush", "twat", "twats", "urine", "vagi", "vomit", "vulva", "wank",
        "wanks", "wanky", "welch", "wench", "wetback", "whore", "wog", "wogs", "wop", "wops",
        "wuss", "yid", "yids", "yoni",
    ]

    private static let botBlockedSubstrings: [String] = [
        "nigger", "nigga", "faggot", "fuck", "cunt", "chink", "kike", "spick", "wetback", "bitch",
        "whore", "pussy", "dildo", "penis", "vagina", "clitor", "blowjob", "handjob", "asshole",
        "shit", "twat", "wank", "slut", "porn", "nazi",
    ]

    public static func isFamilySafeBotWord(_ word: String) -> Bool {
        let norm = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard norm.count >= 2,
              norm.unicodeScalars.allSatisfy({ $0.value >= 97 && $0.value <= 122 })
        else {
            return false
        }
        if botBlockedExactWords.contains(norm) {
            return false
        }
        if botBlockedSubstrings.contains(where: { norm.contains($0) }) {
            return false
        }
        return true
    }

    // Curated high-utility 2–5 letter family-safe English crossword words (100% ENABLE1 + supplement verified).
    internal static let curatedTilesWords: [String] = [
        // Standard 2-letter crossword staples
        "AA", "AB", "AD", "AE", "AG", "AH", "AI", "AL", "AM", "AN", "AR", "AS", "AT", "AW", "AX", "AY",
        "BA", "BE", "BI", "BO", "BY", "DA", "DE", "DO", "ED", "EF", "EH", "EL", "EM", "EN", "ER", "ES",
        "ET", "EW", "EX", "FA", "FE", "GI", "GO", "HA", "HE", "HI", "HM", "HO", "ID", "IF", "IN", "IS",
        "IT", "JO", "KA", "KI", "LA", "LI", "LO", "MA", "ME", "MI", "MM", "MO", "MU", "MY", "NA", "NE",
        "NO", "NU", "OD", "OE", "OF", "OH", "OK", "OM", "ON", "OP", "OR", "OS", "OW", "OX", "OY", "PA",
        "PE", "PI", "PO", "QI", "RE", "SH", "SI", "SO", "TA", "TI", "TO", "UH", "UM", "UN", "UP", "US",
        "UT", "WE", "WO", "XI", "XU", "YA", "YE", "YO", "ZA",
        // High-frequency 3-letter words (including Q/Z/X/J/K/V/W helpers)
        "ACE", "ACT", "ADD", "AGE", "AGO", "AID", "AIM", "AIR", "ALE", "ALL", "AND", "ANT", "ANY", "APE", "APT", "ARC",
        "ARE", "ARK", "ARM", "ART", "ASH", "ASK", "ATE", "AWE", "AXE", "BAD", "BAG", "BAN", "BAR", "BAT", "BAY", "BED",
        "BEE", "BEG", "BET", "BIB", "BID", "BIG", "BIN", "BIT", "BOA", "BOB", "BOG", "BOW", "BOX", "BOY", "BUD", "BUG",
        "BUN", "BUS", "BUT", "BUY", "BYE", "CAB", "CAD", "CAM", "CAN", "CAP", "CAR", "CAT", "COB", "COD", "COG", "COP",
        "COT", "COW", "COY", "CRY", "CUB", "CUD", "CUE", "CUP", "CUR", "CUT", "DAB", "DAD", "DAM", "DAY", "DEN", "DEW",
        "DIB", "DID", "DIE", "DIG", "DIM", "DIN", "DIP", "DOC", "DOE", "DOG", "DON", "DOT", "DRY", "DUB", "DUD", "DUE",
        "DUG", "DUN", "DYE", "EAR", "EAT", "EBB", "EEL", "EGG", "EGO", "ELF", "ELK", "ELM", "EMU", "END", "ERA", "ERG",
        "EVE", "EWE", "EYE", "FAD", "FAN", "FAR", "FAT", "FAX", "FED", "FEE", "FEN", "FEW", "FEZ", "FIB", "FIG", "FIN",
        "FIR", "FIT", "FIX", "FLU", "FLY", "FOB", "FOE", "FOG", "FOP", "FOR", "FOX", "FRY", "FUN", "FUR", "GAB", "GAD",
        "GAG", "GAL", "GAP", "GAS", "GAY", "GEL", "GEM", "GET", "GIG", "GIN", "GNU", "GOB", "GOD", "GOT", "GUM", "GUN",
        "GUT", "GUY", "GYM", "HAD", "HAG", "HAM", "HAS", "HAT", "HAY", "HEM", "HEN", "HER", "HEW", "HEX", "HEY", "HID",
        "HIM", "HIP", "HIS", "HIT", "HOB", "HOD", "HOE", "HOG", "HOP", "HOT", "HOW", "HUB", "HUE", "HUG", "HUM", "HUT",
        "ICE", "ICY", "ILL", "IMP", "INK", "INN", "ION", "IRE", "IRK", "ITS", "IVY", "JAB", "JAG", "JAM", "JAR", "JAW",
        "JAY", "JET", "JIG", "JOB", "JOG", "JOT", "JOY", "JUG", "JUT", "KEG", "KEN", "KEY", "KID", "KIN", "KIT", "LAB",
        "LAC", "LAD", "LAG", "LAP", "LAW", "LAX", "LAY", "LEA", "LED", "LEE", "LEG", "LET", "LID", "LIE", "LIP", "LIT",
        "LOB", "LOG", "LOP", "LOT", "LOW", "LOX", "LUG", "LYE", "MAD", "MAG", "MAN", "MAP", "MAR", "MAT", "MAW", "MAX",
        "MAY", "MEN", "MET", "MEW", "MID", "MIX", "MOB", "MOD", "MOM", "MOP", "MOW", "MUD", "MUG", "MUM", "NAB", "NAG",
        "NAP", "NAY", "NET", "NEW", "NIB", "NIL", "NIP", "NIT", "NOB", "NOD", "NOR", "NOT", "NOW", "NUB", "NUN", "NUT",
        "OAF", "OAK", "OAR", "OAT", "ODD", "ODE", "OFF", "OFT", "OHM", "OIL", "OLD", "ONE", "OPT", "ORB", "ORE", "OUR",
        "OUT", "OVA", "OWE", "OWL", "OWN", "PAD", "PAL", "PAN", "PAP", "PAR", "PAT", "PAW", "PAX", "PAY", "PEA", "PEG",
        "PEN", "PEP", "PER", "PET", "PEW", "PIE", "PIG", "PIN", "PIP", "PIT", "PLY", "POD", "POI", "POP", "POT", "POW",
        "POX", "PRO", "PRY", "PUB", "PUG", "PUN", "PUP", "PUT", "QAT", "QIS", "QUA", "RAD", "RAG", "RAM", "RAN", "RAP",
        "RAT", "RAW", "RAY", "RED", "REF", "REP", "RIB", "RID", "RIG", "RIM", "RIP", "ROB", "ROD", "ROE", "ROT", "ROW",
        "RUB", "RUE", "RUG", "RUM", "RUN", "RUT", "RYE", "SAC", "SAD", "SAG", "SAP", "SAT", "SAW", "SAX", "SAY", "SEA",
        "SEE", "SET", "SEW", "SHE", "SHY", "SIB", "SIN", "SIP", "SIR", "SIS", "SIT", "SIX", "SKI", "SKY", "SLY", "SOB",
        "SOD", "SON", "SOP", "SOT", "SOW", "SOX", "SOY", "SPA", "SPY", "STY", "SUB", "SUE", "SUM", "SUN", "SUP", "TAB",
        "TAD", "TAG", "TAN", "TAP", "TAR", "TAT", "TAX", "TEA", "TED", "TEE", "TEN", "THE", "THY", "TIC", "TIE", "TIN",
        "TIP", "TOE", "TOG", "TOM", "TON", "TOO", "TOP", "TOT", "TOW", "TOY", "TRY", "TUB", "TUG", "TUN", "TUX", "TWO",
        "URN", "USE", "VAN", "VAT", "VEE", "VET", "VEX", "VIA", "VIE", "VOW", "WAD", "WAG", "WAN", "WAR", "WAS", "WAX",
        "WAY", "WEB", "WED", "WEE", "WET", "WHO", "WHY", "WIG", "WIN", "WIT", "WOE", "WOK", "WON", "WOO", "WOW", "WRY",
        "YAK", "YAM", "YAP", "YAW", "YEA", "YEN", "YEP", "YES", "YET", "YEW", "YIN", "YIP", "YOU", "YOW", "ZAG", "ZAP",
        "ZAS", "ZAX", "ZED", "ZEE", "ZEN", "ZIG", "ZIN", "ZIP", "ZIT", "ZOO",
        // Common 4–5 letter words
        "ABLE", "ACHE", "ACID", "ACRE", "AGED", "AIDE", "AJAR", "ALSO", "ALTO", "AMID", "ANEW", "APEX",
        "ARCH", "AREA", "ARMY", "ARTS", "ATOM", "AUNT", "AUTO", "AVID", "AWAY", "AXLE", "BABY", "BACK",
        "BADE", "BAIL", "BAIT", "BAKE", "BALD", "BALE", "BALL", "BALM", "BAND", "BANE", "BANG", "BANK",
        "BARE", "BARK", "BARN", "BASE", "BASH", "BASK", "BASS", "BATH", "BAWL", "BEAD", "BEAK", "BEAM",
        "BEAN", "BEAR", "BEAT", "BECK", "BEEF", "BEEN", "BEER", "BEET", "BELL", "BELT", "BEND", "BENT",
        "BERG", "BEST", "BETA", "BIAS", "BIKE", "BILE", "BILL", "BIND", "BIRD", "BITE", "BLAH", "BLED",
        "BLEW", "BLIP", "BLOB", "BLOC", "BLOT", "BLOW", "BLUE", "BLUR", "BOAR", "BOAT", "BODE", "BODY",
        "BOIL", "BOLD", "BOLE", "BOLL", "BOLT", "BOMB", "BOND", "BONE", "BONG", "BONY", "BOOK", "BOOM",
        "BOON", "BOOR", "BOOT", "BORE", "BORN", "BOSS", "BOTH", "BOUT", "BOWL", "BOXY", "BRAD", "BRAG",
        "BRAN", "BRAT", "BRAY", "BRED", "BREW", "BRIE", "BRIG", "BRIM", "BROW", "BUCK", "BUFF", "BULB",
        "BULK", "BULL", "BUMP", "BUNK", "BUNT", "BUOY", "BURN", "BURP", "BURR", "BURY", "BUSH", "BUSY",
        "BUZZ", "BYTE", "CAFE", "CAGE", "CAKE", "CALF", "CALL", "CALM", "CAME", "CAMP", "CANE", "CANT",
        "CAPE", "CARD", "CARE", "CARP", "CART", "CASE", "CASH", "CASK", "CAST", "CAVE", "CELL", "CENT",
        "CHAD", "CHAP", "CHAR", "CHAT", "CHEF", "CHEW", "CHIC", "CHIN", "CHIP", "CHOP", "CHOW", "CHUG",
        "CHUM", "CITE", "CITY", "CLAD", "CLAM", "CLAN", "CLAP", "CLAW", "CLAY", "CLEF", "CLIP", "CLOD",
        "CLOG", "CLOP", "CLOT", "CLUB", "CLUE", "COAL", "COAT", "COAX", "CODE", "COED", "COIF", "COIL",
        "COIN", "COKE", "COLD", "COLE", "COLT", "COMA", "COMB", "COME", "CONE", "CONK", "COOK", "COOL",
        "COOP", "COOT", "COPE", "COPY", "CORD", "CORE", "CORK", "CORM", "CORN", "COST", "COSY", "COTE",
        "COUP", "COVE", "COWL", "COZY", "CRAB", "CRAG", "CRAM", "CRAW", "CREW", "CRIB", "CROP", "CROW",
        "CRUD", "CRUX", "CUBE", "CUFF", "CULL", "CULT", "CURB", "CURD", "CURE", "CURL", "CURT", "CUSP",
        "CUTE", "CYST", "DACE", "DADA", "DAFT", "DALE", "DAME", "DAMP", "DARE", "DARK", "DARN", "DART",
        "DASH", "DATA", "DATE", "DAUB", "DAWN", "DAZE", "DEAD", "DEAF", "DEAL", "DEAN", "DEAR", "DEBT",
        "DECK", "DEED", "DEEM", "DEEP", "DEER", "DEFT", "DEFY", "DELI", "DELL", "DEMO", "DENT", "DENY",
        "DESK", "DEWY", "DIAL", "DICE", "DIED", "DIET", "DIME", "DINE", "DING", "DINT", "DIRE", "DIRK",
        "DIRT", "DISC", "DISH", "DISK", "DIVE", "DOCK", "DODO", "DOER", "DOFF", "DOGE", "DOLE", "DOLL",
        "DOLT", "DOME", "DONE", "DOOM", "DOOR", "DOPE", "DORK", "DORM", "DOSE", "DOTE", "DOTH", "DOUR",
        "DOVE", "DOWN", "DOZE", "DRAB", "DRAG", "DRAM", "DRAW", "DRAY", "DREG", "DREW", "DRIP", "DROP",
        "DRUB", "DRUG", "DRUM", "DUAL", "DUCK", "DUCT", "DUDE", "DUEL", "DUET", "DUKE", "DULL", "DULY",
        "DUMB", "DUMP", "DUNE", "DUNK", "DUPE", "DUSK", "DUST", "DUTY", "DYAD", "DYED", "DYER", "EACH",
        "EARL", "EARN", "EASE", "EAST", "EASY", "EAVE", "ECHO", "ECRU", "EDDY", "EDGE", "EDGY", "EDIT",
        "EGAD", "EGIS", "ELSE", "EMIR", "EMIT", "ENVY", "EPIC", "ERGO", "ETCH", "EURO", "EVEN", "EVER",
        "EVIL", "EXAM", "EXEC", "EXIT", "EXPO", "EYED", "FACE", "FACT", "FADE", "FAIL", "FAIN", "FAIR",
        "FAKE", "FALL", "FAME", "FANG", "FARE", "FARM", "FARO", "FAST", "FATE", "FAUN", "FAUX", "FAWN",
        "FAZE", "FEAR", "FEAT", "FEED", "FEEL", "FEET", "FELL", "FELT", "FEND", "FERN", "FETA", "FETE",
        "FEUD", "FIAT", "FIEF", "FIFE", "FILE", "FILL", "FILM", "FIND", "FINE", "FINK", "FIRE", "FIRM",
        "FISH", "FIST", "FIVE", "FIZZ", "FLAB", "FLAG", "FLAK", "FLAM", "FLAN", "FLAP", "FLAT", "FLAW",
        "FLAX", "FLAY", "FLEA", "FLED", "FLEE", "FLEW", "FLEX", "FLIP", "FLIT", "FLOE", "FLOG", "FLOP",
        "FLOW", "FLUB", "FLUE", "FLUX", "FOAL", "FOAM", "FOCI", "FOIL", "FOLD", "FOLK", "FOND", "FONT",
        "FOOD", "FOOL", "FOOT", "FORD", "FORE", "FORK", "FORM", "FORT", "FOUL", "FOUR", "FOWL", "FRAY",
        "FREE", "FRET", "FROG", "FROM", "FUEL", "FULL", "FUME", "FUND", "FUNK", "FURL", "FURY", "FUSE",
        "FUSS", "FUZE", "FUZZ", "GAFF", "GAGE", "GAIN", "GAIT", "GALA", "GALE", "GALL", "GAME", "GAMY",
        "GANG", "GAPE", "GARB", "GASH", "GASP", "GATE", "GAVE", "GAWK", "GAZE", "GEAR", "GEEK", "GELD",
        "GELT", "GENE", "GENT", "GERM", "GIBE", "GIFT", "GILD", "GILL", "GILT", "GIRD", "GIRL", "GIRT",
        "GIST", "GIVE", "GLAD", "GLEE", "GLEN", "GLIB", "GLOB", "GLOM", "GLOP", "GLOW", "GLUE", "GLUM",
        "GLUT", "GNAT", "GNAW", "GOAD", "GOAL", "GOAT", "GOBS", "GOLD", "GOLF", "GONE", "GONG", "GOOD",
        "GOOF", "GOON", "GOOP", "GORE", "GORY", "GOSH", "GOUT", "GOWN", "GRAB", "GRAD", "GRAM", "GRAY",
        "GREW", "GREY", "GRID", "GRIM", "GRIN", "GRIP", "GRIT", "GROG", "GROW", "GRUB", "GULF", "GULL",
        "GULP", "GUNK", "GURU", "GUSH", "GUST", "GUTS", "GUYS", "GYRO", "HACK", "HAIL", "HAIR", "HAKE",
        "HALE", "HALF", "HALL", "HALO", "HALT", "HAND", "HANG", "HANK", "HARD", "HARE", "HARK", "HARM",
        "HARP", "HART", "HASH", "HASP", "HAST", "HATE", "HATH", "HAUL", "HAVE", "HAWK", "HAZE", "HAZY",
        "HEAD", "HEAL", "HEAP", "HEAR", "HEAT", "HECK", "HEED", "HEEL", "HEFT", "HEIR", "HELD", "HELM",
        "HELP", "HEMP", "HERB", "HERD", "HERE", "HERO", "HERS", "HEWN", "HIDE", "HIGH", "HIKE", "HILL",
        "HILT", "HIND", "HINT", "HIRE", "HISS", "HIVE", "HOAX", "HOBO", "HOCK", "HOED", "HOLD", "HOLE",
        "HOLY", "HOME", "HONE", "HONK", "HOOD", "HOOF", "HOOK", "HOOP", "HOOT", "HOPE", "HOPS", "HORN",
        "HOSE", "HOST", "HOUR", "HOVE", "HOWL", "HUBS", "HUFF", "HUGE", "HULA", "HULK", "HULL", "HUNG",
        "HUNK", "HUNT", "HURL", "HURT", "HUSH", "HUSK", "HYMN", "HYPE", "IBEX", "IBIS", "ICED", "ICON",
        "IDEA", "IDLE", "IDLY", "IDOL", "IFFY", "IGLU", "IKON", "IMAM", "INCH", "INFO", "INKS", "INKY",
        "INNS", "INTO", "IONS", "IOTA", "IRIS", "IRON", "ISLE", "ITCH", "ITEM", "JABS", "JACK", "JADE",
        "JAIL", "JAMB", "JAPE", "JARS", "JAWS", "JAYS", "JAZZ", "JEAN", "JEEP", "JEER", "JELL", "JERK",
        "JEST", "JETS", "JIBE", "JIGS", "JILT", "JINX", "JIVE", "JOBS", "JOCK", "JOEY", "JOGS", "JOHN",
        "JOIN", "JOKE", "JOKY", "JOLT", "JOSH", "JOTS", "JOWL", "JOYS", "JUDO", "JUGS", "JUJU", "JUKE",
        "JUMP", "JUNK", "JURY", "JUST", "JUTE", "JUTS", "KALE", "KAMI", "KART", "KEEL", "KEEN", "KEEP",
        "KEGS", "KELP", "KENO", "KENS", "KEPT", "KERB", "KERN", "KEYS", "KHAN", "KICK", "KIDS", "KILL",
        "KILN", "KILO", "KILT", "KIND", "KING", "KINK", "KISS", "KITE", "KITH", "KITS", "KIWI", "KNEE",
        "KNEW", "KNIT", "KNOB", "KNOT", "KNOW", "KOAN", "KOOK", "KUDU", "LACE", "LACK", "LACY", "LADE",
        "LADY", "LAID", "LAIN", "LAIR", "LAKE", "LAMA", "LAMB", "LAME", "LAMP", "LAND", "LANE", "LANK",
        "LAPS", "LARD", "LARK", "LASH", "LASS", "LAST", "LATE", "LATH", "LAUD", "LAVA", "LAVE", "LAWN",
        "LAWS", "LAYS", "LAZE", "LAZY", "LEAD", "LEAF", "LEAK", "LEAN", "LEAP", "LEEK", "LEER", "LEFT",
        "LEGS", "LEND", "LENS", "LENT", "LESS", "LEST", "LEVY", "LIAR", "LICE", "LICK", "LIDO", "LIDS",
        "LIED", "LIEN", "LIES", "LIEU", "LIFE", "LIFT", "LIKE", "LILT", "LILY", "LIMA", "LIMB", "LIME",
        "LIMN", "LIMO", "LIMP", "LIMY", "LINE", "LING", "LINK", "LINT", "LION", "LIPS", "LIRE", "LISP",
        "LIST", "LITE", "LIVE", "LOAD", "LOAF", "LOAM", "LOAN", "LOBE", "LOBS", "LOCH", "LOCK", "LOCO",
        "LODE", "LOFT", "LOGE", "LOGO", "LOGS", "LOIN", "LOLL", "LONE", "LONG", "LOOK", "LOOM", "LOON",
        "LOOP", "LOOT", "LOPE", "LOPS", "LORD", "LORE", "LORN", "LORY", "LOSE", "LOSS", "LOST", "LOTH",
        "LOTS", "LOUD", "LOUT", "LOVE", "LOWS", "LUAU", "LUCK", "LUGE", "LUGS", "LULL", "LULU", "LUMP",
        "LUNA", "LUNE", "LUNG", "LURE", "LURK", "LUSH", "LUST", "LUTE", "LUXE", "LYNX", "LYRE", "MACE",
        "MACH", "MACK", "MADE", "MAGE", "MAGI", "MAID", "MAIL", "MAIM", "MAIN", "MAKE", "MALE", "MALL",
        "MALT", "MAMA", "MANE", "MANY", "MAPS", "MARE", "MARK", "MARL", "MARS", "MART", "MASH", "MASK",
        "MASS", "MAST", "MATE", "MATH", "MATS", "MAUL", "MAWS", "MAXI", "MAYA", "MAYO", "MAZE", "MAZY",
        "MEAD", "MEAL", "MEAN", "MEAT", "MEEK", "MEET", "MELD", "MELT", "MEMO", "MEND", "MENU", "MEOW",
        "MERE", "MESA", "MESH", "MESS", "META", "METE", "MEWL", "MEWS", "MICA", "MICE", "MIDI", "MIEN",
        "MIFF", "MIKE", "MILD", "MILE", "MILK", "MILL", "MIME", "MIND", "MINE", "MINI", "MINK", "MINT",
        "MINX", "MIRE", "MIRK", "MIRY", "MISE", "MISO", "MISS", "MIST", "MITE", "MITT", "MOAN", "MOAT",
        "MOBS", "MOCK", "MODE", "MODS", "MOIL", "MOLD", "MOLE", "MOLL", "MOLT", "MOLY", "MOMS", "MONK",
        "MONO", "MOOD", "MOOL", "MOON", "MOOR", "MOOT", "MOPE", "MOPS", "MOPY", "MORE", "MORN", "MORT",
        "MOSS", "MOST", "MOTE", "MOTH", "MOUE", "MOVE", "MOWN", "MOWS", "MOXA", "MUCH", "MUCK", "MUDS",
        "MUGS", "MULE", "MULL", "MUMM", "MUMP", "MUMS", "MUON", "MURA", "MURK", "MUSE", "MUSH", "MUSK",
        "MUSS", "MUST", "MUTE", "MUTT", "MYNA", "MYTH", "NABS", "NAGS", "NAIF", "NAIL", "NAME", "NAPE",
        "NAPS", "NARC", "NARD", "NARK", "NARY", "NAVE", "NAVY", "NAYS", "NEAP", "NEAR", "NEAT", "NEBS",
        "NECK", "NEED", "NEON", "NERD", "NESS", "NEST", "NETS", "NEWT", "NEXT", "NIBS", "NICE", "NICK",
        "NIGH", "NINE", "NITE", "NITS", "NIXE", "NOBS", "NOCK", "NODE", "NODS", "NOEL", "NOES", "NOGS",
        "NOIR", "NOME", "NONE", "NOOK", "NOON", "NOPE", "NORM", "NOSE", "NOSH", "NOSY", "NOTA", "NOTE",
        "NOUN", "NOUS", "NOVA", "NOWS", "NUBS", "NUKE", "NULL", "NUMB", "NUNS", "NUTS", "OAFS", "OAKS",
        "OARS", "OAST", "OATH", "OATS", "OBEY", "OBIT", "OBOE", "ODDS", "ODES", "ODOR", "OFFS", "OGLE",
        "OGRE", "OHMS", "OILS", "OILY", "OINK", "OKAY", "OKRA", "OLDS", "OLEO", "OLIO", "OLLA", "OMEN",
        "OMIT", "ONCE", "ONES", "ONLY", "ONTO", "ONUS", "ONYX", "OOZE", "OOZY", "OPAL", "OPEN", "OPTS",
        "OPUS", "ORAL", "ORBS", "ORCA", "ORES", "ORZO", "OTIC", "OTTO", "OUCH", "OURS", "OUST", "OUTS",
        "OUZO", "OVAL", "OVEN", "OVER", "OVUM", "OWED", "OWES", "OWLS", "OWNS", "OXEN", "OXID", "OYEZ",
        "PACE", "PACK", "PACT", "PADS", "PAGE", "PAID", "PAIL", "PAIN", "PAIR", "PALE", "PALL", "PALM",
        "PALP", "PALS", "PANE", "PANG", "PANS", "PANT", "PAPA", "PAPS", "PARA", "PARD", "PARE", "PARK",
        "PARR", "PARS", "PART", "PASE", "PASH", "PASS", "PAST", "PATE", "PATH", "PATS", "PAVE", "PAWL",
        "PAWN", "PAWS", "PAYS", "PEAK", "PEAL", "PEAN", "PEAR", "PEAS", "PEAT", "PECK", "PEEK", "PEEL",
        "PEEN", "PEEP", "PEER", "PEGS", "PELT", "PEND", "PENS", "PENT", "PEON", "PEPO", "PEPS", "PERI",
        "PERK", "PERM", "PERT", "PESO", "PEST", "PETS", "PEWS", "PHAT", "PHEW", "PHIZ", "PHON", "PHOT",
        "PHUT", "PIAL", "PIAN", "PIAS", "PICA", "PICE", "PICK", "PICS", "PIED", "PIER", "PIES", "PIGS",
        "PIKA", "PIKE", "PIKI", "PILE", "PILI", "PILL", "PILY", "PIMA", "PINA", "PINE", "PING", "PINK",
        "PINS", "PINT", "PINY", "PION", "PIPE", "PIPS", "PIPY", "PIRN", "PISH", "PISO", "PITA", "PITH",
        "PITS", "PITY", "PIXY", "PLAN", "PLAT", "PLAY", "PLEA", "PLEB", "PLED", "PLEW", "PLIE", "PLOD",
        "PLOP", "PLOT", "PLOW", "PLOY", "PLUG", "PLUM", "PLUS", "POCK", "POCO", "PODS", "POEM", "POET",
        "POGY", "POIS", "POKE", "POKY", "POLE", "POLL", "POLO", "POLS", "POLY", "POME", "POMP", "POMS",
        "POND", "PONE", "PONG", "PONS", "PONY", "POOD", "POOH", "POOL", "POOR", "POPE", "POPS", "PORE",
        "PORK", "PORT", "POSE", "POSH", "POST", "POSY", "POTS", "POUF", "POUR", "POUT", "POWS", "PRAM",
        "PRAO", "PRAU", "PRAY", "PREE", "PREP", "PREX", "PREY", "PREZ", "PRIG", "PRIM", "PROA", "PROD",
        "PROF", "PROG", "PROM", "PROP", "PROS", "PROW", "PSIS", "PSST", "PUBS", "PUCE", "PUCK", "PUDS",
        "PUFF", "PUGH", "PUGS", "PUJA", "PULA", "PULE", "PULI", "PULL", "PULP", "PULS", "PUMA", "PUMP",
        "PUNA", "PUNG", "PUNK", "PUNS", "PUNT", "PUNY", "PUPA", "PUPS", "PURE", "PURI", "PURL", "PURR",
        "PURS", "PUSH", "PUTS", "PUTT", "PYAS", "PYES", "PYIC", "PYIN", "PYRE", "QAID", "QATS", "QOPH",
        "QUAD", "QUAG", "QUAI", "QUAY", "QUEY", "QUID", "QUIN", "QUIP", "QUIT", "QUIZ", "QUOD", "RACE",
        "RACK", "RACY", "RADS", "RAFF", "RAFT", "RAGA", "RAGE", "RAGI", "RAGS", "RAIA", "RAID", "RAIL",
        "RAIN", "RAJA", "RAKE", "RAKI", "RALE", "RAMI", "RAMP", "RAMS", "RAND", "RANG", "RANI", "RANK",
        "RANT", "RAPS", "RAPT", "RARE", "RASE", "RASH", "RASP", "RATE", "RATH", "RATO", "RATS", "RAVE",
        "RAWS", "RAYA", "RAYS", "RAZE", "RAZZ", "READ", "REAL", "REAM", "REAP", "REAR", "REBS", "RECK",
        "RECS", "REDD", "REDE", "REDO", "REDS", "REED", "REEF", "REEK", "REEL", "REES", "REFS", "REFT",
        "REGS", "REIF", "REIN", "REIS", "RELY", "REMS", "REND", "RENT", "REPO", "REPP", "REPS", "RESH",
        "REST", "RETE", "RETS", "REVS", "RHEA", "RHOS", "RHUS", "RIAL", "RIAS", "RIBS", "RICE", "RICH",
        "RICK", "RIDE", "RIDS", "RIFE", "RIFF", "RIFS", "RIFT", "RIGS", "RILE", "RILL", "RIME", "RIMS",
        "RIMY", "RIND", "RING", "RINK", "RINS", "RIOT", "RIPE", "RIPS", "RISE", "RISK", "RITE", "RITZ",
        "ROAD", "ROAM", "ROAN", "ROAR", "ROBE", "ROBS", "ROCK", "RODE", "RODS", "ROES", "ROIL", "ROLE",
        "ROLF", "ROLL", "ROMP", "ROMS", "ROOD", "ROOF", "ROOK", "ROOM", "ROOT", "ROPE", "ROPY", "ROSE",
        "ROSY", "ROTA", "ROTE", "ROTI", "ROTL", "ROTO", "ROTS", "ROUE", "ROUP", "ROUT", "ROUX", "ROVE",
        "ROWS", "RUBE", "RUBS", "RUBY", "RUCK", "RUDD", "RUDE", "RUED", "RUER", "RUES", "RUFF", "RUGA",
        "RUGS", "RUIN", "RULE", "RULY", "RUMP", "RUMS", "RUNE", "RUNG", "RUNS", "RUNT", "RUSE", "RUSH",
        "RUSK", "RUST", "RUTH", "RUTS", "RYAS", "RYES", "RYKE", "RYND", "RYOT", "SABE", "SABS", "SACK",
        "SACS", "SADE", "SADI", "SAFE", "SAGA", "SAGE", "SAGO", "SAGS", "SAGY", "SAID", "SAIL", "SAIN",
        "SAKE", "SAKI", "SALE", "SALL", "SALP", "SALS", "SALT", "SAME", "SAMP", "SAND", "SANE", "SANG",
        "SANK", "SANS", "SAPS", "SARD", "SARI", "SARK", "SASH", "SASS", "SATE", "SATI", "SAUL", "SAVE",
        "SAWN", "SAWS", "SAYS", "SCAB", "SCAD", "SCAG", "SCAM", "SCAN", "SCAR", "SCOP", "SCOT", "SCOW",
        "SCRY", "SCUD", "SCUM", "SCUP", "SCUT", "SEAL", "SEAM", "SEAR", "SEAS", "SEAT", "SECS", "SECT",
        "SEED", "SEEK", "SEEL", "SEEM", "SEEN", "SEEP", "SEER", "SEES", "SEGO", "SEGS", "SEIF", "SEIS",
        "SELF", "SELL", "SELS", "SEME", "SEMI", "SEND", "SENE", "SENT", "SEPT", "SERA", "SERE", "SERF",
        "SERS", "SETA", "SETS", "SETT", "SEWN", "SEWS", "SHAD", "SHAH", "SHAM", "SHAW", "SHAY", "SHEA",
        "SHED", "SHES", "SHEW", "SHIM", "SHIN", "SHIP", "SHIV", "SHOD", "SHOE", "SHOG", "SHOO", "SHOP",
        "SHOT", "SHOW", "SHRI", "SHUL", "SHUN", "SHUT", "SIAL", "SIBB", "SIBS", "SICE", "SICK", "SICS",
        "SIDE", "SIFT", "SIGH", "SIGN", "SIKE", "SILD", "SILK", "SILL", "SILO", "SILT", "SIMA", "SIMP",
        "SIMS", "SINE", "SING", "SINH", "SINK", "SINS", "SIPE", "SIPS", "SIRE", "SIRS", "SITE", "SITH",
        "SITS", "SIZE", "SIZY", "SKAS", "SKAT", "SKEE", "SKEG", "SKEP", "SKEW", "SKID", "SKIM", "SKIN",
        "SKIP", "SKIS", "SKIT", "SKUA", "SLAB", "SLAM", "SLAP", "SLAT", "SLAW", "SLAY", "SLED", "SLEW",
        "SLID", "SLIM", "SLIP", "SLIT", "SLOB", "SLOE", "SLOG", "SLOP", "SLOT", "SLOW", "SLUB", "SLUE",
        "SLUG", "SLUM", "SLUR", "SMEW", "SMIT", "SMOG", "SMUG", "SNAG", "SNAP", "SNAW", "SNED", "SNIB",
        "SNIP", "SNIT", "SNOB", "SNOG", "SNOW", "SNUB", "SNUG", "SNYE", "SOAK", "SOAP", "SOAR", "SOBS",
        "SOCK", "SODA", "SODS", "SOFA", "SOFT", "SOIL", "SOJA", "SOKE", "SOLA", "SOLD", "SOLE", "SOLI",
        "SOLO", "SOLS", "SOMA", "SOME", "SONE", "SONG", "SONS", "SOOK", "SOON", "SOOT", "SOPH", "SOPS",
        "SORA", "SORB", "SORD", "SORE", "SORI", "SORN", "SORT", "SOTH", "SOTS", "SOUK", "SOUL", "SOUP",
        "SOUR", "SOUS", "SOWN", "SOWS", "SOYA", "SOYS", "SPAE", "SPAN", "SPAR", "SPAS", "SPAT", "SPAY",
        "SPEC", "SPED", "SPEW", "SPIN", "SPIT", "SPIV", "SPOT", "SPRY", "SPUD", "SPUE", "SPUN", "SPUR",
        "SRIS", "STAB", "STAG", "STAR", "STAT", "STAW", "STAY", "STEM", "STEP", "STEW", "STEY", "STIR",
        "STOA", "STOB", "STOP", "STOW", "STUB", "STUD", "STUM", "STUN", "STYE", "SUBA", "SUBS", "SUCH",
        "SUDS", "SUED", "SUER", "SUES", "SUET", "SUGH", "SUIT", "SULK", "SULU", "SUMO", "SUMP", "SUMS",
        "SUNG", "SUNK", "SUNN", "SUNS", "SUPE", "SUPS", "SUQS", "SURA", "SURD", "SURE", "SURF", "SUSS",
        "SWAB", "SWAG", "SWAM", "SWAN", "SWAP", "SWAT", "SWAY", "SWIG", "SWIM", "SWOB", "SWOP", "SWUM",
        "SYBO", "SYCE", "SYKE", "SYLI", "SYNC", "SYNE", "TABS", "TABU", "TACE", "TACH", "TACK", "TACO",
        "TACT", "TADS", "TAEL", "TAGS", "TAIL", "TAIN", "TAKA", "TAKE", "TALA", "TALC", "TALE", "TALI",
        "TALK", "TALL", "TAME", "TAMP", "TAMS", "TANG", "TANK", "TANS", "TAOS", "TAPA", "TAPE", "TAPS",
        "TARE", "TARN", "TARO", "TARP", "TARS", "TART", "TASK", "TASS", "TATE", "TATS", "TAUS", "TAUT",
        "TAVS", "TAWS", "TAXA", "TAXI", "TEAK", "TEAL", "TEAM", "TEAR", "TEAS", "TEDS", "TEED", "TEEL",
        "TEEM", "TEEN", "TEES", "TEFF", "TEGS", "TELA", "TELE", "TELL", "TELS", "TEMP", "TEND", "TENS",
        "TENT", "TEPA", "TERM", "TERN", "TEST", "TETH", "TETS", "TEWS", "TEXT", "THAE", "THAN", "THAT",
        "THAW", "THEE", "THEM", "THEN", "THEW", "THEY", "THIN", "THIO", "THIR", "THIS", "THOU", "THRO",
        "THRU", "THUD", "THUG", "THUS", "TICK", "TICS", "TIDE", "TIDY", "TIED", "TIER", "TIES", "TIFF",
        "TIKE", "TIKI", "TILE", "TILL", "TILS", "TILT", "TIME", "TINE", "TING", "TINS", "TINT", "TINY",
        "TIPI", "TIPS", "TIRE", "TIRL", "TIRO", "TIVY", "TOAD", "TOBY", "TODS", "TODY", "TOEA", "TOED",
        "TOES", "TOFF", "TOFT", "TOFU", "TOGA", "TOGS", "TOIL", "TOIT", "TOKE", "TOLA", "TOLD", "TOLE",
        "TOLL", "TOLU", "TOMB", "TOME", "TOMS", "TONE", "TONG", "TONS", "TONY", "TOOK", "TOOL", "TOOM",
        "TOON", "TOOT", "TOPE", "TOPH", "TOPI", "TOPS", "TORA", "TORC", "TORE", "TORI", "TORN", "TORO",
        "TORR", "TORS", "TORT", "TORY", "TOSH", "TOSS", "TOST", "TOTE", "TOTS", "TOUR", "TOUT", "TOWN",
        "TOWS", "TOWY", "TOYO", "TOYS", "TRAD", "TRAM", "TRAP", "TRAY", "TREE", "TREF", "TREK", "TRET",
        "TREY", "TRIG", "TRIM", "TRIO", "TRIP", "TROD", "TROP", "TROT", "TROW", "TROY", "TRUE", "TRUG",
        "TSAR", "TSKS", "TUBA", "TUBE", "TUBS", "TUCK", "TUFA", "TUFF", "TUFT", "TUGS", "TUIS", "TULE",
        "TUMP", "TUNA", "TUNE", "TUNG", "TUNS", "TUPS", "TURF", "TURK", "TURN", "TUSK", "TUTS", "TUTU",
        "TWAE", "TWAS", "TWEE", "TWIG", "TWIN", "TWIT", "TWOS", "TYEE", "TYER", "TYES", "TYKE", "TYNE",
        "TYPE", "TYPO", "TYPP", "TYPY", "TYRE", "TYRO", "TZAR", "UDOS", "UGHS", "UKES", "ULAN", "ULNA",
        "ULUS", "ULVA", "UMBO", "UMPS", "UNAI", "UNAU", "UNBE", "UNCI", "UNCO", "UNDE", "UNDO", "UNDY",
        "UNIT", "UNTO", "UPAS", "UPBY", "UPDO", "UPON", "URBS", "URDS", "UREA", "URGE", "URIC", "URNS",
        "URSA", "URUS", "USED", "USER", "USES", "UTAS", "UVEA", "VACS", "VAIL", "VAIN", "VAIR", "VALE",
        "VAMP", "VANE", "VANG", "VANS", "VARA", "VARS", "VARY", "VASA", "VASE", "VAST", "VATS", "VATU",
        "VAUS", "VAVS", "VAWS", "VEAL", "VEEP", "VEER", "VEES", "VEIL", "VEIN", "VELA", "VELD", "VENA",
        "VEND", "VENT", "VERA", "VERB", "VERT", "VERY", "VEST", "VETO", "VETS", "VEXT", "VIAL", "VIBE",
        "VICE", "VIDE", "VIED", "VIER", "VIES", "VIEW", "VIGA", "VIGS", "VILE", "VILL", "VIMS", "VINA",
        "VINE", "VINO", "VINY", "VIOL", "VIRL", "VISA", "VISE", "VITA", "VIVA", "VIVE", "VOES", "VOID",
        "VOLE", "VOLT", "VOTE", "VOWS", "VROW", "VUGG", "VUGH", "VUGS", "WABS", "WACK", "WADE", "WADI",
        "WADS", "WADY", "WAES", "WAFF", "WAFT", "WAGE", "WAGS", "WAIF", "WAIL", "WAIN", "WAIR", "WAIT",
        "WAKE", "WALE", "WALK", "WALL", "WALY", "WAME", "WAND", "WANE", "WANS", "WANT", "WANY", "WAPS",
        "WARD", "WARE", "WARK", "WARM", "WARN", "WARP", "WARS", "WART", "WARY", "WASH", "WASP", "WAST",
        "WATS", "WATT", "WAUK", "WAUL", "WAUR", "WAVE", "WAVY", "WAWL", "WAWS", "WAXY", "WAYS", "WEAK",
        "WEAL", "WEAN", "WEAR", "WEBS", "WEDS", "WEED", "WEEK", "WEEL", "WEEN", "WEEP", "WEER", "WEES",
        "WEET", "WEFT", "WEIR", "WEKA", "WELD", "WELL", "WELT", "WEND", "WENS", "WENT", "WEPT", "WERE",
        "WERT", "WEST", "WETS", "WHAM", "WHAP", "WHAT", "WHEE", "WHEN", "WHET", "WHEW", "WHEY", "WHID",
        "WHIG", "WHIM", "WHIN", "WHIP", "WHIR", "WHIT", "WHIZ", "WHOA", "WHOM", "WHOP", "WHYS", "WICH",
        "WICK", "WIDE", "WIFE", "WIGS", "WILD", "WILE", "WILL", "WILT", "WILY", "WIMP", "WIND", "WINE",
        "WING", "WINK", "WINO", "WINS", "WINY", "WIPE", "WIRE", "WIRY", "WISE", "WISH", "WISP", "WISS",
        "WIST", "WITE", "WITH", "WITS", "WIVE", "WOAD", "WOES", "WOKE", "WOKS", "WOLD", "WOLF", "WOMB",
        "WONK", "WONS", "WONT", "WOOD", "WOOF", "WOOL", "WOOS", "WORD", "WORE", "WORK", "WORM", "WORN",
        "WORT", "WOST", "WOTS", "WOVE", "WOWS", "WRAP", "WREN", "WRIT", "WYCH", "WYES", "WYLE", "WYND",
        "WYNN", "WYNS", "WYTE", "XYST", "YACK", "YAFF", "YAGI", "YAKS", "YALD", "YAMS", "YANG", "YANK",
        "YAPS", "YARD", "YARE", "YARN", "YAUD", "YAUP", "YAWL", "YAWN", "YAWP", "YAWS", "YAYS", "YEAH",
        "YEAN", "YEAR", "YEAS", "YECH", "YEGG", "YELD", "YELK", "YELL", "YELP", "YENS", "YERK", "YETI",
        "YETT", "YEUK", "YEWS", "YILL", "YINS", "YIPE", "YIPS", "YIRD", "YIRR", "YLEM", "YOBS", "YOCK",
        "YODH", "YODS", "YOGA", "YOGH", "YOGI", "YOKE", "YOKS", "YOLK", "YOND", "YORE", "YOUR", "YOWE",
        "YOWL", "YOWS", "YUAN", "YUCA", "YUCH", "YUCK", "YUGA", "YUKS", "YULE", "YUPS", "YURT", "YWIS",
        "ZAGS", "ZANY", "ZAPS", "ZARF", "ZEAL", "ZEBU", "ZEDS", "ZEES", "ZEIN", "ZEKS", "ZERK", "ZERO",
        "ZEST", "ZETA", "ZIGS", "ZILL", "ZINC", "ZING", "ZINS", "ZIPS", "ZITI", "ZITS", "ZIZZ", "ZOA",
        "ZONE", "ZONK", "ZOOM", "ZOON", "ZOOS", "ZORI", "ZYME",
        // Classic 5-letter table favorites
        "ABOUT", "ABOVE", "AFTER", "AGAIN", "ALONE", "APPLE", "BEACH", "BEGIN", "BLACK", "BOARD", "BRAIN", "BREAD",
        "BREAK", "BRING", "BROWN", "BUILD", "CARDS", "CHAIR", "CHECK", "CHESS", "CHILD", "CLEAN", "CLEAR", "CLOCK",
        "CLOSE", "CLOUD", "COAST", "COLOR", "COUNT", "COURT", "CRAFT", "CRANE", "CREAM", "CROWN", "DANCE", "DEALT",
        "DREAM", "DRINK", "DRIVE", "EAGLE", "EARLY", "EARTH", "EIGHT", "ENJOY", "EVERY", "EXTRA", "FAITH", "FIELD",
        "FIFTY", "FINAL", "FIRST", "FLAME", "FLASH", "FLOOR", "FOCUS", "FORCE", "FOUND", "FRAME", "FRESH", "FRONT",
        "FRUIT", "FUNNY", "GHOST", "GIANT", "GIVEN", "GLASS", "GLORY", "GRACE", "GRADE", "GRAIN", "GRAND", "GRANT",
        "GRAPE", "GRASS", "GREAT", "GREEN", "GROUP", "GUARD", "GUESS", "GUEST", "GUIDE", "HAPPY", "HEART", "HEAVY",
        "HELLO", "HONEY", "HORSE", "HOTEL", "HOUSE", "HUMAN", "HUMOR", "IDEAL", "IMAGE", "INDEX", "INNER", "INPUT",
        "IVORY", "JAZZY", "JEWEL", "JOINT", "JOKER", "JOLLY", "JUDGE", "JUICE", "JUMBO", "KAYAK", "KINGS", "KNIFE",
        "KNOCK", "KNOWN", "LABEL", "LARGE", "LASER", "LATER", "LAUGH", "LAYER", "LEARN", "LEAST", "LEAVE", "LEGAL",
        "LEMON", "LEVEL", "LIGHT", "LIMIT", "LOCAL", "LOGIC", "LOOSE", "LOVER", "LOWER", "LOYAL", "LUCKY", "LUNCH",
        "MAGIC", "MAJOR", "MAKER", "MAPLE", "MARCH", "MATCH", "MAYBE", "MAYOR", "MEDAL", "MEDIA", "MERCY", "METAL",
        "METER", "MIGHT", "MINOR", "MINUS", "MIXED", "MODEL", "MONEY", "MONTH", "MORAL", "MOTOR", "MOUNT", "MOUSE",
        "MOUTH", "MOVIE", "MUSIC", "NEVER", "NEWLY", "NIGHT", "NOBLE", "NOISE", "NORTH", "NOTED", "NOVEL", "NURSE",
        "OCEAN", "OFFER", "OFTEN", "OLIVE", "ONION", "OPERA", "ORBIT", "ORDER", "OTHER", "OUGHT", "OUTER", "OWNER",
        "OXIDE", "OZONE", "PAINT", "PANEL", "PANIC", "PAPER", "PARTY", "PASTA", "PATCH", "PAUSE", "PEACE", "PEACH",
        "PEARL", "PEDAL", "PENNY", "PERCH", "PHASE", "PHONE", "PHOTO", "PIANO", "PIECE", "PILOT", "PINCH", "PITCH",
        "PIZZA", "PLACE", "PLAIN", "PLANE", "PLANT", "PLATE", "PLAZA", "PLEAD", "PLUCK", "PLUMB", "PLUMP", "PLUSH",
        "POINT", "POISE", "POKER", "POLAR", "PORCH", "POUND", "POWER", "PRESS", "PRICE", "PRIDE", "PRIME", "PRINT",
        "PRIOR", "PRIZE", "PROBE", "PROOF", "PROUD", "PROVE", "PROXY", "PULSE", "PUNCH", "PUPIL", "PUPPY", "PURSE",
        "QUAIL", "QUAKE", "QUART", "QUEEN", "QUERY", "QUEST", "QUEUE", "QUICK", "QUIET", "QUILL", "QUILT", "QUIRK",
        "QUITE", "QUOTA", "QUOTE", "RADAR", "RADIO", "RAISE", "RALLY", "RANCH", "RANGE", "RAPID", "RATIO", "REACH",
        "REACT", "READY", "REALM", "REBEL", "REFER", "REIGN", "RELAX", "RELAY", "RELIC", "REMIT", "RENEW", "REPAY",
        "REPLY", "RESIN", "RIDER", "RIDGE", "RIFLE", "RIGHT", "RIGID", "RIGOR", "RINSE", "RIPEN", "RISEN", "RISKY",
        "RIVAL", "RIVER", "ROAST", "ROBIN", "ROBOT", "ROCKY", "RODEO", "ROGER", "ROGUE", "ROOST", "ROUGE", "ROUGH",
        "ROUND", "ROUTE", "ROVER", "ROWDY", "ROYAL", "RUGBY", "RULER", "RUMBA", "RUMOR", "RURAL", "RUSTY", "SADLY",
        "SAFER", "SAINT", "SALAD", "SALON", "SALSA", "SALTY", "SALVE", "SALVO", "SANDY", "SANER", "SAPPY", "SASSY",
        "SATIN", "SATYR", "SAUCE", "SAUCY", "SAUNA", "SAUTE", "SAVOR", "SAVOY", "SAVVY", "SCALD", "SCALE", "SCALP",
        "SCALY", "SCAMP", "SCANT", "SCARE", "SCARF", "SCARY", "SCENE", "SCENT", "SCION", "SCOFF", "SCOLD", "SCONE",
        "SCOOP", "SCOPE", "SCORE", "SCORN", "SCOUR", "SCOUT", "SCOWL", "SCRAM", "SCRAP", "SCREE", "SCRUB", "SCRUM",
        "SCUBA", "SEDAN", "SEEDY", "SEGUE", "SEIZE", "SENSE", "SEPIA", "SERIF", "SERUM", "SERVE", "SETUP", "SEVEN",
        "SEVER", "SEWER", "SHACK", "SHADE", "SHADY", "SHAFT", "SHAKE", "SHAKY", "SHALE", "SHALL", "SHALT", "SHAME",
        "SHANK", "SHAPE", "SHARD", "SHARE", "SHARK", "SHARP", "SHAVE", "SHAWL", "SHEAF", "SHEAR", "SHEEN", "SHEEP",
        "SHEER", "SHEET", "SHEIK", "SHELF", "SHELL", "SHIED", "SHIFT", "SHINE", "SHINY", "SHIRE", "SHIRK", "SHIRT",
        "SHOAL", "SHOCK", "SHONE", "SHOOK", "SHOOT", "SHORE", "SHORN", "SHORT", "SHOUT", "SHOVE", "SHOWN", "SHOWY",
        "SHREW", "SHRUB", "SHRUG", "SHUCK", "SHUNT", "SHUSH", "SHYLY", "SIEGE", "SIEVE", "SIGHT", "SIGMA", "SILKY",
        "SILLY", "SINCE", "SINEW", "SINGE", "SIREN", "SIXTH", "SIXTY", "SKATE", "SKIER", "SKIFF", "SKILL", "SKIMP",
        "SKIRT", "SKULK", "SKULL", "SKUNK", "SLACK", "SLAIN", "SLANG", "SLANT", "SLASH", "SLATE", "SLEEK", "SLEEP",
        "SLEET", "SLEPT", "SLICE", "SLICK", "SLIDE", "SLIME", "SLIMY", "SLING", "SLINK", "SLOOP", "SLOPE", "SLOSH",
        "SLOTH", "SLUMP", "SLUNG", "SLUNK", "SLURP", "SLUSH", "SLYLY", "SMACK", "SMALL", "SMART", "SMASH", "SMEAR",
        "SMELL", "SMELT", "SMILE", "SMIRK", "SMITE", "SMITH", "SMOCK", "SMOKE", "SMOKY", "SMOTE", "SNACK", "SNAFU",
        "SNAIL", "SNAKE", "SNAKY", "SNARE", "SNARL", "SNEAK", "SNEER", "SNIDE", "SNIFF", "SNIPE", "SNOOP", "SNORE",
        "SNORT", "SNOUT", "SNOWY", "SNUCK", "SNUFF", "SOAPY", "SOBER", "SOGGY", "SOLAR", "SOLID", "SOLVE", "SONAR",
        "SONIC", "SOOTH", "SOOTY", "SORRY", "SOUND", "SOUTH", "SOWER", "SPACE", "SPADE", "SPARE", "SPARK", "SPASM",
        "SPAWN", "SPEAK", "SPEAR", "SPECK", "SPEED", "SPELL", "SPELT", "SPEND", "SPENT", "SPICE", "SPICY", "SPIED",
        "SPIEL", "SPIKE", "SPIKY", "SPILL", "SPILT", "SPINE", "SPINY", "SPIRE", "SPITE", "SPLAT", "SPLIT", "SPOIL",
        "SPOKE", "SPOOF", "SPOOK", "SPOOL", "SPOON", "SPORE", "SPORT", "SPOUT", "SPRAY", "SPREE", "SPRIG", "SPURN",
        "SPURT", "SQUAD", "SQUAT", "SQUIB", "STACK", "STAFF", "STAGE", "STAID", "STAIN", "STAIR", "STAKE", "STALE",
        "STALK", "STALL", "STAMP", "STAND", "STANK", "STARE", "STARK", "START", "STASH", "STATE", "STAVE", "STEAD",
        "STEAK", "STEAL", "STEAM", "STEED", "STEEL", "STEEP", "STEER", "STEIN", "STERN", "STICK", "STIFF", "STILL",
        "STILT", "STING", "STINK", "STINT", "STOCK", "STOIC", "STOKE", "STOLE", "STOMP", "STONE", "STONY", "STOOD",
        "STOOL", "STOOP", "STORE", "STORK", "STORM", "STORY", "STOUT", "STOVE", "STRAP", "STRAW", "STRAY", "STRIP",
        "STRUT", "STUCK", "STUDY", "STUFF", "STUMP", "STUNG", "STUNK", "STUNT", "STYLE", "SUAVE", "SUGAR", "SUING",
        "SUITE", "SULKY", "SULLY", "SUMAC", "SUNNY", "SUPER", "SURER", "SURGE", "SURLY", "SUSHI", "SWAMI", "SWAMP",
        "SWARM", "SWASH", "SWATH", "SWEAR", "SWEAT", "SWEEP", "SWEET", "SWELL", "SWEPT", "SWIFT", "SWILL", "SWINE",
        "SWING", "SWIRL", "SWISH", "SWOON", "SWOOP", "SWORD", "SWORE", "SWORN", "SWUNG", "SYNOD", "SYRUP", "TABBY",
        "TABLE", "TABOO", "TACIT", "TACKY", "TAFFY", "TAKEN", "TAKER", "TALLY", "TALON", "TAMER", "TANGO", "TANGY",
        "TAPER", "TAPIR", "TARDY", "TAROT", "TASTE", "TASTY", "TATTY", "TAUNT", "TAWNY", "TEACH", "TEARY", "TEASE",
        "TEDDY", "TEETH", "TEMPO", "TENET", "TENOR", "TENSE", "TENTH", "TEPEE", "TEPID", "TERRA", "TERSE", "TESTY",
        "THANK", "THEFT", "THEIR", "THEME", "THERE", "THESE", "THETA", "THICK", "THIEF", "THIGH", "THING", "THINK",
        "THIRD", "THORN", "THOSE", "THREE", "THREW", "THROB", "THROW", "THRUM", "THUMB", "THUMP", "THYME", "TIARA",
        "TIBIA", "TIDAL", "TIGER", "TIGHT", "TILDE", "TILES", "TIMER", "TIMID", "TIPSY", "TITAN", "TITHE", "TITLE",
        "TOAST", "TODAY", "TODDY", "TOKEN", "TONAL", "TONGA", "TONIC", "TOOTH", "TOPAZ", "TOPIC", "TORCH", "TORSO",
        "TORUS", "TOTAL", "TOTEM", "TOUCH", "TOUGH", "TOWEL", "TOWER", "TOXIC", "TOXIN", "TRACE", "TRACK", "TRACT",
        "TRADE", "TRAIL", "TRAIN", "TRAIT", "TRAMP", "TRASH", "TRAWL", "TREAD", "TREAT", "TREND", "TRIAD", "TRIAL",
        "TRIBE", "TRICE", "TRICK", "TRIED", "TRIPE", "TRITE", "TROLL", "TROOP", "TROPE", "TROUT", "TROVE", "TRUCE",
        "TRUCK", "TRUER", "TRULY", "TRUMP", "TRUNK", "TRUSS", "TRUST", "TRUTH", "TRYST", "TUBAL", "TUBER", "TULIP",
        "TULLE", "TUMOR", "TUNIC", "TURBO", "TUTOR", "TWANG", "TWEAK", "TWEED", "TWEET", "TWICE", "TWINE", "TWIRL",
        "TWIST", "TWIXT", "TYING", "UDDER", "ULCER", "ULTRA", "UMBRA", "UNCLE", "UNCUT", "UNDER", "UNDID", "UNDUE",
        "UNFED", "UNFIT", "UNIFY", "UNION", "UNITE", "UNITY", "UNLIT", "UNMET", "UNSET", "UNTIE", "UNTIL", "UNWED",
        "UNZIP", "UPPER", "UPSET", "URBAN", "USAGE", "USHER", "USING", "USUAL", "USURP", "UTILE", "UTTER", "VAGUE",
        "VALET", "VALID", "VALOR", "VALUE", "VALVE", "VAPID", "VAPOR", "VAULT", "VAUNT", "VEGAN", "VENOM", "VENUE",
        "VERGE", "VERSE", "VERSO", "VERVE", "VICAR", "VIDEO", "VIGIL", "VIGOR", "VILLA", "VINYL", "VIOLA", "VIPER",
        "VIRAL", "VIRUS", "VISIT", "VISOR", "VISTA", "VITAL", "VIVID", "VIXEN", "VOCAL", "VODKA", "VOGUE", "VOICE",
        "VOILA", "VOTER", "VOUCH", "VOWEL", "VYING", "WACKY", "WAFER", "WAGER", "WAGON", "WAIST", "WAIVE", "WALTZ",
        "WARTY", "WASTE", "WATCH", "WATER", "WAVER", "WAXEN", "WEARY", "WEAVE", "WEDGE", "WEEDY", "WEIGH", "WEIRD",
        "WELSH", "WHACK", "WHALE", "WHARF", "WHEAT", "WHEEL", "WHELP", "WHERE", "WHICH", "WHIFF", "WHILE", "WHINE",
        "WHINY", "WHIRL", "WHISK", "WHITE", "WHOLE", "WHOOP", "WHOSE", "WIDEN", "WIDER", "WIDOW", "WIDTH", "WIELD",
        "WIGHT", "WILLY", "WIMPY", "WINCE", "WINCH", "WINDY", "WISER", "WISPY", "WITCH", "WITTY", "WOKEN", "WOMAN",
        "WOMEN", "WOODY", "WOOER", "WOOLY", "WOOZY", "WORDY", "WORLD", "WORRY", "WORSE", "WORST", "WORTH", "WOULD",
        "WOUND", "WOVEN", "WRACK", "WRATH", "WREAK", "WRECK", "WREST", "WRING", "WRIST", "WRITE", "WRONG", "WROTE",
        "WRUNG", "WRYLY", "YACHT", "YEARN", "YEAST", "YIELD", "YOUNG", "YOUTH", "ZEBRA", "ZESTY", "ZONAL",
    ]

    private static let curatedWordsByLetter: [String: [String]] = {
        var map: [String: [String]] = [:]
        for word in curatedTilesWords {
            var seen = Set<Character>()
            for ch in word where seen.insert(ch).inserted {
                map[String(ch), default: []].append(word)
            }
        }
        return map
    }()
}

// MARK: - Unified Observable Solo Table Session (All 6 Games)

/// `@MainActor` observable session driving any of the 6 pure-Rust engines offline against smart AI tablemates.
@MainActor
@Observable
public final class SoloTableSession {
    public let kind: GameKind
    public let seatIDs: [String]
    public let humanSeatID: String

    public private(set) var view: SeatViewSnapshot
    public private(set) var lastEvent: String
    public private(set) var lastError: String?
    public private(set) var isAIThinking: Bool = false

    private var engine: RustGameSession
    private let rules: JSONValue?
    private let nertsFlipTracker = SoloGameBot.NertsIdleFlipTracker()

    public init(
        kind: GameKind,
        humanName: String = "You",
        seatIDs: [String]? = nil,
        humanSeatID: String? = nil,
        rules: JSONValue? = nil,
        seed: UInt64? = nil
    ) throws {
        let defaults = kind.defaultSoloSeats(humanName: humanName)
        let resolvedSeats = seatIDs ?? defaults.seatIDs
        let resolvedHuman = humanSeatID ?? (resolvedSeats.contains(defaults.humanSeatID) ? defaults.humanSeatID : (resolvedSeats.first ?? "You"))

        let session = try RustGameSession(kind: kind, seatIDs: resolvedSeats, rules: rules, seed: seed)
        let initialView = try session.view(for: resolvedHuman)

        self.kind = kind
        self.seatIDs = resolvedSeats
        self.humanSeatID = resolvedHuman
        self.rules = rules
        self.engine = session
        self.view = initialView
        self.lastEvent = initialView.summary
    }

    public var aiSeatIDs: [String] {
        seatIDs.filter { $0 != humanSeatID }
    }

    public var isHumanTurn: Bool {
        !view.finished && view.activeSeats.contains(humanSeatID)
    }

    public var isSummaryPhase: Bool {
        view.phase == "hand_summary" || view.phase == "round_summary"
    }

    /// Reads the strictly seat-filtered view for any seat (or spectator when `nil`).
    public func view(for seatID: String?) throws -> SeatViewSnapshot {
        try engine.view(for: seatID)
    }

    /// Submits an action on behalf of the human seat.
    @discardableResult
    public func submitHumanAction(_ action: JSONValue) -> Bool {
        lastError = nil
        do {
            let outcome = try engine.applyAction(seatID: humanSeatID, action: action)
            view = outcome.views[humanSeatID] ?? outcome.view
            lastEvent = outcome.result.event
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    /// Advances a single AI seat's move (fetches that AI's private seat view, computes its best legal move,
    /// applies it to the authoritative Rust engine, and refreshes the human player's seat view).
    @discardableResult
    public func stepSingleAIAction(preferredSeatID: String? = nil) -> Bool {
        guard !view.finished else { return false }

        let candidateSeat: String?
        if let preferred = preferredSeatID, preferred != humanSeatID, view.activeSeats.contains(preferred) {
            candidateSeat = preferred
        } else {
            candidateSeat = view.activeSeats.first { $0 != humanSeatID }
        }
        guard let aiSeat = candidateSeat else { return false }

        do {
            let aiView = try engine.view(for: aiSeat)
            guard let action = SoloGameBot.chooseAction(
                for: aiSeat,
                kind: kind,
                seatView: aiView,
                humanSeatID: humanSeatID,
                nertsFlipTracker: nertsFlipTracker
            ) else {
                return false
            }
            let outcome = try engine.applyAction(seatID: aiSeat, action: action)
            if let humanView = outcome.views[humanSeatID] {
                view = humanView
            } else {
                view = try engine.view(for: humanSeatID)
            }
            lastEvent = outcome.result.event
            lastError = nil
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    /// Steps turn-based AI moves until the human needs to act, a hand/round summary pauses for review,
    /// or the game finishes. Returns the number of AI actions applied.
    @discardableResult
    public func stepAIUntilHumanTurn(maxSteps: Int = 40, stopAtSummary: Bool = true) -> Int {
        guard !kind.isRealtime else { return 0 }
        isAIThinking = true
        defer { isAIThinking = false }

        var steps = 0
        while steps < maxSteps && !view.finished {
            if stopAtSummary && isSummaryPhase {
                break
            }
            // In Pitch Exchange / Cribbage Discard / Cribbage CutForDealer, multiple seats can be active
            // simultaneously — step all AI seats cleanly while letting human make their own choice!
            let activeAISeats = view.activeSeats.filter { $0 != humanSeatID }
            if activeAISeats.isEmpty {
                break
            }
            // If it's exclusively the human's turn or we shouldn't race ahead of the human in Bridge/Tiles/Pitch play:
            if view.activeSeats.contains(humanSeatID) && view.phase != "exchange" && view.phase != "discard_to_crib" && view.phase != "cut_for_dealer" {
                break
            }
            guard stepSingleAIAction(preferredSeatID: activeAISeats[0]) else {
                break
            }
            steps += 1
        }
        return steps
    }

    /// Triggers one real-time AI tick for Nerts or Rolling Green Shuffle (ideal for a `Timer` or `Task` loop).
    @discardableResult
    public func stepRealtimeAITick(seatIndexHint: Int? = nil) -> Bool {
        guard kind.isRealtime, !view.finished, !isSummaryPhase else { return false }
        let candidates = view.activeSeats.filter { $0 != humanSeatID }
        guard !candidates.isEmpty else { return false }
        let rawStart = seatIndexHint ?? Int(view.version % UInt64(candidates.count))
        let startIdx = ((rawStart % candidates.count) + candidates.count) % candidates.count
        for offset in 0..<candidates.count {
            let seat = candidates[(startIdx + offset) % candidates.count]
            if stepSingleAIAction(preferredSeatID: seat) {
                return true
            }
        }
        return false
    }

    /// Starts a fresh match with the same seats and rules.
    public func reset(seed: UInt64? = nil) throws {
        nertsFlipTracker.resetAll()
        engine.destroy()
        let fresh = try RustGameSession(kind: kind, seatIDs: seatIDs, rules: rules, seed: seed)
        let freshView = try fresh.view(for: humanSeatID)
        engine = fresh
        view = freshView
        lastEvent = freshView.summary
        lastError = nil
    }
}
