import SwiftUI
import FCHMobileCore

extension CGPoint {
    func moved(to end: CGPoint, by amount: CGFloat, lift: CGFloat = 0) -> CGPoint {
        CGPoint(x: x + (end.x - x) * amount, y: y + (end.y - y) * amount - 4 * amount * (1 - amount) * lift)
    }
}

struct PitchPiles {
    let size: CGFloat
    let stock: CGPoint
    private(set) var discard: CGPoint
    private let besideStock: CGPoint
    let remaining: CGRect

    init(_ area: CGRect, discardCorner: CGPoint? = nil) {
        let width = max(24, min(54, area.width * 0.115, (area.height - 29) / 1.4))
        let y = area.midY - 10
        size = width
        stock = CGPoint(x: area.minX + width * 0.69, y: y)
        besideStock = CGPoint(x: area.minX + width * 2.25, y: y)
        if let corner = discardCorner {
            discard = CGPoint(x: corner.x + width / 2, y: corner.y - width * 0.7)
        } else {
            discard = besideStock
        }
        let space = width * 3.14
        remaining = CGRect(x: area.minX + space, y: area.minY, width: max(1, area.width - space), height: area.height)
    }

    private var sameColumn: Bool { abs(stock.x - discard.x) < size * 1.45 }
    private var pileHeight: CGFloat { size * 1.4 + 27 }

    func drawing(_ opening: PitchOpening, now: Date) -> Self {
        guard discard != besideStock, opening.looks > 0 else { return self }
        let previous = opening.kind == .pickup || opening.kind == .handoff ? opening.before.discard : nil
        let overlapsStock = sameColumn && abs(stock.y - discard.y) < pileHeight
        guard previous != nil || overlapsStock else { return self }
        // Keep the stock readable until the final card has turned, then clear the trick lane.
        let end = Double(opening.duration) / 1000
        let slide = opening.progress(now, end - 0.37, end - 0.03)
        var moving = self
        moving.discard = (previous ?? besideStock).moved(to: discard, by: slide)
        return moving
    }

    // Stay below the call slip until the card reaches the clear lane by the stock.
    func route(hand: CGPoint, top: CGFloat, to end: CGPoint, distance: CGFloat) -> CGPoint {
        let passDiscard = end == stock && sameColumn && discard.y - stock.y >= pileHeight
        let edge = CGPoint(x: passDiscard ? discard.x + size * 1.22 : stock.x, y: top + size * 0.68)
        if distance < 0.42 {
            return hand.moved(to: edge, by: distance / 0.42)
        }
        let vertical = min(1, (distance - 0.42) / 0.58)
        let cross: CGFloat = passDiscard ? 0.88 : 0.68
        let horizontal = max(0, (vertical - cross) / (1 - cross))
        return CGPoint(x: edge.x + horizontal * (end.x - edge.x), y: edge.y + vertical * (end.y - edge.y))
    }

    @ViewBuilder func deck(_ count: Int) -> some View {
        if count > 0 {
            ZStack {
                if count > 1 { CardBackView(width: size).rotationEffect(.degrees(-6)).offset(x: -2, y: 2) }
                CardBackView(width: size)
            }
            .position(stock)
            .accessibilityHidden(true)
            caption("\(count) left", at: stock)
        }
    }

    func caption(_ label: String, at center: CGPoint) -> some View {
        Text(label)
            .font(.system(size: min(15, max(11, size * 0.33)), weight: .medium))
            .lineLimit(1).minimumScaleFactor(0.76).foregroundStyle(.white)
            .frame(width: size * 1.45)
            .position(x: center.x, y: center.y + size * 0.7 + 13)
    }

    @MainActor @ViewBuilder func pile(_ card: WireCard?, label: String = "Discard", paper: (WireCard, CGFloat) -> PitchPaper) -> some View {
        if let card {
            let top = paper(card, size)
            top.position(discard).accessibilityLabel("\(label), " + top.spokenName)
            caption(label, at: discard).accessibilityHidden(true)
        }
    }
}

struct PitchPeerExchange: Identifiable {
    let id: String
    let name: String
    let draws: Int
    let burns: Int
    var looked: Int = 0
}

