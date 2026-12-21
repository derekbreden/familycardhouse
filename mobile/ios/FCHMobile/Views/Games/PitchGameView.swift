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
    @State private var swipingCardID: UInt32?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed: Int?
    @State private var sweeping: Int?
    @State private var collected: Int?
    private var showingTrick: PitchCompletedTrickWire? {
        guard state.currentTrick.isEmpty, let last = state.lastTrick, last.number != collected else { return nil }
        return last
    }
    @State private var opening: PitchOpening?
    @State private var openingFinished: Date?
    @Namespace private var turnSpot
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
            if snapshot.seat == seatID || snapshot.seat == nil {
                activeTablePhase(size: geo.size, profile: profile)
            }
        }
        .environment(\.pitchTurnSpot, reduceMotion ? nil : turnSpot)
        .onChange(of: reduceMotion) { _, enabled in if enabled { openingFinished = opening?.start } }
        .onChange(of: isMyTurn) { _, _ in inspectedCardID = nil }
        .onChange(of: snapshot.version) { _, _ in swipingCardID = nil }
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
        case "choose_trump", "choose_trump_and_partner": "trump"
        case "kitty": "kitty"
        case "exchange": "discard"
        case "play": "play"
        default: "turn"
        }
    }

    private var bidMotion: Animation? {
        reduceMotion || !(snapshot.phase == "auction" || snapshot.phase.hasPrefix("choose_trump")) ? nil :
            .easeInOut(duration: 0.34)
    }

    private var actor: String? {
        if showingTrick != nil || submitted == snapshot.version { return nil }
        return isMyTurn ? seatID : snapshot.activeSeats.first
    }

    private func name(_ seat: String) -> String {
        seat == seatID ? "You" : tableSeats.displayName(seat, selfSeatID: seatID)
    }

    private func turnLabel(for seat: String, during motion: PitchOpening?) -> String? {
        if let motion {
            guard motion.kind != .burn else { return nil }
            let receiving = motion.kind == .handoff ? state.kittyPasses.last?.to : motion.before.holder
            guard (state.kitty.holder ?? receiving) == seat else { return nil }
            return tableSeats.possessive(seat, selfSeatID: seatID, noun: "kitty")
        }
        return actor == seat ? tableSeats.possessive(seat, selfSeatID: seatID, noun: turn) : nil
    }

    private func paper(_ card: WireCard, width: CGFloat, onTable: Bool = false) -> PitchPaper {
        PitchPaper(card: card, prefs: prefs, equalJokers: state.rules.firstJokerHigh, width: width, onTable: onTable)
    }

    @ViewBuilder
    private func bidInfo(_ seat: String, small: Bool, named: Bool = false) -> some View {
        if snapshot.phase == "auction" {
            if let entry = state.auction.history.last(where: { $0.seat == seat }) {
                let leading = state.auction.highBidder == seat
                let value = switch entry.bid {
                case .pass: "Pass"
                case .moon: "Moon"
                case .bid(let amount): leading ? "High \(amount)" : "Bid \(amount)"
                }
                Text(value)
                    .font(.system(size: small ? 13 : 17, weight: leading ? .bold : .medium))
                    .foregroundStyle(leading ? ScorePadPalette.inkHeader : HousePalette.textSecondary)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(leading ? ScorePadPalette.paperTop : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                    .accessibilityLabel(name(seat) + ", " + value)
                    .transition(reduceMotion ? .identity : .offset(y: -10).combined(with: .opacity))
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

    private var playedOpeningCard: Bool { state.currentTrick.contains { $0.seat == seatID } }

    private var exchangeVisible: Bool {
        snapshot.seat == seatID && state.rules.effectiveTrumpOnly && !state.exchangeLog.isEmpty &&
            state.lastTrick == nil && (snapshot.phase == "play" || snapshot.phase == "kitty" || snapshot.phase == "exchange")
    }

    private var privateDraw: Bool {
        guard exchangeVisible, let detail = state.yourExchange else { return false }
        return !detail.drawnTrumps.isEmpty || !detail.burnedCards.isEmpty
    }

    private var peerExchanges: [PitchPeerExchange] {
        guard exchangeVisible, !privateDraw || (snapshot.phase == "kitty" && !isMyTurn) else { return [] }
        return clockwiseOpponents.compactMap { seat in
            guard let summary = state.seatExchange[seat], summary.drewFromKitty > 0 || summary.burnedTrumps > 0 else { return nil }
            return PitchPeerExchange(id: seat, name: name(seat), draws: summary.drewFromKitty, burns: summary.burnedTrumps)
        }
    }

    private func chair(_ seat: String, width: CGFloat, height: CGFloat, caption: CGFloat, back: CGFloat,
                       opening: PitchOpening?, fromStock: CGSize) -> some View {
        let count = state.handCounts[seat] ?? 0
        let exchange = exchangeVisible || opening?.kind == .burn ? state.seatExchange[seat] : nil
        let turnText = turnLabel(for: seat, during: opening)
        let local = seat == seatID
        return VStack(spacing: 0) {
            PitchCamera(name: name(seat), seat: seat, isSelf: local,
                        video: local ? presence.selfVideoState() : presence.videoState(for: seat),
                        turn: local ? nil : turnText, width: width, height: height, caption: caption)
            if local {
                Color.clear.frame(width: width, height: back * 1.55)
            } else {
                PitchBacks(seat: seat, name: name(seat), count: count, summary: exchange,
                           opening: opening, width: width, back: back, fromStock: fromStock)
            }
        }
    }

    private func yourSeat(width: CGFloat, back: CGFloat, vertical: Bool, small: Bool, count: Int) -> some View {
        let owner = state.auction.highBidder == seatID
        let size = min(back, vertical ? (small ? 20 : 25) : (small ? 16 : 21))
        let span = vertical ? width - 37 : owner ? width * 0.38 : min(124, width)
        let group = vertical ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 6))
        let chair = vertical ? AnyLayout(HStackLayout(spacing: 4)) : AnyLayout(VStackLayout(spacing: 1))
        return group {
            if owner { bidInfo(seatID, small: small) }
            chair {
                Text("You")
                    .font(.system(size: small ? 14 : 17, weight: .semibold))
                    .foregroundStyle(.white)
                if count > 0 {
                    PitchBacks(seat: seatID, name: "You", count: count, summary: nil, opening: nil,
                               width: min(span, size * (1.32 + CGFloat(count - 1) * 0.66)), back: size, fromStock: .zero)
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(width: width)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(yourSeatDescription(count: count))
        .allowsHitTesting(false)
    }

    private func yourSeatDescription(count: Int) -> String {
        var result = "You have \(count) " + (count == 1 ? "card" : "cards")
        if state.auction.highBidder == seatID {
            result += state.auction.highBidMoon ? ", shot the moon" : ", bid \(state.auction.highBid ?? 0)"
            if let trump = state.trump { result += ", \(trump.rawValue) trump" }
            if state.goingAlone { result += ", playing alone" }
            else if state.partnerRevealed {
                let partners = state.biddingTeam.filter { $0 != seatID }.map(name).joined(separator: " and ")
                if !partners.isEmpty { result += ", with " + partners }
            } else if let call = state.calledPartnerLabel { result += ", called " + call }
        }
        return result
    }

    private func trickPaper(
        _ play: PitchTrickPlayWire, index: Int, layout: PitchTrickPlaces, scale: CGFloat, angle: Angle,
        position: CGPoint, entrance: CGSize, won: Bool, gathered: Bool, motion: PitchOpening?, source: CGPoint
    ) -> some View {
        let depth: Double = gathered && won ? 9 : Double(index)
        let arrival = AnyTransition.offset(x: entrance.width, y: entrance.height).combined(with: .opacity)
        let transition: AnyTransition = reduceMotion || !play.burnedCards.isEmpty ? .identity :
            .asymmetric(insertion: arrival, removal: .identity)
        let verb = index == 0 ? "led" : "played"
        let burned = play.burnedCards.map { paper($0, width: layout.card).spokenName }
        let spoken = "\(name(play.seat)) \(verb) \(play.card.shortLabel)" +
            (burned.isEmpty ? "" : ", burned " + burned.joined(separator: ", "))
        return PitchPlayStack(play: play, paper: { paper($0, width: $1, onTable: $2) }, opening: motion,
                              source: source, width: layout.card, tuck: layout.tuck, center: position,
                              angle: angle, won: won, gathered: gathered, scale: scale)
            .zIndex(depth)
            .transition(transition)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
    }

    private func playCards(width: CGFloat, top: CGFloat, bottom: CGFloat, row: Bool, short: Bool,
                           motion: PitchOpening?, sourceFor: @escaping (String) -> CGPoint) -> some View {
        let previous = state.currentTrick.isEmpty ? state.lastTrick : nil
        let closing = showingTrick ?? previous
        let plays = closing?.plays ?? state.currentTrick
        let result = closing != nil && (revealed == closing?.number || showingTrick == nil)
        let gathered = result && (sweeping == closing?.number || showingTrick == nil)
        let lane = width * (row ? 0.95 : short ? 0.59 : 0.51)
        let room = max(64, bottom - top)
        let label: CGFloat = width < 740 || short ? 22 : 27
        let maxCard = min((room - label - 6) / 1.46, lane * 0.35, 160)
        let pending = closing == nil ? state.seats.filter { seat in
            (state.handCounts[seat] ?? 0) > 0 && !plays.contains { $0.seat == seat }
        }.count : 0
        let places = plays.count + pending
        let layout = PitchTrickPlaces(lane: lane, maxCard: maxCard, places: places, burns: plays.map { $0.burnedCards.count })
        let card = layout.card
        let step = layout.step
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
                let paperX: CGFloat = gathered ? x + delta * 3 : width / 2 + layout.offset(i)
                let point = CGPoint(x: paperX, y: gathered ? y : center)
                let angle = Angle.degrees(Double(delta) * rotation)
                trickPaper(play, index: i, layout: layout, scale: scale, angle: angle,
                           position: point, entrance: entrance, won: won, gathered: gathered, motion: motion,
                           source: sourceFor(play.seat))
                if !gathered && motion?.burner != play.seat {
                    let tucked = CGFloat(play.burnedCards.count) * layout.tuck
                    let slot = (i == places - 1 ? size : min(size, step)) + tucked
                    let mark = name(play.seat) + (i == 0 ? " led" : "")
                    let caption = won ? "✓ " + name(play.seat) : mark
                    let captionX = paperX - (size - slot) / 2 - tucked
                    let captionY = center + size * 0.72 + label / 2
                    Text(caption)
                        .font(.system(size: label * 0.69, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.58)
                        .foregroundStyle(won ? Color.mint : Color.white)
                        .frame(width: slot - 3, alignment: tucked > 0 ? .trailing : .center)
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

    private func placeCards(_ places: PitchHandPlaces, label: CGFloat, burns: Set<UInt32>, choices: Set<UInt32>) -> some View {
        let cards = orderedHand
        let size = places.card
        let active = swipingCardID ?? inspectedCardID
        let preview = cards.filter { burns.contains($0.id) }.map { paper($0.card, width: size).spokenName }
        return ZStack(alignment: .topLeading) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { index, item in
                let upper = index < places.first
                let span = places.exposed(index, count: cards.count)
                let burn = burns.contains(item.id)
                let drawn = exchangeVisible && !playedOpeningCard && drew(item.card)
                let tone = PitchHandTone(item.id, choices: choices, setAside: burn)
                let playable = tone == .choice
                let selected = active == item.id && playable
                PitchHeldCard(paper: paper(item.card, width: size), selected: selected,
                              tone: tone,
                              labelHeight: label, span: span, tracking: { lifted in
                    if lifted && playable { swipingCardID = item.id }
                    else if swipingCardID == item.id { swipingCardID = nil }
                }, select: {
                    HouseHaptics.selection()
                    inspectedCardID = item.id
                }, play: {
                    guard submitted != snapshot.version, playable, showingTrick == nil else { return }
                    submitted = snapshot.version
                    inspectedCardID = nil
                    HouseHaptics.medium()
                    onAction(["action": "play_card", "card_id": .from(item.id)])
                })
                .accessibilityValue(selected && !preview.isEmpty ?
                    "Playing this card burns " + preview.joined(separator: ", ") : burn ? "Set aside to burn under your first play" : drawn ? "Drawn from the kitty" : "")
                .position(places.center(index, count: cards.count, drawn: drawn))
                .zIndex(upper ? 0 : 1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
        let peers = peerExchanges
        let lift = play && exchangeVisible && !playedOpeningCard && privateDraw ? PitchHandPlaces.drawLift(card) : 0
        let above: CGFloat = play ? label + 6 + lift : snapshot.phase == "auction" ? 48 : snapshot.phase == "kitty" ? 28 : 8
        let rowTab: CGFloat = play ? label + 6 : snapshot.phase == "kitty" ? 27 : 0
        let rowStep: CGFloat = cropped ? ceil(card * 0.74) + rowTab : card * 1.4 + max(9, rowTab)
        let naturalStep: CGFloat = first == 0 ? 0 : rowStep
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
        let kitty = snapshot.phase == "kitty"
        let showSeat = play || kitty
        let small = stacked || short
        let ownBid = state.auction.highBidder == seatID
        let upright = play && !short && ownBid && (beforeFirstLead || field - controlTop >= (small ? 154 : 300))
        let seatWidth = upright ? (small ? 150.0 : 212.0) : ownBid ? min(handWidth * 0.54, small ? 214 : 300) : min(118, handWidth * 0.28)
        let turnSpace: CGFloat = declaring ? 0 : snapshot.phase == "auction" ? 35 :
            upright ? (small ? 82 : 104) : small ? 44 : 54
        // A seventh trump opens a second row without shifting the next tap.
        let reserve = kitty && stacked ? rowStep - stepY : 0
        let controlHeight = max(1, field - controlTop - turnSpace - reserve)
        let places = PitchHandPlaces(width: handWidth, card: card, first: first, stepY: stepY,
                                     lowCenter: CGPoint(x: w / 2, y: h - margin - visible + card * 0.7),
                                     left: prefs.handedness == .left)
        let stageWidth = row ? w - 16 : short ? handWidth - 16 : w * 0.51
        let stageHeight = kitty ? min(opponents.count > 4 ? 160 : 110, max(46, controlHeight - 30)) : controlHeight
        let stageY = controlTop + (controlHeight - stageHeight + (kitty ? 30 : 0)) / 2
        let stage = CGRect(x: (w - stageWidth) / 2, y: stageY, width: stageWidth, height: stageHeight)
        let corner = CGPoint(x: short ? rail + 16 : 14, y: field - 24)
        let piles = PitchPiles(stage, discardCorner: play && state.stockCount == 0 ? corner : nil)
        let now = PitchOpening.Position(snapshot, state, viewer: seatID, cards: orderedHand.map(\.card),
                                        layout: places, discard: piles.discard)
        let sequence = opening.flatMap { $0.matches(now) ? $0 : nil }
        let motion = reduceMotion || sequence?.start == openingFinished ? nil : sequence
        let canPlay = isMyTurn && snapshot.phase == "play" && showingTrick == nil
            && motion == nil && submitted != snapshot.version
        let playableIDs = canPlay ? Set(state.legal.playableCardIDs).subtracting(now.setAside) : []
        let burningHere = motion?.kind == .burn && motion?.before.burned != now.burned
        let showingOpening = motion != nil && motion?.kind != .burn
        let topDiscard = now.lastMiss ?? sequence?.discarded(in: now).last
        let originalTop = burningHere ? motion?.before.layout.top ?? places.top : places.top
        let actorY = (burningHere ? min(field, originalTop - 19) : field) - turnSpace / 2
        let effectiveBottom = burningHere ? min(stage.maxY, originalTop - 15) : stage.maxY
        let seatX = (w + handWidth) / 2 - seatWidth / 2 - 9
        let occupied = beforeFirstLead && topDiscard != nil ? piles.size * 1.32 + 9 : 0
        let signalWidth = showSeat ? handWidth - seatWidth - 24 - occupied : handWidth
        let signalX = showSeat ? w / 2 - (seatWidth - occupied) / 2 : w / 2
        func chairTop(_ i: Int) -> CGPoint {
            let side = i == 0 || i == chairs.count - 1
            let left = i < (threeDeep ? 2 : middle)
            let desktopX = side ? (left ? 0.125 : 0.875) : 0.5 + (CGFloat(i) - (n-1)/2) * 0.25
            let x = short ? (left ? rail/2+4 : w-rail/2-4) : row ? w * (CGFloat(i) + 0.5) / n : w * desktopX
            let railY = threeDeep && !left ? 2 + CGFloat(i - 2) * h / 3 : side ? h * 0.5 : 2
            let top = short ? railY : row || !side ? 4 : h * 0.19
            return CGPoint(x: x, y: top)
        }
        func handPosition(_ seat: String) -> CGPoint {
            guard seat != seatID, let i = chairs.firstIndex(of: seat) else {
                return CGPoint(x: seatX, y: actorY)
            }
            let point = chairTop(i)
            return CGPoint(x: point.x, y: point.y + chairH - back * 0.775)
        }
        return ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle()).onTapGesture { inspectedCardID = nil }
            if count > 0 {
                let width = card + places.spacing(first, count: count) * CGFloat(count - first - 1)
                PitchHandLight(active: !playableIDs.isEmpty)
                    .frame(width: width + min(140, card * 1.3), height: stepY + card * 1.48)
                    .position(x: w / 2, y: places.top + stepY / 2 + card * 0.14)
            }
            ForEach(Array(chairs.enumerated()), id: \.element) { i, seat in
                let side = i == 0 || i == chairs.count - 1
                let left = i < (threeDeep ? 2 : middle)
                let point = chairTop(i)
                let x = point.x, top = point.y
                let from = motion?.kind == .deal ? CGPoint(x: stage.midX, y: stage.midY) : piles.stock
                let fromStock = CGSize(width: from.x - x, height: from.y - (top + chairH - back * 0.775))
                chair(seat, width: camera, height: film, caption: cap, back: back, opening: motion, fromStock: fromStock)
                    .position(x: x, y: top + chairH / 2)
                    .animation(bidMotion, value: actor)
                if seat != seatID && !scoring && !tight {
                    let below = row || short || snapshot.phase == "auction"
                    let slipX = below || side ? x : x + (left ? -1 : 1) * (camera/2 + 98)
                    let slipY = below ? top + chairH + infoH/2 + 1 : side ? top - 31 : 39
                    let inset: CGFloat = snapshot.phase == "auction" ? 31 : stacked || short ? 76 : 99
                    bidInfo(seat, small: stacked || short)
                        .position(x: min(max(inset, slipX), w-inset), y: slipY)
                        .animation(bidMotion, value: state.auction.history.count)
                }
            }
            if let motion, showingOpening || burningHere {
                PitchOpeningCards(opening: motion, current: now, peers: peers, space: stage, piles: piles,
                                  handPosition: handPosition, paper: { paper($0, width: $1, onTable: $2) })
            }
            if !showingOpening, kitty || beforeFirstLead, let pass = state.recentKittyPass {
                let area = piles.remaining
                let y = kitty ? area.minY - 15 : max(area.minY + 13, area.midY - CGFloat(peers.count) * 21 - 16)
                PitchKittyPassNote(pass: pass, viewer: seatID, name: name, width: area.width)
                    .position(x: area.midX, y: y)
            }
            if showingOpening {
                EmptyView()
            } else if scoring {
                let sheetWidth = row ? w : (short ? handWidth : w * 0.53)
                let sheetTop = short ? controlTop : max(0, controlTop - 1.55 * back)
                let sheet = CGSize(width: sheetWidth, height: h - sheetTop)
                summaryPhase(size: sheet, profile: profile)
                    .frame(width: sheetWidth, height: sheet.height)
                    .position(x: w / 2, y: (h + sheetTop) / 2)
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
                if beforeFirstLead && exchangeVisible {
                    PitchRestingExchange(top: topDiscard, peers: peers, stock: now.kitty, piles: piles,
                                         paper: { paper($0, width: $1, onTable: true) })
                }
                playCards(width: w, top: controlTop, bottom: effectiveBottom, row: row, short: short,
                          motion: motion, sourceFor: handPosition)
            } else if snapshot.phase == "auction" {
                auctionCenterTray(width: stage.width, height: stage.height)
                    .position(x: stage.midX, y: stage.midY)
            } else if snapshot.phase == "kitty" {
                let actions = piles.remaining
                let waiting = !state.legal.canKittyDraw && !state.legal.canKittyPass
                PitchRestingExchange(top: topDiscard, peers: waiting ? peers : [], stock: now.kitty, piles: piles,
                                     paper: { paper($0, width: $1, onTable: true) })
                PitchKitty(state: state, width: actions.width, height: actions.height, name: name, submit: submitOpening)
                    .disabled(submitted == snapshot.version)
                    .position(x: actions.midX, y: actions.midY)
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
                        if let label = turnLabel(for: seatID, during: motion) {
                            PitchTurn(label: label, size: small ? 15 : 19)
                        }
                        if tight, let bidder = state.auction.highBidder {
                            bidInfo(bidder, small: true, named: true)
                        } else if !showSeat {
                            bidInfo(seatID, small: small)
                        }
                    }
                }
                .frame(width: showingTrick == nil ? signalWidth : handWidth)
                .position(x: showingTrick != nil ? w / 2 : signalX, y: actorY)
                .animation(bidMotion, value: actor)
                if showSeat && showingTrick == nil {
                    Group {
                        if let motion, showingOpening || burningHere {
                            TimelineView(.animation(minimumInterval: 1.0 / 20)) { tick in
                                yourSeat(width: seatWidth, back: back, vertical: upright, small: small,
                                         count: motion.localCount(in: now, at: tick.date))
                            }
                        } else {
                            yourSeat(width: seatWidth, back: back, vertical: upright, small: small, count: count)
                        }
                    }
                    .position(x: seatX, y: actorY)
                }
                if exchanging && motion == nil {
                    twoTierExchangeFan(availableWidth: w - 20, profile: profile)
                        .frame(width: w - 20, height: handHeight)
                        .position(x: w / 2, y: field + handHeight / 2)
                } else if !showingOpening && !burningHere {
                    if snapshot.phase == "auction" {
                        candidateTrumpPreviewBar(profile: profile).position(x: w / 2, y: field + above / 2)
                    }
                    placeCards(places, label: label, burns: now.setAside, choices: playableIDs)
                }
            }
        }
        .frame(width: w, height: h)
        .onChange(of: now, initial: true) { old, next in
            guard old.table != next.table || old.version != next.version || old == next else { return }
            if old == next && opening?.matches(next) == true { return }
            opening = PitchOpening(from: old, to: next)
            openingFinished = reduceMotion ? opening?.start : nil
        }
        .task(id: motion?.start) {
            guard let motion else { return }
            let elapsed = Int(Date.now.timeIntervalSince(motion.start) * 1000)
            do { try await Task.sleep(for: .milliseconds(max(0, motion.duration - elapsed))) } catch { return }
            if opening?.start == motion.start { openingFinished = motion.start }
        }
    }

    @ViewBuilder
    private func centerFeltStage(size: CGSize, profile: TableLayoutProfile) -> some View {
        switch snapshot.phase {
        case "cut":
            cutRitualTray(profile: profile)
        case "exchange":
            exchangeCenterCue(profile: profile)
        default:
            EmptyView()
        }
    }

    private func submitOpening(_ action: JSONValue) {
        guard submitted != snapshot.version, snapshot.seat == seatID, isMyTurn,
              snapshot.phase == "auction" || snapshot.phase == "kitty" else { return }
        submitted = snapshot.version
        HouseHaptics.medium()
        onAction(action)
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

    @ViewBuilder private func auctionCenterTray(width: CGFloat, height: CGFloat) -> some View {
        let legal = state.legal
        if legal.canBid || legal.canPass || legal.canMoon {
            let least = legal.minBid ?? state.rules.minBid
            let most = legal.maxBid ?? maxBidPoints
            let bids = legal.canBid && least <= most ? Array(least...most) : []
            PitchBids(bids: bids, pass: legal.canPass, moon: legal.canMoon,
                      width: width, height: height, submit: submitOpening)
                .disabled(submitted == snapshot.version)
        } else if state.stockCount > 0 {
            let size = floor(min(68, max(22, (height - 30) / 1.45)))
            VStack(spacing: 7) {
                ZStack {
                    CardBackView(width: size).rotationEffect(.degrees(-6)).offset(x: -2, y: 2)
                    CardBackView(width: size).rotationEffect(.degrees(2))
                }
                Text(pointsMode == "three" ? "\(state.stockCount) undealt" : "\(state.stockCount) in the kitty")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(HousePalette.textSecondary)
            }
        }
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
                        guard submitted != snapshot.version else { return }
                        submitted = snapshot.version
                        HouseHaptics.medium()
                        let ordered = state.yourHand.map(\.id).filter { activeDiscards.contains($0) }
                        onAction([
                            "action": "discard",
                            "card_ids": .array(ordered.map { .from($0) }),
                        ])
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
                .disabled(submitted == snapshot.version)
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
        HStack(spacing: 0) {
            Text("Sort as")
                .font(.system(size: profile.isCompact ? 14 : 16, weight: .medium))
                .foregroundStyle(HousePalette.textSecondary).padding(.trailing, 7)
            ForEach([WireSuit.spades, .hearts, .clubs, .diamonds], id: \.self) { suit in
                let active = previewTrump == suit
                Button {
                    HouseHaptics.selection()
                    previewTrump = active ? nil : suit
                } label: {
                    Image(systemName: suit.playingSuit.sfSymbolName)
                        .font(.system(size: profile.isCompact ? 19 : 21, weight: .semibold))
                        .foregroundStyle(suit.isRed ? Color(red: 1, green: 0.57, blue: 0.59) : Color.white)
                        .frame(width: 44, height: 44)
                        .overlay(alignment: .bottom) {
                            if active { Rectangle().fill(.white).frame(width: 24, height: 2).offset(y: -5) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Preview \(suit.playingSuit.spokenName) as trump")
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }

    /// Private 2-Tier Exchange Fan:
    /// - Upper/Back tier: Trump Keepers in exact 17-card Pitch order (zero loud `🔒 KEPT` tags).
    /// - Lower/Front tier: Off-Suit Discard Pool pre-staged cleanly under your thumb.
    private func twoTierExchangeFan(availableWidth: CGFloat, profile: TableLayoutProfile) -> some View {
        let part = exchangePartition
        let marked = effectiveDiscardIDs
        let available = marked.count < requiredMaxDiscard ? discardableIDSet : marked
        let choices = submitted == snapshot.version ? [] : available.subtracting(mandatoryDiscardIDSet)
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
                        playableIDs: choices,
                        markedDiscardIDs: marked,
                        mandatoryKeeperIDs: mandatoryKeeperIDs,
                        isPitchExchange: true,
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
                        playableIDs: choices,
                        markedDiscardIDs: marked,
                        isPitchExchange: true,
                        onCardTap: { card in toggleDiscard(card) }
                    )
                }
                .zIndex(2)
            }
        }
        .background(alignment: .bottom) {
            PitchHandLight(active: !choices.isEmpty)
                .frame(height: profile.isCompact ? 154 : 210)
                .padding(.horizontal, -48)
                .padding(.bottom, -12)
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
        let built = PitchScorePadBuilder.rows(for: state, seatID: seatID, tableSeats: tableSeats, summary: true)
        let moonColID = PitchScorePadBuilder.moonShotColumnID(for: state, seatID: seatID, tableSeats: tableSeats)
        let history = try? snapshot.state["completed_tricks"]?.decode([PitchCompletedTrickWire].self)
        let compact = size.width < 510 || size.height < 510
        let tight = size.height < 475 || (built.columns.count == 3 && size.height < 610)
        let split = (size.width >= 735 && size.height < 580) || (size.width >= 490 && size.height < 360)
        let content = VStack(spacing: tight ? 6 : 12) {
            PaperScorePadView(
                title: "Pitch Score Pad",
                subtitle: nil,
                columns: built.columns,
                rows: built.rows,
                compact: compact || split,
                moonShotColumnID: moonColID,
                pitchSummary: true
            )
            if state.legal.canNextHand {
                Button {
                    HouseHaptics.medium()
                    onAction(["action": "next_hand"])
                } label: {
                    Text("Deal Next Hand")
                        .frame(maxWidth: profile.isCompact ? .infinity : 260)
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: tight))
            } else if let restart = menuExtras?.onStartNewGame, state.winner != nil || snapshot.finished {
                DealAgainButton(restart: restart)
            }
        }
        let layout = split ? AnyLayout(HStackLayout(spacing: 22)) : AnyLayout(VStackLayout(spacing: tight ? 7 : 13))
        let summaryCenter = VStack(spacing: tight ? 6 : 12) {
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
            layout {
                if let ledger = state.lastLedger {
                    PitchHandTallySlipView(
                        state: state, ledger: ledger,
                        tricks: history ?? (state.lastTrick.map { [$0] } ?? []),
                        seatID: seatID, prefs: prefs, compact: compact || split, tight: tight
                    )
                    .frame(maxWidth: .infinity)
                }
                content.frame(maxWidth: .infinity)
            }
        }
        return ScrollView {
            summaryCenter
                .frame(maxWidth: split ? 990 : 540)
                .padding(tight ? 5 : 12)
                .frame(maxWidth: .infinity, minHeight: size.height)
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
