import SwiftUI
import FCHMobileCore

struct TilesSeatScore: Identifiable {
    let id: String
    let name: String
    let local: Bool
    let active: Bool
    let finished: Bool
    let reviewing: Bool
    let total: Int
    let previous: Int?
    let rackCount: Int?

    var bright: Bool { active || finished }

    static func seats(
        snapshot: SeatViewSnapshot, state: TilesSeatState, localSeat: String, names: TableSeatFormatting
    ) -> [Self] {
        let writing = snapshot.countingTiles
        let reviewing = snapshot.phase == "pending_challenge" || snapshot.phase == "pending_final_challenge"
        return state.seats.map { id in
            let history = state.scoreHistory.compactMap { entry -> Int? in
                guard entry.seat == id else { return nil }
                return writing ? entry.writtenTotal : entry.cumulativeScore
            }
            let name = names.displayName(id, selfSeatID: localSeat)
            let unnamed = name.isEmpty || (name == id && id.hasPrefix("seat_"))
            let local = id == localSeat
            return Self(
                id: id, name: unnamed ? (local ? "You" : "Player") : name, local: local,
                active: !snapshot.finished && snapshot.activeSeats.contains(id),
                finished: snapshot.finished, reviewing: reviewing,
                total: writing ? history.last ?? 0 : snapshot.scores[id] ?? history.last ?? 0,
                previous: history.dropLast().last, rackCount: state.rackCounts[id]
            )
        }
    }

    var label: String {
        var parts = [name]
        if local && name != "You" { parts.append("you") }
        if active {
            if reviewing { parts.append(local ? "your review" : "reviewing") }
            else { parts.append(local ? "your turn" : "their turn") }
        }
        parts.append(total == 1 ? "1 point" : "\(total) points")
        if let rackCount { parts.append(rackCount == 1 ? "1 tile" : "\(rackCount) tiles") }
        return parts.joined(separator: ", ")
    }
}

struct TilesScoreRow: View {
    let seats: [TilesSeatScore]
    let presence: TablePresenceContext
    let width: CGFloat
    let compact: Bool
    let short: Bool
    let openScores: () -> Void

    @Environment(\.colorSchemeContrast) private var contrast

    private var columns: Int { !short && width < CGFloat(seats.count) * 136 ? 2 : max(1, seats.count) }
    private var gap: CGFloat { short && seats.count > 2 ? 8 : (width < 330 ? 12 : 18) }
    private var seatWidth: CGFloat { (width + gap) / CGFloat(columns) - gap }
    private var typeSize: CGFloat { min(compact ? 23 : 26, max(15, floor(seatWidth / 7))) }
    private var waitingInk: Color {
        Color(red: 241/255, green: 229/255, blue: 187/255)
            .opacity(contrast == .increased ? 0.96 : 64/255)
    }

