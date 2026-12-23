import SwiftUI
import FCHMobileCore

/// The header and commit always fit. Only the cards may scroll at an unusually short window height.
struct PitchCallLayout {
    let width: CGFloat
    let columns: Int
    let rows: Int
    let gap: CGFloat
    let tile: CGFloat
    let height: CGFloat
    var cellWidth: CGFloat { (width - CGFloat(columns - 1) * gap) / CGFloat(columns) }
    var cardArea: CGFloat { CGFloat(rows) * tile + CGFloat(rows - 1) * gap }
    let inlineAction: Bool
    private let fixed: CGFloat
    var gridHeight: CGFloat { min(cardArea, max(0, height - fixed)) }

    init(width: CGFloat, available: CGFloat, options: Int?) {
        self.width = min(width, 526)
        // Let the action share the header before a third row of calls would scroll.
        let narrowGrid = width < 340 && (options ?? 0) + 2 > 2 * Int((self.width + 4) / 44)
        inlineAction = (width >= 348 && available < 201)
            || (width >= 300 && narrowGrid && available < 104 + 3 * 42 + 2 * 4)
        fixed = inlineAction ? 46 + 6 : 44 + 4 + 10 + 46
        let space: CGFloat = inlineAction ? 3 : width >= 450 ? 7 : 4
        gap = space
        if let options {
            let slots = options + 2
            let preferred: CGFloat = inlineAction || width < 340 ? 40 : 44
            let capacity = max(4, Int((self.width + space) / (preferred + space)))
            let lines = max(2, (slots + capacity - 1) / capacity)
            rows = lines
            columns = (slots + lines - 1) / lines
        } else {
            rows = 1
            columns = 4
        }
        let gaps = CGFloat(rows - 1) * space
        let ideal: CGFloat = options == nil ? 70 : width >= 450 ? 66 : 55
        let minTile: CGFloat = options == nil ? 44 : 42
        tile = min(ideal, max(minTile, floor((available - fixed - gaps) / CGFloat(rows))))
        height = min(available, fixed + tile * CGFloat(rows) + gaps)
    }
}

struct PitchCallChoice: Identifiable {
    let id: String
    let rank: String
    let suit: WireSuit?
    let label: String
    let spoken: String
}

struct PitchCall: View {
    let layout: PitchCallLayout
    let bid: String
    let options: [PitchCallChoice]?
    let needsCall: Bool
    let fourColor: Bool
    let busy: Bool
    @Binding var trump: WireSuit?
    @Binding var calling: Bool
    @Binding var selected: String?
    let commit: (WireSuit, String?) -> Void

    private let blue = Color(red: 0.055, green: 0.35, blue: 0.77)
    private let stock = Color(red: 1, green: 0.987, blue: 0.945)
    private var picked: PitchCallChoice? { options?.first { $0.id == selected } }
    private var alone: Bool { selected == "alone" }
    private var canConfirm: Bool { trump != nil && (options == nil || alone || picked != nil) }
    private var actionTitle: String {
        if options != nil {
            if alone { return "Play alone" }
            if let picked { return "Call \(picked.label)" }
            return "Call a card"
        }
        if needsCall { return "Choose a card" }
        return trump.map { "Make \($0.playingSuit.spokenName.lowercased()) trump" } ?? "Choose trump"
    }

    var body: some View {
        VStack(spacing: 0) {
            if layout.inlineAction {
                selections.frame(height: layout.gridHeight)
                HStack(spacing: 9) {
                    header
                    confirm.frame(width: min(155, layout.width * 0.32))
                }
                .padding(.top, 6)
            } else {
                header
                selections.frame(height: layout.gridHeight).padding(.top, 4)
                confirm.padding(.top, 10)
            }
        }
        .frame(width: layout.width, height: layout.height)
        .disabled(busy)
    }

