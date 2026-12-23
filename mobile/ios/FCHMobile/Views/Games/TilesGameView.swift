import SwiftUI
import FCHMobileCore

struct TilesGameView: View {
    @Environment(\.tableSeats) private var tableSeats
    @Environment(\.writableScoreSheet) private var openWritableSheet
    let snapshot: SeatViewSnapshot
    let state: TilesSeatState
    let seatID: String
    let presence: TablePresenceContext
    @Binding var fullBoard: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    let onAction: (JSONValue) -> Void

    @Environment(TableMenuExtras.self) private var menuExtras: TableMenuExtras?
    @Environment(TableToastCenter.self) private var toastCenter: TableToastCenter?

    private struct DraggedTile {
        let tile: TilesRackTileWire
        let position: CGPoint
        let size: CGFloat
    }

    @Namespace private var tileMotion
    @GestureState private var drag: DraggedTile?
    @GestureState private var slideOffset: CGSize = .zero
    @State private var boardBounds: CGRect = .zero
    @State private var pan: CGSize = .zero
    @State private var handoff: TilesHandoff?
    @State private var lastFrame: (version: UInt64, seats: [TilesSeatScore])?
    @State private var rackOrder: [UInt32?] = []
    @State private var selectedRackTileID: UInt32? = nil
    @State private var staged: [TilesPlacement] = []
    @State private var pendingBlankTarget: (tile: TilesRackTileWire, row: Int, col: Int)? = nil
    @State private var exchangeMode = false
    @State private var exchangeTileIDs: Set<UInt32> = []
    @State private var confirmingPass = false
    @State private var submittedVersion: UInt64? = nil
    @State private var showScoreSheet = false
    @State private var showBoardAfterFinish = false
    @State private var boardZoom: CGFloat = 1.0
    @GestureState private var pinchScale: CGFloat = 1.0
    @State private var visibleDictionaryCheckKey: String? = nil

    // SwiftUI computes the next body before onChange starts its handoff. Keep the arrow
    // on its current chair during that first layout, too.
    private var receivingMove: Bool {
        !reduceMotion && lastFrame != nil && lastFrame?.version != snapshot.version
    }

    private var seatScores: [TilesSeatScore] {
        TilesSeatScore.seats(snapshot: snapshot, state: state, localSeat: seatID, names: tableSeats)
    }

    private var isActionLocked: Bool {
        submittedVersion == snapshot.version
    }

    private var canInteractWithRack: Bool {
        guard !snapshot.finished, !isActionLocked else { return false }
        return exchangeMode ? state.legal.canExchange : state.legal.canPlayTiles
    }

    private var stagedTileIDs: Set<UInt32> {
        Set(staged.map(\.tile.id))
    }

    private var orderedRack: [TilesRackTileWire?] {
        let byID = Dictionary(uniqueKeysWithValues: state.myRack.map { ($0.id, $0) })
        let order = TilesRack.arrange(previous: rackOrder, ids: state.myRack.map(\.id), capacity: state.rules.rackSize)
        return order.map { id in id.flatMap { byID[$0] } }
    }

    private var dictionaryCheckKey: String? {
        guard let check = state.lastDictionaryCheck else { return nil }
        return "\(check.requestedBy)|\(check.word.uppercased())|\(check.valid)"
    }

    private var showingDictionaryCheckBar: Bool {
        !snapshot.finished
            && state.pendingChallenge == nil
            && state.lastDictionaryCheck != nil
            && visibleDictionaryCheckKey == dictionaryCheckKey
    }

    private var effectiveZoom: CGFloat {
        fullBoard ? 1 : min(2.0, max(1.0, boardZoom * pinchScale))
    }

