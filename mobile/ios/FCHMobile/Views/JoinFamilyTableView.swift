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

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                if let context = session.doorway {
                    VStack(spacing: 0) {
                        ValleyHeader()
                            .frame(height: max(geo.size.width * 316 / 1440, min(198, geo.size.width * 0.315, geo.size.height * 0.25)))
                            .overlay(alignment: .topLeading) {
                                Button {
                                    HouseHaptics.light()
                                    session.cancelDoorway()
                                } label: {
                                    Image(systemName: "chevron.left")
                                        .font(.headline)
                                        .frame(width: 34, height: 34)
                                        .background(HousePalette.brandFelt, in: Circle())
                                        .frame(width: 48, height: 48)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(FeltChromePressStyle(cornerRadius: 24))
                                .accessibilityLabel("Back")
                                .padding(6)
                            }
                        VStack(spacing: 0) {
                            doorway(context)
                        }
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 364)
                        .padding(.horizontal, 28)
                        .padding(.top, 8)
                        .padding(.bottom, 26)
                    }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(HousePalette.brandCreamText)
                } else {
                    VStack(spacing: 0) {
                        HStack {
                            Button {
                                HouseHaptics.light()
                                dismiss()
                            } label: {
                                Label("Back", systemImage: "chevron.backward")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(HousePalette.brandCreamText)
                                    .padding(.horizontal, 8)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(FeltChromePressStyle())
                            Spacer()
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 10)

                        Spacer(minLength: 14)

                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 10) {
                                HouseAceMarkView().frame(width: 32, height: 32)
                                    .background(HousePalette.brandFelt, in: RoundedRectangle(cornerRadius: 8))
                                Text("Family Card House").font(.body.weight(.semibold)).foregroundStyle(Room.accent)
                            }
                            invitation
                            if !session.savedHouses.isEmpty {
                                Text("Saved tables")
                                    .font(.system(.title2, design: .serif, weight: .semibold))
                                    .padding(.top, 30).padding(.bottom, 12)
                                ForEach(session.savedHouses) { house in
                                    RoomLine()
                                    bookmark(house)
                                }
                            }
                        }
                        .padding(geo.size.width >= 600 ? 34 : 22)
                        .frame(maxWidth: 430, alignment: .leading)
                        .background {
                            RoundedRectangle(cornerRadius: 22)
                                .fill(Room.sheet)
                                .shadow(color: .black.opacity(0.12), radius: 16, y: 6)
                        }
                        .padding(.horizontal, 16)

                        Spacer(minLength: 24)
                    }
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .background {
            if session.doorway == nil { FeltBackgroundView(style: .house) }
            else { HousePalette.brandFelt.ignoresSafeArea() }
        }
        .foregroundStyle(Room.ink)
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
            Button("Save") { session.renameBookmark(house, to: renameText) }
                .disabled(renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) {}
        }
        .alert("Forget this table?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { house in
            Button("Forget \(house.name)", role: .destructive) { session.removeBookmark(house) }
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
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 18).padding(.bottom, 24)
    }

    private func fieldBorder(_ field: Field) -> some View {
        RoundedRectangle(cornerRadius: 9)
            .fill(Room.ground)
            .overlay(RoundedRectangle(cornerRadius: 9)
                .strokeBorder(focused == field ? Room.accent : Room.muted.opacity(0.8), lineWidth: focused == field ? 2 : 1))
    }

    private var guestNote: some View {
        Text("Guests play free. No account needed.")
            .font(.subheadline).foregroundStyle(Room.muted).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity).padding(.top, 16)
    }

    @ViewBuilder private var invitation: some View {
        heading("Join a family table")
        Button {
            focused = nil
            session.showQRScanner = true
        } label: {
            Label("Scan the host’s QR code", systemImage: "qrcode.viewfinder")
        }
        .buttonStyle(RoomButton(expanded: true))
        Text("Or paste an invite link").font(.body.weight(.medium))
            .padding(.top, 24).padding(.bottom, 8)
        HStack(spacing: 6) {
            TextField(
                "Invite link",
                text: $session.inviteInput,
                prompt: Text("Invite link").foregroundStyle(Room.muted)
            )
            .textFieldStyle(.plain).focused($focused, equals: .invite)
            .foregroundStyle(Room.ink)
            .tint(Room.accent)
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
                .tint(Room.accent)
                .foregroundStyle(Room.onAccent)
                .fixedSize()
            } else {
                Button {
                    session.inviteInput = ""
                    focused = .invite
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Room.muted)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(RoomRowPressStyle(cornerRadius: 10))
                .accessibilityLabel("Clear link")
            }
        }
        .padding(.leading, 12).padding(.trailing, 6)
        .frame(minHeight: 52)
        .background(fieldBorder(.invite))
        if let error = session.inviteErrorMessage {
            Text(error).foregroundStyle(Room.warning).padding(.vertical, 12)
        }
        if !session.inviteInput.isEmpty {
            Button("Open invitation") { session.joinFromInput() }
                .buttonStyle(RoomButton(expanded: true)).padding(.top, 12)
        } else {
            guestNote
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
        if case .readyToEnter = session.doorway?.stage, PersonalPrefs.sanitizeDisplayName(name).isEmpty {
            nameError = "Enter your name so the table knows who’s joining."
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
            ProgressView("Opening your invitation…").tint(.white).padding(.top, 24)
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
            entry(knock ? "Knock to join \(destination)" : "Join \(destination)")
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
        let frameShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let plateShape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        let external = session.personalPrefs.videoLayout == .externalCall
        let cameraOn = !external && joinCamera
        let audioOnly = !external && !joinCamera && joinAudio
        let iconName = external ? "phone.fill" : (cameraOn ? "video.fill" : "video.slash")
        let plateBorderColor: Color = nameError != nil
            ? Self.feltWarning
            : (wallTock
                ? HousePalette.brandPlayGold
                : (focused == .name ? HousePalette.brandPlayGold : HousePalette.brandInk.opacity(0.24)))

        return ZStack(alignment: .bottom) {
            LinearGradient(
                colors: [Color(red: 0.12, green: 0.21, blue: 0.18), Color(red: 0.06, green: 0.11, blue: 0.10)],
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
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(.white.opacity(cameraOn ? 0.78 : 0.60))
                .padding(.bottom, 30)
                .accessibilityHidden(true)
            }
            .frame(width: 148, height: 111)
            .clipShape(frameShape)
            .overlay {
                frameShape.strokeBorder(
                    focused == .name ? HousePalette.brandPlayGold.opacity(0.75) : .white.opacity(0.26),
                    style: StrokeStyle(
                        lineWidth: focused == .name ? 1.6 : 1.1,
                        dash: cameraOn ? [] : [4.5, 3.5]
                    )
                )
            }
            .shadow(color: .black.opacity(0.30), radius: 10, y: 4)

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
            .frame(width: 88, height: 34)
            .frame(width: 96, height: 34)
            .background(HousePalette.brandCreamCard, in: plateShape)
            .overlay {
                plateShape.strokeBorder(
                    plateBorderColor,
                    lineWidth: (nameError != nil || wallTock || focused == .name) ? 2 : 1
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
            .padding(.bottom, 6)
            .submitLabel(.go)
            .onSubmit(submit)
            #if os(iOS)
            .textContentType(.givenName)
            #endif
        }
        .frame(width: 148, height: 111)
        .contentShape(frameShape)
        .onTapGesture {
            focused = .name
        }
    }

    private func bookmark(_ house: HouseBookmark) -> some View {
        let status = session.houseLiveStatus[house.id] ?? .offline
        return HStack(spacing: 12) {
            RoomRow(title: house.name, detail: status == .online ? "Open" : status == .checking ? "Checking…" : "Closed",
                    symbol: "house") {
                session.openSavedBookmark(house)
            }
            Menu {
                Button("Rename") {
                    renameText = house.name
                    renaming = house
                }
                Button("Forget table", role: .destructive) { removing = house }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Manage \(house.name)")
        }
    }
}

struct ValleyHeader: View {
    private static let valley = Bundle.main.url(forResource: "Valley", withExtension: "pdf")
        .flatMap { CGPDFDocument($0 as CFURL) }

    var body: some View {
        Canvas { context, size in
            guard let page = Self.valley?.page(at: 1) else { return }
            context.withCGContext { cg in
                let rect = page.getBoxRect(.mediaBox)
                let scale = max(size.width / rect.width, size.height / rect.height)
                cg.translateBy(x: (size.width - scale * rect.width) / 2, y: size.height)
                cg.scaleBy(x: scale, y: -scale)
                cg.drawPDFPage(page)
            }
        }
        .clipped()
        .accessibilityHidden(true)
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
        Button {
            HouseHaptics.selection()
            enabled.toggle()
        } label: {
            HStack(spacing: 4) {
                Text(title)
                Text(enabled ? "on" : "off").bold()
                    .foregroundStyle(enabled ? HousePalette.brandSageText : HousePalette.brandPlayGold)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 46)
            .contentShape(Rectangle())
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(HousePalette.brandCreamText.opacity(enabled ? 0.44 : 0.95)))
        }
        .font(.body.weight(.medium))
        .accessibilityLabel(title)
        .accessibilityValue(enabled ? "On" : "Off")
        .buttonStyle(TableControlButtonStyle(cornerRadius: 8))
    }
}
