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

// MARK: - Ground-Up Bicycle/Kem Jumbo-Index Playing Card

struct PlayingCardView: View {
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
    var directionalShadowX: CGFloat = 0
    var action: (() -> Void)?

    enum CardSize {
        case crest      // Hero fanned emblem
        case mini       // Tiny inline / cascade preview
        case table      // Played cards on center baize trick
        case preview    // My Deck preview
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
        switch card {
        case let .standard(suit, _):
            return HousePalette.suitColor(for: suit, highContrast: prefs.highContrast)
        case .highJoker:
            return HousePalette.jokerHighPlum
        case .lowJoker:
            return HousePalette.jokerLowTeal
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
            return HousePalette.jokerLowTeal
        default:
            return suitInk
        }
    }

    private var isTrumpParchment: Bool {
        pitchRole.isTrump
    }

    var body: some View {
        if let action, (isPlayable || isMarkedForDiscard) {
            Button(action: action) {
                cardBody
            }
            .buttonStyle(TactileCardButtonStyle())
            .accessibilityLabel(card.accessibleName)
            .accessibilityHint("Tap to select or play this card.")
        } else if let action {
            Button(action: action) {
                cardBody
            }
            .buttonStyle(TactileCardButtonStyle())
            .accessibilityLabel(card.accessibleName)
        } else {
            cardBody
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(card.accessibleName)
        }
    }

    private var cardBody: some View {
        ZStack {
            // Physical linen ivory stock (subtle warm parchment tint on Pitch trump cards)
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: isTrumpParchment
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

            // Quiet, uncluttered center artwork positioned clear of corner indices
            centerArtwork
                .padding(
                    .leading,
                    (displayMode == .fanSideIndex && size == .hand)
                        ? (mirrorIndexRight ? width * 0.08 : width * 0.34)
                        : width * 0.22
                )
                .padding(
                    .trailing,
                    (displayMode == .fanSideIndex && size == .hand)
                        ? (mirrorIndexRight ? width * 0.34 : width * 0.08)
                        : width * 0.22
                )
                .padding(.top, displayMode == .cascadeTopStrip ? height * 0.28 : (size == .table ? height * 0.22 : height * 0.26))
                .padding(.bottom, size == .table ? height * 0.22 : 0)
                .padding(.bottom, height * 0.14)

            // Mode-specific Jumbo Index
            switch displayMode {
            case .fanSideIndex:
                fanSideIndexLayer
            case .cascadeTopStrip:
                cascadeTopStripLayer
            }

            // Discard mark overlay for Pitch 2-tier exchange (large crisp crimson X on EXPOSED index side!)
            if isMarkedForDiscard {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(HousePalette.well.opacity(0.28))
                VStack {
                    Spacer(minLength: 0)
                    HStack {
                        if mirrorIndexRight { Spacer(minLength: 0) }
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: max(17, width * 0.22), weight: .bold))
                            .foregroundStyle(HousePalette.alertCoral)
                            .background(Circle().fill(HousePalette.cardIvory).padding(1.5))
                            .padding(.horizontal, max(5, width * 0.06))
                            .padding(.bottom, max(6, width * 0.07))
                        if !mirrorIndexRight { Spacer(minLength: 0) }
                    }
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
        .offset(y: isSelected ? -20 : (isDimmed ? 9 : (isPlayable ? idlePlayableLift : 0)))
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

    // MARK: - Mode A: Sacred Exposed Corner Jumbo-Index Strip

    private var fanSideIndexLayer: some View {
        // Exact Triad typography ratio: 28pt rank on 104pt card (~0.27x), 22pt on 82pt (~0.27x), 19pt on 74pt (~0.26x)
        let rankSize = max(11, width * 0.27 * (size == .crest || size == .mini ? 0.92 : indexScale))
        let pipSize = rankSize * 0.72
        let stripWidth = width * 0.315
        let edgePad = max(3.5, width * 0.055) + (isTrumpParchment ? max(2.5, width * 0.025) : 0)

        return VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                if mirrorIndexRight { Spacer(minLength: 0) }
                cornerStack(rankSize: rankSize, pipSize: pipSize, stripWidth: stripWidth)
                    .padding(.top, max(3.5, width * 0.048))
                    .padding(mirrorIndexRight ? .trailing : .leading, edgePad)
                if !mirrorIndexRight { Spacer(minLength: 0) }
            }
            Spacer(minLength: 0)
            // Quiet diagonal bottom corner mirror on table/preview cards (skipped on cramped mini/crest)
            if size == .table || size == .preview {
                HStack(alignment: .bottom, spacing: 0) {
                    if !mirrorIndexRight { Spacer(minLength: 0) }
                    cornerStack(rankSize: rankSize * 0.72, pipSize: pipSize * 0.72, stripWidth: stripWidth * 0.82, showMicroBadges: false)
                        .rotationEffect(.degrees(180))
                        .padding(.bottom, max(3, width * 0.042))
                        .padding(mirrorIndexRight ? .leading : .trailing, max(3, width * 0.048))
                    if mirrorIndexRight { Spacer(minLength: 0) }
                }
            }
        }
    }

