import SwiftUI
import FCHMobileCore

struct TilesLayout {
    let sideBySide: Bool
    let winged: Bool
    let short: Bool
    let padding: CGFloat
    let columns: CGFloat
    let rows: CGFloat
    let cell: CGFloat
    let scoreWidth: CGFloat
    let cameraSize: CGSize
    let rackWidth: CGFloat
    let bagWidth: CGFloat
    let bagGap: CGFloat
    let shelfGap: CGFloat
    let controlsGap: CGFloat
    let controlsWidth: CGFloat
    var boardWidth: CGFloat { cell * columns + padding * 2 }
    var boardHeight: CGFloat { cell * rows + padding * 2 }

    init(size: CGSize, seats: Int, live: Bool, full: Bool) {
        let low = size.height < 460 && size.width > 520
        let tight = size.height < 580
        let isWinged = !low && size.width >= 880 && size.height >= 540
        let wide = size.width >= 600 && !low
        let seatCount = max(1, seats)
        sideBySide = low
        winged = isWinged
        short = tight || size.height < 690
        padding = low ? 6 : wide ? 12 : 9
        shelfGap = tight ? 8 : min(20, (size.height + 50) * 0.019)
        controlsGap = 0
        bagWidth = size.width < 370 || low ? 36 : 42
        bagGap = bagWidth < 42 ? 7 : 12

        rows = full ? 15 : 10

        if isWinged {
            let wingRows = CGFloat(max(1, (seatCount + 1) / 2))
            let minWing: CGFloat = 188
            let tableWidth = min(620, max(360, size.width - minWing * 2 - 52))
            columns = full ? 15 : 11
            let availableW = tableWidth - padding * 2
            let availableH = max(200, size.height - 108 - padding * 2)
            let unit = max(8, min(availableW / columns, availableH / rows))
            cell = unit
            let board = columns * cell + padding * 2
            let availWingW = floor((size.width - board - 52) / 2)
            let availWingH = floor((size.height - 46 - (wingRows - 1) * 20) / wingRows) - 42
            let camW = max(156, min(286, availWingW, floor(availWingH * (4.0 / 3.0))))
            let camH = round(camW * 0.75)
            cameraSize = CGSize(width: camW, height: camH)
            scoreWidth = camW
            controlsWidth = board
            rackWidth = min(board - bagWidth - bagGap, 410)
        } else if low {
            let maxWidth = max(120, size.width - 312)
            let available = maxWidth - padding * 2
            let height = max(135, size.height - 20 - padding * 2)
            columns = full ? 15 : 13
            cell = max(8, min(available / columns, height / rows))
            let board = columns * cell + padding * 2
            let shelfWidth = min(430, size.width - board - 32)
            let gridCols = CGFloat(min(2, seatCount))
            let gridRows = CGFloat(max(1, (seatCount + 1) / 2))
            let camW = max(86, min(142, floor((shelfWidth - 10) / gridCols)))
            let camH = max(54, min(round(camW * 0.68), floor((size.height - 92 - gridRows * 30) / gridRows)))
            cameraSize = CGSize(width: camW, height: camH)
            scoreWidth = shelfWidth
            controlsWidth = shelfWidth
            rackWidth = min(shelfWidth - bagWidth - bagGap, 303)
        } else {
            let tableWidth = max(180, min(610, size.width - 20))
            let availableW = tableWidth - padding * 2
            columns = full ? 15 : (wide ? 11 : 9)
            let gridCols: CGFloat = CGFloat(min(2, seatCount))
            let gridRows: CGFloat = CGFloat(max(1, (seatCount + 1) / 2))
            let gapX: CGFloat = wide ? 16 : 10
            let scoreStripH: CGFloat = wide ? 34 : 28
            let rackReserve: CGFloat = tight ? 72 : (wide ? 86 : 78)
            let fullUnit = availableW / columns
            let fullBoardH = fullUnit * rows + padding * 2
            let slackForCams = size.height - fullBoardH - rackReserve - shelfGap - gridRows * scoreStripH - (gridRows - 1) * 8 - 14
            let rawCamW = max(116, min(286, floor((tableWidth - gapX * (gridCols - 1)) / gridCols)))
            let minCamH: CGFloat = wide ? 110 : (gridRows > 1 ? 82 : 96)
            let maxCamH = round(rawCamW * (gridRows > 1 && !wide ? 0.65 : 0.75))
            let camH = max(minCamH, min(maxCamH, floor(slackForCams / gridRows)))

            let scoresH = (camH + scoreStripH) * gridRows + (gridRows - 1) * 8 + 10
            let reserve = scoresH + shelfGap + rackReserve
            let height = max(135, size.height - reserve - padding * 2)
            cell = max(8, min(availableW / columns, height / rows))
            let board = columns * cell + padding * 2
            let shelfWidth = max(min(340, tableWidth), board)
            scoreWidth = shelfWidth
            let camW = max(96, min(rawCamW, floor((scoreWidth - gapX * (gridCols - 1)) / gridCols)))
            cameraSize = CGSize(width: camW, height: min(camH, round(camW * 0.75)))
            controlsWidth = tableWidth
            rackWidth = min(shelfWidth - bagWidth - bagGap, tight ? 303 : 388)
        }
    }
}

