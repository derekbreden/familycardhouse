import SwiftUI
import FCHMobileCore

struct PitchRulesView: View {
    @Binding var rules: HouseRules
    let editable: Bool
    @Binding var invalidTarget: Bool
    @State private var editedTarget = false
    @State private var draft: String?
    @FocusState private var typing: Bool

    init(rules: Binding<HouseRules>, editable: Bool, invalidTarget: Binding<Bool>) {
        _rules = rules
        self.editable = editable
        _invalidTarget = invalidTarget
        let initial = rules.wrappedValue
        _editedTarget = State(initialValue: initial.target != initial.pitchDefaultTarget)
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
                            if let field = notice.object as? UITextField, field.keyboardType == .numberPad {
                                field.selectAll(nil)
                            }
                        }
                        .toolbar {
                            ToolbarItemGroup(placement: .keyboard) {
                                Spacer()
                                Button("Done") { typing = false }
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
                Text("\(rules.target) points").font(.headline)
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
            ScoringSpread(rules: rules)
        }
        RuleFolder(title: rules.hasJokers ? "Two of trump" : "Low trump",
                   choices: [rules.hasJokers ? "Two takes itself" : "Low takes itself", "Trick winner"],
                   selected: rules.flag("low_to_captor") ? 1 : 0, editable: editable) { index in
            typing = false
            rules["low_to_captor"] = .bool(index == 1)
        } content: {
            LowExample(classic: !rules.hasJokers, toCaptor: rules.flag("low_to_captor"))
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
                Button {
                    HouseHaptics.selection()
                    choose(index)
                } label: {
                    HStack(spacing: 4) {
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
                }
                .buttonStyle(.plain)
                .accessibilityLabel(choices[index])
                .accessibilityAddTraits(current ? .isSelected : [])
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
                    if let selected { Text(choices[selected]).font(.headline).foregroundStyle(Room.accent) }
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

private func paper(_ face: WireCardFace, _ width: CGFloat, equal: Bool = true) -> PitchPaper {
    PitchPaper(card: WireCard(id: 0, face: face), prefs: .default, equalJokers: equal,
               trump: nil, pointsMode: "thirteen", width: width)
}

private func heart(_ rank: WireRank) -> WireCardFace { .standard(suit: .hearts, rank: rank) }

private struct ScoringSpread: View {
    let rules: HouseRules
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
        Text(rules.hasJokers ? "♥ Hearts trump  ·  54 cards  ·  Trump only" : "♥ Hearts trump  ·  52 cards  ·  All four suits")
            .font(.footnote.weight(.medium)).foregroundStyle(.white.opacity(0.92))
    }

    private var footnote: some View {
        let note = points == 13 ? "The off-jack (J♦) and off-three (3♦) are trump."
            : points == 10 ? "J♦ stays trump. 3♦ plays as a plain diamond (0)."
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
        let faces: [WireCardFace] = [heart(.ace), heart(.jack), .standard(suit: .diamonds, rank: .jack),
                                     .joker(.high), .joker(.low), heart(.ten), heart(.three),
                                     .standard(suit: .diamonds, rank: .three), heart(.two)]
        return HStack(spacing: 7) {
            ForEach(indices, id: \.self) { index in
                let ghost = points == 10 && index == 7
                let triple = !ghost && (index == 6 || index == 7)
                VStack(spacing: 5) {
                    Color.clear.aspectRatio(5.0 / 7, contentMode: .fit)
                        .overlay {
                            GeometryReader { proxy in
                                if ghost {
                                    GhostThree(width: proxy.size.width)
                                } else {
                                    paper(faces[index], proxy.size.width, equal: rules.flag("first_joker_high"))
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
                    paper(heart([.ace, .jack, .two][i]), 51)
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
            let faces: [WireCardFace] = [.standard(suit: .spades, rank: .ten), heart(.ace),
                                         .standard(suit: .clubs, rank: .king), .standard(suit: .diamonds, rank: .queen),
                                         .standard(suit: .spades, rank: .jack)]
            HStack(spacing: 6) {
                ForEach(faces.indices, id: \.self) { i in
                    VStack(spacing: 4) {
                        Color.clear.aspectRatio(5.0 / 7, contentMode: .fit)
                            .overlay { GeometryReader { proxy in paper(faces[i], proxy.size.width) } }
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
    var body: some View {
        let outline = RoundedRectangle(cornerRadius: width * 0.08)
        ZStack(alignment: .topLeading) {
            outline.fill(.black.opacity(0.32))
            outline.strokeBorder(mint, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            Text("3\n♦").font(.system(size: width * 0.24, weight: .bold)).lineSpacing(-2).padding(3)
            VStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { _ in Text("♦").font(.system(size: width * 0.33)) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(mint.opacity(0.84))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Three of diamonds")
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

    var body: some View {
        let low = classic ? "the lowest trump" : "the two"
        Lesson(title: toCaptor ? "Pat takes the point." : "May keeps the point.",
               detail: toCaptor
                  ? "May plays \(low). Pat wins the trick and gets the low point."
                  : "Pat’s ace wins the trick, but May gets the low point for playing \(low).") {
            HStack(spacing: 6) {
                player("May", classic ? "plays low" : "plays 2♥", scores: !toCaptor)
                HStack(spacing: 6) {
                    paper(heart(.two), 44)
                    paper(heart(.ace), 44)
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
    private var equal: Bool { rules.flag("first_joker_high") }
    private var bid: Bool { rules.flag("must_bid_to_win") }

    var body: some View {
        if rules.hasJokers {
            RuleFolder(title: "Jokers", choices: ["Equal", "High & low"], selected: equal ? 0 : 1,
                       editable: editable) { index in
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
                       detail: "The ten of hearts sits right below the jack of hearts. Each jack stays in its own suit.") {
                    HStack(spacing: -10) {
                        ForEach(Array(WireSuit.allCases.enumerated()), id: \.offset) { i, suit in
                            let angle = Double(i) * 16 - 24
                            paper(.standard(suit: suit, rank: .ace), 52)
                                .rotationEffect(.degrees(angle))
                                .offset(y: abs(angle) * 0.55)
                        }
                    }.padding(.vertical, 16).accessibilityHidden(true)
                }
            }
        }
        RuleFolder(title: "Winning", choices: ["Bid to win", "First to \(rules.target)"],
                   selected: bid ? 0 : 1, editable: editable) { index in
            rules["must_bid_to_win"] = .bool(index == 0)
        } content: {
            ScoreExample(rules: rules)
        }
    }

    private var jokerLine: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                paper(.standard(suit: .diamonds, rank: .jack), 52)
                paper(.joker(.high), 52).offset(y: equal ? 0 : -5)
                paper(.joker(.low), 52, equal: equal)
                paper(heart(.ten), 52)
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
        let teams = rules.seats == 4 || rules.seats == 6
        let bidToWin = rules.flag("must_bid_to_win")
        let goal = rules.target
        let bid = rules.pitchPoints == 13 ? 8 : rules.pitchPoints == 10 ? 6 : 2
        let set = goal <= bid
        let oldBidder = max(0, goal - bid - 2)
        let taken = rules.pitchPoints - (set ? 0 : bid)
        let oldDefense = max(0, goal - (taken + 1) / 2)
        let defense = oldDefense + taken
        let defender = teams ? "They" : "May"
        let win = teams ? "They win!" : "May wins!"
        let playOn = teams ? "They still need to make their own bid" : "She still needs to make her own bid"
        let detail = bidToWin
            ? "\(defender) \(teams ? "pass" : "passes") \(goal) on defense. \(playOn) and finish with at least \(goal)."
            : "\(defender) \(teams ? "reach" : "reaches") \(defense) on defense. That’s enough to win, even though \(teams ? "we" : "Pat") won the bid."
        Lesson(title: bidToWin ? "Win on your own bid." : "First to \(goal) wins.", detail: detail) {
            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    score(teams ? "We" : "Pat", "Bid \(bid)", oldBidder, set ? "Set" : String(oldBidder + bid))
                    score(defender, "Defense", oldDefense, String(defense), wins: !bidToWin)
                }
                Text(bidToWin ? "past \(goal) · play on ↓" : "✓ \(win)")
                    .font(.system(size: 17, weight: .semibold, design: .serif).italic())
            }
            .foregroundStyle(Color(red: 0.13, green: 0.25, blue: 0.37))
            .padding(.top, 16).padding(.bottom, 10)
            .frame(width: 228)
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

    private func score(_ name: String, _ role: String, _ previous: Int, _ current: String, wins: Bool = false) -> some View {
        VStack(spacing: 3) {
            Text(name).fontWeight(.semibold).underline()
            Text(role).font(.system(size: 13, weight: .medium))
            Text(String(previous)).opacity(0.74).overlay {
                HandDrawnSlashShape().stroke(lineWidth: 1.5)
            }
            Text(current).fontWeight(.bold).overlay {
                if wins { HandDrawnWinnerLoopShape().stroke(lineWidth: 1.8).padding(-4) }
            }
        }
        .font(.system(size: 19, design: .serif).italic())
        .frame(width: 92)
    }
}
