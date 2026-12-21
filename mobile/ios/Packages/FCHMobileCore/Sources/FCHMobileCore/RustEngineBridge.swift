import FCHEngineFFI
import Foundation

// MARK: - Game Kind & Catalog

/// All six authoritative games powered by the bundled pure-Rust `FCHEngine` library.
public enum GameKind: String, CaseIterable, Codable, Equatable, Hashable, Sendable, Identifiable {
    case pitch = "pitch"
    case rollingGreen = "rolling_green"
    case nerts = "nerts"
    case cribbage = "cribbage"
    case bridge = "bridge"
    case tiles = "tiles"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pitch: return "Pitch"
        case .rollingGreen: return "Rolling Green Shuffle"
        case .nerts: return "Nerts"
        case .cribbage: return "Cribbage"
        case .bridge: return "Bridge"
        case .tiles: return "Tiles"
        }
    }

    public var shortTitle: String {
        switch self {
        case .pitch: return "Pitch"
        case .rollingGreen: return "Rolling Green"
        case .nerts: return "Nerts"
        case .cribbage: return "Cribbage"
        case .bridge: return "Bridge"
        case .tiles: return "Tiles"
        }
    }

    public var tagline: String {
        switch self {
        case .pitch:
            return "13-point 54-card Pitch with partnerships or hidden called partner."
        case .rollingGreen:
            return "Four decks face down in a green felt circle — push the wash together between hands."
        case .nerts:
            return "Real-time multiplayer solitaire — your own deck, shared Ace rivers."
        case .cribbage:
            return "Cut, discard to the crib, peg around the board, and count aloud or verify."
        case .bridge:
            return "Four-player partnerships with auction, exposed dummy, and Chicago or Rubber scoring."
        case .tiles:
            return "Crossword tile board with ENABLE1 dictionary checks and free challenges."
        }
    }

    public var minPlayers: Int {
        switch self {
        case .pitch: return 4
        case .rollingGreen: return 2
        case .nerts: return 2
        case .cribbage: return 2
        case .bridge: return 4
        case .tiles: return 2
        }
    }

    public var maxPlayers: Int {
        switch self {
        case .pitch: return 6
        case .rollingGreen: return 8
        case .nerts: return 8
        case .cribbage: return 4
        case .bridge: return 4
        case .tiles: return 4
        }
    }

    public var defaultSoloPlayerCount: Int {
        switch self {
        case .pitch: return 5
        case .rollingGreen: return 4
        case .nerts: return 4
        case .cribbage: return 2
        case .bridge: return 4
        case .tiles: return 2
        }
    }

    public var isRealtime: Bool {
        self == .nerts || self == .rollingGreen
    }

    public var sfSymbolName: String {
        switch self {
        case .pitch: return "suit.heart.fill"
        case .rollingGreen: return "circle.grid.cross.fill"
        case .nerts: return "bolt.fill"
        case .cribbage: return "rectangle.grid.3x2.fill"
        case .bridge: return "suit.spade.fill"
        case .tiles: return "square.grid.3x3.fill"
        }
    }

    /// Default seat roster for solo offline play against AI family tablemates.
    /// For Bridge, human sits at South (index 2) partnered with North (index 0).
    public func defaultSoloSeats(humanName: String = "You") -> (seatIDs: [String], humanSeatID: String) {
        let cleaned = PersonalPrefs.sanitizeDisplayName(humanName)
        let human = cleaned.isEmpty ? "You" : cleaned
        switch self {
        case .pitch:
            return ([human, "Grandpa", "May", "Frank", "Jo"], human)
        case .rollingGreen:
            return ([human, "Grandpa", "May", "Frank"], human)
        case .nerts:
            return ([human, "May", "Frank", "Jo"], human)
        case .cribbage:
            return ([human, "Grandpa"], human)
        case .bridge:
            // Index 0=North, 1=East, 2=South (human), 3=West. NS = [North, South].
            let south = (human == "North" || human == "East" || human == "West") ? "South" : human
            return (["North", "East", south, "West"], south)
        case .tiles:
            return ([human, "Grandpa"], human)
        }
    }

    public func soloSeats(count: Int, humanName: String = "You") -> (seatIDs: [String], humanSeatID: String) {
        var (seats, human) = defaultSoloSeats(humanName: humanName)
        guard self == .pitch else { return (seats, human) }
        if count == 4 {
            seats = Array(seats.prefix(4))
        } else if count == 6 {
            seats.append("Sam")
        }
        return (seats, human)
    }
}

