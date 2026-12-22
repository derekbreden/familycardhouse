import Foundation

/// Handedness preference for card fan orientation and tap ergonomics.
public enum Handedness: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    case right
    case left

    public var label: String {
        switch self {
        case .right: return "Right-handed"
        case .left: return "Left-handed"
        }
    }
}

/// Default hand-sorting order carried across every house a player visits.
public enum CardSortPref: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    case suitThenRank = "suit_then_rank"
    case rankThenSuit = "rank_then_suit"
    case trumpFirst = "trump_first"
    case manual

    public var label: String {
        switch self {
        case .suitThenRank: return "Suit, then rank"
        case .rankThenSuit: return "Rank, then suit"
        case .trumpFirst: return "Trump first"
        case .manual: return "Manual"
        }
    }
}

/// Card corner index legibility scale.
public enum IndexSize: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    case standard
    case large
    case extraLarge = "extra_large"

    public var label: String {
        switch self {
        case .standard: return "Standard"
        case .large: return "Large"
        case .extraLarge: return "Extra large"
        }
    }
}

/// Preferred layout for the embedded family video call alongside the card table.
public enum VideoLayoutPref: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    case aroundTable = "around_table"
    case topStrip = "top_strip"
    case sideDock = "side_dock"
    case floatingTiles = "floating_tiles"
    case audioOnly = "audio_only"
    case externalCall = "external_call"

    public var label: String {
        switch self {
        case .aroundTable: return "Around the table"
        case .topStrip: return "Top strip"
        case .sideDock: return "Side dock"
        case .floatingTiles: return "Floating tiles"
        case .audioOnly: return "Audio only"
        case .externalCall: return "External call"
        }
    }

    /// Options that match the native iPhone & iPad around-the-table video experience.
    public static let mobileCases: [VideoLayoutPref] = [
        .aroundTable,
        .audioOnly,
        .externalCall,
    ]
}

/// Canonical player display-name hard limit and tiered typography scale.
///
/// Anywhere the user types their name, the field clamps live to `maxLength` characters
/// and renders at the tier size matching its length. Every display surface renders each
/// player's name at least that tier size.
public enum PlayerName {
    public static let maxLength = 16

    public struct Tier: Equatable, Hashable, Sendable {
        public let index: Int
        public let maxLength: Int
        public let fontSize: Double

        public var scaleRatio: Double { fontSize / 16.0 }

        public init(index: Int, maxLength: Int, fontSize: Double) {
            self.index = index
            self.maxLength = maxLength
            self.fontSize = fontSize
        }
    }

    public static let tiers: [Tier] = [
        Tier(index: 0, maxLength: 5, fontSize: 16),
        Tier(index: 1, maxLength: 8, fontSize: 14),
        Tier(index: 2, maxLength: 12, fontSize: 12),
        Tier(index: 3, maxLength: 16, fontSize: 10),
    ]

    /// Clamps live typing/pasted text to `maxLength` characters without trimming trailing
    /// spaces mid-word.
    public static func clampTyping(_ raw: String) -> String {
        var cleaned = ""
        cleaned.reserveCapacity(min(raw.count, maxLength))
        for ch in raw {
            if ch.isNewline || ch == "\t" {
                cleaned.append(" ")
            } else if ch.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) {
                cleaned.append(ch)
            }
            if cleaned.count >= maxLength { break }
        }
        return cleaned
    }

    /// Normalizes a committed/stored display name (trims edges, strips control characters,
    /// enforces `maxLength`).
    public static func sanitize(_ raw: String) -> String {
        var cleaned = ""
        cleaned.reserveCapacity(raw.count)
        for ch in raw {
            if ch.isNewline || ch == "\t" {
                cleaned.append(" ")
            } else if ch.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) {
                cleaned.append(ch)
            }
        }
        let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(maxLength)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func tier(for raw: String) -> Tier {
        let clamped = clampTyping(raw)
        let leadingTrimmed = clamped.drop(while: { $0.isWhitespace })
        let len = leadingTrimmed.count
        for tier in tiers where len <= tier.maxLength {
            return tier
        }
        return tiers[tiers.count - 1]
    }

    public static func tierIndex(for raw: String) -> Int {
        tier(for: raw).index
    }

    public static func fontSize(for raw: String) -> Double {
        tier(for: raw).fontSize
    }

    public static func displayFontSize(for raw: String, preferred: Double) -> Double {
        let t = tier(for: raw)
        return max(t.fontSize, preferred * t.scaleRatio)
    }

    public static func minimumScaleFactor(for raw: String, nominalSize: Double) -> Double {
        let floor = fontSize(for: raw)
        guard nominalSize > 0 else { return 1.0 }
        return min(1.0, floor / nominalSize)
    }
}

