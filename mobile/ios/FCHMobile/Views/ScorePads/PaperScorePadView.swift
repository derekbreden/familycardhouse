import SwiftUI
import FCHMobileCore

/// Keep wire seat IDs for turns, ordering and video. Only resolve them for display.
struct TableSeatFormatting: Sendable {
    private let names: [String: String]

    init(_ seats: [PublicSeatWire] = []) {
        names = Dictionary(seats.map { ($0.id, $0.name) }, uniquingKeysWith: { _, new in new })
    }

    func displayName(_ seat: String, selfSeatID: String) -> String {
        if let name = names[seat] { return name }
        if seat == selfSeatID && seat.lowercased() == "you" { return "You" }
        if !names.isEmpty && seat.hasPrefix("seat_") { return seat == selfSeatID ? "You" : "Player" }
        return seat
    }

    func possessive(_ seat: String, selfSeatID: String, noun: String) -> String {
        if seat == selfSeatID { return "Your \(noun)" }
        let clean = displayName(seat, selfSeatID: selfSeatID)
        let suffix = clean.hasSuffix("s") ? "’" : "’s"
        return "\(clean)\(suffix) \(noun)"
    }
}

/// Builds rich text where every player name segment renders at least its editing tier size.
func playerNameGroupText(
    _ names: [String],
    separator: String = " · ",
    preferred: CGFloat,
    weight: Font.Weight = .semibold,
    design: Font.Design = .default
) -> Text {
    let list = names.filter { !$0.isEmpty }
    guard !list.isEmpty else { return Text("") }
    var attributed = AttributedString()
    for (idx, part) in list.enumerated() {
        if idx > 0 {
            var sep = AttributedString(separator)
            sep.font = .system(size: max(10, preferred * 0.82), weight: .medium, design: design)
            attributed.append(sep)
        }
        var segment = AttributedString(part)
        let size = CGFloat(PlayerName.displayFontSize(for: part, preferred: Double(preferred)))
        segment.font = .system(size: size, weight: weight, design: design)
        attributed.append(segment)
    }
    return Text(attributed)
}

func splitPlayerNames(_ raw: String) -> [String] {
    for sep in [" · ", " / ", " & "] where raw.contains(sep) {
        let parts = raw.components(separatedBy: sep).filter { !$0.isEmpty }
        if parts.count > 1 {
            return parts
        }
    }
    return raw.isEmpty ? [] : [raw]
}

func playerNameListText(
    _ raw: String,
    preferred: CGFloat,
    weight: Font.Weight = .semibold,
    design: Font.Design = .default
) -> Text {
    for sep in [" · ", " / ", " & "] where raw.contains(sep) {
        let parts = raw.components(separatedBy: sep).filter { !$0.isEmpty }
        if parts.count > 1 {
            return playerNameGroupText(parts, separator: sep, preferred: preferred, weight: weight, design: design)
        }
    }
    return playerNameGroupText([raw], separator: "", preferred: preferred, weight: weight, design: design)
}

extension EnvironmentValues {
    @Entry var tableSeats = TableSeatFormatting()
    @Entry var writableScoreSheet: Binding<Bool>? = nil
}

// MARK: - Plain Unlined Cream Notebook Palette

enum ScorePadPalette {
    static let paperTop = Color(red: 251.0 / 255.0, green: 247.0 / 255.0, blue: 235.0 / 255.0)
    static let paperBottom = Color(red: 243.0 / 255.0, green: 237.0 / 255.0, blue: 221.0 / 255.0)
    static let paperEdge = Color(red: 214.0 / 255.0, green: 202.0 / 255.0, blue: 176.0 / 255.0)

    /// Natural ballpoint / fountain-pen ink tones on warm unlined paper
    static let inkPrimary = Color(red: 29.0 / 255.0, green: 25.0 / 255.0, blue: 22.0 / 255.0)
    static let inkHeader = Color(red: 36.0 / 255.0, green: 30.0 / 255.0, blue: 25.0 / 255.0)
    static let inkMuted = Color(red: 112.0 / 255.0, green: 103.0 / 255.0, blue: 92.0 / 255.0)
    static let inkSlash = Color(red: 72.0 / 255.0, green: 64.0 / 255.0, blue: 56.0 / 255.0).opacity(0.82)

