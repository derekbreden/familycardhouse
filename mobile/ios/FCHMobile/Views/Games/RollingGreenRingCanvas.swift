import SwiftUI
import FCHMobileCore

// MARK: - Brand Rolling Green Tokens & Tactile Button Styles

enum RollingGreenPalette {
    /// Brand's warm butter-gold (`#FFD17E`) for the traveling turn triangle, Knock/Lay-down CTAs,
    /// Knocked / round-point status, and selected card halo.
    static let gold = Color(red: 1.0, green: 209.0 / 255.0, blue: 126.0 / 255.0)
    static let goldPressed = Color(red: 1.0, green: 227.0 / 255.0, blue: 163.0 / 255.0)
    static let goldEdge = Color(red: 194.0 / 255.0, green: 138.0 / 255.0, blue: 67.0 / 255.0)
    static let goldInk = Color(red: 18.0 / 255.0, green: 47.0 / 255.0, blue: 41.0 / 255.0)
    static let goldSuitRed = Color(red: 156.0 / 255.0, green: 36.0 / 255.0, blue: 30.0 / 255.0)
    static let goldSuitDiamondHC = Color(red: 20.0 / 255.0, green: 72.0 / 255.0, blue: 143.0 / 255.0)
    static let goldSuitClubHC = Color(red: 14.0 / 255.0, green: 90.0 / 255.0, blue: 50.0 / 255.0)
    static let goldRipple = Color(red: 1.0, green: 229.0 / 255.0, blue: 167.0 / 255.0)

    static func goldSuitColor(_ suit: PlayingSuit, highContrast: Bool) -> Color {
        if highContrast {
            switch suit {
            case .hearts: return goldSuitRed
            case .diamonds: return goldSuitDiamondHC
            case .clubs: return goldSuitClubHC
            case .spades: return goldInk
            }
        }
        return suit.isRedStandard ? goldSuitRed : goldInk
    }
    static let darkSelectionRim = Color(red: 38.0 / 255.0, green: 62.0 / 255.0, blue: 65.0 / 255.0)
    static let cream = Color(red: 1.0, green: 246.0 / 255.0, blue: 220.0 / 255.0)
    static let captionCream = Color(red: 241.0 / 255.0, green: 245.0 / 255.0, blue: 222.0 / 255.0)
    static let subtleSage = Color(red: 210.0 / 255.0, green: 232.0 / 255.0, blue: 218.0 / 255.0)
    static let secondaryStroke = Color(red: 172.0 / 255.0, green: 204.0 / 255.0, blue: 173.0 / 255.0).opacity(0.75)
    static let secondaryPressFill = Color(red: 41.0 / 255.0, green: 97.0 / 255.0, blue: 76.0 / 255.0)
    static let emptySlotStroke = Color(red: 161.0 / 255.0, green: 197.0 / 255.0, blue: 173.0 / 255.0).opacity(0.45)
    static let discWell = Color(red: 7.0 / 255.0, green: 35.0 / 255.0, blue: 25.0 / 255.0)
    static let inspectSheetBg = Color(red: 19.0 / 255.0, green: 62.0 / 255.0, blue: 52.0 / 255.0)
}

/// Brand's warm tactile gold primary tabletop button (`Deal 3 each`, `Knock`, `Lay down 5`, `Draw this card`).
struct RollingGreenPrimaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let pressed = configuration.isPressed && isEnabled
        configuration.label
            .font(.system(size: compact ? 15 : 17, weight: .bold))
            .foregroundStyle(isEnabled ? RollingGreenPalette.goldInk : HousePalette.disabledInk)
            .padding(.horizontal, compact ? 16 : 24)
            .frame(minHeight: compact ? 42 : 46)
            .background {
                if isEnabled {
                    shape
                        .fill(RollingGreenPalette.goldEdge)
                        .offset(y: pressed ? 1 : 2.5)
                    shape
                        .fill(pressed ? RollingGreenPalette.goldPressed : RollingGreenPalette.gold)
                } else {
                    shape.fill(HousePalette.disabledSurface.opacity(0.75))
                }
            }
            .overlay(
                shape.strokeBorder(
                    isEnabled ? Color(red: 43.0 / 255.0, green: 56.0 / 255.0, blue: 43.0 / 255.0).opacity(0.55) : HousePalette.hairline,
                    lineWidth: 1.25
                )
            )
            .shadow(color: isEnabled ? Color.black.opacity(0.32) : .clear, radius: pressed ? 2 : 5, y: pressed ? 1 : 3)
            .offset(y: pressed && !reduceMotion ? 1.5 : 0)
            .contentShape(shape)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: pressed)
    }
}

