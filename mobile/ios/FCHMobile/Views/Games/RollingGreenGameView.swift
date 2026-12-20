import SwiftUI
import FCHMobileCore

/// Native SwiftUI game table for Rolling Green Shuffle (4–8 decks mixed face-down in a felt circle).
/// Seats players physically around the circular mixing felt and parlor table rim with small
/// video windows, a built-in brass rim mixing gauge, and responsive layouts across
/// iPhone Portrait, iPad Portrait, and iPad Landscape.
struct RollingGreenGameView: View {
    let snapshot: SeatViewSnapshot
    let state: RollingGreenSeatState
    let seatID: String
    let isSolo: Bool
    var presence: TablePresenceContext = .solo
    let prefs: PersonalPrefs
    let onAction: (JSONValue) -> Void

    @State private var selectedCardIDs: Set<UInt32> = []
    @State private var lastDragNormalized: CGPoint?
    @State private var lastPushTime: TimeInterval = 0
    @State private var dragVisualPoint: CGPoint?
    @State private var showEndRoundConfirm: Bool = false

    private static let pushThrottleInterval: TimeInterval = 1.0 / 12.0

    /// Clockwise opponents starting immediately to the left of `seatID`.
    private var orderedOpponents: [RollingGreenPlayerWire] {
        guard let selfIndex = state.players.firstIndex(where: { $0.seatID == seatID }) else {
            return state.players.filter { $0.seatID != seatID }
        }
        let after = state.players[(selfIndex + 1)...]
        let before = state.players[..<selfIndex]
        return Array(after) + Array(before)
    }

