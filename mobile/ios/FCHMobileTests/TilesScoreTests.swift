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

    func testCompleteTableAtReferenceAndCompactSizes() throws {
        let study = TilesLayout(size: CGSize(width: 792, height: 770), seats: 2, live: false, full: false)
        let studyLive = TilesLayout(size: CGSize(width: 792, height: 770), seats: 2, live: true, full: false)
        XCTAssertEqual(study.columns, 11)
        XCTAssertEqual(study.rows, 10)
        // Video frames are always reserved identically in solo and live play, and no bottom status block steals board height.
        XCTAssertEqual(study.boardWidth, studyLive.boardWidth, accuracy: 0.5)
        XCTAssertEqual(study.boardHeight, studyLive.boardHeight, accuracy: 0.5)
        XCTAssertGreaterThan(study.boardWidth, 500)
        XCTAssertEqual(study.scoreWidth, study.boardWidth)
        XCTAssertEqual(study.rackWidth, 388)
        XCTAssertEqual(study.bagWidth, 42)

        let phone = TilesLayout(size: CGSize(width: 390, height: 730), seats: 2, live: false, full: false)
        XCTAssertEqual(phone.columns, 9)
        XCTAssertEqual(phone.rackWidth + phone.bagGap + phone.bagWidth, phone.boardWidth)
        for size in [CGSize(width: 320, height: 498), CGSize(width: 647, height: 271), CGSize(width: 760, height: 306)] {
            for full in [true, false] {
                let layout = TilesLayout(size: size, seats: 4, live: true, full: full)
                let rack = layout.rackWidth + layout.bagGap + layout.bagWidth
                let maxWidth = max(rack, layout.controlsWidth, layout.scoreWidth)
                let used = layout.sideBySide ? layout.boardWidth + 12 + maxWidth : max(layout.boardWidth, maxWidth)
                XCTAssertLessThanOrEqual(used, size.width)
                XCTAssertLessThan(layout.boardHeight, size.height)
                XCTAssertGreaterThan(layout.rackWidth, 200)
            }
        }
    }

    func testFocusPanAndWholeBoardMapBackToRealSquares() throws {
        let game = try RustGameSession(kind: .tiles, seatIDs: ["Sam", "May"], seed: 17)
        let state = try XCTUnwrap(game.view(for: "Sam").tilesState())
        let size = CGSize(width: 390, height: 730)
        let focus = TilesLayout(size: size, seats: 2, live: false, full: false)
        let full = TilesLayout(size: size, seats: 2, live: false, full: true)
        let viewport = TilesViewport(layout: full, state: state, pan: .zero, zoom: 1)
        for row in 0..<15 {
            for col in 0..<15 {
                let center = CGPoint(x: (CGFloat(col) + 0.5) * viewport.cell, y: (CGFloat(row) + 0.5) * viewport.cell)
                let square = try XCTUnwrap(viewport.coordinate(at: center))
                XCTAssertEqual(square.col, col)
                XCTAssertEqual(square.row, row)
            }
        }
        XCTAssertNil(viewport.coordinate(at: CGPoint(x: -1, y: 0)))
        let first = TilesViewport(layout: focus, state: state, pan: CGSize(width: 100, height: 100), zoom: 2)
        XCTAssertTrue(first.includes(row: 0, col: 0))
        let last = TilesViewport(layout: focus, state: state, pan: CGSize(width: -100, height: -100), zoom: 2)
        XCTAssertTrue(last.includes(row: 14, col: 14))
    }

    func testMoveDraftToMatchingLetterAndRefillItsOriginalSlot() throws {
        let game = try RustGameSession(kind: .tiles, seatIDs: ["Sam", "May"], seed: 17)
        var raw = try game.view(for: "Sam").state
        var board = try XCTUnwrap(raw["board"]?.arrayValue)
        var row = try XCTUnwrap(board[7].arrayValue)
        for (offset, letter) in ["E", "V", "E"].enumerated() {
            row[offset + 6]["tile"] = ["tile_id": .from(100 + offset), "letter": .string(letter),
                                       "points": 1, "is_blank": false, "placed_by": "May", "move_number": 1]
        }
        board[7] = .array(row)
        raw["board"] = .array(board)
        let state = try raw.decode(TilesSeatState.self)
        let wire: JSONValue = ["id": 2, "letter": "X", "points": 8]
        let tile = try wire.decode(TilesRackTileWire.self)
        let first = TilesPlacement(tile: tile, row: 8, col: 6, assignedLetter: "X")
        let second = TilesPlacement(tile: tile, row: 8, col: 8, assignedLetter: "X")
        let draft = TilesDraft([first], board: state.board)
        XCTAssertEqual(draft.text, "EX")
        XCTAssertEqual(draft.crossings, [state.board[7][8].id: [second]])
        XCTAssertEqual(TilesDraft([second], board: state.board).crossings, [state.board[7][6].id: [first]])
        let rack: [UInt32?] = [1, 2, 3, 4, 5, 6, 7]
        let empty = TilesRack.arrange(previous: rack, ids: [1, 3, 4, 5, 6, 7], capacity: 7)
        XCTAssertEqual(empty, [1, nil, 3, 4, 5, 6, 7])
        let refilled = TilesRack.arrange(previous: empty, ids: [1, 3, 4, 5, 6, 7, 8], capacity: 7)
        XCTAssertEqual(refilled, [1, 8, 3, 4, 5, 6, 7])
    }

    func testLastLetterCompletesBeforeTheNextSeatGetsTheTurn() throws {
        let game = try RustGameSession(kind: .tiles, seatIDs: ["Sam", "May"], seed: 17)
        let before = try game.view(for: "May")
        let prior = try XCTUnwrap(before.tilesState())
        let scores = TilesSeatScore.seats(snapshot: before, state: prior, localSeat: "May", names: .init())
        var play = before.state
        play["move_number"] = 1
        var board = try XCTUnwrap(play["board"]?.arrayValue)
        var row = try XCTUnwrap(board[7].arrayValue)
        for (offset, letter) in ["E", "V", "E"].enumerated() {
            row[offset + 6]["tile"] = ["tile_id": .from(100 + offset), "letter": .string(letter),
                                       "points": 1, "is_blank": false, "placed_by": "Sam", "move_number": 1]
        }
        board[7] = .array(row)
        play["board"] = .array(board)
        let next = try play.decode(TilesSeatState.self)
        let movement = try XCTUnwrap(TilesHandoff(from: prior, to: next, scores: scores, staged: [], localSeat: "May"))
        XCTAssertEqual(movement.seats.filter(\.active).map(\.id), ["Sam"])
        XCTAssertEqual(movement.journeys.count, 3)
        XCTAssertEqual(movement.journeys.map(\.from), Array(repeating: .player("Sam"), count: 3))
        XCTAssertEqual(movement.journeys.map(\.to), [.cell(111), .cell(112), .cell(113)])
        let first = try XCTUnwrap(movement.journeys.first)
        let last = try XCTUnwrap(movement.journeys.last)
        XCTAssertLessThan(last.progress(at: first.duration), 1)
        XCTAssertEqual(last.progress(at: movement.duration), 1, accuracy: 0.0001)
        XCTAssertNil(TilesHandoff(from: next, to: next, scores: scores, staged: [], localSeat: "May"))

        var rejection = before.state
        rejection["move_number"] = 1
        rejection["returned_tiles"] = [["row": 7, "col": 6, "letter": "S", "is_blank": false]]
        rejection["last_challenge_lookup"] = ["move_number": 1, "played_by": "Sam", "auto_challenged": true,
                                               "words": [], "total_points": 0, "bingo_bonus": 0,
                                               "outcome": "invalid_play_returned"]
        let rejected = try rejection.decode(TilesSeatState.self)
        let back = try XCTUnwrap(TilesHandoff(from: prior, to: rejected, scores: scores, staged: [], localSeat: "May"))
        let letter = try XCTUnwrap(back.journeys.first)
        XCTAssertEqual(letter.from, .player("Sam"))
        XCTAssertEqual(letter.to, .cell(111))
        XCTAssertEqual(letter.progress(at: back.duration / 2), 1)
        XCTAssertEqual(letter.progress(at: back.duration), 0)

        var drawn = before.state
        drawn["move_number"] = 1
        var rack = try XCTUnwrap(drawn["my_rack"]?.arrayValue)
        rack[1] = ["id": 123, "letter": "W", "points": 4]
        drawn["my_rack"] = .array(rack)
        let refill = try drawn.decode(TilesSeatState.self)
        let fill = try XCTUnwrap(TilesHandoff(from: prior, to: refill, scores: scores, staged: [], localSeat: "May"))
        XCTAssertEqual(fill.journeys.map(\.from), [.bag])
        XCTAssertEqual(fill.journeys.map(\.to), [.slot(123)])
        XCTAssertEqual(fill.previousBagCount, prior.bagCount)
    }
}
