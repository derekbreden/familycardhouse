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
        let trimmed = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .filter { !$0.isNewline }
        return String(trimmed.prefix(32))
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
