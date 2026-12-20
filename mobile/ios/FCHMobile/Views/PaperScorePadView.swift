import SwiftUI
import FCHMobileCore

// MARK: - Human-Table Seat Formatting (Zero "You (You)" or "You's Hand"!)

enum TableSeatFormatting {
    /// Clean human-written name for a paper score pad column or table label.
    /// Never produces `"You (You)"` when the local player's seat is already named `"You"`.
    static func displayName(_ seat: String, selfSeatID: String) -> String {
        if seat == selfSeatID {
            return seat.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "you" ? "You" : seat
        }
        return seat
    }

    /// Natural possessive label (`"Your Hand"`, `"Grandpa's Crib"` — never `"You's Hand"`!).
    static func possessive(_ seat: String, selfSeatID: String, noun: String) -> String {
        if seat == selfSeatID && seat.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "you" {
            return "Your \(noun)"
        }
        let clean = displayName(seat, selfSeatID: selfSeatID)
        let suffix = clean.hasSuffix("s") ? "’" : "’s"
        return "\(clean)\(suffix) \(noun)"
    }
}

// MARK: - Paper Score Pad Palette (Warm Archival Cream Paper Laid on Green Baize)

enum ScorePadPalette {
    static let paperTop = Color(red: 250.0 / 255.0, green: 246.0 / 255.0, blue: 234.0 / 255.0)
    static let paperBottom = Color(red: 242.0 / 255.0, green: 235.0 / 255.0, blue: 218.0 / 255.0)
    static let paperEdge = Color(red: 214.0 / 255.0, green: 202.0 / 255.0, blue: 176.0 / 255.0)
    static let selfColumnTint = Color(red: 236.0 / 255.0, green: 225.0 / 255.0, blue: 196.0 / 255.0).opacity(0.45)

    /// Classic fountain-pen / graphite ink tones on warm paper
    static let inkPrimary = Color(red: 31.0 / 255.0, green: 26.0 / 255.0, blue: 22.0 / 255.0)
    static let inkHeader = Color(red: 39.0 / 255.0, green: 32.0 / 255.0, blue: 26.0 / 255.0)
    static let inkMuted = Color(red: 112.0 / 255.0, green: 103.0 / 255.0, blue: 92.0 / 255.0)
    static let inkSlash = Color(red: 94.0 / 255.0, green: 84.0 / 255.0, blue: 74.0 / 255.0).opacity(0.76)

    /// Whisper-light pencil marginalia for secondary point deltas (`+11`, `-8`) — NEVER loud emerald!
    static let deltaPencilText = Color(red: 112.0 / 255.0, green: 126.0 / 255.0, blue: 140.0 / 255.0).opacity(0.78)
    static let deltaPencilRing = Color(red: 144.0 / 255.0, green: 158.0 / 255.0, blue: 172.0 / 255.0).opacity(0.50)
    static let deltaNegativeText = Color(red: 156.0 / 255.0, green: 96.0 / 255.0, blue: 92.0 / 255.0).opacity(0.74)
    static let deltaNegativeRing = Color(red: 176.0 / 255.0, green: 118.0 / 255.0, blue: 114.0 / 255.0).opacity(0.45)

    /// Ruled pad lines (classic pale blue-slate horizontal rules + faint rose margin line)
    static let horizontalRule = Color(red: 186.0 / 255.0, green: 202.0 / 255.0, blue: 216.0 / 255.0).opacity(0.68)
    static let verticalRule = Color(red: 196.0 / 255.0, green: 186.0 / 255.0, blue: 164.0 / 255.0).opacity(0.72)
    static let marginRule = Color(red: 212.0 / 255.0, green: 150.0 / 255.0, blue: 144.0 / 255.0).opacity(0.52)
    static let headerRule = Color(red: 62.0 / 255.0, green: 54.0 / 255.0, blue: 46.0 / 255.0).opacity(0.76)

    /// Winner circle ink & suit crimson on paper
    static let winnerCircleInk = Color(red: 164.0 / 255.0, green: 42.0 / 255.0, blue: 44.0 / 255.0)
    static let suitCrimson = Color(red: 178.0 / 255.0, green: 36.0 / 255.0, blue: 40.0 / 255.0)
    static let headerBinding = Color(red: 26.0 / 255.0, green: 62.0 / 255.0, blue: 45.0 / 255.0)
}

// MARK: - Hand-Drawn Pen Strokes (Diagonal Cross-Off & Winner Loop)

/// Hand-drawn diagonal cross-off stroke (`/`) across a previous round's score.
struct HandDrawnSlashShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let start = CGPoint(x: rect.minX - 4.0, y: rect.maxY - 2.0)
        let end = CGPoint(x: rect.maxX + 4.0, y: rect.minY + 2.0)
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
        let rx = rect.width * 0.50
        let ry = rect.height * 0.48
        var path = Path()
        // Slightly organic loop that starts near 1 o'clock and sweeps ~385° like real pen ink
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

// MARK: - Reusable Paper Score Pad Models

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
    /// Cumulative running score written in this round's cell (`nil` leaves cell blank, e.g. another player's turn in Tiles).
    let cumulative: Int?
    /// Quiet optional point delta (`+11`, `-8`) shown as whisper-light circled pencil marginalia.
    let delta: Int?
    /// Optional quiet handwritten note (e.g., `"QUARTZ"` in Tiles, `"15"` in Cribbage).
    let note: String?
    /// Explicit override for whether this cell is crossed off; defaults to `true` for any row before the latest entry in that column.
    let isCrossedOff: Bool
    /// True if this cell holds the final winning score to be circled in pen.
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
        marginLabel: String,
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

// MARK: - Generic Multi-Round Paper Score Pad (Pitch, Nerts, Rolling Green, Tiles, Cribbage Peg Tally)

