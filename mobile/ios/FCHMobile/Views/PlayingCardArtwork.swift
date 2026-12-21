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
        case .standard: return shortLabel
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
    /// Explicit width override used by `HeldCardFan` / `BridgeDummyColumnsView` for exact viewport math.
    var explicitWidth: CGFloat? = nil
    var explicitCornerRadius: CGFloat? = nil
    var mirrorIndexRight: Bool = false
    var pitchExchange = false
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

    private var suitInk: Color {
        switch face {
        case let .standard(suit, _):
            return HousePalette.suitColor(for: suit, highContrast: prefs.highContrast)
        case .highJoker:
            return HousePalette.jokerHighPlum
        case .lowJoker:
            return equalJokers ? HousePalette.jokerHighPlum : HousePalette.jokerLowTeal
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
            return HousePalette.jokerHighPlum
        case .lowJoker:
            return equalJokers ? HousePalette.jokerHighPlum : HousePalette.jokerLowTeal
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
            .buttonStyle(TactileCardButtonStyle())
            .accessibilityLabel(spokenName)
            .accessibilityAddTraits(isSelected || isMarkedForDiscard ? .isSelected : [])
        } else {
            cardBody
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spokenName)
                .accessibilityAddTraits(isMarkedForDiscard ? .isSelected : [])
        }
    }

    private var cardBody: some View {
        ZStack {
            // Physical linen ivory stock (subtle warm parchment tint on Pitch trump cards)
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: pitchExchange ? [PitchHandTone.stock, PitchHandTone.stock] : isTrumpParchment
                            ? [HousePalette.trumpParchmentTop, HousePalette.trumpParchmentBottom]
                            : [HousePalette.cardIvory, HousePalette.cardIvoryBottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            // Pitch trump vertical edge bar on the exposed fan edge (100% visible under 68% overlap!)
            if isTrumpParchment && displayMode == .fanSideIndex {
                HStack(spacing: 0) {
                    if mirrorIndexRight { Spacer(minLength: 0) }
                    Rectangle()
                        .fill(trumpAccentColor.opacity(0.86))
                        .frame(width: max(2.8, width * 0.036))
                    if !mirrorIndexRight { Spacer(minLength: 0) }
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }

            PlayingCardPrint(face: face, prefs: prefs, equalJokers: equalJokers,
                             mirror: mirrorIndexRight, cascade: displayMode == .cascadeTopStrip, reserveEdge: pitchExchange)
            if displayMode == .cascadeTopStrip {
                cascadeTopStripLayer
            }

            // Discard mark overlay for Pitch 2-tier exchange (large crisp crimson X on EXPOSED index side!)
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

            // Crisp physical border (emerald when selected/winner — NEVER amber!)
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(borderColor, lineWidth: borderWidth)

            // Restrained shadow veil for non-playable off-suit cards (indices remain crisp >= 5.5:1)
            if isDimmed {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(HousePalette.baizeEdge.opacity(0.26))
            }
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
        .offset(y: displayMode == .cascadeTopStrip ? 0 : (isSelected ? -18 : idlePlayableLift))
        .offset(x: displayMode == .cascadeTopStrip && isSelected ? -6 : 0)
    }

    private var borderColor: Color {
        if isMarkedForDiscard { return HousePalette.alertCoral }
        if isSelected || isWinnerHighlighted { return HousePalette.cardLiftRim }
        return Color(red: 28.0 / 255.0, green: 34.0 / 255.0, blue: 30.0 / 255.0).opacity(0.22)
    }

    private var borderWidth: CGFloat {
        if isMarkedForDiscard || isSelected || isWinnerHighlighted { return 2.2 }
        return 0.85
    }

    // MARK: - Mode B: Horizontal Top Strip for Vertical Cascades (Bridge Dummy & Nerts)

    private var cascadeTopStripLayer: some View {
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
            .padding(.top, max(3, width * 0.048))

            Spacer(minLength: 0)
        }
    }

}

struct PlayCardButton: View {
    @Environment(\.equalPitchJokers) private var equalJokers
    let hand: [WireCard]
    let playableIDs: [UInt32]
    @Binding var selection: UInt32?
    let onAction: (JSONValue) -> Void

    var body: some View {
        let card = hand.first { $0.id == selection && playableIDs.contains($0.id) }
        Button {
            guard let card, selection == card.id else { return }
            selection = nil
            HouseHaptics.medium()
            onAction(["action": "play_card", "card_id": .from(card.id)])
        } label: {
            Text(card.map { equalJokers && $0.joker != nil ? "Play Joker" : "Play \($0.buttonLabel)" } ?? "Play")
                .frame(minWidth: 82, minHeight: 44)
        }
        .accessibilityLabel(card.map { equalJokers && $0.joker != nil ? "Play Joker" : "Play \($0.accessibleName)" } ?? "Play")
        .disabled(card == nil)
        .buttonStyle(IvoryCommitButtonStyle(compact: true))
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
    var onCardTap: ((WireCard) -> Void)? = nil

    private var isLeftHanded: Bool { prefs.handedness == .left }

    var body: some View {
        let layout = HeldHandLayout(gaps: cards.map(\.gapBefore), availableWidth: availableWidth,
                                    compact: profile.isCompact, tier: isPitchExchange, leftHanded: isLeftHanded)
        ZStack(alignment: .topLeading) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { idx, item in
                let position = layout.positions[idx]
                let isDiscard = markedDiscardIDs.contains(item.card.id)
                let isDimmed = dimNonPlayable && !playableIDs.contains(item.card.id)
                let tone = isPitchExchange ? PitchHandTone(item.id, choices: playableIDs) : nil
                let tap = isPitchExchange && tone != .choice ? nil : onCardTap
                PlayingCardView(
                    card: item.card.toPitchCard(),
                    prefs: prefs,
                    size: .hand,
                    displayMode: .fanSideIndex,
                    pitchRole: item.pitchRole,
                    trumpSuitForAccent: trumpSuitForAccent,
                    isMandatoryKeeper: mandatoryKeeperIDs.contains(item.card.id),
                    isMarkedForDiscard: isDiscard,
                    isPlayable: tap != nil,
                    isDimmed: isDimmed,
                    isSelected: selectedIDs.contains(item.card.id),
                    explicitWidth: layout.cardWidth,
                    mirrorIndexRight: isLeftHanded,
                    pitchExchange: isPitchExchange,
                    directionalShadowX: isLeftHanded ? 4.5 : -4.5,
                    action: tap.map { handler in
                        {
                            HouseHaptics.light()
                            handler(item.card)
                        }
                    }
                )
                .modifier(PitchHandPaper(tone: tone, width: layout.cardWidth, radius: max(5, layout.cardWidth * 0.096)))
                .rotationEffect(.degrees(position.degrees), anchor: .bottom)
                .position(x: position.x, y: position.y + (isDiscard ? 6 : 0))
                .zIndex(Double(idx))
            }
        }
        .frame(width: layout.width, height: layout.height)
        .animation(.spring(response: 0.24, dampingFraction: 0.80), value: selectedIDs)
        .animation(.spring(response: 0.24, dampingFraction: 0.80), value: markedDiscardIDs)
    }
}

// MARK: - 4-Column Vertical Exposed Bridge Dummy (`.cascadeTopStrip`)

struct BridgeDummyColumnsView: View {
    let columns: [BridgeDummyColumn]
    let prefs: PersonalPrefs
    let profile: TableLayoutProfile
    var playableIDs: Set<UInt32> = []
    var isDeclarerTurn: Bool = false
    var selectedID: UInt32?
    var onCardTap: ((WireCard) -> Void)? = nil

    private var cardWidth: CGFloat {
        if profile.isCompact { return 58 }
        return profile.isLandscape ? 78 : 70
    }

    private var verticalStep: CGFloat {
        if profile.isCompact { return 25 }
        return profile.isLandscape ? 32 : 28
    }

    var body: some View {
        HStack(alignment: .top, spacing: profile.isCompact ? 7 : 14) {
            ForEach(columns) { col in
                let cardH = cardWidth * 1.404
                let colHeight = cardH + CGFloat(max(0, col.cards.count - 1)) * verticalStep
                VStack(spacing: 4) {
                    // Subtle suit column header (ivory marker on trump column, zero gold!)
                    HStack(spacing: 3) {
                        Image(systemName: col.suit.playingSuit.sfSymbolName)
                            .font(.system(size: profile.isCompact ? 10 : 11.5, weight: .bold))
                            .foregroundStyle(
                                col.suit.isRed
                                    ? Color(red: 245.0 / 255.0, green: 132.0 / 255.0, blue: 138.0 / 255.0)
                                    : HousePalette.textPrimary
                            )
                        if col.isTrump {
                            Text("TRUMP")
                                .font(.system(size: 8.5, weight: .heavy))
                                .tracking(0.5)
                                .foregroundStyle(HousePalette.selectedChipInk)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 1)
                                .background(HousePalette.selectedChipBg, in: Capsule())
                        }
                    }

                    ZStack(alignment: .top) {
                        ForEach(Array(col.cards.enumerated()), id: \.element.id) { idx, card in
                            let playable = isDeclarerTurn && playableIDs.contains(card.id)
                            let dimmed = isDeclarerTurn && !playableIDs.isEmpty && !playable
                            PlayingCardView(
                                card: card.toPitchCard(),
                                prefs: prefs,
                                size: .table,
                                displayMode: .cascadeTopStrip,
                                isPlayable: playable,
                                isDimmed: dimmed,
                                isSelected: playable && selectedID == card.id,
                                explicitWidth: cardWidth,
                                explicitCornerRadius: profile.isCompact ? 6.5 : 8,
                                action: playable ? { onCardTap?(card) } : nil
                            )
                            .offset(y: CGFloat(idx) * verticalStep)
                            .zIndex(Double(idx))
                        }
                    }
                    .frame(width: cardWidth, height: colHeight, alignment: .top)
                }
            }
        }
    }
}

// MARK: - Tactile Card Press Style & Engraved Card Back

private struct TactileCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 1.03 : 1.0)
            .offset(y: configuration.isPressed ? -6 : 0)
            .animation(.spring(response: 0.18, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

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
                        cg.translateBy(x: 0, y: media.height * 0.02)
                        cg.scaleBy(x: 0.87, y: 0.74)
                    } else if mirror {
                        cg.translateBy(x: -28 * unit, y: 0)
                    }
                    cg.drawPDFPage(art)
                    cg.restoreGState()
                    guard !cascade else { return }

                    let anchor = mirror ? media.width - 29 * unit : 29 * unit
                    cg.saveGState()
                    cg.translateBy(x: anchor, y: media.height - (reserveEdge ? 8 * unit : 0))
                    cg.scaleBy(x: indexScale, y: indexScale)
                    cg.translateBy(x: -29 * unit, y: -media.height)
                    cg.drawPDFPage(corner)
                    cg.restoreGState()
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
