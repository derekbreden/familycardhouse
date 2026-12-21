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
    private static let deck = Bundle.main.url(forResource: "PitchDeck", withExtension: "pdf").flatMap { CGPDFDocument($0 as CFURL) }

    private var page: Int {
        if let suit = card.suit, let rank = card.rank,
           let i = WireSuit.allCases.firstIndex(of: suit), let j = WireRank.allCases.firstIndex(of: rank) {
            let colorOffset = prefs.highContrast && i < 2 ? 54 : 0
            return 1 + i * WireRank.allCases.count + j + colorOffset
        }
        return equalJokers || card.joker == .high ? 53 : 54
    }

    var body: some View {
        let sheet = RoundedRectangle(cornerRadius: width * 0.08, style: .continuous)
        let role = CardHandOrdering.pitchRole(card, trump: trump, pointsMode: pointsMode)
        let left = !onTable && prefs.handedness == .left
        ZStack(alignment: left ? .trailing : .leading) {
            sheet.fill(LinearGradient(colors: [Color(red: 1, green: 0.996, blue: 0.969),
                                                Color(red: 0.965, green: 0.93, blue: 0.86)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: .black.opacity(0.24), radius: 4, y: 3)
            if let source = Self.deck?.page(at: page) {
                let indexScale = prefs.indexSize == .extraLarge ? 1.10 : prefs.indexSize == .standard ? 0.94 : 1.0
                Canvas { context, size in
                    context.withCGContext { cg in
                        let media = source.getBoxRect(.mediaBox)
                        cg.translateBy(x: 0, y: size.height)
                        cg.scaleBy(x: size.width / media.width, y: -size.height / media.height)
                        let scale = media.width / 180
                        let mirrored = left ? -28 * scale : 0
                        cg.translateBy(x: mirrored, y: 0)
                        cg.drawPDFPage(source)
                        if let index = Self.deck?.page(at: page + 80) {
                            cg.translateBy(x: -mirrored, y: 0)
                            cg.saveGState()
                            cg.translateBy(x: left ? media.width - 58 * scale : 0, y: media.height)
                            cg.scaleBy(x: indexScale, y: indexScale)
                            cg.translateBy(x: 0, y: -media.height)
                            cg.drawPDFPage(index)
                            cg.restoreGState()
                            cg.translateBy(x: left ? 30 * scale : media.width, y: 0)
                            cg.scaleBy(x: -0.51, y: -0.51)
                            cg.translateBy(x: 0, y: -media.height)
                            cg.drawPDFPage(index)
                        }
                    }
                }
            } else {
                Text(card.shortLabel).font(.system(size: width * 0.28, weight: .bold)).foregroundStyle(.black).padding(4)
            }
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

struct PitchHeldCard: View {
    let paper: PitchPaper
    let selected: Bool
    let playable: Bool
    let dimmed: Bool
    let labelHeight: CGFloat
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
        Button(action: { if playable { selected ? play() : select() } }) {
            VStack(spacing: 0) {
                if selected {
                    Text("Play \(value)")
                        .font(.system(size: min(21, width * 0.17), weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: width, height: labelHeight)
                }
                paper
                    .brightness(dimmed ? -0.25 : 0)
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

struct PitchTurn: View {
    let label: String
    let size: CGFloat

    var body: some View {
        HStack(spacing: size * 0.38) {
            Circle()
                .fill(Color(red: 1, green: 0.77, blue: 0.29))
                .overlay(Circle().strokeBorder(.white.opacity(0.45), lineWidth: 1))
                .frame(width: size * 0.65, height: size * 0.65)
                .accessibilityHidden(true)
            Text(label)
                .font(.system(size: size, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.72)
                .foregroundStyle(Color(red: 1, green: 0.84, blue: 0.52))
        }
        .accessibilityElement(children: .combine)
    }
}
