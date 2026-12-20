import SwiftUI
import FCHMobileCore

/// Unified native room shell hosting BOTH offline Solo play (via `SoloTableSession`)
/// and live family multiplayer (via `LiveHouseRoomState`) through the exact same
/// six native SwiftUI game views — zero WKWebView, zero bottom tab bar.
struct TableRoomView: View {
    @Bindable var session: HouseSessionModel
    @Environment(\.dismiss) private var dismiss
    @State private var showNewDealConfirm = false

    var body: some View {
        ZStack {
            FeltBackgroundView()

            switch session.activeTable {
            case .solo(let solo):
                VStack(spacing: 0) {
                    soloTopBar(solo)
                    soloIndicatorStrip
                    if let err = solo.lastError {
                        errorBanner(err)
                    }
                    gameCanvas(
                        snapshot: solo.view,
                        seatID: solo.humanSeatID,
                        isSolo: true
                    )
                }

            case .live(let room):
                VStack(spacing: 0) {
                    liveTopBar(room)
                    livePresenceAndMediaStrip(room)
                    if let err = room.lastError {
                        errorBanner(err)
                    }
                    if let activeView = room.activeGame {
                        gameCanvas(
                            snapshot: activeView,
                            seatID: room.yourSeatID ?? activeView.seat ?? session.humanDisplayName,
                            isSolo: false
                        )
                    } else {
                        liveLobbyView(room)
                    }
                }

            case .none:
                VStack(spacing: 14) {
                    Text("No table open")
                        .font(.system(.title3, design: .serif, weight: .bold))
                        .foregroundStyle(HousePalette.textPrimary)
                    Button("Back to Home") {
                        dismiss()
                    }
                    .buttonStyle(BrassPrimaryButtonStyle())
                    .frame(maxWidth: 220)
                }
            }
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .sheet(isPresented: $session.showQuickRulesSheet) {
            if let kind = currentGameKind {
                QuickRulesSheet(kind: kind)
                    .preferredColorScheme(.dark)
                    .tint(HousePalette.brass)
            }
        }
        .confirmationDialog("Start a Fresh Deal?", isPresented: $showNewDealConfirm, titleVisibility: .visible) {
            Button("Start New Deal", role: .destructive) {
                session.restartSoloGame()
            }
            Button("Keep Playing", role: .cancel) {}
        } message: {
            Text("This resets the current solo hand and deals fresh cards.")
        }
    }

    private var soloIndicatorStrip: some View {
        HStack(spacing: 5) {
            Image(systemName: "cpu")
                .font(.system(size: 9.5, weight: .semibold))
            Text("Solo Offline · Playing vs. Computer Tablemates")
                .font(.system(size: 10.5, weight: .semibold))
        }
        .foregroundStyle(HousePalette.textMuted)
        .padding(.bottom, 4)
    }

    private var currentGameKind: GameKind? {
        switch session.activeTable {
        case .solo(let solo): return solo.kind
        case .live(let room): return room.activeGame?.kind
        case .none: return nil
        }
    }

    // MARK: - Solo Top Chrome (Compact, Zero Clutter, 1-Tap 6-Game Switcher)

    private func soloTopBar(_ solo: SoloTableSession) -> some View {
        HStack(spacing: 6) {
            Button {
                HouseHaptics.light()
                session.leaveActiveTable()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "chevron.backward")
                        .font(.footnote.weight(.semibold))
                    Text("Games")
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(HousePalette.brass)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(HousePalette.well.opacity(0.78), in: Capsule())
                .overlay(Capsule().strokeBorder(HousePalette.hairline, lineWidth: 1))
                .fixedSize()
            }
            .buttonStyle(.plain)

            Spacer(minLength: 2)

            // Instant 6-Game Switcher Pill (crisp consistent capsule on both iOS and macOS)
            Menu {
                ForEach(GameKind.allCases) { kind in
                    Button {
                        HouseHaptics.selection()
                        session.switchSoloGame(to: kind)
                    } label: {
                        if kind == solo.kind {
                            Label(kind.title, systemImage: "checkmark")
                        } else {
                            Label(kind.title, systemImage: kind.sfSymbolName)
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(solo.kind.shortTitle)
                        .font(.system(size: 15, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(HousePalette.brass)
                }
            }
            .buttonStyle(.plain)
            #if os(macOS)
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            #endif
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(HousePalette.well.opacity(0.84), in: Capsule())
            .overlay(Capsule().strokeBorder(HousePalette.brass.opacity(0.40), lineWidth: 1))
            .fixedSize()

            Spacer(minLength: 2)

            HStack(spacing: 5) {
                topIconButton(systemName: "questionmark", accessibilityLabel: "Quick rules") {
                    session.showQuickRulesSheet = true
                }
                topIconButton(systemName: "arrow.clockwise", accessibilityLabel: "New deal") {
                    showNewDealConfirm = true
                }
                topIconButton(systemName: "slider.horizontal.3", accessibilityLabel: "My Deck") {
                    session.showPrefsSheet = true
                }
            }
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 6)
    }

    // MARK: - Live Family House Chrome

    private func liveTopBar(_ room: LiveHouseRoomState) -> some View {
        HStack(spacing: 8) {
            Button {
                HouseHaptics.light()
                session.leaveActiveTable()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.backward")
                        .font(.subheadline.weight(.semibold))
                    Text("Leave")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(HousePalette.brass)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(HousePalette.well.opacity(0.78), in: Capsule())
                .overlay(Capsule().strokeBorder(HousePalette.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            VStack(spacing: 1) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(room.isConnected ? HousePalette.liveEmerald : HousePalette.brass)
                        .frame(width: 7, height: 7)
                    Text(room.houseName)
                        .font(.system(size: 15, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)
                        .lineLimit(1)
                }
                Text(room.activeGame?.kind.shortTitle ?? room.connectionBadgeText)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(HousePalette.textSecondary)
            }

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                if room.activeGame != nil {
                    topIconButton(systemName: "questionmark", accessibilityLabel: "Quick rules") {
                        session.showQuickRulesSheet = true
                    }
                }
                topIconButton(systemName: "slider.horizontal.3", accessibilityLabel: "My Deck") {
                    session.showPrefsSheet = true
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }

    private func livePresenceAndMediaStrip(_ room: LiveHouseRoomState) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // Media quick controls synced straight to host room via `update_media_state`
                mediaPill(
                    icon: room.audioEnabled ? "mic.fill" : "mic.slash.fill",
                    label: room.audioEnabled ? "Mic On" : "Muted",
                    active: room.audioEnabled && !room.inExternalCall
                ) {
                    session.updateLiveMediaState(audio: !room.audioEnabled, externalCall: false)
                }

                mediaPill(
                    icon: room.videoEnabled ? "video.fill" : "video.slash.fill",
                    label: room.videoEnabled ? "Cam On" : "Audio Only",
                    active: room.videoEnabled && !room.inExternalCall
                ) {
                    session.updateLiveMediaState(video: !room.videoEnabled, externalCall: false)
                }

                mediaPill(
                    icon: "phone.fill",
                    label: room.inExternalCall ? "On Call" : "Other Call",
                    active: room.inExternalCall
                ) {
                    let next = !room.inExternalCall
                    session.updateLiveMediaState(
                        audio: next ? false : room.audioEnabled,
                        video: next ? false : room.videoEnabled,
                        externalCall: next
                    )
                }

                Rectangle()
                    .fill(HousePalette.hairline)
                    .frame(width: 1, height: 18)

                // Live seated family chips
                ForEach(room.seats) { seat in
                    let online = room.onlineSeatIDs.contains(seat.id)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(online ? HousePalette.liveEmerald : HousePalette.textMuted.opacity(0.45))
                            .frame(width: 6.5, height: 6.5)
                        Text(seat.name)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(seat.id == room.yourSeatID ? HousePalette.brass : HousePalette.textPrimary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(HousePalette.well.opacity(0.70), in: Capsule())
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
        }
    }

    private func mediaPill(icon: String, label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            HouseHaptics.light()
            action()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption2.weight(.bold))
                Text(label)
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(active ? HousePalette.brassInk : HousePalette.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(active ? HousePalette.brass : HousePalette.well.opacity(0.78), in: Capsule())
            .overlay(Capsule().strokeBorder(active ? Color.clear : HousePalette.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func liveLobbyView(_ room: LiveHouseRoomState) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 18) {
                VStack(spacing: 6) {
                    Text("Seated at \(room.houseName)")
                        .font(.system(size: 26, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)
                    Text(
                        room.isAdmin
                            ? "Pick a game below to deal everyone in."
                            : "Waiting for your host to deal the next game — or pick one below."
                    )
                    .font(.subheadline)
                    .foregroundStyle(HousePalette.textSecondary)
                    .multilineTextAlignment(.center)
                }
                .padding(.top, 18)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(GameKind.allCases) { kind in
                        Button {
                            HouseHaptics.medium()
                            session.startLiveGame(kind)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Image(systemName: kind.sfSymbolName)
                                    .font(.title3)
                                    .foregroundStyle(HousePalette.brass)
                                Text(kind.shortTitle)
                                    .font(.system(size: 16, weight: .bold, design: .serif))
                                    .foregroundStyle(HousePalette.textPrimary)
                                Text("\(kind.minPlayers)–\(kind.maxPlayers) players")
                                    .font(.caption)
                                    .foregroundStyle(HousePalette.textMuted)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(HousePalette.well.opacity(0.82), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(HousePalette.hairlineStrong, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: 500)
        }
    }

    // MARK: - Unified 6-Game Dispatch Canvas

    @ViewBuilder
    private func gameCanvas(snapshot: SeatViewSnapshot, seatID: String, isSolo: Bool) -> some View {
        switch snapshot.kind {
        case .pitch:
            if let state = snapshot.pitchState() {
                PitchGameView(
                    snapshot: snapshot,
                    state: state,
                    seatID: seatID,
                    isSolo: isSolo,
                    prefs: session.personalPrefs,
                    onAction: { session.submitTableAction($0) }
                )
            }
        case .rollingGreen:
            if let state = snapshot.rollingGreenState() {
                RollingGreenGameView(
                    snapshot: snapshot,
                    state: state,
                    seatID: seatID,
                    isSolo: isSolo,
                    prefs: session.personalPrefs,
                    onAction: { session.submitTableAction($0) }
                )
            }
        case .nerts:
            if let state = snapshot.nertsState() {
                NertsGameView(
                    snapshot: snapshot,
                    state: state,
                    seatID: seatID,
                    isSolo: isSolo,
                    prefs: session.personalPrefs,
                    onAction: { session.submitTableAction($0) }
                )
            }
        case .cribbage:
            if let state = snapshot.cribbageState() {
                CribbageGameView(
                    snapshot: snapshot,
                    state: state,
                    seatID: seatID,
                    isSolo: isSolo,
                    prefs: session.personalPrefs,
                    onAction: { session.submitTableAction($0) }
                )
            }
        case .bridge:
            if let state = snapshot.bridgeState() {
                BridgeGameView(
                    snapshot: snapshot,
                    state: state,
                    seatID: seatID,
                    isSolo: isSolo,
                    prefs: session.personalPrefs,
                    onAction: { session.submitTableAction($0) }
                )
            }
        case .tiles:
            if let state = snapshot.tilesState() {
                TilesGameView(
                    snapshot: snapshot,
                    state: state,
                    seatID: seatID,
                    isSolo: isSolo,
                    prefs: session.personalPrefs,
                    onAction: { session.submitTableAction($0) }
                )
            }
        }
    }

    private func topIconButton(systemName: String, accessibilityLabel: String, action: @escaping () -> Void) -> some View {
        Button {
            HouseHaptics.light()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(HousePalette.brass)
                .frame(width: 34, height: 34)
                .background(HousePalette.well.opacity(0.78), in: Circle())
                .overlay(Circle().strokeBorder(HousePalette.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(HousePalette.alertCoral)
            Text(message)
                .font(.caption.weight(.medium))
                .foregroundStyle(HousePalette.textPrimary)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(HousePalette.backBurgundy.opacity(0.92))
    }
}

// MARK: - Tailored Plain-Language Quick Rules Sheet

private struct QuickRulesSheet: View {
    let kind: GameKind
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackgroundView()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(kind.title)
                            .font(.system(size: 28, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)

                        ForEach(Array(bullets.enumerated()), id: \.offset) { idx, item in
                            HStack(alignment: .top, spacing: 12) {
                                Text("\(idx + 1)")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(HousePalette.brassInk)
                                    .frame(width: 24, height: 24)
                                    .background(HousePalette.brass, in: Circle())
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.0)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(HousePalette.textPrimary)
                                    Text(item.1)
                                        .font(.subheadline)
                                        .foregroundStyle(HousePalette.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(HousePalette.well.opacity(0.78), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(HousePalette.hairline, lineWidth: 1))
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Quick Rules")
            #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(HousePalette.brass)
                }
            }
        }
    }

    private var bullets: [(String, String)] {
        switch kind {
        case .pitch:
            return [
                ("Bid out of 13 points", "High (1), Low (1), Jack (1), Off-Jack (1), High Joker (1), Low Joker (1), Ten of Trump (1), Trump 3 (3), and Off-3 (3)."),
                ("Trump includes Jokers & same-color Jack/3", "If Hearts are trump, the Jack of Diamonds, 3 of Diamonds, and both Jokers count as Hearts trump!"),
                ("Secret partner", "In 5-handed Pitch, the high bidder calls a card. Whoever holds it quietly teams up with the bidder."),
                ("Make your bid or go set", "Take at least as many points as you bid; otherwise you lose your bid amount."),
            ]
        case .rollingGreen:
            return [
                ("Swirl to mix 4 decks", "Drag your finger across the felt circle to mix all 4 decks face down before dealing."),
                ("Draw & build sets", "Draw from the remaining circle, lay down 3-of-a-kind sets or runs, or play cards into the center."),
                ("Claim the center", "Grab center cards or discard to keep your hand moving until someone goes out."),
            ]
        case .nerts:
            return [
                ("Empty your Nerts pile first", "Your 13-card Nerts pile is the race — empty it and tap CALL NERTS! to end the round."),
                ("Build Ace → King in the center", "Everyone plays onto the shared center Ace piles at the same time (+1 point per card you play there)."),
                ("Stack alternating colors below", "Build your 4 work columns descending in alternating red/black colors, or flip 3 cards from your Stock."),
            ]
        case .cribbage:
            return [
                ("Tuck 2 cards into the Crib", "The dealer gets the extra 4-card Crib hand at the end of the round."),
                ("Peg up to 31", "Take turns playing cards while calling running totals. Score +2 for hitting 15 or 31, pairs, and runs; say Go when you can’t stay under 31."),
                ("Count your hand + Starter", "Every combination adding to 15 scores 2, pairs score 2, runs score 1 per card, and Nobs (Jack matching Starter suit) scores 1."),
            ]
        case .bridge:
            return [
                ("Bid tricks above 6", "A bid of 1♥ promises 7 tricks with Hearts as trump; 3NT promises 9 tricks with no trump."),
                ("Declarer plays Dummy (North)", "After the opening lead, Dummy lays their 13 cards face up. If you are Declarer, you tap cards for both South and Dummy (North)."),
                ("Follow suit & make your contract", "Always follow the led suit if you can. Making your contract scores below the line toward Game (100 pts)."),
            ]
        case .tiles:
            return [
                ("Place tiles & build words", "Tap a tile on your wooden rack, then tap a board square. Your first word must cover the center ★ star."),
                ("Use bonus squares", "2L / 3L multiply a single letter; 2W / 3W multiply the whole word."),
                ("Shared dictionary & free challenges", "Anyone can look up a word in the shared dictionary, and challenging an opponent’s word carries zero penalty."),
            ]
        }
    }
}
