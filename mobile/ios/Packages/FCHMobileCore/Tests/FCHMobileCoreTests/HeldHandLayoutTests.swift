import XCTest
@testable import FCHMobileCore

final class HeldHandLayoutTests: XCTestCase {
    func testBothHandsExposeTheTopLeftCornerOfEachCard() {
        for width: CGFloat in [304, 350, 382, 456, 790, 980] {
            for count in 1...19 {
                let gaps = (0..<count).map { i -> HandPartingGap in
                    i == 2 ? .trumpToOffSuit : (i.isMultiple(of: 3) ? .suitBoundary : .none)
                }
                func hand(left: Bool) -> HeldHandLayout {
                    HeldHandLayout(gaps: gaps, availableWidth: width, compact: width < 400,
                                   tier: count > 13, leftHanded: left)
                }
                let normal = hand(left: false)
                let mirrored = hand(left: true)
                XCTAssertEqual(normal.positions.count, count)
                for (i, p) in normal.positions.enumerated() {
                    XCTAssertEqual(p.x + mirrored.positions[i].x, width, accuracy: 0.01)
                    XCTAssertEqual(p.y, mirrored.positions[i].y)
                    XCTAssertEqual(p.degrees, -mirrored.positions[i].degrees)
                    let half = normal.cardWidth / 2
                    let reach = half + normal.cardWidth * 1.404 * abs(sin(p.degrees * .pi / 180))
                    XCTAssertGreaterThanOrEqual(min(p.x, width - p.x), reach)
                    if i == 0 { continue }
                    let prior = normal.positions[i - 1]
                    XCTAssertGreaterThan(p.depth, prior.depth)
                    if p.x < prior.x {
                        XCTAssertGreaterThan(mirrored.positions[i].depth, mirrored.positions[i - 1].depth)
                        XCTAssertGreaterThan(p.y - prior.y, normal.cardWidth * 0.8)
                    } else {
                        XCTAssertLessThan(mirrored.positions[i].depth, mirrored.positions[i - 1].depth)
                        XCTAssertGreaterThanOrEqual(p.x - prior.x + 0.001, normal.cardWidth * 0.4)
                        if count <= 2 { XCTAssertGreaterThan(p.x - prior.x, normal.cardWidth) }
                    }
                }
            }
        }
    }
}
