import SwiftUI
import FCHMobileCore

extension Color {
    static func tiles(_ hex: Int) -> Color {
        Color(red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

struct TilesFelt: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        EllipticalGradient(
            colors: [.tiles(dark ? 0x204c41 : 0x29594b), .tiles(dark ? 0x092521 : 0x103632)],
            center: UnitPoint(x: 0.5, y: 0.33), endRadiusFraction: 0.72
        )
        .overlay { TilesGrain().opacity(0.045) }
        .ignoresSafeArea()
    }
}

struct TilesGrain: View {
    private static let swatch: CGImage? = {
        let side = 160
        var seed: UInt32 = 97
        let bytes: [UInt8] = (0..<(side * side)).map { _ in
            seed = 1_664_525 &* seed &+ 1_013_904_223
            return UInt8(seed >> 25) + UInt8(seed >> 16 & 127)
        }
        guard let source = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: side,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: source, decode: nil,
            shouldInterpolate: false, intent: .defaultIntent
        )
    }()

    var body: some View {
        if let image = Self.swatch {
            Image(decorative: image, scale: 1)
                .resizable(resizingMode: .tile)
                .blendMode(.softLight)
                .allowsHitTesting(false)
        }
    }
}

struct TilesWoodFrame: View {
    let rack: Bool

    var body: some View {
        let radius: CGFloat = rack ? 8 : 14
        let grain = LinearGradient(
            stops: rack
                ? [.init(color: .tiles(0x844c29), location: 0), .init(color: .tiles(0x67371e), location: 0.92),
                   .init(color: .tiles(0xd69e57), location: 0.93)]
                : [.init(color: .tiles(0xcb955c), location: 0), .init(color: .tiles(0x8c542e), location: 0.67),
                   .init(color: .tiles(0xb47b43), location: 1)],
            startPoint: rack ? .top : UnitPoint(x: 0.3, y: 0),
            endPoint: rack ? .bottom : UnitPoint(x: 0.7, y: 1)
        )
        let rim = RoundedRectangle(cornerRadius: radius)
        rim.fill(Color.tiles(0x653d21))
            .overlay { rim.fill(Color.tiles(rack ? 0xcf955e : 0xf6c58a)).padding(.bottom, rack ? 0 : 3) }
            .overlay { rim.fill(grain).padding(.top, 2).padding(.bottom, rack ? 0 : 3) }
            .overlay {
                Canvas { context, size in
                    var lines = Path()
                    for y in stride(from: -size.width * 0.02, through: size.height, by: 4) {
                        lines.move(to: CGPoint(x: 0, y: y))
                        lines.addLine(to: CGPoint(x: size.width, y: y + size.width * 0.018))
                    }
                    context.stroke(lines, with: .color(.tiles(0xfff1be).opacity(0.065)), lineWidth: 1.5)
                    context.translateBy(x: 0, y: 2)
                    context.stroke(lines, with: .color(.tiles(0x4e2b12).opacity(0.09)), lineWidth: 1)
                }
                .clipShape(rim)
            }
            .background(rim.fill(Color.tiles(0x552e17)).offset(y: rack ? 3 : 2))
            .compositingGroup()
            .shadow(color: .tiles(0x031e1c).opacity(0.56), radius: rack ? 4 : 9, y: rack ? 6 : 10)
    }
}

struct TilesBag: View {
    let count: Int
    let width: CGFloat

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 52, y: size.height / 56)
            context.fill(
                SVGPathBuilder.path("M16 14 12 4Q17 0 22 4Q28 -1 31 3Q35 1 40 4L36 14Q54 32 49 45C45 55 6 56 3 44Q-1 32 16 14"),
                with: .color(.tiles(0xdab177))
            )
            context.fill(
                SVGPathBuilder.path("M16 15Q-1 41 12 45Q32 53 45 42Q48 32 35 15ZM17 4 20 12H24L23 5M29 4 28 12H31L35 5"),
                with: .color(.tiles(0xfbe1a5))
            )
            context.stroke(
                SVGPathBuilder.path("M15 14Q31 16 37 13M37 13Q45 15 44 23"),
                with: .color(.tiles(0xb55632)), style: StrokeStyle(lineWidth: 3, lineCap: .round)
            )
        }
        .shadow(color: .black.opacity(0.48), radius: 2, y: 3)
        .frame(width: width, height: width * 56 / 52)
        .overlay {
            Text(String(count))
                .font(.system(size: width * 0.36, weight: .bold))
                .foregroundStyle(Color.tiles(0x563918))
                .padding(.top, width * 0.21)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(count == 1 ? "1 tile in the bag" : "\(count) tiles in the bag")
    }
}

