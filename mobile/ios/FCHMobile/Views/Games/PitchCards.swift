import SwiftUI
import FCHMobileCore

enum PitchPace {
    static let land = 1500
    static let read = 2850
    static let sweep = 700
    static let linger = 6000
    static let nextLead = land + read + sweep + linger
}

struct PitchPaper: View {
    let card: WireCard
    let prefs: PersonalPrefs
    let equalJokers: Bool
    let width: CGFloat
    var onTable = false
    var body: some View {
        let sheet = RoundedRectangle(cornerRadius: width * 0.08, style: .continuous)
        let left = !onTable && prefs.handedness == .left
        ZStack(alignment: left ? .trailing : .leading) {
            Group {
                if onTable {
                    sheet.fill(LinearGradient(colors: [Color(red: 1, green: 0.996, blue: 0.969),
                                                        Color(red: 0.965, green: 0.93, blue: 0.86)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                } else {
                    sheet.fill(PitchHandTone.stock)
                }
            }
            .shadow(color: .black.opacity(0.24), radius: 4, y: 3)
            PlayingCardPrint(face: card.toPitchCard(), prefs: prefs, equalJokers: equalJokers,
                             mirror: left, reserveEdge: !onTable)
        }
        .frame(width: width, height: width * 1.4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenName)
    }

    var spokenName: String {
        if let suit = card.suit, let rank = card.rank { return "\(rank.rawValue) of \(suit.rawValue)" }
        return equalJokers ? "Joker" : (card.joker == .high ? "High joker" : "Low joker")
    }
}

enum PitchHandTone {
    case resting, choice

    static let stock = Color(red: 1, green: 249 / 255, blue: 233 / 255)
    static let blue = Color(red: 16 / 255, green: 91 / 255, blue: 198 / 255)

    init(_ id: UInt32, choices: Set<UInt32>, setAside: Bool = false) {
        self = !setAside && choices.contains(id) ? .choice : .resting
    }
}

struct PitchHandPaper: ViewModifier {
    let tone: PitchHandTone?
    let width: CGFloat
    let radius: CGFloat
    var marked = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if let tone {
            let ready = tone == .choice
            let edge = min(8, max(5, width * 0.05))
            let sheet = RoundedRectangle(cornerRadius: radius, style: .continuous)
            content
                .saturation(ready ? 1 : 0.94)
                .brightness(ready ? 0.022 : 0)
                .overlay {
                    sheet.fill(.black.opacity(ready ? 0 : 0.145))
                        .allowsHitTesting(false)
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: tone)
                .overlay {
                    if ready && !marked {
                        VStack(spacing: 0) {
                            Color(red: 154 / 255, green: 197 / 255, blue: 253 / 255).frame(height: 1)
                            PitchHandTone.blue.frame(height: edge - 1)
                            Spacer(minLength: 0)
                        }
                        .clipShape(sheet)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
        } else {
            content
        }
    }
}

extension PitchPaper {
    func inHand(_ tone: PitchHandTone? = .resting, marked: Bool = false) -> some View {
        modifier(PitchHandPaper(tone: tone, width: width, radius: width * 0.08, marked: marked))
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
    let labelHeight: CGFloat
    let span: CGFloat
    let tracking: (Bool) -> Void
    let select: () -> Void
    let heldOffset: CGFloat
    let play: (CGFloat) -> Void
    @GestureState private var movement = CGSize.zero

    private func upright(_ translation: CGSize) -> Bool {
        -translation.height > max(44, abs(translation.width))
    }

    var body: some View {
        let width = paper.width
        let playable = tone == .choice
        let value = paper.card.joker != nil && paper.equalJokers ? "Joker" : paper.card.shortLabel
        let marked = selected || upright(movement)
        let left = paper.prefs.handedness == .left
        Button(action: { if playable { selected ? play(0) : select() } }) {
            VStack(alignment: left ? .trailing : .leading, spacing: 0) {
                if selected {
                    Text("Play \(value)")
                        .font(.system(size: min(21, width * 0.17), weight: .bold))
                        .lineLimit(1).minimumScaleFactor(0.56)
                        .foregroundStyle(.white)
                        .frame(width: span, height: labelHeight)
                }
                paper.inHand(tone, marked: marked)
            }
            .background {
                if marked {
                    RoundedRectangle(cornerRadius: width * 0.08 + 3)
                        .fill(PitchHandTone.blue)
                        .padding(-3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel((playable ? (selected ? "Play " : "Select ") : "") + paper.spokenName)
        .highPriorityGesture(DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($movement) { drag, value, _ in if playable { value = drag.translation } }
            .onEnded { if playable && upright($0.translation) { play($0.translation.height) } })
        .onChange(of: upright(movement)) { _, lifted in tracking(lifted) }
        .accessibilityRemoveTraits(playable ? [] : .isButton)
        .offset(y: min(heldOffset, movement.height))
        .frame(width: width, height: width * 1.4, alignment: .bottom)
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
    @Environment(LiveVideoManager.self) private var videoManager: LiveVideoManager?

    @ViewBuilder private var videoLayer: some View {
        let _ = videoManager?.trackRevision
        #if canImport(WebRTC) && canImport(UIKit)
        if isSelf, case .liveCamera = video, let track = videoManager?.selfVideoTrack {
            LiveVideoTrackView(track: track, mirror: true)
        } else if !isSelf, case .liveCamera = video, let track = videoManager?.remoteVideoTrack(for: seat) {
            LiveVideoTrackView(track: track, mirror: false)
        } else {
            cameraOff
        }
        #else
        cameraOff
        #endif
    }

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
        VStack(spacing: 0) {
            videoLayer
                .frame(width: width, height: height)
                .clipShape(shape)
                .overlay(shape.strokeBorder(.white.opacity(0.22)))
            Group {
                if let turn {
                    PitchTurn(label: turn, size: min(width * 0.138, caption * 0.54))
                } else {
                    Text(name)
                        .font(.system(size: min(21, width * 0.16), weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.65)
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
        Circle()
            .fill(Color(red: 1, green: 0.77, blue: 0.29))
            .overlay(Circle().strokeBorder(.white.opacity(0.45), lineWidth: 1))
            .frame(width: size * 0.65, height: size * 0.65)
            .accessibilityHidden(true)
    }

    var body: some View {
        HStack(spacing: size * 0.38) {
            if let turnSpot {
                marker.matchedGeometryEffect(id: "turn", in: turnSpot, properties: .position)
            } else {
                marker
            }
            Text(label)
                .font(.system(size: size, weight: .bold))
                .lineLimit(wraps ? 2 : 1).minimumScaleFactor(0.72)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(Color(red: 1, green: 0.84, blue: 0.52))
                .transition(.identity)
        }
        .accessibilityElement(children: .combine)
    }
}
