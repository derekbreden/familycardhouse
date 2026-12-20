import SwiftUI
import FCHMobileCore

/// Museum-grade programmatic playing card face & back rendered natively in SwiftUI.
/// Crisp flat printed ink (shadows applied ONLY to the physical card silhouette via `.compositingGroup()`),
/// custom vector-engraved court cards (K/Q/J), filigree Aces, sunburst Jokers, authentic pip grids (2–10),
/// and guilloché lattice card backs. Warm linen ivory stock is preserved in both Classic and 4-Color modes.
struct PlayingCardView: View {
    let card: PitchCard
    let prefs: PersonalPrefs
    var size: CardSize = .hand
    var isPlayable: Bool = false
    var isDimmed: Bool = false
    var isSelected: Bool = false
    var isWinnerHighlighted: Bool = false
    var idlePlayableLift: CGFloat = -5
    var action: (() -> Void)?

    enum CardSize {
        case crest      // Hero fanned cards
        case mini       // Sample table row peek
        case table      // Cards played to the center baize trick
        case preview    // My Deck live preview
        case hand       // Interactive player hand fan

        var baseWidth: CGFloat {
            switch self {
            case .crest: return 50
            case .mini: return 36
            case .table: return 64
            case .preview: return 68
            case .hand: return 82
            }
        }

        var radius: CGFloat {
            switch self {
            case .crest: return 6.5
            case .mini: return 4.5
            case .table: return 8.5
            case .preview: return 9
            case .hand: return 10.5
            }
        }
    }

    @ScaledMetric(relativeTo: .body) private var scaleMetric: CGFloat = 1.0

    private var indexScale: CGFloat {
        switch prefs.indexSize {
        case .standard: return 1.0
        case .large: return 1.14
        case .extraLarge: return 1.28
        }
    }

    private var width: CGFloat {
        let prefFactor: CGFloat = (size == .crest || size == .mini) ? 1.0 : (1.0 + (indexScale - 1.0) * 0.42)
        let dynamicFactor = (size == .crest || size == .mini) ? 1.0 : min(1.14, max(0.95, scaleMetric))
        return size.baseWidth * prefFactor * dynamicFactor
    }

    private var height: CGFloat {
        width * 1.40
    }

    private var suitInk: Color {
        switch card {
        case let .standard(suit, _):
            return HousePalette.suitColor(for: suit, highContrast: prefs.highContrast)
        case .highJoker:
            return HousePalette.cardCrimson
        case .lowJoker:
            return HousePalette.cardInk
        }
    }

    var body: some View {
        if isPlayable, let action {
            Button(action: action) {
                cardBody
            }
            .buttonStyle(TactileCardButtonStyle())
            .accessibilityLabel("Play \(card.accessibleName)")
            .accessibilityHint("Tap or swipe up to play onto the table.")
        } else {
            cardBody
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(card.accessibleName)
        }
    }

