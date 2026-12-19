import SwiftUI

@main
struct FCHMobileApp: App {
    @State private var session = HouseSessionModel()

    var body: some Scene {
        WindowGroup {
            RootHouseView(session: session)
                .onOpenURL { url in
                    session.handleIncomingURL(url)
                }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL {
                        session.handleIncomingURL(url)
                    }
                }
        }
    }
}
