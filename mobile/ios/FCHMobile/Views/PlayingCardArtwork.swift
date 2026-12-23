import SwiftUI
import FCHMobileCore

// MARK: - Card Display Modes (Phase 2 Bicycle/Kem Jumbo-Index Spec)

/// Explicitly separates held-hand / trick cards from vertical cascade stacks (Bridge Dummy, Nerts).
enum CardDisplayMode: Equatable, Sendable {
    /// Sacred vertical top-leading `33%` Jumbo-Index strip (mirrored top-trailing when left-handed).
    case fanSideIndex
    /// Horizontal top `22pt` (`18pt` mobile) strip with Rank flush-left and Suit Pip flush-right
    /// for vertical stacks (4-Column Bridge Dummy & Nerts 4 Work Columns).
    case cascadeTopStrip
}

// MARK: - 3-Bell Jester Hat Icon (Normalized 24×24, 1:1 with Web/Study SVG)

/// Unmistakable playing-card Joker emblem (never `"HI"` / `"LO"` or `"J"` that collides with Jacks).
/// High Joker = solid-filled Royal Plum (`~75%` ink); Low Joker = crisp outlined Deep Teal (`~28%` ink).
struct JesterHatIcon: View {
    let isHigh: Bool
    let size: CGFloat

    var body: some View {
        Canvas { ctx, sz in
            let s = min(sz.width, sz.height) / 24.0
            let ox = (sz.width - 24.0 * s) / 2.0
            let oy = (sz.height - 24.0 * s) / 2.0
            let pt: (CGFloat, CGFloat) -> CGPoint = { CGPoint(x: ox + $0 * s, y: oy + $1 * s) }

            var dome = Path()
            dome.move(to: pt(6.8, 16.5))
            dome.addCurve(to: pt(4.3, 12.6), control1: pt(6.4, 12.1), control2: pt(5.4, 11.4))
            dome.addCurve(to: pt(9.4, 10.9), control1: pt(3.7, 7.6), control2: pt(7.6, 6.4))
            dome.addCurve(to: pt(12.0, 5.4), control1: pt(9.7, 7.9), control2: pt(10.7, 6.0))
            dome.addCurve(to: pt(14.6, 10.9), control1: pt(13.3, 6.0), control2: pt(14.3, 7.9))
            dome.addCurve(to: pt(19.7, 12.6), control1: pt(16.4, 6.4), control2: pt(20.3, 7.6))
            dome.addCurve(to: pt(17.2, 16.5), control1: pt(18.6, 11.4), control2: pt(17.6, 12.1))
            dome.addQuadCurve(to: pt(6.8, 16.5), control: pt(12.0, 15.1))
            dome.closeSubpath()

            let bells: [(CGFloat, CGFloat, CGFloat)] = isHigh
                ? [(3.1, 14.1, 1.65), (12.0, 3.5, 1.70), (20.9, 14.1, 1.65)]
                : [(3.1, 14.1, 1.50), (12.0, 3.5, 1.55), (20.9, 14.1, 1.50)]

            if isHigh {
                ctx.fill(dome, with: .foreground)
                var cuff = Path()
                cuff.move(to: pt(6.0, 18.5))
                cuff.addQuadCurve(to: pt(18.0, 18.5), control: pt(12.0, 16.9))
                cuff.addLine(to: pt(17.5, 21.0))
                cuff.addQuadCurve(to: pt(6.5, 21.0), control: pt(12.0, 19.5))
                cuff.closeSubpath()
                ctx.fill(cuff, with: .foreground)
                for (bx, by, r) in bells {
                    let c = pt(bx, by)
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: c.x - r * s, y: c.y - r * s, width: 2 * r * s, height: 2 * r * s)),
                        with: .foreground
                    )
                }
            } else {
                let mainStroke = StrokeStyle(lineWidth: max(1.15, 1.85 * s), lineCap: .round, lineJoin: .round)
                let bellStroke = StrokeStyle(lineWidth: max(1.05, 1.65 * s), lineCap: .round, lineJoin: .round)
                ctx.stroke(dome, with: .foreground, style: mainStroke)
                var band = Path()
                band.move(to: pt(6.3, 19.6))
                band.addQuadCurve(to: pt(17.7, 19.6), control: pt(12.0, 18.0))
                ctx.stroke(band, with: .foreground, style: mainStroke)
                for (bx, by, r) in bells {
                    let c = pt(bx, by)
                    ctx.stroke(
                        Path(ellipseIn: CGRect(x: c.x - r * s, y: c.y - r * s, width: 2 * r * s, height: 2 * r * s)),
                        with: .foreground,
                        style: bellStroke
                    )
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension WireCard {
    /// Human-readable button label (`"High Joker"` / `"Low Joker"` for Jokers — never `"Hi★"` / `"Lo☆"`).
    var buttonLabel: String {
        switch face {
        case .joker(.high): return "High Joker"
        case .joker(.low): return "Low Joker"
        case .standard: return displayShortLabel
        }
    }
}

private extension View {
    @ViewBuilder
    func optionalForegroundStyle(_ color: Color?) -> some View {
        if let color {
            self.foregroundStyle(color)
        } else {
            self
        }
    }
}

// MARK: - Inline Card Token & Action+Card Label (Crisp SF Symbol Suit Pips)

/// Reusable inline card token (`J♥`, `10♠`, `1♣`, `Joker`) pairing rank typography with a
/// vector SF Symbol suit pip (`fontSize * 0.80`) and `1.5pt`–`2pt` spacing so Apple Color Emoji
/// never substitutes for suit symbols and cap-height alignment stays crisp.
struct InlineCardToken: View {
    let rank: String
    let suit: PlayingSuit?
    let fontSize: CGFloat
    var weight: Font.Weight = .bold
    var design: Font.Design = .default
    var suitSpacing: CGFloat = 1.75
    var rankColor: Color? = nil
    var suitColor: Color? = nil
    var suffix: String? = nil
    var suffixColor: Color? = nil

    init(
        rank: String,
        suit: PlayingSuit?,
        fontSize: CGFloat,
        weight: Font.Weight = .bold,
        design: Font.Design = .default,
        suitSpacing: CGFloat = 1.75,
        rankColor: Color? = nil,
        suitColor: Color? = nil,
        suffix: String? = nil,
        suffixColor: Color? = nil
    ) {
        self.rank = rank
        self.suit = suit
        self.fontSize = fontSize
        self.weight = weight
        self.design = design
        self.suitSpacing = suitSpacing
        self.rankColor = rankColor
        self.suitColor = suitColor
        self.suffix = suffix
        self.suffixColor = suffixColor
    }

    init(
        card: WireCard,
        equalJokers: Bool = false,
        fontSize: CGFloat,
        weight: Font.Weight = .bold,
        design: Font.Design = .default,
        suitSpacing: CGFloat = 1.75,
        rankColor: Color? = nil,
        suitColor: Color? = nil
    ) {
        switch card.face {
        case let .standard(wireSuit, wireRank):
            self.init(
                rank: wireRank.label,
                suit: wireSuit.playingSuit,
                fontSize: fontSize,
                weight: weight,
                design: design,
                suitSpacing: suitSpacing,
                rankColor: rankColor,
                suitColor: suitColor
            )
        case .joker(.high):
            self.init(
                rank: equalJokers ? "Joker" : "High Joker",
                suit: nil,
                fontSize: fontSize,
                weight: weight,
                design: design,
                suitSpacing: suitSpacing,
                rankColor: rankColor,
                suitColor: suitColor
            )
        case .joker(.low):
            self.init(
                rank: equalJokers ? "Joker" : "Low Joker",
                suit: nil,
                fontSize: fontSize,
                weight: weight,
                design: design,
                suitSpacing: suitSpacing,
                rankColor: rankColor,
                suitColor: suitColor
            )
        }
    }

    /// Parses a wire rank+suit string such as `"J♥"` or `"10♠"` into rank and `PlayingSuit`.
    static func parseLabel(_ raw: String) -> (rank: String, suit: PlayingSuit)? {
        let trimmed = raw
            .replacingOccurrences(of: "\u{FE0E}", with: "")
            .replacingOccurrences(of: "\u{FE0F}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last else { return nil }
        let matchedSuit: PlayingSuit? = switch last {
        case "♥": .hearts
        case "♦": .diamonds
        case "♣": .clubs
        case "♠": .spades
        default: nil
        }
        guard let suit = matchedSuit else { return nil }
        let rank = String(trimmed.dropLast()).trimmingCharacters(in: .whitespaces)
        guard !rank.isEmpty else { return nil }
        return (rank, suit)
    }

    private var spokenLabel: String {
        let base = suit.map { "\(rank) of \($0.spokenName)" } ?? rank
        if let suffix, !suffix.isEmpty {
            return "\(base) \(suffix)"
        }
        return base
    }

    var body: some View {
        HStack(alignment: .center, spacing: suitSpacing) {
            Text(rank)
                .font(.system(size: fontSize, weight: weight, design: design))
                .optionalForegroundStyle(rankColor)
                .lineLimit(1)
            if let suit {
                Image(systemName: suit.sfSymbolName)
                    .font(.system(size: fontSize * 0.80, weight: weight))
                    .optionalForegroundStyle(suitColor ?? rankColor)
            }
            if let suffix, !suffix.isEmpty {
                Text(suffix)
                    .font(.system(size: fontSize * 0.86, weight: .heavy, design: design))
                    .optionalForegroundStyle(suffixColor ?? rankColor)
                    .padding(.leading, 1.5)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
    }
}

/// Reusable action+card button/tab label (`Play J♥`, `Call A♠`, `Take 7♦`, `Discard Q♣`)
/// with a deliberate readable gap between the verb and `InlineCardToken`.
struct CardActionLabel: View {
    let verb: String
    let token: InlineCardToken
    let fontSize: CGFloat
    var weight: Font.Weight = .bold
    var design: Font.Design = .default
    let verbSpacing: CGFloat
    var verbColor: Color? = nil

    init(
        verb: String,
        card: WireCard,
        equalJokers: Bool = false,
        fontSize: CGFloat,
        weight: Font.Weight = .bold,
        design: Font.Design = .default,
        verbSpacing: CGFloat? = nil,
        suitSpacing: CGFloat = 1.75,
        verbColor: Color? = nil,
        rankColor: Color? = nil,
        suitColor: Color? = nil
    ) {
        self.verb = verb
        self.fontSize = fontSize
        self.weight = weight
        self.design = design
        self.verbSpacing = verbSpacing ?? max(3.5, round(fontSize * 0.28 * 2) / 2)
        self.verbColor = verbColor
        self.token = InlineCardToken(
            card: card,
            equalJokers: equalJokers,
            fontSize: fontSize,
            weight: weight,
            design: design,
            suitSpacing: suitSpacing,
            rankColor: rankColor ?? verbColor,
            suitColor: suitColor ?? rankColor ?? verbColor
        )
    }

    init(
        verb: String,
        rank: String,
        suit: PlayingSuit?,
        fontSize: CGFloat,
        weight: Font.Weight = .bold,
        design: Font.Design = .default,
        verbSpacing: CGFloat? = nil,
        suitSpacing: CGFloat = 1.75,
        verbColor: Color? = nil,
        rankColor: Color? = nil,
        suitColor: Color? = nil
    ) {
        self.verb = verb
        self.fontSize = fontSize
        self.weight = weight
        self.design = design
        self.verbSpacing = verbSpacing ?? max(3.5, round(fontSize * 0.28 * 2) / 2)
        self.verbColor = verbColor
        self.token = InlineCardToken(
            rank: rank,
            suit: suit,
            fontSize: fontSize,
            weight: weight,
            design: design,
            suitSpacing: suitSpacing,
            rankColor: rankColor ?? verbColor,
            suitColor: suitColor ?? rankColor ?? verbColor
        )
    }

    var body: some View {
        HStack(alignment: .center, spacing: verbSpacing) {
            Text(verb)
                .font(.system(size: fontSize, weight: weight, design: design))
                .optionalForegroundStyle(verbColor)
                .lineLimit(1)
            token
        }
    }
}

// MARK: - Shared Card Hand Focus Tone & Felt Suit Tints

extension EnvironmentValues {
    @Entry var personalPrefs: PersonalPrefs? = nil
}

extension PlayingSuit {
    /// Legible suit ink directly on green tabletop felt in both 2-color and 4-color decks.
    func feltTint(highContrast: Bool) -> Color {
        if highContrast {
            switch self {
            case .hearts: return Color(red: 1.0, green: 0.62, blue: 0.64)
            case .diamonds: return Color(red: 0.66, green: 0.86, blue: 1.0)
            case .clubs: return Color(red: 0.64, green: 0.95, blue: 0.78)
            case .spades: return HousePalette.textPrimary
            }
        }
        return isRedStandard ? Color(red: 1.0, green: 0.62, blue: 0.64) : HousePalette.textPrimary
    }
}

extension WireSuit {
    func feltTint(highContrast: Bool) -> Color {
        playingSuit.feltTint(highContrast: highContrast)
    }
}

/// Shared tabletop hand focus treatment: warm cream paper, `#105BC6`/`#9AC5FD` playable top rim,
/// and gentle `0.145` resting shade on waiting/unplayable cards.
enum CardHandTone: Equatable, Sendable {
    case resting, choice

    static let stock = Color(red: 1, green: 249 / 255, blue: 233 / 255)
    static let blue = Color(red: 16 / 255, green: 91 / 255, blue: 198 / 255)
    static let blueHighlight = Color(red: 154 / 255, green: 197 / 255, blue: 253 / 255)
    /// Fixed high-contrast mint (`#ADF0CF`) legible on green felt in both Light and Dark modes.
    static let feltMint = Color(red: 0.68, green: 0.94, blue: 0.81)

    init(_ id: UInt32, choices: Set<UInt32>, setAside: Bool = false) {
        self = !setAside && choices.contains(id) ? .choice : .resting
    }
}

typealias PitchHandTone = CardHandTone

struct CardHandToneModifier: ViewModifier {
    let tone: CardHandTone?
    let width: CGFloat
    let radius: CGFloat
    var marked: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if let tone {
            let ready = tone == .choice
            let showRim = ready && !marked
            let edge = min(8, max(5, width * 0.05))
            let sheet = RoundedRectangle(cornerRadius: radius, style: .continuous)
            content
                .saturation(ready ? 1 : 0.94)
                .brightness(ready ? 0.022 : 0)
                .overlay {
                    sheet.fill(.black.opacity(ready ? 0 : 0.145))
                        .allowsHitTesting(false)
                }
                .overlay {
                    VStack(spacing: 0) {
                        CardHandTone.blueHighlight.frame(height: 1)
                        CardHandTone.blue.frame(height: edge - 1)
                        Spacer(minLength: 0)
                    }
                    .clipShape(sheet)
                    .opacity(showRim ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: tone)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: marked)
        } else {
            content
        }
    }
}

typealias PitchHandPaper = CardHandToneModifier

extension View {
    func cardHandTone(
        _ tone: CardHandTone?,
        width: CGFloat,
        radius: CGFloat,
        marked: Bool = false
    ) -> some View {
        modifier(CardHandToneModifier(tone: tone, width: width, radius: radius, marked: marked))
    }
}

/// Exact hit-testing region covering only the card and its exposed-strip attached Play tab,
/// so empty space beside the tab never steals taps from neighboring cards.
struct CardWithTabShape: Shape {
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let tabWidth: CGFloat
    let tabHeight: CGFloat
    let alignTrailing: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let cardY = rect.maxY - cardHeight
        path.addRect(CGRect(x: 0, y: cardY, width: cardWidth, height: cardHeight))
        if tabHeight > 0 && tabWidth > 0 {
            let tabX = alignTrailing ? (cardWidth - tabWidth) : 0
            path.addRect(CGRect(x: tabX, y: cardY - tabHeight, width: tabWidth, height: tabHeight))
        }
        return path
    }
}

// MARK: - Shared Vector Card Paper Surface (Used by Both PlayingCardView & PitchPaper)

enum CardPaperStock: Equatable, Sendable {
    case ivory
    case warm
    case trumpParchment

    var gradientColors: [Color] {
        switch self {
        case .ivory:
            return [HousePalette.cardIvory, HousePalette.cardIvoryBottom]
        case .warm:
            return [CardHandTone.stock, CardHandTone.stock]
        case .trumpParchment:
            return [HousePalette.trumpParchmentTop, HousePalette.trumpParchmentBottom]
        }
    }
}

/// Single shared vector card-paper surface rendered by both `PlayingCardView` and `PitchPaper`
/// across all six games — eliminating duplicated stock gradients, corner clipping, and PDF print layout.
struct CardPaperView: View {
    let face: PitchCard
    let prefs: PersonalPrefs
    var equalJokers: Bool = false
    var stock: CardPaperStock = .ivory
    var cornerRadius: CGFloat
    var mirrorIndexRight: Bool = false
    var cascade: Bool = false
    var reserveTopEdge: Bool = false
    var fanIndexCenter: CGFloat? = nil
    var trumpAccentBarColor: Color? = nil
    var trumpAccentBarWidth: CGFloat? = nil
    var paperShadowColor: Color? = nil
    var paperShadowRadius: CGFloat = 4
    var paperShadowY: CGFloat = 3

    var body: some View {
        let sheet = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            sheet
                .fill(
                    LinearGradient(
                        colors: stock.gradientColors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(
                    color: paperShadowColor ?? .clear,
                    radius: paperShadowColor == nil ? 0 : paperShadowRadius,
                    y: paperShadowColor == nil ? 0 : paperShadowY
                )

            if let accent = trumpAccentBarColor, !cascade {
                HStack(spacing: 0) {
                    if mirrorIndexRight { Spacer(minLength: 0) }
                    Rectangle()
                        .fill(accent.opacity(0.86))
                        .frame(width: trumpAccentBarWidth ?? 3.2)
                    if !mirrorIndexRight { Spacer(minLength: 0) }
                }
                .clipShape(sheet)
            }

            PlayingCardPrint(
                face: face,
                prefs: prefs,
                equalJokers: equalJokers,
                mirror: mirrorIndexRight,
                cascade: cascade,
                reserveEdge: reserveTopEdge,
                fanIndexCenter: fanIndexCenter
            )
        }
    }
}

// MARK: - Ground-Up Bicycle/Kem Jumbo-Index Playing Card

extension EnvironmentValues {
    @Entry var equalPitchJokers = false
}

struct PlayingCardView: View {
    @Environment(\.equalPitchJokers) private var equalJokers
    private var face: PitchCard { equalJokers && card == .lowJoker ? .highJoker : card }
    private var spokenName: String { equalJokers && face == .highJoker ? "Joker" : card.accessibleName }

    let card: PitchCard
    let prefs: PersonalPrefs
    var size: CardSize = .hand
    var displayMode: CardDisplayMode = .fanSideIndex
    var pitchRole: PitchCardVisualRole = .offSuit
    var trumpSuitForAccent: PlayingSuit? = nil
    var isMandatoryKeeper: Bool = false
    var isMarkedForDiscard: Bool = false
    var isPlayable: Bool = false
    var isDimmed: Bool = false
    var isSelected: Bool = false
    var isWinnerHighlighted: Bool = false
    var idlePlayableLift: CGFloat = 0
    /// Explicit width override used by `HeldCardFan` for exact viewport math.
    var explicitWidth: CGFloat? = nil
    var explicitCornerRadius: CGFloat? = nil
    var mirrorIndexRight: Bool = false
    var pitchExchange = false
    var useWarmStock: Bool = false
    var handTone: CardHandTone? = nil
    var directionalShadowX: CGFloat = 0
    var action: (() -> Void)?

    enum CardSize {
        case crest      // Hero fanned emblem
        case mini       // Tiny inline / cascade preview
        case table      // Played cards on center baize trick
        case preview    // Settings card fan preview
        case hand       // Held player hand fan

        var baseWidth: CGFloat {
            switch self {
            case .crest: return 50
            case .mini: return 40
            case .table: return 82
            case .preview: return 82
            case .hand: return 96
            }
        }

        var radius: CGFloat {
            switch self {
            case .crest: return 6.5
            case .mini: return 5.5
            case .table: return 8.5
            case .preview: return 9
            case .hand: return 10
            }
        }
    }

    private var indexScale: CGFloat {
        switch prefs.indexSize {
        case .standard: return 0.94
        case .large: return 1.0
        case .extraLarge: return 1.12
        }
    }

    private var width: CGFloat {
        if let explicitWidth { return explicitWidth }
        let prefFactor: CGFloat = (size == .crest || size == .mini) ? 1.0 : (1.0 + (indexScale - 1.0) * 0.25)
        return size.baseWidth * prefFactor
    }

    private var height: CGFloat {
        width * 1.404
    }

    private var cornerRadius: CGFloat {
        explicitCornerRadius ?? max(5, width * 0.096)
    }

    private static let woodblockLowJokerTeal = Color(red: 30.0 / 255.0, green: 93.0 / 255.0, blue: 82.0 / 255.0) // #1E5D52

    private var suitInk: Color {
        switch face {
        case let .standard(suit, _):
            return HousePalette.suitColor(for: suit, highContrast: prefs.highContrast)
        case .highJoker:
            return HousePalette.brandCrimson
        case .lowJoker:
            return equalJokers ? HousePalette.brandCrimson : Self.woodblockLowJokerTeal
        }
    }

    private var trumpAccentColor: Color {
        if let suit = trumpSuitForAccent {
            return HousePalette.suitColor(for: suit, highContrast: prefs.highContrast)
        }
        switch pitchRole {
        case .offJack(let s), .onThree(let s), .offThree(let s):
            return HousePalette.suitColor(for: s, highContrast: prefs.highContrast)
        case .highJoker:
            return HousePalette.brandCrimson
        case .lowJoker:
            return equalJokers ? HousePalette.brandCrimson : Self.woodblockLowJokerTeal
        default:
            return suitInk
        }
    }

    private var isTrumpParchment: Bool {
        pitchRole.isTrump
    }

    var body: some View {
        if let action {
            Button(action: action) {
                cardBody
            }
            .buttonStyle(DirectTableButtonStyle())
            .accessibilityLabel(spokenName)
            .accessibilityAddTraits(isSelected || isMarkedForDiscard ? .isSelected : [])
        } else {
            cardBody
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spokenName)
                .accessibilityAddTraits(isMarkedForDiscard ? .isSelected : [])
        }
    }

    private var showDirectPlayableRim: Bool {
        isPlayable && handTone == nil && !isDimmed && !isSelected && !isMarkedForDiscard && !isWinnerHighlighted
    }

    private var stationaryFocusMode: Bool {
        handTone != nil || useWarmStock
    }

    private var cardBody: some View {
        let sheet = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let reserveTopRim = pitchExchange || showDirectPlayableRim || (handTone == .choice && !isSelected && !isMarkedForDiscard)
        let stock: CardPaperStock = (pitchExchange || useWarmStock)
            ? .warm
            : (isTrumpParchment ? .trumpParchment : .ivory)
        return ZStack {
            // Card paper + artwork layer (tinted/shaded by handTone or isDimmed without muddying discard/selection chrome)
            ZStack {
                CardPaperView(
                    face: face,
                    prefs: prefs,
                    equalJokers: equalJokers,
                    stock: stock,
                    cornerRadius: cornerRadius,
                    mirrorIndexRight: mirrorIndexRight,
                    cascade: displayMode == .cascadeTopStrip,
                    reserveTopEdge: reserveTopRim,
                    trumpAccentBarColor: (isTrumpParchment && displayMode == .fanSideIndex) ? trumpAccentColor : nil,
                    trumpAccentBarWidth: max(2.8, width * 0.036)
                )

                if displayMode == .cascadeTopStrip {
                    cascadeTopStripLayer(topRimInset: showDirectPlayableRim ? 2.5 : 0)
                }

                // Restrained shadow veil for non-playable off-suit cards when not using CardHandTone
                if isDimmed && handTone == nil {
                    sheet.fill(HousePalette.baizeEdge.opacity(0.26))
                }
            }
            .cardHandTone(handTone, width: width, radius: cornerRadius,
                          marked: isSelected || isMarkedForDiscard || isWinnerHighlighted)

            // Direct playable top rim when `isPlayable` is set without `handTone`
            if showDirectPlayableRim {
                let rimHeight: CGFloat = displayMode == .cascadeTopStrip
                    ? 3
                    : min(7, max(4, width * 0.048))
                VStack(spacing: 0) {
                    CardHandTone.blueHighlight.frame(height: 1)
                    CardHandTone.blue.frame(height: max(1, rimHeight - 1))
                    Spacer(minLength: 0)
                }
                .clipShape(sheet)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }

            // Discard mark overlay for Pitch 2-tier exchange (rendered above any tone/dimming veil!)
            if isMarkedForDiscard {
                VStack(spacing: 0) {
                    HStack {
                        if mirrorIndexRight { Spacer(minLength: 0) }
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: max(17, width * 0.22), weight: .bold))
                            .foregroundStyle(HousePalette.alertCoral)
                            .background(Circle().fill(HousePalette.cardIvory).padding(1.5))
                            .padding(.horizontal, max(5, width * 0.06))
                            .padding(.top, width * 0.65)
                        if !mirrorIndexRight { Spacer(minLength: 0) }
                    }
                    Spacer(minLength: 0)
                }
            }

            // Crisp physical border (coral when discarding, blue in Pitch focus, emerald otherwise)
            sheet.strokeBorder(borderColor, lineWidth: borderWidth)
        }
        .frame(width: width, height: height)
        .compositingGroup()
        // Crisp directional paper-edge cast shadow separating overlapping cream cards
        .shadow(
            color: Color.black.opacity(isDimmed ? 0.20 : 0.42),
            radius: isSelected ? 10 : 5,
            x: directionalShadowX,
            y: isSelected ? 7 : 3
        )
        .shadow(
            color: isWinnerHighlighted
                ? HousePalette.cardLiftRim.opacity(0.55)
                : Color.black.opacity(0.22),
            radius: isWinnerHighlighted ? 9 : 1.5,
            x: 0,
            y: 1
        )
        .offset(y: displayMode == .cascadeTopStrip ? 0 : (isSelected && !stationaryFocusMode ? -18 : idlePlayableLift))
    }

    private var borderColor: Color {
        if isMarkedForDiscard { return HousePalette.alertCoral }
        if isSelected { return stationaryFocusMode ? CardHandTone.blue : HousePalette.cardLiftRim }
        if isWinnerHighlighted { return HousePalette.cardLiftRim }
        return Color(red: 28.0 / 255.0, green: 34.0 / 255.0, blue: 30.0 / 255.0).opacity(0.22)
    }

    private var borderWidth: CGFloat {
        if isMarkedForDiscard || isWinnerHighlighted { return 2.2 }
        if isSelected { return stationaryFocusMode ? 2.6 : 2.2 }
        return 0.85
    }

    // MARK: - Mode B: Horizontal Top Strip for Vertical Cascades (Bridge Dummy & Nerts)

    private func cascadeTopStripLayer(topRimInset: CGFloat = 0) -> some View {
        let stripRank = max(12.5, width * 0.245)
        let stripPip = stripRank * 0.80
        let isTen = card.rankLabel == "10"

        return VStack(spacing: 0) {
            HStack(spacing: 2) {
                switch face {
                case .highJoker:
                    JesterHatIcon(isHigh: true, size: stripRank * 1.05)
                case .lowJoker:
                    JesterHatIcon(isHigh: false, size: stripRank * 1.05)
                case .standard:
                    Text(card.rankLabel)
                        .font(.system(size: stripRank, weight: .heavy, design: .rounded))
                        .tracking(isTen ? -1.8 : -0.2)
                        .scaleEffect(x: isTen ? 0.84 : 0.95, y: 1.0, anchor: .leading)
                        .lineLimit(1)
                }
                Spacer(minLength: 2)
                switch face {
                case .highJoker:
                    Image(systemName: "star.fill")
                        .font(.system(size: stripPip, weight: .bold))
                case .lowJoker:
                    Image(systemName: "star")
                        .font(.system(size: stripPip, weight: .bold))
                case let .standard(suit, _):
                    Image(systemName: suit.sfSymbolName)
                        .font(.system(size: stripPip, weight: .bold))
                }
            }
            .foregroundStyle(suitInk)
            .padding(.horizontal, max(5, width * 0.09))
            .padding(.top, max(3, width * 0.048) + topRimInset)

            Spacer(minLength: 0)
        }
    }

}

struct HeldCardFan: View {
    let cards: [OrderedHandCard]
    let prefs: PersonalPrefs
    let profile: TableLayoutProfile
    var availableWidth: CGFloat
    var trumpSuitForAccent: PlayingSuit? = nil
    var playableIDs: Set<UInt32> = []
    var selectedIDs: Set<UInt32> = []
    var markedDiscardIDs: Set<UInt32> = []
    var mandatoryKeeperIDs: Set<UInt32> = []
    var dimNonPlayable: Bool = false
    /// Slightly tighter dimensions when rendering two stacked exchange tiers.
    var isPitchExchange: Bool = false
    /// Opt-in Pitch hand-focus treatment: warm paper, `#105BC6`/`#9AC5FD` playable top rim,
    /// gentle `0.145` waiting shade, stationary attached blue Play tab, tap-tap commit, and upward swipe.
    var usePitchFocus: Bool = false
    /// Custom label for the attached blue tab when `usePitchFocus` is enabled (defaults to `"Play <card>"`).
    var actionLabel: ((WireCard) -> String)? = nil
    /// Invoked on second tap of a selected playable card OR upward swipe commit when `usePitchFocus` is enabled.
    var onSwipeCommit: ((WireCard) -> Void)? = nil
    var onCardTap: ((WireCard) -> Void)? = nil
    var onInertTap: (() -> Void)? = nil

    @State private var swipingCardID: UInt32? = nil

    private var isLeftHanded: Bool { prefs.handedness == .left }

    private func exposedSpan(at idx: Int, layout: HeldHandLayout) -> CGFloat {
        guard idx + 1 < layout.positions.count else { return layout.cardWidth }
        let cur = layout.positions[idx]
        let next = layout.positions[idx + 1]
        if abs(next.y - cur.y) > layout.cardWidth * 0.5 {
            return layout.cardWidth
        }
        return min(layout.cardWidth, max(24, abs(next.x - cur.x)))
    }

    var body: some View {
        let layout = HeldHandLayout(gaps: cards.map(\.gapBefore), availableWidth: max(80, availableWidth),
                                    compact: profile.isCompact, tier: isPitchExchange, leftHanded: isLeftHanded)
        let tabHeight: CGFloat = usePitchFocus ? max(28, round(layout.cardWidth * 0.34)) : 0
        let extraTop: CGFloat = usePitchFocus ? max(0, tabHeight - 16) : 0
        ZStack(alignment: .topLeading) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { idx, item in
                let position = layout.positions[idx]
                let isDiscard = markedDiscardIDs.contains(item.card.id)
                let isSelected = selectedIDs.contains(item.card.id)
                let isPlayableCard = playableIDs.contains(item.card.id)
                if usePitchFocus {
                    let tone = CardHandTone(item.card.id, choices: playableIDs)
                    let span = exposedSpan(at: idx, layout: layout)
                    let cardSelected = isSelected && isPlayableCard && swipingCardID == nil
                    let legibleTabWidth = min(layout.cardWidth, max(span, 54))
                    HeldFanFocusCard(
                        item: item,
                        prefs: prefs,
                        trumpSuitForAccent: trumpSuitForAccent,
                        tone: tone,
                        isSelected: cardSelected,
                        isMarkedForDiscard: isDiscard,
                        isMandatoryKeeper: mandatoryKeeperIDs.contains(item.card.id),
                        cardWidth: layout.cardWidth,
                        tabWidth: cardSelected ? legibleTabWidth : span,
                        tabHeight: tabHeight,
                        isLeftHanded: isLeftHanded,
                        canSwipeCommit: onSwipeCommit != nil,
                        actionLabel: actionLabel,
                        onDraggingChanged: { dragging in
                            if dragging { swipingCardID = item.card.id }
                            else if swipingCardID == item.card.id { swipingCardID = nil }
                        },
                        onSelect: {
                            HouseHaptics.selection()
                            onCardTap?(item.card)
                        },
                        onCommit: {
                            if let onSwipeCommit {
                                onSwipeCommit(item.card)
                            } else {
                                HouseHaptics.medium()
                                onCardTap?(item.card)
                            }
                        },
                        onInertTap: onInertTap
                    )
                    .rotationEffect(.degrees(position.degrees), anchor: .bottom)
                    .position(x: position.x, y: position.y + extraTop + (isDiscard ? 6 : 0))
                    .zIndex(
                        swipingCardID == item.card.id
                            ? Double(cards.count + 20)
                            : (cardSelected ? Double(cards.count + 5) : Double(idx))
                    )
                } else {
                    let isDimmed = dimNonPlayable && !isPlayableCard
                    let tone = isPitchExchange ? CardHandTone(item.id, choices: playableIDs) : nil
                    let tap = ((isPitchExchange && tone != .choice) || isDimmed) ? nil : onCardTap
                    PlayingCardView(
                        card: item.card.toPitchCard(),
                        prefs: prefs,
                        size: .hand,
                        displayMode: .fanSideIndex,
                        pitchRole: item.pitchRole,
                        trumpSuitForAccent: trumpSuitForAccent,
                        isMandatoryKeeper: mandatoryKeeperIDs.contains(item.card.id),
                        isMarkedForDiscard: isDiscard,
                        isPlayable: isPitchExchange ? false : isPlayableCard,
                        isDimmed: isDimmed,
                        isSelected: isSelected,
                        explicitWidth: layout.cardWidth,
                        mirrorIndexRight: isLeftHanded,
                        pitchExchange: isPitchExchange,
                        handTone: tone,
                        directionalShadowX: isLeftHanded ? 4.5 : -4.5,
                        action: tap.map { handler in
                            {
                                HouseHaptics.light()
                                handler(item.card)
                            }
                        }
                    )
                    .rotationEffect(.degrees(position.degrees), anchor: .bottom)
                    .position(x: position.x, y: position.y + (isDiscard ? 6 : 0))
                    .zIndex(Double(idx))
                }
            }
        }
        .frame(width: layout.width, height: layout.height + extraTop)
        .animation(.spring(response: 0.24, dampingFraction: 0.80), value: selectedIDs)
        .animation(.spring(response: 0.24, dampingFraction: 0.80), value: markedDiscardIDs)
    }
}

