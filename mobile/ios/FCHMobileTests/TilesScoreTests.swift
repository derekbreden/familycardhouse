import XCTest
@testable import FamilyCardHouse
import FCHMobileCore

final class TilesScoreTests: XCTestCase {
    private let names = TableSeatFormatting([
        PublicSeatWire(id: "seat_a", name: "Sam", role: .player),
        PublicSeatWire(id: "seat_b", name: "May", role: .host),
    ])

    func testOnlyTheTurnChangesEmphasisAcrossBothPrivateViews() throws {
        let game = try RustGameSession(kind: .tiles, seatIDs: ["seat_a", "seat_b"], seed: 42)
        for acting in ["seat_a", "seat_b"] {
            for seat in ["seat_a", "seat_b"] {
                let snapshot = try game.view(for: seat)
                let state = try XCTUnwrap(snapshot.tilesState())
                let scores = TilesSeatScore.seats(snapshot: snapshot, state: state, localSeat: seat, names: names)
                XCTAssertEqual(scores.map(\.name), ["Sam", "May"])
                XCTAssertEqual(scores.filter(\.local).map(\.id), [seat])
                XCTAssertEqual(scores.filter(\.bright).map(\.id), [acting])
                XCTAssertEqual(scores.filter(\.active).map(\.id), [acting])
                XCTAssertEqual(scores.map(\.rackCount), [7, 7])
                XCTAssertTrue(scores.allSatisfy { $0.previous == nil && !$0.label.contains("seat_") })
            }
            _ = try game.applyAction(seatID: acting, action: ["action": "pass"])
        }
    }

    func testReviewAndFinishUsePublicTotalsAndAllReviewers() throws {
        let game = try RustGameSession(kind: .tiles, seatIDs: ["seat_a", "seat_b", "Jo", "Lee"], seed: 17)
        var board = try game.view(for: "seat_b").state
        board["score_history"] = [
            ["move_number": 1, "seat": "seat_b", "words": ["EVE"], "points": 12,
             "cumulative_score": 12, "cumulative_scores": ["seat_b": 12]],
            ["move_number": 3, "seat": "seat_b", "words": ["EX"], "points": 17,
             "cumulative_score": 29, "cumulative_scores": ["seat_b": 29]],
        ]
        func scores(finished: Bool) throws -> [TilesSeatScore] {
            let snapshot = SeatViewSnapshot(
                kind: .tiles, version: 4, seat: "seat_b", phase: finished ? "finished" : "pending_final_challenge",
                activeSeats: ["seat_a", "Jo", "Lee"], finished: finished, scores: ["seat_b": 29],
                state: board, legalActions: [:], summary: ""
            )
            return TilesSeatScore.seats(
                snapshot: snapshot, state: try XCTUnwrap(snapshot.tilesState()), localSeat: "seat_b", names: names
            )
        }
        let review = try scores(finished: false)
        XCTAssertEqual(review.filter(\.bright).map(\.name), ["Sam", "Jo", "Lee"])
        XCTAssertEqual(review.filter(\.active).map(\.name), ["Sam", "Jo", "Lee"])
        XCTAssertTrue(review[0].label.contains("reviewing"))
        XCTAssertEqual(review[1].previous, 12)
        XCTAssertEqual(review[1].total, 29)
        XCTAssertTrue(review[1].label.contains("29 points"))
        let final = try scores(finished: true)
        XCTAssertTrue(final.allSatisfy { $0.bright && !$0.active })
    }

    func testManualScoreIgnoresUnwrittenMoves() throws {
        let game = try RustGameSession(kind: .tiles, seatIDs: ["seat_a", "seat_b"], seed: 17)
        var board = try game.view(for: "seat_b").state
        board["rules"]?["manual_count_aloud"] = true
        let totals: [JSONValue] = [12, nil, 29, nil]
        board["score_history"] = .array(totals.enumerated().map { index, total in
            ["move_number": .from(index + 1), "seat": "seat_b", "words": [], "points": 0,
             "written_total": total, "cumulative_score": 0, "cumulative_scores": [:]]
        })
        let snapshot = SeatViewSnapshot(
            kind: .tiles, version: 4, seat: "seat_b", phase: "playing", activeSeats: ["seat_a"],
            finished: false, scores: ["seat_b": 29], state: board, legalActions: [:], summary: ""
        )
        let scores = TilesSeatScore.seats(
            snapshot: snapshot, state: try XCTUnwrap(snapshot.tilesState()), localSeat: "seat_b", names: names
        )
        XCTAssertNil(scores[0].previous)
        XCTAssertEqual(scores[1].previous, 12)
        XCTAssertEqual(scores[1].total, 29)
        XCTAssertFalse(scores[1].bright)
    }
}
