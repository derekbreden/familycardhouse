import SwiftUI
import FCHMobileCore

struct PitchRulesView: View {
    @Binding var rules: HouseRules
    let editable: Bool
    let trump: WireSuit?
    @Binding var invalidTarget: Bool
    var prefs: PersonalPrefs? = nil
    var dismissFocusTrigger: Int = 0
    @Environment(\.personalPrefs) private var envPrefs
    @AppStorage(PersonalPrefsStore.defaultKey) private var savedPrefsData: Data?
    @State private var editedTarget = false
    @State private var draft: String?
    @FocusState private var typing: Bool

    init(rules: Binding<HouseRules>, editable: Bool, invalidTarget: Binding<Bool>, trump: WireSuit?,
         prefs: PersonalPrefs? = nil, dismissFocusTrigger: Int = 0) {
        _rules = rules
        self.editable = editable
        self.trump = trump
        _invalidTarget = invalidTarget
        self.prefs = prefs
        self.dismissFocusTrigger = dismissFocusTrigger
        let initial = rules.wrappedValue
        _editedTarget = State(initialValue: initial.target != initial.pitchDefaultTarget)
    }

    private var cardPrefs: PersonalPrefs {
        if let prefs { return prefs }
        if let envPrefs { return envPrefs }
        if let savedPrefsData, let decoded = try? JSONDecoder().decode(PersonalPrefs.self, from: savedPrefsData) {
            return decoded
        }
        return .default
    }

    private var targetText: Binding<String> {
        Binding(get: { draft ?? String(rules.target) }, set: { text in
            draft = text
            let digits = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard digits.allSatisfy(\.isNumber), let value = Int(digits), (1...999).contains(value) else {
                invalidTarget = true
                return
            }
            invalidTarget = false
            editedTarget = true
            rules["target_score"] = .from(value)
        })
    }

    var body: some View {
        HStack {
            RuleHeading("Play to")
            Spacer()
            if editable {
                HStack(spacing: 8) {
                    TextField("Play to", text: targetText)
                        .textFieldStyle(.plain)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { notice in
                            guard let field = notice.object as? UITextField, field.keyboardType == .numberPad else { return }
                            DispatchQueue.main.async {
                                guard typing, field.isFirstResponder else { return }
                                field.selectAll(nil)
                            }
                        }
                        .toolbar {
                            ToolbarItemGroup(placement: .keyboard) {
                                if typing {
                                    Spacer()
                                    Button("Done") { typing = false }
                                }
                            }
                        }
                        #endif
                        .focused($typing)
                        .font(.system(.title2, design: .serif, weight: .bold))
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .foregroundStyle(invalidTarget ? Room.warning : Room.accent)
                        .frame(minWidth: 55, maxWidth: 70)
                        .accessibilityLabel("Play to")
                        .accessibilityHint("Enter 1 to 999 points.")
                        .onChange(of: typing) { _, focused in
                            if !focused { draft = nil; invalidTarget = false }
                        }
                        .onChange(of: dismissFocusTrigger) { _, _ in
                            typing = false
                        }
                    Text(rules.target == 1 ? "point" : "points")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Room.muted)
                }
                .padding(.horizontal, 13)
                .frame(minHeight: 48)
                .background(Room.ground.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(
                    invalidTarget ? Room.warning : typing ? Room.accent : Room.muted,
                    lineWidth: typing ? 3 : 2))
                .contentShape(Rectangle())
                .onTapGesture { typing = true }
            } else {
                Text("\(rules.target) \(rules.target == 1 ? "point" : "points")").font(.headline)
            }
        }
        .padding(.vertical, 12)
        if invalidTarget {
            Text("Enter 1 to 999.").foregroundStyle(Room.warning).padding(.bottom, 10)
        }
        RoomLine()
        let choices = [13, 10, 4]
        RuleFolder(title: "Points per hand", choices: choices.map { "\($0)-point" },
                   selected: choices.firstIndex(of: rules.pitchPoints), editable: editable, felt: true) { index in
            typing = false
            draft = nil
            rules.choosePitchPoints(choices[index], keepTarget: editedTarget)
        } content: {
            ScoringSpread(rules: rules, trump: trump, prefs: cardPrefs)
        }
        if rules.showsSixHandedRules {
            RuleFolder(title: "Teams",
                       choices: ["Two teams of 3", "Three teams of 2"],
                       selected: rules.showsThreePairs ? 1 : 0, editable: editable) { index in
                typing = false
                rules.chooseSixPlayerTeams(index == 1 ? "2v2v2" : "3v3")
            } content: {
                SixTeamsExample(threePairs: rules.showsThreePairs)
            }
            if rules.hasJokers {
                RuleFolder(title: "The deal",
                           choices: ["9 each, no kitty", "8 each + 6 kitty"],
                           selected: rules.count("deal_cards") == 8 ? 1 : 0, editable: editable) { index in
                    typing = false
                    rules["deal_cards"] = .from(index == 1 ? 8 : 9)
                } content: {
                    SixDealExample(dealCards: rules.count("deal_cards") == 8 ? 8 : 9, threePairs: rules.showsThreePairs)
                }
            } else {
                RuleFolder(title: "The deal", choices: ["6 each · 16 undealt"], selected: 0,
                           editable: false, choose: { _ in }) {
                    SixDealExample(dealCards: 6, threePairs: rules.showsThreePairs)
                }
            }
        }
        RuleFolder(title: rules.hasJokers ? "Two of trump" : "Low trump",
                   choices: [rules.hasJokers ? "Two takes itself" : "Low takes itself", "Trick winner"],
                   selected: rules.flag("low_to_captor") ? 1 : 0, editable: editable) { index in
            typing = false
            rules["low_to_captor"] = .bool(index == 1)
        } content: {
            LowExample(classic: !rules.hasJokers, toCaptor: rules.flag("low_to_captor"), suit: trump ?? .hearts, prefs: cardPrefs)
        }
        .padding(.bottom, 18)
    }
}

