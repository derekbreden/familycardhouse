import SwiftUI
import FCHMobileCore

struct JoinFamilyTableView: View {
    @Bindable var session: HouseSessionModel
    @State private var name = ""
    @State private var renaming: HouseBookmark?
    @State private var renameText = ""
    @State private var removing: HouseBookmark?
    @Environment(\.dismiss) private var dismiss

    @FocusState private var focused: Field?
    private enum Field { case invite, name }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 10) {
                        HouseAceMarkView().frame(width: 32, height: 32)
                            .background(HousePalette.brandFelt, in: RoundedRectangle(cornerRadius: 8))
                        Text("Family Card House").font(.body.weight(.semibold)).foregroundStyle(Room.accent)
                    }
                    if let context = session.doorway {
                        doorway(context)
                    } else {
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
                }
                .padding(geo.size.width >= 600 ? 34 : 22)
                .frame(maxWidth: 430, alignment: .leading)
                .background {
                    RoundedRectangle(cornerRadius: 22)
                        .fill(Room.sheet)
                        .shadow(color: .black.opacity(0.12), radius: 16, y: 6)
                }
                .padding(.horizontal, 16).padding(.bottom, 44)
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            Button {
                if session.doorway == nil { dismiss() } else { session.cancelDoorway() }
            } label: {
                Label("Back", systemImage: "chevron.backward").frame(minHeight: 48)
            }
            .foregroundStyle(HousePalette.brandCreamText).buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20)
        }
        .background(FeltBackgroundView(style: .house))
        .foregroundStyle(Room.ink)
        .onAppear { name = session.personalPrefs.displayName }
        .onChange(of: session.personalPrefs.displayName) { _, next in name = next }
        .alert("Rename saved table", isPresented: Binding(
            get: { renaming != nil }, set: { if !$0 { renaming = nil } }
        ), presenting: renaming) { house in
            TextField("Table name", text: $renameText)
            Button("Save") { session.renameBookmark(house, to: renameText) }
                .disabled(renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Forget this table?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), titleVisibility: .visible, presenting: removing) { house in
            Button("Forget \(house.name)", role: .destructive) { session.removeBookmark(house) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("You’ll need an invitation to return on this device.")
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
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
            TextField("Invite link", text: $session.inviteInput)
                .textFieldStyle(.plain).focused($focused, equals: .invite)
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
                .fixedSize()
            } else {
                Button {
                    session.inviteInput = ""
                    focused = .invite
                } label: {
                    Image(systemName: "xmark.circle.fill").frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Clear link").buttonStyle(.plain).foregroundStyle(Room.muted)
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

    @ViewBuilder private func entry(_ title: String) -> some View {
        if session.personalPrefs.videoLayout == .externalCall {
            Text("On another call").foregroundStyle(Room.muted).padding(.vertical, 18)
        } else {
            RoomSwitch(title: "Join with microphone", isOn: $session.personalPrefs.autoJoinAudio)
            if session.personalPrefs.videoLayout != .audioOnly {
                RoomLine()
                RoomSwitch(title: "Join with camera", isOn: $session.personalPrefs.autoJoinCamera)
            }
            RoomLine()
        }
        Button(title) {
            focused = nil
            if case .readyToEnter = session.doorway?.stage, PersonalPrefs.sanitizeDisplayName(name).isEmpty {
                focused = .name
                return
            }
            session.confirmDoorwayJoin(guestName: name)
        }
        .buttonStyle(RoomButton(expanded: true)).padding(.top, 22)
    }

    @ViewBuilder private func doorway(_ context: DoorwayContext) -> some View {
        switch context.stage {
        case .loadingInfo:
            ProgressView("Opening your invitation…").padding(.top, 24)
        case let .readyToEnter(house, knock):
            heading(house)
            Text("Your name at the table").font(.body.weight(.medium)).padding(.bottom, 8)
            TextField("Your name", text: $name)
                .autocorrectionDisabled().textFieldStyle(.plain).focused($focused, equals: .name)
                .padding(.horizontal, 12).frame(minHeight: 50)
                .background(fieldBorder(.name)).padding(.bottom, 12)
                #if os(iOS)
                .textContentType(.givenName)
                #endif
            entry(knock ? "Knock to join" : "Sit down")
            guestNote
        case let .returning(house, seat, _):
            heading(house)
            entry("Return as \(seat)")
            if context.invite.privateSeatToken == nil && !context.invite.inviteCode.isEmpty {
                Button("Join as someone else") {
                    name = ""
                    session.beginJoinFlow(from: context.invite, asNewGuest: true)
                }
                .buttonStyle(.plain).foregroundStyle(Room.accent)
                .frame(maxWidth: .infinity, minHeight: 48)
            }
        case .submitting, .connecting:
            ProgressView("Pulling up your chair…").padding(.top, 24)
        case let .waitingForHost(house):
            heading(house)
            ProgressView("Waiting for the host to let you in…")
        case .failed(let message):
            heading("Can’t reach the table")
            Text(message).foregroundStyle(Room.muted).padding(.bottom, 22)
            Button("Try again") { session.beginJoinFlow(from: context.invite) }
                .buttonStyle(RoomButton(expanded: true))
            RoomRow(title: "Use another invitation", symbol: "link") { session.cancelDoorway() }
        case .ended(let message):
            heading("Couldn’t join the table")
            Text(message).foregroundStyle(Room.muted).padding(.bottom, 22)
            Button("Use another invitation") { session.cancelDoorway() }
                .buttonStyle(RoomButton(expanded: true))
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
                Image(systemName: "ellipsis").frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Manage \(house.name)")
        }
    }
}