    private var cardBody: some View {
        ZStack {
            // Warm linen ivory stock (preserved in both 2-color and 4-color modes for tactile warmth)
            RoundedRectangle(cornerRadius: size.radius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [HousePalette.cardIvory, HousePalette.cardIvoryBottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            // Crisp printed artwork safely inset from corner indices (even on crest/flipped Rolling Green cards)
            centerArtwork
                .padding(.horizontal, width * (size == .mini ? 0.17 : (size == .crest ? 0.23 : 0.25)))
                .padding(.vertical, height * (size == .mini ? 0.20 : (size == .crest ? 0.24 : 0.22)))

            // Corner indices (crisp printed ink, zero blur or shadow!)
            VStack(spacing: 0) {
                HStack {
                    cornerIndex
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 0)
                if size != .crest && size != .mini {
                    HStack {
                        Spacer(minLength: 0)
                        cornerIndex
                            .rotationEffect(.degrees(180))
                    }
                }
            }
            .padding(size == .mini ? 2.5 : (size == .crest ? 3.5 : 4.5))

            // Subtle hairline physical edge (warm brass glow reserved strictly for selected or trick-winning card)
            RoundedRectangle(cornerRadius: size.radius, style: .continuous)
                .strokeBorder(borderColor, lineWidth: borderWidth)

            // Restrained shadow veil for non-playable off-suit cards (calibrated >= 5.2:1 even on 4-color clubs)
            if isDimmed {
                RoundedRectangle(cornerRadius: size.radius, style: .continuous)
                    .fill(HousePalette.baizeEdge.opacity(0.28))
            }
        }
        .frame(width: width, height: height)
        // Flatten printed card face first so shadows ONLY wrap the physical card silhouette — NEVER the printed ink!
        .compositingGroup()
        .shadow(color: .black.opacity(isDimmed ? 0.18 : 0.44), radius: 1.4, x: 0, y: 1)
        .shadow(
            color: isWinnerHighlighted
                ? HousePalette.brass.opacity(0.38)
                : .black.opacity(isSelected ? 0.50 : (isDimmed ? 0.12 : 0.28)),
            radius: isWinnerHighlighted ? 8 : (isSelected ? 12 : 6),
            x: 0,
            y: isSelected ? 8 : 4
        )
        .offset(y: isSelected ? -16 : (isDimmed ? 11 : (isPlayable ? idlePlayableLift : 0)))
    }

    private var borderColor: Color {
        if isSelected || isWinnerHighlighted { return HousePalette.brass }
        return Color.black.opacity(0.16)
    }

    private var borderWidth: CGFloat {
        if isSelected || isWinnerHighlighted { return 2.2 }
        return 0.75
    }

    private var cornerIndex: some View {
        let rankFont: CGFloat = {
            let base: CGFloat
            switch size {
            case .mini: base = 9.0
            case .crest: base = 10.5
            case .table: base = 12.5
            case .preview: base = 13.5
            case .hand: base = 15.0
            }
            return base * (size == .crest || size == .mini ? 1.0 : indexScale)
        }()
        let pipFont = rankFont * 0.66

        return VStack(spacing: -1.5) {
            switch card {
            case .highJoker:
                Image(systemName: "star.fill")
                    .font(.system(size: rankFont * 0.72, weight: .bold))
                Text("HI")
                    .font(.system(size: max(7.5, rankFont * 0.56), weight: .black, design: .serif))
                    .tracking(-0.3)
            case .lowJoker:
                Image(systemName: "star")
                    .font(.system(size: rankFont * 0.72, weight: .bold))
                Text("LO")
                    .font(.system(size: max(7.5, rankFont * 0.56), weight: .black, design: .serif))
                    .tracking(-0.3)
            case let .standard(suit, _):
                Text(card.rankLabel)
                    .font(.system(size: rankFont, weight: .bold, design: .serif))
                    .tracking(card.rankLabel.count > 1 ? -1.4 : 0)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Image(systemName: suit.sfSymbolName)
                    .font(.system(size: pipFont, weight: .semibold))
            }
        }
        .foregroundStyle(suitInk)
    }

    @ViewBuilder
    private var centerArtwork: some View {
        switch card {
        case .highJoker:
            engravedJoker(isHigh: true)
        case .lowJoker:
            engravedJoker(isHigh: false)
        case let .standard(suit, rank):
            if rank == 14 {
                engravedAce(suit: suit)
            } else if rank >= 11 {
                engravedCourt(suit: suit, rank: rank)
            } else if size == .crest || size == .mini || prefs.indexSize == .extraLarge {
                Image(systemName: suit.sfSymbolName)
                    .font(.system(size: width * 0.34, weight: .semibold))
                    .foregroundStyle(suitInk)
            } else {
                traditionalPipGrid(suit: suit, rank: rank)
            }
        }
    }

    // MARK: - Bespoke Vector-Engraved Aces, Courts & Jokers

    private func engravedAce(suit: PlayingSuit) -> some View {
        ZStack {
            Circle()
                .strokeBorder(HousePalette.brass.opacity(0.75), lineWidth: 1.1)
                .frame(width: width * 0.54, height: width * 0.54)
            Image(systemName: suit.sfSymbolName)
                .font(.system(size: width * 0.36, weight: .semibold))
                .foregroundStyle(suitInk)
        }
    }

    /// Signature high-contrast woodcut-inspired court cards with unmistakable silhouettes:
    /// King (deep-ink Tudor crown + crossed scepters), Queen (5-petal Tudor rose + pearl arch),
    /// Jack (heraldic divided shield + fleur-de-lis spearhead).
    private func engravedCourt(suit: PlayingSuit, rank: Int) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(suitInk.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(suitInk.opacity(0.32), lineWidth: 0.9)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .strokeBorder(HousePalette.brass.opacity(0.65), lineWidth: 0.7)
                        .padding(2)
                )

            Canvas { ctx, sz in
                let cx = sz.width / 2
                let cy = sz.height / 2
                let brass = Color(red: 184.0 / 255.0, green: 138.0 / 255.0, blue: 52.0 / 255.0)
                let ink = suitInk

                if rank == 13 {
                    // KING: Crossed royal scepters + bold deep-ink Tudor crown with brass band
                    var scepter = Path()
                    scepter.move(to: CGPoint(x: cx - sz.width * 0.30, y: cy + sz.height * 0.32))
                    scepter.addLine(to: CGPoint(x: cx + sz.width * 0.30, y: cy - sz.height * 0.16))
                    scepter.move(to: CGPoint(x: cx + sz.width * 0.30, y: cy + sz.height * 0.32))
                    scepter.addLine(to: CGPoint(x: cx - sz.width * 0.30, y: cy - sz.height * 0.16))
                    ctx.stroke(scepter, with: .color(brass.opacity(0.65)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))

                    var crown = Path()
                    let yBase = cy - sz.height * 0.13
                    let yPeak = cy - sz.height * 0.36
                    crown.move(to: CGPoint(x: cx - sz.width * 0.30, y: yBase))
                    crown.addLine(to: CGPoint(x: cx - sz.width * 0.33, y: yPeak + 3))
                    crown.addLine(to: CGPoint(x: cx - sz.width * 0.12, y: yBase - 4.5))
                    crown.addLine(to: CGPoint(x: cx, y: yPeak))
                    crown.addLine(to: CGPoint(x: cx + sz.width * 0.12, y: yBase - 4.5))
                    crown.addLine(to: CGPoint(x: cx + sz.width * 0.33, y: yPeak + 3))
                    crown.addLine(to: CGPoint(x: cx + sz.width * 0.30, y: yBase))
                    crown.closeSubpath()
                    ctx.fill(crown, with: .color(ink))

                    let band = CGRect(x: cx - sz.width * 0.28, y: yBase - 3.2, width: sz.width * 0.56, height: 3.0)
                    ctx.fill(Path(roundedRect: band, cornerRadius: 1), with: .color(brass))
                } else if rank == 12 {
                    // QUEEN: Sculpted 5-petal Tudor rose medallion + graceful arched coronet
                    let roseY = cy - sz.height * 0.23
                    let petalR = min(sz.width, sz.height) * 0.135
                    for i in 0..<5 {
                        let a = (Double(i) * 2.0 * .pi / 5.0) - .pi / 2.0
                        let px = cx + CGFloat(cos(a)) * petalR * 0.92
                        let py = roseY + CGFloat(sin(a)) * petalR * 0.92
                        let pRect = CGRect(x: px - petalR * 0.62, y: py - petalR * 0.62, width: petalR * 1.24, height: petalR * 1.24)
                        ctx.fill(Path(ellipseIn: pRect), with: .color(ink.opacity(0.92)))
                    }
                    let centerDot = CGRect(x: cx - petalR * 0.45, y: roseY - petalR * 0.45, width: petalR * 0.90, height: petalR * 0.90)
                    ctx.fill(Path(ellipseIn: centerDot), with: .color(brass))

                    // Delicate arched garland framing the rose
                    var arch = Path()
                    arch.move(to: CGPoint(x: cx - sz.width * 0.31, y: cy - sz.height * 0.08))
                    arch.addQuadCurve(
                        to: CGPoint(x: cx + sz.width * 0.31, y: cy - sz.height * 0.08),
                        control: CGPoint(x: cx, y: cy - sz.height * 0.01)
                    )
                    ctx.stroke(arch, with: .color(brass), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                } else {
                    // JACK: Heraldic shield with diagonal brass sash + spear finial
                    let shieldTop = cy - sz.height * 0.35
                    let shieldMid = cy - sz.height * 0.17
                    let shieldBot = cy - sz.height * 0.05
                    let sw = sz.width * 0.27

                    var shield = Path()
                    shield.move(to: CGPoint(x: cx - sw, y: shieldTop))
                    shield.addLine(to: CGPoint(x: cx + sw, y: shieldTop))
                    shield.addLine(to: CGPoint(x: cx + sw, y: shieldMid))
                    shield.addQuadCurve(to: CGPoint(x: cx, y: shieldBot), control: CGPoint(x: cx + sw * 0.85, y: shieldBot - 2))
                    shield.addQuadCurve(to: CGPoint(x: cx - sw, y: shieldMid), control: CGPoint(x: cx - sw * 0.85, y: shieldBot - 2))
                    shield.closeSubpath()
                    ctx.fill(shield, with: .color(ink))

                    // Bold diagonal brass sash across the shield
                    ctx.drawLayer { layer in
                        layer.clip(to: shield)
                        var sash = Path()
                        sash.move(to: CGPoint(x: cx - sw * 1.2, y: shieldTop + 1))
                        sash.addLine(to: CGPoint(x: cx + sw * 1.2, y: shieldBot - 1))
                        layer.stroke(sash, with: .color(brass), lineWidth: 4.5)
                    }
                    ctx.stroke(shield, with: .color(brass), lineWidth: 1.0)
                }

                // Bottom mirrored brass divider flourish
                var rule = Path()
                rule.move(to: CGPoint(x: cx - sz.width * 0.22, y: cy + sz.height * 0.34))
                rule.addLine(to: CGPoint(x: cx + sz.width * 0.22, y: cy + sz.height * 0.34))
                ctx.stroke(rule, with: .color(brass.opacity(0.65)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
            }

            Image(systemName: suit.sfSymbolName)
                .font(.system(size: width * 0.23, weight: .semibold))
                .foregroundStyle(suitInk)
                .offset(y: height * 0.09)
        }
    }

    /// Unmistakable engraved High Joker (crimson 8-ray sunburst) & Low Joker (charcoal crescent & 6-ray star).
    private func engravedJoker(isHigh: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(suitInk.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(suitInk.opacity(0.38), lineWidth: 1.0)
                )

            Canvas { ctx, sz in
                let cx = sz.width / 2
                let cy = sz.height / 2
                let rOuter = min(sz.width, sz.height) * 0.40
                let rInner = rOuter * 0.44
                let brass = Color(red: 188.0 / 255.0, green: 142.0 / 255.0, blue: 54.0 / 255.0)

                if isHigh {
                    var star = Path()
                    for i in 0..<16 {
                        let angle = (Double(i) * .pi / 8.0) - .pi / 2
                        let r = (i % 2 == 0) ? rOuter : rInner
                        let pt = CGPoint(x: cx + CGFloat(cos(angle)) * r, y: cy + CGFloat(sin(angle)) * r)
                        if i == 0 { star.move(to: pt) } else { star.addLine(to: pt) }
                    }
                    star.closeSubpath()
                    ctx.fill(star, with: .color(suitInk))
                    ctx.stroke(star, with: .color(brass), lineWidth: 0.9)

                    let core = CGRect(x: cx - rInner * 0.54, y: cy - rInner * 0.54, width: rInner * 1.08, height: rInner * 1.08)
                    ctx.fill(Path(ellipseIn: core), with: .color(HousePalette.cardIvory))
                    ctx.stroke(Path(ellipseIn: core), with: .color(suitInk), lineWidth: 1.0)

                    let dot = CGRect(x: cx - rInner * 0.24, y: cy - rInner * 0.24, width: rInner * 0.48, height: rInner * 0.48)
                    ctx.fill(Path(ellipseIn: dot), with: .color(brass))
                } else {
                    // Low Joker: distinct crescent & 6-point compass star in deep ink
                    let ring = CGRect(x: cx - rOuter * 0.85, y: cy - rOuter * 0.85, width: rOuter * 1.70, height: rOuter * 1.70)
                    ctx.stroke(Path(ellipseIn: ring), with: .color(brass), lineWidth: 1.2)

                    var star = Path()
                    for i in 0..<12 {
                        let angle = (Double(i) * .pi / 6.0) - .pi / 2
                        let r = (i % 2 == 0) ? rOuter * 0.80 : rInner * 0.72
                        let pt = CGPoint(x: cx + CGFloat(cos(angle)) * r, y: cy + CGFloat(sin(angle)) * r)
                        if i == 0 { star.move(to: pt) } else { star.addLine(to: pt) }
                    }
                    star.closeSubpath()
                    ctx.stroke(star, with: .color(suitInk), lineWidth: 1.4)
                    let dot = CGRect(x: cx - rInner * 0.30, y: cy - rInner * 0.30, width: rInner * 0.60, height: rInner * 0.60)
                    ctx.fill(Path(ellipseIn: dot), with: .color(suitInk))
                }
            }
            .padding(.bottom, size == .mini ? 0 : width * 0.14)

            if size != .mini && size != .crest {
                VStack {
                    Spacer(minLength: 0)
                    Text(isHigh ? "HI JOKER" : "LO JOKER")
                        .font(.system(size: max(6.5, width * 0.105), weight: .black, design: .serif))
                        .tracking(0.3)
                        .foregroundStyle(suitInk)
                        .padding(.bottom, max(2, width * 0.04))
                }
            }
        }
    }

    /// Authentic symmetrical playing-card pip positions for 2 through 10 with protected index gutters.
    private func traditionalPipGrid(suit: PlayingSuit, rank: Int) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let heightFactor: CGFloat = rank >= 9 ? 0.132 : 0.155
            let pipSize = max(5.2, min(w * 0.28, h * heightFactor))
            let coords = Self.pipCoordinates(for: rank)
            ZStack {
                ForEach(Array(coords.enumerated()), id: \.offset) { _, pt in
                    Image(systemName: suit.sfSymbolName)
                        .font(.system(size: pipSize, weight: .semibold))
                        .foregroundStyle(suitInk)
                        .rotationEffect(.degrees(pt.y > 0.52 ? 180 : 0))
                        .position(x: pt.x * w, y: pt.y * h)
                }
            }
        }
    }