struct PitchBackTrace: View {
    let peers: [PitchPeerExchange]
    let width: CGFloat
    let rowHeight: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            ForEach(peers) { entry in
                let keptNone = entry.draws == 0 && entry.burns == 0 && entry.looked > 0
                let summary = keptNone
                    ? " kept none"
                    : (entry.draws > 0 ? " drew \(entry.draws)" : "") + (entry.burns > 0 ? " burned \(entry.burns)" : "")
                let baseSize = min(19, max(13, width * 0.042))
                let entrySize = CGFloat(PlayerName.displayFontSize(for: entry.name, preferred: Double(baseSize)))
                let entryMinScale = CGFloat(PlayerName.minimumScaleFactor(for: entry.name, nominalSize: Double(entrySize)))
                HStack(spacing: min(10, width * 0.017)) {
                    Text(entry.name)
                        .font(.system(size: entrySize, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(entryMinScale)
                        .layoutPriority(1)
                    if keptNone {
                        Text("kept none").lineLimit(1).fixedSize()
                    } else {
                        if entry.draws > 0 {
                            tally("drew", entry.draws, total: entry.draws + entry.burns)
                        }
                        if entry.burns > 0 {
                            tally("burned", entry.burns, total: entry.draws + entry.burns)
                        }
                    }
                }
                .font(.system(size: baseSize, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: width, height: rowHeight)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(entry.name + summary)
            }
        }
        .allowsHitTesting(false)
    }

    private func tally(_ label: String, _ count: Int, total: Int) -> some View {
        let size = min(24, rowHeight * 0.57)
        let step = min(size * 0.72, width * 0.38 / CGFloat(max(1, total)))
        return HStack(spacing: 5) {
            Text(label).lineLimit(1).fixedSize()
            HStack(spacing: step - size) {
                ForEach(0..<count, id: \.self) { _ in
                    CardBackView(width: size)
                }
            }
        }
    }
}

struct PitchRestingExchange: View {
    let top: WireCard?
    let peers: [PitchPeerExchange]
    let stock: Int
    let piles: PitchPiles
    var discardLabel: String = "Discard"
    let paper: (WireCard, CGFloat) -> PitchPaper

    var body: some View {
        ZStack(alignment: .topLeading) {
            piles.deck(stock)
            piles.pile(top, label: discardLabel, paper: paper)
            if !peers.isEmpty {
                let rect = piles.remaining
                let height = min(42, rect.height / CGFloat(max(1, peers.count)))
                PitchBackTrace(peers: peers, width: rect.width, rowHeight: height)
                    .position(x: rect.midX, y: rect.midY)
            }
        }
        .allowsHitTesting(false)
    }
}

/// The motion belongs to one consecutive pair of snapshots from the same seat.
struct PitchOpeningCards: View {
    let opening: PitchOpening
    let current: PitchOpening.Position
    let peers: [PitchPeerExchange]
    let space: CGRect
    let piles: PitchPiles
    var discardLabel: String = "Discard"
    let handPosition: (String) -> CGPoint
    let paper: (WireCard, CGFloat, Bool) -> PitchPaper

