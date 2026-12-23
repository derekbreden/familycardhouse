import SwiftUI
import FCHMobileCore

struct TableScoresSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.tableSeats) private var tableSeats
    let session: HouseSessionModel
    @State private var editMove: UInt64?
    @State private var total = ""
    @FocusState private var penFocused: Bool

    private static let penInk = Color(red: 15.0 / 255.0, green: 58.0 / 255.0, blue: 50.0 / 255.0)
    private static let feltIvory = Color(red: 255.0 / 255.0, green: 249.0 / 255.0, blue: 234.0 / 255.0)
    private static let feltSage = Color(red: 211.0 / 255.0, green: 227.0 / 255.0, blue: 216.0 / 255.0)

    var body: some View {
        ZStack {
            // Dimmed parlor felt backdrop — warm cream paper rests directly on baize (no flat white box)
            RadialGradient(
                colors: [HousePalette.baizeMid, HousePalette.baizeEdge],
                center: .center,
                startRadius: 24,
                endRadius: 560
            )
            .overlay(Color.black.opacity(0.28))
            .ignoresSafeArea()

            VStack(spacing: 0) {
                HStack(alignment: .center) {
                    Text("Score sheet")
                        .font(.custom("Georgia-Bold", size: 22))
                        .foregroundStyle(Self.feltIvory)
                        .shadow(color: Color.black.opacity(0.32), radius: 2, y: 1)

                    Spacer(minLength: 12)

                    Button {
                        HouseHaptics.light()
                        dismiss()
                    } label: {
                        Text("Done")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Self.feltIvory)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .background(Color.black.opacity(0.26), in: Capsule(style: .continuous))
                            .overlay(Capsule(style: .continuous).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                    }
                    .buttonStyle(FeltChromePressStyle(cornerRadius: 18))
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 10)

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 22) {
                        if let snapshot = session.tableSnapshot {
                            pad(snapshot, seat: snapshot.seat ?? "")
                        }
                        if case .live(let room) = session.activeTable, !room.history.isEmpty {
                            PreviousScores(room: room)
                        }
                    }
                    .frame(maxWidth: 580)
                    .padding(.horizontal, 18)
                    .padding(.top, 6)
                    .padding(.bottom, 32)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .presentationBackground(HousePalette.baizeEdge)
    }

    @ViewBuilder
    private func pad(_ view: SeatViewSnapshot, seat: String) -> some View {
        if let state = view.bridgeState() {
            BridgePaperTPadView(state: state, scores: view.scores, seatID: seat, isFinished: view.finished, compact: true)
                .shadow(color: Color.black.opacity(0.42), radius: 16, y: 7)
        } else if let state = view.pitchState() {
            sheet(PitchScorePadBuilder.rows(for: state, seatID: seat, tableSeats: tableSeats))
        } else if let state = view.cribbageState() {
            sheet(MultiRoundPadBuilders.cribbagePegPad(state: state, seatID: seat, tableSeats: tableSeats))
        } else if let state = view.rollingGreenState() {
            sheet(MultiRoundPadBuilders.rollingGreenPad(state: state, seatID: seat, isFinished: view.finished, tableSeats: tableSeats))
        } else if let state = view.nertsState() {
            sheet(MultiRoundPadBuilders.nertsPad(state: state, seatID: seat, tableSeats: tableSeats))
        } else if let state = view.tilesState() {
            let counts = TilesSeatScore.seats(snapshot: view, state: state, localSeat: seat, names: tableSeats)
            let rackSummary = counts.compactMap { player in
                player.rackCount.map { $0 == 1 ? "\(player.name) 1 tile" : "\(player.name) \($0) tiles" }
            }.joined(separator: "  ·  ")
            if !rackSummary.isEmpty {
                Text(rackSummary)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Self.feltSage)
                    .multilineTextAlignment(.center)
            }
            if view.countingTiles {
                runningTotalsPaperPad(view, state: state)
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
            ScrollView(.horizontal, showsIndicators: false) {
                paper.frame(width: CGFloat(columns.count) * 80)
            }
        }
        .shadow(color: Color.black.opacity(0.42), radius: 16, y: 7)
    }

    /// Direct in-ink Tiles count-aloud paper pad resting directly on parlor felt (zero OS alert popups).
    private func runningTotalsPaperPad(_ snapshot: SeatViewSnapshot, state: TilesSeatState) -> some View {
        let canWrite = snapshot.legalActions["can_record_score"]?.boolValue == true
        let paperShape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        return VStack(alignment: .leading, spacing: 14) {
            Text("Count aloud and write each player’s running total. The table checks the scores at the end.")
                .font(.custom("IowanOldStyle-Roman", size: 14.5))
                .foregroundStyle(ScorePadPalette.inkMuted)
                .fixedSize(horizontal: false, vertical: true)

            HandDrawnUnderlineShape()
                .stroke(ScorePadPalette.headerRule, style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
                .frame(height: 3)

            if state.scoreHistory.isEmpty {
                Text("The first word goes here.")
                    .font(.custom("IowanOldStyle-Italic", size: 16))
                    .foregroundStyle(ScorePadPalette.inkMuted)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 28)
            } else {
                ForEach(state.scoreHistory.indices.reversed(), id: \.self) { index in
                    let entry = state.scoreHistory[index]
                    let written = entry.writtenTotal
                    let isEditing = editMove == entry.moveNumber
                    let crossedOut = state.scoreHistory.dropFirst(index + 1).contains { later in
                        later.seat == entry.seat && later.writtenTotal != nil
                    }
                    let name = session.tableName(entry.seat)
                    let playedTiles = state.board.flatMap { $0 }.filter { $0.tile?.moveNumber == entry.moveNumber }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .center, spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(name)
                                    .font(.custom("IowanOldStyle-Bold", size: 18))
                                    .foregroundStyle(ScorePadPalette.inkHeader)
                                Text(entry.words.joined(separator: ", "))
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(ScorePadPalette.inkMuted)
                            }
                            Spacer(minLength: 8)

                            if canWrite {
                                Button {
                                    HouseHaptics.light()
                                    if isEditing {
                                        editMove = nil
                                        penFocused = false
                                    } else {
                                        editMove = entry.moveNumber
                                        total = written.map(String.init) ?? ""
                                        penFocused = true
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Text(written.map(String.init) ?? (isEditing ? "—" : "Write"))
                                            .font(.system(size: 19, weight: written != nil ? .bold : .semibold, design: .rounded).monospacedDigit())
                                            .overlay {
                                                if crossedOut && written != nil {
                                                    HandDrawnSlashShape()
                                                        .stroke(ScorePadPalette.inkSlash, style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
                                                }
                                            }
                                        Image(systemName: isEditing ? "pencil.line" : "pencil")
                                            .font(.subheadline.weight(.semibold))
                                    }
                                    .foregroundStyle(written != nil && crossedOut ? ScorePadPalette.inkMuted : Self.penInk)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 42)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(isEditing ? Self.penInk.opacity(0.11) : ScorePadPalette.paperEdge.opacity(0.28))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(
                                                isEditing ? Self.penInk.opacity(0.55) : ScorePadPalette.paperEdge.opacity(0.75),
                                                lineWidth: 1
                                            )
                                    )
                                }
                                .buttonStyle(RoomRowPressStyle())
                                .accessibilityHint("Write or correct the running total for \(name) directly on the score pad")
                            } else {
                                Text(written.map(String.init) ?? "—")
                                    .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(crossedOut && written != nil ? ScorePadPalette.inkMuted : ScorePadPalette.inkPrimary)
                                    .overlay {
                                        if crossedOut && written != nil {
                                            HandDrawnSlashShape()
                                                .stroke(ScorePadPalette.inkSlash, style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
                                        }
                                    }
                            }
                        }

                        if !playedTiles.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 5) {
                                    ForEach(playedTiles) { cell in
                                        if let tile = cell.tile {
                                            VStack(spacing: 4) {
                                                WoodenLetter(tile.letter, tile.points, side: 34, isBlank: tile.isBlank)
                                                Text(cell.bonus == .start ? "2W" : cell.bonus.badgeLabel)
                                                    .font(.caption2.weight(.bold))
                                                    .foregroundStyle(ScorePadPalette.inkMuted)
                                            }
                                        }
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }

                        if isEditing && canWrite {
                            inlineInkPenStrip(moveNumber: entry.moveNumber, hadWrittenTotal: written != nil, playerName: name)
                        }

                        if index > 0 {
                            Rectangle()
                                .fill(ScorePadPalette.verticalRule.opacity(0.65))
                                .frame(height: 1)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 18)
        .background(
            LinearGradient(
                colors: [ScorePadPalette.paperTop, ScorePadPalette.paperBottom],
                startPoint: .top,
                endPoint: .bottom
            ),
            in: paperShape
        )
        .overlay(paperShape.strokeBorder(ScorePadPalette.paperEdge, lineWidth: 1.1))
        .shadow(color: Color.black.opacity(0.42), radius: 16, y: 7)
    }

    private func inlineInkPenStrip(moveNumber: UInt64, hadWrittenTotal: Bool, playerName: String) -> some View {
        let parsedTotal = Int(total.trimmingCharacters(in: .whitespacesAndNewlines))
        let submitAction = {
            guard let score = parsedTotal else { return }
            HouseHaptics.medium()
            session.submitTableAction([
                "action": "record_score",
                "move_number": .from(moveNumber),
                "total": .from(score),
            ])
            editMove = nil
            total = ""
            penFocused = false
        }

        return VStack(alignment: .leading, spacing: 10) {
            Text("Write \(playerName)’s running total")
                .font(.custom("IowanOldStyle-Bold", size: 14.5))
                .foregroundStyle(Self.penInk)

            HStack(spacing: 10) {
                VStack(spacing: 3) {
                    TextField("Total", text: $total)
                        .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(ScorePadPalette.inkPrimary)
                        .multilineTextAlignment(.leading)
                        .focused($penFocused)
                        .submitLabel(.done)
                        .onSubmit { submitAction() }
                        #if os(iOS)
                        .keyboardType(.numbersAndPunctuation)
                        #endif

                    HandDrawnUnderlineShape()
                        .stroke(Self.penInk.opacity(0.72), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        .frame(height: 3)
                }
                .frame(minWidth: 96, maxWidth: 150)

                Spacer(minLength: 4)

                Button {
                    submitAction()
                } label: {
                    Text(hadWrittenTotal ? "Correct" : "Write")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(parsedTotal != nil ? ScorePadPalette.paperTop : ScorePadPalette.inkMuted)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 40)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(parsedTotal != nil ? Self.penInk : ScorePadPalette.paperEdge.opacity(0.55))
                        )
                }
                .buttonStyle(TableControlButtonStyle(cornerRadius: 8))
                .disabled(parsedTotal == nil)

                Button {
                    HouseHaptics.light()
                    editMove = nil
                    total = ""
                    penFocused = false
                } label: {
                    Text("Cancel")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ScorePadPalette.inkMuted)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 40)
                }
                .buttonStyle(RoomRowPressStyle())
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(0.52))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Self.penInk.opacity(0.28), lineWidth: 1)
        )
    }
}

