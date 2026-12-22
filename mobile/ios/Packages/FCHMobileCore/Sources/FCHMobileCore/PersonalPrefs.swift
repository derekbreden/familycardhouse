import Foundation
#if canImport(CoreText)
import CoreText
#endif
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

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

/// Canonical 2-tier proportional rendered-width static-width player display-name engine.
///
/// Every player name shares a single static horizontal ink budget (`inkWidth = 72pt` at 1:1):
/// - Tier 1 (Generous Primary): `16pt` semibold (`width <= 72pt`, i.e. `<= 4.50em`)
/// - Tier 2 (Dignified Compact): `12pt` semibold (`width <= 72pt`, i.e. `<= 6.00em`, ratio `0.75`)
///
/// Width is measured using actual proportional SF Pro Semibold metrics via CoreText on Apple
/// platforms, backed by a calibrated SF Pro Semibold em-width table fallback for headless/non-Apple
/// targets. Every display surface renders each player's name at least its editing tier size.
public enum PlayerName {
    /// Reserved pure horizontal ink width at 1:1 scale (`72pt`).
    public static let inkWidth: Double = 72.0
    /// Tier 1 generous primary font size (`16pt` semibold).
    public static let tier1Size: Double = 16.0
    /// Tier 2 dignified compact font size (`12pt` semibold).
    public static let tier2Size: Double = 12.0
    /// Defensive character-count ceiling (proportional rendered width at `tier2Size` is the active limit).
    public static let maxLength = 32

    private static let widthEpsilon: Double = 0.01

    public struct Tier: Equatable, Hashable, Sendable {
        public let index: Int
        public let maxEm: Double
        public let fontSize: Double

        public var scaleRatio: Double { fontSize / PlayerName.tier1Size }

        public init(index: Int, maxEm: Double, fontSize: Double) {
            self.index = index
            self.maxEm = maxEm
            self.fontSize = fontSize
        }
    }

    public static let tiers: [Tier] = [
        Tier(index: 0, maxEm: inkWidth / tier1Size, fontSize: tier1Size),
        Tier(index: 1, maxEm: inkWidth / tier2Size, fontSize: tier2Size),
    ]

    /// Calibrated SF Pro Semibold advance widths (in `em` units, averaged between 12pt and 16pt)
    /// used when CoreText + UIKit/AppKit are unavailable and tested against CoreText on macOS.
    private static let fallbackEmWidths: [Character: Double] = [
        " ": 0.257,
        "A": 0.701, "B": 0.670, "C": 0.722, "D": 0.730, "E": 0.602, "F": 0.578, "G": 0.745,
        "H": 0.758, "I": 0.290, "J": 0.568, "K": 0.681, "L": 0.575, "M": 0.885, "N": 0.749,
        "O": 0.771, "P": 0.650, "Q": 0.771, "R": 0.670, "S": 0.651, "T": 0.641, "U": 0.742,
        "V": 0.694, "W": 0.984, "X": 0.701, "Y": 0.679, "Z": 0.661,
        "a": 0.566, "b": 0.628, "c": 0.567, "d": 0.628, "e": 0.580, "f": 0.381, "g": 0.622,
        "h": 0.606, "i": 0.263, "j": 0.262, "k": 0.570, "l": 0.270, "m": 0.900, "n": 0.601,
        "o": 0.599, "p": 0.624, "q": 0.624, "r": 0.405, "s": 0.541, "t": 0.385, "u": 0.601,
        "v": 0.558, "w": 0.811, "x": 0.550, "y": 0.568, "z": 0.547,
        "0": 0.655, "1": 0.484, "2": 0.619, "3": 0.644, "4": 0.661, "5": 0.637, "6": 0.657,
        "7": 0.582, "8": 0.664, "9": 0.657,
        ".": 0.319, ",": 0.319, "-": 0.470, "_": 0.520, "!": 0.335,
        "'": 0.319, "\u{2019}": 0.319, "&": 0.723,
    ]

