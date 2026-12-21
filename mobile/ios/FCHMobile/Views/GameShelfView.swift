import SwiftUI
import FCHMobileCore

struct GameShelfView: View {
    @Bindable var session: HouseSessionModel
    @Environment(\.dismiss) private var dismiss
    @State private var showGuide = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Button { dismiss() } label: {
                        Label("Home", systemImage: "chevron.backward").frame(minHeight: 44)
                    }
                    Spacer()
                    Button { session.showPrefsSheet = true } label: {
                        Label("Settings", systemImage: "slider.horizontal.3").frame(minHeight: 44)
                    }
                }
                .foregroundStyle(Room.accent)
                .font(.body.weight(.medium))
                .buttonStyle(.plain)
                .frame(minHeight: 52)

                HStack(alignment: .firstTextBaseline) {
                    Text("Play solo")
                        .font(.system(.largeTitle, design: .serif, weight: .semibold))
                    Spacer()
                    Button { showGuide = true } label: { Text("House Rules").frame(minHeight: 48) }
                        .buttonStyle(.plain)
                        .font(.body.weight(.medium)).foregroundStyle(Room.accent)
                }
                .padding(.top, 10)
                Text("Computer players fill the other chairs.")
                    .font(.subheadline).foregroundStyle(Room.muted)
                    .padding(.bottom, 22)
                ForEach(GameKind.allCases) { kind in
                    RoomLine()
                    GameRow(rules: session.soloSetup(kind), deal: true) {
                        HouseHaptics.medium()
                        session.startSoloGame(kind)
                    }
                }
            }
            .padding(.horizontal, 22).padding(.bottom, 20)
            .frame(maxWidth: 600).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Room.ground.ignoresSafeArea())
        .foregroundStyle(Room.ink)
        .sheet(isPresented: $showGuide) {
            HouseGamesGuideView(session: session)
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }
}

struct GameRow: View {
    let rules: HouseRules
    let deal: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                GameMiniature(kind: rules.kind)
                    .frame(width: 56, height: 60)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(rules.kind.title)
                        .font(.system(.title3, design: .serif, weight: .semibold))
                    Text(deal ? "\(rules.seats) players · \(shortRule)" : rules.summary)
                        .font(.subheadline).foregroundStyle(Room.muted)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: deal ? "arrow.right" : "chevron.forward")
                    .foregroundStyle(Room.accent)
                    .font(.body.weight(.medium))
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(deal ? "Start game" : "Change house rules")
    }

    private var shortRule: String {
        switch rules.kind {
        case .pitch: "\(rules.pitchMode) to \(rules.target)"
        case .rollingGreen: "\(rules.count("deck_count")) decks"
        case .nerts: "\(rules.count("nerts_pile_size"))-card pile"
        case .cribbage: "\(rules.target) holes"
        case .bridge: rules.bridgeScore
        case .tiles: rules.extraTiles
        }
    }
}

struct GameMiniature: View {
    let kind: GameKind
    var body: some View {
        switch kind {
        case .pitch:
            ZStack {
                PlayingCardView(card: .highJoker, prefs: .default, size: .mini, explicitWidth: 31)
                    .rotationEffect(.degrees(-16)).offset(x: -9)
                PlayingCardView(card: .standard(suit: .hearts, rank: 14), prefs: .default,
                                size: .mini, explicitWidth: 31)
                    .rotationEffect(.degrees(11)).offset(x: 8, y: 2)
            }
        case .rollingGreen:
            ZStack {
                ForEach(0..<8, id: \.self) { i in
                    let angle = Double(i) * Double.pi / 4
                    CardBackView(style: [.burgundy, .pine, .midnight, .ochre][i % 4], width: 13)
                        .rotationEffect(.degrees(Double(i * 55)))
                        .offset(x: cos(angle) * 16, y: sin(angle) * 16)
                }
            }
        case .nerts:
            ZStack {
                CardBackView(style: .midnight, width: 25).offset(x: -13, y: -5)
                CardBackView(style: .burgundy, width: 25).offset(y: -1)
                PlayingCardView(card: .standard(suit: .spades, rank: 14), prefs: .default,
                                size: .mini, explicitWidth: 25).offset(x: 13, y: 3)
            }
        case .cribbage:
            VStack(spacing: 6) {
                ForEach(0..<2, id: \.self) { lane in
                    HStack(spacing: 4) {
                        ForEach(0..<5, id: \.self) { hole in
                            Circle()
                                .fill(hole == 3 - lane
                                      ? (lane == 0 ? HousePalette.cardIvory : HousePalette.alertCoral)
                                      : HousePalette.walnutGroove)
                                .frame(width: 5, height: 5)
                        }
                    }
                }
            }
            .padding(7)
            .background(HousePalette.walnutLight, in: RoundedRectangle(cornerRadius: 5))
            .rotationEffect(.degrees(-12))
        case .bridge:
            ZStack {
                Image(systemName: "suit.spade.fill").foregroundStyle(Room.accent).font(.title3)
                Text("N").offset(y: -20)
                Text("S").offset(y: 20)
                Text("W").offset(x: -21)
                Text("E").offset(x: 21)
            }
            .font(.system(size: 12, weight: .semibold, design: .serif))
        case .tiles:
            HStack(spacing: 2) {
                WoodenLetter("A", 1, side: 24)
                WoodenLetter("X", 8, side: 24).offset(y: -7).rotationEffect(.degrees(9))
            }
        }
    }
}