/// Brand's translucent felt-outline secondary tabletop button (`Clear`, `Leave it`, `Shuffle with Grandpa`, `Scores`, `‹`, `›`).
struct RollingGreenSecondaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    var isStep: Bool = false
    var isActive: Bool = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let pressed = configuration.isPressed && isEnabled
        configuration.label
            .font(
                isStep
                    ? .system(size: compact ? 24 : 30, weight: .regular, design: .serif)
                    : .system(size: compact ? 15 : 16.5, weight: .bold)
            )
            .foregroundStyle(isEnabled ? RollingGreenPalette.cream : HousePalette.disabledInk)
            .padding(.horizontal, isStep ? 0 : (compact ? 15 : 22))
            .frame(minWidth: isStep ? (compact ? 44 : 46) : nil, minHeight: compact ? 42 : 46)
            .background {
                shape.fill(
                    pressed
                        ? RollingGreenPalette.secondaryPressFill
                        : (isActive ? RollingGreenPalette.secondaryPressFill.opacity(0.78) : HousePalette.well.opacity(0.24))
                )
            }
            .overlay(
                shape.strokeBorder(
                    isActive ? RollingGreenPalette.gold.opacity(0.85) : RollingGreenPalette.secondaryStroke,
                    lineWidth: 1.4
                )
            )
            .contentShape(shape)
            .scaleEffect(pressed && !reduceMotion ? 0.97 : 1.0)
            .opacity(isEnabled ? 1 : 0.45)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.11), value: pressed)
    }
}

// MARK: - Polar Geometry Helpers

enum RollingGreenRingMath {
    // The outermost back sits at 1.16 radii and can turn a full half-diagonal toward the edge.
    static func verticalRadius(height: CGFloat, cardWidth: CGFloat) -> CGFloat {
        max(1, (height * 0.5 - cardWidth * 0.87 - 1) / 1.16)
    }

    static func normalizeAngle(_ raw: Double) -> Double {
        var a = raw.truncatingRemainder(dividingBy: 2.0 * .pi)
        if a > .pi { a -= 2.0 * .pi }
        if a < -.pi { a += 2.0 * .pi }
        return a
    }

    static func cardPosition(
        item: RollingGreenCircleCardWire,
        center: CGPoint,
        rx: CGFloat,
        ry: CGFloat,
        angleOffset: Double
    ) -> CGPoint {
        let a = item.ringAngle + angleOffset
        let x = center.x + CGFloat(cos(a) * item.ringRadius) * rx
        let y = center.y + CGFloat(sin(a) * item.ringRadius) * ry
        return CGPoint(x: x, y: y)
    }

    static func clockOClock(displayAngle: Double) -> Int {
        let raw = Int(round((displayAngle + .pi / 2.0) * 6.0 / .pi))
        let mod = ((raw % 12) + 12) % 12
        return mod == 0 ? 12 : mod
    }

    /// Reverse z-order hit test against every face-down card's rotated rectangle on the ring.
    static func hitTestCard(
        at point: CGPoint,
        circle: [RollingGreenCircleCardWire],
        center: CGPoint,
        rx: CGFloat,
        ry: CGFloat,
        cardWidth: CGFloat,
        angleOffset: Double
    ) -> RollingGreenCircleCardWire? {
        guard !circle.isEmpty else { return nil }
        let halfW = cardWidth * 0.56
        let halfH = cardWidth * 1.4 * 0.56

        // 1. Exact rotated-rect check from topmost card (highest z_order) downward.
        for item in circle.reversed() {
            let pos = cardPosition(item: item, center: center, rx: rx, ry: ry, angleOffset: angleOffset)
            let dx = point.x - pos.x
            let dy = point.y - pos.y
            let rot = -(item.tilt + angleOffset)
            let c = CGFloat(cos(rot))
            let s = CGFloat(sin(rot))
            let lx = dx * c - dy * s
            let ly = dx * s + dy * c
            if abs(lx) <= halfW && abs(ly) <= halfH {
                return item
            }
        }

        // 2. Forgiving fallback if tap lands on the ring band slightly between two cards.
        let nx = Double((point.x - center.x) / max(1, rx))
        let ny = Double((point.y - center.y) / max(1, ry))
        let r = hypot(nx, ny)
        guard r >= 0.58 && r <= 1.45 else { return nil }

        let maxDist = cardWidth * 0.95
        var best: (card: RollingGreenCircleCardWire, dist: CGFloat)? = nil
        for item in circle.reversed() {
            let pos = cardPosition(item: item, center: center, rx: rx, ry: ry, angleOffset: angleOffset)
            let d = hypot(point.x - pos.x, point.y - pos.y)
            if d <= maxDist, best == nil || d < best!.dist {
                best = (item, d)
            }
        }
        return best?.card
    }

