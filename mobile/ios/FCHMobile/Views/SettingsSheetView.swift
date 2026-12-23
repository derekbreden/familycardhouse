import SwiftUI
import FCHMobileCore

struct SettingsSheetView: View {
    @Bindable var session: HouseSessionModel
    var isSolo: Bool = false
    @AppStorage(RoomAppearance.key) private var appearance = RoomAppearance.device
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @State private var originalName: String?
    @State private var confirmingReset = false
    @State private var wallTock = false
    @State private var wallTockToken = UUID()
    @FocusState private var editingName: Bool

    private func triggerWallTock() {
        HouseHaptics.soft()
        let token = UUID()
        wallTockToken = token
        if reduceMotion {
            wallTock = true
        } else {
            withAnimation(.easeOut(duration: 0.08)) {
                wallTock = true
            }
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(240))
            guard wallTockToken == token else { return }
            if reduceMotion {
                wallTock = false
            } else {
                withAnimation(.easeOut(duration: 0.16)) {
                    wallTock = false
                }
            }
        }
    }

    var body: some View {
        RoomSheet(title: "Settings") {
            VStack(spacing: 0) {
                DeckPreview(prefs: session.personalPrefs)
                if session.tableSnapshot?.kind == .tiles {
                    HStack(spacing: 5) {
                        let side: CGFloat = switch session.personalPrefs.indexSize {
                        case .standard: 36
                        case .large: 42
                        case .extraLarge: 49
                        }
                        WoodenLetter("Q", 10, side: side)
                        WoodenLetter("U", 1, side: side)
                        WoodenLetter("I", 1, side: side)
                        WoodenLetter("Z", 10, side: side)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 12)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [HousePalette.brandFeltGlow, HousePalette.brandFelt],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(HousePalette.brandWarmGold.opacity(0.32), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .padding(.top, 14)
            .padding(.bottom, 16)

            RoomGroup {
                RoomChoices(title: "Card & tile size", choices: IndexSize.allCases,
                            selection: $session.personalPrefs.indexSize, track: Room.sheet, label: \.label)
                RoomLine()
                RoomChoices(title: "Suit colors", choices: [false, true],
                            selection: $session.personalPrefs.highContrast, track: Room.sheet) { $0 ? "4-Color" : "Classic" }
                RoomLine()
                RoomChoices(title: "Playing hand", choices: Handedness.allCases,
                            selection: $session.personalPrefs.handedness, track: Room.sheet) { $0 == .left ? "Left" : "Right" }
                RoomLine()
                RoomChoices(title: "Appearance", choices: [RoomAppearance.light, .dark, .device],
                            selection: $appearance, track: Room.sheet) { option in
                    switch option {
                    case .light: "Light"
                    case .dark: "Dark"
                    case .device: "Device"
                    }
                }
            }

            if !isSolo {
                Text("Your seat & video")
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .padding(.top, 22).padding(.bottom, 10)
            } else {
                Spacer().frame(height: 14)
            }

            RoomGroup {
                ZStack {
                    if !editingName {
                        Button {
                            HouseHaptics.light()
                            editingName = true
                        } label: {
                            Color.clear
                                .frame(maxWidth: .infinity, minHeight: 54)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(RoomRowPressStyle())
                        .accessibilityLabel("Your name")
                        .accessibilityValue(session.personalPrefs.displayName.isEmpty ? "Not set" : session.personalPrefs.displayName)
                        .accessibilityHint("Double tap to edit")
                    }

                    HStack(spacing: 12) {
                        Text("Your name")
                            .font(.body)
                            .foregroundStyle(Room.ink)
                            .allowsHitTesting(false)
                        Spacer(minLength: 8)
                        let nameFontSize = CGFloat(PlayerName.fontSize(for: session.personalPrefs.displayName))
                        let nameTier = PlayerName.tierIndex(for: session.personalPrefs.displayName)
                        let plateShape = RoundedRectangle(cornerRadius: 7, style: .continuous)
                        let plateBorderColor: Color = wallTock
                            ? HousePalette.brandPlayGold
                            : (editingName ? Room.accent : Color(red: 194.0 / 255.0, green: 185.0 / 255.0, blue: 165.0 / 255.0))
                        TextField(
                            "Name",
                            text: $session.personalPrefs.displayName,
                            prompt: Text("Name")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(HousePalette.brandInk.opacity(0.45))
                        )
                        .font(.system(size: nameFontSize, weight: .semibold))
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.14), value: nameTier)
                        .focused($editingName)
                        .foregroundStyle(HousePalette.brandInk)
                        .tint(HousePalette.brandInk)
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.center)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        #if os(iOS)
                        .textContentType(.name)
                        #endif
                        .frame(width: 88, height: 34)
                        .frame(width: 96, height: 34)
                        .background(HousePalette.brandCreamCard, in: plateShape)
                        .overlay {
                            plateShape.strokeBorder(
                                plateBorderColor,
                                lineWidth: (wallTock || editingName) ? 2 : 1.1
                            )
                        }
                        .overlay(alignment: .trailing) {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(HousePalette.brandPlayGold)
                                .frame(width: 3, height: 22)
                                .padding(.trailing, 2)
                                .opacity(wallTock ? 1 : 0)
                                .allowsHitTesting(false)
                        }
                        .environment(\.colorScheme, .light)
                        .offset(x: wallTock && !reduceMotion ? 1.5 : 0)
                        .onChange(of: session.personalPrefs.displayName) { _, next in
                            let clamped = PlayerName.clampTyping(next)
                            if clamped != next {
                                session.personalPrefs.displayName = clamped
                                triggerWallTock()
                            }
                        }
                        .onSubmit { editingName = false }
                        .accessibilityLabel("Your name")
                        .accessibilityHidden(!editingName)
                    }
                    .frame(height: 54)
                    .allowsHitTesting(editingName)
                }
                if !isSolo {
                    RoomLine()
                    RoomChoices(title: "Video layout", choices: VideoLayoutPref.mobileCases,
                                selection: $session.personalPrefs.videoLayout, track: Room.sheet) {
                        switch $0 {
                        case .aroundTable: "Around table"
                        case .audioOnly: "Audio only"
                        case .externalCall: "On another call"
                        default: $0.label
                        }
                    }
                    if session.personalPrefs.videoLayout != .externalCall {
                        RoomLine()
                        RoomSwitch(title: "Join with microphone", isOn: $session.personalPrefs.autoJoinAudio)
                        if session.personalPrefs.videoLayout != .audioOnly {
                            RoomLine()
                            RoomSwitch(title: "Join with camera", isOn: $session.personalPrefs.autoJoinCamera)
                            RoomLine()
                            RoomSwitch(title: "Use less data for video", isOn: $session.personalPrefs.preferLowBandwidth)
                        }
                    }
                }
            }

            if !isSolo, let room = session.activeManagedRoom {
                Text("Your chair on other devices")
                    .font(.system(.title3, design: .serif, weight: .semibold))
                    .padding(.top, 22).padding(.bottom, 10)

                CrossDeviceSignInSection(
                    session: session,
                    room: room,
                    subtitle: "Sign in with Passkey, Apple, or Google so you walk straight back to your chair from Mac, iPad, or any browser.",
                    showSignOut: !room.isCloudHosted,
                    onSignedOut: { dismiss() }
                )
            }

            RoomGroup {
                RoomRow(title: "Reset settings", destructive: true) { confirmingReset = true }
                    .alert("Reset settings?", isPresented: $confirmingReset) {
                        Button("Reset settings", role: .destructive) {
                            editingName = false
                            session.personalPrefs = .default
                            appearance = .device
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text(isSolo
                             ? "Clear your name and restore the original card and appearance settings on this device?"
                             : "Clear your name and restore the original card, appearance, and video settings on this device?")
                    }
            }
            .padding(.top, 14)

            Text("Subscription & legal")
                .font(.system(.title3, design: .serif, weight: .semibold))
                .padding(.top, 22).padding(.bottom, 10)

            RoomGroup {
                if session.cloudSubscriptions.isSubscribed {
                    RoomRow(
                        title: "Manage subscription",
                        detail: "Manage or cancel in App Store Account Settings",
                        symbol: "creditcard"
                    ) {
                        Task { await session.cloudSubscriptions.showManageSubscriptions() }
                    }
                } else {
                    RoomRow(
                        title: "Always-on house",
                        detail: session.cloudSubscriptions.hasExpiredHostedHouse
                            ? "Subscription ended · Re-subscribe or save backup"
                            : "Details or restore purchases",
                        symbol: "cloud"
                    ) {
                        dismiss()
                        session.openAlwaysOnDetail()
                    }
                }
                RoomLine()
                RoomRow(title: "Privacy Policy", symbol: "hand.raised") {
                    openURL(CloudSubscriptionManager.privacyURL)
                }
                RoomLine()
                RoomRow(title: "Terms of Use", symbol: "doc.text") {
                    openURL(CloudSubscriptionManager.termsURL)
                }
            }
        }
        .onAppear { originalName = session.personalPrefs.displayName }
        .onDisappear {
            session.personalPrefs = session.personalPrefs.normalized()
            let name = session.personalPrefs.displayName
            guard let originalName, !name.isEmpty, name != originalName,
                  case .live(let room) = session.activeTable else { return }
            Task {
                do { try await session.updateSeat(.name(name), in: room) }
                catch { room.lastError = "Your name was saved here. The house couldn’t update your chair." }
            }
        }
    }
}

struct DeckPreview: View {
    let prefs: PersonalPrefs
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let cards: [PitchCard] = [
        .standard(suit: .spades, rank: 10),
        .standard(suit: .hearts, rank: 3),
        .standard(suit: .clubs, rank: 11),
        .standard(suit: .diamonds, rank: 13),
        .standard(suit: .hearts, rank: 14)
    ]

    var body: some View {
        let size: CGFloat = switch prefs.indexSize {
        case .standard: 68
        case .large: 81
        case .extraLarge: 94
        }
        let left = prefs.handedness == .left
        GeometryReader { proxy in
            let width = min(size, proxy.size.width * 0.31)
            let stride = min(width * 0.56, (proxy.size.width - width * 1.4) / 4)
            ZStack {
                ForEach(Array(Self.cards.enumerated()), id: \.element.id) { i, card in
                    let position = CGFloat(i - 2) * (left ? -1 : 1)
                    PlayingCardView(card: card, prefs: prefs, size: .preview, explicitWidth: width,
                                    directionalShadowX: -3)
                        .rotationEffect(.degrees(Double(position) * 7))
                        .offset(x: position * stride, y: position * position * 4 - 10)
                        .zIndex(Double(left ? -i : i))
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .frame(height: 190)
        .animation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.12), value: prefs.handedness)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: prefs.indexSize)
        .accessibilityHidden(true)
    }
}
