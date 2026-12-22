import SwiftUI

enum FeltStyle: Sendable {
    /// Active tabletop baize (`#194E38` → `#123B2A` → `#0B241A`).
    case parlor
    /// First-Sight house doorway & hosting baize (`#11554D` → `#0A4141` → `#08241D`).
    case house
    /// Seamless top-melt baize for full-bleed scenic headers: solid `#0A4141` across
    /// the upper 38% (zero horizontal seam below any woodblock scene) deepening below.
    case houseMelt
}

/// Full-bleed radial parlor-lamp baize ground: the entire viewport IS the card table
/// (no floating inner rounded box, no dark bottom card gutter).
/// Overlaid with quiet non-repeating brushed wool fiber grain.
struct FeltBackgroundView: View {
    var style: FeltStyle = .parlor
    @Environment(\.colorScheme) private var colorScheme

    private static let lightParlorCenter = Color(red: 46.0 / 255.0, green: 108.0 / 255.0, blue: 83.0 / 255.0) // #2E6C53
    private static let lightParlorMid = Color(red: 34.0 / 255.0, green: 86.0 / 255.0, blue: 64.0 / 255.0)     // #225640
    private static let lightParlorEdge = Color(red: 23.0 / 255.0, green: 66.0 / 255.0, blue: 49.0 / 255.0)    // #174231

    var body: some View {
        GeometryReader { geo in
            let maxSpan = max(1, max(geo.size.width, geo.size.height))
            let isLightParlor = style == .parlor && colorScheme == .light
            let stops: [Gradient.Stop] = switch style {
            case .parlor:
                isLightParlor
                    ? [
                        .init(color: Self.lightParlorCenter, location: 0.0),
                        .init(color: Self.lightParlorMid, location: 0.54),
                        .init(color: Self.lightParlorEdge, location: 1.0),
                    ]
                    : [
                        .init(color: HousePalette.baizeCenter, location: 0.0),
                        .init(color: HousePalette.baizeMid, location: 0.54),
                        .init(color: HousePalette.baizeEdge, location: 1.0),
                    ]
            case .house:
                [
                    .init(color: HousePalette.brandFeltGlow, location: 0.0),
                    .init(color: HousePalette.brandFelt, location: 0.58),
                    .init(color: HousePalette.brandFeltDeep, location: 1.0),
                ]
            case .houseMelt:
                [
                    .init(color: HousePalette.brandFelt, location: 0.0),
                    .init(color: HousePalette.brandFelt, location: 0.38),
                    .init(color: HousePalette.brandFeltDeep, location: 1.0),
                ]
            }
            let centerPoint = style == .house ? UnitPoint(x: 0.5, y: 0.24) : UnitPoint(x: 0.5, y: 0.44)
            let lampOpacity = style == .houseMelt ? 0.0 : (isLightParlor ? 0.032 : 0.045)
            ZStack {
                if style == .houseMelt {
                    LinearGradient(
                        gradient: Gradient(stops: stops),
                        startPoint: .top,
                        endPoint: .bottom
                    )
                } else {
                    RadialGradient(
                        gradient: Gradient(stops: stops),
                        center: centerPoint,
                        startRadius: 12,
                        endRadius: maxSpan * 0.78
                    )
                }

                // Soft overhead parlor-lamp pool & brushed wool felt micro-grain
                Canvas(opaque: false, rendersAsynchronously: true) { ctx, size in
                    guard size.width > 0, size.height > 0 else { return }
                    ctx.fill(
                        Path(CGRect(origin: .zero, size: size)),
                        with: .radialGradient(
                            Gradient(colors: [
                                Color(red: 244.0 / 255.0, green: 224.0 / 255.0, blue: 178.0 / 255.0).opacity(lampOpacity),
                                .clear,
                            ]),
                            center: CGPoint(x: size.width * 0.5, y: size.height * 0.40),
                            startRadius: 12,
                            endRadius: min(size.width, size.height) * 0.62
                        )
                    )

                    // Deterministic brushed-wool micro-fibers (zero tiled grid seams)
                    var state: UInt64 = 0x9E37_79B9_7F4A_7C15
                    @inline(__always) func nextDouble() -> Double {
                        state &+= 0x9E37_79B9_7F4A_7C15
                        var z = state
                        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
                        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
                        z = z ^ (z >> 31)
                        return Double(z & 0xFFFF_FFFF) / Double(UInt32.max)
                    }

                    let fiberCount = 720
                    var lightFibers = Path()
                    var darkFibers = Path()
                    for i in 0..<fiberCount {
                        let x = CGFloat(nextDouble()) * size.width
                        let y = CGFloat(nextDouble()) * size.height
                        let len = CGFloat(2.0 + nextDouble() * 4.5)
                        let angle = (nextDouble() - 0.5) * 1.4 - 0.55
                        let dx = cos(angle) * len
                        let dy = sin(angle) * len
                        if i % 2 == 0 {
                            lightFibers.move(to: CGPoint(x: x, y: y))
                            lightFibers.addLine(to: CGPoint(x: x + dx, y: y + dy))
                        } else {
                            darkFibers.move(to: CGPoint(x: x, y: y))
                            darkFibers.addLine(to: CGPoint(x: x + dx, y: y + dy))
                        }
                    }
                    ctx.stroke(lightFibers, with: .color(Color.white.opacity(0.022)), lineWidth: 0.65)
                    ctx.stroke(darkFibers, with: .color(Color.black.opacity(0.055)), lineWidth: 0.75)
                }
                .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
    }
}

/// Recessed leather-and-felt well for offline/error states and sheets.
struct FeltWell<Content: View>: View {
    var cornerRadius: CGFloat = HousePalette.outerRadius
    var padding: CGFloat = 16
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(HousePalette.well.opacity(0.76))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(HousePalette.hairline, lineWidth: 1)
            )
    }
}