/// Authoritative game catalog entry returned by `fch_ffi_list_games` and `/api/house`.
public struct GameCatalogEntry: Codable, Equatable, Hashable, Sendable, Identifiable {
    public let kind: GameKind
    public let name: String
    public let tagline: String
    public let minPlayers: Int
    public let maxPlayers: Int
    public let realtime: Bool

    public var id: GameKind { kind }

    public enum CodingKeys: String, CodingKey {
        case kind
        case name
        case tagline
        case minPlayers = "min_players"
        case maxPlayers = "max_players"
        case realtime
    }

    public init(
        kind: GameKind,
        name: String,
        tagline: String,
        minPlayers: Int,
        maxPlayers: Int,
        realtime: Bool
    ) {
        self.kind = kind
        self.name = name
        self.tagline = tagline
        self.minPlayers = minPlayers
        self.maxPlayers = maxPlayers
        self.realtime = realtime
    }
}

// MARK: - Dynamic Sendable JSONValue

/// Strictly `Sendable`, lossless JSON value tree for FFI action payloads and protocol messages.
public enum JSONValue: Equatable, Hashable, Sendable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public var isNull: Bool {
        if case .null = self { return true }
        return false
    }

    public var boolValue: Bool? {
        if case .bool(let v) = self { return v }
        return nil
    }

    public var intValue: Int? {
        switch self {
        case .int(let v): return Int(exactly: v)
        case .double(let v) where v.isFinite && v.rounded(.towardZero) == v:
            return Int(exactly: v)
        default:
            return nil
        }
    }

    public var uint32Value: UInt32? {
        switch self {
        case .int(let v) where v >= 0 && v <= Int64(UInt32.max):
            return UInt32(v)
        case .double(let v) where v >= 0 && v <= Double(UInt32.max) && v.rounded(.towardZero) == v:
            return UInt32(v)
        default:
            return nil
        }
    }

    public var uint64Value: UInt64? {
        switch self {
        case .int(let v) where v >= 0:
            return UInt64(v)
        case .double(let v) where v >= 0 && v.isFinite && v.rounded(.towardZero) == v:
            return UInt64(exactly: v)
        default:
            return nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .double(let v): return v
        case .int(let v): return Double(v)
        default: return nil
        }
    }

    public var stringValue: String? {
        if case .string(let v) = self { return v }
        return nil
    }

    public var arrayValue: [JSONValue]? {
        if case .array(let v) = self { return v }
        return nil
    }

    public var objectValue: [String: JSONValue]? {
        if case .object(let v) = self { return v }
        return nil
    }

    public subscript(_ key: String) -> JSONValue? {
        get {
            guard case .object(let dict) = self else { return nil }
            return dict[key]
        }
        set {
            guard case .object(var dict) = self else { return }
            dict[key] = newValue
            self = .object(dict)
        }
    }

    public subscript(_ index: Int) -> JSONValue? {
        guard case .array(let arr) = self, arr.indices.contains(index) else { return nil }
        return arr[index]
    }

    public static func from(_ value: Int) -> JSONValue {
        .int(Int64(value))
    }

    public static func from(_ value: UInt32) -> JSONValue {
        .int(Int64(value))
    }

    public static func from(_ value: UInt64) -> JSONValue {
        if value <= UInt64(Int64.max) {
            return .int(Int64(value))
        }
        return .double(Double(value))
    }

    public static func parse(_ data: Data) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: data)
    }

    public static func parse(_ string: String) throws -> JSONValue {
        try parse(Data(string.utf8))
    }

    public func jsonData(sortedKeys: Bool = false) throws -> Data {
        let encoder = JSONEncoder()
        if sortedKeys {
            encoder.outputFormatting = [.sortedKeys]
        }
        return try encoder.encode(self)
    }

    public func jsonString(sortedKeys: Bool = false) throws -> String {
        let data = try jsonData(sortedKeys: sortedKeys)
        guard let str = String(data: data, encoding: .utf8) else {
            throw RustEngineError.invalidUTF8
        }
        return str
    }

    /// Decodes this JSON subtree into any `Decodable` Swift type.
    public func decode<T: Decodable>(_ type: T.Type) throws -> T {
        let data = try jsonData()
        return try JSONDecoder().decode(type, from: data)
    }

    /// Encodes any `Encodable` Swift value into a `JSONValue`.
    public static func encode<T: Encodable>(_ value: T) throws -> JSONValue {
        let data = try JSONEncoder().encode(value)
        return try JSONDecoder().decode(JSONValue.self, from: data)
    }
}