    static func rgCardText(_ card: WireCard) -> String {
        switch card.face {
        case let .standard(suit, rank):
            return "\(rank.label)\(suit.textPresentationSymbol)"
        case .joker:
            return "Joker"
        }
    }
}

// MARK: - Brushed-Brass Wild-Rank Coin (Parlor Medallion Craft)

enum RollingGreenWildCoinLabel {
    static func shortRank(for roundRank: Int) -> String {
        switch roundRank {
        case 11: return "Js"
        case 12: return "Qs"
        case 13: return "Ks"
        default: return "\(roundRank)s"
        }
    }
}

struct RollingGreenWildCoinView: View {
    let roundRank: Int
    let multiplier: Int
    let diameter: CGFloat

    private var rankText: String {
        RollingGreenWildCoinLabel.shortRank(for: roundRank)
    }

    var body: some View {
        let rim = max(3.5, diameter * 0.068)
        let inner = max(24, diameter - rim * 2)
        let compact = diameter < 68

        ZStack {
            Circle()
                .fill(
                    AngularGradient(
                        gradient: Gradient(stops: ParlorMedallionPalette.brassStops),
                        center: .center,
                        angle: .degrees(32)
                    )
                )
                .overlay(
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color.white.opacity(0.36), .clear],
                                center: UnitPoint(x: 0.32, y: 0.18),
                                startRadius: 2,
                                endRadius: diameter * 0.56
                            )
                        )
                )
                .overlay(
                    Circle()
                        .strokeBorder(ParlorMedallionPalette.brassOutline.opacity(0.65), lineWidth: 1)
                )

            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            ParlorMedallionPalette.porcelainTop,
                            ParlorMedallionPalette.porcelainMid,
                            ParlorMedallionPalette.porcelainBot
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: inner, height: inner)
                .overlay(
                    Circle()
                        .strokeBorder(ParlorMedallionPalette.milledGroove.opacity(0.65), lineWidth: 1)
                        .padding(2)
                )
                .overlay {
                    VStack(spacing: compact ? 0 : 1) {
                        Text(rankText)
                            .font(.custom("Georgia-Bold", size: diameter * (compact ? 0.30 : 0.31)))
                            .foregroundStyle(ParlorMedallionPalette.porcelainInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)

                        Text(multiplier > 1 && compact ? "×\(multiplier) WILD" : "WILD")
                            .font(.system(size: max(7.5, diameter * (compact ? 0.125 : 0.12)), weight: .heavy))
                            .tracking(compact ? 0.6 : 1.1)
                            .foregroundStyle(Color(red: 125.0 / 255.0, green: 49.0 / 255.0, blue: 36.0 / 255.0))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)

                        if multiplier > 1 && !compact {
                            Text("×\(multiplier)")
                                .font(.system(size: max(8.5, diameter * 0.115), weight: .bold).monospacedDigit())
                                .foregroundStyle(ParlorMedallionPalette.brassOutline)
                                .padding(.top, 0.5)
                        }
                    }
                    .padding(.horizontal, 4)
                }
        }
        .frame(width: diameter, height: diameter)
        .shadow(color: Color.black.opacity(0.42), radius: max(4, diameter * 0.10), y: max(2, diameter * 0.045))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct RollingGreenMiniWildCoin: View {
    let roundRank: Int
    var size: CGFloat = 22

    var body: some View {
        let rim = max(2, size * 0.10)
        ZStack {
            Circle()
                .fill(
                    AngularGradient(
                        gradient: Gradient(stops: ParlorMedallionPalette.brassStops),
                        center: .center,
                        angle: .degrees(28)
                    )
                )
                .overlay(
                    Circle()
                        .strokeBorder(ParlorMedallionPalette.brassOutline.opacity(0.55), lineWidth: 0.7)
                )

            Circle()
                .fill(
                    LinearGradient(
                        colors: [ParlorMedallionPalette.porcelainTop, ParlorMedallionPalette.porcelainBot],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: size - rim * 2, height: size - rim * 2)

            Text(RollingGreenWildCoinLabel.shortRank(for: roundRank))
                .font(.custom("Georgia-Bold", size: size * 0.44))
                .foregroundStyle(ParlorMedallionPalette.porcelainInk)
                .lineLimit(1)
                .minimumScaleFactor(0.68)
        }
        .frame(width: size, height: size)
        .shadow(color: Color.black.opacity(0.32), radius: 2, y: 1)
        .accessibilityHidden(true)
    }
}

// MARK: - Traveling Gold Turn Triangle & Double Knock Ripple

struct RollingGreenTurnTriangle: View {
    var compact: Bool = false

    var body: some View {
        Canvas { ctx, size in
            var path = Path()
            path.move(to: CGPoint(x: size.width * 0.08, y: size.height * 0.02))
            path.addLine(to: CGPoint(x: size.width, y: size.height * 0.5))
            path.addLine(to: CGPoint(x: size.width * 0.08, y: size.height * 0.98))
            path.closeSubpath()
            ctx.fill(path, with: .color(RollingGreenPalette.gold))
        }
        .frame(width: compact ? 11 : 14, height: compact ? 13 : 16)
        .shadow(color: Color.black.opacity(0.35), radius: 2, y: 1)
        .accessibilityHidden(true)
    }
}

struct RollingGreenKnockRippleView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var wave1 = false
    @State private var wave2 = false

    var body: some View {
        ZStack {
            if !reduceMotion {
                Circle()
                    .stroke(RollingGreenPalette.goldRipple, lineWidth: 2)
                    .frame(width: 62, height: 62)
                    .scaleEffect(wave1 ? 2.0 : 0.3)
                    .opacity(wave1 ? 0 : 0.95)

                Circle()
                    .stroke(RollingGreenPalette.goldRipple, lineWidth: 2)
                    .frame(width: 62, height: 62)
                    .scaleEffect(wave2 ? 2.0 : 0.3)
                    .opacity(wave2 ? 0 : 0.95)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 0.56)) {
                wave1 = true
            }
            withAnimation(.easeOut(duration: 0.56).delay(0.175)) {
                wave2 = true
            }
        }
    }
}