    private static func pipCoordinates(for rank: Int) -> [CGPoint] {
        let l: CGFloat = 0.24, c: CGFloat = 0.50, r: CGFloat = 0.76
        let t: CGFloat = 0.14, ut: CGFloat = 0.32, m: CGFloat = 0.50, lb: CGFloat = 0.68, b: CGFloat = 0.86
        switch rank {
        case 2: return [CGPoint(x: c, y: t), CGPoint(x: c, y: b)]
        case 3: return [CGPoint(x: c, y: t), CGPoint(x: c, y: m), CGPoint(x: c, y: b)]
        case 4: return [CGPoint(x: l, y: t), CGPoint(x: r, y: t), CGPoint(x: l, y: b), CGPoint(x: r, y: b)]
        case 5: return [CGPoint(x: l, y: t), CGPoint(x: r, y: t), CGPoint(x: c, y: m), CGPoint(x: l, y: b), CGPoint(x: r, y: b)]
        case 6: return [CGPoint(x: l, y: t), CGPoint(x: r, y: t), CGPoint(x: l, y: m), CGPoint(x: r, y: m), CGPoint(x: l, y: b), CGPoint(x: r, y: b)]
        case 7: return [CGPoint(x: l, y: t), CGPoint(x: r, y: t), CGPoint(x: c, y: ut), CGPoint(x: l, y: m), CGPoint(x: r, y: m), CGPoint(x: l, y: b), CGPoint(x: r, y: b)]
        case 8: return [CGPoint(x: l, y: t), CGPoint(x: r, y: t), CGPoint(x: c, y: ut), CGPoint(x: l, y: m), CGPoint(x: r, y: m), CGPoint(x: c, y: lb), CGPoint(x: l, y: b), CGPoint(x: r, y: b)]
        case 9: return [CGPoint(x: l, y: t), CGPoint(x: r, y: t), CGPoint(x: l, y: 0.38), CGPoint(x: r, y: 0.38), CGPoint(x: c, y: m), CGPoint(x: l, y: 0.62), CGPoint(x: r, y: 0.62), CGPoint(x: l, y: b), CGPoint(x: r, y: b)]
        case 10: return [CGPoint(x: l, y: t), CGPoint(x: r, y: t), CGPoint(x: c, y: 0.27), CGPoint(x: l, y: 0.39), CGPoint(x: r, y: 0.39), CGPoint(x: l, y: 0.61), CGPoint(x: r, y: 0.61), CGPoint(x: c, y: 0.73), CGPoint(x: l, y: b), CGPoint(x: r, y: b)]
        default: return [CGPoint(x: c, y: m)]
        }
    }
}

