import SwiftUI
import FCHMobileCore

struct TableScoresSheet: View {
    @Environment(\.tableSeats) private var tableSeats
    let session: HouseSessionModel
    @State private var editMove: UInt64?
    @State private var total = ""

    var body: some View {
        RoomSheet(title: "Score sheet") {
            if let snapshot = session.tableSnapshot {
                pad(snapshot, seat: snapshot.seat ?? "").padding(.top, 18)
            }
            if case .live(let room) = session.activeTable, !room.history.isEmpty {
                PreviousScores(room: room)
            }
        }
        .alert("Running total", isPresented: Binding(
            get: { editMove != nil }, set: { if !$0 { editMove = nil } }
        ), presenting: editMove) { move in
            let parsedTotal = Int(total.trimmingCharacters(in: .whitespacesAndNewlines))
            TextField("Total", text: $total)
                #if os(iOS)
                .keyboardType(.numbersAndPunctuation)
                #endif
            Button("Write") {
                if let score = parsedTotal {
                    session.submitTableAction(["action": "record_score", "move_number": .from(move),
                                               "total": .from(score)])
                }
            }
            .disabled(parsedTotal == nil)
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func pad(_ view: SeatViewSnapshot, seat: String) -> some View {
        if let state = view.bridgeState() {
            BridgePaperTPadView(state: state, scores: view.scores, seatID: seat, isFinished: view.finished, compact: true)
        } else if let state = view.pitchState() {
            sheet(PitchScorePadBuilder.rows(for: state, seatID: seat, tableSeats: tableSeats))
        } else if let state = view.cribbageState() {
            sheet(MultiRoundPadBuilders.cribbagePegPad(state: state, seatID: seat, tableSeats: tableSeats))
        } else if let state = view.rollingGreenState() {
            sheet(MultiRoundPadBuilders.rollingGreenPad(state: state, seatID: seat, isFinished: view.finished, tableSeats: tableSeats))
        } else if let state = view.nertsState() {
            sheet(MultiRoundPadBuilders.nertsPad(state: state, seatID: seat, tableSeats: tableSeats))
        } else if let state = view.tilesState() {
            if view.countingTiles {
                runningTotals(view, state: state)
            } else {
                sheet(MultiRoundPadBuilders.tilesWordPad(state: state, scores: view.scores, seatID: seat, isFinished: view.finished, tableSeats: tableSeats))
            }
        }
    }

    private func sheet(_ pad: (columns: [PaperScoreColumn], rows: [PaperScoreRow])) -> some View {
        let columns = pad.columns
        let paper = PaperScorePadView(title: "", subtitle: nil, columns: columns, rows: pad.rows,
                                      emptyPrompt: "The first score goes here.", compact: true)
        return ViewThatFits(in: .horizontal) {
            paper.frame(minWidth: CGFloat(columns.count) * 64)
            ScrollView(.horizontal) { paper.frame(width: CGFloat(columns.count) * 80) }
        }
    }

    private func runningTotals(_ snapshot: SeatViewSnapshot, state: TilesSeatState) -> some View {
        let canWrite = snapshot.legalActions["can_record_score"]?.boolValue == true
        let history = snapshot.state["score_history"]?.arrayValue ?? []
        let totals = history.map { $0["written_total"]?.intValue }
        return VStack(alignment: .leading, spacing: 16) {
            Text("Count aloud and write each player’s running total. The table checks the scores at the end.")
                .foregroundStyle(Room.muted)
            if state.scoreHistory.isEmpty {
                Text("The first word goes here.").foregroundStyle(Room.muted).padding(.vertical, 24)
            }
            ForEach(state.scoreHistory.indices.reversed(), id: \.self) { index in
                let entry = state.scoreHistory[index]
                let written = totals.indices.contains(index) ? totals[index] : nil
                let crossedOut = state.scoreHistory.indices.contains { later in
                    later > index && state.scoreHistory[later].seat == entry.seat
                        && totals.indices.contains(later) && totals[later] != nil
                }
                let name = session.tableName(entry.seat)
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name).font(.system(.title3, design: .serif, weight: .medium))
                        Text(entry.words.joined(separator: ", ")).font(.subheadline)
                    }
                    Spacer()
                    if canWrite {
                        Button {
                            HouseHaptics.light()
                            editMove = entry.moveNumber
                            total = written.map(String.init) ?? ""
                        } label: {
                            HStack(spacing: 6) {
                                Text(written.map(String.init) ?? "Write total")
                                    .font(.system(.title3, design: .serif))
                                    .overlay {
                                        if crossedOut && written != nil {
                                            HandDrawnSlashShape().stroke(Room.ink, lineWidth: 1.6)
                                        }
                                    }
                                Image(systemName: "pencil")
                            }
                            .foregroundStyle(Room.accent)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(RoomRowPressStyle())
                        .accessibilityHint("Edit the running total for \(name)")
                    } else {
                        Text(written.map(String.init) ?? "—")
                            .font(.system(.title3, design: .serif))
                            .foregroundStyle(Room.ink)
                            .overlay {
                                if crossedOut && written != nil {
                                    HandDrawnSlashShape().stroke(Room.ink, lineWidth: 1.6)
                                }
                            }
                    }
                }
                ScrollView(.horizontal) {
                    HStack(spacing: 5) {
                        ForEach(state.board.flatMap { $0 }.filter { $0.tile?.moveNumber == entry.moveNumber }) { cell in
                            if let tile = cell.tile {
                                VStack(spacing: 6) {
                                    WoodenLetter(tile.letter, tile.points, side: 36, isBlank: tile.isBlank)
                                    Text(cell.bonus == .start ? "2W" : cell.bonus.badgeLabel)
                                        .font(.caption.weight(.bold))
                                }
                            }
                        }
                    }
                    .padding(4)
                }
                RoomLine()
            }
        }
    }
}

