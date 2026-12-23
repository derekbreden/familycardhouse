import SwiftUI

enum RoomAppearance: String, CaseIterable {
    static let key = "com.familycardhouse.ios.appearance"

    case device, dark, light

    var label: String {
        switch self {
        case .device: "Match device"
        case .dark: "Dark parlor"
        case .light: "Light card room"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .device: nil
        case .dark: .dark
        case .light: .light
        }
    }
}

enum Room {
    // Cohesive Parlor Sheet Palette:
    // Light: warm #fffaf0 cream card-stock + #f3ead8 recessed wells + #dfd3ba hairlines + #0a4141 accents
    // Dark:  rich #0b3330 parlor felt + #082624 recessed wells + #ffd46e / #82bb98 warm accents
    static let ground = color(0xf3ead8, 0x082624)
    static let sheet = color(0xfffaf0, 0x0b3330)
    static let well = color(0xf3ead8, 0x082624)
    static let card = color(0xfffdf7, 0x103d39)
    static let ink = color(0x0b2e2e, 0xfff5df)
    static let muted = color(0x4c615b, 0xb8d3c7)
    static let rule = color(0xdfd3ba, 0x214e49)
    static let accent = color(0x0a4141, 0x82bb98)
    static let onAccent = color(0xfffaf0, 0x082624)
    static let primaryBg = color(0x0a4141, 0xffd46e)
    static let primaryLip = color(0x062828, 0xb8832c)
    static let primaryInk = color(0xfffaf0, 0x082624)
    static let gold = color(0xc68624, 0xffd46e)
    static let warning = color(0xa82c2c, 0xffaaa3)

