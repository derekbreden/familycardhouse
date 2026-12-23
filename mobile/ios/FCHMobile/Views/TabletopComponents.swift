import SwiftUI
import FCHMobileCore

// MARK: - Responsive Tabletop Viewport Profile

/// Aspect-aware layout profile across iPhone Portrait (393x852),
/// iPhone Landscape (852x393), iPad Portrait (834x1194), and iPad Landscape (1194x834).
enum TableLayoutProfile: Equatable, Sendable {
    case compactPortrait
    case phoneLandscape
    case padPortrait
    case padLandscape

    init(size: CGSize) {
        if size.height < 470 && size.width > size.height {
            self = .phoneLandscape
        } else if size.width >= 600 {
            self = size.width > size.height ? .padLandscape : .padPortrait
        } else {
            self = .compactPortrait
        }
    }

    var isPhoneLandscape: Bool { self == .phoneLandscape }
    var isCompact: Bool { self == .compactPortrait || self == .phoneLandscape }
    var isWide: Bool { self == .padPortrait || self == .padLandscape }
    var isLandscape: Bool { self == .padLandscape }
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

// MARK: - Shared table camera

struct TableCamera<Caption: View>: View {
    let seatID: String
    let isSelf: Bool
    let videoState: SeatVideoState
    let width: CGFloat
    let height: CGFloat
    let typeSize: CGFloat
    var playerName: String? = nil
    var highlight: Color? = nil
    var fullWidthDock: Bool = false
    var docked: Bool = false
    @ViewBuilder let caption: () -> Caption

    @Environment(LiveVideoManager.self) private var videoManager: LiveVideoManager?

    private var hasCamera: Bool {
        if case .liveCamera = videoState { return true }
        return false
    }

