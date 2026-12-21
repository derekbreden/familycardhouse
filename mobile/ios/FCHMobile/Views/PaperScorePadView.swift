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

extension EnvironmentValues {
    @Entry var tableSeats = TableSeatFormatting()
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

            // Outer casual loop
            let loopRect = CGRect(x: ox + 2 * s, y: oy + 2 * s, width: 64 * s, height: 38 * s)
            ctx.stroke(HandDrawnWinnerLoopShape().path(in: loopRect), with: .color(ScorePadPalette.inkPrimary.opacity(0.84)), style: pen)

            // Little arrow rocket flying up-right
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

            // Exhaust plume
            var plume = Path()
            plume.move(to: pt(17, 29))
            plume.addLine(to: pt(12, 33))
            plume.move(to: pt(19, 31))
            plume.addLine(to: pt(15, 35))
            plume.move(to: pt(15, 27))
            plume.addLine(to: pt(11, 29))
            ctx.stroke(plume, with: .color(ScorePadPalette.inkMuted.opacity(0.82)), style: StrokeStyle(lineWidth: max(1.0, 1.2 * s), lineCap: .round))

            // Crescent moon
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
/// Zero binding strip, zero title boilerplate, zero grid lines, zero borders, zero `#` margin column, zero delta bubbles.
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
        let spacing: CGFloat = isDensePhoneGrid ? 6 : (compact ? 8 : 14)
        return VStack(spacing: 0) {
            // Column Headers across the TOP — each individually underlined in pen (zero box or double rule!)
            HStack(alignment: .bottom, spacing: spacing) {
                ForEach(columns) { col in
                    VStack(spacing: 2) {
                        Text(col.title)
                            .font(.system(size: isDensePhoneGrid ? 13 : (compact ? 15 : 17), weight: .bold, design: .serif))
                            .foregroundStyle(ScorePadPalette.inkHeader)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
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
                            Text(sub)
                                .font(.system(size: compact ? 9.5 : 10.5, weight: .medium))
                                .foregroundStyle(ScorePadPalette.inkMuted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .padding(.top, 1)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, pitchSummary ? 10 : (compact ? 18 : 24))
            .padding(.bottom, pitchSummary ? 4 : (compact ? 10 : 14))

            // Stacked Cumulative Score Rows (completely unlined paper — whitespace aligns the columns!)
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

            // Optional playful pen rocket-and-moon doodle when someone shoots the moon in Pitch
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

            // Natural open cream paper space below the active totals (like the rest of a notebook page)
            if !pitchSummary { Spacer(minLength: rows.isEmpty ? (compact ? 86 : 112) : (compact ? 28 : 40)) }
        }
        .padding(.horizontal, pitchSummary ? 8 : (isDensePhoneGrid ? 12 : (compact ? 18 : 28)))
        .padding(.bottom, compact ? 10 : 14)
        .frame(maxWidth: .infinity)
    }

    var body: some View {
        let horizontalPad = pitchSummary ? 16 : (isDensePhoneGrid ? 24 : (compact ? 36 : 56))
        let colGap: CGFloat = isDensePhoneGrid ? 6 : (compact ? 8 : 14)
        let minColWidth: CGFloat = compact ? 58 : 74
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

    var body: some View {
        ZStack {
            Color.black.opacity(0.48)
                .ignoresSafeArea()
                .onTapGesture {
                    HouseHaptics.light()
                    onDismiss()
                }

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Button {
                        HouseHaptics.light()
                        onDismiss()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "xmark")
                                .font(.system(size: 11.5, weight: .bold))
                            Text(closeTitle)
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(HousePalette.textPrimary)
                        .padding(.horizontal, 13)
                        .frame(height: 34)
                        .background(HousePalette.chromeBg, in: Capsule())
                        .overlay(Capsule().strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 10)

                ScrollView(showsIndicators: false) {
                    content()
                        .frame(maxWidth: 620)
                        .padding(.horizontal, 18)
                        .padding(.bottom, 28)
                        .frame(maxWidth: .infinity)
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

// MARK: - Pitch Notebook Score Builder (Individuals for 5-Handed; Teams for 4/6-Handed!)

enum PitchScorePadBuilder {
    static func columns(for state: PitchSeatState, seatID: String, tableSeats: TableSeatFormatting = TableSeatFormatting()) -> (columns: [PaperScoreColumn], teamMembers: [String: [String]]) {
        let isFixedTeams = state.seats.count == 4 || state.seats.count == 6
        let isThreePairs = isFixedTeams && state.seats.count == 6 && state.rules.sixPlayerTeams == "2v2v2"
        if isThreePairs {
            let rawPairs = (0..<3).map { g in
                stride(from: g, to: state.seats.count, by: 3).map { state.seats[$0] }
            }
            let selfIdx = rawPairs.firstIndex(where: { $0.contains(seatID) }) ?? 0
            let ordered = [rawPairs[selfIdx]] + rawPairs.enumerated().filter { $0.offset != selfIdx }.map(\.element)
            var cols: [PaperScoreColumn] = []
            var map: [String: [String]] = [:]
            for (idx, members) in ordered.enumerated() {
                let id = "pair_\(idx)"
                map[id] = members
                let labels = members.map { tableSeats.displayName($0, selfSeatID: seatID) }.joined(separator: " · ")
                cols.append(PaperScoreColumn(
                    id: id,
                    title: idx == 0 ? "We" : labels,
                    subtitle: idx == 0 ? labels : nil,
                    isSelf: idx == 0,
                    isWinner: state.winner.map { members.contains($0) } ?? false
                ))
            }
            return (cols, map)
        }
        if isFixedTeams {
            let teamASeats = stride(from: 0, to: state.seats.count, by: 2).map { state.seats[$0] }
            let teamBSeats = stride(from: 1, to: state.seats.count, by: 2).map { state.seats[$0] }
            let selfInA = teamASeats.contains(seatID)
            let weSeats = selfInA ? teamASeats : teamBSeats
            let theySeats = selfInA ? teamBSeats : teamASeats
            let weWinner = state.winner.map { weSeats.contains($0) } ?? false
            let theyWinner = state.winner.map { theySeats.contains($0) } ?? false

            let cols = [
                PaperScoreColumn(
                    id: "we",
                    title: "We",
                    subtitle: weSeats.map { tableSeats.displayName($0, selfSeatID: seatID) }.joined(separator: " · "),
                    isSelf: true,
                    isWinner: weWinner
                ),
                PaperScoreColumn(
                    id: "they",
                    title: "They",
                    subtitle: theySeats.map { tableSeats.displayName($0, selfSeatID: seatID) }.joined(separator: " · "),
                    isSelf: false,
                    isWinner: theyWinner
                ),
            ]
            return (cols, ["we": weSeats, "they": theySeats])
        }

        let cols = state.seats.map { s in
            PaperScoreColumn(
                id: s,
                title: tableSeats.displayName(s, selfSeatID: seatID),
                subtitle: nil,
                isSelf: s == seatID,
                isWinner: state.winner == s
            )
        }
        let map = Dictionary(uniqueKeysWithValues: state.seats.map { ($0, [$0]) })
        return (cols, map)
    }

    static func signed(_ n: Int) -> String { n < 0 ? "−\(-n)" : "+\(n)" }

    static func rows(for state: PitchSeatState, seatID: String, tableSeats: TableSeatFormatting, summary: Bool = false) -> (columns: [PaperScoreColumn], rows: [PaperScoreRow]) {
        let built = columns(for: state, seatID: seatID, tableSeats: tableSeats)
        if summary, let ledger = state.lastLedger {
            var before: [String: PaperScoreCellValue] = [:]
            var after: [String: PaperScoreCellValue] = [:]
            for col in built.columns {
                guard let rep = built.teamMembers[col.id]?.first, let total = ledger.cumulativeScores[rep],
                      let change = ledger.scoreDeltas[rep] else { continue }
                before[col.id] = PaperScoreCellValue(cumulative: total - change, isCrossedOff: true)
                after[col.id] = PaperScoreCellValue(cumulative: total, delta: change, isWinnerScore: col.isWinner)
            }
            return (built.columns, [PaperScoreRow(id: "previous", cells: before), PaperScoreRow(id: "current", cells: after)])
        }
        let history = state.ledgerHistory.isEmpty ? (state.lastLedger.map { [$0] } ?? []) : state.ledgerHistory
        let lastIdx = history.count - 1

        let padRows: [PaperScoreRow] = history.enumerated().map { idx, ledger in
            let isLatest = idx == lastIdx
            var cells: [String: PaperScoreCellValue] = [:]
            for col in built.columns {
                guard let repSeat = built.teamMembers[col.id]?.first else { continue }
                let total = ledger.cumulativeScores[repSeat] ?? 0
                cells[col.id] = PaperScoreCellValue(
                    cumulative: total,
                    delta: nil,
                    isCrossedOff: !isLatest,
                    isWinnerScore: isLatest && col.isWinner
                )
            }
            return PaperScoreRow(
                id: "pitch_hand_\(ledger.handNumber)_\(idx)",
                cells: cells
            )
        }
        if padRows.isEmpty {
            let zeros = Dictionary(uniqueKeysWithValues: built.columns.map {
                ($0.id, PaperScoreCellValue(cumulative: 0, delta: nil, isCrossedOff: false, isWinnerScore: false))
            })
            return (built.columns, [PaperScoreRow(id: "opening", cells: zeros)])
        }
        return (built.columns, padRows)
    }

    /// Returns the winning column ID if the latest completed hand won by shooting the moon.
    static func moonShotColumnID(for state: PitchSeatState, seatID: String, tableSeats: TableSeatFormatting) -> String? {
        let history = state.ledgerHistory.isEmpty ? (state.lastLedger.map { [$0] } ?? []) : state.ledgerHistory
        guard let last = history.last, last.bidMoon, last.bidMade else { return nil }
        let built = columns(for: state, seatID: seatID, tableSeats: tableSeats)
        return built.columns.first(where: { built.teamMembers[$0.id]?.contains(last.highBidder) == true })?.id
    }

    /// Builds the peeking-edge pseudo-thumbnail preview for Pitch (live column + neighbor glimpse).
    static func peekingPreview(for state: PitchSeatState, scores: [String: Int], seatID: String, tableSeats: TableSeatFormatting) -> PeekingScorePreview {
        let built = columns(for: state, seatID: seatID, tableSeats: tableSeats)
        let history = state.ledgerHistory.isEmpty ? (state.lastLedger.map { [$0] } ?? []) : state.ledgerHistory
        let primaryCol = built.columns.first(where: \.isSelf) ?? built.columns.first
        let neighborCol = built.columns.first(where: { $0.id != primaryCol?.id })

        let primarySeat = primaryCol.flatMap { built.teamMembers[$0.id]?.first } ?? seatID
        let neighborSeat = neighborCol.flatMap { built.teamMembers[$0.id]?.first }

        let allTotals = history.map { $0.cumulativeScores[primarySeat] ?? 0 }
        let priorTotals = allTotals.count > 1 ? Array(allTotals.dropLast()) : []
        let primaryCurrent = scores[primarySeat] ?? allTotals.last ?? 0
        let neighborCurrent = neighborSeat.map { s in scores[s] ?? history.last?.cumulativeScores[s] ?? 0 }

        return .notebook(
            primaryTitle: primaryCol?.title ?? "You",
            primaryHistory: priorTotals,
            primaryCurrent: primaryCurrent,
            peekTitle: neighborCol?.title,
            peekCurrent: neighborCurrent
        )
    }
}

// MARK: - Pitch hand tally

struct PitchCount {
    let ordered: [PitchPointAwardWire]

    init(_ awards: [PitchPointAwardWire], members: [String]) {
        var seen = Set<UInt32>()
        ordered = awards.filter { award in
            guard let owner = award.wonBy, members.contains(owner), let id = award.card?.id else { return false }
            return seen.insert(id).inserted
        }.sorted { $0.points > $1.points }
    }

    func total(through count: Int) -> Int {
        ordered.prefix(count).reduce(0) { $0 + $1.points }
    }
}

struct PitchHandTallySlipView: View {
    @Environment(\.tableSeats) private var tableSeats
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var counted = false
    @State private var countedThrough = 0
    @State private var review: Selection?
    let state: PitchSeatState
    let ledger: PitchHandLedgerWire
    let tricks: [PitchCompletedTrickWire]
    let seatID: String
    let prefs: PersonalPrefs
    let compact: Bool
    let tight: Bool
    let countWidth: CGFloat
    let arrival: ((String, WireCard) -> (CGPoint, CGFloat))?
    @State private var handsDown = false

    private var familyCount: Bool { state.seats.count == 5 && state.rules.pointsMode == "thirteen" }
    private var followsCount: Bool { familyCount && arrival != nil && !reduceMotion }
    private var countCardWidth: CGFloat { tight ? 40 : compact ? 46 : 58 }

    private struct Selection: Identifiable {
        let trick: PitchCompletedTrickWire
        let card: WireCard
        var id: UInt32 { card.id }
    }

    private func name(_ id: String) -> String {
        id == seatID ? "You" : tableSeats.displayName(id, selfSeatID: seatID)
    }

    private func names(_ ids: [String]) -> String {
        let words = ids.map(name)
        if words.count < 3 { return words.joined(separator: " & ") }
        return words.dropLast().joined(separator: ", ") + " & " + (words.last ?? "")
    }

    private var groups: [[String]] {
        let teams = PitchScorePadBuilder.columns(for: state, seatID: seatID, tableSeats: tableSeats)
        let ids = teams.columns.compactMap { teams.teamMembers[$0.id] }
        let bidder = ledger.highBidder
        let partners = state.seats.count == 5 ? [ledger.partner].compactMap { $0 }
            : (ids.first { $0.contains(bidder) } ?? []).filter { $0 != bidder }
        let bidders = [bidder] + partners
        let other = ids.filter { !$0.contains(where: bidders.contains) }
        return [bidders] + (state.seats.count == 5 ? [other.flatMap { $0 }] : other)
    }

    private func pips(for members: [String]) -> Int? {
        guard !tricks.isEmpty, ledger.awards.contains(where: { $0.category == "game" }) else { return nil }
        let plays = tricks.filter { members.contains($0.winner) }.flatMap(\.plays)
        let values: [WireRank: Int] = [.ten: 10, .ace: 4, .king: 3, .queen: 2, .jack: 1]
        return plays.reduce(0) { total, play in
            total + (play.card.rank.flatMap { values[$0] } ?? 0)
        }
    }

    private func points(_ n: Int) -> String { "\(n) " + (n == 1 ? "point" : "points") }

    var body: some View {
        let bidder = ledger.highBidder
        let contract = ledger.bidMoon ? "Moon" : String(ledger.bidAmount)
        let delta = ledger.scoreDeltas[bidder] ?? 0
        let dead = ledger.awards.filter { $0.wonBy == nil }.map { "\($0.label) (\($0.points))" }
        VStack(alignment: .leading, spacing: tight ? 5 : 8) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(name(bidder)) bid \(contract)")
                Text(ledger.trump.symbol)
                    .foregroundStyle(ledger.trump.feltTint(highContrast: prefs.highContrast))
                    .accessibilityLabel("Trump \(ledger.trump.rawValue)")
                Spacer(minLength: 5)
                Text((ledger.bidMade ? "Made " : "Set ") + PitchScorePadBuilder.signed(delta))
                    .foregroundStyle(ledger.bidMade ? Color(red: 1, green: 0.87, blue: 0.59) : Color(red: 1, green: 0.67, blue: 0.66))
                    .fixedSize()
            }
            .font(.system(size: compact ? 19 : 24, weight: .bold, design: .serif))
            .accessibilityElement(children: .combine)
            ForEach(Array(groups.enumerated()), id: \.offset) { i, members in
                Rectangle().fill(Color.white.opacity(0.24)).frame(height: 1)
                if familyCount {
                    countingSide(members)
                } else {
                    side(members)
                        .opacity(counted || reduceMotion ? 1 : 0.55)
                        .offset(y: counted || reduceMotion ? 0 : -4)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.36).delay(Double(i) * 0.22), value: counted)
                }
            }
            if !dead.isEmpty {
                Text("Unclaimed · " + dead.joined(separator: ", "))
                    .font(.system(size: compact ? 14 : 16, weight: .medium))
                    .foregroundStyle(HousePalette.textSecondary)
            }
        }
        .foregroundStyle(HousePalette.textPrimary)
        .onAppear {
            counted = true
            if followsCount {
                withAnimation(.easeInOut(duration: 0.65)) { handsDown = true }
            }
        }
        .task(id: review?.id) {
            guard followsCount, review == nil else { return }
            let longest = groups.map { PitchCount(ledger.awards, members: $0).ordered.count }.max() ?? 0
            while countedThrough < longest {
                do { try await Task.sleep(for: .milliseconds(countedThrough == 0 ? 1050 : 830)) }
                catch { return }
                countedThrough += 1
            }
        }
        .sheet(item: $review) { selected in
            PitchTrickBookView(
                handNumber: state.handNumber,
                tricks: tricks.isEmpty ? [selected.trick] : tricks,
                initialTrickNumber: selected.trick.number,
                selectedCardID: selected.card.id,
                seatID: seatID,
                prefs: prefs,
                equalJokers: state.rules.firstJokerHigh,
                ledger: ledger,
                name: name
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    private func countingSide(_ members: [String]) -> some View {
        let steps = PitchCount(ledger.awards, members: members)
        let progress = followsCount ? countedThrough : steps.ordered.count
        let moved = Set(steps.ordered.prefix(progress).compactMap { $0.card?.id })
        let complete = progress >= steps.ordered.count
        let awards = steps.ordered
        let hands = state.laidHands.filter { members.contains($0.seat) }
        let inHand = Set(hands.flatMap(\.cards).map(\.id))
        let taken = awards.compactMap(\.card).filter { !inHand.contains($0.id) }
        let low = awards.first { $0.category == "low" && !inHand.contains($0.card?.id ?? 0) }?.wonBy
        let caption = low.map { name($0) + (state.rules.lowToCaptor ? " took the two" : " kept the two") }
        let hasLabels = !hands.isEmpty || caption != nil
        let groups = hands.count + (taken.isEmpty ? 0 : 1)
        let gaps = max(0, taken.count + hands.flatMap(\.cards).count - groups)
        let space = countWidth - CGFloat(groups) * countCardWidth - CGFloat(max(0, groups - 1)) * 12
        let step = min(countCardWidth + 3, floor(space / CGFloat(max(1, gaps))))
        let separate = step < countCardWidth * 0.34
        let layout = separate ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                              : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        func pile(_ cards: [WireCard], caption: String?, seat: String?) -> some View {
            let stride = separate ? countCardWidth + 3 : max(0, step)
            let span = min(countWidth, countCardWidth + CGFloat(max(0, cards.count - 1)) * stride)
            return countPile(cards, seat: seat, caption: caption, labels: hasLabels,
                             moved: moved, complete: complete)
                .frame(width: span)
        }
        return VStack(alignment: .leading, spacing: tight ? 3 : 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(names(members))
                Spacer(minLength: 2)
                Text(points(steps.total(through: progress)))
                    .bold().monospacedDigit().fixedSize()
            }
            .font(.system(size: compact ? 16 : 18, weight: .semibold))
            .accessibilityElement(children: .combine)
            layout {
                if !taken.isEmpty { pile(taken, caption: caption, seat: nil) }
                ForEach(hands, id: \.seat) { hand in
                    pile(hand.cards, caption: name(hand.seat), seat: hand.seat)
                }
            }
        }
    }

    private func countPile(_ cards: [WireCard], seat: String?, caption: String?, labels: Bool,
                           moved: Set<UInt32>, complete: Bool) -> some View {
        let width = countCardWidth
        let gaps = CGFloat(max(0, cards.count - 1))
        let rise: CGFloat = tight ? 6 : 9
        return VStack(alignment: .leading, spacing: 0) {
            GeometryReader { box in
                let step = min(width + 3, (box.size.width - width) / max(1, gaps))
                let corner = box.frame(in: .named("pitchTable")).origin
                ForEach(Array(cards.enumerated()), id: \.element.id) { i, card in
                    let movedCard = moved.contains(card.id)
                    let x = width / 2 + CGFloat(i) * step
                    let y = width * 0.7 + rise
                    let origin = handsDown ? nil : seat.flatMap { arrival?($0, card) }
                    let award = ledger.awards.first { $0.card?.id == card.id }
                    let face = PitchPaper(card: card, prefs: prefs, equalJokers: state.rules.firstJokerHigh,
                                          width: width, onTable: true)
                    let spoken = face.spokenName + (award.map { ", " + points($0.points) } ?? "")
                    let paper = face
                        .overlay(RoundedRectangle(cornerRadius: width * 0.08)
                            .fill(.black.opacity(complete || movedCard ? 0 : 0.26))
                            .transaction { $0.animation = nil })
                        .accessibilityLabel(spoken)
                    Group {
                        if let trick = tricks.first(where: { $0.plays.contains(where: { $0.card.id == card.id }) }) {
                            Button { review = Selection(trick: trick, card: card) } label: { paper }
                                .buttonStyle(.plain)
                                .accessibilityHint("Review trick \(trick.number)")
                        } else {
                            paper.accessibilityValue("In hand, " + (caption ?? ""))
                        }
                    }
                    .rotationEffect(.degrees(Double((i % 3) - 1) * 2))
                    .offset(y: movedCard ? -rise : 0)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: movedCard)
                    .scaleEffect((origin?.1 ?? width) / width)
                    .position(x: origin.map { $0.0.x - corner.x } ?? x,
                              y: origin.map { $0.0.y - corner.y } ?? y)
                }
            }
            .frame(height: width * 1.4 + rise + 3)
            if labels {
                Text(caption ?? " ")
                    .font(.system(size: compact ? 13 : 15, weight: .medium))
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .foregroundStyle(HousePalette.textSecondary)
            }
        }
    }

    private func side(_ members: [String]) -> some View {
        let order = ["high", "jack", "off_jack", "high_joker", "low_joker", "ten", "three", "off_three", "low", "game"]
        let awards = ledger.awards.filter { $0.wonBy.map(members.contains) == true }
            .sorted { (order.firstIndex(of: $0.category) ?? 0) < (order.firstIndex(of: $1.category) ?? 0) }
        // In classic Pitch one card can earn both Jack and High or Low.
        let marks = Dictionary(grouping: awards) { $0.card?.id }
        let visible = awards.filter { marks[$0.card?.id]?.first == $0 }
        let total = awards.reduce(0) { $0 + $1.points }
        let low = awards.first { $0.category == "low" }?.wonBy
        let kept = low.map { name($0) + (state.rules.lowToCaptor ? " took Low" : " kept Low") }
        let count = pips(for: members).map { "\($0) " + ($0 == 1 ? "pip" : "pips") }
        let detail = [kept, count].compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: tight ? 3 : 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(names(members))
                Spacer(minLength: 2)
                Text(points(total)).bold().fixedSize()
            }
            .font(.system(size: compact ? 16 : 18, weight: .semibold))
            .accessibilityElement(children: .combine)
            if !awards.isEmpty {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(visible, id: \.category) { award in
                        let credits = marks[award.card?.id] ?? [award]
                        if let card = award.card,
                           let trick = tricks.first(where: { $0.plays.contains(where: { $0.card.id == card.id }) }) {
                            Button { review = Selection(trick: trick, card: card) } label: {
                                mark(award, credits: credits)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Review trick \(trick.number)")
                        } else {
                            mark(award, credits: credits)
                        }
                    }
                }
            }
            if !detail.isEmpty {
                Text(detail)
                    .font(.system(size: compact ? 14 : 16, weight: .medium))
                    .foregroundStyle(HousePalette.textSecondary)
            }
        }
    }

    private func mark(_ award: PitchPointAwardWire, credits: [PitchPointAwardWire]) -> some View {
        let classic = state.rules.pointsMode == "three"
        let size: CGFloat = tight ? 18 : compact ? 20 : 23
        let title = award.card.map { $0.joker != nil && state.rules.firstJokerHigh ? "Joker" : $0.accessibleName } ?? award.label
        let credit = award.wonBy.map { " to " + name($0) } ?? ""
        let combined = credits.count > 1
        let total = credits.reduce(0) { $0 + $1.points }
        let layout = combined ? AnyLayout(HStackLayout(spacing: 5)) : AnyLayout(VStackLayout(spacing: 3))
        return layout {
            Group {
                if let card = award.card {
                    if let suit = card.suit, let rank = card.rank {
                        VStack(spacing: 0) {
                            Text(rank.label).font(.system(size: size, weight: .bold))
                            Image(systemName: suit.playingSuit.sfSymbolName).font(.system(size: size * 0.81))
                        }
                        .foregroundStyle(HousePalette.suitColor(for: suit.playingSuit, highContrast: prefs.highContrast))
                    } else {
                        let filled = state.rules.firstJokerHigh || card.joker == .high
                        VStack(spacing: 1) {
                            JesterHatIcon(isHigh: filled, size: size)
                            Image(systemName: filled ? "star.fill" : "star").font(.system(size: size * 0.77, weight: .bold))
                        }
                        .foregroundStyle(filled ? HousePalette.jokerHighPlum : HousePalette.jokerLowTeal)
                    }
                } else {
                    Text(award.label).font(.system(size: 14, weight: .bold)).foregroundStyle(ScorePadPalette.inkPrimary)
                }
            }
            .frame(maxWidth: combined ? 42 : .infinity)
            .frame(height: tight ? 42 : compact ? 48 : 56)
            .background(ScorePadPalette.paperTop, in: RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 4) {
                ForEach(credits, id: \.category) { item in
                    let value = classic && item.card != nil ? item.label + " " + String(item.points) : String(item.points)
                    Text(value).font(.system(size: classic ? 14 : 16, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
        }
        .padding(.horizontal, 2)
        .frame(maxWidth: combined ? 106 : classic ? 61 : compact ? 46 : 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(points(total))\(credit)")
    }

}

/// Tabbed multi-trick book matching Web's `pt-book`, wrapped in `RoomSheet` so Light & Dark
/// contrast and the `"Done"` button stay sharp in every appearance mode.
struct PitchTrickBookView: View {
    let handNumber: Int
    let tricks: [PitchCompletedTrickWire]
    let seatID: String
    let prefs: PersonalPrefs
    let equalJokers: Bool
    var ledger: PitchHandLedgerWire? = nil
    var nextLeaderFallback: String? = nil
    let name: (String) -> String

    @State private var currentNumber: Int
    @State private var highlightedCardID: UInt32?

    init(
        handNumber: Int,
        tricks: [PitchCompletedTrickWire],
        initialTrickNumber: Int? = nil,
        selectedCardID: UInt32? = nil,
        seatID: String,
        prefs: PersonalPrefs,
        equalJokers: Bool,
        ledger: PitchHandLedgerWire? = nil,
        nextLeaderFallback: String? = nil,
        name: @escaping (String) -> String
    ) {
        self.handNumber = handNumber
        self.tricks = tricks
        self.seatID = seatID
        self.prefs = prefs
        self.equalJokers = equalJokers
        self.ledger = ledger
        self.nextLeaderFallback = nextLeaderFallback
        self.name = name
        let start = initialTrickNumber ?? tricks.last?.number ?? 1
        _currentNumber = State(initialValue: start)
        _highlightedCardID = State(initialValue: selectedCardID)
    }

    private var activeTrick: PitchCompletedTrickWire? {
        tricks.first(where: { $0.number == currentNumber }) ?? tricks.last
    }

    private func nextLeader(after trick: PitchCompletedTrickWire) -> String? {
        if let following = tricks.first(where: { $0.number == trick.number + 1 })?.plays.first?.seat {
            return following
        }
        return nextLeaderFallback
    }

    private func trickFor(cardID: UInt32) -> PitchCompletedTrickWire? {
        tricks.first(where: { $0.plays.contains(where: { $0.card.id == cardID }) })
    }

    private func pointsText(_ n: Int) -> String {
        "\(n) " + (n == 1 ? "point" : "points")
    }

    var body: some View {
        let subtitle: String? = activeTrick.map { "Trick \($0.number) of \(max(tricks.count, $0.number))" }
        RoomSheet(title: "Hand \(handNumber)", subtitle: subtitle) {
            VStack(alignment: .leading, spacing: 14) {
                if tricks.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(tricks, id: \.number) { trick in
                                let selected = trick.number == activeTrick?.number
                                Button {
                                    HouseHaptics.selection()
                                    currentNumber = trick.number
                                    if let hid = highlightedCardID,
                                       !trick.plays.contains(where: { $0.card.id == hid }) {
                                        highlightedCardID = nil
                                    }
                                } label: {
                                    Text("Trick \(trick.number)")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(selected ? Room.onAccent : Room.accent)
                                        .padding(.horizontal, 12)
                                        .frame(minHeight: 40)
                                        .background(
                                            selected ? Room.accent : Room.accent.opacity(0.10),
                                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        )
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Trick \(trick.number), won by \(name(trick.winner))")
                                .accessibilityAddTraits(selected ? .isSelected : [])
                            }
                        }
                    }
                    .padding(.top, 14)
                }

                if let trick = activeTrick {
                    VStack(spacing: 14) {
                        Text("\(name(trick.winner)) won trick \(trick.number)")
                            .font(.system(size: 20, weight: .bold, design: .serif))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)

                        GeometryReader { box in
                            PitchScoreReviewPlays(
                                trick: trick,
                                selectedID: highlightedCardID ?? UInt32.max,
                                prefs: prefs,
                                equalJokers: equalJokers,
                                name: name,
                                width: max(120, box.size.width)
                            )
                            .frame(maxWidth: .infinity)
                        }
                        .frame(height: trickStageHeight(for: trick))

                        if let next = nextLeader(after: trick), next != trick.winner {
                            Text("\(name(next)) \(next == seatID ? "lead next" : "leads next")")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(CardHandTone.feltMint)
                        }

                        if let ledger {
                            let trickAwards = ledger.awards.filter { award in
                                if let hid = highlightedCardID, award.card?.id == hid { return true }
                                guard let cid = award.card?.id else { return false }
                                return trick.plays.contains(where: { $0.card.id == cid })
                            }
                            if !trickAwards.isEmpty {
                                VStack(spacing: 4) {
                                    ForEach(trickAwards, id: \.category) { award in
                                        let cardLabel = award.card.map {
                                            $0.joker != nil && equalJokers ? "Joker" : $0.shortLabel
                                        } ?? award.label
                                        let label = award.card != nil && award.card?.joker == nil
                                            ? "\(award.label) \(cardLabel)"
                                            : award.label
                                        Text("\(label) · \(pointsText(award.points)) to \(name(award.wonBy ?? trick.winner))")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.white.opacity(0.94))
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity)
                    .background(
                        Color(red: 0.085, green: 0.314, blue: 0.25),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .padding(.top, tricks.count > 1 ? 0 : 14)
                }

                if let ledger, !ledger.awards.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Hand points")
                                .font(.system(.headline, design: .serif, weight: .semibold))
                            Spacer()
                            Text("Bidders \(ledger.biddingTeamPoints) · Defenders \(ledger.defendingTeamPoints)")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Room.muted)
                        }

                        VStack(spacing: 0) {
                            ForEach(Array(ledger.awards.enumerated()), id: \.element.category) { idx, award in
                                if idx > 0 { RoomLine() }
                                let found = award.card.flatMap { trickFor(cardID: $0.id) }
                                let isSelected = award.card?.id != nil && highlightedCardID == award.card?.id
                                let title = award.card.map { c in
                                    c.joker != nil ? award.label : "\(award.label) \(c.shortLabel)"
                                } ?? award.label
                                let row = HStack(spacing: 8) {
                                    Text(title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(isSelected ? Room.onAccent : Room.ink)
                                    Spacer(minLength: 4)
                                    Text(award.wonBy.map(name) ?? "Unclaimed")
                                        .font(.subheadline)
                                        .foregroundStyle(isSelected ? Room.onAccent.opacity(0.9) : Room.muted)
                                    Text(award.wonBy != nil ? "+\(award.points)" : "–")
                                        .font(.subheadline.bold().monospacedDigit())
                                        .foregroundStyle(isSelected ? Room.onAccent : Room.ink)
                                        .frame(minWidth: 26, alignment: .trailing)
                                    if let found {
                                        Text("T\(found.number) ›")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(isSelected ? Room.onAccent : Room.accent)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .frame(minHeight: 44)
                                .background(isSelected ? Room.accent : Color.clear)
                                .contentShape(Rectangle())

                                if let found, let card = award.card {
                                    Button {
                                        HouseHaptics.selection()
                                        currentNumber = found.number
                                        highlightedCardID = card.id
                                    } label: { row }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                                } else {
                                    row
                                }
                            }
                        }
                        .background(Room.ground.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
    }

    private func trickStageHeight(for trick: PitchCompletedTrickWire) -> CGFloat {
        let split = trick.plays.count > 4
        return split ? 255 : 165
    }
}

struct PitchScoreReviewPlays: View {
    let trick: PitchCompletedTrickWire
    let selectedID: UInt32
    let prefs: PersonalPrefs
    let equalJokers: Bool
    let name: (String) -> String
    let width: CGFloat

    private func cardWidth(for plays: ArraySlice<PitchTrickPlayWire>) -> CGFloat {
        let extra = CGFloat(max(0, plays.count - 1)) * 6
        let span = plays.reduce(CGFloat.zero) { $0 + PitchReviewStack.span($1) }
        return max(1, min(98, floor((width - extra) / max(1, span))))
    }

    var body: some View {
        let plays = trick.plays
        let split = cardWidth(for: plays[...]) < 60 ? (plays.count + 1) / 2 : plays.count
        let first = plays.prefix(split)
        let last = plays.dropFirst(split)
        let card = min(cardWidth(for: first), cardWidth(for: last))
        VStack(spacing: 12) {
            row(first, width: card)
            if !last.isEmpty { row(last, width: card) }
        }
    }

    private func row(_ plays: ArraySlice<PitchTrickPlayWire>, width: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 6) {
            ForEach(plays) { play in
                let selected = selectedID == play.card.id
                VStack(alignment: .trailing, spacing: 6) {
                    PitchReviewStack(play: play, won: play.seat == trick.winner, prefs: prefs,
                                     equalJokers: equalJokers, width: width)
                    Text(name(play.seat)).font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(play.seat == trick.winner ? CardHandTone.feltMint : .white)
                        .minimumScaleFactor(0.72).lineLimit(1).frame(width: width)
                    if selected {
                        Image(systemName: "arrow.up")
                            .foregroundStyle(CardHandTone.feltMint)
                            .frame(width: width).accessibilityHidden(true)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

// MARK: - Bare Unlined Cream Bridge T-Pad (WE | THEY — Only the Real Functional T-Line!)

struct BridgePaperTPadView: View {
    @Environment(\.tableSeats) private var tableSeats
    let state: BridgeSeatState
    let scores: [String: Int]
    let seatID: String
    let isFinished: Bool
    var compact: Bool = false

    private var viewerIsNS: Bool {
        let nsSeats = state.partnerships["NS"] ?? [
            state.compassSeats["north"] ?? state.compassSeats["N"] ?? state.compassSeats["North"] ?? "North",
            state.compassSeats["south"] ?? state.compassSeats["S"] ?? state.compassSeats["South"] ?? "South",
        ]
        return nsSeats.contains(seatID)
    }

    private var weSide: String { viewerIsNS ? "NS" : "EW" }
    private var theySide: String { viewerIsNS ? "EW" : "NS" }

    private var weNames: String {
        let members = state.partnerships[weSide] ?? []
        return members.map { tableSeats.displayName($0, selfSeatID: seatID) }.joined(separator: " · ")
    }

    private var theyNames: String {
        let members = state.partnerships[theySide] ?? []
        return members.map { tableSeats.displayName($0, selfSeatID: seatID) }.joined(separator: " · ")
    }

    private var weTotal: Int {
        if let direct = scores[weSide] { return direct }
        if let rep = state.partnerships[weSide]?.first, let s = scores[rep] { return s }
        return viewerIsNS
            ? (state.rubber.nsBelowTotal + state.rubber.nsAboveTotal)
            : (state.rubber.ewBelowTotal + state.rubber.ewAboveTotal)
    }

    private var theyTotal: Int {
        if let direct = scores[theySide] { return direct }
        if let rep = state.partnerships[theySide]?.first, let s = scores[rep] { return s }
        return viewerIsNS
            ? (state.rubber.ewBelowTotal + state.rubber.ewAboveTotal)
            : (state.rubber.nsBelowTotal + state.rubber.nsAboveTotal)
    }

    private var deals: [BridgeScoreBreakdownWire] {
        state.dealHistory.isEmpty ? (state.lastBreakdown.map { [$0] } ?? []) : state.dealHistory
    }

    private struct AboveEntry: Identifiable {
        let id: String
        let points: Int
    }

    private struct BelowEntry: Identifiable {
        let id: String
        let side: String
        let points: Int
        let closesGame: Bool
    }

    private func aboveEntries(for side: String) -> [AboveEntry] {
        var out: [AboveEntry] = []
        for d in deals where !d.passedOut {
            guard d.awardedTo == side else { continue }
            let abovePts = d.overtrickScore + d.undertrickPenalty + d.gameBonus + d.partScoreBonus + d.slamBonus + d.insultBonus + d.rubberBonus
            if abovePts > 0 {
                out.append(AboveEntry(id: "above_\(side)_\(d.dealNumber)", points: abovePts))
            }
        }
        return out
    }

    private var belowEntries: [BelowEntry] {
        var out: [BelowEntry] = []
        let isRubber = state.rules.scoringMode == "rubber"
        var wePart = 0
        var theyPart = 0
        for d in deals where !d.passedOut && d.made && d.contractTrickScore > 0 {
            guard let side = d.awardedTo else { continue }
            var closesGame = false
            if isRubber {
                if side == weSide {
                    wePart += d.contractTrickScore
                    if wePart >= 100 {
                        closesGame = true
                        wePart = 0
                        theyPart = 0
                    }
                } else {
                    theyPart += d.contractTrickScore
                    if theyPart >= 100 {
                        closesGame = true
                        wePart = 0
                        theyPart = 0
                    }
                }
            } else {
                closesGame = d.contractTrickScore >= 100
            }
            out.append(BelowEntry(
                id: "below_\(d.dealNumber)",
                side: side,
                points: d.contractTrickScore,
                closesGame: closesGame
            ))
        }
        return out
    }

    var body: some View {
        let weAbove = aboveEntries(for: weSide)
        let theyAbove = aboveEntries(for: theySide)
        let below = belowEntries

        return VStack(spacing: 0) {
            // WE | THEY Header separated ONLY by the vertical center T-stem
            HStack(spacing: 0) {
                VStack(spacing: 2) {
                    Text("WE")
                        .font(.system(size: compact ? 17 : 20, weight: .black, design: .serif))
                        .tracking(1.0)
                        .foregroundStyle(ScorePadPalette.inkHeader)
                    Text(weNames)
                        .font(.system(size: compact ? 10 : 11, weight: .medium))
                        .foregroundStyle(ScorePadPalette.inkMuted)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, compact ? 16 : 20)
                .padding(.bottom, compact ? 8 : 10)

                Rectangle()
                    .fill(ScorePadPalette.headerRule)
                    .frame(width: 2)

                VStack(spacing: 2) {
                    Text("THEY")
                        .font(.system(size: compact ? 17 : 20, weight: .black, design: .serif))
                        .tracking(1.0)
                        .foregroundStyle(ScorePadPalette.inkHeader)
                    Text(theyNames)
                        .font(.system(size: compact ? 10 : 11, weight: .medium))
                        .foregroundStyle(ScorePadPalette.inkMuted)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, compact ? 16 : 20)
                .padding(.bottom, compact ? 8 : 10)
            }
            .fixedSize(horizontal: false, vertical: true)

            // Above the Line (honors, overtricks, bonuses, penalties stacked upward from the T-bar)
            HStack(spacing: 0) {
                aboveColumn(entries: weAbove)
                Rectangle().fill(ScorePadPalette.headerRule).frame(width: 2)
                aboveColumn(entries: theyAbove)
            }
            .frame(minHeight: compact ? 74 : 92)

            // THE ICONIC BRIDGE HORIZONTAL T-LINE
            Rectangle()
                .fill(ScorePadPalette.headerRule)
                .frame(height: 2.2)

            // Below the Line (trick points stacked downward, horizontal pen line ONLY when a 100+ game closes)
            VStack(spacing: 0) {
                if below.isEmpty {
                    HStack(spacing: 0) {
                        Color.clear.frame(maxWidth: .infinity)
                        Rectangle().fill(ScorePadPalette.headerRule).frame(width: 2)
                        Color.clear.frame(maxWidth: .infinity)
                    }
                    .frame(height: compact ? 64 : 80)
                } else {
                    ForEach(below) { entry in
                        HStack(spacing: 0) {
                            belowCell(points: entry.side == weSide ? entry.points : nil)
                                .frame(maxWidth: .infinity)
                            Rectangle().fill(ScorePadPalette.headerRule).frame(width: 2)
                            belowCell(points: entry.side == theySide ? entry.points : nil)
                                .frame(maxWidth: .infinity)
                        }
                        .fixedSize(horizontal: false, vertical: true)

                        if entry.closesGame {
                            Rectangle()
                                .fill(ScorePadPalette.headerRule.opacity(0.82))
                                .frame(height: 1.6)
                        }
                    }

                    HStack(spacing: 0) {
                        Color.clear.frame(maxWidth: .infinity)
                        Rectangle().fill(ScorePadPalette.headerRule).frame(width: 2)
                        Color.clear.frame(maxWidth: .infinity)
                    }
                    .frame(height: compact ? 20 : 28)
                }
            }

            // Single sum line + running totals (winner circled when finished)
            Rectangle()
                .fill(ScorePadPalette.headerRule.opacity(0.76))
                .frame(height: 1.4)

            HStack(spacing: 0) {
                totalCell(value: weTotal, isWinner: isFinished && weTotal > theyTotal && weTotal > 0)
                Rectangle().fill(ScorePadPalette.headerRule).frame(width: 2)
                totalCell(value: theyTotal, isWinner: isFinished && theyTotal > weTotal && theyTotal > 0)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, compact ? 10 : 14)
        }
        .padding(.horizontal, compact ? 14 : 22)
        .background(
            LinearGradient(
                colors: [ScorePadPalette.paperTop, ScorePadPalette.paperBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .shadow(color: Color.black.opacity(0.42), radius: 18, x: 0, y: 8)
    }

    private func aboveColumn(entries: [AboveEntry]) -> some View {
        VStack(spacing: 5) {
            Spacer(minLength: 10)
            ForEach(entries.reversed()) { entry in
                Text("\(entry.points)")
                    .font(.system(size: compact ? 17 : 20, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(ScorePadPalette.inkPrimary)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func belowCell(points: Int?) -> some View {
        if let points {
            Text("\(points)")
                .font(.system(size: compact ? 18 : 21, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(ScorePadPalette.inkPrimary)
                .padding(.vertical, compact ? 7 : 9)
        } else {
            Color.clear.frame(height: compact ? 32 : 38)
        }
    }

    private func totalCell(value: Int, isWinner: Bool) -> some View {
        Text("\(value)")
            .font(.system(size: compact ? 23 : 27, weight: .black, design: .rounded).monospacedDigit())
            .foregroundStyle(ScorePadPalette.inkPrimary)
            .padding(.horizontal, isWinner ? 14 : 4)
            .padding(.vertical, isWinner ? 5 : 0)
            .overlay {
                if isWinner {
                    HandDrawnWinnerLoopShape()
                        .stroke(
                            ScorePadPalette.winnerCircleInk,
                            style: StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round)
                        )
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, compact ? 10 : 13)
    }
}

// MARK: - Plain Unlined Cream Bridge Auction Sheet (W  N  E  S)

struct BridgeCompassAuctionPadView: View {
    @Environment(\.tableSeats) private var tableSeats
    let history: [BridgeAuctionRecordWire]
    let compassSeats: [String: String]
    let seatID: String
    var compact: Bool = false

    private let order = ["W", "N", "E", "S"]

    private func shortCompass(_ raw: String) -> String {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "w", "west": return "W"
        case "n", "north": return "N"
        case "e", "east": return "E"
        case "s", "south": return "S"
        default: return String(raw.prefix(1)).uppercased()
        }
    }

    private func seatForCompass(_ short: String) -> String {
        let full: String
        switch short {
        case "W": full = "west"
        case "N": full = "north"
        case "E": full = "east"
        default: full = "south"
        }
        return compassSeats[full] ?? compassSeats[full.capitalized] ?? compassSeats[short] ?? short
    }

    private var rows: [[BridgeAuctionRecordWire?]] {
        guard let first = history.first, let startIdx = order.firstIndex(of: shortCompass(first.compass)) else { return [] }
        var flat: [BridgeAuctionRecordWire?] = Array(repeating: nil, count: startIdx)
        flat.append(contentsOf: history.map { Optional($0) })
        while flat.count % 4 != 0 { flat.append(nil) }
        return stride(from: 0, to: flat.count, by: 4).map { Array(flat[$0..<min($0 + 4, flat.count)]) }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Individually underlined compass headers (W  N  E  S) — zero binding bar or grid borders
            HStack(spacing: compact ? 8 : 14) {
                ForEach(order, id: \.self) { comp in
                    let seatName = seatForCompass(comp)
                    VStack(spacing: 2) {
                        Text(comp)
                            .font(.system(size: compact ? 15 : 17, weight: .black, design: .serif))
                            .foregroundStyle(ScorePadPalette.inkHeader)
                            .padding(.bottom, 2.5)
                            .overlay(alignment: .bottom) {
                                HandDrawnUnderlineShape()
                                    .stroke(ScorePadPalette.inkHeader.opacity(0.72), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                                    .frame(height: 3)
                            }
                        Text(tableSeats.displayName(seatName, selfSeatID: seatID))
                            .font(.system(size: compact ? 9.5 : 10.5, weight: .medium))
                            .foregroundStyle(ScorePadPalette.inkMuted)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, compact ? 18 : 22)
            .padding(.bottom, compact ? 12 : 16)

            if !rows.isEmpty {
                VStack(spacing: compact ? 6 : 8) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        HStack(spacing: compact ? 8 : 14) {
                            ForEach(0..<4, id: \.self) { cIdx in
                                callCell(row[cIdx])
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
            }

            Spacer(minLength: rows.isEmpty ? 72 : 28)
        }
        .padding(.horizontal, compact ? 16 : 24)
        .padding(.bottom, 14)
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
    }

    @ViewBuilder
    private func callCell(_ entry: BridgeAuctionRecordWire?) -> some View {
        if let entry {
            switch entry.call {
            case .pass:
                Text("Pass")
                    .font(.system(size: 14, weight: .medium, design: .serif))
                    .foregroundStyle(ScorePadPalette.inkMuted)
            case .double:
                Text("X")
                    .font(.system(size: 16, weight: .black))
                    .foregroundStyle(ScorePadPalette.suitCrimson)
            case .redouble:
                Text("XX")
                    .font(.system(size: 16, weight: .black))
                    .foregroundStyle(ScorePadPalette.suitCrimson)
            case let .bid(level, strain):
                let isRed = strain == .hearts || strain == .diamonds
                HStack(spacing: 1) {
                    Text("\(level)")
                        .foregroundStyle(ScorePadPalette.inkPrimary)
                    Text(strain.symbol)
                        .foregroundStyle(isRed ? ScorePadPalette.suitCrimson : ScorePadPalette.inkPrimary)
                }
                .font(.system(size: 16.5, weight: .bold))
            }
        } else {
            Color.clear.frame(height: 20)
        }
    }
}

// MARK: - Nerts, Rolling Green, Tiles & Cribbage Paper Score Builders

enum MultiRoundPadBuilders {
    static func nertsPad(state: NertsSeatState, seatID: String, tableSeats: TableSeatFormatting) -> (columns: [PaperScoreColumn], rows: [PaperScoreRow]) {
        let winnerSet = Set(state.winners)
        let cols = state.players.map { p in
            PaperScoreColumn(
                id: p.seatID,
                title: tableSeats.displayName(p.seatID, selfSeatID: seatID),
                isSelf: p.seatID == seatID,
                isWinner: winnerSet.contains(p.seatID)
            )
        }
        let history = state.roundHistory.isEmpty ? (state.lastRoundSummary.map { [$0] } ?? []) : state.roundHistory
        let lastIdx = history.count - 1
        let rows: [PaperScoreRow] = history.enumerated().map { idx, round in
            let isLatest = idx == lastIdx
            var cells: [String: PaperScoreCellValue] = [:]
            for s in round.seatScores {
                let penalty = s.remainingNerts * 2
                let mathNote = penalty > 0 ? "+\(s.foundationCards) −\(penalty)" : "+\(s.foundationCards)"
                cells[s.seatID] = PaperScoreCellValue(
                    cumulative: s.cumulativeScore,
                    delta: s.roundDelta,
                    note: mathNote,
                    isCrossedOff: !isLatest,
                    isWinnerScore: isLatest && winnerSet.contains(s.seatID)
                )
            }
            return PaperScoreRow(id: "nerts_r\(round.round)_\(idx)", cells: cells)
        }
        if rows.isEmpty {
            let zeros = Dictionary(uniqueKeysWithValues: state.players.map { p in
                (p.seatID, PaperScoreCellValue(cumulative: p.score, isCrossedOff: false, isWinnerScore: false))
            })
            return (cols, [PaperScoreRow(id: "nerts_opening", cells: zeros)])
        }
        return (cols, rows)
    }

    static func nertsPeek(state: NertsSeatState, scores: [String: Int], seatID: String, tableSeats: TableSeatFormatting) -> PeekingScorePreview {
        let history = state.roundHistory.isEmpty ? (state.lastRoundSummary.map { [$0] } ?? []) : state.roundHistory
        let myTitle = tableSeats.displayName(seatID, selfSeatID: seatID)
        let allTotals = history.compactMap { r in r.seatScores.first(where: { $0.seatID == seatID })?.cumulativeScore }
        let priorTotals = allTotals.count > 1 ? Array(allTotals.dropLast()) : []
        let myCurrent = scores[seatID] ?? state.players.first(where: { $0.seatID == seatID })?.score ?? allTotals.last ?? 0
        let neighbor = state.players.first(where: { $0.seatID != seatID })
        return .notebook(
            primaryTitle: myTitle,
            primaryHistory: priorTotals,
            primaryCurrent: myCurrent,
            peekTitle: neighbor.map { tableSeats.displayName($0.seatID, selfSeatID: seatID) },
            peekCurrent: neighbor.map { scores[$0.seatID] ?? $0.score }
        )
    }

    static func rollingGreenPad(state: RollingGreenSeatState, seatID: String, isFinished: Bool, tableSeats: TableSeatFormatting) -> (columns: [PaperScoreColumn], rows: [PaperScoreRow]) {
        let maxScore = state.players.map(\.score).max() ?? 0
        let winnerSet: Set<String> = isFinished
            ? Set(state.players.filter { $0.score == maxScore }.map(\.seatID))
            : []
        let cols = state.players.map { p in
            PaperScoreColumn(
                id: p.seatID,
                title: tableSeats.displayName(p.seatID, selfSeatID: seatID),
                isSelf: p.seatID == seatID,
                isWinner: winnerSet.contains(p.seatID)
            )
        }
        let history = state.roundHistory.isEmpty ? (state.lastRoundSummary.map { [$0] } ?? []) : state.roundHistory
        let lastIdx = history.count - 1
        let rows: [PaperScoreRow] = history.enumerated().map { idx, round in
            let isLatest = idx == lastIdx
            var cells: [String: PaperScoreCellValue] = [:]
            for p in state.players {
                let cum = round.cumulativeScores[p.seatID] ?? p.score
                let delta = round.roundScores[p.seatID]
                cells[p.seatID] = PaperScoreCellValue(
                    cumulative: cum,
                    delta: delta,
                    note: delta.map { PitchScorePadBuilder.signed($0) },
                    isCrossedOff: !isLatest,
                    isWinnerScore: isLatest && winnerSet.contains(p.seatID)
                )
            }
            return PaperScoreRow(id: "rg_r\(round.round)_\(idx)", cells: cells)
        }
        if rows.isEmpty {
            let zeros = Dictionary(uniqueKeysWithValues: state.players.map { p in
                (p.seatID, PaperScoreCellValue(cumulative: p.score, isCrossedOff: false, isWinnerScore: false))
            })
            return (cols, [PaperScoreRow(id: "rg_opening", cells: zeros)])
        }
        return (cols, rows)
    }

    static func rollingGreenPeek(state: RollingGreenSeatState, scores: [String: Int], seatID: String, tableSeats: TableSeatFormatting) -> PeekingScorePreview {
        let history = state.roundHistory.isEmpty ? (state.lastRoundSummary.map { [$0] } ?? []) : state.roundHistory
        let myTitle = tableSeats.displayName(seatID, selfSeatID: seatID)
        let allTotals = history.compactMap { $0.cumulativeScores[seatID] }
        let priorTotals = allTotals.count > 1 ? Array(allTotals.dropLast()) : []
        let myCurrent = scores[seatID] ?? state.players.first(where: { $0.seatID == seatID })?.score ?? allTotals.last ?? 0
        let neighbor = state.players.first(where: { $0.seatID != seatID })
        return .notebook(
            primaryTitle: myTitle,
            primaryHistory: priorTotals,
            primaryCurrent: myCurrent,
            peekTitle: neighbor.map { tableSeats.displayName($0.seatID, selfSeatID: seatID) },
            peekCurrent: neighbor.map { scores[$0.seatID] ?? $0.score }
        )
    }

    static func tilesWordPad(state: TilesSeatState, scores: [String: Int], seatID: String, isFinished: Bool, tableSeats: TableSeatFormatting) -> (columns: [PaperScoreColumn], rows: [PaperScoreRow]) {
        let maxScore = state.seats.map { scores[$0] ?? 0 }.max() ?? 0
        let winnerSet: Set<String> = isFinished
            ? Set(state.seats.filter { (scores[$0] ?? 0) == maxScore })
            : []
        let cols = state.seats.map { s in
            PaperScoreColumn(
                id: s,
                title: tableSeats.displayName(s, selfSeatID: seatID),
                isSelf: s == seatID,
                isWinner: winnerSet.contains(s)
            )
        }

        var perSeatEntries: [String: [TilesScoreEntryWire]] = [:]
        for seat in state.seats {
            perSeatEntries[seat] = []
        }
        for entry in state.scoreHistory {
            perSeatEntries[entry.seat, default: []].append(entry)
        }
        let maxTurns = state.seats.map { perSeatEntries[$0]?.count ?? 0 }.max() ?? 0

        let rows: [PaperScoreRow] = (0..<maxTurns).map { turnIdx in
            var cells: [String: PaperScoreCellValue] = [:]
            for seat in state.seats {
                guard let entries = perSeatEntries[seat], turnIdx < entries.count else { continue }
                let entry = entries[turnIdx]
                let isSeatLatest = turnIdx == entries.count - 1
                let wordLabel = entry.words.joined(separator: ", ")
                cells[seat] = PaperScoreCellValue(
                    cumulative: entry.cumulativeScore,
                    delta: nil,
                    note: wordLabel.isEmpty ? nil : wordLabel,
                    isCrossedOff: !isSeatLatest,
                    isWinnerScore: isFinished && isSeatLatest && winnerSet.contains(seat)
                )
            }
            return PaperScoreRow(id: "tiles_turn_\(turnIdx)", cells: cells)
        }
        if rows.isEmpty {
            let zeros = Dictionary(uniqueKeysWithValues: state.seats.map { s in
                (s, PaperScoreCellValue(cumulative: scores[s] ?? 0, isCrossedOff: false, isWinnerScore: false))
            })
            return (cols, [PaperScoreRow(id: "tiles_opening", cells: zeros)])
        }
        return (cols, rows)
    }

    static func tilesPeek(state: TilesSeatState, scores: [String: Int], seatID: String, tableSeats: TableSeatFormatting) -> PeekingScorePreview {
        let myTitle = tableSeats.displayName(seatID, selfSeatID: seatID)
        let myEntries = state.scoreHistory.filter { $0.seat == seatID }.map(\.cumulativeScore)
        let priorTotals = myEntries.count > 1 ? Array(myEntries.dropLast()) : []
        let myCurrent = scores[seatID] ?? myEntries.last ?? 0
        let neighbor = state.seats.first(where: { $0 != seatID })
        return .notebook(
            primaryTitle: myTitle,
            primaryHistory: priorTotals,
            primaryCurrent: myCurrent,
            peekTitle: neighbor.map { tableSeats.displayName($0, selfSeatID: seatID) },
            peekCurrent: neighbor.map { scores[$0] ?? 0 }
        )
    }

    static func cribbagePegPad(state: CribbageSeatState, seatID: String, tableSeats: TableSeatFormatting) -> (columns: [PaperScoreColumn], rows: [PaperScoreRow]) {
        let cols = state.tracks.map { track in
            let names = track.members.map { tableSeats.displayName($0, selfSeatID: seatID) }
            return PaperScoreColumn(
                id: track.teamID,
                title: names.joined(separator: " / "),
                isSelf: track.members.contains(seatID),
                isWinner: state.winnerTeam == track.teamID
            )
        }

        // Pack each team's pegging entries vertically down their own column (zero sparse staircase rows!)
        var perTeam: [String: [CribbagePegEventWire]] = [:]
        for col in cols {
            perTeam[col.id] = []
        }
        for ev in state.recentPegEvents {
            perTeam[ev.teamID, default: []].append(ev)
        }
        let maxCount = cols.map { perTeam[$0.id]?.count ?? 0 }.max() ?? 0

        let memberCounts = Dictionary(uniqueKeysWithValues: state.tracks.map { ($0.teamID, $0.members.count) })
        let rows: [PaperScoreRow] = (0..<maxCount).map { idx in
            var cells: [String: PaperScoreCellValue] = [:]
            for col in cols {
                guard let list = perTeam[col.id], idx < list.count else { continue }
                let ev = list[idx]
                let isLatest = idx == list.count - 1
                var cleanReason = ev.reason
                    .replacingOccurrences(of: " +\(ev.points)", with: "")
                    .replacingOccurrences(of: " (+\(ev.points))", with: "")
                    .replacingOccurrences(of: " (claimed +\(ev.points))", with: "")
                if (memberCounts[col.id] ?? 1) <= 1 {
                    if let range = cleanReason.range(of: "'s ") ?? cleanReason.range(of: "’s ") {
                        let tail = String(cleanReason[range.upperBound...])
                        cleanReason = tail.prefix(1).uppercased() + tail.dropFirst()
                    }
                }
                cells[col.id] = PaperScoreCellValue(
                    cumulative: ev.toScore,
                    delta: nil,
                    note: cleanReason.isEmpty ? nil : cleanReason,
                    isCrossedOff: !isLatest,
                    isWinnerScore: state.winnerTeam == col.id && isLatest
                )
            }
            return PaperScoreRow(id: "crib_peg_\(idx)", cells: cells)
        }
        return (cols, rows)
    }
}
