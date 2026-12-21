import SwiftUI
import FCHMobileCore

struct GameShelfView: View {
    @Bindable var session: HouseSessionModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showGuide = false
    @State private var showFamily = false

    var body: some View {
        if showFamily {
            WelcomeHomeView(session: session, returnToPlay: { showFamily = false })
        } else {
            GeometryReader { geometry in
                let size = geometry.size
                let columns = typeSize.isAccessibilitySize ? 1 : (size.width >= 620 ? 3 : 2)
                let content = picker(size: size, columns: columns)
                ViewThatFits(in: .vertical) {
                    content
                    ScrollView { content }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(FeltBackgroundView(style: .house))
            .foregroundStyle(HousePalette.brandCreamText)
            .buttonStyle(.plain)
            .sheet(isPresented: $showGuide) {
                HouseGamesGuideView(session: session)
            }
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
        }
    }

    private func picker(size: CGSize, columns: Int) -> some View {
        let games = GameKind.allCases
        let wide = columns == 3
        let compact = size.height < 680
        let gap: CGFloat = compact ? 9 : (wide ? 18 : 12)
        let headingAndNavigation: CGFloat = compact ? 190 : 221
        let height = (size.height - headingAndNavigation + gap) / CGFloat(games.count / columns) - gap
        let rowHeight = max(106, min(height, wide ? 268 : 206))
        let cardWidth = min(size.width * 0.112, rowHeight * (compact ? 0.22 : 0.25), wide ? 65 : 48)
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Label("Home", systemImage: "chevron.backward").frame(minHeight: 44)
                }
                Spacer()
                Button { session.showPrefsSheet = true } label: {
                    Text("Settings").frame(minHeight: 44)
                }
            }
            .font(.body.weight(.medium))
            Spacer(minLength: compact ? 0 : 10)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Play solo")
                    .font(.system(.largeTitle, design: .serif, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button { showGuide = true } label: {
                    Text("House Rules").font(.body.weight(.semibold)).frame(minHeight: 44)
                }
            }
            Text("Computer players fill the other seats.")
                .font(.subheadline).foregroundStyle(HousePalette.brandBridgeText)
                .padding(.bottom, compact ? 8 : 18)

            Grid(horizontalSpacing: gap, verticalSpacing: gap) {
                ForEach(Array(stride(from: 0, to: games.count, by: columns)), id: \.self) { start in
                    GridRow {
                        ForEach(games.dropFirst(start).prefix(columns)) { kind in
                            let rules = session.soloSetup(kind)
                            Button {
                                HouseHaptics.medium()
                                session.startSoloGame(kind)
                            } label: {
                                GameChoice(rules: rules, cardWidth: cardWidth, rowHeight: rowHeight)
                            }
                            .buttonStyle(FirstSightPressButtonStyle())
                            .accessibilityHint("Start a solo game")
                        }
                    }
                }
            }

            Button {
                HouseHaptics.light()
                showFamily = true
            } label: {
                Label {
                    Text("Host or join a table").underline()
                } icon: {
                    Image(systemName: "person.2")
                }
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
            }
            .padding(.top, compact ? 4 : 10)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, size.width < 360 ? 12 : 18)
        .padding(.vertical, 5)
        .frame(maxWidth: 816, minHeight: size.height)
    }
}

private struct GameChoice: View {
    let rules: HouseRules
    let cardWidth: CGFloat
    let rowHeight: CGFloat
    @ScaledMetric(relativeTo: .headline) private var titleSize: CGFloat = 19
    @ScaledMetric(relativeTo: .subheadline) private var captionSize: CGFloat = 14

    private var caption: String {
        let players = "\(rules.seats) players"
        switch rules.kind {
        case .pitch: return "\(players) · \(rules.pitchMode) to \(rules.target)"
        case .rollingGreen: return "\(players) · \(rules.count("deck_count")) decks"
        case .nerts: return "\(players) · \(rules.count("nerts_pile_size"))-card pile"
        case .cribbage: return "\(players) · \(rules.target) holes"
        case .bridge: return "\(players) · \(rules.bridgeScore)"
        case .tiles: return rules.extraTiles == "Standard bag" ? players : "\(players) · \(rules.extraTiles)"
        }
    }

    var body: some View {
        let compact = rowHeight < 150
        let textScale: CGFloat = compact ? 0.9 : (cardWidth > 50 ? 1.15 : 1)
        VStack(spacing: compact ? 3 : 5) {
            GameMiniature(kind: rules.kind, cardWidth: cardWidth)
                .padding(.bottom, rowHeight < 160 ? 0 : 5)
                .accessibilityHidden(true)
            Text(rules.kind.title)
                .font(.system(size: titleSize * textScale, weight: .bold))
                .tracking(-0.45)
                .foregroundStyle(HousePalette.brandInk)
            Text(caption)
                .font(.system(size: captionSize * textScale, weight: .medium))
                .tracking(-0.3)
                .foregroundStyle(HousePalette.brandCardSubtle)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 5)
        .padding(.vertical, compact ? 5 : 8)
        .frame(maxWidth: .infinity, minHeight: rowHeight)
        .background {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            shape.fill(HousePalette.brandCreamCard)
                .background(shape.fill(HousePalette.brandWarmGold).offset(y: 2))
                .shadow(color: .black.opacity(0.23), radius: 7, y: 4)
        }
        .contentShape(Rectangle())
    }
}

