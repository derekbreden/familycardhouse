import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
import FCHMobileCore

/// Phase 2 Sunday Parlor Arc design tokens for Family Card House on iOS.
///
/// Strict Color Exclusivity Rule:
/// - `beaconAmber` (`#F4B942`) is reserved EXCLUSIVELY for the ONE active turn/bid beacon
///   traveling across every chair (including your own Self-Chair).
/// - Dealer discs (`dealerDiscBg`), past bid chips (`parchmentChip`), selected utility chips
///   (`selectedChipBg`), score pills (`chromeBg`), and lifted cards (`cardLiftRim`) NEVER use amber.
enum HousePalette {
    // MARK: - Full-Bleed Parlor Lamp Baize
    static let baizeGlow = Color(red: 33.0 / 255.0, green: 97.0 / 255.0, blue: 71.0 / 255.0)       // #216147
    static let baizeCenter = Color(red: 25.0 / 255.0, green: 78.0 / 255.0, blue: 56.0 / 255.0)     // #194E38
    static let baizeMid = Color(red: 18.0 / 255.0, green: 59.0 / 255.0, blue: 42.0 / 255.0)        // #123B2A
    static let baizeEdge = Color(red: 11.0 / 255.0, green: 36.0 / 255.0, blue: 26.0 / 255.0)       // #0B241A

    // MARK: - First-Sight Brand Felt & Warm Cream Tokens
    static let brandFeltGlow = Color(red: 17.0 / 255.0, green: 85.0 / 255.0, blue: 77.0 / 255.0)   // #11554D
    static let brandFelt = Color(red: 10.0 / 255.0, green: 65.0 / 255.0, blue: 65.0 / 255.0)       // #0A4141
    static let brandFeltDeep = Color(red: 8.0 / 255.0, green: 36.0 / 255.0, blue: 29.0 / 255.0)    // #08241D
    static let brandCreamCard = Color(red: 255.0 / 255.0, green: 250.0 / 255.0, blue: 240.0 / 255.0) // #FFFAF0
    static let brandCreamText = Color(red: 255.0 / 255.0, green: 245.0 / 255.0, blue: 223.0 / 255.0) // #FFF5DF
    static let brandPlayGold = Color(red: 255.0 / 255.0, green: 201.0 / 255.0, blue: 90.0 / 255.0) // #FFC95A
    static let brandPlayGoldEdge = Color(red: 217.0 / 255.0, green: 157.0 / 255.0, blue: 43.0 / 255.0) // #D99D2B
    static let brandWarmGold = Color(red: 225.0 / 255.0, green: 189.0 / 255.0, blue: 120.0 / 255.0) // #E1BD78
    static let brandArcCream = Color(red: 205.0 / 255.0, green: 135.0 / 255.0, blue: 35.0 / 255.0) // #CD8723
    static let brandCrimson = Color(red: 181.0 / 255.0, green: 55.0 / 255.0, blue: 52.0 / 255.0)   // #B53734
    static let brandHeartRed = Color(red: 220.0 / 255.0, green: 60.0 / 255.0, blue: 45.0 / 255.0)  // #DC3C2D
    static let brandSageDevice = Color(red: 130.0 / 255.0, green: 182.0 / 255.0, blue: 170.0 / 255.0) // #82B6AA
    static let brandScreenFelt = Color(red: 18.0 / 255.0, green: 90.0 / 255.0, blue: 84.0 / 255.0) // #125A54
    static let brandInk = Color(red: 9.0 / 255.0, green: 47.0 / 255.0, blue: 53.0 / 255.0)         // #092F35
    static let brandPlaySubInk = Color(red: 29.0 / 255.0, green: 68.0 / 255.0, blue: 63.0 / 255.0) // #1D443F
    static let brandBridgeText = Color(red: 211.0 / 255.0, green: 230.0 / 255.0, blue: 225.0 / 255.0) // #D3E6E1
    static let brandSageText = Color(red: 195.0 / 255.0, green: 222.0 / 255.0, blue: 215.0 / 255.0) // #C3DED7
    static let brandCardBody = Color(red: 44.0 / 255.0, green: 73.0 / 255.0, blue: 69.0 / 255.0)   // #2C4945
    static let brandCardSubtle = Color(red: 58.0 / 255.0, green: 87.0 / 255.0, blue: 83.0 / 255.0) // #3A5753
    static let brandDisclosure = Color(red: 91.0 / 255.0, green: 117.0 / 255.0, blue: 112.0 / 255.0) // #5B7570

