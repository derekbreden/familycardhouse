import SwiftUI
import FCHMobileCore

struct PitchGameView: View {
    @Environment(\.tableSeats) private var tableSeats
    let snapshot: SeatViewSnapshot
    let state: PitchSeatState
    let seatID: String
    let isSolo: Bool
    let presence: TablePresenceContext
    let prefs: PersonalPrefs
    var onReviewTrick: ((PitchCompletedTrickWire) -> Void)? = nil
    let onAction: (JSONValue) -> Void

    @Environment(TableMenuExtras.self) private var menuExtras: TableMenuExtras?

    @State private var previewTrump: WireSuit? = nil
    @State private var selectedTrump: WireSuit? = nil
    @State private var partnerStepActive: Bool = false
    @State private var selectedPartnerRank: String? = nil
    @State private var selectedDiscardIDs: Set<UInt32> = []
    @State private var inspectedCardID: UInt32? = nil
    @State private var submitted: UInt64?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed: Int?
    @State private var sweeping: Int?
    @State private var collected: Int?
    private var showingTrick: PitchCompletedTrickWire? {
        guard state.currentTrick.isEmpty, let last = state.lastTrick, last.number != collected else { return nil }
        return last
    }
    @State private var autoPreselectedHand: Int = -1

    private var pointsMode: String { state.rules.pointsMode }
    private var maxBidPoints: Int { state.rules.maxBid }
    private var clockwiseOpponents: [String] {
        guard let myIdx = state.seats.firstIndex(of: seatID) else {
            return state.seats.filter { $0 != seatID }
        }
        var ordered: [String] = []
        for step in 1..<state.seats.count {
            ordered.append(state.seats[(myIdx + step) % state.seats.count])
        }
        return ordered
    }

    private func displayedSeats(short: Bool) -> [String] {
        isSolo || short ? clockwiseOpponents : clockwiseOpponents + [seatID]
    }

    private var isMyTurn: Bool {
        snapshot.phase != "hand_summary" && !snapshot.finished && snapshot.activeSeats.contains(seatID)
    }

    private var activeSortTrump: WireSuit? {
        if let declared = state.trump { return declared }
        if (snapshot.phase == "choose_trump" || snapshot.phase == "choose_trump_and_partner") && state.legal.canChooseTrump {
            return selectedTrump ?? previewTrump
        }
        return previewTrump
    }

    private var orderedHand: [OrderedHandCard] {
        CardHandOrdering.orderPitchHand(
            state.yourHand,
            trump: activeSortTrump,
            pointsMode: pointsMode
        )
    }

    private var exchangePartition: PitchExchangePartition {
        CardHandOrdering.pitchExchangePartition(
            state.yourHand,
            trump: state.trump,
            pointsMode: pointsMode
        )
    }

    private var discardableIDSet: Set<UInt32> {
        Set(state.legal.discardableCardIDs)
    }

    private var mandatoryDiscardIDSet: Set<UInt32> {
        Set(state.legal.mandatoryDiscardCardIDs)
    }

    private var mandatoryKeeperIDs: Set<UInt32> {
        guard snapshot.phase == "exchange" && state.legal.canDiscard else { return [] }
        return Set(state.yourHand.map(\.id)).subtracting(discardableIDSet)
    }

    private var requiredMinDiscard: Int {
        state.legal.discardMinCards ?? max(0, state.yourHand.count - state.rules.keepCards)
    }

    private var requiredMaxDiscard: Int {
        state.legal.discardMaxCards ?? state.legal.discardableCardIDs.count
    }

    private var effectiveDiscardIDs: Set<UInt32> {
        if snapshot.phase == "exchange" && state.legal.canDiscard && autoPreselectedHand != state.handNumber && selectedDiscardIDs.isEmpty {
            return computeDefaultOffSuitDiscards()
        }
        return selectedDiscardIDs
    }

    var body: some View {
        GeometryReader { geo in
            let profile = TableLayoutProfile(size: geo.size)
            activeTablePhase(size: geo.size, profile: profile)
        }
        .onChange(of: isMyTurn) { _, _ in inspectedCardID = nil }
        .onChange(of: state.trickNumber) { _, _ in inspectedCardID = nil }
        .task(id: showingTrick?.number) {
            guard let showingTrick else { return }
            do {
                try await Task.sleep(for: .milliseconds(PitchPace.land))
                revealed = showingTrick.number
                try await Task.sleep(for: .milliseconds(PitchPace.read))
                withAnimation(reduceMotion ? nil : .easeInOut(duration: Double(PitchPace.sweep) / 1000)) {
                    sweeping = showingTrick.number
                }
                try await Task.sleep(for: .milliseconds(PitchPace.sweep))
                if snapshot.phase != "play" {
                    try await Task.sleep(for: .milliseconds(PitchPace.linger))
                }
                collected = showingTrick.number
            } catch { return }
        }
        .task(id: submitted) {
            guard submitted != nil else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { submitted = nil }
        }
        .environment(\.equalPitchJokers, state.rules.firstJokerHigh)
        .onChange(of: snapshot.phase) { _, newPhase in
            inspectedCardID = nil
            if newPhase == "choose_trump" || newPhase == "choose_trump_and_partner" {
                selectedTrump = previewTrump
                partnerStepActive = false
                selectedPartnerRank = nil
            }
            if newPhase == "exchange" {
                autoPrestageOffSuitDiscards()
            } else {
                selectedDiscardIDs.removeAll()
                if newPhase == "play" {
                    previewTrump = nil
                }
            }
        }
        .onChange(of: state.handNumber) { _, _ in
            collected = nil
            revealed = nil
            sweeping = nil
            submitted = nil
            previewTrump = nil
            selectedTrump = nil
            partnerStepActive = false
            selectedPartnerRank = nil
            selectedDiscardIDs.removeAll()
            inspectedCardID = nil
            autoPreselectedHand = -1
        }
        .onAppear {
            if collected == nil { collected = state.lastTrick?.number }
            if snapshot.phase == "exchange" {
                autoPrestageOffSuitDiscards()
            }
            if snapshot.phase == "choose_trump" || snapshot.phase == "choose_trump_and_partner" {
                selectedTrump = previewTrump
                partnerStepActive = false
                selectedPartnerRank = nil
            }
        }
    }

    private var turn: String {
        switch snapshot.phase {
        case "cut": "cut"
        case "auction": "bid"
        case "choose_trump", "choose_trump_and_partner": "turn"
        case "kitty": "kitty"
        case "exchange": "discard"
        case "play": "play"
        default: "turn"
        }
    }