// MARK: - Persistent Open Ring Canvas + Primed Card + Middle Hollow (Discard & Self Melds)

struct RollingGreenRingArena: View {
    let state: RollingGreenSeatState
    let phase: String
    let seatID: String
    let prefs: PersonalPrefs
    let compact: Bool
    let rx: CGFloat
    let ry: CGFloat
    let ringCardWidth: CGFloat
    let mainCardWidth: CGFloat
    let angleOffset: Double
    let isActionLocked: Bool
    let isCounting: Bool
    let primedRingCardID: UInt32?
    let primedDiscard: Bool
    let onPushWash: (_ angle: Double, _ deltaAngle: Double, _ deltaRadius: Double, _ radius: Double) -> Void
    let onPrimeRingCard: (UInt32) -> Void
    let onCommitRingDraw: (UInt32) -> Void
    let onTapDiscard: () -> Void
    let onSwipeCommitDiscard: () -> Void
    let onInspectMyMelds: () -> Void
    let onClearSelection: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lastWashSample: (angle: Double, radius: Double, dragged: Bool, sentAt: Date)? = nil
    @State private var discardDragY: CGFloat = 0
    @State private var primedRingDragY: CGFloat = 0

    private var isWash: Bool { phase == "wash" }
    private var canDrawRing: Bool { phase == "play" && state.legal.drawFromCircle && !isActionLocked }
    private var canDrawDiscard: Bool { phase == "play" && state.legal.drawFromDiscard && !isActionLocked }
    private var myMelds: [RollingGreenMeldWire] { state.melds.filter { $0.ownerSeat == seatID } }

