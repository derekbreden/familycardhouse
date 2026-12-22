import SwiftUI
import FCHMobileCore

// MARK: - Six Tailored Physical Motion Curves (Calm Table 1× + Reduce Motion Parity)

enum ParlorMotion {
    enum Curve: Sendable {
        case connectedGlide
        case cardToss
        case deckPeel
        case packetSweep
        case scoreBuoyancy
        case weightedVerdict

        var controlPoints: (Double, Double, Double, Double) {
            switch self {
            case .connectedGlide:  return (0.38, 0.04, 0.22, 1.0)
            case .cardToss:        return (0.22, 0.06, 0.18, 1.0)
            case .deckPeel:        return (0.28, 0.08, 0.20, 1.0)
            case .packetSweep:     return (0.45, 0.05, 0.30, 1.0)
            case .scoreBuoyancy:   return (0.32, 0.04, 0.28, 1.0)
            case .weightedVerdict: return (0.34, 1.18, 0.42, 1.0)
            }
        }
    }

    static let morphDuration: Double = 0.82
    static let dockDuration: Double = 1.65
    static let convergeDuration: Double = 1.50
    static let returnDuration: Double = 1.45
    static let liftDuration: Double = 0.20
    static let matDuration: Double = 0.62
    static let pileCenterDuration: Double = 0.80

    static func connectedGlide(duration: Double = morphDuration, reduceMotion: Bool = false) -> Animation? {
        reduceMotion ? .none : .timingCurve(0.38, 0.04, 0.22, 1.0, duration: duration)
    }

    static func cardToss(duration: Double = 0.72, reduceMotion: Bool = false) -> Animation? {
        reduceMotion ? .none : .timingCurve(0.22, 0.06, 0.18, 1.0, duration: duration)
    }

    static func deckPeel(duration: Double = 0.72, reduceMotion: Bool = false) -> Animation? {
        reduceMotion ? .none : .timingCurve(0.28, 0.08, 0.20, 1.0, duration: duration)
    }

    static func packetSweep(duration: Double = 0.90, reduceMotion: Bool = false) -> Animation? {
        reduceMotion ? .none : .timingCurve(0.45, 0.05, 0.30, 1.0, duration: duration)
    }

    static func scoreBuoyancy(duration: Double = 1.50, reduceMotion: Bool = false) -> Animation? {
        reduceMotion ? .none : .timingCurve(0.32, 0.04, 0.28, 1.0, duration: duration)
    }

    static func weightedVerdict(duration: Double = 0.65, reduceMotion: Bool = false) -> Animation? {
        reduceMotion ? .none : .timingCurve(0.34, 1.18, 0.42, 1.0, duration: duration)
    }

    /// Evaluates the exact cubic-bezier curve `y(t)` for 60fps `TimelineView` flights.
    static func sample(_ curve: Curve, t rawT: Double) -> Double {
        if rawT <= 0 { return 0 }
        if rawT >= 1 { return 1 }
        let (x1, y1, x2, y2) = curve.controlPoints
        let ax = 3 * x1 - 3 * x2 + 1
        let bx = 3 * x2 - 6 * x1
        let cx = 3 * x1
        let ay = 3 * y1 - 3 * y2 + 1
        let by = 3 * y2 - 6 * y1
        let cy = 3 * y1

        var u = rawT
        for _ in 0..<6 {
            let x = ((ax * u + bx) * u + cx) * u - rawT
            let dx = (3 * ax * u + 2 * bx) * u + cx
            if abs(x) < 1e-5 { break }
            if abs(dx) < 1e-6 { break }
            u = min(1, max(0, u - x / dx))
        }
        return ((ay * u + by) * u + cy) * u
    }
}

// MARK: - Live Chair Score Pulse & Medallion State Models

enum ParlorScorePulse: Equatable, Sendable {
    case none
    case up
    case down
    case winner
}

enum ParlorVerdictState: Equatable, Sendable {
    case counting
    case made
    case short
    case set
}

enum ParlorCallDisplay: Equatable, Sendable {
    case none
    case alone
    case call(String)
    case partners([String])
}

enum ParlorMedallionPose: Equatable, Sendable {
    case deal(title: String, subtitle: String)
    case dealing(seatCount: Int, headline: String, deckActive: Bool)
    case bidding(kicker: String, mainText: String, suit: WireSuit?, holder: String?, seatCount: Int, doneCount: Int, activeIndex: Int?)
    case contract(bidderName: String?, bidText: String, trump: WireSuit?, call: ParlorCallDisplay, compact: Bool)
    case scoring(leadText: String, suit: WireSuit?, leadSuffix: String = "", pillText: String, verdict: ParlorVerdictState)
}

// MARK: - Heirloom Brushed Antique Brass Palette

enum ParlorMedallionPalette {
    static let brassStops: [Gradient.Stop] = [
        .init(color: Color(red: 232 / 255, green: 204 / 255, blue: 132 / 255), location: 0.000),
        .init(color: Color(red: 184 / 255, green: 136 / 255, blue: 52 / 255),  location: 46 / 360),
        .init(color: Color(red: 127 / 255, green: 89 / 255,  blue: 28 / 255),  location: 92 / 360),
        .init(color: Color(red: 201 / 255, green: 156 / 255, blue: 73 / 255),  location: 140 / 360),
        .init(color: Color(red: 251 / 255, green: 240 / 255, blue: 199 / 255), location: 188 / 360),
        .init(color: Color(red: 195 / 255, green: 146 / 255, blue: 62 / 255),  location: 232 / 360),
        .init(color: Color(red: 120 / 255, green: 83 / 255,  blue: 24 / 255),  location: 286 / 360),
        .init(color: Color(red: 215 / 255, green: 175 / 255, blue: 93 / 255),  location: 328 / 360),
        .init(color: Color(red: 232 / 255, green: 204 / 255, blue: 132 / 255), location: 1.000),
    ]

    // Porcelain / Ivory enamel center
    static let porcelainTop = Color(red: 253 / 255, green: 247 / 255, blue: 232 / 255)
    static let porcelainMid = Color(red: 245 / 255, green: 234 / 255, blue: 210 / 255)
    static let porcelainBot = Color(red: 232 / 255, green: 216 / 255, blue: 181 / 255)
    static let porcelainInk = Color(red: 22 / 255, green: 40 / 255, blue: 34 / 255)

