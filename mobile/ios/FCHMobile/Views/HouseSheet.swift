import SwiftUI
import FCHMobileCore
import CoreImage.CIFilterBuiltins
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct HouseSheet: View {
    @Bindable var session: HouseSessionModel
    let room: LiveHouseRoomState
    var showDoneButton: Bool = true
    var scrollable: Bool = true
    @Environment(\.dismiss) private var dismiss

    @State private var showInvitation = false
    @State private var showRawInviteLink = false
    @State private var busy = false
    @State private var failed = false
    @State private var copiedLink = false
    @State private var exportingBackup = false
    @State private var exportedBackupURL: URL?
    @State private var exportError: String?

    private var isCloudManaged: Bool {
        room.isCloudHosted || session.cloudSubscriptions.isSubscribed
    }

    private var sheetTitle: String {
        room.isCloudHosted ? room.houseName : "The House"
    }

    var body: some View {
        if showDoneButton {
            RoomSheet(
                title: sheetTitle,
                action: "Done",
                scrollable: scrollable
            ) {
                houseBodyContent
            }
        } else {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text(sheetTitle)
                        .font(.system(.title, design: .serif, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 10)
                }
                .padding(.vertical, 15)
                .padding(.horizontal, 22)
                .frame(maxWidth: 600)
                RoomLine()
                let sheetBody = VStack(alignment: .leading, spacing: 0) {
                    houseBodyContent
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 28)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)

                if scrollable {
                    ScrollView {
                        sheetBody
                    }
                    .scrollDismissesKeyboard(.interactively)
                } else {
                    sheetBody
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Room.sheet.ignoresSafeArea())
            .foregroundStyle(Room.ink)
            .roomAppearance()
        }
    }

    @ViewBuilder
    private var houseBodyContent: some View {
        if room.isCloudHosted {
            HStack(spacing: 8) {
                Circle()
                    .fill(HousePalette.liveEmerald)
                    .frame(width: 8, height: 8)
                Text("Always-on house · Guests play free")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Room.muted)
            }
            .padding(.top, 10)
            .padding(.bottom, room.gameID == nil ? 10 : 0)
        }

            if let gameID = room.gameID, let invitation = room.invitation, let link = room.inviteURL {
                let game = invitation.title ?? invitation.game.title
                let isOpen = room.openGame != nil
                VStack(spacing: 12) {
                    VStack(spacing: 0) {
                        HouseSceneHeader(.sunsetValley)
                            .frame(height: 86)
                        HStack(alignment: .center, spacing: 14) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(room.houseName)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(HousePalette.brandSageText)
                                    .lineLimit(1)
                                Text(game)
                                    .font(.system(.title2, design: .serif, weight: .semibold))
                                    .foregroundStyle(HousePalette.brandCreamText)
                                    .lineLimit(2)
                                Text(isOpen ? "Guests join free · No account" : "In progress · Link joins the call")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(HousePalette.brandBridgeText)
                                    .fixedSize(horizontal: false, vertical: true)
                                if isOpen {
                                    Button {
                                        HouseHaptics.light()
                                        showInvitation = true
                                    } label: {
                                        HStack(spacing: 3) {
                                            Text("Edit invitation")
                                            Image(systemName: "chevron.forward")
                                                .font(.caption2.weight(.bold))
                                        }
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(HousePalette.brandPlayGold)
                                        .padding(.top, 4)
                                        .frame(minHeight: 32, alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(FeltChromePressStyle())
                                    .sheet(isPresented: $showInvitation) {
                                        InvitationEditor(session: session, room: room, gameID: gameID, game: invitation.game)
                                    }
                                    .onChange(of: room.openGame) { _, _ in showInvitation = false }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            if let image = Self.qrImage(for: link) {
                                Image(decorative: image, scale: 1)
                                    .interpolation(.none)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 96, height: 96)
                                    .padding(7)
                                    .background(.white, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                                    .accessibilityHidden(true)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 6)
                        .padding(.bottom, 16)
                    }
                    .background(HousePalette.brandFelt)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(HousePalette.brandCreamText.opacity(0.14), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.22), radius: 10, y: 4)

                    HStack(spacing: 10) {
                        ShareLink(
                            item: link,
                            subject: Text(game),
                            message: Text(isOpen ? "Join \(game) at \(room.houseName)" : "Join the call at \(room.houseName)")
                        ) {
                            Label("Text invitation", systemImage: "message.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(InvitationButton())

                        Button {
                            copyToClipboard(link.absoluteString)
                            HouseHaptics.success()
                            copiedLink = true
                            Task {
                                try? await Task.sleep(for: .seconds(2))
                                copiedLink = false
                            }
                        } label: {
                            Label(
                                copiedLink ? "Copied" : "Copy link",
                                systemImage: copiedLink ? "checkmark" : "doc.on.doc"
                            )
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Room.accent)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 50)
                            .background(Room.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                        .buttonStyle(RoomChoicePressStyle(cornerRadius: 11))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            HouseHaptics.light()
                            showRawInviteLink.toggle()
                        } label: {
                            HStack(spacing: 6) {
                                Text(showRawInviteLink ? "Hide invite link" : "View invite link")
                                    .font(.footnote.weight(.semibold))
                                Image(systemName: showRawInviteLink ? "chevron.up" : "chevron.down")
                                    .font(.caption2.weight(.bold))
                            }
                            .foregroundStyle(Room.muted)
                            .frame(minHeight: 34)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(RoomRowPressStyle())

                        if showRawInviteLink {
                            Text(link.absoluteString)
                                .font(.caption.monospaced())
                                .foregroundStyle(Room.ink)
                                .textSelection(.enabled)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Room.well, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(Room.rule, lineWidth: 1)
                                }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 14)
                .padding(.bottom, 12)
            } else if room.gameID != nil {
                Button("Get invitation") {
                    Task {
                        do { try await session.refreshHostInfo(room) }
                        catch { failed = true }
                    }
                }
                .buttonStyle(RoomButton())
                .padding(.vertical, 12)
            }

            RoomGroup {
                RoomSwitch(title: "Ask before sitting down", isOn: Binding(
                    get: { room.askFirst },
                    set: { update(.askFirst($0)) }
                ))
                .disabled(busy)
            }
            .padding(.top, 6)

            if failed {
                Text("Couldn’t save that change right now. Try again in a moment.")
                    .foregroundStyle(Room.warning)
                    .padding(.top, 8)
            }

            if !room.pending.isEmpty {
                Text("At the door")
                    .font(.system(.title3, design: .serif, weight: .semibold))
                    .padding(.top, 20)
                    .padding(.bottom, 8)
                RoomGroup {
                    ForEach(Array(room.pending.enumerated()), id: \.element.id) { index, knock in
                        if index > 0 { RoomLine() }
                        let decline = Button { update(.answerKnock(id: knock.id, admit: false)) } label: {
                            Text("Decline")
                                .foregroundStyle(Room.warning)
                                .padding(.horizontal, 10)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(RoomRowPressStyle())

                        let admit = Button("Let \(knock.guestName) in") {
                            update(.answerKnock(id: knock.id, admit: true))
                        }
                        .buttonStyle(RoomButton())

                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 12) {
                                Text(knock.guestName)
                                    .font(.body.weight(.medium))
                                    .fixedSize(horizontal: true, vertical: false)
                                Spacer(minLength: 8)
                                decline.fixedSize(horizontal: true, vertical: false)
                                admit.fixedSize(horizontal: true, vertical: false)
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                Text(knock.guestName)
                                    .font(.body.weight(.medium))
                                HStack(spacing: 12) {
                                    decline
                                    Spacer(minLength: 8)
                                    admit
                                }
                            }
                        }
                        .disabled(busy)
                        .padding(.vertical, 10)
                    }
                }
            }

            Text("Family")
                .font(.system(.title3, design: .serif, weight: .semibold))
                .padding(.top, 20)
                .padding(.bottom, 8)

            RoomGroup {
                ForEach(Array(room.seats.enumerated()), id: \.element.id) { index, seat in
                    if index > 0 { RoomLine() }
                    let here = seat.id == room.yourSeatID || room.onlineSeatIDs.contains(seat.id)
                    let playing = room.playingSeatIDs.contains(seat.id)
                    HStack(spacing: 8) {
                        Circle()
                            .fill(here ? HousePalette.liveEmerald : Room.muted.opacity(0.45))
                            .frame(width: 8, height: 8)
                            .accessibilityHidden(true)
                        Text(seat.name)
                            .font(.system(size: max(16, CGFloat(PlayerName.fontSize(for: seat.name))), weight: .medium))
                        if seat.role == .host {
                            Text("Host")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Room.muted)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Room.sheet, in: Capsule())
                                .overlay(Capsule().strokeBorder(Room.rule, lineWidth: 1))
                        }
                        Spacer()
                        Text(here ? (playing ? room.invitation?.game.shortTitle ?? "Playing" : "On the call") : "Away")
                            .font(.subheadline.weight(here ? .medium : .regular))
                            .foregroundStyle(here ? Room.ink : Room.muted)
                    }
                    .padding(.vertical, 12)
                }
            }

            if isCloudManaged {
                RoomGroup {
                    if let exportedBackupURL {
                        ShareLink(item: exportedBackupURL) {
                            HStack(spacing: 14) {
                                Image(systemName: "square.and.arrow.up")
                                    .frame(width: 24)
                                    .foregroundStyle(Room.accent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Share .fchhouse backup")
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(Room.ink)
                                    Text(exportedBackupURL.lastPathComponent)
                                        .font(.caption)
                                        .foregroundStyle(Room.muted)
                                }
                                Spacer()
                                Image(systemName: "chevron.forward")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Room.muted)
                            }
                            .padding(.vertical, 10)
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(RoomRowPressStyle())
                    } else {
                        RoomRow(
                            title: exportingBackup ? "Preparing backup…" : "Back up your house",
                            detail: "Save a portable .fchhouse backup copy anytime",
                            symbol: "arrow.down.doc"
                        ) {
                            prepareBackupExport()
                        }
                        .disabled(exportingBackup)
                    }

                    if let exportError {
                        Text(exportError)
                            .font(.footnote)
                            .foregroundStyle(Room.warning)
                            .padding(.bottom, 6)
                    }

                    RoomLine()
                    RoomRow(
                        title: "Manage subscription",
                        detail: "Manage or cancel in App Store Account Settings",
                        symbol: "creditcard"
                    ) {
                        Task { await session.cloudSubscriptions.showManageSubscriptions() }
                    }
                    if let subStatus = session.cloudSubscriptions.statusMessage {
                        Text(subStatus)
                            .font(.footnote)
                            .foregroundStyle(Room.muted)
                            .padding(.bottom, 6)
                    }
                }
                .padding(.top, 16)
            }
    }

    private func update(_ update: LiveHouseClient.SeatUpdate) {
        busy = true
        failed = false
        Task {
            defer { busy = false }
            do { try await session.updateSeat(update, in: room) }
            catch { failed = true }
        }
    }

    private func prepareBackupExport() {
        exportingBackup = true
        exportError = nil
        Task {
            defer { exportingBackup = false }
            do {
                exportedBackupURL = try await session.cloudSubscriptions.exportBackupFileURL(
                    for: room.houseName,
                    fallbackHouseID: room.hostedHouseID
                )
            } catch {
                exportError = error.localizedDescription
            }
        }
    }

    private func copyToClipboard(_ value: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = value
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        #endif
    }

    static func qrImage(for link: URL) -> CGImage? {
        let generator = CIFilter.qrCodeGenerator()
        generator.message = Data(link.absoluteString.utf8)
        generator.correctionLevel = "M"
        guard let image = generator.outputImage else { return nil }
        let scaled = image.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        return CIContext().createCGImage(scaled, from: scaled.extent)
    }
}

