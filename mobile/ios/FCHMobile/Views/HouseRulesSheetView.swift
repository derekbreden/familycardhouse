import SwiftUI
import FCHMobileCore

struct HouseRulesSheetView: View {
    enum Use {
        case inPlay, guest, host, solo, newSoloGame
        var editable: Bool { self != .inPlay && self != .guest }
        var isSolo: Bool { self == .solo || self == .newSoloGame }
    }

    let use: Use
    let onSave: ((HouseRules) async throws -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var rules: HouseRules
    @State private var expanded: Bool
    @State private var confirmDeal = false
    @State private var saving = false
    @State private var error: String?

    init(_ rules: HouseRules, use: Use, expanded: Bool = false,
         onSave: ((HouseRules) async throws -> Void)? = nil) {
        _rules = State(initialValue: rules)
        _expanded = State(initialValue: expanded)
        self.use = use
        self.onSave = onSave
    }

    private var action: String {
        if !use.editable { return "Done" }
        if saving { return "Saving…" }
        return use == .newSoloGame ? "New game" : "Save"
    }

    var body: some View {
        RoomSheet(
            title: "House Rules",
            action: action,
            canFinish: !saving,
            onFinish: finish,
            secondaryAction: use.editable ? "Cancel" : nil,
            onSecondary: { dismiss() }
        ) {
            HStack(alignment: .firstTextBaseline) {
                Text(rules.kind == .pitch ? "\(rules.pitchMode) Pitch" : rules.kind.title)
                    .font(.system(.title2, design: .serif, weight: .semibold))
                Spacer()
                if rules.seats > 0 && !use.isSolo {
                    Text("\(rules.seats) seated").font(.subheadline).foregroundStyle(Room.muted)
                }
            }
            .padding(.top, 20)
            .padding(.bottom, use == .guest ? 16 : 0)
            if use == .inPlay {
                note("In play")
            } else if use.isSolo {
                note("Solo")
            } else if use == .host {
                note("For the next game")
            }
            RoomLine()
            common
            if !(use.isSolo && rules.kind == .bridge) {
                RoomLine()
                Button {
                    expanded.toggle()
                } label: {
                    HStack {
                        Text("House variations").font(.body.weight(.semibold))
                        Spacer()
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(Room.accent)
                    .frame(minHeight: 54)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                if expanded {
                    variations
                }
            }
        }
        .disabled(saving)
        .interactiveDismissDisabled(saving)
        .confirmationDialog("Start a new \(rules.kind.shortTitle) game?",
                            isPresented: $confirmDeal, titleVisibility: .visible) {
            Button("Start new game", role: .destructive) { save() }
            Button("Keep playing", role: .cancel) {}
        } message: {
            Text("This ends the current game and clears the score.")
        }
        .alert("Couldn’t save the rules", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private func finish() {
        if !use.editable { dismiss() }
        else if use == .newSoloGame { confirmDeal = true }
        else { save() }
    }

    private func save() {
        saving = true
        Task {
            defer { saving = false }
            do {
                try await onSave?(rules)
                dismiss()
            } catch {
                self.error = "Please check your connection to the house and try again."
            }
        }
    }

    @ViewBuilder
    private var common: some View {
        switch rules.kind {
        case .pitch:
            if use.isSolo {
                RoomChoices(title: "Players", choices: [4, 5], selection: Binding(
                    get: { rules.seats },
                    set: { rules.seats = $0; rules["call_partner"] = .bool($0 == 5) }
                )) { $0 == 4 ? "4 · Partners" : "5 · Call a partner" }
                RoomLine()
            }
            number("Play to", "target_score", range: 1...999)
            RoomLine()
            options("Two of trump", "low_to_captor", [(false, "Two takes itself"), (true, "Trick winner")])
        case .tiles:
            options("Word lookup", "auto_challenge_all_words", [(true, "Every word"), (false, "On challenge")])
            if !rules.flag("auto_challenge_all_words") {
                RoomLine()
                toggle("Free challenges", "free_challenges")
                if !rules.flag("free_challenges") { note("Challenge a good word and you lose your next turn.") }
            }
        case .cribbage:
            options("Board length", "target_score", [(121, "121 holes"), (61, "61 holes")])
            RoomLine()
            options("Counting hands", "scoring_mode", [("verified_auto", "Automatic"), ("count_aloud", "Count aloud")])
            if rules["scoring_mode"] == "count_aloud" {
                note("Muggins applies. Miss a point and an opponent can claim it.")
            }
        case .bridge:
            options("Scoring", "scoring_mode", [("chicago", "Chicago"), ("rubber", "Rubber")])
        case .nerts:
            number("Nerts pile", "nerts_pile_size", range: 1...47)
            RoomLine()
            number("Play to", "target_score", range: 1...999)
        case .rollingGreen:
            number("Decks in the circle", "deck_count", range: 4...8)
            RoomLine()
            number("Cards per hand", "hand_size", range: 1...13)
        }
    }

    @ViewBuilder
    private var variations: some View {
        switch rules.kind {
        case .pitch:
            if rules.hasJokers {
                options("Jokers", "first_joker_high", [(true, "Equal"), (false, "High and low")])
                if rules.flag("first_joker_high") {
                    note("Both rank between the off-jack and ten. The first joker played beats the second in the same trick.")
                }
                if rules.canCallEqualJoker {
                    RoomLine()
                    toggle("Allow calling a Joker as partner", "allow_call_joker")
                    if rules.flag("allow_call_joker") {
                        JokerTable()
                        note("The first to play a joker joins Pat. May and Jo might race to join a strong bid or both hold back to avoid getting set.")
                    } else {
                        note("Off by default — two equal jokers do not name one partner.")
                    }
                }
                RoomLine()
            }
            toggle("Bid and make it to win", "must_bid_to_win")
            if rules.flag("must_bid_to_win") {
                note(rules.seats == 5
                    ? "You can keep scoring past \(rules.target). Only your own successful bid can win."
                    : "You can keep scoring past \(rules.target). Your side must make its bid to win.")
            }
            RoomLine()
            toggle("Offer a cut before dealing", "enable_cut_ritual")
        case .tiles:
            options("Extra Q, Z & X tiles in the bag", "extra_high_value_tiles",
                    [(0, "None"), (1, "+1 each"), (2, "+2 each")])
            if rules.count("extra_high_value_tiles") > 0 {
                TileBag(count: rules.count("extra_high_value_tiles"))
            } else {
                note("Standard 100-tile bag (one Q, one Z and one X).")
            }
            if ["extra_q", "extra_z", "extra_x"].contains(where: { rules.count($0) > 0 }) {
                note("Including the house’s other extras, \(rules.extraTiles).")
            }
            RoomLine()
            options("Score sheet", "manual_count_aloud", [(false, "Automatic"), (true, "Write by hand")])
            if rules.flag("manual_count_aloud") {
                CountAloudExample()
                note("Count the tiles out loud and write or correct any running total on the shared sheet. Leftover tiles are tallied at the end.")
            } else {
                note("The table totals each play and writes the running score on the sheet.")
            }
        case .cribbage:
            toggle("Track skunks and double skunks", "enable_skunk_tracking")
        case .bridge:
            toggle("Table-agreed takebacks", "allow_undo_agreement")
            note("All four players must agree before the last bid or play comes back.")
        case .nerts:
            number("Turn over", "flip_count", range: 1...3)
        case .rollingGreen:
            toggle("Include jokers", "include_jokers")
        }
    }

    @ViewBuilder
    private func options(_ title: String, _ key: String, _ options: [(JSONValue, String)]) -> some View {
        let names = Dictionary(uniqueKeysWithValues: options)
        let selected = rules[key]
        if use.editable {
            var choices: [JSONValue] { options.map(\.0) + (names[selected] == nil ? [selected] : []) }
            RoomChoices(title: title, choices: choices, selection: Binding(
                get: { rules[key] },
                set: { rules[key] = $0 }
            )) { value in names[value] ?? String(value.intValue ?? 0) }
        } else {
            readout(title, names[selected] ?? String(selected.intValue ?? 0))
        }
    }

    @ViewBuilder
    private func toggle(_ title: String, _ key: String) -> some View {
        if use.editable {
            RoomSwitch(title: title, isOn: Binding(
                get: { rules.flag(key) },
                set: { rules[key] = .bool($0) }
            ))
        } else {
            readout(title, rules.flag(key) ? "Yes" : "No")
        }
    }

    @ViewBuilder
    private func number(_ title: String, _ key: String, range: ClosedRange<Int>) -> some View {
        let value = rules.count(key)
        if use.editable {
            Stepper(value: Binding(
                get: { rules.count(key) },
                set: { rules[key] = .from($0) }
            ), in: min(value, range.lowerBound)...max(value, range.upperBound)) {
                HStack {
                    Text(title)
                    Spacer(minLength: 4)
                    TextField(title, value: Binding(
                        get: { rules.count(key) },
                        set: { rules[key] = .from(min(max($0, range.lowerBound), range.upperBound)) }
                    ), format: .number.grouping(.never))
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                    .textFieldStyle(.plain)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 62).frame(minHeight: 44)
                    .foregroundStyle(Room.accent).padding(.trailing, 10)
                }
            }
            .font(.body)
            .frame(minHeight: 56)
        } else {
            readout(title, String(value))
        }
    }

    private func readout(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(title).foregroundStyle(Room.muted)
            Spacer(minLength: 0)
            Text(value).fontWeight(.medium).multilineTextAlignment(.trailing)
        }
        .font(.body)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 12)
        .frame(minHeight: 52)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Room.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 5)
            .padding(.bottom, 14)
    }
}

private struct JokerTable: View {
    var body: some View {
        ZStack {
            Ellipse().fill(HousePalette.baizeCenter)
                .frame(width: 240, height: 104)
            ForEach([-1, 1], id: \.self) { side in
                PlayingCardBackView(style: .burgundy, width: 25)
                    .rotationEffect(.degrees(Double(side) * 16))
                    .offset(x: CGFloat(side) * 42, y: -50)
            }
            VStack(spacing: 3) {
                Text("Pat bids 8").font(.system(size: 14, weight: .medium))
                Text("“I call a joker.”").font(.system(size: 17, weight: .semibold, design: .serif))
            }
            .foregroundStyle(HousePalette.textPrimary)
            ForEach([-1, 1], id: \.self) { side in
                PlayingCardView(card: .highJoker, prefs: .default, size: .crest, explicitWidth: 44)
                    .rotationEffect(.degrees(Double(side) * 14))
                    .offset(x: CGFloat(side) * 94, y: -21)
                Text(side < 0 ? "May" : "Jo")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(HousePalette.textPrimary)
                    .offset(x: CGFloat(side) * 78, y: 23)
            }
            HStack(spacing: -9) {
                ForEach(0...2, id: \.self) { index in
                    PlayingCardBackView(style: .burgundy, width: 21)
                        .rotationEffect(.degrees(Double(index - 1) * 10))
                }
            }
            .offset(y: 46)
        }
        .frame(maxWidth: .infinity, minHeight: 160)
        .accessibilityHidden(true)
    }
}

struct WoodenLetter: View {
    let letter: String
    let points: Int
    let side: CGFloat

