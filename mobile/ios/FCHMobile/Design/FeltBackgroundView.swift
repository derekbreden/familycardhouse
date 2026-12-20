import SwiftUI

/// Rich, tactile casino-table baize surface with warm overhead lamp pool and organic woven wool
/// texture (never a rigid dashboard grid). Calibrated for high-contrast typography across every screen.
struct FeltBackgroundView: View {
    var body: some View {
        ZStack {
            // Deep evergreen felt radial lamp gradient
            RadialGradient(
                gradient: Gradient(stops: [
                    .init(color: HousePalette.baizeGlow, location: 0.0),
                    .init(color: HousePalette.baizeCenter, location: 0.42),
                    .init(color: HousePalette.baizeEdge, location: 1.0),
                ]),
                center: UnitPoint(x: 0.5, y: 0.24),
                startRadius: 14,
                endRadius: 560
            )

            // Organic brushed-wool baize micro-grain (subtle non-periodic fiber speckles & diagonal twill)
            Canvas(opaque: false, rendersAsynchronously: true) { ctx, size in
                // Soft warm overhead lamp bloom
                let lampRect = CGRect(
                    x: size.width * 0.05,
                    y: -size.height * 0.10,
                    width: size.width * 0.90,
                    height: size.height * 0.56
                )
                ctx.fill(
                    Path(ellipseIn: lampRect),
                    with: .radialGradient(
                        Gradient(colors: [
                            Color(red: 230.0 / 255.0, green: 191.0 / 255.0, blue: 115.0 / 255.0).opacity(0.055),
                            .clear,
                        ]),
                        center: CGPoint(x: size.width * 0.5, y: size.height * 0.16),
                        startRadius: 10,
                        endRadius: size.width * 0.62
                    )
                )

                // Deterministic organic felt fiber stipple (no repeating graph-paper lines!)
                var state: UInt64 = 0x9E37_79B9_7F4A_7C15
                @inline(__always) func nextDouble() -> Double {
                    state &+= 0x9E37_79B9_7F4A_7C15
                    var z = state
                    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
                    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
                    z = z ^ (z >> 31)
                    return Double(z & 0xFFFF_FFFF) / Double(UInt32.max)
                }

                let fiberCount = 640
                var lightFibers = Path()
                var darkFibers = Path()
                for i in 0..<fiberCount {
                    let x = CGFloat(nextDouble()) * size.width
                    let y = CGFloat(nextDouble()) * size.height
                    let len = CGFloat(2.5 + nextDouble() * 5.0)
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
                ctx.stroke(lightFibers, with: .color(Color.white.opacity(0.024)), lineWidth: 0.7)
                ctx.stroke(darkFibers, with: .color(Color.black.opacity(0.065)), lineWidth: 0.8)
            }
            .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }
}

/// Recessed leather-and-felt well for offline/error states.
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