private struct RuleHeading: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.system(.title3, design: .serif, weight: .semibold))
            .accessibilityAddTraits(.isHeader)
    }
}

private let feltGreen = Color(red: 0.085, green: 0.314, blue: 0.25)
private let mint = Color(red: 0.68, green: 0.94, blue: 0.81)

private struct RuleFolder<Content: View>: View {
    let title: String
    let choices: [String]
    let selected: Int?
    let editable: Bool
    var felt = false
    let choose: (Int) -> Void
    @ViewBuilder var content: () -> Content
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var type

    private var fill: Color {
        if felt { return scheme == .dark ? Color(red: 0.13, green: 0.37, blue: 0.30) : feltGreen }
        return scheme == .dark ? Color(red: 0.12, green: 0.28, blue: 0.23) : Color(red: 0.90, green: 0.94, blue: 0.90)
    }

    private var tabs: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            ForEach(choices.indices, id: \.self) { index in
                let current = selected == index
                let tabLabel = HStack(spacing: 4) {
                    Image(systemName: current ? "circle.inset.filled" : "circle")
                    Text(choices[index]).fixedSize(horizontal: false, vertical: true)
                }
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
                .padding(.vertical, 6)
                .padding(.horizontal, 3)
                .frame(maxWidth: .infinity, minHeight: 46)
                .foregroundStyle(current ? (felt ? Color.white : Room.accent) : Room.muted)
                .background(current ? fill : .clear, in: UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12))
                .contentShape(Rectangle())

                if current {
                    tabLabel
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(choices[index])
                        .accessibilityAddTraits(.isSelected)
                } else {
                    Button {
                        HouseHaptics.selection()
                        choose(index)
                    } label: {
                        tabLabel
                    }
                    .buttonStyle(RoomChoicePressStyle(isSelected: false, cornerRadius: 12))
                    .accessibilityLabel(choices[index])
                }
            }
        }
    }

    var body: some View {
        let joined = editable && !choices.isEmpty && !type.isAccessibilitySize
        VStack(alignment: .leading, spacing: 0) {
            if editable && !choices.isEmpty {
                ViewThatFits(in: .horizontal) {
                    VStack(spacing: 0) {
                        HStack {
                            RuleHeading(title)
                            Spacer(minLength: 12)
                            tabs.frame(width: 340)
                        }
                        panel(firstJoined: false)
                    }.frame(minWidth: 510)
                    VStack(alignment: .leading, spacing: 0) {
                        RuleHeading(title).padding(.bottom, 8)
                        tabs
                        panel(firstJoined: joined && selected == 0)
                    }
                }
            } else {
                HStack {
                    RuleHeading(title)
                    Spacer(minLength: 8)
                    if let selected { Text(choices[selected]).font(.headline).foregroundStyle(Room.ink) }
                }
                .padding(.bottom, 10)
                panel(firstJoined: false)
            }
        }
        .padding(.top, 18)
        .accessibilityElement(children: .contain)
    }

    private func panel(firstJoined: Bool) -> some View {
        let lastJoined = editable && !type.isAccessibilitySize && selected == choices.indices.last
        return content()
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(fill, in: UnevenRoundedRectangle(
                topLeadingRadius: firstJoined ? 0 : 13, bottomLeadingRadius: 13,
                bottomTrailingRadius: 13, topTrailingRadius: lastJoined ? 0 : 13))
    }
}

private func paper(_ face: WireCardFace, _ width: CGFloat, prefs: PersonalPrefs = .default, equal: Bool = true) -> PitchPaper {
    PitchPaper(card: WireCard(id: 0, face: face), prefs: prefs, equalJokers: equal,
               width: width)
}

private struct ScoringSpread: View {
    let rules: HouseRules
    let trump: WireSuit?
    var prefs: PersonalPrefs = .default
    private var suit: WireSuit { trump ?? .hearts }
    private var off: WireSuit { suit.sameColorPartner }
    private func card(_ rank: WireRank) -> WireCardFace { .standard(suit: suit, rank: rank) }
    private var points: Int { rules.pitchPoints }
    private var title: String {
        switch points {
        case 13: "Both threes score 3."
        case 10: "Only the trump three scores 3."
        default: "\(points == 4 ? "Four" : "Three") ways to score 1."
        }
    }

    var body: some View {
        VStack(spacing: 11) {
            ViewThatFits(in: .horizontal) {
                HStack { RuleHeading(title); Spacer(minLength: 8); legend }
                VStack(spacing: 5) { RuleHeading(title); legend }
            }
            if rules.hasJokers {
                ViewThatFits(in: .horizontal) {
                    scoringLine(0..<9).frame(minWidth: 438)
                    VStack(spacing: 9) {
                        scoringLine(0..<5)
                        scoringLine(5..<9)
                    }
                }
            } else {
                classic
            }
            Rectangle().fill(.white.opacity(0.25)).frame(height: 1)
            ViewThatFits(in: .horizontal) {
                HStack { footnote.frame(width: 295); Spacer(minLength: 8); total }.frame(minWidth: 480)
                VStack(spacing: 10) { footnote; total }
            }
        }
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
    }

