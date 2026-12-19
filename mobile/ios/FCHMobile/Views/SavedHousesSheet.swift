import SwiftUI
import FCHMobileCore

/// Picker for returning to saved houses or joining a new invitation link.
struct SavedHousesSheet: View {
    @Bindable var session: HouseSessionModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Join with an invite link") {
                    HStack {
                        TextField("https://familycardhouse.com/join/...", text: $session.inviteInput)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Join") {
                            session.joinFromInput()
                            if session.inviteErrorMessage == nil {
                                dismiss()
                            }
                        }
                        .disabled(session.inviteInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if let error = session.inviteErrorMessage {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(HousePalette.red)
                    }
                }

                Section("Saved houses") {
                    if session.savedHouses.isEmpty {
                        Text("Houses you visit from an invitation link appear here so you can return to your chair in one tap.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(session.savedHouses) { bookmark in
                            Button {
                                session.openBookmark(bookmark)
                                dismiss()
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(bookmark.name)
                                            .font(.headline)
                                            .foregroundStyle(.primary)
                                        Text(bookmark.origin.displayString)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if session.activeBookmark?.id == bookmark.id {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(HousePalette.felt)
                                    }
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button("Remove", role: .destructive) {
                                    session.removeBookmark(bookmark)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Houses")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