    var body: some View {
        GeometryReader { geo in
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let primedItem = primedRingCardID.flatMap { id in state.circle.first(where: { $0.id == id }) }

            ZStack {
                // 1. Soft recessed oval felt well inside the ring (#disc)
                Ellipse()
                    .fill(RollingGreenPalette.discWell.opacity(0.16))
                    .overlay(
                        Ellipse()
                            .stroke(RollingGreenPalette.discWell.opacity(0.26), lineWidth: 10)
                            .blur(radius: 10)
                            .clipShape(Ellipse())
                    )
                    .shadow(color: RollingGreenPalette.discWell.opacity(0.28), radius: 18)
                    .frame(width: rx * 2.0, height: ry * 2.0)
                    .position(center)
                    .allowsHitTesting(false)

                // 2. Persistent open ring of all face-down multi-deck cards
                Canvas(opaque: false, rendersAsynchronously: false) { ctx, _ in
                    let backs = (0..<8).map { ctx.resolveSymbol(id: "rg_back_\($0)") }

                    for item in state.circle {
                        if item.id == primedRingCardID { continue }
                        guard let sym = backs[Int(item.deckIndex) % 8] else { continue }
                        let pos = RollingGreenRingMath.cardPosition(
                            item: item,
                            center: center,
                            rx: rx,
                            ry: ry,
                            angleOffset: angleOffset
                        )
                        var cardCtx = ctx
                        cardCtx.translateBy(x: pos.x, y: pos.y)
                        cardCtx.rotate(by: .radians(item.tilt + angleOffset))
                        cardCtx.draw(sym, at: .zero)
                    }

                    // Living-table wash ripple when someone pushes cards during wash
                    if isWash, let push = state.lastWashPush {
                        let a = atan2(push.y, push.x) + angleOffset
                        let px = center.x + CGFloat(cos(a)) * rx
                        let py = center.y + CGFloat(sin(a)) * ry
                        let rippleR = min(rx, ry) * 0.24
                        ctx.stroke(
                            Path(ellipseIn: CGRect(x: px - rippleR, y: py - rippleR, width: rippleR * 2, height: rippleR * 2)),
                            with: .color(RollingGreenPalette.goldRipple.opacity(0.28)),
                            style: StrokeStyle(lineWidth: 1.6, dash: [5, 4])
                        )
                    }
                } symbols: {
                    ForEach(0..<8, id: \.self) { i in
                        CardBackView(nerts: CardBackView.nertsDecks[i], width: ringCardWidth)
                            .tag("rg_back_\(i)")
                    }
                }
                .contentShape(Rectangle())
                .gesture(washGesture(center: center), including: isWash && state.legal.pushWash ? .all : .none)
                .simultaneousGesture(
                    SpatialTapGesture()
                        .onEnded { value in
                            guard !isWash else { return }
                            if canDrawRing,
                               let hit = RollingGreenRingMath.hitTestCard(
                                   at: value.location,
                                   circle: state.circle,
                                   center: center,
                                   rx: rx,
                                   ry: ry,
                                   cardWidth: ringCardWidth,
                                   angleOffset: angleOffset
                               )
                            {
                                HouseHaptics.selection()
                                onPrimeRingCard(hit.id)
                            } else {
                                onClearSelection()
                            }
                        }
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    isWash
                        ? "Face-down card ring, \(state.circleCount) cards"
                        : "Open card ring, \(state.circleCount) cards remaining"
                )
                .accessibilityHint(
                    isWash
                        ? "Drag around the ring to push the cards together"
                        : (canDrawRing ? "Tap any card in the ring to preview and draw it" : "")
                )

                // 3. Middle hollow inside the ring: Brushed-brass Wild-Rank Coin + Discard stack + Your melds
                if let coin = wildCoinPlacement(center: center) {
                    RollingGreenWildCoinView(
                        roundRank: state.roundRank,
                        multiplier: state.multiplier,
                        diameter: coin.diameter
                    )
                    .position(coin.point)
                    .zIndex(2)
                }

                if !isWash {
                    middleHollowLayer(center: center)
                }

                // 4. Lifted & primed ring card (1.55x scale + gold halo, raised above the ring!)
                if canDrawRing, let item = primedItem {
                    let pos = RollingGreenRingMath.cardPosition(
                        item: item,
                        center: center,
                        rx: rx,
                        ry: ry,
                        angleOffset: angleOffset
                    )
                    let liftedW = ringCardWidth * 1.55
                    let oclock = RollingGreenRingMath.clockOClock(displayAngle: item.ringAngle + angleOffset)

                    Button {
                        HouseHaptics.medium()
                        onCommitRingDraw(item.id)
                    } label: {
                        CardBackView(nerts: CardBackView.nertsDecks[Int(item.deckIndex) % 8], width: liftedW)
                            .overlay {
                                let shape = RoundedRectangle(cornerRadius: liftedW * 0.08, style: .continuous)
                                shape
                                    .strokeBorder(Color(red: 11.0 / 255.0, green: 36.0 / 255.0, blue: 29.0 / 255.0), lineWidth: 3.4)
                                    .overlay(
                                        shape
                                            .inset(by: -2.2)
                                            .stroke(RollingGreenPalette.gold, lineWidth: 4.0)
                                    )
                            }
                            .shadow(color: Color.black.opacity(0.76), radius: 16, y: 9)
                    }
                    .buttonStyle(DirectTableButtonStyle())
                    .rotationEffect(.radians(item.tilt + angleOffset))
                    .offset(y: primedRingDragY)
                    .position(pos)
                    .zIndex(40)
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 12)
                            .onChanged { v in
                                if v.translation.height < -8 {
                                    primedRingDragY = max(-54, v.translation.height * 0.65)
                                }
                            }
                            .onEnded { v in
                                let shouldDraw = -v.translation.height > max(32, abs(v.translation.width) * 1.1)
                                primedRingDragY = 0
                                if shouldDraw {
                                    HouseHaptics.medium()
                                    onCommitRingDraw(item.id)
                                }
                            }
                    )
                    .accessibilityLabel("Face-down card at \(oclock) o’clock")
                    .accessibilityHint("Tap again or swipe up to draw this card")
                    .transition(.scale(scale: 0.72).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.80), value: primedRingCardID)
            .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.82), value: primedDiscard)
        }
    }

    // MARK: - Wash Drag Physics

    private func washGesture(center: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard isWash, state.legal.pushWash else { return }
                let nx = Double((value.location.x - center.x) / max(1, rx))
                let ny = Double((value.location.y - center.y) / max(1, ry))
                let r = hypot(nx, ny)
                let displayA = atan2(ny, nx)
                let engineA = RollingGreenRingMath.normalizeAngle(displayA - angleOffset)
                let now = Date()

                if let prev = lastWashSample {
                    let rawDA = RollingGreenRingMath.normalizeAngle(engineA - prev.angle)
                    let dr = r - prev.radius
                    let moved = abs(rawDA) > 0.015 || abs(dr) > 0.015
                    if r > 0.26 && (abs(rawDA) >= 0.045 || abs(dr) >= 0.06) && now.timeIntervalSince(prev.sentAt) >= 0.055 {
                        let clampedDA = max(-0.48, min(0.48, rawDA * 1.8))
                        onPushWash(engineA, clampedDA, dr, 0.62)
                        lastWashSample = (engineA, r, true, now)
                    } else if moved && !prev.dragged {
                        lastWashSample = (prev.angle, prev.radius, true, prev.sentAt)
                    }
                } else {
                    lastWashSample = (engineA, r, false, .distantPast)
                }
            }
            .onEnded { value in
                guard isWash, state.legal.pushWash else {
                    lastWashSample = nil
                    return
                }
                if let prev = lastWashSample, !prev.dragged {
                    let nx = Double((value.location.x - center.x) / max(1, rx))
                    let ny = Double((value.location.y - center.y) / max(1, ry))
                    if hypot(nx, ny) > 0.22 {
                        HouseHaptics.soft()
                        let engineA = RollingGreenRingMath.normalizeAngle(atan2(ny, nx) - angleOffset)
                        onPushWash(engineA, 0.44, 0.12, 0.62)
                    }
                }
                lastWashSample = nil
            }
    }

    private func wildCoinPlacement(center: CGPoint) -> (point: CGPoint, diameter: CGFloat)? {
        if isWash {
            let innerMin = min(rx, ry) - ringCardWidth * 0.85
            guard innerMin >= 36 else { return nil }
            let d = min(102, max(62, innerMin * 1.04))
            return (center, d)
        }
        guard !isCounting else { return nil }
        let hasMyMelds = !myMelds.isEmpty
        let discardX = center.x - (hasMyMelds ? rx * 0.36 : 0)
        let cardW = hasMyMelds ? min(mainCardWidth, rx * 0.38) : mainCardWidth
        let cardH = cardW * 1.404
        let topInnerEdge = center.y - ry + ringCardWidth * 0.88
        let middleTopEdge = center.y - cardH * 0.54
        let topGap = middleTopEdge - topInnerEdge - 8
        if topGap >= 50 {
            let d = min(66, max(48, topGap * 0.86))
            return (CGPoint(x: center.x, y: (topInnerEdge + middleTopEdge) * 0.5), d)
        }
        if !hasMyMelds {
            let rightInnerEdge = center.x + rx - ringCardWidth * 0.88
            let discardRightEdge = discardX + cardW * 0.54
            let rightGap = rightInnerEdge - discardRightEdge - 10
            if rightGap >= 52 {
                let d = min(64, max(48, rightGap * 0.82))
                return (CGPoint(x: (discardRightEdge + rightInnerEdge) * 0.5, y: center.y), d)
            }
        }
        return nil
    }

    // MARK: - Middle Hollow (Discard Pile + Your Laid-Down Groups)

    @ViewBuilder
    private func middleHollowLayer(center: CGPoint) -> some View {
        let hasMyMelds = !myMelds.isEmpty
        let discardX = center.x - (hasMyMelds ? rx * 0.36 : 0)
        let cardW = hasMyMelds ? min(mainCardWidth, rx * 0.38) : mainCardWidth
        let cardH = cardW * 1.404
        let buriedCards = Array(state.discardPreview.dropLast())

        // Discard Pile or Dashed Empty Slot
        Group {
            if let top = state.discardTop {
                let discardStack = ZStack {
                    ForEach(Array(buriedCards.enumerated()), id: \.element.id) { idx, under in
                        PlayingCardView(
                            card: under.toPitchCard(),
                            prefs: prefs,
                            size: .table,
                            explicitWidth: cardW,
                            useWarmStock: true
                        )
                        .rotationEffect(.radians(sin(Double(idx + 1) * 1.7) * 0.11))
                        .zIndex(Double(idx))
                    }

                    PlayingCardView(
                        card: top.toPitchCard(),
                        prefs: prefs,
                        size: .table,
                        explicitWidth: cardW,
                        useWarmStock: true
                    )
                    .overlay {
                        if primedDiscard && canDrawDiscard {
                            let r = max(5, cardW * 0.096)
                            let shape = RoundedRectangle(cornerRadius: r, style: .continuous)
                            shape
                                .strokeBorder(RollingGreenPalette.darkSelectionRim, lineWidth: 2.4)
                                .overlay(
                                    shape
                                        .inset(by: -1.6)
                                        .stroke(RollingGreenPalette.gold, lineWidth: 3.2)
                                )
                        }
                    }
                    .rotationEffect(.radians(-0.053))
                    .offset(y: (primedDiscard && canDrawDiscard ? -cardW * 0.09 : 0) + discardDragY)
                    .shadow(
                        color: primedDiscard && canDrawDiscard ? Color.black.opacity(0.55) : .clear,
                        radius: 12,
                        y: 6
                    )
                    .zIndex(10)
                }
                .brightness(isCounting ? -0.18 : 0)
                .opacity(isCounting ? 0.76 : 1)

                if canDrawDiscard {
                    Button {
                        onTapDiscard()
                    } label: {
                        discardStack
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(DirectTableButtonStyle())
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 12)
                            .onChanged { v in
                                if v.translation.height < -8 {
                                    discardDragY = max(-48, v.translation.height * 0.65)
                                }
                            }
                            .onEnded { v in
                                let shouldTake = -v.translation.height > max(30, abs(v.translation.width) * 1.1)
                                discardDragY = 0
                                if shouldTake {
                                    HouseHaptics.medium()
                                    onSwipeCommitDiscard()
                                }
                            }
                    )
                    .accessibilityLabel("Take \(top.accessibleName) from the middle")
                    .accessibilityAddTraits(primedDiscard ? .isSelected : [])
                } else {
                    discardStack
                        .accessibilityLabel("Middle card, \(top.accessibleName)")
                }
            } else {
                RoundedRectangle(cornerRadius: max(5, cardW * 0.08), style: .continuous)
                    .strokeBorder(
                        RollingGreenPalette.emptySlotStroke,
                        style: StrokeStyle(lineWidth: 2, dash: [6, 5])
                    )
                    .frame(width: cardW, height: cardH)
                    .accessibilityLabel("Middle discard space, empty")
            }
        }
        .position(x: discardX, y: center.y)
        .zIndex(15)

        // Your Laid-Down Groups right beside the middle card (matches brand_rg_knock.jpg!)
        if hasMyMelds {
            let groupSpaceW = rx * 0.78
            let groupSpaceH = ry * 1.18
            Button {
                HouseHaptics.light()
                onInspectMyMelds()
            } label: {
                RollingGreenMeldClusterView(
                    melds: myMelds,
                    prefs: prefs,
                    maxWidth: groupSpaceW,
                    maxHeight: groupSpaceH,
                    maxCardWidth: cardW * 0.76,
                    maxRows: 2,
                    isDimmed: isCounting
                )
            }
            .buttonStyle(DirectTableButtonStyle())
            .position(x: center.x + rx * 0.30, y: center.y)
            .zIndex(16)
            .accessibilityLabel("Your laid-down groups. Tap to view.")
        }
    }
}

