import SwiftUI
import FCHMobileCore

struct JoinFamilyTableView: View {
    @Bindable var session: HouseSessionModel
    @State private var name = ""
    @State private var joinAudio = true
    @State private var joinCamera = true
    @State private var nameError: String? = nil
    @State private var wallTock = false
    @State private var wallTockToken = UUID()
    @State private var renaming: HouseBookmark?
    @State private var renameText = ""
    @State private var removing: HouseBookmark?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @FocusState private var focused: Field?
    private enum Field { case invite, name }

    private static let feltWarning = Color(red: 1, green: 170.0 / 255.0, blue: 163.0 / 255.0)

    private func syncDoorwayDefaults() {
        let prefs = session.personalPrefs
        let external = prefs.videoLayout == .externalCall
        joinAudio = !external && prefs.autoJoinAudio
        joinCamera = !external && prefs.videoLayout != .audioOnly && prefs.autoJoinCamera
        nameError = nil
    }

    private var doorwayScene: HouseScene {
        guard let stage = session.doorway?.stage else { return .sunsetValley }
        switch stage {
        case .porch, .waitingForHost:
            return .frontDoor
        case .failed, .ended:
            return .houseClosed
        default:
            return .sunsetValley
        }
    }

    var body: some View {
        FullBleedTopContainer { fullSize, topInset in
            let visibleHeight = max(
                fullSize.width * 316 / 1440,
                min(198, fullSize.width * 0.315, (fullSize.height - topInset) * 0.25)
            )
            ScrollView {
                VStack(spacing: 0) {
                    HouseSceneHeader(doorwayScene, topBleed: topInset)
                        .frame(height: visibleHeight + topInset)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: doorwayScene)
                        .overlay(alignment: .topLeading) {
                            Button {
                                HouseHaptics.light()
                                if session.doorway != nil {
                                    session.cancelDoorway()
                                } else {
                                    dismiss()
                                }
                            } label: {
                                Image(systemName: "chevron.left")
                                    .font(.headline.weight(.semibold))
                                    .foregroundStyle(HousePalette.brandCreamText)
                                    .frame(width: 34, height: 34)
                                    .background(HousePalette.brandFelt, in: Circle())
                                    .frame(width: 48, height: 48)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(FeltChromePressStyle(cornerRadius: 24))
                            .accessibilityLabel("Back")
                            .padding(.leading, 6)
                            .padding(.top, topInset + 4)
                        }
                    VStack(spacing: 0) {
                        if let context = session.doorway {
                            doorway(context)
                        } else {
                            invitation
                            if !session.savedHouses.isEmpty {
                                savedTablesSection
                            }
                        }
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 364)
                    .padding(.horizontal, 28)
                    .padding(.top, 8)
                    .padding(.bottom, 30)
                }
                .frame(maxWidth: .infinity)
                .foregroundStyle(HousePalette.brandCreamText)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .ignoresSafeArea(edges: .top)
        }
        .background(FeltBackgroundView(style: .houseMelt))
        .foregroundStyle(HousePalette.brandCreamText)
        .onAppear {
            name = session.personalPrefs.displayName
            syncDoorwayDefaults()
        }
        .onChange(of: session.personalPrefs.displayName) { _, next in name = next }
        .onChange(of: session.doorway?.id) { _, _ in syncDoorwayDefaults() }
        .onChange(of: name) { _, next in
            let clamped = PlayerName.clampTyping(next)
            if clamped != next {
                name = clamped
                triggerWallTock()
            }
            if nameError != nil { nameError = nil }
        }
        .alert("Rename saved table", isPresented: Binding(
            get: { renaming != nil }, set: { if !$0 { renaming = nil } }
        ), presenting: renaming) { house in
            TextField("Table name", text: $renameText)
                .autocorrectionDisabled()
            Button("Save") { session.renameBookmark(house, to: renameText) }
                .disabled(renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if house.localName != nil, house.reportedHouseName != nil {
                Button("Use house name") { session.renameBookmark(house, to: nil) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { house in
            if let name = house.reportedHouseName {
                Text("The house is called “\(name)”. Your name for it stays on this device.")
            } else {
                Text("Your name for this table stays on this device.")
            }
        }
        .alert("Forget this table?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { house in
            Button("Forget \(house.savedName)", role: .destructive) { session.removeBookmark(house) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("You’ll need an invitation to return on this device.")
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden()
        #endif
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(.largeTitle, design: .serif, weight: .semibold))
            .foregroundStyle(HousePalette.brandCreamText)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 4).padding(.bottom, 18)
    }

    private func inviteFieldBackground(_ isFocused: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return shape
            .fill(HousePalette.brandCreamCard)
            .overlay(
                shape.strokeBorder(
                    isFocused ? HousePalette.brandPlayGold : HousePalette.brandInk.opacity(0.16),
                    lineWidth: isFocused ? 2.5 : 1
                )
            )
            .shadow(
                color: isFocused ? HousePalette.brandPlayGold.opacity(0.38) : .black.opacity(0.24),
                radius: isFocused ? 8 : 10,
                y: isFocused ? 0 : 4
            )
    }

    private var guestNote: some View {
        Text("Guests play free. No account needed.")
            .font(.subheadline)
            .foregroundStyle(HousePalette.brandSageText)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 18)
    }

    @ViewBuilder private var invitation: some View {
        Text("Family Cardhouse")
            .font(.headline)
            .foregroundStyle(HousePalette.brandSageText)
            .padding(.top, 4)

        Text("Join a family table")
            .font(.system(.largeTitle, design: .serif, weight: .semibold))
            .foregroundStyle(HousePalette.brandCreamText)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 4)
            .padding(.bottom, 26)

        Button {
            focused = nil
            session.showQRScanner = true
        } label: {
            Label("Scan the host’s QR code", systemImage: "qrcode.viewfinder")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(InvitationButton())

        HStack(spacing: 12) {
            Rectangle()
                .fill(HousePalette.brandCreamText.opacity(0.20))
                .frame(height: 1)
            Text("or")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(HousePalette.brandSageText)
            Rectangle()
                .fill(HousePalette.brandCreamText.opacity(0.20))
                .frame(height: 1)
        }
        .padding(.vertical, 22)

        Text("Paste an invite link or house address")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(HousePalette.brandCreamText.opacity(0.92))
            .padding(.bottom, 10)

        HStack(spacing: 8) {
            TextField(
                "Invite link or house address",
                text: $session.inviteInput,
                prompt: Text("yourfamily.familycardhouse.com")
                    .foregroundStyle(HousePalette.brandInk.opacity(0.50))
            )
            .textFieldStyle(.plain)
            .focused($focused, equals: .invite)
            .multilineTextAlignment(.leading)
            .foregroundStyle(HousePalette.brandInk)
            .tint(HousePalette.brandFelt)
            .autocorrectionDisabled()
            #if os(iOS)
            .keyboardType(.URL).textInputAutocapitalization(.never)
            #endif
            .submitLabel(.go)
            .onSubmit { session.joinFromInput() }
            .onChange(of: session.inviteInput) { _, _ in session.inviteErrorMessage = nil }

            if session.inviteInput.isEmpty {
                PasteButton(payloadType: String.self) { values in
                    session.inviteInput = values.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                }
                .buttonBorderShape(.roundedRectangle(radius: 8))
                .tint(HousePalette.brandFelt)
                .foregroundStyle(HousePalette.brandCreamText)
                .fixedSize()
            } else {
                Button {
                    session.inviteInput = ""
                    focused = .invite
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(HousePalette.brandInk.opacity(0.55))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(RoomRowPressStyle(cornerRadius: 10))
                .accessibilityLabel("Clear link")
            }
        }
        .padding(.leading, 14).padding(.trailing, 7)
        .frame(minHeight: 52)
        .background(inviteFieldBackground(focused == .invite))
        .environment(\.colorScheme, .light)

        if let error = session.inviteErrorMessage {
            Text(error)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Self.feltWarning)
                .multilineTextAlignment(.center)
                .padding(.top, 12)
        }

        if !session.inviteInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Button("Open invitation") { session.joinFromInput() }
                .buttonStyle(InvitationButton())
                .padding(.top, 14)
        }

        guestNote
    }

    private var savedTablesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Saved tables")
                .font(.system(.title3, design: .serif, weight: .semibold))
                .foregroundStyle(HousePalette.brandCreamText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 28)

            VStack(spacing: 0) {
                ForEach(Array(session.savedHouses.enumerated()), id: \.element.id) { idx, house in
                    if idx > 0 {
                        Rectangle()
                            .fill(HousePalette.brandCreamText.opacity(0.14))
                            .frame(height: 1)
                            .padding(.horizontal, 14)
                    }
                    bookmark(house)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.black.opacity(0.22))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(HousePalette.brandCreamText.opacity(0.16), lineWidth: 1)
                    )
            )
        }
    }