    private func clearTransientSelection() {
        if selectedRackTileID != nil {
            selectedRackTileID = nil
        }
        if confirmingPass {
            confirmingPass = false
        }
        if visibleDictionaryCheckKey != nil {
            visibleDictionaryCheckKey = nil
        }
    }

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        clearTransientSelection()
                    }

                if snapshot.finished && !showBoardAfterFinish && handoff == nil {
                    tilesFinishedPadView(profile: profile)
                } else {
                    table(size: geo.size)
                }
                if let drag {
                    TilesLetter(
                        letter: drag.tile.letter, points: drag.tile.points, blank: drag.tile.isBlank,
                        size: drag.size, finish: .primed
                    )
                    .position(drag.position)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .coordinateSpace(name: "Tiles")
            .animation(reduceMotion || handoff != nil ? nil : .easeInOut(duration: 0.36), value: staged)
            .overlayPreferenceValue(TilesFlightAnchors.self) { anchors in
                if let current = handoff {
                    GeometryReader { proxy in
                        TilesInFlight(handoff: current, frames: anchors.mapValues { proxy[$0] }) {
                            if handoff?.id == current.id {
                                handoff = nil
                                postTilesToast()
                            }
                        }
                        .id(current.id)
                    }
                    .allowsHitTesting(false)
                }
            }
            .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in
                if handoff != nil { handoff = nil }
            })
            .onChange(of: geo.size) { _, _ in handoff = nil }
            .peekingPaperOverlay(isPresented: $showScoreSheet) {
                let built = MultiRoundPadBuilders.tilesWordPad(state: state, scores: snapshot.scores, seatID: seatID, isFinished: snapshot.finished, tableSeats: tableSeats)
                PaperScorePadView(
                    title: "",
                    subtitle: nil,
                    columns: built.columns,
                    rows: built.rows,
                    emptyPrompt: "Each word and running total will appear here as you play.",
                    compact: profile.isCompact,
                    showSpareLines: !snapshot.finished,
                    marginColumnWidth: 36
                )
            }
        }
        .task(id: submittedVersion) {
            guard submittedVersion != nil else { return }
            try? await Task.sleep(for: .milliseconds(1800))
            if !Task.isCancelled {
                submittedVersion = nil
            }
        }
        .task(id: dictionaryCheckKey) {
            guard let key = dictionaryCheckKey else { return }
            visibleDictionaryCheckKey = key
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled && visibleDictionaryCheckKey == key {
                visibleDictionaryCheckKey = nil
            }
        }
        .onChange(of: dictionaryCheckKey) { _, _ in
            postTilesToast()
        }
        .onChange(of: snapshot) { previous, next in
            lastFrame = (next.version, seatScores)
            if previous.version != next.version { submittedVersion = nil }
            syncMenuActions()
            guard !reduceMotion, previous.seat == next.seat, let prior = previous.tilesState() else {
                handoff = nil
                postTilesToast()
                return
            }
            // A score correction or network refresh can arrive while tiles are airborne.
            guard prior.moveNumber != state.moveNumber || prior.board != state.board ||
                  prior.returnedTiles != state.returnedTiles || prior.myRack != state.myRack else {
                postTilesToast()
                return
            }
            let seats = TilesSeatScore.seats(snapshot: previous, state: prior, localSeat: seatID, names: tableSeats)
            handoff = TilesHandoff(from: prior, to: state, scores: seats, staged: staged, localSeat: seatID)
            if handoff == nil { postTilesToast() }
        }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced { handoff = nil }
        }
        .onChange(of: state.legal.canExchange) { _, canEx in
            if !canEx && exchangeMode {
                exchangeMode = false
                exchangeTileIDs.removeAll()
            }
        }
        .onChange(of: fullBoard) { _, _ in
            handoff = nil
            boardZoom = 1
            pan = .zero
        }
        .onChange(of: state.moveNumber) { _, newMove in
            clearDraft()
            pan = .zero
            if newMove == 0 {
                showBoardAfterFinish = false
                boardZoom = 1.0
                fullBoard = false
            }
        }
        .onChange(of: state.currentTurn) { _, _ in
            clearDraft()
        }
        .onChange(of: state.legal.canPlayTiles) { _, canPlay in
            if !canPlay { clearDraft() }
        }
        .onChange(of: snapshot.finished) { _, finished in
            if finished {
                clearDraft()
                showScoreSheet = false
            } else {
                showBoardAfterFinish = false
            }
        }
        .onChange(of: state.myRack.map(\.id)) { _, newIDs in
            syncRackOrder(newIDs)
            clearDraft()
            syncMenuActions()
        }
        .onChange(of: staged.isEmpty) { _, _ in syncMenuActions() }
        .onChange(of: exchangeMode) { _, _ in syncMenuActions() }
        .onAppear {
            lastFrame = (snapshot.version, seatScores)
            syncRackOrder(state.myRack.map(\.id))
            if !snapshot.finished {
                showBoardAfterFinish = false
            }
            syncMenuActions()
            postTilesToast()
        }
        .onDisappear {
            menuExtras?.gameActions = []
        }
        .sheet(isPresented: Binding(
            get: { pendingBlankTarget != nil },
            set: { if !$0 { pendingBlankTarget = nil } }
        )) {
            blankLetterPickerSheet
        }
    }

    private func scores(_ layout: TilesLayout, seats subset: [TilesSeatScore]? = nil, columnsOverride: Int? = nil) -> some View {
        let all = handoff?.seats ?? (receivingMove ? lastFrame?.seats : nil) ?? seatScores
        return TilesScoreRow(
            seats: subset ?? all,
            presence: presence,
            width: layout.scoreWidth,
            short: layout.short,
            cameraSize: layout.cameraSize,
            columnsOverride: columnsOverride
        ) {
            HouseHaptics.light()
            if let openWritableSheet { openWritableSheet.wrappedValue = true }
            else { showScoreSheet = true }
        }
    }

    private func hasFloatingCommitControls(draft: TilesDraft) -> Bool {
        if snapshot.finished { return true }
        if exchangeMode || confirmingPass || !staged.isEmpty { return true }
        if state.pendingChallenge != nil && (state.legal.canChallenge || state.legal.canAccept) { return true }
        return false
    }

    @ViewBuilder
    private func table(size: CGSize) -> some View {
        let layout = TilesLayout(size: size, seats: state.seats.count, live: !presence.isSolo, full: fullBoard)
        let viewport = TilesViewport(layout: layout, state: state, pan: pan, zoom: effectiveZoom)
        let draft = TilesDraft(staged, board: state.board)
        let showControls = hasFloatingCommitControls(draft: draft) && handoff == nil && !receivingMove
        let shelf = Group {
            if !snapshot.finished || handoff != nil { rack(layout, viewport: viewport) }
        }
        Group {
            if layout.winged {
                let allSeats = handoff?.seats ?? (receivingMove ? lastFrame?.seats : nil) ?? seatScores
                let split = (allSeats.count + 1) / 2
                let leftSeats = Array(allSeats.prefix(split))
                let rightSeats = Array(allSeats.dropFirst(split))
                HStack(alignment: .center, spacing: 18) {
                    scores(layout, seats: leftSeats, columnsOverride: 1)
                        .frame(width: layout.cameraSize.width)
                    VStack(spacing: 0) {
                        board(viewport, padding: layout.padding, draft: draft)
                        shelf.padding(.top, layout.shelfGap)
                    }
                    scores(layout, seats: rightSeats, columnsOverride: 1)
                        .frame(width: layout.cameraSize.width)
                }
            } else if layout.sideBySide {
                HStack(spacing: 12) {
                    board(viewport, padding: layout.padding, draft: draft)
                    VStack(spacing: layout.shelfGap) {
                        scores(layout)
                        shelf
                    }
                }
            } else {
                VStack(spacing: 0) {
                    scores(layout).padding(.bottom, layout.short ? 6 : 10)
                    board(viewport, padding: layout.padding, draft: draft)
                    shelf.padding(.top, layout.shelfGap)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            if showControls {
                playControls(layout, draft: draft)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color(red: 9.0 / 255.0, green: 34.0 / 255.0, blue: 29.0 / 255.0).opacity(0.92), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
                    .shadow(color: .black.opacity(0.42), radius: 12, y: 4)
                    .padding(.bottom, 10)
                    .transaction { $0.animation = nil }
            }
        }
    }

    private func board(_ viewport: TilesViewport, padding: CGFloat, draft: TilesDraft) -> some View {
        let frame = RoundedRectangle(cornerRadius: 3)
        let magnify = MagnificationGesture()
            .updating($pinchScale) { value, state, _ in
                state = value
            }
            .onEnded { value in
                let next = boardZoom * value
                if fullBoard && next > 1.1 {
                    fullBoard = false
                } else if !fullBoard && next < 0.9 {
                    fullBoard = true
                } else if !fullBoard {
                    boardZoom = min(2, max(1, next))
                    pan = .zero
                }
            }
        let slide = DragGesture(minimumDistance: 6)
            .updating($slideOffset) { value, delta, _ in delta = value.translation }
            .onEnded { value in
                moveWindow(viewport, by: value.translation, snap: true)
            }
        let side = viewport.cell
        let start = offsetOrigin(viewport, by: slideOffset)
        return ZStack(alignment: .topLeading) {
            TilesCrossword(board: state.board, cell: side)
            ForEach(state.board, id: \.first?.row) { row in
                ForEach(row) { cell in
                    boardCell(cell, side: side, crossing: selectedRackTileID == nil ? draft.crossings[cell.id] : nil)
                        .position(x: (CGFloat(cell.col) + 0.5) * side, y: (CGFloat(cell.row) + 0.5) * side)
                        .accessibilityHidden(!viewport.includes(row: cell.row, col: cell.col))
                }
            }
        }
        .frame(width: side * 15, height: side * 15)
        .offset(x: -start.x * side, y: -start.y * side)
        .frame(width: viewport.size.width, height: viewport.size.height, alignment: .topLeading)
        .clipShape(frame)
        .overlay {
            frame.strokeBorder(Color.tiles(0x281406).opacity(0.50), lineWidth: 2)
                .blur(radius: 2).offset(y: 1).clipShape(frame).allowsHitTesting(false)
        }
        .overlay { frame.stroke(Color.tiles(0x633a21), lineWidth: 2).allowsHitTesting(false) }
        .contentShape(Rectangle())
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("Tiles")) } action: { boardBounds = $0 }
        .simultaneousGesture(slide, including: fullBoard ? .subviews : .all)
        .simultaneousGesture(magnify)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(fullBoard ? "Whole board" : "Board, drag to pan")
        .accessibilityScrollAction { edge in
            switch edge {
            case .top: moveWindow(viewport, by: CGSize(width: 0, height: side * 3))
            case .bottom: moveWindow(viewport, by: CGSize(width: 0, height: -side * 3))
            case .leading: moveWindow(viewport, by: CGSize(width: side * 3, height: 0))
            case .trailing: moveWindow(viewport, by: CGSize(width: -side * 3, height: 0))
            }
        }
        .padding(padding)
        .background { TilesWoodFrame(rack: false) }
    }

    private func offsetOrigin(_ viewport: TilesViewport, by shift: CGSize) -> CGPoint {
        let x = viewport.origin.x - shift.width / viewport.cell
        let y = viewport.origin.y - shift.height / viewport.cell
        return CGPoint(
            x: max(0, min(15 - viewport.size.width / viewport.cell, x)),
            y: max(0, min(15 - viewport.size.height / viewport.cell, y))
        )
    }

    private func moveWindow(_ viewport: TilesViewport, by shift: CGSize, snap: Bool = false) {
        let start = offsetOrigin(viewport, by: shift)
        pan.width += viewport.origin.x - (snap ? start.x.rounded() : start.x)
        pan.height += viewport.origin.y - (snap ? start.y.rounded() : start.y)
    }

    private func bonusAccessibilityName(_ bonus: TilesBonusSquareWire) -> String {
        switch bonus {
        case .none: return ""
        case .start: return "Center star, double word"
        case .dl: return "Double letter"
        case .tl: return "Triple letter"
        case .dw: return "Double word"
        case .tw: return "Triple word"
        }
    }

    private func boardCellAccessibilityLabel(
        cell: TilesBoardCellWire?,
        draft: TilesPlacement?,
        returned: TilesReturnedTileWire?,
        row: Int,
        col: Int,
        bonus: TilesBonusSquareWire
    ) -> String {
        let coord = "Row \(row + 1), Column \(col + 1)"
        let bonusText = bonusAccessibilityName(bonus)
        if let placed = cell?.tile {
            let tileDesc = placed.isBlank
                ? "Blank \(placed.letter.uppercased()), 0 points"
                : "\(placed.letter.uppercased()), \(placed.points) \(placed.points == 1 ? "point" : "points")"
            let latest = placed.moveNumber == state.moveNumber
            return latest && !bonusText.isEmpty ? "\(tileDesc), \(coord), \(bonusText)" : "\(tileDesc), \(coord)"
        }
        if let draft {
            let tileDesc = draft.tile.isBlank
                ? "Staged blank \(draft.assignedLetter.uppercased())"
                : "Staged \(draft.assignedLetter.uppercased()), \(draft.tile.points) points"
            return bonusText.isEmpty ? "\(tileDesc), \(coord)" : "\(tileDesc), \(coord), \(bonusText)"
        }
        let square = bonusText.isEmpty ? coord : "\(coord), \(bonusText)"
        if let returned {
            let letter = returned.isBlank ? "blank as \(returned.letter)" : returned.letter
            return "\(square), empty, returned \(letter)"
        }
        return square
    }

    private func boardCell(_ cell: TilesBoardCellWire, side: CGFloat, crossing: [TilesPlacement]?) -> some View {
        let draft = staged.first { $0.row == cell.row && $0.col == cell.col }
        let trace = selectedRackTileID == nil && staged.isEmpty && drag == nil
            ? state.returnedTiles.first { $0.row == cell.row && $0.col == cell.col } : nil
        let canPlace = cell.tile == nil && selectedRackTileID != nil
        let canAct = canInteractWithRack && !exchangeMode && (canPlace || draft != nil || crossing != nil)
        let label = boardCellAccessibilityLabel(
            cell: cell, draft: draft, returned: trace, row: cell.row, col: cell.col, bonus: cell.bonus
        )
        let face = ZStack {
            Color.clear
            if handoff?.concealed.contains(.cell(cell.id)) == true {
                Color.clear.anchorPreference(key: TilesFlightAnchors.self, value: .bounds) { [.cell(cell.id): $0] }
            } else if let tile = cell.tile {
                let latest = tile.moveNumber == state.moveNumber && state.pendingChallenge == nil
                TilesLetter(
                    letter: tile.letter, points: tile.points, blank: tile.isBlank, size: side,
                    finish: latest ? .fresh : .normal,
                    bonus: cell.bonus != .start && (latest || state.pendingChallenge?.moveNumber == tile.moveNumber) ? cell.bonus : .none
                )
                if crossing != nil {
                    RoundedRectangle(cornerRadius: side * 0.11)
                        .strokeBorder(Color.tiles(0xffc751), lineWidth: 2.5)
                        .shadow(color: Color.tiles(0x614421), radius: 1)
                }
            } else if let draft {
                TilesLetter(
                    letter: draft.assignedLetter, points: draft.tile.points, blank: draft.tile.isBlank,
                    size: side, finish: .staged, bonus: cell.bonus
                )
                .matchedGeometryEffect(id: draft.tile.id, in: tileMotion)
                .transition(.identity)
            } else if let trace {
                returnedLetter(trace, bonus: cell.bonus, size: side)
            }
        }
        .frame(width: side, height: side)
        .contentShape(Rectangle())

        return Group {
            if canAct {
                Button {
                    if let crossing {
                        HouseHaptics.selection()
                        staged = crossing
                    } else {
                        handleBoardCellTap(row: cell.row, col: cell.col, draft: draft)
                    }
                } label: { face }
                .buttonStyle(DirectTableButtonStyle())
                .accessibilityLabel(label)
                .accessibilityHint(crossing != nil ? "Move the word to this letter" : draft == nil ? "Place the selected tile" : "Lift this tile")
            } else {
                face.accessibilityElement(children: .ignore).accessibilityLabel(label)
            }
        }
    }

    private func returnedLetter(_ tile: TilesReturnedTileWire, bonus: TilesBonusSquareWire, size: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.13)
        return shape.fill(bonus.background(dark: scheme == .dark))
            .overlay {
                shape.strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                Text(tile.letter)
                    .font(tile.isBlank ? .custom("Georgia-BoldItalic", fixedSize: size * 0.54) : .system(size: size * 0.54, weight: .bold))
            }
            .overlay(alignment: .bottomTrailing) {
                if tile.isBlank {
                    Text("0").font(.system(size: size * 0.235, weight: .bold)).padding(size * 0.06)
                }
            }
            .foregroundStyle(bonus.ink.opacity(0.82))
            .padding(1)
    }

    private func rack(_ layout: TilesLayout, viewport: TilesViewport) -> some View {
        let order = orderedRack
        let slots = order.count
        let side = max(1, (layout.rackWidth - 10 - 3 * CGFloat(slots - 1)) / CGFloat(max(1, slots)))
        return HStack(spacing: layout.bagGap) {
            HStack(spacing: 3) {
                ForEach(0..<slots, id: \.self) { index in
                    RoundedRectangle(cornerRadius: side * 0.12)
                        .fill(Color.tiles(0x361802).opacity(0.21))
                        .frame(width: side, height: side)
                        .overlay {
                            if let tile = order[index], !stagedTileIDs.contains(tile.id) {
                                rackTile(tile, size: side, viewport: viewport)
                                    .opacity(handoff?.concealed.contains(.slot(tile.id)) == true ? 0 : 1)
                                    .anchorPreference(key: TilesFlightAnchors.self, value: .bounds) { [.slot(tile.id): $0] }
                            }
                        }
                        .zIndex(selectedRackTileID != nil && selectedRackTileID == order[index]?.id ? 1 : 0)
                }
            }
            .padding(.horizontal, 5).padding(.top, 4).padding(.bottom, 8)
            .background { TilesWoodFrame(rack: true) }
            TilesBag(count: handoff?.previousBagCount ?? state.bagCount, width: layout.bagWidth)
                .anchorPreference(key: TilesFlightAnchors.self, value: .bounds) { [.bag: $0] }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: selectedRackTileID)
    }

    @ViewBuilder
    private func rackTile(_ tile: TilesRackTileWire, size: CGFloat, viewport: TilesViewport) -> some View {
        let lifted = exchangeMode ? exchangeTileIDs.contains(tile.id) : selectedRackTileID == tile.id
        let label = tile.letter.map { "\($0.uppercased()), \(tile.points) \(tile.points == 1 ? "point" : "points")" } ?? "Blank tile"
        let face = TilesLetter(
            letter: tile.letter, points: tile.points, blank: tile.isBlank, size: size,
            finish: lifted ? .primed : .normal, onRack: true
        )
        .rotationEffect(.degrees(lifted && !reduceMotion ? -3 : 0))
        .offset(y: lifted ? -size * 0.19 : 0)
        .matchedGeometryEffect(id: tile.id, in: tileMotion)
        .transition(.identity)
        .opacity(drag?.tile.id == tile.id ? 0 : 1)
        .contentShape(Rectangle())
        if canInteractWithRack {
            Button {
                HouseHaptics.selection()
                confirmingPass = false
                if exchangeMode {
                    if exchangeTileIDs.contains(tile.id) { exchangeTileIDs.remove(tile.id) }
                    else { exchangeTileIDs.insert(tile.id) }
                } else {
                    selectedRackTileID = lifted ? nil : tile.id
                }
            } label: { face }
            .buttonStyle(DirectTableButtonStyle())
            .simultaneousGesture(dragTile(tile, side: size, viewport: viewport), including: exchangeMode ? .subviews : .all)
            .accessibilityLabel(label)
            .accessibilityAddTraits(lifted ? .isSelected : [])
        } else {
            face.accessibilityElement(children: .ignore).accessibilityLabel(label)
        }
    }

    private func dragTile(_ tile: TilesRackTileWire, side: CGFloat, viewport: TilesViewport) -> some Gesture {
        DragGesture(minimumDistance: 7, coordinateSpace: .named("Tiles"))
            .updating($drag) { value, current, _ in
                guard !exchangeMode else { return }
                current = DraggedTile(tile: tile, position: value.location, size: side)
            }
            .onEnded { value in
                guard canInteractWithRack, !exchangeMode else { return }
                let point = CGPoint(x: value.location.x - boardBounds.minX, y: value.location.y - boardBounds.minY)
                guard let (row, col) = viewport.coordinate(at: point),
                      state.board.indices.contains(row), state.board[row].indices.contains(col),
                      state.board[row][col].tile == nil,
                      !staged.contains(where: { $0.row == row && $0.col == col }) else { return }
                selectedRackTileID = tile.id
                handleBoardCellTap(row: row, col: col, draft: nil)
            }
    }

    private func playControls(_ layout: TilesLayout, draft: TilesDraft) -> some View {
        let narrow = layout.controlsWidth < 420
        let tight = layout.short
        return VStack(spacing: tight ? 6 : 8) {
            if !snapshot.finished, selectedRackTileID == nil, draft.crossings.count == 1,
               let (id, shifted) = draft.crossings.first, let letter = state.board[id / 15][id % 15].tile?.letter {
                Button {
                    HouseHaptics.selection()
                    staged = shifted
                } label: {
                    Text("Use the other \(letter)")
                        .font(.system(size: tight ? 14.5 : 16, weight: .semibold))
                        .underline().foregroundStyle(Color.tiles(0xffdf98))
                        .padding(.horizontal, 10).frame(minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(FeltChromePressStyle())
                .disabled(isActionLocked)
                .accessibilityHint("Moves \(draft.text) to row \(id / 15 + 1), column \(id % 15 + 1)")
            }
            HStack(spacing: narrow ? 8 : 12) {
                actionButtons(narrow: narrow, draft: draft)
            }
            .buttonStyle(TilesActionStyle(narrow: narrow))
            .disabled(isActionLocked)
            .frame(minHeight: 44)
        }
    }

    private func postTilesToast() {
        guard !snapshot.finished else { return }
        if showingDictionaryCheckBar, let check = state.lastDictionaryCheck, let key = dictionaryCheckKey {
            let requester = tableSeats.displayName(check.requestedBy, selfSeatID: seatID)
            toastCenter?.post(
                key: "tiles:dict:\(key)",
                title: "\(requester) checked \(check.word.uppercased())",
                detail: check.valid ? "In the dictionary" : "Not in the dictionary",
                tone: check.valid ? .info : .warning,
                duration: 5.0
            )
            return
        }
        let summary = TilesPlaySummary(state: state, counting: snapshot.countingTiles) {
            tableSeats.displayName($0, selfSeatID: seatID)
        }
        if let pending = state.pendingChallenge {
            let words = pending.words.map(\.word).joined(separator: ", ")
            let detail = pending.wouldEndGame
                ? "Would end the game"
                : (snapshot.countingTiles ? nil : "\(pending.totalPoints) \(pending.totalPoints == 1 ? "pt" : "pts")")
            toastCenter?.post(
                key: "tiles:pending:\(pending.moveNumber):\(words)",
                title: "\(tableSeats.displayName(pending.playedBy, selfSeatID: seatID)) played \(words)",
                detail: detail,
                duration: 5.0
            )
            return
        }
        if let lookup = state.lastChallengeLookup, !lookup.words.isEmpty {
            let valid = lookup.outcome == "valid_play"
            let words = lookup.words.filter { valid || !$0.valid }.map(\.word).joined(separator: ", ")
            let detail = summary.detail ?? summary.points.map { $0 == 1 ? "1 pt" : "\($0) pts" }
            toastCenter?.post(
                key: "tiles:\(valid ? "move" : "reject"):\(lookup.moveNumber):\(words)",
                title: summary.title.trimmingCharacters(in: CharacterSet(charactersIn: ".")),
                detail: detail?.trimmingCharacters(in: CharacterSet(charactersIn: ".")),
                tone: valid ? .info : .warning,
                duration: valid ? 4.5 : 5.5
            )
            return
        }
        if openWritableSheet != nil,
           snapshot.legalActions["can_record_score"]?.boolValue == true,
           let entry = state.scoreHistory.last, entry.writtenTotal == nil {
            toastCenter?.post(
                key: "tiles:write:\(state.moveNumber)",
                title: "Tap scores to write total",
                duration: 4.5
            )
            return
        }
        if state.board.joined().allSatisfy({ $0.tile == nil }) {
            toastCenter?.post(
                key: "tiles:start:\(state.legal.canPlayTiles ? "me" : "them")",
                title: state.legal.canPlayTiles ? "Start on the star" : "First word goes on the star",
                duration: 4.0
            )
        }
    }

    private func syncMenuActions() {
        guard !snapshot.finished else {
            menuExtras?.gameActions = []
            return
        }
        var actions: [TableMenuAction] = []
        if state.myRack.count > 1 {
            actions.append(TableMenuAction(
                id: "tiles.shuffle",
                title: "Shuffle rack",
                icon: "shuffle"
            ) {
                HouseHaptics.light()
                shuffleRack()
            })
        }
        if state.legal.canPlayTiles && state.legal.canExchange && staged.isEmpty && !exchangeMode {
            actions.append(TableMenuAction(
                id: "tiles.swap",
                title: "Swap tiles",
                icon: "arrow.left.arrow.right",
                detail: "Uses your turn"
            ) {
                HouseHaptics.light()
                selectedRackTileID = nil
                exchangeMode = true
                toastCenter?.post(
                    key: "tiles:swap:\(UUID().uuidString)",
                    title: "Tap tiles to swap",
                    detail: "Swapping uses your turn",
                    duration: 4.0
                )
            })
        }
        if state.legal.canPass {
            actions.append(TableMenuAction(
                id: "tiles.pass",
                title: "Pass turn",
                icon: "forward.end",
                detail: "Skip this turn",
                confirmTitle: "Pass this turn?",
                confirmActionLabel: "Pass turn"
            ) {
                HouseHaptics.medium()
                submittedVersion = snapshot.version
                clearDraft()
                onAction(["action": "pass"])
            })
        }
        menuExtras?.gameActions = actions
    }

    @ViewBuilder
    private func actionButtons(narrow: Bool, draft: TilesDraft) -> some View {
        let primary = TilesActionStyle(primary: true, narrow: narrow)
        if snapshot.finished {
            Button("Back to scores") { showBoardAfterFinish = false }
            if let restart = menuExtras?.onStartNewGame {
                Button("Play again") {
                    HouseHaptics.medium()
                    showBoardAfterFinish = false
                    restart()
                }.buttonStyle(primary)
            }
        } else if exchangeMode {
            Button("Cancel") {
                exchangeMode = false
                exchangeTileIDs.removeAll()
            }
            Button("Swap \(exchangeTileIDs.count)") {
                HouseHaptics.medium()
                submittedVersion = snapshot.version
                onAction(["action": "exchange", "tile_ids": .array(exchangeTileIDs.sorted().map { .from($0) })])
            }
            .buttonStyle(primary)
            .disabled(exchangeTileIDs.isEmpty)
        } else if confirmingPass {
            Button("Cancel") { confirmingPass = false }
            Button("Confirm pass") {
                HouseHaptics.medium()
                submittedVersion = snapshot.version
                confirmingPass = false
                onAction(["action": "pass"])
            }.buttonStyle(primary)
        } else if !staged.isEmpty {
            Button("Recall") {
                HouseHaptics.light()
                clearDraft()
            }
            Button(draft.text.isEmpty ? "Play word" : "Play \(draft.text)") { submitStagedWord() }
                .buttonStyle(primary)
                .disabled(!state.legal.canPlayTiles)
        } else if let pending = state.pendingChallenge, state.legal.canChallenge || state.legal.canAccept {
            let wordStr = pending.words.map(\.word).joined(separator: ", ")
            if state.legal.canChallenge {
                Button(wordStr.isEmpty ? "Challenge" : "Challenge \(wordStr)") {
                    HouseHaptics.warning()
                    submittedVersion = snapshot.version
                    onAction(["action": "challenge"])
                }
            }
            if state.legal.canAccept {
                Button("Accept") {
                    HouseHaptics.medium()
                    submittedVersion = snapshot.version
                    onAction(["action": "accept"])
                }.buttonStyle(primary)
            }
        }
    }

    // MARK: - Board & Rack Interaction Helpers

    private func handleBoardCellTap(row: Int, col: Int, draft: TilesPlacement?) {
        if let draft {
            HouseHaptics.light()
            confirmingPass = false
            staged.removeAll(where: { $0.tile.id == draft.tile.id })
            selectedRackTileID = draft.tile.id
            return
        }
        guard state.legal.canPlayTiles, !exchangeMode, !snapshot.finished else { return }
        guard let selectedID = selectedRackTileID,
              let tile = state.myRack.first(where: { $0.id == selectedID })
        else { return }

        confirmingPass = false
        if tile.isBlank {
            pendingBlankTarget = (tile: tile, row: row, col: col)
        } else {
            HouseHaptics.light()
            staged.append(TilesPlacement(tile: tile, row: row, col: col, assignedLetter: tile.letter ?? "A"))
            selectedRackTileID = nil
        }
    }

    private func submitStagedWord() {
        guard !staged.isEmpty, !isActionLocked else { return }
        HouseHaptics.medium()
        submittedVersion = snapshot.version
        confirmingPass = false
        let placementsJSON: [JSONValue] = staged.map { item in
            var obj: [String: JSONValue] = [
                "tile_id": .from(item.tile.id),
                "row": .from(item.row),
                "col": .from(item.col),
            ]
            if item.tile.isBlank {
                obj["assigned_letter"] = .string(item.assignedLetter.uppercased())
            }
            return .object(obj)
        }
        onAction([
            "action": "play_tiles",
            "placements": .array(placementsJSON),
        ])
    }

    private func syncRackOrder(_ ids: [UInt32]) {
        rackOrder = TilesRack.arrange(previous: rackOrder, ids: ids, capacity: state.rules.rackSize)
    }

    private func clearDraft() {
        staged.removeAll()
        selectedRackTileID = nil
        pendingBlankTarget = nil
        exchangeTileIDs.removeAll()
        exchangeMode = false
        confirmingPass = false
    }

    private func shuffleRack() {
        let shuffled = rackOrder.compactMap { $0 }.shuffled()
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.32)) {
            rackOrder = TilesRack.arrange(previous: [], ids: shuffled, capacity: state.rules.rackSize)
        }
    }

    private var blankLetterPickerSheet: some View {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init)
        let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: 6)
        let woodTileFill = Color(red: 0.94, green: 0.89, blue: 0.78)
        let woodTileBorder = Color(red: 0.45, green: 0.34, blue: 0.22).opacity(0.65)
        return RoomSheet(title: "Blank Letter", action: "Cancel", onFinish: { pendingBlankTarget = nil }) {
            Text("Choose which letter this blank tile stands for.")
                .font(.subheadline)
                .foregroundStyle(Room.muted)
                .padding(.top, 16)
                .padding(.bottom, 14)
            LazyVGrid(columns: cols, spacing: 8) {
                ForEach(letters, id: \.self) { ch in
                    Button {
                        if let target = pendingBlankTarget {
                            HouseHaptics.medium()
                            staged.append(TilesPlacement(tile: target.tile, row: target.row, col: target.col, assignedLetter: ch))
                            selectedRackTileID = nil
                            pendingBlankTarget = nil
                        }
                    } label: {
                        Text(ch)
                            .font(.title3.weight(.black))
                            .foregroundStyle(HousePalette.cardCrimson)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(woodTileFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(woodTileBorder, lineWidth: 1.2)
                            )
                            .shadow(color: Color.black.opacity(0.14), radius: 2, y: 1)
                            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(DirectTableButtonStyle())
                    .accessibilityLabel("Assign blank as \(ch)")
                }
            }
            .padding(.bottom, 8)
        }
    }

    private func tilesFinishedPadView(profile: TableLayoutProfile) -> some View {
        let built = MultiRoundPadBuilders.tilesWordPad(state: state, scores: snapshot.scores, seatID: seatID, isFinished: true, tableSeats: tableSeats)
        return ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                TilesScoreRow(
                    seats: seatScores,
                    presence: presence,
                    width: profile.isCompact ? 340 : 480,
                    short: true
                ) {}

                let maxScore = seatScores.map(\.total).max() ?? 0
                let winnerNames = seatScores.filter { $0.total == maxScore }.map(\.name)
                let winnerHeadline = (winnerNames.count > 1 && winnerNames.count == seatScores.count)
                    ? "Match tied · \(maxScore)"
                    : "\(winnerNames.joined(separator: " & ")) won · \(maxScore)"

                Text(winnerHeadline)
                    .font(.custom("Georgia-Bold", size: profile.isCompact ? 22 : 26))
                    .foregroundStyle(Color(red: 255.0 / 255.0, green: 218.0 / 255.0, blue: 139.0 / 255.0))
                    .shadow(color: Color.black.opacity(0.38), radius: 3, y: 1)
                    .multilineTextAlignment(.center)

                PaperScorePadView(
                    title: "",
                    subtitle: nil,
                    columns: built.columns,
                    rows: built.rows,
                    emptyPrompt: "No words played.",
                    compact: profile.isCompact,
                    showSpareLines: false,
                    marginColumnWidth: 36
                )

                // Render endgame rack adjustments cleanly!
                if !state.endgameAdjustments.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Leftover Rack Adjustments")
                            .font(.system(size: profile.isCompact ? 14 : 15.5, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)

                        ForEach(Array(state.endgameAdjustments.enumerated()), id: \.offset) { _, adj in
                            let name = tableSeats.displayName(adj.seat, selfSeatID: seatID)
                            let deltaText = adj.scoreDelta >= 0 ? "+\(adj.scoreDelta)" : "\(adj.scoreDelta)"
                            HStack(spacing: 8) {
                                Text(name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(HousePalette.textPrimary)
                                Spacer(minLength: 4)
                                Text(adj.remainingPoints == 0 ? "Empty rack" : "\(adj.remainingPoints) pts left")
                                    .font(.caption.weight(.medium).monospacedDigit())
                                    .foregroundStyle(HousePalette.textSecondary)
                                Text(deltaText)
                                    .font(.subheadline.weight(.black).monospacedDigit())
                                    .foregroundStyle(adj.scoreDelta >= 0 ? CardHandTone.feltMint : HousePalette.alertCoral)
                                    .frame(minWidth: 40, alignment: .trailing)
                            }
                        }
                    }
                    .padding(12)
                    .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(HousePalette.chromeHairline, lineWidth: 1))
                }

                HStack(spacing: 10) {
                    Button("Inspect Final Board") {
                        HouseHaptics.light()
                        showBoardAfterFinish = true
                    }
                    .buttonStyle(FeltRaisedButtonStyle())

                    if let restart = menuExtras?.onStartNewGame {
                        Button("Play again") { HouseHaptics.medium(); restart() }
                            .buttonStyle(InvitationButton())
                            .frame(maxWidth: 200)
                    }
                }

                WhileWeVisitView(compact: true)
                    .padding(.top, 4)
            }
            .frame(maxWidth: 560)
            .padding(profile.isWide ? 22 : 14)
        }
    }
}