struct InvitationEditor: View {
    let session: HouseSessionModel
    let room: LiveHouseRoomState
    @Environment(\.dismiss) private var dismiss
    let gameID: String
    let game: GameKind
    @State private var expected: Int?
    @State private var title = ""
    @State private var saving = false
    @State private var failed = false
    @FocusState private var editingTitle: Bool

    init(session: HouseSessionModel, room: LiveHouseRoomState, gameID: String, game: GameKind) {
        self.session = session
        self.room = room
        self.gameID = gameID
        self.game = game
        _expected = State(initialValue: room.invitationPlan?.expectedPlayers)
        _title = State(initialValue: room.invitationPlan?.title ?? "")
    }

    var body: some View {
        RoomSheet(title: "Invitation", subtitle: game.title,
                  action: saving ? "Saving…" : "Save", canFinish: !saving, onFinish: save,
                  secondaryAction: "Cancel", onSecondary: { if !saving { editingTitle = false; dismiss() } }) {
            RoomGroup {
                Text("Game name")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Room.muted)
                    .padding(.top, 14)
                    .padding(.bottom, 6)
                TextField(game.title, text: $title, prompt: Text(game.title).foregroundStyle(Room.muted))
                    .focused($editingTitle)
                    .textFieldStyle(.plain)
                    .foregroundStyle(Room.ink)
                    .tint(Room.accent)
                    .submitLabel(.done)
                    .onSubmit { editingTitle = false }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 48)
                    .background(Room.sheet, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(editingTitle ? Room.accent : Room.rule, lineWidth: editingTitle ? 2 : 1)
                    )
                    .padding(.bottom, 12)
                    .onChange(of: title) { _, text in title = String(text.unicodeScalars.prefix(48)) }
                RoomLine()
                let seatChoices: [Int?] = [nil] + (game.minPlayers...game.maxPlayers).map(Optional.some)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Players expected")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Room.muted)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 6)], spacing: 6) {
                        ForEach(seatChoices, id: \.self) { option in
                            let active = expected == option
                            let text = option.map(String.init) ?? "Open"
                            let pillShape = RoundedRectangle(cornerRadius: 10, style: .continuous)
                            Button {
                                HouseHaptics.selection()
                                expected = option
                            } label: {
                                Text(text)
                                    .font(.callout.weight(active ? .bold : .semibold))
                                    .foregroundStyle(active ? Room.onAccent : Room.ink)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(active ? Room.accent : Room.sheet, in: pillShape)
                                    .overlay {
                                        if !active {
                                            pillShape.strokeBorder(Room.rule, lineWidth: 1)
                                        }
                                    }
                            }
                            .buttonStyle(RoomChoicePressStyle(isSelected: active, cornerRadius: 10))
                            .accessibilityAddTraits(active ? .isSelected : [])
                        }
                    }
                }
                .padding(.vertical, 12)
            }
            .padding(.top, 14)

            let rules = HouseRules(game, seats: expected, saved: room.savedRules[game.rawValue])
            VStack(spacing: 6) {
                ValleyHeader().frame(height: 104)
                Text(room.houseName).font(.subheadline.weight(.medium))
                    .foregroundStyle(HousePalette.brandSageText)
                Text(title.isEmpty ? game.title : title)
                    .font(.system(.title2, design: .serif, weight: .semibold))
                GameMiniature(rules: rules, cardWidth: 40, prefs: session.personalPrefs)
                    .accessibilityHidden(true).padding(.vertical, 10)
                Text(rules.invitationSummary(players: expected, inProgress: false))
                    .font(.subheadline.bold())
                    .foregroundStyle(HousePalette.brandBridgeText)
                    .padding(.bottom, 16)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(HousePalette.brandCreamText)
            .frame(maxWidth: .infinity)
            .background(HousePalette.brandFelt)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(HousePalette.brandWarmGold.opacity(0.32), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
            .padding(.top, 16)
            if failed {
                Text("Couldn’t update this invitation. Try again.")
                    .foregroundStyle(Room.warning)
                    .padding(.top, 8)
            }
        }
        .disabled(saving)
        .interactiveDismissDisabled(saving)
    }

    private func save() {
        editingTitle = false
        guard gameID == room.gameID, game == room.openGame else { dismiss(); return }
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        saving = true
        failed = false
        Task {
            defer { saving = false }
            do {
                try await session.updateSeat(.invitation(game: game, title: clean.isEmpty ? nil : clean,
                                                         expectedPlayers: expected), in: room)
                dismiss()
            } catch { failed = true }
        }
    }
}

