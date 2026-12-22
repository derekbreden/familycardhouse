import SwiftUI
import FCHMobileCore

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

    private var weNameList: [String] {
        (state.partnerships[weSide] ?? []).map { tableSeats.displayName($0, selfSeatID: seatID) }
    }

    private var theyNameList: [String] {
        (state.partnerships[theySide] ?? []).map { tableSeats.displayName($0, selfSeatID: seatID) }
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
            HStack(spacing: 0) {
                VStack(spacing: 3) {
                    Text("WE")
                        .font(.system(size: compact ? 18 : 21, weight: .black, design: .serif))
                        .tracking(1.0)
                        .foregroundStyle(ScorePadPalette.inkHeader)
                    partnerNameStack(weNameList)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, compact ? 16 : 20)
                .padding(.bottom, compact ? 8 : 10)

                Rectangle()
                    .fill(ScorePadPalette.headerRule)
                    .frame(width: 2)

                VStack(spacing: 3) {
                    Text("THEY")
                        .font(.system(size: compact ? 18 : 21, weight: .black, design: .serif))
                        .tracking(1.0)
                        .foregroundStyle(ScorePadPalette.inkHeader)
                    partnerNameStack(theyNameList)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, compact ? 16 : 20)
                .padding(.bottom, compact ? 8 : 10)
            }
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 0) {
                aboveColumn(entries: weAbove)
                Rectangle().fill(ScorePadPalette.headerRule).frame(width: 2)
                aboveColumn(entries: theyAbove)
            }
            .frame(minHeight: compact ? 74 : 92)

            Rectangle()
                .fill(ScorePadPalette.headerRule)
                .frame(height: 2.2)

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

    private func partnerNameStack(_ names: [String]) -> some View {
        VStack(spacing: 1) {
            ForEach(Array(names.enumerated()), id: \.offset) { _, partner in
                let size = CGFloat(PlayerName.displayFontSize(for: partner, preferred: compact ? 12 : 13))
                let minScale = CGFloat(PlayerName.minimumScaleFactor(for: partner, nominalSize: Double(size)))
                Text(partner)
                    .font(.system(size: size, weight: .medium))
                    .foregroundStyle(ScorePadPalette.inkMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(minScale)
                    .frame(minHeight: 20)
            }
        }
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
            HStack(spacing: compact ? 4 : 14) {
                ForEach(order, id: \.self) { comp in
                    let seatName = seatForCompass(comp)
                    let displayName = tableSeats.displayName(seatName, selfSeatID: seatID)
                    let nameSize = CGFloat(PlayerName.displayFontSize(for: displayName, preferred: 16))
                    let minScale = CGFloat(PlayerName.minimumScaleFactor(for: displayName, nominalSize: Double(nameSize)))
                    VStack(spacing: 3) {
                        Text(comp)
                            .font(.system(size: compact ? 15 : 17, weight: .black, design: .serif))
                            .foregroundStyle(ScorePadPalette.inkHeader)
                            .padding(.bottom, 2.5)
                            .overlay(alignment: .bottom) {
                                HandDrawnUnderlineShape()
                                    .stroke(ScorePadPalette.inkHeader.opacity(0.72), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                                    .frame(height: 3)
                            }
                        Text(displayName)
                            .font(.system(size: nameSize, weight: .semibold))
                            .tracking(compact ? -0.3 : 0)
                            .foregroundStyle(ScorePadPalette.inkMuted)
                            .lineLimit(1)
                            .minimumScaleFactor(minScale)
                            .frame(minHeight: 20)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, compact ? 18 : 22)
            .padding(.bottom, compact ? 12 : 16)

            if !rows.isEmpty {
                VStack(spacing: compact ? 6 : 8) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        HStack(spacing: compact ? 4 : 14) {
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
        .padding(.horizontal, compact ? 8 : 24)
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
                if let suit = strain.trumpSuit?.playingSuit {
                    InlineCardToken(
                        rank: "\(level)",
                        suit: suit,
                        fontSize: 16.5,
                        weight: .bold,
                        suitSpacing: 1.75,
                        rankColor: ScorePadPalette.inkPrimary,
                        suitColor: suit.isRedStandard ? ScorePadPalette.suitCrimson : ScorePadPalette.inkPrimary
                    )
                } else {
                    Text("\(level)NT")
                        .font(.system(size: 16.5, weight: .bold))
                        .foregroundStyle(ScorePadPalette.inkPrimary)
                }
            }
        } else {
            Color.clear.frame(height: 20)
        }
    }
}