    private var legend: some View {
        let label = trump == nil ? "Hearts example" : "\(suit.rawValue.capitalized) trump"
        let deck = rules.hasJokers ? "54 cards  ·  Trump only" : "52 cards  ·  All four suits"
        return Text("\(suit.textPresentationSymbol) \(label)  ·  \(deck)")
            .font(.footnote.weight(.medium)).foregroundStyle(.white.opacity(0.92))
            .accessibilityLabel("\(label). \(deck)")
    }

    private var footnote: some View {
        let note = points == 13 ? "The off-jack (J\(off.textPresentationSymbol)) and off-three (3\(off.textPresentationSymbol)) are trump."
            : points == 10 ? "J\(off.textPresentationSymbol) stays trump. 3\(off.textPresentationSymbol) plays as a plain \(off.rawValue.dropLast()) (0)."
            : "High and Low are the highest and lowest trump dealt. No jokers, off-jack or scoring threes."
        return Text(note).font(.footnote).foregroundStyle(.white.opacity(0.94)).fixedSize(horizontal: false, vertical: true)
    }

    private var total: some View {
        let sum = points == 13 ? "7 + 3 + 3" : points == 10 ? "7 + 3" : Array(repeating: "1", count: points).joined(separator: " + ")
        return HStack(spacing: 6) {
            Text("\(sum) =")
            Text("\(points) points").foregroundStyle(mint)
        }
        .font(.headline)
    }

    private func scoringLine(_ indices: Range<Int>) -> some View {
        let faces: [WireCardFace] = [card(.ace), card(.jack), .standard(suit: off, rank: .jack),
                                     .joker(.high), .joker(.low), card(.ten), card(.three),
                                     .standard(suit: off, rank: .three), card(.two)]
        return HStack(spacing: 7) {
            ForEach(indices, id: \.self) { index in
                let ghost = points == 10 && index == 7
                let triple = !ghost && (index == 6 || index == 7)
                VStack(spacing: 5) {
                    Color.clear.aspectRatio(5.0 / 7, contentMode: .fit)
                        .overlay {
                            GeometryReader { proxy in
                                if ghost {
                                    GhostThree(width: proxy.size.width, suit: off)
                                } else {
                                    paper(faces[index], proxy.size.width, prefs: prefs, equal: rules.flag("first_joker_high"))
                                }
                            }
                        }
                    Text(ghost ? "0" : triple ? "+3" : "+1")
                        .font(.body.bold()).padding(.horizontal, 6).frame(minHeight: 24)
                        .foregroundStyle(triple ? feltGreen : .white)
                        .background(triple ? mint : .clear, in: RoundedRectangle(cornerRadius: 6))
                }
                .frame(maxWidth: 60)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var classic: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                highLow.frame(width: 193)
                if points == 4 {
                    Rectangle().fill(.white.opacity(0.25)).frame(width: 1, height: 110)
                    game
                }
            }.frame(minWidth: 470)
            VStack(spacing: 10) {
                highLow
                if points == 4 {
                    Rectangle().fill(.white.opacity(0.25)).frame(height: 1)
                    game
                }
            }
        }
    }

    private var highLow: some View {
        HStack(spacing: 10) {
            ForEach(Array(["High", "Jack", "Low"].enumerated()), id: \.offset) { i, name in
                VStack(spacing: 5) {
                    paper(card([.ace, .jack, .two][i]), 51, prefs: prefs)
                    Text("\(name) +1").font(.subheadline.weight(.semibold))
                }.accessibilityElement(children: .combine)
            }
        }.frame(maxWidth: .infinity)
    }

    private var game: some View {
        VStack(spacing: 6) {
            HStack {
                Text("Game +1").font(.subheadline.bold()).foregroundStyle(mint)
                Text("Most pips taken across all suits").font(.footnote)
            }
            let faces: [WireCardFace] = [.standard(suit: .spades, rank: .ten), .standard(suit: .hearts, rank: .ace),
                                         .standard(suit: .clubs, rank: .king), .standard(suit: .diamonds, rank: .queen),
                                         .standard(suit: .spades, rank: .jack)]
            HStack(spacing: 6) {
                ForEach(faces.indices, id: \.self) { i in
                    VStack(spacing: 4) {
                        Color.clear.aspectRatio(5.0 / 7, contentMode: .fit)
                            .overlay { GeometryReader { proxy in paper(faces[i], proxy.size.width, prefs: prefs) } }
                        Text(["10 pips", "4 pips", "3 pips", "2 pips", "1 pip"][i])
                            .font(.caption.weight(.semibold))
                    }.frame(maxWidth: 51).accessibilityElement(children: .combine)
                }
            }
        }
    }
}

