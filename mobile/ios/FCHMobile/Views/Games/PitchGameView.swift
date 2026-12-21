import SwiftUI
import FCHMobileCore

struct PitchGameView: View {
    let snapshot: SeatViewSnapshot
    let state: PitchSeatState
    let seatID: String
    let isSolo: Bool
    let presence: TablePresenceContext
    let prefs: PersonalPrefs
    let onAction: (JSONValue) -> Void
    var initialPartnerStepSuit: WireSuit? = nil

    @Environment(TableMenuExtras.self) private var menuExtras: TableMenuExtras?

    @State private var previewTrump: WireSuit? = nil
    @State private var selectedTrump: WireSuit? = nil
    @State private var partnerStepActive: Bool = false
    @State private var selectedPartnerRank: String? = nil
    @State private var selectedDiscardIDs: Set<UInt32> = []
    @State private var inspectedCardID: UInt32? = nil
    @State private var submitted: UInt64?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false
    @State private var sweeping = false
    @State private var showingTrick: PitchCompletedTrickWire?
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
        .onChange(of: state.lastTrick?.number) { old, new in
            if let new, new > (old ?? 0), state.currentTrick.isEmpty {
                resetTrickPresentation()
                showingTrick = state.lastTrick
            }
        }
        .onChange(of: state.currentTrick) { _, plays in
            if !plays.isEmpty { resetTrickPresentation() }
        }
        .onChange(of: isMyTurn) { _, _ in inspectedCardID = nil }
        .onChange(of: state.trickNumber) { _, _ in inspectedCardID = nil }
        .task(id: showingTrick?.number) {
            guard showingTrick != nil else { return }
            do {
                try await Task.sleep(for: .milliseconds(PitchPace.land))
                revealed = true
                try await Task.sleep(for: .milliseconds(PitchPace.read))
                withAnimation(reduceMotion ? nil : .easeInOut(duration: Double(PitchPace.sweep) / 1000)) {
                    sweeping = true
                }
                try await Task.sleep(for: .milliseconds(PitchPace.sweep))
                if snapshot.phase != "play" {
                    try await Task.sleep(for: .milliseconds(PitchPace.linger))
                }
                showingTrick = nil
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
            showingTrick = nil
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
            if snapshot.phase == "exchange" {
                autoPrestageOffSuitDiscards()
            }
            if snapshot.phase == "choose_trump" || snapshot.phase == "choose_trump_and_partner" {
                if let initialSuit = initialPartnerStepSuit, state.legal.callPartnerRequired {
                    selectedTrump = initialSuit
                    partnerStepActive = true
                    selectedPartnerRank = nil
                } else {
                    selectedTrump = previewTrump
                    partnerStepActive = false
                    selectedPartnerRank = nil
                }
            }
        }
    }

    private func resetTrickPresentation() {
        showingTrick = nil
        revealed = false
        sweeping = false
    }

