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
                HStack(spacing: 14) {
                    GameMiniature(rules: rules, cardWidth: 24, prefs: personalPrefs ?? .default)
                        .frame(width: 64, height: 50)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(rules.kind.title)
                            .font(.system(.title2, design: .serif, weight: .semibold))
                            .foregroundStyle(Room.ink)
                        let context: String? = if use == .inPlay {
                            rules.seats > 0 ? "In play · \(rules.seats) seated" : "In play"
                        } else if use.isSolo {
                            "Solo"
                        } else if rules.seats > 0 {
                            "\(rules.seats) seated"
                        } else {
                            nil
                        }
                        if let context {
                            Text(context)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Room.muted)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(Room.well, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(Room.rule, lineWidth: 1)
                        .allowsHitTesting(false)
                }
                .padding(.top, 14)
                .padding(.bottom, 10)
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
            CribbageBoardExample(target: rules.count("target_score"))
            RoomLine()
            options("Counting hands", "scoring_mode", [("verified_auto", "Automatic"), ("count_aloud", "Count aloud")])
            CribbageScoringExample(countAloud: rules["scoring_mode"] == "count_aloud", prefs: personalPrefs ?? .default)
        case .bridge:
            options("Scoring", "scoring_mode", [("chicago", "Chicago"), ("rubber", "Rubber")])
            BridgeScoringExample(rubber: rules["scoring_mode"] == "rubber")
        case .nerts:
            number("Nerts pile", "nerts_pile_size", range: 1...47)
            NertsPileExample(pileSize: rules.count("nerts_pile_size"), prefs: personalPrefs ?? .default)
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
            NertsFlipExample(flipCount: rules.count("flip_count"), prefs: personalPrefs ?? .default)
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

private struct CribbageBoardExample: View {
    let target: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isFullBoard: Bool { target > 61 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Canvas { ctx, size in
                let w = size.width
                let h = size.height
                let boardRect = CGRect(x: 4, y: 12, width: w - 8, height: h - 20)
                let lipRect = boardRect.offsetBy(dx: 0, dy: 4)
                ctx.fill(Path(roundedRect: lipRect, cornerRadius: 10), with: .color(HousePalette.walnutLight))
                ctx.fill(Path(roundedRect: boardRect, cornerRadius: 10), with: .color(Color(red: 0.93, green: 0.75, blue: 0.48)))
                ctx.stroke(Path(roundedRect: boardRect, cornerRadius: 10), with: .color(HousePalette.walnutLight.opacity(0.6)), lineWidth: 1)

                let midY = boardRect.midY
                let innerLeft = boardRect.minX + 14
                let innerRight = boardRect.maxX - 18
                let streetLen = innerRight - innerLeft

                // Center divider between Out (1-60) and Back (61-120)
                var centerLine = Path()
                centerLine.move(to: CGPoint(x: innerLeft - 4, y: midY))
                centerLine.addLine(to: CGPoint(x: innerRight + 4, y: midY))
                ctx.stroke(centerLine, with: .color(HousePalette.walnutGroove.opacity(0.32)), lineWidth: 1)

                // Top street (1-60) — always active
                let topY1 = boardRect.minY + 13
                let topY2 = boardRect.minY + 23
                for i in 0..<15 {
                    let frac = CGFloat(i) / 14.0
                    let x = innerLeft + frac * (streetLen - 16)
                    for y in [topY1, topY2] {
                        ctx.fill(Path(ellipseIn: CGRect(x: x - 2.3, y: y - 2.3, width: 4.6, height: 4.6)),
                                 with: .color(HousePalette.walnutGroove.opacity(0.85)))
                    }
                }

                // Bottom street (61-120) — solid on 121-hole board, muted on 61-hole sprint
                let botY1 = midY + 10
                let botY2 = midY + 20
                let backAlpha: Double = isFullBoard ? 0.85 : 0.20
                for i in 0..<15 {
                    let frac = CGFloat(i) / 14.0
                    let x = innerLeft + frac * (streetLen - 16)
                    for y in [botY1, botY2] {
                        ctx.fill(Path(ellipseIn: CGRect(x: x - 2.3, y: y - 2.3, width: 4.6, height: 4.6)),
                                 with: .color(HousePalette.walnutGroove.opacity(backAlpha)))
                    }
                }

                // Skunk line at 90 (midway on bottom return street) when 121-hole board
                if isFullBoard {
                    let skunkX = innerLeft + (streetLen - 16) * 0.5
                    var skunk = Path()
                    skunk.move(to: CGPoint(x: skunkX, y: midY + 3))
                    skunk.addLine(to: CGPoint(x: skunkX, y: boardRect.maxY - 4))
                    ctx.stroke(skunk, with: .color(HousePalette.brandCrimson.opacity(0.85)),
                               style: StrokeStyle(lineWidth: 2, dash: [3, 2]))
                }

                // Finish peg hole (121 at start-end or 61 at far turn)
                let finishPt = isFullBoard
                    ? CGPoint(x: innerLeft - 4, y: midY)
                    : CGPoint(x: innerRight - 4, y: (topY1 + topY2) / 2)
                ctx.fill(Path(ellipseIn: CGRect(x: finishPt.x - 4, y: finishPt.y - 4, width: 8, height: 8)),
                         with: .color(HousePalette.brandFelt))
                ctx.stroke(Path(ellipseIn: CGRect(x: finishPt.x - 4, y: finishPt.y - 4, width: 8, height: 8)),
                           with: .color(HousePalette.brandPlayGold), lineWidth: 1.5)

                // Standing pegs
                let bluePegX = innerLeft + (streetLen - 16) * (isFullBoard ? 0.72 : 0.64)
                let redPegX = innerLeft + (streetLen - 16) * (isFullBoard ? 0.36 : 0.42)
                let pegs: [(CGFloat, CGFloat, Color)] = [
                    (bluePegX, isFullBoard ? botY1 : topY1, HousePalette.backMidnight),
                    (redPegX, isFullBoard ? botY2 : topY2, HousePalette.brandCrimson),
                ]
                for (px, py, col) in pegs {
                    ctx.fill(Path(roundedRect: CGRect(x: px - 3.5, y: py - 18, width: 7, height: 19), cornerRadius: 3), with: .color(col))
                    ctx.fill(Path(CGRect(x: px - 1.8, y: py - 15, width: 1.4, height: 12)), with: .color(.white.opacity(0.55)))
                }
            }
            .frame(height: 82)
            .accessibilityHidden(true)

            Text(isFullBoard
                 ? "Full two-lap board (1–121) with the skunk line at 90."
                 : "Half-board game (1–61). One lap around the street wins.")
                .font(.subheadline)
                .foregroundStyle(Room.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Room.well, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Room.rule, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .padding(.top, 4)
        .padding(.bottom, 14)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: target)
    }
}

private struct CribbageScoringExample: View {
    let countAloud: Bool
    let prefs: PersonalPrefs
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var displayPrefs: PersonalPrefs {
        var copy = prefs
        copy.handedness = .right
        return copy
    }

    private static let sampleCards: [WireCard] = [
        WireCard(id: 921, face: .standard(suit: .hearts, rank: .five)),
        WireCard(id: 922, face: .standard(suit: .clubs, rank: .five)),
        WireCard(id: 923, face: .standard(suit: .spades, rank: .ten)),
        WireCard(id: 924, face: .standard(suit: .diamonds, rank: .two)),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                HStack(spacing: -14) {
                    ForEach(Self.sampleCards, id: \.id) { card in
                        PitchPaper(card: card, prefs: displayPrefs, equalJokers: true, width: 38, onTable: true)
                    }
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    if countAloud {
                        HStack(spacing: 6) {
                            Text("Say 4")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Room.ink)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Room.sheet, in: Capsule())
                                .overlay(Capsule().strokeBorder(Room.rule, lineWidth: 1))
                            Text("+2 Muggins")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(HousePalette.brandCreamText)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(HousePalette.brandCrimson, in: Capsule())
                        }
                        Text("15 for 4 · pair for 2 (6 total)")
                            .font(.caption)
                            .foregroundStyle(Room.muted)
                    } else {
                        Text("Table counts 6")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Room.onAccent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Room.accent, in: Capsule())
                        Text("15 for 4 · pair for 2")
                            .font(.caption)
                            .foregroundStyle(Room.muted)
                    }
                }
                Spacer(minLength: 0)
            }

            Text(countAloud
                 ? "Muggins applies. Claim your total out loud — miss points and an opponent can peg them."
                 : "Every fifteen, pair, run, flush, and nobs is tallied automatically at the show.")
                .font(.subheadline)
                .foregroundStyle(Room.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Room.well, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Room.rule, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .padding(.top, 4)
        .padding(.bottom, 14)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: countAloud)
    }
}

