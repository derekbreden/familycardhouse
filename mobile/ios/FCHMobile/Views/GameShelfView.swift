import SwiftUI
import FCHMobileCore

struct GameShelfView: View {
    @Bindable var session: HouseSessionModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showGuide = false
    @State private var showFamily = false

    var body: some View {
        Group {
            if showFamily {
                WelcomeHomeView(session: session, returnToPlay: {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        showFamily = false
                    }
                })
                .transition(.opacity)
            } else {
                FullBleedTopContainer { fullSize, topInset in
                    let columns = typeSize.isAccessibilitySize ? 1 : (fullSize.width >= 620 ? 3 : 2)
                    let content = picker(fullSize: fullSize, topInset: topInset, columns: columns)
                    ViewThatFits(in: .vertical) {
                        content
                        ScrollView { content }
                            .scrollBounceBehavior(.basedOnSize)
                            .ignoresSafeArea(edges: .top)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(FeltBackgroundView(style: .houseMelt))
                .foregroundStyle(HousePalette.brandCreamText)
                .sheet(isPresented: $showGuide) {
                    HouseGamesGuideView(session: session)
                }
                #if os(iOS)
                .toolbar(.hidden, for: .navigationBar)
                #endif
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: showFamily)
    }

    private func picker(fullSize: CGSize, topInset: CGFloat, columns: Int) -> some View {
        let games = GameKind.allCases
        let safeHeight = max(360, fullSize.height - topInset)
        let wide = columns == 3
        let compact = safeHeight < 680
        let gap: CGFloat = compact ? 9 : (wide ? 18 : 12)
        let visibleSceneHeight: CGFloat = if wide {
            max(fullSize.width * 260 / 1440, min(172, safeHeight * 0.21))
        } else if compact {
            min(118, max(96, safeHeight * 0.175))
        } else {
            min(156, max(144, fullSize.width * 0.376))
        }
        let sceneScale = max(fullSize.width / 1440, visibleSceneHeight / 316)
        let corbelBottom = 246 * sceneScale
        let meltOverlap = max(0, visibleSceneHeight - corbelBottom - 6)
        let headingAndNavigation: CGFloat = (visibleSceneHeight - meltOverlap) + (compact ? 116 : 140)
        let rowCount = CGFloat(max(1, games.count / columns))
        let height = (safeHeight - headingAndNavigation + gap) / rowCount - gap
        let rowHeight = max(106, min(height, wide ? 268 : 200))
        let cardWidth = min(fullSize.width * 0.112, rowHeight * (compact ? 0.22 : 0.25), wide ? 65 : 48)
        return VStack(spacing: 0) {
            HouseSceneHeader(.gameShelf, topBleed: topInset)
                .frame(height: visibleSceneHeight + topInset)
                .overlay(alignment: .top) {
                    HStack {
                        Button {
                            HouseHaptics.light()
                            dismiss()
                        } label: {
                            Label("Home", systemImage: "chevron.backward")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(HousePalette.brandCreamText)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 36)
                                .background(HousePalette.brandFelt.opacity(0.88), in: Capsule(style: .circular))
                                .overlay(
                                    Capsule(style: .circular)
                                        .strokeBorder(HousePalette.brandCreamText.opacity(0.22), lineWidth: 1)
                                )
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(FeltChromePressStyle(cornerRadius: 22))
                        Spacer()
                        Button {
                            HouseHaptics.light()
                            session.showPrefsSheet = true
                        } label: {
                            Text("Settings")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(HousePalette.brandCreamText)
                                .padding(.horizontal, 13)
                                .frame(minHeight: 36)
                                .background(HousePalette.brandFelt.opacity(0.88), in: Capsule(style: .circular))
                                .overlay(
                                    Capsule(style: .circular)
                                        .strokeBorder(HousePalette.brandCreamText.opacity(0.22), lineWidth: 1)
                                )
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(FeltChromePressStyle(cornerRadius: 22))
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, topInset + 4)
                }

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Play solo")
                        .font(.system(.largeTitle, design: .serif, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    Button {
                        HouseHaptics.light()
                        showGuide = true
                    } label: {
                        Text("House Rules")
                            .font(.body.weight(.semibold))
                            .padding(.horizontal, 8)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(FeltChromePressStyle())
                }
                Text("Computer players fill the other seats.")
                    .font(.subheadline).foregroundStyle(HousePalette.brandBridgeText)
                    .padding(.bottom, compact ? 8 : 12)

                Grid(horizontalSpacing: gap, verticalSpacing: gap) {
                    ForEach(Array(stride(from: 0, to: games.count, by: columns)), id: \.self) { start in
                        GridRow {
                            ForEach(games.dropFirst(start).prefix(columns)) { kind in
                                let rules = session.soloSetup(kind)
                                Button {
                                    HouseHaptics.medium()
                                    session.startSoloGame(kind)
                                } label: {
                                    GameChoice(rules: rules, cardWidth: cardWidth, rowHeight: rowHeight,
                                               prefs: session.personalPrefs)
                                }
                                .buttonStyle(FirstSightPressButtonStyle())
                                .accessibilityHint("Start a solo game")
                            }
                        }
                    }
                }

                Button {
                    HouseHaptics.light()
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        showFamily = true
                    }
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
                .buttonStyle(FeltChromePressStyle())
                .padding(.top, compact ? 4 : 8)
                Spacer(minLength: 4)
            }
            .padding(.top, -meltOverlap)
            .padding(.horizontal, fullSize.width < 360 ? 12 : 18)
            .frame(maxWidth: 816)
        }
        .frame(maxWidth: .infinity, minHeight: fullSize.height, alignment: .top)
    }
}

struct GameChoice: View {
    let rules: HouseRules
    let cardWidth: CGFloat
    let rowHeight: CGFloat
    var live = false
    var prefs: PersonalPrefs = .default
    @ScaledMetric(relativeTo: .headline) private var titleSize: CGFloat = 19
    @ScaledMetric(relativeTo: .subheadline) private var captionSize: CGFloat = 14

    var body: some View {
        let compact = rowHeight < 150
        let textScale: CGFloat = compact ? 0.9 : (cardWidth > 50 ? 1.15 : 1)
        VStack(spacing: compact ? 3 : 5) {
            GameMiniature(rules: rules, cardWidth: cardWidth, prefs: prefs)
                .padding(.bottom, rowHeight < 160 ? 0 : 5)
                .accessibilityHidden(true)
            Text(rules.kind.title)
                .font(.system(size: titleSize * textScale, weight: .bold))
                .tracking(-0.45)
                .foregroundStyle(HousePalette.brandInk)
            let kind = rules.kind
            let range = kind.minPlayers == kind.maxPlayers ? "\(kind.minPlayers)" : "\(kind.minPlayers)–\(kind.maxPlayers)"
            Text(live ? "\(range) players" : rules.shortDescription(players: rules.seats))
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
    var prefs: PersonalPrefs = .default
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                GameMiniature(rules: rules, cardWidth: 21, prefs: prefs)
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
        .buttonStyle(RoomRowPressStyle())
        .accessibilityHint("Change house rules")
    }
}

extension HouseRules {
    func shortDescription(players: Int?) -> String {
        let teams: String? = (kind == .pitch && players == 6)
            ? (isThreePairs ? "2 vs 2 vs 2" : "3 vs 3")
            : nil
        let details: String = switch kind {
        case .pitch: "\(pitchMode) to \(target)"
        case .rollingGreen: "\(count("deck_count")) decks · 3s to Kings"
        case .nerts: "\(count("nerts_pile_size"))-card pile"
        case .cribbage: "\(target) holes"
        case .bridge: bridgeScore
        case .tiles: extraTiles == "Standard bag" ? "" : extraTiles
        }
        return [players.map { "\($0) players" }, teams, details].compactMap { $0 }
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    func invitationSummary(players: Int?, inProgress: Bool) -> String {
        let count = players.map { "\($0) \(inProgress ? "playing" : "expected")" }
        return [count, shortDescription(players: nil), inProgress ? "In progress" : nil]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var pitchFan: [WireCardFace] {
        let ace = WireCardFace.standard(suit: .hearts, rank: .ace)
        switch pitchPoints {
        case 13: return [.standard(suit: .hearts, rank: .three), .standard(suit: .diamonds, rank: .three), ace]
        case 10: return [.standard(suit: .hearts, rank: .three), .standard(suit: .diamonds, rank: .jack), ace]
        default: return [.standard(suit: .hearts, rank: .two), .standard(suit: .hearts, rank: .jack), ace]
        }
    }
}

struct GameMiniature: View {
    let rules: HouseRules
    let cardWidth: CGFloat
    var prefs: PersonalPrefs = .default

    var body: some View {
        let jack = WireCardFace.standard(suit: .diamonds, rank: .jack)
        ZStack {
            switch rules.kind {
            case .pitch:
                fan(rules.pitchFan, spread: 16)
            case .rollingGreen:
                ForEach(0..<11, id: \.self) { i in
                    CardBackView(nerts: CardBackView.nertsDecks[i % 4], width: cardWidth * 0.5)
                        .offset(y: -cardWidth * 0.44)
                        .rotationEffect(.degrees(Double(i) * 360 / 11))
                }
            case .nerts:
                ForEach(0..<min(3, max(2, rules.seats)), id: \.self) { i in
                    let middle = rules.seats <= 2 ? 0.5 : 1.0
                    CardBackView(nerts: CardBackView.nertsDecks[i], width: cardWidth)
                        .rotationEffect(.degrees((Double(i) - middle) * 15), anchor: UnitPoint(x: 0.5, y: 2.1))
                }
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
        var displayPrefs = prefs
        displayPrefs.handedness = .right
        return ZStack {
            ForEach(faces.indices, id: \.self) { index in
                let angle = (Double(index) - Double(faces.count - 1) / 2) * spread
                PitchPaper(card: WireCard(id: UInt32(index), face: faces[index]), prefs: displayPrefs,
                           equalJokers: true, width: cardWidth)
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
