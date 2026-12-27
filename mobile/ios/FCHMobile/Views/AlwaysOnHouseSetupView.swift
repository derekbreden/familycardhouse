import SwiftUI
import FCHMobileCore
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Post-subscribe & Host-editable front door setup:
/// 1) Name your house & claim `<slug>.familycardhouse.com`
/// 2) Save a Passkey (primary) or link Sign in with Apple / Sign in with Google for Mac, iPad & web.
struct AlwaysOnHouseSetupView: View {
    @Bindable var session: HouseSessionModel
    let room: LiveHouseRoomState
    @Environment(\.dismiss) private var dismiss

    @State private var houseName: String
    @State private var hostName: String
    @State private var slugText: String
    @State private var slugStatus: SlugCheckState = .idle
    @State private var checkTask: Task<Void, Never>?
    @State private var saving = false
    @State private var saveError: String?
    @State private var savedBanner: String?
    @FocusState private var focusedField: Field?

    private enum Field { case houseName, hostName, slug }

    private enum SlugCheckState: Equatable {
        case idle
        case checking
        case current(String)
        case available(String)
        case unavailable(String)
    }

    init(session: HouseSessionModel, room: LiveHouseRoomState) {
        self.session = session
        self.room = room
        let existingHost = room.seats.first(where: { $0.id == room.yourSeatID })?.name
            ?? session.personalPrefs.displayName
        let cleanHost = existingHost == "Host" ? "" : existingHost
        let suggestedSlug: String = {
            if let current = room.slug, !current.isEmpty { return current }
            let seed = cleanHost.isEmpty ? room.houseName : cleanHost
            let normalized = seed
                .lowercased()
                .unicodeScalars
                .filter { ($0.value >= 97 && $0.value <= 122) || ($0.value >= 48 && $0.value <= 57) }
            let s = String(String.UnicodeScalarView(normalized).prefix(20))
            return s.count >= 3 ? s : ""
        }()
        _houseName = State(initialValue: room.houseName)
        _hostName = State(initialValue: cleanHost)
        _slugText = State(initialValue: suggestedSlug)
    }

    private var cleanSlug: String {
        slugText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .filter { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "-" }
    }

    private var canSaveIdentity: Bool {
        guard !saving else { return false }
        let nameOK = !houseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if !cleanSlug.isEmpty {
            if case .unavailable = slugStatus { return false }
            if case .checking = slugStatus { return false }
        }
        return nameOK
    }

    var body: some View {
        RoomSheet(
            title: "Your Front Door",
            subtitle: "Always-on Family Cardhouse",
            action: "Done",
            onFinish: {
                session.cloudSubscriptions.updateHostedHouseMetadata(setupCompleted: true)
                dismiss()
            }
        ) {
            Text("Claim a permanent web address your family can visit anytime from any browser, phone, or tablet.")
                .font(.subheadline)
                .foregroundStyle(Room.muted)
                .padding(.top, 14)
                .padding(.bottom, 12)

            RoomGroup {
                VStack(alignment: .leading, spacing: 6) {
                    Text("House name")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Room.muted)
                    TextField(
                        "Sunday House",
                        text: $houseName,
                        prompt: Text("Sunday House").foregroundStyle(Room.muted)
                    )
                    .focused($focusedField, equals: .houseName)
                    .autocorrectionDisabled()
                    .textFieldStyle(.plain)
                    .foregroundStyle(Room.ink)
                    .tint(Room.accent)
                    .submitLabel(.next)
                    .onSubmit { focusedField = .hostName }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 46)
                    .background(Room.sheet, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(focusedField == .houseName ? Room.accent : Room.rule, lineWidth: focusedField == .houseName ? 2 : 1)
                    )
                }
                .padding(.vertical, 12)

                RoomLine()

                VStack(alignment: .leading, spacing: 6) {
                    Text("Your name at the table")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Room.muted)
                    TextField(
                        "Your name",
                        text: $hostName,
                        prompt: Text("Your name").foregroundStyle(Room.muted)
                    )
                    .focused($focusedField, equals: .hostName)
                    .textFieldStyle(.plain)
                    .foregroundStyle(Room.ink)
                    .tint(Room.accent)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .onSubmit { focusedField = .slug }
                    .onChange(of: hostName) { _, next in
                        let clamped = PlayerName.clampTyping(next)
                        if clamped != next { hostName = clamped }
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 46)
                    .background(Room.sheet, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(focusedField == .hostName ? Room.accent : Room.rule, lineWidth: focusedField == .hostName ? 2 : 1)
                    )
                }
                .padding(.vertical, 12)

