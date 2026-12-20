import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

extension Image {
    init?(houseAsset name: String) {
        #if os(iOS)
        guard let image = UIImage(named: name) else { return nil }
        self.init(uiImage: image)
        #elseif canImport(AppKit)
        guard let image = NSImage(named: name) else { return nil }
        self.init(nsImage: image)
        #else
        return nil
        #endif
    }
}

/// Deterministic SVG path builder covering the absolute/relative commands used in
/// `site/illustrations/hosts.svg`, `HouseWordmark.svg`, and the `HouseMark` Ace-of-Hearts badge.
enum SVGPathBuilder {
    static func path(_ d: String) -> Path {
        var path = Path()
        let chars = Array(d.unicodeScalars)
        var i = 0
        let n = chars.count

        var current = CGPoint.zero
        var subpathStart = CGPoint.zero
        var command: UnicodeScalar? = nil

        func skipSeparators() {
            while i < n {
                let c = chars[i]
                if c == " " || c == "\t" || c == "\n" || c == "\r" || c == "," {
                    i += 1
                } else {
                    break
                }
            }
        }

        func isCommand(_ c: UnicodeScalar) -> Bool {
            (c >= "A" && c <= "Z") || (c >= "a" && c <= "z")
        }

        func nextNumber() -> CGFloat? {
            skipSeparators()
            guard i < n else { return nil }
            let start = i
            if chars[i] == "+" || chars[i] == "-" {
                i += 1
            }
            var hasDigits = false
            while i < n && chars[i] >= "0" && chars[i] <= "9" {
                hasDigits = true
                i += 1
            }
            if i < n && chars[i] == "." {
                i += 1
                while i < n && chars[i] >= "0" && chars[i] <= "9" {
                    hasDigits = true
                    i += 1
                }
            }
            guard hasDigits else {
                i = start
                return nil
            }
            if i < n && (chars[i] == "e" || chars[i] == "E") {
                let expStart = i
                i += 1
                if i < n && (chars[i] == "+" || chars[i] == "-") { i += 1 }
                var hasExp = false
                while i < n && chars[i] >= "0" && chars[i] <= "9" {
                    hasExp = true
                    i += 1
                }
                if !hasExp { i = expStart }
            }
            let slice = String(String.UnicodeScalarView(chars[start..<i]))
            return Double(slice).map { CGFloat($0) }
        }

        while i < n {
            skipSeparators()
            guard i < n else { break }
            if isCommand(chars[i]) {
                command = chars[i]
                i += 1
            }
            guard let cmd = command else { break }
            switch cmd {
            case "M", "m":
                guard let x = nextNumber(), let y = nextNumber() else { break }
                let pt = cmd == "m" ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.move(to: pt)
                current = pt
                subpathStart = pt
                command = (cmd == "m") ? "l" : "L"
            case "L", "l":
                guard let x = nextNumber(), let y = nextNumber() else { break }
                let pt = cmd == "l" ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addLine(to: pt)
                current = pt
            case "H", "h":
                guard let x = nextNumber() else { break }
                let nx = cmd == "h" ? current.x + x : x
                let pt = CGPoint(x: nx, y: current.y)
                path.addLine(to: pt)
                current = pt
            case "V", "v":
                guard let y = nextNumber() else { break }
                let ny = cmd == "v" ? current.y + y : y
                let pt = CGPoint(x: current.x, y: ny)
                path.addLine(to: pt)
                current = pt
            case "C", "c":
                guard let x1 = nextNumber(), let y1 = nextNumber(),
                      let x2 = nextNumber(), let y2 = nextNumber(),
                      let x = nextNumber(), let y = nextNumber() else { break }
                let base = cmd == "c" ? current : .zero
                let c1 = CGPoint(x: base.x + x1, y: base.y + y1)
                let c2 = CGPoint(x: base.x + x2, y: base.y + y2)
                let pt = CGPoint(x: base.x + x, y: base.y + y)
                path.addCurve(to: pt, control1: c1, control2: c2)
                current = pt
            case "Q", "q":
                guard let x1 = nextNumber(), let y1 = nextNumber(),
                      let x = nextNumber(), let y = nextNumber() else { break }
                let base = cmd == "q" ? current : .zero
                let c1 = CGPoint(x: base.x + x1, y: base.y + y1)
                let pt = CGPoint(x: base.x + x, y: base.y + y)
                path.addQuadCurve(to: pt, control: c1)
                current = pt
            case "Z", "z":
                path.closeSubpath()
                current = subpathStart
                command = nil
            default:
                i += 1
            }
        }
        return path
    }
}

