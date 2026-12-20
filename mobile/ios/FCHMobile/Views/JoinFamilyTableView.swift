import SwiftUI
import FCHMobileCore
#if canImport(UIKit)
import UIKit
#endif

/// Full native destination right after tapping "Join a Family Table" (App Store Shot 2!).
/// Calm, tactile, zero black boxes, zero raw URL echoes: Scan Host's QR Code, Paste Invite Link
/// with instant human preview, Saved Family Tables when returning, and native Doorway/Knock flow.
struct JoinFamilyTableView: View {
    @Bindable var session: HouseSessionModel
    @State private var guestNameDraft: String = ""
    @State private var renameTarget: HouseBookmark?
    @State private var renameText: String = ""
    @Environment(\.dismiss) private var dismiss

    private var parsedPreview: ParsedInviteLink? {
        let trimmed = session.inviteInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return try? InviteLinkParser.parse(trimmed)
    }

    var body: some View {
        ZStack {
            FeltBackgroundView()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    headerBar

                    if let doorway = session.doorway {
                        doorwayCard(doorway)
                    } else {
                        joinMethodsContent
                    }

                    if !session.savedHouses.isEmpty {
                        savedHousesSection
                    }

                    footerReassurance
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 36)
                .frame(maxWidth: 500)
                .frame(maxWidth: .infinity)
            }
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .onAppear {
            if guestNameDraft.isEmpty {
                guestNameDraft = session.personalPrefs.displayName
            }
        }
        .alert("Rename Table", isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )) {
            TextField("Table name", text: $renameText)
            Button("Save") {
                if let target = renameTarget {
                    session.renameBookmark(target, to: renameText)
                }
                renameTarget = nil
            }
            Button("Cancel", role: .cancel) { renameTarget = nil }
        }
    }

    // MARK: - Custom Compact Header Bar

    private var headerBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button {
                    HouseHaptics.light()
                    if session.doorway != nil {
                        session.cancelDoorway()
                    } else {
                        dismiss()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.backward")
                            .font(.subheadline.weight(.semibold))
                        Text("Back")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(HousePalette.brass)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(HousePalette.well.opacity(0.78), in: Capsule())
                    .overlay(Capsule().strokeBorder(HousePalette.hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Spacer()
            }
            .padding(.top, 8)

            VStack(alignment: .leading, spacing: 5) {
                Text("Join a Family Table")
                    .font(.system(size: 30, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)

                if session.doorway == nil {
                    Text("Ask whoever opened the table on their Mac or Windows computer for their QR code or invite link.")
                        .font(.subheadline)
                        .foregroundStyle(HousePalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Primary Join Methods (QR Scan + Paste Link)

    private var joinMethodsContent: some View {
        VStack(spacing: 16) {
            // Option 1: Scan Host's QR Code (Primary visual path!)
            Button {
                HouseHaptics.medium()
                session.showQRScanner = true
            } label: {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(HousePalette.baizeEdge.opacity(0.22))
                            .frame(width: 54, height: 54)
                        Image(systemName: "qrcode.viewfinder")
                            .font(.system(size: 27, weight: .semibold))
                            .foregroundStyle(HousePalette.brassInk)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Scan Host’s QR Code")
                            .font(.system(size: 18, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.brassInk)
                        Text("Point your camera at the code on their computer")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(HousePalette.brassInk.opacity(0.82))
                            .multilineTextAlignment(.leading)
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "arrow.right")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(HousePalette.brassInk)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 15)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(HousePalette.brass)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.28), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            // Option 2: Paste Invite Link (Warm recessed felt well — zero harsh black box!)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "link")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HousePalette.brass)
                    Text("Or Paste an Invite Link")
                        .font(.system(size: 18, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)
                }

                Text("Tapped a link in Messages or Mail? It usually opens right away — or paste it below.")
                    .font(.footnote)
                    .foregroundStyle(HousePalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                // Warm calibrated input field with built-in 1-tap Paste button
                HStack(spacing: 8) {
                    ZStack(alignment: .leading) {
                        if session.inviteInput.isEmpty {
                            Text("Paste link from Messages or Mail")
                                .font(.subheadline)
                                .foregroundStyle(HousePalette.textMuted)
                                .allowsHitTesting(false)
                        }
                        TextField("", text: $session.inviteInput)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(HousePalette.textPrimary)
                            .tint(HousePalette.brass)
                            .textFieldStyle(.plain)
                            #if canImport(UIKit)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            #endif
                            .autocorrectionDisabled()
                            .onSubmit {
                                if parsedPreview != nil {
                                    session.joinFromInput()
                                }
                            }
                    }

                    if !session.inviteInput.isEmpty {
                        Button {
                            session.inviteInput = ""
                            session.inviteErrorMessage = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.subheadline)
                                .foregroundStyle(HousePalette.textMuted)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear invite link")
                    } else {
                        Button {
                            pasteFromClipboard()
                        } label: {
                            Text("Paste")
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(HousePalette.brass)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(HousePalette.raised, in: Capsule())
                                .overlay(Capsule().strokeBorder(HousePalette.brass.opacity(0.45), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(HousePalette.baizeEdge.opacity(0.88))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            parsedPreview != nil ? HousePalette.liveEmerald.opacity(0.65) : HousePalette.hairlineStrong,
                            lineWidth: 1.2
                        )
                )

                // Calm human-readable validation feedback (never raw URL jargon)
                if let preview = parsedPreview {
                    HStack(spacing: 7) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(HousePalette.liveEmerald)
                        Text(previewLabel(for: preview))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(HousePalette.liveEmerald)
                    }
                } else if let error = session.inviteErrorMessage {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundStyle(HousePalette.alertCoral)
                        Text(error)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(HousePalette.alertCoral)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Button {
                    HouseHaptics.medium()
                    session.joinFromInput()
                } label: {
                    HStack(spacing: 8) {
                        Text("Continue")
                        Image(systemName: "arrow.right")
                    }
                }
                .buttonStyle(BrassPrimaryButtonStyle())
                .disabled(parsedPreview == nil)
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(HousePalette.well.opacity(0.80))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(HousePalette.hairline, lineWidth: 1)
            )
        }
    }

    // MARK: - Native Doorway (Seat Name & Host Approval Flow)

    private func doorwayCard(_ ctx: DoorwayContext) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            switch ctx.stage {
            case .loadingInfo:
                HStack(spacing: 12) {
                    ProgressView()
                        .tint(HousePalette.brass)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Checking the family table…")
                            .font(.system(size: 18, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)
                        Text("Connecting straight to your host’s computer")
                            .font(.footnote)
                            .foregroundStyle(HousePalette.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)

            case let .readyToEnter(houseName, requiresHostAdmission):
                HStack(spacing: 8) {
                    Circle()
                        .fill(HousePalette.liveEmerald)
                        .frame(width: 9, height: 9)
                    Text("TABLE OPEN")
                        .font(.caption.weight(.bold))
                        .tracking(0.8)
                        .foregroundStyle(HousePalette.liveEmerald)
                }

                Text(houseName)
                    .font(.system(size: 24, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)

                Text(
                    requiresHostAdmission
                        ? "Choose the name shown on your chair. Your host will tap Admit on their computer."
                        : "Choose the name shown on your chair and sit right down."
                )
                .font(.subheadline)
                .foregroundStyle(HousePalette.textSecondary)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Your Name on the Chair")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(HousePalette.textMuted)
                    ZStack(alignment: .leading) {
                        if guestNameDraft.isEmpty {
                            Text("e.g. Sarah or Grandpa")
                                .font(.body)
                                .foregroundStyle(HousePalette.textMuted)
                                .allowsHitTesting(false)
                        }
                        TextField("", text: $guestNameDraft)
                            .font(.body.weight(.medium))
                            .foregroundStyle(HousePalette.textPrimary)
                            .tint(HousePalette.brass)
                            .textFieldStyle(.plain)
                            .autocorrectionDisabled()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(HousePalette.baizeEdge, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(HousePalette.hairlineStrong, lineWidth: 1)
                    )
                }

                preJoinMediaControls

                let trimmedName = guestNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                Button {
                    HouseHaptics.medium()
                    session.confirmDoorwayJoin(guestName: trimmedName)
                } label: {
                    Text(requiresHostAdmission ? "Knock to Join" : "Sit Down")
                }
                .buttonStyle(BrassPrimaryButtonStyle())
                .disabled(trimmedName.isEmpty)

            case .submitting, .connecting:
                HStack(spacing: 12) {
                    ProgressView()
                        .tint(HousePalette.brass)
                    Text("Pulling up your chair…")
                        .font(.system(size: 18, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)
                }
                .padding(.vertical, 6)

            case let .waitingForHost(houseName, _, _):
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        ProgressView()
                            .tint(HousePalette.brass)
                        Text("Waiting for \(houseName)’s host…")
                            .font(.system(size: 19, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)
                    }
                    Text("You knocked! As soon as the host taps Admit on their computer, the table opens automatically.")
                        .font(.subheadline)
                        .foregroundStyle(HousePalette.textSecondary)

                    Button("Cancel") {
                        session.cancelDoorway()
                    }
                    .buttonStyle(FeltRaisedButtonStyle())
                    .frame(height: 44)
                }

            case .failed(let message):
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Image(systemName: "wifi.exclamationmark")
                            .foregroundStyle(HousePalette.alertCoral)
                        Text("Could Not Reach Table")
                            .font(.system(size: 19, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)
                    }
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(HousePalette.textSecondary)

                    HStack(spacing: 10) {
                        Button("Try Again") {
                            session.beginJoinFlow(from: ctx.invite)
                        }
                        .buttonStyle(BrassPrimaryButtonStyle())

                        Button("Use Another Link") {
                            session.cancelDoorway()
                        }
                        .buttonStyle(FeltRaisedButtonStyle())
                        .frame(height: 50)
                    }
                }
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(HousePalette.well.opacity(0.86))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(HousePalette.brass.opacity(0.42), lineWidth: 1.2)
        )
    }

    private var preJoinMediaControls: some View {
        let micOn = session.personalPrefs.autoJoinAudio
        let camOn = session.personalPrefs.autoJoinCamera

        return VStack(spacing: 10) {
            Toggle(isOn: $session.personalPrefs.autoJoinAudio) {
                Label("Join with Microphone", systemImage: micOn ? "mic.fill" : "mic.slash.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(HousePalette.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .tint(HousePalette.liveEmerald)

            Toggle(isOn: $session.personalPrefs.autoJoinCamera) {
                Label("Join with Camera", systemImage: camOn ? "video.fill" : "video.slash.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(HousePalette.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .tint(HousePalette.liveEmerald)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(HousePalette.baizeEdge.opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(HousePalette.hairline, lineWidth: 1)
        )
    }

    // MARK: - Saved Family Tables (Returning Guests Only)

    private var savedHousesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("YOUR SAVED FAMILY TABLES")
                .font(.caption.weight(.bold))
                .tracking(0.8)
                .foregroundStyle(HousePalette.textMuted)
                .padding(.horizontal, 4)

            VStack(spacing: 8) {
                ForEach(session.savedHouses) { house in
                    let status = session.houseLiveStatus[house.id] ?? .offline
                    let isOnline = status == .online
                    HStack(spacing: 12) {
                        Circle()
                            .fill(isOnline ? HousePalette.liveEmerald : HousePalette.textMuted.opacity(0.5))
                            .frame(width: 9, height: 9)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(house.name)
                                .font(.system(size: 16, weight: .bold, design: .serif))
                                .foregroundStyle(HousePalette.textPrimary)
                            Text(isOnline ? "Open now" : "Host computer closed")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(isOnline ? HousePalette.liveEmerald : HousePalette.textMuted)
                        }

                        Spacer()

                        Button {
                            HouseHaptics.medium()
                            session.openSavedBookmark(house)
                        } label: {
                            Text("Sit Down")
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(isOnline ? HousePalette.brassInk : HousePalette.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(isOnline ? HousePalette.brass : HousePalette.raised)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(HousePalette.well.opacity(0.76))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(HousePalette.hairline, lineWidth: 1)
                    )
                    .contextMenu {
                        Button("Rename Table") {
                            renameText = house.name
                            renameTarget = house
                        }
                        Button("Forget Table", role: .destructive) {
                            session.removeBookmark(house)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Quiet Architectural Reassurance (Zero Prices / External Buy Links)

    private var footerReassurance: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lock.shield.fill")
                .font(.subheadline)
                .foregroundStyle(HousePalette.brass.opacity(0.85))
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text("Private to your family — no accounts needed")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(HousePalette.textPrimary)
                Text("Works over home Wi-Fi or anywhere over the internet when a host opens a table on Mac or Windows.")
                    .font(.caption)
                    .foregroundStyle(HousePalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(HousePalette.raised.opacity(0.32))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(HousePalette.hairline, lineWidth: 1)
        )
    }

    private func pasteFromClipboard() {
        #if canImport(UIKit)
        if let text = UIPasteboard.general.string {
            HouseHaptics.light()
            session.inviteInput = text.trimmingCharacters(in: .whitespacesAndNewlines)
            session.inviteErrorMessage = nil
        }
        #endif
    }

    private func previewLabel(for parsed: ParsedInviteLink) -> String {
        switch parsed.sourceKind {
        case .localNetworkHTTP, .loopbackHTTP:
            return "Ready · Home Wi-Fi family table found"
        case .universalLink, .directHTTPS, .customScheme:
            return "Ready · Family invite link recognized"
        }
    }
}
