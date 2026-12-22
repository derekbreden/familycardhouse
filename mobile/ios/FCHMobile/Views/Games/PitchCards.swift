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
        let value = paper.card.joker != nil && paper.equalJokers ? "Joker" : paper.card.shortLabel
        let showTab = selected && interactive && !isSwipingUp
        let marked = showTab || (interactive && isSwipingUp && -dragOffset > 44)
        let left = paper.prefs.handedness == .left
        let tabRadius = min(8, radius)

        let cardContent = VStack(alignment: left ? .trailing : .leading, spacing: -2) {
            if showTab {
                Text("\(verb) \(value)")
                    .font(.system(size: min(21, width * 0.17), weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.56)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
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
    let caption: CGFloat

    private var cameraOff: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.16, green: 0.24, blue: 0.21), Color(red: 0.08, green: 0.12, blue: 0.11)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: video == .liveOffline ? "wifi.slash" : video == .liveExternalCall ? "phone.fill" : "video.slash")
                .font(.system(size: min(32, height * 0.31), weight: .medium)).foregroundStyle(.white.opacity(0.7))
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        let narrow = width < 102
        VStack(spacing: 0) {
            TableCameraFeedView(seatID: seat, isSelf: isSelf, videoState: video) {
                cameraOff
            }
            .frame(width: width, height: height)
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.22)))
            Group {
                if let turn {
                    let turnSize = max(10, min(width * (narrow ? 0.16 : 0.138), caption * (narrow ? 0.44 : 0.54)))
                    PitchTurn(label: turn, size: turnSize, wraps: narrow)
                } else {
                    Text(name)
                        .font(.system(size: max(10.5, min(21, width * 0.16)), weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .foregroundStyle(.white)
                }
            }
            .frame(width: width, height: caption)
        }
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
                .lineLimit(wraps ? 2 : 1).minimumScaleFactor(0.75)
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
    @State private var landed = false

    var body: some View {
        let from = landed ? nil : origin
        paper
            .scaleEffect((from?.1 ?? paper.width) / paper.width)
            .rotationEffect(.degrees(from == nil ? degrees : 0))
            .position(from?.0 ?? center)
            .allowsHitTesting(false)
            .onAppear {
                if origin != nil {
                    withAnimation(.easeInOut(duration: 0.56)) { landed = true }
                }
            }
    }
}