    private var selfPlayer: RollingGreenPlayerWire? {
        state.players.first(where: { $0.seatID == seatID })
    }

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            Group {
                switch snapshot.phase {
                case "wash":
                    washStage(size: geo.size, profile: profile)
                case "round_summary":
                    roundSummaryStage(profile: profile)
                default:
                    playStage(size: geo.size, profile: profile)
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

    private func washStage(size: CGSize, profile: TableLayoutProfile) -> some View {
        let target = max(1, state.washEnergyTarget)
        let progress = min(1.0, Double(state.washEnergy) / Double(target))
        let isWellMixed = state.washEnergy >= state.washEnergyTarget
        let opponents = orderedOpponents

        return Group {
            if profile.isCompact {
                compactWashStage(
                    size: size,
                    opponents: opponents,
                    progress: progress,
                    isWellMixed: isWellMixed
                )
            } else {
                wideWashStage(
                    size: size,
                    profile: profile,
                    opponents: opponents,
                    progress: progress,
                    isWellMixed: isWellMixed
                )
            }
        }
    }

    private func compactWashStage(
        size: CGSize,
        opponents: [RollingGreenPlayerWire],
        progress: Double,
        isWellMixed: Bool
    ) -> some View {
        let reservedVertical: CGFloat = 212
        let arenaDiameter = max(
            210,
            min(358, min(size.width - 24, size.height - reservedVertical))
        )

        return VStack(spacing: 8) {
            if !opponents.isEmpty {
                compactOpponentArc(
                    opponents: opponents,
                    isWashPhase: true,
                    isWellMixed: isWellMixed
                )
                .padding(.top, 2)
                .padding(.horizontal, 12)
            }

            Spacer(minLength: 2)

            circularMixingArena(
                diameter: arenaDiameter,
                progress: progress,
                isWellMixed: isWellMixed
            )
            .frame(width: arenaDiameter, height: arenaDiameter)
            .padding(.bottom, 7)

            Spacer(minLength: 4)

            VStack(spacing: 8) {
                SelfSeatAnchorRow(
                    label: displayName(for: seatID),
                    roleTag: nil,
                    trailingText: washSelfTrailingText,
                    compact: true,
                    showSelfPreview: !presence.isSolo
                )

                washBottomBar(isWellMixed: isWellMixed, profile: .compactPortrait)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
        }
    }

    private func wideWashStage(
        size: CGSize,
        profile: TableLayoutProfile,
        opponents: [RollingGreenPlayerWire],
        progress: Double,
        isWellMixed: Bool
    ) -> some View {
        let slots = wideSeatSlots(from: opponents)
        let hasTop = !slots.top.isEmpty
        let hasSides = slots.left != nil || slots.right != nil

        let effectiveWidth: CGFloat = profile.isLandscape ? min(size.width, 1000) : size.width
        let topReserve: CGFloat = hasTop ? (profile.isLandscape ? 88 : 96) : 16
        let bottomReserve: CGFloat = profile.isLandscape ? 104 : 114
        let sideReserve: CGFloat = hasSides ? (profile.isLandscape ? 250 : 210) : 48
        let maxDiameter: CGFloat = profile.isLandscape ? 500 : 540
        let arenaDiameter = max(
            240,
            min(
                maxDiameter,
                min(effectiveWidth - sideReserve, size.height - topReserve - bottomReserve - 24)
            )
        )

        return VStack(spacing: profile.isLandscape ? 8 : 14) {
            if hasTop {
                HStack(spacing: slots.top.count > 1 ? (profile.isLandscape ? 84 : 68) : 0) {
                    ForEach(slots.top) { opp in
                        washSeatPod(
                            for: opp,
                            calloutPlacement: .below,
                            isWellMixed: isWellMixed,
                            compact: false
                        )
                    }
                }
                .padding(.top, 2)
            }

            Spacer(minLength: 2)

            HStack(alignment: .center, spacing: profile.isLandscape ? 22 : 18) {
                if let left = slots.left {
                    washSeatPod(
                        for: left,
                        calloutPlacement: .trailing,
                        isWellMixed: isWellMixed,
                        compact: false
                    )
                    .frame(minWidth: profile.isLandscape ? 92 : 76, alignment: .trailing)
                }

                circularMixingArena(
                    diameter: arenaDiameter,
                    progress: progress,
                    isWellMixed: isWellMixed
                )
                .frame(width: arenaDiameter, height: arenaDiameter)
                .padding(.bottom, 7)

                if let right = slots.right {
                    washSeatPod(
                        for: right,
                        calloutPlacement: .leading,
                        isWellMixed: isWellMixed,
                        compact: false
                    )
                    .frame(minWidth: profile.isLandscape ? 92 : 76, alignment: .leading)
                }
            }
            .padding(.horizontal, profile.isLandscape ? 20 : 16)

            Spacer(minLength: 2)

            VStack(spacing: 8) {
                SelfSeatAnchorRow(
                    label: displayName(for: seatID),
                    roleTag: nil,
                    trailingText: washSelfTrailingText,
                    compact: false,
                    showSelfPreview: !presence.isSolo
                )

                washBottomBar(isWellMixed: isWellMixed, profile: profile)
            }
            .frame(maxWidth: profile.isLandscape ? 560 : 520)
            .padding(.horizontal, 24)
            .padding(.bottom, profile.isLandscape ? 12 : 18)
        }
        .frame(maxWidth: profile.isLandscape ? 1000 : .infinity, maxHeight: .infinity)
    }

    private var washSelfTrailingText: String {
        if state.round > 1, let me = selfPlayer {
            return "Round \(state.round) · \(me.score) pts"
        }
        return "Round \(state.round) · \(state.rules.deckCount) decks"
    }

    private func washSeatPod(
        for player: RollingGreenPlayerWire,
        calloutPlacement: SeatCalloutPlacement,
        isWellMixed: Bool,
        compact: Bool
    ) -> some View {
        let isMixing = player.washPushes > 0 && !isWellMixed
        let statText: String? = {
            if state.round > 1 { return "\(player.score) pts" }
            if isMixing { return "Mixing" }
            return nil
        }()
        return TableSeatPod(
            name: player.seatID,
            videoState: presence.videoState(for: player.seatID, isActiveTurn: isMixing),
            seatID: player.seatID,
            stat: statText,
            isActiveTurn: false,
            accentRing: isMixing ? HousePalette.brass.opacity(0.55) : nil,
            callout: nil,
            calloutPlacement: calloutPlacement,
            compact: compact,
            horizontalCompact: compact && orderedOpponents.count >= 4
        )
    }

    private func circularMixingArena(
        diameter: CGFloat,
        progress: Double,
        isWellMixed: Bool
    ) -> some View {
        let sortedCards = state.circle.sorted { $0.zOrder < $1.zOrder }
        let arenaR = max(0.1, state.arenaRadius)
        let cardW = max(22, min(36, diameter * 0.090))
        let cardH = cardW * 1.40
        let cardHalfDiag = hypot(cardW, cardH) * 0.5
        let usableRadius = max(20, (diameter * 0.5) - cardHalfDiag - 12)
        let showSwirlPrompt = state.washEnergy == 0 && dragVisualPoint == nil

        return ZStack {
            // Outer recessed table wood/baize rim
            Circle()
                .fill(HousePalette.well.opacity(0.94))
                .shadow(color: .black.opacity(0.48), radius: 16, x: 0, y: 8)

            // Brushed circular felt interior with warm parlor lamp pool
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
                .padding(7)

            // Subtle stitched brass inner compass ring
            Circle()
                .strokeBorder(
                    HousePalette.brass.opacity(0.18),
                    style: StrokeStyle(lineWidth: 1, dash: [4, 5])
                )
                .padding(18)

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

                        let shadowPath = Path(
                            roundedRect: rect.offsetBy(dx: 0.6, dy: 1.4),
                            cornerRadius: radius
                        )
                        layer.fill(shadowPath, with: .color(Color.black.opacity(0.32)))
                        layer.fill(outerPath, with: .color(HousePalette.cardIvory))
                        layer.fill(innerPath, with: .color(backColor))
                        layer.stroke(trimPath, with: .color(HousePalette.brass.opacity(0.75)), lineWidth: 0.75)
                        layer.fill(diamond, with: .color(HousePalette.brass.opacity(0.72)))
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
            .clipShape(Circle().inset(by: 7))

            // Recessed outer gauge track right on the circular table rim
            Circle()
                .stroke(HousePalette.hairlineStrong.opacity(0.55), lineWidth: 4.0)
                .padding(3.5)

            // Built-in Brass Rim Mixing Gauge (clockwise 0% -> 100%)
            if progress > 0 {
                Circle()
                    .trim(from: 0, to: CGFloat(progress))
                    .stroke(
                        AngularGradient(
                            colors: [
                                HousePalette.brass.opacity(0.78),
                                HousePalette.brass,
                                Color(red: 247.0 / 255.0, green: 221.0 / 255.0, blue: 158.0 / 255.0),
                                HousePalette.brass,
                            ],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: isWellMixed ? 4.6 : 4.0, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .padding(3.5)
                    .shadow(
                        color: HousePalette.brass.opacity(isWellMixed ? 0.50 : 0.24),
                        radius: isWellMixed ? 7 : 3
                    )
                    .animation(.easeOut(duration: 0.20), value: progress)
            }

            // Delicate translucent swirl-arrow glyph + quiet 3-word affordance (only at washEnergy == 0)
            swirlAffordanceOverlay(diameter: diameter)
                .opacity(showSwirlPrompt ? 1.0 : 0.0)
                .animation(.easeOut(duration: 0.24), value: showSwirlPrompt)
                .allowsHitTesting(false)
        }
        // Subtle lower-rim brass jewel pill tucked cleanly on the bottom rim edge
        .overlay(alignment: .bottom) {
            rimStatusJewel(isWellMixed: isWellMixed)
                .offset(y: 7)
                .allowsHitTesting(false)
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

    private func swirlAffordanceOverlay(diameter: CGFloat) -> some View {
        let glyphSize = max(56, min(84, diameter * 0.20))
        return VStack(spacing: 6) {
            Canvas { ctx, sz in
                let center = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let radius = min(sz.width, sz.height) * 0.36
                let strokeStyle = StrokeStyle(lineWidth: 2.0, lineCap: .round)

                // Twin graceful clockwise swirl arcs with subtle arrow tips
                for startDeg in [-135.0, 45.0] {
                    let endDeg = startDeg + 118.0
                    var arc = Path()
                    arc.addArc(
                        center: center,
                        radius: radius,
                        startAngle: .degrees(startDeg),
                        endAngle: .degrees(endDeg),
                        clockwise: false
                    )
                    ctx.stroke(arc, with: .color(HousePalette.brass.opacity(0.88)), style: strokeStyle)

                    let endRad = endDeg * .pi / 180.0
                    let tip = CGPoint(
                        x: center.x + CGFloat(cos(endRad)) * radius,
                        y: center.y + CGFloat(sin(endRad)) * radius
                    )
                    let tangentAngle = endRad + .pi / 2.0
                    let headLen: CGFloat = 6.5
                    var head = Path()
                    head.move(to: CGPoint(
                        x: tip.x - CGFloat(cos(tangentAngle - 0.55)) * headLen,
                        y: tip.y - CGFloat(sin(tangentAngle - 0.55)) * headLen
                    ))
                    head.addLine(to: tip)
                    head.addLine(to: CGPoint(
                        x: tip.x - CGFloat(cos(tangentAngle + 0.55)) * headLen,
                        y: tip.y - CGFloat(sin(tangentAngle + 0.55)) * headLen
                    ))
                    ctx.stroke(head, with: .color(HousePalette.brass.opacity(0.92)), style: strokeStyle)
                }
            }
            .frame(width: glyphSize, height: glyphSize)

            Text("Swirl to mix")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(HousePalette.textPrimary.opacity(0.92))
                .tracking(0.2)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(
            RadialGradient(
                colors: [
                    HousePalette.well.opacity(0.76),
                    HousePalette.well.opacity(0.46),
                    .clear,
                ],
                center: .center,
                startRadius: 10,
                endRadius: glyphSize * 1.15
            )
        )
    }

    private func rimStatusJewel(isWellMixed: Bool) -> some View {
        // Calm passive rim status (never solid brass button fill so Deal Hands owns primary CTA)
        HStack(spacing: 5) {
            if isWellMixed {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(HousePalette.liveEmerald)
                Text("Mixed")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(HousePalette.textPrimary)
            } else {
                Text("\(state.circleCount) cards")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(HousePalette.textSecondary)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 4)
        .background(HousePalette.well.opacity(0.95), in: Capsule(style: .circular))
        .overlay(
            Capsule(style: .circular).strokeBorder(
                isWellMixed ? HousePalette.liveEmerald.opacity(0.45) : HousePalette.hairlineStrong,
                lineWidth: 1
            )
        )
        .shadow(color: .black.opacity(0.35), radius: 4, y: 1.5)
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

    private func washBottomBar(isWellMixed: Bool, profile: TableLayoutProfile) -> some View {
        let canDeal = state.legal.startDeal
        let useBrassDeal = isWellMixed && canDeal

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
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .frame(minHeight: 48)
                .padding(.horizontal, 12)
            }
            .buttonStyle(FeltRaisedButtonStyle())
            .disabled(!state.legal.quickWash)

            Group {
                if useBrassDeal {
                    Button {
                        HouseHaptics.success()
                        onAction(["action": "start_deal"])
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "rectangle.stack.fill")
                                .font(.subheadline.weight(.bold))
                            Text("Deal Hands")
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(BrassPrimaryButtonStyle())
                } else {
                    Button {
                        HouseHaptics.success()
                        onAction(["action": "start_deal"])
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "rectangle.stack")
                                .font(.subheadline.weight(.semibold))
                            Text("Deal Hands")
                                .font(.system(.subheadline, design: .default, weight: .semibold))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 48)
                        .padding(.horizontal, 12)
                    }
                    .buttonStyle(FeltRaisedButtonStyle())
                    .disabled(!canDeal)
                }
            }
        }
    }

    // MARK: - Phase 2: Spatial Parlor Play Stage ("play")

    private func playStage(size: CGSize, profile: TableLayoutProfile) -> some View {
        let sortedHand = orderedHand(state.yourHand)
        let opponents = orderedOpponents
        let isMyTurn = state.rules.turnBasedPlay && snapshot.activeSeats.contains(seatID)
        let effectiveHandWidth: CGFloat = profile.isLandscape ? min(size.width, 1000) : size.width

        return VStack(spacing: profile.isLandscape ? 8 : (profile.isCompact ? 6 : 10)) {
            // Spatial parlor table with opponents seated around TableFeltRim
            if profile.isCompact {
                compactPlayTable(opponents: opponents)
                    .padding(.horizontal, 10)
            } else {
                widePlayTable(opponents: opponents, profile: profile)
                    .padding(.horizontal, profile.isLandscape ? 16 : 16)
            }

            // Contextual hand action controls ONLY when cards are selected (eliminates duplicate Draw + giant End Round bar!)
            if !selectedCardIDs.isEmpty {
                handActionBar(profile: profile)
                    .padding(.horizontal, profile.isLandscape ? 24 : (profile.isCompact ? 12 : 20))
            }

            // Quiet self-seat rail anchored directly above your hand (+ calm End Round pill when legal)
            HStack(spacing: 10) {
                SelfSeatAnchorRow(
                    label: displayName(for: seatID),
                    isActiveTurn: state.rules.turnBasedPlay && isMyTurn,
                    turnLabel: "Your Turn",
                    roleTag: nil,
                    trailingText: playSelfTrailingText,
                    compact: profile.isCompact,
                    showSelfPreview: !presence.isSolo
                )

                if state.legal.endRound && selectedCardIDs.isEmpty {
                    Button {
                        HouseHaptics.light()
                        showEndRoundConfirm = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "flag.checkered")
                                .font(.system(size: 11, weight: .semibold))
                            Text("End Round")
                                .font(.system(size: profile.isCompact ? 11.5 : 12, weight: .semibold))
                        }
                        .foregroundStyle(HousePalette.textSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(HousePalette.well.opacity(0.66), in: Capsule())
                        .overlay(Capsule().strokeBorder(HousePalette.hairlineStrong, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, profile.isLandscape ? 26 : (profile.isCompact ? 14 : 22))

            // Interactive bottom hand fan with multi-select tap support
            handFanTray(cards: sortedHand, availableWidth: effectiveHandWidth, profile: profile)
                .padding(.bottom, profile.isLandscape ? 10 : (profile.isCompact ? 10 : 14))
        }
        .frame(maxWidth: profile.isLandscape ? 1000 : .infinity, maxHeight: .infinity)
    }

    private var playSelfTrailingText: String? {
        let score = selfPlayer?.score ?? 0
        if score != 0 || state.round > 1 {
            return "\(score) pts"
        }
        return nil
    }

    private func compactPlayTable(opponents: [RollingGreenPlayerWire]) -> some View {
        VStack(spacing: 6) {
            if !opponents.isEmpty {
                compactOpponentArc(
                    opponents: opponents,
                    isWashPhase: false,
                    isWellMixed: true
                )
            }

            ZStack {
                TableFeltRim(cornerRadius: 28)

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 8) {
                        HStack(alignment: .top, spacing: 8) {
                            remainingCirclePile(profile: .compactPortrait)
                            centerCardsWell(cardSize: .crest, profile: .compactPortrait)
                        }

                        discardAndClaimRow(profile: .compactPortrait)

                        if !state.melds.isEmpty {
                            tableMeldsPanel(profile: .compactPortrait)
                        }
                    }
                    .padding(12)
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func widePlayTable(
        opponents: [RollingGreenPlayerWire],
        profile: TableLayoutProfile
    ) -> some View {
        let slots = wideSeatSlots(from: opponents)

        return ZStack {
            TableFeltRim(cornerRadius: profile.isLandscape ? 46 : 42)

            VStack(spacing: profile.isLandscape ? 8 : 12) {
                if !slots.top.isEmpty {
                    HStack(spacing: slots.top.count > 1 ? (profile.isLandscape ? 84 : 64) : 0) {
                        ForEach(slots.top) { opp in
                            playSeatPod(for: opp, calloutPlacement: .below, compact: false)
                        }
                    }
                    .padding(.top, profile.isLandscape ? 10 : 14)
                }

                HStack(alignment: .center, spacing: profile.isLandscape ? 14 : 12) {
                    if let left = slots.left {
                        playSeatPod(for: left, calloutPlacement: .trailing, compact: false)
                            .frame(minWidth: profile.isLandscape ? 86 : 76, alignment: .trailing)
                    }

                    if profile.isLandscape {
                        landscapeCenterSpread
                    } else {
                        portraitPadCenterSpread
                    }

                    if let right = slots.right {
                        playSeatPod(for: right, calloutPlacement: .leading, compact: false)
                            .frame(minWidth: profile.isLandscape ? 86 : 76, alignment: .leading)
                    }
                }
                .padding(.horizontal, profile.isLandscape ? 16 : 14)
                .padding(.bottom, profile.isLandscape ? 12 : 16)
                .frame(maxHeight: .infinity)
            }
        }
        .frame(maxHeight: .infinity)
    }

    /// Wide horizontal arrangement on iPad Landscape: remaining circle + discard, center pile,
    /// and table melds sit side-by-side between Left and Right seats so your bottom hand stays huge.
    private var landscapeCenterSpread: some View {
        HStack(alignment: .top, spacing: 12) {
            // Left deck column: Remaining circle stack + Discard pile
            VStack(spacing: 10) {
                remainingCirclePile(profile: .padLandscape)
                discardPileButton(profile: .padLandscape)
            }
            .frame(width: 150)

            // Center pile + Claim Center
            VStack(spacing: 8) {
                centerCardsWell(cardSize: .table, profile: .padLandscape)

                if state.legal.claimCenter && !state.centerCards.isEmpty {
                    claimCenterButton(compact: false)
                }
            }
            .frame(maxWidth: .infinity)

            // Right side-by-side Table Melds panel when melds exist
            if !state.melds.isEmpty {
                tableMeldsPanel(profile: .padLandscape)
                    .frame(minWidth: 210, idealWidth: 244, maxWidth: 280)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var portraitPadCenterSpread: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    remainingCirclePile(profile: .padPortrait)
                    centerCardsWell(cardSize: .table, profile: .padPortrait)
                }

                discardAndClaimRow(profile: .padPortrait)

                if !state.melds.isEmpty {
                    tableMeldsPanel(profile: .padPortrait)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func playSeatPod(
        for player: RollingGreenPlayerWire,
        calloutPlacement: SeatCalloutPlacement,
        compact: Bool
    ) -> some View {
        let isTurn = state.rules.turnBasedPlay && snapshot.activeSeats.contains(player.seatID)
        let cardWord = player.handCount == 1 ? "card" : "cards"
        let statText: String = {
            if player.score != 0 {
                return "\(player.handCount) \(cardWord) · \(player.score) pts"
            }
            return "\(player.handCount) \(cardWord)"
        }()

        return TableSeatPod(
            name: player.seatID,
            videoState: presence.videoState(for: player.seatID, isActiveTurn: isTurn),
            seatID: player.seatID,
            stat: statText,
            isActiveTurn: isTurn,
            callout: isTurn ? .brass("Turn") : nil,
            calloutPlacement: calloutPlacement,
            compact: compact,
            horizontalCompact: compact && orderedOpponents.count >= 4
        )
    }

    /// Curved upper-rim arc of compact video seat pods on iPhone Portrait.
    private func compactOpponentArc(
        opponents: [RollingGreenPlayerWire],
        isWashPhase: Bool,
        isWellMixed: Bool
    ) -> some View {
        let count = opponents.count
        return HStack(alignment: .bottom, spacing: count >= 4 ? 6 : 16) {
            ForEach(Array(opponents.enumerated()), id: \.element.id) { idx, opp in
                let arcDrop: CGFloat = {
                    guard count >= 3 else { return 0 }
                    let mid = Double(count - 1) * 0.5
                    let norm = abs(Double(idx) - mid) / max(1.0, mid)
                    return CGFloat(norm * norm) * 10
                }()
                Group {
                    if isWashPhase {
                        washSeatPod(
                            for: opp,
                            calloutPlacement: .below,
                            isWellMixed: isWellMixed,
                            compact: true
                        )
                    } else {
                        playSeatPod(for: opp, calloutPlacement: .below, compact: true)
                    }
                }
                .offset(y: arcDrop)
            }
        }
        .padding(.bottom, count >= 3 ? 8 : 0)
    }

    private struct WideSeatSlots {
        let left: RollingGreenPlayerWire?
        let top: [RollingGreenPlayerWire]
        let right: RollingGreenPlayerWire?
    }

    /// Places opponents spatially around the table perimeter:
    /// 1P opp -> Top; 2P opps -> Left & Right; 3P opps -> Left, Top, Right;
    /// 4+ opps -> Left, Top row (2+), Right.
    private func wideSeatSlots(from opponents: [RollingGreenPlayerWire]) -> WideSeatSlots {
        switch opponents.count {
        case 0:
            return WideSeatSlots(left: nil, top: [], right: nil)
        case 1:
            return WideSeatSlots(left: nil, top: [opponents[0]], right: nil)
        case 2:
            return WideSeatSlots(left: opponents[0], top: [], right: opponents[1])
        case 3:
            return WideSeatSlots(left: opponents[0], top: [opponents[1]], right: opponents[2])
        default:
            return WideSeatSlots(
                left: opponents.first,
                top: Array(opponents.dropFirst().dropLast()),
                right: opponents.last
            )
        }
    }

    // MARK: - Center Table Surfaces

    private func remainingCirclePile(profile: TableLayoutProfile) -> some View {
        let backW: CGFloat = profile.isCompact ? 48 : (profile.isLandscape ? 56 : 60)
        let canDraw = state.legal.drawFromCircle

        return Button {
            guard canDraw else { return }
            HouseHaptics.light()
            onAction(["action": "draw_from_circle"])
        } label: {
            VStack(spacing: 5) {
                ZStack {
                    if state.circleCount > 0 {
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
                                color: canDraw ? HousePalette.brass.opacity(0.38) : .clear,
                                radius: canDraw ? 10 : 0
                            )
                    } else {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                HousePalette.hairlineStrong,
                                style: StrokeStyle(lineWidth: 1.2, dash: [4, 4])
                            )
                            .frame(width: backW, height: backW * 1.40)
                            .overlay(
                                Image(systemName: "circle.dashed")
                                    .font(.caption)
                                    .foregroundStyle(HousePalette.textMuted.opacity(0.6))
                            )
                    }
                }
                .frame(width: backW + 14, height: backW * 1.40 + 6)
                .overlay(alignment: .topTrailing) {
                    if state.circleCount > 0 {
                        Text("\(state.circleCount)")
                            .font(.system(size: 10, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(canDraw ? HousePalette.brassInk : HousePalette.textPrimary)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule().fill(canDraw ? HousePalette.brass : HousePalette.well.opacity(0.92))
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    canDraw ? Color.white.opacity(0.32) : HousePalette.hairlineStrong,
                                    lineWidth: 0.8
                                )
                            )
                            .offset(x: 3, y: -3)
                    }
                }

                Text(canDraw ? "Draw" : "Circle")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(canDraw ? HousePalette.brass : HousePalette.textMuted)
            }
            .padding(.horizontal, profile.isCompact ? 8 : 10)
            .padding(.vertical, 7)
            .frame(maxWidth: profile.isLandscape ? .infinity : nil)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(canDraw ? HousePalette.raised.opacity(0.38) : HousePalette.well.opacity(0.45))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        canDraw ? HousePalette.brass.opacity(0.68) : HousePalette.hairline,
                        lineWidth: canDraw ? 1.4 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(!canDraw)
        .accessibilityLabel("Draw from circle, \(state.circleCount) cards remaining")
    }

    private func centerCardsWell(
        cardSize: PlayingCardView.CardSize,
        profile: TableLayoutProfile
    ) -> some View {
        let visibleCards = Array(state.centerCards.suffix(profile.isCompact ? 4 : 6))
        let highlightPlayTarget = selectedCardIDs.count == 1 && state.legal.playToCenter

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Center")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(highlightPlayTarget ? HousePalette.brass : HousePalette.textSecondary)
                Spacer(minLength: 4)
                if !state.centerCards.isEmpty {
                    Text("\(state.centerCards.count)")
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(HousePalette.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(HousePalette.well.opacity(0.75), in: Capsule())
                }
            }

            if visibleCards.isEmpty {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        highlightPlayTarget ? HousePalette.brass.opacity(0.75) : HousePalette.hairline,
                        style: StrokeStyle(lineWidth: highlightPlayTarget ? 1.6 : 1, dash: [5, 5])
                    )
                    .frame(height: profile.isCompact ? 78 : (profile.isLandscape ? 114 : 96))
                    .overlay(
                        Image(systemName: highlightPlayTarget ? "plus.circle" : "suit.club")
                            .font(.title3.weight(.medium))
                            .foregroundStyle(
                                highlightPlayTarget
                                    ? HousePalette.brass.opacity(0.85)
                                    : HousePalette.textMuted.opacity(0.38)
                            )
                    )
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: visibleCards.count >= 4 ? -16 : (profile.isCompact ? 6 : 8)) {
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
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(highlightPlayTarget ? HousePalette.brassSoft.opacity(0.28) : HousePalette.well.opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    highlightPlayTarget ? HousePalette.brass.opacity(0.75) : HousePalette.hairline,
                    lineWidth: highlightPlayTarget ? 1.4 : 1
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture {
            guard highlightPlayTarget, let chosenID = orderedSelectedCardIDs().first else { return }
            HouseHaptics.medium()
            selectedCardIDs.removeAll()
            onAction(["action": "play_to_center", "card_id": .from(chosenID)])
        }
    }

    private func discardAndClaimRow(profile: TableLayoutProfile) -> some View {
        HStack(spacing: 8) {
            discardPileButton(profile: profile)

            Spacer(minLength: 6)

            if state.legal.claimCenter && !state.centerCards.isEmpty {
                claimCenterButton(compact: profile.isCompact)
            }
        }
    }

    private func claimCenterButton(compact: Bool) -> some View {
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
                    .font(compact ? .caption.weight(.bold) : .subheadline.weight(.semibold))
                    .foregroundStyle(HousePalette.textPrimary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .padding(.horizontal, compact ? 11 : 14)
            .padding(.vertical, compact ? 9 : 10)
        }
        .buttonStyle(FeltRaisedButtonStyle())
    }

    private func discardPileButton(profile: TableLayoutProfile) -> some View {
        let canPickDiscard = state.legal.drawFromDiscard && state.discardTop != nil
        let highlightDiscardTarget = selectedCardIDs.count == 1 && state.legal.discard

        let content = HStack(spacing: 9) {
            if let top = state.discardTop {
                PlayingCardView(
                    card: top.toPitchCard(),
                    prefs: prefs,
                    size: profile.isCompact ? .mini : .crest,
                    isWinnerHighlighted: canPickDiscard
                )
            } else {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(
                        highlightDiscardTarget ? HousePalette.brass : HousePalette.hairlineStrong,
                        style: StrokeStyle(lineWidth: highlightDiscardTarget ? 1.5 : 1, dash: [4, 4])
                    )
                    .frame(width: profile.isCompact ? 36 : 44, height: profile.isCompact ? 50 : 62)
                    .overlay(
                        Image(systemName: "tray")
                            .font(.caption)
                            .foregroundStyle(
                                highlightDiscardTarget ? HousePalette.brass : HousePalette.textMuted.opacity(0.6)
                            )
                    )
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Discard")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(
                        (canPickDiscard || highlightDiscardTarget)
                            ? HousePalette.brass
                            : HousePalette.textPrimary
                    )
                if let top = state.discardTop {
                    Text("\(top.shortLabel) · \(state.discardCount)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(HousePalette.textSecondary)
                        .monospacedDigit()
                        .lineLimit(1)
                } else {
                    Text("0")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(HousePalette.textMuted)
                        .monospacedDigit()
                }
            }
            if profile.isLandscape {
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: profile.isLandscape ? .infinity : nil, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(canPickDiscard ? HousePalette.raised.opacity(0.42) : HousePalette.well.opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    (canPickDiscard || highlightDiscardTarget)
                        ? HousePalette.brass.opacity(0.68)
                        : HousePalette.hairline,
                    lineWidth: (canPickDiscard || highlightDiscardTarget) ? 1.4 : 1
                )
        )

        return Group {
            if highlightDiscardTarget, let chosenID = orderedSelectedCardIDs().first {
                Button {
                    HouseHaptics.light()
                    selectedCardIDs.removeAll()
                    onAction(["action": "discard", "card_id": .from(chosenID)])
                } label: {
                    content
                }
                .buttonStyle(.plain)
            } else if canPickDiscard {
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

    private func tableMeldsPanel(profile: TableLayoutProfile) -> some View {
        let canAddToMeld = !selectedCardIDs.isEmpty && state.legal.playMeld

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Melds")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(canAddToMeld ? HousePalette.brass : HousePalette.textSecondary)
                Spacer(minLength: 4)
                Text("\(state.melds.count)")
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(HousePalette.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(HousePalette.well.opacity(0.75), in: Capsule())
            }

            if profile.isLandscape {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(state.melds) { meld in
                            meldTile(meld: meld, canAddToMeld: canAddToMeld)
                        }
                    }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(state.melds) { meld in
                            meldTile(meld: meld, canAddToMeld: canAddToMeld)
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(HousePalette.well.opacity(0.45), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(HousePalette.hairline, lineWidth: 1)
        )
    }

    @ViewBuilder
    private func meldTile(meld: RollingGreenMeldWire, canAddToMeld: Bool) -> some View {
        let canAppendHere = canAddToMeld && (meld.shared || meld.ownerSeat == seatID)
        let meldContent = VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text(meld.ownerSeat == seatID ? "Yours" : meld.ownerSeat)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(meld.ownerSeat == seatID ? HousePalette.brass : HousePalette.textPrimary)
                    .lineLimit(1)
                if canAppendHere {
                    Image(systemName: "plus")
                        .font(.system(size: 9, weight: .black))
                        .foregroundStyle(HousePalette.brassInk)
                        .padding(3.5)
                        .background(HousePalette.brass, in: Circle())
                }
            }

            HStack(spacing: -10) {
                ForEach(meld.cards) { card in
                    PlayingCardView(
                        card: card.toPitchCard(),
                        prefs: prefs,
                        size: .mini
                    )
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(canAppendHere ? HousePalette.brassSoft.opacity(0.35) : HousePalette.well.opacity(0.76))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(
                    canAppendHere ? HousePalette.brass : HousePalette.hairline,
                    lineWidth: canAppendHere ? 1.8 : 1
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
            .accessibilityLabel("Add selected cards to \(meld.ownerSeat == seatID ? "your" : meld.ownerSeat) meld")
        } else {
            meldContent
        }
    }

    // MARK: - Crisp Contextual Hand Action Bar (Zero Instructional Prose)

    private func handActionBar(profile: TableLayoutProfile) -> some View {
        let count = selectedCardIDs.count
        let btnHeight: CGFloat = profile.isCompact ? 42 : 46

        return Group {
            if count == 0 {
                HStack(spacing: 10) {
                    if state.legal.drawFromCircle {
                        Button {
                            HouseHaptics.light()
                            onAction(["action": "draw_from_circle"])
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "plus.rectangle.on.rectangle")
                                    .font(.subheadline.weight(.semibold))
                                Text("Draw")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: btnHeight)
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
                            .frame(minHeight: btnHeight)
                            .padding(.horizontal, 12)
                        }
                        .buttonStyle(FeltRaisedButtonStyle())
                    }
                }
            } else if count == 1, let chosenID = orderedSelectedCardIDs().first {
                let chosenLabel = state.yourHand.first(where: { $0.id == chosenID })?.shortLabel ?? ""
                HStack(spacing: 8) {
                    Button {
                        HouseHaptics.medium()
                        selectedCardIDs.removeAll()
                        onAction(["action": "play_to_center", "card_id": .from(chosenID)])
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.subheadline.weight(.bold))
                            Text("Play")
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
                            Text(chosenLabel.isEmpty ? "Discard" : "Discard \(chosenLabel)")
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 50)
                        .padding(.horizontal, 12)
                    }
                    .buttonStyle(FeltRaisedButtonStyle())
                    .disabled(!state.legal.discard)

                    clearSelectionButton(height: 50)
                }
            } else if count == 2 {
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "rectangle.stack.badge.plus")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(HousePalette.brass)
                        Text("2 selected")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(HousePalette.textPrimary)
                            .monospacedDigit()
                    }
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: btnHeight)
                    .background(HousePalette.well.opacity(0.76), in: RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous)
                            .strokeBorder(HousePalette.brass.opacity(0.45), lineWidth: 1)
                    )

                    clearSelectionButton(height: btnHeight)
                }
            } else {
                let ordered = orderedSelectedCardIDs()
                HStack(spacing: 8) {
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
                            Text("Lay Meld (\(ordered.count))")
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(BrassPrimaryButtonStyle())
                    .disabled(!state.legal.playMeld)

                    clearSelectionButton(height: 50)
                }
            }
        }
        .frame(maxWidth: profile.isLandscape ? 580 : .infinity)
    }

    private func clearSelectionButton(height: CGFloat) -> some View {
        Button {
            HouseHaptics.light()
            selectedCardIDs.removeAll()
        } label: {
            Image(systemName: "xmark")
                .font(.subheadline.weight(.bold))
                .frame(width: height, height: height)
        }
        .buttonStyle(FeltRaisedButtonStyle())
        .accessibilityLabel("Clear selection")
    }

    // MARK: - Bottom Hand Fan

    private func handFanTray(
        cards: [WireCard],
        availableWidth: CGFloat,
        profile: TableLayoutProfile
    ) -> some View {
        let estCardW: CGFloat = {
            switch prefs.indexSize {
            case .standard: return 82
            case .large: return 87
            case .extraLarge: return 92
            }
        }()
        let minVisibleStrip: CGFloat = profile.isCompact ? 34 : 46
        let maxTrayW: CGFloat = profile.isLandscape ? min(availableWidth - 40, 960) : availableWidth - 24
        let usableW = max(240, maxTrayW)

        let spacing: CGFloat = {
            guard cards.count > 1 else { return 0 }
            let fitStep = (usableW - estCardW) / CGFloat(cards.count - 1)
            let clampedStep = max(minVisibleStrip, min(estCardW + 8, fitStep))
            return clampedStep - estCardW
        }()

        return Group {
            if cards.isEmpty {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(HousePalette.hairline, style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                    .frame(width: 140, height: 96)
                    .overlay(
                        Text("Hand Empty")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(HousePalette.textMuted)
                    )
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
                                    size: .hand,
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
                    .padding(.top, 18)
                    .padding(.bottom, 4)
                    .frame(minWidth: availableWidth)
                }
            }
        }
    }

    // MARK: - Phase 3: Round Summary ("round_summary")

    private struct RoundScoreBreakdown {
        let melded: Int
        let captured: Int
        let outBonus: Int
        let leftCount: Int
        let roundDelta: Int
        let total: Int

        var earned: Int { melded + captured + outBonus }
    }

    private func roundBreakdown(
        for player: RollingGreenPlayerWire,
        summary: RollingGreenRoundSummaryWire?
    ) -> RoundScoreBreakdown {
        let melded = state.melds
            .filter { $0.ownerSeat == player.seatID }
            .reduce(0) { $0 + $1.cards.count }
        let captured = player.capturedCount
        let outBonus = (summary?.wentOutSeat == player.seatID) ? 5 : 0
        let leftCount = state.revealedHands?[player.seatID]?.count ?? player.handCount
        let roundDelta = summary?.roundScores[player.seatID] ?? 0
        let total = summary?.cumulativeScores[player.seatID] ?? player.score
        return RoundScoreBreakdown(
            melded: melded,
            captured: captured,
            outBonus: outBonus,
            leftCount: leftCount,
            roundDelta: roundDelta,
            total: total
        )
    }

    private func breakdownDetailSubtitle(_ row: RoundScoreBreakdown) -> String? {
        guard row.captured > 0 || row.outBonus > 0 else { return nil }
        var parts: [String] = []
        if row.melded > 0 { parts.append("+\(row.melded) melds") }
        if row.captured > 0 { parts.append("+\(row.captured) claimed") }
        if row.outBonus > 0 { parts.append("+\(row.outBonus) out") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func roundSummaryStage(profile: TableLayoutProfile) -> some View {
        let summary = state.lastRoundSummary
        let opponents = orderedOpponents
        let orderedPlayers = state.players.sorted { a, b in
            let sa = summary?.cumulativeScores[a.seatID] ?? a.score
            let sb = summary?.cumulativeScores[b.seatID] ?? b.score
            if sa != sb { return sa > sb }
            return a.seatID < b.seatID
        }
        let breakdowns: [String: RoundScoreBreakdown] = Dictionary(
            uniqueKeysWithValues: orderedPlayers.map { ($0.seatID, roundBreakdown(for: $0, summary: summary)) }
        )
        let anyCaptured = orderedPlayers.contains { (breakdowns[$0.seatID]?.captured ?? 0) > 0 }
        let anyOutBonus = orderedPlayers.contains { (breakdowns[$0.seatID]?.outBonus ?? 0) > 0 }
        let earnedColumnTitle = (anyCaptured || anyOutBonus) ? "Earned" : "Melds"
        let colW: (earned: CGFloat, left: CGFloat, round: CGFloat, total: CGFloat) = profile.isWide
            ? (58, 52, 60, 62)
            : (48, 44, 50, 52)
        let meldsBySeat: [String: [RollingGreenMeldWire]] = Dictionary(grouping: state.melds, by: \.ownerSeat)
        let hasLaidMelds = !state.melds.isEmpty

        return VStack(spacing: profile.isWide ? 10 : 8) {
            // Calm row of opponent video pods stays visible across the top between rounds
            if !opponents.isEmpty {
                HStack(spacing: profile.isCompact ? (opponents.count >= 4 ? 6 : 14) : 24) {
                    ForEach(opponents) { opp in
                        let total = summary?.cumulativeScores[opp.seatID] ?? opp.score
                        let wentOut = summary?.wentOutSeat == opp.seatID
                        TableSeatPod(
                            name: opp.seatID,
                            videoState: presence.videoState(for: opp.seatID, isActiveTurn: false),
                            seatID: opp.seatID,
                            stat: "\(total) pts",
                            isActiveTurn: false,
                            accentRing: wentOut ? HousePalette.brass : nil,
                            callout: wentOut ? .cue("Went Out") : nil,
                            calloutPlacement: .below,
                            compact: profile.isCompact,
                            horizontalCompact: profile.isCompact && opponents.count >= 4
                        )
                    }
                }
                .padding(.top, 4)
                .padding(.horizontal, profile.isWide ? 24 : 12)
                .frame(maxWidth: profile.isLandscape ? 1000 : .infinity)
            }

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    VStack(spacing: 5) {
                        Text(snapshot.finished ? "Session Complete" : "Round \(summary?.round ?? state.round) Complete")
                            .font(.system(size: profile.isWide ? 28 : 23, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)

                        if let outSeat = summary?.wentOutSeat {
                            Text("\(outSeat) cleared their hand (+5 bonus)")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(HousePalette.brass)
                        } else if let endedBy = summary?.endedBy {
                            Text("Closed by \(endedBy)")
                                .font(.subheadline)
                                .foregroundStyle(HousePalette.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(.top, 4)

                    // Honest score ledger showing Melds/Earned + Remaining Cards = Round Delta
                    VStack(spacing: 0) {
                        HStack(spacing: 6) {
                            Text("Player")
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(earnedColumnTitle)
                                .frame(width: colW.earned, alignment: .trailing)
                            Text("Left")
                                .frame(width: colW.left, alignment: .trailing)
                            Text("Round")
                                .frame(width: colW.round, alignment: .trailing)
                            Text("Total")
                                .frame(width: colW.total, alignment: .trailing)
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(HousePalette.textMuted)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(HousePalette.baizeEdge.opacity(0.65))

                        ForEach(Array(orderedPlayers.enumerated()), id: \.element.id) { idx, player in
                            let isSelf = player.seatID == seatID
                            let row = breakdowns[player.seatID] ?? roundBreakdown(for: player, summary: summary)
                            let detailSubtitle = breakdownDetailSubtitle(row)

                            HStack(spacing: 6) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 5) {
                                        if idx == 0 {
                                            Image(systemName: "crown.fill")
                                                .font(.caption2)
                                                .foregroundStyle(HousePalette.brass)
                                        }
                                        Text(displayName(for: player.seatID))
                                            .font(.subheadline.weight(isSelf ? .bold : .semibold))
                                            .foregroundStyle(isSelf ? HousePalette.brass : HousePalette.textPrimary)
                                            .lineLimit(1)
                                    }

                                    if let detailSubtitle {
                                        Text(detailSubtitle)
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(HousePalette.textMuted)
                                            .monospacedDigit()
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                Text(row.earned > 0 ? "+\(row.earned)" : "0")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(row.earned > 0 ? HousePalette.liveEmerald : HousePalette.textMuted)
                                    .monospacedDigit()
                                    .frame(width: colW.earned, alignment: .trailing)

                                Text(row.leftCount > 0 ? "-\(row.leftCount)" : "0")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(row.leftCount > 0 ? HousePalette.alertCoral : HousePalette.textMuted)
                                    .monospacedDigit()
                                    .frame(width: colW.left, alignment: .trailing)

                                Text(row.roundDelta > 0 ? "+\(row.roundDelta)" : "\(row.roundDelta)")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(
                                        row.roundDelta > 0
                                            ? HousePalette.liveEmerald
                                            : (row.roundDelta < 0 ? HousePalette.alertCoral : HousePalette.textMuted)
                                    )
                                    .monospacedDigit()
                                    .frame(width: colW.round, alignment: .trailing)

                                Text("\(row.total)")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(HousePalette.textPrimary)
                                    .monospacedDigit()
                                    .frame(width: colW.total, alignment: .trailing)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(isSelf ? HousePalette.brassSoft.opacity(0.35) : Color.clear)

                            if idx < orderedPlayers.count - 1 {
                                Rectangle()
                                    .fill(HousePalette.hairline)
                                    .frame(height: 1)
                                    .padding(.horizontal, 12)
                            }
                        }

                        // Quiet 1-line scoring key so the arithmetic is transparent at a glance
                        Text(
                            anyCaptured
                                ? "Melds & claimed +1 per card · Cards left -1 each · Going out +5"
                                : "Melds +1 per card · Cards left -1 each · Going out +5"
                        )
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(HousePalette.textMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(HousePalette.baizeEdge.opacity(0.38))
                    }
                    .background(HousePalette.well.opacity(0.84), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(HousePalette.hairlineStrong, lineWidth: 1)
                    )

                    if hasLaidMelds {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Melds Laid (+1 per card)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(HousePalette.textSecondary)

                            ForEach(orderedPlayers) { player in
                                if let playerMelds = meldsBySeat[player.seatID], !playerMelds.isEmpty {
                                    let meldCardCount = playerMelds.reduce(0) { $0 + $1.cards.count }
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(displayName(for: player.seatID))
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(player.seatID == seatID ? HousePalette.brass : HousePalette.textPrimary)
                                                .lineLimit(1)
                                            Text("+\(meldCardCount)")
                                                .font(.caption2.weight(.bold).monospacedDigit())
                                                .foregroundStyle(HousePalette.liveEmerald)
                                        }
                                        .frame(width: 78, alignment: .leading)

                                        ScrollView(.horizontal, showsIndicators: false) {
                                            HStack(spacing: 10) {
                                                ForEach(playerMelds) { meld in
                                                    HStack(spacing: -12) {
                                                        ForEach(meld.cards) { card in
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

                    if let revealed = state.revealedHands, revealed.values.contains(where: { !$0.isEmpty }) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Remaining Cards (-1 per card)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(HousePalette.textSecondary)

                            ForEach(orderedPlayers) { player in
                                if let cards = revealed[player.seatID], !cards.isEmpty {
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(displayName(for: player.seatID))
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(player.seatID == seatID ? HousePalette.brass : HousePalette.textPrimary)
                                                .lineLimit(1)
                                            Text("-\(cards.count)")
                                                .font(.caption2.weight(.bold).monospacedDigit())
                                                .foregroundStyle(HousePalette.alertCoral)
                                        }
                                        .frame(width: 78, alignment: .leading)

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
                }
                .padding(.horizontal, profile.isWide ? 32 : 16)
                .padding(.bottom, 16)
                .frame(maxWidth: profile.isLandscape ? 660 : 580)
                .frame(maxWidth: .infinity)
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
                .frame(maxWidth: profile.isLandscape ? 420 : 560)
                .padding(.horizontal, profile.isWide ? 32 : 16)
                .padding(.bottom, profile.isWide ? 16 : 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
