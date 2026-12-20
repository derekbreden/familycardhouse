import Foundation

/// Four classic deck back styles mixed together in a Rolling Green Shuffle wash.
public enum DeckBackStyle: Int, CaseIterable, Codable, Equatable, Hashable, Sendable {
    case burgundy = 0
    case midnight = 1
    case pine = 2
    case ochre = 3
}

/// One physical playing card resting inside the circular Rolling Green Shuffle arena.
/// Coordinates are normalized to `[-1, 1]` around the arena center so physics stays resolution-independent.
public struct WashCard: Identifiable, Equatable, Sendable {
    public let id: Int
    public let card: PitchCard
    public let backStyle: DeckBackStyle
    public var x: Double
    public var y: Double
    public var vx: Double
    public var vy: Double
    public var angleDegrees: Double
    public var angularVelocity: Double
    public var faceUp: Bool
    public var zOrder: Int

    public init(
        id: Int,
        card: PitchCard,
        backStyle: DeckBackStyle,
        x: Double,
        y: Double,
        vx: Double = 0,
        vy: Double = 0,
        angleDegrees: Double,
        angularVelocity: Double = 0,
        faceUp: Bool = false,
        zOrder: Int
    ) {
        self.id = id
        self.card = card
        self.backStyle = backStyle
        self.x = x
        self.y = y
        self.vx = vx
        self.vy = vy
        self.angleDegrees = angleDegrees
        self.angularVelocity = angularVelocity
        self.faceUp = faceUp
        self.zOrder = zOrder
    }
}

/// Resolution-independent touch physics engine for Rolling Green Shuffle.
/// Supports swirling cards with finger drags, smooth momentum decay, circular rail containment,
/// flipping individual cards face-up, quick wash swirls, and gathering back into a center stack.
public struct RollingGreenState: Equatable, Sendable {
    public var cards: [WashCard]
    public var nextZOrder: Int
    public var washCount: Int

    public static let arenaRadius: Double = 0.84

    public init(cards: [WashCard], nextZOrder: Int, washCount: Int = 0) {
        self.cards = cards
        self.nextZOrder = nextZOrder
        self.washCount = washCount
    }

    /// Creates a tactile 44-card 4-deck circular wash ready for immediate finger swirling.
    public static func initial(count: Int = 44, seed: UInt64 = 2026_1219) -> RollingGreenState {
        var rng = SplitMix64(seed: seed)
        let full = PitchCard.full54Deck
        var items: [WashCard] = []
        items.reserveCapacity(count)

        for idx in 0..<count {
            let deckIndex = idx % DeckBackStyle.allCases.count
            let back = DeckBackStyle(rawValue: deckIndex) ?? .burgundy
            let card = full[(idx * 7 + deckIndex * 11) % full.count]
            // Golden-angle spiral distribution with gentle organic jitter inside the circular felt.
            let t = Double(idx + 1) / Double(count + 1)
            let radius = sqrt(t) * 0.68 + (rng.nextUnitDouble() - 0.5) * 0.08
            let theta = Double(idx) * 2.3999632 + (rng.nextUnitDouble() - 0.5) * 0.45
            let x = max(-arenaRadius, min(arenaRadius, cos(theta) * radius))
            let y = max(-arenaRadius, min(arenaRadius, sin(theta) * radius))
            let angle = (rng.nextUnitDouble() - 0.5) * 360.0
            items.append(WashCard(
                id: idx,
                card: card,
                backStyle: back,
                x: x,
                y: y,
                angleDegrees: angle,
                faceUp: false,
                zOrder: idx
            ))
        }
        return RollingGreenState(cards: items, nextZOrder: count, washCount: 0)
    }

    public var faceUpCount: Int {
        cards.filter(\.faceUp).count
    }

    /// Applies a finger drag impulse at normalized point `(px, py)` with velocity `(dx, dy)`.
    /// Returns how many cards were brushed (useful for subtle haptic ticks).
    @discardableResult
    public mutating func applyPush(px: Double, py: Double, dx: Double, dy: Double, radius: Double = 0.36) -> Int {
        let speed = hypot(dx, dy)
        guard speed > 0.0005 else { return 0 }
        let clampedDx = max(-0.45, min(0.45, dx))
        let clampedDy = max(-0.45, min(0.45, dy))
        var touched = 0

        for idx in cards.indices {
            let ox = cards[idx].x - px
            let oy = cards[idx].y - py
            let dist = hypot(ox, oy)
            guard dist < radius else { continue }
            touched += 1
            let falloff = pow(1.0 - dist / radius, 1.35)
            // Direct push along finger motion plus slight outward spread.
            let nx = dist > 0.001 ? ox / dist : 0
            let ny = dist > 0.001 ? oy / dist : 0
            cards[idx].vx += clampedDx * (1.25 * falloff) + nx * (speed * 0.22 * falloff)
            cards[idx].vy += clampedDy * (1.25 * falloff) + ny * (speed * 0.22 * falloff)
            // Cross product creates authentic card spin when pushed off-center!
            let torque = (ox * clampedDy - oy * clampedDx) * 420.0 * falloff
            cards[idx].angularVelocity += torque
            cards[idx].zOrder = nextZOrder
            nextZOrder += 1
        }
        return touched
    }