private struct GhostThree: View {
    let width: CGFloat
    let suit: WireSuit
    var body: some View {
        let outline = RoundedRectangle(cornerRadius: width * 0.08)
        ZStack(alignment: .topLeading) {
            outline.fill(.black.opacity(0.32))
            outline.strokeBorder(mint, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            Text("3\n\(suit.textPresentationSymbol)").font(.system(size: width * 0.24, weight: .bold)).lineSpacing(-2).padding(3)
            VStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { _ in Text(suit.textPresentationSymbol).font(.system(size: width * 0.33)) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(mint.opacity(0.84))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Three of \(suit.rawValue)")
    }
}

private struct Lesson<Illustration: View>: View {
    let title: String
    let detail: String
    @ViewBuilder var illustration: () -> Illustration

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 20) {
                illustration()
                text(leading: true).frame(width: 224, alignment: .leading)
            }.frame(minWidth: 500)
            VStack(spacing: 12) {
                illustration()
                text(leading: false)
            }
        }
    }

    private func text(leading: Bool) -> some View {
        VStack(alignment: leading ? .leading : .center, spacing: 5) {
            Text(title).font(.system(.headline, design: .serif, weight: .bold)).foregroundStyle(Room.accent)
            Text(detail).font(.subheadline)
        }
        .fixedSize(horizontal: false, vertical: true)
        .multilineTextAlignment(leading ? .leading : .center)
    }
}

private struct LowExample: View {
    let classic: Bool
    let toCaptor: Bool
    let suit: WireSuit
    var prefs: PersonalPrefs = .default

    var body: some View {
        let low = classic ? "the lowest trump" : "the two"
        Lesson(title: toCaptor ? "Pat takes the point." : "May keeps the point.",
               detail: toCaptor
                  ? "May plays \(low). Pat wins the trick and gets the low point."
                  : "Pat’s ace wins the trick, but May gets the low point for playing \(low).") {
            HStack(spacing: 6) {
                player("May", classic ? "plays low" : "plays 2\(suit.textPresentationSymbol)", scores: !toCaptor)
                HStack(spacing: 6) {
                    paper(.standard(suit: suit, rank: .two), 44, prefs: prefs)
                    paper(.standard(suit: suit, rank: .ace), 44, prefs: prefs)
                }
                .padding(.bottom, 14)
                .overlay(alignment: .bottom) {
                    Canvas { context, size in
                        let end = toCaptor ? size.width - 2 : 2
                        let from = size.width * 0.28
                        let direction: CGFloat = toCaptor ? -1 : 1
                        var path = Path()
                        path.move(to: CGPoint(x: from, y: 1))
                        path.addQuadCurve(to: CGPoint(x: end, y: 10), control: CGPoint(x: from, y: 11))
                        path.addLine(to: CGPoint(x: end + direction * 5, y: 6))
                        path.move(to: CGPoint(x: end, y: 10))
                        path.addLine(to: CGPoint(x: end + direction * 5, y: 14))
                        context.stroke(path, with: .color(mint), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    }.frame(height: 16).padding(.horizontal, -10)
                }
                player("Pat", "wins trick", scores: toCaptor)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 18)
            .background(feltGreen, in: Capsule(style: .circular))
            .overlay(Capsule(style: .circular).strokeBorder(mint.opacity(0.45)).padding(4))
            .accessibilityHidden(true)
        }
    }

    private func player(_ name: String, _ action: String, scores: Bool) -> some View {
        VStack(spacing: 4) {
            Text(name).font(.system(size: 16, weight: .semibold))
            Text(action).font(.system(size: 12, weight: .medium))
            Text("+1").font(.system(size: 16, weight: .bold)).foregroundStyle(feltGreen)
                .padding(.horizontal, 9).padding(.vertical, 2)
                .background(mint, in: Capsule())
                .offset(y: 7)
                .opacity(scores ? 1 : 0)
        }.frame(width: 60)
    }
}

struct PitchVariationsView: View {
    @Binding var rules: HouseRules
    let editable: Bool
    let suit: WireSuit
    var prefs: PersonalPrefs? = nil
    var onInteraction: (() -> Void)? = nil
    @Environment(\.personalPrefs) private var envPrefs
    @AppStorage(PersonalPrefsStore.defaultKey) private var savedPrefsData: Data?
    private var equal: Bool { rules.flag("first_joker_high") }
    private var bid: Bool { rules.flag("must_bid_to_win") }
    private var cardPrefs: PersonalPrefs {
        if let prefs { return prefs }
        if let envPrefs { return envPrefs }
        if let savedPrefsData, let decoded = try? JSONDecoder().decode(PersonalPrefs.self, from: savedPrefsData) {
            return decoded
        }
        return .default
    }

