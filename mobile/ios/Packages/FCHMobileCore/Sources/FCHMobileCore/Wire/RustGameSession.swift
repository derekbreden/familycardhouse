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
    case uint(UInt64)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public static func == (lhs: JSONValue, rhs: JSONValue) -> Bool {
        switch (lhs, rhs) {
        case (.null, .null):
            return true
        case (.bool(let a), .bool(let b)):
            return a == b
        case (.int(let a), .int(let b)):
            return a == b
        case (.uint(let a), .uint(let b)):
            return a == b
        case (.int(let a), .uint(let b)):
            return a >= 0 && UInt64(a) == b
        case (.uint(let a), .int(let b)):
            return b >= 0 && a == UInt64(b)
        case (.double(let a), .double(let b)):
            return a == b
        case (.string(let a), .string(let b)):
            return a == b
        case (.array(let a), .array(let b)):
            return a == b
        case (.object(let a), .object(let b)):
            return a == b
        default:
            return false
        }
    }

    public func hash(into hasher: inout Hasher) {
        switch self {
        case .null:
            hasher.combine(0 as UInt8)
        case .bool(let v):
            hasher.combine(1 as UInt8)
            hasher.combine(v)
        case .int(let v) where v >= 0:
            hasher.combine(2 as UInt8)
            hasher.combine(UInt64(v))
        case .uint(let v):
            hasher.combine(2 as UInt8)
            hasher.combine(v)
        case .int(let v):
            hasher.combine(3 as UInt8)
            hasher.combine(v)
        case .double(let v):
            hasher.combine(4 as UInt8)
            hasher.combine(v)
        case .string(let v):
            hasher.combine(5 as UInt8)
            hasher.combine(v)
        case .array(let v):
            hasher.combine(6 as UInt8)
            hasher.combine(v)
        case .object(let v):
            hasher.combine(7 as UInt8)
            hasher.combine(v)
        }
    }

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
        case .uint(let v): return Int(exactly: v)
        case .double(let v) where v.isFinite && v.rounded(.towardZero) == v:
            return Int(exactly: v)
        default:
            return nil
        }
    }

    public var uint32Value: UInt32? {
        switch self {
        case .int(let v):
            return UInt32(exactly: v)
        case .uint(let v):
            return UInt32(exactly: v)
        case .double(let v) where v >= 0 && v <= Double(UInt32.max) && v.rounded(.towardZero) == v:
            return UInt32(v)
        default:
            return nil
        }
    }

    public var uint64Value: UInt64? {
        switch self {
        case .int(let v):
            return UInt64(exactly: v)
        case .uint(let v):
            return v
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
        case .uint(let v): return Double(v)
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
        return .uint(value)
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
            self = .from(uint)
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
        case .uint(let v):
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
    public var textPresentationSymbol: String { playingSuit.textPresentationSymbol }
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

    public var displayShortLabel: String {
        switch face {
        case let .standard(suit, rank): return "\(rank.label)\(suit.textPresentationSymbol)"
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
}

// MARK: - Core FFI Snapshots & Errors

/// Strictly seat-filtered game view matching `fch_core::SeatView`.
/// Per-game typed decoders (`pitchState()`, `bridgeState()`, `cribbageState()`, `nertsState()`,
/// `rollingGreenState()`, `tilesState()`) live in `Wire/<Game>Wire.swift`.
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

    /// Chooses a legal Solo AI action for `seatID` using this handle's isolated Rust `BotMemory`.
    /// Returns `nil` when the game is finished or the bot has no productive move.
    public func chooseBotAction(for seatID: String) throws -> JSONValue? {
        try lock.withLock {
            guard handle != 0 else { throw RustEngineError.sessionDestroyed }
            let rawData = try seatID.withCString { cSeat in
                try Self.takeFFIString(fch_ffi_choose_bot_action(handle, cSeat))
            }
            return try Self.decodeBotActionResponse(rawData)
        }
    }

    /// Resets the per-session Rust `BotMemory` attached to this game handle.
    public func resetBotMemory() {
        let currentHandle: UInt64 = lock.withLock { handle }
        if currentHandle != 0 {
            fch_ffi_reset_bot_memory(currentHandle)
        }
    }

    /// Stateless Solo AI helper evaluating a serialized `SeatViewSnapshot` directly in Rust
    /// with fresh per-call `BotMemory`.
    public static func chooseBotAction(kind: GameKind, seatView: SeatViewSnapshot) -> JSONValue? {
        guard !seatView.finished else { return nil }
        guard let viewData = try? JSONEncoder().encode(seatView),
              let viewString = String(data: viewData, encoding: .utf8)
        else {
            return nil
        }
        guard let rawData = try? kind.rawValue.withCString({ cKind in
            try viewString.withCString { cView in
                try takeFFIString(fch_ffi_choose_bot_action_for_view(cKind, cView))
            }
        }) else {
            return nil
        }
        return try? decodeBotActionResponse(rawData)
    }

    /// Checks whether `word` passes Rust's family-safe Solo AI bot filter.
    public static func isFamilySafeBotWord(_ word: String) -> Bool {
        guard let rawData = try? word.withCString({ cWord in
            try takeFFIString(fch_ffi_is_family_safe_bot_word(cWord))
        }) else {
            return false
        }
        guard let response = try? JSONDecoder().decode(FFISafeWordResponse.self, from: rawData),
              response.ok, let safe = response.safe
        else {
            return false
        }
        return safe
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

    private struct FFIBotActionResponse: Decodable {
        let ok: Bool
        let action: JSONValue?
        let error: String?
        let errorCode: String?

        enum CodingKeys: String, CodingKey {
            case ok, action, error
            case errorCode = "error_code"
        }
    }

    private struct FFISafeWordResponse: Decodable {
        let ok: Bool
        let safe: Bool?
        let error: String?
    }

    private static func decodeBotActionResponse(_ data: Data) throws -> JSONValue? {
        let res: FFIBotActionResponse
        do {
            res = try JSONDecoder().decode(FFIBotActionResponse.self, from: data)
        } catch {
            throw RustEngineError.decodeFailed(error.localizedDescription)
        }
        guard res.ok else {
            throw RustEngineError.engineError(
                code: res.errorCode,
                message: res.error ?? "Failed to choose bot action."
            )
        }
        guard let action = res.action, !action.isNull else {
            return nil
        }
        return action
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

// MARK: - Authoritative ENABLE1 Word Validator (Backed by Bundled Rust Tiles Engine)

/// Thread-safe word validator backed by a private scratch Rust Tiles engine handle so
/// word checks hit the exact bundled 172,800+ word ENABLE1 + supplement dictionary
/// without polluting any active game's `last_dictionary_check` or turn history.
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