/// Private Personal Seat Place-Card for transferring a single player's chair & hand to a new device.
/// Intentionally distinct from the public Sunset Valley table invitation: deep pine header with gold trim
/// and warm cream card-stock holding the private QR code and copy action.
struct PersonalSeatPlaceCard: View {
    let playerName: String
    let houseName: String
    let seatLink: URL
    var scopeNote: String? = nil

    @State private var copied = false
    @State private var showRawLink = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 5) {
                Text("PERSONAL SEAT CARD")
                    .font(.caption2.weight(.heavy))
                    .tracking(1.6)
                    .foregroundStyle(HousePalette.brandPlayGold)

                Text(playerName)
                    .font(.system(.title, design: .serif, weight: .semibold))
                    .foregroundStyle(HousePalette.brandCreamText)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)

                if !houseName.isEmpty {
                    Text(houseName)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(HousePalette.brandSageText)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 18)
            .padding(.top, 18)
            .padding(.bottom, 16)
            .background(HousePalette.brandFelt)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(HousePalette.brandWarmGold)
                    .frame(height: 2.5)
            }

            VStack(spacing: 14) {
                if let image = HouseSheet.qrImage(for: seatLink) {
                    Image(decorative: image, scale: 1)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 172, height: 172)
                        .padding(12)
                        .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Color(red: 0.87, green: 0.83, blue: 0.73), lineWidth: 1)
                        }
                        .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
                        .accessibilityHidden(true)
                }

                Text("Scan on \(playerName)’s new device, or send this link only to \(playerName). It opens their exact chair and cards.")
                    .font(.subheadline)
                    .foregroundStyle(HousePalette.brandCardSubtle)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 320)

                Button {
                    copySeatLink(seatLink.absoluteString)
                    HouseHaptics.success()
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        copied = false
                    }
                } label: {
                    Label(
                        copied ? "Copied \(playerName)’s link" : "Copy \(playerName)’s link",
                        systemImage: copied ? "checkmark" : "doc.on.doc"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(InvitationButton())

                Button {
                    HouseHaptics.light()
                    showRawLink.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Text(showRawLink ? "Hide private link" : "View private link")
                            .font(.footnote.weight(.semibold))
                        Image(systemName: showRawLink ? "chevron.up" : "chevron.down")
                            .font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(HousePalette.brandCardSubtle)
                    .frame(minHeight: 36)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RoomRowPressStyle())

                if showRawLink {
                    Text(seatLink.absoluteString)
                        .font(.caption.monospaced())
                        .foregroundStyle(HousePalette.brandInk)
                        .textSelection(.enabled)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(red: 0.95, green: 0.92, blue: 0.85), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color(red: 0.87, green: 0.83, blue: 0.73), lineWidth: 1)
                        }
                }

                if let scopeNote, !scopeNote.isEmpty {
                    Text(scopeNote)
                        .font(.caption)
                        .foregroundStyle(HousePalette.brandCardSubtle)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 20)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity)
            .background(HousePalette.brandCreamCard)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(HousePalette.brandWarmGold.opacity(0.45), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.22), radius: 12, y: 5)
        .environment(\.colorScheme, .light)
    }

    private func copySeatLink(_ value: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = value
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        #endif
    }
}

struct PersonalSeatPlaceCardSheet: View {
    let playerName: String
    let houseName: String
    let seatLink: URL
    var scopeNote: String? = nil

    var body: some View {
        RoomSheet(title: "\(playerName)’s seat") {
            PersonalSeatPlaceCard(
                playerName: playerName,
                houseName: houseName,
                seatLink: seatLink,
                scopeNote: scopeNote
            )
            .padding(.top, 16)
        }
    }
}