    /// Structural pen lines (ONLY used for Bridge's functional T-line and game-closing lines)
    static let headerRule = Color(red: 58.0 / 255.0, green: 50.0 / 255.0, blue: 42.0 / 255.0).opacity(0.82)
    static let horizontalRule = Color(red: 186.0 / 255.0, green: 202.0 / 255.0, blue: 216.0 / 255.0).opacity(0.45)
    static let verticalRule = Color(red: 196.0 / 255.0, green: 186.0 / 255.0, blue: 164.0 / 255.0).opacity(0.55)
    static let headerBinding = Color(red: 26.0 / 255.0, green: 62.0 / 255.0, blue: 45.0 / 255.0)

    /// Winner circle ink & suit crimson on cream paper
    static let winnerCircleInk = Color(red: 164.0 / 255.0, green: 42.0 / 255.0, blue: 44.0 / 255.0)
    static let suitCrimson = Color(red: 178.0 / 255.0, green: 36.0 / 255.0, blue: 40.0 / 255.0)
    static let deltaPencilText = Color(red: 112.0 / 255.0, green: 120.0 / 255.0, blue: 128.0 / 255.0).opacity(0.82)
}

// MARK: - Hand-Drawn Pen Strokes (Name Underline, Diagonal Cross-Off, Winner Loop, Moon Rocket)

/// Single casual hand-drawn pen underline directly under a player or team name.
struct HandDrawnUnderlineShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let start = CGPoint(x: rect.minX - 2.0, y: rect.midY + 0.5)
        let end = CGPoint(x: rect.maxX + 2.0, y: rect.midY - 0.3)
        let ctrl = CGPoint(x: rect.midX, y: rect.midY + 0.8)
        path.move(to: start)
        path.addQuadCurve(to: end, control: ctrl)
        return path
    }
}

/// Hand-drawn diagonal cross-off stroke (`/`) across a previous round's score.
/// Extends slightly wider than single narrow digits (like `0`) so a crossed-out zero never looks like `∅`.
struct HandDrawnSlashShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let extraX = max(5.5, (20.0 - rect.width) * 0.38)
        let start = CGPoint(x: rect.minX - extraX, y: rect.maxY - 2.0)
        let end = CGPoint(x: rect.maxX + extraX, y: rect.minY + 2.0)
        let control = CGPoint(x: rect.midX - 0.8, y: rect.midY + 0.9)
        path.move(to: start)
        path.addQuadCurve(to: end, control: control)
        return path
    }
}

/// Natural hand-drawn pen oval loop around a winning final score at game end.
struct HandDrawnWinnerLoopShape: Shape {
    func path(in rect: CGRect) -> Path {
        let cx = rect.midX
        let cy = rect.midY
        let rx = rect.width * 0.52
        let ry = rect.height * 0.49
        var path = Path()
        let steps = 48
        let startAngle = -Double.pi * 0.34
        let totalSweep = Double.pi * 2.16
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let angle = startAngle + t * totalSweep
            let wobbleX = 1.0 + 0.045 * sin(angle * 2.0 + 0.7) - 0.03 * t
            let wobbleY = 1.0 + 0.055 * cos(angle * 3.0 - 0.4) + 0.025 * t
            let pt = CGPoint(
                x: cx + CGFloat(cos(angle) * wobbleX) * rx,
                y: cy + CGFloat(sin(angle) * wobbleY) * ry
            )
            if i == 0 {
                path.move(to: pt)
            } else {
                path.addLine(to: pt)
            }
        }
        return path
    }
}

/// Playful hand-drawn pen rocket aiming at a crescent moon inside a pen loop (for Pitch Shoot-the-Moon wins).
struct HandDrawnMoonRocketBadge: View {
    var compact: Bool = false

