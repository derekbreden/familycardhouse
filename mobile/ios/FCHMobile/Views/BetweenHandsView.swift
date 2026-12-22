import SwiftUI
import CoreGraphics

// MARK: - Cached House Deck & Nerts Card-Back Rasterizer (60fps Canvas Blit)

@MainActor
private enum DeckBackTextureCache {
    private static var images: [String: CGImage] = [:]

    private static let nertsFallbackPalettes: [(fill: CGColor, accent: CGColor)] = [
        (cgColor(122, 30, 38), cgColor(255, 223, 155)),   // crimson
        (cgColor(24, 52, 98), cgColor(255, 223, 155)),    // navy
        (cgColor(22, 82, 62), cgColor(255, 223, 155)),    // forest
        (cgColor(168, 114, 34), cgColor(58, 30, 8)),      // amber
        (cgColor(90, 35, 94), cgColor(255, 223, 155)),    // plum
        (cgColor(20, 88, 102), cgColor(255, 223, 155)),   // teal
        (cgColor(140, 59, 32), cgColor(255, 223, 155)),   // copper
        (cgColor(56, 72, 90), cgColor(255, 223, 155)),    // slate
    ]

    private static func cgColor(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: a)
    }

    static func image(deckBackIndex: Int?, cardWidth: CGFloat, displayScale: CGFloat) -> CGImage? {
        let scale = max(2.0, min(3.0, displayScale))
        let page: Int
        if let idx = deckBackIndex {
            let safeIdx = ((idx % 8) + 8) % 8
            page = 163 + safeIdx
        } else {
            page = cardWidth < 46 ? 162 : 161
        }

        let pw = max(64, Int(ceil(cardWidth * scale)))
        let ph = max(90, Int(ceil(cardWidth * 1.404 * scale)))
        let key = "\(page)-\(pw)x\(ph)"
        if let cached = images[key] {
            return cached
        }

        guard let ctx = CGContext(
            data: nil,
            width: pw,
            height: ph,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let rect = CGRect(x: 0, y: 0, width: CGFloat(pw), height: CGFloat(ph))
        let radius = CGFloat(pw) * 0.08
        let clipPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.addPath(clipPath)
        ctx.clip()

        ctx.setFillColor(cgColor(252, 249, 242))
        ctx.fill(rect)

        if let art = PlayingCardPrint.deck?.page(at: page) {
            ctx.saveGState()
            let media = art.getBoxRect(.mediaBox)
            ctx.scaleBy(x: rect.width / media.width, y: rect.height / media.height)
            ctx.drawPDFPage(art)
            ctx.restoreGState()
        } else {
            drawFallbackWovenBack(in: ctx, rect: rect, deckBackIndex: deckBackIndex)
        }

        if let made = ctx.makeImage() {
            if images.count > 32 {
                images.removeAll(keepingCapacity: true)
            }
            images[key] = made
            return made
        }
        return nil
    }

    private static func drawFallbackWovenBack(in ctx: CGContext, rect: CGRect, deckBackIndex: Int?) {
        let inset = rect.width * 0.075
        let inner = rect.insetBy(dx: inset, dy: inset)
        let innerRadius = rect.width * 0.045
        let palette: (fill: CGColor, accent: CGColor)
        if let idx = deckBackIndex {
            let safeIdx = ((idx % 8) + 8) % 8
            palette = nertsFallbackPalettes[safeIdx]
        } else {
            palette = (cgColor(186, 48, 43), cgColor(255, 223, 155))
        }

        ctx.saveGState()
        let innerPath = CGPath(roundedRect: inner, cornerWidth: innerRadius, cornerHeight: innerRadius, transform: nil)
        ctx.addPath(innerPath)
        ctx.setFillColor(palette.fill)
        ctx.fillPath()

        ctx.addPath(innerPath)
        ctx.clip()

        // Woven House Deck diamond lattice
        let step = max(6, rect.width * 0.14)
        ctx.setStrokeColor(palette.accent.copy(alpha: 0.42) ?? palette.accent)
        ctx.setLineWidth(max(1.0, rect.width * 0.012))
        var x = inner.minX - inner.height
        while x < inner.maxX + inner.height {
            ctx.move(to: CGPoint(x: x, y: inner.minY))
            ctx.addLine(to: CGPoint(x: x + inner.height, y: inner.maxY))
            ctx.move(to: CGPoint(x: x + inner.height, y: inner.minY))
            ctx.addLine(to: CGPoint(x: x, y: inner.maxY))
            x += step
        }
        ctx.strokePath()

        // Inner gold/cream double frame
        let frameInset = inner.insetBy(dx: rect.width * 0.045, dy: rect.width * 0.045)
        let framePath = CGPath(roundedRect: frameInset, cornerWidth: innerRadius * 0.6, cornerHeight: innerRadius * 0.6, transform: nil)
        ctx.addPath(framePath)
        ctx.setStrokeColor(palette.accent)
        ctx.setLineWidth(max(1.2, rect.width * 0.018))
        ctx.strokePath()

        // Central House medallion + heart
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let medR = rect.width * 0.17
        ctx.setFillColor(palette.accent)
        ctx.fillEllipse(in: CGRect(x: center.x - medR, y: center.y - medR, width: medR * 2, height: medR * 2))

        let hs = medR * 0.52
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y - hs * 0.05)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: 0, y: -hs * 0.92))
        ctx.addCurve(to: CGPoint(x: -hs, y: hs * 0.34),
                     control1: CGPoint(x: -hs * 0.25, y: -hs * 0.58),
                     control2: CGPoint(x: -hs, y: -hs * 0.20))
        ctx.addCurve(to: CGPoint(x: 0, y: hs * 0.56),
                     control1: CGPoint(x: -hs, y: hs * 0.96),
                     control2: CGPoint(x: -hs * 0.28, y: hs * 1.04))
        ctx.addCurve(to: CGPoint(x: hs, y: hs * 0.34),
                     control1: CGPoint(x: hs * 0.28, y: hs * 1.04),
                     control2: CGPoint(x: hs, y: hs * 0.96))
        ctx.addCurve(to: CGPoint(x: 0, y: -hs * 0.92),
                     control1: CGPoint(x: hs, y: -hs * 0.20),
                     control2: CGPoint(x: hs * 0.25, y: -hs * 0.58))
        ctx.closePath()
        ctx.setFillColor(palette.fill)
        ctx.fillPath()
        ctx.restoreGState()
        ctx.restoreGState()
    }
}

// MARK: - 1. KingOfHeartsTuckBoxView

/// Illustrated open Family Card House tuck box matching the authentic House Deck artwork.
/// When `doubleTake` is enabled (and Reduced Motion is off), pressing or shuffling the nearby deck
/// smoothly animates Grandpa's eyebrows lifting and eyes widening playfully behind his glasses
/// as he glances over toward the cards, then softens back into his warm resting smile on release.
struct KingOfHeartsTuckBoxView: View {
    var isShuffling: Bool = false
    var isPressing: Bool = false
    var doubleTake: Bool = true
    var width: CGFloat = 112

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var targetReaction: Double {
        guard doubleTake, !reduceMotion else { return 0 }
        return (isPressing || isShuffling) ? 1.0 : 0.0
    }

    private var totalHeight: CGFloat {
        width * 1.56
    }

    var body: some View {
        KingOfHeartsTuckBoxCanvas(reaction: targetReaction, boxWidth: width)
            .frame(width: width, height: totalHeight)
            .animation(
                reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.76),
                value: targetReaction
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Family Card House King of Hearts deck box")
            .accessibilityValue(
                targetReaction > 0.5 ? "Glancing over at the shuffling deck" : ""
            )
    }
}

private struct KingOfHeartsTuckBoxCanvas: View, Animatable {
    var reaction: Double
    let boxWidth: CGFloat

    nonisolated var animatableData: Double {
        get { reaction }
        set { reaction = newValue }
    }

    // Palette aligned with HousePalette & site/illustrations/king.svg
    private static let linenTop = Color(red: 1.0, green: 247.0 / 255.0, blue: 228.0 / 255.0)
    private static let linenStock = HousePalette.brandCreamText // #FFF5DF
    private static let linenWarm = Color(red: 246.0 / 255.0, green: 233.0 / 255.0, blue: 204.0 / 255.0)
    private static let linenSpine = Color(red: 224.0 / 255.0, green: 207.0 / 255.0, blue: 173.0 / 255.0)
    private static let linenCrease = Color(red: 194.0 / 255.0, green: 173.0 / 255.0, blue: 136.0 / 255.0)
    private static let interiorCrimson = Color(red: 146.0 / 255.0, green: 30.0 / 255.0, blue: 34.0 / 255.0)
    private static let notchCrimson = Color(red: 179.0 / 255.0, green: 42.0 / 255.0, blue: 40.0 / 255.0)
    private static let inkTeal = HousePalette.brandInk // #092F35
    private static let bannerGreen = HousePalette.brandFelt // #0A4141
    private static let bannerGreenGlow = HousePalette.brandFeltGlow // #11554D

    // King of Hearts portrait inks (1:1 with site/illustrations/king.svg)
    private static let plaidBase = Color(red: 17.0 / 255.0, green: 84.0 / 255.0, blue: 79.0 / 255.0)
    private static let plaidMid = Color(red: 40.0 / 255.0, green: 126.0 / 255.0, blue: 115.0 / 255.0)
    private static let plaidLight = Color(red: 69.0 / 255.0, green: 150.0 / 255.0, blue: 137.0 / 255.0)
    private static let plaidGold = Color(red: 231.0 / 255.0, green: 189.0 / 255.0, blue: 114.0 / 255.0)
    private static let lapelMint = Color(red: 131.0 / 255.0, green: 200.0 / 255.0, blue: 179.0 / 255.0)
    private static let beardShade = Color(red: 162.0 / 255.0, green: 201.0 / 255.0, blue: 187.0 / 255.0)
    private static let skinPeach = Color(red: 1.0, green: 198.0 / 255.0, blue: 136.0 / 255.0)
    private static let skinNeck = Color(red: 1.0, green: 203.0 / 255.0, blue: 145.0 / 255.0)
    private static let skinShade = Color(red: 242.0 / 255.0, green: 151.0 / 255.0, blue: 89.0 / 255.0)
    private static let cheekBlush = Color(red: 243.0 / 255.0, green: 131.0 / 255.0, blue: 89.0 / 255.0)
    private static let mouthWarm = Color(red: 241.0 / 255.0, green: 122.0 / 255.0, blue: 92.0 / 255.0)
    private static let crownGold = Color(red: 1.0, green: 189.0 / 255.0, blue: 69.0 / 255.0)
    private static let crownBand = Color(red: 1.0, green: 207.0 / 255.0, blue: 92.0 / 255.0)
    private static let crownShade = Color(red: 249.0 / 255.0, green: 149.0 / 255.0, blue: 53.0 / 255.0)
    private static let crownJewel = Color(red: 216.0 / 255.0, green: 74.0 / 255.0, blue: 46.0 / 255.0)
    private static let vestGold = Color(red: 249.0 / 255.0, green: 185.0 / 255.0, blue: 80.0 / 255.0)
    private static let tieRed = Color(red: 227.0 / 255.0, green: 57.0 / 255.0, blue: 46.0 / 255.0)
    private static let miniBackRed = HousePalette.brandHeartRed // #DC3C2D
    private static let miniBackGold = Color(red: 1.0, green: 223.0 / 255.0, blue: 155.0 / 255.0)

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let flapH = w * 0.145
            let spineDepth = max(2.2, w * 0.032)
            let frontW = w - spineDepth
            let frontRect = CGRect(x: 0, y: flapH, width: frontW, height: size.height - flapH - max(2, w * 0.02))
            let cornerR = max(5, frontW * 0.068)
            let notchR = frontW * 0.155
            let notchCenterX = frontRect.midX

            // 1. Soft grounded felt shadow under the tuck box
            ctx.drawLayer { shadowCtx in
                let shadowRect = frontRect.offsetBy(dx: spineDepth * 0.55, dy: max(3, w * 0.035))
                let shadowPath = Path(roundedRect: shadowRect, cornerRadius: cornerR, style: .continuous)
                shadowCtx.addFilter(.shadow(color: Color.black.opacity(0.46), radius: max(4, w * 0.06), x: 1, y: 3))
                shadowCtx.fill(shadowPath, with: .color(Color.black.opacity(0.28)))
            }

            // 2. Open rounded top flap peeking above the tuck box
            drawOpenTopFlap(in: &ctx, frontRect: frontRect, flapH: flapH, cornerR: cornerR)