extension JSONValue: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else if let int = try? container.decode(Int64.self) {
            self = .int(int)
        } else if let uint = try? container.decode(UInt64.self) {
            if uint <= UInt64(Int64.max) {
                self = .int(Int64(uint))
            } else {
                self = .double(Double(uint))
            }
        } else if let double = try? container.decode(Double.self) {
            self = .double(double)
        } else if let string = try? container.decode(String.self) {
            self = .string(string)
        } else if let array = try? container.decode([JSONValue].self) {
            self = .array(array)
        } else if let object = try? container.decode([String: JSONValue].self) {
            self = .object(object)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported JSON value."
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case .bool(let v):
            try container.encode(v)
        case .int(let v):
            try container.encode(v)
        case .double(let v):
            try container.encode(v)
        case .string(let v):
            try container.encode(v)
        case .array(let v):
            try container.encode(v)
        case .object(let v):
            try container.encode(v)
        }
    }
}

extension JSONValue: ExpressibleByNilLiteral {
    public init(nilLiteral: ()) { self = .null }
}

extension JSONValue: ExpressibleByBooleanLiteral {
    public init(booleanLiteral value: Bool) { self = .bool(value) }
}

extension JSONValue: ExpressibleByIntegerLiteral {
    public init(integerLiteral value: Int64) { self = .int(value) }
}

extension JSONValue: ExpressibleByFloatLiteral {
    public init(floatLiteral value: Double) { self = .double(value) }
}

extension JSONValue: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
}

extension JSONValue: ExpressibleByArrayLiteral {
    public init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
}

extension JSONValue: ExpressibleByDictionaryLiteral {
    public init(dictionaryLiteral elements: (String, JSONValue)...) {
        var dict: [String: JSONValue] = [:]
        dict.reserveCapacity(elements.count)
        for (k, v) in elements {
            dict[k] = v
        }
        self = .object(dict)
    }
}

// MARK: - Wire Card Types (Shared by All Card Games)

public enum WireSuit: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    case clubs
    case diamonds
    case hearts
    case spades

    public var playingSuit: PlayingSuit {
        switch self {
        case .clubs: return .clubs
        case .diamonds: return .diamonds
        case .hearts: return .hearts
        case .spades: return .spades
        }
    }

    public var symbol: String { playingSuit.symbol }
    public var isRed: Bool { self == .diamonds || self == .hearts }

    public var sameColorPartner: WireSuit {
        switch self {
        case .clubs: return .spades
        case .spades: return .clubs
        case .diamonds: return .hearts
        case .hearts: return .diamonds
        }
    }

    public init(playingSuit: PlayingSuit) {
        switch playingSuit {
        case .clubs: self = .clubs
        case .diamonds: self = .diamonds
        case .hearts: self = .hearts
        case .spades: self = .spades
        }
    }
}

public enum WireRank: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    case two
    case three
    case four
    case five
    case six
    case seven
    case eight
    case nine
    case ten
    case jack
    case queen
    case king
    case ace

    public var numericRank: Int {
        switch self {
        case .two: return 2
        case .three: return 3
        case .four: return 4
        case .five: return 5
        case .six: return 6
        case .seven: return 7
        case .eight: return 8
        case .nine: return 9
        case .ten: return 10
        case .jack: return 11
        case .queen: return 12
        case .king: return 13
        case .ace: return 14
        }
    }

    public var pipValueAceLow: Int {
        switch self {
        case .ace: return 1
        case .two: return 2
        case .three: return 3
        case .four: return 4
        case .five: return 5
        case .six: return 6
        case .seven: return 7
        case .eight: return 8
        case .nine: return 9
        case .ten, .jack, .queen, .king: return 10
        }
    }

    public var orderAceLow: Int {
        self == .ace ? 1 : numericRank
    }

    public var label: String {
        switch self {
        case .two: return "2"
        case .three: return "3"
        case .four: return "4"
        case .five: return "5"
        case .six: return "6"
        case .seven: return "7"
        case .eight: return "8"
        case .nine: return "9"
        case .ten: return "10"
        case .jack: return "J"
        case .queen: return "Q"
        case .king: return "K"
        case .ace: return "A"
        }
    }

    public var highCardPoints: Int {
        switch self {
        case .ace: return 4
        case .king: return 3
        case .queen: return 2
        case .jack: return 1
        default: return 0
        }
    }
}

