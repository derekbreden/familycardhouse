import SwiftUI
import FCHMobileCore

/// Native SwiftUI game table for Rolling Green Shuffle (4–8 decks mixed face-down in a felt circle).
/// Supports communal finger-swirl mixing (`wash`), flexible card play/melds/center claims (`play`),
/// and round scoring breakdown (`round_summary`), calibrated for iPhone and iPad.
struct RollingGreenGameView: View {
    let snapshot: SeatViewSnapshot
    let state: RollingGreenSeatState
    let seatID: String
    let isSolo: Bool
    let prefs: PersonalPrefs
    let onAction: (JSONValue) -> Void

    @State private var selectedCardIDs: Set<UInt32> = []
    @State private var lastDragNormalized: CGPoint?
    @State private var lastPushTime: TimeInterval = 0
    @State private var dragVisualPoint: CGPoint?
    @State private var showEndRoundConfirm: Bool = false

    private static let pushThrottleInterval: TimeInterval = 1.0 / 12.0

    var body: some View {
        GeometryReader { geo in
            let isWide = geo.size.width >= 620
            Group {
                switch snapshot.phase {
                case "wash":
                    washStage(size: geo.size, isWide: isWide)
                case "round_summary":
                    roundSummaryStage(isWide: isWide)
                default:
                    playStage(size: geo.size, isWide: isWide)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: snapshot.phase) { _, _ in
            selectedCardIDs.removeAll()
            lastDragNormalized = nil
            dragVisualPoint = nil
        }
        .onChange(of: state.yourHand) { _, newHand in
            let validIDs = Set(newHand.map(\.id))
            selectedCardIDs = selectedCardIDs.intersection(validIDs)
        }
        .confirmationDialog("End This Round?", isPresented: $showEndRoundConfirm, titleVisibility: .visible) {
            Button("End Round & Score", role: .destructive) {
                HouseHaptics.medium()
                onAction(["action": "end_round"])
            }
            Button("Keep Playing", role: .cancel) {}
        } message: {
            Text("Scores everyone’s melds and remaining hand cards, then mixes for the next round.")
        }
    }

    // MARK: - Phase 1: Communal Circular Mixing Table ("wash")

    private func washStage(size: CGSize, isWide: Bool) -> some View {
        let target = max(1, state.washEnergyTarget)
        let progress = min(1.0, Double(state.washEnergy) / Double(target))
        let pct = Int((progress * 100.0).rounded())
        let isWellMixed = state.washEnergy >= state.washEnergyTarget

        // Reserve space for top guided prompt, player strip, and bottom buttons so circle never clips.
        let reservedVertical: CGFloat = isWide ? 250 : 228
        let horizontalPad: CGFloat = isWide ? 56 : 24
        let maxCircleSize: CGFloat = isWide ? 560 : 352
        let arenaDiameter = max(
            210,
            min(maxCircleSize, min(size.width - horizontalPad * 2, size.height - reservedVertical))
        )

        return VStack(spacing: isWide ? 14 : 10) {
            // Guided step prompt + mixing progress pill
            washHeaderCard(pct: pct, progress: progress, isWellMixed: isWellMixed, isWide: isWide)
                .padding(.horizontal, isWide ? 28 : 14)

            // Subtle player mixing strip
            washPlayerStrip(isWide: isWide)

            Spacer(minLength: 2)

            // Interactive brushed-felt circular mixing table
            circularMixingArena(diameter: arenaDiameter)
                .frame(width: arenaDiameter, height: arenaDiameter)

            Spacer(minLength: 2)

            // Bottom unmistakable Quick Mix + Deal Hands controls
            washBottomBar(isWellMixed: isWellMixed, isWide: isWide)
                .padding(.horizontal, isWide ? 28 : 14)
                .padding(.bottom, isWide ? 18 : 12)
        }
        .frame(maxWidth: isWide ? 760 : .infinity)
    }

    private func washHeaderCard(pct: Int, progress: Double, isWellMixed: Bool, isWide: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(
                    isWellMixed
                        ? "Step 2: Tap Deal Hands when ready"
                        : "Step 1: Drag across the circle to mix all \(state.rules.deckCount) decks"
                )
                    .font(.system(size: isWide ? 17 : 14.5, weight: .semibold))
                    .foregroundStyle(HousePalette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Text(
                    isWellMixed
                        ? "Keep swirling to mix more, or deal now (\(state.circleCount) cards)."
                        : "Round \(state.round) · \(state.circleCount) face-down cards on the felt"
                )
                    .font(.caption)
                    .foregroundStyle(HousePalette.textSecondary)
                    .monospacedDigit()
            }

            Spacer(minLength: 6)

            // Visual mixing progress pill
            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: isWellMixed ? "checkmark.circle.fill" : "hand.draw.fill")
                        .font(.caption.weight(.bold))
                    Text(isWellMixed ? "Ready to deal!" : "\(pct)% mixed")
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .foregroundStyle(isWellMixed ? HousePalette.brassInk : HousePalette.brass)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule().fill(isWellMixed ? HousePalette.brass : HousePalette.raised.opacity(0.9))
                )
                .overlay(
                    Capsule().strokeBorder(
                        isWellMixed ? Color.white.opacity(0.28) : HousePalette.brass.opacity(0.45),
                        lineWidth: 1
                    )
                )

                if !isWellMixed {
                    GeometryReader { barGeo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(HousePalette.raised.opacity(0.65))
                                .overlay(Capsule().strokeBorder(HousePalette.hairline, lineWidth: 0.6))
                            if progress > 0 {
                                Capsule()
                                    .fill(HousePalette.brass)
                                    .frame(width: max(5, barGeo.size.width * CGFloat(progress)))
                            }
                        }
                    }
                    .frame(width: 84, height: 5)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(HousePalette.well.opacity(0.82), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isWellMixed ? HousePalette.brass.opacity(0.55) : HousePalette.hairline, lineWidth: 1)
        )
    }

    private func washPlayerStrip(isWide: Bool) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(state.players) { player in
                    let isSelf = player.seatID == seatID
                    let isBot = isSolo && !isSelf
                    HStack(spacing: 5) {
                        if isBot {
                            Image(systemName: "cpu")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(HousePalette.textMuted)
                        } else {
                            Circle()
                                .fill(HousePalette.liveEmerald)
                                .frame(width: 6, height: 6)
                        }
                        Text(displayName(for: player.seatID))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isSelf ? HousePalette.brass : HousePalette.textPrimary)
                            .lineLimit(1)

                        if state.round > 1 {
                            Text("· \(player.score) pts")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(HousePalette.textMuted)
                                .monospacedDigit()
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(HousePalette.well.opacity(0.72), in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(
                            isSelf ? HousePalette.brass.opacity(0.45) : HousePalette.hairline,
                            lineWidth: 1
                        )
                    )
                }
            }
            .padding(.horizontal, isWide ? 28 : 14)
        }
    }

    private func circularMixingArena(diameter: CGFloat) -> some View {
        let sortedCards = state.circle.sorted { $0.zOrder < $1.zOrder }
        let arenaR = max(0.1, state.arenaRadius)
        let cardW = max(22, min(36, diameter * 0.092))
        let cardH = cardW * 1.40
        let cardHalfDiag = hypot(cardW, cardH) * 0.5
        let usableRadius = max(20, (diameter * 0.5) - cardHalfDiag - 10)

        return ZStack {
            // Outer recessed table rim
            Circle()
                .fill(HousePalette.well.opacity(0.92))
                .shadow(color: .black.opacity(0.45), radius: 14, x: 0, y: 8)

            // Brushed circular felt interior with warm lamp pool
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            HousePalette.baizeGlow,
                            HousePalette.baizeCenter,
                            HousePalette.baizeEdge,
                        ],
                        center: .center,
                        startRadius: 8,
                        endRadius: diameter * 0.52
                    )
                )
                .padding(5)

            // Subtle stitched brass inner compass ring
            Circle()
                .strokeBorder(
                    HousePalette.brass.opacity(0.20),
                    style: StrokeStyle(lineWidth: 1, dash: [4, 5])
                )
                .padding(16)

            // All face-down cards rendered smoothly with authentic 4-deck backs & exact z-order
            Canvas { ctx, sz in
                let center = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let rect = CGRect(x: -cardW * 0.5, y: -cardH * 0.5, width: cardW, height: cardH)
                let innerRect = rect.insetBy(dx: 1.7, dy: 1.7)
                let trimRect = rect.insetBy(dx: 3.1, dy: 3.1)
                let radius = max(3.0, cardW * 0.14)
                let outerPath = Path(roundedRect: rect, cornerRadius: radius)
                let innerPath = Path(roundedRect: innerRect, cornerRadius: max(2.0, radius - 1.2))
                let trimPath = Path(roundedRect: trimRect, cornerRadius: max(1.5, radius - 2.2))

                // Subtle center diamond ornament
                let dSize = cardW * 0.18
                var diamond = Path()
                diamond.move(to: CGPoint(x: 0, y: -dSize))
                diamond.addLine(to: CGPoint(x: dSize * 0.78, y: 0))
                diamond.addLine(to: CGPoint(x: 0, y: dSize))
                diamond.addLine(to: CGPoint(x: -dSize * 0.78, y: 0))
                diamond.closeSubpath()

                for card in sortedCards {
                    let cx = center.x + CGFloat(card.x / arenaR) * usableRadius
                    let cy = center.y + CGFloat(card.y / arenaR) * usableRadius
                    let style = DeckBackStyle(rawValue: Int(card.id % 4)) ?? .burgundy
                    let backColor = HousePalette.deckBackColor(for: style)

                    ctx.drawLayer { layer in
                        layer.translateBy(x: cx, y: cy)
                        layer.rotate(by: .radians(card.angle))

                        // Subtle contact shadow
                        let shadowPath = Path(
                            roundedRect: rect.offsetBy(dx: 0.6, dy: 1.4),
                            cornerRadius: radius
                        )
                        layer.fill(shadowPath, with: .color(Color.black.opacity(0.32)))

                        // Crisp ivory card stock border
                        layer.fill(outerPath, with: .color(HousePalette.cardIvory))

                        // Authentic 4-deck back color
                        layer.fill(innerPath, with: .color(backColor))

                        // Fine antique brass inner frame & center emblem
                        layer.stroke(trimPath, with: .color(HousePalette.brass.opacity(0.75)), lineWidth: 0.75)
                        layer.fill(diamond, with: .color(HousePalette.brass.opacity(0.72)))

                        // Hairline physical card outline
                        layer.stroke(outerPath, with: .color(Color.black.opacity(0.28)), lineWidth: 0.5)
                    }
                }

                // Live warm brass touch feedback while dragging across the circle
                if let ptr = dragVisualPoint {
                    let auraR = max(24, diameter * 0.12)
                    let auraRect = CGRect(x: ptr.x - auraR, y: ptr.y - auraR, width: auraR * 2, height: auraR * 2)
                    ctx.fill(
                        Path(ellipseIn: auraRect),
                        with: .radialGradient(
                            Gradient(colors: [
                                HousePalette.brass.opacity(0.28),
                                HousePalette.brass.opacity(0.06),
                                .clear,
                            ]),
                            center: ptr,
                            startRadius: 2,
                            endRadius: auraR
                        )
                    )
                    ctx.stroke(
                        Path(ellipseIn: auraRect.insetBy(dx: auraR * 0.35, dy: auraR * 0.35)),
                        with: .color(HousePalette.brass.opacity(0.55)),
                        lineWidth: 1.2
                    )
                }
            }
            .clipShape(Circle().inset(by: 5))

            // Outer brushed brass border rim
            Circle()
                .strokeBorder(HousePalette.brass.opacity(0.55), lineWidth: 2)
                .padding(4)

            // Gentle onboarding pill only before any cards have been moved
            if state.washEnergy == 0 && dragVisualPoint == nil {
                HStack(spacing: 6) {
                    Image(systemName: "hand.draw.fill")
                        .font(.subheadline.weight(.semibold))
                    Text("Swirl here to mix")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(HousePalette.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(HousePalette.well.opacity(0.86), in: Capsule())
                .overlay(Capsule().strokeBorder(HousePalette.brass.opacity(0.65), lineWidth: 1))
                .shadow(color: .black.opacity(0.45), radius: 8, x: 0, y: 4)
                .allowsHitTesting(false)
            }
        }
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { value in
                    dragVisualPoint = value.location
                    handleArenaDrag(
                        location: value.location,
                        diameter: diameter,
                        usableRadius: usableRadius,
                        arenaRadius: arenaR
                    )
                }
                .onEnded { _ in
                    lastDragNormalized = nil
                    dragVisualPoint = nil
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Circular card mixing table with \(state.circleCount) face-down cards")
        .accessibilityHint("Drag across the circle to mix all \(state.rules.deckCount) decks before dealing.")
    }

    private func handleArenaDrag(
        location: CGPoint,
        diameter: CGFloat,
        usableRadius: CGFloat,
        arenaRadius: Double
    ) {
        guard state.legal.pushWash else { return }

        let center = CGPoint(x: diameter * 0.5, y: diameter * 0.5)
        var nx = Double((location.x - center.x) / usableRadius) * arenaRadius
        var ny = Double((location.y - center.y) / usableRadius) * arenaRadius
        guard nx.isFinite, ny.isFinite else { return }

        // Keep origin comfortably inside the authoritative table bounds.
        let r = hypot(nx, ny)
        let maxOrigin = arenaRadius * 1.15
        if r > maxOrigin && r > 0.0001 {
            nx = (nx / r) * maxOrigin
            ny = (ny / r) * maxOrigin
        }

        let current = CGPoint(x: nx, y: ny)
        guard let previous = lastDragNormalized else {
            lastDragNormalized = current
            return
        }

        let now = Date.timeIntervalSinceReferenceDate
        guard now - lastPushTime >= Self.pushThrottleInterval else { return }

        var dx = Double(current.x - previous.x)
        var dy = Double(current.y - previous.y)
        let mag = hypot(dx, dy)
        guard mag > 0.015, dx.isFinite, dy.isFinite else { return }

        // Amplify gentle finger strokes into satisfying card pushes within engine displacement caps.
        let boost = min(1.35, max(0.85, 0.24 / max(0.18, mag)))
        dx *= boost
        dy *= boost
        let clampedMag = hypot(dx, dy)
        if clampedMag > 0.65 {
            dx = (dx / clampedMag) * 0.65
            dy = (dy / clampedMag) * 0.65
        }

        lastDragNormalized = current
        lastPushTime = now
        HouseHaptics.soft()

        onAction([
            "action": "push_wash",
            "x": .double(nx),
            "y": .double(ny),
            "dx": .double(dx),
            "dy": .double(dy),
            "radius": .double(0.36),
        ])
    }

    private func washBottomBar(isWellMixed: Bool, isWide: Bool) -> some View {
        let canDeal = state.legal.startDeal
        let dealTitle: String = {
            if canDeal {
                return "Deal Hands"
            }
            return isWellMixed ? "Deal Hands" : "Mix a bit more to deal"
        }()

        return HStack(spacing: 10) {
            Button {
                HouseHaptics.medium()
                onAction(["action": "quick_wash"])
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "tornado")
                        .font(.subheadline.weight(.semibold))
                    Text("Quick Mix")
                        .font(.system(.subheadline, design: .default, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .frame(minHeight: 50)
                .padding(.horizontal, 12)
            }
            .buttonStyle(FeltRaisedButtonStyle())
            .disabled(!state.legal.quickWash)

            Button {
                HouseHaptics.success()
                onAction(["action": "start_deal"])
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: canDeal ? "rectangle.stack.fill" : "hand.draw")
                        .font(.subheadline.weight(.bold))
                    Text(dealTitle)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }
            }
            .buttonStyle(BrassPrimaryButtonStyle())
            .disabled(!canDeal)
        }
    }

    // MARK: - Phase 2: Play Stage ("play")

    private func playStage(size: CGSize, isWide: Bool) -> some View {
        let sortedHand = orderedHand(state.yourHand)

        return VStack(spacing: isWide ? 14 : 8) {
            // Compact player score & hand-count strip
            playPlayerStrip(isWide: isWide)

            Text("Goal: Lay down 3+ matching sets/runs, or capture center cards")
                .font(.caption2.weight(.medium))
                .foregroundStyle(HousePalette.textMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .padding(.horizontal, 14)

            // Center felt area: Remaining circle stack + Center table cards + Discard + Melds
            ScrollView(showsIndicators: false) {
                VStack(spacing: isWide ? 14 : 10) {
                    centerTableSurface(isWide: isWide)

                    if !state.melds.isEmpty {
                        tableMeldsStrip(isWide: isWide)
                    }
                }
                .padding(.horizontal, isWide ? 24 : 12)
                .padding(.vertical, 2)
            }
            .frame(maxHeight: .infinity)

            // Contextual action controls based on current selection
            handActionBar(isWide: isWide)
                .padding(.horizontal, isWide ? 24 : 12)

            // Interactive bottom hand fan with multi-select tap support
            handFanTray(cards: sortedHand, availableWidth: size.width, isWide: isWide)
                .padding(.bottom, isWide ? 18 : 18)
        }
        .frame(maxWidth: isWide ? 820 : .infinity)
    }

    private func playPlayerStrip(isWide: Bool) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: isWide ? 10 : 6) {
                ForEach(state.players) { player in
                    let isSelf = player.seatID == seatID
                    let isBot = isSolo && !isSelf
                    let isTurn = state.rules.turnBasedPlay && snapshot.activeSeats.contains(player.seatID)

                    HStack(spacing: 5) {
                        if isBot {
                            Image(systemName: "cpu")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(HousePalette.textMuted)
                        } else if isTurn {
                            Circle()
                                .fill(HousePalette.brass)
                                .frame(width: 6.5, height: 6.5)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(displayName(for: player.seatID))
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(isSelf ? HousePalette.brass : HousePalette.textPrimary)
                                    .lineLimit(1)
                                    .fixedSize()
                                if player.score != 0 {
                                    Text("· \(player.score) pts")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(HousePalette.brass)
                                        .monospacedDigit()
                                        .fixedSize()
                                }
                            }

                            Text("\(player.handCount) \(player.handCount == 1 ? "card" : "cards")")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(HousePalette.textSecondary)
                                .monospacedDigit()
                                .lineLimit(1)
                                .fixedSize()
                        }
                    }
                    .padding(.horizontal, isWide ? 11 : 8)
                    .padding(.vertical, 6)
                    .background(HousePalette.well.opacity(0.78), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(
                                isTurn
                                    ? HousePalette.brass
                                    : (isSelf ? HousePalette.brass.opacity(0.45) : HousePalette.hairline),
                                lineWidth: isTurn ? 1.6 : 1
                            )
                    )
                }
            }
            .padding(.horizontal, isWide ? 24 : 12)
        }
    }

    private func centerTableSurface(isWide: Bool) -> some View {
        let cardSize: PlayingCardView.CardSize = isWide ? .preview : .table

        return VStack(spacing: 10) {
            HStack(alignment: .top, spacing: isWide ? 18 : 10) {
                // Left: Remaining circle deck stack (tappable to draw)
                remainingCirclePile(isWide: isWide)

                // Right: Center table cards + Discard top
                VStack(spacing: 10) {
                    centerCardsWell(cardSize: cardSize, isWide: isWide)
                }
                .frame(maxWidth: .infinity)
            }

            // Discard pile row + Claim Center action
            HStack(spacing: 10) {
                discardPileButton(isWide: isWide)

                Spacer(minLength: 6)

                if state.legal.claimCenter && !state.centerCards.isEmpty {
                    Button {
                        HouseHaptics.medium()
                        selectedCardIDs.removeAll()
                        onAction(["action": "claim_center"])
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "hand.point.up.left.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(HousePalette.brass)
                            Text("Claim Center (\(state.centerCards.count))")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(HousePalette.textPrimary)
                                .monospacedDigit()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(FeltRaisedButtonStyle())
                }
            }
        }
        .padding(isWide ? 16 : 12)
        .background(HousePalette.well.opacity(0.66), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(HousePalette.hairline, lineWidth: 1)
        )
    }

    private func remainingCirclePile(isWide: Bool) -> some View {
        let backW: CGFloat = isWide ? 66 : 54
        let canDraw = state.legal.drawFromCircle

        return Button {
            guard canDraw else { return }
            HouseHaptics.light()
            onAction(["action": "draw_from_circle"])
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    if state.circleCount > 0 {
                        // Layered multi-deck backs representing the mixed felt circle
                        if state.circleCount > 2 {
                            PlayingCardBackView(style: .pine, width: backW)
                                .rotationEffect(.degrees(-7))
                                .offset(x: -5, y: 3)
                        }
                        if state.circleCount > 1 {
                            PlayingCardBackView(style: .midnight, width: backW)
                                .rotationEffect(.degrees(5))
                                .offset(x: 4, y: 1)
                        }
                        PlayingCardBackView(style: .burgundy, width: backW)
                            .overlay(
                                RoundedRectangle(cornerRadius: max(5, backW * 0.13), style: .continuous)
                                    .strokeBorder(
                                        canDraw ? HousePalette.brass : Color.clear,
                                        lineWidth: canDraw ? 2.2 : 0
                                    )
                            )
                            .shadow(
                                color: canDraw ? HousePalette.brass.opacity(0.36) : .clear,
                                radius: canDraw ? 10 : 0,
                                x: 0,
                                y: 0
                            )
                    } else {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(
                                HousePalette.hairlineStrong,
                                style: StrokeStyle(lineWidth: 1.2, dash: [4, 4])
                            )
                            .frame(width: backW, height: backW * 1.40)
                            .overlay(
                                Text("Empty")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(HousePalette.textMuted)
                            )
                    }
                }
                .frame(width: backW + 14, height: backW * 1.40 + 8)

                Text("\(state.circleCount) in circle")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(canDraw ? HousePalette.brass : HousePalette.textSecondary)
                    .monospacedDigit()

                if canDraw {
                    Text("Tap to draw")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(HousePalette.textMuted)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(canDraw ? HousePalette.raised.opacity(0.38) : HousePalette.baizeEdge.opacity(0.45))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(canDraw ? HousePalette.brass.opacity(0.65) : HousePalette.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(!canDraw)
        .accessibilityLabel("Draw from circle, \(state.circleCount) cards remaining")
    }

    private func centerCardsWell(cardSize: PlayingCardView.CardSize, isWide: Bool) -> some View {
        let visibleCards = Array(state.centerCards.suffix(isWide ? 6 : 4))

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Center Table")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HousePalette.textSecondary)
                Spacer(minLength: 4)
                Text(state.centerCards.isEmpty ? "Open" : "\(state.centerCards.count) played")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(HousePalette.textMuted)
                    .monospacedDigit()
            }

            if visibleCards.isEmpty {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        HousePalette.hairline,
                        style: StrokeStyle(lineWidth: 1, dash: [5, 5])
                    )
                    .frame(height: isWide ? 104 : 94)
                    .overlay(
                        VStack(spacing: 4) {
                            Image(systemName: "suit.club")
                                .font(.subheadline)
                                .foregroundStyle(HousePalette.textMuted.opacity(0.75))
                            Text("Cards played to the center appear here")
                                .font(.caption)
                                .foregroundStyle(HousePalette.textMuted)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 8)
                        }
                    )
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: visibleCards.count >= 4 ? -18 : (isWide ? 10 : 6)) {
                        ForEach(visibleCards) { entry in
                            VStack(spacing: 3) {
                                PlayingCardView(
                                    card: entry.card.toPitchCard(),
                                    prefs: prefs,
                                    size: cardSize
                                )
                                Text(entry.playedBy == seatID ? "You" : entry.playedBy)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(HousePalette.textMuted)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                    .padding(.horizontal, 4)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HousePalette.baizeEdge.opacity(0.45), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(HousePalette.hairline, lineWidth: 1)
        )
    }

    private func discardPileButton(isWide: Bool) -> some View {
        let canPickDiscard = state.legal.drawFromDiscard && state.discardTop != nil

        let content = HStack(spacing: 10) {
            if let top = state.discardTop {
                PlayingCardView(
                    card: top.toPitchCard(),
                    prefs: prefs,
                    size: .crest,
                    isWinnerHighlighted: canPickDiscard
                )
            } else {
                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .strokeBorder(
                        HousePalette.hairlineStrong,
                        style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                    )
                    .frame(width: 44, height: 62)
                    .overlay(
                        Image(systemName: "tray")
                            .font(.caption)
                            .foregroundStyle(HousePalette.textMuted)
                    )
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Discard Pile")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HousePalette.textPrimary)
                if let top = state.discardTop {
                    Text("\(top.shortLabel) · \(state.discardCount) total")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(HousePalette.textSecondary)
                        .monospacedDigit()
                    if canPickDiscard {
                        Text("Tap to pick up")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(HousePalette.brass)
                    }
                } else {
                    Text("Empty")
                        .font(.caption2)
                        .foregroundStyle(HousePalette.textMuted)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(canPickDiscard ? HousePalette.raised.opacity(0.42) : HousePalette.baizeEdge.opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(canPickDiscard ? HousePalette.brass.opacity(0.6) : HousePalette.hairline, lineWidth: 1)
        )

        return Group {
            if canPickDiscard {
                Button {
                    HouseHaptics.light()
                    onAction(["action": "draw_from_discard"])
                } label: {
                    content
                }
                .buttonStyle(.plain)
            } else {
                content
            }
        }
    }

    private func tableMeldsStrip(isWide: Bool) -> some View {
        let canAddToMeld = !selectedCardIDs.isEmpty && state.legal.playMeld

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Table Melds (\(state.melds.count))")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HousePalette.textSecondary)
                    .monospacedDigit()
                Spacer()
                if canAddToMeld {
                    Text("Tap a highlighted meld to add selected cards")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(HousePalette.brass)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(state.melds) { meld in
                        let canAppendHere = canAddToMeld && (meld.shared || meld.ownerSeat == seatID)
                        let meldContent = VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 4) {
                                Text(meld.ownerSeat == seatID ? "Your Meld" : meld.ownerSeat)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(meld.ownerSeat == seatID ? HousePalette.brass : HousePalette.textPrimary)
                                if canAppendHere {
                                    Text("+ Add")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(HousePalette.brassInk)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(HousePalette.brass, in: Capsule())
                                }
                            }

                            HStack(spacing: -8) {
                                ForEach(meld.cards) { card in
                                    PlayingCardView(
                                        card: card.toPitchCard(),
                                        prefs: prefs,
                                        size: .mini
                                    )
                                }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(HousePalette.well.opacity(0.76), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(
                                    canAppendHere ? HousePalette.brass : HousePalette.hairline,
                                    lineWidth: canAppendHere ? 1.6 : 1
                                )
                        )

                        if canAppendHere {
                            Button {
                                let ordered = orderedSelectedCardIDs()
                                guard !ordered.isEmpty else { return }
                                HouseHaptics.medium()
                                selectedCardIDs.removeAll()
                                onAction([
                                    "action": "play_meld",
                                    "card_ids": .array(ordered.map { .from($0) }),
                                    "target_meld_id": .from(meld.id),
                                    "shared": .bool(meld.shared),
                                ])
                            } label: {
                                meldContent
                            }
                            .buttonStyle(.plain)
                        } else {
                            meldContent
                        }
                    }
                }
            }
        }
    }

    // MARK: - Contextual Hand Actions

    private func handActionBar(isWide: Bool) -> some View {
        let count = selectedCardIDs.count

        return VStack(spacing: 8) {
            if count == 0 {
                Text("Tap cards below to choose Play, Discard, or Lay Down Meld")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(HousePalette.textSecondary)
                    .multilineTextAlignment(.center)

                HStack(spacing: 10) {
                    if state.legal.drawFromCircle {
                        Button {
                            HouseHaptics.light()
                            onAction(["action": "draw_from_circle"])
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "plus.rectangle.on.rectangle")
                                    .font(.subheadline.weight(.semibold))
                                Text("Draw Card")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 44)
                            .padding(.horizontal, 12)
                        }
                        .buttonStyle(FeltRaisedButtonStyle())
                    }

                    if state.legal.endRound {
                        Button {
                            HouseHaptics.light()
                            showEndRoundConfirm = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "flag.checkered")
                                    .font(.subheadline.weight(.semibold))
                                Text("End Round")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 44)
                            .padding(.horizontal, 12)
                        }
                        .buttonStyle(FeltRaisedButtonStyle())
                    }
                }
            } else if count == 1, let chosenID = orderedSelectedCardIDs().first {
                let chosenLabel = state.yourHand.first(where: { $0.id == chosenID })?.shortLabel ?? "card"
                HStack(spacing: 10) {
                    Button {
                        HouseHaptics.medium()
                        selectedCardIDs.removeAll()
                        onAction(["action": "play_to_center", "card_id": .from(chosenID)])
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.subheadline.weight(.bold))
                            Text("Play to Center")
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(BrassPrimaryButtonStyle())
                    .disabled(!state.legal.playToCenter)

                    Button {
                        HouseHaptics.light()
                        selectedCardIDs.removeAll()
                        onAction(["action": "discard", "card_id": .from(chosenID)])
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "tray.and.arrow.down.fill")
                                .font(.subheadline.weight(.semibold))
                            Text("Discard \(chosenLabel)")
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 50)
                        .padding(.horizontal, 12)
                    }
                    .buttonStyle(FeltRaisedButtonStyle())
                    .disabled(!state.legal.discard)
                }
            } else if count == 2 {
                HStack(spacing: 10) {
                    Text("2 cards selected — tap 1 more card to lay down a meld")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HousePalette.brass)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Button {
                        HouseHaptics.light()
                        selectedCardIDs.removeAll()
                    } label: {
                        Text("Clear Selection")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                    }
                    .buttonStyle(FeltRaisedButtonStyle())
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(HousePalette.well.opacity(0.75), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(HousePalette.brass.opacity(0.40), lineWidth: 1)
                )
            } else {
                // >= 3 selected cards -> Lay Down Meld + Clear Selection
                let ordered = orderedSelectedCardIDs()
                HStack(spacing: 10) {
                    Button {
                        HouseHaptics.success()
                        selectedCardIDs.removeAll()
                        onAction([
                            "action": "play_meld",
                            "card_ids": .array(ordered.map { .from($0) }),
                            "shared": false,
                        ])
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles.rectangle.stack.fill")
                                .font(.subheadline.weight(.bold))
                            Text("Lay Down Meld (\(ordered.count))")
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(BrassPrimaryButtonStyle())
                    .disabled(!state.legal.playMeld)

                    Button {
                        HouseHaptics.light()
                        selectedCardIDs.removeAll()
                    } label: {
                        Text("Clear Selection")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 50)
                            .padding(.horizontal, 14)
                    }
                    .buttonStyle(FeltRaisedButtonStyle())
                }
            }
        }
    }

    private func handFanTray(cards: [WireCard], availableWidth: CGFloat, isWide: Bool) -> some View {
        let cardSize: PlayingCardView.CardSize = isWide ? .hand : .hand
        let estCardW: CGFloat = {
            switch prefs.indexSize {
            case .standard: return 82
            case .large: return 87
            case .extraLarge: return 92
            }
        }()
        let minVisibleStrip: CGFloat = isWide ? 44 : 36
        let usableW = max(240, min(availableWidth, isWide ? 780 : availableWidth) - 28)

        let spacing: CGFloat = {
            guard cards.count > 1 else { return 0 }
            let fitStep = (usableW - estCardW) / CGFloat(cards.count - 1)
            let clampedStep = max(minVisibleStrip, min(estCardW + 6, fitStep))
            return clampedStep - estCardW
        }()

        return Group {
            if cards.isEmpty {
                Text("Your hand is empty")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(HousePalette.textMuted)
                    .frame(height: 112)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: spacing) {
                        ForEach(cards) { card in
                            let isSelected = selectedCardIDs.contains(card.id)
                            Button {
                                HouseHaptics.selection()
                                withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                                    if isSelected {
                                        selectedCardIDs.remove(card.id)
                                    } else {
                                        selectedCardIDs.insert(card.id)
                                    }
                                }
                            } label: {
                                PlayingCardView(
                                    card: card.toPitchCard(),
                                    prefs: prefs,
                                    size: cardSize,
                                    isPlayable: false,
                                    isSelected: isSelected
                                )
                            }
                            .buttonStyle(.plain)
                            .zIndex(isSelected ? 10 : 0)
                            .accessibilityLabel("\(card.accessibleName)\(isSelected ? ", selected" : "")")
                            .accessibilityHint("Tap to select or deselect this card.")
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 20)
                    .padding(.bottom, 6)
                    .frame(minWidth: min(availableWidth, isWide ? 820 : availableWidth))
                }
            }
        }
    }

    // MARK: - Phase 3: Round Summary ("round_summary")

    private func roundSummaryStage(isWide: Bool) -> some View {
        let summary = state.lastRoundSummary
        let orderedPlayers = state.players.sorted { a, b in
            let sa = summary?.cumulativeScores[a.seatID] ?? a.score
            let sb = summary?.cumulativeScores[b.seatID] ?? b.score
            if sa != sb { return sa > sb }
            return a.seatID < b.seatID
        }

        return ScrollView(showsIndicators: false) {
            VStack(spacing: 16) {
                VStack(spacing: 6) {
                    Text(snapshot.finished ? "Session Complete" : "Round \(summary?.round ?? state.round) Complete")
                        .font(.system(size: isWide ? 30 : 25, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)

                    if let outSeat = summary?.wentOutSeat {
                        Text("\(outSeat) emptied their hand (+5 out bonus)")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(HousePalette.brass)
                    } else if let endedBy = summary?.endedBy {
                        Text("Round closed by \(endedBy) · ready to gather cards for the next mix")
                            .font(.subheadline)
                            .foregroundStyle(HousePalette.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.top, 12)

                // Clean score ledger
                VStack(spacing: 0) {
                    HStack {
                        Text("Player")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text("Round")
                            .frame(width: 72, alignment: .trailing)
                        Text("Total")
                            .frame(width: 72, alignment: .trailing)
                    }
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HousePalette.textMuted)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(HousePalette.baizeEdge.opacity(0.65))

                    ForEach(Array(orderedPlayers.enumerated()), id: \.element.id) { idx, player in
                        let isSelf = player.seatID == seatID
                        let isBot = isSolo && !isSelf
                        let delta = summary?.roundScores[player.seatID] ?? 0
                        let total = summary?.cumulativeScores[player.seatID] ?? player.score

                        HStack {
                            HStack(spacing: 6) {
                                if idx == 0 {
                                    Image(systemName: "crown.fill")
                                        .font(.caption2)
                                        .foregroundStyle(HousePalette.brass)
                                }
                                if isBot {
                                    Image(systemName: "cpu")
                                        .font(.caption2)
                                        .foregroundStyle(HousePalette.textMuted)
                                }
                                Text(displayName(for: player.seatID))
                                    .font(.subheadline.weight(isSelf ? .bold : .semibold))
                                    .foregroundStyle(isSelf ? HousePalette.brass : HousePalette.textPrimary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            Text(delta > 0 ? "+\(delta)" : "\(delta)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(
                                    delta > 0
                                        ? HousePalette.liveEmerald
                                        : (delta < 0 ? HousePalette.alertCoral : HousePalette.textMuted)
                                )
                                .monospacedDigit()
                                .frame(width: 72, alignment: .trailing)

                            Text("\(total)")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(HousePalette.textPrimary)
                                .monospacedDigit()
                                .frame(width: 72, alignment: .trailing)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .background(isSelf ? HousePalette.brassSoft.opacity(0.35) : Color.clear)

                        if idx < orderedPlayers.count - 1 {
                            Rectangle()
                                .fill(HousePalette.hairline)
                                .frame(height: 1)
                                .padding(.horizontal, 14)
                        }
                    }
                }
                .background(HousePalette.well.opacity(0.84), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(HousePalette.hairlineStrong, lineWidth: 1)
                )

                // Revealed remaining hands if any player still held cards at round close
                if let revealed = state.revealedHands, revealed.values.contains(where: { !$0.isEmpty }) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Cards Remaining in Hand (-1 pt each)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(HousePalette.textSecondary)

                        ForEach(orderedPlayers) { player in
                            if let cards = revealed[player.seatID], !cards.isEmpty {
                                HStack(spacing: 10) {
                                    Text(player.seatID)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(HousePalette.textPrimary)
                                        .frame(width: 72, alignment: .leading)
                                        .lineLimit(1)

                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: -12) {
                                            ForEach(cards) { card in
                                                PlayingCardView(
                                                    card: card.toPitchCard(),
                                                    prefs: prefs,
                                                    size: .mini
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(HousePalette.well.opacity(0.70), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(HousePalette.hairline, lineWidth: 1)
                    )
                }

                if state.legal.nextWash && !snapshot.finished {
                    Button {
                        HouseHaptics.success()
                        onAction(["action": "next_wash"])
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.subheadline.weight(.bold))
                            Text("Mix Next Round")
                        }
                    }
                    .buttonStyle(BrassPrimaryButtonStyle())
                    .padding(.top, 4)
                }
            }
            .padding(.horizontal, isWide ? 36 : 16)
            .padding(.bottom, 24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Helpers

    private func orderedHand(_ hand: [WireCard]) -> [WireCard] {
        switch prefs.cardSort {
        case .manual:
            return hand
        case .rankThenSuit:
            return hand.sorted { a, b in
                let ra = a.rank?.numericRank ?? (a.joker == .high ? 16 : 15)
                let rb = b.rank?.numericRank ?? (b.joker == .high ? 16 : 15)
                if ra != rb { return ra > rb }
                let sa = a.suit?.playingSuit.sortPriority(trump: nil) ?? 0
                let sb = b.suit?.playingSuit.sortPriority(trump: nil) ?? 0
                if sa != sb { return sa < sb }
                return a.id < b.id
            }
        case .suitThenRank, .trumpFirst:
            return hand.sorted { a, b in
                let sa = a.suit?.playingSuit.sortPriority(trump: nil) ?? 0
                let sb = b.suit?.playingSuit.sortPriority(trump: nil) ?? 0
                if sa != sb { return sa < sb }
                let ra = a.rank?.numericRank ?? (a.joker == .high ? 16 : 15)
                let rb = b.rank?.numericRank ?? (b.joker == .high ? 16 : 15)
                if ra != rb { return ra > rb }
                return a.id < b.id
            }
        }
    }

    private func displayName(for id: String) -> String {
        guard id == seatID else { return id }
        return id.caseInsensitiveCompare("You") == .orderedSame ? "You" : "\(id) (You)"
    }

    private func orderedSelectedCardIDs() -> [UInt32] {
        orderedHand(state.yourHand)
            .map(\.id)
            .filter { selectedCardIDs.contains($0) }
    }
}