    private var before: PitchOpening.Position { opening.before }
    private var deck: CGPoint { CGPoint(x: space.midX, y: space.midY) }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { tick in
            ZStack(alignment: .topLeading) {
                switch opening.kind {
                case .deal: deal(now: tick.date)
                case .exchange, .handoff, .pickup: exchange(now: tick.date)
                case .play, .burn: EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func deal(now: Date) -> some View {
        let width = max(24, min(68, space.height / 1.7))
        let fade = current.kitty == 0 ? opening.progress(now, 1.87, 2.25) : 0
        stock(width: width).position(deck).opacity(Double(1 - fade))
        ForEach(Array(current.hand.enumerated()), id: \.element.id) { index, card in
            let place = current.layout.center(index, count: current.hand.count)
            let dealIndex = current.drawOrder.firstIndex(of: card.id) ?? index
            let distance = opening.dealt(now, index: dealIndex, seat: current.table.seat)
            let size = current.layout.card
            let side = width + (size - width) * distance
            if distance > 0 {
                Group {
                    if distance < 0.4 {
                        CardBackView(width: size)
                    } else {
                        paper(card, size, false).inHand()
                    }
                }
                .scaleEffect(x: side / size * max(0.08, min(1, abs(distance - 0.4) * 5)), y: side / size)
                .position(deck.moved(to: place, by: distance, lift: 8))
            }
        }
    }

    private func stock(width: CGFloat) -> some View {
        ZStack {
            CardBackView(width: width).rotationEffect(.degrees(-6)).offset(x: -2, y: 2)
            CardBackView(width: width).rotationEffect(.degrees(2))
        }
    }

    private func pass(_ transfer: PitchKittyPass, travel: CGFloat) -> some View {
        let from = handPosition(transfer.from)
        let to = handPosition(transfer.to)
        let curve: CGFloat = abs(from.y - to.y) < 30 ? -min(75, space.height * 0.5) : 0
        return stock(width: min(44, piles.size))
            .position(from.moved(to: to, by: travel, lift: curve))
            .opacity(Double(min(1, (1 - travel) * 8)))
            .zIndex(48)
    }

    @ViewBuilder private func exchange(now: Date) -> some View {
        let piles = self.piles.drawing(opening, now: now)
        let initial = opening.kind == .exchange
        let tossed = opening.discarded(in: current)
        let sweep = initial ? opening.progress(now, 0.03, 0.96) : opening.progress(now, 0, 0.22)
        let exposed = opening.looksFinished(now)
        let turns = Array(current.kittyCards.dropFirst(before.kittyCards.count))
        let step = exposed < opening.looks ? opening.look(now, index: exposed) : 0
        let passed = turns.prefix(exposed)
        let kept = before.hand.filter { !tossed.contains($0) }
        let shown = Set(kept.map(\.id) + passed.map(\.id))
        let face = turns.indices.contains(exposed) ? turns[exposed] : nil
        let source = current.hand.filter { shown.contains($0.id) }
        let next = current.hand.filter { shown.contains($0.id) || face?.id == $0.id }
        let origin = current.layout.showing(source.count)
        let layout = current.layout.showing(next.count)
        let travel = min(1, max(0, (step - 0.24) / 0.53))
        let grow = min(1, max(0, (step - 0.77) / 0.22))
        let slide = travel * travel * (3 - 2 * travel)
        let missed = passed.last { !current.draws.contains($0.id) } ?? before.lastMiss
        let topPile = missed ?? (initial ? nil : before.initialDiscard)
        let remaining = current.kitty + opening.looks - exposed
        let handoff = opening.kind == .handoff ? opening.progress(now, 0, Double(PitchPace.handoff) / 1000) : 1
        if handoff < 1, let transfer = current.lastPass {
            pass(transfer, travel: handoff)
        }
        piles.deck(remaining - (step > 0.15 ? 1 : 0))
        if let topPile {
            piles.pile(topPile, label: discardLabel, paper: { paper($0, $1, true) })
        } else if !tossed.isEmpty {
            piles.caption(discardLabel, at: piles.discard).opacity(Double(opening.progress(now, 0.80, 1)))
        }
        if handoff == 1 && exposed == opening.looks && !peers.isEmpty {
            let area = piles.remaining
            PitchBackTrace(peers: peers, width: area.width, rowHeight: min(40, area.height / CGFloat(peers.count)))
                .position(x: area.midX, y: area.midY)
        }

        if missed == nil {
            ForEach(Array(tossed.enumerated()), id: \.element.id) { index, card in
                let offset = 0.23 * Double(index) / Double(max(1, tossed.count - 1))
                let shrink = opening.progress(now, offset, offset + 0.18)
                let distance = opening.progress(now, offset + 0.18, offset + 0.75)
                let originalIndex = before.hand.firstIndex(of: card) ?? index
                let point = before.layout.center(originalIndex, count: before.hand.count)
                paper(card, before.layout.card, false).inHand(shrink == 0 ? .resting : nil)
                    .scaleEffect(1 - shrink + shrink * piles.size / before.layout.card)
                    .position(piles.route(hand: point, top: current.layout.top, to: piles.discard, distance: distance))
                    .zIndex(distance > 0 ? 24 + Double(index) : Double(originalIndex))
            }
        }
        ForEach(Array(next.enumerated()), id: \.element.id) { index, card in
            let drawn = current.draws.contains(card.id)
            let destination = layout.center(index, count: next.count, drawn: drawn)
            if let prior = source.firstIndex(of: card) {
                let from = origin.center(prior, count: source.count, drawn: drawn)
                let point = from.moved(to: destination, by: slide)
                let oldIndex = before.hand.firstIndex(of: card) ?? 0
                let previous = before.hand.indices.contains(oldIndex) ? before.center(oldIndex) : point
                let width = before.layout.card + sweep * (layout.card - before.layout.card)
                paper(card, layout.card, false).inHand()
                    .scaleEffect(width / layout.card)
                    .position(previous.moved(to: point, by: sweep))
                    .zIndex(Double(sweep < 1 && initial ? oldIndex : index))
            }
        }
        if step > 0, exposed < opening.looks {
            if let face {
                let index = next.firstIndex(of: face)
                let destination = index.map { layout.center($0, count: next.count, drawn: true) } ?? piles.discard
                let lift: CGFloat = destination.x < piles.stock.x - piles.size ? -18 : 9
                let point = index == nil
                    ? piles.stock.moved(to: destination, by: min(1, step / 0.56), lift: lift)
                    : piles.route(hand: destination, top: current.layout.top, to: piles.stock, distance: 1 - slide)
                let width = index == nil ? piles.size : piles.size + (layout.card - piles.size) * grow
                Group {
                    if step < 0.12 { CardBackView(width: layout.card) }
                    else { paper(face, layout.card, index == nil) }
                }
                .scaleEffect(x: width / layout.card * max(0.06, min(1, abs(step - 0.12) * 8.4)), y: width / layout.card)
                .position(point)
                .zIndex(grow > 0.88 && index != nil ? Double(index ?? 0) : 42)
            } else {
                // Another seat owns this turn. Even a miss stays face down.
                CardBackView(width: piles.size)
                    .position(piles.stock.moved(to: CGPoint(x: piles.stock.x, y: space.minY), by: step))
                    .opacity(Double(1 - step))
            }
        }
    }
}

/// The stack owns each arriving card from its hand all the way to the pile.
struct PitchPlayStack: View {
    let play: PitchTrickPlayWire
    let paper: (WireCard, CGFloat, Bool) -> PitchPaper
    let opening: PitchOpening?
    let source: CGPoint
    let width: CGFloat
    let tuck: CGFloat
    let center: CGPoint
    let angle: Angle
    let won: Bool
    let gathered: Bool
    let scale: CGFloat
    var hand: PitchOpening.Position?

    var body: some View {
        if let opening, opening.play == play {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { tick in
                stack(opening, now: tick.date)
            }
        } else {
            stack(nil, now: .distantPast)
        }
    }

    private func stack(_ move: PitchOpening?, now: Date) -> some View {
        ZStack {
            if let move, let hand, play.seat == hand.table.seat {
                // The burn order can be the reverse of the hand order. Until
                // departure, keep each card in its original layer and slot.
                ForEach(Array(move.before.hand.enumerated()), id: \.element.id) { index, card in
                    let waiting = play.burnedCards.firstIndex(of: card).map { move.flight(now, burn: $0) == 0 } ?? false
                    let point = waiting ? move.before.center(index) : move.retained(index, in: hand, at: now)
                    if let point {
                        paper(card, hand.layout.card, false).inHand()
                            .position(point)
                            .zIndex(Double(index - move.before.hand.count))
                    }
                }
            }
            ForEach(Array(play.burnedCards.enumerated()), id: \.element.id) { i, card in
                let distance = move?.flight(now, burn: i) ?? 1
                if distance > 0 {
                    face(card, index: i, move: move, distance: distance)
                }
            }
            face(play.card, index: nil, move: move, distance: move?.flight(now) ?? 1)
        }
    }

    private func face(_ card: WireCard, index: Int?, move: PitchOpening?, distance: CGFloat) -> some View {
        let local = move?.before.table.seat == play.seat
        let from = move?.origin(of: card, from: source) ?? source
        let start = local ? move?.before.layout.card ?? width : move?.before.back ?? width
        let under = index != nil
        let end = under ? width * 0.73 : width
        let order = CGFloat(play.burnedCards.count - (index ?? 0))
        let dx = under && !gathered ? order * tuck + (width - end) / 2 : 0
        let target = CGPoint(x: center.x - dx, y: center.y)
        let point = from.moved(to: target, by: distance, lift: under ? 20 : 8)
        let size = start + (end - start) * distance
        let slot = move?.before.hand.firstIndex(of: card)
        let depth: Double
        if let move, let slot, local, move.swipe?.card != card.id, distance < 1,
           point.y + size * 0.7 > move.before.layout.top - PitchHandPlaces.drawLift(move.before.layout.card) {
            depth = Double(slot - move.before.hand.count)
        } else {
            depth = 0
        }
        let stroke: Color = won && !under ? CardHandTone.feltMint : .clear
        let rotation = angle + Angle.degrees(under && !gathered ? -2 : 0)
        return paper(card, width, !local || distance > 0.5)
            .overlay {
                if under {
                    RoundedRectangle(cornerRadius: width * 0.08, style: .continuous)
                        .fill(Color(red: 0.06, green: 0.14, blue: 0.12).opacity(0.37))
                        .allowsHitTesting(false)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: width * 0.08).stroke(stroke, lineWidth: 3))
            .scaleEffect(scale * size / width)
            .rotationEffect(rotation * distance)
            .position(point)
            .opacity(under && gathered ? 0 : 1)
            .zIndex(depth)
    }
}