private struct BridgeScoringExample: View {
    let rubber: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            // Miniature warm paper score pad (matching Pitch & Tiles paper-pad craft)
            VStack(spacing: 0) {
                if rubber {
                    HStack(spacing: 0) {
                        Text("We").frame(maxWidth: .infinity)
                        Text("They").frame(maxWidth: .infinity)
                    }
                    .font(.system(size: 13, weight: .bold, design: .serif))
                    .foregroundStyle(ScorePadPalette.inkPrimary)
                    .padding(.bottom, 3)

                    HStack(spacing: 0) {
                        Text("700").frame(maxWidth: .infinity)
                        Text("50").frame(maxWidth: .infinity)
                    }
                    .font(.system(size: 12, weight: .medium, design: .serif))
                    .foregroundStyle(ScorePadPalette.inkPrimary.opacity(0.82))
                    .padding(.vertical, 4)
                    .overlay(alignment: .center) {
                        Rectangle().fill(ScorePadPalette.inkPrimary.opacity(0.45)).frame(width: 1)
                    }

                    Rectangle().fill(ScorePadPalette.inkPrimary).frame(height: 1.4)

                    HStack(spacing: 0) {
                        VStack(spacing: 2) {
                            Text("120")
                            Rectangle().fill(ScorePadPalette.inkPrimary.opacity(0.65)).frame(height: 1)
                            Text("100")
                        }
                        .frame(maxWidth: .infinity)
                        VStack(spacing: 2) {
                            Text("60")
                            Rectangle().fill(.clear).frame(height: 1)
                            Text(" ")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .font(.system(size: 12, weight: .semibold, design: .serif))
                    .foregroundStyle(ScorePadPalette.inkPrimary)
                    .padding(.top, 4)
                    .overlay(alignment: .center) {
                        Rectangle().fill(ScorePadPalette.inkPrimary.opacity(0.45)).frame(width: 1)
                    }
                } else {
                    HStack {
                        Text("4-Deal Chicago")
                            .font(.system(size: 11, weight: .bold, design: .serif))
                            .foregroundStyle(ScorePadPalette.inkPrimary)
                        Spacer(minLength: 2)
                    }
                    .padding(.bottom, 4)
                    ForEach(Array(["1 · None", "2 · N–S", "3 · E–W", "4 · All"].enumerated()), id: \.offset) { idx, row in
                        HStack {
                            Text(row)
                            Spacer(minLength: 4)
                            Text(["+110", "+420", "−100", "+620"][idx])
                                .fontWeight(.semibold)
                        }
                        .font(.system(size: 10.5, weight: .medium, design: .serif))
                        .foregroundStyle(ScorePadPalette.inkPrimary)
                        .padding(.vertical, 1.5)
                    }
                }
            }
            .padding(10)
            .frame(width: 118)
            .background(HousePalette.cardIvory, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color(red: 0.83, green: 0.79, blue: 0.70), lineWidth: 1)
            }
            .rotationEffect(.degrees(rubber ? -2 : 2))
            .shadow(color: .black.opacity(0.16), radius: 3, y: 2)
            .accessibilityHidden(true)

            Text(rubber
                 ? "First side to two 100-point games below the line wins the rubber (+500 or +700 bonus above)."
                 : "Four deals with fixed vulnerability (None, N–S, E–W, All). Highest total after four hands wins.")
                .font(.subheadline)
                .foregroundStyle(Room.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Room.well, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Room.rule, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .padding(.top, 4)
        .padding(.bottom, 14)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: rubber)
    }
}