    var body: some View {
        if rules.hasJokers {
            RuleFolder(title: "Jokers", choices: ["Equal", "High & low"], selected: equal ? 0 : 1,
                       editable: editable) { index in
                onInteraction?()
                rules["first_joker_high"] = .bool(index == 0)
            } content: {
                Lesson(title: equal ? "First joker played wins." : "High always beats low.",
                       detail: equal
                        ? "Both rank just below the off-jack. If both land in one trick, the first beats the second."
                        : "The color joker beats the gray one, even if the gray joker hits the table first.") {
                    jokerLine
                }
            }
        } else {
            RuleFolder(title: "Jokers", choices: ["Standard 52-card deck"], selected: 0,
                       editable: false, choose: { _ in }) {
                Lesson(title: "Four suits, no jokers.",
                       detail: "The ten of \(suit.rawValue) sits right below the jack of \(suit.rawValue). Each jack stays in its own suit.") {
                    HStack(spacing: -10) {
                        ForEach(Array(WireSuit.allCases.enumerated()), id: \.offset) { i, suit in
                            let angle = Double(i) * 16 - 24
                            paper(.standard(suit: suit, rank: .ace), 52, prefs: cardPrefs)
                                .rotationEffect(.degrees(angle))
                                .offset(y: abs(angle) * 0.55)
                        }
                    }.padding(.vertical, 16).accessibilityHidden(true)
                }
            }
        }
        if rules.showsSixHandedRules {
            let minOpts = rules.pitchSixMinBidOptions
            RuleFolder(title: "Minimum bid",
                       choices: minOpts.map(String.init),
                       selected: minOpts.firstIndex(of: rules.count("min_bid")) ?? 0,
                       editable: editable) { index in
                onInteraction?()
                rules["min_bid"] = .from(minOpts[index])
            } content: {
                SixMinBidExample(rules: rules)
            }
            RuleFolder(title: "If everyone passes",
                       choices: ["Stick the dealer", "Redeal"],
                       selected: rules.flag("stick_dealer") ? 0 : 1,
                       editable: editable) { index in
                onInteraction?()
                rules["stick_dealer"] = .bool(index == 0)
            } content: {
                SixAllPassExample(stickDealer: rules.flag("stick_dealer"), minBid: rules.count("min_bid"))
            }
        }
        RuleFolder(title: "Winning", choices: ["Bid to win", "First to \(rules.target)"],
                   selected: bid ? 0 : 1, editable: editable) { index in
            onInteraction?()
            rules["must_bid_to_win"] = .bool(index == 0)
        } content: {
            ScoreExample(rules: rules)
        }
    }

    private var jokerLine: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                paper(.standard(suit: suit.sameColorPartner, rank: .jack), 52, prefs: cardPrefs)
                paper(.joker(.high), 52, prefs: cardPrefs).offset(y: equal ? 0 : -5)
                paper(.joker(.low), 52, prefs: cardPrefs, equal: equal)
                paper(.standard(suit: suit, rank: .ten), 52, prefs: cardPrefs)
            }
            HStack(spacing: 6) {
                Text("Off-jack").frame(width: 52)
                if equal {
                    Text("Equal").frame(width: 110)
                } else {
                    Text("High").frame(width: 52)
                    Text("Low").frame(width: 52)
                }
                Text("Ten").frame(width: 52)
            }.font(.caption.weight(.bold)).foregroundStyle(Room.accent)
        }.accessibilityElement(children: .combine)
    }
}

private struct ScoreExample: View {
    let rules: HouseRules

    var body: some View {
        let teams = rules.seats == 4 || rules.showsSixHandedRules
        let threePairs = rules.showsThreePairs
        let bidToWin = rules.flag("must_bid_to_win")
        let goal = rules.target
        let bid = rules.pitchPoints == 13 ? 8 : rules.pitchPoints == 10 ? 6 : 2
        let set = goal <= bid
        let oldBidder = max(0, goal - bid - 2)
        let taken = rules.pitchPoints - (set ? 0 : bid)
        let oldDefense = max(0, goal - (taken + 1) / 2)
        let defense = oldDefense + taken
        let takenA = max(1, (taken * 65 + 99) / 100)
        let takenB = max(0, taken - takenA)
        let oldA = max(0, goal - (takenA + 1) / 2)
        let endA = oldA + takenA
        let oldB = max(0, oldA - 4)
        let endB = oldB + takenB
        let defender = threePairs ? "May & Sam" : (teams ? "They" : "May")
        let win = threePairs ? "May & Sam win!" : (teams ? "They win!" : "May wins!")
        let playOn = teams ? "They still need to make their own bid" : "She still needs to make her own bid"
        let detail = bidToWin
            ? "\(defender) \(teams ? "pass" : "passes") \(goal) on defense. \(playOn) and finish with at least \(goal)."
            : "\(defender) \(teams ? "reach" : "reaches") \(threePairs ? endA : defense) on defense. That’s enough to win, even though \(teams ? "we" : "Pat") won the bid."
        Lesson(title: bidToWin ? "Win on your own bid." : "First to \(goal) wins.", detail: detail) {
            VStack(spacing: 6) {
                if threePairs {
                    HStack(spacing: 4) {
                        score("We", "Bid \(bid)", oldBidder, set ? "Set" : String(oldBidder + bid), colWidth: 68, compact: true)
                        Rectangle().fill(ScorePadPalette.paperEdge).frame(width: 1, height: 82)
                        score("May·Sam", "Defense", oldA, String(endA), wins: !bidToWin, colWidth: 74, compact: true)
                        Rectangle().fill(ScorePadPalette.paperEdge).frame(width: 1, height: 82)
                        score("Jo·Lou", "Defense", oldB, String(endB), colWidth: 68, compact: true)
                    }
                } else {
                    HStack(spacing: 10) {
                        score(teams ? "We" : "Pat", "Bid \(bid)", oldBidder, set ? "Set" : String(oldBidder + bid))
                        score(defender, "Defense", oldDefense, String(defense), wins: !bidToWin)
                    }
                }
                Text(bidToWin ? "past \(goal) · play on ↓" : "✓ \(win)")
                    .font(.system(size: 16, weight: .semibold, design: .serif).italic())
            }
            .foregroundStyle(Color(red: 0.13, green: 0.25, blue: 0.37))
            .padding(.top, 16).padding(.bottom, 10)
            .frame(width: threePairs ? 236 : 228)
            .background(ScorePadPalette.paperTop, in: RoundedRectangle(cornerRadius: 5))
            .background { RoundedRectangle(cornerRadius: 5).fill(ScorePadPalette.paperEdge).offset(y: 3) }
            .overlay(alignment: .top) {
                HStack(spacing: 10) {
                    ForEach(0..<12, id: \.self) { _ in
                        Capsule().fill(ScorePadPalette.headerBinding).frame(width: 6, height: 13)
                    }
                }.offset(y: -5)
            }
            .shadow(color: .black.opacity(0.13), radius: 2, y: 3)
            .padding(.vertical, 6)
            .accessibilityElement(children: .combine)
        }
    }

