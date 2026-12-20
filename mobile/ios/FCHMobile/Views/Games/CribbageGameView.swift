import SwiftUI
import FCHMobileCore

/// 100%-native SwiftUI Cribbage table for Family Card House (2, 3, or 4 players).
/// Seats opponents around a walnut dual-peg 121 board with small video presence frames,
/// tactile crib discard slots, a circular 31 running-count dial, and responsive layouts
/// across iPhone Portrait, iPad Portrait, and iPad Landscape.
struct CribbageGameView: View {
    let snapshot: SeatViewSnapshot
    let state: CribbageSeatState
    let seatID: String
    let isSolo: Bool
    var presence: TablePresenceContext = .solo
    let prefs: PersonalPrefs
    let onAction: (JSONValue) -> Void

    @State private var selectedDiscardIDs: [UInt32] = []
    @State private var claimedPoints: Int = 0

    // MARK: - Derived Helpers

    private var targetScore: Int {
        max(10, state.rules.targetScore)
    }

    private var skunkThreshold: Int {
        targetScore >= 91 ? (targetScore - 30) : (targetScore / 2)
    }

    private var isMyTurnToPeg: Bool {
        snapshot.phase == "pegging" && snapshot.activeSeats.contains(seatID)
    }

    private var playableIDSet: Set<UInt32> {
        Set(state.legal.playableCardIDs)
    }

    private var opponentSeats: [String] {
        guard !state.seats.isEmpty else { return [] }
        if let idx = state.seats.firstIndex(of: seatID) {
            return (1..<state.seats.count).map { state.seats[(idx + $0) % state.seats.count] }
        }
        return state.seats.filter { $0 != seatID }
    }

    private var orderedTracks: [CribbagePegTrackWire] {
        let mine = state.tracks.filter { trackIsMine($0) }
        let others = state.tracks.filter { !trackIsMine($0) }
        return mine + others
    }

    private var myScore: Int {
        state.tracks.first(where: { trackIsMine($0) })?.frontPeg ?? (snapshot.scores[seatID] ?? 0)
    }

    private func displayName(for seat: String) -> String {
        seat == seatID ? "You" : seat
    }

    private func possessiveName(for seat: String) -> String {
        seat == seatID ? "Your" : "\(seat)’s"
    }

    private func trackLabel(for track: CribbagePegTrackWire) -> String {
        if track.members.count == 1, let only = track.members.first {
            return displayName(for: only)
        }
        return track.members.map { displayName(for: $0) }.joined(separator: " & ")
    }

    private func trackIsMine(_ track: CribbagePegTrackWire) -> Bool {
        track.members.contains(seatID)
    }

    private var twoPlayerBoardTracks: [CribbagePegTrackWire] {
        guard orderedTracks.count == 2 else { return orderedTracks }
        // Place opponent on the top lane (directly below their seat) and you on the bottom lane.
        return [orderedTracks[1], orderedTracks[0]]
    }

    private func pegColor(for track: CribbagePegTrackWire) -> Color {
        if trackIsMine(track) {
            return HousePalette.brass
        }
        let nonMine = state.tracks.filter { !trackIsMine($0) }
        if let idx = nonMine.firstIndex(where: { $0.id == track.id }), idx >= 1 {
            return Color(red: 125.0 / 255.0, green: 198.0 / 255.0, blue: 226.0 / 255.0)
        }
        return HousePalette.alertCoral
    }

    private func pegColor(forSeat seat: String) -> Color {
        if let track = state.tracks.first(where: { $0.members.contains(seat) }) {
            return pegColor(for: track)
        }
        return HousePalette.alertCoral
    }

    private func score(forSeat seat: String) -> Int {
        state.tracks.first(where: { $0.members.contains(seat) })?.frontPeg
            ?? (snapshot.scores[seat] ?? 0)
    }

    private func isSeatActive(_ seat: String) -> Bool {
        !snapshot.finished && snapshot.activeSeats.contains(seat)
    }

    private func opponentStat(for seat: String) -> String {
        switch snapshot.phase {
        case "discard_to_crib", "cut_starter", "pegging":
            let cnt = state.handCounts[seat] ?? 0
            return "\(cnt) \(cnt == 1 ? "card" : "cards")"
        default:
            let pts = score(forSeat: seat)
            return "\(pts) \(pts == 1 ? "pt" : "pts")"
        }
    }

    private func opponentCallout(for seat: String) -> SeatCallout? {
        guard !snapshot.finished else { return nil }
        switch snapshot.phase {
        case "cut_for_dealer":
            if let cut = state.currentCuts.first(where: { $0.seat == seat }) {
                return .subtle(cut.card.shortLabel)
            }
            return nil
        case "discard_to_crib":
            return state.discarded[seat] == true ? .subtle("Tucked") : nil
        case "show":
            if let show = state.currentShow, show.owner == seat {
                return .brass(show.isCrib ? "Crib" : "Counting")
            }
            return nil
        default:
            return nil
        }
    }

    // MARK: - Root Body

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            let maxContentWidth: CGFloat = profile.isLandscape ? 980 : (profile.isWide ? 760 : .infinity)

            VStack(spacing: profile.isLandscape ? 8 : (profile.isWide ? 12 : 8)) {
                upperTableSection(profile: profile)

                Group {
                    if snapshot.finished || snapshot.phase == "finished" {
                        finishedStage(profile: profile)
                    } else {
                        switch snapshot.phase {
                        case "cut_for_dealer":
                            cutForDealerStage(profile: profile)
                        case "discard_to_crib":
                            discardToCribStage(profile: profile)
                        case "cut_starter":
                            cutStarterStage(profile: profile)
                        case "pegging":
                            peggingStage(profile: profile)
                        case "show":
                            showStage(profile: profile)
                        case "hand_summary":
                            handSummaryStage(profile: profile)
                        default:
                            fallbackStage(profile: profile)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .padding(.horizontal, profile.isLandscape ? 22 : (profile.isWide ? 24 : 10))
            .padding(.top, 2)
            .padding(.bottom, profile.isLandscape ? 10 : (profile.isWide ? 18 : 14))
            .frame(maxWidth: maxContentWidth, maxHeight: .infinity, alignment: .top)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .onChange(of: snapshot.phase) { _, _ in
            selectedDiscardIDs = []
            claimedPoints = 0
        }
        .onChange(of: state.handNumber) { _, _ in
            selectedDiscardIDs = []
            claimedPoints = 0
        }
        .onChange(of: state.currentShow) { _, _ in
            claimedPoints = 0
        }
        .onChange(of: state.myHand) { _, newHand in
            let validIDs = Set(newHand.map(\.id))
            selectedDiscardIDs.removeAll { !validIDs.contains($0) }
        }
    }

    // MARK: - Upper Table: Seated Opponents Around the Walnut 121-Hole Board

    @ViewBuilder
    private func upperTableSection(profile: TableLayoutProfile) -> some View {
        let opps = opponentSeats

        if opps.count <= 1 {
            // 2-Player Parlor Seating: Opponent directly across from you above the 121-hole walnut board
            VStack(spacing: profile.isLandscape ? 6 : (profile.isWide ? 8 : 6)) {
                if let opp = opps.first {
                    seatPod(
                        for: opp,
                        compact: profile.isCompact,
                        calloutPlacement: .trailing
                    )
                }

                twoPlayerWalnutBoard(profile: profile)
            }
        } else if opps.count == 2 {
            // 3-Player Seating: Opponents seated Left & Right around the walnut board
            HStack(alignment: .center, spacing: profile.isWide ? 14 : 8) {
                seatPod(
                    for: opps[0],
                    compact: profile.isCompact,
                    horizontalCompact: profile.isCompact,
                    calloutPlacement: .below
                )

                walnutBoardPanel(profile: profile, showScoreRail: true)
                    .frame(maxWidth: .infinity)

                seatPod(
                    for: opps[1],
                    compact: profile.isCompact,
                    horizontalCompact: profile.isCompact,
                    calloutPlacement: .below
                )
            }
        } else {
            // 4-Player Partnership Seating: Opponents arrayed Left / Top (Partner) / Right around the walnut board
            VStack(spacing: profile.isLandscape ? 5 : 6) {
                seatPod(
                    for: opps[1],
                    compact: profile.isCompact,
                    calloutPlacement: .trailing
                )

                HStack(alignment: .center, spacing: profile.isWide ? 14 : 8) {
                    seatPod(
                        for: opps[0],
                        compact: profile.isCompact,
                        horizontalCompact: profile.isCompact,
                        calloutPlacement: .below
                    )

                    walnutBoardPanel(profile: profile, showScoreRail: true)
                        .frame(maxWidth: .infinity)

                    seatPod(
                        for: opps[2],
                        compact: profile.isCompact,
                        horizontalCompact: profile.isCompact,
                        calloutPlacement: .below
                    )
                }
            }
        }
    }

    private func seatPod(
        for seat: String,
        compact: Bool,
        horizontalCompact: Bool = false,
        calloutPlacement: SeatCalloutPlacement = .below
    ) -> some View {
        let active = isSeatActive(seat) && !(snapshot.phase == "discard_to_crib" && snapshot.activeSeats.contains(seatID))
        return TableSeatPod(
            name: displayName(for: seat),
            videoState: presence.videoState(for: seat, isActiveTurn: active),
            seatID: seat,
            stat: opponentStat(for: seat),
            isActiveTurn: active,
            isDealer: state.dealer == seat,
            accentRing: pegColor(forSeat: seat).opacity(0.75),
            callout: opponentCallout(for: seat),
            calloutPlacement: calloutPlacement,
            compact: compact,
            horizontalCompact: horizontalCompact
        )
    }

    /// 2-player 121-hole walnut board with compact lane-aligned peg score readouts
    /// (opponent on the top lane directly under their chair; you on the bottom lane)
    /// so player names and dealer pucks are never duplicated.
    private func twoPlayerWalnutBoard(profile: TableLayoutProfile) -> some View {
        let tracks = twoPlayerBoardTracks
        let boardHeight: CGFloat = profile.isCompact ? 46 : 54
        let lanePad: CGFloat = 6
        let laneRowHeight = max(16, (boardHeight - lanePad * 2) / CGFloat(max(1, tracks.count)))

        return HStack(alignment: .top, spacing: profile.isCompact ? 8 : 12) {
            walnutTrackCanvas(tracks: tracks, height: boardHeight, compact: profile.isCompact)
                .frame(maxWidth: .infinity)

            VStack(spacing: 0) {
                ForEach(tracks) { track in
                    let color = pegColor(for: track)
                    let isMine = trackIsMine(track)
                    let ownerLabel = trackLabel(for: track)
                    HStack(spacing: profile.isCompact ? 4 : 6) {
                        Circle()
                            .fill(color)
                            .frame(width: profile.isCompact ? 8 : 9.5, height: profile.isCompact ? 8 : 9.5)
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.65), lineWidth: 0.9))

                        Text(ownerLabel)
                            .font(.system(size: profile.isCompact ? 10 : 11.5, weight: isMine ? .bold : .semibold))
                            .foregroundStyle(isMine ? HousePalette.textPrimary : HousePalette.textSecondary)
                            .lineLimit(1)
                            .frame(minWidth: profile.isCompact ? 38 : 54, alignment: .leading)

                        Text("\(track.frontPeg)")
                            .font(.system(size: profile.isCompact ? 16 : 19, weight: .bold, design: .serif).monospacedDigit())
                            .foregroundStyle(color)
                            .frame(minWidth: profile.isCompact ? 24 : 30, alignment: .trailing)
                    }
                    .frame(height: laneRowHeight)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(ownerLabel), \(track.frontPeg) \(track.frontPeg == 1 ? "point" : "points")")
                }
            }
            .padding(.vertical, lanePad)
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, profile.isCompact ? 10 : 14)
        .padding(.vertical, profile.isCompact ? 8 : 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(HousePalette.well.opacity(0.84))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(HousePalette.hairlineStrong, lineWidth: 1)
        )
    }

