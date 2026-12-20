import SwiftUI
import FCHMobileCore
import CoreImage.CIFilterBuiltins

struct HouseSheet: View {
    let session: HouseSessionModel
    let room: LiveHouseRoomState
    @State private var busy = false
    @State private var failed = false

    var body: some View {
        RoomSheet(title: "The House") {
            if let link = room.inviteURL {
                VStack(spacing: 14) {
                    if let image = qr(for: link) {
                        Image(decorative: image, scale: 1)
                            .interpolation(.none).resizable().scaledToFit()
                            .frame(width: 172, height: 172)
                            .padding(24).background(.white)
                            .accessibilityHidden(true)
                    }
                    ShareLink(item: link) {
                        Label("Share invite link", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(RoomButton())
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
                RoomSwitch(title: "Ask before sitting down", isOn: Binding(
                    get: { room.askFirst }, set: { update(.askFirst($0)) }
                ))
                .disabled(busy)
            } else {
                Text("Open an invitation on the host computer to share it here.")
                    .foregroundStyle(Room.muted).padding(.vertical, 18)
            }
            if failed {
                Text("The host computer couldn’t make that change. Try again there.")
                    .foregroundStyle(Room.warning)
            }
            if !room.pending.isEmpty {
                RoomLine()
                Text("At the door")
                    .font(.system(.title2, design: .serif, weight: .semibold)).padding(.vertical, 14)
                ForEach(room.pending) { knock in
                    HStack {
                        Text(knock.guestName)
                        Spacer()
                        Button { update(.answerKnock(id: knock.id, admit: false)) } label: {
                            Text("Decline").frame(minHeight: 44)
                        }
                        .buttonStyle(.plain).foregroundStyle(Room.warning)
                        Button("Admit") { update(.answerKnock(id: knock.id, admit: true)) }
                            .buttonStyle(RoomButton())
                    }
                    .disabled(busy)
                    .padding(.bottom, 8)
                }
            }
            RoomLine()
            Text("At the table")
                .font(.system(.title2, design: .serif, weight: .semibold)).padding(.top, 18)
            ForEach(room.seats) { seat in
                HStack {
                    Text(seat.name)
                    Spacer()
                    Text(room.onlineSeatIDs.contains(seat.id) ? "Here" : "Away")
                        .font(.subheadline).foregroundStyle(Room.muted)
                }
                .padding(.vertical, 12)
                RoomLine()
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

    private func qr(for link: URL) -> CGImage? {
        let generator = CIFilter.qrCodeGenerator()
        generator.message = Data(link.absoluteString.utf8)
        guard let image = generator.outputImage else { return nil }
        let scaled = image.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        return CIContext().createCGImage(scaled, from: scaled.extent)
    }
}