// MARK: - Compact Overlapping Meld Cluster (Middle Hollow & Peer Seats)

struct RollingGreenMeldClusterView: View {
    let melds: [RollingGreenMeldWire]
    let prefs: PersonalPrefs
    let maxWidth: CGFloat
    let maxHeight: CGFloat
    let maxCardWidth: CGFloat
    var maxRows: Int = 2
    var isDimmed: Bool = false

    private var rows: [[RollingGreenMeldWire]] {
        guard !melds.isEmpty else { return [] }
        let limit = max(1, maxRows)
        var lines = melds.map { [$0] }
        while lines.count > limit {
            let tail = lines.removeLast()
            lines[lines.count - 1].append(contentsOf: tail)
        }
        return lines
    }

    private func rowUnits(_ line: [RollingGreenMeldWire]) -> CGFloat {
        let cardsUnits = line.reduce(CGFloat(0)) { sum, meld in
            sum + 1.0 + CGFloat(max(0, meld.cards.count - 1)) * 0.36
        }
        return cardsUnits + CGFloat(max(0, line.count - 1)) * 0.16
    }

    var body: some View {
        let lines = rows
        let maxUnits = max(1.0, lines.map(rowUnits).max() ?? 1.0)
        let widthBySpace = maxWidth / maxUnits
        let heightBySpace = maxHeight / (1.52 * CGFloat(max(1, lines.count)) - 0.12)
        let cardW = max(20, min(maxCardWidth, widthBySpace, heightBySpace))
        let stepX = cardW * 0.36

        VStack(spacing: max(3, cardW * 0.12)) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(spacing: max(4, cardW * 0.16)) {
                    ForEach(line) { meld in
                        let fanW = cardW + CGFloat(max(0, meld.cards.count - 1)) * stepX
                        ZStack(alignment: .leading) {
                            ForEach(Array(meld.cards.enumerated()), id: \.element.id) { cIdx, card in
                                PlayingCardView(
                                    card: card.toPitchCard(),
                                    prefs: prefs,
                                    size: .mini,
                                    explicitWidth: cardW,
                                    useWarmStock: true,
                                    directionalShadowX: -2.5
                                )
                                .offset(x: CGFloat(cIdx) * stepX)
                                .zIndex(Double(cIdx))
                            }
                        }
                        .frame(width: fanW, height: cardW * 1.404, alignment: .leading)
                    }
                }
            }
        }
        .brightness(isDimmed ? -0.18 : 0)
        .opacity(isDimmed ? 0.76 : 1.0)
        .contentShape(Rectangle())
    }
}
