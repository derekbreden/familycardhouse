import SwiftUI
import FCHMobileCore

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

    static func moonShotColumnID(for state: PitchSeatState, seatID: String, tableSeats: TableSeatFormatting) -> String? {
        let history = state.ledgerHistory.isEmpty ? (state.lastLedger.map { [$0] } ?? []) : state.ledgerHistory
        guard let last = history.last, last.bidMoon, last.bidMade else { return nil }
        let built = columns(for: state, seatID: seatID, tableSeats: tableSeats)
        return built.columns.first(where: { built.teamMembers[$0.id]?.contains(last.highBidder) == true })?.id
    }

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