private struct HeldFanFocusCard: View {
    let item: OrderedHandCard
    let prefs: PersonalPrefs
    let trumpSuitForAccent: PlayingSuit?
    let tone: CardHandTone
    let isSelected: Bool
    let isMarkedForDiscard: Bool
    let isMandatoryKeeper: Bool
    let cardWidth: CGFloat
    let tabWidth: CGFloat
    let tabHeight: CGFloat
    let isLeftHanded: Bool
    let canSwipeCommit: Bool
    let actionLabel: ((WireCard) -> String)?
    let onDraggingChanged: (Bool) -> Void
    let onSelect: () -> Void
    let onCommit: () -> Void
    var onInertTap: (() -> Void)? = nil

    @State private var dragOffset: CGFloat = 0
    @State private var isDraggingUp = false
    @GestureState private var gestureActive = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.equalPitchJokers) private var equalJokers

    private var cardHeight: CGFloat { cardWidth * 1.404 }
    private var isPlayable: Bool { tone == .choice }

    private func isUpwardDominant(_ t: CGSize) -> Bool {
        -t.height > abs(t.width) * 1.15 && t.height < -14
    }

    private func commitsSwipe(_ t: CGSize) -> Bool {
        -t.height > max(44, abs(t.width) * 1.15)
    }

    private func resetDrag() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.82)) {
            dragOffset = 0
        }
        if isDraggingUp {
            isDraggingUp = false
            onDraggingChanged(false)
        }
    }

    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($gestureActive) { _, state, _ in
                state = true
            }
            .onChanged { value in
                let t = value.translation
                if isUpwardDominant(t) {
                    if !isDraggingUp {
                        isDraggingUp = true
                        onDraggingChanged(true)
                    }
                    dragOffset = min(0, t.height + 14)
                } else if isDraggingUp {
                    if t.height >= -14 || abs(t.width) > abs(t.height) * 1.15 {
                        resetDrag()
                    } else {
                        dragOffset = min(0, t.height + 14)
                    }
                }
            }
            .onEnded { value in
                if isDraggingUp && commitsSwipe(value.translation) {
                    dragOffset = 0
                    isDraggingUp = false
                    onDraggingChanged(false)
                    onCommit()
                } else {
                    resetDrag()
                }
            }
    }

    @ViewBuilder
    private func cardFace(marked: Bool) -> some View {
        PlayingCardView(
            card: item.card.toPitchCard(),
            prefs: prefs,
            size: .hand,
            displayMode: .fanSideIndex,
            pitchRole: item.pitchRole,
            trumpSuitForAccent: trumpSuitForAccent,
            isMandatoryKeeper: isMandatoryKeeper,
            isMarkedForDiscard: isMarkedForDiscard,
            isPlayable: isPlayable,
            isDimmed: false,
            isSelected: marked,
            explicitWidth: cardWidth,
            mirrorIndexRight: isLeftHanded,
            useWarmStock: true,
            handTone: tone,
            directionalShadowX: isLeftHanded ? 4.5 : -4.5
        )
    }

    var body: some View {
        Group {
            if !isPlayable {
                cardFace(marked: false)
                    .contentShape(Rectangle())
                    .onTapGesture { onInertTap?() }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(item.card.accessibleName)
                    .accessibilityAddTraits(isMarkedForDiscard ? .isSelected : [])
                    .frame(width: cardWidth, height: cardHeight, alignment: .bottom)
            } else {
                let showTab = isSelected && !isDraggingUp
                let marked = isSelected || (isDraggingUp && -dragOffset > 30)
                let customTitle = actionLabel?(item.card)
                let baseTabFont = min(17, max(11, cardWidth * 0.165))
                let estEm: CGFloat = item.card.joker != nil ? (equalJokers ? 5.6 : 7.0) : (item.card.rank == .ten ? 5.0 : 4.5)
                let tabFont = min(baseTabFont, max(10, (tabWidth - 8) / estEm))
                let tabRadius = min(8, cardWidth * 0.08)

                let playableButton = Button {
                    if isSelected { onCommit() } else { onSelect() }
                } label: {
                    VStack(alignment: isLeftHanded ? .trailing : .leading, spacing: -2) {
                        if showTab {
                            Group {
                                if let customTitle {
                                    Text(PlayingSuit.applyingTextPresentation(to: customTitle))
                                        .font(.system(size: baseTabFont, weight: .bold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.56)
                                } else {
                                    CardActionLabel(
                                        verb: "Play",
                                        card: item.card,
                                        equalJokers: equalJokers,
                                        fontSize: tabFont,
                                        weight: .bold,
                                        suitSpacing: tabFont < 12 ? 1.5 : 1.75,
                                        verbColor: .white
                                    )
                                    .minimumScaleFactor(0.70)
                                }
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, tabWidth < 56 ? 3 : 4)
                            .frame(width: tabWidth, height: tabHeight)
                            .background(
                                UnevenRoundedRectangle(
                                    topLeadingRadius: tabRadius,
                                    bottomLeadingRadius: 0,
                                    bottomTrailingRadius: 0,
                                    topTrailingRadius: tabRadius,
                                    style: .continuous
                                )
                                .fill(CardHandTone.blue)
                            )
                        }
                        cardFace(marked: marked)
                    }
                    .contentShape(
                        CardWithTabShape(
                            cardWidth: cardWidth,
                            cardHeight: cardHeight,
                            tabWidth: showTab ? tabWidth : 0,
                            tabHeight: showTab ? tabHeight : 0,
                            alignTrailing: isLeftHanded
                        )
                    )
                }
                .buttonStyle(DirectTableButtonStyle())
                .accessibilityLabel((isSelected ? "Play " : "Select ") + item.card.accessibleName)
                .accessibilityAddTraits(isSelected || isMarkedForDiscard ? .isSelected : [])

                Group {
                    if canSwipeCommit {
                        playableButton
                            .highPriorityGesture(swipeGesture)
                            .onChange(of: gestureActive) { _, active in
                                if !active && (isDraggingUp || dragOffset != 0) {
                                    resetDrag()
                                }
                            }
                    } else {
                        playableButton
                    }
                }
                .offset(y: min(0, dragOffset))
                .frame(width: cardWidth, height: cardHeight, alignment: .bottom)
            }
        }
        .onChange(of: isPlayable) { _, playable in
            if !playable && (isDraggingUp || dragOffset != 0) {
                dragOffset = 0
                isDraggingUp = false
                onDraggingChanged(false)
            }
        }
        .onDisappear {
            if isDraggingUp {
                isDraggingUp = false
                onDraggingChanged(false)
            }
        }
    }
}