/// Personal display and call preferences kept on the player's own device.
/// Travels across every house visited without ever changing a house's saved rules.
public struct PersonalPrefs: Codable, Equatable, Hashable, Sendable {
    public var displayName: String
    public var handedness: Handedness
    public var cardSort: CardSortPref
    public var indexSize: IndexSize
    public var highContrast: Bool
    public var videoLayout: VideoLayoutPref
    public var autoJoinAudio: Bool
    public var autoJoinCamera: Bool
    public var preferLowBandwidth: Bool

    public enum CodingKeys: String, CodingKey {
        case displayName = "display_name"
        case handedness
        case cardSort = "card_sort"
        case indexSize = "index_size"
        case highContrast = "high_contrast"
        case videoLayout = "video_layout"
        case autoJoinAudio = "auto_join_audio"
        case autoJoinCamera = "auto_join_camera"
        case preferLowBandwidth = "prefer_low_bandwidth"
    }

    public init(
        displayName: String = "",
        handedness: Handedness = .right,
        cardSort: CardSortPref = .trumpFirst,
        indexSize: IndexSize = .large,
        highContrast: Bool = false,
        videoLayout: VideoLayoutPref = .aroundTable,
        autoJoinAudio: Bool = true,
        autoJoinCamera: Bool = true,
        preferLowBandwidth: Bool = false
    ) {
        self.displayName = Self.sanitizeDisplayName(displayName)
        self.handedness = handedness
        self.cardSort = cardSort
        self.indexSize = indexSize
        self.highContrast = highContrast
        self.videoLayout = videoLayout
        self.autoJoinAudio = autoJoinAudio
        self.autoJoinCamera = autoJoinCamera
        self.preferLowBandwidth = preferLowBandwidth
    }

    public static let `default` = PersonalPrefs()

    public static func sanitizeDisplayName(_ raw: String) -> String {
        PlayerName.sanitize(raw)
    }

    public func normalized() -> PersonalPrefs {
        var copy = self
        copy.displayName = Self.sanitizeDisplayName(copy.displayName)
        return copy
    }

    /// Encodes preferences as canonical UTF-8 JSON matching `crates/fch-core/src/prefs.rs`.
    public func jsonString() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(self.normalized())
        guard let string = String(data: data, encoding: .utf8) else {
            throw NSError(domain: "FCHMobileCore", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Could not encode PersonalPrefs as UTF-8 JSON."
            ])
        }
        return string
    }
}

/// Persists `PersonalPrefs` locally across every house a player visits.
public final class PersonalPrefsStore: @unchecked Sendable {
    public static let defaultKey = "com.familycardhouse.ios.personal_prefs.v1"

    private let defaults: UserDefaults
    private let storageKey: String

    public init(defaults: UserDefaults = .standard, storageKey: String = PersonalPrefsStore.defaultKey) {
        self.defaults = defaults
        self.storageKey = storageKey
    }

    public func load() -> PersonalPrefs {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(PersonalPrefs.self, from: data)
        else {
            return .default
        }
        return decoded.normalized()
    }

    public func save(_ prefs: PersonalPrefs) {
        let normalized = prefs.normalized()
        if let data = try? JSONEncoder().encode(normalized) {
            defaults.set(data, forKey: storageKey)
        }
    }

    public func reset() {
        defaults.removeObject(forKey: storageKey)
    }
}
