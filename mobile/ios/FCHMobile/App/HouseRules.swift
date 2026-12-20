import FCHMobileCore
import Foundation

/// A sheet edits a value copy. Active games always read their own seat-filtered rules.
struct HouseRules: Equatable, Codable {
    let kind: GameKind
    var seats: Int
    private var fields: [String: JSONValue]

    init(_ kind: GameKind, seats: Int? = nil, saved: JSONValue? = nil) {
        self.kind = kind
        self.seats = seats ?? kind.defaultSoloPlayerCount
        fields = (try? RustGameSession.defaultRules(for: kind).objectValue) ?? [:]
        if kind == .pitch { fields["enable_cut_ritual"] = false }
        fields.merge(saved?.objectValue ?? [:]) { _, saved in saved }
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
    var canCallEqualJoker: Bool {
        hasJokers && seats == 5 && flag("call_partner") && flag("first_joker_high")
    }

    var payload: JSONValue {
        var values = fields
        // A seed in a dealt hand describes that shuffle only.
        values.removeValue(forKey: "seed")
        if kind == .pitch {
            values["call_partner"] = .bool(seats == 5)
            if !canCallEqualJoker { values["allow_call_joker"] = false }
        }
        return .object(values)
    }

    var pitchMode: String {
        switch self["points_mode"].stringValue {
        case "ten": "10-point"
        case "three": flag("award_game_point") ? "4-point" : "3-point"
        default: "13-point"
        }
    }

    var jokerOrder: String { flag("first_joker_high") ? "Equal jokers" : "High and low jokers" }
    var twoRule: String { flag("low_to_captor") ? "Trick winner gets the two" : "Two takes itself" }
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
            parts = [pitchMode, "To \(target)", twoRule]
            if hasJokers { parts.append(jokerOrder) }
            if canCallEqualJoker && flag("allow_call_joker") { parts.append("Joker calls") }
            if flag("enable_cut_ritual") { parts.append("Cut before dealing") }
            if !flag("must_bid_to_win") { parts.append("First to target") }
        case .rollingGreen:
            parts = ["\(count("deck_count")) decks", "\(count("hand_size")) cards each",
                     flag("include_jokers") ? "With jokers" : "Without jokers"]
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
        let count = min(kind.maxPlayers, seats.filter { $0.role.canPlay }.count)
        var setup = HouseRules(kind, seats: count, saved: savedRules[kind.rawValue])
        if kind == .pitch { setup["call_partner"] = .bool(count == 5) }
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
