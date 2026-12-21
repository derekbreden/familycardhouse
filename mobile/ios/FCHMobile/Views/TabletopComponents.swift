import SwiftUI
import FCHMobileCore

// MARK: - Responsive Tabletop Viewport Profile

/// Aspect-aware layout profile across iPhone Portrait (393x852),
/// iPad Portrait (834x1194), and iPad Landscape (1194x834).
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

    func selfVideoState(isActiveTurn: Bool = false) -> SeatVideoState {
        if isSolo { return .soloStandIn }
        if inExternalCall { return .liveExternalCall }
        if videoEnabled { return .liveCamera(speaking: isActiveTurn) }
        return .liveAudioOnly(speaking: isActiveTurn)
    }
}

enum SeatVideoState: Equatable, Sendable {
    case soloStandIn
    case liveCamera(speaking: Bool)
    case liveAudioOnly(speaking: Bool)
    case liveExternalCall
    case liveOffline
}

// MARK: - Felt-Side Table Callout Token (ZERO Amber Overload)

enum SeatCalloutStyle: Equatable, Sendable {
    /// Warm linen parchment chip for past bids, contracts, and roles (`Bid 5`, `Bidder`, `1♣`).
    /// Never uses amber so `#F4B942` stays strictly exclusive to the ONE active Turn Beacon.
    case brass
    /// Quiet linked partnership tag (emerald text, zero button chrome).
    case partner
    /// Borderless tabletop status text (`Pass`, `Go`, `Stuck`).
    case subtle
    /// Urgent race alert (`2 left!` in Nerts).
    case alert
    /// Calm parchment tabletop cue (`Lead`, `Dummy`).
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

/// Direction the Turn Beacon's subtle felt light spill points (inward toward the center of the table).
enum BeaconLightDirection: Equatable, Sendable {
    case down
    case up
    case trailing
    case leading
}

// MARK: - Full-Bleed Table Ground (Zero Box-Inside-A-Box!)

/// Legacy symbol retained as a clean transparent pass-through so the entire viewport remains
/// one continuous full-bleed parlor baize surface with zero floating box-inside-a-box walls.
struct TableFeltRim: View {
    var cornerRadius: CGFloat = 0

    var body: some View {
        Color.clear.allowsHitTesting(false)
    }
}

// MARK: - Peeking-Edge Pseudo-Thumbnail Score Sheet (Design Idioms: peeking-edge + pseudo-thumbnail)

/// Warm unlined cream notebook edge resting flush against the trailing right edge of the table.
/// Replaces dark `Score 0` pills: acts as its own pull/tap handle and sketches the real notebook
/// page at low density (underlined column header, slashed prior totals, crisp live total, and
/// a whisper of the adjacent column continuing off the right rim).
enum PeekingScorePreview: Equatable {
    /// Individual or two-column notebook page (`You` + optional neighbor column peeking off the edge).
    case notebook(
        primaryTitle: String,
        primaryHistory: [Int],
        primaryCurrent: Int,
        peekTitle: String?,
        peekCurrent: Int?
    )
    /// Iconic Bridge `WE | THEY` T-pad miniature.
    case bridgeTPad(weTotal: Int, theyTotal: Int)
}

extension EnvironmentValues {
    @Entry var writableScoreSheet: Binding<Bool>? = nil
}

struct PeekingScoreSheetEdge: View {
    @Environment(\.writableScoreSheet) private var openWritableSheet
    let preview: PeekingScorePreview
    var compact: Bool = false
    let action: () -> Void

    private var accessibilityText: String {
        switch preview {
        case let .notebook(title, _, current, _, _):
            return "Open score sheet. \(title) \(current)."
        case let .bridgeTPad(we, they):
            return "Open Bridge score sheet. We \(we), They \(they)."
        }
    }

    var body: some View {
        Button {
            HouseHaptics.light()
            if let openWritableSheet { openWritableSheet.wrappedValue = true } else { action() }
        } label: {
            paperBody
        }
        .buttonStyle(PeekingEdgeButtonStyle())
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Slides open the full score sheet")
    }

    private var paperBody: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: compact ? 9 : 11,
            bottomLeadingRadius: compact ? 9 : 11,
            bottomTrailingRadius: 0,
            topTrailingRadius: 0,
            style: .continuous
        )