private struct NertsPileExample: View {
    let pileSize: Int
    let prefs: PersonalPrefs

    private var displayPrefs: PersonalPrefs {
        var copy = prefs
        copy.handedness = .right
        return copy
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            ZStack(alignment: .topTrailing) {
                ZStack {
                    CardBackView(nerts: CardBackView.nertsDecks[0], width: 44)
                        .offset(x: -5, y: 5)
                    CardBackView(nerts: CardBackView.nertsDecks[0], width: 44)
                        .offset(x: -2.5, y: 2.5)
                    PitchPaper(
                        card: WireCard(id: 941, face: .standard(suit: .hearts, rank: .seven)),
                        prefs: displayPrefs,
                        equalJokers: true,
                        width: 44,
                        onTable: true
                    )
                }
                .padding(.top, 6)
                .padding(.trailing, 8)

                Text("\(pileSize)")
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(HousePalette.brandInk)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(HousePalette.brandPlayGold, in: Capsule())
                    .overlay(Capsule().strokeBorder(HousePalette.brandPlayGoldEdge, lineWidth: 1))
            }
            .frame(width: 68, height: 74)
            .accessibilityHidden(true)

            Text("Clear all \(pileSize) \(pileSize == 1 ? "card" : "cards") from your Nerts pile and call Nerts. Each card still left costs −2.")
                .font(.subheadline)
                .foregroundStyle(Room.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Room.well, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Room.rule, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .padding(.top, 4)
        .padding(.bottom, 14)
    }
}

private struct NertsFlipExample: View {
    let flipCount: Int
    let prefs: PersonalPrefs
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var displayPrefs: PersonalPrefs {
        var copy = prefs
        copy.handedness = .right
        return copy
    }