    // Recessed deep emerald baize (Dealer Ring)
    static let baizeTop = Color(red: 23 / 255, green: 76 / 255, blue: 55 / 255)
    static let baizeMid = Color(red: 13 / 255, green: 50 / 255, blue: 36 / 255)
    static let baizeBot = Color(red: 8 / 255, green: 35 / 255, blue: 25 / 255)
    static let baizeInk = Color(red: 250 / 255, green: 242 / 255, blue: 224 / 255)

    // Stage 4 Made — burnished gold enamel
    static let madeTop = Color(red: 255 / 255, green: 246 / 255, blue: 212 / 255)
    static let madeMid = Color(red: 241 / 255, green: 193 / 255, blue: 84 / 255)
    static let madeBot = Color(red: 207 / 255, green: 144 / 255, blue: 37 / 255)
    static let madeInk = Color(red: 28 / 255, green: 19 / 255, blue: 4 / 255)
    static let madePillBg = Color(red: 20 / 255, green: 54 / 255, blue: 40 / 255)
    static let madePillInk = Color(red: 255 / 255, green: 234 / 255, blue: 172 / 255)

    // Stage 4 Short — warning amber pause
    static let shortTop = Color(red: 253 / 255, green: 240 / 255, blue: 210 / 255)
    static let shortBot = Color(red: 235 / 255, green: 197 / 255, blue: 125 / 255)
    static let shortInk = Color(red: 75 / 255, green: 36 / 255, blue: 6 / 255)
    static let shortPillBg = Color(red: 142 / 255, green: 62 / 255, blue: 14 / 255).opacity(0.16)
    static let shortPillInk = Color(red: 107 / 255, green: 41 / 255, blue: 8 / 255)

    // Stage 4 Set — heirloom crimson enamel
    static let setTop = Color(red: 215 / 255, green: 63 / 255, blue: 56 / 255)
    static let setBot = Color(red: 155 / 255, green: 28 / 255, blue: 24 / 255)
    static let setInk = Color(red: 255 / 255, green: 247 / 255, blue: 244 / 255)
    static let setPillBg = Color(red: 255 / 255, green: 246 / 255, blue: 242 / 255)
    static let setPillInk = Color(red: 155 / 255, green: 28 / 255, blue: 24 / 255)

    // Shared accents
    static let activeDotGold = Color(red: 207 / 255, green: 140 / 255, blue: 23 / 255)
    static let pulseGold = Color(red: 244 / 255, green: 185 / 255, blue: 66 / 255)
    static let compassBlack = Color(red: 26 / 255, green: 45 / 255, blue: 38 / 255)
    static let compassRed = Color(red: 181 / 255, green: 31 / 255, blue: 43 / 255)
    static let brassOutline = Color(red: 68 / 255, green: 46 / 255, blue: 12 / 255)
    static let milledGroove = Color(red: 176 / 255, green: 132 / 255, blue: 54 / 255)
    static let antiqueBorder = Color(red: 236 / 255, green: 204 / 255, blue: 134 / 255)
}

// MARK: - Tactile Medallion ButtonStyle (Never .plain!)

struct ParlorMedallionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && isEnabled
        configuration.label
            .scaleEffect(pressed && !reduceMotion ? 0.965 : 1.0)
            .brightness(pressed ? -0.025 : 0)
            .opacity(isEnabled ? 1.0 : 0.48)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: pressed)
    }
}

// MARK: - Heirloom Brushed Antique Brass Parlor Medallion

struct ParlorMedallionView: View {
    let pose: ParlorMedallionPose
    let width: CGFloat
    let height: CGFloat
    let cornerRadius: CGFloat
    var highContrast: Bool = false
    var isLifted: Bool = false
    var sheenToken: Int = 0
    var verdictBloomToken: Int = 0
    var accessibilityLabelOverride: String? = nil
    var onTap: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sheenProgress: CGFloat = -0.8
    @State private var sheenVisible = false
    @State private var bloomScale: CGFloat = 1.0
    @State private var pulseExpanded = false

    private var enamelInset: CGFloat {
        switch pose {
        case .contract: return 3.0
        case .dealing:  return 5.0
        default:        return 4.5
        }
    }

    private var outerRadius: CGFloat {
        min(cornerRadius, min(width, height) / 2)
    }

    private var innerRadius: CGFloat {
        max(4, outerRadius - enamelInset)
    }

    private var isCircularDeal: Bool {
        if case .deal = pose { return true }
        return false
    }