public enum WireJokerKind: String, Codable, Equatable, Hashable, Sendable {
    case high
    case low
}

/// Rust `fch_core::CardFace` (`#[serde(tag = "kind", rename_all = "snake_case")]`).
public enum WireCardFace: Codable, Equatable, Hashable, Sendable {
    case standard(suit: WireSuit, rank: WireRank)
    case joker(WireJokerKind)

    private enum CodingKeys: String, CodingKey {
        case kind
        case suit
        case rank
        case joker
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decode(String.self, forKey: .kind)
        switch kind {
        case "standard":
            let suit = try c.decode(WireSuit.self, forKey: .suit)
            let rank = try c.decode(WireRank.self, forKey: .rank)
            self = .standard(suit: suit, rank: rank)
        case "joker":
            let joker = try c.decode(WireJokerKind.self, forKey: .joker)
            self = .joker(joker)
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .kind,
                in: c,
                debugDescription: "Unknown CardFace kind '\(kind)'"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .standard(suit, rank):
            try c.encode("standard", forKey: .kind)
            try c.encode(suit, forKey: .suit)
            try c.encode(rank, forKey: .rank)
        case let .joker(joker):
            try c.encode("joker", forKey: .kind)
            try c.encode(joker, forKey: .joker)
        }
    }
}

/// Rust `fch_core::Card` with distinct physical `id` and `deck_index`.
public struct WireCard: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: UInt32
    public let deckIndex: UInt8
    public let face: WireCardFace

    public enum CodingKeys: String, CodingKey {
        case id
        case deckIndex = "deck_index"
        case face
    }

    public init(id: UInt32, deckIndex: UInt8 = 0, face: WireCardFace) {
        self.id = id
        self.deckIndex = deckIndex
        self.face = face
    }

    public var suit: WireSuit? {
        if case let .standard(suit, _) = face { return suit }
        return nil
    }

    public var rank: WireRank? {
        if case let .standard(_, rank) = face { return rank }
        return nil
    }

    public var joker: WireJokerKind? {
        if case let .joker(j) = face { return j }
        return nil
    }

    public var shortLabel: String {
        switch face {
        case let .standard(suit, rank): return "\(rank.label)\(suit.symbol)"
        case .joker(.high): return "Hi★"
        case .joker(.low): return "Lo☆"
        }
    }

    public var accessibleName: String {
        toPitchCard().accessibleName
    }

    /// Converts any Rust engine card into `PitchCard` so `PlayingCardView` renders cards
    /// consistently across Pitch, Rolling Green, Nerts, Cribbage, and Bridge.
    public func toPitchCard() -> PitchCard {
        switch face {
        case let .standard(suit, rank):
            return .standard(suit: suit.playingSuit, rank: rank.numericRank)
        case .joker(.high):
            return .highJoker
        case .joker(.low):
            return .lowJoker
        }
    }

    public func toPracticeCard() -> PracticeCard? {
        switch face {
        case let .standard(suit, rank):
            return PracticeCard(suit: suit.playingSuit, rank: rank.numericRank)
        case .joker:
            return nil
        }
    }
}

// MARK: - Core FFI Snapshots & Errors

/// Strictly seat-filtered game view matching `fch_core::SeatView`.
public struct SeatViewSnapshot: Codable, Equatable, Sendable {
    public let kind: GameKind
    public let version: UInt64
    public let seat: String?
    public let phase: String
    public let activeSeats: [String]
    public let finished: Bool
    public let scores: [String: Int]
    public let state: JSONValue
    public let legalActions: JSONValue
    public let summary: String

