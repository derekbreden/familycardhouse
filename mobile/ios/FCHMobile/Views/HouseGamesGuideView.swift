import SwiftUI
import FCHMobileCore

/// Editorial table-side reference for all six games — warm human descriptions, cohesive miniature
/// tabletop emblems, and calm hairline rows directly on the baize.
struct HouseGamesGuideView: View {
    struct Entry: Identifiable {
        let id: String
        let title: String
        let players: String
        let summary: String
    }

    static let entries: [Entry] = [
        Entry(
            id: "pitch",
            title: "Pitch",
            players: "4–6 players",
            summary: "Classic 13-point Pitch with High and Low Jokers, both Threes, and a called partner."
        ),
        Entry(
            id: "rolling_green",
            title: "Rolling Green Shuffle",
            players: "2–8 players",
            summary: "Four decks face down in a felt circle — gather around and mix the cards by hand between deals."
        ),
        Entry(
            id: "nerts",
            title: "Nerts",
            players: "2–8 players",
            summary: "Fast multiplayer solitaire where everyone races onto the shared center Ace piles at once."
        ),
        Entry(
            id: "cribbage",
            title: "Cribbage",
            players: "2–4 players",
            summary: "Cut the starter, tuck two cards into the crib, peg to 121, and score your hand together."
        ),
        Entry(
            id: "bridge",
            title: "Bridge",
            players: "4 players",
            summary: "Rubber or Chicago Bridge with full bidding, opening lead, and an exposed dummy hand."
        ),
        Entry(
            id: "tiles",
            title: "Tiles",
            players: "2–4 players",
            summary: "Classic crossword tiles with family video beside the board — plus optional extra Q, Z, and X tiles."
        ),
    ]

    var body: some View {
        ZStack {
            FeltBackgroundView()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(Array(Self.entries.enumerated()), id: \.element.id) { idx, entry in
                        gameRow(entry)
                        if idx < Self.entries.count - 1 {
                            Rectangle()
                                .fill(HousePalette.hairline)
                                .frame(height: 1)
                                .padding(.leading, 76)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 112)
                .frame(maxWidth: 540)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("All Six Games")
        #if canImport(UIKit)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        #endif
    }

    private func gameRow(_ entry: Entry) -> some View {
        HStack(alignment: .top, spacing: 14) {
            miniatureDiagram(for: entry.id)
                .frame(width: 60, height: 60)
                .background(HousePalette.well.opacity(0.84), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(HousePalette.hairline, lineWidth: 1)
                )

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(entry.title)
                        .font(.system(size: 19, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)

                    Text(entry.players)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(HousePalette.brass)
                }

                Text(entry.summary)
                    .font(.subheadline)
                    .foregroundStyle(HousePalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(1.5)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private func miniatureDiagram(for id: String) -> some View {
        switch id {
        case "pitch":
            ZStack {
                miniCard(label: "★", color: HousePalette.cardCrimson)
                    .rotationEffect(.degrees(-16))
                    .offset(x: -10, y: 2)
                miniCard(label: "A♥", color: HousePalette.cardCrimson)
                    .rotationEffect(.degrees(10))
                    .offset(x: 8, y: -1)
            }
        case "rolling_green":
            ZStack {
                Circle()
                    .strokeBorder(HousePalette.brass.opacity(0.60), lineWidth: 1.1)
                    .frame(width: 44, height: 44)
                ForEach(0..<6, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2)
                        .fill([HousePalette.backBurgundy, HousePalette.backMidnight, HousePalette.backOchre][i % 3])
                        .frame(width: 10, height: 14)
                        .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(HousePalette.cardIvory, lineWidth: 0.7))
                        .rotationEffect(.degrees(Double(i * 55)))
                        .offset(
                            x: CGFloat(cos(Double(i) * 1.05)) * 10,
                            y: CGFloat(sin(Double(i) * 1.05)) * 10
                        )
                }
            }
        case "nerts":
            VStack(spacing: 5) {
                HStack(spacing: 4) {
                    miniPipBadge("A♠", HousePalette.cardInk)
                    miniPipBadge("A♥", HousePalette.cardCrimson)
                }
                HStack(spacing: 3) {
                    ForEach(0..<4, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(HousePalette.raised)
                            .frame(width: 9, height: 15)
                            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(HousePalette.hairline, lineWidth: 0.5))
                    }
                }
            }
        case "cribbage":
            VStack(spacing: 6) {
                ForEach(0..<2, id: \.self) { lane in
                    HStack(spacing: 4.5) {
                        ForEach(0..<5, id: \.self) { hole in
                            Circle()
                                .fill((lane == 0 && hole == 3) ? HousePalette.brass : (lane == 1 && hole == 2) ? HousePalette.alertCoral : HousePalette.textMuted.opacity(0.38))
                                .frame(width: 5.5, height: 5.5)
                        }
                    }
                }
                Text("121")
                    .font(.system(size: 11, weight: .bold, design: .serif).monospacedDigit())
                    .foregroundStyle(HousePalette.brass)
            }
        case "bridge":
            ZStack {
                Circle()
                    .strokeBorder(HousePalette.brass.opacity(0.38), lineWidth: 1)
                    .frame(width: 30, height: 30)
                Image(systemName: "suit.spade.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(HousePalette.cardIvory)
                Text("N").font(.system(size: 9, weight: .bold)).foregroundStyle(HousePalette.brass).offset(y: -21)
                Text("S").font(.system(size: 9, weight: .bold)).foregroundStyle(HousePalette.brass).offset(y: 21)
                Text("W").font(.system(size: 9, weight: .bold)).foregroundStyle(HousePalette.textSecondary).offset(x: -21)
                Text("E").font(.system(size: 9, weight: .bold)).foregroundStyle(HousePalette.textSecondary).offset(x: 21)
            }
        default:
            HStack(spacing: 3) {
                woodTile("Q", "10")
                woodTile("Z", "10").offset(y: -3)
                woodTile("X", "8")
            }
        }
    }

    private func miniCard(label: String, color: Color) -> some View {
        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
            .fill(HousePalette.cardIvory)
            .frame(width: 22, height: 30)
            .overlay(
                Text(label)
                    .font(.system(size: 9.5, weight: .bold, design: .serif))
                    .foregroundStyle(color)
            )
            .compositingGroup()
            .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
    }

    private func miniPipBadge(_ label: String, _ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(HousePalette.cardIvory)
            .frame(width: 19, height: 15)
            .overlay(
                Text(label)
                    .font(.system(size: 8.5, weight: .bold, design: .serif))
                    .foregroundStyle(color)
            )
    }

    private func woodTile(_ letter: String, _ pts: String) -> some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                .fill(HousePalette.cardIvory)
                .frame(width: 16, height: 19)
                .overlay(
                    Text(letter)
                        .font(.system(size: 9.0, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.cardInk)
                        .offset(x: -2.5, y: -2.5)
                )
            Text(pts)
                .font(.system(size: 5.5, weight: .bold))
                .foregroundStyle(HousePalette.cardInk.opacity(0.75))
                .padding(.trailing, 1.5)
                .padding(.bottom, 1)
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
    }
}