/// Brand Ace-of-Hearts-with-house pair (`HouseMark`), drawn as crisp Retina vector
/// matching the canonical `120 × 120` brand mark across iOS, iPadOS, and macOS snapshots.
struct HouseAceMarkView: View {
    var body: some View {
        Canvas { ctx, size in
            let scale = min(size.width, size.height) / 120.0
            let dx = (size.width - 120.0 * scale) * 0.5
            let dy = (size.height - 120.0 * scale) * 0.5
            ctx.translateBy(x: dx, y: dy)
            ctx.scaleBy(x: scale, y: scale)
            Self.drawCards(in: &ctx)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    static func drawCards(in ctx: inout GraphicsContext) {
        let backRed = Color(red: 255.0 / 255.0, green: 83.0 / 255.0, blue: 62.0 / 255.0)  // #FF533E
        let cream = HousePalette.brandCreamText                                           // #FFF5DF
        let crimson = Color(red: 225.0 / 255.0, green: 59.0 / 255.0, blue: 50.0 / 255.0) // #E13B32

        let aceGlyph = SVGPathBuilder.path(
            "M-7 6.5V4.5H-5.8L-1.2-6.5H1.5L6 4.5H7.2V6.5H.8V4.5H2.6L1.9 2.6H-2.3L-3 4.5H-1.5V6.5ZM-1.6 .7H1.2L-.2-3Z"
        )
        let heart = SVGPathBuilder.path(
            "M0 12C-2.7 8-12 2.7-12-4.4C-12-11.8-3.9-13.4 0-7.6C3.9-13.4 12-11.8 12-4.4C12 2.7 2.7 8 0 12Z"
        )
        let houseCutout = SVGPathBuilder.path(
            "M-14 0 0-11 14 0H10.4V9H3.6V2H-3.6V9H-10.4V0Z"
        )

        // Tilted red back card
        ctx.drawLayer { layer in
            layer.translateBy(x: 49, y: 64)
            layer.rotate(by: .degrees(-14))
            layer.fill(
                Path(roundedRect: CGRect(x: -31, y: -43, width: 62, height: 86), cornerRadius: 5),
                with: .color(backRed)
            )
        }

        // Front cream Ace-of-Hearts card with house cutout
        ctx.drawLayer { layer in
            layer.translateBy(x: 70, y: 56)
            layer.rotate(by: .degrees(13))
            layer.fill(
                Path(roundedRect: CGRect(x: -31, y: -43, width: 62, height: 86), cornerRadius: 5),
                with: .color(cream)
            )
            layer.drawLayer { topA in
                topA.translateBy(x: -21, y: -33)
                topA.scaleBy(x: 0.94, y: 0.94)
                topA.fill(aceGlyph, with: .color(crimson), style: FillStyle(eoFill: true))
            }
            layer.drawLayer { botA in
                botA.rotate(by: .degrees(180))
                botA.translateBy(x: -21, y: -33)
                botA.scaleBy(x: 0.94, y: 0.94)
                botA.fill(aceGlyph, with: .color(crimson), style: FillStyle(eoFill: true))
            }
            layer.drawLayer { heartLayer in
                heartLayer.translateBy(x: 0, y: -0.8)
                heartLayer.scaleBy(x: 2.04, y: 2.04)
                heartLayer.fill(heart, with: .color(crimson), style: FillStyle(eoFill: true))
            }
            layer.fill(houseCutout, with: .color(cream))
        }
    }
}

/// Brand cursive `Family CARD HOUSE` wordmark (`HouseWordmark.svg`), loading the compiled
/// Asset Catalog SVG on device and falling back to the exact vector paths in standalone renders.
struct HouseWordmarkView: View {
    var color: Color = HousePalette.brandCreamText

    var body: some View {
        Group {
            if let asset = Image(houseAsset: "HouseWordmark") {
                asset
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(color)
            } else {
                Canvas { ctx, size in
                    let vw: CGFloat = 591
                    let vh: CGFloat = 270
                    let scale = min(size.width / vw, size.height / vh)
                    let dx = (size.width - vw * scale) * 0.5
                    let dy = (size.height - vh * scale) * 0.5
                    ctx.translateBy(x: dx, y: dy + 5 * scale)
                    ctx.scaleBy(x: scale, y: scale)

                    // Cursive "Family" rotated -4° around (259, 95)
                    ctx.drawLayer { script in
                        script.translateBy(x: 259, y: 95)
                        script.rotate(by: .degrees(-4))
                        script.translateBy(x: -259, y: -95)
                        for d in Self.scriptPaths {
                            script.fill(SVGPathBuilder.path(d), with: .color(color), style: FillStyle(eoFill: true))
                        }
                        script.translateBy(x: 35, y: 0)
                        script.fill(SVGPathBuilder.path(Self.scriptYPath), with: .color(color), style: FillStyle(eoFill: true))
                    }

                    // Block "CARD HOUSE" at translate(61, 210)
                    ctx.drawLayer { caps in
                        caps.translateBy(x: 61, y: 210)
                        for (offsetX, d) in Self.capsPaths {
                            caps.drawLayer { letter in
                                letter.translateBy(x: offsetX, y: 0)
                                letter.fill(SVGPathBuilder.path(d), with: .color(color), style: FillStyle(eoFill: true))
                            }
                        }
                    }
                }
                .aspectRatio(591.0 / 270.0, contentMode: .fit)
            }
        }
        .accessibilityLabel("Family Card House")
    }

    private static let scriptPaths: [String] = [
        "M20 67C-12 27 54-2 132 2C179 4 199 17 262 8C252 36 223 42 157 35C141 33 125 32 109 32C108 45 103 61 98 77Q112 76 119 74C118 87 110 97 90 99L78 135C67 168 39 170 17 158C37 146 43 129 54 100Q30 99 34 84L60 80Q69 49 94 32C56 34 28 47 20 67Z",
        "M168 132C153 155 122 163 112 140C98 110 130 58 164 58Q179 58 184 69Q196 54 218 64C209 86 191 129 201 128C207 128 219 112 226 100L231 108C215 141 196 154 181 151Q166 149 168 132ZM172 76C158 76 134 133 149 132C161 132 182 76 172 76Z",
        "M212 149C213 131 238 75 226 65Q249 53 260 65Q265 70 261 83C276 60 313 46 311 82C332 53 370 48 357 88C352 101 339 130 346 129C353 129 365 111 372 98L378 105C367 131 346 155 325 150C296 143 335 84 324 86C315 87 300 117 292 148C276 152 267 151 261 146C264 122 286 84 277 86C268 88 253 118 244 149Q225 153 212 149Z",
        "M377 66C390 59 403 59 411 65C407 83 385 129 395 128Q404 126 420 98L425 105C414 127 395 153 375 150C345 146 380 86 377 66ZM386 37C390 15 426 16 419 37C413 58 381 59 386 37Z",
        "M423 74C434 36 447 14 472 15C505 16 479 72 444 99C426 157 477 111 498 86L499 105C468 137 441 155 423 150Q400 144 423 74ZM449 82C472 54 480 26 474 27Q466 27 449 82Z",
    ]

    private static let scriptYPath =
        "M467 69Q476 60 497 65C496 84 471 131 482 129C494 127 506 91 512 69Q528 61 544 68L517 148C497 214 421 209 430 172C433 155 453 155 481 149L486 135C466 159 439 151 446 124L461 84Q464 75 467 69ZM476 162C442 167 439 190 454 185Q467 181 476 162Z"

    private static let capsPaths: [(CGFloat, String)] = [
        (0, "M36 4L31 15C15 8 12 17 12 26C12 36 19 41 31 34L35 45C17 55 0 47 0 25C0 5 17-6 36 4Z"),
        (46, "M0 48L14 1H30L45 48H31L29 39H15L13 48ZM17 29H26L22 12Z"),
        (103, "M0 48V1H20C43 1 44 24 31 30L42 48H26L18 33H13V48ZM13 11V23H18C27 23 27 11 18 11Z"),
        (157, "M0 1H17C49 1 49 48 17 48H0ZM13 12V37H17C31 37 31 12 17 12Z"),
        (233, "M0 1H13V18H27V1H40V48H27V30H13V48H0Z"),
        (287, "M0 24C0-8 44-8 44 24C44 58 0 58 0 24ZM13 24C13 43 31 43 31 24C31 6 13 6 13 24Z"),
        (345, "M0 1H13V29C13 41 27 41 27 29V1H40V29C40 56 0 56 0 29Z"),
        (399, "M32 4L28 14C13 7 7 14 20 19C48 29 32 60 0 45L4 34C20 43 28 35 14 30C-12 21 0-10 32 4Z"),
        (447, "M0 1H31V12H13V19H29V29H13V37H31V48H0Z"),
    ]
}

enum HostOptionArtworkKind: String, CaseIterable, Sendable {
    case laptop
    case cloud
}

/// Faithful native SwiftUI `Canvas` reproduction of `site/illustrations/hosts.svg`:
/// angled phone on the left (-8°, Ace of Hearts), angled tablet on the right (+8°, Diamond & Spade),
/// warm dotted gold arcs, and a centered Laptop or Cloud displaying the Ace-of-Hearts `HouseMark`.
/// Always rendered at 100% opacity.
struct HostOptionArtworkView: View {
    let kind: HostOptionArtworkKind
    let onDarkFelt: Bool

    var body: some View {
        Canvas { ctx, size in
            let vw: CGFloat = 426
            let vh: CGFloat = 166
            let scale = min(size.width / vw, size.height / vh)
            let dx = (size.width - vw * scale) * 0.5
            let dy = (size.height - vh * scale) * 0.5

            ctx.translateBy(x: dx, y: dy)
            ctx.scaleBy(x: scale, y: scale)

            let arcColor = onDarkFelt ? HousePalette.brandWarmGold : HousePalette.brandArcCream
            let sage = HousePalette.brandSageDevice
            let ink = HousePalette.brandInk
            let screenFelt = HousePalette.brandScreenFelt
            let cardCream = Color(red: 255.0 / 255.0, green: 244.0 / 255.0, blue: 215.0 / 255.0) // #FFF4D7
            let redSuit = HousePalette.brandHeartRed

            let dashedStyle = StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round, dash: [4, 11])
            let bodyStroke = StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round)
            let screenStroke = StrokeStyle(lineWidth: 2.7, lineCap: .round, lineJoin: .round)
            let guestScreenStroke = StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round)
            let cardStroke = StrokeStyle(lineWidth: 1.65, lineCap: .round, lineJoin: .round)

            // 1. Center host (Laptop or Cloud) + dotted gold arcs
            switch kind {
            case .laptop:
                let arcs = SVGPathBuilder.path("M118 85C75 85 97 126 55 126M276 85C321 85 309 125 347 125")
                ctx.stroke(arcs, with: .color(arcColor), style: dashedStyle)

                ctx.drawLayer { lap in
                    lap.translateBy(x: 195, y: 140)
                    lap.scaleBy(x: 0.99, y: 0.99)

                    let lid = Path(roundedRect: CGRect(x: -78, y: -110, width: 156, height: 110), cornerRadius: 9)
                    lap.fill(lid, with: .color(sage))
                    lap.stroke(lid, with: .color(ink), style: bodyStroke)

                    let screen = Path(roundedRect: CGRect(x: -71, y: -101, width: 142, height: 94), cornerRadius: 3)
                    lap.fill(screen, with: .color(screenFelt))
                    lap.stroke(screen, with: .color(ink), style: screenStroke)

                    lap.fill(
                        Path(ellipseIn: CGRect(x: -1.8, y: -107.8, width: 3.6, height: 3.6)),
                        with: .color(ink)
                    )

                    let base = SVGPathBuilder.path("M-94 2H94Q94 14 80 14H-80Q-94 14-94 2Z")
                    lap.fill(base, with: .color(sage))
                    lap.stroke(base, with: .color(ink), style: bodyStroke)

                    let notch = SVGPathBuilder.path("M-20 3H20")
                    lap.stroke(notch, with: .color(ink), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                }

            case .cloud:
                let arcs = SVGPathBuilder.path("M139 77C75 76 96 126 55 126M263 77C337 76 315 125 347 125")
                ctx.stroke(arcs, with: .color(arcColor), style: dashedStyle)

                ctx.drawLayer { cloud in
                    cloud.translateBy(x: 195, y: 155)
                    cloud.scaleBy(x: 0.99, y: 0.99)

                    let outer = SVGPathBuilder.path(
                        "M-54-21C-99-21-96-80-62-80C-59-99-44-107-30-105C-10-144 54-136 57-90C95-88 104-21 53-21Z"
                    )
                    cloud.fill(outer, with: .color(sage))
                    cloud.stroke(outer, with: .color(ink), style: bodyStroke)

                    let inner = SVGPathBuilder.path(
                        "M-51-28C-88-28-88-74-55-73C-55-95-39-100-26-97C-10-135 51-131 50-83C84-85 92-28 53-28Z"
                    )
                    cloud.fill(inner, with: .color(screenFelt))
                    cloud.stroke(inner, with: .color(ink), style: screenStroke)
                }
            }

            // 2. Guest Phone (left, tilted -8°)
            ctx.drawLayer { phone in
                phone.translateBy(x: 37, y: 98)
                phone.rotate(by: .degrees(-8))
                phone.scaleBy(x: 0.91, y: 0.91)

                let body = Path(roundedRect: CGRect(x: -27, y: -50, width: 54, height: 100), cornerRadius: 10)
                phone.fill(body, with: .color(sage))
                phone.stroke(body, with: .color(ink), style: bodyStroke)

                let screen = Path(roundedRect: CGRect(x: -21, y: -44, width: 42, height: 88), cornerRadius: 5)
                phone.fill(screen, with: .color(screenFelt))
                phone.stroke(screen, with: .color(ink), style: guestScreenStroke)

                phone.stroke(
                    SVGPathBuilder.path("M-5-39H5"),
                    with: .color(ink),
                    style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)
                )
                phone.stroke(
                    SVGPathBuilder.path("M-7 38H7"),
                    with: .color(cardCream),
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
                )

                phone.drawLayer { card in
                    card.rotate(by: .degrees(7))
                    let rect = Path(roundedRect: CGRect(x: -13, y: -19, width: 26, height: 38), cornerRadius: 3.5)
                    card.fill(rect, with: .color(cardCream))
                    card.stroke(rect, with: .color(ink), style: cardStroke)
                    card.scaleBy(x: 0.75, y: 0.75)
                    card.fill(
                        SVGPathBuilder.path("M0 12C-2.7 8-12 2.7-12-4.4C-12-11.8-3.9-13.4 0-7.6C3.9-13.4 12-11.8 12-4.4C12 2.7 2.7 8 0 12Z"),
                        with: .color(redSuit)
                    )
                }
            }

            // 3. Guest Tablet (right, tilted +8°)
            ctx.drawLayer { tablet in
                tablet.translateBy(x: 368, y: 110)
                tablet.rotate(by: .degrees(8))
                tablet.scaleBy(x: 0.97, y: 0.97)

                let body = Path(roundedRect: CGRect(x: -48, y: -36, width: 96, height: 72), cornerRadius: 10)
                tablet.fill(body, with: .color(sage))
                tablet.stroke(body, with: .color(ink), style: bodyStroke)

                let screen = Path(roundedRect: CGRect(x: -42, y: -30, width: 84, height: 60), cornerRadius: 5)
                tablet.fill(screen, with: .color(screenFelt))
                tablet.stroke(screen, with: .color(ink), style: guestScreenStroke)

                // Diamond card
                tablet.drawLayer { card in
                    card.translateBy(x: -14, y: 0)
                    card.rotate(by: .degrees(-10))
                    card.scaleBy(x: 0.92, y: 0.92)
                    let rect = Path(roundedRect: CGRect(x: -13, y: -19, width: 26, height: 38), cornerRadius: 3.5)
                    card.fill(rect, with: .color(cardCream))
                    card.stroke(rect, with: .color(ink), style: cardStroke)
                    card.scaleBy(x: 0.75, y: 0.75)
                    card.fill(
                        SVGPathBuilder.path("M0-13Q4-5 10 0Q4 5 0 13Q-4 5-10 0Q-4-5 0-13Z"),
                        with: .color(redSuit)
                    )
                }

                // Spade card
                tablet.drawLayer { card in
                    card.translateBy(x: 9, y: 0)
                    card.rotate(by: .degrees(12))
                    card.scaleBy(x: 0.92, y: 0.92)
                    let rect = Path(roundedRect: CGRect(x: -13, y: -19, width: 26, height: 38), cornerRadius: 3.5)
                    card.fill(rect, with: .color(cardCream))
                    card.stroke(rect, with: .color(ink), style: cardStroke)
                    card.scaleBy(x: 0.75, y: 0.75)
                    card.fill(
                        SVGPathBuilder.path(
                            "M0-12C-3.2-6.7-12-2.9-12 3.3C-12 8.9-6 11.3-1.3 6.8C-1.7 10-3 11.8-5.2 13.5H5.2C3 11.8 1.7 10 1.3 6.8C6 11.3 12 8.9 12 3.3C12-2.9 3.2-6.7 0-12Z"
                        ),
                        with: .color(ink)
                    )
                }

                tablet.fill(
                    Path(ellipseIn: CGRect(x: 42.5, y: -1.5, width: 3.0, height: 3.0)),
                    with: .color(ink)
                )
            }

            // 4. Centered Ace-of-Hearts HouseMark inside Laptop or Cloud
            ctx.drawLayer { mark in
                switch kind {
                case .laptop:
                    mark.translateBy(x: 152.43, y: 43.97)
                    mark.scaleBy(x: 0.7128, y: 0.7128)
                case .cloud:
                    mark.translateBy(x: 157.38, y: 51.05)
                    mark.scaleBy(x: 0.6237, y: 0.6237)
                }
                HouseAceMarkView.drawCards(in: &mark)
            }
        }
        .aspectRatio(426.0 / 166.0, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            kind == .laptop
                ? "Illustration of a family laptop hosting the card table for phones and tablets."
                : "Illustration of an always-on cloud house hosting the card table for phones and tablets."
        )
    }
}
