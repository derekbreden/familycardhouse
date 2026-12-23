import SwiftUI
import FCHMobileCore

extension PitchPace {
    static let deal = 2400
    static let bid = 1800
    static let declare = 2400
    static let discard = 1000
    static let handoff = 700
    static let look = 850
    static let lingerAfterLook = 1800
    static let afterBurn = 2600
    static let burn = 2150

    static func computerDelay(_ state: PitchSeatState, phase: String, after prior: PitchSeatState? = nil) -> Int {
        switch phase {
        case "auction": return bid + (state.auction.history.isEmpty ? deal : 0)
        case "choose_trump", "choose_trump_and_partner": return declare
        case "play":
            if let prior, prior.outHands.count < state.outHands.count,
               prior.lastTrick?.number == state.lastTrick?.number { return 1800 }
            if let last = state.currentTrick.last {
                let burned = state.seatExchange[last.seat]?.burnedTrumps ?? 0
                return state.lastTrick == nil && burned > 0 ? afterBurn : 1350
            }
            if state.lastTrick != nil { return nextLead }
            fallthrough
        case "kitty", "exchange":
            guard state.rules.effectiveTrumpOnly && !state.exchangeLog.isEmpty else { return bid }
            let looks = prior.map { $0.stockCount - state.stockCount } ??
                state.seatExchange.values.reduce(0) { $0 + $1.kittyCardsLooked }
            let passing = prior.map { $0.kittyPasses.last != state.kittyPasses.last } ?? false
            let preparation = prior?.trump == nil ? discard : passing ? handoff : 0
            return preparation + max(0, looks) * look + lingerAfterLook
        default: return 900
        }
    }
}

/// One calculation places the touch target, the outgoing cards and the landing point of a deal.
struct PitchHandPlaces: Equatable {
    let width: CGFloat
    let card: CGFloat
    let first: Int
    let stepY: CGFloat
    let lowCenter: CGPoint
    let left: Bool

    var top: CGFloat { lowCenter.y - card * 0.7 - stepY }
    static func drawLift(_ width: CGFloat) -> CGFloat { min(14, round(width * 0.10)) }

    func showing(_ count: Int) -> Self {
        guard first > 0 else { return self }
        return Self(width: width, card: card, first: count > 6 ? count / 2 : 0,
                    stepY: count > 6 ? stepY : 0, lowCenter: lowCenter, left: left)
    }

    func exposed(_ index: Int, count: Int) -> CGFloat {
        let last = left ? (index == 0 || index == first) : (index == first - 1 || index == count - 1)
        return last ? card : min(card, spacing(index, count: count))
    }

    func depth(_ index: Int, count: Int) -> Double {
        let start = index < first ? 0 : first
        let end = index < first ? first : count
        return Double(left ? start + end - index - 1 : index)
    }

    func spacing(_ index: Int, count: Int) -> CGFloat {
        let row = index < first ? first : count - first
        return min(card * 1.16, (width - 20 - card) / CGFloat(max(1, row - 1)))
    }

    func center(_ index: Int, count: Int, drawn: Bool = false) -> CGPoint {
        let upper = index < first
        let row = upper ? first : count - first
        let delta = CGFloat(upper ? index : index - first) - CGFloat(row - 1) / 2
        return CGPoint(x: lowCenter.x + (left ? -delta : delta) * spacing(index, count: count),
                       y: lowCenter.y - (upper ? stepY : 0) - (drawn ? Self.drawLift(card) : 0))
    }
}

/// Reserve the entire trick, including the surplus still visible in the other
/// hands. A reply must not move the earlier cards when its burns turn face up.
struct PitchTrickLayout {
    let plays: [PitchTrickPlayWire]
    let burns: [Int]
    let handCount: Int
    let reserveDrawLift: Bool

