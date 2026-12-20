import SwiftUI
import FCHMobileCore

struct JoinFamilyTableView: View {
    @Bindable var session: HouseSessionModel
    @State private var name = ""
    @State private var renaming: HouseBookmark?
    @State private var renameText = ""
    @State private var removing: HouseBookmark?
    @Environment(\.dismiss) private var dismiss

    private var validInvite: Bool { (try? InviteLinkParser.parse(session.inviteInput)) != nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Button {
                        if session.doorway == nil { dismiss() } else { session.cancelDoorway() }
                    } label: {
                        Label(session.doorway == nil ? "Home" : "Back", systemImage: "chevron.backward")
                            .frame(minHeight: 48)
                    }
                    Spacer()
                    Button { session.showPrefsSheet = true } label: {
                        Label("My Deck", systemImage: "slider.horizontal.3").frame(minHeight: 48)
                    }
                }
                .foregroundStyle(Room.accent).buttonStyle(.plain)
                if let context = session.doorway {
                    doorway(context)
                } else {
                    invitation
                    if !session.savedHouses.isEmpty {
                        Text("Saved tables")
                            .font(.system(.title2, design: .serif, weight: .semibold))
                            .padding(.top, 36).padding(.bottom, 12)
                        ForEach(session.savedHouses) { house in
                            RoomLine()
                            bookmark(house)
                        }
                    }
                }
            }
            .padding(.horizontal, 22).padding(.bottom, 30)
            .frame(maxWidth: 600).frame(maxWidth: .infinity)
        }
        .background(Room.ground.ignoresSafeArea())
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
            .padding(.vertical, 26)
    }

    @ViewBuilder private var invitation: some View {
        heading("Join a family table")
        Button {
            session.showQRScanner = true
        } label: {
            Label("Scan the host’s QR code", systemImage: "qrcode.viewfinder")
        }
        .buttonStyle(RoomButton(expanded: true))
        Text("Or use an invite link").font(.subheadline).foregroundStyle(Room.muted)
            .padding(.top, 26)
        HStack {
            TextField("Invite link", text: $session.inviteInput)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                #if os(iOS)
                .keyboardType(.URL).textInputAutocapitalization(.never)
                #endif
                .onSubmit { session.joinFromInput() }
                .onChange(of: session.inviteInput) { _, _ in session.inviteErrorMessage = nil }
            if session.inviteInput.isEmpty {
                PasteButton(payloadType: String.self) { values in
                    session.inviteInput = values.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                }
            } else {
                Button {
                    session.inviteInput = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Clear link").buttonStyle(.plain).foregroundStyle(Room.muted)
            }
        }
        .frame(minHeight: 60)
        RoomLine()
        if let error = session.inviteErrorMessage {
            Text(error).foregroundStyle(Room.warning).padding(.vertical, 12)
        }
        if !session.inviteInput.isEmpty {
            RoomRow(title: validInvite ? "Open invitation" : "Check this link", symbol: "link") {
                session.joinFromInput()
            }
        }
    }

    @ViewBuilder private func doorway(_ context: DoorwayContext) -> some View {
        switch context.stage {
        case .loadingInfo:
            ProgressView("Opening your invitation…").padding(.vertical, 30)
        case let .readyToEnter(house, knock):
            heading(house)
            Text("Your name").font(.subheadline).foregroundStyle(Room.muted)
            TextField("Name on your chair", text: $name)
                .autocorrectionDisabled().textFieldStyle(.plain)
                .frame(minHeight: 54)
                #if os(iOS)
                .textContentType(.name)
                #endif
            RoomLine()
            if session.personalPrefs.videoLayout == .externalCall {
                Text("On another call").foregroundStyle(Room.muted).padding(.vertical, 18)
            } else {
                RoomSwitch(title: "Join with microphone on", isOn: $session.personalPrefs.autoJoinAudio)
                if session.personalPrefs.videoLayout != .audioOnly {
                    RoomLine()
                    RoomSwitch(title: "Join with camera on", isOn: $session.personalPrefs.autoJoinCamera)
                }
            }
            Button(knock ? "Knock to join" : "Sit down") {
                session.confirmDoorwayJoin(guestName: name)
            }
            .buttonStyle(RoomButton(expanded: true))
            .disabled(PersonalPrefs.sanitizeDisplayName(name).isEmpty)
            .padding(.top, 22)
        case .submitting, .connecting:
            ProgressView("Pulling up your chair…").padding(.vertical, 30)
        case let .waitingForHost(house, _, _):
            heading(house)
            ProgressView("Waiting for the host to let you in")
            RoomRow(title: "Cancel request", destructive: true) { session.cancelDoorway() }
        case .failed(let message):
            heading("Couldn’t join the table")
            Text(message).foregroundStyle(Room.muted).padding(.bottom, 22)
            Button("Try again") { session.beginJoinFlow(from: context.invite) }
                .buttonStyle(RoomButton(expanded: true))
            RoomRow(title: "Use another invitation", symbol: "link") { session.cancelDoorway() }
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