    private func score(_ name: String, _ role: String, _ previous: Int, _ current: String, wins: Bool = false, colWidth: CGFloat = 92, compact: Bool = false) -> some View {
        VStack(spacing: 3) {
            Text(name).font(.system(size: compact ? 15 : 19, weight: .semibold, design: .serif).italic()).underline().lineLimit(1).minimumScaleFactor(0.8)
            Text(role).font(.system(size: compact ? 11 : 13, weight: .medium))
            Text(String(previous)).font(.system(size: compact ? 16 : 19, design: .serif).italic()).opacity(0.74).overlay {
                HandDrawnSlashShape().stroke(lineWidth: 1.5)
            }
            Text(current).font(.system(size: compact ? 17 : 19, weight: .bold, design: .serif).italic()).overlay {
                if wins { HandDrawnWinnerLoopShape().stroke(lineWidth: 1.8).padding(-4) }
            }
        }
        .frame(width: colWidth)
    }
}

private struct SixTeamsExample: View {
    let threePairs: Bool
    private let cream = Color(red: 1.0, green: 0.992, blue: 0.957)
    private let darkPill = Color(red: 0.059, green: 0.220, blue: 0.169)
    private let darkInk = Color(red: 0.063, green: 0.231, blue: 0.176)

    var body: some View {
        Lesson(
            title: threePairs ? "Opposite partners, three pairs." : "Alternating seats, two teams.",
            detail: threePairs
                ? "Your partner sits straight across from you. Both defending pairs try to set the bidder, but each pair keeps only the points it takes."
                : "Every player sits between two opponents so tricks stay contested. All three teammates pool points on a two-column score sheet."
        ) {
            ZStack {
                Capsule(style: .circular).fill(feltGreen)
                Capsule(style: .circular).strokeBorder(mint.opacity(0.45), lineWidth: 1).padding(5)
                Canvas { ctx, size in
                    let pTop = CGPoint(x: size.width * 0.5, y: size.height * 0.18)
                    let pBot = CGPoint(x: size.width * 0.5, y: size.height * 0.82)
                    let pTL = CGPoint(x: size.width * 0.20, y: size.height * 0.34)
                    let pTR = CGPoint(x: size.width * 0.80, y: size.height * 0.34)
                    let pBL = CGPoint(x: size.width * 0.20, y: size.height * 0.66)
                    let pBR = CGPoint(x: size.width * 0.80, y: size.height * 0.66)
                    if threePairs {
                        var d1 = Path(); d1.move(to: pTL); d1.addLine(to: pBR)
                        ctx.stroke(d1, with: .color(cream.opacity(0.7)), style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
                        var d2 = Path(); d2.move(to: pBL); d2.addLine(to: pTR)
                        ctx.stroke(d2, with: .color(mint.opacity(0.92)), style: StrokeStyle(lineWidth: 2.3))
                        var d3 = Path(); d3.move(to: pTop); d3.addLine(to: pBot)
                        ctx.stroke(d3, with: .color(cream.opacity(0.94)), style: StrokeStyle(lineWidth: 2.3))
                    } else {
                        var t1 = Path(); t1.move(to: pBot); t1.addLine(to: pTL); t1.addLine(to: pTR); t1.closeSubpath()
                        ctx.stroke(t1, with: .color(mint.opacity(0.92)), style: StrokeStyle(lineWidth: 2.2, lineJoin: .round))
                        var t2 = Path(); t2.move(to: pTop); t2.addLine(to: pBL); t2.addLine(to: pBR); t2.closeSubpath()
                        ctx.stroke(t2, with: .color(cream.opacity(0.62)), style: StrokeStyle(lineWidth: 1.8, lineJoin: .round, dash: [4, 4]))
                    }
                }
                GeometryReader { g in
                    let w = g.size.width, h = g.size.height
                    pill("Pat", style: .cream).position(x: w * 0.5, y: h * 0.82)
                    pill("Ed", style: threePairs ? .cream : .dark).position(x: w * 0.5, y: h * 0.18)
                    pill("Jo", style: threePairs ? .dark : .cream).position(x: w * 0.20, y: h * 0.34)
                    pill("Sam", style: threePairs ? .mint : .cream).position(x: w * 0.80, y: h * 0.34)
                    pill("May", style: threePairs ? .mint : .dark).position(x: w * 0.20, y: h * 0.66)
                    pill("Lou", style: .dark).position(x: w * 0.80, y: h * 0.66)
                }
            }
            .frame(width: 248, height: 140)
            .accessibilityHidden(true)
        }
    }

    private enum PillStyle { case cream, mint, dark }

    private func pill(_ name: String, style: PillStyle) -> some View {
        let fill: Color = switch style { case .cream: cream; case .mint: mint; case .dark: darkPill }
        let ink: Color = switch style { case .cream, .mint: darkInk; case .dark: cream }
        return Text(name)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(ink)
            .frame(width: 46, height: 24)
            .background(fill, in: Capsule())
            .overlay {
                if style == .dark {
                    Capsule().strokeBorder(cream, style: StrokeStyle(lineWidth: 1.5, dash: [3.5, 2.5]))
                } else if style == .cream {
                    Capsule().strokeBorder(mint, lineWidth: 1.4)
                }
            }
    }
}

private struct SixDealExample: View {
    let dealCards: Int
    let threePairs: Bool
    private let cream = Color(red: 1.0, green: 0.992, blue: 0.957)
    private let darkInk = Color(red: 0.063, green: 0.231, blue: 0.176)