    @ViewBuilder
    private func cornerStack(
        rankSize: CGFloat,
        pipSize: CGFloat,
        stripWidth: CGFloat,
        showMicroBadges: Bool = true
    ) -> some View {
        VStack(spacing: max(0.5, rankSize * 0.03)) {
            switch card {
            case .highJoker:
                Text("HI")
                    .font(.system(size: rankSize * 0.78, weight: .black, design: .rounded))
                    .tracking(-0.6)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Image(systemName: "star.fill")
                    .font(.system(size: pipSize * 0.92, weight: .bold))
            case .lowJoker:
                Text("LO")
                    .font(.system(size: rankSize * 0.78, weight: .black, design: .rounded))
                    .tracking(-0.6)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Image(systemName: "star")
                    .font(.system(size: pipSize * 0.92, weight: .bold))
            case let .standard(suit, _):
                let isTen = card.rankLabel == "10"
                Text(card.rankLabel)
                    .font(.system(size: rankSize, weight: .heavy, design: .rounded))
                    .tracking(isTen ? -2.2 : -0.3)
                    .scaleEffect(x: isTen ? 0.80 : 0.94, y: 1.0, anchor: .center)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(maxWidth: stripWidth)
                Image(systemName: suit.sfSymbolName)
                    .font(.system(size: pipSize, weight: .bold))
            }

            // Pitch Off-Jack / Off-Three effective trump micro-pip + 3pt badge INSIDE the exposed strip!
            if showMicroBadges {
                switch pitchRole {
                case .offJack(let effTrump):
                    Image(systemName: effTrump.sfSymbolName)
                        .font(.system(size: max(8.5, pipSize * 0.56), weight: .black))
                        .foregroundStyle(HousePalette.suitColor(for: effTrump, highContrast: prefs.highContrast))
                        .padding(2)
                        .background(
                            Circle()
                                .fill(HousePalette.cardIvory)
                                .overlay(Circle().strokeBorder(HousePalette.suitColor(for: effTrump, highContrast: prefs.highContrast).opacity(0.65), lineWidth: 0.8))
                        )
                        .padding(.top, 1)

                case .offThree(let effTrump):
                    VStack(spacing: 1.5) {
                        Image(systemName: effTrump.sfSymbolName)
                            .font(.system(size: max(8, pipSize * 0.54), weight: .black))
                            .foregroundStyle(HousePalette.suitColor(for: effTrump, highContrast: prefs.highContrast))
                        Text("3PT")
                            .font(.system(size: max(6.8, min(9.5, stripWidth * 0.34)), weight: .black, design: .rounded))
                            .lineLimit(1)
                            .fixedSize()
                            .foregroundStyle(HousePalette.cardIvory)
                            .padding(.horizontal, 3)
                            .padding(.vertical, 1)
                            .background(trumpAccentColor, in: Capsule())
                    }
                    .padding(.top, 1.5)

                case .onThree:
                    Text("3PT")
                        .font(.system(size: max(6.8, min(9.5, stripWidth * 0.34)), weight: .black, design: .rounded))
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(HousePalette.cardIvory)
                        .padding(.horizontal, 3)
                        .padding(.vertical, 1)
                        .background(trumpAccentColor, in: Capsule())
                        .padding(.top, 2)

                default:
                    EmptyView()
                }
            }
        }
        .foregroundStyle(suitInk)
        .frame(width: stripWidth)
    }

