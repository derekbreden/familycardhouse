import SwiftUI
import FCHMobileCore

/// Native sheet for personal preferences that travel with this device across every house visited.
/// Includes a live multi-suit card preview so changes to handedness, sort order, index size,
/// and 4-color high contrast are immediately visible.
struct PersonalPrefsSheet: View {
    @Bindable var session: HouseSessionModel
    @Environment(\.dismiss) private var dismiss

    private var previewCards: [PracticeCard] {
        PracticeCard.orderedHand(
            PracticeCard.stylePreviewSample,
            prefs: session.personalPrefs,
            trump: .hearts
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Live card preview (Hearts trump)") {
                    VStack(spacing: 10) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(previewCards) { card in
                                    NativePlayingCardView(
                                        card: card,
                                        prefs: session.personalPrefs,
                                        compact: true,
                                        isPlayable: false
                                    )
                                }
                            }
                            .padding(.vertical, 8)
                            .padding(.horizontal, 6)
                        }
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(HousePalette.felt)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(HousePalette.gold.opacity(0.6), lineWidth: 1)
                        )
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(
                            "Live card preview: \(session.personalPrefs.handedness.label), \(session.personalPrefs.cardSort.label), \(session.personalPrefs.indexSize.label) indices\(session.personalPrefs.highContrast ? ", 4-color high contrast" : "")"
                        )

                        HStack {
                            Label(
                                session.personalPrefs.handedness == .left ? "Reversed for left thumb" : "Standard right-hand fan",
                                systemImage: "hand.raised.fill"
                            )
                            Spacer()
                            Text(session.personalPrefs.highContrast ? "4-color deck" : "Classic 2-color")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .listRowInsets(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
                }

                Section("At the table") {
                    TextField("Your name at the table", text: $session.personalPrefs.displayName)
                        .textContentType(.name)
                        .autocorrectionDisabled()

                    Picker("Handedness", selection: $session.personalPrefs.handedness) {
                        ForEach(Handedness.allCases, id: \.self) { option in
                            Text(option.label).tag(option)
                        }
                    }

                    Picker("Card sort", selection: $session.personalPrefs.cardSort) {
                        ForEach(CardSortPref.allCases, id: \.self) { option in
                            Text(option.label).tag(option)
                        }
                    }

                    Picker("Card index size", selection: $session.personalPrefs.indexSize) {
                        ForEach(IndexSize.allCases, id: \.self) { option in
                            Text(option.label).tag(option)
                        }
                    }

                    Toggle("High-contrast 4-color suits", isOn: $session.personalPrefs.highContrast)
                }

                Section("Family video and audio") {
                    Picker("Video layout", selection: $session.personalPrefs.videoLayout) {
                        ForEach(VideoLayoutPref.allCases, id: \.self) { option in
                            Text(option.label).tag(option)
                        }
                    }

                    Toggle("Join with microphone on", isOn: $session.personalPrefs.autoJoinAudio)
                    Toggle("Join with camera on", isOn: $session.personalPrefs.autoJoinCamera)
                    Toggle("Prefer lower video bandwidth", isOn: $session.personalPrefs.preferLowBandwidth)
                }

                Section {
                    Button("Reset to defaults", role: .destructive) {
                        session.personalPrefs = .default
                    }
                } footer: {
                    Text("These preferences stay on your device and follow you to every house you visit without changing any house's rules.")
                }
            }
            .navigationTitle("Personal Preferences")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