    /// Recessed smoked-baize well for action trays, floating chrome pills, and sheets.
    static let well = Color(red: 8.0 / 255.0, green: 22.0 / 255.0, blue: 16.0 / 255.0)              // #081610
    static let chromeBg = Color(red: 8.0 / 255.0, green: 22.0 / 255.0, blue: 16.0 / 255.0).opacity(0.62)
    static let chromeHairline = Color(red: 245.0 / 255.0, green: 239.0 / 255.0, blue: 228.0 / 255.0).opacity(0.18)

    /// Elevated tonal felt surface for non-primary buttons and trays.
    static let raised = Color(red: 24.0 / 255.0, green: 76.0 / 255.0, blue: 55.0 / 255.0)
    static let raisedPressed = Color(red: 31.0 / 255.0, green: 93.0 / 255.0, blue: 68.0 / 255.0)

    // MARK: - Hairlines
    static let hairline = Color(red: 245.0 / 255.0, green: 239.0 / 255.0, blue: 228.0 / 255.0).opacity(0.14)
    static let hairlineStrong = Color(red: 245.0 / 255.0, green: 239.0 / 255.0, blue: 228.0 / 255.0).opacity(0.26)

    // MARK: - Exclusive Active Turn / Bid Beacon (`#F4B942`)
    /// STRICTLY RESERVED for the ONE traveling Turn/Bid Beacon across every chair (peers + you).
    static let beaconAmber = Color(red: 244.0 / 255.0, green: 185.0 / 255.0, blue: 66.0 / 255.0)     // #F4B942
    static let beaconInk = Color(red: 26.0 / 255.0, green: 20.0 / 255.0, blue: 8.0 / 255.0)        // #1A1408

    /// Quiet antique brass for non-tabletop navigation screens (`WelcomeHomeView`, `GameShelfView`, sheets).
    /// Do NOT use `brass` for non-turn tabletop accents inside active games!
    static let brass = Color(red: 226.0 / 255.0, green: 189.0 / 255.0, blue: 112.0 / 255.0)
    static let brassSoft = Color(red: 226.0 / 255.0, green: 189.0 / 255.0, blue: 112.0 / 255.0).opacity(0.20)
    static let brassInk = Color(red: 14.0 / 255.0, green: 28.0 / 255.0, blue: 22.0 / 255.0)

    // MARK: - Non-Beacon Tabletop Hardware (Ceramic Ivory, Parchment, Emerald, Walnut)
    /// Ceramic ivory Dealer `D` disc — completely distinct from the amber Turn Beacon.
    static let dealerDiscBg = Color(red: 245.0 / 255.0, green: 239.0 / 255.0, blue: 228.0 / 255.0) // #F5EFE4
    static let dealerDiscBorder = Color(red: 200.0 / 255.0, green: 190.0 / 255.0, blue: 168.0 / 255.0) // #C8BEA8

    /// Warm linen parchment chip for past bids / contracts (`Bid 5`, `1♣`, `Bidder`).
    static let parchmentChip = Color(red: 243.0 / 255.0, green: 235.0 / 255.0, blue: 220.0 / 255.0) // #F3EBDC
    static let parchmentInk = Color(red: 26.0 / 255.0, green: 29.0 / 255.0, blue: 27.0 / 255.0)     // #1A1D1B

    /// Ceramic ivory selected toggle chip (Bridge level, Suit|Rank toggle, Pitch candidate-trump preview).
    static let selectedChipBg = Color(red: 250.0 / 255.0, green: 246.0 / 255.0, blue: 238.0 / 255.0) // #FAF6EE
    static let selectedChipInk = Color(red: 18.0 / 255.0, green: 54.0 / 255.0, blue: 38.0 / 255.0)   // #123626

    /// Crisp emerald rim for selected/lifted cards and subtle trick winner highlight (never amber!).
    static let cardLiftRim = Color(red: 42.0 / 255.0, green: 127.0 / 255.0, blue: 98.0 / 255.0)    // #2A7F62
    static let liveEmerald = Color(red: 74.0 / 255.0, green: 222.0 / 255.0, blue: 128.0 / 255.0)
    static let alertCoral = Color(red: 214.0 / 255.0, green: 68.0 / 255.0, blue: 62.0 / 255.0)

    /// Walnut wood tones (Cribbage 121-hole board, Tiles single-row rack).
    static let walnutLight = Color(red: 112.0 / 255.0, green: 74.0 / 255.0, blue: 44.0 / 255.0)
    static let walnutDark = Color(red: 66.0 / 255.0, green: 42.0 / 255.0, blue: 24.0 / 255.0)
    static let walnutGroove = Color(red: 36.0 / 255.0, green: 22.0 / 255.0, blue: 12.0 / 255.0)