    private var turn: String {
        switch snapshot.phase {
        case "cut": "cut"
        case "auction": "bid"
        case "choose_trump", "choose_trump_and_partner": partnerStepActive ? "call" : "trump"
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
        seat == seatID ? "You" : TableSeatFormatting.displayName(seat, selfSeatID: seatID)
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
                if state.goingAlone || state.partnerSeat != nil || state.calledPartnerLabel != nil {
                    let partner = state.partnerRevealed ? state.partnerSeat : nil
                    let value = state.goingAlone ? "Alone" : (partner.map(name) ?? state.calledPartnerLabel ?? "")
                    Divider().frame(height: size * 2.6)
                    VStack(spacing: 2) {
                        Text(state.goingAlone ? "Play" : partner == nil ? "Call" : "With")
                        Text(value)
                            .font(.system(size: size * 1.3, weight: .bold))
                            .foregroundStyle(value.contains("♥") || value.contains("♦") ?
                                Color(red: 0.68, green: 0.08, blue: 0.15) : ScorePadPalette.inkHeader)
                            .lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth: size * 5)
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

    private func chair(_ seat: String, width: CGFloat, height: CGFloat, caption: CGFloat, back: CGFloat) -> some View {
        let count = state.handCounts[seat] ?? 0
        let turnText = actor == seat ? TableSeatFormatting.possessive(seat, selfSeatID: seatID, noun: turn) : nil
        let local = seat == seatID
        return VStack(spacing: 0) {
            PitchCamera(name: name(seat), seat: seat, isSelf: local,
                        video: local ? presence.selfVideoState() : presence.videoState(for: seat),
                        turn: local ? nil : turnText, width: width, height: height, caption: caption)
            ZStack {
                if !local {
                    ForEach(0..<count, id: \.self) { index in
                        let offset = CGFloat(index) - CGFloat(count - 1) / 2
                        CardBackView(style: .burgundy, width: back)
                            .rotationEffect(.degrees(offset * min(8, 32 / Double(max(1, count)))))
                            .offset(x: offset * min(back * 0.66, 0.65 * width / CGFloat(max(1, count - 1))))
                    }
                }
            }
            .frame(width: width, height: back * 1.55)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(name(seat)) has \(count) cards left")
            .accessibilityHidden(local)
        }
    }

    private func playCards(width: CGFloat, top: CGFloat, bottom: CGFloat, row: Bool, short: Bool) -> some View {
        let previous = state.currentTrick.isEmpty ? state.lastTrick : nil
        let closing = showingTrick ?? previous
        let plays = closing?.plays ?? state.currentTrick
        let result = closing != nil && (revealed || showingTrick == nil)
        let gathered = result && (sweeping || showingTrick == nil)
        let lane = width * (row ? 0.95 : short ? 0.59 : 0.51)
        let room = max(64, bottom - top)
        let label: CGFloat = width < 740 || short ? 22 : 27
        let card = floor(min((room - label - 6) / 1.46, lane * 0.285, 160))
        let step = min(card * 1.12, (lane - card) / CGFloat(max(1, plays.count - 1)))
        let small = min(card * 0.62, width < 740 ? 47 : 63)
        let seats = clockwiseOpponents
        let winner = closing?.winner ?? ""
        let index = seats.firstIndex(of: winner) ?? 0
        let recipient = winner == seatID ? 0.5 : (CGFloat(index) + 0.5) / CGFloat(max(1, seats.count))
        let x = width / 2 + (recipient - 0.5) * (lane - 40)
        let y = winner == seatID ? bottom - small * 0.7 - label - 4 : top + small * 0.7 + 5
        let center = (top + bottom - label) / 2
        let count = CGFloat(plays.count)
        return ZStack {
            ForEach(Array(plays.enumerated()), id: \.element.id) { i, play in
                let delta = CGFloat(i) - (count - 1) / 2
                let won = result && play.seat == winner
                let from = seats.firstIndex(of: play.seat) ?? 0
                let source = play.seat == seatID ? 0 : (CGFloat(from) + 0.5) / CGFloat(max(1, seats.count)) - 0.5
                let paperX = gathered ? x + delta * 3 : width / 2 + delta * step
                let size = gathered ? small : card
                let mark = name(play.seat) + (i == 0 ? " led" : "")
                paper(play.card, width: card, onTable: true)
                    .overlay(RoundedRectangle(cornerRadius: card * 0.08).stroke(won ? Color.mint : .clear, lineWidth: 3))
                    .scaleEffect(gathered ? small / card : 1)
                    .rotationEffect(.degrees(Double(delta) * (gathered ? 4 : 1.4)))
                    .position(x: paperX, y: gathered ? y : center)
                    .zIndex(gathered && won ? 9 : Double(i))
                    .transition(reduceMotion ? .identity : .asymmetric(
                        insertion: .offset(x: source * lane, y: (play.seat == seatID ? 1 : -1) * min(80, room * 0.4)).combined(with: .opacity),
                        removal: .identity))
                    .accessibilityLabel("\(name(play.seat)) \(i == 0 ? "led" : "played") \(play.card.shortLabel)")
                if !gathered {
                    let slot = i == plays.count - 1 ? size : min(size, step)
                    Text((won ? "✓ " : "") + mark)
                        .font(.system(size: label * 0.69, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.65)
                        .foregroundStyle(won ? Color.mint : Color.white)
                        .frame(width: slot - 2)
                        .position(x: paperX - (size - slot) / 2, y: center + size * 0.72 + label / 2)
                        .accessibilityHidden(true)
                }
            }
            if gathered && showingTrick == nil {
                Text("\(name(winner)) won")
                    .font(.system(size: label * 0.65, weight: .semibold)).foregroundStyle(.white)
                    .position(x: min(max(54, x), width - 54), y: y + small * 0.75 + label / 2)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: plays.map(\.id))
        .allowsHitTesting(false)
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
        let first = stacked ? (count > 6 ? count / 2 : max(0, count - 3)) : 0
        let target = stacked ? min(w < 620 ? 116 : 150, h * (h < 700 ? 0.14 : 0.165)) :
            short ? min(108, h * 0.26) : min(150, max(h * 0.17, w * 0.13), h * 0.19)
        let card = floor(min(target, stacked ? (w - 36) / 3 : (w - 68) / 6))
        let label = max(44, round(card * 0.35))
        let margin: CGFloat = short || stacked ? 9 : 20
        let above: CGFloat = play ? label + 6 : snapshot.phase == "auction" ? 48 : 8
        let overlap = play ? 0 : min(card * 0.76, max(0, 393 - (h - card * 2.8 - above)))
        let stepY = first > 0 ? (play ? max(card * 1.04, min(card * 1.4 + 9,
            h - margin - above - card * 1.4 - min(353, h * 0.51))) : card * 1.4 + 9 - overlap) : 0
        let handHeight = exchanging ? min(h * 0.42, 290) : card * 1.4 + stepY + above
        let field = scoring ? h : max(1, h - margin - handHeight)
        let row = !short && (stacked || !isSolo)
        let opponents = clockwiseOpponents
        let middle = (opponents.count + 1) / 2
        let chairs = isSolo || short ? opponents :
            Array(opponents.prefix(middle)) + [seatID] + Array(opponents.dropFirst(middle))
        let n = CGFloat(chairs.count)
        let rail = min(w * 0.17, h * 0.37)
        let camera = short ? rail : row ? min((w - (n + 1) * 6) / n, h * 0.31, 340) : min(w * 0.222, h * 0.32, 352)
        let cap: CGFloat = stacked || short ? 25 : min(36, max(28, camera * 0.14))
        let back = min(camera * 0.235, h * (stacked ? 0.029 : short ? 0.043 : 0.048), 46)
        // Either of the two seats on a landscape rail can win the bid.
        let railFilm = max(28, h / 2 - cap - back * 1.55 - 47)
        let film = stacked ? min(camera * (isSolo ? 0.98 : 1.3), h * 0.131) :
            short ? min(camera * 0.64, h * 0.215, railFilm) : min(camera * 0.64, h * 0.201)
        let chairH = film + cap + back * 1.55
        let hasBid = state.auction.highBidder != nil && state.auction.highBidder != seatID
        let tight = play && stacked && first > 0 && hasBid && field - chairH < 244
        let infoH: CGFloat = snapshot.phase == "auction" ? 26 : (row || short) && hasBid && !tight ? (stacked || short ? 42 : 54) : 0
        let controlTop = short ? 0 : chairH + (scoring ? 0 : infoH) + 10
        let turnSpace: CGFloat = snapshot.phase == "auction" ? 35 : stacked || short ? 44 : 54
        let controlHeight = max(1, field - controlTop - turnSpace)
        let handWidth = short ? w - rail * 2 - 16 : w
        return ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle()).onTapGesture { inspectedCardID = nil }
            ForEach(Array(chairs.enumerated()), id: \.element) { i, seat in
                let side = i == 0 || i == chairs.count - 1
                let left = CGFloat(i) < n / 2
                let desktopX = side ? (left ? 0.125 : 0.875) : 0.5 + (CGFloat(i) - (n-1)/2) * 0.25
                let x = short ? (left ? rail/2+4 : w-rail/2-4) : row ? w * (CGFloat(i) + 0.5) / n : w * desktopX
                let top = short ? (side ? h * 0.5 : 2) : row || !side ? 4 : h * 0.19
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
            } else if play {
                playCards(width: w, top: controlTop, bottom: controlTop + controlHeight, row: row, short: short)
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
                        Text(revealed ? result : lastPlay)
                            .font(.system(size: stacked || short ? 16 : 22, weight: .bold, design: .serif))
                            .lineLimit(1).minimumScaleFactor(0.74)
                            .frame(maxWidth: handWidth - 12)
                            .foregroundStyle(HousePalette.textPrimary)
                    } else {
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
                        .position(x: w / 2, y: h - margin - (card * 1.4 + stepY) / 2)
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
            chooseTrumpCenterTray(profile: profile)
        case "kitty":
            kittyTray(profile: profile)
        case "exchange":
            exchangeCenterCue(profile: profile)
        default:
            EmptyView()
        }
    }

    private func kittyTray(profile: TableLayoutProfile) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 16) {
                CardBackView(style: .burgundy, width: profile.isCompact ? 48 : 64)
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
                    if state.legal.canKittyPass {
                        Text("Partner holds \(state.legal.kittyPartnerHandCount)")
                            .font(.subheadline)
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
                    Button("Pass to partner") { onAction(["action": "kitty_pass"]) }
                        .buttonStyle(FeltRaisedButtonStyle())
                }
            }
        }
    }

    private func cutRitualTray(profile: TableLayoutProfile) -> some View {
        VStack(spacing: 12) {
            ZStack {
                CardBackView(style: .burgundy, width: profile.isCompact ? 54 : 68)
                    .offset(x: -5, y: 2)
                    .rotationEffect(.degrees(-4))
                CardBackView(style: .burgundy, width: profile.isCompact ? 54 : 68)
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
                    CardBackView(style: .burgundy, width: profile.isCompact ? 46 : 58)
                    Text(pointsMode == "three" ? "\(state.stockCount) undealt" : "\(state.stockCount) in kitty")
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

    private func chooseTrumpCenterTray(profile: TableLayoutProfile) -> some View {
        Group {
            if state.legal.canChooseTrump {
                if partnerStepActive, state.legal.callPartnerRequired, let suit = selectedTrump {
                    callPartnerStepTray(suit: suit, profile: profile)
                } else {
                    nameTrumpStepTray(profile: profile)
                }
            } else {
                Text("\(state.auction.highBidder ?? "Bidder") is naming trump")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(HousePalette.textSecondary)
            }
        }
    }

    private func nameTrumpStepTray(profile: TableLayoutProfile) -> some View {
        VStack(alignment: .leading, spacing: profile.isCompact ? 9 : 11) {
            HStack(spacing: 7) {
                ForEach(WireSuit.allCases, id: \.self) { suit in
                    let isPicked = selectedTrump == suit
                    Button {
                        HouseHaptics.selection()
                        selectedTrump = suit
                        selectedPartnerRank = nil
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: suit.playingSuit.sfSymbolName)
                                .font(.system(size: profile.isCompact ? 15 : 16, weight: .bold))
                                .foregroundStyle(
                                    isPicked
                                        ? HousePalette.suitColor(for: suit.playingSuit, highContrast: prefs.highContrast)
                                        : (suit.isRed ? Color(red: 245.0 / 255.0, green: 128.0 / 255.0, blue: 136.0 / 255.0) : HousePalette.textPrimary)
                                )
                            if !profile.isCompact {
                                Text(suit.playingSuit.spokenName.capitalized)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(isPicked ? HousePalette.selectedChipInk : HousePalette.textPrimary)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: profile.isCompact ? 42 : 44)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(isPicked ? HousePalette.selectedChipBg : HousePalette.raised)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(isPicked ? HousePalette.dealerDiscBorder : HousePalette.hairlineStrong, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Name \(suit.playingSuit.spokenName) as trump")
                }
            }

            Button {
                guard let suit = selectedTrump else { return }
                HouseHaptics.medium()
                if state.legal.callPartnerRequired {
                    selectedPartnerRank = nil
                    partnerStepActive = true
                } else {
                    onAction(.object([
                        "action": "choose_trump",
                        "suit": .string(suit.rawValue),
                    ]))
                }
            } label: {
                let title: String = {
                    guard let suit = selectedTrump else { return "Choose a Trump Suit" }
                    let suitName = suit.playingSuit.spokenName.capitalized
                    if state.legal.callPartnerRequired {
                        return "Next: Call Partner (\(suit.symbol) \(suitName))"
                    }
                    return "Confirm \(suit.symbol) \(suitName)"
                }()
                Text(title)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
            .disabled(selectedTrump == nil)
            .opacity(selectedTrump == nil ? 0.52 : 1.0)
        }
        .padding(profile.isCompact ? 12 : 16)
        .frame(maxWidth: profile.isCompact ? 340 : 480)
        .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(HousePalette.chromeHairline, lineWidth: 1)
        )
    }

    private func callPartnerStepTray(suit: WireSuit, profile: TableLayoutProfile) -> some View {
        let options = partnerCardOptions(for: suit).filter { !$0.isHeldInHand }
        let picked = options.first { $0.rankKey == selectedPartnerRank }
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: profile.isCompact ? 7 : 8)
        return VStack(spacing: 5) {
            HStack {
                Button {
                    selectedPartnerRank = nil
                    partnerStepActive = false
                } label: {
                    Label(suit.playingSuit.spokenName.capitalized, systemImage: "chevron.left")
                        .font(.system(size: 15, weight: .semibold)).padding(.horizontal, 10)
                        .frame(minHeight: 34)
                        .background(HousePalette.raised, in: Capsule())
                }
                Spacer()
                Text("Call partner").font(.headline)
            }
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(options) { option in
                    let active = option.rankKey == selectedPartnerRank
                    Button {
                        HouseHaptics.selection()
                        selectedPartnerRank = option.rankKey
                    } label: {
                        Text(option.jokerKind == nil ? option.displayLabel : (option.jokerKind == .high ? "Hi★" : "Lo☆"))
                            .font(.system(size: 17, weight: .bold))
                            .lineLimit(1).minimumScaleFactor(0.76)
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .foregroundStyle(active ? Color.white : (option.isRed ? Color(red: 0.67, green: 0.08, blue: 0.15) : ScorePadPalette.inkHeader))
                            .background(active ? Color(red: 0.05, green: 0.35, blue: 0.78) : ScorePadPalette.paperTop, in: RoundedRectangle(cornerRadius: 7))
                    }
                    .accessibilityLabel("Call \(option.displayLabel) as partner")
                }
            }
            HStack {
                Button("Play alone") { selectedPartnerRank = "alone" }
                    .font(.system(size: 15, weight: .semibold)).padding(.horizontal, 10)
                    .frame(minHeight: 42).background(HousePalette.raised, in: RoundedRectangle(cornerRadius: 9))
                Button {
                    guard let rank = selectedPartnerRank else { return }
                    HouseHaptics.medium()
                    onAction(["action": "choose_trump", "suit": .string(suit.rawValue), "call_partner_rank": .string(rank)])
                } label: {
                    Text(selectedPartnerRank == "alone" ? "\(suit.symbol) · Play alone" :
                         (picked.map { "\(suit.symbol) · Call \($0.displayLabel)" } ?? "Call a card"))
                        .lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: profile.isCompact))
                .disabled(selectedPartnerRank == nil)
            }
        }
        .buttonStyle(.plain)
        .padding(6)
        .foregroundStyle(HousePalette.textPrimary)
        .frame(maxWidth: 520)
        .background(HousePalette.chromeBg, in: RoundedRectangle(cornerRadius: 15))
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
        let built = PitchScorePadBuilder.rows(for: state, seatID: seatID)
        let moonColID = PitchScorePadBuilder.moonShotColumnID(for: state, seatID: seatID)

        let short = size.height < 470 && size.width > size.height
        let summaryCenter = VStack(spacing: short ? 7 : profile.isCompact ? 14 : 16) {
            if let winner = built.columns.first(where: \.isWinner) {
                let names = winner.subtitle?.replacingOccurrences(of: " · ", with: " & ") ?? winner.title
                Text("\(names) won the game")
                    .multilineTextAlignment(.center)
                    .font(.system(size: profile.isCompact ? 22 : 26, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)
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
                PitchHandTallySlipView(ledger: ledger, seatID: seatID, compact: profile.isCompact)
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
            } else if let restart = menuExtras?.onStartNewGame, state.winner != nil || snapshot.finished {
                Button {
                    HouseHaptics.medium()
                    restart()
                } label: {
                    Text("Play Again")
                        .frame(maxWidth: profile.isCompact ? .infinity : 260)
                }
                .buttonStyle(IvoryCommitButtonStyle(compact: short))
            }
        }

        return ScrollView {
            summaryCenter.frame(maxWidth: 640).padding(short ? 5 : 14).frame(maxWidth: .infinity)
        }
    }

    private struct PartnerCardOption: Identifiable {
        let rankKey: String
        let rankText: String
        let suitSymbol: String?
        let jokerKind: WireJokerKind?
        let isRed: Bool
        let displayLabel: String
        let isHeldInHand: Bool
        var id: String { rankKey }
    }

    private func partnerCardOptions(for suit: WireSuit) -> [PartnerCardOption] {
        let offSuit = suit.sameColorPartner
        let hasStd: (WireSuit, WireRank) -> Bool = { s, r in
            state.yourHand.contains { $0.suit == s && $0.rank == r }
        }
        let hasJoker: (WireJokerKind) -> Bool = { j in
            state.yourHand.contains { $0.joker == j }
        }

        func std(_ key: String, _ rankText: String, _ rank: WireRank, suit s: WireSuit? = nil) -> PartnerCardOption {
            let cardSuit = s ?? suit
            let cardSym = cardSuit.symbol
            return PartnerCardOption(
                rankKey: key,
                rankText: rankText,
                suitSymbol: cardSym,
                jokerKind: nil,
                isRed: cardSuit.isRed,
                displayLabel: "\(rankText)\(cardSym)",
                isHeldInHand: hasStd(cardSuit, rank)
            )
        }

        var opts: [PartnerCardOption] = [
            std("ace", "A", .ace),
            std("king", "K", .king),
            std("queen", "Q", .queen),
            std("jack", "J", .jack),
        ]
        if pointsMode != "three" {
            opts.append(std("off_jack", "J", .jack, suit: offSuit))
            if state.rules.firstJokerHigh {
                if state.seats.count == 5 && state.legal.allowCallJoker {
                    opts.append(PartnerCardOption(rankKey: "joker", rankText: "", suitSymbol: nil,
                        jokerKind: .high, isRed: false, displayLabel: "Joker",
                        isHeldInHand: hasJoker(.high) && hasJoker(.low)))
                }
            } else {
                opts.append(PartnerCardOption(rankKey: "high_joker", rankText: "", suitSymbol: nil,
                    jokerKind: .high, isRed: false, displayLabel: "High Joker", isHeldInHand: hasJoker(.high)))
                opts.append(PartnerCardOption(rankKey: "low_joker", rankText: "", suitSymbol: nil,
                    jokerKind: .low, isRed: false, displayLabel: "Low Joker", isHeldInHand: hasJoker(.low)))
            }
        }
        opts.append(contentsOf: [
            std("ten", "10", .ten),
            std("nine", "9", .nine),
            std("eight", "8", .eight),
            std("seven", "7", .seven),
            std("six", "6", .six),
            std("five", "5", .five),
            std("four", "4", .four),
            std("three", "3", .three),
        ])
        if pointsMode == "thirteen" {
            opts.append(std("off_three", "3", .three, suit: offSuit))
        }
        opts.append(std("two", "2", .two))
        return opts
    }
}