    private func compactTrackScoreReadout(track: CribbagePegTrackWire, compact: Bool) -> some View {
        let isMine = trackIsMine(track)
        let color = pegColor(for: track)

        return HStack(spacing: compact ? 4 : 6) {
            Circle()
                .fill(color)
                .frame(width: compact ? 8 : 9.5, height: compact ? 8 : 9.5)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.55), lineWidth: 0.8))

            Text(trackLabel(for: track))
                .font(.system(size: compact ? 11.5 : 13, weight: .semibold))
                .foregroundStyle(isMine ? HousePalette.textPrimary : HousePalette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Text("\(track.frontPeg)")
                .font(.system(size: compact ? 16 : 19, weight: .bold, design: .serif).monospacedDigit())
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
    }

    private func walnutBoardPanel(profile: TableLayoutProfile, showScoreRail: Bool) -> some View {
        let tracks = orderedTracks
        let boardHeight: CGFloat = tracks.count > 2
            ? (profile.isCompact ? 56 : 66)
            : (profile.isCompact ? 46 : 54)

        return VStack(spacing: profile.isCompact ? 6 : 8) {
            if showScoreRail {
                HStack(spacing: profile.isCompact ? 8 : 12) {
                    ForEach(tracks) { track in
                        compactTrackScoreReadout(track: track, compact: profile.isCompact)
                    }
                }
            }

            walnutTrackCanvas(
                tracks: tracks,
                height: boardHeight,
                compact: profile.isCompact
            )
        }
        .padding(profile.isCompact ? 8 : 11)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(HousePalette.well.opacity(0.84))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(HousePalette.hairlineStrong, lineWidth: 1)
        )
    }

    private func walnutTrackCanvas(tracks: [CribbagePegTrackWire], height: CGFloat, compact: Bool) -> some View {
        let padX: CGFloat = compact ? 12 : 14
        return VStack(spacing: 4) {
            Canvas { ctx, sz in
                let trackW = max(1, sz.width - padX * 2)
                let topPad: CGFloat = 6
                let botPad: CGFloat = 6
                let usableH = max(1, sz.height - topPad - botPad)
                let laneCount = max(1, tracks.count)

                let railRect = CGRect(x: 0, y: 0, width: sz.width, height: sz.height)
                let railPath = Path(roundedRect: railRect, cornerRadius: 10)
                ctx.fill(
                    railPath,
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(red: 80.0 / 255.0, green: 51.0 / 255.0, blue: 32.0 / 255.0),
                            Color(red: 46.0 / 255.0, green: 28.0 / 255.0, blue: 17.0 / 255.0),
                        ]),
                        startPoint: .zero,
                        endPoint: CGPoint(x: 0, y: sz.height)
                    )
                )
                ctx.stroke(railPath, with: .color(HousePalette.brass.opacity(0.42)), lineWidth: 1.2)

                let milestones: [Int] = targetScore == 121
                    ? [30, 60, 90]
                    : [targetScore / 4, targetScore / 2, (targetScore * 3) / 4]
                for m in milestones {
                    let frac = CGFloat(m) / CGFloat(targetScore)
                    let mx = padX + trackW * frac
                    var div = Path()
                    div.move(to: CGPoint(x: mx, y: 3))
                    div.addLine(to: CGPoint(x: mx, y: sz.height - 3))
                    ctx.stroke(div, with: .color(HousePalette.brass.opacity(0.36)), lineWidth: 1.0)
                }

                if state.rules.enableSkunkTracking && skunkThreshold > 0 && skunkThreshold < targetScore {
                    let sFrac = CGFloat(skunkThreshold) / CGFloat(targetScore)
                    let sx = padX + trackW * sFrac
                    var skunkLine = Path()
                    skunkLine.move(to: CGPoint(x: sx, y: 2.5))
                    skunkLine.addLine(to: CGPoint(x: sx, y: sz.height - 2.5))
                    ctx.stroke(
                        skunkLine,
                        with: .color(HousePalette.alertCoral.opacity(0.68)),
                        style: StrokeStyle(lineWidth: 1.4, dash: [3.5, 2.5])
                    )
                }

                let finishX = padX + trackW
                let finishR: CGFloat = compact ? 5.2 : 6.0
                let finishRing = CGRect(x: finishX - finishR, y: sz.height / 2 - finishR, width: finishR * 2, height: finishR * 2)
                ctx.fill(Path(ellipseIn: finishRing), with: .color(Color(red: 20.0 / 255.0, green: 11.0 / 255.0, blue: 7.0 / 255.0)))
                ctx.stroke(Path(ellipseIn: finishRing), with: .color(HousePalette.brass.opacity(0.82)), lineWidth: 1.3)

                let holeSegments = 24
                let holeR: CGFloat = compact ? 1.45 : 1.75
                for (idx, track) in tracks.enumerated() {
                    let laneY: CGFloat = laneCount == 1
                        ? sz.height / 2
                        : topPad + usableH * (CGFloat(idx) + 0.5) / CGFloat(laneCount)

                    var groove = Path()
                    groove.move(to: CGPoint(x: padX, y: laneY))
                    groove.addLine(to: CGPoint(x: padX + trackW, y: laneY))
                    ctx.stroke(groove, with: .color(Color.black.opacity(0.42)), lineWidth: compact ? 3.8 : 4.4)

                    for h in 0...holeSegments {
                        let hx = padX + trackW * CGFloat(h) / CGFloat(holeSegments)
                        let holeRect = CGRect(x: hx - holeR, y: laneY - holeR, width: holeR * 2, height: holeR * 2)
                        ctx.fill(
                            Path(ellipseIn: holeRect),
                            with: .color(Color(red: 14.0 / 255.0, green: 8.0 / 255.0, blue: 5.0 / 255.0))
                        )
                        ctx.stroke(
                            Path(ellipseIn: holeRect),
                            with: .color(Color(red: 146.0 / 255.0, green: 108.0 / 255.0, blue: 76.0 / 255.0).opacity(0.28)),
                            lineWidth: 0.6
                        )
                    }

                    let color = pegColor(for: track)
                    let backFrac = CGFloat(min(targetScore, max(0, track.backPeg))) / CGFloat(targetScore)
                    let frontFrac = CGFloat(min(targetScore, max(0, track.frontPeg))) / CGFloat(targetScore)
                    let rawBackX = padX + trackW * backFrac
                    let frontX = padX + trackW * frontFrac
                    let backX = (track.backPeg == track.frontPeg) ? max(padX - 5, rawBackX - 6.2) : rawBackX

                    if frontX > padX {
                        var progress = Path()
                        progress.move(to: CGPoint(x: padX, y: laneY))
                        progress.addLine(to: CGPoint(x: frontX, y: laneY))
                        ctx.stroke(progress, with: .color(color.opacity(0.48)), lineWidth: 3.0)
                    }

                    if frontX > backX + 1 {
                        var jump = Path()
                        jump.move(to: CGPoint(x: backX, y: laneY))
                        jump.addLine(to: CGPoint(x: frontX, y: laneY))
                        ctx.stroke(jump, with: .color(color.opacity(0.95)), lineWidth: 3.4)
                    }

                    let backR: CGFloat = compact ? 3.8 : 4.4
                    let backRect = CGRect(x: backX - backR, y: laneY - backR, width: backR * 2, height: backR * 2)
                    ctx.fill(Path(ellipseIn: backRect), with: .color(color.opacity(0.84)))
                    ctx.stroke(Path(ellipseIn: backRect), with: .color(Color.black.opacity(0.65)), lineWidth: 1.0)

                    let frontR: CGFloat = compact ? 5.2 : 6.0
                    let shadowRect = CGRect(x: frontX - frontR - 1, y: laneY - frontR + 0.5, width: (frontR + 1) * 2, height: (frontR + 1) * 2)
                    ctx.fill(Path(ellipseIn: shadowRect), with: .color(Color.black.opacity(0.44)))

                    let frontRect = CGRect(x: frontX - frontR, y: laneY - frontR, width: frontR * 2, height: frontR * 2)
                    ctx.fill(Path(ellipseIn: frontRect), with: .color(color))
                    ctx.stroke(Path(ellipseIn: frontRect), with: .color(Color.white.opacity(0.92)), lineWidth: 1.35)

                    let specRect = CGRect(x: frontX - 2.2, y: laneY - 2.6, width: 2.3, height: 2.3)
                    ctx.fill(Path(ellipseIn: specRect), with: .color(Color.white.opacity(0.80)))
                }
            }
            .frame(height: height)

            HStack(spacing: 0) {
                Text("0")
                Spacer()
                Text(targetScore == 121 ? "30" : "\(targetScore / 4)")
                Spacer()
                Text(targetScore == 121 ? "60" : "\(targetScore / 2)")
                Spacer()
                Text(targetScore == 121 ? "90" : "\((targetScore * 3) / 4)")
                Spacer()
                Text("\(targetScore)")
                    .foregroundStyle(HousePalette.brass)
            }
            .font(.system(size: compact ? 10 : 11, weight: .bold).monospacedDigit())
            .foregroundStyle(HousePalette.textSecondary)
            .padding(.horizontal, padX - 4)
        }
    }

    // MARK: - Phase 1: Cut For Dealer

    private func cutForDealerStage(profile: TableLayoutProfile) -> some View {
        let visibleCuts = !state.currentCuts.isEmpty ? state.currentCuts : state.lastCutResult
        let isTieRecut = state.currentCuts.isEmpty && !state.lastCutResult.isEmpty

        return VStack(spacing: profile.isLandscape ? 12 : 12) {
            ZStack {
                TableFeltRim(cornerRadius: profile.isWide ? 36 : 26)

                VStack(spacing: profile.isLandscape ? 14 : 16) {
                    Text(isTieRecut ? "Tie — Cut Again" : "Cut for Dealer")
                        .font(.system(size: profile.isWide ? 22 : 19, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)

                    if !visibleCuts.isEmpty {
                        HStack(spacing: profile.isWide ? 24 : 16) {
                            ForEach(visibleCuts, id: \.seat) { cut in
                                VStack(spacing: 6) {
                                    PlayingCardView(
                                        card: cut.card.toPitchCard(),
                                        prefs: prefs,
                                        size: .table
                                    )
                                    Text(displayName(for: cut.seat))
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(cut.seat == seatID ? HousePalette.brass : HousePalette.textPrimary)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 3)
                                        .background(HousePalette.well.opacity(0.84), in: Capsule())
                                }
                            }
                        }
                    }

                    deckCutStrip(
                        deckCount: state.deckCount,
                        enabled: state.legal.canCutForDealer,
                        prompt: state.legal.canCutForDealer ? "Tap deck to cut" : "Cut drawn",
                        profile: profile
                    ) { idx in
                        HouseHaptics.medium()
                        onAction(["action": "cut_for_dealer", "index": .from(idx)])
                    }
                }
                .padding(profile.isWide ? 22 : 14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            SelfSeatAnchorRow(
                label: "You",
                isDealer: state.dealer == seatID,
                isActiveTurn: state.legal.canCutForDealer,
                turnLabel: "Your Cut",
                roleTag: nil,
                trailingText: nil,
                compact: profile.isCompact,
                showSelfPreview: !presence.isSolo
            )
            .padding(.horizontal, 4)
        }
    }

    // MARK: - Phase 2: Discard To Crib (Pure Physical Slot Affordance)

    private func discardToCribStage(profile: TableLayoutProfile) -> some View {
        let req = max(1, state.legal.requiredDiscards)
        let isMyCrib = (state.dealer == seatID)
        let dealerLabel = state.dealer.map { displayName(for: $0) } ?? "Dealer"
        let cribTitle = isMyCrib ? "Your Crib" : "\(dealerLabel)’s Crib"
        let readyToTuck = state.legal.canDiscard && selectedDiscardIDs.count == req

        return VStack(spacing: profile.isLandscape ? 8 : (profile.isWide ? 12 : 8)) {
            // Center Parlor Felt Arena with Physical Crib Tray
            ZStack {
                TableFeltRim(cornerRadius: profile.isWide ? 36 : 26)

                if profile.isLandscape {
                    HStack(spacing: 28) {
                        cribTrayView(
                            title: cribTitle,
                            isMyCrib: isMyCrib,
                            required: req,
                            profile: profile
                        )

                        if state.legal.canDiscard {
                            VStack(spacing: 10) {
                                cribSelectionCounter(selected: selectedDiscardIDs.count, required: req)
                                tuckToCribButton(required: req, enabled: readyToTuck)
                                    .frame(width: 220)
                            }
                        } else {
                            SeatCalloutChip(
                                callout: .subtle("Waiting for \(opponentSeats.map { displayName(for: $0) }.joined(separator: " & "))"),
                                compact: false
                            )
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 16)
                } else {
                    VStack(spacing: profile.isWide ? 18 : 12) {
                        cribTrayView(
                            title: cribTitle,
                            isMyCrib: isMyCrib,
                            required: req,
                            profile: profile
                        )

                        if state.legal.canDiscard {
                            tuckToCribButton(required: req, enabled: readyToTuck)
                                .frame(maxWidth: profile.isWide ? 300 : .infinity)
                                .padding(.horizontal, profile.isWide ? 0 : 10)
                        } else {
                            SeatCalloutChip(
                                callout: .subtle("Waiting for \(opponentSeats.map { displayName(for: $0) }.joined(separator: " & "))"),
                                compact: profile.isCompact
                            )
                        }
                    }
                    .padding(.horizontal, profile.isWide ? 24 : 14)
                    .padding(.vertical, profile.isWide ? 18 : 12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Bottom Hand Anchored to Your Seat
            VStack(spacing: profile.isLandscape ? 2 : 4) {
                SelfSeatAnchorRow(
                    label: "You",
                    isDealer: isMyCrib,
                    isActiveTurn: state.legal.canDiscard,
                    turnLabel: "Pick \(req) for Crib",
                    roleTag: state.legal.canDiscard ? nil : .subtle("Tucked"),
                    trailingText: nil,
                    compact: profile.isCompact,
                    showSelfPreview: !presence.isSolo
                )
                .padding(.horizontal, 4)

                CribbageHandFan(
                    cards: state.myHand,
                    prefs: prefs,
                    cardSize: .hand,
                    isPlayable: { _ in state.legal.canDiscard },
                    isDimmed: { _ in false },
                    isSelected: { selectedDiscardIDs.contains($0.id) },
                    onTap: { card in
                        guard state.legal.canDiscard else { return }
                        toggleDiscardSelection(card.id, required: req)
                    }
                )
                .frame(height: profile.isWide ? 166 : 150)
            }
        }
    }

    private func cribTrayView(
        title: String,
        isMyCrib: Bool,
        required req: Int,
        profile: TableLayoutProfile
    ) -> some View {
        let slotW: CGFloat = profile.isWide ? 60 : 50
        let slotH: CGFloat = slotW * 1.40

        return VStack(spacing: profile.isWide ? 12 : 9) {
            // Directional Crib Ownership Header (points subtly toward Dealer)
            HStack(spacing: 8) {
                Image(systemName: isMyCrib ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                    .font(.system(size: profile.isWide ? 15 : 13, weight: .bold))
                    .foregroundStyle(isMyCrib ? HousePalette.brass : HousePalette.textSecondary)

                Text(title)
                    .font(.system(size: profile.isWide ? 20 : 17, weight: .bold, design: .serif))
                    .foregroundStyle(isMyCrib ? HousePalette.brass : HousePalette.textPrimary)

                if state.handNumber > 0 {
                    Text("· Hand \(state.handNumber)")
                        .font(.system(size: profile.isWide ? 12.5 : 11.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(HousePalette.textMuted)
                }

                if !profile.isLandscape && state.legal.canDiscard {
                    cribSelectionCounter(selected: selectedDiscardIDs.count, required: req)
                }
            }

            // Recessed Crib Slots
            HStack(spacing: profile.isWide ? 16 : 12) {
                if state.legal.canDiscard {
                    // Already-tucked cards from other players (if any) shown as a quiet face-down stack
                    if state.cribCount > 0 {
                        ZStack {
                            ForEach(0..<min(state.cribCount, 3), id: \.self) { idx in
                                PlayingCardBackView(style: .burgundy, width: slotW * 0.84)
                                    .offset(x: CGFloat(idx) * 3, y: CGFloat(-idx) * 2)
                            }
                        }
                        .frame(width: slotW, height: slotH)
                        .overlay(alignment: .bottomTrailing) {
                            Text("+\(state.cribCount)")
                                .font(.system(size: 10, weight: .bold).monospacedDigit())
                                .foregroundStyle(HousePalette.textPrimary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(HousePalette.well.opacity(0.92), in: Capsule())
                                .overlay(Capsule().strokeBorder(HousePalette.hairlineStrong, lineWidth: 0.8))
                                .offset(x: 4, y: 4)
                        }
                    }

                    // Your 2 (or 1) Clearly Recessed Empty Card-Back Outlines (`1`, `2`)
                    HStack(spacing: profile.isWide ? 12 : 10) {
                        ForEach(0..<req, id: \.self) { slotIdx in
                            let filled = slotIdx < selectedDiscardIDs.count
                            ZStack {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(HousePalette.well.opacity(0.62))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(
                                                filled ? HousePalette.brass : HousePalette.brass.opacity(0.42),
                                                style: filled
                                                    ? StrokeStyle(lineWidth: 1.6)
                                                    : StrokeStyle(lineWidth: 1.4, dash: [5, 4])
                                            )
                                    )

                                if filled {
                                    PlayingCardBackView(style: .ochre, width: slotW - 4)
                                        .transition(.scale(scale: 0.82).combined(with: .opacity))
                                } else {
                                    Text("\(slotIdx + 1)")
                                        .font(.system(size: profile.isWide ? 19 : 16, weight: .bold, design: .serif).monospacedDigit())
                                        .foregroundStyle(HousePalette.brass.opacity(0.55))
                                }
                            }
                            .frame(width: slotW, height: slotH)
                            .animation(.spring(response: 0.24, dampingFraction: 0.76), value: filled)
                        }
                    }
                } else {
                    // Submitted state: show all 4 crib slots filling face-down
                    HStack(spacing: profile.isWide ? 10 : 7) {
                        ForEach(0..<4, id: \.self) { slot in
                            if slot < state.cribCount {
                                PlayingCardBackView(style: .burgundy, width: slotW * 0.90)
                            } else {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(HousePalette.well.opacity(0.45))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .strokeBorder(
                                                HousePalette.hairlineStrong,
                                                style: StrokeStyle(lineWidth: 1.1, dash: [4, 3])
                                            )
                                    )
                                    .frame(width: slotW * 0.90, height: (slotW * 0.90) * 1.40)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, profile.isWide ? 20 : 14)
            .padding(.vertical, profile.isWide ? 14 : 10)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(HousePalette.well.opacity(0.54))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        isMyCrib ? HousePalette.brass.opacity(0.45) : HousePalette.hairlineStrong,
                        lineWidth: 1.1
                    )
            )
        }
    }

    private func cribSelectionCounter(selected: Int, required: Int) -> some View {
        let complete = selected == required
        return Text("\(selected) of \(required)")
            .font(.system(size: 12.5, weight: .bold).monospacedDigit())
            .foregroundStyle(complete ? HousePalette.liveEmerald : HousePalette.brass)
    }

    private func tuckToCribButton(required req: Int, enabled: Bool) -> some View {
        Button {
            guard selectedDiscardIDs.count == req else { return }
            HouseHaptics.medium()
            let ids = selectedDiscardIDs
            selectedDiscardIDs = []
            onAction([
                "action": "discard_to_crib",
                "card_ids": .array(ids.map { .from($0) }),
            ])
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "tray.and.arrow.down.fill")
                Text("Tuck \(req) to Crib")
            }
        }
        .buttonStyle(BrassPrimaryButtonStyle())
        .disabled(!enabled)
    }

    private func toggleDiscardSelection(_ cardID: UInt32, required: Int) {
        HouseHaptics.selection()
        if let idx = selectedDiscardIDs.firstIndex(of: cardID) {
            selectedDiscardIDs.remove(at: idx)
        } else if selectedDiscardIDs.count < required {
            selectedDiscardIDs.append(cardID)
        } else {
            if !selectedDiscardIDs.isEmpty {
                selectedDiscardIDs.removeFirst()
            }
            selectedDiscardIDs.append(cardID)
        }
    }

    // MARK: - Phase 3: Cut Starter

    private func cutStarterStage(profile: TableLayoutProfile) -> some View {
        let cutter = snapshot.activeSeats.first.map { displayName(for: $0) } ?? "Opponent"

        return VStack(spacing: profile.isLandscape ? 8 : 10) {
            ZStack {
                TableFeltRim(cornerRadius: profile.isWide ? 36 : 26)

                VStack(spacing: profile.isWide ? 16 : 12) {
                    Text("Cut Starter")
                        .font(.system(size: profile.isWide ? 22 : 19, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)

                    deckCutStrip(
                        deckCount: state.deckCount,
                        enabled: state.legal.canCutStarter,
                        prompt: state.legal.canCutStarter ? "Tap to turn Starter" : "Waiting for \(cutter)…",
                        profile: profile
                    ) { idx in
                        HouseHaptics.medium()
                        onAction(["action": "cut_starter", "index": .from(idx)])
                    }
                }
                .padding(profile.isWide ? 20 : 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !state.myHand.isEmpty {
                VStack(spacing: 4) {
                    SelfSeatAnchorRow(
                        label: "You",
                        isDealer: state.dealer == seatID,
                        isActiveTurn: state.legal.canCutStarter,
                        turnLabel: "Cut Starter",
                        roleTag: nil,
                        trailingText: nil,
                        compact: profile.isCompact,
                        showSelfPreview: !presence.isSolo
                    )
                    .padding(.horizontal, 4)

                    CribbageHandFan(
                        cards: state.myHand,
                        prefs: prefs,
                        cardSize: profile.isLandscape ? .hand : .table,
                        isPlayable: { _ in false },
                        isDimmed: { _ in false },
                        isSelected: { _ in false },
                        onTap: { _ in }
                    )
                    .frame(height: profile.isLandscape ? 148 : 110)
                }
            }
        }
    }

    // MARK: - Phase 4: Pegging (Clean Tactile 31-Dial + Fanned Pile)

    private func peggingStage(profile: TableLayoutProfile) -> some View {
        let turnCue: SeatCallout? = {
            // Avoid repeating Say Go beside You when the primary Say Go button is already shown
            if isMyTurnToPeg && !state.legal.canGo {
                return .cue("Your Play")
            }
            return nil
        }()

        return VStack(spacing: profile.isLandscape ? 8 : (profile.isWide ? 12 : 8)) {
            // Center Parlor Felt Pegging Arena
            ZStack {
                TableFeltRim(cornerRadius: profile.isWide ? 36 : 26)

                if profile.isLandscape {
                    landscapePeggingArena
                } else {
                    portraitPeggingArena(profile: profile)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Crisp Brushed-Brass "Say Go" Button (Portrait sits right above hand; Landscape sits cleanly beside dial)
            if state.legal.canGo && !profile.isLandscape {
                sayGoButton
                    .frame(maxWidth: profile.isWide ? 320 : .infinity)
            }

            // Bottom Hand Anchored to SelfSeatAnchorRow
            VStack(spacing: profile.isLandscape ? 2 : 4) {
                SelfSeatAnchorRow(
                    label: "You",
                    isDealer: state.dealer == seatID,
                    isActiveTurn: isMyTurnToPeg && !state.myHand.isEmpty,
                    turnLabel: state.legal.canGo ? "Say Go" : "Your Play",
                    roleTag: isMyTurnToPeg ? nil : turnCue,
                    trailingText: state.myHand.isEmpty ? "Done" : nil,
                    compact: profile.isCompact,
                    showSelfPreview: !presence.isSolo
                )
                .padding(.horizontal, 4)

                if state.myHand.isEmpty {
                    Text("Hand played")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(HousePalette.textMuted)
                        .frame(height: profile.isWide ? 110 : 88)
                } else {
                    CribbageHandFan(
                        cards: state.myHand,
                        prefs: prefs,
                        cardSize: .hand,
                        isPlayable: { card in
                            isMyTurnToPeg && playableIDSet.contains(card.id)
                        },
                        isDimmed: { card in
                            isMyTurnToPeg && !playableIDSet.contains(card.id)
                        },
                        isSelected: { _ in false },
                        onTap: { card in
                            guard isMyTurnToPeg, playableIDSet.contains(card.id) else { return }
                            HouseHaptics.medium()
                            onAction(["action": "play_card", "card_id": .from(card.id)])
                        }
                    )
                    .frame(height: profile.isWide ? 164 : 148)
                }
            }
        }
    }

    private var landscapePeggingArena: some View {
        HStack(alignment: .center, spacing: 24) {
            // Left: Starter Card + Tucked Crib Stack
            HStack(spacing: 14) {
                starterSlotView(cardSize: .table)
                cribCornerStack(compact: false)
            }
            .padding(.leading, 8)

            // Center: Fanned Pegging Cards + Crisp Scoring Chip
            VStack(spacing: 10) {
                if let chip = peggingScoreChip {
                    SeatCalloutChip(callout: chip, compact: false)
                }

                peggingPileSurface(isWide: true)
                    .frame(height: 132)
            }
            .frame(maxWidth: .infinity)

            // Right: Tactile Circular 31-Dial + Say Go when legal
            VStack(spacing: 12) {
                CribbageCountDial(count: state.runningCount, diameter: 96)

                if state.legal.canGo {
                    sayGoButton
                        .frame(width: 148)
                }
            }
            .padding(.trailing, 8)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
    }

    private func portraitPeggingArena(profile: TableLayoutProfile) -> some View {
        VStack(spacing: profile.isWide ? 16 : 10) {
            // Top Felt Row: Starter Card · Circular 31-Dial · Tucked Crib Stack
            HStack(alignment: .center, spacing: profile.isWide ? 24 : 14) {
                starterSlotView(cardSize: profile.isWide ? .table : .crest)

                Spacer(minLength: 4)

                CribbageCountDial(
                    count: state.runningCount,
                    diameter: profile.isWide ? 90 : 74
                )

                Spacer(minLength: 4)

                cribCornerStack(compact: profile.isCompact)
            }
            .padding(.horizontal, profile.isWide ? 18 : 6)

            if let chip = peggingScoreChip {
                SeatCalloutChip(callout: chip, compact: profile.isCompact)
            }

            // Fanned Pegging Cards Right Beneath the Dial
            peggingPileSurface(isWide: profile.isWide)
                .frame(height: profile.isWide ? 132 : 104)
        }
        .padding(.horizontal, profile.isWide ? 20 : 12)
        .padding(.vertical, profile.isWide ? 16 : 12)
    }

    private func starterSlotView(cardSize: PlayingCardView.CardSize) -> some View {
        VStack(spacing: 4) {
            if let starter = state.starter {
                PlayingCardView(
                    card: starter.toPitchCard(),
                    prefs: prefs,
                    size: cardSize
                )
            } else {
                PlayingCardBackView(style: .burgundy, width: cardSize.baseWidth)
            }
            Text("Starter")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(HousePalette.brass.opacity(0.92))
        }
    }

    private func cribCornerStack(compact: Bool) -> some View {
        let w: CGFloat = compact ? 38 : 46
        let ownerLabel = state.dealer.map { "\(possessiveName(for: $0)) Crib" } ?? "Crib"
        return VStack(spacing: 4) {
            ZStack {
                ForEach(0..<max(1, min(state.cribCount, 3)), id: \.self) { idx in
                    PlayingCardBackView(style: .burgundy, width: w)
                        .offset(x: CGFloat(idx) * 2.5, y: CGFloat(-idx) * 2)
                }
            }
            .frame(width: w + 8, height: w * 1.40 + 4)

            Text(ownerLabel)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(HousePalette.textSecondary)
                .lineLimit(1)
        }
    }

    private func peggingPileSurface(isWide: Bool) -> some View {
        Group {
            if state.peggingPile.isEmpty {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(HousePalette.well.opacity(0.26))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                HousePalette.brass.opacity(isMyTurnToPeg ? 0.34 : 0.16),
                                style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])
                            )
                    )
                    .overlay {
                        if isMyTurnToPeg {
                            Text("Lead")
                                .font(.system(size: 13, weight: .bold, design: .serif))
                                .foregroundStyle(HousePalette.brass.opacity(0.75))
                        }
                    }
                    .frame(maxWidth: isWide ? 280 : 180)
                    .frame(maxWidth: .infinity)
            } else {
                CribbagePeggingPileRow(
                    pile: state.peggingPile,
                    seatID: seatID,
                    prefs: prefs,
                    isWide: isWide
                )
            }
        }
    }

    /// Crisp scoring chip shown ONLY when points are scored or Go occurs — never a static rule lecture.
    private var peggingScoreChip: SeatCallout? {
        if let last = state.peggingLog.last, !state.peggingPile.isEmpty {
            if last.pointsScored > 0 {
                let scorer = last.seat == seatID ? "You" : displayName(for: last.seat)
                let detail = last.reasons.isEmpty
                    ? "+\(last.pointsScored)"
                    : last.reasons.joined(separator: " · ")
                return .brass("\(scorer): \(detail)")
            }
            return nil
        }

        if state.peggingPile.isEmpty && !snapshot.summary.isEmpty {
            let summary = snapshot.summary
            if summary.localizedCaseInsensitiveContains("Heels") {
                return .brass("His Heels +2")
            }
            if summary.localizedCaseInsensitiveContains("31") {
                return .brass("31 for 2")
            }
            if summary.localizedCaseInsensitiveContains("Go") {
                return .subtle("Go · +1")
            }
            if let lastEvent = state.recentPegEvents.last, lastEvent.points > 0 {
                return .brass("\(lastEvent.reason) +\(lastEvent.points)")
            }
        }
        return nil
    }

    private var sayGoButton: some View {
        Button {
            HouseHaptics.medium()
            onAction(["action": "go"])
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "hand.raised.fill")
                Text("Say Go")
            }
        }
        .buttonStyle(BrassPrimaryButtonStyle())
    }

    // MARK: - Phase 5: Show (Counting Hands & Crib)

    private func showStage(profile: TableLayoutProfile) -> some View {
        let isCountAloud = (state.rules.scoringMode == "count_aloud")
            || state.legal.canClaimCount
            || state.legal.canAcceptCount
            || (state.currentShow?.cards != nil)
        let unrevealedShow: CribbageCurrentShowWire? = (
            !isCountAloud && state.scoredShows.isEmpty && state.currentShow?.cards == nil
        ) ? state.currentShow : nil

        return VStack(spacing: profile.isLandscape ? 10 : 10) {
            ZStack {
                TableFeltRim(cornerRadius: profile.isWide ? 34 : 24)

                GeometryReader { arenaGeo in
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 12) {
                            if isCountAloud, let show = state.currentShow {
                                countAloudShowCard(show: show, profile: profile)
                                    .frame(maxWidth: profile.isLandscape ? 580 : .infinity)
                            } else if let latest = state.scoredShows.last {
                                verifiedScoredShowCard(entry: latest, nextShow: state.currentShow, profile: profile)
                                    .frame(maxWidth: profile.isLandscape ? 780 : .infinity)
                            } else if let upcoming = state.currentShow {
                                readyToScoreShowCard(show: upcoming, profile: profile)
                                    .frame(maxWidth: profile.isLandscape ? 580 : .infinity)
                            } else {
                                VStack(spacing: 6) {
                                    Text("The Show")
                                        .font(.system(size: 20, weight: .bold, design: .serif))
                                        .foregroundStyle(HousePalette.textPrimary)
                                    if !snapshot.summary.isEmpty {
                                        Text(snapshot.summary)
                                            .font(.subheadline)
                                            .foregroundStyle(HousePalette.textSecondary)
                                            .multilineTextAlignment(.center)
                                    }
                                }
                                .padding(18)
                            }
                        }
                        .padding(profile.isWide ? 18 : 12)
                        .frame(maxWidth: .infinity, minHeight: arenaGeo.size.height, alignment: .center)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if state.legal.canAdvanceShow {
                Button {
                    HouseHaptics.medium()
                    onAction(["action": "advance_show"])
                } label: {
                    if let show = unrevealedShow {
                        let cardsAlreadyVisible = !show.isCrib && show.owner == seatID && !state.myHand.isEmpty
                        let verb = cardsAlreadyVisible ? "Count" : "Reveal"
                        Text("\(verb) \(possessiveName(for: show.owner)) \(show.isCrib ? "Crib" : "Hand")")
                    } else {
                        HStack(spacing: 8) {
                            Text("Continue")
                            Image(systemName: "arrow.right")
                                .font(.subheadline.weight(.bold))
                        }
                    }
                }
                .buttonStyle(BrassPrimaryButtonStyle())
                .frame(maxWidth: profile.isWide ? 320 : .infinity)
            } else if state.legal.canClaimCount {
                countAloudClaimControls
                    .frame(maxWidth: profile.isWide ? 360 : .infinity)
            } else if state.legal.canAcceptCount {
                countAloudVerifyControls
                    .frame(maxWidth: profile.isWide ? 420 : .infinity)
            } else if !snapshot.summary.isEmpty {
                Text(snapshot.summary)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(HousePalette.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 6)
            }

            if !presence.isSolo {
                SelfSeatAnchorRow(
                    label: "You",
                    isDealer: state.dealer == seatID,
                    compact: profile.isCompact,
                    showSelfPreview: true
                )
                .padding(.horizontal, 4)
            }
        }
    }

    private func verifiedScoredShowCard(
        entry: CribbageScoredShowWire,
        nextShow: CribbageCurrentShowWire?,
        profile: TableLayoutProfile
    ) -> some View {
        let title = "\(possessiveName(for: entry.owner)) \(entry.isCrib ? "Crib" : "Hand")"
        return Group {
            if profile.isLandscape {
                HStack(alignment: .top, spacing: 24) {
                    VStack(spacing: 12) {
                        showCardHeader(title: title, nextShow: nextShow, points: entry.awardedPoints, isWide: true)
                        showHandWithStarterRow(cards: entry.cards, starter: entry.starter, isWide: true)
                    }
                    .frame(maxWidth: .infinity)

                    scoreBreakdownBox(items: entry.score.items, total: entry.score.total)
                        .frame(width: 300)
                }
            } else {
                VStack(spacing: 12) {
                    showCardHeader(title: title, nextShow: nextShow, points: entry.awardedPoints, isWide: profile.isWide)
                    showHandWithStarterRow(cards: entry.cards, starter: entry.starter, isWide: profile.isWide)
                    scoreBreakdownBox(items: entry.score.items, total: entry.score.total)
                }
            }
        }
        .padding(profile.isWide ? 16 : 12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(HousePalette.well.opacity(0.76))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(HousePalette.brass.opacity(0.35), lineWidth: 1)
        )
    }

    private func showCardHeader(
        title: String,
        nextShow: CribbageCurrentShowWire?,
        points: Int,
        isWide: Bool
    ) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: isWide ? 22 : 19, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)
                if let next = nextShow {
                    Text("Next: \(possessiveName(for: next.owner)) \(next.isCrib ? "Crib" : "Hand")")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(HousePalette.textSecondary)
                }
            }
            Spacer()
            Text("+\(points) pts")
                .font(.system(size: isWide ? 21 : 18, weight: .bold, design: .serif).monospacedDigit())
                .foregroundStyle(HousePalette.brassInk)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(HousePalette.brass, in: Capsule())
        }
    }

    private func readyToScoreShowCard(show: CribbageCurrentShowWire, profile: TableLayoutProfile) -> some View {
        let title = "\(possessiveName(for: show.owner)) \(show.isCrib ? "Crib" : "Hand")"
        let previewCards: [WireCard]? = (show.owner == seatID && !show.isCrib && !state.myHand.isEmpty) ? state.myHand : nil

        return VStack(spacing: 14) {
            VStack(spacing: 4) {
                Text("THE SHOW")
                    .font(.caption2.weight(.bold))
                    .tracking(1.0)
                    .foregroundStyle(HousePalette.brass)
                Text(title)
                    .font(.system(size: profile.isWide ? 22 : 19, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)
                if previewCards == nil {
                    Text("Ready to reveal")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(HousePalette.textSecondary)
                }
            }

            if let starter = state.starter {
                if let cards = previewCards {
                    showHandWithStarterRow(cards: cards, starter: starter, isWide: profile.isWide)
                } else {
                    HStack(spacing: 14) {
                        HStack(spacing: -14) {
                            ForEach(0..<4, id: \.self) { _ in
                                PlayingCardBackView(style: .burgundy, width: profile.isWide ? 56 : 48)
                            }
                        }
                        starterMiniColumn(starter: starter, isWide: profile.isWide)
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .padding(profile.isWide ? 18 : 14)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(HousePalette.well.opacity(0.76))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(HousePalette.hairlineStrong, lineWidth: 1)
        )
    }

    private func countAloudShowCard(show: CribbageCurrentShowWire, profile: TableLayoutProfile) -> some View {
        let title = "\(possessiveName(for: show.owner)) \(show.isCrib ? "Crib" : "Hand")"
        return VStack(spacing: 12) {
            VStack(spacing: 4) {
                Text("COUNT ALOUD")
                    .font(.caption2.weight(.bold))
                    .tracking(1.0)
                    .foregroundStyle(HousePalette.brass)
                Text(title)
                    .font(.system(size: profile.isWide ? 22 : 19, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)
                if let claimed = show.claimedPoints {
                    Text("\(displayName(for: show.owner)) claimed \(claimed) \(claimed == 1 ? "pt" : "pts")")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HousePalette.brass)
                } else if !state.legal.canClaimCount {
                    Text("Waiting for \(displayName(for: show.owner))…")
                        .font(.caption)
                        .foregroundStyle(HousePalette.textSecondary)
                }
            }

            if let cards = show.cards, let starter = state.starter {
                showHandWithStarterRow(cards: cards, starter: starter, isWide: profile.isWide)
            }
        }
        .padding(profile.isWide ? 18 : 14)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(HousePalette.well.opacity(0.76))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(HousePalette.brass.opacity(0.40), lineWidth: 1)
        )
    }

    private var countAloudClaimControls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    HouseHaptics.selection()
                    claimedPoints = max(0, claimedPoints - 1)
                } label: {
                    Image(systemName: "minus")
                        .font(.headline.weight(.bold))
                        .frame(width: 48, height: 46)
                }
                .buttonStyle(FeltRaisedButtonStyle())
                .disabled(claimedPoints <= 0)

                VStack(spacing: 0) {
                    Text("\(claimedPoints)")
                        .font(.system(size: 32, weight: .bold, design: .serif).monospacedDigit())
                        .foregroundStyle(HousePalette.brass)
                    Text("POINTS")
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(1.0)
                        .foregroundStyle(HousePalette.textMuted)
                }
                .frame(minWidth: 92)

                Button {
                    HouseHaptics.selection()
                    claimedPoints = min(29, claimedPoints + 1)
                } label: {
                    Image(systemName: "plus")
                        .font(.headline.weight(.bold))
                        .frame(width: 48, height: 46)
                }
                .buttonStyle(FeltRaisedButtonStyle())
                .disabled(claimedPoints >= 29)
            }

            Button {
                HouseHaptics.medium()
                onAction(["action": "claim_count", "points": .from(claimedPoints)])
            } label: {
                Text("Claim \(claimedPoints) Points")
            }
            .buttonStyle(BrassPrimaryButtonStyle())
        }
    }

    private var countAloudVerifyControls: some View {
        HStack(spacing: 10) {
            if state.legal.canMuggins {
                Button {
                    HouseHaptics.warning()
                    onAction(["action": "muggins"])
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.bubble.fill")
                        Text("Call Muggins!")
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(HousePalette.alertCoral)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 50)
                }
                .buttonStyle(FeltRaisedButtonStyle())
            }

            Button {
                HouseHaptics.success()
                onAction(["action": "accept_count"])
            } label: {
                Text("Accept")
            }
            .buttonStyle(BrassPrimaryButtonStyle())
        }
    }

    // MARK: - Phase 6: Hand Summary

    private func handSummaryStage(profile: TableLayoutProfile) -> some View {
        VStack(spacing: profile.isWide ? 12 : 10) {
            HStack {
                Text("Hand \(state.handNumber) Tallied")
                    .font(.system(size: profile.isWide ? 21 : 18, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)
                Spacer()
            }
            .padding(.horizontal, 4)

            ScrollView(showsIndicators: false) {
                if profile.isLandscape && state.scoredShows.count >= 2 {
                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                        spacing: 12
                    ) {
                        ForEach(Array(state.scoredShows.enumerated()), id: \.offset) { _, entry in
                            scoredShowSummaryRow(entry: entry, isWide: false)
                        }
                    }
                } else {
                    VStack(spacing: 10) {
                        ForEach(Array(state.scoredShows.enumerated()), id: \.offset) { _, entry in
                            scoredShowSummaryRow(entry: entry, isWide: profile.isWide)
                        }
                    }
                }
            }

            if state.legal.canNextHand {
                Button {
                    HouseHaptics.medium()
                    onAction(["action": "next_hand"])
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "rectangle.stack.fill")
                        Text("Deal Next Hand")
                    }
                }
                .buttonStyle(BrassPrimaryButtonStyle())
                .frame(maxWidth: profile.isWide ? 320 : .infinity)
            } else {
                Text("Waiting for next deal…")
                    .font(.subheadline)
                    .foregroundStyle(HousePalette.textSecondary)
                    .padding(.vertical, 6)
            }

            if !presence.isSolo {
                SelfSeatAnchorRow(
                    label: "You",
                    isDealer: state.dealer == seatID,
                    compact: profile.isCompact,
                    showSelfPreview: true
                )
                .padding(.horizontal, 4)
            }
        }
    }

    // MARK: - Finished Stage

    private func finishedStage(profile: TableLayoutProfile) -> some View {
        let winningTrack = state.tracks.first(where: { $0.teamID == state.winnerTeam })
            ?? state.tracks.max(by: { $0.frontPeg < $1.frontPeg })
        let iWon = winningTrack.map { trackIsMine($0) } ?? false
        let winnerTitle = iWon
            ? "You Won!"
            : "\(winningTrack.map { trackLabel(for: $0) } ?? "Opponent") Won!"

        return ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                VStack(spacing: 8) {
                    Image(systemName: iWon ? "trophy.fill" : "flag.checkered")
                        .font(.system(size: 32))
                        .foregroundStyle(HousePalette.brass)

                    Text(winnerTitle)
                        .font(.system(size: profile.isWide ? 28 : 24, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)

                    if !snapshot.summary.isEmpty {
                        Text(snapshot.summary)
                            .font(.subheadline)
                            .foregroundStyle(HousePalette.textSecondary)
                            .multilineTextAlignment(.center)
                    }

                    ForEach(state.tracks.filter { $0.skunkStatus != "none" }) { track in
                        let label = track.skunkStatus == "double_skunk" ? "Double Skunk!" : "Skunk!"
                        Text("\(trackLabel(for: track)) — \(label)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(HousePalette.alertCoral)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(HousePalette.backBurgundy.opacity(0.65), in: Capsule())
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(HousePalette.well.opacity(0.84))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(HousePalette.brass.opacity(0.55), lineWidth: 1.2)
                )

                if !state.scoredShows.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("FINAL HAND SCORES")
                            .font(.caption2.weight(.bold))
                            .tracking(1.0)
                            .foregroundStyle(HousePalette.textMuted)
                            .padding(.horizontal, 4)

                        ForEach(Array(state.scoredShows.enumerated()), id: \.offset) { _, entry in
                            scoredShowSummaryRow(entry: entry, isWide: profile.isWide)
                        }
                    }
                }

                if !presence.isSolo {
                    SelfSeatAnchorRow(
                        label: "You",
                        isDealer: state.dealer == seatID,
                        compact: profile.isCompact,
                        showSelfPreview: true
                    )
                    .padding(.horizontal, 4)
                }
            }
        }
    }

    private func fallbackStage(profile: TableLayoutProfile) -> some View {
        ZStack {
            TableFeltRim(cornerRadius: profile.isWide ? 34 : 24)
            VStack(spacing: 6) {
                Text("Cribbage")
                    .font(.system(size: 20, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)
                if !snapshot.summary.isEmpty {
                    Text(snapshot.summary)
                        .font(.subheadline)
                        .foregroundStyle(HousePalette.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(20)
        }
    }

    // MARK: - Reusable Subviews

    private func deckCutStrip(
        deckCount: Int,
        enabled: Bool,
        prompt: String,
        profile: TableLayoutProfile,
        onCutIndex: @escaping (Int) -> Void
    ) -> some View {
        let slots = profile.isWide ? 15 : 11
        let cardWidth: CGFloat = profile.isWide ? 56 : 48
        let safeDeckCount = max(1, deckCount)

        return VStack(spacing: 12) {
            GeometryReader { geo in
                let usableW = max(cardWidth, geo.size.width - 16)
                let step = slots > 1
                    ? min(cardWidth * 0.68, (usableW - cardWidth) / CGFloat(slots - 1))
                    : 0
                let totalW = cardWidth + step * CGFloat(max(0, slots - 1))
                let startX = (geo.size.width - totalW) / 2 + cardWidth / 2

                ZStack {
                    ForEach(0..<slots, id: \.self) { slot in
                        let mid = Double(slots - 1) / 2.0
                        let delta = Double(slot) - mid
                        let deckIndex = min(
                            safeDeckCount - 1,
                            max(0, (slot * max(1, safeDeckCount - 1)) / max(1, slots - 1))
                        )

                        Button {
                            guard enabled else { return }
                            onCutIndex(deckIndex)
                        } label: {
                            PlayingCardBackView(style: .burgundy, width: cardWidth)
                                .rotationEffect(.degrees(delta * 1.6))
                                .offset(y: CGFloat(delta * delta) * 0.45)
                        }
                        .buttonStyle(DeckSliceButtonStyle(enabled: enabled))
                        .disabled(!enabled)
                        .position(x: startX + CGFloat(slot) * step, y: geo.size.height / 2)
                        .zIndex(Double(slot))
                        .accessibilityLabel("Cut card \(slot + 1)")
                    }
                }
            }
            .frame(height: profile.isWide ? 114 : 96)

            HStack(spacing: 6) {
                Image(systemName: enabled ? "hand.tap.fill" : "clock")
                    .font(.caption.weight(.semibold))
                Text(prompt)
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(enabled ? HousePalette.brass : HousePalette.textMuted)
            .padding(.top, 2)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
    }

    private func showHandWithStarterRow(cards: [WireCard], starter: WireCard, isWide: Bool) -> some View {
        HStack(alignment: .center, spacing: isWide ? 16 : 8) {
            HStack(spacing: isWide ? 6 : 4) {
                ForEach(cards) { card in
                    PlayingCardView(
                        card: card.toPitchCard(),
                        prefs: prefs,
                        size: isWide ? .table : .crest
                    )
                }
            }

            Rectangle()
                .fill(HousePalette.hairlineStrong)
                .frame(width: 1, height: isWide ? 74 : 58)

            starterMiniColumn(starter: starter, isWide: isWide)
        }
        .padding(.vertical, 4)
    }

    private func starterMiniColumn(starter: WireCard, isWide: Bool) -> some View {
        VStack(spacing: 4) {
            PlayingCardView(
                card: starter.toPitchCard(),
                prefs: prefs,
                size: isWide ? .table : .crest,
                isWinnerHighlighted: true
            )
            Text("Starter")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(HousePalette.brass)
        }
    }

    private func scoreBreakdownBox(items: [CribbageScoreItemWire], total: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if items.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "minus.circle")
                        .foregroundStyle(HousePalette.textMuted)
                    Text("0 points")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HousePalette.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(HousePalette.baizeEdge.opacity(0.70), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(spacing: 8) {
                        Text(item.label)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(HousePalette.textPrimary)
                        Spacer()
                        Text("+\(item.points)")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(HousePalette.brass)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(HousePalette.baizeEdge.opacity(0.70), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }
    }

    private func scoredShowSummaryRow(entry: CribbageScoredShowWire, isWide: Bool) -> some View {
        let title = "\(possessiveName(for: entry.owner)) \(entry.isCrib ? "Crib" : "Hand")"
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(HousePalette.textPrimary)
                Spacer()
                Text("+\(entry.awardedPoints) pts")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(HousePalette.brassInk)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(HousePalette.brass, in: Capsule())
            }

            showHandWithStarterRow(cards: entry.cards, starter: entry.starter, isWide: isWide)

            if entry.score.items.isEmpty {
                Text("0 pts")
                    .font(.caption)
                    .foregroundStyle(HousePalette.textMuted)
            } else {
                Text(entry.score.breakdown.joined(separator: "  ·  "))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(HousePalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let mugger = entry.mugginsBy, entry.mugginsPoints > 0 {
                Text("Muggins! \(displayName(for: mugger)) +\(entry.mugginsPoints) pts")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(HousePalette.alertCoral)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(HousePalette.well.opacity(0.76))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(HousePalette.hairline, lineWidth: 1)
        )
    }
}

// MARK: - Tactile Circular 31 Running-Count Dial

private struct CribbageCountDial: View {
    let count: Int
    var diameter: CGFloat = 84

    private var progress: CGFloat {
        min(1.0, max(0.0, CGFloat(count) / 31.0))
    }

    private var isMilestone: Bool {
        count == 15 || count == 31
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [HousePalette.baizeEdge, HousePalette.well],
                        center: .center,
                        startRadius: 4,
                        endRadius: diameter * 0.54
                    )
                )
                .shadow(color: Color.black.opacity(0.38), radius: 6, y: 3)

            // Recessed gauge track
            Circle()
                .stroke(HousePalette.hairlineStrong, lineWidth: diameter * 0.068)
                .padding(diameter * 0.07)

            // Subtle 15-point milestone tick on the ring (~174° clockwise from top)
            Circle()
                .trim(from: (15.0 / 31.0) - 0.012, to: (15.0 / 31.0) + 0.012)
                .stroke(
                    HousePalette.brass.opacity(count >= 15 ? 0.95 : 0.40),
                    style: StrokeStyle(lineWidth: diameter * 0.08, lineCap: .butt)
                )
                .rotationEffect(.degrees(-90))
                .padding(diameter * 0.07)

            // Active progress arc toward 31
            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    isMilestone ? HousePalette.brass : HousePalette.brass.opacity(0.86),
                    style: StrokeStyle(lineWidth: diameter * 0.068, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .padding(diameter * 0.07)
                .animation(.spring(response: 0.30, dampingFraction: 0.80), value: count)

            // Outer bezel hairline
            Circle()
                .strokeBorder(
                    isMilestone ? HousePalette.brass.opacity(0.80) : HousePalette.hairline,
                    lineWidth: isMilestone ? 1.5 : 1.0
                )

            // Centered running-count readout (clearly labeled COUNT so it is never confused with game score)
            VStack(spacing: -2) {
                Text("COUNT")
                    .font(.system(size: max(7, diameter * 0.095), weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(HousePalette.textMuted)
                Text("\(count)")
                    .font(.system(size: diameter * 0.32, weight: .bold, design: .serif).monospacedDigit())
                    .foregroundStyle(isMilestone ? HousePalette.brass : HousePalette.textPrimary)
                Text("/ 31")
                    .font(.system(size: diameter * 0.125, weight: .semibold).monospacedDigit())
                    .foregroundStyle(HousePalette.textMuted)
            }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Running count \(count) of 31")
    }
}

// MARK: - Responsive Geometry-Safe Hand Fan & Pegging Pile

private struct CribbageHandFan: View {
    let cards: [WireCard]
    let prefs: PersonalPrefs
    let cardSize: PlayingCardView.CardSize
    let isPlayable: (WireCard) -> Bool
    let isDimmed: (WireCard) -> Bool
    let isSelected: (WireCard) -> Bool
    let onTap: (WireCard) -> Void

    private var estimatedCardWidth: CGFloat {
        let indexScale: CGFloat = {
            switch prefs.indexSize {
            case .standard: return 1.0
            case .large: return 1.14
            case .extraLarge: return 1.28
            }
        }()
        let prefFactor: CGFloat = (cardSize == .crest || cardSize == .mini) ? 1.0 : (1.0 + (indexScale - 1.0) * 0.42)
        return cardSize.baseWidth * prefFactor
    }

    var body: some View {
        GeometryReader { geo in
            let n = cards.count
            let cw = estimatedCardWidth
            let maxAvail = max(cw, geo.size.width - 16)
            let idealStep = cw * (n <= 4 ? 0.94 : 0.72)
            let step: CGFloat = n > 1
                ? min(idealStep, max(24, (maxAvail - cw) / CGFloat(n - 1)))
                : 0
            let totalW = cw + step * CGFloat(max(0, n - 1))
            let startX = (geo.size.width - totalW) / 2 + cw / 2
            let centerY = geo.size.height * 0.56

            ZStack {
                ForEach(Array(cards.enumerated()), id: \.element.id) { idx, card in
                    let mid = Double(max(1, n) - 1) / 2.0
                    let delta = Double(idx) - mid
                    let playable = isPlayable(card)
                    let selected = isSelected(card)
                    let dimmed = isDimmed(card)

                    PlayingCardView(
                        card: card.toPitchCard(),
                        prefs: prefs,
                        size: cardSize,
                        isPlayable: playable,
                        isDimmed: dimmed,
                        isSelected: selected
                    ) {
                        onTap(card)
                    }
                    .rotationEffect(.degrees(delta * (n <= 4 ? 2.4 : 2.0)))
                    .offset(y: CGFloat(delta * delta) * 1.4)
                    .position(x: startX + CGFloat(idx) * step, y: centerY)
                    .zIndex(selected ? Double(n + idx) : Double(idx))
                }
            }
            .animation(.spring(response: 0.26, dampingFraction: 0.78), value: cards.map(\.id))
        }
    }
}

private struct CribbagePeggingPileRow: View {
    let pile: [CribbagePegPlayCardWire]
    let seatID: String
    let prefs: PersonalPrefs
    let isWide: Bool

    var body: some View {
        GeometryReader { geo in
            let n = pile.count
            let cw: CGFloat = isWide ? 68 : 54
            let maxAvail = max(cw, geo.size.width - 16)
            let idealStep: CGFloat = isWide ? 58 : 44
            let step: CGFloat = n > 1
                ? min(idealStep, max(22, (maxAvail - cw) / CGFloat(n - 1)))
                : 0
            let totalW = cw + step * CGFloat(max(0, n - 1))
            let startX = (geo.size.width - totalW) / 2 + cw / 2

            ZStack {
                ForEach(Array(pile.enumerated()), id: \.element.id) { idx, entry in
                    let isLast = (idx == n - 1)
                    VStack(spacing: 3) {
                        PlayingCardView(
                            card: entry.card.toPitchCard(),
                            prefs: prefs,
                            size: isWide ? .table : .crest,
                            isWinnerHighlighted: isLast
                        )
                        Text(entry.seat == seatID ? "You" : entry.seat)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(entry.seat == seatID ? HousePalette.brass : HousePalette.textMuted)
                            .lineLimit(1)
                    }
                    .position(x: startX + CGFloat(idx) * step, y: geo.size.height / 2)
                    .zIndex(Double(idx))
                }
            }
        }
    }
}

private struct DeckSliceButtonStyle: ButtonStyle {
    let enabled: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && enabled ? 1.07 : 1.0)
            .offset(y: configuration.isPressed && enabled ? -10 : 0)
            .opacity(enabled ? 1.0 : 0.78)
            .animation(.spring(response: 0.20, dampingFraction: 0.72), value: configuration.isPressed)
    }
}
