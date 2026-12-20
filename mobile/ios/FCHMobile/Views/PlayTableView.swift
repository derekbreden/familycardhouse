import SwiftUI
import FCHMobileCore

/// Tab 2: Full-viewport tactile offline table — real playable 5-handed 13-point 54-card Pitch
/// plus interactive 60fps finger-wash Rolling Green Shuffle.
struct PlayTableView: View {
    @Bindable var session: HouseSessionModel
    @State private var mode: PlayTableMode = .pitch
    @State private var pitchState: PitchTableState = .openingDeal
    @State private var dealSeedCounter: UInt64 = 1
    @State private var washState: RollingGreenState = .initial(count: 44, seed: 2026_1219)
    @State private var isAdvancingAI = false
    @State private var dragCardID: String?
    @State private var dragOffset: CGSize = .zero

    enum PlayTableMode: String, CaseIterable {
        case pitch = "Pitch"
        case rollingGreen = "Rolling Green"
    }

    private var currentLeadingTrickSeat: PracticeSeat? {
        guard !pitchState.currentTrick.isEmpty else { return nil }
        return PitchTableState.trickWinner(plays: pitchState.currentTrick, trump: pitchState.trump)
    }

    var body: some View {
        ZStack {
            FeltBackgroundView()

            VStack(spacing: 0) {
                topTableHeader
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 6)

                switch mode {
                case .pitch:
                    pitchTableBody
                case .rollingGreen:
                    RollingGreenArenaView(
                        washState: $washState,
                        prefs: session.personalPrefs
                    )
                }
            }
        }
    }

    // MARK: - Clean Top Mode Switcher + Safe Table Menu (Zero Accidental Restarts)

    private var topTableHeader: some View {
        HStack(spacing: 12) {
            HStack(spacing: 3) {
                ForEach(PlayTableMode.allCases, id: \.self) { item in
                    let active = mode == item
                    Button {
                        guard mode != item else { return }
                        HouseHaptics.selection()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            mode = item
                        }
                    } label: {
                        Text(item.rawValue)
                            .font(.subheadline.weight(active ? .semibold : .medium))
                            .foregroundStyle(active ? HousePalette.brassInk : HousePalette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background {
                                if active {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(HousePalette.brass)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(HousePalette.well.opacity(0.84), in: RoundedRectangle(cornerRadius: 13, style: .continuous))

            Menu {
                if mode == .pitch {
                    Button {
                        HouseHaptics.soft()
                        dealNewPitchHand(resetScore: false)
                    } label: {
                        Label("Deal Fresh Hand", systemImage: "suit.club.fill")
                    }
                    Button(role: .destructive) {
                        HouseHaptics.warning()
                        dealNewPitchHand(resetScore: true)
                    } label: {
                        Label("Reset Match Score", systemImage: "arrow.counterclockwise")
                    }
                } else {
                    Button {
                        HouseHaptics.soft()
                        dealSeedCounter &+= 1
                        washState = .initial(count: 44, seed: 2026_1219 &+ dealSeedCounter * 97)
                    } label: {
                        Label("Reset Circle", systemImage: "arrow.counterclockwise")
                    }
                }
                Divider()
                Button {
                    session.showPrefsSheet = true
                } label: {
                    Label("My Deck Settings", systemImage: "slider.horizontal.3")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(HousePalette.textPrimary)
                    .frame(width: 40, height: 40)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            #if os(macOS)
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            #endif
            .fixedSize()
            .frame(width: 40, height: 40)
            .background(HousePalette.well.opacity(0.84), in: Circle())
            .overlay(Circle().strokeBorder(HousePalette.hairline, lineWidth: 1))
            .accessibilityLabel("Table actions")
        }
    }

    // MARK: - Full-Viewport 5-Handed Pitch Table

    private var pitchTableBody: some View {
        VStack(spacing: 6) {
            pitchMetaStrip
                .padding(.horizontal, 18)

            opponentArc
                .padding(.horizontal, 12)
                .padding(.top, 2)

            Spacer(minLength: 2)

            if let summary = pitchState.summary {
                PitchHandSummaryCard(
                    handNumber: pitchState.handNumber,
                    trump: pitchState.trump,
                    ourMatchScore: pitchState.ourMatchScore,
                    theirMatchScore: pitchState.theirMatchScore,
                    summary: summary,
                    onDealNext: {
                        HouseHaptics.medium()
                        dealNewPitchHand(resetScore: false)
                    }
                )
                .padding(.horizontal, 18)
                .transition(.scale(scale: 0.94).combined(with: .opacity))
            } else {
                centerTrickArena
                    .padding(.horizontal, 14)
            }

            Spacer(minLength: 2)

            if !pitchState.isHandFinished {
                turnInstructionBanner
                    .padding(.horizontal, 20)

                fannedPlayerHand
                    .padding(.top, 2)
                    .padding(.bottom, 34)
            }
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var trumpIconColor: Color {
        switch pitchState.trump {
        case .hearts: return HousePalette.alertCoral
        case .diamonds: return session.personalPrefs.highContrast ? Color(red: 110.0/255.0, green: 175.0/255.0, blue: 1.0) : HousePalette.alertCoral
        case .clubs: return session.personalPrefs.highContrast ? HousePalette.liveEmerald : HousePalette.textPrimary
        case .spades: return HousePalette.textPrimary
        }
    }

    private var pitchMetaStrip: some View {
        HStack(spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: pitchState.trump.sfSymbolName)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(trumpIconColor)
                Text("\(pitchState.trump.spokenName.capitalized) trump · Bid \(pitchState.bid)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HousePalette.textPrimary)
            }

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                Text("Us \(pitchState.ourMatchScore)")
                    .foregroundStyle(HousePalette.brass)
                Text("–")
                    .foregroundStyle(HousePalette.textMuted)
                Text("Them \(pitchState.theirMatchScore)")
                    .foregroundStyle(HousePalette.textSecondary)
            }
            .font(.subheadline.weight(.semibold).monospacedDigit())
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 9)
        .background(HousePalette.well.opacity(0.76), in: Capsule())
    }

    private var opponentArc: some View {
        let seats: [(PracticeSeat, CGFloat)] = [
            (.may, 12),
            (.grandpa, 0),
            (.frank, 0),
            (.jo, 12),
        ]
        return HStack(alignment: .top, spacing: 4) {
            ForEach(seats, id: \.0) { seat, yDrop in
                opponentBadge(seat: seat)
                    .offset(y: yDrop)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 92)
    }

    private func seatMedallionColor(for seat: PracticeSeat) -> Color {
        switch seat {
        case .may: return HousePalette.backBurgundy
        case .grandpa: return HousePalette.backPine
        case .frank: return HousePalette.backMidnight
        case .jo: return HousePalette.backOchre
        case .you: return HousePalette.raised
        }
    }

    private func opponentBadge(seat: PracticeSeat) -> some View {
        let isPartner = pitchState.isOnOurTeam(seat)
        let isActive = !pitchState.isHandFinished && pitchState.currentTrick.count < 5 && pitchState.turnSeat == seat
        let isLeading = currentLeadingTrickSeat == seat
        let tricks = pitchState.tricksWonBySeat[seat] ?? 0
        let initial = String(seat.defaultName.prefix(1))

        return VStack(spacing: 4) {
            Circle()
                .fill(seatMedallionColor(for: seat))
                .frame(width: 40, height: 40)
                .overlay(
                    Circle().strokeBorder(
                        isLeading || isActive
                            ? HousePalette.brass
                            : (isPartner ? HousePalette.liveEmerald.opacity(0.85) : HousePalette.hairlineStrong),
                        lineWidth: (isLeading || isActive || isPartner) ? 2 : 1
                    )
                )
                .overlay(
                    Text(initial)
                        .font(.system(size: 17, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.cardIvory)
                )

            Text(seat.defaultName)
                .font(.system(size: 14.5, weight: (isLeading || isActive || isPartner) ? .semibold : .medium))
                .foregroundStyle(isLeading || isActive ? HousePalette.brass : HousePalette.textPrimary)
                .lineLimit(1)

            if isPartner {
                Text("Partner")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(HousePalette.liveEmerald)
            } else if tricks > 0 {
                HStack(spacing: 3) {
                    ForEach(0..<min(tricks, 6), id: \.self) { _ in
                        Circle()
                            .fill(HousePalette.textMuted)
                            .frame(width: 5.5, height: 5.5)
                    }
                }
                .padding(.top, 2)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(seat.defaultName)\(isPartner ? ", your partner" : ""), \(tricks) tricks")
    }

    // MARK: - Center Baize Trick Arena (Spatially Mapped to Seats + Winning Card Highlight)

    private var centerTrickArena: some View {
        ZStack {
            Ellipse()
                .fill(HousePalette.well.opacity(0.34))
                .overlay(
                    Ellipse()
                        .strokeBorder(HousePalette.brass.opacity(0.32), lineWidth: 1.2)
                )
                .frame(maxWidth: 348, maxHeight: 226)

            if pitchState.currentTrick.isEmpty {
                VStack(spacing: 5) {
                    Image(systemName: pitchState.trump.sfSymbolName)
                        .font(.title2)
                        .foregroundStyle(HousePalette.brass.opacity(0.38))
                    Text("Trick \(pitchState.trickNumber) of 6")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(HousePalette.textSecondary)
                }
            }

            ForEach(Array(pitchState.currentTrick.enumerated()), id: \.element.id) { idx, play in
                let placement = seatCardPlacement(for: play.seat)
                let isCurrentlyWinning = currentLeadingTrickSeat == play.seat
                VStack(spacing: 4) {
                    if placement.labelAbove {
                        seatPill(seat: play.seat, winning: isCurrentlyWinning)
                    }

                    PlayingCardView(
                        card: play.card,
                        prefs: session.personalPrefs,
                        size: .table,
                        isWinnerHighlighted: isCurrentlyWinning
                    )

                    if !placement.labelAbove {
                        seatPill(seat: play.seat, winning: isCurrentlyWinning)
                    }
                }
                .rotationEffect(.degrees(placement.angle))
                .offset(x: placement.offset.width, y: placement.offset.height)
                .zIndex(isCurrentlyWinning ? 20 : Double(idx + 1))
                .transition(.scale(scale: 0.82).combined(with: .opacity))
            }
        }
        .frame(height: 236)
        .animation(.spring(response: 0.32, dampingFraction: 0.78), value: pitchState.currentTrick)
    }

    private func seatPill(seat: PracticeSeat, winning: Bool) -> some View {
        HStack(spacing: 4) {
            if winning {
                Image(systemName: "crown.fill")
                    .font(.system(size: 9.5, weight: .bold))
            }
            Text(seat == .you ? "You" : seat.defaultName)
                .font(.system(size: 13, weight: .semibold))
        }
        .foregroundStyle(winning ? HousePalette.brassInk : HousePalette.textPrimary)
        .padding(.horizontal, 9)
        .padding(.vertical, 3.5)
        .background(
            winning ? HousePalette.brass : HousePalette.well.opacity(0.92),
            in: Capsule()
        )
        .overlay(
            Capsule().strokeBorder(winning ? Color.clear : HousePalette.hairline, lineWidth: 0.8)
        )
    }

    private func seatCardPlacement(for seat: PracticeSeat) -> (offset: CGSize, angle: Double, labelAbove: Bool) {
        switch seat {
        case .may:     return (CGSize(width: -108, height: 14), -6, false)
        case .grandpa: return (CGSize(width: -74, height: -38), -3, true)
        case .frank:   return (CGSize(width: 22, height: -38), 3, true)
        case .jo:      return (CGSize(width: 108, height: 16), 6, false)
        case .you:     return (CGSize(width: 0, height: 48), 0, false)
        }
    }

    // MARK: - Clear Grandpa-Readable Turn Instruction Banner

    private var turnInstructionBanner: some View {
        let yourTurn = pitchState.turnSeat == .you && pitchState.currentTrick.count < 5
        return HStack(spacing: 10) {
            Circle()
                .fill(yourTurn ? HousePalette.brass : HousePalette.textMuted)
                .frame(width: 8, height: 8)

            Text(yourTurn ? "Your turn · \(pitchState.statusCue)" : pitchState.statusCue)
                .font(.system(size: 16, weight: yourTurn ? .semibold : .medium))
                .foregroundStyle(yourTurn ? HousePalette.textPrimary : HousePalette.textSecondary)

            Spacer(minLength: 6)

            Text("Trick \(pitchState.trickNumber)/6")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(HousePalette.textSecondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(HousePalette.well.opacity(0.76), in: Capsule())
    }

    // MARK: - Arched Fanned Hand (Elevated Cleanly Above Tab Bar)

    private var fannedPlayerHand: some View {
        let ordered = PitchCard.orderedHand(
            pitchState.yourHand,
            prefs: session.personalPrefs,
            trump: pitchState.trump
        )
        let legalSet = Set(pitchState.legalCards(for: .you))
        let count = ordered.count

        return GeometryReader { geo in
            let availWidth = geo.size.width - 24
            let cardStep: CGFloat = {
                guard count > 1 else { return 0 }
                let ideal: CGFloat = 56
                let maxStep = max(36, (availWidth - 92) / CGFloat(count - 1))
                return min(ideal, maxStep)
            }()

            ZStack {
                ForEach(Array(ordered.enumerated()), id: \.element.id) { index, card in
                    let midpoint = Double(count - 1) / 2.0
                    let delta = Double(index) - midpoint
                    let fanAngle = count > 1 ? delta * 2.8 : 0
                    let arcDrop = CGFloat(delta * delta) * 1.4
                    let xPos = CGFloat(delta) * cardStep
                    let playable = legalSet.contains(card) && !isAdvancingAI && pitchState.currentTrick.count < 5
                    let isDraggingThis = dragCardID == card.id

                    PlayingCardView(
                        card: card,
                        prefs: session.personalPrefs,
                        size: .hand,
                        isPlayable: playable,
                        isDimmed: !playable && pitchState.turnSeat == .you && pitchState.currentTrick.count < 5,
                        isSelected: isDraggingThis,
                        action: {
                            playHumanCard(card)
                        }
                    )
                    .rotationEffect(.degrees(isDraggingThis ? 0 : fanAngle))
                    .offset(
                        x: xPos + (isDraggingThis ? dragOffset.width * 0.4 : 0),
                        y: arcDrop + (isDraggingThis ? min(0, dragOffset.height) : 0)
                    )
                    .zIndex(isDraggingThis ? 50 : Double(index))
                    .gesture(
                        DragGesture(minimumDistance: 12)
                            .onChanged { value in
                                guard playable else { return }
                                if dragCardID == nil {
                                    HouseHaptics.light()
                                }
                                dragCardID = card.id
                                dragOffset = value.translation
                            }
                            .onEnded { value in
                                guard playable else { return }
                                let shouldPlay = value.translation.height < -44
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) {
                                    dragCardID = nil
                                    dragOffset = .zero
                                }
                                if shouldPlay {
                                    playHumanCard(card)
                                }
                            }
                    )
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(height: 150)
        .animation(.spring(response: 0.30, dampingFraction: 0.80), value: ordered)
    }

    // MARK: - Pitch Turn Choreography

    private func playHumanCard(_ card: PitchCard) {
        guard !isAdvancingAI, let next = pitchState.playing(card) else { return }
        HouseHaptics.medium()
        withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) {
            pitchState = next
        }
        driveTableForward()
    }

    private func driveTableForward() {
        guard !isAdvancingAI else { return }
        isAdvancingAI = true
        Task { @MainActor in
            defer { isAdvancingAI = false }
            while !pitchState.isHandFinished {
                if pitchState.currentTrick.count == 5 {
                    try? await Task.sleep(for: .milliseconds(920))
                    HouseHaptics.soft()
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                        pitchState = pitchState.collectCompletedTrick()
                    }
                    if pitchState.isHandFinished {
                        if let summary = pitchState.summary, summary.ourDelta > 0 {
                            HouseHaptics.success()
                        } else {
                            HouseHaptics.warning()
                        }
                        break
                    }
                    continue
                }
                if pitchState.turnSeat == .you {
                    break
                }
                try? await Task.sleep(for: .milliseconds(280))
                if let next = pitchState.playBestAICard() {
                    HouseHaptics.light()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                        pitchState = next
                    }
                } else {
                    break
                }
            }
        }
    }

    private func dealNewPitchHand(resetScore: Bool) {
        dealSeedCounter &+= 1
        let nextHandNum = resetScore ? 1 : pitchState.handNumber + 1
        let ourScore = resetScore ? 0 : pitchState.ourMatchScore
        let theirScore = resetScore ? 0 : pitchState.theirMatchScore
        withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
            pitchState = PitchTableState.dealFreshHand(
                handNumber: nextHandNum,
                ourMatchScore: ourScore,
                theirMatchScore: theirScore,
                seed: 0x5EED_0000 ^ (dealSeedCounter &* 0x9E37_79B9)
            )
        }
        if pitchState.turnSeat != .you {
            driveTableForward()
        }
    }
}

// MARK: - Celebratory, Non-Repetitive 13-Point Pitch Hand Score Card

struct PitchHandSummaryCard: View {
    let handNumber: Int
    let trump: PlayingSuit
    let ourMatchScore: Int
    let theirMatchScore: Int
    let summary: PitchHandSummary
    var onDealNext: () -> Void

    private var headline: String {
        if summary.ourRawPoints == 13 && summary.ourTeamBid {
            return "Clean Sweep!"
        }
        if summary.ourTeamBid {
            return summary.madeBid ? "Bid Made" : "Set on \(summary.bid)"
        }
        return summary.madeBid ? "Hand Complete" : "You Set Them!"
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(headline)
                        .font(.system(size: 28, weight: .bold, design: .serif))
                        .foregroundStyle(summary.ourDelta >= 0 ? HousePalette.textPrimary : HousePalette.alertCoral)
                    Text("Hand \(handNumber) · \(trump.spokenName.capitalized) were trump")
                        .font(.subheadline)
                        .foregroundStyle(HousePalette.textSecondary)
                }
                Spacer()
                Text(summary.ourDelta >= 0 ? "+\(summary.ourDelta)" : "\(summary.ourDelta)")
                    .font(.system(size: 34, weight: .bold, design: .serif).monospacedDigit())
                    .foregroundStyle(summary.ourDelta >= 0 ? HousePalette.brass : HousePalette.alertCoral)
            }

            Rectangle().fill(HousePalette.hairline).frame(height: 1)

            VStack(spacing: 9) {
                ForEach(summary.awards) { award in
                    let isBigThree = award.points >= 3
                    HStack(spacing: 10) {
                        Text(award.label == "Game" ? "Card Points" : award.label)
                            .font(.body.weight(isBigThree ? .semibold : .medium))
                            .foregroundStyle(HousePalette.textPrimary)

                        Spacer(minLength: 6)

                        Text(award.cardLabel)
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(cardBadgeColor(award.cardLabel))
                            .frame(minWidth: 52, alignment: .trailing)

                        Text(award.toOurTeam ? "+\(award.points)" : "Them +\(award.points)")
                            .font(.subheadline.weight(isBigThree ? .bold : .semibold).monospacedDigit())
                            .foregroundStyle(award.toOurTeam ? (isBigThree ? HousePalette.brass : HousePalette.textPrimary) : HousePalette.textSecondary)
                            .frame(minWidth: 34, alignment: .trailing)
                    }
                    .padding(.vertical, isBigThree ? 3 : 0)
                }
            }

            Rectangle().fill(HousePalette.hairline).frame(height: 1)

            HStack {
                Text("Match Total")
                    .font(.body.weight(.medium))
                    .foregroundStyle(HousePalette.textSecondary)
                Spacer()
                Text("Us \(ourMatchScore)  ·  Them \(theirMatchScore)")
                    .font(.body.weight(.bold).monospacedDigit())
                    .foregroundStyle(HousePalette.brass)
            }

            Button(action: onDealNext) {
                Text("Deal Hand \(handNumber + 1)")
            }
            .buttonStyle(BrassPrimaryButtonStyle())
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: HousePalette.outerRadius, style: .continuous)
                .fill(HousePalette.well.opacity(0.88))
        )
            .overlay(
                RoundedRectangle(cornerRadius: HousePalette.outerRadius, style: .continuous)
                    .strokeBorder(HousePalette.brass.opacity(0.35), lineWidth: 1)
            )
    }

    private func cardBadgeColor(_ label: String) -> Color {
        if label.contains("♥") || label.contains("♦") {
            return HousePalette.alertCoral
        }
        if label.contains("★") || label.contains("☆") {
            return HousePalette.brass
        }
        return HousePalette.textSecondary
    }
}

// MARK: - Interactive 60fps Rolling Green Shuffle Arena

struct RollingGreenArenaView: View {
    @Binding var washState: RollingGreenState
    let prefs: PersonalPrefs

    @State private var lastDragLocation: CGPoint?
    @State private var lastHapticTime: Date = .distantPast
    @State private var lastStepDate: Date = .now
    @State private var isSimulating = false
    @State private var swirlSeed: UInt64 = 77

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("Drag across the table to shuffle")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(HousePalette.textSecondary)
                Spacer()
                if washState.faceUpCount > 0 {
                    Text("\(washState.faceUpCount) flipped")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(HousePalette.brass)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)

            GeometryReader { geo in
                let diameter = min(geo.size.width - 20, geo.size.height - 12)
                let radius = max(120, diameter / 2)
                let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)

                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isSimulating)) { timeline in
                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [HousePalette.baizeGlow.opacity(0.68), HousePalette.well.opacity(0.80)],
                                    center: .center,
                                    startRadius: 16,
                                    endRadius: radius
                                )
                            )
                            .overlay(
                                Circle()
                                    .strokeBorder(HousePalette.brass.opacity(0.46), lineWidth: 1.6)
                            )
                            .frame(width: diameter, height: diameter)
                            .position(center)

                        Circle()
                            .strokeBorder(HousePalette.brass.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [4, 6]))
                            .frame(width: diameter * 0.34, height: diameter * 0.34)
                            .position(center)

                        ForEach(washState.cards.sorted(by: { $0.zOrder < $1.zOrder })) { item in
                            let px = center.x + CGFloat(item.x) * (radius - 26)
                            let py = center.y + CGFloat(item.y) * (radius - 26)

                            Group {
                                if item.faceUp {
                                    PlayingCardView(
                                        card: item.card,
                                        prefs: prefs,
                                        size: .crest,
                                        isWinnerHighlighted: true
                                    )
                                } else {
                                    PlayingCardBackView(style: item.backStyle, width: 46)
                                }
                            }
                            .rotationEffect(.degrees(item.angleDegrees))
                            .position(x: px, y: py)
                            .onTapGesture {
                                HouseHaptics.light()
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                                    washState.toggleFlip(cardID: item.id)
                                }
                            }
                        }
                    }
                    .contentShape(Circle())
                    .gesture(
                        DragGesture(minimumDistance: 4)
                            .onChanged { value in
                                let current = value.location
                                let prev = lastDragLocation ?? value.startLocation
                                lastDragLocation = current
                                let nx = Double((current.x - center.x) / max(1, radius - 26))
                                let ny = Double((current.y - center.y) / max(1, radius - 26))
                                let dx = Double((current.x - prev.x) / max(1, radius - 26))
                                let dy = Double((current.y - prev.y) / max(1, radius - 26))
                                let brushed = washState.applyPush(px: nx, py: ny, dx: dx, dy: dy)
                                if brushed > 0 {
                                    isSimulating = true
                                    lastStepDate = .now
                                    if Date().timeIntervalSince(lastHapticTime) > 0.065 {
                                        lastHapticTime = Date()
                                        HouseHaptics.soft()
                                    }
                                }
                            }
                            .onEnded { _ in
                                lastDragLocation = nil
                            }
                    )
                    .onChange(of: timeline.date) { _, newDate in
                        let dt = newDate.timeIntervalSince(lastStepDate)
                        lastStepDate = newDate
                        let stillMoving = washState.step(dt: dt)
                        if !stillMoving {
                            isSimulating = false
                        }
                    }
                }
            }

            HStack(spacing: 12) {
                Button {
                    HouseHaptics.medium()
                    swirlSeed &+= 131
                    washState.quickWash(seed: swirlSeed)
                    lastStepDate = .now
                    isSimulating = true
                } label: {
                    Label("Swirl Wash", systemImage: "arrow.triangle.2.circlepath")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                }
                .buttonStyle(BrassPrimaryButtonStyle())

                Button {
                    HouseHaptics.soft()
                    isSimulating = false
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.80)) {
                        washState.gatherIntoStack()
                    }
                } label: {
                    Label("Gather", systemImage: "rectangle.stack.fill")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                }
                .buttonStyle(FeltRaisedButtonStyle())
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 26)
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
