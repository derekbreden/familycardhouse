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
    let trump: WireSuit?
    let pointsMode: String
    let width: CGFloat
    var onTable = false
    var body: some View {
        let sheet = RoundedRectangle(cornerRadius: width * 0.08, style: .continuous)
        let role = CardHandOrdering.pitchRole(card, trump: trump, pointsMode: pointsMode)
        let left = !onTable && prefs.handedness == .left
        ZStack(alignment: left ? .trailing : .leading) {
            sheet.fill(LinearGradient(colors: [Color(red: 1, green: 0.996, blue: 0.969),
                                                Color(red: 0.965, green: 0.93, blue: 0.86)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: .black.opacity(0.24), radius: 4, y: 3)
            PlayingCardPrint(face: card.toPitchCard(), prefs: prefs, equalJokers: equalJokers, mirror: left)
            if role.isOffSuitPromoted, let trump {
                Image(systemName: trump.playingSuit.sfSymbolName)
                    .font(.system(size: width * 0.18))
                    .foregroundStyle(trump.isRed ? Color(red: 0.65, green: 0.07, blue: 0.14) : Color.black)
                    .padding(3).background(.yellow.opacity(0.24), in: Circle())
                    .padding(.horizontal, 3)
                    .offset(y: onTable ? 0 : -width * 0.094)
            }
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

struct PitchHandMark: View {
    let drawn: Bool
    let burn: Bool
    let span: CGFloat

    var body: some View {
        let w = max(18, span - 4)
        let h: CGFloat = drawn && burn ? 39 : 21
        VStack(spacing: 0) {
            if drawn { Text("Drew") }
            if burn { Text("Burn").bold() }
        }
        .font(.system(size: min(15, w * 0.33), weight: .medium))
        .lineLimit(1).minimumScaleFactor(0.65)
        .foregroundStyle(.white)
        .frame(width: w, height: h)
        .background(burn ? Color(red: 0.5, green: 0.16, blue: 0.10) : Color(red: 0.06, green: 0.21, blue: 0.17),
                    in: UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 5))
        .offset(y: -h)
        .allowsHitTesting(false)
    }
}

struct PitchHeldCard: View {
    let paper: PitchPaper
    let selected: Bool
    let playable: Bool
    let dimmed: Bool
    let labelHeight: CGFloat
    let span: CGFloat
    let drawn: Bool
    let burns: Bool
    let tracking: (Bool) -> Void
    let select: () -> Void
    let play: () -> Void
    @GestureState private var movement = CGSize.zero

    private var blue: Color { Color(red: 0.05, green: 0.35, blue: 0.78) }

    private func upright(_ translation: CGSize) -> Bool {
        -translation.height > max(44, abs(translation.width))
    }

    var body: some View {
        let width = paper.width
        let value = paper.card.joker != nil && paper.equalJokers ? "Joker" : paper.card.shortLabel
        let marked = selected || upright(movement)
        let left = paper.prefs.handedness == .left
        Button(action: { if playable { selected ? play() : select() } }) {
            VStack(alignment: left ? .trailing : .leading, spacing: 0) {
                if selected {
                    VStack(spacing: 0) {
                        if drawn { Text("Drew").font(.system(size: 12, weight: .medium)) }
                        Text("Play \(value)")
                            .font(.system(size: min(21, width * 0.17), weight: .bold))
                    }
                    .lineLimit(1).minimumScaleFactor(0.56)
                    .foregroundStyle(.white)
                    .frame(width: span, height: labelHeight)
                }
                paper
                    .brightness(dimmed ? -0.25 : 0)
                    .overlay(alignment: left ? .topTrailing : .topLeading) {
                        if !selected && (drawn || burns) {
                            PitchHandMark(drawn: drawn, burn: burns, span: span)
                        }
                    }
            }
            .background {
                if marked {
                    RoundedRectangle(cornerRadius: width * 0.08 + 3)
                        .fill(blue)
                        .padding(-3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel((playable ? (selected ? "Play " : "Select ") : "") + paper.spokenName)
        .highPriorityGesture(DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($movement) { drag, value, _ in if playable { value = drag.translation } }
            .onEnded { if playable && upright($0.translation) { play() } })
        .onChange(of: upright(movement)) { _, lifted in tracking(lifted) }
        .accessibilityRemoveTraits(playable ? [] : .isButton)
        .offset(y: min(0, movement.height))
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
                .lineLimit(1).minimumScaleFactor(0.72)
                .foregroundStyle(Color(red: 1, green: 0.84, blue: 0.52))
                .transition(.identity)
        }
        .accessibilityElement(children: .combine)
    }
}
