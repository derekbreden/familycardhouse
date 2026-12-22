import SwiftUI
import FCHMobileCore

// MARK: - Brand Lacquered Wood Curved Cribbage Board ("Round the bend")

/// Palette for each Cribbage track's inlaid lane stripe, 3D enameled peg dome, and chair dot.
/// Never uses `#F4B942` Turn Beacon amber so active-turn exclusivity stays intact.
struct CribbageTrackTone: Sendable {
    let inlay: Color
    let pegSpecular: Color
    let pegLight: Color
    let pegMid: Color
    let pegDark: Color
    let chairDot: Color

    static func forIndex(_ index: Int) -> CribbageTrackTone {
        switch index {
        case 0:
            // Classic crimson enamel peg (Brand's #de3322)
            return CribbageTrackTone(
                inlay: Color(red: 170.0 / 255.0, green: 44.0 / 255.0, blue: 27.0 / 255.0),
                pegSpecular: Color(red: 1.0, green: 238.0 / 255.0, blue: 219.0 / 255.0),
                pegLight: Color(red: 1.0, green: 121.0 / 255.0, blue: 101.0 / 255.0),
                pegMid: Color(red: 222.0 / 255.0, green: 51.0 / 255.0, blue: 34.0 / 255.0),
                pegDark: Color(red: 125.0 / 255.0, green: 22.0 / 255.0, blue: 11.0 / 255.0),
                chairDot: Color(red: 222.0 / 255.0, green: 58.0 / 255.0, blue: 42.0 / 255.0)
            )
        case 1:
            // Classic cerulean enamel peg (Brand's #1369a0)
            return CribbageTrackTone(
                inlay: Color(red: 22.0 / 255.0, green: 73.0 / 255.0, blue: 112.0 / 255.0),
                pegSpecular: Color(red: 240.0 / 255.0, green: 1.0, blue: 249.0 / 255.0),
                pegLight: Color(red: 75.0 / 255.0, green: 186.0 / 255.0, blue: 237.0 / 255.0),
                pegMid: Color(red: 19.0 / 255.0, green: 105.0 / 255.0, blue: 160.0 / 255.0),
                pegDark: Color(red: 7.0 / 255.0, green: 39.0 / 255.0, blue: 65.0 / 255.0),
                chairDot: Color(red: 56.0 / 255.0, green: 158.0 / 255.0, blue: 218.0 / 255.0)
            )
        case 2:
            // Pine emerald enamel peg (3-player track)
            return CribbageTrackTone(
                inlay: Color(red: 24.0 / 255.0, green: 96.0 / 255.0, blue: 56.0 / 255.0),
                pegSpecular: Color(red: 240.0 / 255.0, green: 1.0, blue: 244.0 / 255.0),
                pegLight: Color(red: 92.0 / 255.0, green: 214.0 / 255.0, blue: 141.0 / 255.0),
                pegMid: Color(red: 27.0 / 255.0, green: 138.0 / 255.0, blue: 75.0 / 255.0),
                pegDark: Color(red: 10.0 / 255.0, green: 61.0 / 255.0, blue: 32.0 / 255.0),
                chairDot: Color(red: 46.0 / 255.0, green: 176.0 / 255.0, blue: 102.0 / 255.0)
            )
        default:
            // Burnished bronze enamel peg (4-track fallback)
            return CribbageTrackTone(
                inlay: Color(red: 120.0 / 255.0, green: 72.0 / 255.0, blue: 28.0 / 255.0),
                pegSpecular: Color(red: 1.0, green: 244.0 / 255.0, blue: 224.0 / 255.0),
                pegLight: Color(red: 216.0 / 255.0, green: 155.0 / 255.0, blue: 78.0 / 255.0),
                pegMid: Color(red: 156.0 / 255.0, green: 98.0 / 255.0, blue: 29.0 / 255.0),
                pegDark: Color(red: 71.0 / 255.0, green: 40.0 / 255.0, blue: 8.0 / 255.0),
                chairDot: Color(red: 184.0 / 255.0, green: 122.0 / 255.0, blue: 36.0 / 255.0)
            )
        }
    }
}

/// Lacquered honey-birch wooden Cribbage board modeled on Brand's `board.mjs`:
/// endgrain bevel, woodgrain streaks, brass corner screws, drilled 5-hole streets with curved
/// U-turn bends at 30/60/90/120, skunk line at 90 (or 30 on 61-hole games), 121 finish hole,
/// 3D glossy pegs with arc leapfrog animation, and 2-tier static-width player names on the left plaque.
struct CribbageWoodBoardView: View {
    @Environment(\.tableSeats) private var tableSeats
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let tracks: [CribbagePegTrackWire]
    let targetScore: Int
    var selfSeatID: String = ""
    var compact: Bool = false
    var landscapeCompact: Bool = false

    @State private var lastFrontScores: [String: Int] = [:]
    @State private var lastBackScores: [String: Int] = [:]
    @State private var activeLeaps: [String: PegLeapAnimation] = [:]

    private struct PegLeapAnimation: Equatable {
        let token: UUID
        let fromScore: Int
        let toScore: Int
        var progress: CGFloat
    }

    private var boardHeight: CGFloat {
        let count = max(2, tracks.count)
        let hasPartners = tracks.contains { $0.members.count > 1 }
        if count <= 2 {
            if landscapeCompact { return hasPartners ? 104 : 84 }
            return compact ? (hasPartners ? 126 : 98) : (hasPartners ? 164 : 138)
        } else if count == 3 {
            if landscapeCompact { return 112 }
            return compact ? 136 : 178
        } else {
            if landscapeCompact { return 126 }
            return compact ? 160 : 216
        }
    }

    private var maxBoardWidth: CGFloat {
        compact ? 560 : 860
    }

    private var scoreFingerprint: [Int] {
        tracks.flatMap { [$0.frontPeg, $0.backPeg] }
    }