            // 3. Subtle 3D right cardboard box spine
            let spineRect = CGRect(
                x: frontRect.maxX - cornerR * 0.45,
                y: frontRect.minY + 1.5,
                width: spineDepth + cornerR * 0.45,
                height: frontRect.height - 2.0
            )
            let spinePath = Path(roundedRect: spineRect, cornerRadius: cornerR * 0.72, style: .continuous)
            ctx.fill(
                spinePath,
                with: .linearGradient(
                    Gradient(colors: [Self.linenSpine, Self.linenCrease.opacity(0.85)]),
                    startPoint: CGPoint(x: spineRect.minX, y: spineRect.minY),
                    endPoint: CGPoint(x: spineRect.maxX, y: spineRect.maxY)
                )
            )
            ctx.stroke(spinePath, with: .color(Self.inkTeal.opacity(0.24)), lineWidth: 0.75)

            // 4. Notched crimson interior crescent behind top thumb cutout
            let cavityPath = Path { p in
                p.move(to: CGPoint(x: notchCenterX - notchR - 0.5, y: frontRect.minY))
                p.addLine(to: CGPoint(x: notchCenterX + notchR + 0.5, y: frontRect.minY))
                p.addArc(
                    center: CGPoint(x: notchCenterX, y: frontRect.minY),
                    radius: notchR + 0.5,
                    startAngle: .degrees(0),
                    endAngle: .degrees(180),
                    clockwise: false
                )
                p.closeSubpath()
            }
            ctx.fill(
                cavityPath,
                with: .linearGradient(
                    Gradient(colors: [Self.interiorCrimson, Self.notchCrimson]),
                    startPoint: CGPoint(x: notchCenterX, y: frontRect.minY),
                    endPoint: CGPoint(x: notchCenterX, y: frontRect.minY + notchR)
                )
            )
            // Subtle inner deck-top sheen inside the crescent
            var deckTopArc = Path()
            deckTopArc.move(to: CGPoint(x: notchCenterX - notchR * 0.82, y: frontRect.minY + max(1.6, notchR * 0.14)))
            deckTopArc.addLine(to: CGPoint(x: notchCenterX + notchR * 0.82, y: frontRect.minY + max(1.6, notchR * 0.14)))
            ctx.stroke(deckTopArc, with: .color(HousePalette.brandWarmGold.opacity(0.55)), lineWidth: max(0.75, w * 0.01))

            // 5. Cream linen front body with notched top crescent thumb cutout
            let boxFrontPath = notchedTuckBoxPath(in: frontRect, cornerRadius: cornerR, notchRadius: notchR)
            ctx.fill(
                boxFrontPath,
                with: .linearGradient(
                    Gradient(colors: [Self.linenTop, Self.linenStock, Self.linenWarm]),
                    startPoint: CGPoint(x: frontRect.minX, y: frontRect.minY),
                    endPoint: CGPoint(x: frontRect.maxX, y: frontRect.maxY)
                )
            )

            // Subtle linen stock weave inside front face
            ctx.drawLayer { layer in
                layer.clip(to: boxFrontPath)
                let weaveStep = max(3.5, frontW * 0.042)
                var weave = Path()
                var y = frontRect.minY + weaveStep
                while y < frontRect.maxY {
                    weave.move(to: CGPoint(x: frontRect.minX, y: y))
                    weave.addLine(to: CGPoint(x: frontRect.maxX, y: y))
                    y += weaveStep
                }
                layer.stroke(weave, with: .color(Self.linenCrease.opacity(0.11)), lineWidth: 0.45)

                // Soft crescent shadow lip along the thumb cutout
                var lip = Path()
                lip.addArc(
                    center: CGPoint(x: notchCenterX, y: frontRect.minY),
                    radius: notchR + 0.5,
                    startAngle: .degrees(8),
                    endAngle: .degrees(172),
                    clockwise: false
                )
                layer.stroke(lip, with: .color(Self.interiorCrimson.opacity(0.32)), lineWidth: max(1.0, w * 0.014))
            }

            // 6. Portrait + Banner clipped cleanly inside the inner frame
            let outerInset = max(2.4, frontW * 0.036)
            let innerInset = outerInset + max(2.0, frontW * 0.028)
            let outerFrameRect = frontRect.insetBy(dx: outerInset, dy: outerInset)
            let innerFrameRect = frontRect.insetBy(dx: innerInset, dy: innerInset)

            let bannerHeight = max(14, innerFrameRect.height * 0.145)
            let bannerRect = CGRect(
                x: innerFrameRect.minX,
                y: innerFrameRect.maxY - bannerHeight,
                width: innerFrameRect.width,
                height: bannerHeight
            )
            let portraitRect = CGRect(
                x: innerFrameRect.minX,
                y: innerFrameRect.minY,
                width: innerFrameRect.width,
                height: innerFrameRect.height - bannerHeight
            )

            // Draw authentic Grandpa King of Hearts portrait inside portrait window
            ctx.drawLayer { pCtx in
                let portraitClip = notchedTuckBoxPath(
                    in: CGRect(x: innerFrameRect.minX, y: innerFrameRect.minY, width: innerFrameRect.width, height: portraitRect.height + 2),
                    cornerRadius: max(2.5, cornerR * 0.5),
                    notchCenterY: frontRect.minY,
                    notchRadius: notchR + innerInset
                )
                pCtx.clip(to: portraitClip)
                drawKingOfHeartsPortrait(in: &pCtx, rect: portraitRect, reaction: reaction)
            }

            // 7. Top-left K + Heart index
            drawCornerIndex(in: &ctx, innerFrameRect: innerFrameRect, frontWidth: frontW)

            // 8. Forest-green "Family Card House" banner across bottom
            drawBottomBanner(in: &ctx, bannerRect: bannerRect, innerRadius: max(2.5, cornerR * 0.45))

            // 9. Double red & gold framing border tracing concentrically around the box and crescent cutout
            let outerBorder = notchedTuckBoxPath(
                in: outerFrameRect,
                cornerRadius: max(3.5, cornerR - outerInset * 0.55),
                notchCenterY: frontRect.minY,
                notchRadius: notchR + outerInset
            )
            let innerBorder = notchedTuckBoxPath(
                in: innerFrameRect,
                cornerRadius: max(2.5, cornerR - innerInset * 0.55),
                notchCenterY: frontRect.minY,
                notchRadius: notchR + innerInset
            )
            ctx.stroke(outerBorder, with: .color(HousePalette.brandCrimson), lineWidth: max(1.15, frontW * 0.0145))
            ctx.stroke(innerBorder, with: .color(HousePalette.brandWarmGold), lineWidth: max(0.8, frontW * 0.0095))

