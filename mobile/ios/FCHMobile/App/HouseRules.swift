import FCHMobileCore
import Foundation

/// A sheet edits a value copy. Active games always read their own seat-filtered rules.
struct HouseRules: Equatable, Codable {
    let kind: GameKind
    var seats: Int
    private var fields: [String: JSONValue]
    /// Preserves and exposes 6-player Pitch house rules in a live lobby before all 6 seats join.
    var preserveSixPlayer: Bool = false

    enum CodingKeys: String, CodingKey {
        case kind, seats, fields
    }

    init(_ kind: GameKind, seats: Int? = nil, saved: JSONValue? = nil, preserveSixPlayer: Bool = false) {
        self.kind = kind
        self.seats = seats ?? kind.defaultSoloPlayerCount
        self.preserveSixPlayer = kind == .pitch && preserveSixPlayer
        fields = (try? RustGameSession.defaultRules(for: kind).objectValue) ?? [:]
        let savedObj = saved?.objectValue ?? [:]
        fields.merge(savedObj) { _, saved in saved }
        if kind == .pitch {
            fields["allow_call_joker"] = false
            fields["enable_cut_ritual"] = false
            let teams = fields["six_player_teams"]?.stringValue == "2v2v2" ? "2v2v2" : "3v3"
            fields["six_player_teams"] = .string(teams)
            if self.seats == 6 || self.preserveSixPlayer {
                if savedObj["stick_dealer"] == nil {
                    fields["stick_dealer"] = true
                }
                let opts = Self.sixMinBidOptions(for: pitchPoints)
                let cur = fields["min_bid"]?.intValue ?? 0
                if savedObj["min_bid"] == nil || !opts.contains(cur) {
                    fields["min_bid"] = .from(Self.sixDefaultMinBid(points: pitchPoints, teams: teams))
                }
                if pitchPoints == 4 {
                    fields["deal_cards"] = 6
                } else {
                    let deal = fields["deal_cards"]?.intValue == 8 ? 8 : 9
                    fields["deal_cards"] = .from(deal)
                }
            } else {
                fields["deal_cards"] = pitchPoints == 4 ? 6 : 9
                fields["min_bid"] = pitchPoints == 4 ? 2 : 5
            }
        }
    }

    init(active view: SeatViewSnapshot) {
        let count = view.state["seats"]?.arrayValue?.count
            ?? view.state["players"]?.arrayValue?.count
            ?? view.kind.defaultSoloPlayerCount
        self.init(view.kind, seats: count, saved: view.state["rules"])
    }

    subscript(_ key: String) -> JSONValue {
        get { fields[key] ?? .null }
        set { fields[key] = newValue }
    }

    func flag(_ key: String) -> Bool { fields[key]?.boolValue == true }
    func count(_ key: String) -> Int { fields[key]?.intValue ?? 0 }
    var target: Int { count("target_score") }
    var hasJokers: Bool { kind == .pitch && self["points_mode"] != "three" }
    var isSixHanded: Bool { kind == .pitch && seats == 6 }
    var showsSixHandedRules: Bool { kind == .pitch && (seats == 6 || preserveSixPlayer) }
    var sixPlayerTeams: String { self["six_player_teams"].stringValue == "2v2v2" ? "2v2v2" : "3v3" }
    var isThreePairs: Bool { isSixHanded && sixPlayerTeams == "2v2v2" }
    var showsThreePairs: Bool { showsSixHandedRules && sixPlayerTeams == "2v2v2" }

    static func sixMinBidOptions(for points: Int) -> [Int] {
        switch points {
        case 10: [4, 5, 6]
        case 4, 3: [2, 3]
        default: [5, 6, 7]
        }
    }

    static func sixDefaultMinBid(points: Int, teams: String) -> Int {
        switch points {
        case 10: teams == "2v2v2" ? 4 : 5
        case 4, 3: 2
        default: teams == "2v2v2" ? 5 : 6
        }
    }