struct GameRow: View {
    let rules: HouseRules
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                GameMiniature(kind: rules.kind, cardWidth: 21)
                    .frame(width: 60, height: 60)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(rules.kind.title)
                        .font(.system(.title3, design: .serif, weight: .semibold))
                    Text(rules.summary)
                        .font(.subheadline).foregroundStyle(Room.muted)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: "chevron.forward")
                    .foregroundStyle(Room.accent)
                    .font(.body.weight(.medium))
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Change house rules")
    }
}

private struct GameMiniature: View {
    let kind: GameKind
    let cardWidth: CGFloat

    var body: some View {
        let ace = WireCardFace.standard(suit: .hearts, rank: .ace)
        let three = WireCardFace.standard(suit: .hearts, rank: .three)
        let jack = WireCardFace.standard(suit: .diamonds, rank: .jack)
        ZStack {
            switch kind {
            case .pitch:
                fan([three, jack, ace], spread: 18)
            case .rollingGreen:
                ForEach(0..<11, id: \.self) { i in
                    CardBackView(style: i % 3 == 0 ? .midnight : .burgundy, width: cardWidth * 0.5)
                        .offset(y: -cardWidth * 0.44)
                        .rotationEffect(.degrees(Double(i) * 360 / 11))
                }
            case .nerts:
                fan([ace, .standard(suit: .hearts, rank: .two), three], spread: 12)
            case .cribbage:
                pegboard
                    .frame(width: cardWidth * 2.72, height: cardWidth * 1.52)
                    .rotationEffect(.degrees(-9))
                    .shadow(color: .black.opacity(0.3), radius: 3, y: 4)
            case .bridge:
                fan([.standard(suit: .spades, rank: .ace), .standard(suit: .clubs, rank: .king),
                     .standard(suit: .hearts, rank: .queen), jack], spread: 16)
            case .tiles:
                HStack(spacing: cardWidth * 0.065) {
                    WoodenLetter("C", 3, side: cardWidth * 0.89)
                    WoodenLetter("A", 1, side: cardWidth * 0.89)
                    WoodenLetter("T", 1, side: cardWidth * 0.89)
                }
                .rotationEffect(.degrees(-7))
            }
        }
        .frame(height: cardWidth * 1.65)
    }

    private func fan(_ faces: [WireCardFace], spread: Double) -> some View {
        ZStack {
            ForEach(faces.indices, id: \.self) { index in
                let angle = (Double(index) - Double(faces.count - 1) / 2) * spread
                PitchPaper(card: WireCard(id: UInt32(index), face: faces[index]), prefs: .default,
                           equalJokers: true, trump: nil, pointsMode: "thirteen", width: cardWidth)
                    .rotationEffect(.degrees(angle), anchor: UnitPoint(x: 0.5, y: 2.1))
            }
        }
        .offset(y: -cardWidth * 0.12)
    }

    private var pegboard: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 220, y: size.height / 126)
            let face = CGRect(x: 0, y: 38, width: 220, height: 79)
            let groove = HousePalette.walnutGroove
            context.fill(Path(roundedRect: face.offsetBy(dx: 0, dy: 7), cornerRadius: 9), with: .color(HousePalette.walnutLight))
            context.fill(Path(roundedRect: face, cornerRadius: 9), with: .color(Color(red: 0.93, green: 0.72, blue: 0.44)))
            for line in [CGRect(x: 7, y: 77, width: 206, height: 1),
                         CGRect(x: 75, y: 46, width: 1, height: 63), CGRect(x: 145, y: 46, width: 1, height: 63)] {
                context.fill(Path(line), with: .color(groove.opacity(0.5)))
            }
            for y in [55, 69, 86, 100] {
                for i in 0..<15 {
                    let x = 16 + i * 12 + (i / 5) * 10
                    context.fill(Path(ellipseIn: CGRect(x: x - 3, y: y - 3, width: 6, height: 6)), with: .color(groove))
                }
            }
            for x in [98, 122, 156, 180] {
                let y = x < 150 ? 55 : 86
                let color = x < 150 ? HousePalette.backMidnight : HousePalette.brandCrimson
                context.fill(Path(roundedRect: CGRect(x: x - 5, y: y - 35, width: 10, height: 36), cornerRadius: 4), with: .color(color))
                context.fill(Path(CGRect(x: x - 3, y: y - 31, width: 2, height: 25)), with: .color(.white.opacity(0.5)))
            }
        }
    }
}
