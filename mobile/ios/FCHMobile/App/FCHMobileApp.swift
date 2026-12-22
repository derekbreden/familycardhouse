import SwiftUI

@main
struct FCHMobileApp: App {
    @State private var session: HouseSessionModel
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "-fch-snapshot"),
           idx + 1 < args.count,
           let preset = AppSnapshotFixture(rawValue: args[idx + 1])
        {
            _session = State(initialValue: HouseSessionModel.snapshotFixture(preset))
        } else {
            let liveSession = HouseSessionModel()
            liveSession.cloudSubscriptions.start()
            _session = State(initialValue: liveSession)
        }
    }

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
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        session.cloudSubscriptions.refreshEntitlementsOnForeground()
                    }
                }
        }
    }
}