    public enum CodingKeys: String, CodingKey {
        case kind
        case version
        case seat
        case phase
        case activeSeats = "active_seats"
        case finished
        case scores
        case state
        case legalActions = "legal_actions"
        case summary
    }

    public init(
        kind: GameKind,
        version: UInt64,
        seat: String?,
        phase: String,
        activeSeats: [String],
        finished: Bool,
        scores: [String: Int],
        state: JSONValue,
        legalActions: JSONValue,
        summary: String
    ) {
        self.kind = kind
        self.version = version
        self.seat = seat
        self.phase = phase
        self.activeSeats = activeSeats
        self.finished = finished
        self.scores = scores
        self.state = state
        self.legalActions = legalActions
        self.summary = summary
    }

    public func isActive(seatID: String) -> Bool {
        activeSeats.contains(seatID)
    }

    public func pitchState() -> PitchSeatState? {
        guard kind == .pitch, var parsed = try? state.decode(PitchSeatState.self) else { return nil }
        parsed.legal = PitchLegalActions.parse(from: legalActions)
        return parsed
    }

    public func rollingGreenState() -> RollingGreenSeatState? {
        guard kind == .rollingGreen, var parsed = try? state.decode(RollingGreenSeatState.self) else { return nil }
        parsed.legal = RollingGreenLegalActions.parse(from: legalActions)
        return parsed
    }

    public func nertsState() -> NertsSeatState? {
        guard kind == .nerts, var parsed = try? state.decode(NertsSeatState.self) else { return nil }
        parsed.legal = NertsLegalActions.parse(from: legalActions)
        return parsed
    }

    public func cribbageState() -> CribbageSeatState? {
        guard kind == .cribbage, var parsed = try? state.decode(CribbageSeatState.self) else { return nil }
        parsed.legal = CribbageLegalActions.parse(from: legalActions)
        return parsed
    }

    public func bridgeState() -> BridgeSeatState? {
        guard kind == .bridge, var parsed = try? state.decode(BridgeSeatState.self) else { return nil }
        parsed.legal = BridgeLegalActions.parse(from: legalActions)
        return parsed
    }

    public func tilesState() -> TilesSeatState? {
        guard kind == .tiles, var parsed = try? state.decode(TilesSeatState.self) else { return nil }
        parsed.legal = TilesLegalActions.parse(from: legalActions)
        return parsed
    }
}

/// Authoritative action acknowledgement matching `fch_core::ActionResult`.
public struct ActionResultSnapshot: Codable, Equatable, Sendable {
    public let version: UInt64
    public let event: String
    public let finished: Bool
    public let finalScores: [String: Int]?

    public enum CodingKeys: String, CodingKey {
        case version
        case event
        case finished
        case finalScores = "final_scores"
    }
}

/// Full outcome returned by `RustGameSession.applyAction`.
public struct ApplyActionOutcome: Equatable, Sendable {
    public let result: ActionResultSnapshot
    public let view: SeatViewSnapshot
    public let views: [String: SeatViewSnapshot]

    public init(
        result: ActionResultSnapshot,
        view: SeatViewSnapshot,
        views: [String: SeatViewSnapshot]
    ) {
        self.result = result
        self.view = view
        self.views = views
    }
}

public enum RustEngineError: LocalizedError, Equatable, Sendable {
    case nullResponse
    case invalidUTF8
    case decodeFailed(String)
    case engineError(code: String?, message: String)
    case sessionDestroyed

    public var errorDescription: String? {
        switch self {
        case .nullResponse:
            return "The game engine returned an empty response."
        case .invalidUTF8:
            return "The game engine returned non-UTF-8 data."
        case .decodeFailed(let detail):
            return "Could not decode game engine response: \(detail)"
        case .engineError(_, let message):
            return message
        case .sessionDestroyed:
            return "This game session has already been closed."
        }
    }
}

// MARK: - Thread-Safe Rust Game Session Wrapper

/// Thread-safe Swift 6 wrapper around an opaque Rust `GameEngine` handle in `FCHEngine.xcframework`.
/// Automatically destroys the underlying Rust engine handle in `deinit`.
public final class RustGameSession: @unchecked Sendable {
    private let lock = NSLock()
    private var handle: UInt64
    private var cachedViews: [String: SeatViewSnapshot]