    var pitchSixMinBidOptions: [Int] { Self.sixMinBidOptions(for: pitchPoints) }
    var pitchSixDefaultMinBid: Int { Self.sixDefaultMinBid(points: pitchPoints, teams: sixPlayerTeams) }

    var payload: JSONValue {
        var values = fields
        // A seed in a dealt hand describes that shuffle only.
        values.removeValue(forKey: "seed")
        if kind == .pitch {
            values["call_partner"] = .bool(preserveSixPlayer ? (seats != 4 && seats != 6) : seats == 5)
            values["allow_call_joker"] = false
            values["enable_cut_ritual"] = false
            values["six_player_teams"] = .string(sixPlayerTeams)
            if pitchPoints == 4 {
                values["deal_cards"] = 6
            } else if showsSixHandedRules {
                values["deal_cards"] = .from(count("deal_cards") == 8 ? 8 : 9)
            } else {
                values["deal_cards"] = 9
            }
        }
        return .object(values)
    }

    var pitchPoints: Int {
        switch self["points_mode"].stringValue {
        case "ten": 10
        case "three": flag("award_game_point") ? 4 : 3
        default: 13
        }
    }

    var pitchMode: String { "\(pitchPoints)-point" }
    var pitchDefaultTarget: Int { hasJokers ? 52 : 11 }

    mutating func choosePitchSeats(_ newSeats: Int, keepMinBid: Bool = false, keepStickDealer: Bool = false) {
        guard kind == .pitch, [4, 5, 6].contains(newSeats) else { return }
        let wasSix = seats == 6
        seats = newSeats
        self["call_partner"] = .bool(newSeats == 5)
        let classic = pitchPoints == 4
        if newSeats == 6 {
            if !wasSix {
                if !keepStickDealer { self["stick_dealer"] = true }
                if !keepMinBid { self["min_bid"] = .from(pitchSixDefaultMinBid) }
            }
            self["deal_cards"] = classic ? 6 : .from(count("deal_cards") == 8 ? 8 : 9)
        } else {
            self["deal_cards"] = classic ? 6 : 9
            self["min_bid"] = classic ? 2 : 5
        }
    }

    mutating func chooseSixPlayerTeams(_ teams: String, keepMinBid: Bool = false) {
        guard kind == .pitch else { return }
        let normalized = teams == "2v2v2" ? "2v2v2" : "3v3"
        let wasDefault = count("min_bid") == pitchSixDefaultMinBid
        self["six_player_teams"] = .string(normalized)
        if showsSixHandedRules && !keepMinBid && wasDefault {
            self["min_bid"] = .from(Self.sixDefaultMinBid(points: pitchPoints, teams: normalized))
        }
    }

    mutating func choosePitchPoints(_ points: Int, keepTarget: Bool = false, keepMinBid: Bool = false) {
        guard kind == .pitch, [13, 10, 4].contains(points) else { return }
        let useDefault = !keepTarget && target == pitchDefaultTarget
        let useDefaultMin = !keepMinBid && count("min_bid") == pitchSixDefaultMinBid
        let classic = points == 4
        self["points_mode"] = classic ? "three" : (points == 10 ? "ten" : "thirteen")
        self["award_game_point"] = .bool(classic)
        self["trump_only"] = .bool(!classic)
        self["deal_cards"] = classic ? 6 : (showsSixHandedRules && count("deal_cards") == 8 ? 8 : 9)
        self["keep_cards"] = 6
        if showsSixHandedRules {
            let opts = Self.sixMinBidOptions(for: points)
            let cur = count("min_bid")
            self["min_bid"] = .from((!useDefaultMin && opts.contains(cur)) ? cur : Self.sixDefaultMinBid(points: points, teams: sixPlayerTeams))
        } else {
            self["min_bid"] = classic ? 2 : 5
        }
        self["max_bid"] = .from(points)
        self["allow_moon"] = .bool(!classic)
        if useDefault { self["target_score"] = .from(pitchDefaultTarget) }
    }

