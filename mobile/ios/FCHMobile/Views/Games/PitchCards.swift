import SwiftUI
import FCHMobileCore

enum PitchPace {
    static let land = 1500
    static let read = 2850
    static let sweep = 700
    static let linger = 6000
    static let nextLead = land + read + sweep + linger
}

/// Thin Pitch wrapper over the shared `CardPaperView` surface.
struct PitchPaper: View {
    let card: WireCard
    let prefs: PersonalPrefs
    let equalJokers: Bool
    let width: CGFloat
    var onTable = false

    var body: some View {
        let left = !onTable && prefs.handedness == .left
        CardPaperView(
            face: card.toPitchCard(),
            prefs: prefs,
            equalJokers: equalJokers,
            stock: onTable ? .ivory : .warm,
            cornerRadius: width * 0.08,
            mirrorIndexRight: left,
            reserveTopEdge: !onTable,
            paperShadowColor: .black.opacity(0.24),
            paperShadowRadius: 4,
            paperShadowY: 3
        )
        .frame(width: width, height: width * 1.4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenName)
    }

    var spokenName: String {
        if let suit = card.suit, let rank = card.rank { return "\(rank.rawValue) of \(suit.rawValue)" }
        return equalJokers ? "Joker" : (card.joker == .high ? "High joker" : "Low joker")
    }
}

extension PitchPaper {
    func inHand(_ tone: PitchHandTone? = .resting, marked: Bool = false) -> some View {
        cardHandTone(tone, width: width, radius: width * 0.08, marked: marked)
    }
}

struct PitchReviewStack: View {
    let play: PitchTrickPlayWire
    let won: Bool
    let prefs: PersonalPrefs
    let equalJokers: Bool
    let width: CGFloat

    static func span(_ play: PitchTrickPlayWire) -> CGFloat {
        1 + CGFloat(play.burnedCards.count) * PitchTrickPlaces.tuckFraction
    }

    private func paper(_ card: WireCard, _ size: CGFloat, _ onTable: Bool) -> PitchPaper {
        PitchPaper(card: card, prefs: prefs, equalJokers: equalJokers, width: size, onTable: onTable)
    }

    var body: some View {
        let full = Self.span(play) * width
        let center = CGPoint(x: full - width / 2, y: width * 0.7)
        let value = paper(play.card, width, true).spokenName
        let under = play.burnedCards.map { paper($0, width, true).spokenName }
        let spoken = value + (under.isEmpty ? "" : ", burned " + under.joined(separator: ", "))
        PitchPlayStack(play: play, paper: paper, opening: nil, source: .zero, width: width,
                       tuck: PitchTrickPlaces.tuckFraction * width, center: center, angle: .zero,
                       won: won, gathered: false, scale: 1)
            .frame(width: full, height: width * 1.4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
    }
}

struct PitchHeldCard: View {
    let paper: PitchPaper
    let selected: Bool
    let tone: PitchHandTone
    var showOnly = false
    var isLocked = false
    let labelHeight: CGFloat
    let span: CGFloat
    let tracking: (Bool) -> Void
    let select: () -> Void
    var onInertTap: (() -> Void)? = nil
    let heldOffset: CGFloat
    let play: (CGFloat) -> Void

    @GestureState private var isGestureActive = false
    @State private var dragOffset: CGFloat = 0
    @State private var isSwipingUp = false

    private func isUpwardSwipe(_ translation: CGSize) -> Bool {
        -translation.height > abs(translation.width) * 1.15 && translation.height < -14
    }

    private func upright(_ translation: CGSize) -> Bool {
        -translation.height > max(44, abs(translation.width) * 1.15)
    }

