import SwiftUI
import FCHMobileCore

/// Clean 6-game tactile felt selector opened from "Play Solo · All 6 Games".
/// Plain, warm human descriptions (zero jargon!) and cohesive miniature tabletop emblems.
struct GameShelfView: View {
    @Bindable var session: HouseSessionModel
    @Environment(\.dismiss) private var dismiss

    private struct GameTileSpec: Identifiable {
        let kind: GameKind
        let playersBadge: String
        let plainSubtitle: String
        var id: GameKind { kind }
    }

    private static let specs: [GameTileSpec] = [
        GameTileSpec(
            kind: .pitch,
            playersBadge: "You + 4 AI",
            plainSubtitle: "Bid to 13 points with Jokers, both Threes, and a secret partner."
        ),
        GameTileSpec(
            kind: .rollingGreen,
            playersBadge: "You + 3 AI",
            plainSubtitle: "Swirl 4 decks face down in a felt circle, then deal and match sets."
        ),
        GameTileSpec(
            kind: .nerts,
            playersBadge: "You + 3 AI",
            plainSubtitle: "Fast multiplayer solitaire — race onto shared center Ace piles."
        ),
        GameTileSpec(
            kind: .cribbage,
            playersBadge: "You + 1 AI",
            plainSubtitle: "Tuck two cards into the crib, peg to 121, and score your hand."
        ),
        GameTileSpec(
            kind: .bridge,
            playersBadge: "You + 3 AI",
            plainSubtitle: "Classic partnerships with bidding, trump tricks, and exposed dummy."
        ),
        GameTileSpec(
            kind: .tiles,
            playersBadge: "You + 1 AI",
            plainSubtitle: "15×15 crossword words with offline dictionary checks and free challenges."
        ),
    ]