    // MARK: - Text & Interactive States (WCAG AA/AAA)
    static let textPrimary = Color(red: 247.0 / 255.0, green: 242.0 / 255.0, blue: 232.0 / 255.0)
    static let textSecondary = Color(red: 204.0 / 255.0, green: 222.0 / 255.0, blue: 214.0 / 255.0)
    static let textMuted = Color(red: 162.0 / 255.0, green: 192.0 / 255.0, blue: 180.0 / 255.0)

    static let disabledSurface = Color(red: 24.0 / 255.0, green: 52.0 / 255.0, blue: 42.0 / 255.0)
    static let disabledInk = Color(red: 158.0 / 255.0, green: 186.0 / 255.0, blue: 176.0 / 255.0)

    // MARK: - Bicycle/Kem Card Stock, Classic 2-Color & Tournament 4-Color Inks
    static let cardIvory = Color(red: 252.0 / 255.0, green: 249.0 / 255.0, blue: 242.0 / 255.0)    // #FCF9F2
    static let cardIvoryBottom = Color(red: 245.0 / 255.0, green: 239.0 / 255.0, blue: 226.0 / 255.0) // #F5EFE2
    /// Warm parchment stock tint for Pitch trump cards (subtle, natural, zero neon).
    static let trumpParchmentTop = Color(red: 249.0 / 255.0, green: 242.0 / 255.0, blue: 224.0 / 255.0) // #F9F2E0
    static let trumpParchmentBottom = Color(red: 240.0 / 255.0, green: 230.0 / 255.0, blue: 206.0 / 255.0) // #F0E6CE

    static let cardInk = Color(red: 26.0 / 255.0, green: 30.0 / 255.0, blue: 28.0 / 255.0)          // #1A1E1C
    static let cardCrimson = Color(red: 184.0 / 255.0, green: 29.0 / 255.0, blue: 44.0 / 255.0)    // #B81D2C

    /// Distinct Joker inks on the exact same Jumbo grid.
    static let jokerHighPlum = Color(red: 90.0 / 255.0, green: 45.0 / 255.0, blue: 130.0 / 255.0)   // #5A2D82
    static let jokerLowTeal = Color(red: 27.0 / 255.0, green: 94.0 / 255.0, blue: 107.0 / 255.0)   // #1B5E6B

    // 4-color tournament deck palette (opt-in high-contrast)
    static let contrastHeart = Color(red: 196.0 / 255.0, green: 30.0 / 255.0, blue: 46.0 / 255.0)  // #C41E2E
    static let contrastDiamond = Color(red: 26.0 / 255.0, green: 83.0 / 255.0, blue: 166.0 / 255.0) // #1A53A6
    static let contrastClub = Color(red: 20.0 / 255.0, green: 108.0 / 255.0, blue: 62.0 / 255.0)   // #146C3E
    static let contrastSpade = Color(red: 21.0 / 255.0, green: 25.0 / 255.0, blue: 24.0 / 255.0)    // #151918

    // Deck backs (Rolling Green Shuffle & 2–8 player Nerts)
    static let backBurgundy = Color(red: 122.0 / 255.0, green: 30.0 / 255.0, blue: 38.0 / 255.0)
    static let backMidnight = Color(red: 24.0 / 255.0, green: 52.0 / 255.0, blue: 98.0 / 255.0)
    static let backPine = Color(red: 22.0 / 255.0, green: 82.0 / 255.0, blue: 62.0 / 255.0)
    static let backOchre = Color(red: 138.0 / 255.0, green: 78.0 / 255.0, blue: 24.0 / 255.0)
    static let backPlum = Color(red: 90.0 / 255.0, green: 35.0 / 255.0, blue: 94.0 / 255.0)
    static let backTeal = Color(red: 20.0 / 255.0, green: 88.0 / 255.0, blue: 102.0 / 255.0)
    static let backCopper = Color(red: 140.0 / 255.0, green: 59.0 / 255.0, blue: 32.0 / 255.0)
    static let backSlate = Color(red: 56.0 / 255.0, green: 72.0 / 255.0, blue: 90.0 / 255.0)

    static let allDeckBackColors: [Color] = [
        backBurgundy,
        backMidnight,
        backPine,
        backOchre,
        backPlum,
        backTeal,
        backCopper,
        backSlate,
    ]

    // Concentric Corner Radii
    static let outerRadius: CGFloat = 20
    static let innerRadius: CGFloat = 12
    static let cardRadius: CGFloat = 10
    static let compactCardRadius: CGFloat = 8

    static func suitColor(for suit: PlayingSuit, highContrast: Bool) -> Color {
        if highContrast {
            switch suit {
            case .hearts: return contrastHeart
            case .diamonds: return contrastDiamond
            case .clubs: return contrastClub
            case .spades: return contrastSpade
            }
        }
        return suit.isRedStandard ? cardCrimson : cardInk
    }