    private var confirm: some View {
        let fontSize: CGFloat = layout.inlineAction ? 16 : 19
        return Button(action: accept) {
            Group {
                if options != nil, !alone, let picked, let suit = picked.suit {
                    CardActionLabel(
                        verb: "Call",
                        rank: picked.rank,
                        suit: suit.playingSuit,
                        fontSize: fontSize,
                        weight: .bold,
                        verbColor: .white
                    )
                } else {
                    Text(actionTitle)
                        .font(.system(size: fontSize, weight: .bold))
                        .foregroundStyle(Color.white)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.76)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(canConfirm ? blue : Color.white.opacity(0.22), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(TableControlButtonStyle(cornerRadius: 8))
        .accessibilityLabel(picked.map { "Call \($0.spoken)" } ?? actionTitle)
        .disabled(!canConfirm)
    }

    private var header: some View {
        let compact = layout.inlineAction || layout.width < 345
        let turn = layout.inlineAction && layout.width < 348
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 1))
            : AnyLayout(HStackLayout(spacing: compact ? 6 : 12))
        return HStack(spacing: compact ? 6 : 12) {
            turn {
                PitchTurn(label: options == nil ? "Your trump" : "Your call", size: compact ? 15 : layout.width >= 450 ? 19 : 17)
                    .layoutPriority(1)
                Text(bid)
                    .foregroundStyle(HousePalette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            if let trump, options != nil {
                Button {
                    HouseHaptics.light()
                    selected = nil
                    calling = false
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: trump.playingSuit.sfSymbolName)
                            .foregroundStyle(trump.feltTint(highContrast: fourColor))
                        if !layout.inlineAction || layout.width >= 443 {
                            Text(trump.playingSuit.spokenName.capitalized).fontWeight(.semibold)
                        }
                        Text("Change").underline().padding(.leading, 3)
                            .foregroundStyle(HousePalette.textSecondary)
                    }
                    .padding(.horizontal, 6)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .lineLimit(1).minimumScaleFactor(0.8)
                }
                .buttonStyle(TableControlButtonStyle(cornerRadius: 8))
                .accessibilityLabel("Change trump, currently \(trump.playingSuit.spokenName)")
            }
        }
        .font(.system(size: compact ? 14 : 16, weight: .medium))
        .foregroundStyle(stock)
        .frame(height: 44)
    }

    @ViewBuilder private var selections: some View {
        if let options {
            if layout.cardArea > layout.gridHeight {
                ScrollView { cardRows(options) }.scrollIndicators(.visible)
            } else {
                cardRows(options)
            }
        } else {
            HStack(spacing: layout.gap) {
                ForEach(WireSuit.allCases, id: \.self) { suit in
                    let title = suit.playingSuit.spokenName.capitalized
                    choice(width: layout.cellWidth, isPicked: trump == suit, label: title, select: {
                        trump = suit
                        selected = nil
                    }) {
                        VStack(spacing: 2) {
                            Image(systemName: suit.playingSuit.sfSymbolName)
                                .font(.system(size: min(27, layout.tile * 0.39), weight: .semibold))
                            Text(title).font(.system(size: 15, weight: .semibold))
                                .lineLimit(1).minimumScaleFactor(0.78)
                        }
                        .foregroundStyle(ink(suit))
                    }
                }
            }
        }
    }

    private func ink(_ suit: WireSuit) -> Color {
        if fourColor && suit == .clubs { return Color(red: 0.08, green: 0.42, blue: 0.24) }
        if fourColor && suit == .diamonds { return Color(red: 0.10, green: 0.33, blue: 0.65) }
        return suit.isRed ? Color(red: 0.68, green: 0.09, blue: 0.16) : Color(red: 0.09, green: 0.13, blue: 0.15)
    }

    private func cardRows(_ cards: [PitchCallChoice]) -> some View {
        VStack(spacing: layout.gap) {
            ForEach(0..<layout.rows, id: \.self) { i in
                let start = min(i * layout.columns, cards.count)
                let end = min(start + layout.columns, cards.count)
                HStack(spacing: layout.gap) {
                    ForEach(cards[start..<end]) { card in
                        choice(width: layout.cellWidth, isPicked: selected == card.id, label: card.spoken, select: {
                            selected = card.id
                        }) {
                            miniCard(card)
                        }
                    }
                    if i == layout.rows - 1 {
                        let remaining = CGFloat(layout.columns - (end - start))
                        choice(width: remaining * layout.cellWidth + (remaining - 1) * layout.gap,
                               isPicked: alone, label: "Alone", outline: true, select: { selected = "alone" }) {
                            Text("Alone")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(alone ? Color.black : stock)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func miniCard(_ card: PitchCallChoice) -> some View {
        let compact = layout.tile < 43
        if let suit = card.suit {
            let size = compact ? min(17, layout.cellWidth * 0.32) : min(24, layout.tile * 0.4)
            let line = compact ? AnyLayout(HStackLayout(spacing: 1)) : AnyLayout(VStackLayout(spacing: 0))
            line {
                Text(card.rank).font(.system(size: size, weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.7)
                Image(systemName: suit.playingSuit.sfSymbolName)
                    .font(.system(size: size * 0.83))
            }
            .offset(x: layout.cellWidth < 45 && selected == card.id ? -2 : 0)
            .foregroundStyle(ink(suit))
        } else {
            let isHigh = card.id != "low_joker"
            let hatSize = compact ? min(22, layout.tile * 0.62) : min(30, layout.tile * 0.54)
            JesterHatIcon(isHigh: isHigh, size: hatSize)
                .foregroundStyle(isHigh ? HousePalette.jokerHighPlum : HousePalette.jokerLowTeal)
        }
    }

    private func choice<Content: View>(width: CGFloat, isPicked: Bool, label: String, outline: Bool = false,
                                      select: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        Button {
            guard !isPicked else { return }
            HouseHaptics.selection()
            select()
        } label: {
            let paper = RoundedRectangle(cornerRadius: 6)
            content()
                .frame(width: width, height: layout.tile)
                .background(outline && !isPicked ? stock.opacity(0.05) : stock, in: paper)
                .overlay(paper.strokeBorder(isPicked ? blue : stock.opacity(outline ? 0.65 : 0), lineWidth: isPicked ? 3 : 1))
                .overlay(alignment: .topTrailing) {
                    if isPicked {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .heavy)).foregroundStyle(.white)
                            .frame(width: 15, height: 15).background(blue, in: Circle())
                            .offset(x: 1, y: -1)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(RoomChoicePressStyle(isSelected: isPicked, cornerRadius: 6))
        .accessibilityLabel(label)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    private func accept() {
        guard let trump, canConfirm, !busy else { return }
        HouseHaptics.medium()
        if needsCall && !calling {
            selected = nil
            calling = true
        } else {
            commit(trump, needsCall ? selected : nil)
        }
    }
}