    init(_ state: PitchSeatState, viewer: String, gathered: Bool = false) {
        let closing = state.currentTrick.isEmpty && state.showingOff == nil ? state.lastTrick : nil
        let visible = closing?.plays ?? state.currentTrick
        plays = visible
        let played = Set(visible.map(\.seat))
        let pending = closing == nil ? state.seats.compactMap { seat -> Int? in
            guard !played.contains(seat), let count = state.handCounts[seat], count > 0 else { return nil }
            return max(0, count - state.rules.keepCards)
        } : []
        // A hand put down this round still had a place when the lead landed.
        // Once gathered into the winner's stack, drop those empty places so the stack centers cleanly.
        let round = closing?.number ?? state.completedTricks.count + 1
        let outThisTrick = gathered ? [] : state.outHands.filter { $0.cards.count == state.rules.keepCards - round + 1 }
        burns = visible.map { $0.burnedCards.count } + pending + Array(repeating: 0, count: outThisTrick.count)

        // Size the lane for the hand just after the lead. The last reply and
        // the completed trick use that same lane until the winner gathers it.
        let reply = visible.dropFirst().first { $0.seat == viewer }
        handCount = state.yourHand.count + (reply.map { 1 + $0.burnedCards.count } ?? 0)
        reserveDrawLift = visible.first?.seat != viewer && (closing?.number == 1 || state.lastTrick == nil)
            && state.rules.effectiveTrumpOnly && state.yourExchange?.drawnTrumps.isEmpty == false
    }
}

/// A played card and its tucked corners take one place in the trick.
struct PitchTrickPlaces {
    static let tuckFraction: CGFloat = 0.24
    let card: CGFloat
    let step: CGFloat
    let tuck: CGFloat
    private let origin: CGFloat
    private let tucked: [Int]

    init(lane: CGFloat, maxCard: CGFloat, places: Int, burns: [Int]) {
        let extras = burns.reduce(0, +)
        let gaps = CGFloat(max(0, places - 1))
        let capacity = 1 + 0.36 * gaps + Self.tuckFraction * CGFloat(extras)
        card = floor(min(maxCard, lane / capacity))
        tuck = card * Self.tuckFraction
        let margin = CGFloat(extras) * tuck
        step = min(card * 1.12, (lane - card - margin) / max(1, gaps))
        origin = -(step * gaps + margin) / 2
        var count = 0
        tucked = burns.map { count += $0; return count }
    }

    func offset(_ index: Int) -> CGFloat {
        origin + CGFloat(index) * step + CGFloat(tucked[index]) * tuck
    }
}

struct PitchSwipe {
    let card: UInt32
    let offset: CGFloat
}

/// Project the first frame from the last presented seat before SwiftUI runs
/// onChange. A redraw of the same version keeps the original clock.
struct PitchPresentation {
    let position: PitchOpening.Position
    let motion: PitchOpening?
    let release: PitchRelease?

    init(_ next: PitchOpening.Position, after previous: Self?, swipe: PitchSwipe? = nil, start: Date = .now) {
        if let previous, previous.position.table == next.table, previous.position.version == next.version {
            position = next.withInitialDiscard(next.initialDiscard ?? previous.position.initialDiscard)
            motion = previous.motion
            release = previous.release
        } else {
            release = previous.flatMap { PitchRelease(from: $0.position, to: next, swipe: swipe) }
            let opening = PitchOpening(from: previous?.position ?? next, to: next, swipe: swipe, start: start)
            let carriedDiscard: WireCard? = {
                if let explicit = next.initialDiscard { return explicit }
                if let opening, opening.kind == .exchange, let tossed = opening.discarded(in: next).last {
                    return tossed
                }
                if let previous, previous.position.table == next.table, next.exchanging, next.firstTrick {
                    return previous.position.initialDiscard
                }
                return nil
            }()
            position = next.withInitialDiscard(carriedDiscard)
            motion = opening
        }
    }
}

struct PitchRelease {
    let before: PitchOpening.Position
    let swipe: PitchSwipe?

    init?(from old: PitchOpening.Position, to new: PitchOpening.Position, swipe: PitchSwipe?) {
        guard old.table == new.table, old.phase == "play", old.version < new.version,
              new.outCount > old.outCount || (new.showingOff != nil && old.showingOff != new.showingOff)
                || new.phase == "hand_summary" || new.phase == "game_over"
        else { return nil }
        self.before = old
        self.swipe = swipe
    }