    private func game(_ context: DoorwayContext, house: String) -> some View {
        VStack(spacing: 8) {
            if let plan = context.invitation {
                let rules = HouseRules(plan.game, seats: plan.expectedPlayers, saved: plan.rules)
                Text(house)
                    .font(.headline)
                    .foregroundStyle(HousePalette.brandSageText)
                Text(plan.title ?? plan.game.title)
                    .font(.system(.largeTitle, design: .serif, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                GameMiniature(rules: rules, cardWidth: 54, prefs: session.personalPrefs)
                    .accessibilityHidden(true)
                    .padding(.vertical, 12)
                let details = rules.invitationSummary(players: plan.expectedPlayers, inProgress: plan.inProgress == true)
                if !details.isEmpty {
                    Text(details).font(.subheadline.bold())
                }
                if !context.returningPlayer && (plan.inProgress == true || plan.full == true) {
                    Text(plan.inProgress == true ? "You can still join the call." : "All seats are taken. You can still join the call.")
                        .foregroundStyle(HousePalette.brandSageText)
                }
            } else {
                Text(house)
                    .font(.system(.largeTitle, design: .serif, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.bottom, 22)
    }

    private func porchAuthBlock(_ porch: PorchInfoResponse) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Rectangle()
                    .fill(HousePalette.brandCreamText.opacity(0.20))
                    .frame(height: 1)
                Text("or sign in")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(HousePalette.brandSageText)
                Rectangle()
                    .fill(HousePalette.brandCreamText.opacity(0.20))
                    .frame(height: 1)
            }
            .padding(.top, 16)
            .padding(.bottom, 2)

            Button {
                HouseHaptics.light()
                focused = nil
                session.signInOnPorch(provider: "passkey", joinAudio: joinAudio, joinCamera: joinCamera)
            } label: {
                HStack(spacing: 8) {
                    if session.porchAuthBusy {
                        ProgressView().tint(HousePalette.brandCreamText)
                    } else {
                        Image(systemName: "person.badge.key.fill")
                    }
                    Text("Sign in with Passkey")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(HousePalette.brandCreamText)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(HousePalette.brandCreamText.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(HousePalette.brandCreamText.opacity(0.32), lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(FeltChromePressStyle(cornerRadius: 12))
            .disabled(session.porchAuthBusy)

            VStack(spacing: 10) {
                Button {
                    HouseHaptics.light()
                    focused = nil
                    session.signInOnPorch(provider: "apple", joinAudio: joinAudio, joinCamera: joinCamera)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "apple.logo")
                            .font(.system(size: 16, weight: .semibold))
                        Text("Sign in with Apple")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Color.black, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(FeltChromePressStyle(cornerRadius: 12))
                .disabled(session.porchAuthBusy)

                if porch.authProviders.google {
                    Button {
                        HouseHaptics.light()
                        focused = nil
                        session.signInOnPorch(provider: "google", joinAudio: joinAudio, joinCamera: joinCamera)
                    } label: {
                        HStack(spacing: 8) {
                            Text("G")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundStyle(Color(red: 0.26, green: 0.52, blue: 0.96))
                            Text("Sign in with Google")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color(red: 0.12, green: 0.12, blue: 0.12))
                        }
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(FeltChromePressStyle(cornerRadius: 12))
                    .disabled(session.porchAuthBusy)
                }
            }
        }
    }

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

    private func submit() { submit(callOnly: false) }

    private func submit(callOnly: Bool) {
        let needsName: Bool = switch session.doorway?.stage {
        case .readyToEnter, .porch: true
        default: false
        }
        if needsName, PersonalPrefs.sanitizeDisplayName(name).isEmpty {
            nameError = "Enter your name so the host knows who’s at the door."
            focused = .name
            return
        }
        nameError = nil
        focused = nil
        session.confirmDoorwayJoin(guestName: name, callOnly: callOnly, joinAudio: joinAudio, joinCamera: joinCamera)
    }

    @ViewBuilder private func entry(_ title: String) -> some View {
        if session.personalPrefs.videoLayout == .externalCall {
            Text("On another call").foregroundStyle(HousePalette.brandSageText)
        } else {
            HStack(spacing: 10) {
                InvitationSwitch(title: "Mic", enabled: $joinAudio)
                InvitationSwitch(title: "Camera", enabled: $joinCamera)
            }
        }
        Button(title, action: submit)
            .buttonStyle(InvitationButton()).padding(.top, 18)
    }

    @ViewBuilder private func doorway(_ context: DoorwayContext) -> some View {
        switch context.stage {
        case .loadingInfo:
            ProgressView("Opening the front door…").tint(.white).padding(.top, 24)
        case let .porch(porch, pendingAuth):
            VStack(spacing: 6) {
                Text(porch.houseName)
                    .font(.system(.largeTitle, design: .serif, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("Ring the bell to come in.")
                    .font(.subheadline)
                    .foregroundStyle(HousePalette.brandSageText)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 18)

            Text("Your name at the table")
                .font(.body.weight(.semibold))
                .foregroundStyle(HousePalette.brandCreamText)
                .padding(.bottom, 10)
            doorwaySelfSeatPreview
                .padding(.bottom, nameError == nil ? 16 : 8)
            if let nameError {
                Text(nameError)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Self.feltWarning)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 12)
            }
            let cleanName = PersonalPrefs.sanitizeDisplayName(name)
            entry(cleanName.isEmpty ? "Knock on the door" : "Knock on the door as \(cleanName)")

            if let pendingAuth {
                let providerLabel = pendingAuth.provider == "apple" ? "Apple" : "Google"
                VStack(spacing: 6) {
                    Text("Signed in with \(providerLabel). Knock so the host can let you in and remember your chair.")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(HousePalette.brandCreamText)
                        .multilineTextAlignment(.center)
                    Button {
                        HouseHaptics.light()
                        session.clearPendingPorchAuth()
                    } label: {
                        Text("Use name only")
                            .font(.footnote.weight(.semibold))
                            .underline()
                            .foregroundStyle(HousePalette.brandPlayGold)
                            .frame(minHeight: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(FeltChromePressStyle())
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(HousePalette.brandPlayGold.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(HousePalette.brandPlayGold.opacity(0.42), lineWidth: 1)
                )
                .padding(.top, 14)
            } else {
                porchAuthBlock(porch)
            }

            if let authErr = session.porchAuthError {
                Text(authErr)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Self.feltWarning)
                    .multilineTextAlignment(.center)
                    .padding(.top, 10)
            }

            Text("No account needed to knock. Once let in, your chair stays here.")
                .font(.footnote)
                .foregroundStyle(HousePalette.brandSageText)
                .multilineTextAlignment(.center)
                .padding(.top, 14)

        case let .readyToEnter(house, knock):
            game(context, house: house)
            Text("Your name at the table")
                .font(.body.weight(.semibold))
                .foregroundStyle(HousePalette.brandCreamText)
                .padding(.bottom, 10)
            doorwaySelfSeatPreview
                .padding(.bottom, nameError == nil ? 16 : 8)
            if let nameError {
                Text(nameError)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Self.feltWarning)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 12)
            }
            let destination = context.joinsGame ? context.invitation?.game.shortTitle ?? "game" : "the call"
            let cleanName = PersonalPrefs.sanitizeDisplayName(name)
            let asSuffix = cleanName.isEmpty ? "" : " as \(cleanName)"
            entry(knock ? "Knock to join \(destination)\(asSuffix)" : "Join \(destination)\(asSuffix)")
            if context.joinsGame {
                Button { submit(callOnly: true) } label: {
                    Text(knock ? "Knock to join the call only" : "Just join the call")
                        .underline()
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .contentShape(Rectangle())
                }
                .buttonStyle(FeltChromePressStyle())
                .padding(.top, 8)
            }
        case let .returning(house, seat, _):
            game(context, house: house)
            if context.joinsGame, let game = context.invitation?.game {
                entry("Join \(game.shortTitle) as \(seat)")
                Button {
                    session.confirmDoorwayJoin(guestName: seat, callOnly: true, joinAudio: joinAudio, joinCamera: joinCamera)
                } label: {
                    Text("Just join the call")
                        .underline()
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .contentShape(Rectangle())
                }
                .buttonStyle(FeltChromePressStyle())
            } else {
                entry(context.invitation == nil || context.returningPlayer ? "Return as \(seat)" : "Join the call as \(seat)")
            }
            if context.invite.privateSeatToken == nil && !context.invite.inviteCode.isEmpty {
                Button {
                    name = ""
                    session.beginJoinFlow(from: context.invite, asNewGuest: true)
                } label: {
                    Text("Join as someone else")
                        .underline()
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(FeltChromePressStyle())
                .padding(.top, 6)
            }
        case .submitting, .connecting:
            ProgressView("Pulling up your chair…").tint(.white).padding(.top, 24)
        case let .waitingForHost(house):
            Text(house).font(.headline).foregroundStyle(HousePalette.brandSageText)
            if let plan = context.invitation {
                Text(plan.title ?? plan.game.title)
                    .font(.system(.largeTitle, design: .serif, weight: .semibold))
            }
            CardBackView(width: 92).rotationEffect(.degrees(7)).padding(.vertical, 40)
            Text("Waiting for the host to let you in.")
                .font(.system(.title2, design: .serif, weight: .semibold))
        case .failed(let message):
            heading("Can’t reach the table")
            Text(message).foregroundStyle(HousePalette.brandSageText).padding(.bottom, 22)
            Button("Try again") { session.beginJoinFlow(from: context.invite) }
                .buttonStyle(InvitationButton())
            Button {
                session.cancelDoorway()
            } label: {
                Text("Use another invitation")
                    .underline()
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(FeltChromePressStyle())
            .padding(.top, 6)
        case .ended(let message):
            heading("Couldn’t join the table")
            Text(message).foregroundStyle(HousePalette.brandSageText).padding(.bottom, 22)
            Button("Use another invitation") { session.cancelDoorway() }
                .buttonStyle(InvitationButton())
        }
    }

    private var doorwaySelfSeatPreview: some View {
        let nameFontSize = CGFloat(PlayerName.fontSize(for: name))
        let nameTier = PlayerName.tierIndex(for: name)
        let frameShape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let plateShape = UnevenRoundedRectangle(
            topLeadingRadius: 9,
            bottomLeadingRadius: 0,
            bottomTrailingRadius: 0,
            topTrailingRadius: 9,
            style: .continuous
        )
        let external = session.personalPrefs.videoLayout == .externalCall
        let cameraOn = !external && joinCamera
        let audioOnly = !external && !joinCamera && joinAudio
        let iconName = external ? "phone.fill" : (cameraOn ? "video.fill" : "video.slash")
        let outerBorderColor: Color = nameError != nil
            ? Self.feltWarning
            : (focused == .name ? HousePalette.brandPlayGold : HousePalette.brandCreamText.opacity(0.28))

        return ZStack(alignment: .bottom) {
            LinearGradient(
                colors: [Color(red: 0.12, green: 0.24, blue: 0.20), Color(red: 0.04, green: 0.13, blue: 0.11)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .overlay {
                HStack(spacing: 6) {
                    Image(systemName: iconName)
                    if audioOnly {
                        Image(systemName: "mic.fill")
                            .foregroundStyle(HousePalette.liveEmerald)
                    }
                }
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.white.opacity(cameraOn ? 0.80 : 0.60))
                .padding(.bottom, 34)
                .accessibilityHidden(true)
            }

            TextField(
                "Your name",
                text: $name,
                prompt: Text("Your name")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(HousePalette.brandInk.opacity(0.45))
            )
            .font(.system(size: nameFontSize, weight: .semibold))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.14), value: nameTier)
            .autocorrectionDisabled()
            .textFieldStyle(.plain)
            .focused($focused, equals: .name)
            .multilineTextAlignment(.center)
            .foregroundStyle(HousePalette.brandInk)
            .tint(HousePalette.brandInk)
            .frame(width: 88, height: 38)
            .frame(width: 96, height: 38)
            .background(HousePalette.brandCreamCard, in: plateShape)
            .overlay(alignment: .trailing) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(HousePalette.brandPlayGold)
                    .frame(width: 3, height: 24)
                    .padding(.trailing, 2)
                    .opacity(wallTock ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .environment(\.colorScheme, .light)
            .offset(x: wallTock && !reduceMotion ? 1.5 : 0)
            .submitLabel(.go)
            .onSubmit(submit)
            #if os(iOS)
            .textContentType(.givenName)
            #endif
        }
        .frame(width: 148, height: 111)
        .clipShape(frameShape)
        .overlay {
            frameShape.strokeBorder(
                outerBorderColor,
                style: StrokeStyle(
                    lineWidth: (focused == .name || nameError != nil) ? 2 : 1.25,
                    dash: (cameraOn || focused == .name || nameError != nil) ? [] : [4.5, 3.5]
                )
            )
        }
        .shadow(
            color: focused == .name ? HousePalette.brandPlayGold.opacity(0.38) : .black.opacity(0.36),
            radius: focused == .name ? 10 : 12,
            y: focused == .name ? 0 : 5
        )
        .contentShape(frameShape)
        .onTapGesture {
            focused = .name
        }
    }

    private func bookmark(_ house: HouseBookmark) -> some View {
        let status = session.houseLiveStatus[house.id] ?? .offline
        return HStack(spacing: 10) {
            Button {
                HouseHaptics.light()
                session.openSavedBookmark(house)
            } label: {
                HStack(spacing: 12) {
                    Circle()
                        .fill(status == .online ? HousePalette.liveEmerald : HousePalette.brandSageText.opacity(0.45))
                        .frame(width: 9, height: 9)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(house.savedName)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(HousePalette.brandCreamText)
                            .lineLimit(1)
                        Text(status == .online ? "Open" : status == .checking ? "Checking…" : "Closed")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(status == .online ? HousePalette.liveEmerald : HousePalette.brandSageText)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(HousePalette.brandPlayGold.opacity(0.85))
                }
                .padding(.vertical, 12)
                .padding(.leading, 14)
                .padding(.trailing, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(FeltChromePressStyle(cornerRadius: 10))

            Menu {
                Button("Rename") {
                    renameText = house.savedName
                    renaming = house
                }
                Button("Forget table", role: .destructive) { removing = house }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(HousePalette.brandSageText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Manage \(house.savedName)")
        }
    }
}

enum HouseScene: String, CaseIterable, Sendable {
    case sunsetValley = "Valley"
    case porchNight = "PorchNight"
    case houseClosed = "HouseClosed"
    case frontDoor = "FrontDoor"
    case parlorLamp = "ParlorLamp"
    case gameShelf = "GameShelf"

    fileprivate var verticalAlignment: CGFloat {
        switch self {
        case .parlorLamp, .gameShelf: 0.0
        default: 0.53
        }
    }

    var topSkyColor: Color {
        switch self {
        case .sunsetValley, .frontDoor:
            Color(red: 252.0 / 255.0, green: 129.0 / 255.0, blue: 97.0 / 255.0) // #FC8161
        case .porchNight:
            Color(red: 12.0 / 255.0, green: 34.0 / 255.0, blue: 53.0 / 255.0)   // #0C2235
        case .houseClosed:
            Color(red: 10.0 / 255.0, green: 28.0 / 255.0, blue: 43.0 / 255.0)   // #0A1C2B
        case .parlorLamp:
            Color(red: 7.0 / 255.0, green: 44.0 / 255.0, blue: 46.0 / 255.0)    // #072C2E
        case .gameShelf:
            Color(red: 8.0 / 255.0, green: 48.0 / 255.0, blue: 50.0 / 255.0)    // #083032
        }
    }

    fileprivate var extendsIntoTopBleed: Bool {
        self == .sunsetValley
    }
}

/// Measures the true top safe area while positioning content edge-to-edge starting at
/// physical y = 0 behind the status bar and Dynamic Island.
struct FullBleedTopContainer<Content: View>: View {
    @ViewBuilder var content: (_ size: CGSize, _ topInset: CGFloat) -> Content

    var body: some View {
        GeometryReader { safeGeo in
            let topInset = safeGeo.safeAreaInsets.top
            let fullSize = CGSize(width: safeGeo.size.width, height: safeGeo.size.height + topInset)
            content(fullSize, topInset)
                .frame(width: fullSize.width, height: fullSize.height, alignment: .top)
                .offset(y: -topInset)
        }
    }
}

@MainActor
private enum HouseSceneCache {
    static let documents: [HouseScene: CGPDFDocument] = {
        var loaded: [HouseScene: CGPDFDocument] = [:]
        for scene in HouseScene.allCases {
            if let url = Bundle.main.url(forResource: scene.rawValue, withExtension: "pdf"),
               let doc = CGPDFDocument(url as CFURL) {
                loaded[scene] = doc
            }
        }
        return loaded
    }()
}

struct HouseSceneHeader: View {
    let scene: HouseScene
    var topBleed: CGFloat = 0

    init(_ scene: HouseScene, topBleed: CGFloat = 0) {
        self.scene = scene
        self.topBleed = topBleed
    }

    var body: some View {
        Canvas { context, size in
            let bleed = max(0, topBleed)
            if bleed > 0 {
                context.fill(
                    Path(CGRect(x: 0, y: 0, width: size.width, height: bleed + 2)),
                    with: .color(scene.topSkyColor)
                )
            }
            guard let page = HouseSceneCache.documents[scene]?.page(at: 1) else { return }
            let rect = page.getBoxRect(.mediaBox)

            if scene.extendsIntoTopBleed || bleed == 0 {
                let scale = max(size.width / rect.width, size.height / rect.height)
                let extraY = scale * rect.height - size.height
                let yOffset = size.height + extraY * (1 - scene.verticalAlignment)
                context.withCGContext { cg in
                    cg.translateBy(x: (size.width - scale * rect.width) / 2, y: yOffset)
                    cg.scaleBy(x: scale, y: -scale)
                    cg.drawPDFPage(page)
                }
            } else {
                let artHeight = max(1, size.height - bleed)
                let scale = max(size.width / rect.width, artHeight / rect.height)
                let extraY = scale * rect.height - artHeight
                let yOffset = size.height + extraY * (1 - scene.verticalAlignment)
                if scene == .parlorLamp {
                    let rodW = 7.0 * scale
                    let sheenW = 2.5 * scale
                    let rodX = (size.width - rodW) / 2
                    context.fill(
                        Path(CGRect(x: rodX, y: 0, width: rodW, height: bleed + 4)),
                        with: .color(Color(red: 1.0, green: 212.0 / 255.0, blue: 110.0 / 255.0))
                    )
                    context.fill(
                        Path(CGRect(x: rodX, y: 0, width: sheenW, height: bleed + 4)),
                        with: .color(Color(red: 1.0, green: 244.0 / 255.0, blue: 215.0 / 255.0))
                    )
                }
                context.withCGContext { cg in
                    cg.saveGState()
                    cg.clip(to: CGRect(x: 0, y: bleed, width: size.width, height: artHeight))
                    cg.translateBy(x: (size.width - scale * rect.width) / 2, y: yOffset)
                    cg.scaleBy(x: scale, y: -scale)
                    cg.drawPDFPage(page)
                    cg.restoreGState()
                }
            }
        }
        .clipped()
        .background(alignment: .top) {
            // Seamless sky above the scene during ScrollView downward overscroll
            scene.topSkyColor
                .frame(height: 260)
                .offset(y: -260)
        }
        .accessibilityHidden(true)
    }
}

struct ValleyHeader: View {
    var body: some View {
        HouseSceneHeader(.sunsetValley)
    }
}

struct InvitationButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let card = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let depressed = configuration.isPressed && enabled
        configuration.label
            .font(.headline.bold())
            .multilineTextAlignment(.center)
            .foregroundStyle(HousePalette.brandInk)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(card.fill(HousePalette.brandPlayGold))
            .background(card.fill(HousePalette.brandPlayGoldEdge).offset(y: depressed && !reduceMotion ? 0 : 3))
            .contentShape(card)
            .offset(y: depressed && !reduceMotion ? 3 : 0)
            .opacity(enabled ? 1 : 0.42)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: depressed)
    }
}

struct InvitationSwitch: View {
    let title: String
    @Binding var enabled: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        Button {
            HouseHaptics.selection()
            enabled.toggle()
        } label: {
            HStack(spacing: 4) {
                Text(title)
                Text(enabled ? "on" : "off")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(enabled ? Color(red: 1.0, green: 223.0 / 255.0, blue: 148.0 / 255.0) : HousePalette.brandCreamText)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(
                shape.fill(enabled ? HousePalette.brandPlayGold.opacity(0.15) : Color.clear)
            )
            .overlay(
                shape.strokeBorder(
                    enabled ? HousePalette.brandPlayGold : HousePalette.brandCreamText.opacity(0.38),
                    lineWidth: enabled ? 1.25 : 1
                )
            )
            .contentShape(shape)
        }
        .accessibilityLabel(title)
        .accessibilityValue(enabled ? "On" : "Off")
        .buttonStyle(TableControlButtonStyle(cornerRadius: 10))
    }
}