    private var title: String {
        switch dealCards {
        case 6: "Six cards each, sixteen left face down."
        case 8: threePairs ? "Bidder and partner share a 6-card kitty." : "Bidder and teammates share a 6-card kitty."
        default: "All 54 cards dealt out."
        }
    }

    private var detail: String {
        switch dealCards {
        case 6:
            "From a 52-card deck, thirty-six cards go out and sixteen stay untouched in the middle. Play the six cards you’re dealt."
        case 8:
            threePairs
                ? "Eight cards go to each chair and six wait face down in the middle. The bidder and opposite partner can pass the kitty back and forth until it’s empty. On your first play, the lowest eligible extras over six burn automatically."
                : "Eight cards go to each chair and six wait face down in the middle. The bidder and both teammates can pass the kitty back and forth until it’s empty. On your first play, the lowest eligible extras over six burn automatically."
        default:
            "Nine cards go to every chair with nothing left in the middle. After trump is named, off-suits sweep away and you play the trumps you hold (up to six)."
        }
    }

    var body: some View {
        Lesson(title: title, detail: detail) {
            ZStack {
                Capsule(style: .circular).fill(feltGreen)
                Capsule(style: .circular).strokeBorder(mint.opacity(0.45), lineWidth: 1).padding(5)
                GeometryReader { g in
                    let w = g.size.width, h = g.size.height
                    // Six fixed seat fans — identical geometry across all three deal states
                    miniFan(dealCards).position(x: w * 0.5, y: h * 0.17)
                    miniFan(dealCards).position(x: w * 0.19, y: h * 0.33)
                    miniFan(dealCards).position(x: w * 0.81, y: h * 0.33)
                    miniFan(dealCards).position(x: w * 0.19, y: h * 0.68)
                    miniFan(dealCards).position(x: w * 0.81, y: h * 0.68)
                    miniFan(dealCards).position(x: w * 0.5, y: h * 0.83)

                    if dealCards == 9 {
                        // Visibly empty kitty slot (no math clutter in the center)
                        VStack(spacing: 3) {
                            RoundedRectangle(cornerRadius: 3)
                                .strokeBorder(mint.opacity(0.55), style: StrokeStyle(lineWidth: 1.3, dash: [3.5, 3]))
                                .frame(width: 20, height: 28)
                            Text("No kitty")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.85))
                        }
                        .position(x: w * 0.5, y: h * 0.51)
                    } else if dealCards == 8 {
                        // Uncovered face-down 6-card kitty + clean count beside it + arrow + +6 badge on bottom chair
                        HStack(spacing: 5) {
                            kittyStack
                            Text("6")
                                .font(.system(size: 11, weight: .heavy))
                                .foregroundStyle(darkInk)
                                .frame(width: 20, height: 18)
                                .background(mint, in: Capsule())
                        }
                        .position(x: w * 0.54, y: h * 0.45)

                        Image(systemName: "arrow.down")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(mint)
                            .position(x: w * 0.5, y: h * 0.65)

                        Text("+6")
                            .font(.system(size: 11.5, weight: .heavy))
                            .foregroundStyle(darkInk)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(mint, in: Capsule())
                            .position(x: w * 0.64, y: h * 0.83)
                    } else {
                        VStack(spacing: 3) {
                            HStack(spacing: 5) {
                                kittyStack
                                Text("16")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(cream)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color(red: 0.06, green: 0.22, blue: 0.17), in: Capsule())
                                    .overlay(Capsule().strokeBorder(mint.opacity(0.5), lineWidth: 1))
                            }
                            Text("Left face down")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.85))
                        }
                        .position(x: w * 0.53, y: h * 0.51)
                    }
                }
            }
            .frame(width: 248, height: 140)
            .accessibilityHidden(true)
        }
    }

    private func miniFan(_ count: Int) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 2.5).fill(cream.opacity(0.88)).frame(width: 14, height: 20)
                .overlay(RoundedRectangle(cornerRadius: 2.5).strokeBorder(darkInk, lineWidth: 0.9))
                .rotationEffect(.degrees(-13)).offset(x: -5)
            RoundedRectangle(cornerRadius: 2.5).fill(cream.opacity(0.88)).frame(width: 14, height: 20)
                .overlay(RoundedRectangle(cornerRadius: 2.5).strokeBorder(darkInk, lineWidth: 0.9))
                .rotationEffect(.degrees(13)).offset(x: 5)
            RoundedRectangle(cornerRadius: 2.8).fill(cream).frame(width: 17, height: 23)
                .overlay(RoundedRectangle(cornerRadius: 2.8).strokeBorder(darkInk, lineWidth: 1.1))
            Text("\(count)").font(.system(size: 12, weight: .heavy)).foregroundStyle(darkInk)
        }
    }

    private var kittyStack: some View {
        ZStack {
            miniBack.rotationEffect(.degrees(-6)).offset(x: -3, y: 1.5)
            miniBack
            miniBack.rotationEffect(.degrees(5)).offset(x: 3, y: -1)
        }
    }

    private var miniBack: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(cream)
            .frame(width: 20, height: 28)
            .overlay(RoundedRectangle(cornerRadius: 2).fill(Color(red: 0.10, green: 0.35, blue: 0.26)).padding(2.5))
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(darkInk, lineWidth: 1))
    }
}