struct TilesViewport {
    let cell: CGFloat
    let size: CGSize
    let origin: CGPoint

    init(layout: TilesLayout, state: TilesSeatState, pan: CGSize, zoom: CGFloat) {
        cell = layout.cell * zoom
        size = CGSize(width: layout.columns * layout.cell, height: layout.rows * layout.cell)
        let recent = state.board.joined().filter { $0.tile?.moveNumber == state.moveNumber }
        let rows = recent.map(\.row) + state.returnedTiles.map(\.row)
        let columns = recent.map(\.col) + state.returnedTiles.map(\.col)
        func focus(_ indices: [Int], span: CGFloat, bias: CGFloat = 0) -> CGFloat {
            let initial = ((15 - span) / 2).rounded(.down) - bias
            let start = CGFloat(indices.min() ?? 7)
            let end = CGFloat((indices.max() ?? 7) + 1)
            guard start < initial || end > initial + span else { return initial }
            return ((start + end - span) / 2).rounded(.down)
        }
        let left = focus(columns, span: layout.columns / zoom)
        let top = focus(rows, span: layout.rows / zoom, bias: zoom == 1 && layout.rows < 15 ? 1 : 0)
        origin = CGPoint(
            x: max(0, min(15 - layout.columns / zoom, left - pan.width)),
            y: max(0, min(15 - layout.rows / zoom, top - pan.height))
        )
    }

    func coordinate(at point: CGPoint) -> (row: Int, col: Int)? {
        guard CGRect(origin: .zero, size: size).contains(point) else { return nil }
        return (min(14, Int(origin.y + point.y / cell)), min(14, Int(origin.x + point.x / cell)))
    }

    func includes(row: Int, col: Int) -> Bool {
        let x = (CGFloat(col) - origin.x + 0.5) * cell
        let y = (CGFloat(row) - origin.y + 0.5) * cell
        return x > 0 && x < size.width && y > 0 && y < size.height
    }
}

struct TilesPlaySummary {
    let title: String
    let detail: String?
    let points: Int?

    init(state: TilesSeatState, counting: Bool, name: (String) -> String) {
        if let pending = state.pendingChallenge {
            let words = pending.words.map(\.word).joined(separator: ", ")
            title = "\(name(pending.playedBy)) played \(words)."
            detail = pending.wouldEndGame ? "This play would end the game." : nil
            points = counting ? nil : pending.totalPoints
        } else if let lookup = state.lastChallengeLookup, !lookup.words.isEmpty {
            let valid = lookup.outcome == "valid_play"
            let words = lookup.words.filter { valid || !$0.valid }.map(\.word).joined(separator: ", ")
            let who = name(lookup.playedBy)
            if valid {
                title = lookup.moveNumber == 1 ? "\(who) opened with \(words)." : "\(who) played \(words)."
                detail = counting ? "Accepted." : nil
                points = counting ? nil : lookup.totalPoints
            } else {
                title = "\(words) came back."
                detail = "\(who) lost the turn."
                points = nil
            }
        } else {
            title = ""
            detail = nil
            points = nil
        }
    }
}

struct TilesPlacement: Equatable {
    let tile: TilesRackTileWire
    let row: Int
    let col: Int
    let assignedLetter: String
}

struct TilesDraft {
    var text = ""
    var crossings: [Int: [TilesPlacement]] = [:]

    // Read what is physically on the board, without predicting a ruling or a score.
    init(_ placements: [TilesPlacement], board: [[TilesBoardCellWire]]) {
        guard let first = placements.first else { return }
        func square(_ row: Int, _ col: Int) -> TilesBoardCellWire? {
            guard board.indices.contains(row), board[row].indices.contains(col) else { return nil }
            return board[row][col]
        }
        func letter(_ row: Int, _ col: Int) -> String? {
            square(row, col)?.tile?.letter ?? placements.first { $0.row == row && $0.col == col }?.assignedLetter
        }
        for (dr, dc) in [(0, 1), (1, 0)] {
            var row = first.row
            var col = first.col
            while letter(row - dr, col - dc) != nil { row -= dr; col -= dc }
            let begin = (row, col)
            var word = ""
            var anchors: [TilesBoardCellWire] = []
            while let next = letter(row, col) {
                word += next
                if let cell = square(row, col), cell.tile != nil { anchors.append(cell) }
                row += dr
                col += dc
            }
            guard word.count >= 2, word.count == placements.count + anchors.count else { continue }
            if word.count > text.count { text = word }
            guard anchors.count == 1, let anchor = anchors.first else { continue }
            for direction in [-1, 1] {
                var step = direction
                while let target = square(anchor.row + step * dc, anchor.col + step * dr), target.tile != nil {
                    let y = step * dc
                    let x = step * dr
                    step += direction
                    guard target.tile?.letter == anchor.tile?.letter,
                          square(begin.0 + y - dr, begin.1 + x - dc)?.tile == nil,
                          square(row + y, col + x)?.tile == nil else { continue }
                    let shifted = placements.compactMap { item -> TilesPlacement? in
                        guard let dest = square(item.row + y, item.col + x), dest.tile == nil else { return nil }
                        return TilesPlacement(tile: item.tile, row: dest.row, col: dest.col, assignedLetter: item.assignedLetter)
                    }
                    if shifted.count == placements.count { crossings[target.id] = shifted }
                }
            }
        }
    }
}