        return Group {
            switch preview {
            case let .notebook(primaryTitle, primaryHistory, primaryCurrent, peekTitle, peekCurrent):
                HStack(alignment: .top, spacing: compact ? 8 : 11) {
                    // Primary live column (your score or "We")
                    VStack(spacing: compact ? 2 : 3) {
                        Text(primaryTitle)
                            .font(.system(size: compact ? 9.5 : 10.5, weight: .bold, design: .serif))
                            .foregroundStyle(ScorePadPalette.inkHeader)
                            .lineLimit(1)
                            .padding(.bottom, 1.5)
                            .overlay(alignment: .bottom) {
                                HandDrawnUnderlineShape()
                                    .stroke(ScorePadPalette.inkHeader.opacity(0.68), style: StrokeStyle(lineWidth: 1.0, lineCap: .round))
                                    .frame(height: 2.5)
                            }

                        ForEach(Array(primaryHistory.suffix(2).enumerated()), id: \.offset) { _, prior in
                            Text("\(prior)")
                                .font(.system(size: compact ? 10 : 11, weight: .medium, design: .rounded).monospacedDigit())
                                .foregroundStyle(ScorePadPalette.inkMuted.opacity(0.85))
                                .padding(.horizontal, 2)
                                .overlay {
                                    HandDrawnSlashShape()
                                        .stroke(ScorePadPalette.inkSlash, style: StrokeStyle(lineWidth: 1.15, lineCap: .round))
                                }
                        }

                        Text("\(primaryCurrent)")
                            .font(.system(size: compact ? 14.5 : 16.5, weight: .black, design: .rounded).monospacedDigit())
                            .foregroundStyle(ScorePadPalette.inkPrimary)
                            .lineLimit(1)
                    }
                    .frame(minWidth: compact ? 30 : 36)

            // Partial neighbor column clipped softly at the viewport edge -> unmistakably "more page off-edge"
                    if let peekTitle {
                        VStack(alignment: .leading, spacing: compact ? 2 : 3) {
                            Text(peekTitle)
                                .font(.system(size: compact ? 9.5 : 10.5, weight: .bold, design: .serif))
                                .foregroundStyle(ScorePadPalette.inkHeader.opacity(0.68))
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.bottom, 1.5)
                                .overlay(alignment: .bottom) {
                                    HandDrawnUnderlineShape()
                                        .stroke(ScorePadPalette.inkHeader.opacity(0.45), style: StrokeStyle(lineWidth: 1.0, lineCap: .round))
                                        .frame(height: 2.5)
                                }

                            if !primaryHistory.isEmpty {
                                Color.clear.frame(height: CGFloat(min(2, primaryHistory.count)) * (compact ? 14 : 15))
                            }

                            if let peekCurrent {
                                Text("\(peekCurrent)")
                                    .font(.system(size: compact ? 13 : 14.5, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(ScorePadPalette.inkPrimary.opacity(0.62))
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }
                        .frame(width: compact ? 20 : 26, alignment: .leading)
                        .clipped()
                    }
                }
                .padding(.leading, compact ? 10 : 12)
                .padding(.trailing, peekTitle == nil ? (compact ? 10 : 12) : 0)
                .padding(.vertical, compact ? 7 : 9)

            case let .bridgeTPad(weTotal, theyTotal):
                let colW: CGFloat = compact ? 30 : 36
                let totalW: CGFloat = colW * 2 + 1.4
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Text("WE")
                            .font(.system(size: compact ? 8.5 : 9.5, weight: .black, design: .serif))
                            .foregroundStyle(ScorePadPalette.inkHeader)
                            .frame(width: colW)
                        Rectangle()
                            .fill(ScorePadPalette.headerRule)
                            .frame(width: 1.4, height: compact ? 13 : 15)
                        Text("THEY")
                            .font(.system(size: compact ? 8.5 : 9.5, weight: .black, design: .serif))
                            .foregroundStyle(ScorePadPalette.inkHeader.opacity(0.82))
                            .frame(width: colW)
                    }
                    Rectangle()
                        .fill(ScorePadPalette.headerRule)
                        .frame(width: totalW, height: 1.4)
                    HStack(spacing: 0) {
                        Text("\(weTotal)")
                            .font(.system(size: compact ? 13.5 : 15.5, weight: .black, design: .rounded).monospacedDigit())
                            .foregroundStyle(ScorePadPalette.inkPrimary)
                            .frame(width: colW)
                            .padding(.vertical, compact ? 4 : 5)
                        Rectangle()
                            .fill(ScorePadPalette.headerRule)
                            .frame(width: 1.4, height: compact ? 22 : 26)
                        Text("\(theyTotal)")
                            .font(.system(size: compact ? 13.5 : 15.5, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(ScorePadPalette.inkPrimary.opacity(0.84))
                            .frame(width: colW)
                            .padding(.vertical, compact ? 4 : 5)
                    }
                }
                .fixedSize()
                .padding(.leading, compact ? 8 : 10)
                .padding(.trailing, compact ? 6 : 8)
                .padding(.vertical, compact ? 6 : 8)
            }
        }
        .frame(minWidth: 48, minHeight: 48)
        .background(
            LinearGradient(
                colors: [ScorePadPalette.paperTop, ScorePadPalette.paperBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: shape
        )
        .clipShape(shape)
        .shadow(color: Color.black.opacity(0.36), radius: 10, x: -3, y: 4)
        .contentShape(Rectangle())
    }
}

private struct PeekingEdgeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .offset(x: configuration.isPressed ? -6 : 0)
            .animation(.spring(response: 0.20, dampingFraction: 0.78), value: configuration.isPressed)
    }
}

// MARK: - Unified Overlapping Play-Order Trick Cascade (Pitch & Bridge)

/// Mathematically guaranteed overlapping trick sequence:
/// - Card `i` ALWAYS visibly overlaps Card `i-1` (`42–47%` overlap, ascending `zIndex = Double(i)`),
///   so play order reads unambiguously from the physical layering after glancing away.
/// - Every card's top-left corner index (`[0, 0.38 W]`) remains 100% uncovered (`stepX >= 0.53 W`).
/// - Reserving `totalSlots` up front means Card `0` lands once and never shifts when later cards arrive.
/// - Alternating vertical stagger + above/below owner pills (`2 * stepX` pitch) prevent pill collisions.
struct TrickCascadeMetrics {
    let cardWidth: CGFloat
    let stepX: CGFloat
    let staggerY: CGFloat
    let maxPillWidth: CGFloat
    let containerWidth: CGFloat
    let containerHeight: CGFloat

