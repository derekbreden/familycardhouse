import SwiftUI
import FCHMobileCore

/// Clean 100%-native NavigationStack root (zero WKWebView, zero bottom tab bar).
struct RootHouseView: View {
    @Bindable var session: HouseSessionModel

    var body: some View {
        NavigationStack(path: $session.navigationPath) {
            WelcomeHomeView(session: session)
                .navigationDestination(for: AppRoute.self) { route in
                    switch route {
                    case .gameShelf:
                        GameShelfView(session: session)
                    case .joinTable:
                        JoinFamilyTableView(session: session)
                    case .table:
                        TableRoomView(session: session)
                    }
                }
        }
        .preferredColorScheme(.dark)
        .tint(HousePalette.brass)
        .sheet(isPresented: $session.showQRScanner) {
            QRScannerSheet(session: session)
        }
        .sheet(isPresented: $session.showPrefsSheet) {
            MyDeckView(session: session, isPresentedAsSheet: true)
                .preferredColorScheme(.dark)
                .tint(HousePalette.brass)
        }
    }
}
