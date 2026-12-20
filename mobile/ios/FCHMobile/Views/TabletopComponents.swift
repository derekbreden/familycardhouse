import SwiftUI
import FCHMobileCore

// MARK: - Responsive Tabletop Viewport Profile

/// Aspect-aware layout profile so every game adapts naturally across
/// iPhone Portrait (393x852), iPad Portrait (834x1194), and iPad Landscape (1194x834).
enum TableLayoutProfile: Equatable, Sendable {
    case compactPortrait
    case padPortrait
    case padLandscape

    init(size: CGSize) {
        if size.width >= 600 {
            self = size.width > size.height ? .padLandscape : .padPortrait
        } else {
            self = .compactPortrait
        }
    }

    var isWide: Bool { self != .compactPortrait }
    var isLandscape: Bool { self == .padLandscape }
    var isCompact: Bool { self == .compactPortrait }
}

// MARK: - Unified Video & Room Presence Context

/// Carries whether seats around the table are live family video windows or calm camera-off solo stand-ins.
struct TablePresenceContext: Equatable, Sendable {
    let isSolo: Bool
    let onlineSeatIDs: Set<String>
    let videoEnabled: Bool
    let audioEnabled: Bool
    let inExternalCall: Bool
    let houseName: String?
    let peerMediaStates: [String: PeerMediaStatus]

    init(
        isSolo: Bool,
        onlineSeatIDs: Set<String>,
        videoEnabled: Bool,
        audioEnabled: Bool,
        inExternalCall: Bool,
        houseName: String?,
        peerMediaStates: [String: PeerMediaStatus] = [:]
    ) {
        self.isSolo = isSolo
        self.onlineSeatIDs = onlineSeatIDs
        self.videoEnabled = videoEnabled
        self.audioEnabled = audioEnabled
        self.inExternalCall = inExternalCall
        self.houseName = houseName
        self.peerMediaStates = peerMediaStates
    }

    static let solo = TablePresenceContext(
        isSolo: true,
        onlineSeatIDs: [],
        videoEnabled: false,
        audioEnabled: false,
        inExternalCall: false,
        houseName: nil
    )

    func videoState(for seat: String, isActiveTurn: Bool = false) -> SeatVideoState {
        if isSolo {
            return .soloStandIn
        }
        guard onlineSeatIDs.contains(seat) else {
            return .liveOffline
        }
        if let peer = peerMediaStates[seat] {
            if peer.inExternalCall { return .liveExternalCall }
            if peer.videoEnabled { return .liveCamera(speaking: isActiveTurn) }
            return .liveAudioOnly(speaking: isActiveTurn)
        }
        if inExternalCall {
            return .liveExternalCall
        }
        if videoEnabled {
            return .liveCamera(speaking: isActiveTurn)
        }
        return .liveAudioOnly(speaking: isActiveTurn)
    }
}

enum SeatVideoState: Equatable, Sendable {
    /// Quiet camera-off seat frame showing where live family video sits when playing together.
    case soloStandIn
    /// Active small family video window on a live family table.
    case liveCamera(speaking: Bool)
    /// Audio-only live seat on a family table.
    case liveAudioOnly(speaking: Bool)
    /// Live seat joined while keeping FaceTime / phone audio open.
    case liveExternalCall
    /// Temporarily reconnecting or away from the table.
    case liveOffline
}

// MARK: - Felt-Side Table Callout Token

enum SeatCalloutStyle: Equatable, Sendable {
    /// Physical felt token reserved strictly for active bid / bidder / high contract (`Bid 5`, `Bidder`, `1♣`).
    case brass
    /// Quiet linked partnership tag (never looks like a CTA button).
    case partner
    /// Borderless tabletop status label (`Pass`, `Go`, `Stuck`) — never looks clickable.
    case subtle
    /// Urgent race alert (`2 left!` in Nerts).
    case alert
    /// Calm flat brass status text (zero button outline, zero overloaded dots).
    case cue
}

struct SeatCallout: Equatable, Sendable {
    let text: String
    let style: SeatCalloutStyle

    static func brass(_ text: String) -> SeatCallout { SeatCallout(text: text, style: .brass) }
    static func partner(_ text: String) -> SeatCallout { SeatCallout(text: text, style: .partner) }
    static func subtle(_ text: String) -> SeatCallout { SeatCallout(text: text, style: .subtle) }
    static func alert(_ text: String) -> SeatCallout { SeatCallout(text: text, style: .alert) }
    static func cue(_ text: String) -> SeatCallout { SeatCallout(text: text, style: .cue) }
}