    // MARK: - Mode B: Horizontal Top Strip for Vertical Cascades (Bridge Dummy & Nerts)

    private var cascadeTopStripLayer: some View {
        let stripRank = max(12.5, width * 0.245)
        let stripPip = stripRank * 0.80
        let isTen = card.rankLabel == "10"

        return VStack(spacing: 0) {
            HStack(spacing: 2) {
                Text(card.rankLabel)
                    .font(.system(size: stripRank, weight: .heavy, design: .rounded))
                    .tracking(isTen ? -1.8 : -0.2)
                    .scaleEffect(x: isTen ? 0.84 : 0.95, y: 1.0, anchor: .leading)
                    .lineLimit(1)
                Spacer(minLength: 2)
                switch card {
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

    // MARK: - Uncluttered Center Card Body (Single Bold Emblem, Heritage Ace, Heraldic Courts)

    @ViewBuilder
    private var centerArtwork: some View {
        switch card {
        case .highJoker:
            jokerMedallion(isHigh: true)
        case .lowJoker:
            jokerMedallion(isHigh: false)
        case let .standard(suit, rank):
            if rank == 14 {
                heritageAce(suit: suit)
            } else if rank >= 11 {
                heraldicCourt(suit: suit, rank: rank)
            } else {
                // Clean, uncluttered Bicycle/Kem single bold center emblem — ZERO 10-pip confetti!
                Image(systemName: suit.sfSymbolName)
                    .font(.system(size: width * 0.42, weight: .semibold))
                    .foregroundStyle(suitInk.opacity(displayMode == .cascadeTopStrip ? 0.85 : 0.88))
            }
        }
    }

    private func heritageAce(suit: PlayingSuit) -> some View {
        ZStack {
            Circle()
                .strokeBorder(suitInk.opacity(0.18), lineWidth: 1)
                .frame(width: width * 0.52, height: width * 0.52)
            Image(systemName: suit.sfSymbolName)
                .font(.system(size: width * 0.44, weight: .bold))
                .foregroundStyle(suitInk)
        }
    }

    private func heraldicCourt(suit: PlayingSuit, rank: Int) -> some View {
        let courtGlyph: String = {
            switch rank {
            case 13: return "crown.fill"
            case 12: return "sparkles"
            default: return "shield.lefthalf.filled"
            }
        }()
        return ZStack {
            RoundedRectangle(cornerRadius: max(3, width * 0.05), style: .continuous)
                .fill(suitInk.opacity(0.07))
                .overlay(
                    RoundedRectangle(cornerRadius: max(3, width * 0.05), style: .continuous)
                        .strokeBorder(suitInk.opacity(0.24), lineWidth: 0.9)
                )
            VStack(spacing: max(2, width * 0.03)) {
                Image(systemName: courtGlyph)
                    .font(.system(size: width * 0.22, weight: .bold))
                    .foregroundStyle(suitInk.opacity(0.88))
                Image(systemName: suit.sfSymbolName)
                    .font(.system(size: width * 0.24, weight: .semibold))
                    .foregroundStyle(suitInk.opacity(0.75))
            }
        }
        .frame(maxWidth: width * 0.54, maxHeight: height * 0.54)
    }

    private func jokerMedallion(isHigh: Bool) -> some View {
        // In overlapped hand fans, keep a clean un-truncated star emblem (no text sliced mid-letter by adjacent card!)
        if size == .hand && displayMode == .fanSideIndex {
            return AnyView(
                Image(systemName: isHigh ? "star.fill" : "star")
                    .font(.system(size: width * 0.34, weight: .bold))
                    .foregroundStyle(suitInk.opacity(0.84))
            )
        }
        return AnyView(
            ZStack {
                Circle()
                    .fill(suitInk.opacity(0.09))
                    .overlay(Circle().strokeBorder(suitInk.opacity(0.32), lineWidth: 1.1))
                    .frame(width: width * 0.52, height: width * 0.52)
                VStack(spacing: 1.5) {
                    Image(systemName: isHigh ? "star.fill" : "star")
                        .font(.system(size: width * 0.24, weight: .bold))
                    Text(isHigh ? "BIG" : "LIL")
                        .font(.system(size: max(7, width * 0.115), weight: .black, design: .rounded))
                        .tracking(0.6)
                }
                .foregroundStyle(suitInk)
            }
        )
    }
}

// MARK: - Physical Held Hand Fan (`HeldCardFan` — Exact Section 4.1 Geometry)

/// Renders a player's held cards as ONE natural overlapping curved parlor fan (never a wide
/// flat grid and never a 2-row wall on iPhone!).
///
/// Budgets:
/// - iPad / Desktop: `104×146pt` cards (`step`: 5c=48, 6c=46, 7–9c=42, 10–13c=38).
/// - iPhone Portrait (`<500pt`): 5–9c = `82×115pt` (`step`: 42 / 38 / 31); 10–13c Bridge = `74×104pt` (`step`: 23–25).
/// - Natural parting gaps between Trump and Off-Suits (`+16pt` / `+9pt`) and between suits (`+10pt` / `+6pt`).
/// - Selected card lifts `+20pt` and snaps upright to `0°`.
/// - Left-handed players automatically get right-over-left stacking + top-right Jumbo index!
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
    var isCompactTier: Bool = false
    var onCardTap: ((WireCard) -> Void)? = nil

    private var isLeftHanded: Bool { prefs.handedness == .left }

    private struct FanMetrics {
        let cardWidth: CGFloat
        let cardHeight: CGFloat
        let step: CGFloat
        let suitGap: CGFloat
        let trumpGap: CGFloat
        let maxTiltDegrees: Double
        let archDrop: CGFloat
        let positions: [CGFloat] // x-center offset from fan left edge
        let totalWidth: CGFloat
    }

    private func computeMetrics() -> FanMetrics {
        let count = max(1, cards.count)
        let isCompact = profile.isCompact

        let baseWidth: CGFloat
        let baseStep: CGFloat
        let baseSuitGap: CGFloat
        let baseTrumpGap: CGFloat
        let maxTilt: Double

        if isCompact {
            if isCompactTier {
                baseWidth = count > 8 ? 68 : 74
                baseStep = count > 8 ? 24 : 30
                baseSuitGap = 5
                baseTrumpGap = 8
                maxTilt = 4.5
            } else if count >= 10 {
                // 13-card Bridge on iPhone Portrait: ONE single readable fan (~368pt)
                baseWidth = 74
                baseStep = count >= 13 ? 23 : 26
                baseSuitGap = 6
                baseTrumpGap = 9
                maxTilt = 7.5
            } else if count >= 7 {
                // 9-card Pitch on iPhone Portrait: ONE single readable fan with unmistakable suit parting!
                baseWidth = 78
                baseStep = 28
                baseSuitGap = 10
                baseTrumpGap = 15
                maxTilt = 6.5
            } else if count == 6 {
                baseWidth = 82
                baseStep = 36
                baseSuitGap = 10
                baseTrumpGap = 16
                maxTilt = 5.5
            } else {
                baseWidth = 82
                baseStep = 40
                baseSuitGap = 11
                baseTrumpGap = 16
                maxTilt = 5.0
            }
        } else {
            if isCompactTier {
                baseWidth = profile.isLandscape ? 88 : 80
                baseStep = count > 9 ? 34 : 40
                baseSuitGap = 12
                baseTrumpGap = 18
                maxTilt = 4.5
            } else {
                // iPad / Desktop: authoritative 104×146pt Bicycle/Kem cards in a tight parlor fan
                baseWidth = profile.isLandscape ? 104 : 96
                if count >= 10 {
                    baseStep = profile.isLandscape ? 38 : 34
                    maxTilt = 8.5
                } else if count >= 7 {
                    baseStep = profile.isLandscape ? 42 : 38
                    maxTilt = 7.0
                } else if count == 6 {
                    baseStep = profile.isLandscape ? 46 : 42
                    maxTilt = 6.0
                } else {
                    baseStep = profile.isLandscape ? 48 : 44
                    maxTilt = 5.0
                }
                baseSuitGap = profile.isLandscape ? 16 : 12
                baseTrumpGap = profile.isLandscape ? 28 : 20
            }
        }

        // Compute natural total width with parting gaps (+ clean boundary gap between kept vs discard runs in exchange)
        let exchangeBoundaryGap: CGFloat = (isCompactTier && !markedDiscardIDs.isEmpty) ? (isCompact ? 6 : 11) : 0
        var gapSum: CGFloat = 0
        if cards.count > 1 {
            for i in 1..<cards.count {
                let item = cards[i]
                let prev = cards[i - 1]
                switch item.gapBefore {
                case .trumpToOffSuit: gapSum += baseTrumpGap
                case .suitBoundary: gapSum += baseSuitGap
                case .none:
                    if exchangeBoundaryGap > 0 && markedDiscardIDs.contains(prev.card.id) != markedDiscardIDs.contains(item.card.id) {
                        gapSum += exchangeBoundaryGap
                    }
                }
            }
        }

        let naturalTotal = baseWidth + CGFloat(count - 1) * baseStep + gapSum
        let maxBudget = max(220, availableWidth - (isCompact ? 12 : 16))
        let scale = naturalTotal > maxBudget ? (maxBudget / naturalTotal) : 1.0

        let cardW = baseWidth * (scale < 0.86 ? max(0.84, scale * 1.04) : 1.0)
        let cardH = cardW * 1.404
        let suitGap = baseSuitGap * scale
        let trumpGap = baseTrumpGap * scale
        let exchGap = exchangeBoundaryGap * scale

        // Recompute exact step so all N cards stay strictly inside `maxBudget`
        var scaledGapSum: CGFloat = 0
        if cards.count > 1 {
            for i in 1..<cards.count {
                let item = cards[i]
                let prev = cards[i - 1]
                switch item.gapBefore {
                case .trumpToOffSuit: scaledGapSum += trumpGap
                case .suitBoundary: scaledGapSum += suitGap
                case .none:
                    if exchGap > 0 && markedDiscardIDs.contains(prev.card.id) != markedDiscardIDs.contains(item.card.id) {
                        scaledGapSum += exchGap
                    }
                }
            }
        }
        let step: CGFloat
        if count > 1 {
            let maxStep = (maxBudget - cardW - scaledGapSum) / CGFloat(count - 1)
            step = max(18, min(baseStep, maxStep))
        } else {
            step = 0
        }

        var xs: [CGFloat] = []
        xs.reserveCapacity(count)
        var cursor = cardW / 2
        for (i, item) in cards.enumerated() {
            if i > 0 {
                cursor += step
                let prev = cards[i - 1]
                switch item.gapBefore {
                case .trumpToOffSuit: cursor += trumpGap
                case .suitBoundary: cursor += suitGap
                case .none:
                    if exchGap > 0 && markedDiscardIDs.contains(prev.card.id) != markedDiscardIDs.contains(item.card.id) {
                        cursor += exchGap
                    }
                }
            }
            xs.append(cursor)
        }
        let totalW = (xs.last ?? (cardW / 2)) + cardW / 2
        let archDrop: CGFloat = count <= 3 ? 3 : (isCompact ? 8 : 12)

        return FanMetrics(
            cardWidth: cardW,
            cardHeight: cardH,
            step: step,
            suitGap: suitGap,
            trumpGap: trumpGap,
            maxTiltDegrees: maxTilt,
            archDrop: archDrop,
            positions: xs,
            totalWidth: totalW
        )
    }

    var body: some View {
        let m = computeMetrics()
        let count = cards.count
        let orderedForDisplay = isLeftHanded ? Array(cards.reversed()) : cards
        let fanHeight = m.cardHeight + (isCompactTier ? 22 : 34)

        ZStack(alignment: .bottomLeading) {
            ForEach(Array(orderedForDisplay.enumerated()), id: \.element.id) { idx, item in
                let t: Double = count > 1 ? (Double(idx) / Double(count - 1)) * 2.0 - 1.0 : 0.0
                let isSelected = selectedIDs.contains(item.card.id)
                let isDiscard = markedDiscardIDs.contains(item.card.id)
                let isPlayable = playableIDs.contains(item.card.id)
                let isDimmed = dimNonPlayable && !isPlayable
                let angle = isSelected ? 0.0 : (t * m.maxTiltDegrees)
                let archY = isSelected ? 0.0 : CGFloat(t * t) * m.archDrop
                let discardDrop: CGFloat = (isCompactTier && isDiscard) ? (profile.isCompact ? 6 : 9) : 0
                let xCenter = m.positions[min(idx, m.positions.count - 1)]
                // Left-handed stacking places earlier (right-side) cards above left neighbors so top-right index stays exposed!
                let baseZ = isLeftHanded ? Double(count - idx) : Double(idx)

                PlayingCardView(
                    card: item.card.toPitchCard(),
                    prefs: prefs,
                    size: .hand,
                    displayMode: .fanSideIndex,
                    pitchRole: item.pitchRole,
                    trumpSuitForAccent: trumpSuitForAccent,
                    isMandatoryKeeper: mandatoryKeeperIDs.contains(item.card.id),
                    isMarkedForDiscard: isDiscard,
                    isPlayable: isPlayable || onCardTap != nil,
                    isDimmed: isDimmed,
                    isSelected: isSelected,
                    explicitWidth: m.cardWidth,
                    mirrorIndexRight: isLeftHanded,
                    directionalShadowX: isLeftHanded ? 4.5 : -4.5,
                    action: onCardTap.map { handler in
                        {
                            HouseHaptics.light()
                            handler(item.card)
                        }
                    }
                )
                .rotationEffect(.degrees(angle), anchor: .bottom)
                .position(x: xCenter, y: fanHeight - m.cardHeight / 2 - 12 + archY + discardDrop)
                .zIndex(isSelected ? Double(count + 20) : baseZ)
            }
        }
        .frame(width: m.totalWidth, height: fanHeight)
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

typealias PlayingCardBackView = CardBackView

struct CardBackView: View {
    let style: DeckBackStyle
    var width: CGFloat = 58

    private var height: CGFloat { width * 1.404 }
    private var radius: CGFloat { max(4, width * 0.12) }

    var body: some View {
        let base = HousePalette.deckBackColor(for: style)
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(HousePalette.cardIvory)

            RoundedRectangle(cornerRadius: max(2.5, radius - 2.2), style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [base, base.opacity(0.76)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .padding(max(2.2, width * 0.055))

            RoundedRectangle(cornerRadius: max(2, radius - 3.6), style: .continuous)
                .strokeBorder(HousePalette.cardIvory.opacity(0.55), lineWidth: 0.85)
                .padding(max(4, width * 0.10))

            Canvas { ctx, size in
                let inset = max(5, size.width * 0.13)
                let rect = CGRect(
                    x: inset,
                    y: inset,
                    width: max(4, size.width - inset * 2),
                    height: max(4, size.height - inset * 2)
                )
                let step = max(6, size.width * 0.16)
                var lattice = Path()
                var x = rect.minX - rect.height
                while x < rect.maxX + rect.height {
                    lattice.move(to: CGPoint(x: x, y: rect.minY))
                    lattice.addLine(to: CGPoint(x: x + rect.height, y: rect.maxY))
                    lattice.move(to: CGPoint(x: x + rect.height, y: rect.minY))
                    lattice.addLine(to: CGPoint(x: x, y: rect.maxY))
                    x += step
                }
                ctx.clip(to: Path(roundedRect: rect, cornerRadius: max(2, radius - 4)))
                ctx.stroke(lattice, with: .color(HousePalette.cardIvory.opacity(0.24)), lineWidth: 0.65)
            }

            ZStack {
                Circle()
                    .fill(base)
                    .frame(width: width * 0.34, height: width * 0.34)
                Circle()
                    .strokeBorder(HousePalette.cardIvory.opacity(0.72), lineWidth: 0.9)
                    .frame(width: width * 0.34, height: width * 0.34)
                Image(systemName: "suit.spade.fill")
                    .font(.system(size: width * 0.14, weight: .bold))
                    .foregroundStyle(HousePalette.cardIvory.opacity(0.88))
            }
        }
        .frame(width: width, height: height)
        .compositingGroup()
        .shadow(color: .black.opacity(0.38), radius: 3, y: 2)
    }
}