    func source(_ card: WireCard, seat: String, chair: CGPoint) -> (CGPoint, CGFloat) {
        guard before.table.seat == seat, let index = before.hand.firstIndex(of: card) else {
            return (chair, before.back)
        }
        var point = before.center(index)
        if swipe?.card == card.id { point.y += swipe?.offset ?? 0 }
        return (point, before.layout.card)
    }
}

struct PitchOpening {
    struct Position: Equatable {
        struct Table: Equatable {
            let seat: String
            let viewer: String?
            let players: [String]
            let hand: Int
            let dealer: String
        }

        let table: Table
        let version: UInt64
        let phase: String
        let hand: [WireCard]
        let counts: [String: Int]
        let layout: PitchHandPlaces
        let discard: CGPoint?
        let seatCenter: CGPoint
        let back: CGFloat
        let lastPlay: PitchTrickPlayWire?
        let lifted: Bool
        let draws: [UInt32]
        let setAside: Set<UInt32>
        let drawOrder: [UInt32]
        let kittyCards: [WireCard]
        let publicBurns: [String: Int]
        let burned: [UInt32]
        let kitty: Int
        let holder: String?
        let lastPass: PitchKittyPass?
        let trump: WireSuit?
        let firstBid: Bool
        let firstTrick: Bool
        let exchanging: Bool
        let outCount: Int
        let showingOff: PitchShownCardWire?
        private(set) var initialDiscard: WireCard?

        func withInitialDiscard(_ card: WireCard?) -> Position {
            var copy = self
            copy.initialDiscard = card
            return copy
        }

        func raised(_ card: WireCard) -> Bool {
            lifted && draws.contains(card.id)
        }

        func center(_ index: Int) -> CGPoint {
            layout.center(index, count: hand.count, drawn: raised(hand[index]))
        }

        var lastMiss: WireCard? {
            kittyCards.last { !draws.contains($0.id) }
        }

        init(_ snapshot: SeatViewSnapshot, _ state: PitchSeatState, viewer: String,
             cards: [WireCard], layout: PitchHandPlaces, back: CGFloat, discard: CGPoint? = nil,
             seatCenter: CGPoint = .zero, initialDiscard: WireCard? = nil) {
            table = Table(seat: viewer, viewer: snapshot.seat, players: state.seats, hand: state.handNumber,
                          dealer: state.dealer)
            version = snapshot.version
            phase = snapshot.phase
            hand = cards
            counts = state.handCounts
            self.layout = layout
            self.discard = discard
            self.seatCenter = seatCenter
            self.back = back
            lastPlay = state.currentTrick.last ?? state.lastTrick?.plays.last
            lifted = state.lastTrick == nil && !state.currentTrick.contains { $0.seat == viewer }
                && state.rules.effectiveTrumpOnly && !state.exchangeLog.isEmpty
            drawOrder = state.yourHand.map(\.id)
            kittyCards = state.yourExchange?.kittyCards ?? []
            publicBurns = state.seatExchange.mapValues(\.burnedTrumps)
            let ids = state.yourExchange?.drawnCardIDs ?? []
            draws = ids.isEmpty ? state.yourExchange?.drawnTrumps.map(\.id) ?? [] : ids
            setAside = Set(state.yourExchange?.setAsideCardIDs ?? [])
            burned = state.yourExchange?.burnedCards.map(\.id) ?? []
            kitty = state.stockCount
            holder = state.kitty.holder
            lastPass = state.kittyPasses.last
            trump = state.trump
            firstBid = snapshot.phase == "auction" && state.auction.history.isEmpty
            firstTrick = state.lastTrick == nil && state.currentTrick.isEmpty
            exchanging = state.rules.effectiveTrumpOnly && !state.exchangeLog.isEmpty
            outCount = state.outHands.count
            showingOff = state.showingOff
            self.initialDiscard = initialDiscard
        }
    }

    enum Kind {
        case deal, exchange, handoff, pickup, play, burn
    }

