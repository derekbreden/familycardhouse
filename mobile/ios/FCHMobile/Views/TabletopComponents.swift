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
    /// Quiet, deliberately recessed camera-off frame signaling this seat holds live family video in multiplayer.
    case soloStandIn
    /// Active small family video portrait on a live family table.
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
    /// High-salience brass token (e.g. current high bid `Bid 7`, `Bidder`, `Declarer`).
    case brass
    /// Warm emerald/gold partnership accent (e.g. `Jo's Partner`).
    case partner
    /// Quiet felt chip (e.g. `Bid 6`, `Pass`, `Go`, `Stuck`).
    case subtle
    /// Urgent race callout (e.g. `2 left!` in Nerts).
    case alert
    /// Calm non-button status/turn cue (brass ink + brass hairline on dark felt, never looks like a CTA button).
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

/// Subtle recessed felt contour with a delicate stitched brass rail so the table reads
/// immediately as a physical parlor card table that players sit around.
struct TableFeltRim: View {
    var cornerRadius: CGFloat = 44

    var body: some View {
        GeometryReader { geo in
            let r = min(cornerRadius, min(geo.size.width, geo.size.height) * 0.24)
            ZStack {
                // Subtle warm darker wood/baize perimeter vignette
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .fill(
                        RadialGradient(
                            colors: [
                                HousePalette.baizeGlow.opacity(0.32),
                                HousePalette.baizeCenter.opacity(0.22),
                                HousePalette.well.opacity(0.46),
                            ],
                            center: .center,
                            startRadius: 20,
                            endRadius: max(geo.size.width, geo.size.height) * 0.62
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: r, style: .continuous)
                            .strokeBorder(HousePalette.well.opacity(0.85), lineWidth: 2)
                    )

                // Delicate inset parlor brass stitch line
                RoundedRectangle(cornerRadius: max(12, r - 8), style: .continuous)
                    .strokeBorder(
                        HousePalette.brass.opacity(0.24),
                        lineWidth: 1.1
                    )
                    .padding(8)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Unified Video-First Table Seat Pod

/// Deliberately small, high-craft player seat pod anchored around the physical table edge.
/// Keeps the cards as the calm center of attention while making family video presence
/// (and its calm camera-off absence in Solo practice) immediately visible on every chair.
struct TableSeatPod: View {
    let name: String
    let videoState: SeatVideoState
    var stat: String? = nil
    var isActiveTurn: Bool = false
    var isDealer: Bool = false
    var accentRing: Color? = nil
    var callout: SeatCallout? = nil
    var calloutPlacement: SeatCalloutPlacement = .below
    var compact: Bool = false
    var horizontalCompact: Bool = false

    private var videoWidth: CGFloat {
        if compact { return horizontalCompact ? 42 : 46 }
        return 62
    }

    private var videoHeight: CGFloat {
        if compact { return horizontalCompact ? 32 : 34 }
        return 46
    }

    private var monogram: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "?" }
        return String(first).uppercased()
    }

    private var warmAvatarTint: Color {
        let hash = abs(name.unicodeScalars.reduce(17) { ($0 &* 31) &+ Int($1.value) })
        let tones: [Color] = [
            Color(red: 56.0 / 255.0, green: 94.0 / 255.0, blue: 82.0 / 255.0),
            Color(red: 78.0 / 255.0, green: 82.0 / 255.0, blue: 62.0 / 255.0),
            Color(red: 58.0 / 255.0, green: 84.0 / 255.0, blue: 96.0 / 255.0),
            Color(red: 88.0 / 255.0, green: 72.0 / 255.0, blue: 66.0 / 255.0),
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
        default:
            return HousePalette.hairlineStrong.opacity(0.85)
        }
    }

    private var frameBorderWidth: CGFloat {
        if isActiveTurn { return 2.0 }
        if accentRing != nil { return 1.6 }
        return 1.0
    }

    var body: some View {
        Group {
            switch calloutPlacement {
            case .below:
                VStack(spacing: compact ? 3 : 4) {
                    seatIdentityColumn
                    if let callout {
                        SeatCalloutChip(callout: callout, compact: compact)
                    }
                }
            case .above:
                VStack(spacing: compact ? 3 : 4) {
                    if let callout {
                        SeatCalloutChip(callout: callout, compact: compact)
                    }
                    seatIdentityColumn
                }
            case .trailing:
                HStack(alignment: .center, spacing: compact ? 5 : 8) {
                    seatIdentityColumn
                    if let callout {
                        SeatCalloutChip(callout: callout, compact: compact)
                    }
                }
            case .leading:
                HStack(alignment: .center, spacing: compact ? 5 : 8) {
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
        VStack(spacing: compact ? 2 : 3) {
            ZStack {
                smallVideoWindow
            }
            .overlay(alignment: .bottomLeading) {
                if isDealer {
                    DealerPuckView(size: compact ? 15 : 17)
                        .offset(x: -5, y: 4)
                }
            }

            VStack(spacing: 1) {
                Text(name)
                    .font(.system(size: compact ? 11.5 : 13.5, weight: .bold))
                    .foregroundStyle(isActiveTurn ? HousePalette.brass : HousePalette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)

                if let stat, !stat.isEmpty {
                    Text(stat)
                        .font(.system(size: compact ? 10.5 : 11.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(HousePalette.textSecondary.opacity(0.92))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
        }
        .frame(minWidth: compact ? 54 : 70)
    }

    private var smallVideoWindow: some View {
        let radius: CGFloat = compact ? 8 : 10
        return ZStack {
            // Base camera lens viewport
            switch videoState {
            case .soloStandIn:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 9.0 / 255.0, green: 27.0 / 255.0, blue: 22.0 / 255.0),
                                Color(red: 5.0 / 255.0, green: 18.0 / 255.0, blue: 15.0 / 255.0),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                // Quiet head-and-shoulders + initial silhouette
                Circle()
                    .fill(HousePalette.raised.opacity(0.36))
                    .frame(width: videoHeight * 0.62, height: videoHeight * 0.62)
                Text(monogram)
                    .font(.system(size: compact ? 12 : 16, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textMuted.opacity(0.82))

            case .liveCamera:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [warmAvatarTint.opacity(0.95), warmAvatarTint.opacity(0.62)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                // Warm parlor light sheen
                Circle()
                    .fill(Color.white.opacity(0.14))
                    .frame(width: videoHeight * 0.66, height: videoHeight * 0.66)
                Text(monogram)
                    .font(.system(size: compact ? 13 : 17, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)

            case .liveAudioOnly:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(warmAvatarTint.opacity(0.50))
                Text(monogram)
                    .font(.system(size: compact ? 12 : 16, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary.opacity(0.92))

            case .liveExternalCall:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(HousePalette.well.opacity(0.88))
                Text(monogram)
                    .font(.system(size: compact ? 12 : 16, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textSecondary)

            case .liveOffline:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(HousePalette.well.opacity(0.62))
                Text(monogram)
                    .font(.system(size: compact ? 12 : 16, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textMuted.opacity(0.55))
            }

            // Corner video lens status micro-badge (top-right inside the frame)
            VStack {
                HStack {
                    Spacer(minLength: 0)
                    videoCornerGlyph
                        .padding(compact ? 2.5 : 3.5)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(width: videoWidth, height: videoHeight)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(
                    frameBorderColor,
                    style: videoState == .liveOffline
                        ? StrokeStyle(lineWidth: 1, dash: [3, 3])
                        : StrokeStyle(lineWidth: frameBorderWidth)
                )
        )
        .shadow(
            color: isActiveTurn ? HousePalette.brass.opacity(0.32) : Color.black.opacity(0.32),
            radius: isActiveTurn ? 7 : 4,
            y: 2
        )
    }

    @ViewBuilder
    private var videoCornerGlyph: some View {
        switch videoState {
        case .soloStandIn:
            Image(systemName: "video.slash.fill")
                .font(.system(size: compact ? 8.5 : 9.5, weight: .semibold))
                .foregroundStyle(HousePalette.textSecondary.opacity(0.82))
                .padding(.horizontal, 3.5)
                .padding(.vertical, 2)
                .background(Color.black.opacity(0.50), in: Capsule())

        case .liveCamera(let speaking):
            Circle()
                .fill(speaking ? HousePalette.brass : HousePalette.liveEmerald)
                .frame(width: compact ? 5.5 : 6.5, height: compact ? 5.5 : 6.5)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.45), lineWidth: 0.7))

        case .liveAudioOnly:
            Image(systemName: "mic.fill")
                .font(.system(size: compact ? 7.5 : 8.5, weight: .bold))
                .foregroundStyle(HousePalette.liveEmerald)
                .padding(2.5)
                .background(Color.black.opacity(0.45), in: Circle())

        case .liveExternalCall:
            Image(systemName: "phone.fill")
                .font(.system(size: compact ? 7 : 8, weight: .bold))
                .foregroundStyle(HousePalette.brass)
                .padding(2.5)
                .background(Color.black.opacity(0.45), in: Circle())

        case .liveOffline:
            EmptyView()
        }
    }

    private var accessibilitySummary: String {
        var parts = [name]
        if isDealer { parts.append("Dealer") }
        if let stat { parts.append(stat) }
        if let callout { parts.append(callout.text) }
        if videoState == .soloStandIn { parts.append("Computer seat, video off") }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Felt-Side Seat Callout Chip & Physical Dealer Puck

struct SeatCalloutChip: View {
    let callout: SeatCallout
    var compact: Bool = false

    var body: some View {
        switch callout.style {
        case .subtle:
            // Quiet borderless tabletop status text (never looks like a tappable button)
            Text(callout.text)
                .font(.system(size: compact ? 10.5 : 11.5, weight: .semibold))
                .foregroundStyle(HousePalette.textSecondary.opacity(0.88))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(HousePalette.well.opacity(0.42), in: Capsule())

        case .cue:
            // Calm non-button turn/role indicator (brass dot + brass text, no button capsule)
            HStack(spacing: 4.5) {
                Circle()
                    .fill(HousePalette.brass)
                    .frame(width: compact ? 5.5 : 6, height: compact ? 5.5 : 6)
                Text(callout.text)
                    .font(.system(size: compact ? 10.5 : 11.5, weight: .bold))
                    .foregroundStyle(HousePalette.brass)
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 4)
            .padding(.vertical, 1.5)

        case .partner:
            // Quiet linked partnership marker (emerald dot + borderless text, never looks like a green CTA button)
            HStack(spacing: 4) {
                Circle()
                    .fill(HousePalette.liveEmerald)
                    .frame(width: compact ? 5.5 : 6, height: compact ? 5.5 : 6)
                Text(callout.text)
                    .font(.system(size: compact ? 10 : 11, weight: .bold))
                    .foregroundStyle(HousePalette.liveEmerald.opacity(0.95))
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(HousePalette.well.opacity(0.54), in: Capsule())

        case .brass, .alert:
            // Physical felt token (Bid 5, Bidder, 1♣, or urgent race alert)
            Text(callout.text)
                .font(.system(size: compact ? 10 : 11, weight: .bold))
                .foregroundStyle(HousePalette.brassInk)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, compact ? 7 : 9)
                .padding(.vertical, compact ? 2.5 : 3.5)
                .background(callout.style == .alert ? HousePalette.alertCoral : HousePalette.brass, in: Capsule())
                .shadow(color: Color.black.opacity(0.26), radius: 3, y: 1)
        }
    }
}

/// Tactile ivory-and-brass miniature Dealer button puck.
struct DealerPuckView: View {
    var size: CGFloat = 17

    var body: some View {
        ZStack {
            Circle()
                .fill(HousePalette.cardIvory)
                .shadow(color: Color.black.opacity(0.45), radius: 2, y: 1)
            Circle()
                .strokeBorder(HousePalette.brass, lineWidth: 1.5)
            Text("D")
                .font(.system(size: size * 0.56, weight: .black, design: .serif))
                .foregroundStyle(HousePalette.cardInk)
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Dealer")
    }
}

// MARK: - Quiet Self-Seat Rail (Anchored to Your Hand at the Bottom Edge)

struct SelfSeatAnchorRow: View {
    let label: String
    var isDealer: Bool = false
    var roleTag: SeatCallout? = nil
    var trailingText: String? = nil
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 7) {
            HStack(spacing: 5) {
                if isDealer {
                    DealerPuckView(size: compact ? 15 : 17)
                }
                Text(label)
                    .font(.system(size: compact ? 11.5 : 12.5, weight: .bold))
                    .foregroundStyle(HousePalette.textPrimary)
                    .lineLimit(1)
            }

            if let roleTag {
                SeatCalloutChip(callout: roleTag, compact: compact)
            }

            Spacer(minLength: 4)

            if let trailingText, !trailingText.isEmpty {
                Text(trailingText)
                    .font(.system(size: compact ? 11 : 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(HousePalette.textSecondary)
                    .lineLimit(1)
            }
        }
    }
}
