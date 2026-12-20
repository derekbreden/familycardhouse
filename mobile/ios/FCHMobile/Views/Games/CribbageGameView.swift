import SwiftUI
import FCHMobileCore

/// 100%-native SwiftUI Cribbage table for Family Card House (2, 3, or 4 players).
/// Pairs a phone-readable walnut dual-peg 121 board with calm, single-beat phase stages
/// for cutting, discarding to the crib, pegging up to 31, and counting hands & crib.
struct CribbageGameView: View {
    let snapshot: SeatViewSnapshot
    let state: CribbageSeatState
    let seatID: String
    let isSolo: Bool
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
        state.seats.filter { $0 != seatID }
    }

    private func displayName(for seat: String) -> String {
        if seat == seatID {
            return "You"
        }
        return seat
    }

    private func possessiveName(for seat: String) -> String {
        if seat == seatID {
            return "Your"
        }
        return "\(seat)’s"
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

    private func pegColor(for track: CribbagePegTrackWire, index: Int) -> Color {
        if trackIsMine(track) {
            return HousePalette.brass
        }
        if index == 2 {
            return Color(red: 125.0 / 255.0, green: 198.0 / 255.0, blue: 226.0 / 255.0)
        }
        return HousePalette.alertCoral
    }

    private var orderedTracks: [CribbagePegTrackWire] {
        let mine = state.tracks.filter { trackIsMine($0) }
        let others = state.tracks.filter { !trackIsMine($0) }
        return mine + others
    }

    // MARK: - Root Body

    var body: some View {
        GeometryReader { geo in
            let isWide = geo.size.width >= 600
            VStack(spacing: isWide ? 14 : 10) {
                cribbageBoardPanel(isWide: isWide)

                Group {
                    if snapshot.finished || snapshot.phase == "finished" {
                        finishedStage(isWide: isWide)
                    } else {
                        switch snapshot.phase {
                        case "cut_for_dealer":
                            cutForDealerStage(isWide: isWide)
                        case "discard_to_crib":
                            discardToCribStage(isWide: isWide)
                        case "cut_starter":
                            cutStarterStage(isWide: isWide)
                        case "pegging":
                            peggingStage(isWide: isWide)
                        case "show":
                            showStage(isWide: isWide)
                        case "hand_summary":
                            handSummaryStage(isWide: isWide)
                        default:
                            fallbackStage
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .padding(.horizontal, isWide ? 24 : 12)
            .padding(.top, 4)
            .padding(.bottom, isWide ? 22 : 18)
            .frame(maxWidth: isWide ? 740 : .infinity, maxHeight: .infinity, alignment: .top)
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

    // MARK: - Top Phone-Readable Dual-Peg 121 Board

    private func cribbageBoardPanel(isWide: Bool) -> some View {
        let tracks = orderedTracks

        return VStack(spacing: isWide ? 10 : 8) {
            // Crisp Numeric Score Header Row + Dealer Badge
            HStack(spacing: 8) {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                    let isMine = trackIsMine(track)
                    let color = pegColor(for: track, index: idx)
                    let isDealerTrack = state.dealer.map { track.members.contains($0) } ?? false

                    HStack(spacing: 6) {
                        Circle()
                            .fill(color)
                            .frame(width: 9, height: 9)
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.7))

                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 3.5) {
                                if isSolo && !isMine {
                                    Image(systemName: "cpu")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(HousePalette.textMuted)
                                }
                                Text(trackLabel(for: track))
                                    .font(.system(size: isWide ? 15 : 13.5, weight: .semibold))
                                    .foregroundStyle(isMine ? HousePalette.textPrimary : HousePalette.textSecondary)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            if isDealerTrack {
                                Text("Dealer")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(HousePalette.brass)
                            }
                        }

                        Spacer(minLength: 4)

                        Text("\(track.frontPeg)")
                            .font(.system(size: isWide ? 22 : 19, weight: .bold, design: .serif).monospacedDigit())
                            .foregroundStyle(color)
                    }
                    .padding(.horizontal, isWide ? 12 : 9)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(HousePalette.baizeEdge.opacity(0.65))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(
                                (isMyTurnToPeg && isMine) ? HousePalette.brass.opacity(0.65) : HousePalette.hairline,
                                lineWidth: (isMyTurnToPeg && isMine) ? 1.4 : 1
                            )
                    )
                }
            }

            // Walnut Dual-Peg 121 Track drawn cleanly in SwiftUI Canvas
            VStack(spacing: 3) {
                Canvas { ctx, sz in
                    let padX: CGFloat = 14
                    let trackW = max(1, sz.width - padX * 2)
                    let topPad: CGFloat = 8
                    let botPad: CGFloat = 8
                    let usableH = max(1, sz.height - topPad - botPad)
                    let laneCount = max(1, tracks.count)

                    // Rich inlaid walnut rail surface
                    let railRect = CGRect(x: 0, y: 0, width: sz.width, height: sz.height)
                    let railPath = Path(roundedRect: railRect, cornerRadius: 10)
                    ctx.fill(
                        railPath,
                        with: .linearGradient(
                            Gradient(colors: [
                                Color(red: 64.0 / 255.0, green: 40.0 / 255.0, blue: 26.0 / 255.0),
                                Color(red: 40.0 / 255.0, green: 24.0 / 255.0, blue: 15.0 / 255.0),
                            ]),
                            startPoint: .zero,
                            endPoint: CGPoint(x: 0, y: sz.height)
                        )
                    )
                    ctx.stroke(railPath, with: .color(HousePalette.brass.opacity(0.32)), lineWidth: 1)

                    // Subtle street dividers (30 / 60 / 90)
                    let milestones: [Int] = targetScore == 121
                        ? [30, 60, 90]
                        : [targetScore / 4, targetScore / 2, (targetScore * 3) / 4]
                    for m in milestones {
                        let frac = CGFloat(m) / CGFloat(targetScore)
                        let mx = padX + trackW * frac
                        var div = Path()
                        div.move(to: CGPoint(x: mx, y: 4))
                        div.addLine(to: CGPoint(x: mx, y: sz.height - 4))
                        ctx.stroke(div, with: .color(HousePalette.brass.opacity(0.18)), lineWidth: 0.8)
                    }

                    // Skunk line marker (91 on standard 121 board)
                    if state.rules.enableSkunkTracking && skunkThreshold > 0 && skunkThreshold < targetScore {
                        let sFrac = CGFloat(skunkThreshold) / CGFloat(targetScore)
                        let sx = padX + trackW * sFrac
                        var skunkLine = Path()
                        skunkLine.move(to: CGPoint(x: sx, y: 3))
                        skunkLine.addLine(to: CGPoint(x: sx, y: sz.height - 3))
                        ctx.stroke(
                            skunkLine,
                            with: .color(HousePalette.alertCoral.opacity(0.55)),
                            style: StrokeStyle(lineWidth: 1.2, dash: [3, 2.5])
                        )
                    }

                    // Finish peg hole halo at 121
                    let finishX = padX + trackW
                    let finishRing = CGRect(x: finishX - 5.5, y: sz.height / 2 - 5.5, width: 11, height: 11)
                    ctx.stroke(Path(ellipseIn: finishRing), with: .color(HousePalette.brass.opacity(0.60)), lineWidth: 1.1)

                    // Draw drilled hole lanes and dual pegs (back + front) for each team
                    let holeSegments = 24
                    for (idx, track) in tracks.enumerated() {
                        let laneY: CGFloat = laneCount == 1
                            ? sz.height / 2
                            : topPad + usableH * (CGFloat(idx) + 0.5) / CGFloat(laneCount)

                        // Recessed guide groove
                        var groove = Path()
                        groove.move(to: CGPoint(x: padX, y: laneY))
                        groove.addLine(to: CGPoint(x: padX + trackW, y: laneY))
                        ctx.stroke(groove, with: .color(Color.black.opacity(0.36)), lineWidth: 3.5)

                        // Drilled peg holes
                        for h in 0...holeSegments {
                            let hx = padX + trackW * CGFloat(h) / CGFloat(holeSegments)
                            let holeRect = CGRect(x: hx - 1.35, y: laneY - 1.35, width: 2.7, height: 2.7)
                            ctx.fill(
                                Path(ellipseIn: holeRect),
                                with: .color(Color(red: 16.0 / 255.0, green: 9.0 / 255.0, blue: 6.0 / 255.0))
                            )
                        }

                        let color = pegColor(for: track, index: idx)
                        let backFrac = CGFloat(min(targetScore, max(0, track.backPeg))) / CGFloat(targetScore)
                        let frontFrac = CGFloat(min(targetScore, max(0, track.frontPeg))) / CGFloat(targetScore)
                        let rawBackX = padX + trackW * backFrac
                        let frontX = padX + trackW * frontFrac
                        let backX = (track.backPeg == track.frontPeg) ? max(padX - 4, rawBackX - 5.5) : rawBackX

                        // Warm progress bar from 0 to front peg
                        if frontX > padX {
                            var progress = Path()
                            progress.move(to: CGPoint(x: padX, y: laneY))
                            progress.addLine(to: CGPoint(x: frontX, y: laneY))
                            ctx.stroke(progress, with: .color(color.opacity(0.38)), lineWidth: 2.4)
                        }

                        // Highlight segment showing last peg jump (back -> front)
                        if frontX > backX + 1 {
                            var jump = Path()
                            jump.move(to: CGPoint(x: backX, y: laneY))
                            jump.addLine(to: CGPoint(x: frontX, y: laneY))
                            ctx.stroke(jump, with: .color(color.opacity(0.85)), lineWidth: 2.8)
                        }

                        // Back peg (trailing reference peg)
                        let backR: CGFloat = 3.6
                        let backRect = CGRect(x: backX - backR, y: laneY - backR, width: backR * 2, height: backR * 2)
                        ctx.fill(Path(ellipseIn: backRect), with: .color(color.opacity(0.70)))
                        ctx.stroke(Path(ellipseIn: backRect), with: .color(Color.black.opacity(0.55)), lineWidth: 0.9)

                        // Front peg (leading peg with specular highlight)
                        let frontR: CGFloat = 5.2
                        let frontRect = CGRect(x: frontX - frontR, y: laneY - frontR, width: frontR * 2, height: frontR * 2)
                        ctx.fill(Path(ellipseIn: frontRect), with: .color(color))
                        ctx.stroke(Path(ellipseIn: frontRect), with: .color(Color.white.opacity(0.72)), lineWidth: 1.1)

                        let specRect = CGRect(x: frontX - 2.0, y: laneY - 2.4, width: 2.2, height: 2.2)
                        ctx.fill(Path(ellipseIn: specRect), with: .color(Color.white.opacity(0.65)))
                    }
                }
                .frame(height: tracks.count > 2 ? 48 : 38)

                // Scale Labels (0 · 30 · 60 · 90 · S · 121)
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
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .foregroundStyle(HousePalette.textMuted)
                .padding(.horizontal, 10)
            }
        }
        .padding(isWide ? 12 : 10)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(HousePalette.well.opacity(0.84))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(HousePalette.hairlineStrong, lineWidth: 1)
        )
    }

    // MARK: - Phase 1: Cut For Dealer

    private func cutForDealerStage(isWide: Bool) -> some View {
        let visibleCuts = !state.currentCuts.isEmpty ? state.currentCuts : state.lastCutResult
        let isTieRecut = state.currentCuts.isEmpty && !state.lastCutResult.isEmpty

        return VStack(spacing: isWide ? 20 : 14) {
            phaseBanner(
                title: isTieRecut ? "Tie — Cut Again for Dealer" : "Cut for First Dealer",
                subtitle: state.legal.canCutForDealer
                    ? "Tap anywhere on the deck to cut for first dealer — lowest card deals (Ace is low)."
                    : "Waiting for the remaining player to cut…"
            )

            if !visibleCuts.isEmpty {
                VStack(spacing: 8) {
                    Text(isTieRecut ? "PREVIOUS TIED CUT" : "CUT CARDS DRAWN")
                        .font(.caption2.weight(.bold))
                        .tracking(1.0)
                        .foregroundStyle(HousePalette.textMuted)

                    HStack(spacing: isWide ? 24 : 16) {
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
                                    .background(HousePalette.well.opacity(0.80), in: Capsule())
                            }
                        }
                    }
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(HousePalette.well.opacity(0.55))
                )
            }

            Spacer(minLength: 4)

            deckCutStrip(
                deckCount: state.deckCount,
                enabled: state.legal.canCutForDealer,
                prompt: state.legal.canCutForDealer ? "Tap any card to cut" : "Cut submitted",
                isWide: isWide
            ) { idx in
                HouseHaptics.medium()
                onAction(["action": "cut_for_dealer", "index": .from(idx)])
            }

            Spacer(minLength: 6)
        }
    }

    // MARK: - Phase 2: Discard To Crib

    private func discardToCribStage(isWide: Bool) -> some View {
        let req = max(1, state.legal.requiredDiscards)
        let isMyCrib = (state.dealer == seatID)
        let dealerLabel = state.dealer.map { displayName(for: $0) } ?? "Dealer"
        let cribTitle = isMyCrib ? "Your Crib (Dealer)" : "\(dealerLabel)’s Crib"
        let selectionSubtitle: String = {
            if state.legal.canDiscard {
                return "Keep 4 cards · Move \(req) permanently to the crib (\(selectedDiscardIDs.count)/\(req))"
            }
            return "Your cards are tucked in — waiting for \(opponentSeats.map { displayName(for: $0) }.joined(separator: " & "))…"
        }()

        return VStack(spacing: isWide ? 16 : 12) {
            // Plain Crib Ownership Banner
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: isMyCrib ? "star.circle.fill" : "tray.and.arrow.down.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isMyCrib ? HousePalette.brass : HousePalette.textSecondary)
                    Text(cribTitle)
                        .font(.system(size: isWide ? 20 : 17, weight: .bold, design: .serif))
                        .foregroundStyle(isMyCrib ? HousePalette.brass : HousePalette.textPrimary)
                    if state.handNumber > 0 {
                        Text("Hand \(state.handNumber)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(HousePalette.textMuted)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(HousePalette.baizeEdge.opacity(0.8), in: Capsule())
                    }
                }

                Text(selectionSubtitle)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(HousePalette.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(HousePalette.well.opacity(0.76))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isMyCrib ? HousePalette.brass.opacity(0.45) : HousePalette.hairline, lineWidth: 1)
            )

            Spacer(minLength: 4)

            // Center Visual Crib Tray
            VStack(spacing: 8) {
                Text(isMyCrib ? "YOUR CRIB BONUS HAND" : "\(dealerLabel.uppercased())’S CRIB")
                    .font(.caption2.weight(.bold))
                    .tracking(1.0)
                    .foregroundStyle(HousePalette.textMuted)

                HStack(spacing: 8) {
                    let filled = min(4, state.cribCount + selectedDiscardIDs.count)
                    ForEach(0..<4, id: \.self) { slot in
                        if slot < state.cribCount {
                            PlayingCardBackView(style: .burgundy, width: isWide ? 54 : 46)
                        } else if slot < filled {
                            PlayingCardBackView(style: .ochre, width: isWide ? 54 : 46)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(HousePalette.brass, lineWidth: 1.5)
                                )
                                .offset(y: -4)
                        } else {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(
                                    HousePalette.hairlineStrong,
                                    style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])
                                )
                                .frame(width: isWide ? 54 : 46, height: (isWide ? 54 : 46) * 1.4)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(HousePalette.well.opacity(0.40))
                                )
                        }
                    }
                }
                .padding(.vertical, 4)

                Text(
                    isMyCrib
                        ? "Scored after hands using these 4 cards + the shared Starter."
                        : "Keep your best 4 cards — \(dealerLabel) scores the crib + Starter."
                )
                .font(.caption)
                .foregroundStyle(HousePalette.textMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 10)
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(HousePalette.well.opacity(0.54))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(HousePalette.hairline, lineWidth: 1)
            )

            Spacer(minLength: 4)

            // Fanned Interactive Hand (6 or 5 cards)
            CribbageHandFan(
                cards: state.myHand,
                prefs: prefs,
                cardSize: isWide ? .hand : .hand,
                isPlayable: { _ in state.legal.canDiscard },
                isDimmed: { _ in false },
                isSelected: { selectedDiscardIDs.contains($0.id) },
                onTap: { card in
                    guard state.legal.canDiscard else { return }
                    toggleDiscardSelection(card.id, required: req)
                }
            )
            .frame(height: isWide ? 168 : 154)

            // Brushed-Brass Tuck Action Button
            if state.legal.canDiscard {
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
                        Text("Tuck \(req) into Crib")
                    }
                }
                .buttonStyle(BrassPrimaryButtonStyle())
                .disabled(selectedDiscardIDs.count != req)
            }
        }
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

    private func cutStarterStage(isWide: Bool) -> some View {
        let cutter = snapshot.activeSeats.first.map { displayName(for: $0) } ?? "Opponent"

        return VStack(spacing: isWide ? 18 : 12) {
            phaseBanner(
                title: "Cut the Starter Card",
                subtitle: state.legal.canCutStarter
                    ? "Tap the deck to cut the shared Starter card — a Jack scores Dealer +2 for His Heels!"
                    : "Waiting for \(cutter) to cut the shared Starter card…"
            )

            Spacer(minLength: 4)

            deckCutStrip(
                deckCount: state.deckCount,
                enabled: state.legal.canCutStarter,
                prompt: state.legal.canCutStarter ? "Tap any card to turn the Starter" : "Waiting for \(cutter)…",
                isWide: isWide
            ) { idx in
                HouseHaptics.medium()
                onAction(["action": "cut_starter", "index": .from(idx)])
            }

            Spacer(minLength: 4)

            if !state.myHand.isEmpty {
                VStack(spacing: 6) {
                    Text("YOUR KEPT HAND")
                        .font(.caption2.weight(.bold))
                        .tracking(1.0)
                        .foregroundStyle(HousePalette.textMuted)

                    CribbageHandFan(
                        cards: state.myHand,
                        prefs: prefs,
                        cardSize: .table,
                        isPlayable: { _ in false },
                        isDimmed: { _ in false },
                        isSelected: { _ in false },
                        onTap: { _ in }
                    )
                    .frame(height: 112)
                }
            }
        }
    }

    // MARK: - Phase 4: Pegging

    private func peggingStage(isWide: Bool) -> some View {
        let activeSeat = snapshot.activeSeats.first
        let turnText: String = {
            if isMyTurnToPeg {
                return state.legal.canGo ? "Cannot stay under 31 — say “Go”" : "Your Turn — Tap a card to peg"
            }
            if let active = activeSeat {
                return "\(displayName(for: active))’s turn to peg…"
            }
            return "Pegging in progress…"
        }()

        return VStack(spacing: isWide ? 14 : 10) {
            // Opponent Card Counts + Turn Indicator Pill
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(isMyTurnToPeg ? HousePalette.brass : HousePalette.textMuted)
                        .frame(width: 7.5, height: 7.5)
                    Text(turnText)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isMyTurnToPeg ? HousePalette.brass : HousePalette.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                Spacer(minLength: 4)

                ForEach(opponentSeats, id: \.self) { opp in
                    let cnt = state.handCounts[opp] ?? 0
                    HStack(spacing: 4) {
                        if isSolo {
                            Image(systemName: "cpu")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(HousePalette.textMuted)
                        }
                        Text("\(displayName(for: opp)) · \(cnt) \(cnt == 1 ? "card" : "cards")")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(HousePalette.textSecondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(HousePalette.well.opacity(0.75), in: Capsule())
                    .overlay(Capsule().strokeBorder(HousePalette.hairline, lineWidth: 1))
                }
            }
            .padding(.horizontal, 4)

            // Center Pegging Stage: Starter Card + Running Count (X / 31) + Last Callout + Played Pile
            VStack(spacing: isWide ? 14 : 10) {
                HStack(alignment: .center, spacing: isWide ? 20 : 12) {
                    // Left: Face-up Starter Card
                    VStack(spacing: 5) {
                        if let starter = state.starter {
                            PlayingCardView(
                                card: starter.toPitchCard(),
                                prefs: prefs,
                                size: .table
                            )
                        } else {
                            PlayingCardBackView(style: .burgundy, width: 64)
                        }
                        Text("Starter")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(HousePalette.brass)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(HousePalette.baizeEdge.opacity(0.85), in: Capsule())
                    }

                    // Center/Right: Bold Running Count Medallion + Pegging Callout
                    VStack(spacing: 8) {
                        HStack(spacing: 12) {
                            VStack(spacing: 1) {
                                Text("RUNNING COUNT")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .tracking(0.8)
                                    .foregroundStyle(HousePalette.textMuted)
                                HStack(alignment: .firstTextBaseline, spacing: 2) {
                                    Text("\(state.runningCount)")
                                        .font(.system(size: isWide ? 38 : 34, weight: .bold, design: .serif).monospacedDigit())
                                        .foregroundStyle(
                                            (state.runningCount == 15 || state.runningCount == 31)
                                                ? HousePalette.brass
                                                : HousePalette.textPrimary
                                        )
                                    Text("/ 31")
                                        .font(.system(size: isWide ? 15 : 13, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(HousePalette.textMuted)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(HousePalette.baizeEdge.opacity(0.92))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(
                                        (state.runningCount == 15 || state.runningCount == 31)
                                            ? HousePalette.brass
                                            : HousePalette.hairlineStrong,
                                        lineWidth: 1.4
                                    )
                            )

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Crib: \(state.cribCount) cards")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(HousePalette.textSecondary)
                                if let dealer = state.dealer {
                                    Text("\(possessiveName(for: dealer)) crib")
                                        .font(.caption2)
                                        .foregroundStyle(HousePalette.textMuted)
                                }
                            }
                            Spacer(minLength: 0)
                        }

                        // Last Pegging Callout Pill
                        peggingCalloutBanner

                        Text("Score +2 on 15, 31, pairs, or runs")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(HousePalette.textMuted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                Divider()
                    .overlay(HousePalette.hairline)

                // Played Pegging Pile
                VStack(spacing: 6) {
                    if state.peggingPile.isEmpty {
                        Text(state.runningCount == 0 ? "Fresh count — lead any card to start pegging" : "Count reset to 0")
                            .font(.subheadline)
                            .foregroundStyle(HousePalette.textMuted)
                            .frame(maxWidth: .infinity)
                            .frame(height: isWide ? 116 : 96)
                    } else {
                        CribbagePeggingPileRow(
                            pile: state.peggingPile,
                            seatID: seatID,
                            prefs: prefs,
                            isWide: isWide
                        )
                        .frame(height: isWide ? 122 : 106)
                    }
                }
            }
            .padding(isWide ? 16 : 12)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(HousePalette.well.opacity(0.64))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(HousePalette.hairline, lineWidth: 1)
            )

            Spacer(minLength: 2)

            // Unmistakable "Say Go" Button Right Above Hand
            if state.legal.canGo {
                Button {
                    HouseHaptics.medium()
                    onAction(["action": "go"])
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "hand.raised.fill")
                        Text("Say “Go”")
                    }
                }
                .buttonStyle(BrassPrimaryButtonStyle())
            }

            // Bottom Hand: Playable Cards Lifted, Over-31 Cards Dimmed
            if state.myHand.isEmpty {
                Text("All your cards are played — finishing the pegging round…")
                    .font(.subheadline)
                    .foregroundStyle(HousePalette.textSecondary)
                    .padding(.vertical, 24)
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
                .frame(height: isWide ? 164 : 150)
            }
        }
    }

    @ViewBuilder
    private var peggingCalloutBanner: some View {
        if state.peggingPile.isEmpty && !snapshot.summary.isEmpty {
            let scored = snapshot.summary.contains("pegs")
                || snapshot.summary.contains("Heels")
                || snapshot.summary.contains("+1")
                || snapshot.summary.contains("+2")
                || snapshot.summary.contains("31")
            HStack(spacing: 6) {
                Image(systemName: scored ? "sparkles" : "info.circle")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(scored ? HousePalette.brass : HousePalette.textMuted)
                Text(snapshot.summary)
                    .font(.caption.weight(scored ? .bold : .medium))
                    .foregroundStyle(scored ? HousePalette.brass : HousePalette.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(scored ? HousePalette.brassSoft : HousePalette.baizeEdge.opacity(0.60))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(scored ? HousePalette.brass.opacity(0.50) : HousePalette.hairline, lineWidth: 1)
            )
        } else if let last = state.peggingLog.last {
            let scored = last.pointsScored > 0
            let reasonText = last.reasons.isEmpty
                ? "\(displayName(for: last.seat)) played \(last.card.shortLabel) → \(last.runningCount)"
                : "\(displayName(for: last.seat)): \(last.reasons.joined(separator: " · "))"
            HStack(spacing: 6) {
                Image(systemName: scored ? "sparkles" : "clock.arrow.circlepath")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(scored ? HousePalette.brass : HousePalette.textMuted)
                Text(reasonText)
                    .font(.caption.weight(scored ? .bold : .medium))
                    .foregroundStyle(scored ? HousePalette.brass : HousePalette.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(scored ? HousePalette.brassSoft : HousePalette.baizeEdge.opacity(0.65))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(scored ? HousePalette.brass.opacity(0.50) : HousePalette.hairline, lineWidth: 1)
            )
        }
    }

    // MARK: - Phase 5: Show (Counting Hands & Crib)

    private func showStage(isWide: Bool) -> some View {
        let isCountAloud = (state.rules.scoringMode == "count_aloud")
            || state.legal.canClaimCount
            || state.legal.canAcceptCount
            || (state.currentShow?.cards != nil)

        return VStack(spacing: isWide ? 14 : 10) {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    if isCountAloud, let show = state.currentShow {
                        countAloudShowCard(show: show, isWide: isWide)
                    } else if let latest = state.scoredShows.last {
                        verifiedScoredShowCard(entry: latest, nextShow: state.currentShow, isWide: isWide)
                    } else if let upcoming = state.currentShow {
                        readyToScoreShowCard(show: upcoming, isWide: isWide)
                    } else {
                        phaseBanner(title: "The Show", subtitle: snapshot.summary)
                    }
                }
            }

            // Pinned Show Controls
            if state.legal.canAdvanceShow {
                Button {
                    HouseHaptics.medium()
                    onAction(["action": "advance_show"])
                } label: {
                    HStack(spacing: 8) {
                        Text("Continue")
                        Image(systemName: "arrow.right")
                            .font(.subheadline.weight(.bold))
                    }
                }
                .buttonStyle(BrassPrimaryButtonStyle())
            } else if state.legal.canClaimCount {
                countAloudClaimControls
            } else if state.legal.canAcceptCount {
                countAloudVerifyControls
            } else {
                Text(snapshot.summary)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(HousePalette.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 10)
            }
        }
    }

    private func verifiedScoredShowCard(
        entry: CribbageScoredShowWire,
        nextShow: CribbageCurrentShowWire?,
        isWide: Bool
    ) -> some View {
        let title = "\(possessiveName(for: entry.owner)) \(entry.isCrib ? "Crib (Bonus Hand)" : "Hand")"
        return VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: isWide ? 22 : 19, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)
                    if let next = nextShow {
                        Text("Up next: \(possessiveName(for: next.owner)) \(next.isCrib ? "Crib (Bonus Hand)" : "Hand")")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(HousePalette.textSecondary)
                    }
                }
                Spacer()
                Text("+\(entry.awardedPoints) pts")
                    .font(.system(size: isWide ? 22 : 19, weight: .bold, design: .serif).monospacedDigit())
                    .foregroundStyle(HousePalette.brassInk)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(HousePalette.brass, in: Capsule())
            }

            showHandWithStarterRow(cards: entry.cards, starter: entry.starter, isWide: isWide)

            scoreBreakdownBox(items: entry.score.items, total: entry.score.total)
        }
        .padding(isWide ? 16 : 13)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(HousePalette.well.opacity(0.76))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(HousePalette.brass.opacity(0.35), lineWidth: 1)
        )
    }

    private func readyToScoreShowCard(show: CribbageCurrentShowWire, isWide: Bool) -> some View {
        let title = "\(possessiveName(for: show.owner)) \(show.isCrib ? "Crib (Bonus Hand)" : "Hand")"
        let previewCards: [WireCard]? = (show.owner == seatID && !show.isCrib && !state.myHand.isEmpty) ? state.myHand : nil

        return VStack(spacing: 12) {
            VStack(spacing: 4) {
                Text("THE SHOW — COUNTING HANDS")
                    .font(.caption2.weight(.bold))
                    .tracking(1.0)
                    .foregroundStyle(HousePalette.brass)
                Text(title)
                    .font(.system(size: isWide ? 22 : 19, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)
                Text("Non-dealer counts first, then dealer’s hand, then dealer’s crib.")
                    .font(.caption)
                    .foregroundStyle(HousePalette.textSecondary)
                    .multilineTextAlignment(.center)
            }

            if let starter = state.starter {
                if let cards = previewCards {
                    showHandWithStarterRow(cards: cards, starter: starter, isWide: isWide)
                } else {
                    HStack(spacing: 14) {
                        HStack(spacing: -14) {
                            ForEach(0..<4, id: \.self) { _ in
                                PlayingCardBackView(style: .burgundy, width: isWide ? 56 : 48)
                            }
                        }
                        starterMiniColumn(starter: starter, isWide: isWide)
                    }
                    .padding(.vertical, 6)
                }
            }

            Text("Tap Continue to reveal and tally \(title).")
                .font(.subheadline)
                .foregroundStyle(HousePalette.textSecondary)
        }
        .padding(isWide ? 18 : 14)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(HousePalette.well.opacity(0.76))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(HousePalette.hairlineStrong, lineWidth: 1)
        )
    }

    private func countAloudShowCard(show: CribbageCurrentShowWire, isWide: Bool) -> some View {
        let title = "\(possessiveName(for: show.owner)) \(show.isCrib ? "Crib (Bonus Hand)" : "Hand")"
        return VStack(spacing: 12) {
            VStack(spacing: 4) {
                Text("COUNT ALOUD")
                    .font(.caption2.weight(.bold))
                    .tracking(1.0)
                    .foregroundStyle(HousePalette.brass)
                Text(title)
                    .font(.system(size: isWide ? 22 : 19, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)
                if let claimed = show.claimedPoints {
                    Text("\(displayName(for: show.owner)) claimed \(claimed) \(claimed == 1 ? "point" : "points")")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HousePalette.brass)
                } else {
                    Text(
                        state.legal.canClaimCount
                            ? "Count your fifteens, pairs, runs, flush & Nobs, then claim your total."
                            : "Waiting for \(displayName(for: show.owner)) to claim their count…"
                    )
                    .font(.caption)
                    .foregroundStyle(HousePalette.textSecondary)
                    .multilineTextAlignment(.center)
                }
            }

            if let cards = show.cards, let starter = state.starter {
                showHandWithStarterRow(cards: cards, starter: starter, isWide: isWide)
            }
        }
        .padding(isWide ? 18 : 14)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(HousePalette.well.opacity(0.76))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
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

    private func handSummaryStage(isWide: Bool) -> some View {
        VStack(spacing: isWide ? 14 : 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hand \(state.handNumber) Complete")
                        .font(.system(size: isWide ? 22 : 19, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)
                    Text("All hands & crib tallied on the board.")
                        .font(.caption)
                        .foregroundStyle(HousePalette.textSecondary)
                }
                Spacer()
            }
            .padding(.horizontal, 4)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 10) {
                    ForEach(Array(state.scoredShows.enumerated()), id: \.offset) { _, entry in
                        scoredShowSummaryRow(entry: entry, isWide: isWide)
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
            } else {
                Text("Waiting for next hand to be dealt…")
                    .font(.subheadline)
                    .foregroundStyle(HousePalette.textSecondary)
                    .padding(.vertical, 8)
            }
        }
    }

    // MARK: - Finished Stage

    private func finishedStage(isWide: Bool) -> some View {
        let winningTrack = state.tracks.first(where: { $0.teamID == state.winnerTeam })
            ?? state.tracks.max(by: { $0.frontPeg < $1.frontPeg })
        let iWon = winningTrack.map { trackIsMine($0) } ?? false
        let winnerTitle = iWon
            ? "You Won the Game!"
            : "\(winningTrack.map { trackLabel(for: $0) } ?? "Opponent") Won!"

        return ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                VStack(spacing: 8) {
                    Image(systemName: iWon ? "trophy.fill" : "flag.checkered")
                        .font(.system(size: 32))
                        .foregroundStyle(HousePalette.brass)

                    Text(winnerTitle)
                        .font(.system(size: isWide ? 28 : 24, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)

                    Text(snapshot.summary)
                        .font(.subheadline)
                        .foregroundStyle(HousePalette.textSecondary)
                        .multilineTextAlignment(.center)

                    // Skunk / Double Skunk callout if applicable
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
                            scoredShowSummaryRow(entry: entry, isWide: isWide)
                        }
                    }
                }
            }
        }
    }

    private var fallbackStage: some View {
        phaseBanner(title: "Cribbage", subtitle: snapshot.summary)
    }

    // MARK: - Reusable Subviews

    private func phaseBanner(title: String, subtitle: String) -> some View {
        VStack(spacing: 5) {
            Text(title)
                .font(.system(size: 19, weight: .bold, design: .serif))
                .foregroundStyle(HousePalette.textPrimary)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(HousePalette.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(HousePalette.well.opacity(0.76))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(HousePalette.hairline, lineWidth: 1)
        )
    }

    private func deckCutStrip(
        deckCount: Int,
        enabled: Bool,
        prompt: String,
        isWide: Bool,
        onCutIndex: @escaping (Int) -> Void
    ) -> some View {
        let slots = isWide ? 15 : 11
        let cardWidth: CGFloat = isWide ? 56 : 48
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
            .frame(height: isWide ? 114 : 96)

            HStack(spacing: 6) {
                Image(systemName: enabled ? "hand.tap.fill" : "clock")
                    .font(.caption.weight(.semibold))
                Text(prompt)
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(enabled ? HousePalette.brass : HousePalette.textMuted)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                (enabled ? HousePalette.brassSoft : HousePalette.well.opacity(0.7)),
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(enabled ? HousePalette.brass.opacity(0.45) : HousePalette.hairline, lineWidth: 1)
            )
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(HousePalette.well.opacity(0.60))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(enabled ? HousePalette.brass.opacity(0.35) : HousePalette.hairline, lineWidth: 1)
        )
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
                    Text("Zero points — no fifteens, pairs, runs, flush, or Nobs.")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(HousePalette.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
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
        let title = "\(possessiveName(for: entry.owner)) \(entry.isCrib ? "Crib (Bonus Hand)" : "Hand")"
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
                Text("No scoring combinations (0 pts)")
                    .font(.caption)
                    .foregroundStyle(HousePalette.textMuted)
            } else {
                Text(entry.score.breakdown.joined(separator: "  ·  "))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(HousePalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let mugger = entry.mugginsBy, entry.mugginsPoints > 0 {
                Text("Muggins! \(displayName(for: mugger)) claimed +\(entry.mugginsPoints) missed pts.")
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
            let idealStep = cw * (n <= 4 ? 0.94 : 0.68)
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
            let idealStep: CGFloat = isWide ? 56 : 44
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