    private var actor: String? {
        if showingTrick != nil { return nil }
        return isMyTurn ? seatID : snapshot.activeSeats.first
    }

    private func name(_ seat: String) -> String {
        seat == seatID ? "You" : tableSeats.displayName(seat, selfSeatID: seatID)
    }

    private func paper(_ card: WireCard, width: CGFloat, onTable: Bool = false) -> PitchPaper {
        PitchPaper(card: card, prefs: prefs, equalJokers: state.rules.firstJokerHigh, trump: activeSortTrump,
                   pointsMode: pointsMode, width: width, onTable: onTable)
    }

    @ViewBuilder
    private func bidInfo(_ seat: String, small: Bool, named: Bool = false) -> some View {
        if snapshot.phase == "auction" {
            if let entry = state.auction.history.last(where: { $0.seat == seat }) {
                let value = switch entry.bid {
                case .pass: "Pass"
                case .moon: "Moon"
                case .bid(let amount): "Bid \(amount)"
                }
                let leading = state.auction.highBidder == seat
                Text(value)
                    .font(.system(size: small ? 13 : 17, weight: .semibold))
                    .foregroundStyle(leading ? ScorePadPalette.inkHeader : HousePalette.textPrimary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(leading ? ScorePadPalette.paperTop : Color.clear, in: RoundedRectangle(cornerRadius: 5))
            }
        } else if state.auction.highBidder == seat {
            let size: CGFloat = small ? 10 : 14
            HStack(spacing: size * 0.4) {
                VStack(spacing: 2) {
                    Text(named ? "\(name(seat))’s bid" : "Bid").lineLimit(1)
                    Text(state.auction.highBidMoon ? "Moon" : "\(state.auction.highBid ?? 0)")
                        .font(.system(size: size * 1.4, weight: .bold))
                        .overlay(Ellipse().stroke(lineWidth: 1.3).padding(.horizontal, -3).rotationEffect(.degrees(-9)))
                }
                if let trump = state.trump {
                    Divider().frame(height: size * 2.6)
                    VStack(spacing: 2) {
                        Text("Trump")
                        Image(systemName: trump.playingSuit.sfSymbolName)
                            .font(.system(size: size * 1.5))
                            .foregroundStyle(trump.isRed ? Color(red: 0.68, green: 0.08, blue: 0.15) : ScorePadPalette.inkHeader)
                            .accessibilityLabel(trump.rawValue)
                    }
                }
                let extraTeammates = state.partnerRevealed && state.biddingTeam.count > 2
                    ? state.biddingTeam.filter { $0 != seat }.map(name)
                    : []
                if state.goingAlone || state.partnerSeat != nil || !extraTeammates.isEmpty || state.calledPartnerLabel != nil {
                    let partner = state.partnerRevealed ? state.partnerSeat : nil
                    let teamStr = extraTeammates.isEmpty ? nil : extraTeammates.joined(separator: " · ")
                    let value = state.goingAlone ? "Alone" : (partner.map(name) ?? teamStr ?? state.calledPartnerLabel ?? "")
                    Divider().frame(height: size * 2.6)
                    VStack(spacing: 2) {
                        Text(state.goingAlone ? "Play" : (partner == nil && teamStr == nil) ? "Call" : "With")
                        Text(value)
                            .font(.system(size: size * 1.3, weight: .bold))
                            .foregroundStyle(value.contains("♥") || value.contains("♦") ?
                                Color(red: 0.68, green: 0.08, blue: 0.15) : ScorePadPalette.inkHeader)
                            .lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth: size * 6.5)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(ScorePadPalette.inkHeader)
            .padding(.vertical, 4).padding(.horizontal, 6)
            .background(ScorePadPalette.paperTop, in: RoundedRectangle(cornerRadius: 5))
            .fixedSize()
        }
    }

    private var beforeFirstLead: Bool {
        snapshot.phase == "play" && state.lastTrick == nil && state.currentTrick.isEmpty
    }

    private func drew(_ card: WireCard) -> Bool {
        state.yourExchange?.drawnCardIDs.contains(card.id) == true ||
            state.yourExchange?.drawnTrumps.contains { $0.id == card.id } == true
    }

    private func privateBurn(_ cards: [WireCard], width: CGFloat) -> some View {
        VStack(spacing: 4) {
            Text("Burned").font(.subheadline.weight(.semibold))
            HStack(alignment: .bottom, spacing: -width * 0.3) {
                ForEach(cards, id: \.id) { card in
                    VStack(spacing: 2) {
                        if drew(card) { Text("Drew").font(.caption.bold()) }
                        paper(card, width: width, onTable: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .foregroundStyle(HousePalette.textPrimary)
        .allowsHitTesting(false)
    }

    private func chair(_ seat: String, width: CGFloat, height: CGFloat, caption: CGFloat, back: CGFloat) -> some View {
        let count = state.handCounts[seat] ?? 0
        let exchange = beforeFirstLead || snapshot.phase == "kitty" ? state.seatExchange[seat] : nil
        let kept = exchange?.keptInitial ?? count
        let drawn = exchange?.drewFromKitty ?? 0
        let shown = drawn > 0 ? kept + drawn : count
        let split = drawn > 0 && kept > 0
        let step = min(back * 0.66, 0.65 * width / CGFloat(max(1, shown - 1)))
        let turnText = actor == seat ? tableSeats.possessive(seat, selfSeatID: seatID, noun: turn) : nil
        let local = seat == seatID
        return VStack(spacing: 0) {
            PitchCamera(name: name(seat), seat: seat, isSelf: local,
                        video: local ? presence.selfVideoState() : presence.videoState(for: seat),
                        turn: local ? nil : turnText, width: width, height: height, caption: caption)
            ZStack {
                if !local {
                    ForEach(0..<shown, id: \.self) { index in
                        let offset = CGFloat(index) - CGFloat(shown - 1) / 2
                        let gap = split ? (index < kept ? -1.0 : 1.0) * back * 0.32 : 0
                        CardBackView(width: back)
                            .rotationEffect(.degrees(offset * min(8, 32 / Double(max(1, shown)))))
                            .offset(x: offset * step + gap)
                    }
                }
            }
            .frame(width: width, height: back * 1.55)
            .accessibilityElement(children: .ignore)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.55), value: beforeFirstLead)
            .accessibilityLabel(drawn > 0
                ? "\(name(seat)) kept \(kept), drew \(drawn) and has \(count) cards"
                : "\(name(seat)) has \(count) cards left")
            .accessibilityHidden(local)
        }
    }

    private func trickPaper(
        _ play: PitchTrickPlayWire, index: Int, width: CGFloat, scale: CGFloat,
        angle: Angle, position: CGPoint, entrance: CGSize, won: Bool, gathered: Bool
    ) -> some View {
        let outline: Color = won ? .mint : .clear
        let border = RoundedRectangle(cornerRadius: width * 0.08).stroke(outline, lineWidth: 3)
        let depth: Double = gathered && won ? 9 : Double(index)
        let motion = AnyTransition.offset(x: entrance.width, y: entrance.height).combined(with: .opacity)
        let transition: AnyTransition = reduceMotion ? .identity : .asymmetric(insertion: motion, removal: .identity)
        let verb = index == 0 ? "led" : "played"
        let spoken = "\(name(play.seat)) \(verb) \(play.card.shortLabel)"
        let face = paper(play.card, width: width, onTable: true).overlay(border)
        return face.scaleEffect(scale)
            .rotationEffect(angle)
            .position(position)
            .zIndex(depth)
            .transition(transition)
            .accessibilityLabel(spoken)
    }

    private func playCards(width: CGFloat, top: CGFloat, bottom: CGFloat, row: Bool, short: Bool) -> some View {
        let previous = state.currentTrick.isEmpty ? state.lastTrick : nil
        let closing = showingTrick ?? previous
        let plays = closing?.plays ?? state.currentTrick
        let result = closing != nil && (revealed == closing?.number || showingTrick == nil)
        let gathered = result && (sweeping == closing?.number || showingTrick == nil)
        let lane = width * (row ? 0.95 : short ? 0.59 : 0.51)
        let room = max(64, bottom - top)
        let label: CGFloat = width < 740 || short ? 22 : 27
        let card = floor(min((room - label - 6) / 1.46, lane * 0.35, 160))
        let pending = closing == nil ? state.seats.filter { seat in
            (state.handCounts[seat] ?? 0) > 0 && !plays.contains { $0.seat == seat }
        }.count : 0
        let places = plays.count + pending
        let step = min(card * 1.12, (lane - card) / CGFloat(max(1, places - 1)))
        let small = min(card * 0.62, width < 740 ? 47 : 63)
        let seats = displayedSeats(short: short)
        let winner = closing?.winner ?? ""
        let seatCount = CGFloat(max(1, seats.count))
        let recipient = seats.firstIndex(of: winner).map { (CGFloat($0) + 0.5) / seatCount } ?? 0.5
        let swing = max(0, lane / 2 - small / 2 - 11)
        let offset = min(swing, max(-swing, (recipient - 0.5) * (row ? width : lane)))
        let x = width / 2 + offset
        let y = winner == seatID && (isSolo || short) ? max(top + small * 0.7, bottom - small * 0.7 - label * 2 - 9)
            : top + small * 0.7 + 5
        let center = (top + bottom - label) / 2
        let count = CGFloat(places)
        let scale: CGFloat = gathered ? small / card : 1
        let rotation: Double = gathered ? 4 : 1.4
        let rise: CGFloat = min(80, room * 0.4)
        let size = gathered ? small : card
        return ZStack {
            ForEach(Array(plays.enumerated()), id: \.element.id) { i, play in
                let delta = CGFloat(i) - (count - 1) / 2
                let won = result && play.seat == winner
                let local = play.seat == seatID
                let from = seats.firstIndex(of: play.seat) ?? 0
                let source: CGFloat = local ? 0 : (CGFloat(from) + 0.5) / seatCount - 0.5
                let entrance = CGSize(width: source * lane, height: local ? rise : -rise)
                let paperX: CGFloat = gathered ? x + delta * 3 : width / 2 + delta * step
                let point = CGPoint(x: paperX, y: gathered ? y : center)
                let angle = Angle.degrees(Double(delta) * rotation)
                trickPaper(play, index: i, width: card, scale: scale, angle: angle,
                           position: point, entrance: entrance, won: won, gathered: gathered)
                if !gathered {
                    let slot = i == places - 1 ? size : min(size, step)
                    let mark = name(play.seat) + (i == 0 ? " led" : "")
                    let caption = won ? "✓ " + name(play.seat) : mark
                    let captionX = paperX - (size - slot) / 2
                    let captionY = center + size * 0.72 + label / 2
                    Text(caption)
                        .font(.system(size: label * 0.69, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.65)
                        .foregroundStyle(won ? Color.mint : Color.white)
                        .frame(width: slot - 5)
                        .position(x: captionX, y: captionY)
                        .accessibilityHidden(true)
                }
            }
            if gathered, let closing, let onReviewTrick {
                Button {
                    HouseHaptics.light()
                    onReviewTrick(closing)
                } label: {
                    Color.clear
                        .frame(width: max(52, small + 22), height: max(48, small * 1.5 + 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Review trick \(closing.number), won by \(name(closing.winner))")
                .position(x: x, y: y)
                .zIndex(10)
            }
            if gathered, showingTrick == nil, let final = plays.last {
                let value = state.rules.firstJokerHigh && final.card.joker != nil ? "Joker" : final.card.shortLabel
                let labelWidth = min(160, lane)
                let clamp = (lane - labelWidth) / 2
                VStack(spacing: 2) {
                    Text("\(name(winner)) won").bold()
                    Text("\(name(final.seat)) played \(value)")
                }
                .font(.system(size: label * 0.63, weight: .medium))
                .lineLimit(1).minimumScaleFactor(0.74)
                .foregroundStyle(.white)
                .frame(width: labelWidth)
                .position(x: max(width / 2 - clamp, min(width / 2 + clamp, x)), y: y + small * 0.75 + label + 4)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: plays.map(\.id))
    }

    private func placeCards(width: CGFloat, size: CGFloat, first: Int, stepY: CGFloat, label: CGFloat) -> some View {
        let cards = orderedHand
        return ZStack(alignment: .topLeading) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { index, item in
                let upper = index < first
                let total = upper ? first : cards.count - first
                let step = min(size * 1.16, (width - 20 - size) / CGFloat(max(1, total - 1)))
                let delta = CGFloat(upper ? index : index - first) - CGFloat(total - 1) / 2
                let offset = prefs.handedness == .left ? -delta : delta
                let playable = snapshot.phase == "play" && isMyTurn && state.legal.playableCardIDs.contains(item.id)
                let selected = inspectedCardID == item.id && playable
                PitchHeldCard(paper: paper(item.card, width: size), selected: selected,
                              playable: playable && showingTrick == nil,
                              dimmed: !playable && isMyTurn && snapshot.phase == "play",
                              labelHeight: label, select: {
                    HouseHaptics.selection()
                    inspectedCardID = item.id
                }, play: {
                    guard submitted != snapshot.version, playable, showingTrick == nil else { return }
                    submitted = snapshot.version
                    inspectedCardID = nil
                    HouseHaptics.medium()
                    onAction(["action": "play_card", "card_id": .from(item.id)])
                })
                .overlay(alignment: prefs.handedness == .left ? .topTrailing : .topLeading) {
                    if beforeFirstLead && !selected && drew(item.card) {
                        Text("Drew")
                            .font(.system(size: min(16, step * 0.32), weight: .semibold))
                            .foregroundStyle(HousePalette.textPrimary)
                            .frame(width: min(size, step))
                            .offset(y: -22)
                            .allowsHitTesting(false)
                    }
                }
                .accessibilityValue(beforeFirstLead && drew(item.card) ? "Drew" : "")
                .position(x: width / 2 + offset * step, y: size * 0.7 + (upper ? 0 : stepY))
                .zIndex(upper ? 0 : 1)
            }
        }
        .frame(width: width, height: size * 1.4 + stepY)
    }

    private func activeTablePhase(size: CGSize, profile: TableLayoutProfile) -> some View {
        let w = size.width, h = size.height
        let short = h < 470 && w > h
        let stacked = !short && (w < 740 || w < 965 && h > w * 1.24)
        let scoring = showingTrick == nil && (snapshot.phase == "hand_summary" || snapshot.phase == "game_over")
        let play = snapshot.phase == "play" || showingTrick != nil
        let exchanging = snapshot.phase == "exchange" && state.legal.canDiscard
        let count = orderedHand.count
        let phone = stacked && w < 620
        let cropped = phone || short || (!stacked && h < 950 && play)
        let first = stacked && count > 6 ? count / 2 : 0
        let target = stacked ? min(w < 620 ? 116 : 150, h * (h < 700 ? 0.14 : 0.165)) :
            short ? min(108, h * 0.26) : min(150, max(h * 0.17, w * 0.13), h * 0.19)
        let card = floor(min(target, stacked ? (w - 36) / 3 : (w - 68) / 6))
        let label = max(44, round(card * 0.35))
        let margin: CGFloat = cropped && !exchanging ? 0 : short || stacked ? 9 : 20
        let visible = card * (cropped ? 0.96 : 1.4)
        let above: CGFloat = play ? label + 6 : snapshot.phase == "auction" ? 48 : 8
        let naturalStep: CGFloat = first == 0 ? 0 : cropped ? ceil(card * 0.74) : card * 1.4 + 9
        let opponents = clockwiseOpponents
        let row = !short && (stacked || !isSolo || opponents.count > 4)
        let threeDeep = short && opponents.count > 4
        let middle = (opponents.count + 1) / 2
        let chairs = displayedSeats(short: short)
        let n = CGFloat(chairs.count)
        let rail = min(w * 0.17, h * 0.37)
        let gap: CGFloat = phone ? 4 : 6
        let camera = short ? rail : row ? min((w - (n + 1) * gap) / n, h * 0.31, 340) : min(w * 0.222, h * 0.32, 352)
        let cap: CGFloat = threeDeep ? 18 : stacked || short ? 25 : min(36, max(28, camera * 0.14))
        let back = min(camera * 0.235, h * (stacked ? 0.029 : threeDeep ? 0.034 : short ? 0.043 : 0.048), 46)
        let railFilm = max(27, (threeDeep ? h / 3 - 29 : h / 2 - 47) - cap - back * 1.55)
        let film = stacked ? min(camera * 1.6, h * 0.195) :
            short ? min(camera * 0.78, h * 0.25, railFilm) : min(camera * 0.78, h * 0.235)
        let chairH = film + cap + back * 1.55
        let hasBid = state.auction.highBidder != nil && state.auction.highBidder != seatID
        let naturalHeight = visible + naturalStep + above
        let tight = hasBid && ((threeDeep && snapshot.phase != "auction") || (play && stacked && h - margin - naturalHeight - chairH < 292))
        let infoH: CGFloat = snapshot.phase == "auction" ? 26 : (row || short) && hasBid && !tight ? (stacked || short ? 42 : 54) : 0
        let controlTop = short ? 0 : chairH + (scoring ? 0 : infoH) + 10
        let handWidth = short ? w - rail * 2 - 16 : w
        let declaring = state.legal.canChooseTrump && isMyTurn && !play
        let choices = declaring && partnerStepActive && state.legal.callPartnerRequired
            ? selectedTrump.map(partnerCardOptions) : nil
        let minimumStep = min(naturalStep, ceil(card * 0.69))
        let aboveHand = h - controlTop - margin - above - visible
        let call = PitchCallLayout(width: row ? w - 20 : short ? handWidth : w * 0.51,
                                   available: max(1, aboveHand - minimumStep), options: choices?.count)
        let stepY = declaring ? min(naturalStep, max(minimumStep, aboveHand - call.height)) : naturalStep
        let handHeight = exchanging ? min(h * 0.42, 290) : visible + stepY + above
        let field = scoring ? h : max(1, h - margin - handHeight)
        let turnSpace: CGFloat = declaring ? 0 : snapshot.phase == "auction" ? 35 : stacked || short ? 44 : 54
        let controlHeight = max(1, field - controlTop - turnSpace)
        return ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle()).onTapGesture { inspectedCardID = nil }
            ForEach(Array(chairs.enumerated()), id: \.element) { i, seat in
                let side = i == 0 || i == chairs.count - 1
                let left = i < (threeDeep ? 2 : middle)
                let desktopX = side ? (left ? 0.125 : 0.875) : 0.5 + (CGFloat(i) - (n-1)/2) * 0.25
                let x = short ? (left ? rail/2+4 : w-rail/2-4) : row ? w * (CGFloat(i) + 0.5) / n : w * desktopX
                let railY = threeDeep && !left ? 2 + CGFloat(i - 2) * h / 3 : side ? h * 0.5 : 2
                let top = short ? railY : row || !side ? 4 : h * 0.19
                chair(seat, width: camera, height: film, caption: cap, back: back)
                    .position(x: x, y: top + chairH / 2)
                if seat != seatID && !scoring && !tight {
                    let below = row || short || snapshot.phase == "auction"
                    let slipX = below || side ? x : x + (left ? -1 : 1) * (camera/2 + 98)
                    let slipY = below ? top + chairH + infoH/2 + 1 : side ? top - 31 : 39
                    let inset: CGFloat = snapshot.phase == "auction" ? 31 : stacked || short ? 76 : 99
                    bidInfo(seat, small: stacked || short)
                        .position(x: min(max(inset, slipX), w-inset), y: slipY)
                }
            }
            if scoring {
                let sheetWidth = row ? w : (short ? handWidth : w * 0.53)
                summaryPhase(size: size, profile: profile)
                    .frame(width: sheetWidth, height: h - controlTop)
                    .position(x: w / 2, y: (h + controlTop) / 2)
            } else if declaring {
                PitchCall(layout: call,
                          bid: state.auction.highBidMoon ? "Moon" : "Bid \(state.auction.highBid ?? 0)",
                          options: choices, needsCall: state.legal.callPartnerRequired,
                          fourColor: prefs.highContrast, busy: submitted == snapshot.version,
                          trump: $selectedTrump, calling: $partnerStepActive, selected: $selectedPartnerRank) { suit, rank in
                    guard submitted != snapshot.version, state.legal.canChooseTrump else { return }
                    submitted = snapshot.version
                    var action: [String: JSONValue] = ["action": "choose_trump", "suit": .string(suit.rawValue)]
                    if let rank { action["call_partner_rank"] = .string(rank) }
                    onAction(.object(action))
                }
                .position(x: w / 2, y: controlTop + controlHeight / 2)
            } else if play {
                if beforeFirstLead, let burned = state.yourExchange?.burnedCards, !burned.isEmpty {
                    let burnWidth = min(66, max(28, (controlHeight - 54) / 1.4), handWidth / CGFloat(burned.count))
                    privateBurn(burned, width: floor(burnWidth))
                        .position(x: w / 2, y: controlTop + controlHeight / 2)
                } else {
                    playCards(width: w, top: controlTop, bottom: controlTop + controlHeight, row: row, short: short)
                }
            } else {
                let trayWidth = row ? w - 16 : w * (short ? 0.62 : 0.52)
                ViewThatFits(in: .vertical) {
                    centerFeltStage(size: size, profile: profile).fixedSize(horizontal: false, vertical: true)
                    ScrollView { centerFeltStage(size: size, profile: profile) }
                }
                .frame(width: trayWidth, height: controlHeight)
                .position(x: w / 2, y: controlTop + controlHeight / 2)
            }
            if !scoring {
                HStack(spacing: 8) {
                    if let closing = showingTrick, let final = closing.plays.last {
                        let card = state.rules.firstJokerHigh && final.card.joker != nil ? "Joker" : final.card.shortLabel
                        let lastPlay = "\(name(final.seat)) played \(card)"
                        let result = final.seat == closing.winner
                            ? "\(name(closing.winner)) won with \(card)"
                            : "\(lastPlay)  ·  \(name(closing.winner)) won"
                        Text(revealed == closing.number ? result : lastPlay)
                            .font(.system(size: stacked || short ? 16 : 22, weight: .bold, design: .serif))
                            .lineLimit(1).minimumScaleFactor(0.74)
                            .frame(maxWidth: handWidth - 12)
                            .foregroundStyle(HousePalette.textPrimary)
                    } else if !declaring {
                        if actor == seatID { PitchTurn(label: "Your \(turn)", size: stacked || short ? 15 : 19) }
                        if tight, let bidder = state.auction.highBidder {
                            bidInfo(bidder, small: true, named: true)
                        } else {
                            bidInfo(seatID, small: stacked || short)
                        }
                    }
                }
                .position(x: w / 2, y: field - turnSpace / 2)
                if exchanging {
                    twoTierExchangeFan(availableWidth: w - 20, profile: profile)
                        .frame(width: w - 20, height: handHeight)
                        .position(x: w / 2, y: field + handHeight / 2)
                } else {
                    if snapshot.phase == "auction" {
                        candidateTrumpPreviewBar(profile: profile).position(x: w / 2, y: field + above / 2)
                    }
                    placeCards(width: handWidth, size: card, first: first, stepY: stepY, label: label)
                        .position(x: w / 2, y: h - margin - visible + card * 0.7 - stepY / 2)
                }
            }
        }
        .frame(width: w, height: h)
    }

    @ViewBuilder
    private func centerFeltStage(size: CGSize, profile: TableLayoutProfile) -> some View {
        switch snapshot.phase {
        case "cut":
            cutRitualTray(profile: profile)
        case "auction":
            auctionCenterTray(profile: profile)
        case "choose_trump", "choose_trump_and_partner":
            EmptyView()
        case "kitty":
            kittyTray(profile: profile)
        case "exchange":
            exchangeCenterCue(profile: profile)
        default:
            EmptyView()
        }
    }

    private func kittyTray(profile: TableLayoutProfile) -> some View {
        let targets: [PitchKittyPassTarget] = !state.legal.kittyPassTargets.isEmpty
            ? state.legal.kittyPassTargets
            : (state.legal.kittyPassTo.map { [PitchKittyPassTarget(seat: $0, handCount: state.legal.kittyPartnerHandCount)] } ?? [])
        return VStack(spacing: 12) {
            HStack(spacing: 16) {
                CardBackView(width: profile.isCompact ? 48 : 64)
                if let last = state.yourExchange?.lastKittyFlip {
                    PlayingCardView(card: last.card.toPitchCard(), prefs: prefs, size: .table,
                                    explicitWidth: profile.isCompact ? 48 : 64)
                        .id(last.card.id)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(state.kitty.remaining) in the kitty").font(.headline)
                    if let last = state.yourExchange?.lastKittyFlip {
                        Text(last.keptTrump ? "You kept this card" : "You tossed this card")
                            .font(.subheadline)
                    }
                    if state.legal.canKittyPass && !targets.isEmpty {
                        if targets.count == 1 {
                            Text("\(name(targets[0].seat)) holds \(targets[0].handCount)")
                                .font(.subheadline)
                        } else {
                            Text(targets.map { "\(name($0.seat)): \($0.handCount)" }.joined(separator: " · "))
                                .font(.subheadline)
                        }
                    }
                }
                .foregroundStyle(HousePalette.textPrimary)
            }
            .animation(.easeInOut(duration: 0.36), value: state.yourExchange?.lastKittyFlip?.card.id)
            HStack(spacing: 10) {
                if state.legal.canKittyDraw {
                    Button("Look at next card") { onAction(["action": "kitty_draw"]) }
                        .buttonStyle(IvoryCommitButtonStyle())
                }
                if state.legal.canKittyPass {
                    ForEach(targets) { target in
                        Button("Pass to \(name(target.seat))") {
                            onAction(["action": "kitty_pass", "to": .string(target.seat)])
                        }
                        .buttonStyle(FeltRaisedButtonStyle())
                    }
                }
            }
        }
    }

    private func cutRitualTray(profile: TableLayoutProfile) -> some View {
        VStack(spacing: 12) {
            ZStack {
                CardBackView(width: profile.isCompact ? 54 : 68)
                    .offset(x: -5, y: 2)
                    .rotationEffect(.degrees(-4))
                CardBackView(width: profile.isCompact ? 54 : 68)
                    .offset(x: 5, y: -2)
                    .rotationEffect(.degrees(3))
            }

            if state.legal.canCut || state.legal.canDecline {
                HStack(spacing: 10) {
                    if state.legal.canCut {
                        Button {
                            HouseHaptics.medium()
                            onAction(["action": "cut", "top_half_toward_dealer": true])
                        } label: {
                            Label("Cut Deck", systemImage: "scissors")
                        }
                        .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                    }
                    if state.legal.canDecline {
                        Button {
                            HouseHaptics.light()
                            onAction(["action": "decline"])
                        } label: {
                            Text("Tap (No Cut)")
                        }
                        .buttonStyle(FeltRaisedButtonStyle())
                    }
                }
            } else {
                Text("\(state.cutter) to cut")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(HousePalette.textSecondary)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(HousePalette.chromeHairline, lineWidth: 1)
        )
    }

    /// Sculpted compact smoked-baize Auction Tray (`Your Bid / out of 13`) —
    /// ZERO redundant `"High: 5 (Grandpa)"` prose (the bid chip lives on Grandpa's chair!).
    private func auctionCenterTray(profile: TableLayoutProfile) -> some View {
        let minAllowed = state.legal.minBid ?? state.rules.minBid
        let maxAllowed = state.legal.maxBid ?? maxBidPoints
        let bids = state.legal.canBid && minAllowed <= maxAllowed ? Array(minAllowed...maxAllowed) : []
        return VStack(spacing: 8) {
            if state.legal.canBid || state.legal.canPass {
                if !bids.isEmpty {
                    let cols = Array(repeating: GridItem(.flexible(), spacing: 6),
                                     count: min(profile.isCompact ? 6 : 9, bids.count))
                    LazyVGrid(columns: cols, spacing: 6) {
                        ForEach(bids, id: \.self) { amount in
                            Button {
                                HouseHaptics.medium()
                                onAction(["action": "bid", "amount": .from(amount)])
                            } label: {
                                Text("\(amount)")
                                    .font(.system(size: 19, weight: .bold).monospacedDigit())
                                    .foregroundStyle(ScorePadPalette.inkHeader)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(ScorePadPalette.paperTop, in: RoundedRectangle(cornerRadius: 9))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Bottom action row: Pass gets primary visual weight; Shoot the Moon sits compact & secondary!
                if state.legal.canPass || state.legal.canMoon {
                    HStack(spacing: 8) {
                        if state.legal.canPass {
                            Button {
                                HouseHaptics.light()
                                onAction(["action": "pass"])
                            } label: {
                                Text("Pass")
                                    .font(.system(size: profile.isCompact ? 14 : 15, weight: .bold))
                                    .foregroundStyle(HousePalette.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: profile.isCompact ? 38 : 40)
                                    .background(HousePalette.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(HousePalette.hairlineStrong, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                        }

                        if state.legal.canMoon {
                            Button {
                                HouseHaptics.medium()
                                onAction(["action": "moon"])
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "moon.stars.fill")
                                        .font(.system(size: 11.5, weight: .bold))
                                    Text("Shoot the Moon")
                                        .font(.system(size: profile.isCompact ? 12 : 13, weight: .semibold))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(HousePalette.textSecondary)
                                .padding(.horizontal, profile.isCompact ? 13 : 16)
                                .frame(height: profile.isCompact ? 38 : 40)
                                .background(HousePalette.well.opacity(0.55), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(HousePalette.chromeHairline, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } else {
                VStack(spacing: 8) {
                    if state.stockCount > 0 {
                        CardBackView(width: profile.isCompact ? 46 : 58)
                    }
                    Text(state.stockCount == 0
                        ? "All 54 dealt · no kitty"
                        : (pointsMode == "three" ? "\(state.stockCount) undealt" : "\(state.stockCount) in kitty"))
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(HousePalette.textSecondary)
                }
            }
        }
        .padding(.horizontal, profile.isCompact ? 13 : 16)
        .padding(.vertical, 6)
        .frame(maxWidth: profile.isCompact ? 344 : (profile.isLandscape ? 520 : 440))
        .background(
            (state.legal.canBid || state.legal.canPass) ? HousePalette.chromeBg : Color.clear,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    (state.legal.canBid || state.legal.canPass) ? HousePalette.chromeHairline : Color.clear,
                    lineWidth: 1
                )
        )
    }

    /// Quiet compact center control during 18-card / 9-card Exchange — the actual cards live privately
    /// in your 2-tier fan below (ZERO 3-row center spreadsheet grid and ZERO `"Pick Weakest"` button!).
    private func exchangeCenterCue(profile: TableLayoutProfile) -> some View {
        let activeDiscards = effectiveDiscardIDs
        let count = activeDiscards.count
        let remainingAfterDiscard = state.yourHand.count - count
        let canConfirm = state.legal.canDiscard && count >= requiredMinDiscard && count <= requiredMaxDiscard
        let keepTargetVal = state.legal.discardKeepCards ?? state.rules.keepCards
        let drawCount = min(state.stockCount, max(0, state.rules.keepCards - remainingAfterDiscard))
        let calledInKittyNote: String? = {
            guard state.goingAlone,
                  state.auction.highBidder == seatID,
                  let called = state.calledPartnerLabel,
                  !called.isEmpty,
                  called.lowercased() != "going alone"
            else { return nil }
            return "\(called) was in the kitty — playing alone"
        }()

        let defaultOffSuit = computeDefaultOffSuitDiscards()
        let differsFromDefault = activeDiscards != defaultOffSuit

        return VStack(spacing: profile.isCompact ? 8 : 10) {
            if state.legal.canDiscard {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Keep \(remainingAfterDiscard) · Discard \(count)")
                        .font(.system(size: profile.isCompact ? 14.5 : 16, weight: .bold).monospacedDigit())
                        .foregroundStyle(HousePalette.textPrimary)
                    if let note = calledInKittyNote {
                        Text(note)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(HousePalette.brass)
                    } else if drawCount > 0 {
                        Text("Draw \(drawCount) from kitty (\(state.stockCount) left)")
                            .font(.caption)
                            .foregroundStyle(HousePalette.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Button {
                        HouseHaptics.medium()
                        let ordered = state.yourHand.map(\.id).filter { activeDiscards.contains($0) }
                        onAction([
                            "action": "discard",
                            "card_ids": .array(ordered.map { .from($0) }),
                        ])
                        selectedDiscardIDs.removeAll()
                    } label: {
                        let btnTitle: String = {
                            if count == 0 { return "Keep All \(state.yourHand.count)" }
                            if drawCount > 0 { return "Discard \(count) & Draw \(drawCount)" }
                            if remainingAfterDiscard == 0 { return "Discard All (No Trump)" }
                            if state.rules.effectiveTrumpOnly && remainingAfterDiscard < state.rules.keepCards {
                                return "Confirm \(remainingAfterDiscard) \(remainingAfterDiscard == 1 ? "Trump" : "Trumps")"
                            }
                            return "Confirm \(keepTargetVal)-Card Hand"
                        }()
                        Text(btnTitle)
                            .frame(maxWidth: differsFromDefault ? nil : .infinity)
                    }
                    .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                    .disabled(!canConfirm)

                    if differsFromDefault {
                        Button {
                            HouseHaptics.selection()
                            autoPrestageOffSuitDiscards()
                        } label: {
                            Text("Reset Off-Suit")
                                .font(.system(size: profile.isCompact ? 11.5 : 13, weight: .semibold))
                                .foregroundStyle(HousePalette.textSecondary)
                                .padding(.horizontal, 11)
                                .frame(height: profile.isCompact ? 34 : 40)
                                .background(HousePalette.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(HousePalette.hairlineStrong, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                Text("Waiting for other players to discard")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(HousePalette.textSecondary)
            }
        }
        .padding(.horizontal, profile.isCompact ? 13 : 16)
        .padding(.vertical, profile.isCompact ? 10 : 12)
        .frame(maxWidth: profile.isCompact ? 320 : 380)
        .background(
            state.legal.canDiscard ? HousePalette.chromeBg : Color.clear,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(state.legal.canDiscard ? HousePalette.chromeHairline : Color.clear, lineWidth: 1)
        )
    }

    private func candidateTrumpPreviewBar(profile: TableLayoutProfile) -> some View {
        HStack(spacing: profile.isCompact ? 7 : 9) {
            Text("Sort as")
                .font(.system(size: profile.isCompact ? 11.5 : 12.5, weight: .semibold))
                .foregroundStyle(HousePalette.textSecondary)
            HStack(spacing: profile.isCompact ? 6 : 8) {
                ForEach([WireSuit.spades, .hearts, .clubs, .diamonds], id: \.self) { suit in
                    let active = previewTrump == suit
                    Button {
                        HouseHaptics.selection()
                        previewTrump = active ? nil : suit
                    } label: {
                        Image(systemName: suit.playingSuit.sfSymbolName)
                            .font(.system(size: profile.isCompact ? 14 : 15.5, weight: .bold))
                            .foregroundStyle(
                                active
                                    ? HousePalette.suitColor(for: suit.playingSuit, highContrast: prefs.highContrast)
                                    : (suit.isRed ? Color(red: 245.0 / 255.0, green: 124.0 / 255.0, blue: 132.0 / 255.0) : HousePalette.textPrimary)
                            )
                            .frame(width: profile.isCompact ? 34 : 36, height: profile.isCompact ? 34 : 36)
                            .background(
                                Circle()
                                    .fill(active ? HousePalette.selectedChipBg : HousePalette.chromeBg)
                            )
                            .overlay(
                                Circle()
                                    .strokeBorder(active ? HousePalette.dealerDiscBorder : HousePalette.chromeHairline, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Preview \(suit.playingSuit.spokenName) as trump")
                }
            }
        }
    }

    /// Private 2-Tier Exchange Fan:
    /// - Upper/Back tier: Trump Keepers in exact 17-card Pitch order (zero loud `🔒 KEPT` tags).
    /// - Lower/Front tier: Off-Suit Discard Pool pre-staged cleanly under your thumb.
    private func twoTierExchangeFan(availableWidth: CGFloat, profile: TableLayoutProfile) -> some View {
        let part = exchangePartition
        let marked = effectiveDiscardIDs
        return VStack(spacing: profile.isCompact ? -18 : -24) {
            if !part.trumpKeepers.isEmpty {
                VStack(spacing: 2) {
                    Text("TRUMP (\(part.trumpKeepers.count))")
                        .font(.system(size: 9.5, weight: .heavy))
                        .tracking(0.6)
                        .foregroundStyle(HousePalette.textSecondary)
                    HeldCardFan(
                        cards: part.trumpKeepers,
                        prefs: prefs,
                        profile: profile,
                        availableWidth: availableWidth,
                        trumpSuitForAccent: state.trump?.playingSuit,
                        playableIDs: discardableIDSet,
                        markedDiscardIDs: marked,
                        mandatoryKeeperIDs: mandatoryKeeperIDs,
                        isCompactTier: true,
                        onCardTap: { card in toggleDiscard(card) }
                    )
                }
                .zIndex(1)
            }

            if !part.offSuitPool.isEmpty {
                VStack(spacing: 2) {
                    HeldCardFan(
                        cards: part.offSuitPool,
                        prefs: prefs,
                        profile: profile,
                        availableWidth: availableWidth,
                        trumpSuitForAccent: state.trump?.playingSuit,
                        playableIDs: discardableIDSet,
                        markedDiscardIDs: marked,
                        isCompactTier: true,
                        onCardTap: { card in toggleDiscard(card) }
                    )
                }
                .zIndex(2)
            }
        }
    }

    private func toggleDiscard(_ card: WireCard) {
        if autoPreselectedHand != state.handNumber && selectedDiscardIDs.isEmpty {
            selectedDiscardIDs = computeDefaultOffSuitDiscards()
            autoPreselectedHand = state.handNumber
        }
        guard discardableIDSet.contains(card.id) else {
            HouseHaptics.warning()
            return
        }
        if selectedDiscardIDs.contains(card.id) {
            if mandatoryDiscardIDSet.contains(card.id) {
                HouseHaptics.warning()
                return
            }
            selectedDiscardIDs.remove(card.id)
        } else if selectedDiscardIDs.count < requiredMaxDiscard {
            selectedDiscardIDs.insert(card.id)
        } else {
            HouseHaptics.warning()
        }
    }

    private func computeDefaultOffSuitDiscards() -> Set<UInt32> {
        let discardable = state.yourHand.filter { discardableIDSet.contains($0.id) }
        var picks: [UInt32] = []
        var pickedSet: Set<UInt32> = []

        // 1. Always stage mandatory discards (all off-suits in trump-only mode).
        for card in discardable where mandatoryDiscardIDSet.contains(card.id) {
            picks.append(card.id)
            pickedSet.insert(card.id)
        }

        // 2. Stage remaining off-suit cards (weakest first).
        let offSuits = discardable
            .filter {
                !pickedSet.contains($0.id)
                    && CardHandOrdering.pitchRole($0, trump: state.trump, pointsMode: pointsMode) == .offSuit
            }
            .sorted { ($0.rank?.numericRank ?? 0) < ($1.rank?.numericRank ?? 0) }
        let targetOff = max(requiredMinDiscard, min(requiredMaxDiscard, picks.count + offSuits.count))
        for card in offSuits where picks.count < targetOff {
            picks.append(card.id)
            pickedSet.insert(card.id)
        }

        // 3. Stage excess trumps strictly: non-point trumps (K, Q, 9..4) weakest first,
        //    then point trumps (A, J, Off-J, Jokers, 10, 3, Off-3, 2) ONLY as enforced last resort (1-pt before 3-pt).
        if picks.count < requiredMinDiscard, let trump = state.trump {
            let remainingTrumps = discardable
                .filter { !pickedSet.contains($0.id) }
                .sorted { lhs, rhs in
                    let p0 = CardHandOrdering.pitchPointValue(lhs, trump: trump, pointsMode: pointsMode)
                    let p1 = CardHandOrdering.pitchPointValue(rhs, trump: trump, pointsMode: pointsMode)
                    if p0 != p1 { return p0 < p1 }
                    let s0 = CardHandOrdering.pitchTrumpStrength(lhs, trump: trump, pointsMode: pointsMode) ?? 0
                    let s1 = CardHandOrdering.pitchTrumpStrength(rhs, trump: trump, pointsMode: pointsMode) ?? 0
                    if s0 != s1 { return s0 < s1 }
                    return lhs.id < rhs.id
                }
            for card in remainingTrumps where picks.count < requiredMinDiscard {
                picks.append(card.id)
                pickedSet.insert(card.id)
            }
        }
        return Set(picks)
    }

    private func autoPrestageOffSuitDiscards() {
        guard state.legal.canDiscard else { return }
        selectedDiscardIDs = computeDefaultOffSuitDiscards()
        autoPreselectedHand = state.handNumber
    }

    private func strongestSuitInHand() -> WireSuit {
        var best: WireSuit = .hearts
        var bestScore = -1
        for suit in WireSuit.allCases {
            let count = state.yourHand.filter {
                CardHandOrdering.pitchTrumpStrength($0, trump: suit, pointsMode: pointsMode) != nil
            }.count
            if count > bestScore {
                bestScore = count
                best = suit
            }
        }
        return best
    }

    private func summaryPhase(size: CGSize, profile: TableLayoutProfile) -> some View {
        let built = PitchScorePadBuilder.rows(for: state, seatID: seatID, tableSeats: tableSeats)
        let moonColID = PitchScorePadBuilder.moonShotColumnID(for: state, seatID: seatID, tableSeats: tableSeats)

        let short = size.height < 470 && size.width > size.height
        let summaryCenter = VStack(spacing: short ? 7 : profile.isCompact ? 14 : 16) {
            if let winner = built.columns.first(where: \.isWinner) {
                let rawNames = (winner.subtitle ?? winner.title).components(separatedBy: " · ")
                let names = rawNames.count <= 2
                    ? rawNames.joined(separator: " & ")
                    : rawNames.dropLast().joined(separator: ", ") + " & " + (rawNames.last ?? "")
                Text("\(names) won the game")
                    .multilineTextAlignment(.center)
                    .font(.system(size: profile.isCompact ? 22 : 26, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)
            }

            if let restart = menuExtras?.onStartNewGame, state.winner != nil || snapshot.finished {
                DealAgainButton(restart: restart)
            }

            PaperScorePadView(
                title: "Pitch Score Pad",
                subtitle: nil,
                columns: built.columns,
                rows: built.rows,
                compact: profile.isCompact,
                showSpareLines: false,
                moonShotColumnID: moonColID
            )
            .frame(maxWidth: profile.isCompact ? 500 : 540)

            if let ledger = state.lastLedger {
                PitchHandTallySlipView(
                    ledger: ledger,
                    seatID: seatID,
                    seats: state.seats,
                    sixPlayerTeams: state.rules.sixPlayerTeams,
                    compact: profile.isCompact
                )
                .frame(maxWidth: profile.isCompact ? 500 : 540)
            }

            if state.legal.canNextHand {
                Button {
                    HouseHaptics.medium()
                    onAction(["action": "next_hand"])
                } label: {
                    Text("Deal Next Hand")
                        .frame(maxWidth: profile.isCompact ? .infinity : 260)
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: short))
            }
        }

        return ScrollView {
            summaryCenter.frame(maxWidth: 640).padding(short ? 5 : 14).frame(maxWidth: .infinity)
        }
    }

    private func partnerCardOptions(for trump: WireSuit) -> [PitchCallChoice] {
        var cards = [PitchCallChoice]()
        func add(_ rank: WireRank, _ text: String, off: Bool = false) {
            let suit = off ? trump.sameColorPartner : trump
            guard !state.yourHand.contains(where: { $0.suit == suit && $0.rank == rank }) else { return }
            let id = (off ? "off_" : "") + rank.rawValue
            cards.append(PitchCallChoice(id: id, rank: text, suit: suit, label: text + suit.symbol,
                                         spoken: "\(rank.rawValue) of \(suit.rawValue)"))
        }
        add(.ace, "A")
        add(.king, "K")
        add(.queen, "Q")
        add(.jack, "J")
        if pointsMode != "three" {
            add(.jack, "J", off: true)
            if state.rules.firstJokerHigh {
                if state.legal.allowCallJoker && state.yourHand.filter({ $0.joker != nil }).count < 2 {
                    cards.append(.init(id: "joker", rank: "J", suit: nil, label: "Joker", spoken: "joker"))
                }
            } else {
                for kind in [WireJokerKind.high, .low] where !state.yourHand.contains(where: { $0.joker == kind }) {
                    let high = kind == .high
                    let name = high ? "High Joker" : "Low Joker"
                    cards.append(.init(id: high ? "high_joker" : "low_joker", rank: high ? "Hi" : "Lo",
                                       suit: nil, label: name, spoken: name))
                }
            }
        }
        add(.ten, "10")
        add(.nine, "9")
        add(.eight, "8")
        add(.seven, "7")
        add(.six, "6")
        add(.five, "5")
        add(.four, "4")
        add(.three, "3")
        if pointsMode == "thirteen" { add(.three, "3", off: true) }
        add(.two, "2")
        return cards
    }
}