enum SeatCalloutPlacement: Equatable, Sendable {
    case below
    case trailing
    case leading
    case above
}

// MARK: - Tactile Parlor Table Surface Rim

/// Recessed card-table felt surface with a subtle walnut rail and brass stitch line
/// so every viewport reads naturally as a real parlor table.
struct TableFeltRim: View {
    var cornerRadius: CGFloat = 44

    var body: some View {
        GeometryReader { geo in
            let r = min(cornerRadius, min(geo.size.width, geo.size.height) * 0.24)
            ZStack {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .fill(
                        RadialGradient(
                            colors: [
                                HousePalette.baizeGlow.opacity(0.42),
                                HousePalette.baizeCenter.opacity(0.28),
                                HousePalette.well.opacity(0.56),
                            ],
                            center: .center,
                            startRadius: 24,
                            endRadius: max(geo.size.width, geo.size.height) * 0.60
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: r, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        HousePalette.brass.opacity(0.26),
                                        HousePalette.well.opacity(0.92),
                                        HousePalette.brass.opacity(0.16),
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 2
                            )
                    )

                RoundedRectangle(cornerRadius: max(12, r - 8), style: .continuous)
                    .strokeBorder(HousePalette.brass.opacity(0.24), lineWidth: 1)
                    .padding(8)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Unified Small-Video Table Seat Pod

/// Deliberately small, high-craft 4:3 family video seat anchored around the card table.
/// Keeps cards as the shared center of attention while matching familiar video-meeting
/// conventions (real WebRTC video when live, clean non-overlapping camera-off state in solo).
struct TableSeatPod: View {
    let name: String
    let videoState: SeatVideoState
    var seatID: String? = nil
    var stat: String? = nil
    var isActiveTurn: Bool = false
    var turnLabel: String = "TURN"
    var isDealer: Bool = false
    var accentRing: Color? = nil
    var callout: SeatCallout? = nil
    var calloutPlacement: SeatCalloutPlacement = .below
    var compact: Bool = false
    var horizontalCompact: Bool = false

    @Environment(LiveVideoManager.self) private var videoManager: LiveVideoManager?

    private var resolvedSeatID: String {
        seatID ?? name
    }

    private var videoWidth: CGFloat {
        if compact { return horizontalCompact ? 50 : 56 }
        return 82
    }

    private var videoHeight: CGFloat {
        if compact { return horizontalCompact ? 38 : 42 }
        return 60
    }

    private var monogram: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "?" }
        return String(first).uppercased()
    }

    private var warmAvatarTint: Color {
        let hash = abs(name.unicodeScalars.reduce(17) { ($0 &* 31) &+ Int($1.value) })
        let tones: [Color] = [
            Color(red: 52.0 / 255.0, green: 92.0 / 255.0, blue: 80.0 / 255.0),
            Color(red: 76.0 / 255.0, green: 82.0 / 255.0, blue: 62.0 / 255.0),
            Color(red: 54.0 / 255.0, green: 80.0 / 255.0, blue: 94.0 / 255.0),
            Color(red: 86.0 / 255.0, green: 70.0 / 255.0, blue: 64.0 / 255.0),
        ]
        return tones[hash % tones.count]
    }

    private var frameBorderColor: Color {
        if isActiveTurn { return HousePalette.brass }
        if let accentRing { return accentRing }
        switch videoState {
        case .liveCamera(let speaking) where speaking:
            return HousePalette.liveEmerald
        case .liveAudioOnly(let speaking) where speaking:
            return HousePalette.liveEmerald
        case .liveCamera:
            return HousePalette.hairlineStrong
        case .soloStandIn:
            return HousePalette.hairlineStrong.opacity(0.72)
        default:
            return HousePalette.hairlineStrong.opacity(0.65)
        }
    }

    private var frameBorderWidth: CGFloat {
        if isActiveTurn { return 2.4 }
        if accentRing != nil { return 1.6 }
        return 1.0
    }

    var body: some View {
        Group {
            switch calloutPlacement {
            case .below:
                VStack(spacing: compact ? 3 : 5) {
                    seatIdentityColumn
                    if let callout {
                        SeatCalloutChip(callout: callout, compact: compact)
                    }
                }
            case .above:
                VStack(spacing: compact ? 3 : 5) {
                    if let callout {
                        SeatCalloutChip(callout: callout, compact: compact)
                    }
                    seatIdentityColumn
                }
            case .trailing:
                HStack(alignment: .center, spacing: compact ? 6 : 10) {
                    seatIdentityColumn
                    if let callout {
                        SeatCalloutChip(callout: callout, compact: compact)
                    }
                }
            case .leading:
                HStack(alignment: .center, spacing: compact ? 6 : 10) {
                    if let callout {
                        SeatCalloutChip(callout: callout, compact: compact)
                    }
                    seatIdentityColumn
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
    }

    private var seatIdentityColumn: some View {
        VStack(spacing: compact ? 2.5 : 4) {
            smallVideoWindow
                .overlay(alignment: .top) {
                    if isActiveTurn {
                        TurnBeaconPill(label: turnLabel, compact: compact)
                            .offset(y: compact ? -8 : -9)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if isDealer {
                        DealerPuckView(size: compact ? 16 : 20)
                            .offset(x: -6, y: 5)
                    }
                }

            VStack(spacing: 1) {
                Text(name)
                    .font(.system(size: compact ? 11.5 : 13.5, weight: .bold))
                    .foregroundStyle(isActiveTurn ? HousePalette.brass : HousePalette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)

                if let stat, !stat.isEmpty {
                    Text(stat)
                        .font(.system(size: compact ? 10 : 11.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(HousePalette.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
        }
        .frame(minWidth: compact ? 58 : 84)
    }

    @ViewBuilder
    private var smallVideoWindow: some View {
        let radius: CGFloat = compact ? 9 : 11
        let _ = videoManager?.trackRevision ?? 0

        ZStack {
            #if canImport(WebRTC) && canImport(UIKit)
            if case .liveCamera = videoState,
               let liveTrack = videoManager?.remoteVideoTrack(for: resolvedSeatID)
            {
                LiveVideoTrackView(track: liveTrack, mirror: false)
            } else {
                fallbackSeatCanvas(radius: radius)
            }
            #else
            fallbackSeatCanvas(radius: radius)
            #endif

            // Dedicated non-overlapping corner status badge (tucked cleanly in bottom-right,
            // never colliding with the centered initial or monogram).
            VStack {
                Spacer(minLength: 0)
                HStack {
                    Spacer(minLength: 0)
                    videoCornerGlyph
                        .padding(compact ? 3 : 4)
                }
            }
        }
        .frame(width: videoWidth, height: videoHeight)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(
                    frameBorderColor,
                    style: videoState == .liveOffline
                        ? StrokeStyle(lineWidth: 1, dash: [3.5, 3])
                        : StrokeStyle(lineWidth: frameBorderWidth)
                )
        )
        .shadow(
            color: isActiveTurn ? HousePalette.brass.opacity(0.38) : Color.black.opacity(0.32),
            radius: isActiveTurn ? 9 : 4,
            y: 2
        )
    }

    @ViewBuilder
    private func fallbackSeatCanvas(radius: CGFloat) -> some View {
        switch videoState {
        case .soloStandIn:
            // Familiar recessed camera-off frame: quiet centered initial shifted subtly up-left
            // with generous separation from the corner camera-off indicator.
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 11.0 / 255.0, green: 30.0 / 255.0, blue: 24.0 / 255.0),
                            Color(red: 6.0 / 255.0, green: 19.0 / 255.0, blue: 15.0 / 255.0),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Circle()
                .fill(HousePalette.raised.opacity(0.42))
                .frame(width: videoHeight * 0.54, height: videoHeight * 0.54)
                .offset(x: compact ? -5 : -6, y: compact ? -2 : -2)
            Text(monogram)
                .font(.system(size: compact ? 13 : 18, weight: .bold, design: .serif))
                .foregroundStyle(HousePalette.textSecondary.opacity(0.88))
                .offset(x: compact ? -5 : -6, y: compact ? -2 : -2)

        case .liveCamera:
            // Shown while WebRTC peer video is negotiating or camera frame is warming up
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [warmAvatarTint.opacity(0.92), warmAvatarTint.opacity(0.60)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Circle()
                .fill(Color.white.opacity(0.14))
                .frame(width: videoHeight * 0.56, height: videoHeight * 0.56)
            Text(monogram)
                .font(.system(size: compact ? 14 : 20, weight: .bold, design: .serif))
                .foregroundStyle(HousePalette.textPrimary)

        case .liveAudioOnly:
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(warmAvatarTint.opacity(0.46))
            Circle()
                .fill(Color.white.opacity(0.10))
                .frame(width: videoHeight * 0.54, height: videoHeight * 0.54)
                .offset(x: compact ? -4 : -5, y: -1)
            Text(monogram)
                .font(.system(size: compact ? 13 : 18, weight: .bold, design: .serif))
                .foregroundStyle(HousePalette.textPrimary.opacity(0.92))
                .offset(x: compact ? -4 : -5, y: -1)

        case .liveExternalCall:
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(HousePalette.well.opacity(0.88))
            Text(monogram)
                .font(.system(size: compact ? 13 : 18, weight: .bold, design: .serif))
                .foregroundStyle(HousePalette.textSecondary)
                .offset(x: compact ? -4 : -5, y: -1)

        case .liveOffline:
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(HousePalette.well.opacity(0.58))
            Text(monogram)
                .font(.system(size: compact ? 13 : 18, weight: .bold, design: .serif))
                .foregroundStyle(HousePalette.textMuted.opacity(0.55))
        }
    }

    @ViewBuilder
    private var videoCornerGlyph: some View {
        switch videoState {
        case .soloStandIn:
            Image(systemName: "video.slash.fill")
                .font(.system(size: compact ? 8.5 : 10.5, weight: .semibold))
                .foregroundStyle(HousePalette.textSecondary.opacity(0.78))
                .padding(.horizontal, compact ? 3.5 : 4.5)
                .padding(.vertical, compact ? 2 : 2.5)
                .background(Color.black.opacity(0.56), in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))

        case .liveCamera(let speaking):
            Circle()
                .fill(speaking ? HousePalette.brass : HousePalette.liveEmerald)
                .frame(width: compact ? 6.5 : 7.5, height: compact ? 6.5 : 7.5)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.55), lineWidth: 1))

        case .liveAudioOnly:
            Image(systemName: "mic.fill")
                .font(.system(size: compact ? 8 : 9.5, weight: .bold))
                .foregroundStyle(HousePalette.liveEmerald)
                .padding(compact ? 2.5 : 3.5)
                .background(Color.black.opacity(0.55), in: Circle())

        case .liveExternalCall:
            Image(systemName: "phone.fill")
                .font(.system(size: compact ? 7.5 : 9, weight: .bold))
                .foregroundStyle(HousePalette.brass)
                .padding(compact ? 2.5 : 3.5)
                .background(Color.black.opacity(0.55), in: Circle())

        case .liveOffline:
            EmptyView()
        }
    }

    private var accessibilitySummary: String {
        var parts = [name]
        if isDealer { parts.append("Dealer") }
        if let stat { parts.append(stat) }
        if let callout { parts.append(callout.text) }
        if videoState == .soloStandIn { parts.append("Camera off") }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Felt-Side Seat Callout & Physical Dealer Chip

struct SeatCalloutChip: View {
    let callout: SeatCallout
    var compact: Bool = false

    var body: some View {
        switch callout.style {
        case .subtle:
            // Pure flat tabletop text — zero capsule outline, never mistaken for a button.
            Text(callout.text)
                .font(.system(size: compact ? 10.5 : 12, weight: .medium))
                .foregroundStyle(HousePalette.textSecondary.opacity(0.86))
                .lineLimit(1)
                .fixedSize()

        case .cue:
            // Calm flat brass turn/role text — zero dot overload, zero button box.
            Text(callout.text)
                .font(.system(size: compact ? 11 : 12.5, weight: .semibold))
                .foregroundStyle(HousePalette.brass)
                .lineLimit(1)
                .fixedSize()

        case .partner:
            // Quiet partnership link marker — unmistakable without looking clickable.
            HStack(spacing: 4) {
                Image(systemName: "link")
                    .font(.system(size: compact ? 9 : 10, weight: .bold))
                Text(callout.text)
                    .font(.system(size: compact ? 10.5 : 11.5, weight: .semibold))
            }
            .foregroundStyle(HousePalette.liveEmerald.opacity(0.95))
            .lineLimit(1)
            .fixedSize()

        case .brass:
            // Warm linen-parchment felt token for non-turn facts (e.g. past "Bid 7" / "Bidder"),
            // keeping solid luminous brass strictly reserved for the ONE active turn/bid beacon.
            Text(callout.text)
                .font(.system(size: compact ? 10 : 11.5, weight: .bold))
                .foregroundStyle(HousePalette.cardInk)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, compact ? 7 : 9)
                .padding(.vertical, compact ? 2 : 3)
                .background(HousePalette.cardIvory.opacity(0.94), in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(HousePalette.brass.opacity(0.60), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.28), radius: 3, y: 1)

        case .alert:
            // Urgent race alert (e.g. Nerts low-cards or Moon).
            Text(callout.text)
                .font(.system(size: compact ? 10.5 : 11.5, weight: .bold))
                .foregroundStyle(HousePalette.brassInk)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, compact ? 7 : 9)
                .padding(.vertical, compact ? 2.5 : 3.5)
                .background(HousePalette.alertCoral, in: Capsule())
                .shadow(color: Color.black.opacity(0.28), radius: 3, y: 1)
        }
    }
}

/// The ONE dedicated, unoverloaded turn/bid beacon that travels across every chair
/// (including your own bottom seat) so it is always unmistakable who the table is waiting on.
struct TurnBeaconPill: View {
    let label: String
    var compact: Bool = false

    var body: some View {
        HStack(spacing: compact ? 3.5 : 4.5) {
            Circle()
                .fill(HousePalette.brassInk)
                .frame(width: compact ? 4.5 : 5.5, height: compact ? 4.5 : 5.5)
            Text(label.uppercased())
                .font(.system(size: compact ? 8.5 : 9.5, weight: .heavy))
                .tracking(0.5)
                .foregroundStyle(HousePalette.brassInk)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, compact ? 6.5 : 8)
        .padding(.vertical, compact ? 2 : 2.5)
        .background(HousePalette.brass, in: Capsule())
        .shadow(color: Color.black.opacity(0.38), radius: 3, y: 1)
    }
}

/// Classic milled ivory-and-brass Dealer button puck.
struct DealerPuckView: View {
    var size: CGFloat = 19

    var body: some View {
        ZStack {
            Circle()
                .fill(HousePalette.cardIvory)
                .shadow(color: Color.black.opacity(0.48), radius: 2.5, y: 1)
            Circle()
                .strokeBorder(HousePalette.brass, lineWidth: 1.7)
            Circle()
                .strokeBorder(HousePalette.cardInk.opacity(0.18), style: StrokeStyle(lineWidth: 0.7, dash: [2, 2]))
                .padding(2.6)
            Text("D")
                .font(.system(size: size * 0.54, weight: .black, design: .serif))
                .foregroundStyle(HousePalette.cardInk)
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Dealer")
    }
}

// MARK: - Quiet Self-Seat Rail (Anchored Directly to Your Hand)

struct SelfSeatAnchorRow: View {
    let label: String
    var isDealer: Bool = false
    var isActiveTurn: Bool = false
    var turnLabel: String? = nil
    var roleTag: SeatCallout? = nil
    var trailingText: String? = nil
    var compact: Bool = false
    var showSelfPreview: Bool = false

    @Environment(LiveVideoManager.self) private var videoManager: LiveVideoManager?

    var body: some View {
        HStack(spacing: 8) {
            #if canImport(WebRTC) && canImport(UIKit)
            if showSelfPreview, let selfTrack = videoManager?.selfVideoTrack {
                let _ = videoManager?.trackRevision ?? 0
                LiveVideoTrackView(track: selfTrack, mirror: true)
                    .frame(width: compact ? 38 : 48, height: compact ? 28 : 36)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(isActiveTurn ? HousePalette.brass : HousePalette.hairlineStrong, lineWidth: isActiveTurn ? 1.5 : 1)
                    )
            }
            #endif

            HStack(spacing: 6) {
                if isDealer {
                    DealerPuckView(size: compact ? 16 : 19)
                }
                Text(label)
                    .font(.system(size: compact ? 12 : 13.5, weight: .bold))
                    .foregroundStyle(isActiveTurn ? HousePalette.brass : HousePalette.textPrimary)
                    .lineLimit(1)
            }

            if let roleTag {
                SeatCalloutChip(callout: roleTag, compact: compact)
            }

            Spacer(minLength: 4)

            if let trailingText, !trailingText.isEmpty {
                Text(trailingText)
                    .font(.system(size: compact ? 11.5 : 12.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(HousePalette.textSecondary)
                    .lineLimit(1)
            }

            if isActiveTurn {
                TurnBeaconPill(label: turnLabel ?? "YOUR TURN", compact: compact)
            }
        }
        .padding(.horizontal, isActiveTurn ? (compact ? 10 : 12) : 0)
        .padding(.vertical, isActiveTurn ? (compact ? 5 : 6.5) : 0)
        .background(
            RoundedRectangle(cornerRadius: compact ? 11 : 13, style: .continuous)
                .fill(isActiveTurn ? HousePalette.well.opacity(0.76) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: compact ? 11 : 13, style: .continuous)
                .strokeBorder(isActiveTurn ? HousePalette.brass : Color.clear, lineWidth: isActiveTurn ? 2.4 : 0)
        )
        .shadow(
            color: isActiveTurn ? HousePalette.brass.opacity(0.36) : Color.clear,
            radius: isActiveTurn ? 8 : 0,
            y: isActiveTurn ? 2 : 0
        )
    }
}
