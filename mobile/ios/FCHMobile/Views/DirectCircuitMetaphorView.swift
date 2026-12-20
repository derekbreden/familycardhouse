import SwiftUI

/// Locked Welcome Screen visual metaphor: Host Laptop connected directly via warm brass arcs
/// to family Phones & iPads, separated by a quiet vertical divider from a dashed Cloud with
/// an intentionally unplugged power-plug gap ("No Cloud Needed" — zero red error marks).
struct DirectCircuitMetaphorView: View {
    var body: some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            let brass = Color(red: 230.0 / 255.0, green: 191.0 / 255.0, blue: 115.0 / 255.0)
            let ivory = Color(red: 251.0 / 255.0, green: 247.0 / 255.0, blue: 236.0 / 255.0)
            let crimson = Color(red: 185.0 / 255.0, green: 49.0 / 255.0, blue: 41.0 / 255.0)
            let deepFelt = Color(red: 7.0 / 255.0, green: 30.0 / 255.0, blue: 24.0 / 255.0)
            let midFelt = Color(red: 17.0 / 255.0, green: 60.0 / 255.0, blue: 49.0 / 255.0)
            let muted = Color(red: 164.0 / 255.0, green: 195.0 / 255.0, blue: 184.0 / 255.0)

            // Soft lamplight halo cleanly bounded inside the canvas so no rectangular clip seam ever appears
            let haloRadius = min(w * 0.34, h * 0.44)
            let haloCenter = CGPoint(x: w * 0.34, y: h * 0.48)
            ctx.fill(
                Path(ellipseIn: CGRect(
                    x: haloCenter.x - haloRadius,
                    y: haloCenter.y - haloRadius,
                    width: haloRadius * 2,
                    height: haloRadius * 2
                )),
                with: .radialGradient(
                    Gradient(colors: [brass.opacity(0.10), .clear]),
                    center: haloCenter,
                    startRadius: 6,
                    endRadius: haloRadius
                )
            )

            // Curved brushed-brass direct links: Host Laptop -> Phone (top) & iPad (bottom)
            let lapRightX = w * 0.35
            let lapMidY = h * 0.45
            let phoneLeftX = w * 0.545
            let phoneMidY = h * 0.25
            let ipadLeftX = w * 0.53
            let ipadMidY = h * 0.67