    init(_ letter: String, _ points: Int, side: CGFloat = 40) {
        self.letter = letter
        self.points = points
        self.side = side
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.12)
        shape.fill(LinearGradient(colors: [Color(red: 1, green: 0.93, blue: 0.78),
                                         Color(red: 0.89, green: 0.76, blue: 0.54)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(shape.strokeBorder(Color.white.opacity(0.52), lineWidth: 1))
            .background(shape.fill(HousePalette.walnutLight).offset(y: 2))
            .overlay {
                Text(letter).font(.system(size: side * 0.56, weight: .semibold))
                    .offset(x: -side * 0.06, y: -side * 0.03)
            }
            .overlay(alignment: .bottomTrailing) {
                Text("\(points)").font(.system(size: side * 0.27, weight: .bold))
                    .padding(.trailing, 3).padding(.bottom, 2)
            }
            .foregroundStyle(HousePalette.cardInk)
            .frame(width: side, height: side)
            .shadow(color: .black.opacity(0.16), radius: 2, y: 3)
    }
}

private struct TileBag: View {
    let count: Int
    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                ForEach(0...min(1, max(0, count - 1)), id: \.self) { index in
                    HStack(spacing: 9) {
                        WoodenLetter("Q", 10, side: 36).rotationEffect(.degrees(-12)).offset(y: 30)
                        WoodenLetter("Z", 10, side: 36).rotationEffect(.degrees(8)).offset(y: 5)
                        WoodenLetter("X", 8, side: 36).rotationEffect(.degrees(-6)).offset(y: -19)
                    }
                    .offset(x: index == 0 ? 0 : -11, y: index == 0 ? -9 : 36)
                }
            }
            .opacity(count == 0 ? 0.78 : 1)
            .padding(.trailing, count > 0 ? 2 : 16)
            Canvas { ctx, size in
                var bag = Path()
                bag.move(to: CGPoint(x: 22, y: 27))
                bag.addCurve(to: CGPoint(x: 73, y: 27), control1: CGPoint(x: -35, y: 112), control2: CGPoint(x: 137, y: 102))
                bag.addLine(to: CGPoint(x: 81, y: 9))
                bag.addQuadCurve(to: CGPoint(x: 16, y: 12), control: CGPoint(x: 53, y: 24))
                bag.closeSubpath()
                ctx.fill(bag, with: .linearGradient(Gradient(colors: [HousePalette.baizeGlow, HousePalette.baizeMid]),
                                                  startPoint: CGPoint(x: 10, y: 20), endPoint: CGPoint(x: 86, y: 80)))
                ctx.stroke(bag, with: .color(Room.muted), lineWidth: 1)
                ctx.fill(Path(ellipseIn: CGRect(x: 16, y: 6, width: 65, height: 10)), with: .color(HousePalette.well))
                var cord = Path()
                cord.move(to: CGPoint(x: 20, y: 26))
                cord.addCurve(to: CGPoint(x: 77, y: 24), control1: CGPoint(x: 28, y: 31), control2: CGPoint(x: 66, y: 31))
                cord.addCurve(to: CGPoint(x: 91, y: 46), control1: CGPoint(x: 94, y: 11), control2: CGPoint(x: 87, y: 26))
                ctx.stroke(cord, with: .color(HousePalette.dealerDiscBorder), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
            .frame(width: 100, height: 96)
        }
        .frame(maxWidth: .infinity, minHeight: 138)
        .accessibilityHidden(true)
    }
}

private struct CountAloudExample: View {
    var body: some View {
        HStack(spacing: 22) {
            HStack(spacing: 3) {
                WoodenLetter("Z", 10, side: 36)
                WoodenLetter("I", 1, side: 36)
                WoodenLetter("P", 3, side: 36)
                    .overlay(alignment: .top) {
                        Text("3W").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(HousePalette.backBurgundy, in: RoundedRectangle(cornerRadius: 4))
                            .offset(y: -16)
                    }
            }
            HStack(spacing: 16) {
                VStack {
                    Text("Jo").underline()
                    Text("76").overlay {
                        HandDrawnSlashShape().stroke(ScorePadPalette.inkPrimary, lineWidth: 1.6)
                    }
                    Text("118")
                }
                VStack {
                    Text("May").underline()
                    Text("89")
                    Text(" ").hidden()
                }
            }
            .font(.system(size: 17, weight: .medium, design: .serif))
            .foregroundStyle(ScorePadPalette.inkPrimary)
            .padding(14)
            .background(HousePalette.cardIvory)
            .rotationEffect(.degrees(4))
            .shadow(color: .black.opacity(0.18), radius: 3, y: 2)
        }
        .frame(maxWidth: .infinity, minHeight: 126)
        .accessibilityHidden(true)
    }
}