    private static func color(_ light: Int, _ dark: Int) -> Color {
        #if canImport(UIKit)
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(rgb >> 16) / 255,
                           green: CGFloat(rgb >> 8 & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
        #else
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255,
                           green: CGFloat(rgb >> 8 & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
        #endif
    }
}

private struct RoomAppearanceModifier: ViewModifier {
    @AppStorage(RoomAppearance.key) private var appearance = RoomAppearance.device

    func body(content: Content) -> some View {
        content.preferredColorScheme(appearance.scheme).tint(Room.accent)
    }
}

extension View {
    func roomAppearance() -> some View {
        modifier(RoomAppearanceModifier())
    }
}

struct RoomLine: View {
    @Environment(\.displayScale) private var scale

    var body: some View {
        Rectangle().fill(Room.rule).frame(height: 1 / scale)
    }
}

struct RoomRowPressStyle: ButtonStyle {
    let cornerRadius: CGFloat
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(cornerRadius: CGFloat = 10) {
        self.cornerRadius = cornerRadius
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Room.accent.opacity(configuration.isPressed && isEnabled ? 0.08 : 0))
            )
            .opacity(isEnabled ? 1 : 0.42)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct RoomChoicePressStyle: ButtonStyle {
    let isSelected: Bool
    let cornerRadius: CGFloat
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(isSelected: Bool = false, cornerRadius: CGFloat = 8) {
        self.isSelected = isSelected
        self.cornerRadius = cornerRadius
    }

    func makeBody(configuration: Configuration) -> some View {
        let activePress = configuration.isPressed && isEnabled && !isSelected
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        configuration.label
            .contentShape(shape)
            .overlay {
                shape
                    .fill(Room.accent.opacity(activePress ? 0.10 : 0))
                    .allowsHitTesting(false)
            }
            .scaleEffect(activePress && !reduceMotion ? 0.98 : 1.0)
            .opacity(isEnabled ? 1 : 0.42)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct RoomGroup<Content: View>: View {
    enum Surface { case well, card }

    var surface: Surface = .well
    var horizontalPadding: CGFloat = 14
    @ViewBuilder var content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(.horizontal, horizontalPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(surface == .well ? Room.well : Room.card, in: shape)
        .overlay {
            shape.strokeBorder(Room.rule, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}

struct RoomButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var expanded = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let pressed = configuration.isPressed && enabled
        configuration.label
            .font(.body.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(enabled ? Room.primaryInk : Room.muted)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .frame(maxWidth: expanded ? .infinity : nil, minHeight: 46)
            .background {
                if enabled {
                    shape
                        .fill(Room.primaryBg)
                        .background(
                            shape
                                .fill(Room.primaryLip)
                                .offset(y: pressed ? 0.5 : 2)
                        )
                } else {
                    shape.fill(Room.rule)
                }
            }
            .overlay {
                shape
                    .fill(Color.black.opacity(pressed ? 0.10 : 0))
                    .allowsHitTesting(false)
            }
            .contentShape(shape)
            .offset(y: pressed && !reduceMotion ? 1.5 : 0)
            .scaleEffect(pressed && !reduceMotion ? 0.99 : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct RoomSheet<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    var action = "Done"
    var canFinish = true
    var scrollable = true
    var onFinish: (() -> Void)? = nil
    var secondaryAction: String? = nil
    var onSecondary: (() -> Void)? = nil
    @ViewBuilder var content: () -> Content
    @Environment(\.dismiss) private var dismiss

    @ViewBuilder private var actions: some View {
        if let secondaryAction {
            Button(role: .cancel) {
                if let onSecondary { onSecondary() } else { dismiss() }
            } label: {
                Text(secondaryAction)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Room.muted)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(RoomRowPressStyle())
        }
        Button(action) {
            if let onFinish { onFinish() } else { dismiss() }
        }
        .buttonStyle(RoomButton())
        .disabled(!canFinish)
    }

    @ViewBuilder private var header: some View {
        let heading = Text(title).accessibilityAddTraits(.isHeader)
        if let subtitle {
            let stack = VStack(alignment: .leading, spacing: 3) {
                heading.font(.system(.title2, design: .serif, weight: .bold))
                Text(subtitle).font(.subheadline.weight(.medium)).foregroundStyle(Room.muted)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { stack; Spacer(minLength: 0); actions }
                VStack(alignment: .leading, spacing: 8) {
                    stack
                    HStack { Spacer(minLength: 0); actions }
                }
            }
        } else {
            HStack(spacing: 12) {
                heading.font(.system(.title, design: .serif, weight: .semibold))
                Spacer(minLength: 10)
                actions
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            .padding(.vertical, 15)
            .padding(.horizontal, 22)
            .frame(maxWidth: 600)
            RoomLine()
            let sheetBody = VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 28)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)

            if scrollable {
                ScrollView {
                    sheetBody
                }
                .scrollDismissesKeyboard(.interactively)
            } else {
                sheetBody
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Room.sheet.ignoresSafeArea())
        .foregroundStyle(Room.ink)
        .roomAppearance()
    }
}

struct RoomRow: View {
    let title: String
    var detail: String? = nil
    var symbol: String? = nil
    var destructive = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if let symbol {
                    Image(systemName: symbol)
                        .frame(width: 24)
                        .foregroundStyle(destructive ? Room.warning : Room.accent)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(destructive ? Room.warning : Room.ink)
                    if let detail, !detail.isEmpty {
                        Text(detail).font(.subheadline).foregroundStyle(Room.muted)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if !destructive {
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Room.muted)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 14)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(RoomRowPressStyle())
    }
}

struct RoomSwitch: View {
    let title: String
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            HouseHaptics.selection()
            isOn.toggle()
        } label: {
            HStack(spacing: 14) {
                Text(title).font(.body).fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Capsule(style: .circular)
                    .fill(isOn ? Room.accent : Room.well)
                    .overlay {
                        Capsule(style: .circular)
                            .strokeBorder(isOn ? Room.accent : Room.rule, lineWidth: 1.25)
                    }
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Circle().fill(isOn ? Room.onAccent : Room.muted)
                            .frame(width: 23, height: 23).padding(4)
                    }
                    .frame(width: 52, height: 31)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isOn)
            }
            .padding(.vertical, 8)
            .frame(minHeight: 54)
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.42)
        }
        .buttonStyle(DirectTableButtonStyle())
        .accessibilityRepresentation { Toggle(title, isOn: $isOn) }
    }
}

struct RoomPicker<Option: Hashable>: View {
    let title: String
    let choices: [Option]
    @Binding var selection: Option
    let label: (Option) -> String

    var body: some View {
        Menu {
            ForEach(choices, id: \.self) { option in
                Button {
                    guard selection != option else { return }
                    HouseHaptics.selection()
                    selection = option
                } label: {
                    if selection == option {
                        Label(label(option), systemImage: "checkmark")
                    } else {
                        Text(label(option))
                    }
                }
            }
        } label: {
            HStack(spacing: 10) {
                Text(title).foregroundStyle(Room.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                Text(label(selection))
                    .fontWeight(.medium)
                    .multilineTextAlignment(.trailing)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
            }
            .foregroundStyle(Room.accent)
            .font(.body)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 10)
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(RoomRowPressStyle())
        .accessibilityLabel(title)
        .accessibilityValue(label(selection))
    }
}

struct RoomChoices<Option: Hashable>: View {
    let title: String
    let choices: [Option]
    @Binding var selection: Option
    var track: Color = Room.well
    let label: (Option) -> String
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let trackShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.medium)).foregroundStyle(Room.muted)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) { choicesView(horizontal: true) }
                    .padding(3)
                    .background(track, in: trackShape)
                    .overlay {
                        trackShape.strokeBorder(Room.rule, lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                VStack(alignment: .leading, spacing: 6) { choicesView(horizontal: false) }
            }
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private func choicesView(horizontal: Bool) -> some View {
        ForEach(choices, id: \.self) { option in
            let active = selection == option
            let pillShape = RoundedRectangle(cornerRadius: 9, style: .continuous)
            let pill = Text(label(option))
                .font(.callout.weight(active ? .bold : .semibold))
                .foregroundStyle(active ? Room.onAccent : Room.ink)
                .fixedSize(horizontal: horizontal, vertical: true)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(
                    active ? Room.accent : (horizontal ? Color.clear : track),
                    in: pillShape
                )
                .overlay {
                    if !active && !horizontal {
                        pillShape.strokeBorder(Room.rule, lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                }
            if active {
                pill
                    .opacity(isEnabled ? 1 : 0.42)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(label(option))
                    .accessibilityAddTraits(.isSelected)
            } else {
                Button {
                    HouseHaptics.selection()
                    selection = option
                } label: {
                    pill
                }
                .buttonStyle(RoomChoicePressStyle(isSelected: false, cornerRadius: 9))
            }
        }
    }
}