extension TilesBonusSquareWire {
    func background(dark: Bool) -> Color {
        switch self {
        case .none: .tiles(dark ? 0x356d60 : 0x377367)
        case .dl: .tiles(0x8fc8c5)
        case .tl: .tiles(0x276384)
        case .dw, .start: .tiles(0xe3a176)
        case .tw: .tiles(0xa4342d)
        }
    }

    var ink: Color {
        switch self {
        case .none: .tiles(0xeff5de)
        case .dl: .tiles(0x143e46)
        case .tl: .tiles(0xe8fcff)
        case .dw, .start: .tiles(0x602918)
        case .tw: .tiles(0xfff2e1)
        }
    }
}

struct TilesLetter: View {
    enum Finish { case normal, fresh, primed, staged }

    let letter: String?
    let points: Int
    let blank: Bool
    let size: CGFloat
    let finish: Finish
    var bonus: TilesBonusSquareWire = .none
    var onRack = false

    private var stock: LinearGradient {
        let colors: [Color] = switch finish {
        case .normal: [.tiles(0xfff9db), .tiles(0xf7e1b5), .tiles(0xf3d599)]
        case .fresh: [.tiles(0xfff3c7), .tiles(0xffc378)]
        case .primed: [.tiles(0xffedb7), .tiles(0xffd579)]
        case .staged: [.tiles(0xfff9e0), .tiles(0xffe09d)]
        }
        return LinearGradient(colors: colors, startPoint: UnitPoint(x: 0.34, y: 0), endPoint: UnitPoint(x: 0.66, y: 1))
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.13)
        let marked = finish == .primed || finish == .staged
        let hasBadge = bonus != .none
        let fontSize = size * (onRack ? 0.60 : 0.62)
        shape.fill(stock)
            .overlay { shape.strokeBorder(.white.opacity(0.52), lineWidth: 1) }
            .background(shape.fill(Color.tiles(0xb5824d)).offset(y: size * 0.05))
            .overlay {
                if marked {
                    shape.strokeBorder(Color.tiles(0xffb742), lineWidth: max(1.5, size * 0.055))
                    shape.stroke(finish == .staged ? Color.tiles(0x194537) : .tiles(0xffbf43), lineWidth: 2)
                }
            }
            .overlay {
                if let letter {
                    Text(letter.uppercased())
                        .font(blank ? .custom("Georgia-BoldItalic", fixedSize: fontSize) : .system(size: fontSize, weight: .bold))
                        .offset(x: -size * 0.035, y: (hasBadge ? 0.04 : -0.02) * size)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if letter != nil && (blank || points > 0) {
                    Text(String(points))
                        .font(.system(size: size * 0.235, weight: .bold))
                        .kerning(-size * 0.013)
                        .padding(.trailing, size * 0.064).padding(.bottom, size * 0.035)
                }
            }
            .foregroundStyle(Color.tiles(blank ? 0x99502e : 0x182e2b))
            .overlay(alignment: .topLeading) {
                if hasBadge {
                    Text(bonus == .start ? "2W" : bonus.badgeLabel)
                        .font(.system(size: max(5, size * 0.23), weight: .heavy))
                        .kerning(-size * 0.014)
                        .foregroundStyle(bonus.ink)
                        .padding(.horizontal, size * 0.042)
                        .background(bonus.background(dark: false), in: RoundedRectangle(cornerRadius: 3))
                        .overlay { RoundedRectangle(cornerRadius: 3).stroke(bonus.ink.opacity(0.8), lineWidth: 0.7) }
                }
            }
            .frame(width: size, height: size * 0.97)
            .compositingGroup()
            .shadow(color: .tiles(0x281808).opacity(0.56), radius: size * 0.045, y: size * 0.085)
            .frame(width: size, height: size, alignment: .top)
    }
}

