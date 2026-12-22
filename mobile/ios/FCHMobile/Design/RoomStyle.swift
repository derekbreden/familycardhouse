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
    static let ground = color(0xf1ede4, 0x0b251e)
    static let sheet = color(0xfffcf5, 0x13352b)
    static let ink = color(0x192e27, 0xf8f4e9)
    static let muted = color(0x52645b, 0xb5c9be)
    static let rule = color(0xd9d7ca, 0x38564b)
    static let accent = color(0x146045, 0x96dbb7)
    static let onAccent = color(0xffffff, 0x0b251e)
    static let warning = color(0xa32e30, 0xffaaa3)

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

struct RoomButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var expanded = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        configuration.label
            .font(.body.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(enabled ? Room.onAccent : Room.muted)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: expanded ? .infinity : nil, minHeight: 46)
            .background(enabled ? Room.accent : Room.rule, in: shape)
            .overlay {
                shape
                    .fill(Color.black.opacity(configuration.isPressed && enabled ? 0.12 : 0))
                    .allowsHitTesting(false)
            }
            .contentShape(shape)
            .scaleEffect(configuration.isPressed && enabled && !reduceMotion ? 0.98 : 1.0)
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
                    .fill(isOn ? Room.accent : Room.muted)
                    .overlay {
                        if !isOn { Capsule(style: .circular).fill(Room.rule).padding(1) }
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
    let label: (Option) -> String
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.medium)).foregroundStyle(Room.muted)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) { choicesView(horizontal: true) }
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
            let pill = Text(label(option))
                .font(.callout.weight(.semibold))
                .foregroundStyle(active ? Room.onAccent : Room.accent)
                .fixedSize(horizontal: horizontal, vertical: true)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(active ? Room.accent : Room.accent.opacity(0.07),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
                .buttonStyle(RoomChoicePressStyle(isSelected: false, cornerRadius: 10))
            }
        }
    }
}