private struct SixMinBidExample: View {
    let rules: HouseRules
    private let darkInk = Color(red: 0.063, green: 0.231, blue: 0.176)

    var body: some View {
        let minBid = rules.count("min_bid")
        let maxBid = rules.pitchPoints
        let classic = !rules.hasJokers
        let detail = classic
            ? "With four points in the hand, opening at \(minBid) keeps the auction brisk across six seats."
            : rules.showsThreePairs
                ? "With three pairs splitting the trump suit, opening at \(minBid) lets a pair bid realistic hands."
                : "With three teammates pooling trump, opening at \(minBid) discourages cheap bids and rewards honest hands."
        let chips: [String] = {
            var out = ["Pass"]
            for b in minBid...min(maxBid, minBid + 4) { out.append(String(b)) }
            if maxBid > minBid + 4 { out.append("…"); out.append(String(maxBid)) }
            if !classic { out.append("Moon") }
            return out
        }()
        Lesson(title: "Opening bids start at \(minBid).", detail: detail) {
            VStack(spacing: 8) {
                Text("OPENING AUCTION")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(.white.opacity(0.68))
                HStack(spacing: 4) {
                    ForEach(chips, id: \.self) { ch in
                        let isOpen = ch == String(minBid)
                        let isPass = ch == "Pass"
                        let isDots = ch == "…"
                        Text(ch)
                            .font(.system(size: isOpen ? 12 : 11, weight: isOpen ? .bold : .medium, design: isPass ? .serif : .rounded))
                            .italic(isPass)
                            .foregroundStyle(isOpen ? mint : .white.opacity(isPass || isDots ? 0.58 : 0.74))
                            .padding(.horizontal, isDots ? 1 : (isOpen ? 6 : 4))
                            .frame(minHeight: 22)
                            .background(
                                isOpen ? mint.opacity(0.20) : Color.clear,
                                in: Capsule(style: .circular)
                            )
                            .overlay(alignment: .bottom) {
                                if isOpen {
                                    Capsule()
                                        .fill(mint.opacity(0.85))
                                        .frame(width: 10, height: 1.5)
                                        .offset(y: -1)
                                }
                            }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.20), in: Capsule(style: .circular))
            }
            .padding(.horizontal, 12).padding(.vertical, 13)
            .frame(maxWidth: 258)
            .background(feltGreen, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(mint.opacity(0.22), lineWidth: 1))
            .accessibilityHidden(true)
        }
    }
}

private struct SixAllPassExample: View {
    let stickDealer: Bool
    let minBid: Int
    private let cream = Color(red: 1.0, green: 0.992, blue: 0.957)
    private let darkInk = Color(red: 0.063, green: 0.231, blue: 0.176)

    var body: some View {
        Lesson(
            title: stickDealer ? "Dealer takes \(minBid)." : "Pass the deck and redeal.",
            detail: stickDealer
                ? "If all five other chairs pass, the dealer cannot pass and must open at the minimum bid and name trump."
                : "If all six players pass, nobody is forced into a bad hand. The deal moves one chair clockwise and cards go out again."
        ) {
            ZStack {
                Capsule(style: .circular).fill(feltGreen)
                Capsule(style: .circular).strokeBorder(mint.opacity(0.45), lineWidth: 1).padding(5)
                GeometryReader { g in
                    let w = g.size.width, h = g.size.height
                    passChip("Pass").position(x: w * 0.19, y: h * 0.66)
                    passChip("Pass").position(x: w * 0.19, y: h * 0.34)
                    passChip("Pass").position(x: w * 0.50, y: h * 0.18)
                    passChip("Pass").position(x: w * 0.81, y: h * 0.34)
                    passChip("Pass").position(x: w * 0.81, y: h * 0.66)
                    if stickDealer {
                        Text("Dealer · Bid \(minBid)")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(darkInk)
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(cream, in: Capsule())
                            .overlay(Capsule().strokeBorder(mint, lineWidth: 1.8))
                            .position(x: w * 0.50, y: h * 0.82)
                    } else {
                        passChip("Dealer pass", width: 72).position(x: w * 0.50, y: h * 0.82)
                        VStack(spacing: 2) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(mint)
                            Text("Next dealer")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(cream)
                        }
                        .position(x: w * 0.50, y: h * 0.50)
                    }
                }
            }
            .frame(width: 248, height: 140)
            .accessibilityHidden(true)
        }
    }

    private func passChip(_ text: String, width: CGFloat = 44) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.white.opacity(0.86))
            .frame(width: width, height: 21)
            .background(Color(red: 0.06, green: 0.22, blue: 0.17), in: Capsule())
            .overlay(Capsule().strokeBorder(mint.opacity(0.4), lineWidth: 1))
    }
}