    static let angles: [Double] = [-2.2, 1.6, -1.4, 2.0, -1.6, 1.4]

    init(profile: TableLayoutProfile, totalSlots: Int, compactBetweenSideChairs: Bool = false) {
        let slots = max(1, min(6, totalSlots))
        let isSix = slots >= 6
        if profile.isCompact {
            if compactBetweenSideChairs {
                cardWidth = 58
                stepX = 33
                staggerY = 5
            } else {
                cardWidth = 64
                stepX = isSix ? 34 : 36
                staggerY = 6
            }
        } else if profile.isLandscape {
            cardWidth = 84
            stepX = isSix ? 45 : 48
            staggerY = 9
        } else {
            cardWidth = 76
            stepX = isSix ? 41 : 44
            staggerY = 8
        }
        let cardH = cardWidth * 1.404
        let pillBand: CGFloat = profile.isCompact ? 24 : 28
        maxPillWidth = stepX * 2.0 - 8
        containerWidth = cardWidth + CGFloat(slots - 1) * stepX + 18
        containerHeight = cardH + staggerY * 2 + pillBand * 2
    }

    func placement(for index: Int, totalSlots: Int) -> (x: CGFloat, y: CGFloat, angle: Double, labelAbove: Bool) {
        let slots = max(1, totalSlots)
        let x = (CGFloat(index) - CGFloat(slots - 1) / 2.0) * stepX
        let labelAbove = index.isMultiple(of: 2)
        let y: CGFloat = labelAbove ? -staggerY : staggerY
        let angle = Self.angles[index % Self.angles.count]
        return (x, y, angle, labelAbove)
    }
}

// MARK: - Quiet Floating Score Pill (Retained only for legacy compatibility if referenced)

struct TableScorePill: View {
    let text: String
    var compact: Bool = false
    var action: (() -> Void)? = nil

    var body: some View {
        Group {
            if let action {
                Button {
                    HouseHaptics.light()
                    action()
                } label: {
                    pillBody
                }
                .buttonStyle(.plain)
            } else {
                pillBody
            }
        }
    }