enum TilesRack {
    static func arrange(previous: [UInt32?], ids: [UInt32], capacity: Int) -> [UInt32?] {
        var incoming = ids.filter { !previous.contains($0) }.makeIterator()
        return (0..<max(ids.count, capacity)).map { slot in
            if previous.indices.contains(slot), let id = previous[slot], ids.contains(id) { return id }
            return incoming.next()
        }
    }
}

struct TilesHandoff {
    enum Place: Hashable {
        case player(String), cell(Int), slot(UInt32), bag

        var isPlayer: Bool {
            if case .player = self { return true }
            return false
        }
    }

    enum Route { case play, reject, lift, draw }

    struct Journey {
        let route: Route
        let from: Place
        let to: Place
        let letter: String?
        let points: Int
        let blank: Bool
        let bonus: TilesBonusSquareWire
        let delay: Double

        var travel: Double { route == .draw ? 0.65 : 0.54 }
        var duration: Double { delay + (route == .reject ? travel * 2 + 0.38 : travel) }

        func progress(at time: Double) -> Double {
            let elapsed = time - delay
            let fraction = route == .reject && elapsed > travel
                ? (duration - time) / travel : elapsed / travel
            let t = min(1, max(0, fraction))
            return t * t * (3 - 2 * t)
        }
    }

    let id = UUID()
    let seats: [TilesSeatScore]
    let previousBagCount: Int
    let journeys: [Journey]
    let concealed: Set<Place>
    let duration: Double

    init?(from prior: TilesSeatState, to current: TilesSeatState, scores: [TilesSeatScore],
          staged: [TilesPlacement], localSeat: String) {
        let advanced = current.moveNumber > prior.moveNumber && current.moveNumber - prior.moveNumber == 1
        let rejected = !current.returnedTiles.isEmpty && (advanced || current.returnedTiles != prior.returnedTiles)
        guard advanced || (current.moveNumber == prior.moveNumber && rejected) else { return nil }
        var paths: [Journey] = []
        if advanced {
            for cell in current.board.joined() {
                guard let tile = cell.tile, tile.placedBy != localSeat, tile.moveNumber == current.moveNumber else { continue }
                paths.append(Journey(
                    route: .play, from: .player(tile.placedBy), to: .cell(cell.id),
                    letter: tile.letter, points: tile.points, blank: tile.isBlank,
                    bonus: cell.bonus == .start ? .none : cell.bonus, delay: Double(paths.count) * 0.065
                ))
            }
        }
        if rejected, let actor = current.lastChallengeLookup?.playedBy ?? prior.pendingChallenge?.playedBy {
            for tile in current.returnedTiles {
                guard prior.board.indices.contains(tile.row), prior.board[tile.row].indices.contains(tile.col) else { continue }
                let cell = prior.board[tile.row][tile.col]
                let draft = staged.first { $0.row == tile.row && $0.col == tile.col }
                let square = Place.cell(cell.id)
                let toSeat: Place
                if actor == localSeat {
                    guard let id = cell.tile?.id ?? draft?.tile.id, current.myRack.contains(where: { $0.id == id }) else { continue }
                    toSeat = .slot(id)
                } else {
                    toSeat = .player(actor)
                }
                // Automatic rejection exposes only a public letter and its square, never the opponent's tile ID.
                let roundTrip = cell.tile == nil && actor != localSeat
                paths.append(Journey(
                    route: roundTrip ? .reject : .lift, from: roundTrip ? toSeat : square, to: roundTrip ? square : toSeat,
                    letter: tile.letter, points: cell.tile?.points ?? draft?.tile.points ?? 0,
                    blank: tile.isBlank, bonus: .none, delay: Double(paths.count) * 0.055
                ))
            }
        } else if advanced {
            let oldIDs = Set(prior.myRack.map(\.id))
            for tile in current.myRack where !oldIDs.contains(tile.id) {
                paths.append(Journey(
                    route: .draw, from: .bag, to: .slot(tile.id), letter: tile.letter,
                    points: tile.points, blank: tile.isBlank, bonus: .none, delay: 0.15 + Double(paths.count) * 0.065
                ))
            }
        }
        guard let last = paths.map(\.duration).max() else { return nil }
        seats = scores
        previousBagCount = prior.bagCount
        journeys = paths
        concealed = Set(paths.flatMap { [$0.from, $0.to] })
        duration = last
    }
}