            // Crisp outer edge hairline
            ctx.stroke(boxFrontPath, with: .color(Self.inkTeal.opacity(0.28)), lineWidth: 0.85)
        }
    }

    private func drawOpenTopFlap(in ctx: inout GraphicsContext, frontRect: CGRect, flapH: CGFloat, cornerR: CGFloat) {
        let flapInset = frontRect.width * 0.105
        let leftX = frontRect.minX + flapInset
        let rightX = frontRect.maxX - flapInset
        let baseY = frontRect.minY + 1.5
        let topY = max(1.0, frontRect.minY - flapH)
        let shoulderR = min(flapH * 0.78, (rightX - leftX) * 0.22)

        var flap = Path()
        flap.move(to: CGPoint(x: leftX, y: baseY))
        flap.addLine(to: CGPoint(x: leftX + frontRect.width * 0.035, y: topY + shoulderR))
        flap.addQuadCurve(
            to: CGPoint(x: leftX + frontRect.width * 0.035 + shoulderR, y: topY),
            control: CGPoint(x: leftX + frontRect.width * 0.035, y: topY)
        )
        flap.addLine(to: CGPoint(x: rightX - frontRect.width * 0.035 - shoulderR, y: topY))
        flap.addQuadCurve(
            to: CGPoint(x: rightX - frontRect.width * 0.035, y: topY + shoulderR),
            control: CGPoint(x: rightX - frontRect.width * 0.035, y: topY)
        )
        flap.addLine(to: CGPoint(x: rightX, y: baseY))
        flap.closeSubpath()

        ctx.fill(
            flap,
            with: .linearGradient(
                Gradient(colors: [Self.linenStock, Self.linenWarm, Self.linenSpine.opacity(0.92)]),
                startPoint: CGPoint(x: frontRect.midX, y: topY),
                endPoint: CGPoint(x: frontRect.midX, y: baseY)
            )
        )
        ctx.stroke(flap, with: .color(Self.inkTeal.opacity(0.26)), lineWidth: 0.8)

        // Inner crimson accent stitch peeking along the open flap
        var accent = Path()
        let aY = topY + flapH * 0.34
        accent.move(to: CGPoint(x: leftX + shoulderR * 0.85, y: aY))
        accent.addLine(to: CGPoint(x: rightX - shoulderR * 0.85, y: aY))
        ctx.stroke(accent, with: .color(HousePalette.brandCrimson.opacity(0.45)), lineWidth: 0.75)

        // Fold hinge crease line across the box top
        var crease = Path()
        crease.move(to: CGPoint(x: frontRect.minX + cornerR * 0.5, y: frontRect.minY + 0.5))
        crease.addLine(to: CGPoint(x: frontRect.maxX - cornerR * 0.5, y: frontRect.minY + 0.5))
        ctx.stroke(crease, with: .color(Self.linenCrease.opacity(0.75)), lineWidth: 0.8)
    }

    private func notchedTuckBoxPath(
        in rect: CGRect,
        cornerRadius r: CGFloat,
        notchCenterY: CGFloat? = nil,
        notchRadius nr: CGFloat
    ) -> Path {
        let cr = min(r, rect.width * 0.25, rect.height * 0.25)
        let cy = notchCenterY ?? rect.minY
        let dy = max(0, rect.minY - cy)
        let effectiveNR = min(nr, rect.width * 0.34)
        let cx = rect.midX

        var p = Path()
        p.move(to: CGPoint(x: rect.minX + cr, y: rect.minY))
        if effectiveNR > dy + 1 {
            let dx = sqrt(max(0, effectiveNR * effectiveNR - dy * dy))
            let alphaDeg = Double(asin(min(1, dy / effectiveNR))) * 180.0 / .pi
            p.addLine(to: CGPoint(x: cx - dx, y: rect.minY))
            p.addArc(
                center: CGPoint(x: cx, y: cy),
                radius: effectiveNR,
                startAngle: .degrees(180.0 - alphaDeg),
                endAngle: .degrees(alphaDeg),
                clockwise: true
            )
        }
        p.addLine(to: CGPoint(x: rect.maxX - cr, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + cr), control: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - cr))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - cr, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + cr, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - cr), control: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + cr))
        p.addQuadCurve(to: CGPoint(x: rect.minX + cr, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        p.closeSubpath()
        return p
    }

    private func drawCornerIndex(in ctx: inout GraphicsContext, innerFrameRect: CGRect, frontWidth: CGFloat) {
        let padX = max(3.5, frontWidth * 0.048)
        let padY = max(3.0, frontWidth * 0.042)
        let kFontSize = max(11, frontWidth * 0.145)
        let kText = ctx.resolve(
            Text("K")
                .font(.system(size: kFontSize, weight: .bold, design: .serif))
                .foregroundStyle(HousePalette.brandHeartRed)
        )
        let originX = innerFrameRect.minX + padX + kFontSize * 0.36
        let originY = innerFrameRect.minY + padY + kFontSize * 0.45
        ctx.draw(kText, at: CGPoint(x: originX, y: originY), anchor: .center)

        // Crisp crimson heart pip beneath K
        let hs = kFontSize * 0.34
        let heartCenter = CGPoint(x: originX, y: originY + kFontSize * 0.72)
        let heart = heartPath(center: heartCenter, scale: hs)
        ctx.fill(heart, with: .color(HousePalette.brandHeartRed))
    }

    private func drawBottomBanner(in ctx: inout GraphicsContext, bannerRect: CGRect, innerRadius: CGFloat) {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 0,
            bottomLeadingRadius: innerRadius,
            bottomTrailingRadius: innerRadius,
            topTrailingRadius: 0,
            style: .continuous
        )
        let path = shape.path(in: bannerRect)
        ctx.fill(
            path,
            with: .linearGradient(
                Gradient(colors: [Self.bannerGreenGlow, Self.bannerGreen]),
                startPoint: CGPoint(x: bannerRect.midX, y: bannerRect.minY),
                endPoint: CGPoint(x: bannerRect.midX, y: bannerRect.maxY)
            )
        )

        // Gold top rule separating portrait from forest-green house banner
        var rule = Path()
        rule.move(to: CGPoint(x: bannerRect.minX, y: bannerRect.minY + 0.5))
        rule.addLine(to: CGPoint(x: bannerRect.maxX, y: bannerRect.minY + 0.5))
        ctx.stroke(rule, with: .color(HousePalette.brandWarmGold), lineWidth: max(0.9, bannerRect.height * 0.06))

        let baseFontSize = max(5.2, min(11.5, bannerRect.width * 0.094))
        let label = ctx.resolve(
            Text("Family Card House")
                .font(.system(size: baseFontSize, weight: .semibold, design: .serif))
                .foregroundStyle(Self.linenStock)
        )
        let measured = label.measure(in: CGSize(width: 400, height: bannerRect.height))
        let maxTextW = max(20, bannerRect.width - max(5.0, bannerRect.width * 0.09))
        let fitScale = measured.width > maxTextW ? (maxTextW / measured.width) : 1.0
        ctx.drawLayer { textCtx in
            textCtx.translateBy(x: bannerRect.midX, y: bannerRect.midY + 0.4)
            if fitScale < 1.0 {
                textCtx.scaleBy(x: fitScale, y: fitScale)
            }
            textCtx.draw(label, at: .zero, anchor: .center)
        }
    }

    // MARK: - Authentic King of Hearts Grandpa Portrait (Normalized 360×440 Space)

    private func drawKingOfHeartsPortrait(in ctx: inout GraphicsContext, rect: CGRect, reaction: Double) {
        // Fit the 360x440 portrait cleanly inside portraitRect, framed slightly right of the K index
        let scale = min(rect.width / 332.0, rect.height / 428.0)
        let originX = rect.midX - (180.0 * scale)
        let originY = rect.minY + (rect.height - 442.0 * scale) * 0.35

        ctx.drawLayer { pCtx in
            pCtx.translateBy(x: originX, y: originY)
            pCtx.scaleBy(x: scale, y: scale)

            let outline = StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round)

            // Head & torso group (matches site/illustrations/king.svg transform="translate(46 37) scale(0.88)")
            pCtx.drawLayer { fig in
                fig.translateBy(x: 42, y: 26)
                fig.scaleBy(x: 0.88, y: 0.88)

                // Dark coat base
                var coat = Path()
                coat.move(to: CGPoint(x: -48, y: 520))
                coat.addLine(to: CGPoint(x: 9, y: 405))
                coat.addQuadCurve(to: CGPoint(x: 105, y: 324), control: CGPoint(x: 18, y: 348))
                coat.addLine(to: CGPoint(x: 181, y: 339))
                coat.addLine(to: CGPoint(x: 278, y: 441))
                coat.addLine(to: CGPoint(x: 300, y: 530))
                coat.closeSubpath()
                fig.fill(coat, with: .color(Self.inkTeal))
                fig.stroke(coat, with: .color(Self.inkTeal), style: outline)

                // Gold vest
                var vest = Path()
                vest.move(to: CGPoint(x: 34, y: 531))
                vest.addQuadCurve(to: CGPoint(x: 130, y: 325), control: CGPoint(x: 45, y: 374))
                vest.addLine(to: CGPoint(x: 209, y: 362))
                vest.addLine(to: CGPoint(x: 277, y: 535))
                vest.closeSubpath()
                fig.fill(vest, with: .color(Self.vestGold))
                fig.stroke(vest, with: .color(Self.inkTeal), style: outline)

                // Crimson tie
                var tie = Path()
                tie.move(to: CGPoint(x: 141, y: 347))
                tie.addLine(to: CGPoint(x: 217, y: 378))
                tie.addLine(to: CGPoint(x: 189, y: 538))
                tie.addLine(to: CGPoint(x: 87, y: 502))
                tie.closeSubpath()
                fig.fill(tie, with: .color(Self.tieRed))
                fig.stroke(tie, with: .color(Self.inkTeal), style: outline)

                // Neck
                var neck = Path()
                neck.move(to: CGPoint(x: 92, y: 271))
                neck.addLine(to: CGPoint(x: 90, y: 341))
                neck.addLine(to: CGPoint(x: 181, y: 400))
                neck.addLine(to: CGPoint(x: 196, y: 274))
                neck.closeSubpath()
                fig.fill(neck, with: .color(Self.skinNeck))
                fig.stroke(neck, with: .color(Self.inkTeal), style: outline)

                // Cream shirt collar
                var collar = Path()
                collar.move(to: CGPoint(x: 84, y: 307))
                collar.addQuadCurve(to: CGPoint(x: 184, y: 369), control: CGPoint(x: 75, y: 333))
                collar.addLine(to: CGPoint(x: 162, y: 407))
                collar.addLine(to: CGPoint(x: 61, y: 330))
                collar.closeSubpath()
                fig.fill(collar, with: .color(Self.linenStock))
                fig.stroke(collar, with: .color(Self.inkTeal), style: outline)

                // Signature Grandpa plaid left shoulder
                var shoulder = Path()
                shoulder.move(to: CGPoint(x: 80, y: 309))
                shoulder.addLine(to: CGPoint(x: 161, y: 417))
                shoulder.addLine(to: CGPoint(x: 121, y: 518))
                shoulder.addLine(to: CGPoint(x: -48, y: 521))
                shoulder.addQuadCurve(to: CGPoint(x: 27, y: 352), control: CGPoint(x: -36, y: 392))
                shoulder.addQuadCurve(to: CGPoint(x: 80, y: 309), control: CGPoint(x: 46, y: 327))
                shoulder.closeSubpath()
                drawPlaidShoulder(in: &fig, path: shoulder)
                fig.stroke(shoulder, with: .color(Self.inkTeal), style: outline)

                // Mint plaid lapel
                var lapel = Path()
                lapel.move(to: CGPoint(x: 62, y: 316))
                lapel.addLine(to: CGPoint(x: 82, y: 302))
                lapel.addLine(to: CGPoint(x: 159, y: 409))
                lapel.addLine(to: CGPoint(x: 91, y: 373))
                lapel.addLine(to: CGPoint(x: 93, y: 351))
                lapel.addLine(to: CGPoint(x: 69, y: 349))
                lapel.closeSubpath()
                fig.fill(lapel, with: .color(Self.lapelMint))
                fig.stroke(lapel, with: .color(Self.inkTeal), style: outline)

                // Back white hair fluff
                var backHair = Path()
                backHair.move(to: CGPoint(x: 86, y: 120))
                backHair.addQuadCurve(to: CGPoint(x: 52, y: 193), control: CGPoint(x: 14, y: 142))
                backHair.addQuadCurve(to: CGPoint(x: 44, y: 237), control: CGPoint(x: 16, y: 206))
                backHair.addQuadCurve(to: CGPoint(x: 47, y: 275), control: CGPoint(x: 25, y: 258))
                backHair.addQuadCurve(to: CGPoint(x: 86, y: 302), control: CGPoint(x: 43, y: 300))
                backHair.addLine(to: CGPoint(x: 117, y: 280))
                backHair.addLine(to: CGPoint(x: 143, y: 131))
                backHair.closeSubpath()
                fig.fill(backHair, with: .color(Self.linenStock))
                fig.stroke(backHair, with: .color(Self.inkTeal), style: outline)

                var backHairShade = Path()
                backHairShade.move(to: CGPoint(x: 85, y: 182))
                backHairShade.addQuadCurve(to: CGPoint(x: 60, y: 216), control: CGPoint(x: 54, y: 195))
                backHairShade.addQuadCurve(to: CGPoint(x: 66, y: 250), control: CGPoint(x: 38, y: 231))
                backHairShade.addQuadCurve(to: CGPoint(x: 86, y: 292), control: CGPoint(x: 45, y: 275))
                backHairShade.addLine(to: CGPoint(x: 106, y: 265))
                backHairShade.closeSubpath()
                fig.fill(backHairShade, with: .color(Self.beardShade))

                // Warm peach head silhouette
                var head = Path()
                head.move(to: CGPoint(x: 95, y: 139))
                head.addQuadCurve(to: CGPoint(x: 219, y: 108), control: CGPoint(x: 141, y: 89))
                head.addCurve(to: CGPoint(x: 259, y: 190), control1: CGPoint(x: 250, y: 117), control2: CGPoint(x: 261, y: 161))
                head.addQuadCurve(to: CGPoint(x: 285, y: 214), control: CGPoint(x: 266, y: 208))
                head.addCurve(to: CGPoint(x: 267, y: 242), control1: CGPoint(x: 306, y: 225), control2: CGPoint(x: 287, y: 247))
                head.addCurve(to: CGPoint(x: 180, y: 330), control1: CGPoint(x: 269, y: 300), control2: CGPoint(x: 240, y: 333))
                head.addLine(to: CGPoint(x: 103, y: 292))
                head.addQuadCurve(to: CGPoint(x: 75, y: 221), control: CGPoint(x: 78, y: 272))
                head.addQuadCurve(to: CGPoint(x: 95, y: 139), control: CGPoint(x: 54, y: 164))
                head.closeSubpath()
                fig.fill(head, with: .color(Self.skinPeach))

                var foreheadShade = Path()
                foreheadShade.move(to: CGPoint(x: 115, y: 151))
                foreheadShade.addLine(to: CGPoint(x: 117, y: 215))
                foreheadShade.addQuadCurve(to: CGPoint(x: 186, y: 134), control: CGPoint(x: 175, y: 177))
                foreheadShade.addLine(to: CGPoint(x: 222, y: 115))
                foreheadShade.addLine(to: CGPoint(x: 100, y: 119))
                foreheadShade.addLine(to: CGPoint(x: 76, y: 179))
                foreheadShade.addLine(to: CGPoint(x: 91, y: 225))
                foreheadShade.closeSubpath()
                fig.drawLayer { headLayer in
                    headLayer.clip(to: head)
                    headLayer.fill(foreheadShade, with: .color(Self.skinShade))
                }
                fig.stroke(head, with: .color(Self.inkTeal), style: outline)

                // Front white swept hair
                var frontHair = Path()
                frontHair.move(to: CGPoint(x: 75, y: 209))
                frontHair.addCurve(to: CGPoint(x: 122, y: 110), control1: CGPoint(x: 34, y: 159), control2: CGPoint(x: 68, y: 115))
                frontHair.addLine(to: CGPoint(x: 222, y: 103))
                frontHair.addCurve(to: CGPoint(x: 121, y: 161), control1: CGPoint(x: 211, y: 141), control2: CGPoint(x: 163, y: 168))
                frontHair.addQuadCurve(to: CGPoint(x: 99, y: 228), control: CGPoint(x: 133, y: 193))
                frontHair.closeSubpath()
                fig.fill(frontHair, with: .color(Self.linenStock))
                fig.stroke(frontHair, with: .color(Self.inkTeal), style: outline)

                // Hairline details
                var hairLines = Path()
                hairLines.move(to: CGPoint(x: 63, y: 185))
                hairLines.addQuadCurve(to: CGPoint(x: 91, y: 182), control: CGPoint(x: 75, y: 193))
                hairLines.move(to: CGPoint(x: 162, y: 131))
                hairLines.addQuadCurve(to: CGPoint(x: 104, y: 146), control: CGPoint(x: 145, y: 146))
                fig.stroke(hairLines, with: .color(Self.inkTeal), style: StrokeStyle(lineWidth: 3.6, lineCap: .round))

                // Gold Crown (perks subtly on double-take)
                drawCrown(in: &fig, reaction: reaction)

                // Rosy cheek blush
                fig.fill(
                    Path(ellipseIn: CGRect(x: 132, y: 218, width: 50, height: 28)),
                    with: .color(Self.cheekBlush)
                )

                // Animated Eyebrows & Eyes behind Glasses (the warm double-take!)
                drawAnimatedEyesAndGlasses(in: &fig, reaction: reaction)

                // Fluffy white beard
                var beard = Path()
                beard.move(to: CGPoint(x: 271, y: 245))
                beard.addQuadCurve(to: CGPoint(x: 236, y: 356), control: CGPoint(x: 292, y: 335))
                beard.addQuadCurve(to: CGPoint(x: 211, y: 393), control: CGPoint(x: 237, y: 384))
                beard.addQuadCurve(to: CGPoint(x: 206, y: 373), control: CGPoint(x: 215, y: 378))
                beard.addQuadCurve(to: CGPoint(x: 152, y: 351), control: CGPoint(x: 164, y: 381))
                beard.addQuadCurve(to: CGPoint(x: 109, y: 313), control: CGPoint(x: 108, y: 351))
                beard.addQuadCurve(to: CGPoint(x: 80, y: 266), control: CGPoint(x: 71, y: 312))
                beard.addQuadCurve(to: CGPoint(x: 111, y: 213), control: CGPoint(x: 101, y: 234))
                beard.addCurve(to: CGPoint(x: 198, y: 251), control1: CGPoint(x: 115, y: 257), control2: CGPoint(x: 171, y: 265))
                beard.addLine(to: CGPoint(x: 245, y: 244))
                beard.closeSubpath()
                fig.fill(beard, with: .color(Self.linenStock))

                var beardShading = Path()
                beardShading.move(to: CGPoint(x: 97, y: 267))
                beardShading.addQuadCurve(to: CGPoint(x: 156, y: 275), control: CGPoint(x: 143, y: 269))
                beardShading.addQuadCurve(to: CGPoint(x: 209, y: 353), control: CGPoint(x: 147, y: 327))
                beardShading.addQuadCurve(to: CGPoint(x: 144, y: 322), control: CGPoint(x: 170, y: 351))
                beardShading.addLine(to: CGPoint(x: 155, y: 342))
                beardShading.addQuadCurve(to: CGPoint(x: 118, y: 302), control: CGPoint(x: 126, y: 339))
                beardShading.addQuadCurve(to: CGPoint(x: 97, y: 267), control: CGPoint(x: 91, y: 302))
                beardShading.closeSubpath()
                fig.fill(beardShading, with: .color(Self.beardShade))
                fig.stroke(beard, with: .color(Self.inkTeal), style: outline)

                // Joyful Grandpa smile
                var mouth = Path()
                mouth.move(to: CGPoint(x: 184, y: 273))
                mouth.addQuadCurve(to: CGPoint(x: 256, y: 269), control: CGPoint(x: 220, y: 316))
                mouth.addQuadCurve(to: CGPoint(x: 184, y: 273), control: CGPoint(x: 259, y: 356))
                mouth.closeSubpath()
                fig.fill(mouth, with: .color(Self.inkTeal))

                var tongue = Path()
                tongue.move(to: CGPoint(x: 217, y: 301))
                tongue.addQuadCurve(to: CGPoint(x: 234, y: 296), control: CGPoint(x: 223, y: 295))
                tongue.addQuadCurve(to: CGPoint(x: 248, y: 301), control: CGPoint(x: 245, y: 296))
                tongue.addQuadCurve(to: CGPoint(x: 217, y: 301), control: CGPoint(x: 236, y: 313))
                tongue.closeSubpath()
                fig.fill(tongue, with: .color(Self.mouthWarm))

                // Sweeping white mustache
                var mustache = Path()
                mustache.move(to: CGPoint(x: 239, y: 236))
                mustache.addCurve(to: CGPoint(x: 143, y: 251), control1: CGPoint(x: 200, y: 225), control2: CGPoint(x: 180, y: 263))
                mustache.addCurve(to: CGPoint(x: 242, y: 258), control1: CGPoint(x: 150, y: 293), control2: CGPoint(x: 214, y: 287))
                mustache.addQuadCurve(to: CGPoint(x: 283, y: 265), control: CGPoint(x: 257, y: 280))
                mustache.addQuadCurve(to: CGPoint(x: 293, y: 246), control: CGPoint(x: 294, y: 258))
                mustache.addQuadCurve(to: CGPoint(x: 262, y: 240), control: CGPoint(x: 282, y: 257))
                mustache.addLine(to: CGPoint(x: 251, y: 242))
                mustache.closeSubpath()
                fig.fill(mustache, with: .color(Self.linenStock))
                fig.stroke(mustache, with: .color(Self.inkTeal), style: outline)

                // Beard detail curls
                var beardCurls = Path()
                beardCurls.move(to: CGPoint(x: 167, y: 265))
                beardCurls.addQuadCurve(to: CGPoint(x: 202, y: 257), control: CGPoint(x: 185, y: 269))
                beardCurls.move(to: CGPoint(x: 181, y: 324))
                beardCurls.addQuadCurve(to: CGPoint(x: 219, y: 339), control: CGPoint(x: 194, y: 339))
                beardCurls.move(to: CGPoint(x: 237, y: 347))
                beardCurls.addQuadCurve(to: CGPoint(x: 254, y: 330), control: CGPoint(x: 252, y: 340))
                fig.stroke(beardCurls, with: .color(Self.inkTeal), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))

                // Ear
                var ear = Path()
                ear.move(to: CGPoint(x: 107, y: 217))
                ear.addCurve(to: CGPoint(x: 67, y: 236), control1: CGPoint(x: 93, y: 180), control2: CGPoint(x: 56, y: 199))
                ear.addQuadCurve(to: CGPoint(x: 104, y: 247), control: CGPoint(x: 76, y: 263))
                fig.fill(ear, with: .color(Self.skinPeach))
                fig.stroke(ear, with: .color(Self.inkTeal), style: outline)

                var earInner = Path()
                earInner.move(to: CGPoint(x: 81, y: 225))
                earInner.addQuadCurve(to: CGPoint(x: 96, y: 229), control: CGPoint(x: 84, y: 211))
                earInner.addLine(to: CGPoint(x: 89, y: 235))
                fig.stroke(earInner, with: .color(Self.inkTeal), style: StrokeStyle(lineWidth: 4.0, lineCap: .round, lineJoin: .round))
            }

            // Hand holding 3 fanned mini House Deck backs
            drawHandWithMiniCards(in: &pCtx)
        }
    }

    private func drawPlaidShoulder(in ctx: inout GraphicsContext, path: Path) {
        ctx.drawLayer { layer in
            layer.clip(to: path)
            layer.fill(path, with: .color(Self.plaidBase))

            layer.translateBy(x: 40, y: 400)
            layer.rotate(by: .degrees(22))

            let tile: CGFloat = 55
            for gx in stride(from: -220.0, through: 220.0, by: tile) {
                layer.fill(Path(CGRect(x: gx, y: -220, width: 15, height: 440)), with: .color(Self.plaidMid))
            }
            for gy in stride(from: -220.0, through: 220.0, by: tile) {
                layer.fill(Path(CGRect(x: -220, y: gy, width: 440, height: 15)), with: .color(Self.plaidMid))
            }
            for gx in stride(from: -220.0, through: 220.0, by: tile) {
                for gy in stride(from: -220.0, through: 220.0, by: tile) {
                    layer.fill(Path(CGRect(x: gx, y: gy, width: 15, height: 15)), with: .color(Self.plaidLight))
                }
            }
            var goldLines = Path()
            for g in stride(from: -220.0 + 35.0, through: 220.0, by: tile) {
                goldLines.move(to: CGPoint(x: g, y: -220))
                goldLines.addLine(to: CGPoint(x: g, y: 220))
                goldLines.move(to: CGPoint(x: -220, y: g))
                goldLines.addLine(to: CGPoint(x: 220, y: g))
            }
            layer.stroke(goldLines, with: .color(Self.plaidGold), lineWidth: 1.8)
        }
    }

    private func drawCrown(in ctx: inout GraphicsContext, reaction: Double) {
        let outline = StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round)
        ctx.drawLayer { cCtx in
            cCtx.translateBy(x: 150, y: 120 - CGFloat(reaction) * 2.5)
            cCtx.rotate(by: .degrees(-11.0 + reaction * 1.8))
            cCtx.translateBy(x: -150, y: -120)

            var body = Path()
            body.move(to: CGPoint(x: 65, y: 125))
            body.addLine(to: CGPoint(x: 67, y: 44))
            body.addLine(to: CGPoint(x: 107, y: 82))
            body.addLine(to: CGPoint(x: 143, y: 19))
            body.addLine(to: CGPoint(x: 186, y: 80))
            body.addLine(to: CGPoint(x: 238, y: 38))
            body.addLine(to: CGPoint(x: 229, y: 127))
            body.closeSubpath()
            cCtx.fill(body, with: .color(Self.crownGold))

            var facet = Path()
            facet.move(to: CGPoint(x: 73, y: 70))
            facet.addLine(to: CGPoint(x: 106, y: 93))
            facet.addLine(to: CGPoint(x: 84, y: 81))
            facet.addLine(to: CGPoint(x: 85, y: 103))
            facet.addLine(to: CGPoint(x: 69, y: 105))
            facet.closeSubpath()
            facet.move(to: CGPoint(x: 158, y: 97))
            facet.addLine(to: CGPoint(x: 188, y: 80))
            facet.addLine(to: CGPoint(x: 219, y: 62))
            facet.addLine(to: CGPoint(x: 193, y: 97))
            facet.closeSubpath()
            cCtx.fill(facet, with: .color(Self.crownShade))
            cCtx.stroke(body, with: .color(Self.inkTeal), style: outline)

            var jewel = Path()
            jewel.move(to: CGPoint(x: 132, y: 71))
            jewel.addLine(to: CGPoint(x: 144, y: 51))
            jewel.addLine(to: CGPoint(x: 157, y: 72))
            jewel.addLine(to: CGPoint(x: 145, y: 89))
            jewel.closeSubpath()
            cCtx.fill(jewel, with: .color(Self.crownJewel))
            cCtx.stroke(jewel, with: .color(Self.inkTeal), style: StrokeStyle(lineWidth: 4.0, lineJoin: .round))

            var band = Path()
            band.move(to: CGPoint(x: 60, y: 110))
            band.addQuadCurve(to: CGPoint(x: 234, y: 107), control: CGPoint(x: 141, y: 86))
            band.addLine(to: CGPoint(x: 234, y: 128))
            band.addQuadCurve(to: CGPoint(x: 63, y: 134), control: CGPoint(x: 145, y: 111))
            band.closeSubpath()
            cCtx.fill(band, with: .color(Self.crownBand))
            cCtx.stroke(band, with: .color(Self.inkTeal), style: outline)

            // Crown band studs
            var studs = Path()
            studs.move(to: CGPoint(x: 79, y: 118))
            studs.addQuadCurve(to: CGPoint(x: 223, y: 116), control: CGPoint(x: 141, y: 105))
            cCtx.stroke(studs, with: .color(Self.inkTeal), style: StrokeStyle(lineWidth: 7.5, lineCap: .round, dash: [0.4, 17]))

            // Three crown pearls
            for pt in [CGPoint(x: 67, y: 44), CGPoint(x: 143, y: 20), CGPoint(x: 238, y: 38)] {
                let circle = Path(ellipseIn: CGRect(x: pt.x - 7, y: pt.y - 7, width: 14, height: 14))
                cCtx.fill(circle, with: .color(Self.crownBand))
                cCtx.stroke(circle, with: .color(Self.inkTeal), style: outline)
            }
        }
    }

    private func drawAnimatedEyesAndGlasses(in ctx: inout GraphicsContext, reaction: Double) {
        let r = max(0, min(1, reaction))
        let browLift = CGFloat(r) * 12.5
        let browShiftX = CGFloat(r) * 2.0

        // 1. Bushy white eyebrows (lift playfully upward on double-take)
        ctx.drawLayer { bCtx in
            // Left eyebrow
            bCtx.drawLayer { lb in
                lb.translateBy(x: 185 + browShiftX, y: 170 - browLift)
                lb.rotate(by: .degrees(-5.5 * r))
                lb.translateBy(x: -185, y: -170)
                var leftBrow = Path()
                leftBrow.move(to: CGPoint(x: 161, y: 184))
                leftBrow.addQuadCurve(to: CGPoint(x: 206, y: 169), control: CGPoint(x: 178, y: 149))
                leftBrow.addQuadCurve(to: CGPoint(x: 200, y: 178), control: CGPoint(x: 212, y: 178))
                leftBrow.addQuadCurve(to: CGPoint(x: 161, y: 184), control: CGPoint(x: 187, y: 173))
                leftBrow.closeSubpath()
                lb.fill(leftBrow, with: .color(Self.linenStock))
                lb.stroke(leftBrow, with: .color(Self.inkTeal), style: StrokeStyle(lineWidth: 4.0, lineCap: .round, lineJoin: .round))
            }
            // Right eyebrow
            bCtx.drawLayer { rb in
                rb.translateBy(x: 250 + browShiftX * 0.8, y: 158 - browLift * 1.05)
                rb.rotate(by: .degrees(3.5 * r))
                rb.translateBy(x: -250, y: -158)
                var rightBrow = Path()
                rightBrow.move(to: CGPoint(x: 236, y: 162))
                rightBrow.addQuadCurve(to: CGPoint(x: 264, y: 167), control: CGPoint(x: 255, y: 142))
                rightBrow.addQuadCurve(to: CGPoint(x: 240, y: 169), control: CGPoint(x: 250, y: 162))
                rightBrow.closeSubpath()
                rb.fill(rightBrow, with: .color(Self.linenStock))
                rb.stroke(rightBrow, with: .color(Self.inkTeal), style: StrokeStyle(lineWidth: 4.0, lineCap: .round, lineJoin: .round))
            }
        }

        // 2. Eyes behind the glasses:
        // Resting happy crinkled arcs fade smoothly into bright wide glancing eyes!
        let squintAlpha = max(0, 1.0 - r * 2.4)
        if squintAlpha > 0.01 {
            var squintEyes = Path()
            squintEyes.move(to: CGPoint(x: 184, y: 204))
            squintEyes.addQuadCurve(to: CGPoint(x: 200, y: 199), control: CGPoint(x: 192, y: 188))
            squintEyes.move(to: CGPoint(x: 243, y: 191))
            squintEyes.addQuadCurve(to: CGPoint(x: 255, y: 189), control: CGPoint(x: 251, y: 178))
            ctx.stroke(
                squintEyes,
                with: .color(Self.inkTeal.opacity(squintAlpha)),
                style: StrokeStyle(lineWidth: 6.0, lineCap: .round, lineJoin: .round)
            )
        }

        let wideProgress = max(0, min(1, (r - 0.12) / 0.88))
        if wideProgress > 0.01 {
            // Left wide eye behind left lens (glancing right toward deck!)
            drawGlancingEye(
                in: &ctx,
                center: CGPoint(x: 194, y: 204),
                rx: 13.8,
                ry: 3.0 + CGFloat(wideProgress) * 11.2,
                pupilRadius: 5.8,
                glanceX: CGFloat(wideProgress) * 6.0,
                glanceY: -CGFloat(wideProgress) * 1.2,
                opacity: min(1, wideProgress * 1.6)
            )
            // Right wide eye behind right lens (glancing right toward deck!)
            drawGlancingEye(
                in: &ctx,
                center: CGPoint(x: 250, y: 194),
                rx: 11.5,
                ry: 2.6 + CGFloat(wideProgress) * 9.8,
                pupilRadius: 5.1,
                glanceX: CGFloat(wideProgress) * 4.8,
                glanceY: -CGFloat(wideProgress) * 1.2,
                opacity: min(1, wideProgress * 1.6)
            )
        }

        // 3. Grandpa's classic dark-rimmed oval glasses (drawn OVER the eyes!)
        var templeAndBridge = Path()
        templeAndBridge.move(to: CGPoint(x: 119, y: 220))
        templeAndBridge.addLine(to: CGPoint(x: 164, y: 210))
        templeAndBridge.move(to: CGPoint(x: 223, y: 202))
        templeAndBridge.addQuadCurve(to: CGPoint(x: 232, y: 199), control: CGPoint(x: 226, y: 195))
        ctx.stroke(templeAndBridge, with: .color(Self.inkTeal), style: StrokeStyle(lineWidth: 4.2, lineCap: .round))

        ctx.drawLayer { gCtx in
            gCtx.translateBy(x: 193, y: 209)
            gCtx.rotate(by: .degrees(-8))
            let leftLens = Path(ellipseIn: CGRect(x: -29, y: -23, width: 58, height: 46))
            gCtx.fill(leftLens, with: .color(Color.white.opacity(0.08)))
            gCtx.stroke(leftLens, with: .color(Self.inkTeal), style: StrokeStyle(lineWidth: 5.5))
        }

        var rightLens = Path()
        rightLens.move(to: CGPoint(x: 270, y: 204))
        rightLens.addQuadCurve(to: CGPoint(x: 258, y: 174), control: CGPoint(x: 278, y: 177))
        rightLens.addCurve(to: CGPoint(x: 247, y: 216), control1: CGPoint(x: 222, y: 172), control2: CGPoint(x: 225, y: 212))
        ctx.stroke(rightLens, with: .color(Self.inkTeal), style: StrokeStyle(lineWidth: 5.5, lineCap: .round))

        // Subtle laugh-lines & nose bridge
        var faceDetails = Path()
        faceDetails.move(to: CGPoint(x: 250, y: 240))
        faceDetails.addQuadCurve(to: CGPoint(x: 239, y: 222), control: CGPoint(x: 237, y: 233))
        faceDetails.move(to: CGPoint(x: 159, y: 199))
        faceDetails.addLine(to: CGPoint(x: 149, y: 197))
        faceDetails.move(to: CGPoint(x: 167, y: 226))
        faceDetails.addLine(to: CGPoint(x: 160, y: 229))
        ctx.stroke(faceDetails, with: .color(Self.inkTeal), style: StrokeStyle(lineWidth: 3.0, lineCap: .round))
    }

    private func drawGlancingEye(
        in ctx: inout GraphicsContext,
        center: CGPoint,
        rx: CGFloat,
        ry: CGFloat,
        pupilRadius: CGFloat,
        glanceX: CGFloat,
        glanceY: CGFloat,
        opacity: Double
    ) {
        let scleraRect = CGRect(x: center.x - rx, y: center.y - ry, width: rx * 2, height: ry * 2)
        let sclera = Path(ellipseIn: scleraRect)
        ctx.drawLayer { eCtx in
            eCtx.opacity = opacity
            eCtx.fill(sclera, with: .color(Color(red: 1.0, green: 253.0 / 255.0, blue: 245.0 / 255.0)))

            eCtx.drawLayer { pupilLayer in
                pupilLayer.clip(to: sclera)
                let pCenter = CGPoint(x: center.x + glanceX, y: center.y + glanceY)
                let pupil = Path(ellipseIn: CGRect(
                    x: pCenter.x - pupilRadius,
                    y: pCenter.y - pupilRadius,
                    width: pupilRadius * 2,
                    height: pupilRadius * 2
                ))
                pupilLayer.fill(pupil, with: .color(Self.inkTeal))

                // Warm specular glint
                let glintR = pupilRadius * 0.34
                let glint = Path(ellipseIn: CGRect(
                    x: pCenter.x + pupilRadius * 0.22 - glintR,
                    y: pCenter.y - pupilRadius * 0.32 - glintR,
                    width: glintR * 2,
                    height: glintR * 2
                ))
                pupilLayer.fill(glint, with: .color(Self.linenTop))
            }

            eCtx.stroke(sclera, with: .color(Self.inkTeal), style: StrokeStyle(lineWidth: 4.0, lineCap: .round))
        }
    }

    private func drawHandWithMiniCards(in ctx: inout GraphicsContext) {
        ctx.drawLayer { hCtx in
            hCtx.translateBy(x: 204, y: 416)
            hCtx.rotate(by: .degrees(-12))
            hCtx.scaleBy(x: 0.90, y: 0.90)

            // 3 small fanned House Deck card backs
            for deg in [-20.0, 5.0, 29.0] {
                hCtx.drawLayer { cardLayer in
                    cardLayer.translateBy(x: 0, y: 4)
                    cardLayer.rotate(by: .degrees(deg))
                    cardLayer.translateBy(x: 0, y: -4)

                    let outer = Path(roundedRect: CGRect(x: -30, y: -99, width: 60, height: 86), cornerRadius: 5)
                    cardLayer.fill(outer, with: .color(Self.linenStock))
                    cardLayer.stroke(outer, with: .color(Self.inkTeal), style: StrokeStyle(lineWidth: 3.8, lineJoin: .round))

                    let inner = Path(roundedRect: CGRect(x: -24, y: -93, width: 48, height: 74), cornerRadius: 3)
                    cardLayer.fill(inner, with: .color(Self.miniBackRed))

                    var lattice = Path()
                    lattice.move(to: CGPoint(x: 0, y: -88))
                    lattice.addLine(to: CGPoint(x: 20, y: -58))
                    lattice.addLine(to: CGPoint(x: 0, y: -28))
                    lattice.addLine(to: CGPoint(x: -20, y: -58))
                    lattice.closeSubpath()
                    lattice.move(to: CGPoint(x: -19, y: -81))
                    lattice.addLine(to: CGPoint(x: 19, y: -31))
                    lattice.move(to: CGPoint(x: -19, y: -31))
                    lattice.addLine(to: CGPoint(x: 19, y: -81))
                    cardLayer.stroke(lattice, with: .color(Self.miniBackGold), lineWidth: 2.0)

                    cardLayer.fill(
                        Path(ellipseIn: CGRect(x: -11, y: -69, width: 22, height: 22)),
                        with: .color(Self.miniBackGold)
                    )
                    cardLayer.fill(
                        heartPath(center: CGPoint(x: 0, y: -58), scale: 6.2),
                        with: .color(Self.miniBackRed)
                    )
                }
            }

            // Grandpa's warm hand holding the 3 cards
            var hand = Path()
            hand.move(to: CGPoint(x: -113, y: 59))
            hand.addLine(to: CGPoint(x: -72, y: -16))
            hand.addQuadCurve(to: CGPoint(x: -43, y: -17), control: CGPoint(x: -60, y: -28))
            hand.addCurve(to: CGPoint(x: -21, y: -17), control1: CGPoint(x: -38, y: -25), control2: CGPoint(x: -26, y: -25))
            hand.addCurve(to: CGPoint(x: 1, y: -8), control1: CGPoint(x: -12, y: -23), control2: CGPoint(x: 1, y: -20))
            hand.addQuadCurve(to: CGPoint(x: 17, y: -2), control: CGPoint(x: 15, y: -12))
            hand.addLine(to: CGPoint(x: 20, y: 23))
            hand.addQuadCurve(to: CGPoint(x: -7, y: 43), control: CGPoint(x: 19, y: 41))
            hand.addLine(to: CGPoint(x: -47, y: 77))
            hand.closeSubpath()
            hCtx.fill(hand, with: .color(Self.skinPeach))
            hCtx.stroke(hand, with: .color(Self.inkTeal), style: StrokeStyle(lineWidth: 5.2, lineCap: .round, lineJoin: .round))

            var fingers = Path()
            fingers.move(to: CGPoint(x: -44, y: -17))
            fingers.addQuadCurve(to: CGPoint(x: -33, y: 19), control: CGPoint(x: -55, y: 21))
            fingers.addQuadCurve(to: CGPoint(x: -21, y: -9), control: CGPoint(x: -21, y: 18))
            fingers.addLine(to: CGPoint(x: -21, y: -18))
            fingers.move(to: CGPoint(x: -22, y: 10))
            fingers.addQuadCurve(to: CGPoint(x: -6, y: 19), control: CGPoint(x: -19, y: 25))
            fingers.addQuadCurve(to: CGPoint(x: 1, y: -8), control: CGPoint(x: 0, y: 16))
            fingers.move(to: CGPoint(x: -4, y: 19))
            fingers.addQuadCurve(to: CGPoint(x: 18, y: 18), control: CGPoint(x: 5, y: 32))
            hCtx.stroke(fingers, with: .color(Self.inkTeal), style: StrokeStyle(lineWidth: 4.0, lineCap: .round))

            var cuff = Path()
            cuff.move(to: CGPoint(x: -122, y: 44))
            cuff.addLine(to: CGPoint(x: -95, y: 5))
            cuff.addLine(to: CGPoint(x: -15, y: 55))
            cuff.addLine(to: CGPoint(x: -28, y: 85))
            cuff.closeSubpath()
            hCtx.fill(cuff, with: .color(Self.crownGold))
            hCtx.stroke(cuff, with: .color(Self.inkTeal), style: StrokeStyle(lineWidth: 5.2, lineJoin: .round))
        }
    }

    private func heartPath(center: CGPoint, scale s: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: center.x, y: center.y + s * 1.0))
        p.addCurve(
            to: CGPoint(x: center.x - s * 1.0, y: center.y - s * 0.36),
            control1: CGPoint(x: center.x - s * 0.24, y: center.y + s * 0.65),
            control2: CGPoint(x: center.x - s * 1.0, y: center.y + s * 0.22)
        )
        p.addCurve(
            to: CGPoint(x: center.x, y: center.y - s * 0.62),
            control1: CGPoint(x: center.x - s * 1.0, y: center.y - s * 0.98),
            control2: CGPoint(x: center.x - s * 0.32, y: center.y - s * 1.12)
        )
        p.addCurve(
            to: CGPoint(x: center.x + s * 1.0, y: center.y - s * 0.36),
            control1: CGPoint(x: center.x + s * 0.32, y: center.y - s * 1.12),
            control2: CGPoint(x: center.x + s * 1.0, y: center.y - s * 0.98)
        )
        p.addCurve(
            to: CGPoint(x: center.x, y: center.y + s * 1.0),
            control1: CGPoint(x: center.x + s * 1.0, y: center.y + s * 0.22),
            control2: CGPoint(x: center.x + s * 0.24, y: center.y + s * 0.65)
        )
        p.closeSubpath()
        return p
    }
}