    private var pillBody: some View {
        HStack(spacing: 5.5) {
            Text(text)
                .font(.system(size: compact ? 11.5 : 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(HousePalette.textPrimary)
                .lineLimit(1)
            if action != nil {
                Image(systemName: "list.bullet.rectangle")
                    .font(.system(size: compact ? 10 : 11.5, weight: .semibold))
                    .foregroundStyle(HousePalette.textSecondary)
            }
        }
        .padding(.horizontal, compact ? 10 : 12)
        .frame(height: compact ? 30 : 34)
        .background(HousePalette.chromeBg, in: Capsule(style: .circular))
        .overlay(
            Capsule(style: .circular)
                .strokeBorder(HousePalette.chromeHairline, lineWidth: 1)
        )
    }
}

// MARK: - Unified Symmetric 4:3 Table Seat Chair (Opponents AND You!)

/// Every seat at the Sunday card table — Grandpa, May, Frank, Jo, AND YOU — wears the
/// exact same compact 4:3 video chair (`92×69pt` iPad/Desktop, `64×48pt` iPhone/Mobile)
/// and receives the EXACT SAME exclusive `#F4B942` Turn Beacon when the table is waiting on them.
struct TableSeatPod: View {
    let name: String
    let videoState: SeatVideoState
    var seatID: String? = nil
    var isSelf: Bool = false
    var stat: String? = nil
    var cardCount: Int? = nil
    var isActiveTurn: Bool = false
    var turnLabel: String = "TURN"
    var beaconDirection: BeaconLightDirection = .down
    var isDealer: Bool = false
    /// Optional quiet peg/player color dot beside the name (NEVER a competing border ring!).
    var accentRing: Color? = nil
    /// Optional Nerts countdown badge + deck swatch.
    var nertsCount: Int? = nil
    var deckSwatch: String? = nil
    var callout: SeatCallout? = nil
    var calloutPlacement: SeatCalloutPlacement = .below
    var compact: Bool = false
    var horizontalCompact: Bool = false

    @Environment(LiveVideoManager.self) private var videoManager: LiveVideoManager?

    private var resolvedSeatID: String {
        seatID ?? name
    }

    private var videoWidth: CGFloat {
        if compact { return horizontalCompact ? 56 : 64 }
        return 92
    }

    private var videoHeight: CGFloat {
        if compact { return horizontalCompact ? 42 : 48 }
        return 69
    }

    private var monogram: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "?" }
        return String(first).uppercased()
    }

    private var warmAvatarTint: Color {
        if isSelf {
            return Color(red: 46.0 / 255.0, green: 88.0 / 255.0, blue: 72.0 / 255.0)
        }
        let hash = abs(name.unicodeScalars.reduce(17) { ($0 &* 31) &+ Int($1.value) })
        let tones: [Color] = [
            Color(red: 48.0 / 255.0, green: 86.0 / 255.0, blue: 72.0 / 255.0),
            Color(red: 72.0 / 255.0, green: 78.0 / 255.0, blue: 58.0 / 255.0),
            Color(red: 50.0 / 255.0, green: 74.0 / 255.0, blue: 88.0 / 255.0),
            Color(red: 82.0 / 255.0, green: 66.0 / 255.0, blue: 60.0 / 255.0),
        ]
        return tones[hash % tones.count]
    }

    /// Strict border exclusivity: ONLY `isActiveTurn` receives `#F4B942`.
    private var frameBorderColor: Color {
        if isActiveTurn { return HousePalette.beaconAmber }
        switch videoState {
        case .liveCamera(let speaking) where speaking,
             .liveAudioOnly(let speaking) where speaking:
            return HousePalette.liveEmerald.opacity(0.85)
        case .liveCamera:
            return HousePalette.hairlineStrong
        case .soloStandIn:
            return HousePalette.chromeHairline
        default:
            return HousePalette.hairline
        }
    }

    private var frameBorderWidth: CGFloat {
        isActiveTurn ? 2.5 : 1.0
    }