struct TileWordLookup: View {
    let state: TilesSeatState
    let name: (String) -> String
    let onAction: (JSONValue) -> Void
    @State private var lookupWordInput = ""
    @Environment(\.dismiss) private var dismiss

    private func submitDictionaryLookup() {
        let cleaned = lookupWordInput.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard cleaned.count >= 2 else { return }
        HouseHaptics.light()
        onAction(["action": "lookup_word", "word": .string(cleaned)])
        lookupWordInput = ""
    }

    var body: some View {
        let cleanedInput = lookupWordInput.trimmingCharacters(in: .whitespacesAndNewlines)
        return RoomSheet(title: "Check a word") {
            VStack(alignment: .leading, spacing: 16) {
                if state.legal.canLookupWord {
                    TextField(
                        "",
                        text: $lookupWordInput,
                        prompt: Text("Type a word").foregroundStyle(Room.muted)
                    )
                    .font(.system(size: 18, weight: .semibold, design: .serif))
                    .foregroundStyle(Room.ink)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Room.ground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Room.rule, lineWidth: 1)
                    )
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.characters)
                    #endif
                    .submitLabel(.search)
                    .onSubmit {
                        submitDictionaryLookup()
                    }

                    Button("Check Word") {
                        submitDictionaryLookup()
                    }
                    .buttonStyle(RoomButton(expanded: true))
                    .disabled(cleanedInput.count < 2)
                } else if let pending = state.pendingChallenge {
                    let words = pending.words.map(\.word).joined(separator: ", ")
                    VStack(alignment: .leading, spacing: 10) {
                        Text("\(name(pending.playedBy)) played \(words)")
                            .font(.system(size: 18, weight: .bold, design: .serif))
                            .foregroundStyle(Room.ink)
                        Text("Challenge checks the played word directly against the table dictionary.")
                            .font(.subheadline)
                            .foregroundStyle(Room.muted)

                        if state.legal.canChallenge {
                            Button("Challenge & Check \(words)") {
                                HouseHaptics.medium()
                                onAction(["action": "challenge"])
                                dismiss()
                            }
                            .buttonStyle(RoomButton(expanded: true))
                        }
                    }
                }

                if let check = state.lastDictionaryCheck {
                    RoomLine()
                    HStack(spacing: 8) {
                        Text(check.word.uppercased())
                            .font(.system(size: 20, weight: .bold, design: .serif))
                            .foregroundStyle(Room.ink)
                        Text("·")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(Room.muted)
                        Text(check.valid ? "Valid" : "Not in dictionary")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(check.valid ? Room.accent : Room.warning)
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 4)
                }
            }
            .padding(.top, 20)
        }
    }
}