    public let kind: GameKind
    public let seatIDs: [String]

    public var initialViews: [String: SeatViewSnapshot] {
        lock.withLock { cachedViews }
    }

    public init(
        kind: GameKind,
        seatIDs: [String],
        rules: JSONValue? = nil,
        seed: UInt64? = nil
    ) throws {
        var request: [String: JSONValue] = [
            "kind": .string(kind.rawValue),
            "seat_ids": .array(seatIDs.map { .string($0) }),
        ]
        if let rules {
            request["rules"] = rules
        }
        if let seed {
            request["seed"] = .from(seed)
        }

        let reqString = try JSONValue.object(request).jsonString()
        let rawData = try reqString.withCString { cStr in
            try Self.takeFFIString(fch_ffi_create_game(cStr))
        }

        let envelope = try Self.decodeCreateResponse(rawData)
        self.handle = envelope.handle
        self.cachedViews = envelope.views
        self.kind = kind
        self.seatIDs = seatIDs
    }

    deinit {
        destroy()
    }

    /// Explicitly frees the underlying Rust engine handle (idempotent).
    public func destroy() {
        let toDestroy: UInt64 = lock.withLock {
            let h = handle
            handle = 0
            return h
        }
        if toDestroy != 0 {
            fch_ffi_destroy_game(toDestroy)
        }
    }

    /// Fetches a strictly seat-filtered `SeatViewSnapshot` (or spectator view when `seatID` is `nil`).
    public func view(for seatID: String?) throws -> SeatViewSnapshot {
        let currentHandle: UInt64 = lock.withLock { handle }
        guard currentHandle != 0 else { throw RustEngineError.sessionDestroyed }

        let rawData: Data
        if let seatID, !seatID.isEmpty {
            rawData = try seatID.withCString { cSeat in
                try Self.takeFFIString(fch_ffi_view_for(currentHandle, cSeat))
            }
        } else {
            rawData = try Self.takeFFIString(fch_ffi_view_for(currentHandle, nil))
        }

        return try Self.decodeViewResponse(rawData)
    }

    /// Applies an authoritative player action to the Rust engine and returns the updated views.
    @discardableResult
    public func applyAction(
        seatID: String,
        action: JSONValue,
        expectedVersion: UInt64? = nil
    ) throws -> ApplyActionOutcome {
        var payload = action
        if let expectedVersion, case .object(var dict) = payload {
            dict["expected_version"] = .from(expectedVersion)
            payload = .object(dict)
        }
        let actionString = try payload.jsonString()

        let outcome: ApplyActionOutcome = try lock.withLock {
            guard handle != 0 else { throw RustEngineError.sessionDestroyed }
            let rawData = try seatID.withCString { cSeat in
                try actionString.withCString { cAction in
                    try Self.takeFFIString(fch_ffi_apply_action(handle, cSeat, cAction))
                }
            }
            let parsed = try Self.decodeApplyResponse(rawData)
            cachedViews = parsed.views
            return parsed
        }
        return outcome
    }

    /// Lists all 6 authoritative games from `fch_games::catalog()`.
    public static func listGames() throws -> [GameCatalogEntry] {
        let rawData = try takeFFIString(fch_ffi_list_games())
        let response: FFIListGamesResponse
        do {
            response = try JSONDecoder().decode(FFIListGamesResponse.self, from: rawData)
        } catch {
            throw RustEngineError.decodeFailed(error.localizedDescription)
        }
        guard response.ok, let catalog = response.catalog else {
            throw RustEngineError.engineError(
                code: response.errorCode,
                message: response.error ?? "Failed to list games."
            )
        }
        return catalog
    }

    /// Fetches the authoritative default rules JSON for a game kind.
    public static func defaultRules(for kind: GameKind) throws -> JSONValue {
        let rawData = try kind.rawValue.withCString { cKind in
            try takeFFIString(fch_ffi_default_rules(cKind))
        }
        let response: FFIDefaultRulesResponse
        do {
            response = try JSONDecoder().decode(FFIDefaultRulesResponse.self, from: rawData)
        } catch {
            throw RustEngineError.decodeFailed(error.localizedDescription)
        }
        guard response.ok, let rules = response.rules else {
            throw RustEngineError.engineError(
                code: response.errorCode,
                message: response.error ?? "Failed to load default rules."
            )
        }
        return rules
    }