    private static let wasteCards: [WireCard] = [
        WireCard(id: 951, face: .standard(suit: .clubs, rank: .four)),
        WireCard(id: 952, face: .standard(suit: .diamonds, rank: .nine)),
        WireCard(id: 953, face: .standard(suit: .spades, rank: .queen)),
    ]

    var body: some View {
        let shown = Array(Self.wasteCards.suffix(max(1, min(3, flipCount))))
        HStack(alignment: .center, spacing: 14) {
            HStack(spacing: 10) {
                CardBackView(nerts: CardBackView.nertsDecks[1], width: 38)
                ZStack(alignment: .leading) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { idx, card in
                        let isTop = idx == shown.count - 1
                        PitchPaper(card: card, prefs: displayPrefs, equalJokers: true, width: 38, onTable: true)
                            .opacity(isTop ? 1 : 0.84)
                            .offset(x: CGFloat(idx) * 15)
                            .zIndex(Double(idx))
                    }
                }
                .frame(width: 38 + CGFloat(max(0, shown.count - 1)) * 15, height: 54, alignment: .leading)
            }
            .accessibilityHidden(true)

            Text(flipCount == 1
                 ? "Turn 1 card at a time from your stock — every card shows on top."
                 : "Turn \(flipCount) at a time from your stock — only the top card can play.")
                .font(.subheadline)
                .foregroundStyle(Room.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Room.well, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Room.rule, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .padding(.top, 4)
        .padding(.bottom, 14)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: flipCount)
    }
}
