import SwiftUI
import FCHMobileCore
import CoreImage.CIFilterBuiltins
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Host administration sheet for both laptop-hosted houses and Apple-subscribed Always-on houses:
/// crisp native QR code, `Text invite link to family` ShareLink, `Copy link`, seated players,
/// knock/admit controls, Deal any of the 6 games, `.fchhouse` backup export, and 1-tap Apple
/// `Manage Subscription`.
struct HouseSheet: View {
    @Bindable var session: HouseSessionModel
    let room: LiveHouseRoomState
    var showDoneButton: Bool = true
    var scrollable: Bool = true
    @Environment(\.dismiss) private var dismiss

    @State private var busy = false
    @State private var failed = false
    @State private var copiedLink = false
    @State private var exportingBackup = false
    @State private var exportedBackupURL: URL?
    @State private var exportError: String?

    private var isCloudManaged: Bool {
        room.isCloudHosted || session.cloudSubscriptions.isSubscribed
    }

    private var activeInviteURL: URL? {
        room.inviteURL ?? session.cloudSubscriptions.activeHostedHouse?.inviteURLObject
    }

    var body: some View {
        RoomSheet(
            title: room.isCloudHosted ? room.houseName : "The House",
            action: showDoneButton ? "Done" : "Close",
            scrollable: scrollable
        ) {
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
            }

            if let link = activeInviteURL {
                VStack(spacing: 10) {
                    if let image = Self.qrImage(for: link) {
                        Image(decorative: image, scale: 1)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 124, height: 124)
                            .padding(12)
                            .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(Room.rule, lineWidth: 1)
                            )
                            .accessibilityHidden(true)
                    }

                    Text(link.absoluteString)
                        .font(.caption.monospaced())
                        .foregroundStyle(Room.muted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .padding(.horizontal, 4)

                    HStack(spacing: 10) {
                        ShareLink(
                            item: link,
                            subject: Text(room.houseName),
                            message: Text("Pull up a chair at \(room.houseName):")
                        ) {
                            Label("Text invite link to family", systemImage: "message.fill")
                        }
                        .buttonStyle(RoomButton(expanded: true))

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
                            .padding(.horizontal, 12)
                            .frame(minHeight: 46)
                            .background(Room.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)

                RoomLine()
                RoomSwitch(title: "Ask before sitting down", isOn: Binding(
                    get: { room.askFirst },
                    set: { update(.askFirst($0)) }
                ))
                .disabled(busy)
            } else {
                Text("Open an invitation on the host computer to share it here.")
                    .foregroundStyle(Room.muted)
                    .padding(.vertical, 16)
            }

            if failed {
                Text("Couldn’t save that change right now. Try again in a moment.")
                    .foregroundStyle(Room.warning)
                    .padding(.bottom, 6)
            }

            if !room.pending.isEmpty {
                RoomLine()
                Text("At the door")
                    .font(.system(.title3, design: .serif, weight: .semibold))
                    .padding(.top, 10)
                    .padding(.bottom, 6)
                ForEach(room.pending) { knock in
                    HStack {
                        Text(knock.guestName)
                            .font(.body.weight(.medium))
                        Spacer()
                        Button { update(.answerKnock(id: knock.id, admit: false)) } label: {
                            Text("Decline").frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Room.warning)
                        Button("Admit") { update(.answerKnock(id: knock.id, admit: true)) }
                            .buttonStyle(RoomButton())
                    }
                    .disabled(busy)
                    .padding(.bottom, 6)
                }
            }

            RoomLine()
            Text("At the table")
                .font(.system(.title3, design: .serif, weight: .semibold))
                .padding(.top, 10)
                .padding(.bottom, 4)

            ForEach(room.seats) { seat in
                HStack {
                    Text(seat.name)
                        .font(.subheadline.weight(.medium))
                    if seat.role == .host {
                        Text("Host")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Room.accent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Room.accent.opacity(0.10), in: Capsule())
                    }
                    Spacer()
                    Text(room.onlineSeatIDs.contains(seat.id) ? "Here" : "Away")
                        .font(.subheadline)
                        .foregroundStyle(room.onlineSeatIDs.contains(seat.id) ? Room.accent : Room.muted)
                }
                .padding(.vertical, 6)
                RoomLine()
            }

            // Deal any of the 6 games directly from the host panel
            Text("Deal a game")
                .font(.system(.title3, design: .serif, weight: .semibold))
                .padding(.top, 12)
                .padding(.bottom, 6)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(GameKind.allCases) { kind in
                    let ready = max(room.seats.count, room.setup(for: kind).seats) >= kind.minPlayers
                    Button {
                        HouseHaptics.medium()
                        session.startLiveGame(kind)
                        dismiss()
                    } label: {
                        HStack(spacing: 4) {
                            Text(kind.shortTitle)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Spacer(minLength: 2)
                            Image(systemName: "play.fill")
                                .font(.system(size: 9))
                        }
                        .foregroundStyle(ready ? Room.accent : Room.muted)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(
                            Room.accent.opacity(ready ? 0.10 : 0.04),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!ready)
                }
            }
            .padding(.bottom, 12)

            if isCloudManaged {
                RoomLine()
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
                    }
                    .buttonStyle(.plain)
                } else {
                    RoomRow(
                        title: exportingBackup ? "Preparing backup…" : "Back up your house",
                        detail: "Save a .fchhouse copy for Mac or Windows anytime",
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
                    title: "Manage Subscription",
                    detail: "Cancel anytime in Apple Settings",
                    symbol: "creditcard"
                ) {
                    Task { await session.cloudSubscriptions.showManageSubscriptions() }
                }
            }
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
