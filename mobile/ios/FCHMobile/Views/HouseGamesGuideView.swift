import SwiftUI
import FCHMobileCore

/// Setup is separate from the one-tap deal path on the solo shelf.
struct HouseGamesGuideView: View {
    @Bindable var session: HouseSessionModel
    @State private var selected: GameKind?

    var body: some View {
        RoomSheet(title: "House Rules") {
            ForEach(GameKind.allCases) { kind in
                GameRow(rules: session.soloSetup(kind), prefs: session.personalPrefs) {
                    selected = kind
                }
                RoomLine()
            }
        }
        .sheet(item: $selected) { kind in
            HouseRulesSheetView(session.soloSetup(kind), use: .solo) {
                session.saveSoloSetup($0)
            }
        }
    }
}