    // MARK: - Private FFI Helpers

    private static func takeFFIString(_ ptr: UnsafeMutablePointer<CChar>?) throws -> Data {
        guard let ptr else { throw RustEngineError.nullResponse }
        defer { fch_ffi_free_string(ptr) }
        let len = strlen(ptr)
        return Data(bytes: ptr, count: len)
    }

    private struct FFICreateResponse: Decodable {
        let ok: Bool
        let handle: UInt64?
        let views: [String: SeatViewSnapshot]?
        let error: String?
        let errorCode: String?

        enum CodingKeys: String, CodingKey {
            case ok, handle, views, error
            case errorCode = "error_code"
        }
    }

    private struct FFIViewResponse: Decodable {
        let ok: Bool
        let view: SeatViewSnapshot?
        let error: String?
        let errorCode: String?

        enum CodingKeys: String, CodingKey {
            case ok, view, error
            case errorCode = "error_code"
        }
    }

    private struct FFIApplyResponse: Decodable {
        let ok: Bool
        let result: ActionResultSnapshot?
        let view: SeatViewSnapshot?
        let views: [String: SeatViewSnapshot]?
        let error: String?
        let errorCode: String?

        enum CodingKeys: String, CodingKey {
            case ok, result, view, views, error
            case errorCode = "error_code"
        }
    }

    private struct FFIListGamesResponse: Decodable {
        let ok: Bool
        let catalog: [GameCatalogEntry]?
        let error: String?
        let errorCode: String?

        enum CodingKeys: String, CodingKey {
            case ok, catalog, error
            case errorCode = "error_code"
        }
    }

    private struct FFIDefaultRulesResponse: Decodable {
        let ok: Bool
        let kind: GameKind?
        let rules: JSONValue?
        let error: String?
        let errorCode: String?

        enum CodingKeys: String, CodingKey {
            case ok, kind, rules, error
            case errorCode = "error_code"
        }
    }

    private static func decodeCreateResponse(_ data: Data) throws -> (handle: UInt64, views: [String: SeatViewSnapshot]) {
        let res: FFICreateResponse
        do {
            res = try JSONDecoder().decode(FFICreateResponse.self, from: data)
        } catch {
            throw RustEngineError.decodeFailed(error.localizedDescription)
        }
        guard res.ok, let handle = res.handle, let views = res.views else {
            throw RustEngineError.engineError(
                code: res.errorCode,
                message: res.error ?? "Failed to create game."
            )
        }
        return (handle, views)
    }

    private static func decodeViewResponse(_ data: Data) throws -> SeatViewSnapshot {
        let res: FFIViewResponse
        do {
            res = try JSONDecoder().decode(FFIViewResponse.self, from: data)
        } catch {
            throw RustEngineError.decodeFailed(error.localizedDescription)
        }
        guard res.ok, let view = res.view else {
            throw RustEngineError.engineError(
                code: res.errorCode,
                message: res.error ?? "Failed to read game view."
            )
        }
        return view
    }

    private static func decodeApplyResponse(_ data: Data) throws -> ApplyActionOutcome {
        let res: FFIApplyResponse
        do {
            res = try JSONDecoder().decode(FFIApplyResponse.self, from: data)
        } catch {
            throw RustEngineError.decodeFailed(error.localizedDescription)
        }
        guard res.ok, let result = res.result, let view = res.view, let views = res.views else {
            throw RustEngineError.engineError(
                code: res.errorCode,
                message: res.error ?? "Action rejected by engine."
            )
        }
        return ApplyActionOutcome(result: result, view: view, views: views)
    }
}

// MARK: - 1. Pitch Typed Seat State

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

// MARK: - 2. Rolling Green Shuffle Typed Seat State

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

// MARK: - 3. Nerts Typed Seat State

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

// MARK: - 4. Cribbage Typed Seat State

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

// MARK: - 5. Bridge Typed Seat State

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

// MARK: - 6. Tiles Typed Seat State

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
    public let isEndgame: Bool

    public enum CodingKeys: String, CodingKey {
        case seat, words, points
        case moveNumber = "move_number"
        case cumulativeScore = "cumulative_score"
        case cumulativeScores = "cumulative_scores"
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