    static func deckBackColor(for style: DeckBackStyle) -> Color {
        switch style {
        case .burgundy: return backBurgundy
        case .midnight: return backMidnight
        case .pine: return backPine
        case .ochre: return backOchre
        }
    }

    static func deckBackColor(forIndex index: Int) -> Color {
        allDeckBackColors[abs(index) % allDeckBackColors.count]
    }

    /// Maps all 8 Rust Nerts deck back themes (`crimson`, `navy`, `forest`, `amber`,
    /// `plum`, `teal`, `copper`, `slate`) plus legacy aliases to 8 distinct parlor colors.
    static func deckBackColor(forName name: String) -> Color {
        switch name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "navy", "midnight", "blue":
            return backMidnight
        case "forest", "pine", "green", "emerald":
            return backPine
        case "amber", "ochre", "gold":
            return backOchre
        case "plum", "purple":
            return backPlum
        case "teal", "cyan":
            return backTeal
        case "copper", "rust", "bronze":
            return backCopper
        case "slate", "steel", "gray", "grey":
            return backSlate
        default:
            return backBurgundy
        }
    }
}

/// Platform-safe tactile feedback (active on iPhone/iPad, clean no-op in macOS snapshot harness).
@MainActor
enum HouseHaptics {
    static func light() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }

    static func medium() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
    }

    static func soft() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        #endif
    }

    static func selection() {
        #if canImport(UIKit)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }

    static func success() {
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }

    static func warning() {
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        #endif
    }
}

/// Primary button style for sheets, welcome flows, and confirm commits (ceramic ivory inside active tables
/// when using `IvoryCommitButtonStyle`; antique brass on Home/Lobby/Sheets).
struct BrassPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .default, weight: .semibold))
            .foregroundStyle(isEnabled ? HousePalette.brassInk : HousePalette.textMuted.opacity(0.62))
            .frame(maxWidth: .infinity)
            .frame(minHeight: 48)
            .padding(.horizontal, 18)
            .background(
                RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous)
                    .fill(isEnabled ? HousePalette.brass : HousePalette.well.opacity(0.64))
            )
            .overlay(
                RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous)
                    .strokeBorder(
                        isEnabled ? Color.white.opacity(0.28) : HousePalette.hairline,
                        lineWidth: 1
                    )
            )
            .scaleEffect(configuration.isPressed && isEnabled ? 0.98 : 1.0)
            .opacity(configuration.isPressed && isEnabled ? 0.92 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.78), value: configuration.isPressed)
    }
}

/// Crisp ceramic-ivory action commit button for active card tables (Bid, Confirm Hand, Play Word)
/// so active table CTAs NEVER compete with the `#F4B942` Turn Beacon!
struct IvoryCommitButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 13.5 : 15, weight: .bold))
            .foregroundStyle(isEnabled ? HousePalette.selectedChipInk : HousePalette.disabledInk.opacity(0.75))
            .frame(minHeight: compact ? 36 : 42)
            .padding(.horizontal, compact ? 14 : 18)
            .background(
                RoundedRectangle(cornerRadius: compact ? 9 : 11, style: .continuous)
                    .fill(isEnabled ? HousePalette.selectedChipBg : HousePalette.disabledSurface.opacity(0.72))
            )
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 9 : 11, style: .continuous)
                    .strokeBorder(
                        isEnabled ? HousePalette.dealerDiscBorder.opacity(0.65) : HousePalette.hairline,
                        lineWidth: 1
                    )
            )
            .shadow(color: isEnabled ? Color.black.opacity(0.26) : .clear, radius: 4, y: 2)
            .scaleEffect(configuration.isPressed && isEnabled ? 0.97 : 1.0)
            .animation(.spring(response: 0.18, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

/// Tonal raised-felt secondary action button style with top rim highlight.
struct FeltRaisedButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline, design: .default, weight: .semibold))
            .foregroundStyle(isEnabled ? HousePalette.textPrimary : HousePalette.disabledInk)
            .frame(minHeight: 42)
            .padding(.horizontal, 14)
            .background(
                RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous)
                    .fill(
                        isEnabled
                            ? (configuration.isPressed ? HousePalette.raisedPressed : HousePalette.raised)
                            : HousePalette.disabledSurface.opacity(0.70)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous)
                    .strokeBorder(isEnabled ? HousePalette.hairlineStrong : HousePalette.hairline, lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed && isEnabled ? 0.98 : 1.0)
            .animation(.spring(response: 0.2, dampingFraction: 0.82), value: configuration.isPressed)
    }
}