    var body: some View {
        Canvas { ctx, sz in
            let s = min(sz.width / 68.0, sz.height / 42.0)
            let ox = (sz.width - 68.0 * s) / 2.0
            let oy = (sz.height - 42.0 * s) / 2.0
            let pt: (CGFloat, CGFloat) -> CGPoint = { CGPoint(x: ox + $0 * s, y: oy + $1 * s) }

            let pen = StrokeStyle(lineWidth: max(1.2, 1.5 * s), lineCap: .round, lineJoin: .round)

            let loopRect = CGRect(x: ox + 2 * s, y: oy + 2 * s, width: 64 * s, height: 38 * s)
            ctx.stroke(HandDrawnWinnerLoopShape().path(in: loopRect), with: .color(ScorePadPalette.inkPrimary.opacity(0.84)), style: pen)

            var rocket = Path()
            rocket.move(to: pt(18, 28))
            rocket.addLine(to: pt(31, 18))
            rocket.addLine(to: pt(28, 15))
            rocket.addLine(to: pt(39, 14))
            rocket.addLine(to: pt(36, 24))
            rocket.addLine(to: pt(33, 21))
            rocket.addLine(to: pt(21, 31))
            rocket.closeSubpath()
            ctx.stroke(rocket, with: .color(ScorePadPalette.inkPrimary.opacity(0.86)), style: pen)

            var plume = Path()
            plume.move(to: pt(17, 29))
            plume.addLine(to: pt(12, 33))
            plume.move(to: pt(19, 31))
            plume.addLine(to: pt(15, 35))
            plume.move(to: pt(15, 27))
            plume.addLine(to: pt(11, 29))
            ctx.stroke(plume, with: .color(ScorePadPalette.inkMuted.opacity(0.82)), style: StrokeStyle(lineWidth: max(1.0, 1.2 * s), lineCap: .round))

            var moon = Path()
            moon.move(to: pt(48, 11))
            moon.addCurve(to: pt(50, 29), control1: pt(57, 13), control2: pt(58, 25))
            moon.addCurve(to: pt(48, 11), control1: pt(53, 24), control2: pt(52, 15))
            moon.closeSubpath()
            ctx.stroke(moon, with: .color(ScorePadPalette.inkPrimary.opacity(0.88)), style: pen)
        }
        .frame(width: compact ? 58 : 72, height: compact ? 36 : 44)
        .accessibilityLabel("Shot the Moon")
    }
}

// MARK: - Reusable Notebook Score Sheet Models

struct PaperScoreColumn: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String?
    let isSelf: Bool
    let isWinner: Bool

    init(id: String, title: String, subtitle: String? = nil, isSelf: Bool = false, isWinner: Bool = false) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.isSelf = isSelf
        self.isWinner = isWinner
    }
}

struct PaperScoreCellValue: Equatable {
    let cumulative: Int?
    let delta: Int?
    let note: String?
    let isCrossedOff: Bool
    let isWinnerScore: Bool

    init(
        cumulative: Int?,
        delta: Int? = nil,
        note: String? = nil,
        isCrossedOff: Bool = false,
        isWinnerScore: Bool = false
    ) {
        self.cumulative = cumulative
        self.delta = delta
        self.note = note
        self.isCrossedOff = isCrossedOff
        self.isWinnerScore = isWinnerScore
    }
}

struct PaperScoreRow: Identifiable, Equatable {
    let id: String
    let marginLabel: String
    let marginNote: String?
    let marginNoteIsRed: Bool
    let cells: [String: PaperScoreCellValue]

    init(
        id: String,
        marginLabel: String = "",
        marginNote: String? = nil,
        marginNoteIsRed: Bool = false,
        cells: [String: PaperScoreCellValue]
    ) {
        self.id = id
        self.marginLabel = marginLabel
        self.marginNote = marginNote
        self.marginNoteIsRed = marginNoteIsRed
        self.cells = cells
    }
}

// MARK: - Plain Unlined Family Notebook Score Sheet (Pitch, Nerts, Rolling Green, Tiles, Cribbage)