// MARK: - 2. RiffleShuffleDeckView

/// Programmatic, 60fps physical riffle-shuffle deck using the real engraved House Deck back
/// (or Nerts patterned back via `deckBackIndex`, or a gentle circular ring wash for Rolling Green Shuffle).
///
/// Supports both:
/// - **Interactive mode** (`interactive: true`): tap once for 1 riffle pass, or press and hold to keep
///   riffle-shuffling continuously until released, streaming `(pressing, shuffling)` via `onActivityChange`.
/// - **Driven mode** (`continuous: Bool` or `externalShuffleTrigger: Int`): observable between-hands
///   computer-dealer choreography with seamless pause/resume (`isPaused`).
struct RiffleShuffleDeckView: View {
    var cardWidth: CGFloat = 68
    var deckBackIndex: Int? = nil
    var interactive: Bool = true
    var continuous: Bool = false
    var externalShuffleTrigger: Int = 0
    var cycleDuration: TimeInterval = 1.15
    var isPaused: Bool = false
    var isRingWash: Bool = false
    var onActivityChange: ((_ pressing: Bool, _ shuffling: Bool) -> Void)? = nil
    #if DEBUG
    var debugProgress: Double? = nil
    #endif

    @State private var isPressing = false
    @State private var isAnimating = false
    @State private var accumulatedElapsed: TimeInterval = 0
    @State private var resumeAnchor: Date? = nil
    @State private var stopTask: Task<Void, Never>? = nil
    @State private var remainingStopDuration: TimeInterval? = nil
    @State private var hapticTask: Task<Void, Never>? = nil
    @State private var lastReportedPressing = false
    @State private var lastReportedShuffling = false
    @GestureState private var dragActive = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    private var safeCycle: TimeInterval { max(0.45, cycleDuration) }