    var body: some View {
        ZStack {
            // Subtle directional inward felt light spill when this chair holds the Turn Beacon
            if isActiveTurn {
                beaconFeltSpill
            }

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
                    VStack(spacing: isActiveTurn ? (compact ? 11 : 14) : (compact ? 3 : 4)) {
                        if let callout {
                            SeatCalloutChip(callout: callout, compact: compact)
                        }
                        seatIdentityColumn
                    }
                case .trailing:
                    HStack(alignment: .center, spacing: compact ? 6 : 9) {
                        seatIdentityColumn
                        if let callout {
                            SeatCalloutChip(callout: callout, compact: compact)
                        }
                    }
                case .leading:
                    HStack(alignment: .center, spacing: compact ? 6 : 9) {
                        if let callout {
                            SeatCalloutChip(callout: callout, compact: compact)
                        }
                        seatIdentityColumn
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
    }

    private var beaconFeltSpill: some View {
        let offsetX: CGFloat = {
            switch beaconDirection {
            case .trailing: return compact ? 18 : 28
            case .leading: return compact ? -18 : -28
            default: return 0
            }
        }()
        let offsetY: CGFloat = {
            switch beaconDirection {
            case .down: return compact ? 18 : 26
            case .up: return compact ? -18 : -26
            default: return 0
            }
        }()
        return Ellipse()
            .fill(
                RadialGradient(
                    colors: [HousePalette.beaconAmber.opacity(0.18), .clear],
                    center: .center,
                    startRadius: 6,
                    endRadius: compact ? 48 : 70
                )
            )
            .frame(width: compact ? 96 : 140, height: compact ? 66 : 92)
            .offset(x: offsetX, y: offsetY)
            .allowsHitTesting(false)
    }

    private var statLineText: String? {
        var parts: [String] = []
        if let stat, !stat.isEmpty { parts.append(stat) }
        if let cardCount, cardCount > 0, !isSelf, nertsCount == nil {
            parts.append(cardCount == 1 ? "1 card" : "\(cardCount) cards")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var seatIdentityColumn: some View {
        VStack(spacing: compact ? 3 : 4.5) {
            ZStack {
                smallVideoWindow
            }
            .overlay(alignment: .top) {
                if isActiveTurn {
                    TurnBeaconPill(label: turnLabel, compact: compact)
                        .offset(y: compact ? -10 : -11)
                }
            }
            .overlay(alignment: .topTrailing) {
                if let nertsCount {
                    NertsCountdownBadge(count: nertsCount, compact: compact)
                        .offset(x: 9, y: -8)
                }
            }

            VStack(spacing: 1.5) {
                HStack(spacing: 4.5) {
                    if isDealer {
                        DealerPuckView(size: compact ? 15 : 18)
                    }
                    if let accentRing {
                        Circle()
                            .fill(accentRing)
                            .frame(width: compact ? 6.5 : 7.5, height: compact ? 6.5 : 7.5)
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 0.7))
                    }
                    if let deckSwatch {
                        CardBackView(nerts: deckSwatch, width: compact ? 13 : 18)
                    }
                    Text(name)
                        .font(.system(size: compact ? 12 : 14, weight: .bold))
                        .foregroundStyle(isActiveTurn ? HousePalette.beaconAmber : HousePalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                }

                if let line = statLineText {
                    Text(line)
                        .font(.system(size: compact ? 10.5 : 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(HousePalette.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                }
            }
        }
        .frame(minWidth: compact ? 66 : 96)
    }

    @ViewBuilder
    private var smallVideoWindow: some View {
        let radius: CGFloat = compact ? 9 : 11
        let _ = videoManager?.trackRevision ?? 0

        ZStack {
            #if canImport(WebRTC) && canImport(UIKit)
            if isSelf, case .liveCamera = videoState,
               let selfTrack = videoManager?.selfVideoTrack
            {
                LiveVideoTrackView(track: selfTrack, mirror: true)
            } else if !isSelf, case .liveCamera = videoState,
                      let liveTrack = videoManager?.remoteVideoTrack(for: resolvedSeatID)
            {
                LiveVideoTrackView(track: liveTrack, mirror: false)
            } else {
                fallbackSeatCanvas(radius: radius)
            }
            #else
            fallbackSeatCanvas(radius: radius)
            #endif

            // Dedicated non-overlapping corner status glyph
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
            color: isActiveTurn ? HousePalette.beaconAmber.opacity(0.46) : Color.black.opacity(0.32),
            radius: isActiveTurn ? 14 : 5,
            y: isActiveTurn ? 1 : 2
        )
    }

    @ViewBuilder
    private func fallbackSeatCanvas(radius: CGFloat) -> some View {
        switch videoState {
        case .soloStandIn:
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 13.0 / 255.0, green: 36.0 / 255.0, blue: 27.0 / 255.0),
                            Color(red: 7.0 / 255.0, green: 21.0 / 255.0, blue: 16.0 / 255.0),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Circle()
                .fill(warmAvatarTint.opacity(isSelf ? 0.56 : 0.42))
                .frame(width: videoHeight * 0.56, height: videoHeight * 0.56)
                .offset(x: compact ? -4 : -6, y: -2)
            Text(monogram)
                .font(.system(size: compact ? 14 : 20, weight: .bold, design: .serif))
                .foregroundStyle(isSelf ? HousePalette.textPrimary : HousePalette.textSecondary.opacity(0.92))
                .offset(x: compact ? -4 : -6, y: -2)

        case .liveCamera:
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [warmAvatarTint.opacity(0.92), warmAvatarTint.opacity(0.62)],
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
                .font(.system(size: compact ? 14 : 19, weight: .bold, design: .serif))
                .foregroundStyle(HousePalette.textPrimary.opacity(0.92))
                .offset(x: compact ? -4 : -5, y: -1)

        case .liveExternalCall:
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(HousePalette.well.opacity(0.88))
            Text(monogram)
                .font(.system(size: compact ? 13 : 19, weight: .bold, design: .serif))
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
                .font(.system(size: compact ? 8.5 : 10, weight: .semibold))
                .foregroundStyle(HousePalette.textSecondary.opacity(0.76))
                .padding(.horizontal, compact ? 3.5 : 4.5)
                .padding(.vertical, compact ? 2 : 2.5)
                .background(Color.black.opacity(0.54), in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))

        case .liveCamera(let speaking):
            Circle()
                .fill(speaking ? HousePalette.liveEmerald : HousePalette.liveEmerald.opacity(0.75))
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
                .foregroundStyle(HousePalette.textPrimary)
                .padding(compact ? 2.5 : 3.5)
                .background(Color.black.opacity(0.55), in: Circle())

        case .liveOffline:
            EmptyView()
        }
    }

    private var accessibilitySummary: String {
        var parts = [name]
        if isActiveTurn { parts.append(turnLabel) }
        if isDealer { parts.append("Dealer") }
        if let nertsCount { parts.append("\(nertsCount) Nerts left") }
        if let stat { parts.append(stat) }
        if let callout { parts.append(callout.text) }
        if videoState == .soloStandIn { parts.append("Camera off") }
        return parts.joined(separator: ", ")
    }
}

/// Tiny face-down card fan peeking on the rim of an opponent's chair (tells card count at a glance).
struct MiniHandFanBadge: View {
    let count: Int
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 2.5) {
            ZStack {
                ForEach(0..<min(3, max(1, count)), id: \.self) { idx in
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(HousePalette.backBurgundy)
                        .frame(width: compact ? 6.5 : 8, height: compact ? 9.5 : 11.5)
                        .overlay(
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .strokeBorder(HousePalette.cardIvory.opacity(0.75), lineWidth: 0.6)
                        )
                        .rotationEffect(.degrees(Double(idx - 1) * 11))
                        .offset(x: CGFloat(idx - 1) * 2.2)
                }
            }
            .frame(width: compact ? 13 : 16, height: compact ? 11 : 13)
            Text("\(count)")
                .font(.system(size: compact ? 9 : 10, weight: .bold).monospacedDigit())
                .foregroundStyle(HousePalette.textPrimary)
        }
        .padding(.horizontal, compact ? 4.5 : 5.5)
        .padding(.vertical, 2)
        .background(HousePalette.well.opacity(0.86), in: Capsule(style: .circular))
        .overlay(Capsule(style: .circular).strokeBorder(HousePalette.chromeHairline, lineWidth: 0.8))
    }
}

/// Bold Nerts countdown badge (`13` → `1`) turning urgent crimson at ≤ 3 cards.
struct NertsCountdownBadge: View {
    let count: Int
    var compact: Bool = false

    var body: some View {
        let urgent = count <= 3
        Text("\(count)")
            .font(.system(size: compact ? 10.5 : 12, weight: .black).monospacedDigit())
            .foregroundStyle(urgent ? Color.white : HousePalette.parchmentInk)
            .padding(.horizontal, compact ? 6 : 7.5)
            .padding(.vertical, compact ? 2 : 2.5)
            .background(
                urgent ? HousePalette.alertCoral : HousePalette.parchmentChip,
                in: Capsule(style: .circular)
            )
            .overlay(
                Capsule(style: .circular)
                    .strokeBorder(urgent ? Color.white.opacity(0.35) : HousePalette.dealerDiscBorder, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.35), radius: 3, y: 1)
    }
}

// MARK: - Felt-Side Seat Callout & Ceramic Ivory Dealer Chip (ZERO Amber!)

struct SeatCalloutChip: View {
    let callout: SeatCallout
    var compact: Bool = false

    var body: some View {
        switch callout.style {
        case .subtle:
            Text(callout.text)
                .font(.system(size: compact ? 11.5 : 12.5, weight: .semibold))
                .foregroundStyle(HousePalette.textSecondary.opacity(0.92))
                .lineLimit(1)
                .fixedSize()

        case .cue:
            Text(callout.text)
                .font(.system(size: compact ? 10.5 : 12, weight: .semibold))
                .foregroundStyle(HousePalette.parchmentChip)
                .lineLimit(1)
                .fixedSize()

        case .partner:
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
            // Warm linen parchment felt token (`Bid 5`, `1♣`, `1♦`, `Bidder`) — ZERO amber border!
            let isRedSuitCallout = callout.text.contains("♥") || callout.text.contains("♦")
            Text(callout.text)
                .font(.system(size: compact ? 10.5 : 12, weight: .bold))
                .foregroundStyle(isRedSuitCallout ? HousePalette.cardCrimson : HousePalette.parchmentInk)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, compact ? 8 : 10)
                .padding(.vertical, compact ? 2.5 : 3.5)
                .background(HousePalette.parchmentChip, in: Capsule(style: .circular))
                .overlay(
                    Capsule(style: .circular)
                        .strokeBorder(HousePalette.dealerDiscBorder, lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.28), radius: 3, y: 1)

        case .alert:
            Text(callout.text)
                .font(.system(size: compact ? 10.5 : 11.5, weight: .bold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, compact ? 8 : 10)
                .padding(.vertical, compact ? 2.5 : 3.5)
                .background(HousePalette.alertCoral, in: Capsule(style: .circular))
                .shadow(color: Color.black.opacity(0.28), radius: 3, y: 1)
        }
    }
}

/// The ONE dedicated, unoverloaded `#F4B942` Turn/Bid Beacon traveling across every chair
/// (Grandpa, May, Frank, Jo, AND YOUR OWN Self-Chair).
struct TurnBeaconPill: View {
    let label: String
    var compact: Bool = false

    var body: some View {
        HStack(spacing: compact ? 3.5 : 4.5) {
            Circle()
                .fill(HousePalette.beaconInk)
                .frame(width: compact ? 4.5 : 5.5, height: compact ? 4.5 : 5.5)
            Text(label.uppercased())
                .font(.system(size: compact ? 8.5 : 9.5, weight: .heavy))
                .tracking(0.55)
                .foregroundStyle(HousePalette.beaconInk)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, compact ? 7 : 9)
        .padding(.vertical, compact ? 2 : 2.8)
        .background(HousePalette.beaconAmber, in: Capsule(style: .circular))
        .shadow(color: Color.black.opacity(0.38), radius: 3, y: 1)
    }
}

/// Ceramic ivory milled Dealer `D` disc — ZERO amber!
struct DealerPuckView: View {
    var size: CGFloat = 20

    var body: some View {
        ZStack {
            Circle()
                .fill(HousePalette.dealerDiscBg)
                .shadow(color: Color.black.opacity(0.45), radius: 2.5, y: 1)
            Circle()
                .strokeBorder(HousePalette.dealerDiscBorder, lineWidth: 1.5)
            Circle()
                .strokeBorder(HousePalette.parchmentInk.opacity(0.16), style: StrokeStyle(lineWidth: 0.7, dash: [2, 2]))
                .padding(2.6)
            Text("D")
                .font(.system(size: size * 0.54, weight: .black, design: .serif))
                .foregroundStyle(HousePalette.parchmentInk)
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Dealer")
    }
}

// MARK: - Bottom Parlor Hand + Symmetric 4:3 Self-Chair Composition

/// Anchors YOUR identical 4:3 `TableSeatPod(isSelf: true)` right beside your central
/// held card fan on iPad/Desktop (left of fan for right-handed, right of fan for left-handed),
/// and on the `7:30` shoulder (`4:30` for left-handed) above your single-row fan on iPhone portrait.
struct ParlorPlayerDock<FanContent: View, UtilityContent: View>: View {
    let profile: TableLayoutProfile
    let handedness: Handedness
    let selfName: String
    let selfVideoState: SeatVideoState
    var selfSeatID: String? = nil
    var selfStat: String? = nil
    var isDealer: Bool = false
    var isActiveTurn: Bool = false
    var turnLabel: String = "YOUR TURN"
    var selfCallout: SeatCallout? = nil
    var accentRing: Color? = nil
    var nertsCount: Int? = nil
    var deckSwatch: String? = nil
    /// Optional view tucked right beside your Self-Chair (e.g. Cribbage Crib when You deal!).
    var selfCompanion: AnyView? = nil
    @ViewBuilder var utility: () -> UtilityContent
    @ViewBuilder var fan: () -> FanContent

    private var selfChairGroup: some View {
        HStack(alignment: .bottom, spacing: profile.isCompact ? 8 : 12) {
            if handedness == .left {
                if let selfCompanion { selfCompanion }
                selfChair
            } else {
                selfChair
                if let selfCompanion { selfCompanion }
            }
        }
    }

    private var selfChair: some View {
        TableSeatPod(
            name: selfName,
            videoState: selfVideoState,
            seatID: selfSeatID,
            isSelf: true,
            stat: selfStat,
            isActiveTurn: isActiveTurn,
            turnLabel: turnLabel,
            beaconDirection: .up,
            isDealer: isDealer,
            accentRing: accentRing,
            nertsCount: nertsCount,
            deckSwatch: deckSwatch,
            callout: selfCallout,
            calloutPlacement: profile.isCompact ? .trailing : .above,
            compact: profile.isCompact
        )
    }

    var body: some View {
        if profile.isCompact {
            VStack(spacing: 4) {
                HStack(alignment: .bottom, spacing: 8) {
                    if handedness == .left {
                        utility()
                        Spacer(minLength: 4)
                        selfChairGroup
                    } else {
                        selfChairGroup
                        Spacer(minLength: 4)
                        utility()
                    }
                }
                .padding(.horizontal, 12)

                fan()
            }
        } else {
            HStack(alignment: .bottom, spacing: profile.isLandscape ? 22 : 14) {
                if handedness == .left {
                    VStack(alignment: .leading, spacing: 8) {
                        utility()
                    }
                    .frame(minWidth: 96, alignment: .leading)

                    Spacer(minLength: 8)
                    fan()
                    Spacer(minLength: 8)

                    selfChairGroup
                        .padding(.bottom, 6)
                } else {
                    selfChairGroup
                        .padding(.bottom, 6)

                    Spacer(minLength: 8)
                    fan()
                    Spacer(minLength: 8)

                    VStack(alignment: .trailing, spacing: 8) {
                        utility()
                    }
                    .frame(minWidth: 96, alignment: .trailing)
                }
            }
            .padding(.horizontal, profile.isLandscape ? 24 : 16)
        }
    }
}

/// Legacy compatibility shim — renders your compact symmetric 4:3 Self-Chair instead of a 940px bar.
struct SelfSeatAnchorRow: View {
    let label: String
    var isDealer: Bool = false
    var isActiveTurn: Bool = false
    var turnLabel: String? = nil
    var roleTag: SeatCallout? = nil
    var trailingText: String? = nil
    var compact: Bool = false
    var showSelfPreview: Bool = false

    var body: some View {
        HStack(spacing: 10) {
            TableSeatPod(
                name: label,
                videoState: showSelfPreview ? .liveCamera(speaking: isActiveTurn) : .soloStandIn,
                isSelf: true,
                stat: trailingText,
                isActiveTurn: isActiveTurn,
                turnLabel: turnLabel ?? "YOUR TURN",
                beaconDirection: .up,
                isDealer: isDealer,
                callout: roleTag,
                calloutPlacement: .trailing,
                compact: compact
            )
            Spacer(minLength: 0)
        }
    }
}

struct DealAgainButton: View {
    let restart: () -> Void

    var body: some View {
        Button {
            HouseHaptics.medium()
            restart()
        } label: {
            HStack(spacing: 16) {
                ZStack {
                    CardBackView(width: 32).rotationEffect(.degrees(-12)).offset(x: -4, y: 1)
                    CardBackView(width: 32).rotationEffect(.degrees(5))
                }
                .accessibilityHidden(true)
                Text("Play again").font(.headline.bold())
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
        }
        .buttonStyle(InvitationButton())
        .frame(maxWidth: 260)
    }
}