extension SeatViewSnapshot {
    var countingTiles: Bool {
        kind == .tiles && !finished && state["rules"]?["manual_count_aloud"]?.boolValue == true
    }
}

struct PreviousScores: View {
    let room: LiveHouseRoomState
    @State private var expandedMatchIDs: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let paperShape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        VStack(alignment: .leading, spacing: 10) {
            Text("Previous games")
                .font(.custom("IowanOldStyle-Bold", size: 19))
                .foregroundStyle(ScorePadPalette.inkHeader)

            HandDrawnUnderlineShape()
                .stroke(ScorePadPalette.headerRule, style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
                .frame(height: 3)

            ForEach(Array(room.history.reversed().enumerated()), id: \.element.id) { idx, match in
                if idx > 0 {
                    Rectangle()
                        .fill(ScorePadPalette.verticalRule.opacity(0.65))
                        .frame(height: 1)
                }
                let date = Date(timeIntervalSince1970: Double(match.finishedAt) / 1000)
                let heading = VStack(alignment: .leading, spacing: 3) {
                    Text("\(match.game.title) · \(date.formatted(.dateTime.weekday().month().day().year()))")
                        .font(.custom("IowanOldStyle-Bold", size: 16))
                        .foregroundStyle(ScorePadPalette.inkPrimary)
                    Text(match.participants.joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(ScorePadPalette.inkMuted)
                }
                .multilineTextAlignment(.leading)
                .padding(.vertical, 8)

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
                                    .foregroundStyle(ScorePadPalette.inkMuted)
                                    .accessibilityHidden(true)
                            }
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(RoomRowPressStyle())
                        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")

                        if isExpanded {
                            VStack(spacing: 9) {
                                ForEach(scores.indices, id: \.self) { index in
                                    let row = scores[index]
                                    HStack(spacing: 8) {
                                        Text(row.names.joined(separator: " & "))
                                            .font(.custom("IowanOldStyle-Roman", size: 15.5))
                                            .foregroundStyle(ScorePadPalette.inkPrimary)
                                        Spacer()
                                        if row.won == true {
                                            Text("Won")
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(ScorePadPalette.winnerCircleInk)
                                        }
                                        Text("\(row.score)")
                                            .font(.system(size: 16.5, weight: .bold, design: .rounded).monospacedDigit())
                                            .foregroundStyle(ScorePadPalette.inkPrimary)
                                            .padding(.horizontal, row.won == true ? 8 : 2)
                                            .padding(.vertical, row.won == true ? 2 : 0)
                                            .overlay {
                                                if row.won == true {
                                                    HandDrawnWinnerLoopShape()
                                                        .stroke(ScorePadPalette.winnerCircleInk, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                                                }
                                            }
                                    }
                                    .accessibilityElement(children: .combine)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(Color.white.opacity(0.46), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(ScorePadPalette.paperEdge.opacity(0.7), lineWidth: 0.9)
                            )
                            .padding(.bottom, 6)
                        }
                    }
                } else {
                    heading
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .background(
            LinearGradient(
                colors: [ScorePadPalette.paperTop, ScorePadPalette.paperBottom],
                startPoint: .top,
                endPoint: .bottom
            ),
            in: paperShape
        )
        .overlay(paperShape.strokeBorder(ScorePadPalette.paperEdge, lineWidth: 1.1))
        .shadow(color: Color.black.opacity(0.38), radius: 14, y: 6)
    }
}
