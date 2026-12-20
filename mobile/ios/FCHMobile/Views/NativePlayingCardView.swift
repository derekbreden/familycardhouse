import SwiftUI
import FCHMobileCore

/// Reusable native SwiftUI playing card that responds live to `PersonalPrefs`
/// (`indexSize` typography & dimensions, `highContrast` 4-color suits & crisp border)
/// and scales cleanly with Dynamic Type and VoiceOver.
struct NativePlayingCardView: View {
    let card: PracticeCard
    let prefs: PersonalPrefs
    var compact: Bool = false
    var isPlayable: Bool = false
    var isHighlighted: Bool = false
    var action: (() -> Void)?

    @ScaledMetric(relativeTo: .body) private var scaleBase: CGFloat = 1.0

    private var sizeMultiplier: CGFloat {
        let prefScale: CGFloat
        switch prefs.indexSize {
        case .standard: prefScale = 1.0
        case .large: prefScale = 1.12
        case .extraLarge: prefScale = 1.26
        }
        return min(1.38, prefScale * min(1.22, max(0.92, scaleBase)))
    }

    private var cardWidth: CGFloat {
        (compact ? 64 : 84) * sizeMultiplier
    }

    private var cardHeight: CGFloat {
        cardWidth * 1.4
    }

    private var cornerRankSize: CGFloat {
        let base: CGFloat = compact ? 14 : 18
        switch prefs.indexSize {
        case .standard: return base
        case .large: return base * 1.15
        case .extraLarge: return base * 1.32
        }
    }

    private var cornerSuitSize: CGFloat {
        cornerRankSize * 0.72
    }

    private var centerPipSize: CGFloat {
        let base: CGFloat = compact ? 22 : 32
        switch prefs.indexSize {
        case .standard: return base
        case .large: return base * 1.12
        case .extraLarge: return base * 1.24
        }
    }

    private var suitColor: Color {
        HousePalette.suitColor(for: card.suit, highContrast: prefs.highContrast)
    }

    private var cardBackground: Color {
        prefs.highContrast ? Color.white : HousePalette.cardSurface
    }

    private var borderColor: Color {
        if isHighlighted {
            return HousePalette.gold
        }
        return prefs.highContrast ? suitColor.opacity(0.85) : HousePalette.gold.opacity(0.45)
    }

    private var borderWidth: CGFloat {
        if isHighlighted { return 2.5 }
        return prefs.highContrast ? 2.0 : 1.0
    }

    var body: some View {
        if isPlayable, let action {
            Button(action: action) {
                cardFace
            }
            .buttonStyle(CardPressButtonStyle())
            .accessibilityLabel("Play \(card.accessibleName)")
            .accessibilityHint("Double-tap to play this card onto the table.")
            .accessibilityAddTraits(.isButton)
        } else {
            cardFace
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(card.accessibleName)
        }
    }

    private var cardFace: some View {
        ZStack {
            RoundedRectangle(cornerRadius: compact ? 10 : 13, style: .continuous)
                .fill(cardBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: compact ? 10 : 13, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: borderWidth)
                )
                .shadow(color: Color.black.opacity(isPlayable ? 0.32 : 0.22), radius: isPlayable ? 8 : 5, y: isPlayable ? 4 : 2)

            VStack(spacing: 0) {
                HStack {
                    cornerIndex
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 0)
                HStack {
                    Spacer(minLength: 0)
                    cornerIndex
                        .rotationEffect(.degrees(180))
                }
            }
            .padding(compact ? 5 : 7)

            Image(systemName: card.suit.sfSymbolName)
                .font(.system(size: centerPipSize, weight: .semibold))
                .foregroundStyle(suitColor)
                .accessibilityHidden(true)
        }
        .frame(width: cardWidth, height: cardHeight)
        .contentShape(RoundedRectangle(cornerRadius: compact ? 10 : 13, style: .continuous))
    }

    private var cornerIndex: some View {
        VStack(spacing: 1) {
            Text(card.rankLabel)
                .font(.system(size: cornerRankSize, weight: .bold, design: .serif))
                .minimumScaleFactor(0.75)
                .lineLimit(1)
            Image(systemName: card.suit.sfSymbolName)
                .font(.system(size: cornerSuitSize, weight: .semibold))
        }
        .foregroundStyle(suitColor)
    }
}

private struct CardPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .offset(y: configuration.isPressed ? -6 : 0)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: configuration.isPressed)
    }
}