    var jokerOrder: String { flag("first_joker_high") ? "Equal jokers" : "High and low jokers" }
    var twoRule: String {
        if hasJokers { return flag("low_to_captor") ? "Trick winner gets the two" : "Two takes itself" }
        return flag("low_to_captor") ? "Trick winner gets low" : "Low takes itself"
    }
    var boardCount: String { self["scoring_mode"] == "count_aloud" ? "Count aloud with Muggins" : "Automatic count" }
    var bridgeScore: String { self["scoring_mode"] == "rubber" ? "Rubber" : "Chicago" }
    var wordCheck: String {
        if flag("auto_challenge_all_words") { return "Look up every word" }
        return flag("free_challenges") ? "Free challenges" : "Missed challenge costs a turn"
    }

    var extraTiles: String {
        let extra = count("extra_high_value_tiles")
        let counts = ["q", "z", "x"].map { extra + count("extra_" + $0) }
        if counts.allSatisfy({ $0 == 0 }) { return "Standard bag" }
        return zip(counts, ["Q", "Z", "X"]).compactMap { $0 > 0 ? "+\($0) \($1)" : nil }.joined(separator: ", ")
    }

    var summary: String {
        var parts: [String] = []
        switch kind {
        case .pitch:
            parts = [pitchMode, "To \(target)"]
            if isSixHanded {
                parts.append(isThreePairs ? "Three teams of 2" : "Two teams of 3")
                if hasJokers {
                    parts.append(count("deal_cards") == 8 ? "8 each + 6 kitty" : "9 each, no kitty")
                }
            }
            parts.append(twoRule)
            if hasJokers { parts.append(jokerOrder) }
            if isSixHanded {
                parts.append("Min bid \(count("min_bid"))")
                parts.append(flag("stick_dealer") ? "Stick dealer" : "All pass redeals")
            }
            parts.append(flag("must_bid_to_win") ? "Bid to win" : "First to \(target)")
        case .rollingGreen:
            parts = [
                "\(count("deck_count")) decks",
                "3s to Kings",
                flag("draw_on_knock") ? "Knocker draws & discards" : "Knocker is done",
                flag("include_jokers") ? "With jokers" : "Without jokers",
            ]
        case .nerts:
            parts = ["\(count("nerts_pile_size"))-card pile", "Flip \(count("flip_count"))", "To \(target)"]
        case .cribbage:
            parts = ["\(target) holes", boardCount]
            if flag("enable_skunk_tracking") { parts.append("Skunks") }
        case .bridge:
            parts = [bridgeScore]
            if count("deals_per_match") > 0 { parts.append("\(count("deals_per_match")) deals") }
            parts.append(flag("allow_undo_agreement") ? "Table-agreed takebacks" : "No takebacks")
        case .tiles:
            parts = [wordCheck, extraTiles, flag("manual_count_aloud") ? "Count aloud" : "Automatic scoring"]
        }
        return parts.joined(separator: " · ")
    }
}

extension LiveHouseRoomState {
    func setup(for kind: GameKind) -> HouseRules {
        let count = invitation?.game == kind ? gamePlayers.count : 0
        let inProgress = invitation?.game == kind && invitation?.inProgress == true
        let saved = inProgress ? invitation?.rules : savedRules[kind.rawValue]
        let expected = !inProgress && invitation?.game == kind ? invitation?.expectedPlayers : nil
        let preserveSix = !inProgress && kind == .pitch && (expected == nil || expected == 6 || count >= 6)
        var setup = HouseRules(kind, seats: count, saved: saved, preserveSixPlayer: preserveSix)
        if kind == .pitch {
            setup["call_partner"] = .bool(preserveSix ? (count != 4 && count != 6) : count == 5)
        }
        return setup
    }
}

extension HouseSessionModel {
    var tableSnapshot: SeatViewSnapshot? {
        switch activeTable {
        case .solo(let solo): solo.view
        case .live(let room): room.activeGame
        case .none: nil
        }
    }

    func tableName(_ id: String) -> String {
        if id == tableSnapshot?.seat { return "You" }
        guard case .live(let room) = activeTable else { return id }
        return room.seats.first { $0.id == id }?.name ?? "Player"
    }
}