    var body: some View {
        let width = paper.width
        let height = width * 1.4
        let radius = width * 0.08
        let playable = tone == .choice
        let interactive = playable && !isLocked
        let verb = showOnly ? "Show" : "Play"
        let showTab = selected && interactive && !isSwipingUp
        let marked = showTab || (interactive && isSwipingUp && -dragOffset > 44)
        let left = paper.prefs.handedness == .left
        let tabRadius = min(8, radius)
        let baseTabFont = min(21, width * 0.17)
        let estEm: CGFloat = paper.card.joker != nil ? (paper.equalJokers ? 5.6 : 7.0) : (paper.card.rank == .ten ? 5.0 : 4.5)
        let tabFont = min(baseTabFont, max(10.5, (span - 8) / estEm))

        let cardContent = VStack(alignment: left ? .trailing : .leading, spacing: -2) {
            if showTab {
                CardActionLabel(
                    verb: verb,
                    card: paper.card,
                    equalJokers: paper.equalJokers,
                    fontSize: tabFont,
                    weight: .bold,
                    suitSpacing: tabFont < 12 ? 1.5 : 1.75,
                    verbColor: .white
                )
                .minimumScaleFactor(0.70)
                .foregroundStyle(.white)
                .padding(.horizontal, span < 56 ? 3 : 4)
                .frame(width: span, height: labelHeight)
                .background(
                    UnevenRoundedRectangle(
                        topLeadingRadius: tabRadius,
                        bottomLeadingRadius: 0,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: tabRadius,
                        style: .continuous
                    )
                    .fill(PitchHandTone.blue)
                )
            }
            paper.inHand(tone, marked: marked)
                .overlay {
                    if marked {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(PitchHandTone.blue, lineWidth: 3)
                            .allowsHitTesting(false)
                    }
                }
        }

        Group {
            if interactive {
                Button(action: { selected ? play(0) : select() }) {
                    cardContent
                        .contentShape(
                            CardWithTabShape(
                                cardWidth: width,
                                cardHeight: height,
                                tabWidth: showTab ? span : 0,
                                tabHeight: showTab ? labelHeight : 0,
                                alignTrailing: left
                            )
                        )
                }
                .buttonStyle(DirectTableButtonStyle())
                .accessibilityLabel((selected ? verb + " " : "Select ") + paper.spokenName)
                .highPriorityGesture(
                    DragGesture(minimumDistance: 12, coordinateSpace: .global)
                        .updating($isGestureActive) { _, active, _ in active = true }
                        .onChanged { value in
                            let t = value.translation
                            if isUpwardSwipe(t) {
                                if !isSwipingUp {
                                    isSwipingUp = true
                                    tracking(true)
                                }
                                dragOffset = t.height
                            } else if isSwipingUp {
                                if t.height < -6 && -t.height > abs(t.width) * 0.85 {
                                    dragOffset = t.height
                                } else {
                                    isSwipingUp = false
                                    tracking(false)
                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                                        dragOffset = 0
                                    }
                                }
                            }
                        }
                        .onEnded { value in
                            let committed = isSwipingUp && upright(value.translation)
                            isSwipingUp = false
                            tracking(false)
                            if committed {
                                dragOffset = 0
                                play(value.translation.height)
                            } else {
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                                    dragOffset = 0
                                }
                            }
                        }
                )
                .onChange(of: isGestureActive) { _, active in
                    if !active && (isSwipingUp || dragOffset != 0) {
                        isSwipingUp = false
                        tracking(false)
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            dragOffset = 0
                        }
                    }
                }
                .offset(y: min(heldOffset, dragOffset))
                .frame(width: width, height: height, alignment: .bottom)
            } else {
                cardContent
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if !isLocked {
                            onInertTap?()
                        }
                    }
                    .accessibilityLabel(paper.spokenName)
                    .offset(y: heldOffset)
                    .frame(width: width, height: height, alignment: .bottom)
            }
        }
        .onChange(of: interactive) { _, canAct in
            if !canAct && (isSwipingUp || dragOffset != 0) {
                isSwipingUp = false
                dragOffset = 0
                tracking(false)
            }
        }
    }
}

struct PitchCamera: View {
    let name: String
    let seat: String
    let isSelf: Bool
    let video: SeatVideoState
    let turn: String?
    let width: CGFloat
    let height: CGFloat
    var dockOut: Bool = false
    var dockCount: Int = 0
    var dockSummary: PitchSeatExchangeSummaryWire? = nil
    var dockOpening: PitchOpening? = nil
    var dockFromStock: CGSize = .zero
    var useDock: Bool = false
    var score: Int? = nil
    var scorePulse: ParlorScorePulse = .none
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var frameHighlight: Color? {
        switch scorePulse {
        case .up:     return ParlorMedallionPalette.pulseGold.opacity(0.85)
        case .down:   return Color(red: 214 / 255, green: 61 / 255, blue: 56 / 255).opacity(0.92)
        case .winner: return Color(red: 248 / 255, green: 203 / 255, blue: 97 / 255).opacity(0.75)
        case .none:   return nil
        }
    }

