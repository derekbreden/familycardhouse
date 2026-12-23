import Foundation

/// Measure the exposed corner first. A lift changes only the vertical position.
public struct HeldHandLayout: Sendable {
    public struct Position: Sendable {
        public let x: CGFloat
        public let y: CGFloat
        public let degrees: Double
        public let depth: Int
    }

    public let width: CGFloat
    public let height: CGFloat
    public let cardWidth: CGFloat
    public let positions: [Position]

    public init(gaps: [HandPartingGap], availableWidth: CGFloat, compact: Bool, tier: Bool, leftHanded: Bool) {
        let narrow = compact || availableWidth < 520
        let paper: CGFloat = narrow ? (tier ? 70 : 76) : (tier ? 86 : 102)
        let margin: CGFloat = narrow ? 8 : 18
        let budget = max(paper, availableWidth - 2 * margin)
        let corner = ceil(paper * 0.4)
        let capacity = max(1, Int((budget - paper) / corner) + 1)
        let rows = max(1, (gaps.count + capacity - 1) / capacity)
        let perRow = max(1, (gaps.count + rows - 1) / rows)
        let short = gaps.count <= 4
        let tilt: Double = short ? 2 : (narrow ? 3 : 6)
        let drop: CGFloat = short ? 1 : (narrow ? 4 : 8)
        let cardHeight = paper * 1.404
        let rowHeight = paper * (tier ? 1.06 : 1.02)
        let top: CGFloat = tier ? 6 : 22
        let maxStep = short ? paper + 9 : paper * 0.64
        var places = [Position]()
        for start in stride(from: 0, to: gaps.count, by: perRow) {
            let row = gaps[start..<min(start + perRow, gaps.count)]
            let units: [CGFloat] = row.dropFirst().map { $0 == .trumpToOffSuit ? 2 : ($0 == .suitBoundary ? 1 : 0) }
            let sum = units.reduce(0, +)
            let intervals = CGFloat(max(1, row.count - 1))
            let gap = min(narrow ? 5 : 10, max(0, budget - paper - intervals * corner) / max(1, sum))
            let step = min(maxStep, (budget - paper - gap * sum) / intervals)
            let span = CGFloat(row.count - 1) * step + gap * sum
            var offset = -span / 2
            for i in 0..<row.count {
                if i > 0 { offset += step + gap * units[i - 1] }
                let t = row.count == 1 ? 0 : 2 * Double(i) / Double(row.count - 1) - 1
                let y = top + cardHeight / 2 + CGFloat(start / perRow) * rowHeight + CGFloat(t * t) * drop
                places.append(Position(x: availableWidth / 2 + (leftHanded ? -offset : offset),
                                       y: y, degrees: (leftHanded ? -t : t) * tilt,
                                       depth: start + (leftHanded ? row.count - 1 - i : i)))
            }
        }
        width = availableWidth
        height = gaps.isEmpty ? 0 : top + cardHeight + CGFloat(rows - 1) * rowHeight + drop + 8
        cardWidth = paper
        positions = places
    }
}
