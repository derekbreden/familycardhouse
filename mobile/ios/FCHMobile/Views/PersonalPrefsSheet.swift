import SwiftUI
import FCHMobileCore

/// Native sheet for personal preferences that travel with this device across every house visited.
struct PersonalPrefsSheet: View {
    @Bindable var session: HouseSessionModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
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

                    Toggle("High-contrast suits", isOn: $session.personalPrefs.highContrast)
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