    var body: some View {
        let showDockCards = useDock && !isSelf && (dockOut || dockCount > 0 || dockOpening != nil)
        let narrow = width < 102
        let scoreInDock = score != nil && (showDockCards || width >= 118)
        let scoreInCorner = score != nil && !scoreInDock
        let preferred: CGFloat = showDockCards ? 16 : max(10.5, min(21, width * 0.16))
        let floor = CGFloat(PlayerName.fontSize(for: name))
        let effective = CGFloat(PlayerName.displayFontSize(for: name, preferred: Double(preferred)))
        let minScale = CGFloat(PlayerName.minimumScaleFactor(for: name, nominalSize: Double(effective)))
        let fullWidthDock = (showDockCards && (turn != nil || scoreInDock)) || (scoreInDock && width < 186)
        let compactDockBadge = width < 246
        let scoreReserve: CGFloat = scoreInDock ? (compactDockBadge ? 30 : 36) : 0
        let innerDockWidth = max(48, width - (fullWidthDock ? 14 : 16))
        let dockTurnSize: CGFloat = width < 250 ? min(effective, 14) : effective
        let dockTurnMinScale: CGFloat = width < 250 ? 0.76 : 0.88
        TableCamera(seatID: seat, isSelf: isSelf, videoState: video,
                    width: width, height: height, typeSize: preferred, playerName: name,
                    highlight: frameHighlight,
                    fullWidthDock: fullWidthDock, docked: showDockCards) {
            if showDockCards {
                HStack(alignment: .bottom, spacing: width < 246 ? 4 : 5) {
                    Group {
                        if let turn {
                            PitchTurn(label: turn, size: dockTurnSize, wraps: false, minScale: dockTurnMinScale)
                        } else {
                            Text(name)
                                .font(.system(size: effective, weight: .semibold))
                                .minimumScaleFactor(minScale)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .layoutPriority(1)
                    .frame(minHeight: 30)
                    if turn != nil || scoreInDock {
                        Spacer(minLength: 2)
                    }
                    if dockOut {
                        HStack(spacing: 5) {
                            Rectangle()
                                .fill(.white.opacity(0.24))
                                .frame(width: 1, height: 13)
                            Text("Out")
                                .font(.system(size: 12, weight: .medium, design: .serif).italic())
                                .foregroundStyle(.white.opacity(0.84))
                        }
                        .frame(minHeight: 30)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(name) is out, 0 cards left")
                    } else if dockCount > 0 || dockOpening != nil {
                        let cardW: CGFloat = turn != nil ? (width < 246 ? 15 : 18) : (scoreInDock && width < 250 ? 19 : 23)
                        let nameBudget: CGFloat = turn != nil
                            ? min(innerDockWidth * 0.50, 120)
                            : min(innerDockWidth * 0.38, 82)
                        let maxFanW: CGFloat = max(cardW + 4, innerDockWidth - nameBudget - scoreReserve - 12)
                        let idealW = round(cardW + CGFloat(max(0, dockCount - 1)) * (dockCount > 6 ? 9.5 : 11.5))
                        let fanW = min(maxFanW, max(cardW + 4, idealW))
                        PitchBacks(seat: seat, name: name, count: dockCount, summary: dockSummary,
                                   opening: dockOpening, width: fanW, back: cardW, fromStock: dockFromStock,
                                   docked: true)
                    }
                    if let score, scoreInDock {
                        ParlorChairScoreBadge(score: score, pulse: scorePulse, compact: compactDockBadge)
                            .padding(.bottom, 3)
                            .layoutPriority(2)
                    }
                }
                .animation(ParlorMotion.cardToss(duration: 0.34, reduceMotion: reduceMotion), value: dockCount)
                .animation(ParlorMotion.cardToss(duration: 0.24, reduceMotion: reduceMotion), value: turn != nil)
            } else if let score, scoreInDock {
                HStack(alignment: .center, spacing: 4) {
                    if let turn {
                        let compactTurn = width < 148
                        let turnPreferred = max(10, min(width * (narrow ? 0.16 : (compactTurn ? 0.105 : 0.125)), compactTurn ? 12.5 : 16.5))
                        let turnSize = max(floor, turnPreferred)
                        PitchTurn(label: turn, size: turnSize, wraps: narrow || compactTurn, minScale: min(0.84, floor / turnSize))
                    } else {
                        Text(name)
                            .font(.system(size: effective, weight: .semibold))
                            .minimumScaleFactor(minScale)
                    }
                    Spacer(minLength: 2)
                    ParlorChairScoreBadge(score: score, pulse: scorePulse, compact: width < 164)
                        .layoutPriority(1)
                }
            } else if let turn {
                let turnPreferred = max(10, min(width * (narrow ? 0.16 : 0.138), narrow ? 12 : 19))
                let turnSize = max(floor, turnPreferred)
                PitchTurn(label: turn, size: turnSize, wraps: narrow, minScale: floor / turnSize)
            } else {
                Text(name)
                    .font(.system(size: effective, weight: .semibold))
                    .minimumScaleFactor(minScale)
            }
        }
        .overlay(alignment: .topTrailing) {
            if let score, scoreInCorner {
                ParlorChairScoreBadge(score: score, pulse: scorePulse, compact: true)
                    .padding(3)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityValue(score.map { "Score \($0)" } ?? "")
    }
}

struct ParlorChairScoreBadge: View {
    let score: Int
    var pulse: ParlorScorePulse = .none
    var compact: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var bgStyle: AnyShapeStyle {
        switch pulse {
        case .up:
            return AnyShapeStyle(ParlorMedallionPalette.pulseGold)
        case .down:
            return AnyShapeStyle(Color(red: 214 / 255, green: 61 / 255, blue: 56 / 255))
        case .winner:
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        Color(red: 248 / 255, green: 203 / 255, blue: 97 / 255),
                        Color(red: 223 / 255, green: 160 / 255, blue: 44 / 255),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        case .none:
            return AnyShapeStyle(Color(red: 8 / 255, green: 22 / 255, blue: 16 / 255).opacity(0.88))
        }
    }

    private var inkColor: Color {
        switch pulse {
        case .up, .winner: return Color(red: 25 / 255, green: 18 / 255, blue: 6 / 255)
        case .down:        return Color(red: 1, green: 248 / 255, blue: 246 / 255)
        case .none:        return Color(red: 239 / 255, green: 231 / 255, blue: 214 / 255)
        }
    }

    private var borderColor: Color {
        switch pulse {
        case .up:     return Color(red: 1, green: 226 / 255, blue: 153 / 255)
        case .down:   return Color(red: 1, green: 156 / 255, blue: 150 / 255)
        case .winner: return Color(red: 1, green: 242 / 255, blue: 198 / 255)
        case .none:   return Color(red: 245 / 255, green: 239 / 255, blue: 228 / 255).opacity(0.24)
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        let pulsed = pulse == .up || pulse == .down
        Text("\(score)")
            .font(.system(size: compact ? 10.5 : 11.5, weight: .bold).monospacedDigit())
            .foregroundStyle(inkColor)
            .padding(.horizontal, compact ? 4.5 : 5.5)
            .padding(.vertical, compact ? 2 : 2.5)
            .frame(minWidth: compact ? 21 : 25)
            .background(bgStyle, in: shape)
            .overlay(shape.strokeBorder(borderColor, lineWidth: 1))
            .shadow(
                color: pulse == .winner ? ParlorMedallionPalette.pulseGold.opacity(0.45) : .clear,
                radius: pulse == .winner ? 6 : 0
            )
            .scaleEffect(pulsed && !reduceMotion ? 1.22 : 1.0)
            .animation(ParlorMotion.weightedVerdict(duration: 0.30, reduceMotion: reduceMotion), value: pulse)
            .fixedSize()
    }
}

extension EnvironmentValues {
    @Entry var pitchTurnSpot: Namespace.ID? = nil
}

struct PitchTurn: View {
    @Environment(\.pitchTurnSpot) private var turnSpot
    let label: String
    let size: CGFloat
    var wraps = false
    var minScale: CGFloat = 0.75

    private var marker: some View {
        let dot = max(6, size * (wraps ? 0.58 : 0.65))
        return Circle()
            .fill(Color(red: 1, green: 0.77, blue: 0.29))
            .overlay(Circle().strokeBorder(.white.opacity(0.45), lineWidth: 1))
            .frame(width: dot, height: dot)
            .accessibilityHidden(true)
    }

    var body: some View {
        HStack(spacing: max(3, size * (wraps ? 0.30 : 0.38))) {
            if let turnSpot {
                marker.matchedGeometryEffect(id: "turn", in: turnSpot, properties: .position)
            } else {
                marker
            }
            Text(label)
                .font(.system(size: max(10, size), weight: .bold))
                .lineLimit(wraps ? 2 : 1).minimumScaleFactor(minScale)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(Color(red: 1, green: 0.84, blue: 0.52))
                .transition(.identity)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A card can be shown without entering the trick, then leave with the rest
/// of the same hand. A restored table already has it at its destination.
struct PitchFaceUpCard: View {
    let paper: PitchPaper
    let origin: (CGPoint, CGFloat)?
    let center: CGPoint
    let degrees: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var landed = false

    var body: some View {
        let from = landed || reduceMotion ? nil : origin
        paper
            .scaleEffect((from?.1 ?? paper.width) / paper.width)
            .rotationEffect(.degrees(from == nil ? degrees : 0))
            .position(from?.0 ?? center)
            .allowsHitTesting(false)
            .onAppear {
                if origin != nil {
                    withAnimation(ParlorMotion.cardToss(duration: 0.72, reduceMotion: reduceMotion)) { landed = true }
                }
            }
    }
}
