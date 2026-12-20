import SwiftUI
import FCHMobileCore

struct HouseGameGuideItem: Identifiable, Hashable {
    let id: String
    let title: String
    let symbolName: String
    let players: String
    let tagline: String
    let highlights: [String]
}

/// Native SwiftUI guide presenting all six Family Card House games and table highlights.
struct SixGamesGuideSheet: View {
    @Bindable var session: HouseSessionModel
    var onSelectPractice: (() -> Void)?

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    static let games: [HouseGameGuideItem] = [
        HouseGameGuideItem(
            id: "pitch",
            title: "Pitch",
            symbolName: "suit.heart.fill",
            players: "4–6 players · 5-handed default",
            tagline: "13-point 54-card Pitch (plus 10-point and 3-point house traditions) with called partner and saved house setup.",
            highlights: [
                "Auction from 5 to 13 or Shoot the Moon",
                "Optional deck-cut ritual and hidden called partner",
                "High, Low, Jack, Off-Jack, both Jokers, Ten, and both Threes"
            ]
        ),
        HouseGameGuideItem(
            id: "rolling_green",
            title: "Rolling Green Shuffle",
            symbolName: "arrow.triangle.2.circlepath.circle.fill",
            players: "2–8 players",
            tagline: "Four or more decks face down in a rough green circle — everyone pushes the wash around together by hand between deals.",
            highlights: [
                "Shared circular felt wash arena everyone can reach",
                "Distinct physical card identities across multiple decks",
                "Push cards by hand together or tap Quick Wash"
            ]
        ),
        HouseGameGuideItem(
            id: "nerts",
            title: "Nerts",
            symbolName: "bolt.fill",
            players: "2–8 players · 4 typical",
            tagline: "Real-time multiplayer solitaire where every player shuffles their own 52-card deck and races onto shared Ace rivers.",
            highlights: [
                "Personal Nerts pile, 4-column tableau, and 3-card flip waste",
                "Atomic shared center Ace foundations with zero turn lock",
                "Round scoring: +1 per foundation card, −2 per remaining Nerts card"
            ]
        ),
        HouseGameGuideItem(
            id: "cribbage",
            title: "Cribbage",
            symbolName: "list.number",
            players: "2–4 players",
            tagline: "Cut for starter, discard to the crib, peg along a phone-readable 121-hole track, and count aloud or check automatically.",
            highlights: [
                "High-legibility pegging lanes designed for phones and tablets",
                "Full pegging to 31 with Go, pairs, runs, and fifteens",
                "Optional manual counting aloud with Muggins or automatic tally"
            ]
        ),
        HouseGameGuideItem(
            id: "bridge",
            title: "Bridge",
            symbolName: "suit.spade.fill",
            players: "4 players · 2 partnerships",
            tagline: "Classic partnership Bridge with Rubber or Chicago scoring, complete auction, opening lead, and clean exposed dummy controls.",
            highlights: [
                "Clear separation between viewing dummy and declarer play permission",
                "Full contract bidding from 1♣ through 7NT with Double and Redouble",
                "Smooth reconnect on either side of the dummy reveal"
            ]
        ),
        HouseGameGuideItem(
            id: "tiles",
            title: "Tiles",
            symbolName: "square.grid.3x3.fill",
            players: "2–4 players",
            tagline: "Our crossword tile game with video in the same window, no live word pre-check, and free challenges with shared lookup.",
            highlights: [
                "Place and submit any word without premature red/green spoilers",
                "Free word challenges with dictionary lookup shown to both players",
                "Optional extra Q, Z, and X tiles in the house bag"
            ]
        )
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(
                    colors: [HousePalette.feltGlow, HousePalette.felt],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        introBanner

                        LazyVGrid(
                            columns: [
                                GridItem(.adaptive(minimum: horizontalSizeClass == .regular ? 320 : 280), spacing: 14)
                            ],
                            spacing: 14
                        ) {
                            ForEach(Self.games) { game in
                                gameCard(game)
                            }
                        }

                        quickActionsBar
                    }
                    .padding(.horizontal, horizontalSizeClass == .regular ? 28 : 16)
                    .padding(.top, 14)
                    .padding(.bottom, 28)
                    .frame(maxWidth: 920)
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Six House Games")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(HousePalette.felt, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        session.showPrefsSheet = true
                    } label: {
                        Label("Preferences", systemImage: "slider.horizontal.3")
                    }
                }
            }
        }
    }

    private var introBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Six games around one table")
                .font(.system(.title2, design: .serif, weight: .bold))
                .foregroundStyle(HousePalette.cream)
            Text("Every house remembers its own rules, seating, and score history while your personal card size, handedness, and contrast stay with you on this device.")
                .font(.subheadline)
                .foregroundStyle(HousePalette.cream.opacity(0.88))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(HousePalette.feltDeep.opacity(0.8), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(HousePalette.gold.opacity(0.45), lineWidth: 1)
        )
    }

    private func gameCard(_ game: HouseGameGuideItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: game.symbolName)
                    .font(.title3)
                    .foregroundStyle(game.id == "pitch" ? HousePalette.red : HousePalette.felt)
                    .frame(width: 36, height: 36)
                    .background(HousePalette.cream, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(game.title)
                        .font(.system(.title3, design: .serif, weight: .bold))
                        .foregroundStyle(HousePalette.ink)
                    Text(game.players)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HousePalette.red)
                }
                Spacer(minLength: 0)
            }

            Text(game.tagline)
                .font(.subheadline)
                .foregroundStyle(HousePalette.ink.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 5) {
                ForEach(game.highlights, id: \.self) { point in
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(HousePalette.felt)
                            .padding(.top, 2)
                            .accessibilityHidden(true)
                        Text(point)
                            .font(.caption)
                            .foregroundStyle(HousePalette.ink.opacity(0.82))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(HousePalette.paper, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: Color.black.opacity(0.18), radius: 8, y: 3)
        .accessibilityElement(children: .combine)
    }

    private var quickActionsBar: some View {
        VStack(spacing: 10) {
            Button {
                session.openDemoHouse()
            } label: {
                Label("Try All Six Games in Live Demo Table", systemImage: "play.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .tint(HousePalette.gold)
            .foregroundStyle(HousePalette.ink)

            if let onSelectPractice {
                Button {
                    onSelectPractice()
                } label: {
                    Label("Practice 2-Trick Pitch Offline", systemImage: "suit.heart.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
                .tint(HousePalette.cream)
            }
        }
        .padding(16)
        .background(HousePalette.feltDeep.opacity(0.82), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(HousePalette.gold.opacity(0.4), lineWidth: 1)
        )
    }
}
