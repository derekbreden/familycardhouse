import SwiftUI
import FCHMobileCore

struct HouseRulesSheetView: View {
    enum Use {
        case inPlay, guest, host, solo
        var editable: Bool { self != .inPlay && self != .guest }
        var isSolo: Bool { self == .solo }
    }

    let use: Use
    let onSave: ((HouseRules) async throws -> Void)?
    private let original: HouseRules
    private let exampleTrump: WireSuit?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.personalPrefs) private var personalPrefs
    @State private var rules: HouseRules
    @State private var expanded: Bool
    @State private var invalidTarget = false
    @State private var saving = false
    @State private var error: String?
    @State private var focusDismissTrigger = 0
    @FocusState private var focusedNumberKey: String?

    init(_ rules: HouseRules, use: Use, trump: WireSuit? = nil, expanded: Bool = false,
         onSave: ((HouseRules) async throws -> Void)? = nil) {
        _rules = State(initialValue: rules)
        _expanded = State(initialValue: expanded)
        self.original = rules
        self.use = use
        self.exampleTrump = use == .inPlay ? trump : .hearts
        self.onSave = onSave
    }

    private var editing: Bool {
        use.editable && (invalidTarget || rules != original)
    }

    private var subtitle: String? {
        guard rules.kind == .pitch else { return nil }
        let context = switch use {
        case .guest: "\(rules.seats) seated"
        case .host: "Before the deal"
        case .inPlay: "In play"
        case .solo: "Solo"
        }
        return "\(rules.pitchMode) Pitch · \(context)"
    }

    private var action: String {
        if !editing { return "Done" }
        if saving { return "Saving…" }
        return "Save"
    }

    var body: some View {
        RoomSheet(
            title: "House Rules",
            subtitle: subtitle,
            action: action,
            canFinish: !saving && !invalidTarget,
            onFinish: finish,
            secondaryAction: editing ? "Cancel" : nil,
            onSecondary: {
                focusedNumberKey = nil
                focusDismissTrigger += 1
                dismiss()
            }
        ) {
            if rules.kind != .pitch {
                HStack(alignment: .firstTextBaseline) {
                    Text(rules.kind.title)
                        .font(.system(.title2, design: .serif, weight: .semibold))
                    Spacer()
                    if rules.seats > 0 && !use.isSolo {
                        Text("\(rules.seats) seated").font(.subheadline).foregroundStyle(Room.muted)
                    }
                }
                .padding(.top, 20)
                .padding(.bottom, use == .guest ? 16 : 0)
                if use == .inPlay { note("In play") }
                else if use.isSolo { note("Solo") }
                RoomLine()
            } else if rules.seats > 0 && !use.isSolo && use != .guest {
                note("\(rules.seats) seated")
            }
            common
            if !(use.isSolo && rules.kind == .bridge) {
                RoomLine()
                Button {
                    HouseHaptics.selection()
                    focusedNumberKey = nil
                    focusDismissTrigger += 1
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        expanded.toggle()
                    }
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
                .buttonStyle(RoomRowPressStyle())
                .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                if expanded {
                    variations
                }
            }
        }
        #if os(iOS)
        .modifier(NumberPadDoneToolbar(enabled: rules.kind == .nerts || rules.kind == .rollingGreen,
                                       isFocused: focusedNumberKey != nil) {
            focusedNumberKey = nil
        })
        #endif
        .disabled(saving)
        .interactiveDismissDisabled(saving)
        .alert("Couldn’t save the rules", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private func finish() {
        focusedNumberKey = nil
        focusDismissTrigger += 1
        if !editing { dismiss() }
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
                RoomChoices(title: "Players", choices: [4, 5, 6], selection: Binding(
                    get: { rules.seats },
                    set: {
                        focusDismissTrigger += 1
                        rules.choosePitchSeats($0)
                    }
                )) { count in
                    switch count {
                    case 4: "4 · Partners"
                    case 6: "6 · Teams"
                    default: "5 · Call a partner"
                    }
                }
                RoomLine()
            }
            PitchRulesView(rules: $rules, editable: use.editable, invalidTarget: $invalidTarget,
                           trump: exampleTrump, dismissFocusTrigger: focusDismissTrigger)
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
            number("Decks in the ring", "deck_count", range: 4...8)
            RoomLine()
            options("After you knock", "draw_on_knock", [(false, "You’re done"), (true, "Draw and discard")])
            RollingGreenKnockExample(drawOnKnock: rules.flag("draw_on_knock"), prefs: personalPrefs ?? .default)
        }
    }

    @ViewBuilder
    private var variations: some View {
        switch rules.kind {
        case .pitch:
            PitchVariationsView(rules: $rules, editable: use.editable, suit: exampleTrump ?? .hearts,
                                onInteraction: { focusDismissTrigger += 1 })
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
            note("Jokers are always wild alongside the round’s rank.")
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
        let lower = min(value, range.lowerBound)
        let upper = max(value, range.upperBound)
        if use.editable {
            HStack(spacing: 10) {
                Text(title)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                TextField(title, value: Binding(
                    get: { rules.count(key) },
                    set: { rules[key] = .from(min(max($0, range.lowerBound), range.upperBound)) }
                ), format: .number.grouping(.never))
                .focused($focusedNumberKey, equals: key)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .textFieldStyle(.plain)
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .foregroundStyle(Room.accent)
                .padding(.horizontal, 10)
                .frame(width: 66, height: 44)
                .background(Room.ground.opacity(0.65), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(focusedNumberKey == key ? Room.accent : Room.rule, lineWidth: focusedNumberKey == key ? 2 : 1)
                )

                HStack(spacing: 6) {
                    Button {
                        focusedNumberKey = nil
                        HouseHaptics.selection()
                        rules[key] = .from(max(lower, rules.count(key) - 1))
                    } label: {
                        Image(systemName: "minus")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Room.accent)
                            .frame(width: 44, height: 44)
                            .background(Room.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(RoomChoicePressStyle(cornerRadius: 10))
                    .disabled(value <= lower)
                    .accessibilityLabel("Decrease \(title)")

                    Button {
                        focusedNumberKey = nil
                        HouseHaptics.selection()
                        rules[key] = .from(min(upper, rules.count(key) + 1))
                    } label: {
                        Image(systemName: "plus")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Room.accent)
                            .frame(width: 44, height: 44)
                            .background(Room.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(RoomChoicePressStyle(cornerRadius: 10))
                    .disabled(value >= upper)
                    .accessibilityLabel("Increase \(title)")
                }
            }
            .padding(.vertical, 6)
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

#if os(iOS)
private struct NumberPadDoneToolbar: ViewModifier {
    let enabled: Bool
    let isFocused: Bool
    let dismissKeyboard: () -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    if isFocused {
                        Spacer()
                        Button("Done", action: dismissKeyboard)
                    }
                }
            }
        } else {
            content
        }
    }
}
#endif

struct WoodenLetter: View {
    let letter: String
    let points: Int
    let side: CGFloat
    let isBlank: Bool

    init(_ letter: String, _ points: Int, side: CGFloat = 40, isBlank: Bool = false) {
        self.letter = letter
        self.points = points
        self.side = side
        self.isBlank = isBlank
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
                    .foregroundStyle(isBlank ? HousePalette.cardCrimson : HousePalette.cardInk)
                    .offset(x: isBlank ? 0 : -side * 0.06, y: -side * 0.03)
            }
            .overlay(alignment: .bottomTrailing) {
                if !isBlank && points > 0 {
                    Text("\(points)").font(.system(size: side * 0.27, weight: .bold))
                        .foregroundStyle(HousePalette.cardInk)
                        .padding(.trailing, 3).padding(.bottom, 2)
                }
            }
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

private struct RollingGreenKnockExample: View {
    let drawOnKnock: Bool
    let prefs: PersonalPrefs
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var displayPrefs: PersonalPrefs {
        var copy = prefs
        copy.handedness = .right
        return copy
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            ZStack(alignment: .topLeading) {
                PitchPaper(
                    card: WireCard(id: 901, face: .standard(suit: .hearts, rank: .nine)),
                    prefs: displayPrefs,
                    equalJokers: true,
                    width: 48,
                    onTable: true
                )
                .rotationEffect(.degrees(-5))
                .offset(x: 2, y: 2)

                if drawOnKnock {
                    PitchPaper(
                        card: WireCard(id: 902, face: .standard(suit: .spades, rank: .four)),
                        prefs: displayPrefs,
                        equalJokers: true,
                        width: 48,
                        onTable: true
                    )
                    .rotationEffect(.degrees(5))
                    .offset(x: 23, y: 2)
                    .transition(.opacity.combined(with: .offset(x: 6, y: -4)))
                }
            }
            .frame(width: 74, height: 76, alignment: .topLeading)
            .accessibilityHidden(true)

            Text(
                drawOnKnock
                    ? "May knocks, draws a four and discards it. You can take the four."
                    : "May knocks and leaves the nine on top. You can take the nine."
            )
            .font(.subheadline)
            .foregroundStyle(Room.muted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 6)
        .padding(.bottom, 16)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: drawOnKnock)
    }
}