    private var accessibilityBoardSummary: String {
        let parts = tracks.map { track -> String in
            let names = track.members
                .map { tableSeats.displayName($0, selfSeatID: selfSeatID) }
                .joined(separator: " and ")
            let unit = track.frontPeg == 1 ? "point" : "points"
            return "\(names) \(track.frontPeg) \(unit)"
        }
        return parts.joined(separator: ", ") + ". First to \(targetScore)."
    }

    var body: some View {
        GeometryReader { geo in
            let hasPartnerTrack = tracks.contains { $0.members.count > 1 }
            let metrics = CribbageBoardMetrics(
                size: geo.size,
                trackCount: max(1, tracks.count),
                targetScore: targetScore,
                compact: compact,
                landscapeCompact: landscapeCompact,
                hasPartnerTrack: hasPartnerTrack
            )
            let isDark = colorScheme == .dark

            ZStack(alignment: .topLeading) {
                woodBoardCanvas(metrics: metrics, isDark: isDark)

                // Left wood plaque with 2-tier static-width player names & tabular scores
                leftWoodPlaque(metrics: metrics, isDark: isDark)

                // 3D glossy pegs (rear stationary + front leaping smoothly around the bend)
                pegsOverlay(metrics: metrics)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .shadow(
                color: Color(red: 4.0 / 255.0, green: 15.0 / 255.0, blue: 11.0 / 255.0).opacity(isDark ? 0.62 : 0.48),
                radius: compact ? 4 : 7,
                x: 1,
                y: compact ? 3 : 5
            )
        }
        .frame(maxWidth: maxBoardWidth)
        .frame(height: boardHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityBoardSummary)
        .onAppear {
            seedScoreSnapshot()
        }
        .onChange(of: scoreFingerprint) { _, _ in
            handleScoreUpdates()
        }
    }

    // MARK: - Peg Leapfrog State Tracking

    private func seedScoreSnapshot() {
        for track in tracks {
            lastFrontScores[track.teamID] = track.frontPeg
            lastBackScores[track.teamID] = track.backPeg
        }
    }

    private func handleScoreUpdates() {
        for track in tracks {
            let id = track.teamID
            let prevFront = lastFrontScores[id] ?? track.frontPeg
            let prevBack = lastBackScores[id] ?? track.backPeg
            let newFront = track.frontPeg
            let newBack = track.backPeg

            if newFront > prevFront {
                let delta = newFront - prevFront
                // Authentic Cribbage leapfrog: the rear peg lifts out of `prevBack` (or start0 when starting at 0)
                // and arcs smoothly over the anchored front peg into `newFront`.
                let launchScore = prevFront == 0 ? -1 : prevBack
                if reduceMotion {
                    activeLeaps[id] = nil
                } else {
                    let token = UUID()
                    let duration = min(1.18, 0.76 + Double(min(delta, 24)) * 0.032)
                    var resetTx = Transaction()
                    resetTx.disablesAnimations = true
                    withTransaction(resetTx) {
                        activeLeaps[id] = PegLeapAnimation(token: token, fromScore: launchScore, toScore: newFront, progress: 0)
                    }
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(20))
                        guard activeLeaps[id]?.token == token else { return }
                        withAnimation(.timingCurve(0.28, 0.0, 0.22, 1.0, duration: duration)) {
                            activeLeaps[id]?.progress = 1.0
                        }
                    }
                }
            } else if newFront < prevFront {
                activeLeaps[id] = nil
            }

            lastFrontScores[id] = newFront
            lastBackScores[id] = newBack
        }
    }

    // MARK: - Lacquered Birch Wood Canvas

    private func woodBoardCanvas(metrics: CribbageBoardMetrics, isDark: Bool) -> some View {
        Canvas { ctx, size in
            let slabRect = metrics.slabRect
            let cornerR = metrics.slabCornerRadius
            let endgrainRect = CGRect(
                x: slabRect.minX,
                y: slabRect.minY + metrics.endgrainThickness,
                width: slabRect.width,
                height: slabRect.height
            )

            // 1. 3D Endgrain wood thickness beneath the top face
            let endgrainPath = Path(roundedRect: endgrainRect, cornerRadius: cornerR, style: .continuous)
            ctx.fill(
                endgrainPath,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: woodColor(0xDA9A5E, dark: isDark), location: 0.0),
                        .init(color: woodColor(0x80431F, dark: isDark), location: 0.50),
                        .init(color: woodColor(0xA45729, dark: isDark), location: 0.72),
                        .init(color: woodColor(0x5E2E17, dark: isDark), location: 1.0),
                    ]),
                    startPoint: CGPoint(x: endgrainRect.minX + endgrainRect.width * 0.1, y: endgrainRect.minY),
                    endPoint: CGPoint(x: endgrainRect.minX + endgrainRect.width * 0.7, y: endgrainRect.maxY)
                )
            )

            // 2. Lacquered honey-birch face
            let facePath = Path(roundedRect: slabRect, cornerRadius: cornerR, style: .continuous)
            ctx.fill(
                facePath,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: woodColor(0xE1AA6B, dark: isDark), location: 0.0),
                        .init(color: woodColor(0xEFC381, dark: isDark), location: 0.15),
                        .init(color: woodColor(0xE9B579, dark: isDark), location: 0.32),
                        .init(color: woodColor(0xF3C98D, dark: isDark), location: 0.54),
                        .init(color: woodColor(0xE5AF6D, dark: isDark), location: 0.83),
                        .init(color: woodColor(0xD59154, dark: isDark), location: 1.0),
                    ]),
                    startPoint: CGPoint(x: slabRect.minX, y: slabRect.minY),
                    endPoint: CGPoint(x: slabRect.minX + slabRect.width * 0.06, y: slabRect.maxY)
                )
            )

            // 3. Clipped woodgrain streaks, engraved seams, colored U-turn inlays, street ticks, brass pins
            ctx.drawLayer { layer in
                let innerClipRect = slabRect.insetBy(dx: 1.8, dy: 1.8)
                layer.clip(to: Path(roundedRect: innerClipRect, cornerRadius: max(4, cornerR - 2), style: .continuous))

                // Subtle organic flowing woodgrain streaks (modeled on board.mjs)
                let grainCount = compact ? 34 : 52
                let darkGrain = woodColor(0x7D3B20, dark: isDark)
                let lightGrain = woodColor(0xFFE399, dark: isDark)
                for i in 0..<grainCount {
                    let t = CGFloat(i) / CGFloat(max(1, grainCount - 1))
                    let baseY = slabRect.minY + t * slabRect.height
                    let wave1 = sin(Double(i) / 4.2) * Double(slabRect.height) * 0.08
                    let wave2 = sin(Double(i) * 2.7) * 2.2
                    let wave3 = cos(Double(i) * 1.1) * 2.4
                    var grain = Path()
                    grain.move(to: CGPoint(x: slabRect.minX - 18, y: baseY))
                    grain.addQuadCurve(
                        to: CGPoint(x: slabRect.minX + slabRect.width * 0.34, y: baseY + CGFloat(wave2)),
                        control: CGPoint(x: slabRect.minX + slabRect.width * 0.16, y: baseY + CGFloat(wave1))
                    )
                    grain.addQuadCurve(
                        to: CGPoint(x: slabRect.minX + slabRect.width * 0.68, y: baseY + CGFloat(wave3)),
                        control: CGPoint(x: slabRect.minX + slabRect.width * 0.50, y: baseY - CGFloat(wave2))
                    )
                    grain.addLine(to: CGPoint(x: slabRect.maxX + 18, y: baseY + 1.5))
                    let isLightStreak = i.isMultiple(of: 4)
                    let opacity: Double = i.isMultiple(of: 6) ? (isDark ? 0.14 : 0.18) : (isDark ? 0.08 : 0.10)
                    let strokeW: CGFloat = 0.28 + CGFloat(i % 5) * 0.15
                    layer.stroke(
                        grain,
                        with: .color((isLightStreak ? lightGrain : darkGrain).opacity(opacity)),
                        lineWidth: strokeW
                    )
                }

                // Horizontal engraved track-separator seams
                let seamDark = woodColor(0x6C3723, dark: isDark).opacity(0.54)
                let seamLight = woodColor(0xFFF1B4, dark: isDark).opacity(isDark ? 0.30 : 0.46)
                for seamY in metrics.horizontalSeamYs {
                    var darkLine = Path()
                    darkLine.move(to: CGPoint(x: slabRect.minX + 5, y: seamY))
                    darkLine.addLine(to: CGPoint(x: metrics.plaqueDividerX - 4, y: seamY))
                    darkLine.move(to: CGPoint(x: metrics.plaqueDividerX + 6, y: seamY))
                    darkLine.addLine(to: CGPoint(x: metrics.bendApexX + metrics.bendRadius * 0.55, y: seamY))
                    layer.stroke(darkLine, with: .color(seamDark), lineWidth: compact ? 1.0 : 1.5)

                    var brightLine = Path()
                    brightLine.move(to: CGPoint(x: slabRect.minX + 5, y: seamY + 1))
                    brightLine.addLine(to: CGPoint(x: metrics.plaqueDividerX - 4, y: seamY + 1))
                    brightLine.move(to: CGPoint(x: metrics.plaqueDividerX + 6, y: seamY + 1))
                    brightLine.addLine(to: CGPoint(x: metrics.bendApexX + metrics.bendRadius * 0.55, y: seamY + 1))
                    layer.stroke(brightLine, with: .color(seamLight), lineWidth: 0.9)
                }

                // Vertical engraved dividers separating Name Plaque and Start Box
                let vDividerColor = woodColor(0x68311A, dark: isDark).opacity(0.56)
                for vx in [metrics.plaqueDividerX, metrics.startDividerX] {
                    var vLine = Path()
                    vLine.move(to: CGPoint(x: vx, y: slabRect.minY + (compact ? 6 : 10)))
                    vLine.addLine(to: CGPoint(x: vx, y: slabRect.maxY - (compact ? 6 : 10)))
                    layer.stroke(vLine, with: .color(vDividerColor), lineWidth: compact ? 1.0 : 1.4)
                }

                // Subtle 5-hole street dividers across every track
                let streetTickColor = woodColor(0x6C341D, dark: isDark).opacity(0.46)
                for groupIdx in 1...5 {
                    let gx = metrics.streetDividerX(afterGroup: groupIdx)
                    for trackIdx in 0..<metrics.trackCount {
                        let band = metrics.trackBand(trackIdx)
                        var tick = Path()
                        tick.move(to: CGPoint(x: gx, y: band.minY))
                        tick.addLine(to: CGPoint(x: gx, y: band.maxY))
                        layer.stroke(tick, with: .color(streetTickColor), lineWidth: compact ? 0.75 : 1.0)
                    }
                }

                // Skunk line at hole 90 (for 121 game) or hole 30 (for 61 game) right before the bend!
                let skunkX = metrics.skunkLineX
                let skunkInk = Color(red: 162.0 / 255.0, green: 36.0 / 255.0, blue: 26.0 / 255.0).opacity(0.72)
                for trackIdx in 0..<metrics.trackCount {
                    let band = metrics.trackBand(trackIdx)
                    var skunkLine = Path()
                    skunkLine.move(to: CGPoint(x: skunkX, y: band.minY - 1))
                    skunkLine.addLine(to: CGPoint(x: skunkX, y: band.maxY + 1))
                    layer.stroke(skunkLine, with: .color(skunkInk), lineWidth: compact ? 1.15 : 1.65)
                }

                // Colored inlaid track lines sweeping cleanly around the curved U-turn bend!
                let inlayWidth: CGFloat = landscapeCompact ? 1.5 : (compact ? 1.85 : 2.8)
                for trackIdx in 0..<metrics.trackCount {
                    let tone = CribbageTrackTone.forIndex(trackIdx)
                    let outY = metrics.outboundY(for: trackIdx)
                    let backY = metrics.returnY(for: trackIdx)
                    let bendCenterY = (outY + backY) / 2.0
                    let radius = abs(backY - outY) / 2.0
                    let startX = metrics.plaqueDividerX + 4
                    let endX = metrics.finishHoleX
                    let bendJoinX = metrics.bendJoinX
                    let curvesDown = backY > outY

                    var lanePath = Path()
                    lanePath.move(to: CGPoint(x: startX, y: outY))
                    lanePath.addLine(to: CGPoint(x: bendJoinX, y: outY))
                    lanePath.addArc(
                        center: CGPoint(x: bendJoinX, y: bendCenterY),
                        radius: radius,
                        startAngle: .degrees(curvesDown ? -90 : 90),
                        endAngle: .degrees(curvesDown ? 90 : -90),
                        clockwise: !curvesDown
                    )
                    lanePath.addLine(to: CGPoint(x: endX, y: backY))
                    layer.stroke(
                        lanePath,
                        with: .color(tone.inlay.opacity(0.86)),
                        style: StrokeStyle(lineWidth: inlayWidth, lineCap: .round, lineJoin: .round)
                    )
                }

                // Drilled circular holes (start box holes, 30 out + 30 back per track, and brass finish holes)
                for trackIdx in 0..<metrics.trackCount {
                    let outY = metrics.outboundY(for: trackIdx)
                    let backY = metrics.returnY(for: trackIdx)

                    // Two starting holes in the start box
                    drawHole(in: &layer, at: CGPoint(x: metrics.startHole0X, y: outY), radius: metrics.holeRadius, isDark: isDark)
                    drawHole(in: &layer, at: CGPoint(x: metrics.startHole1X, y: outY), radius: metrics.holeRadius, isDark: isDark)

                    // Brass-ringed Finish / Game Hole (`121` or `61`) at end of return lane
                    drawFinishHole(
                        in: &layer,
                        at: CGPoint(x: metrics.finishHoleX, y: backY),
                        radius: metrics.holeRadius * 1.15,
                        isDark: isDark
                    )

                    // 30 outbound holes + 30 return holes grouped in 5s
                    for slot in 1...30 {
                        let x = metrics.slotX(slot)
                        drawHole(in: &layer, at: CGPoint(x: x, y: outY), radius: metrics.holeRadius, isDark: isDark)
                        drawHole(in: &layer, at: CGPoint(x: x, y: backY), radius: metrics.holeRadius, isDark: isDark)
                    }
                }

                // Engraved serif street numerals (`5  10  15  20  25  30`) + Skunk `S` marker
                let railFontSize: CGFloat = landscapeCompact ? 7.5 : (compact ? 8.5 : 11.5)
                let railInk = woodColor(0x502410, dark: isDark).opacity(0.92)
                for idx in 1...6 {
                    let val = idx * 5
                    let x = metrics.slotX(val)
                    let label = Text("\(val)")
                        .font(.custom("Georgia-Bold", size: railFontSize))
                        .foregroundStyle(railInk)
                    layer.draw(label, at: CGPoint(x: x, y: metrics.topRailY), anchor: .center)
                    layer.draw(label, at: CGPoint(x: x, y: metrics.bottomRailY), anchor: .center)
                }

                // Engraved Skunk line badge (`S` / `S 90`) tucked cleanly in the open wood right of the U-turn bend
                let skunkBadgeX = min(slabRect.maxX - (compact ? 6.5 : 11), metrics.bendApexX + (compact ? 7.5 : 13))
                if targetScore > 65 && !compact {
                    let sMark = Text("S")
                        .font(.custom("Georgia-Bold", size: 11))
                        .foregroundStyle(skunkInk.opacity(1.0))
                    let ninetyMark = Text("90")
                        .font(.custom("Georgia-Bold", size: 9.5))
                        .foregroundStyle(skunkInk.opacity(0.95))
                    layer.draw(sMark, at: CGPoint(x: skunkBadgeX, y: slabRect.midY - 6), anchor: .center)
                    layer.draw(ninetyMark, at: CGPoint(x: skunkBadgeX, y: slabRect.midY + 6), anchor: .center)
                } else {
                    let sMark = Text("S")
                        .font(.custom("Georgia-Bold", size: landscapeCompact ? 8.5 : 9.5))
                        .foregroundStyle(skunkInk.opacity(1.0))
                    layer.draw(sMark, at: CGPoint(x: skunkBadgeX, y: slabRect.midY), anchor: .center)
                }

                // Four slotted brass corner pins tucked cleanly inside the slab corners
                let pinInsetX: CGFloat = compact ? 7.5 : 11
                let pinInsetY: CGFloat = compact ? 7.5 : 10.5
                let pinR: CGFloat = compact ? 2.3 : 3.5
                let pinPositions = [
                    CGPoint(x: slabRect.minX + pinInsetX, y: slabRect.minY + pinInsetY),
                    CGPoint(x: slabRect.minX + pinInsetX, y: slabRect.maxY - pinInsetY),
                    CGPoint(x: slabRect.maxX - pinInsetX, y: slabRect.minY + pinInsetY),
                    CGPoint(x: slabRect.maxX - pinInsetX, y: slabRect.maxY - pinInsetY),
                ]
                for pt in pinPositions {
                    drawBrassPin(in: &layer, at: pt, radius: pinR, isDark: isDark)
                }
            }

            // 4. Outer dark walnut edge & inner warm lacquer bevel highlight
            ctx.stroke(
                facePath,
                with: .color(woodColor(0x783B21, dark: isDark)),
                lineWidth: compact ? 1.2 : 1.6
            )
            let bevelPath = Path(
                roundedRect: slabRect.insetBy(dx: 1.5, dy: 1.5),
                cornerRadius: max(3, cornerR - 1.5),
                style: .continuous
            )
            ctx.stroke(
                bevelPath,
                with: .color(woodColor(0xFFE5A6, dark: isDark).opacity(isDark ? 0.55 : 0.85)),
                lineWidth: compact ? 1.4 : 2.1
            )
        }
    }

    private func drawHole(in ctx: inout GraphicsContext, at pt: CGPoint, radius: CGFloat, isDark: Bool) {
        let rx = radius
        let ry = radius * 0.90
        // Lower bright wood rim highlight (catches top light)
        let highlightRect = CGRect(x: pt.x - rx * 0.96, y: pt.y - ry + radius * 0.28, width: rx * 1.92, height: ry * 2)
        ctx.fill(
            Path(ellipseIn: highlightRect),
            with: .color(woodColor(0xFFE8AD, dark: isDark).opacity(isDark ? 0.58 : 0.86))
        )
        // Dark conical drilled pit
        let boreRect = CGRect(x: pt.x - rx, y: pt.y - ry, width: rx * 2, height: ry * 2)
        let borePath = Path(ellipseIn: boreRect)
        ctx.fill(
            borePath,
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: Color(red: 35.0 / 255.0, green: 15.0 / 255.0, blue: 11.0 / 255.0), location: 0.0),
                    .init(color: Color(red: 70.0 / 255.0, green: 34.0 / 255.0, blue: 23.0 / 255.0), location: 0.65),
                    .init(color: Color(red: 145.0 / 255.0, green: 82.0 / 255.0, blue: 47.0 / 255.0), location: 1.0),
                ]),
                startPoint: CGPoint(x: boreRect.midX, y: boreRect.minY),
                endPoint: CGPoint(x: boreRect.midX, y: boreRect.maxY)
            )
        )
        ctx.stroke(borePath, with: .color(woodColor(0x61331F, dark: isDark).opacity(0.85)), lineWidth: max(0.5, radius * 0.20))
    }

    private func drawFinishHole(in ctx: inout GraphicsContext, at pt: CGPoint, radius: CGFloat, isDark: Bool) {
        let ringR = radius * 1.55
        let ringRect = CGRect(x: pt.x - ringR, y: pt.y - ringR * 0.92, width: ringR * 2, height: ringR * 1.84)
        ctx.stroke(
            Path(ellipseIn: ringRect),
            with: .color(woodColor(0xFFF1B0, dark: isDark).opacity(0.88)),
            lineWidth: compact ? 0.9 : 1.4
        )
        drawHole(in: &ctx, at: pt, radius: radius, isDark: isDark)
    }

    private func drawBrassPin(in ctx: inout GraphicsContext, at pt: CGPoint, radius: CGFloat, isDark: Bool) {
        let shadowRect = CGRect(x: pt.x - radius * 1.08, y: pt.y - radius * 0.85 + 0.9, width: radius * 2.16, height: radius * 2.0)
        ctx.fill(Path(ellipseIn: shadowRect), with: .color(woodColor(0x803F1F, dark: isDark).opacity(0.85)))

        let capRect = CGRect(x: pt.x - radius, y: pt.y - radius * 0.92, width: radius * 2, height: radius * 1.84)
        ctx.fill(
            Path(ellipseIn: capRect),
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: woodColor(0x845124, dark: isDark), location: 0.0),
                    .init(color: woodColor(0xFFF1B0, dark: isDark), location: 0.26),
                    .init(color: woodColor(0xDBAC52, dark: isDark), location: 0.48),
                    .init(color: woodColor(0x975829, dark: isDark), location: 0.84),
                    .init(color: woodColor(0xF4D27D, dark: isDark), location: 1.0),
                ]),
                startPoint: CGPoint(x: capRect.minX, y: capRect.minY + capRect.height * 0.1),
                endPoint: CGPoint(x: capRect.maxX, y: capRect.minY + capRect.height * 0.1)
            )
        )

        var slot = Path()
        slot.move(to: CGPoint(x: pt.x - radius * 0.52, y: pt.y + radius * 0.48))
        slot.addLine(to: CGPoint(x: pt.x + radius * 0.52, y: pt.y - radius * 0.25))
        ctx.stroke(slot, with: .color(woodColor(0x7F4825, dark: isDark)), lineWidth: max(0.65, radius * 0.26))
    }

    private func woodColor(_ hex: Int, dark: Bool) -> Color {
        let scale: Double = dark ? 0.84 : 1.0
        let r = Double((hex >> 16) & 0xFF) / 255.0 * scale
        let g = Double((hex >> 8) & 0xFF) / 255.0 * scale
        let b = Double(hex & 0xFF) / 255.0 * (dark ? 0.80 : 1.0)
        return Color(red: r, green: g, blue: b)
    }

    // MARK: - Left Wood Plaque (16-Char 4-Tier Player Names + Tabular Scores)

    private func leftWoodPlaque(metrics: CribbageBoardMetrics, isDark: Bool) -> some View {
        let ink = Color(
            red: (isDark ? 50.0 : 66.0) / 255.0,
            green: (isDark ? 20.0 : 29.0) / 255.0,
            blue: (isDark ? 9.0 : 12.0) / 255.0
        )
        let plaqueX = metrics.slabRect.minX + (compact ? 10 : 16)
        let plaqueW = max(56, metrics.plaqueDividerX - plaqueX - (compact ? 4 : 8))
        let preferredNameSize: CGFloat = {
            if tracks.count >= 3 { return landscapeCompact ? 12 : (compact ? 12 : 14) }
            if landscapeCompact { return 12 }
            return compact ? 13 : 16
        }()
        let scoreSize: CGFloat = {
            if tracks.count >= 3 { return landscapeCompact ? 13 : (compact ? 15 : 20) }
            if landscapeCompact { return 14.5 }
            return compact ? 17.5 : 24
        }()

        return ZStack(alignment: .topLeading) {
            ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                let band = metrics.plaqueRowRect(for: idx)
                let tone = CribbageTrackTone.forIndex(idx)
                let memberNames = track.members.map { tableSeats.displayName($0, selfSeatID: selfSeatID) }
                let isLapTwo = targetScore > 65 && track.frontPeg > 60

                VStack(spacing: memberNames.count > 1 ? 0.5 : (tracks.count >= 3 ? 0 : (compact ? 1 : 2))) {
                    HStack(alignment: .center, spacing: 3.5) {
                        Circle()
                            .fill(tone.pegMid)
                            .frame(width: compact ? 5.5 : 7, height: compact ? 5.5 : 7)
                            .overlay(Circle().strokeBorder(Color(red: 54.0 / 255.0, green: 30.0 / 255.0, blue: 19.0 / 255.0).opacity(0.65), lineWidth: 0.7))
                        VStack(spacing: 0.5) {
                            ForEach(Array(memberNames.enumerated()), id: \.offset) { _, memberName in
                                let baseSize = CGFloat(PlayerName.displayFontSize(for: memberName, preferred: Double(preferredNameSize)))
                                let maxNameSize: CGFloat = (memberNames.count > 1 && landscapeCompact)
                                    ? 12
                                    : ((memberNames.count > 1 && compact) ? 13.5 : (landscapeCompact ? 13.5 : baseSize))
                                let nameSize = min(baseSize, maxNameSize)
                                let nameMinScale = CGFloat(PlayerName.minimumScaleFactor(for: memberName, nominalSize: Double(nameSize)))
                                Text(memberName)
                                    .font(.system(size: nameSize, weight: .semibold, design: .serif))
                                    .foregroundStyle(ink)
                                    .lineLimit(1)
                                    .minimumScaleFactor(nameMinScale)
                            }
                        }
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(track.frontPeg)")
                            .font(.custom("Georgia-Bold", size: scoreSize).monospacedDigit())
                            .foregroundStyle(ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        if isLapTwo {
                            Text("2nd")
                                .font(.system(size: compact ? 7.5 : 9, weight: .bold))
                                .foregroundStyle(tone.inlay.opacity(0.92))
                        }
                    }
                }
                .frame(width: plaqueW, height: band.height, alignment: .center)
                .position(x: plaqueX + plaqueW / 2.0, y: band.midY)
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - 3D Glossy Pegs Overlay

    private func pegsOverlay(metrics: CribbageBoardMetrics) -> some View {
        let pegScale = metrics.pegScale
        let maxLift: CGFloat = landscapeCompact ? 14 : (compact ? 19 : 29)

        return ZStack(alignment: .topLeading) {
            ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                let tone = CribbageTrackTone.forIndex(idx)
                let leap = activeLeaps[track.teamID]
                let isLeaping = leap != nil && (leap?.progress ?? 1) < 0.995

                // Stationary anchor peg (at backPeg, or start hole 0 when frontPeg == 0)
                let anchorScore = track.frontPeg == 0 ? -1 : track.backPeg
                let anchorPoint = metrics.pegPoint(
                    forScore: anchorScore,
                    trackIndex: idx,
                    isSecondAtSameHole: track.frontPeg > 0 && track.frontPeg == track.backPeg
                )
                CribbagePeg3D(tone: tone, scale: pegScale, lift: 0, lapTwoCollar: targetScore > 65 && anchorScore > 60)
                    .position(anchorPoint)
                    .zIndex(Double(idx * 2 + 1))

                // Active front peg (either resting at frontPeg or leaping smoothly from old backPeg -> new frontPeg!)
                let frontPoint = metrics.pegPoint(forScore: track.frontPeg, trackIndex: idx, isSecondAtSameHole: false)
                let fromPoint: CGPoint = {
                    if let leap {
                        return metrics.pegPoint(forScore: leap.fromScore, trackIndex: idx, isSecondAtSameHole: false)
                    }
                    return frontPoint
                }()
                let targetPoint: CGPoint = {
                    if let leap {
                        return metrics.pegPoint(forScore: leap.toScore, trackIndex: idx, isSecondAtSameHole: false)
                    }
                    return frontPoint
                }()

                CribbageLeapingPegView(
                    tone: tone,
                    scale: pegScale,
                    from: fromPoint,
                    to: targetPoint,
                    maxLift: maxLift,
                    lapTwoCollar: targetScore > 65 && track.frontPeg > 60,
                    progress: leap?.progress ?? 1.0
                )
                .zIndex(isLeaping ? 120.0 + Double(idx) : Double(idx * 2 + 2))
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Board Geometry & Curved U-Turn Track Coordinate Math

private struct CribbageBoardMetrics {
    let size: CGSize
    let trackCount: Int
    let targetScore: Int
    let compact: Bool
    let landscapeCompact: Bool
    let hasPartnerTrack: Bool

    var endgrainThickness: CGFloat { compact ? 2.5 : 4.0 }
    var slabCornerRadius: CGFloat { compact ? 10 : 14 }

    var slabRect: CGRect {
        CGRect(x: 0, y: 0, width: size.width, height: max(40, size.height - endgrainThickness))
    }

    var plaqueDividerX: CGFloat {
        let ratio: CGFloat = landscapeCompact ? 0.24 : (compact ? (hasPartnerTrack ? 0.31 : 0.285) : (hasPartnerTrack ? 0.23 : 0.21))
        let minW: CGFloat = landscapeCompact ? 96 : (compact ? 104 : 126)
        let maxW: CGFloat = compact ? 132 : 190
        return min(maxW, max(minW, slabRect.width * ratio))
    }

    var startBoxWidth: CGFloat {
        landscapeCompact ? 20 : (compact ? 25 : 46)
    }

    var startDividerX: CGFloat {
        plaqueDividerX + startBoxWidth
    }

    var startHole0X: CGFloat {
        plaqueDividerX + startBoxWidth * 0.30
    }

    var startHole1X: CGFloat {
        plaqueDividerX + startBoxWidth * 0.70
    }

    var finishHoleX: CGFloat {
        plaqueDividerX + startBoxWidth * 0.50
    }

    var topRailY: CGFloat {
        let pad: CGFloat = landscapeCompact ? 7 : (compact ? 8.5 : 12.5)
        return slabRect.minY + pad
    }

    var bottomRailY: CGFloat {
        let pad: CGFloat = landscapeCompact ? 7 : (compact ? 8.5 : 12.5)
        return slabRect.maxY - pad
    }

    private var innerTopY: CGFloat {
        slabRect.minY + (landscapeCompact ? 13 : (compact ? 16 : 23))
    }

    private var innerBottomY: CGFloat {
        slabRect.maxY - (landscapeCompact ? 13 : (compact ? 16 : 23))
    }

    private var trackHeight: CGFloat {
        let total = max(24, innerBottomY - innerTopY)
        return total / CGFloat(max(1, trackCount))
    }

    var bendRadius: CGFloat {
        let pairGap = abs(returnY(for: 0) - outboundY(for: 0))
        return max(4.5, pairGap / 2.0)
    }

    var rightEdgePadding: CGFloat {
        bendRadius + (compact ? 17 : 28)
    }

    private var firstHoleX: CGFloat {
        startDividerX + (compact ? 6.5 : 12)
    }

    private var holeStep: CGFloat {
        let lastX = max(firstHoleX + 40, slabRect.maxX - rightEdgePadding - (compact ? 4 : 9))
        // 30 holes = 29 pitches + 5 inter-group gaps of 0.5 pitch each = 31.5 units (exact board.mjs 12/24 ratio)
        return (lastX - firstHoleX) / 31.5
    }

    func slotX(_ slot: Int) -> CGFloat {
        let clamped = min(30, max(1, slot))
        let groupsBefore = (clamped - 1) / 5
        return firstHoleX + CGFloat(clamped - 1) * holeStep + CGFloat(groupsBefore) * (holeStep * 0.5)
    }

    func streetDividerX(afterGroup groupIndex: Int) -> CGFloat {
        let leftHole = slotX(groupIndex * 5)
        let rightHole = slotX(groupIndex * 5 + 1)
        return (leftHole + rightHole) / 2.0
    }

    var bendJoinX: CGFloat {
        slotX(30) + holeStep * 0.72
    }

    var bendApexX: CGFloat {
        bendJoinX + bendRadius
    }

    var skunkLineX: CGFloat {
        slotX(30) + holeStep * 0.44
    }

    var holeRadius: CGFloat {
        let maxR: CGFloat = landscapeCompact ? 1.8 : (compact ? 2.15 : 3.8)
        let minR: CGFloat = 1.45
        return min(maxR, max(minR, holeStep * 0.25))
    }

    var pegScale: CGFloat {
        if landscapeCompact { return 0.50 }
        if compact { return 0.60 }
        return min(1.0, max(0.76, slabRect.height / 142.0))
    }

    func outboundY(for trackIdx: Int) -> CGFloat {
        if trackCount == 2 {
            // Exact Brand mirror symmetry: Track 0 outbound is top outer; Track 1 outbound is bottom outer!
            let total = innerBottomY - innerTopY
            return trackIdx == 0
                ? innerTopY + total * 0.13
                : innerTopY + total * 0.87
        }
        let bandTop = innerTopY + CGFloat(trackIdx) * trackHeight
        return bandTop + trackHeight * 0.28
    }

    func returnY(for trackIdx: Int) -> CGFloat {
        if trackCount == 2 {
            let total = innerBottomY - innerTopY
            return trackIdx == 0
                ? innerTopY + total * 0.365
                : innerTopY + total * 0.635
        }
        let bandTop = innerTopY + CGFloat(trackIdx) * trackHeight
        return bandTop + trackHeight * 0.72
    }

    var horizontalSeamYs: [CGFloat] {
        guard trackCount >= 2 else { return [] }
        if trackCount == 2 {
            return [(innerTopY + innerBottomY) / 2.0]
        }
        return (1..<trackCount).map { i in
            innerTopY + CGFloat(i) * trackHeight
        }
    }

    func trackBand(_ trackIdx: Int) -> (minY: CGFloat, maxY: CGFloat) {
        let a = outboundY(for: trackIdx)
        let b = returnY(for: trackIdx)
        let pad = holeRadius + (compact ? 2.0 : 3.5)
        return (min(a, b) - pad, max(a, b) + pad)
    }

    func plaqueRowRect(for trackIdx: Int) -> CGRect {
        let usableTop = slabRect.minY + (compact ? 4 : 7)
        let usableH = max(20, slabRect.height - (compact ? 8 : 14))
        let rowH = usableH / CGFloat(max(1, trackCount))
        return CGRect(x: slabRect.minX, y: usableTop + CGFloat(trackIdx) * rowH, width: plaqueDividerX, height: rowH)
    }

    /// Maps any Cribbage score (`-1` start0, `0` start1, `1..120` looping twice around the 60-hole U-bend,
    /// and `targetScore` into the brass-ringed Finish Hole) to exact wood coordinates!
    func pegPoint(forScore score: Int, trackIndex: Int, isSecondAtSameHole: Bool) -> CGPoint {
        let outY = outboundY(for: trackIndex)
        let backY = returnY(for: trackIndex)

        if score < 0 {
            return CGPoint(x: startHole0X, y: outY)
        }
        if score == 0 {
            return CGPoint(x: isSecondAtSameHole ? startHole0X : startHole1X, y: outY)
        }
        if score >= targetScore {
            let offset: CGFloat = isSecondAtSameHole ? -4.5 : 0
            return CGPoint(x: finishHoleX + offset, y: backY)
        }

        let posInLap = ((score - 1) % 60) + 1
        let tinyNudge: CGFloat = isSecondAtSameHole ? (compact ? -3.5 : -5.5) : 0
        if posInLap <= 30 {
            return CGPoint(x: slotX(posInLap) + tinyNudge, y: outY)
        } else {
            let returnSlot = 61 - posInLap // 31 -> slot 30, ..., 60 -> slot 1
            return CGPoint(x: slotX(returnSlot) - tinyNudge, y: backY)
        }
    }
}

// MARK: - Animatable 3D Glossy Leaping Peg

private struct CribbageLeapingPegView: View, Animatable {
    let tone: CribbageTrackTone
    let scale: CGFloat
    let from: CGPoint
    let to: CGPoint
    let maxLift: CGFloat
    let lapTwoCollar: Bool
    var progress: CGFloat

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let u = max(0, min(1, progress))
        // Smoothstep horizontal travel delayed slightly so peg lifts vertically out of hole first!
        let p = max(0, min(1, (u - 0.14) / 0.72))
        let eased = p * p * (3.0 - 2.0 * p)
        let x = from.x + (to.x - from.x) * eased
        let y = from.y + (to.y - from.y) * eased
        let lift = sin(CGFloat.pi * u) * maxLift

        CribbagePeg3D(tone: tone, scale: scale, lift: lift, lapTwoCollar: lapTwoCollar)
            .position(x: x, y: y)
    }
}

/// Turned brass shank + glossy domed enamel peg modeled directly on Brand's `board.mjs` peg SVG.
private struct CribbagePeg3D: View {
    let tone: CribbageTrackTone
    let scale: CGFloat
    let lift: CGFloat
    let lapTwoCollar: Bool

    var body: some View {
        let brassGradient = LinearGradient(
            stops: [
                .init(color: Color(red: 132.0 / 255.0, green: 81.0 / 255.0, blue: 36.0 / 255.0), location: 0.0),
                .init(color: Color(red: 1.0, green: 241.0 / 255.0, blue: 176.0 / 255.0), location: 0.28),
                .init(color: Color(red: 219.0 / 255.0, green: 172.0 / 255.0, blue: 82.0 / 255.0), location: 0.50),
                .init(color: Color(red: 151.0 / 255.0, green: 88.0 / 255.0, blue: 41.0 / 255.0), location: 0.84),
                .init(color: Color(red: 244.0 / 255.0, green: 210.0 / 255.0, blue: 125.0 / 255.0), location: 1.0),
            ],
            startPoint: .leading,
            endPoint: .trailing
        )

        let domeGradient = RadialGradient(
            stops: [
                .init(color: tone.pegSpecular, location: 0.0),
                .init(color: tone.pegLight, location: 0.22),
                .init(color: tone.pegMid, location: 0.60),
                .init(color: tone.pegDark, location: 1.0),
            ],
            center: UnitPoint(x: 0.31, y: 0.24),
            startRadius: 0.5,
            endRadius: 11.5 * scale
        )

        ZStack {
            // Grounded wood cast shadow (shifts & softens smoothly as peg arcs into the air)
            Ellipse()
                .fill(Color(red: 53.0 / 255.0, green: 23.0 / 255.0, blue: 8.0 / 255.0).opacity(max(0.18, 0.44 - Double(lift) * 0.008)))
                .frame(width: 14.5 * scale * (1.0 + lift / 64.0), height: 8.0 * scale * (1.0 + lift / 64.0))
                .offset(x: 2.5 * scale + lift * 0.34, y: 1.5 * scale + lift * 0.14)

            // Peg brass stem + collar + glossy domed enamel head
            ZStack {
                // Tapered brass pin shank
                RoundedRectangle(cornerRadius: 2.2 * scale, style: .continuous)
                    .fill(brassGradient)
                    .overlay(
                        RoundedRectangle(cornerRadius: 2.2 * scale, style: .continuous)
                            .strokeBorder(Color(red: 72.0 / 255.0, green: 33.0 / 255.0, blue: 18.0 / 255.0), lineWidth: max(0.7, 1.0 * scale))
                    )
                    .frame(width: 5.8 * scale, height: 11.5 * scale)
                    .offset(y: -4.8 * scale)

                // Brass collar flange (brighter rim on Lap 2 so 61-120 reads at a glance)
                Ellipse()
                    .fill(brassGradient)
                    .overlay(
                        Ellipse()
                            .strokeBorder(
                                lapTwoCollar
                                    ? Color(red: 1.0, green: 244.0 / 255.0, blue: 182.0 / 255.0)
                                    : Color(red: 76.0 / 255.0, green: 40.0 / 255.0, blue: 13.0 / 255.0),
                                lineWidth: max(0.7, (lapTwoCollar ? 1.3 : 0.9) * scale)
                            )
                    )
                    .frame(width: 12.6 * scale, height: 6.8 * scale)
                    .offset(y: -6.4 * scale)

                // Glossy domed enamel cap
                Ellipse()
                    .fill(domeGradient)
                    .overlay(
                        Ellipse()
                            .strokeBorder(Color(red: 54.0 / 255.0, green: 30.0 / 255.0, blue: 19.0 / 255.0), lineWidth: max(0.85, 1.3 * scale))
                    )
                    .overlay(
                        Ellipse()
                            .strokeBorder(Color.white.opacity(0.55), lineWidth: max(0.45, 0.65 * scale))
                            .padding(.horizontal, 1.8 * scale)
                            .padding(.top, 1.2 * scale)
                            .padding(.bottom, 3.2 * scale)
                    )
                    .frame(width: 15.2 * scale, height: 13.8 * scale)
                    .offset(y: -11.4 * scale)
            }
            .scaleEffect(1.0 + lift / 185.0)
            .offset(y: -lift)
        }
        .frame(width: 24 * scale, height: 26 * scale)
    }
}
