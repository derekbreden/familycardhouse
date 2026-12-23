import SwiftUI
import FCHMobileCore

/// Setup is separate from the one-tap deal path on the solo shelf.
struct HouseGamesGuideView: View {
    @Bindable var session: HouseSessionModel
    @State private var selected: GameKind?

    var body: some View {
        RoomSheet(title: "House Rules") {
            RoomGroup(surface: .well, horizontalPadding: 14) {
                ForEach(Array(GameKind.allCases.enumerated()), id: \.element.id) { index, kind in
                    if index > 0 { RoomLine() }
                    GameRow(rules: session.soloSetup(kind), prefs: session.personalPrefs) {
                        selected = kind
                    }
                }
            }
            .padding(.top, 16)
        }
        .sheet(item: $selected) { kind in
            HouseRulesSheetView(session.soloSetup(kind), use: .solo) {
                session.saveSoloSetup($0)
            }
        }
    }
}