    /// Steps physics forward by `dt` seconds with smooth felt friction & circular rail bounce.
    /// Returns `true` if any cards are still moving.
    @discardableResult
    public mutating func step(dt: Double) -> Bool {
        let clampedDt = max(0.001, min(0.05, dt))
        let linearDamping = pow(0.045, clampedDt)
        let angularDamping = pow(0.03, clampedDt)
        var anyMoving = false

        for idx in cards.indices {
            let speed = hypot(cards[idx].vx, cards[idx].vy)
            let angSpeed = abs(cards[idx].angularVelocity)
            if speed < 0.004 && angSpeed < 1.0 {
                cards[idx].vx = 0
                cards[idx].vy = 0
                cards[idx].angularVelocity = 0
                continue
            }

            anyMoving = true
            cards[idx].x += cards[idx].vx * clampedDt * 6.0
            cards[idx].y += cards[idx].vy * clampedDt * 6.0
            cards[idx].angleDegrees += cards[idx].angularVelocity * clampedDt

            // Circular felt rail containment with soft cushion bounce.
            let r = hypot(cards[idx].x, cards[idx].y)
            if r > Self.arenaRadius && r > 0.0001 {
                let nx = cards[idx].x / r
                let ny = cards[idx].y / r
                cards[idx].x = nx * Self.arenaRadius
                cards[idx].y = ny * Self.arenaRadius
                let radialDot = cards[idx].vx * nx + cards[idx].vy * ny
                if radialDot > 0 {
                    cards[idx].vx -= 1.55 * radialDot * nx
                    cards[idx].vy -= 1.55 * radialDot * ny
                }
            }

            cards[idx].vx *= linearDamping
            cards[idx].vy *= linearDamping
            cards[idx].angularVelocity *= angularDamping
        }
        return anyMoving
    }

    /// Gives the whole circle an authentic communal two-hand swirl.
    public mutating func quickWash(seed: UInt64) {
        var rng = SplitMix64(seed: seed ^ UInt64(washCount &+ 1))
        washCount += 1
        let direction: Double = (washCount % 2 == 0) ? 1.0 : -1.0
        for idx in cards.indices {
            let x = cards[idx].x
            let y = cards[idx].y
            let r = max(0.08, hypot(x, y))
            let tx = -y / r * direction
            let ty = x / r * direction
            let swirl = 0.24 + rng.nextUnitDouble() * 0.24
            let radial = (rng.nextUnitDouble() - 0.52) * 0.22
            cards[idx].vx = tx * swirl + (x / r) * radial
            cards[idx].vy = ty * swirl + (y / r) * radial
            cards[idx].angularVelocity = (rng.nextUnitDouble() - 0.5) * 340.0
            cards[idx].faceUp = false
            cards[idx].zOrder = nextZOrder
            nextZOrder += 1
        }
    }

    /// Sweeps every card smoothly into a tight face-down center stack.
    public mutating func gatherIntoStack() {
        for idx in cards.indices {
            let jitter = Double((idx % 7) - 3) * 0.004
            cards[idx].x = jitter
            cards[idx].y = Double((idx % 5) - 2) * 0.004
            cards[idx].vx = 0
            cards[idx].vy = 0
            cards[idx].angleDegrees = Double((idx % 9) - 4) * 1.4
            cards[idx].angularVelocity = 0
            cards[idx].faceUp = false
            cards[idx].zOrder = idx
        }
        nextZOrder = cards.count
    }

    /// Flips a specific card and raises it to the top of the table.
    public mutating func toggleFlip(cardID: Int) {
        guard let idx = cards.firstIndex(where: { $0.id == cardID }) else { return }
        cards[idx].faceUp.toggle()
        cards[idx].zOrder = nextZOrder
        nextZOrder += 1
    }
}
