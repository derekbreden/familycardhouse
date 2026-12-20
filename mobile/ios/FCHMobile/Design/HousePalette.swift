import SwiftUI
import FCHMobileCore

enum HousePalette {
    static let felt = Color(red: 13.0 / 255.0, green: 73.0 / 255.0, blue: 63.0 / 255.0)
    static let feltGlow = Color(red: 23.0 / 255.0, green: 91.0 / 255.0, blue: 79.0 / 255.0)
    static let feltDeep = Color(red: 8.0 / 255.0, green: 47.0 / 255.0, blue: 40.0 / 255.0)
    static let paper = Color(red: 250.0 / 255.0, green: 246.0 / 255.0, blue: 233.0 / 255.0)
    static let cardSurface = Color(red: 255.0 / 255.0, green: 251.0 / 255.0, blue: 239.0 / 255.0)
    static let cream = Color(red: 255.0 / 255.0, green: 245.0 / 255.0, blue: 215.0 / 255.0)
    static let ink = Color(red: 21.0 / 255.0, green: 62.0 / 255.0, blue: 54.0 / 255.0)
    static let red = Color(red: 170.0 / 255.0, green: 52.0 / 255.0, blue: 44.0 / 255.0)
    static let gold = Color(red: 225.0 / 255.0, green: 189.0 / 255.0, blue: 120.0 / 255.0)

    // 4-color high-contrast deck palette (WCAG AAA on crisp white card stock)
    static let contrastHeart = Color(red: 183.0 / 255.0, green: 28.0 / 255.0, blue: 28.0 / 255.0)
    static let contrastDiamond = Color(red: 13.0 / 255.0, green: 71.0 / 255.0, blue: 161.0 / 255.0)
    static let contrastClub = Color(red: 27.0 / 255.0, green: 94.0 / 255.0, blue: 32.0 / 255.0)
    static let contrastSpade = Color(red: 12.0 / 255.0, green: 16.0 / 255.0, blue: 20.0 / 255.0)

    static func suitColor(for suit: PlayingSuit, highContrast: Bool) -> Color {
        if highContrast {
            switch suit {
            case .hearts: return contrastHeart
            case .diamonds: return contrastDiamond
            case .clubs: return contrastClub
            case .spades: return contrastSpade
            }
        }
        return suit.isRedStandard ? red : ink
    }
}