    private var canvasWidth: CGFloat {
        isRingWash ? max(cardWidth * 2.15, 96) : cardWidth * 2.42
    }

    private var canvasHeight: CGFloat {
        isRingWash ? max(cardWidth * 1.85, 86) : cardWidth * 1.404 + 32
    }

    var body: some View {
        let deckContent = TimelineView(.animation(paused: !isAnimating || isPaused)) { timeline in
            let elapsed = currentElapsed(at: timeline.date)
            #if DEBUG
            let activeRender = debugProgress != nil ? true : isAnimating
            let cycleProgress = debugProgress ?? (isAnimating ? (elapsed.truncatingRemainder(dividingBy: safeCycle) / safeCycle) : 0)
            #else
            let activeRender = isAnimating
            let cycleProgress = isAnimating ? (elapsed.truncatingRemainder(dividingBy: safeCycle) / safeCycle) : 0
            #endif
            let passIndex = isAnimating ? Int(floor(elapsed / safeCycle)) : 0
            let cachedBack = DeckBackTextureCache.image(
                deckBackIndex: deckBackIndex,
                cardWidth: isRingWash ? max(28, cardWidth * 0.56) : cardWidth,
                displayScale: displayScale
            )

            Canvas { ctx, size in
                if isRingWash {
                    drawRingWash(
                        in: &ctx,
                        size: size,
                        progress: cycleProgress,
                        passIndex: passIndex,
                        isActive: activeRender,
                        cardBack: cachedBack,
                        reduceMotion: reduceMotion
                    )
                } else {
                    drawRiffleDeck(
                        in: &ctx,
                        size: size,
                        progress: cycleProgress,
                        passIndex: passIndex,
                        isActive: activeRender,
                        isPressed: isPressing,
                        cardBack: cachedBack,
                        reduceMotion: reduceMotion
                    )
                }
            }
        }
        .frame(width: canvasWidth, height: canvasHeight)
        .contentShape(Rectangle())

        Group {
            if interactive {
                deckContent
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .updating($dragActive) { _, state, _ in
                                state = true
                            }
                            .onChanged { _ in
                                handlePressBegan()
                            }
                            .onEnded { _ in
                                handlePressEnded()
                            }
                    )
                    .onChange(of: dragActive) { _, active in
                        if !active && isPressing {
                            handlePressEnded()
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Shuffle deck")
                    .accessibilityHint("Tap once to riffle shuffle, or press and hold to keep shuffling.")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction {
                        triggerSinglePass(withHaptic: true)
                    }
            } else {
                deckContent
                    .accessibilityHidden(true)
            }
        }
        .onAppear {
            if continuous {
                startContinuous()
            }
        }
        .onChange(of: continuous) { _, active in
            if active {
                startContinuous()
            } else if !isPressing {
                scheduleSettleAtEndOfPass()
            }
        }
        .onChange(of: externalShuffleTrigger) { _, _ in
            triggerSinglePass(withHaptic: false)
        }
        .onChange(of: isPaused) { _, paused in
            handlePauseChanged(paused)
        }
        .onDisappear {
            cancelScheduledTasks()
            if lastReportedPressing || lastReportedShuffling {
                lastReportedPressing = false
                lastReportedShuffling = false
                onActivityChange?(false, false)
            }
        }
    }

    // MARK: - Playback & Gesture State Machine

    private func currentElapsed(at date: Date) -> TimeInterval {
        guard isAnimating else { return 0 }
        if isPaused {
            return accumulatedElapsed
        }
        guard let anchor = resumeAnchor else { return accumulatedElapsed }
        return accumulatedElapsed + max(0, date.timeIntervalSince(anchor))
    }

    private func reportActivity(pressing: Bool, shuffling: Bool) {
        guard pressing != lastReportedPressing || shuffling != lastReportedShuffling else { return }
        lastReportedPressing = pressing
        lastReportedShuffling = shuffling
        onActivityChange?(pressing, shuffling)
    }

    private func handlePressBegan() {
        guard interactive, !isPressing else { return }
        isPressing = true
        HouseHaptics.light()
        cancelScheduledTasks()
        remainingStopDuration = nil

        if !isAnimating {
            accumulatedElapsed = 0
            resumeAnchor = isPaused ? nil : Date()
            isAnimating = true
        } else if !isPaused && resumeAnchor == nil {
            resumeAnchor = Date()
        }
        scheduleBridgeHapticIfBeforeBridge()
        reportActivity(pressing: true, shuffling: true)
    }

    private func handlePressEnded() {
        guard isPressing else { return }
        isPressing = false

        if continuous {
            reportActivity(pressing: false, shuffling: isAnimating)
            return
        }

        if isAnimating {
            reportActivity(pressing: false, shuffling: true)
            scheduleSettleAtEndOfPass()
        } else {
            reportActivity(pressing: false, shuffling: false)
        }
    }

    private func startContinuous() {
        cancelScheduledTasks()
        remainingStopDuration = nil
        if !isAnimating {
            accumulatedElapsed = 0
            resumeAnchor = isPaused ? nil : Date()
            isAnimating = true
        } else if !isPaused && resumeAnchor == nil {
            resumeAnchor = Date()
        }
        reportActivity(pressing: isPressing, shuffling: true)
    }

    private func triggerSinglePass(withHaptic: Bool) {
        if withHaptic {
            HouseHaptics.light()
        }
        cancelScheduledTasks()
        remainingStopDuration = nil
        if !isAnimating {
            accumulatedElapsed = 0
            resumeAnchor = isPaused ? nil : Date()
            isAnimating = true
        } else if !isPaused && resumeAnchor == nil {
            resumeAnchor = Date()
        }
        reportActivity(pressing: isPressing, shuffling: true)
        if withHaptic {
            scheduleBridgeHapticIfBeforeBridge()
        }
        if !isPressing && !continuous {
            scheduleSettleAtEndOfPass()
        }
    }

    private func scheduleSettleAtEndOfPass() {
        guard isAnimating else {
            reportActivity(pressing: isPressing, shuffling: false)
            return
        }
        let elapsed = currentElapsed(at: Date())
        let targetPass = max(1, Int(floor(elapsed / safeCycle)) + 1)
        let remaining = max(0.04, Double(targetPass) * safeCycle - elapsed)

        stopTask?.cancel()
        if isPaused {
            remainingStopDuration = remaining
            return
        }
        remainingStopDuration = remaining
        stopTask = Task { @MainActor in
            let nanos = UInt64(max(10_000_000, remaining * 1_000_000_000))
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled else { return }
            guard !isPressing && !continuous && !isPaused else { return }
            isAnimating = false
            accumulatedElapsed = 0
            resumeAnchor = nil
            remainingStopDuration = nil
            reportActivity(pressing: false, shuffling: false)
        }
    }

    private func scheduleBridgeHapticIfBeforeBridge() {
        guard !reduceMotion, !isPaused else { return }
        hapticTask?.cancel()
        let elapsed = currentElapsed(at: Date())
        let passOffset = elapsed.truncatingRemainder(dividingBy: safeCycle)
        let bridgeTime = safeCycle * 0.66
        guard passOffset < bridgeTime - 0.05 else { return }
        let wait = bridgeTime - passOffset
        hapticTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled, isAnimating, !isPaused else { return }
            HouseHaptics.soft()
        }
    }