struct TilesActionStyle: ButtonStyle {
    var primary = false
    var narrow = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        let pressed = configuration.isPressed
        configuration.label
            .font(.system(size: narrow ? 14 : 16, weight: .semibold))
            .foregroundStyle(Color.tiles(primary ? 0x182f29 : 0xfff8e5))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, narrow ? 10 : 17)
            .frame(minWidth: 44, minHeight: 44)
            .background {
                if primary {
                    shape.fill(Color.tiles(0xffd181))
                        .overlay { shape.strokeBorder(Color.tiles(0xffe3a6), lineWidth: 1.5) }
                        .shadow(color: Color.tiles(0xaf783a), radius: 0, y: pressed ? 0 : 2)
                } else {
                    shape.fill(.white.opacity(pressed ? 0.18 : 0))
                        .strokeBorder(Color.tiles(0xf2e8cd).opacity(0.44), lineWidth: 1.5)
                }
            }
            .contentShape(shape)
            .offset(y: pressed ? 2 : 0)
            .opacity(enabled ? 1 : 0.55)
    }
}

struct TilesCrossword: View {
    @Environment(\.colorScheme) private var scheme
    let board: [[TilesBoardCellWire]]
    let cell: CGFloat

    var body: some View {
        let dark = scheme == .dark
        Canvas { context, _ in
            for square in board.joined() {
                let x = CGFloat(square.col) * cell
                let y = CGFloat(square.row) * cell
                let bounds = CGRect(x: x, y: y, width: cell, height: cell)
                let frame = bounds.insetBy(dx: 0.78, dy: 0.78)
                context.fill(Path(frame), with: .color(square.bonus.background(dark: dark)))
                context.fill(Path(CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: 1)),
                             with: .color(.white.opacity(0.09)))
                if square.tile == nil && square.bonus != .none {
                    let caption = Text(square.bonus.badgeLabel)
                        .font(.system(size: cell * (square.bonus == .start ? 0.50 : 0.32), weight: .bold))
                        .foregroundColor(square.bonus.ink)
                    context.draw(caption, at: CGPoint(x: bounds.midX, y: bounds.midY))
                }
            }
        }
        .frame(width: 15 * cell, height: 15 * cell)
        .background(Color.tiles(0x244e44))
        .overlay { TilesGrain().opacity(0.058) }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct TilesFlightAnchors: PreferenceKey {
    static let defaultValue: [TilesHandoff.Place: Anchor<CGRect>] = [:]

    static func reduce(value: inout [TilesHandoff.Place: Anchor<CGRect>], nextValue: () -> [TilesHandoff.Place: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, next in next }
    }
}

struct TilesInFlight: View {
    let handoff: TilesHandoff
    let frames: [TilesHandoff.Place: CGRect]
    let complete: () -> Void
    @State private var elapsed = 0.0

    var body: some View {
        ZStack {
            ForEach(handoff.journeys.indices, id: \.self) { index in
                let path = handoff.journeys[index]
                if let from = frames[path.from], let to = frames[path.to] {
                    MovingLetter(path: path, from: from, to: to, elapsed: elapsed)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            withAnimation(.linear(duration: handoff.duration), completionCriteria: .removed) {
                elapsed = handoff.duration
            } completion: {
                complete()
            }
        }
    }

    private struct MovingLetter: View, Animatable {
        let path: TilesHandoff.Journey
        let from: CGRect
        let to: CGRect
        var elapsed: Double

        nonisolated var animatableData: Double {
            get { elapsed }
            set { elapsed = newValue }
        }

        var body: some View {
            let t = path.progress(at: elapsed)
            let lift = sin(t * Double.pi)
            let start = path.route == .lift ? 1.0 : 0.5
            let end = path.route == .lift && path.to.isPlayer ? 0.5 : 1.0
            let cell = path.route == .lift ? from : to
            let size = min(cell.width, cell.height) * (start + (end - start) * t + lift * 0.17)
            let x = from.midX + (to.midX - from.midX) * t
            let y = from.midY + (to.midY - from.midY) * t - lift * 22
            TilesLetter(
                letter: path.letter, points: path.points, blank: path.blank, size: size,
                finish: path.route == .play ? .fresh : .normal, bonus: path.bonus
            )
            .rotationEffect(.degrees(lift * -7))
            .opacity(path.route == .lift ? (path.to.isPlayer ? min(1, (1 - t) * 8) : 1) : min(1, t * 8))
            .position(x: x, y: y)
        }
    }
}