    private var crestMonogram: String? {
        let trimmed = (playerName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let ch = trimmed.first(where: { $0.isLetter || $0.isNumber }) else {
            return nil
        }
        return String(ch).localizedUppercase
    }

    private func placeholder(cornerRadius: CGFloat, plateHeight: CGFloat) -> some View {
        let isOffline = videoState == .liveOffline
        let feltColors: [Color] = isOffline
            ? [
                Color(red: 17.0 / 255.0, green: 48.0 / 255.0, blue: 37.0 / 255.0),
                Color(red: 11.0 / 255.0, green: 35.0 / 255.0, blue: 26.0 / 255.0),
                Color(red: 7.0 / 255.0, green: 24.0 / 255.0, blue: 18.0 / 255.0),
            ]
            : [
                Color(red: 21.0 / 255.0, green: 60.0 / 255.0, blue: 46.0 / 255.0),
                Color(red: 14.0 / 255.0, green: 44.0 / 255.0, blue: 33.0 / 255.0),
                Color(red: 8.0 / 255.0, green: 28.0 / 255.0, blue: 21.0 / 255.0),
            ]
        let crestBand = max(0, height - plateHeight)
        let crestDiameter = min(44, max(14, min(width * 0.44, crestBand * 0.68)))
        let innerShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        return ZStack {
            RadialGradient(
                colors: feltColors,
                center: UnitPoint(x: 0.5, y: 0.36),
                startRadius: 2,
                endRadius: max(width, height) * 0.78
            )
            RadialGradient(
                colors: [
                    HousePalette.brandWarmGold.opacity(isOffline ? 0.02 : 0.075),
                    .clear,
                ],
                center: UnitPoint(x: 0.5, y: 0.30),
                startRadius: 2,
                endRadius: max(width, height) * 0.56
            )
            innerShape
                .strokeBorder(Color.black.opacity(0.36), lineWidth: 2)
                .blur(radius: 2)
                .clipShape(innerShape)
            innerShape
                .strokeBorder(
                    isOffline
                        ? Color(red: 0.77, green: 0.84, blue: 0.80).opacity(0.08)
                        : HousePalette.brandWarmGold.opacity(0.14),
                    lineWidth: 1
                )

            if crestBand >= 14 {
                VStack(spacing: 0) {
                    ParlorSeatCrest(
                        monogram: crestMonogram,
                        videoState: videoState,
                        diameter: crestDiameter
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Color.clear.frame(height: plateHeight)
                }
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func feed(cornerRadius: CGFloat, plateHeight: CGFloat) -> some View {
        let _ = videoManager?.trackRevision ?? 0
        #if canImport(WebRTC) && canImport(UIKit)
        if isSelf, hasCamera, let selfTrack = videoManager?.selfVideoTrack {
            LiveVideoTrackView(track: selfTrack, mirror: true)
        } else if !isSelf, hasCamera, let track = videoManager?.remoteVideoTrack(for: seatID) {
            LiveVideoTrackView(track: track, mirror: false)
        } else {
            placeholder(cornerRadius: cornerRadius, plateHeight: plateHeight)
        }
        #else
        placeholder(cornerRadius: cornerRadius, plateHeight: plateHeight)
        #endif
    }

    var body: some View {
        let resolvedTypeSize: CGFloat = playerName.map {
            CGFloat(PlayerName.displayFontSize(for: $0, preferred: Double(typeSize)))
        } ?? typeSize
        let resolvedMinScale: CGFloat = playerName.map {
            CGFloat(PlayerName.minimumScaleFactor(for: $0, nominalSize: Double(resolvedTypeSize)))
        } ?? 0.8
        let cornerRadius = min(10, width * 0.11)
        let frame = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let fullWidthBar = (playerName != nil && width < 116) || fullWidthDock
        let islandRadius = min(7, resolvedTypeSize * 0.34)
        let plateShape = UnevenRoundedRectangle(
            topLeadingRadius: fullWidthBar ? 0 : islandRadius,
            bottomLeadingRadius: fullWidthBar ? cornerRadius : 0,
            bottomTrailingRadius: fullWidthBar ? cornerRadius : 0,
            topTrailingRadius: fullWidthBar ? 0 : islandRadius,
            style: .continuous
        )
        let outerPad: CGFloat = fullWidthBar ? 0 : min(10, width * 0.05)
        let innerPad: CGFloat = docked
            ? (fullWidthDock ? 7 : 8)
            : (fullWidthBar ? (width < 78 ? 2 : 3) : min(resolvedTypeSize * 0.48, 10))
        let verticalPad: CGFloat = docked ? 0 : max(2, resolvedTypeSize * 0.12)
        let plateHeight: CGFloat = docked
            ? 30
            : min(height * 0.44, resolvedTypeSize * 1.24 + verticalPad * 2)
        let plateOpacity: Double = docked ? 0.84 : 0.80
        let rimColor: Color = if let highlight {
            highlight
        } else if hasCamera {
            .white.opacity(0.22)
        } else if videoState == .liveOffline {
            Color(red: 0.77, green: 0.84, blue: 0.80).opacity(0.18)
        } else {
            HousePalette.brandWarmGold.opacity(0.30)
        }

        feed(cornerRadius: cornerRadius, plateHeight: plateHeight)
            .frame(width: width, height: height)
            .clipShape(frame)
            // Keep the moving turn marker outside the clipping mask of the feed.
            .overlay(alignment: .bottom) {
                caption()
                    .font(.system(size: resolvedTypeSize, weight: .semibold))
                    .lineLimit(1)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(resolvedMinScale)
                    .foregroundStyle(Color(red: 1, green: 0.98, blue: 0.93))
                    .padding(.horizontal, innerPad)
                    .padding(.vertical, verticalPad)
                    .frame(
                        minWidth: fullWidthBar ? width : min(width - outerPad * 2, 84),
                        maxWidth: fullWidthBar ? width : nil,
                        minHeight: docked ? 30 : nil
                    )
                    .background(Color(red: 0.012, green: 0.071, blue: 0.059).opacity(plateOpacity), in: plateShape)
                    .padding(.horizontal, outerPad)
                    .allowsHitTesting(false)
            }
            .overlay {
                frame.strokeBorder(rimColor, lineWidth: highlight == nil ? 1 : 2)
                    .allowsHitTesting(false)
            }
    }
}

/// Quiet brass-rimmed parlor monogram crest seated inside recessed wool-felt chairs
/// when no live video track is active. Live video replaces the entire mat immediately on start.
private struct ParlorSeatCrest: View {
    let monogram: String?
    let videoState: SeatVideoState
    let diameter: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var voiceBreathing = false

    private static let voiceEmerald = Color(red: 94.0 / 255.0, green: 230.0 / 255.0, blue: 153.0 / 255.0)
    private static let crestIvory = Color(red: 0.96, green: 0.91, blue: 0.78)
    private static let offlineMuted = Color(red: 0.78, green: 0.85, blue: 0.81)

    private var isVoice: Bool {
        if case .liveAudioOnly = videoState { return true }
        return false
    }

    private var isSpeakingVoice: Bool {
        if case .liveAudioOnly(let speaking) = videoState { return speaking }
        return false
    }

    private var rimColor: Color {
        switch videoState {
        case .liveOffline:
            return Self.offlineMuted.opacity(0.28)
        case .liveExternalCall:
            return HousePalette.brandWarmGold.opacity(0.54)
        case .liveAudioOnly(let speaking):
            return Self.voiceEmerald.opacity(speaking ? 0.72 : 0.56)
        case .liveCamera:
            return Self.voiceEmerald.opacity(0.48)
        case .soloStandIn:
            return HousePalette.brandWarmGold.opacity(0.46)
        }
    }

    @ViewBuilder
    private var crestEmblem: some View {
        switch videoState {
        case .liveExternalCall:
            Image(systemName: "phone.fill")
                .font(.system(size: diameter * 0.42, weight: .semibold))
                .foregroundStyle(HousePalette.brandWarmGold.opacity(0.90))
        default:
            let inkColor: Color = videoState == .liveOffline
                ? Self.offlineMuted.opacity(0.44)
                : Self.crestIvory.opacity(0.86)
            if let monogram {
                Text(monogram)
                    .font(.system(size: diameter * 0.48, weight: .semibold, design: .serif))
                    .foregroundStyle(inkColor)
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)
            } else {
                Image(systemName: "suit.diamond.fill")
                    .font(.system(size: diameter * 0.34, weight: .medium))
                    .foregroundStyle(
                        videoState == .liveOffline
                            ? Self.offlineMuted.opacity(0.38)
                            : HousePalette.brandWarmGold.opacity(0.76)
                    )
            }
        }
    }

    var body: some View {
        ZStack {
            if isVoice {
                Circle()
                    .strokeBorder(Self.voiceEmerald.opacity(isSpeakingVoice ? 0.68 : 0.52), lineWidth: 1.5)
                    .frame(width: diameter + 7, height: diameter + 7)
                    .scaleEffect(reduceMotion ? 1.04 : (voiceBreathing ? 1.15 : 0.97))
                    .opacity(reduceMotion ? (isSpeakingVoice ? 0.62 : 0.46) : (voiceBreathing ? 0.20 : (isSpeakingVoice ? 0.76 : 0.58)))
                    .shadow(color: Self.voiceEmerald.opacity(0.24), radius: 4)
                    .onAppear {
                        guard !reduceMotion else { return }
                        withAnimation(.easeInOut(duration: isSpeakingVoice ? 1.8 : 2.6).repeatForever(autoreverses: true)) {
                            voiceBreathing = true
                        }
                    }
                    .onDisappear {
                        voiceBreathing = false
                    }
                    .onChange(of: reduceMotion) { _, reduced in
                        if reduced {
                            var tx = Transaction(animation: nil)
                            tx.disablesAnimations = true
                            withTransaction(tx) { voiceBreathing = false }
                        } else {
                            withAnimation(.easeInOut(duration: isSpeakingVoice ? 1.8 : 2.6).repeatForever(autoreverses: true)) {
                                voiceBreathing = true
                            }
                        }
                    }
            }

            if videoState == .liveOffline {
                Circle()
                    .strokeBorder(rimColor, lineWidth: 1)
                    .frame(width: diameter, height: diameter)
            } else {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(red: 30.0 / 255.0, green: 74.0 / 255.0, blue: 56.0 / 255.0).opacity(0.72),
                                Color(red: 10.0 / 255.0, green: 30.0 / 255.0, blue: 22.0 / 255.0).opacity(0.88),
                            ],
                            center: UnitPoint(x: 0.38, y: 0.28),
                            startRadius: 1,
                            endRadius: diameter * 0.65
                        )
                    )
                    .frame(width: diameter, height: diameter)
                    .overlay(
                        Circle()
                            .strokeBorder(rimColor, lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.38), radius: 2.5, y: 1)
            }

            crestEmblem
        }
        .frame(width: diameter + 10, height: diameter + 10)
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
        if profile.isPhoneLandscape {
            if compactBetweenSideChairs {
                cardWidth = 52
                stepX = 30
                staggerY = 4
            } else {
                cardWidth = 56
                stepX = isSix ? 31 : 33
                staggerY = 4
            }
        } else if profile.isCompact {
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
        let pillBand: CGFloat = profile.isPhoneLandscape ? 19 : (profile.isCompact ? 24 : 28)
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

// MARK: - Unified Symmetric 4:3 Table Seat Chair (Opponents AND You!)

/// Every seat at the Sunday card table — Grandpa, May, Frank, Jo, AND YOU — wears the
/// exact same compact 4:3 video chair (`92×69pt` iPad/Desktop, `64×48pt` iPhone/Mobile)
/// and receives the EXACT SAME exclusive `#F4B942` Turn Beacon when the table is waiting on them.
struct TableSeatPod: View {
    let name: String
    let videoState: SeatVideoState
    var floorName: String? = nil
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
    /// Optional explicit uniform video size across every chair on a table.
    var videoSize: CGSize? = nil

    private var resolvedSeatID: String {
        seatID ?? name
    }

    private var videoWidth: CGFloat {
        if let videoSize { return videoSize.width }
        if compact { return horizontalCompact ? 78 : 80 }
        return 92
    }

    private var videoHeight: CGFloat {
        if let videoSize { return videoSize.height }
        if compact { return horizontalCompact ? 50 : 56 }
        return 69
    }

    private var cameraTypeSize: CGFloat {
        if let videoSize {
            return min(17, max(11, floor(videoSize.width * 0.13)))
        }
        return compact ? 12 : 14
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
                    VStack(spacing: compact ? 3 : 4) {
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
        let topBadgeInset: CGFloat = (compact && horizontalCompact) ? 9 : (compact ? 10 : 11)
        let horizontalBadgeInset: CGFloat = nertsCount != nil ? 9 : (compact ? 4 : 3)
        return VStack(spacing: compact ? 3 : 4.5) {
            TableCamera(
                seatID: resolvedSeatID, isSelf: isSelf, videoState: videoState,
                width: videoWidth, height: videoHeight, typeSize: cameraTypeSize,
                playerName: floorName ?? name,
                highlight: isActiveTurn ? HousePalette.beaconAmber : nil
            ) {
                Text(name)
                    .foregroundStyle(isActiveTurn ? HousePalette.beaconAmber : .white)
            }
            .shadow(color: isActiveTurn ? HousePalette.beaconAmber.opacity(0.46) : .black.opacity(0.32),
                    radius: isActiveTurn ? 14 : 5, y: isActiveTurn ? 1 : 2)
            .overlay(alignment: .top) {
                if isActiveTurn {
                    TurnBeaconPill(label: turnLabel, compact: compact)
                        .offset(y: -topBadgeInset)
                }
            }
            .overlay(alignment: .topTrailing) {
                if let nertsCount {
                    NertsCountdownBadge(count: nertsCount, compact: compact)
                        .offset(x: 8, y: -7)
                }
            }
            .padding(.top, topBadgeInset)
            .padding(.horizontal, horizontalBadgeInset)

            if isDealer || accentRing != nil || deckSwatch != nil || statLineText != nil {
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
                    if let line = statLineText {
                        Text(line)
                            .font(.system(size: compact ? 10.5 : 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(HousePalette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)
                    }
                }
            }
        }
        .frame(minWidth: compact ? 78 : 96)
    }

    private var accessibilitySummary: String {
        var parts = [name]
        if isActiveTurn { parts.append(turnLabel) }
        if isDealer { parts.append("Dealer") }
        if let nertsCount { parts.append("\(nertsCount) Nerts left") }
        if let stat, !stat.isEmpty { parts.append(stat) }
        if let cardCount, cardCount > 0, !isSelf, nertsCount == nil,
           !(stat?.localizedCaseInsensitiveContains("card") ?? false) {
            parts.append(cardCount == 1 ? "1 card" : "\(cardCount) cards")
        }
        if let callout { parts.append(callout.text) }
        if videoState == .soloStandIn { parts.append("Camera off") }
        return parts.joined(separator: ", ")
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
            Text(PlayingSuit.applyingTextPresentation(to: callout.text))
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
    var selfFloorName: String? = nil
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
            floorName: selfFloorName,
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
            compact: profile.isCompact,
            horizontalCompact: profile.isPhoneLandscape
        )
    }

    var body: some View {
        if profile.isCompact {
            VStack(spacing: profile.isPhoneLandscape ? 2 : 4) {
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

// MARK: - Unobtrusive Non-Reflowing Table Toast Center

@MainActor
@Observable
final class TableToastCenter {
    enum Tone: Equatable {
        case info
        case warning
        case error
    }

    struct Toast: Equatable, Identifiable {
        let id = UUID()
        let key: String
        let title: String
        let detail: String?
        let tone: Tone
    }

    var current: Toast?
    private var lastKey: String?
    private var dismissTask: Task<Void, Never>?

    func post(key: String, title: String, detail: String? = nil, tone: Tone = .info, duration: Double = 4.2) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let dedupe = key.isEmpty ? "\(tone)|\(cleanTitle)|\(detail ?? "")" : key
        guard lastKey != dedupe else { return }
        lastKey = dedupe
        dismissTask?.cancel()
        let cleanDetail = detail?.trimmingCharacters(in: .whitespacesAndNewlines)
        let toast = Toast(
            key: dedupe,
            title: cleanTitle,
            detail: (cleanDetail?.isEmpty == false) ? cleanDetail : nil,
            tone: tone
        )
        current = toast
        if duration > 0 {
            let toastID = toast.id
            dismissTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(Int(duration * 1000)))
                guard !Task.isCancelled, self?.current?.id == toastID else { return }
                self?.current = nil
            }
        }
    }

    func clear(resetKey: Bool = false) {
        dismissTask?.cancel()
        dismissTask = nil
        current = nil
        if resetKey {
            lastKey = nil
        }
    }
}