    private func handlePauseChanged(_ paused: Bool) {
        if paused {
            if isAnimating, let anchor = resumeAnchor {
                let delta = max(0, Date().timeIntervalSince(anchor))
                accumulatedElapsed += delta
                resumeAnchor = nil
                if let rem = remainingStopDuration {
                    remainingStopDuration = max(0.04, rem - delta)
                }
            }
            cancelScheduledTasks()
        } else {
            if isAnimating {
                resumeAnchor = Date()
                if !isPressing && !continuous, let rem = remainingStopDuration {
                    stopTask?.cancel()
                    stopTask = Task { @MainActor in
                        let nanos = UInt64(max(10_000_000, rem * 1_000_000_000))
                        try? await Task.sleep(nanoseconds: nanos)
                        guard !Task.isCancelled else { return }
                        guard !isPressing && !continuous && !isPaused else { return }
                        isAnimating = false
                        accumulatedElapsed = 0
                        resumeAnchor = nil
                        remainingStopDuration = nil
                        reportActivity(pressing: false, shuffling: false)
                    }
                }
            }
        }
    }

    private func cancelScheduledTasks() {
        stopTask?.cancel()
        stopTask = nil
        hapticTask?.cancel()
        hapticTask = nil
    }

    // MARK: - 4-Stage Physical Riffle Shuffle Renderer