    /// Estimates proportional rendered width using calibrated SF Pro Semibold advance widths.
    public static func estimateProportionalWidth(_ text: String, fontSize: Double = tier1Size) -> Double {
        guard !text.isEmpty, fontSize > 0 else { return 0 }
        // SF Pro Text optical tracking widens slightly below 14pt (~0.019em delta between 16pt and 12pt).
        let opticalTrackingEm: Double = fontSize < 14.0 ? 0.0095 : -0.0095
        var totalEm = 0.0
        for ch in text {
            let base: Double
            if let direct = fallbackEmWidths[ch] {
                base = direct
            } else if let folded = String(ch).folding(options: [.diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX")).first,
                      let mapped = fallbackEmWidths[folded] {
                base = mapped
            } else {
                base = ch.isASCII ? 0.60 : 0.78
            }
            totalEm += base + opticalTrackingEm
        }
        return max(0, totalEm * fontSize)
    }

    /// Measures actual rendered proportional horizontal ink width at `fontSize` (SF Pro Semibold).
    public static func measureWidth(_ text: String, fontSize: Double = tier1Size) -> Double {
        guard !text.isEmpty, fontSize > 0 else { return 0 }
        #if canImport(CoreText) && canImport(UIKit)
        let font = UIFont.systemFont(ofSize: CGFloat(fontSize), weight: .semibold)
        let attr = NSAttributedString(string: text, attributes: [.font: font])
        let line = CTLineCreateWithAttributedString(attr)
        return max(0, Double(CTLineGetTypographicBounds(line, nil, nil, nil)))
        #elseif canImport(CoreText) && canImport(AppKit)
        let font = NSFont.systemFont(ofSize: CGFloat(fontSize), weight: .semibold)
        let attr = NSAttributedString(string: text, attributes: [.font: font])
        let line = CTLineCreateWithAttributedString(attr)
        return max(0, Double(CTLineGetTypographicBounds(line, nil, nil, nil)))
        #else
        return estimateProportionalWidth(text, fontSize: fontSize)
        #endif
    }

    /// Returns true if `raw` fits inside the static `inkWidth` (`72pt`) at Tier 2 (`12pt` semibold).
    public static func fits(_ raw: String, maxWidth: Double = inkWidth) -> Bool {
        measureWidth(raw, fontSize: tier2Size) <= maxWidth + widthEpsilon
    }

    /// Strips control characters, rejects leading spaces, collapses repeated spaces to a single
    /// space, and optionally trims a trailing space.
    private static func normalizeSpaces(_ raw: String, trimTrailing: Bool) -> String {
        var cleaned = ""
        cleaned.reserveCapacity(raw.count)
        for ch in raw {
            if ch.isNewline || ch == "\t" || ch.isWhitespace {
                if !cleaned.isEmpty && cleaned.last != " " {
                    cleaned.append(" ")
                }
            } else if ch.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) {
                cleaned.append(ch)
            }
        }
        if trimTrailing && cleaned.last == " " {
            cleaned.removeLast()
        }
        return cleaned
    }

    /// Clamps live typing/pasted text to the longest prefix that fits `inkWidth` (`72pt`) at `12pt`
    /// while preserving a single mid-word/trailing space and rejecting leading or repeated spaces.
    public static func clampTyping(_ raw: String) -> String {
        let cleaned = normalizeSpaces(raw, trimTrailing: false)
        if cleaned.count <= maxLength && fits(cleaned) {
            return cleaned
        }
        var result = ""
        result.reserveCapacity(min(cleaned.count, maxLength))
        for ch in cleaned {
            if result.count >= maxLength { break }
            let candidate = result + String(ch)
            if fits(candidate) {
                result = candidate
            } else {
                break
            }
        }
        return result
    }

    /// Normalizes a committed/stored display name (trims edges, strips control characters,
    /// collapses double spaces, and enforces the `72pt` static width budget at `12pt`).
    public static func sanitize(_ raw: String) -> String {
        let cleaned = normalizeSpaces(raw, trimTrailing: true)
        return clampTyping(cleaned).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func tier(for raw: String) -> Tier {
        let normalized = normalizeSpaces(raw, trimTrailing: true)
        if measureWidth(normalized, fontSize: tier1Size) <= inkWidth + widthEpsilon {
            return tiers[0]
        }
        return tiers[1]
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