    let start: Date
    let kind: Kind
    let before: Position
    let version: UInt64
    let looks: Int
    let play: PitchTrickPlayWire?
    let swipe: PitchSwipe?
    var burns: Int { play?.burnedCards.count ?? 0 }
    var burner: String? { burns > 0 ? play?.seat : nil }

    init?(from old: Position, to new: Position, swipe: PitchSwipe? = nil, start: Date = .now) {
        guard new.table.viewer == new.table.seat else { return nil }
        self.start = start
        self.swipe = swipe
        version = new.version
        looks = max(0, old.kitty - new.kitty)
        play = old.phase == "play" && new.lastPlay != old.lastPlay ? new.lastPlay : nil
        if new.firstBid && (old == new || old.table != new.table || old.phase != "auction" || old.version > new.version) {
            before = new
            kind = .deal
            return
        }
        // Diff against the last presented state (allowing coalesced live frames where version jumps > 1),
        // while refusing to reconstruct private exchange discards across a reconnect that skipped the auction.
        guard old.table == new.table, old.version < new.version else { return nil }
        before = old
        if let play, (old.counts[play.seat] ?? 0) > (new.counts[play.seat] ?? 0) {
            kind = play.burnedCards.isEmpty ? .play : .burn
        } else if new.exchanging && new.firstTrick && (new.phase == "kitty" || new.phase == "play") {
            let fromDeclare = old.phase == "choose_trump" || old.phase == "choose_trump_and_partner" || old.phase == "exchange"
            if old.trump == nil && new.trump != nil && fromDeclare {
                kind = .exchange
            } else if old.phase == "kitty", let pass = new.lastPass, old.lastPass != pass, old.holder == pass.from {
                kind = .handoff
            } else if old.phase == "kitty" && looks > 0 {
                kind = .pickup
            } else {
                return nil
            }
        } else {
            return nil
        }
    }

    func discarded(in position: Position) -> [WireCard] {
        guard matches(position), kind == .exchange else { return [] }
        let ids = Set(position.drawOrder + position.burned)
        return before.hand.filter { !ids.contains($0.id) }
    }

    func matches(_ position: Position) -> Bool {
        before.table == position.table && version == position.version
    }

    private var beforeFirstLook: Int {
        kind == .exchange ? PitchPace.discard : kind == .handoff ? PitchPace.handoff : 0
    }

    var duration: Int {
        switch kind {
        case .deal: return PitchPace.deal
        case .exchange, .handoff, .pickup: return beforeFirstLook + looks * PitchPace.look
        case .play: return 530
        case .burn: return PitchPace.burn
        }
    }

    func progress(_ now: Date, _ begin: Double, _ end: Double) -> CGFloat {
        let t = min(1, max(0, (now.timeIntervalSince(start) - begin) / (end - begin)))
        return CGFloat(t * t * (3 - 2 * t))
    }

    func dealt(_ now: Date, index: Int, seat: String) -> CGFloat {
        let seats = before.table.players
        let dealer = seats.firstIndex(of: before.table.dealer) ?? 0
        let player = seats.firstIndex(of: seat) ?? 0
        let count = max(1, seats.count)
        let place = index * count + (player + count - dealer - 1) % count
        let last = max(1, before.counts.values.reduce(0, +) - 1)
        let delay = Double(place) / Double(last) * (Double(PitchPace.deal) / 1000 - 0.49)
        let raw = min(1, max(0, (now.timeIntervalSince(start) - delay) / 0.44))
        return CGFloat(ParlorMotion.sample(.deckPeel, t: raw))
    }

    func looksFinished(_ now: Date) -> Int {
        let total = Int(now.timeIntervalSince(start) * 1000)
        return min(looks, max(0, (total - beforeFirstLook) / PitchPace.look))
    }

    func look(_ now: Date, index: Int) -> CGFloat {
        let span = Double(PitchPace.look) / 1000
        let begin = Double(index) * span + Double(beforeFirstLook) / 1000
        return CGFloat(min(1, max(0, (now.timeIntervalSince(start) - begin) / span)))
    }