    var body: some View {
        let medallionBody = medallionSurface
            .frame(width: width, height: height)
            .scaleEffect(isLifted ? 1.045 : bloomScale)
            .offset(y: isLifted ? -5 : 0)
            .shadow(
                color: Color(red: 2 / 255, green: 12 / 255, blue: 9 / 255).opacity(isLifted ? 0.56 : 0.52),
                radius: isLifted ? 19 : 7,
                x: 0,
                y: isLifted ? 12 : 4
            )
            .shadow(
                color: Color(red: 2 / 255, green: 13 / 255, blue: 9 / 255).opacity(isLifted ? 0.34 : 0.36),
                radius: isLifted ? 8 : 2.5,
                x: 0,
                y: isLifted ? 5 : 1.5
            )
            .animation(ParlorMotion.cardToss(duration: ParlorMotion.liftDuration, reduceMotion: reduceMotion), value: isLifted)

        Group {
            if let onTap {
                Button {
                    HouseHaptics.medium()
                    onTap()
                } label: {
                    medallionBody
                        .contentShape(RoundedRectangle(cornerRadius: outerRadius, style: .continuous))
                }
                .buttonStyle(ParlorMedallionButtonStyle())
            } else {
                medallionBody
                    .allowsHitTesting(false)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabelOverride ?? computedAccessibilityLabel)
        .accessibilityAddTraits(onTap != nil ? .isButton : [])
        .onChange(of: sheenToken) { _, _ in
            runSheenSweep()
        }
        .onChange(of: verdictBloomToken) { _, _ in
            runVerdictBloom()
        }
    }

    private var medallionSurface: some View {
        let outerShape = RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
        let innerShape = RoundedRectangle(cornerRadius: innerRadius, style: .continuous)

        return ZStack {
            // Layer 1: Multi-layered Brushed Antique Brass Bezel
            outerShape
                .fill(
                    AngularGradient(
                        gradient: Gradient(stops: ParlorMedallionPalette.brassStops),
                        center: .center,
                        startAngle: .degrees(-58),
                        endAngle: .degrees(302)
                    )
                )
                .overlay {
                    outerShape.fill(
                        RadialGradient(
                            colors: [
                                Color(red: 1, green: 250 / 255, blue: 224 / 255).opacity(0.52),
                                .clear,
                            ],
                            center: UnitPoint(x: 0.32, y: 0.16),
                            startRadius: 2,
                            endRadius: max(width, height) * 0.65
                        )
                    )
                }
                .overlay {
                    outerShape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color(red: 1, green: 252 / 255, blue: 232 / 255).opacity(0.68),
                                Color(red: 56 / 255, green: 36 / 255, blue: 8 / 255).opacity(0.52),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1.2
                    )
                }
                .overlay {
                    outerShape.stroke(
                        isLifted
                            ? Color(red: 1, green: 240 / 255, blue: 196 / 255).opacity(0.35)
                            : ParlorMedallionPalette.brassOutline.opacity(0.55),
                        lineWidth: 1
                    )
                }

            // Layer 3: Recessed Enamel Center with Fine Milled Inner Groove
            ZStack {
                enamelFill(shape: innerShape)
                if isCircularDeal {
                    compassSuitPips
                }
                faceContent
            }
            .clipShape(innerShape)
            .overlay {
                innerShape.strokeBorder(
                    enamelOuterHairline,
                    lineWidth: 1
                )
            }
            .overlay {
                innerShape
                    .inset(by: 1.5)
                    .strokeBorder(
                        enamelMilledGroove,
                        lineWidth: 1.25
                    )
            }
            .padding(enamelInset)

            // Layer 2: Animated Specular Brass Sheen Sweep
            if sheenVisible && !reduceMotion {
                GeometryReader { geo in
                    let w = geo.size.width
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: Color(red: 1, green: 250 / 255, blue: 226 / 255).opacity(0.14), location: 0.36),
                            .init(color: Color(red: 1, green: 252 / 255, blue: 238 / 255).opacity(0.54), location: 0.50),
                            .init(color: Color(red: 1, green: 250 / 255, blue: 226 / 255).opacity(0.12), location: 0.64),
                            .init(color: .clear, location: 1.0),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: w * 0.52, height: geo.size.height * 1.8)
                    .rotationEffect(.degrees(16))
                    .offset(x: sheenProgress * w, y: -geo.size.height * 0.4)
                }
                .clipShape(outerShape)
                .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private func enamelFill(shape: RoundedRectangle) -> some View {
        switch pose {
        case .dealing:
            shape.fill(
                RadialGradient(
                    colors: [
                        ParlorMedallionPalette.baizeTop,
                        ParlorMedallionPalette.baizeMid,
                        ParlorMedallionPalette.baizeBot,
                    ],
                    center: UnitPoint(x: 0.5, y: 0.42),
                    startRadius: 2,
                    endRadius: max(width, height) * 0.55
                )
            )
        case .scoring(_, _, _, _, .made):
            shape.fill(
                LinearGradient(
                    colors: [
                        ParlorMedallionPalette.madeTop,
                        ParlorMedallionPalette.madeMid,
                        ParlorMedallionPalette.madeBot,
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        case .scoring(_, _, _, _, .short):
            shape.fill(
                LinearGradient(
                    colors: [
                        ParlorMedallionPalette.shortTop,
                        ParlorMedallionPalette.shortBot,
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        case .scoring(_, _, _, _, .set):
            shape.fill(
                LinearGradient(
                    colors: [
                        ParlorMedallionPalette.setTop,
                        ParlorMedallionPalette.setBot,
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        default:
            shape.fill(
                RadialGradient(
                    colors: [
                        ParlorMedallionPalette.porcelainTop,
                        ParlorMedallionPalette.porcelainMid,
                        ParlorMedallionPalette.porcelainBot,
                    ],
                    center: UnitPoint(x: 0.36, y: 0.24),
                    startRadius: 2,
                    endRadius: max(width, height) * 0.72
                )
            )
        }
    }

    private var enamelOuterHairline: Color {
        switch pose {
        case .dealing:
            return Color(red: 74 / 255, green: 49 / 255, blue: 12 / 255).opacity(0.55)
        case .scoring(_, _, _, _, .set):
            return Color(red: 84 / 255, green: 16 / 255, blue: 14 / 255).opacity(0.55)
        case .scoring(_, _, _, _, .short):
            return Color(red: 126 / 255, green: 72 / 255, blue: 16 / 255).opacity(0.45)
        default:
            return Color(red: 74 / 255, green: 49 / 255, blue: 12 / 255).opacity(0.42)
        }
    }

    private var enamelMilledGroove: Color {
        switch pose {
        case .dealing:
            return Color(red: 246 / 255, green: 218 / 255, blue: 148 / 255).opacity(0.28)
        case .scoring(_, _, _, _, .made):
            return Color(red: 1, green: 245 / 255, blue: 206 / 255).opacity(0.42)
        case .scoring(_, _, _, _, .short):
            return Color(red: 176 / 255, green: 102 / 255, blue: 22 / 255).opacity(0.24)
        case .scoring(_, _, _, _, .set):
            return Color(red: 1, green: 218 / 255, blue: 206 / 255).opacity(0.22)
        default:
            return ParlorMedallionPalette.milledGroove.opacity(0.24)
        }
    }

    private var compassSuitPips: some View {
        let pipSize = max(9.5, min(width, height) * 0.075)
        let inset = max(7, min(width, height) * 0.062)
        let dialInset = inset + pipSize * 1.15
        return ZStack {
            Circle()
                .strokeBorder(
                    Color(red: 168 / 255, green: 124 / 255, blue: 46 / 255).opacity(0.24),
                    lineWidth: 1
                )
                .padding(dialInset)

            Text("♠\u{FE0E}")
                .font(.system(size: pipSize))
                .foregroundStyle(ParlorMedallionPalette.compassBlack.opacity(0.54))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, inset)

            Text("♣\u{FE0E}")
                .font(.system(size: pipSize))
                .foregroundStyle(ParlorMedallionPalette.compassBlack.opacity(0.54))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, inset)

            Text("♥\u{FE0E}")
                .font(.system(size: pipSize))
                .foregroundStyle(ParlorMedallionPalette.compassRed.opacity(0.54))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .padding(.trailing, inset + 1)

            Text("♦\u{FE0E}")
                .font(.system(size: pipSize))
                .foregroundStyle(ParlorMedallionPalette.compassRed.opacity(0.54))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.leading, inset + 1)
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var faceContent: some View {
        switch pose {
        case .deal(let title, let subtitle):
            dealFace(title: title, subtitle: subtitle)
        case .dealing(_, let headline, let deckActive):
            dealingFace(headline: headline, deckActive: deckActive)
        case .bidding(let kicker, let mainText, let suit, let holder, let seatCount, let doneCount, let activeIndex):
            biddingFace(
                kicker: kicker,
                mainText: mainText,
                suit: suit,
                holder: holder,
                seatCount: seatCount,
                doneCount: doneCount,
                activeIndex: activeIndex
            )
        case .contract(let bidderName, let bidText, let trump, let call, let compact):
            contractFace(bidderName: bidderName, bidText: bidText, trump: trump, call: call, compact: compact)
        case .scoring(let leadText, let suit, let leadSuffix, let pillText, let verdict):
            scoringFace(leadText: leadText, suit: suit, leadSuffix: leadSuffix, pillText: pillText, verdict: verdict)
        }
    }

    private func dealFace(title: String, subtitle: String) -> some View {
        let diameter = min(width, height)
        let titleSize = max(18, min(28, diameter * (title.count > 6 ? 0.145 : 0.18)))
        let subSize = max(8.5, min(11, diameter * 0.068))
        return VStack(spacing: 4) {
            Text(title)
                .font(.system(size: titleSize, weight: .bold, design: .serif))
                .foregroundStyle(ParlorMedallionPalette.porcelainInk)
                .lineLimit(2)
                .minimumScaleFactor(0.72)
                .multilineTextAlignment(.center)
            if !subtitle.isEmpty {
                Text(subtitle.uppercased())
                    .font(.system(size: subSize, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(ParlorMedallionPalette.porcelainInk.opacity(0.62))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
        }
        .padding(.horizontal, max(16, diameter * 0.14))
    }

    private func dealingFace(headline: String, deckActive: Bool) -> some View {
        let diameter = min(width, height)
        let deckW = max(34, min(52, diameter * 0.285))
        return VStack(spacing: 2) {
            if deckActive {
                RiffleShuffleDeckView(
                    cardWidth: deckW,
                    interactive: false,
                    continuous: !reduceMotion,
                    cycleDuration: 1.15
                )
                .scaleEffect(0.86)
                .frame(height: deckW * 1.404 + 6)
                .rotationEffect(.degrees(2))
            }
            HStack(spacing: 5) {
                Circle()
                    .fill(ParlorMedallionPalette.pulseGold)
                    .frame(width: 6, height: 6)
                    .scaleEffect(reduceMotion ? 1.0 : (pulseExpanded ? 1.24 : 0.86))
                    .opacity(reduceMotion ? 0.95 : (pulseExpanded ? 1.0 : 0.65))
                    .onAppear {
                        guard !reduceMotion else { return }
                        withAnimation(.easeInOut(duration: 0.72).repeatForever(autoreverses: true)) {
                            pulseExpanded = true
                        }
                    }
                Text(headline)
                    .font(.system(size: max(10, min(12, diameter * 0.068)), weight: .semibold))
                    .tracking(0.25)
                    .foregroundStyle(ParlorMedallionPalette.baizeInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .padding(.horizontal, 10)
    }

    private func biddingFace(
        kicker: String,
        mainText: String,
        suit: WireSuit?,
        holder: String?,
        seatCount: Int,
        doneCount: Int,
        activeIndex: Int?
    ) -> some View {
        let slim = height < 56
        let compact = height < 76
        return Group {
            if slim {
                HStack(spacing: 7) {
                    Text(kicker.uppercased())
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(1.1)
                        .foregroundStyle(ParlorMedallionPalette.porcelainInk.opacity(0.65))
                    HStack(spacing: 3) {
                        Text(mainText)
                            .font(.system(size: 15, weight: .bold, design: .serif))
                            .foregroundStyle(ParlorMedallionPalette.porcelainInk)
                        if let suit {
                            Image(systemName: suit.playingSuit.sfSymbolName)
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(HousePalette.suitColor(for: suit.playingSuit, highContrast: highContrast))
                        }
                    }
                    if let holder, !holder.isEmpty {
                        Text("· \(holder)")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(ParlorMedallionPalette.porcelainInk.opacity(0.78))
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.74)
                .padding(.horizontal, 14)
            } else {
                VStack(spacing: compact ? 2.5 : 4) {
                    Text(kicker.uppercased())
                        .font(.system(size: compact ? 9 : 10, weight: .bold))
                        .tracking(1.25)
                        .foregroundStyle(ParlorMedallionPalette.porcelainInk.opacity(0.65))
                        .lineLimit(1)

                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        HStack(spacing: 2.5) {
                            Text(mainText)
                                .font(.system(size: compact ? 17 : 21, weight: .bold, design: .serif))
                                .foregroundStyle(ParlorMedallionPalette.porcelainInk)
                            if let suit {
                                Image(systemName: suit.playingSuit.sfSymbolName)
                                    .font(.system(size: compact ? 15 : 18.5, weight: .bold))
                                    .foregroundStyle(HousePalette.suitColor(for: suit.playingSuit, highContrast: highContrast))
                            }
                        }
                        if let holder, !holder.isEmpty {
                            let holderPref = Double(compact ? 12.5 : 14)
                            let holderSize = CGFloat(PlayerName.displayFontSize(for: holder, preferred: holderPref))
                            let holderMin = CGFloat(PlayerName.minimumScaleFactor(for: holder, nominalSize: Double(holderSize)))
                            Text("· \(holder)")
                                .font(.system(size: holderSize, weight: .semibold))
                                .foregroundStyle(ParlorMedallionPalette.porcelainInk.opacity(0.78))
                                .lineLimit(1)
                                .minimumScaleFactor(holderMin)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)

                    if seatCount > 0 {
                        HStack(spacing: 6) {
                            ForEach(0..<seatCount, id: \.self) { idx in
                                let isNow = activeIndex == idx
                                let isDone = idx < doneCount
                                Circle()
                                    .fill(isNow ? ParlorMedallionPalette.activeDotGold : ParlorMedallionPalette.porcelainInk)
                                    .opacity(isNow ? 1.0 : (isDone ? 0.44 : 0.22))
                                    .frame(width: 6.5, height: 6.5)
                                    .scaleEffect(isNow ? 1.42 : 1.0)
                                    .animation(ParlorMotion.weightedVerdict(duration: 0.28, reduceMotion: reduceMotion), value: activeIndex)
                            }
                        }
                        .padding(.top, compact ? 1 : 3)
                    }
                }
                .padding(.horizontal, 14)
            }
        }
    }

    private func contractFace(
        bidderName: String?,
        bidText: String,
        trump: WireSuit?,
        call: ParlorCallDisplay,
        compact: Bool
    ) -> some View {
        let baseFont: CGFloat = compact ? 12.5 : 14.5
        return HStack(spacing: compact ? 4.5 : 6) {
            if let bidderName, !bidderName.isEmpty {
                let nameSize = CGFloat(PlayerName.displayFontSize(for: bidderName, preferred: Double(compact ? 11.5 : 12.5)))
                let nameMin = CGFloat(PlayerName.minimumScaleFactor(for: bidderName, nominalSize: Double(nameSize)))
                Text(bidderName)
                    .font(.system(size: nameSize, weight: .bold))
                    .foregroundStyle(ParlorMedallionPalette.porcelainInk.opacity(0.78))
                    .lineLimit(1)
                    .minimumScaleFactor(nameMin)
            }

            HStack(spacing: 1.5) {
                Text(bidText)
                    .font(.system(size: baseFont + 1.5, weight: .bold, design: .serif))
                    .foregroundStyle(ParlorMedallionPalette.porcelainInk)
                if let trump {
                    Image(systemName: trump.playingSuit.sfSymbolName)
                        .font(.system(size: baseFont, weight: .bold))
                        .foregroundStyle(HousePalette.suitColor(for: trump.playingSuit, highContrast: highContrast))
                }
            }
            .fixedSize()

            switch call {
            case .none:
                EmptyView()
            case .alone:
                contractSeparator
                Text("Alone")
                    .font(.system(size: baseFont - 1, weight: .bold))
                    .foregroundStyle(ParlorMedallionPalette.porcelainInk)
                    .lineLimit(1)
            case .call(let raw):
                contractSeparator
                if let parsed = InlineCardToken.parseLabel(raw) {
                    let ink = HousePalette.suitColor(for: parsed.suit, highContrast: highContrast)
                    HStack(spacing: 2.5) {
                        Text("Call")
                            .font(.system(size: baseFont - 1.5, weight: .semibold))
                            .foregroundStyle(ParlorMedallionPalette.porcelainInk.opacity(0.72))
                        InlineCardToken(
                            rank: parsed.rank,
                            suit: parsed.suit,
                            fontSize: baseFont - 0.5,
                            weight: .bold,
                            suitSpacing: 1.25,
                            rankColor: ink,
                            suitColor: ink
                        )
                    }
                    .fixedSize()
                } else {
                    Text(PlayingSuit.applyingTextPresentation(to: raw))
                        .font(.system(size: baseFont - 1, weight: .bold))
                        .foregroundStyle(ParlorMedallionPalette.porcelainInk)
                        .lineLimit(1)
                }
            case .partners(let names):
                if !names.isEmpty {
                    contractSeparator
                    let joined = names.joined(separator: " & ")
                    let pSize = CGFloat(PlayerName.displayFontSize(for: names.first ?? joined, preferred: Double(baseFont - 1)))
                    let pMin = CGFloat(PlayerName.minimumScaleFactor(for: names.first ?? joined, nominalSize: Double(pSize)))
                    HStack(spacing: 2.5) {
                        Text("w/")
                            .font(.system(size: baseFont - 2, weight: .semibold))
                            .foregroundStyle(ParlorMedallionPalette.porcelainInk.opacity(0.65))
                        Text(joined)
                            .font(.system(size: pSize, weight: .bold))
                            .foregroundStyle(ParlorMedallionPalette.porcelainInk)
                            .lineLimit(1)
                            .minimumScaleFactor(pMin)
                    }
                }
            }
        }
        .padding(.horizontal, compact ? 8 : 11)
        .lineLimit(1)
        .minimumScaleFactor(0.74)
    }

    private var contractSeparator: some View {
        Text("·")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(ParlorMedallionPalette.porcelainInk.opacity(0.34))
    }

    private func scoringFace(
        leadText: String,
        suit: WireSuit?,
        leadSuffix: String = "",
        pillText: String,
        verdict: ParlorVerdictState
    ) -> some View {
        let leadColor: Color = switch verdict {
        case .counting: ParlorMedallionPalette.porcelainInk
        case .made:     ParlorMedallionPalette.madeInk
        case .short:    ParlorMedallionPalette.shortInk
        case .set:      ParlorMedallionPalette.setInk
        }

        let suitColor: Color = {
            guard let suit else { return leadColor }
            if verdict == .set {
                return ParlorMedallionPalette.setInk
            }
            return HousePalette.suitColor(for: suit.playingSuit, highContrast: highContrast)
        }()

        let pillBg: Color = switch verdict {
        case .counting: Color(red: 20 / 255, green: 54 / 255, blue: 40 / 255).opacity(0.12)
        case .made:     ParlorMedallionPalette.madePillBg
        case .short:    ParlorMedallionPalette.shortPillBg
        case .set:      ParlorMedallionPalette.setPillBg
        }

        let pillInk: Color = switch verdict {
        case .counting: Color(red: 20 / 255, green: 54 / 255, blue: 40 / 255)
        case .made:     ParlorMedallionPalette.madePillInk
        case .short:    ParlorMedallionPalette.shortPillInk
        case .set:      ParlorMedallionPalette.setPillInk
        }

        let compact = width < 224
        return HStack(spacing: compact ? 6 : 9) {
            HStack(spacing: 2) {
                Text(leadText)
                    .font(.system(size: compact ? 14 : 15.5, weight: .bold, design: .serif))
                    .foregroundStyle(leadColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.74)
                if let suit {
                    Image(systemName: suit.playingSuit.sfSymbolName)
                        .font(.system(size: compact ? 13 : 14.5, weight: .bold))
                        .foregroundStyle(suitColor)
                }
                if !leadSuffix.isEmpty {
                    Text(leadSuffix)
                        .font(.system(size: compact ? 14 : 15.5, weight: .bold, design: .serif))
                        .foregroundStyle(leadColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.74)
                }
            }

            if !pillText.isEmpty {
                Text(pillText)
                    .font(.system(size: compact ? 11.5 : 12.5, weight: .heavy).monospacedDigit())
                    .foregroundStyle(pillInk)
                    .padding(.horizontal, compact ? 7.5 : 9)
                    .padding(.vertical, 4.5)
                    .background(pillBg, in: Capsule(style: .circular))
                    .overlay {
                        if verdict == .short {
                            Capsule(style: .circular)
                                .strokeBorder(Color(red: 142 / 255, green: 62 / 255, blue: 14 / 255).opacity(0.28), lineWidth: 1)
                        }
                    }
                    .fixedSize()
            }
        }
        .padding(.horizontal, compact ? 10 : 14)
    }

    private var computedAccessibilityLabel: String {
        switch pose {
        case .deal(let title, let subtitle):
            return subtitle.isEmpty ? title : "\(title), \(subtitle)"
        case .dealing(_, let headline, _):
            return headline
        case .bidding(let kicker, let mainText, let suit, let holder, _, _, _):
            let suitPart = suit.map { " \($0.rawValue)" } ?? ""
            let holderPart = holder.map { ", \($0)" } ?? ""
            return "\(kicker): \(mainText)\(suitPart)\(holderPart)"
        case .contract(let bidderName, let bidText, let trump, let call, _):
            let who = bidderName.map { "\($0) " } ?? ""
            let trumpPart = trump.map { " \($0.rawValue) trump" } ?? ""
            let callPart: String = switch call {
            case .none: ""
            case .alone: ", playing alone"
            case .call(let label): ", called \(label)"
            case .partners(let names): names.isEmpty ? "" : ", with \(names.joined(separator: " and "))"
            }
            return "Contract: \(who)bid \(bidText)\(trumpPart)\(callPart)"
        case .scoring(let leadText, let suit, let leadSuffix, let pillText, _):
            let suitPart = suit.map { " \($0.rawValue)" } ?? ""
            return "\(leadText)\(suitPart)\(leadSuffix), \(pillText)"
        }
    }

    private func runSheenSweep() {
        guard !reduceMotion else { return }
        sheenVisible = true
        sheenProgress = -0.85
        withAnimation(.timingCurve(0.28, 0.05, 0.25, 1.0, duration: 1.15)) {
            sheenProgress = 1.65
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1200))
            sheenVisible = false
        }
    }

    private func runVerdictBloom() {
        guard !reduceMotion else { return }
        bloomScale = 0.95
        withAnimation(ParlorMotion.weightedVerdict(duration: 0.36, reduceMotion: false)) {
            bloomScale = 1.06
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(330))
            withAnimation(ParlorMotion.weightedVerdict(duration: 0.30, reduceMotion: false)) {
                bloomScale = 1.0
            }
        }
    }
}

// MARK: - Circular Heirloom Brass Deal Medallion Button (Lobby & Game Win)

struct LobbyDealMedallionButton: View {
    let title: String
    let subtitle: String
    var diameter: CGFloat = 148
    var accessibilityLabel: String? = nil
    let action: () -> Void

    @State private var sheenToken = 0

    var body: some View {
        ParlorMedallionView(
            pose: .deal(title: title, subtitle: subtitle),
            width: diameter,
            height: diameter,
            cornerRadius: diameter / 2,
            sheenToken: sheenToken,
            accessibilityLabelOverride: accessibilityLabel ?? "\(title), \(subtitle)",
            onTap: {
                sheenToken += 1
                action()
            }
        )
    }
}

// MARK: - Persistent Physical Won Tricks Stack

struct ParlorWonTricksStackView: View {
    var cardWidth: CGFloat = 46
    var isLifted: Bool = false
    var showCaption: Bool = true
    var caption: String = "Won tricks"
    var progress: Double? = nil
    var isPaused: Bool = false
    var hintText: String? = nil
    var onTap: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var cardHeight: CGFloat { round(cardWidth * 1.38) }

    var body: some View {
        let stackContent = VStack(spacing: 5) {
            ZStack {
                CardBackView(width: cardWidth)
                    .rotationEffect(.degrees(-4.5))
                    .offset(x: -2.5, y: 2.5)
                    .shadow(color: Color.black.opacity(0.38), radius: 3, y: 2)

                CardBackView(width: cardWidth)
                    .rotationEffect(.degrees(3))
                    .offset(x: 1.8, y: 1.0)
                    .shadow(color: Color.black.opacity(0.38), radius: 3, y: 2)

                CardBackView(width: cardWidth)
                    .shadow(
                        color: Color.black.opacity(isLifted ? 0.56 : 0.44),
                        radius: isLifted ? 14 : 5,
                        y: isLifted ? 9 : 3
                    )
            }
            .frame(width: cardWidth + 8, height: cardHeight + 6)
            .rotationEffect(.degrees(isLifted ? -2.5 : -4.5))
            .scaleEffect(isLifted ? 1.06 : 1.0)
            .offset(y: isLifted ? -4 : 0)
            .animation(ParlorMotion.cardToss(duration: ParlorMotion.liftDuration, reduceMotion: reduceMotion), value: isLifted)

            if showCaption {
                VStack(spacing: 3) {
                    Text(caption)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color(red: 242 / 255, green: 236 / 255, blue: 222 / 255).opacity(0.90))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Color(red: 6 / 255, green: 20 / 255, blue: 15 / 255).opacity(0.76), in: Capsule(style: .circular))
                        .fixedSize()

                    if let progress {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule(style: .circular)
                                    .fill(Color.white.opacity(0.16))
                                Capsule(style: .circular)
                                    .fill(ParlorMedallionPalette.pulseGold.opacity(isPaused ? 0.36 : 0.88))
                                    .frame(width: max(0, geo.size.width * CGFloat(max(0, min(1, progress)))))
                            }
                        }
                        .frame(width: max(62, cardWidth + 20), height: 2)
                    }

                    if let hintText, !hintText.isEmpty {
                        Text(hintText)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(HousePalette.textMuted.opacity(0.92))
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
            }
        }

        if let onTap {
            Button {
                HouseHaptics.light()
                onTap()
            } label: {
                stackContent
                    .padding(4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(DirectTableButtonStyle())
            .accessibilityLabel("Deal next hand now")
            .accessibilityHint("Skips the pause and shuffles the next hand right away.")
        } else {
            stackContent
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(caption)
        }
    }
}

// MARK: - Calm Rounded Parlor Scoring Mat Backdrop

struct ParlorScoringMatBackdrop: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        shape
            .fill(
                RadialGradient(
                    colors: [
                        Color(red: 12 / 255, green: 42 / 255, blue: 31 / 255).opacity(0.62),
                        Color(red: 5 / 255, green: 20 / 255, blue: 15 / 255).opacity(0.68),
                    ],
                    center: UnitPoint(x: 0.5, y: 0.24),
                    startRadius: 12,
                    endRadius: 290
                )
            )
            .overlay {
                shape.strokeBorder(ParlorMedallionPalette.antiqueBorder.opacity(0.24), lineWidth: 1)
            }
            .overlay {
                shape
                    .inset(by: 4.5)
                    .strokeBorder(Color(red: 4 / 255, green: 16 / 255, blue: 12 / 255).opacity(0.24), lineWidth: 1)
            }
            .shadow(color: Color(red: 2 / 255, green: 12 / 255, blue: 9 / 255).opacity(0.36), radius: 18, y: 10)
    }
}

// MARK: - Stage 1 Connected Deal Flights (Center Dealer Ring -> Your Hand)

struct ParlorDealFlightsLayer: View {
    let opening: PitchOpening
    let current: PitchOpening.Position
    let deckOrigin: CGPoint
    let paper: (WireCard, CGFloat, Bool) -> PitchPaper

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { tick in
            let now = tick.date
            let startWidth = min(56, max(28, current.layout.card * 0.56))
            ZStack(alignment: .topLeading) {
                ForEach(Array(current.hand.enumerated()), id: \.element.id) { index, card in
                    let place = current.layout.center(index, count: current.hand.count)
                    let dealIndex = current.drawOrder.firstIndex(of: card.id) ?? index
                    let u = opening.dealt(now, index: dealIndex, seat: current.table.seat)
                    if u > 0 {
                        let destWidth = current.layout.card
                        let scale = (startWidth + (destWidth - startWidth) * u) / destWidth
                        let flipT = min(1, max(0, (u - 0.22) / 0.56))
                        let smoothFlip = flipT * flipT * (3 - 2 * flipT)
                        let flipDeg = 180.0 * Double(1 - smoothFlip)
                        let showFront = flipDeg < 90.0
                        let parabola = 4 * u * (1 - u)
                        let arcX = (place.x - deckOrigin.x) * 0.08 * parabola
                        let pos = CGPoint(
                            x: deckOrigin.x + (place.x - deckOrigin.x) * u + arcX,
                            y: deckOrigin.y + (place.y - deckOrigin.y) * u - 18 * parabola
                        )

                        Group {
                            if showFront {
                                paper(card, destWidth, false).inHand()
                            } else {
                                CardBackView(width: destWidth)
                                    .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                            }
                        }
                        .rotation3DEffect(.degrees(flipDeg), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
                        .scaleEffect(scale)
                        .position(pos)
                        .zIndex(Double(index))
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - 3D Peel-Out & Sweep-Back Physical Card Flights (Stages 4 & 5)

struct ParlorFlyingCardItem: Identifiable, Equatable {
    let id: String
    let card: WireCard?
    let fallbackLabel: String?
    let from: CGPoint
    let to: CGPoint
    let fromWidth: CGFloat
    let toWidth: CGFloat
    let flipFrom: Double
    let flipTo: Double
    let launchDate: Date
    let duration: Double
    let curve: ParlorMotion.Curve
}

struct ParlorCardFlightOverlay: View {
    let items: [ParlorFlyingCardItem]
    let prefs: PersonalPrefs
    let equalJokers: Bool

    var body: some View {
        if items.isEmpty {
            EmptyView()
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 60)) { tick in
                let now = tick.date
                ZStack(alignment: .topLeading) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                        let rawT = now.timeIntervalSince(item.launchDate) / max(0.05, item.duration)
                        if rawT >= 0 && rawT <= 1.02 {
                            let clamped = min(1, max(0, rawT))
                            let u = CGFloat(ParlorMotion.sample(item.curve, t: clamped))
                            let parabola = 4 * u * (1 - u)
                            let arcX = (item.to.x - item.from.x) * 0.08 * parabola
                            let pos = CGPoint(
                                x: item.from.x + (item.to.x - item.from.x) * u + arcX,
                                y: item.from.y + (item.to.y - item.from.y) * u - 20 * parabola
                            )
                            let baseW = max(item.toWidth, item.fromWidth)
                            let curW = item.fromWidth + (item.toWidth - item.fromWidth) * u
                            let scale = curW / max(1, baseW)
                            let flipT = min(1, max(0, (Double(u) - 0.16) / 0.58))
                            let smoothFlip = flipT * flipT * (3 - 2 * flipT)
                            let flipDeg = item.flipFrom + (item.flipTo - item.flipFrom) * smoothFlip
                            let showFront = flipDeg < 90.0

                            Group {
                                if showFront {
                                    if let card = item.card {
                                        PitchPaper(card: card, prefs: prefs, equalJokers: equalJokers, width: baseW, onTable: true)
                                    } else {
                                        ParlorGamePointCardView(label: item.fallbackLabel ?? "Game", width: baseW)
                                    }
                                } else {
                                    CardBackView(width: baseW)
                                        .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                                }
                            }
                            .rotation3DEffect(.degrees(flipDeg), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
                            .scaleEffect(scale)
                            .shadow(color: .black.opacity(0.28 + 0.26 * Double(parabola)), radius: 4 + 8 * parabola, y: 3 + 7 * parabola)
                            .position(pos)
                            .zIndex(Double(idx))
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

// MARK: - Buoyant Floating Score Chips (Stage 4 Count-Along & Verdict)

struct ParlorFloatChipItem: Identifiable, Equatable, Sendable {
    enum Variant: Equatable, Sendable {
        case plus3
        case plus1
        case minus
        case celebrate
    }

    let id: UUID
    let text: String
    let variant: Variant
    let from: CGPoint
    let to: CGPoint
    let seatID: String
    let delta: Int
    let launchDate: Date
    let duration: Double
}

struct ParlorScoreFloatOverlay: View {
    let chips: [ParlorFloatChipItem]

    var body: some View {
        if chips.isEmpty {
            EmptyView()
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 60)) { tick in
                let now = tick.date
                ZStack(alignment: .topLeading) {
                    ForEach(chips) { chip in
                        let rawT = now.timeIntervalSince(chip.launchDate) / max(0.1, chip.duration)
                        if rawT >= 0 && rawT <= 1.0 {
                            let u = ParlorMotion.sample(.scoreBuoyancy, t: rawT)
                            let horizDist = abs(chip.to.x - chip.from.x)
                            let yExp = horizDist > 120 ? 1.48 : 1.08
                            let x = chip.from.x + (chip.to.x - chip.from.x) * CGFloat(u)
                            let y = chip.from.y + ((chip.to.y - 18) - chip.from.y) * CGFloat(pow(max(0, u), yExp))

                            let opacity: Double = {
                                if rawT < 0.12 { return rawT / 0.12 }
                                if rawT > 0.80 { return max(0, 1 - (rawT - 0.80) / 0.20) }
                                return 1.0
                            }()
                            let scale: CGFloat = {
                                if rawT < 0.12 { return CGFloat(0.78 + 0.28 * (rawT / 0.12)) }
                                if rawT > 0.80 { return CGFloat(1.04 - 0.18 * ((rawT - 0.80) / 0.20)) }
                                return 1.04
                            }()

                            chipPill(chip)
                                .scaleEffect(scale)
                                .opacity(opacity)
                                .position(x: x, y: y)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func chipPill(_ chip: ParlorFloatChipItem) -> some View {
        switch chip.variant {
        case .plus3:
            Text(chip.text)
                .font(.system(size: 13.5, weight: .heavy).monospacedDigit())
                .foregroundStyle(Color(red: 28 / 255, green: 19 / 255, blue: 4 / 255))
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(
                    LinearGradient(
                        colors: [
                            Color(red: 1, green: 226 / 255, blue: 145 / 255),
                            Color(red: 239 / 255, green: 176 / 255, blue: 53 / 255),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    in: Capsule(style: .circular)
                )
                .overlay(Capsule(style: .circular).strokeBorder(Color(red: 1, green: 247 / 255, blue: 216 / 255), lineWidth: 1.5))
                .shadow(color: .black.opacity(0.40), radius: 9, y: 4)
        case .plus1:
            Text(chip.text)
                .font(.system(size: 13.5, weight: .heavy).monospacedDigit())
                .foregroundStyle(Color(red: 17 / 255, green: 48 / 255, blue: 37 / 255))
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(Color(red: 251 / 255, green: 246 / 255, blue: 234 / 255), in: Capsule(style: .circular))
                .overlay(Capsule(style: .circular).strokeBorder(Color(red: 205 / 255, green: 233 / 255, blue: 217 / 255), lineWidth: 1.5))
                .shadow(color: .black.opacity(0.36), radius: 8, y: 4)
        case .minus:
            Text(chip.text)
                .font(.system(size: 15, weight: .heavy).monospacedDigit())
                .foregroundStyle(Color(red: 1, green: 248 / 255, blue: 246 / 255))
                .padding(.horizontal, 12)
                .padding(.vertical, 5.5)
                .background(
                    LinearGradient(
                        colors: [
                            Color(red: 231 / 255, green: 76 / 255, blue: 69 / 255),
                            Color(red: 179 / 255, green: 31 / 255, blue: 27 / 255),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    in: Capsule(style: .circular)
                )
                .overlay(Capsule(style: .circular).strokeBorder(Color(red: 1, green: 196 / 255, blue: 190 / 255), lineWidth: 1.5))
                .shadow(color: .black.opacity(0.42), radius: 9, y: 4)
        case .celebrate:
            Text(chip.text)
                .font(.system(size: 13.5, weight: .heavy).monospacedDigit())
                .foregroundStyle(Color(red: 28 / 255, green: 18 / 255, blue: 2 / 255))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(
                    LinearGradient(
                        colors: [
                            Color(red: 1, green: 234 / 255, blue: 171 / 255),
                            Color(red: 223 / 255, green: 160 / 255, blue: 36 / 255),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    in: Capsule(style: .circular)
                )
                .overlay(Capsule(style: .circular).strokeBorder(Color(red: 1, green: 249 / 255, blue: 228 / 255), lineWidth: 1.5))
                .shadow(color: .black.opacity(0.40), radius: 9, y: 4)
        }
    }
}

// MARK: - Classic 4-Point "Game" Stock Card (for non-card pip award)

struct ParlorGamePointCardView: View {
    let label: String
    let width: CGFloat

    var body: some View {
        let radius = width * 0.08
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        VStack(spacing: 3) {
            Image(systemName: "crown.fill")
                .font(.system(size: max(12, width * 0.28), weight: .semibold))
                .foregroundStyle(ParlorMedallionPalette.activeDotGold)
            Text(label)
                .font(.system(size: max(10, width * 0.22), weight: .bold, design: .serif))
                .foregroundStyle(ParlorMedallionPalette.porcelainInk)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 4)
        .frame(width: width, height: width * 1.4)
        .background(
            LinearGradient(
                colors: [HousePalette.trumpParchmentTop, HousePalette.trumpParchmentBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: shape
        )
        .overlay(shape.strokeBorder(Color.black.opacity(0.24), lineWidth: 1))
        .shadow(color: .black.opacity(0.24), radius: 4, y: 3)
    }
}

// MARK: - Shared Geometry Preference Keys (Point Card Resting Rects & Contract Slot)

struct ParlorPointCardFrameKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct ParlorContractSlotKey: PreferenceKey {
    static let defaultValue: CGPoint? = nil
    static func reduce(value: inout CGPoint?, nextValue: () -> CGPoint?) {
        if let next = nextValue() {
            value = next
        }
    }
}