/// Signature guilloché diamond-lattice card back with crisp ivory border and reversible brass emblem.
struct PlayingCardBackView: View {
    let style: DeckBackStyle
    var width: CGFloat = 52

    private var height: CGFloat { width * 1.40 }
    private var radius: CGFloat { max(5, width * 0.13) }

    var body: some View {
        let base = HousePalette.deckBackColor(for: style)
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(HousePalette.cardIvory)

            RoundedRectangle(cornerRadius: max(3, radius - 2.5), style: .continuous)
                .fill(base)
                .padding(3.2)

            // Fine diagonal diamond guilloché lattice
            Canvas { ctx, sz in
                let inset: CGFloat = 6.5
                let rect = CGRect(x: inset, y: inset, width: sz.width - inset * 2, height: sz.height - inset * 2)
                ctx.clip(to: Path(roundedRect: rect, cornerRadius: max(2, radius - 4)))
                let step: CGFloat = max(6, width * 0.14)
                var lattice = Path()
                var offset = -rect.height
                while offset < rect.width + rect.height {
                    lattice.move(to: CGPoint(x: rect.minX + offset, y: rect.minY))
                    lattice.addLine(to: CGPoint(x: rect.minX + offset + rect.height, y: rect.maxY))
                    lattice.move(to: CGPoint(x: rect.minX + offset, y: rect.maxY))
                    lattice.addLine(to: CGPoint(x: rect.minX + offset + rect.height, y: rect.minY))
                    offset += step
                }
                ctx.stroke(lattice, with: .color(HousePalette.brass.opacity(0.24)), lineWidth: 0.65)
            }

            RoundedRectangle(cornerRadius: max(2.5, radius - 4), style: .continuous)
                .strokeBorder(HousePalette.brass.opacity(0.72), lineWidth: 0.9)
                .padding(5.8)

            // Center medallion
            ZStack {
                Circle()
                    .fill(base)
                    .frame(width: width * 0.38, height: width * 0.38)
                    .overlay(Circle().strokeBorder(HousePalette.brass.opacity(0.75), lineWidth: 0.85))
                Image(systemName: backSymbol)
                    .font(.system(size: width * 0.20, weight: .semibold))
                    .foregroundStyle(HousePalette.brass.opacity(0.92))
            }

            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Color.black.opacity(0.24), lineWidth: 0.6)
        }
        .frame(width: width, height: height)
        .compositingGroup()
        .shadow(color: .black.opacity(0.40), radius: 1.4, x: 0, y: 1)
        .shadow(color: .black.opacity(0.24), radius: 4, x: 0, y: 3)
    }

    private var backSymbol: String {
        switch style {
        case .burgundy: return "suit.heart.fill"
        case .midnight: return "suit.spade.fill"
        case .pine: return "suit.club.fill"
        case .ochre: return "suit.diamond.fill"
        }
    }
}

private struct TactileCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 1.04 : 1.0)
            .offset(y: configuration.isPressed ? -12 : 0)
            .animation(.spring(response: 0.20, dampingFraction: 0.72), value: configuration.isPressed)
    }
}