    func localCount(in position: Position, at now: Date) -> Int {
        guard matches(position) else { return position.hand.count }
        if play != nil { return position.hand.count + waitingToBurn(at: now) }
        if kind == .exchange, progress(now, 0.03, 0.96) < 0.8 { return before.hand.count }
        let arrived = looksFinished(now)
        let turns = position.kittyCards.dropFirst(before.kittyCards.count)
        let pending = turns.dropFirst(arrived).filter { position.draws.contains($0.id) }.count
        return max(0, position.hand.count - pending)
    }

    func waitingToBurn(at now: Date) -> Int {
        (0..<burns).filter { burn(now, index: $0) == 0 }.count
    }

    func origin(of card: WireCard, from chair: CGPoint) -> CGPoint {
        guard play?.seat == before.table.seat, let index = before.hand.firstIndex(of: card) else { return chair }
        var point = before.center(index)
        if let swipe, swipe.card == card.id { point.y += swipe.offset }
        return point
    }

    func retained(_ index: Int, in position: Position, at now: Date) -> CGPoint? {
        guard let i = position.hand.firstIndex(of: before.hand[index]) else { return nil }
        return before.center(index).moved(to: position.center(i), by: closeHand(now))
    }

    func closeHand(_ now: Date) -> CGFloat {
        kind == .burn ? progress(now, 1.75, 2.13) : progress(now, 0.10, 0.50)
    }

    func flight(_ now: Date, burn index: Int? = nil) -> CGFloat {
        index.map { burn(now, index: $0) } ?? progress(now, 0, 0.49)
    }

    func burn(_ now: Date, index: Int) -> CGFloat {
        guard kind == .burn else { return 0 }
        let span = 1.64 / Double(max(1, burns))
        let start = 0.18 + Double(index) * span
        return progress(now, start, start + span * 0.95)
    }
}