                RoomLine()

                VStack(alignment: .leading, spacing: 6) {
                    Text("Web address")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Room.muted)
                    HStack(spacing: 4) {
                        TextField(
                            "yourfamily",
                            text: $slugText,
                            prompt: Text("yourfamily").foregroundStyle(Room.muted)
                        )
                        .focused($focusedField, equals: .slug)
                        .textFieldStyle(.plain)
                        .foregroundStyle(Room.ink)
                        .tint(Room.accent)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.asciiCapable)
                        #endif
                        .submitLabel(.done)
                        .onSubmit { focusedField = nil }
                        .onChange(of: slugText) { _, next in
                            let filtered = next
                                .lowercased()
                                .filter { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "-" }
                            let capped = String(filtered.prefix(32))
                            if capped != next { slugText = capped }
                            scheduleSlugCheck(capped)
                        }

                        Text(".familycardhouse.com")
                            .font(.subheadline.monospaced())
                            .foregroundStyle(Room.muted)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 46)
                    .background(Room.sheet, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(focusedField == .slug ? Room.accent : Room.rule, lineWidth: focusedField == .slug ? 2 : 1)
                    )

                    slugFeedbackLine
                }
                .padding(.vertical, 12)
            }

            if let saveError {
                Text(saveError)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Room.warning)
                    .padding(.top, 10)
            }
            if let savedBanner {
                Text(savedBanner)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Room.accent)
                    .padding(.top, 10)
            }

            Button {
                HouseHaptics.medium()
                saveIdentity()
            } label: {
                HStack(spacing: 8) {
                    if saving { ProgressView().tint(HousePalette.brandInk) }
                    Text(saving ? "Saving…" : (cleanSlug.isEmpty ? "Save house name" : "Claim \(cleanSlug).familycardhouse.com"))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(InvitationButton())
            .disabled(!canSaveIdentity)
            .padding(.top, 14)

            Text("Sign in on Mac, iPad & web")
                .font(.system(.title3, design: .serif, weight: .semibold))
                .padding(.top, 26)
                .padding(.bottom, 6)

            CrossDeviceSignInSection(
                session: session,
                room: room,
                subtitle: "Save a Face ID Passkey (syncs via iCloud Keychain) or link Apple or Google so you can open Host mode from any browser.",
                showSignOut: false
            )
        }
        .onAppear {
            if !cleanSlug.isEmpty {
                scheduleSlugCheck(cleanSlug)
            }
        }
        .onDisappear {
            checkTask?.cancel()
        }
    }

    @ViewBuilder
    private var slugFeedbackLine: some View {
        switch slugStatus {
        case .idle:
            EmptyView()
        case .checking:
            Text("Checking availability…")
                .font(.caption)
                .foregroundStyle(Room.muted)
        case .current(let s):
            Label("\(s).familycardhouse.com is your current address", systemImage: "checkmark.circle.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(Room.accent)
        case .available(let s):
            Label("\(s).familycardhouse.com is available", systemImage: "checkmark.circle.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(Room.accent)
        case .unavailable(let reason):
            Label(reason, systemImage: "exclamationmark.circle.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(Room.warning)
        }
    }

    private func scheduleSlugCheck(_ raw: String) {
        checkTask?.cancel()
        guard !raw.isEmpty else {
            slugStatus = .idle
            return
        }
        if raw == room.slug {
            slugStatus = .current(raw)
            return
        }
        if raw.count < 3 {
            slugStatus = .unavailable("Choose at least 3 letters or numbers.")
            return
        }
        slugStatus = .checking
        checkTask = Task {
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled else { return }
            do {
                let res = try await session.checkSlugAvailable(raw, in: room)
                guard !Task.isCancelled else { return }
                if res.available {
                    slugStatus = res.ownedByHouse ? .current(res.slug) : .available(res.slug)
                } else {
                    slugStatus = .unavailable(res.message ?? "That address isn’t available.")
                }
            } catch {
                if !Task.isCancelled { slugStatus = .idle }
            }
        }
    }

    private func saveIdentity() {
        focusedField = nil
        saving = true
        saveError = nil
        savedBanner = nil
        let targetName = houseName.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetHost = PersonalPrefs.sanitizeDisplayName(hostName)
        let targetSlug = cleanSlug

        Task {
            defer { saving = false }
            do {
                if !targetHost.isEmpty {
                    session.personalPrefs.displayName = targetHost
                    try? await session.updateSeat(.name(targetHost), in: room)
                }
                let updated = try await session.updateHouseIdentity(
                    name: targetName.isEmpty ? nil : targetName,
                    slug: targetSlug.isEmpty ? nil : .some(targetSlug),
                    in: room
                )
                HouseHaptics.success()
                if let s = updated.slug, !s.isEmpty {
                    slugText = s
                    slugStatus = .current(s)
                    savedBanner = "Saved! Your front door is live at https://\(s).familycardhouse.com"
                } else {
                    savedBanner = "House details saved."
                }
            } catch {
                saveError = error.localizedDescription
            }
        }
    }
}

/// Reusable Apple HIG cross-device sign-in card used in Setup, HouseSheet, and Settings
/// so Host, Co-hosts, and Guests can add Passkeys, Sign in with Apple, or Sign in with Google anytime.
struct CrossDeviceSignInSection: View {
    @Bindable var session: HouseSessionModel
    let room: LiveHouseRoomState
    var subtitle: String = "Keep your chair across iPhone, iPad, Mac, and web without needing a fresh invite link."
    var showSignOut: Bool = false
    var onSignedOut: (() -> Void)? = nil

    @State private var identities: SeatIdentitiesResponse?
    @State private var loading = false
    @State private var busyProvider: String?
    @State private var statusText: String?
    @State private var errorText: String?
    @State private var confirmingSignOut = false

    var body: some View {
        RoomGroup {
            VStack(alignment: .leading, spacing: 12) {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(Room.muted)
                    .fixedSize(horizontal: false, vertical: true)

                if let identities {
                    let hasAny = !identities.passkeys.isEmpty || !identities.identities.isEmpty
                    if hasAny {
                        VStack(spacing: 0) {
                            ForEach(identities.passkeys) { pk in
                                linkedRow(
                                    title: pk.label ?? "Passkey",
                                    detail: "Passkey · iCloud Keychain",
                                    symbol: "key.fill"
                                ) {
                                    remove(passkeyID: pk.credentialID, provider: nil, label: pk.label ?? "Passkey")
                                }
                                RoomLine()
                            }
                            ForEach(identities.identities) { idItem in
                                let title = idItem.provider == "apple" ? "Apple" : "Google"
                                linkedRow(
                                    title: title,
                                    detail: idItem.label ?? "Sign in with \(title)",
                                    symbol: idItem.provider == "apple" ? "apple.logo" : "globe"
                                ) {
                                    remove(passkeyID: nil, provider: idItem.provider, label: title)
                                }
                                RoomLine()
                            }
                        }
                    }
                } else if loading {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Checking saved sign-ins…")
                            .font(.footnote)
                            .foregroundStyle(Room.muted)
                    }
                }

                // Primary: Passkey (Face ID / Touch ID synced via iCloud Keychain)
                Button {
                    HouseHaptics.medium()
                    performLink("passkey")
                } label: {
                    HStack(spacing: 8) {
                        if busyProvider == "passkey" {
                            ProgressView().tint(Room.onAccent)
                        } else {
                            Image(systemName: "person.badge.key.fill")
                        }
                        Text(busyProvider == "passkey" ? "Saving Passkey…" : "Save Passkey on this device")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(RoomButton())
                .disabled(busyProvider != nil)

                // Equal-prominence Apple + Google fallback buttons (Apple HIG 4.8)
                VStack(spacing: 10) {
                    Button {
                        HouseHaptics.light()
                        performLink("apple")
                    } label: {
                        HStack(spacing: 8) {
                            if busyProvider == "apple" {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "apple.logo")
                                    .font(.system(size: 16, weight: .semibold))
                            }
                            Text("Continue with Apple")
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(Color.black, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(RoomChoicePressStyle(cornerRadius: 11))
                    .disabled(busyProvider != nil)

                    if room.authProviders.google {
                        Button {
                            HouseHaptics.light()
                            performLink("google")
                        } label: {
                            HStack(spacing: 8) {
                                if busyProvider == "google" {
                                    ProgressView().tint(Color(red: 0.12, green: 0.12, blue: 0.12))
                                } else {
                                    Text("G")
                                        .font(.system(size: 16, weight: .bold, design: .rounded))
                                        .foregroundStyle(Color(red: 0.26, green: 0.52, blue: 0.96))
                                }
                                Text("Continue with Google")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color(red: 0.12, green: 0.12, blue: 0.12))
                            }
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(Room.rule, lineWidth: 1)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                        .buttonStyle(RoomChoicePressStyle(cornerRadius: 11))
                        .disabled(busyProvider != nil)
                    }
                }

                if let statusText {
                    Text(statusText)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Room.accent)
                }
                if let errorText {
                    Text(errorText)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Room.warning)
                }

                if showSignOut {
                    RoomLine()
                    RoomRow(title: "Sign out on this device", destructive: true) {
                        confirmingSignOut = true
                    }
                    .alert("Sign out on this device?", isPresented: $confirmingSignOut) {
                        Button("Sign out", role: .destructive) {
                            session.signOutCurrentSeat(in: room)
                            onSignedOut?()
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Your chair stays saved in the house. You can sign back in anytime with your Passkey, Apple, or Google.")
                    }
                }
            }
            .padding(.vertical, 12)
        }
        .task(id: room.yourSeatID) {
            await reloadIdentities()
        }
    }

    private func linkedRow(title: String, detail: String, symbol: String, onRemove: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Room.accent)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Room.ink)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Room.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button {
                HouseHaptics.light()
                onRemove()
            } label: {
                Text("Remove")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Room.warning)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(RoomRowPressStyle())
            .disabled(busyProvider != nil)
        }
        .padding(.vertical, 6)
    }

    private func reloadIdentities() async {
        loading = true
        defer { loading = false }
        identities = try? await session.fetchLinkedIdentities(in: room)
    }

    private func performLink(_ provider: String) {
        busyProvider = provider
        statusText = nil
        errorText = nil
        Task {
            defer { busyProvider = nil }
            do {
                switch provider {
                case "passkey":
                    try await session.linkPasskey(in: room)
                    HouseHaptics.success()
                    statusText = "Passkey saved. You can sign straight in on your other devices."
                case "apple":
                    try await session.linkApple(in: room)
                    HouseHaptics.success()
                    statusText = "Apple linked to your chair."
                case "google":
                    try await session.linkGoogle(in: room)
                    HouseHaptics.success()
                    statusText = "Google linked to your chair."
                default:
                    return
                }
                await reloadIdentities()
            } catch HouseAuthError.cancelled {
                // Silent cancel
            } catch {
                errorText = error.localizedDescription
            }
        }
    }

    private func remove(passkeyID: String?, provider: String?, label: String) {
        busyProvider = "remove"
        statusText = nil
        errorText = nil
        Task {
            defer { busyProvider = nil }
            do {
                try await session.removeLinkedIdentity(passkeyID: passkeyID, provider: provider, in: room)
                statusText = "\(label) removed."
                await reloadIdentities()
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}

struct CrossDeviceSignInSheet: View {
    @Bindable var session: HouseSessionModel
    let room: LiveHouseRoomState

    var body: some View {
        RoomSheet(title: "Sign in on other devices", subtitle: room.publicDoorDisplay ?? room.houseName) {
            CrossDeviceSignInSection(
                session: session,
                room: room,
                subtitle: "Save a Face ID Passkey or link Apple or Google so you can walk straight into \(room.isOwner ? "Host mode" : "your chair") from Mac, iPad, or any browser.",
                showSignOut: false
            )
            .padding(.top, 14)
        }
    }
}