/// Plain unlined warm cream notebook page modeled directly on real family score sheets:
/// - Player or team names across the top, each with a single casual pen underline
/// - Stacked cumulative scores cleanly underneath
/// - Every previous round crossed off with a clean diagonal pen slash (`/`)
/// - Current round crisp and uncrossed at the bottom
/// - Winner circled in pen at game end
struct PaperScorePadView: View {
    let title: String
    let subtitle: String?
    let columns: [PaperScoreColumn]
    let rows: [PaperScoreRow]
    var targetLabel: String? = nil
    var emptyPrompt: String = ""
    var compact: Bool = false
    var showSpareLines: Bool = false
    var marginColumnWidth: CGFloat = 0
    var moonShotColumnID: String? = nil
    var pitchSummary = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var written = false

    private var isDensePhoneGrid: Bool {
        compact && columns.count >= 5
    }

    private var padTableContent: some View {
        let spacing: CGFloat = isDensePhoneGrid ? 3 : (compact ? 8 : 14)
        let headerTracking: CGFloat = isDensePhoneGrid ? -0.45 : -0.25
        return VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: spacing) {
                ForEach(columns) { col in
                    let hasSub = !(col.subtitle?.isEmpty ?? true)
                    let headerPreferred: CGFloat = hasSub ? (compact ? 17 : 19) : (isDensePhoneGrid ? 16 : (compact ? 16 : 17))
                    let titleParts = splitPlayerNames(col.title)
                    VStack(spacing: 2) {
                        VStack(spacing: 1) {
                            ForEach(Array((titleParts.isEmpty ? [col.title] : titleParts).enumerated()), id: \.offset) { _, part in
                                let size = CGFloat(PlayerName.displayFontSize(for: part, preferred: Double(headerPreferred)))
                                let minScale = CGFloat(PlayerName.minimumScaleFactor(for: part, nominalSize: Double(size)))
                                Text(part)
                                    .font(.custom("IowanOldStyle-Bold", fixedSize: size))
                                    .tracking(headerTracking)
                                    .foregroundStyle(ScorePadPalette.inkHeader)
                                    .lineLimit(1)
                                    .minimumScaleFactor(minScale)
                            }
                        }
                        .padding(.bottom, 3)
                        .overlay(alignment: .bottom) {
                            HandDrawnUnderlineShape()
                                .stroke(
                                    ScorePadPalette.inkHeader.opacity(0.72),
                                    style: StrokeStyle(lineWidth: compact ? 1.3 : 1.5, lineCap: .round)
                                )
                                .frame(height: 3)
                        }

                        if let sub = col.subtitle, !sub.isEmpty {
                            let subParts = splitPlayerNames(sub)
                            VStack(spacing: 1) {
                                ForEach(Array(subParts.enumerated()), id: \.offset) { _, partner in
                                    let subSize = CGFloat(PlayerName.displayFontSize(for: partner, preferred: compact ? 12 : 13))
                                    let subMinScale = CGFloat(PlayerName.minimumScaleFactor(for: partner, nominalSize: Double(subSize)))
                                    Text(partner)
                                        .font(.system(size: subSize, weight: .medium))
                                        .foregroundStyle(ScorePadPalette.inkMuted)
                                        .lineLimit(1)
                                        .minimumScaleFactor(subMinScale)
                                }
                            }
                            .padding(.top, 1)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, pitchSummary ? 10 : (compact ? 18 : 24))
            .padding(.bottom, pitchSummary ? 4 : (compact ? 10 : 14))

            if !rows.isEmpty {
                VStack(spacing: pitchSummary ? 2 : (compact ? 4 : 6)) {
                    ForEach(rows) { row in
                        HStack(alignment: .center, spacing: spacing) {
                            ForEach(columns) { col in
                                scoreCellView(cell: row.cells[col.id])
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
            }

            if let moonColID = moonShotColumnID, columns.contains(where: { $0.id == moonColID }) {
                HStack(spacing: spacing) {
                    ForEach(columns) { col in
                        Group {
                            if col.id == moonColID {
                                HandDrawnMoonRocketBadge(compact: compact)
                            } else {
                                Color.clear.frame(height: 1)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 6)
            }

            if !pitchSummary { Spacer(minLength: rows.isEmpty ? (compact ? 86 : 112) : (compact ? 28 : 40)) }
        }
        .padding(.horizontal, pitchSummary ? 6 : (isDensePhoneGrid ? 6 : (compact ? 16 : 28)))
        .padding(.bottom, compact ? 10 : 14)
        .frame(maxWidth: .infinity)
    }

    var body: some View {
        let horizontalPad = pitchSummary ? 12 : (isDensePhoneGrid ? 12 : (compact ? 32 : 56))
        let colGap: CGFloat = isDensePhoneGrid ? 3 : (compact ? 8 : 14)
        let minColWidth: CGFloat = compact ? 61 : 82
        let minNeededWidth = CGFloat(columns.count) * minColWidth
            + CGFloat(max(0, columns.count - 1)) * colGap
            + CGFloat(horizontalPad)

        Group {
            if !pitchSummary && columns.count >= 5 {
                ViewThatFits(in: .horizontal) {
                    padTableContent.frame(minWidth: minNeededWidth)
                    ScrollView(.horizontal, showsIndicators: true) {
                        padTableContent.frame(width: minNeededWidth)
                    }
                }
            } else {
                padTableContent
            }
        }
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(
                colors: [ScorePadPalette.paperTop, ScorePadPalette.paperBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .shadow(color: Color.black.opacity(0.42), radius: 18, x: 0, y: 8)
        .onAppear { if pitchSummary { written = true } }
    }

    @ViewBuilder
    private func scoreCellView(cell: PaperScoreCellValue?) -> some View {
        if let cell, let cumulative = cell.cumulative {
            VStack(spacing: 1) {
                if let note = cell.note, !note.isEmpty {
                    Text(note)
                        .font(.system(size: compact ? 9 : 10, weight: .semibold))
                        .tracking(0.3)
                        .foregroundStyle(ScorePadPalette.inkMuted.opacity(0.84))
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                }

                if pitchSummary, let delta = cell.delta {
                    Text(PitchScorePadBuilder.signed(delta))
                        .font(.system(size: 16, weight: .bold).monospacedDigit())
                        .foregroundStyle(delta < 0 ? ScorePadPalette.suitCrimson : ScorePadPalette.headerBinding)
                        .opacity(reduceMotion || written ? 1 : 0.5)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.42).delay(0.62), value: written)
                }
                let activeSize: CGFloat = isDensePhoneGrid ? 19 : (compact ? 22 : 26)
                let crossedSize: CGFloat = isDensePhoneGrid ? 15 : (compact ? 17.5 : 20)

                Text("\(cumulative)")
                    .font(
                        .system(
                            size: cell.isCrossedOff ? crossedSize : activeSize,
                            weight: cell.isCrossedOff ? .medium : .bold,
                            design: .rounded
                        )
                        .monospacedDigit()
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(pitchSummary ? 0.72 : 1)
                    .fixedSize(horizontal: !pitchSummary, vertical: false)
                    .opacity(!pitchSummary || cell.isCrossedOff || reduceMotion || written ? 1 : 0.5)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.45).delay(0.96), value: written)
                    .foregroundStyle(cell.isCrossedOff ? ScorePadPalette.inkMuted : ScorePadPalette.inkPrimary)
                    .padding(.horizontal, pitchSummary ? (cell.isWinnerScore ? 6 : 2) : (cell.isWinnerScore ? 11 : 4))
                    .padding(.vertical, cell.isWinnerScore ? 4 : 1)
                    .overlay {
                        if cell.isCrossedOff {
                            HandDrawnSlashShape()
                                .stroke(
                                    ScorePadPalette.inkSlash,
                                    style: StrokeStyle(lineWidth: isDensePhoneGrid ? 1.4 : (compact ? 1.6 : 1.85), lineCap: .round)
                                )
                        } else if cell.isWinnerScore {
                            HandDrawnWinnerLoopShape()
                                .stroke(
                                    ScorePadPalette.winnerCircleInk,
                                    style: StrokeStyle(lineWidth: compact ? 2.0 : 2.4, lineCap: .round, lineJoin: .round)
                                )
                        }
                    }
            }
            .padding(.vertical, pitchSummary ? 1 : (cell.isWinnerScore ? (compact ? 4 : 6) : (compact ? 2.5 : 3.5)))
        } else {
            Color.clear
                .frame(minHeight: compact ? 24 : 30)
        }
    }
}

// MARK: - Peeking-Edge Pseudo-Thumbnail Score Sheet (Design Idioms: peeking-edge + pseudo-thumbnail)

/// Warm unlined cream notebook edge resting flush against the trailing right edge of the table.
enum PeekingScorePreview: Equatable {
    case notebook(
        primaryTitle: String,
        primaryHistory: [Int],
        primaryCurrent: Int,
        peekTitle: String?,
        peekCurrent: Int?
    )
    case bridgeTPad(weTotal: Int, theyTotal: Int, detail: String? = nil, detailRed: Bool = false)
}

struct PeekingScoreSheetEdge: View {
    @Environment(\.writableScoreSheet) private var openWritableSheet
    let preview: PeekingScorePreview
    var compact: Bool = false
    let action: () -> Void

    private var accessibilityText: String {
        switch preview {
        case let .notebook(title, _, current, _, _):
            return "Open score sheet. \(title) \(current)."
        case let .bridgeTPad(we, they, detail, _):
            let extra = detail.map { " \($0)." } ?? ""
            return "Open Bridge score sheet. We \(we), They \(they).\(extra)"
        }
    }

    var body: some View {
        Button {
            HouseHaptics.light()
            if let openWritableSheet { openWritableSheet.wrappedValue = true } else { action() }
        } label: {
            paperBody
        }
        .buttonStyle(PeekingEdgeButtonStyle())
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Slides open the full score sheet")
    }

    private var paperBody: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: compact ? 9 : 11,
            bottomLeadingRadius: compact ? 9 : 11,
            bottomTrailingRadius: 0,
            topTrailingRadius: 0,
            style: .continuous
        )

        return Group {
            switch preview {
            case let .notebook(primaryTitle, primaryHistory, primaryCurrent, peekTitle, peekCurrent):
                let primaryColW: CGFloat = compact ? 84 : 90
                let primaryLabel = splitPlayerNames(primaryTitle).first ?? primaryTitle
                let primarySize = CGFloat(PlayerName.displayFontSize(for: primaryLabel, preferred: 16))
                let primaryMinScale = CGFloat(PlayerName.minimumScaleFactor(for: primaryLabel, nominalSize: Double(primarySize)))
                HStack(alignment: .top, spacing: compact ? 6 : 9) {
                    VStack(spacing: compact ? 2 : 3) {
                        Text(primaryLabel)
                            .font(.custom("IowanOldStyle-Bold", fixedSize: primarySize))
                            .tracking(-0.35)
                            .foregroundStyle(ScorePadPalette.inkHeader)
                            .lineLimit(1)
                            .minimumScaleFactor(primaryMinScale)
                            .padding(.bottom, 1.5)
                            .overlay(alignment: .bottom) {
                                HandDrawnUnderlineShape()
                                    .stroke(ScorePadPalette.inkHeader.opacity(0.68), style: StrokeStyle(lineWidth: 1.0, lineCap: .round))
                                    .frame(height: 2.5)
                            }

                        ForEach(Array(primaryHistory.suffix(2).enumerated()), id: \.offset) { _, prior in
                            Text("\(prior)")
                                .font(.system(size: compact ? 10 : 11, weight: .medium, design: .rounded).monospacedDigit())
                                .foregroundStyle(ScorePadPalette.inkMuted.opacity(0.85))
                                .padding(.horizontal, 2)
                                .overlay {
                                    HandDrawnSlashShape()
                                        .stroke(ScorePadPalette.inkSlash, style: StrokeStyle(lineWidth: 1.15, lineCap: .round))
                                }
                        }

                        Text("\(primaryCurrent)")
                            .font(.system(size: compact ? 16.5 : 18, weight: .black, design: .rounded).monospacedDigit())
                            .foregroundStyle(ScorePadPalette.inkPrimary)
                            .lineLimit(1)
                    }
                    .frame(width: primaryColW)

                    if let peekTitle {
                        let peekLabel = splitPlayerNames(peekTitle).first ?? peekTitle
                        let peekSize = CGFloat(PlayerName.displayFontSize(for: peekLabel, preferred: 16))
                        VStack(alignment: .leading, spacing: compact ? 2 : 3) {
                            Text(peekLabel)
                                .font(.custom("IowanOldStyle-Bold", fixedSize: peekSize))
                                .tracking(-0.35)
                                .foregroundStyle(ScorePadPalette.inkHeader.opacity(0.68))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.bottom, 1.5)
                                .overlay(alignment: .bottom) {
                                    HandDrawnUnderlineShape()
                                        .stroke(ScorePadPalette.inkHeader.opacity(0.45), style: StrokeStyle(lineWidth: 1.0, lineCap: .round))
                                        .frame(height: 2.5)
                                }

                            if !primaryHistory.isEmpty {
                                Color.clear.frame(height: CGFloat(min(2, primaryHistory.count)) * (compact ? 14 : 15))
                            }

                            if let peekCurrent {
                                Text("\(peekCurrent)")
                                    .font(.system(size: compact ? 13 : 14.5, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(ScorePadPalette.inkPrimary.opacity(0.62))
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }
                        .frame(width: compact ? 16 : 22, alignment: .leading)
                        .clipped()
                    }
                }
                .padding(.leading, compact ? 8 : 10)
                .padding(.trailing, peekTitle == nil ? (compact ? 8 : 10) : 0)
                .padding(.vertical, compact ? 7 : 9)

            case let .bridgeTPad(weTotal, theyTotal, detail, detailRed):
                let colW: CGFloat = compact ? 30 : 36
                let totalW: CGFloat = colW * 2 + 1.4
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Text("WE")
                            .font(.system(size: compact ? 8.5 : 9.5, weight: .black, design: .serif))
                            .foregroundStyle(ScorePadPalette.inkHeader)
                            .frame(width: colW)
                        Rectangle()
                            .fill(ScorePadPalette.headerRule)
                            .frame(width: 1.4, height: compact ? 13 : 15)
                        Text("THEY")
                            .font(.system(size: compact ? 8.5 : 9.5, weight: .black, design: .serif))
                            .foregroundStyle(ScorePadPalette.inkHeader.opacity(0.82))
                            .frame(width: colW)
                    }
                    Rectangle()
                        .fill(ScorePadPalette.headerRule)
                        .frame(width: totalW, height: 1.4)
                    HStack(spacing: 0) {
                        Text("\(weTotal)")
                            .font(.system(size: compact ? 13.5 : 15.5, weight: .black, design: .rounded).monospacedDigit())
                            .foregroundStyle(ScorePadPalette.inkPrimary)
                            .frame(width: colW)
                            .padding(.vertical, compact ? 4 : 5)
                        Rectangle()
                            .fill(ScorePadPalette.headerRule)
                            .frame(width: 1.4, height: compact ? 22 : 26)
                        Text("\(theyTotal)")
                            .font(.system(size: compact ? 13.5 : 15.5, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(ScorePadPalette.inkPrimary.opacity(0.84))
                            .frame(width: colW)
                            .padding(.vertical, compact ? 4 : 5)
                    }
                    if let detail, !detail.isEmpty {
                        Rectangle()
                            .fill(ScorePadPalette.headerRule.opacity(0.32))
                            .frame(width: totalW, height: 0.8)
                        Text(detail)
                            .font(.system(size: compact ? 9 : 10, weight: .bold).monospacedDigit())
                            .foregroundStyle(detailRed ? Color(red: 184.0 / 255.0, green: 29.0 / 255.0, blue: 44.0 / 255.0) : ScorePadPalette.inkHeader)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 3)
                    }
                }
                .fixedSize()
                .padding(.leading, compact ? 8 : 10)
                .padding(.trailing, compact ? 6 : 8)
                .padding(.vertical, compact ? 6 : 8)
            }
        }
        .frame(minWidth: 48, minHeight: 48)
        .background(
            LinearGradient(
                colors: [ScorePadPalette.paperTop, ScorePadPalette.paperBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: shape
        )
        .clipShape(shape)
        .shadow(color: Color.black.opacity(0.36), radius: 10, x: -3, y: 4)
        .contentShape(Rectangle())
    }
}

private struct PeekingEdgeButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .offset(x: configuration.isPressed && !reduceMotion ? -6 : 0)
            .animation(reduceMotion ? nil : .spring(response: 0.20, dampingFraction: 0.78), value: configuration.isPressed)
    }
}

// MARK: - Dimmed-Table Slide-In Score Sheet Overlay (Spatial Continuity with Peeking Edge)

/// Dismissible overlay laying the cream notebook page right over the dimmed live card table.
/// Tapping anywhere on the darkened felt outside the paper tucks the sheet right back to the edge.
struct TabletopPaperSheet<Content: View>: View {
    let closeTitle: String
    let onDismiss: () -> Void
    @ViewBuilder let content: () -> Content

    init(closeTitle: String = "Done", onDismiss: @escaping () -> Void, @ViewBuilder content: @escaping () -> Content) {
        self.closeTitle = closeTitle
        self.onDismiss = onDismiss
        self.content = content
    }

    private func dismissWithHaptic() {
        HouseHaptics.light()
        onDismiss()
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.48)
                .ignoresSafeArea()
                .onTapGesture(perform: dismissWithHaptic)

            VStack(spacing: 0) {
                ZStack {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture(perform: dismissWithHaptic)

                    HStack {
                        Spacer()
                        Button(action: dismissWithHaptic) {
                            HStack(spacing: 5) {
                                Image(systemName: "xmark")
                                    .font(.system(size: 12, weight: .bold))
                                Text(closeTitle)
                                    .font(.subheadline.weight(.semibold))
                            }
                            .foregroundStyle(HousePalette.textPrimary)
                            .padding(.horizontal, 15)
                            .frame(minWidth: 44, minHeight: 44)
                            .background(HousePalette.chromeBg, in: Capsule(style: .circular))
                            .overlay(Capsule(style: .circular).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                        }
                        .buttonStyle(FeltChromePressStyle(cornerRadius: 22))
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    .padding(.bottom, 8)
                }
                .fixedSize(horizontal: false, vertical: true)

                GeometryReader { geo in
                    ScrollView(showsIndicators: false) {
                        ZStack(alignment: .top) {
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture(perform: dismissWithHaptic)

                            content()
                                .frame(maxWidth: 620)
                                .contentShape(Rectangle())
                                .onTapGesture {}
                                .padding(.horizontal, 14)
                                .padding(.bottom, 28)
                        }
                        .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .top)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
        }
    }
}

extension View {
    /// Slides a full cream paper sheet smoothly out from the trailing right edge over the live table.
    func peekingPaperOverlay<SheetContent: View>(
        isPresented: Binding<Bool>,
        closeTitle: String = "Done",
        @ViewBuilder content: @escaping () -> SheetContent
    ) -> some View {
        overlay {
            if isPresented.wrappedValue {
                TabletopPaperSheet(
                    closeTitle: closeTitle,
                    onDismiss: {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                            isPresented.wrappedValue = false
                        }
                    },
                    content: content
                )
                .transition(.move(edge: .trailing).combined(with: .opacity))
                .zIndex(50)
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: isPresented.wrappedValue)
    }
}