struct PitchBacks: View {
    let seat: String
    let name: String
    let count: Int
    let summary: PitchSeatExchangeSummaryWire?
    let opening: PitchOpening?
    let width: CGFloat
    let back: CGFloat
    let fromStock: CGSize
    var docked: Bool = false
    var dockHeight: CGFloat = 27
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isOpeningMove = opening != nil && opening?.play == nil && (opening?.kind == .deal || opening?.kind == .exchange || opening?.before.counts[seat] != count)
        let isPlayReflow = opening?.kind == .play && opening?.play?.seat == seat && (opening?.before.counts[seat] ?? count) > count
        let isMoving = isOpeningMove || isPlayReflow
        let boxHeight: CGFloat = docked ? dockHeight : back * 1.55
        Group {
            if let opening, opening.burner == seat {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { tick in
                    fan(count + opening.waitingToBurn(at: tick.date), divideAt: nil)
                }
            } else if let opening, isMoving {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { tick in
                    moving(opening, now: tick.date)
                }
            } else {
                let drawn = summary?.drewFromKitty ?? 0
                let split = drawn > 0 && summary?.burnedTrumps == 0 && (summary?.keptInitial ?? 0) + drawn == count
                fan(count, divideAt: split ? summary?.keptInitial : nil)
            }
        }
        .frame(width: width, height: boxHeight, alignment: docked ? .top : .center)
        .modifier(DockClipModifier(active: docked && !isOpeningMove))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(description)
        .allowsHitTesting(false)
    }

    private var description: String {
        guard let summary else { return "\(name) has \(count) cards left" }
        let taken = summary.drewFromKitty
        let total = summary.kittyCardsLooked
        let draw = total > 0 ? ", drew \(taken) from \(total)" : ""
        let burn = summary.burnedTrumps > 0 ? ", burned \(summary.burnedTrumps)" : ""
        return "\(name) kept \(summary.keptInitial)\(draw)\(burn) and has \(count) cards"
    }

    private func x(_ index: Int, _ total: Int, split: Int? = nil) -> CGFloat {
        if docked {
            if total <= 1 { return 0 }
            let span = max(0, width - back - 4)
            let ratio = CGFloat(index) / CGFloat(total - 1) - 0.5
            return ratio * span
        }
        let delta = CGFloat(index) - CGFloat(total - 1) / 2
        let gap: CGFloat = split == nil || split == 0 ? 0 : back * 0.45
        let step = min(back * 0.66, (width - 1.32 * back - gap) / CGFloat(max(1, total - 1)))
        return delta * step + (index < (split ?? 0) ? -gap / 2 : gap / 2)
    }

    private func degrees(_ index: Int, _ total: Int) -> Double {
        docked
            ? (Double(index) - Double(total - 1) / 2) * min(5, 18 / Double(max(1, total)))
            : (Double(index) - Double(total - 1) / 2) * min(8, 32 / Double(max(1, total)))
    }

    private func card(_ index: Int, _ total: Int) -> some View {
        CardBackView(width: back)
            .rotationEffect(.degrees(degrees(index, total)))
            .offset(y: docked ? 2 : 0)
    }

    private func fan(_ count: Int, divideAt split: Int?) -> some View {
        ZStack {
            ForEach(0..<count, id: \.self) { index in
                card(index, count).offset(x: x(index, count, split: split))
            }
        }
        .animation(ParlorMotion.cardToss(duration: 0.36, reduceMotion: reduceMotion), value: count)
    }

    @ViewBuilder private func moving(_ opening: PitchOpening, now: Date) -> some View {
        let before = opening.before.counts[seat] ?? count
        if opening.kind == .deal {
            ZStack {
                ForEach(0..<count, id: \.self) { index in
                    let fraction = opening.dealt(now, index: index, seat: seat)
                    card(index, count)
                        .offset(x: x(index, count) * fraction + fromStock.width * (1 - fraction),
                                y: fromStock.height * (1 - fraction))
                        .opacity(fraction == 0 ? 0 : 1)
                }
            }
        } else if opening.kind == .play {
            let removed = before / 2
            let slide = opening.closeHand(now)
            let drawn = summary?.drewFromKitty ?? 0
            let beforeSplit = drawn > 0 && summary?.burnedTrumps == 0 && (summary?.keptInitial ?? 0) + drawn == before
                ? summary?.keptInitial
                : nil
            ZStack {
                ForEach(0..<count, id: \.self) { index in
                    let oldIndex = index < removed ? index : index + 1
                    let startX = x(oldIndex, before, split: beforeSplit)
                    let endX = x(index, count)
                    let startDeg = degrees(oldIndex, before)
                    let endDeg = degrees(index, count)
                    CardBackView(width: back)
                        .rotationEffect(.degrees(startDeg + (endDeg - startDeg) * Double(slide)))
                        .offset(x: startX + (endX - startX) * slide, y: docked ? 2 : 0)
                }
            }
        } else if let summary {
            let initial = opening.kind == .exchange
            let kept = initial ? summary.keptInitial : before
            let sweep = opening.progress(now, 0.06, 0.94)
            ZStack {
                ForEach(0..<count, id: \.self) { index in
                    movingBack(index, before: before, kept: kept, motion: opening, now: now)
                }
                ForEach(0..<max(0, before - kept), id: \.self) { item in
                    let index = kept + item
                    card(index, before)
                        .offset(x: x(index, before) * (1 - sweep), y: back * 2.1 * sweep)
                        .opacity(Double(1 - sweep * sweep))
                }
            }
        } else {
            fan(count, divideAt: nil)
        }
    }

    private func movingBack(_ index: Int, before: Int, kept: Int,
                            motion: PitchOpening, now: Date) -> some View {
        let arrivals = max(0, count - kept)
        // Between public snapshots, distribute backs evenly. Never index a
        // different seat's private sequence to reveal where a trump turned up.
        let offset = (index - kept + 1) * motion.looks / max(1, arrivals) - 1
        let arrived = index < kept ? 1 : motion.look(now, index: max(0, offset))
        let gap = arrivals > 0 ? kept : nil
        let target = x(index, count, split: gap)
        let start = index < kept ? x(index, before) : fromStock.width
        let spread = index < kept ? motion.progress(now, 0, 0.50) : arrived
        let current = start + (target - start) * spread
        return card(index, count)
            .offset(x: current, y: (1 - arrived) * fromStock.height)
            .opacity(Double(arrived))
    }
}

private struct DockClipModifier: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.clipped()
        } else {
            content
        }
    }
}