/// Authentic warm-cream ruled paper score pad laid directly onto the card table.
/// - Players or Teams written across the TOP as column headers
/// - Each row below is a hand/round/turn
/// - Previous round totals are crossed off with a clean diagonal slash (`/`)
/// - Current round totals stand boldly in dark ink
/// - Optional point deltas (`+11`, `-8`) stay whisper-light inside tiny pencil rings so they never distract
/// - Winning final score is circled with a hand-drawn pen loop at game end
struct PaperScorePadView: View {
    let title: String
    let subtitle: String?
    let columns: [PaperScoreColumn]
    let rows: [PaperScoreRow]
    var targetLabel: String? = nil
    var emptyPrompt: String = "Scores will be tallied here after the first hand."
    var compact: Bool = false
    var showSpareLines: Bool = true
    var marginColumnWidth: CGFloat = 44

    private var isDensePhoneGrid: Bool {
        compact && columns.count >= 5
    }

    private var effectiveMarginWidth: CGFloat {
        isDensePhoneGrid ? min(marginColumnWidth, 30) : marginColumnWidth
    }

    private var spareLineCount: Int {
        guard showSpareLines else { return 0 }
        if rows.isEmpty { return 3 }
        return rows.count < 4 ? (4 - rows.count) : 1
    }

    var body: some View {
        VStack(spacing: 0) {
            // Bound score-pad top strip
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title.uppercased())
                    .font(.system(size: compact ? 10.5 : 11.5, weight: .black, design: .serif))
                    .tracking(1.6)
                    .foregroundStyle(ScorePadPalette.paperTop.opacity(0.95))

                if let subtitle, !subtitle.isEmpty {
                    Text("· \(subtitle)")
                        .font(.system(size: compact ? 10.5 : 11.5, weight: .medium))
                        .foregroundStyle(ScorePadPalette.paperTop.opacity(0.76))
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if let targetLabel {
                    Text(targetLabel)
                        .font(.system(size: compact ? 10 : 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(ScorePadPalette.paperTop.opacity(0.80))
                }
            }
            .padding(.horizontal, compact ? 12 : 16)
            .padding(.vertical, compact ? 7 : 8)
            .background(ScorePadPalette.headerBinding)

            // Column Headers Row (Players or Teams across the TOP!)
            HStack(spacing: 0) {
                // Left margin header
                Text("#")
                    .font(.system(size: compact ? 10 : 11, weight: .semibold, design: .serif))
                    .foregroundStyle(ScorePadPalette.inkMuted.opacity(0.75))
                    .frame(width: effectiveMarginWidth)
                    .padding(.vertical, compact ? 8 : 10)

                Rectangle()
                    .fill(ScorePadPalette.marginRule)
                    .frame(width: 1)

                ForEach(Array(columns.enumerated()), id: \.element.id) { idx, col in
                    if idx > 0 {
                        Rectangle()
                            .fill(ScorePadPalette.verticalRule)
                            .frame(width: 1)
                    }

                    VStack(spacing: 1) {
                        Text(col.title)
                            .font(.system(size: compact ? 13 : 15, weight: .bold, design: .serif))
                            .foregroundStyle(ScorePadPalette.inkHeader)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)

                        if let sub = col.subtitle, !sub.isEmpty {
                            Text(sub)
                                .font(.system(size: compact ? 9 : 10, weight: .medium))
                                .foregroundStyle(ScorePadPalette.inkMuted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 4)
                    .padding(.vertical, compact ? 8 : 10)
                    .background(col.isSelf ? ScorePadPalette.selfColumnTint : Color.clear)
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            // Classic double score-pad divider rule below headers
            VStack(spacing: 2) {
                Rectangle().fill(ScorePadPalette.headerRule).frame(height: 1.5)
                Rectangle().fill(ScorePadPalette.headerRule.opacity(0.55)).frame(height: 0.75)
            }

            // Round Rows (each hand/round stacked cleanly down the pad)
            if rows.isEmpty {
                VStack(spacing: 0) {
                    // Initial baseline row showing 0 across every column
                    HStack(spacing: 0) {
                        Text("—")
                            .font(.system(size: compact ? 11 : 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(ScorePadPalette.inkMuted.opacity(0.55))
                            .frame(width: effectiveMarginWidth)

                        Rectangle().fill(ScorePadPalette.marginRule).frame(width: 1)

                        ForEach(Array(columns.enumerated()), id: \.element.id) { idx, col in
                            if idx > 0 {
                                Rectangle().fill(ScorePadPalette.verticalRule).frame(width: 1)
                            }
                            Text("0")
                                .font(.system(size: compact ? 18 : 20, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(ScorePadPalette.inkPrimary.opacity(0.55))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, compact ? 10 : 12)
                                .background(col.isSelf ? ScorePadPalette.selfColumnTint : Color.clear)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)

                    Rectangle().fill(ScorePadPalette.horizontalRule).frame(height: 0.85)

                    Text(emptyPrompt)
                        .font(.system(size: compact ? 11.5 : 12.5, weight: .medium, design: .serif))
                        .italic()
                        .foregroundStyle(ScorePadPalette.inkMuted)
                        .padding(.vertical, 14)
                        .padding(.horizontal, 12)
                }
            } else {
                ForEach(rows) { row in
                    scoreRowView(row)
                    Rectangle()
                        .fill(ScorePadPalette.horizontalRule)
                        .frame(height: 0.85)
                }
            }

            // Spare blank ruled lines underneath so it feels like a live paper pad on the table
            ForEach(0..<spareLineCount, id: \.self) { idx in
                HStack(spacing: 0) {
                    Color.clear.frame(width: effectiveMarginWidth)
                    Rectangle().fill(ScorePadPalette.marginRule).frame(width: 1)
                    ForEach(Array(columns.enumerated()), id: \.element.id) { cIdx, col in
                        if cIdx > 0 {
                            Rectangle().fill(ScorePadPalette.verticalRule).frame(width: 1)
                        }
                        Color.clear
                            .frame(maxWidth: .infinity)
                            .background(col.isSelf ? ScorePadPalette.selfColumnTint : Color.clear)
                    }
                }
                .frame(height: compact ? 22 : 26)

                if idx < spareLineCount - 1 {
                    Rectangle().fill(ScorePadPalette.horizontalRule.opacity(0.70)).frame(height: 0.85)
                }
            }
        }
        .background(
            LinearGradient(
                colors: [ScorePadPalette.paperTop, ScorePadPalette.paperBottom],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(ScorePadPalette.paperEdge, lineWidth: 1.2)
        )
        .shadow(color: Color.black.opacity(0.42), radius: 14, y: 6)
    }

    private func scoreRowView(_ row: PaperScoreRow) -> some View {
        HStack(spacing: 0) {
            // Narrow left margin column (round #, optional tiny trump/bid mark)
            VStack(spacing: 1) {
                Text(row.marginLabel)
                    .font(.system(size: compact ? 10.5 : 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(ScorePadPalette.inkMuted)
                if let note = row.marginNote, !note.isEmpty {
                    Text(note)
                        .font(.system(size: compact ? 9 : 10, weight: .bold))
                        .foregroundStyle(row.marginNoteIsRed ? ScorePadPalette.suitCrimson.opacity(0.82) : ScorePadPalette.inkMuted.opacity(0.85))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .frame(width: effectiveMarginWidth)
            .padding(.vertical, compact ? 7 : 9)

            Rectangle()
                .fill(ScorePadPalette.marginRule)
                .frame(width: 1)

            ForEach(Array(columns.enumerated()), id: \.element.id) { idx, col in
                if idx > 0 {
                    Rectangle()
                        .fill(ScorePadPalette.verticalRule)
                        .frame(width: 1)
                }

                scoreCellView(cell: row.cells[col.id], isSelfColumn: col.isSelf)
                    .frame(maxWidth: .infinity)
                    .background(col.isSelf ? ScorePadPalette.selfColumnTint : Color.clear)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func scoreCellView(cell: PaperScoreCellValue?, isSelfColumn: Bool) -> some View {
        if let cell, let cumulative = cell.cumulative {
            VStack(spacing: 1.5) {
                if let note = cell.note, !note.isEmpty {
                    Text(note)
                        .font(.system(size: compact ? 9 : 10, weight: .semibold))
                        .tracking(0.3)
                        .foregroundStyle(ScorePadPalette.inkMuted.opacity(0.85))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }

                let activeSize: CGFloat = isDensePhoneGrid ? 17.5 : (compact ? 19.5 : 23)
                let crossedSize: CGFloat = isDensePhoneGrid ? 14 : (compact ? 16 : 18)
                let deltaSize: CGFloat = isDensePhoneGrid ? 8 : (compact ? 8.5 : 9.5)

                HStack(alignment: .center, spacing: isDensePhoneGrid ? 2 : (compact ? 3 : 4)) {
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
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(cell.isCrossedOff ? ScorePadPalette.inkMuted : ScorePadPalette.inkPrimary)
                        .padding(.horizontal, cell.isWinnerScore ? 8 : 2)
                        .padding(.vertical, cell.isWinnerScore ? 3 : 0)
                        .overlay {
                            if cell.isCrossedOff {
                                HandDrawnSlashShape()
                                    .stroke(
                                        ScorePadPalette.inkSlash,
                                        style: StrokeStyle(lineWidth: isDensePhoneGrid ? 1.35 : (compact ? 1.5 : 1.75), lineCap: .round)
                                    )
                            } else if cell.isWinnerScore {
                                HandDrawnWinnerLoopShape()
                                    .stroke(
                                        ScorePadPalette.winnerCircleInk,
                                        style: StrokeStyle(lineWidth: compact ? 2.0 : 2.3, lineCap: .round, lineJoin: .round)
                                    )
                            }
                        }

                    // Strictly secondary whisper-light circled pencil delta (`+11`, `-8`)
                    if let delta = cell.delta, delta != 0 {
                        let isPos = delta > 0
                        let label = isPos ? "+\(delta)" : "\(delta)"
                        Text(label)
                            .font(.system(size: deltaSize, weight: .medium, design: .rounded).monospacedDigit())
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(isPos ? ScorePadPalette.deltaPencilText : ScorePadPalette.deltaNegativeText)
                            .padding(.horizontal, isDensePhoneGrid ? 2.5 : (compact ? 3.5 : 4.5))
                            .padding(.vertical, 1.5)
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(
                                        isPos ? ScorePadPalette.deltaPencilRing : ScorePadPalette.deltaNegativeRing,
                                        lineWidth: 0.75
                                    )
                            )
                            .offset(y: -4)
                    }
                }
                .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 3)
            .padding(.vertical, cell.isWinnerScore ? (compact ? 8 : 10) : (compact ? 7 : 9))
        } else {
            Color.clear
                .frame(minHeight: compact ? 32 : 38)
        }
    }
}

// MARK: - Tabletop Paper Sheet Container (Laid Directly Over Green Baize, Zero Settings-App Chrome)

struct TabletopPaperSheet<Content: View>: View {
    let closeTitle: String
    let onDismiss: () -> Void
    @ViewBuilder let content: () -> Content

    init(closeTitle: String = "Back to Table", onDismiss: @escaping () -> Void, @ViewBuilder content: @escaping () -> Content) {
        self.closeTitle = closeTitle
        self.onDismiss = onDismiss
        self.content = content
    }

    var body: some View {
        ZStack {
            FeltBackgroundView()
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
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 8)

                ScrollView(showsIndicators: false) {
                    content()
                        .frame(maxWidth: 680)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 26)
                }
            }
        }
    }
}

// MARK: - Pitch Paper Score Pad Builder (Individuals for 5-Handed; Teams for 4/6-Handed!)

enum PitchScorePadBuilder {
    static func columns(for state: PitchSeatState, seatID: String) -> (columns: [PaperScoreColumn], teamMembers: [String: [String]]) {
        let isFixedTeams = !state.rules.callPartner && (state.seats.count == 4 || state.seats.count == 6)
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
                    subtitle: weSeats.map { TableSeatFormatting.displayName($0, selfSeatID: seatID) }.joined(separator: " · "),
                    isSelf: true,
                    isWinner: weWinner
                ),
                PaperScoreColumn(
                    id: "they",
                    title: "They",
                    subtitle: theySeats.map { TableSeatFormatting.displayName($0, selfSeatID: seatID) }.joined(separator: " · "),
                    isSelf: false,
                    isWinner: theyWinner
                ),
            ]
            return (cols, ["we": weSeats, "they": theySeats])
        }

        let cols = state.seats.map { s in
            PaperScoreColumn(
                id: s,
                title: TableSeatFormatting.displayName(s, selfSeatID: seatID),
                subtitle: nil,
                isSelf: s == seatID,
                isWinner: state.winner == s
            )
        }
        let map = Dictionary(uniqueKeysWithValues: state.seats.map { ($0, [$0]) })
        return (cols, map)
    }

    static func rows(for state: PitchSeatState, seatID: String) -> (columns: [PaperScoreColumn], rows: [PaperScoreRow]) {
        let built = columns(for: state, seatID: seatID)
        let history = state.ledgerHistory.isEmpty ? (state.lastLedger.map { [$0] } ?? []) : state.ledgerHistory
        let lastIdx = history.count - 1

        let padRows: [PaperScoreRow] = history.enumerated().map { idx, ledger in
            let isLatest = idx == lastIdx
            let bidTag = "\(ledger.trump.symbol)\(ledger.bidMoon ? "M" : "\(ledger.bidAmount)")\(ledger.bidMade ? "" : "✕")"
            var cells: [String: PaperScoreCellValue] = [:]
            for col in built.columns {
                guard let repSeat = built.teamMembers[col.id]?.first else { continue }
                let total = ledger.cumulativeScores[repSeat] ?? 0
                let delta = ledger.scoreDeltas[repSeat] ?? 0
                cells[col.id] = PaperScoreCellValue(
                    cumulative: total,
                    delta: delta,
                    isCrossedOff: !isLatest,
                    isWinnerScore: isLatest && col.isWinner
                )
            }
            return PaperScoreRow(
                id: "pitch_hand_\(ledger.handNumber)_\(idx)",
                marginLabel: "\(ledger.handNumber)",
                marginNote: bidTag,
                marginNoteIsRed: ledger.trump.isRed,
                cells: cells
            )
        }
        return (built.columns, padRows)
    }
}

// MARK: - Pitch Compact Tabletop Point-Cards Slip (Quiet Visual Companion to the Paper Pad)

struct PitchHandTallySlipView: View {
    let ledger: PitchHandLedgerWire
    let seatID: String
    var compact: Bool = false

    private var biddingAwards: [PitchPointAwardWire] {
        ledger.awards.filter { $0.team == "bidding" || ($0.team == nil && ($0.wonBy == ledger.highBidder || $0.wonBy == ledger.partner)) }
    }

    private var defendingAwards: [PitchPointAwardWire] {
        ledger.awards.filter { !($0.team == "bidding" || ($0.team == nil && ($0.wonBy == ledger.highBidder || $0.wonBy == ledger.partner))) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(ledger.bidMade ? "Bid Made" : "Set")
                    .font(.system(size: compact ? 16 : 18, weight: .bold, design: .serif))
                    .foregroundStyle(ledger.bidMade ? ScorePadPalette.inkPrimary : ScorePadPalette.suitCrimson)

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    Text(ledger.trump.symbol)
                        .foregroundStyle(ledger.trump.isRed ? ScorePadPalette.suitCrimson : ScorePadPalette.inkPrimary)
                    Text("\(ledger.bidMoon ? "Moon" : "Bid \(ledger.bidAmount)") · \(TableSeatFormatting.displayName(ledger.highBidder, selfSeatID: seatID))")
                        .foregroundStyle(ScorePadPalette.inkMuted)
                }
                .font(.system(size: compact ? 11.5 : 12.5, weight: .semibold))
            }

            Rectangle().fill(ScorePadPalette.horizontalRule).frame(height: 0.85)

            HStack(alignment: .top, spacing: 12) {
                sideColumn(
                    title: "Bidding Side",
                    points: ledger.biddingTeamPoints,
                    awards: biddingAwards
                )
                Rectangle()
                    .fill(ScorePadPalette.verticalRule)
                    .frame(width: 1)
                sideColumn(
                    title: "Defending",
                    points: ledger.defendingTeamPoints,
                    awards: defendingAwards
                )
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, compact ? 12 : 15)
        .padding(.vertical, compact ? 10 : 12)
        .background(
            LinearGradient(
                colors: [ScorePadPalette.paperTop, ScorePadPalette.paperBottom],
                startPoint: .top,
                endPoint: .bottom
            ),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(ScorePadPalette.paperEdge, lineWidth: 1.1)
        )
        .shadow(color: Color.black.opacity(0.32), radius: 10, y: 4)
    }

    private func sideColumn(title: String, points: Int, awards: [PitchPointAwardWire]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: compact ? 10.5 : 11.5, weight: .bold))
                    .foregroundStyle(ScorePadPalette.inkMuted)
                Spacer(minLength: 2)
                Text("\(points)")
                    .font(.system(size: compact ? 13 : 14.5, weight: .black, design: .rounded).monospacedDigit())
                    .foregroundStyle(ScorePadPalette.inkPrimary)
            }

            if awards.isEmpty {
                Text("None")
                    .font(.system(size: compact ? 10.5 : 11, weight: .medium, design: .serif))
                    .italic()
                    .foregroundStyle(ScorePadPalette.inkMuted.opacity(0.75))
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: compact ? 46 : 50), spacing: 5)], alignment: .leading, spacing: 5) {
                    ForEach(Array(awards.enumerated()), id: \.offset) { _, award in
                        pointCardChip(award)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pointCardChip(_ award: PitchPointAwardWire) -> some View {
        let isRed = award.card?.suit?.isRed ?? false
        let cardText = award.card?.shortLabel ?? award.label
        return HStack(spacing: 3) {
            Text(cardText)
                .font(.system(size: compact ? 11 : 12, weight: .bold))
                .foregroundStyle(isRed ? ScorePadPalette.suitCrimson : ScorePadPalette.inkPrimary)
            if award.points > 1 {
                Text("(\(award.points))")
                    .font(.system(size: compact ? 9.5 : 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(ScorePadPalette.inkMuted)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(ScorePadPalette.paperEdge, lineWidth: 0.9)
        )
    }
}

// MARK: - Iconic Paper Bridge T-Pad (WE | THEY, Above the Line / Below the Line!)

struct BridgePaperTPadView: View {
    let state: BridgeSeatState
    let scores: [String: Int]
    let seatID: String
    let isFinished: Bool
    var compact: Bool = false

    private var viewerIsNS: Bool {
        let nsSeats = state.partnerships["NS"] ?? [state.compassSeats["N"] ?? "North", state.compassSeats["S"] ?? "South"]
        return nsSeats.contains(seatID)
    }

    private var weSide: String { viewerIsNS ? "NS" : "EW" }
    private var theySide: String { viewerIsNS ? "EW" : "NS" }

    private var weNames: String {
        let members = state.partnerships[weSide] ?? []
        return members.map { TableSeatFormatting.displayName($0, selfSeatID: seatID) }.joined(separator: " · ")
    }

    private var theyNames: String {
        let members = state.partnerships[theySide] ?? []
        return members.map { TableSeatFormatting.displayName($0, selfSeatID: seatID) }.joined(separator: " · ")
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
        let dealNumber: Int
        let points: Int
        let note: String
    }

    private struct BelowEntry: Identifiable {
        let id: String
        let dealNumber: Int
        let side: String
        let points: Int
        let contractLabel: String
        let closesGame: Bool
    }

    private func aboveEntries(for side: String) -> [AboveEntry] {
        var out: [AboveEntry] = []
        for d in deals where !d.passedOut {
            guard d.awardedTo == side else { continue }
            let abovePts = d.overtrickScore + d.undertrickPenalty + d.gameBonus + d.partScoreBonus + d.slamBonus + d.insultBonus + d.rubberBonus
            if abovePts > 0 {
                var tags: [String] = []
                if d.undertrickPenalty > 0 { tags.append("Set \(d.undertricks)") }
                if d.overtrickScore > 0 { tags.append("+\(d.overtricks) OT") }
                if d.slamBonus > 0 { tags.append("Slam") }
                if d.rubberBonus > 0 { tags.append("Rubber") }
                else if d.gameBonus > 0 { tags.append("Game") }
                else if d.partScoreBonus > 0 { tags.append("Part") }
                if d.insultBonus > 0 { tags.append("Insult") }
                out.append(AboveEntry(
                    id: "above_\(side)_\(d.dealNumber)",
                    dealNumber: d.dealNumber,
                    points: abovePts,
                    note: tags.joined(separator: " · ")
                ))
            }
        }
        return out
    }

    private var belowEntries: [BelowEntry] {
        var out: [BelowEntry] = []
        var wePart = 0
        var theyPart = 0
        for d in deals where !d.passedOut && d.made && d.contractTrickScore > 0 {
            guard let side = d.awardedTo else { continue }
            var closesGame = false
            if side == weSide {
                wePart += d.contractTrickScore
                if wePart >= 100 || state.rules.scoringMode == "chicago" && d.contractTrickScore >= 100 {
                    closesGame = true
                    wePart = 0
                    theyPart = 0
                }
            } else {
                theyPart += d.contractTrickScore
                if theyPart >= 100 || state.rules.scoringMode == "chicago" && d.contractTrickScore >= 100 {
                    closesGame = true
                    wePart = 0
                    theyPart = 0
                }
            }
            out.append(BelowEntry(
                id: "below_\(d.dealNumber)",
                dealNumber: d.dealNumber,
                side: side,
                points: d.contractTrickScore,
                contractLabel: d.contract?.label ?? "",
                closesGame: closesGame
            ))
        }
        return out
    }

    var body: some View {
        let weAbove = aboveEntries(for: weSide)
        let theyAbove = aboveEntries(for: theySide)
        let below = belowEntries
        let modeTitle = state.rules.scoringMode == "rubber" ? "Rubber Bridge" : "Chicago Bridge"

        return VStack(spacing: 0) {
            // Bound header strip
            HStack {
                Text("BRIDGE SCORE PAD")
                    .font(.system(size: compact ? 10.5 : 11.5, weight: .black, design: .serif))
                    .tracking(1.5)
                    .foregroundStyle(ScorePadPalette.paperTop.opacity(0.95))
                Spacer()
                Text(modeTitle)
                    .font(.system(size: compact ? 10.5 : 11.5, weight: .semibold))
                    .foregroundStyle(ScorePadPalette.paperTop.opacity(0.82))
            }
            .padding(.horizontal, compact ? 12 : 16)
            .padding(.vertical, compact ? 7 : 8)
            .background(ScorePadPalette.headerBinding)

            // WE | THEY Header
            HStack(spacing: 0) {
                VStack(spacing: 2) {
                    Text("WE")
                        .font(.system(size: compact ? 16 : 18, weight: .black, design: .serif))
                        .tracking(1.2)
                        .foregroundStyle(ScorePadPalette.inkHeader)
                    Text(weNames)
                        .font(.system(size: compact ? 10 : 11, weight: .medium))
                        .foregroundStyle(ScorePadPalette.inkMuted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, compact ? 8 : 10)
                .background(ScorePadPalette.selfColumnTint)

                Rectangle()
                    .fill(ScorePadPalette.headerRule)
                    .frame(width: 2)

                VStack(spacing: 2) {
                    Text("THEY")
                        .font(.system(size: compact ? 16 : 18, weight: .black, design: .serif))
                        .tracking(1.2)
                        .foregroundStyle(ScorePadPalette.inkHeader)
                    Text(theyNames)
                        .font(.system(size: compact ? 10 : 11, weight: .medium))
                        .foregroundStyle(ScorePadPalette.inkMuted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, compact ? 8 : 10)
            }
            .fixedSize(horizontal: false, vertical: true)

            Rectangle().fill(ScorePadPalette.horizontalRule).frame(height: 1)

            // ABOVE THE LINE (Honors, Overtricks, Bonuses, Undertrick Penalties — stacked bottom-up toward the T-bar!)
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    aboveColumn(entries: weAbove, isWe: true)
                    Rectangle().fill(ScorePadPalette.headerRule).frame(width: 2)
                    aboveColumn(entries: theyAbove, isWe: false)
                }
                .frame(minHeight: compact ? 78 : 96)

                Text("ABOVE THE LINE")
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(ScorePadPalette.inkMuted.opacity(0.60))
                    .padding(.leading, 8)
                    .padding(.top, 4)
            }

            // THE ICONIC BRIDGE HORIZONTAL T-LINE
            Rectangle()
                .fill(ScorePadPalette.headerRule)
                .frame(height: 2.2)

            // BELOW THE LINE (Contract Trick Points — stacked downward with horizontal Game Line at 100+!)
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    if below.isEmpty {
                        HStack(spacing: 0) {
                            Color.clear.frame(maxWidth: .infinity).background(ScorePadPalette.selfColumnTint)
                            Rectangle().fill(ScorePadPalette.headerRule).frame(width: 2)
                            Color.clear.frame(maxWidth: .infinity)
                        }
                        .frame(height: compact ? 54 : 66)
                    } else {
                        ForEach(Array(below.enumerated()), id: \.element.id) { idx, entry in
                            HStack(spacing: 0) {
                                belowCell(entry: entry.side == weSide ? entry : nil, extraTop: idx == 0 ? 14 : 0)
                                    .frame(maxWidth: .infinity)
                                    .background(ScorePadPalette.selfColumnTint)
                                Rectangle().fill(ScorePadPalette.headerRule).frame(width: 2)
                                belowCell(entry: entry.side == theySide ? entry : nil, extraTop: idx == 0 ? 14 : 0)
                                    .frame(maxWidth: .infinity)
                            }
                            .fixedSize(horizontal: false, vertical: true)

                            if entry.closesGame {
                                Rectangle()
                                    .fill(ScorePadPalette.headerRule.opacity(0.85))
                                    .frame(height: 1.8)
                            } else {
                                Rectangle()
                                    .fill(ScorePadPalette.horizontalRule)
                                    .frame(height: 0.85)
                            }
                        }
                        // Spare line below
                        HStack(spacing: 0) {
                            Color.clear.frame(maxWidth: .infinity).background(ScorePadPalette.selfColumnTint)
                            Rectangle().fill(ScorePadPalette.headerRule).frame(width: 2)
                            Color.clear.frame(maxWidth: .infinity)
                        }
                        .frame(height: 22)
                    }
                }

                Text("BELOW THE LINE")
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(ScorePadPalette.inkMuted.opacity(0.60))
                    .padding(.leading, 8)
                    .padding(.top, 4)
            }

            // Double rule before running totals
            VStack(spacing: 2) {
                Rectangle().fill(ScorePadPalette.headerRule).frame(height: 1.5)
                Rectangle().fill(ScorePadPalette.headerRule.opacity(0.55)).frame(height: 0.75)
            }

            // Running Total Row (winner circled when match finishes!)
            HStack(spacing: 0) {
                totalCell(
                    value: weTotal,
                    isWinner: isFinished && weTotal >= theyTotal && weTotal > 0,
                    isWe: true
                )
                Rectangle().fill(ScorePadPalette.headerRule).frame(width: 2)
                totalCell(
                    value: theyTotal,
                    isWinner: isFinished && theyTotal >= weTotal && theyTotal > 0,
                    isWe: false
                )
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .background(
            LinearGradient(
                colors: [ScorePadPalette.paperTop, ScorePadPalette.paperBottom],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(ScorePadPalette.paperEdge, lineWidth: 1.2)
        )
        .shadow(color: Color.black.opacity(0.42), radius: 14, y: 6)
    }

    private func aboveColumn(entries: [AboveEntry], isWe: Bool) -> some View {
        VStack(spacing: 4) {
            Spacer(minLength: 14)
            ForEach(entries.reversed()) { entry in
                HStack(spacing: 5) {
                    Text("\(entry.points)")
                        .font(.system(size: compact ? 15 : 17, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(ScorePadPalette.inkPrimary)
                    if !entry.note.isEmpty {
                        Text(entry.note)
                            .font(.system(size: compact ? 9 : 10, weight: .medium))
                            .foregroundStyle(ScorePadPalette.deltaPencilText)
                    }
                }
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity)
        .background(isWe ? ScorePadPalette.selfColumnTint : Color.clear)
    }

    @ViewBuilder
    private func belowCell(entry: BelowEntry?, extraTop: CGFloat = 0) -> some View {
        if let entry {
            HStack(spacing: 5) {
                Text("\(entry.points)")
                    .font(.system(size: compact ? 17 : 19, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(ScorePadPalette.inkPrimary)
                if !entry.contractLabel.isEmpty {
                    Text(entry.contractLabel)
                        .font(.system(size: compact ? 10 : 11, weight: .semibold))
                        .foregroundStyle(ScorePadPalette.deltaPencilText)
                }
            }
            .padding(.top, (compact ? 8 : 10) + extraTop)
            .padding(.bottom, compact ? 8 : 10)
        } else {
            Color.clear.frame(height: (compact ? 32 : 38) + extraTop)
        }
    }

    private func totalCell(value: Int, isWinner: Bool, isWe: Bool) -> some View {
        Text("\(value)")
            .font(.system(size: compact ? 22 : 26, weight: .black, design: .rounded).monospacedDigit())
            .foregroundStyle(ScorePadPalette.inkPrimary)
            .padding(.horizontal, isWinner ? 12 : 4)
            .padding(.vertical, isWinner ? 4 : 0)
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
            .padding(.vertical, compact ? 10 : 12)
            .background(isWe ? ScorePadPalette.selfColumnTint : Color.clear)
    }
}

// MARK: - 4-Column Compass Bridge Auction Sheet (W | N | E | S)

struct BridgeCompassAuctionPadView: View {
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
            HStack {
                Text("AUCTION RECORD")
                    .font(.system(size: compact ? 10.5 : 11.5, weight: .black, design: .serif))
                    .tracking(1.5)
                    .foregroundStyle(ScorePadPalette.paperTop.opacity(0.95))
                Spacer()
                Text("W · N · E · S")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(ScorePadPalette.paperTop.opacity(0.78))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(ScorePadPalette.headerBinding)

            HStack(spacing: 0) {
                ForEach(Array(order.enumerated()), id: \.offset) { idx, comp in
                    if idx > 0 {
                        Rectangle().fill(ScorePadPalette.verticalRule).frame(width: 1)
                    }
                    let seatName = seatForCompass(comp)
                    VStack(spacing: 1) {
                        Text(comp)
                            .font(.system(size: 14, weight: .black, design: .serif))
                            .foregroundStyle(ScorePadPalette.inkHeader)
                        Text(TableSeatFormatting.displayName(seatName, selfSeatID: seatID))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(ScorePadPalette.inkMuted)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(seatName == seatID ? ScorePadPalette.selfColumnTint : Color.clear)
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            Rectangle().fill(ScorePadPalette.headerRule).frame(height: 1.5)

            if rows.isEmpty {
                Text("No calls yet.")
                    .font(.system(size: 13, design: .serif))
                    .italic()
                    .foregroundStyle(ScorePadPalette.inkMuted)
                    .padding(.vertical, 18)
            } else {
                ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, row in
                    HStack(spacing: 0) {
                        ForEach(0..<4, id: \.self) { cIdx in
                            if cIdx > 0 {
                                Rectangle().fill(ScorePadPalette.verticalRule).frame(width: 1)
                            }
                            let entry = row[cIdx]
                            let seatName = seatForCompass(order[cIdx])
                            callCell(entry)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(seatName == seatID ? ScorePadPalette.selfColumnTint : Color.clear)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    if rIdx < rows.count - 1 {
                        Rectangle().fill(ScorePadPalette.horizontalRule).frame(height: 0.85)
                    }
                }
            }
        }
        .background(
            LinearGradient(
                colors: [ScorePadPalette.paperTop, ScorePadPalette.paperBottom],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(ScorePadPalette.paperEdge, lineWidth: 1.2)
        )
        .shadow(color: Color.black.opacity(0.42), radius: 14, y: 6)
    }

    @ViewBuilder
    private func callCell(_ entry: BridgeAuctionRecordWire?) -> some View {
        if let entry {
            switch entry.call {
            case .pass:
                Text("Pass")
                    .font(.system(size: 13.5, weight: .medium, design: .serif))
                    .foregroundStyle(ScorePadPalette.inkMuted)
            case .double:
                Text("X")
                    .font(.system(size: 15, weight: .black))
                    .foregroundStyle(ScorePadPalette.suitCrimson)
            case .redouble:
                Text("XX")
                    .font(.system(size: 15, weight: .black))
                    .foregroundStyle(ScorePadPalette.suitCrimson)
            case let .bid(level, strain):
                let isRed = strain == .hearts || strain == .diamonds
                HStack(spacing: 1) {
                    Text("\(level)")
                        .foregroundStyle(ScorePadPalette.inkPrimary)
                    Text(strain.symbol)
                        .foregroundStyle(isRed ? ScorePadPalette.suitCrimson : ScorePadPalette.inkPrimary)
                }
                .font(.system(size: 15.5, weight: .bold))
            }
        } else {
            Text("—")
                .font(.system(size: 13))
                .foregroundStyle(ScorePadPalette.inkMuted.opacity(0.42))
        }
    }
}

// MARK: - Nerts, Rolling Green, Tiles & Cribbage Paper Score Pad Builders

enum MultiRoundPadBuilders {
    static func nertsPad(state: NertsSeatState, seatID: String) -> (columns: [PaperScoreColumn], rows: [PaperScoreRow]) {
        let winnerSet = Set(state.winners)
        let cols = state.players.map { p in
            PaperScoreColumn(
                id: p.seatID,
                title: TableSeatFormatting.displayName(p.seatID, selfSeatID: seatID),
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
                cells[s.seatID] = PaperScoreCellValue(
                    cumulative: s.cumulativeScore,
                    delta: s.roundDelta,
                    note: s.seatID == round.callerSeat ? "★ Nerts" : nil,
                    isCrossedOff: !isLatest,
                    isWinnerScore: isLatest && winnerSet.contains(s.seatID)
                )
            }
            return PaperScoreRow(
                id: "nerts_r\(round.round)_\(idx)",
                marginLabel: "\(round.round)",
                cells: cells
            )
        }
        return (cols, rows)
    }

    static func rollingGreenPad(state: RollingGreenSeatState, seatID: String, isFinished: Bool) -> (columns: [PaperScoreColumn], rows: [PaperScoreRow]) {
        let maxScore = state.players.map(\.score).max() ?? 0
        let winnerSet: Set<String> = isFinished
            ? Set(state.players.filter { $0.score == maxScore }.map(\.seatID))
            : []
        let cols = state.players.map { p in
            PaperScoreColumn(
                id: p.seatID,
                title: TableSeatFormatting.displayName(p.seatID, selfSeatID: seatID),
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
                let delta = round.roundScores[p.seatID] ?? 0
                cells[p.seatID] = PaperScoreCellValue(
                    cumulative: cum,
                    delta: delta,
                    note: round.wentOutSeat == p.seatID ? "Out" : nil,
                    isCrossedOff: !isLatest,
                    isWinnerScore: isLatest && winnerSet.contains(p.seatID)
                )
            }
            return PaperScoreRow(
                id: "rg_r\(round.round)_\(idx)",
                marginLabel: "\(round.round)",
                cells: cells
            )
        }
        return (cols, rows)
    }

    static func tilesWordPad(state: TilesSeatState, scores: [String: Int], seatID: String, isFinished: Bool) -> (columns: [PaperScoreColumn], rows: [PaperScoreRow]) {
        let maxScore = state.seats.map { scores[$0] ?? 0 }.max() ?? 0
        let winnerSet: Set<String> = isFinished
            ? Set(state.seats.filter { (scores[$0] ?? 0) == maxScore })
            : []
        let cols = state.seats.map { s in
            PaperScoreColumn(
                id: s,
                title: TableSeatFormatting.displayName(s, selfSeatID: seatID),
                isSelf: s == seatID,
                isWinner: winnerSet.contains(s)
            )
        }

        // Group each player's plays vertically in their own column (just like a real Scrabble paper pad:
        // Turn 1 of Player A sits beside Turn 1 of Player B — no sparse staircase!).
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
            var allEndgame = true
            for seat in state.seats {
                guard let entries = perSeatEntries[seat], turnIdx < entries.count else { continue }
                let entry = entries[turnIdx]
                if !entry.isEndgame { allEndgame = false }
                let isSeatLatest = turnIdx == entries.count - 1
                let wordLabel = entry.words.first ?? ""
                cells[seat] = PaperScoreCellValue(
                    cumulative: entry.cumulativeScore,
                    delta: entry.points,
                    note: wordLabel,
                    isCrossedOff: !isSeatLatest,
                    isWinnerScore: isFinished && isSeatLatest && winnerSet.contains(seat)
                )
            }
            return PaperScoreRow(
                id: "tiles_turn_\(turnIdx)",
                marginLabel: (allEndgame && !cells.isEmpty) ? "End" : "\(turnIdx + 1)",
                cells: cells
            )
        }
        return (cols, rows)
    }

    static func cribbagePegPad(state: CribbageSeatState, seatID: String) -> (columns: [PaperScoreColumn], rows: [PaperScoreRow]) {
        let cols = state.tracks.map { track in
            let names = track.members.map { TableSeatFormatting.displayName($0, selfSeatID: seatID) }
            return PaperScoreColumn(
                id: track.teamID,
                title: names.joined(separator: " / "),
                isSelf: track.members.contains(seatID),
                isWinner: state.winnerTeam == track.teamID
            )
        }

        var lastIdxForTeam: [String: Int] = [:]
        for (idx, ev) in state.recentPegEvents.enumerated() {
            lastIdxForTeam[ev.teamID] = idx
        }

        let rows: [PaperScoreRow] = state.recentPegEvents.enumerated().map { idx, ev in
            let isLatest = lastIdxForTeam[ev.teamID] == idx
            var cleanReason = ev.reason
                .replacingOccurrences(of: " +\(ev.points)", with: "")
                .replacingOccurrences(of: " (+\(ev.points))", with: "")
                .replacingOccurrences(of: " (claimed +\(ev.points))", with: "")
            // Column header already names the player/team, so strip redundant `"You's "` / `"Grandpa's "` prefix!
            if let range = cleanReason.range(of: "'s ") {
                let tail = String(cleanReason[range.upperBound...])
                cleanReason = tail.prefix(1).uppercased() + tail.dropFirst()
            }
            var cells: [String: PaperScoreCellValue] = [:]
            cells[ev.teamID] = PaperScoreCellValue(
                cumulative: ev.toScore,
                delta: ev.points,
                note: cleanReason,
                isCrossedOff: !isLatest,
                isWinnerScore: state.winnerTeam == ev.teamID && isLatest
            )
            return PaperScoreRow(
                id: "crib_peg_\(idx)_\(ev.toScore)",
                marginLabel: "\(idx + 1)",
                cells: cells
            )
        }
        return (cols, rows)
    }
}
