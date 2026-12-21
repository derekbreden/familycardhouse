import SwiftUI
import FCHMobileCore

/// Clean 100%-native NavigationStack root (zero WKWebView, zero bottom tab bar).
struct RootHouseView: View {
    @Bindable var session: HouseSessionModel

    var body: some View {
        Group {
            if let override = session.activeSnapshotOverride {
                snapshotOverrideView(override)
            } else {
                NavigationStack(path: $session.navigationPath) {
                    WelcomeHomeView(session: session)
                        .navigationDestination(for: AppRoute.self) { route in
                            switch route {
                            case .gameShelf:
                                GameShelfView(session: session)
                            case .joinTable:
                                JoinFamilyTableView(session: session)
                            case .alwaysOnHouse:
                                AlwaysOnHouseDetailView(session: session)
                            case .table:
                                TableRoomView(session: session)
                            }
                        }
                }
            }
        }
        .roomAppearance()
        .alert("Couldn’t deal", isPresented: Binding(
            get: { session.soloError != nil },
            set: { if !$0 { session.soloError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(session.soloError ?? "")
        }
        .sheet(isPresented: $session.showQRScanner) {
            QRScannerSheet(session: session)
        }
        .sheet(isPresented: $session.showPrefsSheet) {
            SettingsSheetView(
                session: session,
                isSolo: session.navigationPath.last == .gameShelf || session.activeTable?.isSolo == true
            )
        }
    }

    @ViewBuilder
    private func snapshotOverrideView(_ preset: AppSnapshotFixture) -> some View {
        switch preset {
        case .coldLaunch, .returningLaunch:
            WelcomeHomeView(session: session)
        case .atYourHouseShot:
            AtYourHouseContrastCanvasView()
        case .alwaysOnDetail:
            AlwaysOnHouseDetailView(session: session, showBackControl: false)
        case .hostedHouseAdmin:
            if case .live(let room) = session.activeTable {
                HouseSheet(session: session, room: room, showDoneButton: false)
            } else {
                WelcomeHomeView(session: session)
            }
        }
    }
}

/// One-line deterministic view host for Xcode Previews, unit tests, and SwiftUI `ImageRenderer`
/// snapshot capture across all five First-Sight & Always-on House presets.
struct SnapshotFixtureView: View {
    let preset: AppSnapshotFixture
    @State private var session: HouseSessionModel

    init(preset: AppSnapshotFixture) {
        self.preset = preset
        self._session = State(initialValue: HouseSessionModel.snapshotFixture(preset))
    }

    var body: some View {
        Group {
            switch preset {
            case .coldLaunch, .returningLaunch:
                WelcomeHomeView(session: session)
            case .atYourHouseShot:
                AtYourHouseContrastCanvasView()
            case .alwaysOnDetail:
                AlwaysOnHouseDetailView(session: session, showBackControl: false)
            case .hostedHouseAdmin:
                if case .live(let room) = session.activeTable {
                    HouseSheet(session: session, room: room, showDoneButton: false, scrollable: false)
                } else {
                    WelcomeHomeView(session: session)
                }
            }
        }
        .roomAppearance()
    }
}