    private func columns(for width: CGFloat) -> [GridItem] {
        let count = (width >= 640) ? 3 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 12), count: count)
    }

    var body: some View {
        GeometryReader { geo in
            let isWide = geo.size.width >= 640
            ZStack {
                FeltBackgroundView()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        // Header row
                        HStack {
                            Button {
                                HouseHaptics.light()
                                dismiss()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "chevron.backward")
                                        .font(.subheadline.weight(.semibold))
                                    Text("Home")
                                        .font(.subheadline.weight(.semibold))
                                }
                                .foregroundStyle(HousePalette.brass)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(HousePalette.well.opacity(0.78), in: Capsule())
                                .overlay(Capsule().strokeBorder(HousePalette.hairline, lineWidth: 1))
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Button {
                                HouseHaptics.light()
                                session.showPrefsSheet = true
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "slider.horizontal.3")
                                    Text("My Deck")
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(HousePalette.brass)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(HousePalette.well.opacity(0.78), in: Capsule())
                                .overlay(Capsule().strokeBorder(HousePalette.hairline, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 8)

                        VStack(alignment: .leading, spacing: 5) {
                            Text("Six Family Classics")
                                .font(.system(size: 30, weight: .bold, design: .serif))
                                .foregroundStyle(HousePalette.textPrimary)

                            Text("Play any game offline right now against computer tablemates.")
                                .font(.subheadline)
                                .foregroundStyle(HousePalette.textSecondary)
                        }

                        LazyVGrid(columns: columns(for: geo.size.width), spacing: 12) {
                            ForEach(Self.specs) { spec in
                                gameTile(spec)
                            }
                        }

                        Spacer(minLength: 24)
                    }
                    .padding(.horizontal, 20)
                    .frame(maxWidth: isWide ? 780 : 500)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private func gameTile(_ spec: GameTileSpec) -> some View {
        Button {
            HouseHaptics.medium()
            session.startSoloGame(spec.kind)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    emblem(for: spec.kind)
                        .frame(width: 52, height: 52)
                        .background(HousePalette.raised.opacity(0.62), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .strokeBorder(HousePalette.hairline, lineWidth: 1)
                        )

                    Spacer(minLength: 4)

                    Text(spec.playersBadge)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(HousePalette.brass)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(HousePalette.baizeEdge.opacity(0.85), in: Capsule())
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(spec.kind.shortTitle)
                        .font(.system(size: 18, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)

                    Text(spec.plainSubtitle)
                        .font(.caption)
                        .foregroundStyle(HousePalette.textSecondary)
                        .multilineTextAlignment(.leading)
                        .lineSpacing(1.5)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                HStack {
                    Text(spec.kind == .tiles ? "Play" : "Deal")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(HousePalette.brass)
                    Spacer()
                    Image(systemName: "arrow.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(HousePalette.brass)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 176, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(HousePalette.well.opacity(0.80))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(HousePalette.hairlineStrong, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func emblem(for kind: GameKind) -> some View {
        switch kind {
        case .pitch:
            ZStack {
                miniCard(label: "★", color: HousePalette.cardCrimson)
                    .rotationEffect(.degrees(-14))
                    .offset(x: -8, y: 2)
                miniCard(label: "A♥", color: HousePalette.cardCrimson)
                    .rotationEffect(.degrees(10))
                    .offset(x: 7, y: -1)
            }
        case .rollingGreen:
            ZStack {
                Circle()
                    .strokeBorder(HousePalette.brass.opacity(0.65), lineWidth: 1.2)
                    .frame(width: 38, height: 38)
                ForEach(0..<6, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1.8)
                        .fill([HousePalette.backBurgundy, HousePalette.backMidnight, HousePalette.backOchre][i % 3])
                        .frame(width: 9, height: 12.5)
                        .overlay(RoundedRectangle(cornerRadius: 1.8).strokeBorder(HousePalette.cardIvory, lineWidth: 0.65))
                        .rotationEffect(.degrees(Double(i * 55)))
                        .offset(
                            x: CGFloat(cos(Double(i) * 1.05)) * 8.5,
                            y: CGFloat(sin(Double(i) * 1.05)) * 8.5
                        )
                }
            }
        case .nerts:
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    miniPipBadge("A♠", HousePalette.cardInk)
                    miniPipBadge("A♥", HousePalette.cardCrimson)
                }
                HStack(spacing: 3) {
                    ForEach(0..<4, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(HousePalette.baizeCenter)
                            .frame(width: 8, height: 13)
                            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(HousePalette.hairlineStrong, lineWidth: 0.6))
                    }
                }
            }
        case .cribbage:
            VStack(spacing: 5) {
                ForEach(0..<2, id: \.self) { lane in
                    HStack(spacing: 4) {
                        ForEach(0..<5, id: \.self) { hole in
                            Circle()
                                .fill(
                                    (lane == 0 && hole == 3)
                                        ? HousePalette.brass
                                        : (lane == 1 && hole == 2)
                                            ? HousePalette.alertCoral
                                            : HousePalette.textMuted.opacity(0.40)
                                )
                                .frame(width: 5, height: 5)
                        }
                    }
                }
                Text("121")
                    .font(.system(size: 10.5, weight: .bold, design: .serif).monospacedDigit())
                    .foregroundStyle(HousePalette.brass)
            }
        case .bridge:
            ZStack {
                Circle()
                    .strokeBorder(HousePalette.brass.opacity(0.40), lineWidth: 1)
                    .frame(width: 26, height: 26)
                Image(systemName: "suit.spade.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(HousePalette.cardIvory)
                Text("N").font(.system(size: 8.5, weight: .bold)).foregroundStyle(HousePalette.brass).offset(y: -18)
                Text("S").font(.system(size: 8.5, weight: .bold)).foregroundStyle(HousePalette.brass).offset(y: 18)
                Text("W").font(.system(size: 8.5, weight: .bold)).foregroundStyle(HousePalette.textSecondary).offset(x: -18)
                Text("E").font(.system(size: 8.5, weight: .bold)).foregroundStyle(HousePalette.textSecondary).offset(x: 18)
            }
        case .tiles:
            HStack(spacing: 2.5) {
                woodTile("Q", "10")
                woodTile("Z", "10").offset(y: -3)
                woodTile("X", "8")
            }
        }
    }

    private func miniCard(label: String, color: Color) -> some View {
        RoundedRectangle(cornerRadius: 3.2, style: .continuous)
            .fill(HousePalette.cardIvory)
            .frame(width: 20, height: 27)
            .overlay(
                Text(label)
                    .font(.system(size: 9, weight: .bold, design: .serif))
                    .foregroundStyle(color)
            )
            .compositingGroup()
            .shadow(color: .black.opacity(0.32), radius: 2, y: 1)
    }

    private func miniPipBadge(_ label: String, _ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(HousePalette.cardIvory)
            .frame(width: 17, height: 14)
            .overlay(
                Text(label)
                    .font(.system(size: 8, weight: .bold, design: .serif))
                    .foregroundStyle(color)
            )
    }

    private func woodTile(_ letter: String, _ pts: String) -> some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(HousePalette.cardIvory)
                .frame(width: 14.5, height: 17.5)
                .overlay(
                    Text(letter)
                        .font(.system(size: 8.5, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.cardInk)
                        .offset(x: -2, y: -2)
                )
            Text(pts)
                .font(.system(size: 5, weight: .bold))
                .foregroundStyle(HousePalette.cardInk.opacity(0.75))
                .padding(.trailing, 1.5)
                .padding(.bottom, 1)
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.28), radius: 1.5, y: 1)
    }
}