    var body: some View {
        let active = seats.filter(\.active)
        let rows = stride(from: 0, to: seats.count, by: columns)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(rows), id: \.self) { start in
                HStack(spacing: gap) {
                    ForEach(seats.dropFirst(start).prefix(columns)) { seat in
                        VStack(spacing: 0) {
                            presenceRow(seat)
                            Button(action: openScores) {
                                score(seat)
                            }
                            .buttonStyle(FeltChromePressStyle(cornerRadius: 4))
                            .accessibilityLabel(seat.label)
                            .accessibilityHint("Opens the score sheet")
                        }
                        .frame(width: seatWidth)
                    }
                }
            }
        }
        .frame(width: width)
        .overlayPreferenceValue(TilesArrowSlots.self) { slots in
            GeometryReader { proxy in
                ForEach(active.indices, id: \.self) { index in
                    let id = active[index].id
                    if let anchor = slots[id] {
                        TilesTurnArrow(seat: id, slot: proxy[anchor])
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func presenceRow(_ seat: TilesSeatScore) -> some View {
        let layout = seatWidth < 118 ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 9))
        return layout {
            if !presence.isSolo {
                TableSeatPod(
                    name: seat.name,
                    videoState: seat.local ? presence.selfVideoState() : presence.videoState(for: seat.id),
                    seatID: seat.id, isSelf: seat.local, compact: compact, horizontalCompact: true
                ).smallVideoWindow
            }
            if let count = seat.rackCount {
                Text(count == 1 ? "1 tile" : "\(count) tiles")
                    .font(.system(size: compact ? 12 : 14, weight: .medium).monospacedDigit())
                    .foregroundStyle(HousePalette.textSecondary)
            }
        }
        .accessibilityHidden(true)
    }

    private func score(_ seat: TilesSeatScore) -> some View {
        let ink = Color(red: 1, green: 248/255, blue: 229/255)
        let activeName = seat.active ? Color(red: 1, green: 223/255, blue: 152/255) : ink
        let title = HStack(spacing: 0) {
            Color.clear
                .frame(width: typeSize * 1.04, height: typeSize * 0.9)
                .anchorPreference(key: TilesArrowSlots.self, value: .bounds) { [seat.id: $0] }
                .padding(.trailing, typeSize * 0.35)
            Text(seat.name)
                .font(.custom("Georgia-Bold", fixedSize: typeSize))
                .foregroundStyle(seat.bright ? activeName : waitingInk)
                .minimumScaleFactor(seatWidth < 112 ? 0.54 : 0.68)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        let total = Text(String(seat.total))
            .font(.custom("Georgia-Italic", fixedSize: typeSize * 1.1))
            .minimumScaleFactor(0.64)
            .layoutPriority(1)
        return Group {
            if seatWidth < 112 {
                VStack(alignment: .trailing, spacing: 0) {
                    title
                    total
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    if let previous = seat.previous {
                        HStack(spacing: 8) {
                            title
                            Text(String(previous))
                                .font(.custom("Georgia-Italic", fixedSize: typeSize * 0.82))
                                .overlay { HandDrawnSlashShape().stroke(lineWidth: 1.8) }
                                .opacity(seat.bright ? 0.78 : 1)
                            total
                        }
                    }
                    HStack(spacing: 8) { title; total }
                }
            }
        }
        .lineLimit(1)
        .kerning(-typeSize * 0.035)
        .foregroundStyle(seat.bright ? ink : waitingInk)
        .padding(.trailing, 2)
        .padding(.bottom, 4)
        .frame(height: 44)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(seat.bright ? Color(red: 1, green: 240/255, blue: 199/255) : waitingInk)
                .frame(height: 2)
        }
        .contentShape(Rectangle())
    }

}

private struct TilesArrowSlots: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]

    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private struct TilesTurnArrow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let seat: String
    let slot: CGRect

    private var pointer: some View {
        Path { p in
            p.move(to: CGPoint(x: 4, y: 8))
            p.addLine(to: CGPoint(x: 14, y: 8))
            p.addLine(to: CGPoint(x: 14, y: 4))
            p.addQuadCurve(to: CGPoint(x: 16, y: 3.2), control: CGPoint(x: 14, y: 2))
            p.addLine(to: CGPoint(x: 29, y: 11.7))
            p.addQuadCurve(to: CGPoint(x: 29, y: 14.3), control: CGPoint(x: 31, y: 13))
            p.addLine(to: CGPoint(x: 16, y: 22.8))
            p.addQuadCurve(to: CGPoint(x: 14, y: 22), control: CGPoint(x: 14, y: 24))
            p.addLine(to: CGPoint(x: 14, y: 18))
            p.addLine(to: CGPoint(x: 4, y: 18))
            p.addQuadCurve(to: CGPoint(x: 1, y: 15), control: CGPoint(x: 1, y: 18))
            p.addLine(to: CGPoint(x: 1, y: 11))
            p.addQuadCurve(to: CGPoint(x: 4, y: 8), control: CGPoint(x: 1, y: 8))
            p.closeSubpath()
        }
        .fill(Color(red: 1, green: 209/255, blue: 129/255))
        .frame(width: 32, height: 26)
        .scaleEffect(slot.width / 32)
        .shadow(color: Color(red: 170/255, green: 105/255, blue: 39/255), radius: 0, y: 1.4)
        .shadow(color: .black.opacity(0.4), radius: 2, y: 2)
    }

    var body: some View {
        if reduceMotion {
            pointer.position(x: slot.midX, y: slot.midY)
        } else {
            pointer
                .phaseAnimator([false, true]) { arrow, pointing in
                    arrow.offset(x: pointing ? slot.width * 0.17 : 0)
                } animation: { _ in .easeInOut(duration: 1.7) }
                .keyframeAnimator(initialValue: CGFloat.zero, trigger: seat) { arrow, dip in
                    arrow.scaleEffect(x: 1 - dip * 0.68, y: 1 - dip * 0.53)
                        .offset(y: dip * slot.height * 0.83)
                } keyframes: { _ in
                    CubicKeyframe(1, duration: 0.11)
                    LinearKeyframe(1, duration: 0.27)
                    CubicKeyframe(0, duration: 0.11)
                }
                .position(x: slot.midX, y: slot.midY)
                .animation(.easeInOut(duration: 0.49), value: seat)
        }
    }
}