// MARK: - Engraved Card Print & Back

/// The exporter writes one page per illustration, then its separately placed corner.
struct PlayingCardPrint: View {
    static let deck = Bundle.main.url(forResource: "PitchDeck", withExtension: "pdf")
        .flatMap { CGPDFDocument($0 as CFURL) }
    let face: PitchCard
    let prefs: PersonalPrefs
    let equalJokers: Bool
    let mirror: Bool
    var cascade = false
    var reserveEdge = false
    var fanIndexCenter: CGFloat? = nil

    var page: Int {
        if let suit = face.suit, let rank = face.rank,
           let i = WireSuit.allCases.firstIndex(of: WireSuit(playingSuit: suit)) {
            let offset = prefs.highContrast && i < 2 ? 54 : 0
            return 1 + i * WireRank.allCases.count + rank - 2 + offset
        }
        return equalJokers || face == .highJoker ? 53 : 54
    }

    var body: some View {
        if let art = Self.deck?.page(at: page), let corner = Self.deck?.page(at: page + 80) {
            let indexScale: CGFloat = prefs.indexSize == .extraLarge ? 1.10 : prefs.indexSize == .standard ? 0.94 : 1.0
            Canvas { context, size in
                context.withCGContext { cg in
                    let media = art.getBoxRect(.mediaBox)
                    cg.translateBy(x: 0, y: size.height)
                    cg.scaleBy(x: size.width / media.width, y: -size.height / media.height)
                    let unit = media.width / 180
                    cg.saveGState()
                    if cascade {
                        cg.translateBy(x: media.width * 0.065, y: media.height * 0.02)
                        cg.scaleBy(x: 0.87, y: 0.74)
                    } else if mirror {
                        cg.translateBy(x: -28 * unit, y: 0)
                    }
                    if fanIndexCenter == nil { cg.drawPDFPage(art) }
                    cg.restoreGState()
                    guard !cascade else { return }

                    // In a tight fan only the index shows, centered on the exposed strip.
                    let inset = fanIndexCenter.map { media.width * $0 } ?? 29 * unit
                    let anchor = mirror ? media.width - inset : inset
                    cg.saveGState()
                    cg.translateBy(x: anchor, y: media.height - (reserveEdge ? 8 * unit : 0))
                    cg.scaleBy(x: indexScale, y: indexScale)
                    cg.translateBy(x: -29 * unit, y: -media.height)
                    cg.drawPDFPage(corner)
                    cg.restoreGState()
                    guard fanIndexCenter == nil else { return }
                    cg.translateBy(x: mirror ? 30 * unit : media.width, y: 0)
                    cg.scaleBy(x: -0.51, y: -0.51)
                    cg.translateBy(x: 0, y: -media.height)
                    cg.drawPDFPage(corner)
                }
            }
        } else {
            Text(face.accessibleName).font(.caption.bold()).foregroundStyle(.black)
        }
    }
}

struct CardBackView: View {
    static let nertsDecks = ["crimson", "navy", "forest", "amber", "plum", "teal", "copper", "slate"]
    var nerts: String?
    var width: CGFloat = 58

    var page: Int {
        if let nerts, let i = Self.nertsDecks.firstIndex(of: nerts) { return 163 + i }
        return width < 46 ? 162 : 161
    }

    var body: some View {
        let paper = RoundedRectangle(cornerRadius: width * 0.08, style: .continuous)
        Canvas { context, size in
            guard let art = PlayingCardPrint.deck?.page(at: page) else { return }
            context.withCGContext { cg in
                let media = art.getBoxRect(.mediaBox)
                cg.translateBy(x: 0, y: size.height)
                cg.scaleBy(x: size.width / media.width, y: -size.height / media.height)
                cg.drawPDFPage(art)
            }
        }
        .frame(width: width, height: width * 1.4)
        .background(HousePalette.cardIvory, in: paper)
        .clipShape(paper)
        .shadow(color: .black.opacity(0.32), radius: min(3, width / 12), y: 2)
        .accessibilityHidden(true)
    }
}
