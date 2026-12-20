import SwiftUI
import FCHMobileCore

struct WelcomeHomeView: View {
    @Bindable var session: HouseSessionModel
    @State private var showHostGuideSheet = false

    private var primarySavedHouse: HouseBookmark? {
        session.savedHouses.first(where: { session.houseLiveStatus[$0.id] == .online })
            ?? session.savedHouses.first
    }

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > 800 && geo.size.width > geo.size.height
            ScrollView {
                VStack(spacing: 0) {
                    Button {
                        session.showPrefsSheet = true
                    } label: {
                        Label("My Deck", systemImage: "slider.horizontal.3")
                            .font(.body.weight(.medium))
                            .foregroundStyle(Room.accent)
                            .frame(minHeight: 48)
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, 24)
                    .padding(.top, 8)
                    Spacer(minLength: 12)
                    let layout = landscape
                        ? AnyLayout(HStackLayout(spacing: 62))
                        : AnyLayout(VStackLayout(spacing: 22))
                    layout {
                        VStack(spacing: 14) {
                            if let mark = Image(houseAsset: "HouseWordmark") {
                                mark.renderingMode(.template).resizable().scaledToFit()
                                    .frame(width: landscape ? 225 : 197)
                                    .accessibilityLabel("Family Card House")
                            } else {
                                Text("Family Card House")
                                    .font(.system(.largeTitle, design: .serif, weight: .bold))
                            }
                            DeckPreview(prefs: session.personalPrefs)
                        }
                        .frame(maxWidth: 384)
                        VStack(spacing: 12) {
                            if let house = primarySavedHouse {
                                RoomRow(title: house.name, detail: status(house), symbol: "house") {
                                    session.openSavedBookmark(house)
                                }
                                RoomLine().padding(.bottom, 10)
                            }
                            Button("Play solo") {
                                HouseHaptics.light()
                                session.openGameShelf()
                            }
                            .buttonStyle(RoomButton(expanded: true))
                            Button {
                                HouseHaptics.light()
                                session.openJoinTable()
                            } label: {
                                Text("Join a family table")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Room.accent)
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .background(Room.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                            Button { showHostGuideSheet = true } label: {
                                Text("How to host a table")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Room.accent)
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(.plain)
                        }
                        .frame(maxWidth: 360)
                    }
                    .padding(.horizontal, 24)
                    Spacer(minLength: 40)
                }
                .frame(minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Room.ground.ignoresSafeArea())
        .foregroundStyle(Room.ink)
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .task { await session.refreshHouseStatuses() }
        .sheet(isPresented: $showHostGuideSheet) { HostTableGuideSheet() }
    }

    private func status(_ house: HouseBookmark) -> String {
        switch session.houseLiveStatus[house.id] ?? .checking {
        case .checking: return "Checking the table…"
        case .online:
            if let game = session.housePresence[house.id]?.activeGame {
                return "\(game.shortTitle) in progress · Return to table"
            }
            return "Table open · Sit down"
        case .offline: return "Table closed"
        }
    }
}

struct HostTableGuideSheet: View {
    var body: some View {
        RoomSheet(title: "Hosting") {
            DirectCircuitMetaphorView()
                .frame(maxWidth: .infinity)
                .background(HousePalette.baizeMid, in: RoundedRectangle(cornerRadius: 16))
                .padding(.top, 22)
            step("Open the house", "The host app makes your Mac or Windows computer the server. Keep it awake while everyone plays.")
            RoomLine()
            step("Invite the family", "Open The House to share a link. Anyone nearby can scan the QR code from your screen.")
            RoomLine()
            step("Deal everyone in", "Guests can join free on a phone, tablet or browser. If you’ve asked people to knock first, let them in before dealing.")
        }
    }

    private func step(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(.title3, design: .serif, weight: .semibold))
            Text(body).font(.body).foregroundStyle(Room.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 18)
    }
}