    private func drawRiffleDeck(
        in ctx: inout GraphicsContext,
        size: CGSize,
        progress p: Double,
        passIndex: Int,
        isActive: Bool,
        isPressed: Bool,
        cardBack: CGImage?,
        reduceMotion: Bool
    ) {
        let w = cardWidth
        let h = w * 1.404
        let cx = size.width * 0.5
        let cy = size.height * 0.5 + 3.0
        let stackDepth = max(6.5, w * 0.115)

        // Resting squared stack (or Reduced Motion gentle calm lift & settle)
        if !isActive {
            let pressLift: CGFloat = isPressed ? -2.0 : 0
            drawCardPacket(
                in: &ctx,
                center: CGPoint(x: cx, y: cy + pressLift),
                width: w,
                height: h,
                angleDegrees: 0,
                thickness: stackDepth,
                scaleX: 1,
                scaleY: 1,
                elevation: isPressed ? 1.15 : 1.0,
                cardBack: cardBack
            )
            return
        }

        if reduceMotion {
            let calmArc = sin(p * .pi)
            let lift = -CGFloat(calmArc) * 4.0
            drawCardPacket(
                in: &ctx,
                center: CGPoint(x: cx, y: cy + lift),
                width: w,
                height: h,
                angleDegrees: 0,
                thickness: stackDepth,
                scaleX: 1,
                scaleY: 1,
                elevation: 1.0 + CGFloat(calmArc) * 0.45,
                cardBack: cardBack
            )
            // Soft quiet paper sheen across the squared edge
            let cardRect = CGRect(x: cx - w * 0.5, y: cy + lift - h * 0.5 - stackDepth, width: w, height: h)
            let sheenPath = Path(roundedRect: cardRect, cornerRadius: w * 0.08, style: .continuous)
            ctx.fill(sheenPath, with: .color(HousePalette.brandCreamText.opacity(0.11 * calmArc)))
            return
        }

        let splitX = w * 0.54
        let leafCount = 14
        let halfDepth = stackDepth * 0.52

        if p < 0.24 {
            // Stage A: Cut — clean lift & split into opposing tilted packets (-7° / +7°)
            let t = easeInOutCubic(p / 0.24)
            let splitOffset = splitX * CGFloat(t)
            let tilt = 7.0 * t
            let leftLift = -2.5 * CGFloat(t)
            let rightArc = -6.0 * CGFloat(sin(t * .pi)) - 2.5 * CGFloat(t)

            drawCardPacket(
                in: &ctx,
                center: CGPoint(x: cx - splitOffset, y: cy + stackDepth * 0.22 + leftLift),
                width: w,
                height: h,
                angleDegrees: -tilt,
                thickness: halfDepth,
                scaleX: 1,
                scaleY: 1,
                elevation: 1.05 + CGFloat(t) * 0.25,
                cardBack: cardBack
            )
            drawCardPacket(
                in: &ctx,
                center: CGPoint(x: cx + splitOffset, y: cy - stackDepth * 0.22 + rightArc),
                width: w,
                height: h,
                angleDegrees: tilt,
                thickness: halfDepth,
                scaleX: 1,
                scaleY: 1,
                elevation: 1.15 + CGFloat(sin(t * .pi)) * 0.45,
                cardBack: cardBack
            )
        } else if p < 0.62 {
            // Stage B: Interleave — 14 individual card leaves arc alternating L-R-L-R into bowed center
            let stageT = (p - 0.24) / 0.38
            let remainingFactor = max(0.0, 1.0 - stageT * 1.18)

            if remainingFactor > 0.04 {
                let remDepth = max(1.2, halfDepth * CGFloat(remainingFactor))
                drawCardPacket(
                    in: &ctx,
                    center: CGPoint(x: cx - splitX, y: cy + stackDepth * 0.22 - 2.5),
                    width: w,
                    height: h,
                    angleDegrees: -7.0,
                    thickness: remDepth,
                    scaleX: 1,
                    scaleY: 1,
                    elevation: 1.0,
                    cardBack: cardBack
                )
                drawCardPacket(
                    in: &ctx,
                    center: CGPoint(x: cx + splitX, y: cy + stackDepth * 0.22 - 2.5),
                    width: w,
                    height: h,
                    angleDegrees: 7.0,
                    thickness: remDepth,
                    scaleX: 1,
                    scaleY: 1,
                    elevation: 1.0,
                    cardBack: cardBack
                )
            }

            for i in 0..<leafCount {
                let start = (Double(i) / Double(leafCount)) * 0.64
                let dur = 0.36
                guard stageT >= start else { continue }
                let lt = min(1.0, (stageT - start) / dur)
                let e = easeOutCubic(lt)

                let side: Double = (i % 2 == 0) ? -1.0 : 1.0
                let jitter = leafJitter(pass: passIndex, leaf: i)

                let startX = cx + CGFloat(side) * splitX
                let startY = cy - 2.5 - halfDepth * CGFloat(max(0, 1.0 - Double(i) / Double(leafCount)))
                let endX = cx + CGFloat(side) * (w * 0.165) + jitter.x
                let endY = cy + stackDepth * 0.24 - CGFloat(i) * (stackDepth / CGFloat(leafCount)) + jitter.y

                let x = lerp(startX, endX, e)
                let arcLift = -CGFloat(sin(lt * .pi)) * (w * 0.20)
                let y = lerp(startY, endY, e) + arcLift
                let startAngle = side * 7.0
                let endAngle = -side * 2.8 + jitter.angle
                let angle = lerp(startAngle, endAngle, e)

                drawSingleCardLeaf(
                    in: &ctx,
                    center: CGPoint(x: x, y: y),
                    width: w,
                    height: h,
                    angleDegrees: angle,
                    scaleX: 1,
                    scaleY: 1,
                    shadowRadius: 2.0 + CGFloat(sin(lt * .pi)) * 3.5,
                    shadowAlpha: 0.22 + sin(lt * .pi) * 0.14,
                    cardBack: cardBack
                )
            }
        } else if p < 0.86 {
            // Stage C: Bridge cascade — bowed interleaved packet flexes together & waterfalls home
            let stageT = (p - 0.62) / 0.24
            let archPhase = stageT < 0.34 ? easeInOutCubic(stageT / 0.34) : 1.0
            let cascadePhase = stageT < 0.34 ? 0.0 : (stageT - 0.34) / 0.66

            // Base felt shadow underneath the flexing bridge
            let baseShadow = Path(roundedRect: CGRect(x: cx - w * 0.56, y: cy - h * 0.48 + 4, width: w * 1.12, height: h * 0.98), cornerRadius: w * 0.09)
            ctx.fill(baseShadow, with: .color(Color.black.opacity(0.24)))

            for i in 0..<leafCount {
                let side: Double = (i % 2 == 0) ? -1.0 : 1.0
                let jitter = leafJitter(pass: passIndex, leaf: i)

                let bowX = cx + CGFloat(side) * (w * 0.165) + jitter.x
                let bowY = cy + stackDepth * 0.24 - CGFloat(i) * (stackDepth / CGFloat(leafCount)) + jitter.y
                let bowAngle = -side * 2.8 + jitter.angle

                let flexedX = lerp(bowX, cx + CGFloat(side) * (w * 0.095), archPhase)
                let flexedY = bowY - CGFloat(archPhase) * (4.5 + CGFloat(i) * 0.22)
                let flexedAngle = bowAngle + side * 4.2 * archPhase
                let flexedScaleX = 1.0 - CGFloat(archPhase) * 0.038

                let finalY = cy - CGFloat(i) * (stackDepth / CGFloat(leafCount))

                let wfStart = (Double(i) / Double(leafCount)) * 0.54
                let wfRaw = cascadePhase <= wfStart ? 0.0 : min(1.0, (cascadePhase - wfStart) / 0.46)
                let wf = easeInOutQuad(wfRaw)

                let x = lerp(flexedX, cx, wf)
                let waterfallSnap = -CGFloat(sin(wfRaw * .pi)) * 3.0
                let y = lerp(flexedY, finalY, wf) + waterfallSnap
                let angle = lerp(flexedAngle, 0.0, wf)
                let sx = lerp(flexedScaleX, 1.0, wf)

                drawSingleCardLeaf(
                    in: &ctx,
                    center: CGPoint(x: x, y: y),
                    width: w,
                    height: h,
                    angleDegrees: angle,
                    scaleX: sx,
                    scaleY: 1,
                    shadowRadius: 1.8 + CGFloat(1.0 - wf) * 2.2,
                    shadowAlpha: 0.18 + (1.0 - wf) * 0.12,
                    cardBack: cardBack
                )
            }
        } else {
            // Stage D: Crisp square-up settle back onto the baize
            let t = easeOutCubic((p - 0.86) / 0.14)
            let settleLift = -1.8 * CGFloat(1.0 - t)
            let tapSqueeze = 1.0 + 0.014 * CGFloat(sin(t * .pi))

            drawCardPacket(
                in: &ctx,
                center: CGPoint(x: cx, y: cy + settleLift),
                width: w,
                height: h,
                angleDegrees: 0,
                thickness: stackDepth,
                scaleX: tapSqueeze,
                scaleY: 1.0,
                elevation: 1.0 + CGFloat(1.0 - t) * 0.18,
                cardBack: cardBack
            )
        }
    }

    // MARK: - Rolling Green Shuffle Gathering Ring Wash Renderer

    private func drawRingWash(
        in ctx: inout GraphicsContext,
        size: CGSize,
        progress p: Double,
        passIndex: Int,
        isActive: Bool,
        cardBack: CGImage?,
        reduceMotion: Bool
    ) {
        let count = 12
        let miniW = max(24, cardWidth * 0.54)
        let miniH = miniW * 1.404
        let cx = size.width * 0.5
        let cy = size.height * 0.5
        let baseRx = max(miniW * 0.82, (size.width - miniW) * 0.36)
        let baseRy = max(miniH * 0.32, (size.height - miniH) * 0.32)

        let swirlAngle: Double
        let radiusFactor: Double
        if !isActive {
            swirlAngle = 0
            radiusFactor = 1.0
        } else if reduceMotion {
            swirlAngle = 0
            radiusFactor = 1.0 - 0.10 * sin(p * .pi)
        } else {
            let ease = easeInOutCubic(p)
            swirlAngle = ease * .pi * 2.0 / 3.0
            // Gather gently inward during wash, then bloom smoothly back into the ring
            radiusFactor = 1.0 - 0.28 * sin(p * .pi)
        }

        for i in 0..<count {
            let baseTheta = (Double(i) / Double(count)) * .pi * 2.0 - .pi * 0.5
            let jitter = leafJitter(pass: isActive ? passIndex : 0, leaf: i)
            let theta = baseTheta + swirlAngle
            let wobble = isActive && !reduceMotion ? sin(p * .pi * 2.0 + Double(i) * 0.9) * 2.2 : 0
            let x = cx + CGFloat(cos(theta)) * baseRx * CGFloat(radiusFactor) + jitter.x * 0.7
            let y = cy + CGFloat(sin(theta)) * baseRy * CGFloat(radiusFactor) + CGFloat(wobble)
            let tangentDeg = (theta * 180.0 / .pi) + 90.0 + jitter.angle * 1.8

            drawSingleCardLeaf(
                in: &ctx,
                center: CGPoint(x: x, y: y),
                width: miniW,
                height: miniH,
                angleDegrees: tangentDeg,
                scaleX: 1,
                scaleY: 1,
                shadowRadius: 2.2,
                shadowAlpha: 0.28,
                cardBack: cardBack
            )
        }
    }

    // MARK: - Physical Card & 3D Stacked Bevel Drawing Helpers

    private func drawCardPacket(
        in ctx: inout GraphicsContext,
        center: CGPoint,
        width: CGFloat,
        height: CGFloat,
        angleDegrees: Double,
        thickness: CGFloat,
        scaleX: CGFloat,
        scaleY: CGFloat,
        elevation: CGFloat,
        cardBack: CGImage?
    ) {
        let radius = width * 0.08
        ctx.drawLayer { layer in
            layer.translateBy(x: center.x, y: center.y)
            layer.rotate(by: .degrees(angleDegrees))
            layer.scaleBy(x: scaleX, y: scaleY)

            // Soft felt elevation shadow
            let shadowRect = CGRect(
                x: -width * 0.5 + 1.5 * elevation,
                y: -height * 0.5 + 3.5 * elevation,
                width: width,
                height: height
            )
            let shadowPath = Path(roundedRect: shadowRect, cornerRadius: radius, style: .continuous)
            layer.drawLayer { sCtx in
                sCtx.addFilter(.shadow(color: Color.black.opacity(0.46), radius: 5.0 * elevation, x: 0, y: 2.5 * elevation))
                sCtx.fill(shadowPath, with: .color(Color.black.opacity(0.24)))
            }

            // Stacked 3D cream paper edge bevels (bottom up to top face)
            let slices = max(2, Int(round(thickness / 1.15)))
            for s in 0..<slices {
                let frac = CGFloat(s) / CGFloat(max(1, slices))
                let dy = -frac * thickness
                let rect = CGRect(x: -width * 0.5, y: -height * 0.5 + dy, width: width, height: height)
                let slicePath = Path(roundedRect: rect, cornerRadius: radius, style: .continuous)
                let isDarkStriation = s.isMultiple(of: 2)
                let edgeColor = isDarkStriation
                    ? Color(red: 230.0 / 255.0, green: 219.0 / 255.0, blue: 196.0 / 255.0)
                    : Color(red: 249.0 / 255.0, green: 243.0 / 255.0, blue: 230.0 / 255.0)
                layer.fill(slicePath, with: .color(edgeColor))
                if s == 0 {
                    layer.stroke(slicePath, with: .color(Color.black.opacity(0.24)), lineWidth: 0.75)
                }
            }

            // Top card face (real House Deck or Nerts back)
            let topRect = CGRect(x: -width * 0.5, y: -height * 0.5 - thickness, width: width, height: height)
            drawCardFace(in: &layer, rect: topRect, radius: radius, cardBack: cardBack)
        }
    }

    private func drawSingleCardLeaf(
        in ctx: inout GraphicsContext,
        center: CGPoint,
        width: CGFloat,
        height: CGFloat,
        angleDegrees: Double,
        scaleX: CGFloat,
        scaleY: CGFloat,
        shadowRadius: CGFloat,
        shadowAlpha: Double,
        cardBack: CGImage?
    ) {
        let radius = width * 0.08
        ctx.drawLayer { layer in
            layer.translateBy(x: center.x, y: center.y)
            layer.rotate(by: .degrees(angleDegrees))
            layer.scaleBy(x: scaleX, y: scaleY)

            let rect = CGRect(x: -width * 0.5, y: -height * 0.5, width: width, height: height)
            let shadowPath = Path(roundedRect: rect.offsetBy(dx: 0, dy: shadowRadius * 0.55), cornerRadius: radius, style: .continuous)
            layer.fill(shadowPath, with: .color(Color.black.opacity(shadowAlpha)))

            // Thin paper edge under each flying card leaf
            let edgePath = Path(roundedRect: rect.offsetBy(dx: 0, dy: 0.9), cornerRadius: radius, style: .continuous)
            layer.fill(edgePath, with: .color(Color(red: 235.0 / 255.0, green: 225.0 / 255.0, blue: 204.0 / 255.0)))

            drawCardFace(in: &layer, rect: rect, radius: radius, cardBack: cardBack)
        }
    }

    private func drawCardFace(in ctx: inout GraphicsContext, rect: CGRect, radius: CGFloat, cardBack: CGImage?) {
        let shape = Path(roundedRect: rect, cornerRadius: radius, style: .continuous)
        if let cgImage = cardBack {
            let swiftImage = Image(decorative: cgImage, scale: 1.0)
            ctx.draw(swiftImage, in: rect)
        } else {
            ctx.fill(shape, with: .color(HousePalette.cardIvory))
            let inner = Path(roundedRect: rect.insetBy(dx: rect.width * 0.08, dy: rect.width * 0.08), cornerRadius: radius * 0.6)
            ctx.fill(inner, with: .color(HousePalette.brandCrimson))
        }
        ctx.stroke(shape, with: .color(Color(red: 28.0 / 255.0, green: 34.0 / 255.0, blue: 30.0 / 255.0).opacity(0.24)), lineWidth: 0.75)
    }

    // MARK: - Deterministic Organic Jitter & Easing

    private func leafJitter(pass: Int, leaf: Int) -> (x: CGFloat, y: CGFloat, angle: Double) {
        var h = UInt64(bitPattern: Int64(pass &* 73856093 ^ leaf &* 19349663 ^ 0x5A17))
        h = (h ^ (h >> 30)) &* 0xBF58_476D_1CE4_E5B9
        h = (h ^ (h >> 27)) &* 0x94D0_49BB_1331_11EB
        h = h ^ (h >> 31)
        let n1 = Double(h & 0xFF) / 255.0 - 0.5
        let n2 = Double((h >> 8) & 0xFF) / 255.0 - 0.5
        let n3 = Double((h >> 16) & 0xFF) / 255.0 - 0.5
        return (CGFloat(n1 * 3.2), CGFloat(n2 * 1.8), n3 * 2.8)
    }