extension SeatViewSnapshot {
    var countingTiles: Bool {
        kind == .tiles && !finished && state["rules"]?["manual_count_aloud"]?.boolValue == true
    }

    /// The count-aloud strip owns word review while automatic points are withheld.
    func boardWithoutPointLabels(_ original: TilesSeatState) -> TilesSeatState {
        guard countingTiles, original.pendingChallenge != nil || original.lastChallengeLookup != nil else { return original }
        var board = state
        board["pending_challenge"] = nil
        board["last_challenge_lookup"] = nil
        guard var display = try? board.decode(TilesSeatState.self) else { return original }
        display.legal = original.legal
        return display
    }
}

struct CountAloudStrip: View {
    let session: HouseSessionModel
    let state: TilesSeatState
    let snapshot: SeatViewSnapshot
    let openPad: () -> Void

    var body: some View {
        VStack(spacing: 3) {
            if let play = state.pendingChallenge {
                Text("\(session.tableName(play.playedBy)) · \(play.words.map(\.word).joined(separator: ", "))")
                HStack(spacing: 12) {
                    if state.legal.canChallenge {
                        Button {
                            HouseHaptics.light()
                            session.submitTableAction(["action": "challenge"])
                        } label: {
                            Text("Challenge")
                                .fontWeight(.semibold)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(FeltChromePressStyle())
                    }
                    if state.legal.canAccept {
                        Button {
                            HouseHaptics.light()
                            session.submitTableAction(["action": "accept"])
                        } label: {
                            Text("Accept")
                                .fontWeight(.semibold)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(FeltChromePressStyle())
                    }
                }
            } else if let lookup = state.lastChallengeLookup {
                let words = lookup.words.map(\.word).joined(separator: ", ")
                HStack(spacing: 16) {
                    if lookup.outcome == "valid_play" {
                        Text("\(words) · Accepted")
                        if snapshot.legalActions["can_record_score"]?.boolValue == true,
                           snapshot.state["score_history"]?.arrayValue?.last?["written_total"]?.intValue == nil {
                            Button {
                                HouseHaptics.light()
                                openPad()
                            } label: {
                                Label("Write total", systemImage: "pencil")
                                    .fontWeight(.semibold)
                                    .padding(.horizontal, 10)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(FeltChromePressStyle())
                        }
                    } else {
                        Text("\(words) · Returned to rack")
                    }
                }
                .padding(.horizontal, 10)
            }
        }
        .font(.subheadline)
        .foregroundStyle(HousePalette.textPrimary)
    }
}

struct PreviousScores: View {
    let room: LiveHouseRoomState
    @State private var expandedMatchIDs: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text("Previous games")
            .font(.system(.title3, design: .serif, weight: .semibold))
            .padding(.vertical, 12)
        ForEach(room.history.reversed()) { match in
            RoomLine()
            let date = Date(timeIntervalSince1970: Double(match.finishedAt) / 1000)
            let heading = VStack(alignment: .leading, spacing: 4) {
                Text("\(match.game.title) · \(date.formatted(.dateTime.weekday().month().day().year()))")
                    .font(.headline)
                    .foregroundStyle(Room.ink)
                Text(match.participants.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(Room.muted)
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 10)
            if let scores = match.results, !scores.isEmpty {
                let isExpanded = expandedMatchIDs.contains(match.id)
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        HouseHaptics.selection()
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                            if isExpanded {
                                expandedMatchIDs.remove(match.id)
                            } else {
                                expandedMatchIDs.insert(match.id)
                            }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            heading
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Room.muted)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(RoomRowPressStyle())
                    .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")

                    if isExpanded {
                        VStack(spacing: 10) {
                            ForEach(scores.indices, id: \.self) { index in
                                let row = scores[index]
                                HStack {
                                    Text(row.names.joined(separator: " & "))
                                    Spacer()
                                    if row.won == true { Text("Won").font(.subheadline) }
                                    Text("\(row.score)").monospacedDigit().bold()
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                        .padding(16)
                        .foregroundStyle(ScorePadPalette.inkPrimary)
                        .background(ScorePadPalette.paperTop, in: RoundedRectangle(cornerRadius: 6))
                        .padding(.bottom, 8)
                    }
                }
            } else {
                heading
            }
        }
    }
}