            var arcTop = Path()
            arcTop.move(to: CGPoint(x: lapRightX, y: lapMidY - 6))
            arcTop.addCurve(
                to: CGPoint(x: phoneLeftX, y: phoneMidY),
                control1: CGPoint(x: w * 0.445, y: lapMidY - 6),
                control2: CGPoint(x: w * 0.465, y: phoneMidY)
            )
            ctx.stroke(arcTop, with: .color(brass.opacity(0.24)), style: StrokeStyle(lineWidth: 6.5, lineCap: .round))
            ctx.stroke(arcTop, with: .color(brass), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))

            var arcBot = Path()
            arcBot.move(to: CGPoint(x: lapRightX, y: lapMidY + 6))
            arcBot.addCurve(
                to: CGPoint(x: ipadLeftX, y: ipadMidY),
                control1: CGPoint(x: w * 0.445, y: lapMidY + 6),
                control2: CGPoint(x: w * 0.455, y: ipadMidY)
            )
            ctx.stroke(arcBot, with: .color(brass.opacity(0.24)), style: StrokeStyle(lineWidth: 6.5, lineCap: .round))
            ctx.stroke(arcBot, with: .color(brass), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))

            for pt in [CGPoint(x: w * 0.458, y: h * 0.335), CGPoint(x: w * 0.45, y: h * 0.585)] {
                ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 5.5, y: pt.y - 5.5, width: 11, height: 11)), with: .color(brass.opacity(0.24)))
                ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 3.0, y: pt.y - 3.0, width: 6.0, height: 6.0)), with: .color(brass))
            }

            // HOST LAPTOP (Left)
            let lW = min(w * 0.285, 118)
            let lH = lW * 0.66
            let lX = lapRightX - lW - 8
            let lY = lapMidY - lH * 0.56
            let lid = CGRect(x: lX + 6, y: lY, width: lW - 12, height: lH)
            ctx.fill(Path(roundedRect: lid, cornerRadius: 7.5), with: .color(deepFelt))
            ctx.stroke(Path(roundedRect: lid, cornerRadius: 7.5), with: .color(brass), lineWidth: 2.2)

            let innerOval = lid.insetBy(dx: 7, dy: 6)
            ctx.fill(Path(ellipseIn: innerOval), with: .color(midFelt))
            ctx.stroke(Path(ellipseIn: innerOval), with: .color(brass.opacity(0.5)), lineWidth: 1.0)

            ctx.drawLayer { lctx in
                lctx.translateBy(x: lid.midX - 5.5, y: lid.midY)
                lctx.rotate(by: .degrees(-13))
                let r = CGRect(x: -7.5, y: -11, width: 15, height: 22)
                lctx.fill(Path(roundedRect: r, cornerRadius: 2.4), with: .color(Color(red: 118.0 / 255.0, green: 28.0 / 255.0, blue: 34.0 / 255.0)))
                lctx.stroke(Path(roundedRect: r, cornerRadius: 2.4), with: .color(ivory), lineWidth: 1.1)
            }
            ctx.drawLayer { lctx in
                lctx.translateBy(x: lid.midX + 5.5, y: lid.midY - 1)
                lctx.rotate(by: .degrees(10))
                let r = CGRect(x: -7.5, y: -11, width: 15, height: 22)
                lctx.fill(Path(roundedRect: r, cornerRadius: 2.4), with: .color(ivory))
                lctx.draw(Text("♥").font(.system(size: 10.5, weight: .bold)).foregroundStyle(crimson), at: .zero)
            }

            var base = Path()
            let baseY = lid.maxY + 2.5
            base.move(to: CGPoint(x: lX - 2, y: baseY))
            base.addLine(to: CGPoint(x: lX + lW + 2, y: baseY))
            base.addLine(to: CGPoint(x: lX + lW - 4, y: baseY + 8))
            base.addLine(to: CGPoint(x: lX + 4, y: baseY + 8))
            base.closeSubpath()
            ctx.fill(base, with: .color(brass))

            ctx.draw(Text("Mac or Windows").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(ivory), at: CGPoint(x: lid.midX, y: baseY + 22))
            ctx.draw(Text("Hosts the table").font(.system(size: 10.5)).foregroundStyle(muted), at: CGPoint(x: lid.midX, y: baseY + 36))

            // FAMILY PHONE (Top middle-right)
            let pW: CGFloat = 32
            let pH: CGFloat = 54
            let phoneRect = CGRect(x: phoneLeftX + 6, y: phoneMidY - pH / 2, width: pW, height: pH)
            ctx.fill(Path(roundedRect: phoneRect, cornerRadius: 7.5), with: .color(deepFelt))
            ctx.stroke(Path(roundedRect: phoneRect, cornerRadius: 7.5), with: .color(ivory.opacity(0.95)), lineWidth: 2.0)
            ctx.fill(Path(roundedRect: CGRect(x: phoneRect.midX - 5, y: phoneRect.minY + 4, width: 10, height: 2.5), cornerRadius: 1.2), with: .color(.black))
            let pCard = CGRect(x: phoneRect.midX - 8.5, y: phoneRect.midY - 8, width: 17, height: 23)
            ctx.fill(Path(roundedRect: pCard, cornerRadius: 2.6), with: .color(ivory))
            ctx.draw(Text("♥").font(.system(size: 11, weight: .bold)).foregroundStyle(crimson), at: CGPoint(x: pCard.midX, y: pCard.midY))

            // FAMILY iPAD (Bottom middle-right)
            let tW: CGFloat = 58
            let tH: CGFloat = 42
            let ipadRect = CGRect(x: ipadLeftX + 4, y: ipadMidY - tH / 2, width: tW, height: tH)
            ctx.fill(Path(roundedRect: ipadRect, cornerRadius: 7.5), with: .color(deepFelt))
            ctx.stroke(Path(roundedRect: ipadRect, cornerRadius: 7.5), with: .color(ivory.opacity(0.95)), lineWidth: 2.0)
            ctx.drawLayer { lctx in
                lctx.translateBy(x: ipadRect.midX - 6.5, y: ipadRect.midY)
                lctx.rotate(by: .degrees(-9))
                lctx.fill(Path(roundedRect: CGRect(x: -7.5, y: -10.5, width: 15, height: 21), cornerRadius: 2.3), with: .color(ivory))
            }
            ctx.drawLayer { lctx in
                lctx.translateBy(x: ipadRect.midX + 6.5, y: ipadRect.midY)
                lctx.rotate(by: .degrees(9))
                let r = CGRect(x: -7.5, y: -10.5, width: 15, height: 21)
                lctx.fill(Path(roundedRect: r, cornerRadius: 2.3), with: .color(ivory))
                lctx.draw(Text("♠").font(.system(size: 10, weight: .bold)).foregroundStyle(deepFelt), at: .zero)
            }
            ctx.draw(Text("Phones & iPads").font(.system(size: 11, weight: .semibold)).foregroundStyle(ivory.opacity(0.92)), at: CGPoint(x: ipadRect.midX, y: ipadRect.maxY + 14))

            // Quiet dashed divider separating family house from outside cloud
            let sepX = w * 0.74
            var sep = Path()
            sep.move(to: CGPoint(x: sepX, y: h * 0.12))
            sep.addLine(to: CGPoint(x: sepX, y: h * 0.88))
            ctx.stroke(sep, with: .color(ivory.opacity(0.16)), style: StrokeStyle(lineWidth: 1, dash: [3, 5]))

            // UNPLUGGED CLOUD (Right — calm muted ink, intentionally unplugged)
            let cCX = w * 0.875
            let cCY = h * 0.34
            let cloud = Self.cloudSilhouette(center: CGPoint(x: cCX, y: cCY), scale: 1.0)
            ctx.fill(cloud, with: .color(muted.opacity(0.10)))
            ctx.stroke(cloud, with: .color(muted.opacity(0.82)), style: StrokeStyle(lineWidth: 1.6, dash: [4, 3]))

            Self.drawUnpluggedGap(in: &ctx, center: CGPoint(x: cCX, y: cCY + 28), color: muted.opacity(0.88))

            ctx.draw(Text("No Cloud").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(muted), at: CGPoint(x: cCX, y: cCY + 55))
            ctx.draw(Text("Needed").font(.system(size: 10.5)).foregroundStyle(muted.opacity(0.85)), at: CGPoint(x: cCX, y: cCY + 68))
        }
        .frame(maxWidth: 440)
        .frame(height: 184)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Diagram showing a family laptop hosting the card table directly for phones and iPads, with the cloud unplugged because no cloud server is needed.")
    }

    private static func cloudSilhouette(center: CGPoint, scale: CGFloat) -> Path {
        let cx = center.x, cy = center.y, s = scale
        var cloud = Path()
        cloud.move(to: CGPoint(x: cx - 18 * s, y: cy + 10 * s))
        cloud.addCurve(
            to: CGPoint(x: cx - 22 * s, y: cy - 6 * s),
            control1: CGPoint(x: cx - 28 * s, y: cy + 10 * s),
            control2: CGPoint(x: cx - 30 * s, y: cy - 4 * s)
        )
        cloud.addCurve(
            to: CGPoint(x: cx + 2 * s, y: cy - 16 * s),
            control1: CGPoint(x: cx - 18 * s, y: cy - 18 * s),
            control2: CGPoint(x: cx - 5 * s, y: cy - 21 * s)
        )
        cloud.addCurve(
            to: CGPoint(x: cx + 21 * s, y: cy - 4 * s),
            control1: CGPoint(x: cx + 10 * s, y: cy - 17 * s),
            control2: CGPoint(x: cx + 20 * s, y: cy - 12 * s)
        )
        cloud.addCurve(
            to: CGPoint(x: cx + 18 * s, y: cy + 10 * s),
            control1: CGPoint(x: cx + 28 * s, y: cy - 2 * s),
            control2: CGPoint(x: cx + 28 * s, y: cy + 10 * s)
        )
        cloud.closeSubpath()
        return cloud
    }

    private static func drawUnpluggedGap(in ctx: inout GraphicsContext, center: CGPoint, color: Color) {
        var p = Path()
        p.move(to: CGPoint(x: center.x, y: center.y - 16))
        p.addLine(to: CGPoint(x: center.x, y: center.y - 8))
        p.move(to: CGPoint(x: center.x - 5, y: center.y - 8))
        p.addLine(to: CGPoint(x: center.x + 5, y: center.y - 8))
        p.move(to: CGPoint(x: center.x - 2.6, y: center.y - 8))
        p.addLine(to: CGPoint(x: center.x - 2.6, y: center.y - 3))
        p.move(to: CGPoint(x: center.x + 2.6, y: center.y - 8))
        p.addLine(to: CGPoint(x: center.x + 2.6, y: center.y - 3))
        p.move(to: CGPoint(x: center.x - 5, y: center.y + 5))
        p.addLine(to: CGPoint(x: center.x + 5, y: center.y + 5))
        p.move(to: CGPoint(x: center.x, y: center.y + 5))
        p.addLine(to: CGPoint(x: center.x, y: center.y + 12))
        ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
    }
}