    private func easeInOutCubic(_ t: Double) -> Double {
        let x = max(0, min(1, t))
        return x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
    }

    private func easeOutCubic(_ t: Double) -> Double {
        let x = max(0, min(1, t))
        return 1 - pow(1 - x, 3)
    }

    private func easeInOutQuad(_ t: Double) -> Double {
        let x = max(0, min(1, t))
        return x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2
    }

    private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat {
        a + (b - a) * CGFloat(t)
    }

    private func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }
}

// MARK: - 3. BetweenHandsDealerStrip

/// Seamless mid-game between-hands tabletop transition replacing dead-stop `"Deal Next Hand"` buttons
/// across Pitch, Cribbage, Bridge, Nerts, and Rolling Green Shuffle.
///
/// - **Stage 1 (`settling`):** Physical deck rests quietly beside the calm felt headline and a thin
///   warm-gold felt progress hair (never a widget progress bar or spinner). Tapping the deck jumps
///   immediately into a brisk single-pass riffle (`0.95s`) and fires `onAdvance()`. Holding on the
///   caption or setting `isPaused = true` cleanly pauses until released.
/// - **Stage 2 (`shuffling`):** Observable 2-pass physical riffle shuffle (or gathering ring wash
///   for Rolling Green Shuffle) right on the felt, firing `onAdvance()` strictly once per `transitionKey`.
struct BetweenHandsDealerStrip: View {
    let transitionKey: String
    let nextHeadline: String
    var settleDuration: TimeInterval = 4.6
    var shuffleDuration: TimeInterval = 2.2
    var isPaused: Bool = false
    var deckBackIndex: Int? = nil
    var isRingWash: Bool = false
    let onAdvance: () -> Void

    private enum Stage: Equatable {
        case settling
        case shuffling
        case completed
    }

    @State private var stage: Stage = .settling
    @State private var settleElapsed: TimeInterval = 0
    @State private var shuffleElapsed: TimeInterval = 0
    @State private var activeShuffleDuration: TimeInterval = 2.2
    @State private var activePassCount: Int = 2
    @State private var firedKey: String? = nil
    @GestureState private var holdingToPause = false

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var effectivePaused: Bool {
        isPaused || scenePhase != .active || holdingToPause
    }

    private var tickerID: String {
        "\(transitionKey)|\(stage)|\(effectivePaused)"
    }

    private var settleProgress: Double {
        guard settleDuration > 0 else { return 1.0 }
        return max(0, min(1, settleElapsed / settleDuration))
    }

    private var deckCardWidth: CGFloat {
        horizontalSizeClass == .compact ? 44 : 50
    }

    private var activeCycleDuration: TimeInterval {
        let passes = Double(max(1, activePassCount))
        return max(0.55, activeShuffleDuration / passes)
    }

    private var displayHeadline: String {
        switch stage {
        case .settling:
            return nextHeadline
        case .shuffling, .completed:
            if isRingWash {
                if nextHeadline.lowercased().hasPrefix("gathering") {
                    return nextHeadline
                }
                return "Gathering · \(nextHeadline)"
            }
            return "Shuffling · \(nextHeadline)"
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: horizontalSizeClass == .compact ? 12 : 16) {
            deckControl
            captionColumn
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 8)
        .frame(maxWidth: 380)
        .onAppear {
            configureForCurrentKey(resetIfSame: false)
        }
        .onChange(of: transitionKey) { _, _ in
            configureForCurrentKey(resetIfSame: true)
        }
        .task(id: tickerID) {
            await runTickerLoop()
        }
    }

    @ViewBuilder
    private var deckControl: some View {
        let deckView = RiffleShuffleDeckView(
            cardWidth: deckCardWidth,
            deckBackIndex: deckBackIndex,
            interactive: false,
            continuous: stage == .shuffling,
            cycleDuration: activeCycleDuration,
            isPaused: effectivePaused,
            isRingWash: isRingWash
        )

        if stage == .settling && firedKey != transitionKey {
            Button {
                triggerQuickShuffle()
            } label: {
                deckView
            }
            .buttonStyle(DirectTableButtonStyle())
            .accessibilityLabel(isRingWash ? "Gather now, \(nextHeadline)" : "Deal now, \(nextHeadline)")
            .accessibilityHint("Starts shuffling right away.")
        } else {
            deckView
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(displayHeadline)
        }
    }

    private var captionColumn: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(displayHeadline)
                .font(.system(size: horizontalSizeClass == .compact ? 14.5 : 15.5, weight: .semibold, design: .serif))
                .foregroundStyle(HousePalette.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: true)

            // Subtle warm-gold felt progress hair (never a widget progress bar or spinner)
            GeometryReader { geo in
                let fillWidth = stage == .settling
                    ? geo.size.width * CGFloat(settleProgress)
                    : geo.size.width
                ZStack(alignment: .leading) {
                    Capsule(style: .circular)
                        .fill(HousePalette.hairline)
                    Capsule(style: .circular)
                        .fill(
                            HousePalette.brandWarmGold.opacity(
                                stage == .shuffling ? 0.42 : (effectivePaused ? 0.34 : 0.78)
                            )
                        )
                        .frame(width: max(0, fillWidth))
                }
            }
            .frame(height: 1.5)
            .frame(maxWidth: 168)
            .opacity(stage == .completed ? 0 : 1)

            // Quiet tactile cue (constant vertical line height prevents reflow on stage transition)
            Text(subHintText)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(HousePalette.textMuted.opacity(stage == .settling ? 0.90 : 0.0))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: 220, alignment: .leading)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($holdingToPause) { _, state, _ in
                    if stage == .settling {
                        state = true
                    }
                }
        )
        .accessibilityElement(children: .combine)
    }

    private var subHintText: String {
        if holdingToPause {
            return "Paused"
        }
        return isRingWash ? "Tap cards to gather" : "Tap deck to deal"
    }

    // MARK: - Transition Choreography

    private func configureForCurrentKey(resetIfSame: Bool) {
        if resetIfSame || firedKey != transitionKey {
            settleElapsed = 0
            shuffleElapsed = 0
            activeShuffleDuration = max(0.55, shuffleDuration)
            activePassCount = isRingWash ? 1 : 2
            stage = settleDuration <= 0 ? .shuffling : .settling
        }
    }

    private func triggerQuickShuffle() {
        guard stage == .settling, firedKey != transitionKey, !effectivePaused else { return }
        HouseHaptics.light()
        activeShuffleDuration = 0.95
        activePassCount = 1
        shuffleElapsed = 0
        stage = .shuffling
    }

    private func fireAdvanceOnce() {
        guard firedKey != transitionKey else { return }
        firedKey = transitionKey
        stage = .completed
        onAdvance()
    }

    @MainActor
    private func runTickerLoop() async {
        guard !effectivePaused, stage != .completed, firedKey != transitionKey else { return }

        let clock = ContinuousClock()
        var lastTick = clock.now

        while !Task.isCancelled && !effectivePaused {
            try? await clock.sleep(for: .milliseconds(33))
            guard !Task.isCancelled, !effectivePaused else { return }

            let now = clock.now
            let rawDelta = lastTick.duration(to: now)
            let seconds = Double(rawDelta.components.seconds)
                + Double(rawDelta.components.attoseconds) / 1e18
            let delta = min(0.12, max(0, seconds))
            lastTick = now

            switch stage {
            case .settling:
                settleElapsed += delta
                if settleElapsed >= settleDuration {
                    activeShuffleDuration = max(0.55, shuffleDuration)
                    activePassCount = isRingWash ? 1 : 2
                    shuffleElapsed = 0
                    stage = .shuffling
                    return
                }

            case .shuffling:
                shuffleElapsed += delta
                if shuffleElapsed >= activeShuffleDuration {
                    fireAdvanceOnce()
                    return
                }

            case .completed:
                return
            }
        }
    }
}

// MARK: - 4. WhileWeVisitView

/// Calm tabletop companion for finished games and the Live House Lobby while the family stays on
/// the video call between games.
///
/// Features the illustrated open `KingOfHeartsTuckBoxView` beside an interactive
/// `RiffleShuffleDeckView`, a subtle `Still portrait` | `A double take` toggle (defaulting to
/// `A double take`), and a whisper-quiet idle hint.
struct WhileWeVisitView: View {
    var compact: Bool = false
    var deckBackIndex: Int? = nil

    @State private var doubleTake = true
    @State private var isDeckPressing = false
    @State private var isDeckShuffling = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tuckBoxWidth: CGFloat { compact ? 76 : 96 }
    private var deckCardWidth: CGFloat { compact ? 50 : 62 }

    var body: some View {
        VStack(spacing: compact ? 8 : 12) {
            if !compact {
                headerRow
            }

            HStack(alignment: .bottom, spacing: compact ? 4 : 8) {
                KingOfHeartsTuckBoxView(
                    isShuffling: isDeckShuffling,
                    isPressing: isDeckPressing,
                    doubleTake: doubleTake,
                    width: tuckBoxWidth
                )

                VStack(spacing: compact ? 2 : 4) {
                    RiffleShuffleDeckView(
                        cardWidth: deckCardWidth,
                        deckBackIndex: deckBackIndex,
                        interactive: true,
                        onActivityChange: { pressing, shuffling in
                            isDeckPressing = pressing
                            isDeckShuffling = shuffling
                        }
                    )

                    Text("Shuffle")
                        .font(.system(size: compact ? 12 : 13, weight: .semibold, design: .serif))
                        .foregroundStyle(HousePalette.textSecondary)
                }
            }

            if compact {
                portraitModePill
            }

            Text("Tap the deck once, or hold to keep shuffling.")
                .font(.system(size: compact ? 11.5 : 12, weight: .regular))
                .foregroundStyle(HousePalette.textMuted)
                .multilineTextAlignment(.center)
                .opacity((isDeckPressing || isDeckShuffling) ? 0.28 : 0.90)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: isDeckPressing || isDeckShuffling)
        }
        .padding(.vertical, compact ? 6 : 10)
        .padding(.horizontal, compact ? 8 : 12)
        .frame(maxWidth: compact ? 360 : 420)
    }

    private var headerRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 12) {
                Text("While we visit")
                    .font(.system(size: 15, weight: .semibold, design: .serif))
                    .foregroundStyle(HousePalette.brandCreamText)
                Spacer(minLength: 8)
                portraitModePill
            }
            VStack(spacing: 8) {
                Text("While we visit")
                    .font(.system(size: 15, weight: .semibold, design: .serif))
                    .foregroundStyle(HousePalette.brandCreamText)
                portraitModePill
            }
        }
    }

    private var portraitModePill: some View {
        HStack(spacing: 2) {
            modeSegment(title: "Still portrait", active: !doubleTake) {
                doubleTake = false
            }
            modeSegment(title: "A double take", active: doubleTake) {
                doubleTake = true
            }
        }
        .padding(2.5)
        .background(HousePalette.well.opacity(0.56), in: Capsule(style: .circular))
        .overlay(
            Capsule(style: .circular)
                .strokeBorder(HousePalette.chromeHairline, lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("King portrait motion")
    }

    @ViewBuilder
    private func modeSegment(title: String, active: Bool, select: @escaping () -> Void) -> some View {
        let labelView = Text(title)
            .font(.system(size: compact ? 11 : 11.5, weight: .semibold))
            .foregroundStyle(active ? HousePalette.selectedChipInk : HousePalette.textSecondary)
            .lineLimit(1)
            .padding(.horizontal, compact ? 9 : 11)
            .frame(minHeight: compact ? 28 : 30)
            .background(
                active ? HousePalette.parchmentChip.opacity(0.94) : Color.clear,
                in: Capsule(style: .circular)
            )

        if active {
            labelView
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isSelected)
        } else {
            Button {
                HouseHaptics.selection()
                select()
            } label: {
                labelView
            }
            .buttonStyle(TableControlButtonStyle(scale: 0.97, cornerRadius: 15, pressFill: Color.white.opacity(0.10)))
            .accessibilityLabel(title)
        }
    }
}

#if DEBUG
#Preview("While We Visit — Full") {
    ZStack {
        FeltBackgroundView(style: .house)
        WhileWeVisitView()
    }
}

#Preview("Between Hands — Dealer Strip") {
    ZStack {
        FeltBackgroundView(style: .parlor)
        VStack(spacing: 28) {
            BetweenHandsDealerStrip(
                transitionKey: "preview:pitch:hand:3",
                nextHeadline: "May deals Hand 4",
                onAdvance: {}
            )
            BetweenHandsDealerStrip(
                transitionKey: "preview:rg:round:4",
                nextHeadline: "Gathering the ring for Fours",
                isRingWash: true,
                onAdvance: {}
            )
        }
    }
}
#endif
