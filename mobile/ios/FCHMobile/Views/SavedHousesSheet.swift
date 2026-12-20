import SwiftUI
import FCHMobileCore

/// Clean dark-baize house switcher presented while seated inside a live table.
struct SavedHousesSheet: View {
    @Bindable var session: HouseSessionModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackgroundView()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        if session.activeBookmark != nil {
                            Button {
                                HouseHaptics.light()
                                session.leaveCurrentHouse()
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "arrow.uturn.backward.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(HousePalette.brass)
                                    Text("Leave Table")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(HousePalette.textPrimary)
                                    Spacer()
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 14)
                            }
                            .buttonStyle(FeltRaisedButtonStyle())
                        }

                        if !session.savedHouses.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("YOUR HOUSES")
                                    .font(.footnote.weight(.semibold))
                                    .tracking(1.0)
                                    .foregroundStyle(HousePalette.textMuted)
                                    .padding(.horizontal, 4)

                                VStack(spacing: 0) {
                                    ForEach(Array(session.savedHouses.enumerated()), id: \.element.id) { index, bookmark in
                                        Button {
                                            HouseHaptics.light()
                                            session.openBookmark(bookmark)
                                            dismiss()
                                        } label: {
                                            HStack(spacing: 12) {
                                                VStack(alignment: .leading, spacing: 3) {
                                                    Text(bookmark.name)
                                                        .font(.body.weight(.semibold))
                                                        .foregroundStyle(HousePalette.textPrimary)
                                                    Text(bookmark.origin.host)
                                                        .font(.footnote)
                                                        .foregroundStyle(HousePalette.textMuted)
                                                }
                                                Spacer()
                                                if session.activeBookmark?.id == bookmark.id {
                                                    Image(systemName: "checkmark.circle.fill")
                                                        .foregroundStyle(HousePalette.brass)
                                                } else {
                                                    Image(systemName: "chevron.right")
                                                        .font(.footnote.weight(.semibold))
                                                        .foregroundStyle(HousePalette.textMuted)
                                                }
                                            }
                                            .padding(.horizontal, 16)
                                            .padding(.vertical, 14)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)

                                        if index < session.savedHouses.count - 1 {
                                            Rectangle()
                                                .fill(HousePalette.hairline)
                                                .frame(height: 1)
                                                .padding(.leading, 16)
                                        }
                                    }
                                }
                                .background(
                                    RoundedRectangle(cornerRadius: HousePalette.outerRadius, style: .continuous)
                                        .fill(HousePalette.well.opacity(0.76))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: HousePalette.outerRadius, style: .continuous)
                                        .strokeBorder(HousePalette.hairline, lineWidth: 1)
                                )
                            }
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("JOIN ANOTHER TABLE")
                                .font(.footnote.weight(.semibold))
                                .tracking(1.0)
                                .foregroundStyle(HousePalette.textMuted)
                                .padding(.horizontal, 4)

                            HStack(spacing: 10) {
                                Button {
                                    dismiss()
                                    Task { @MainActor in
                                        try? await Task.sleep(for: .milliseconds(220))
                                        session.showQRScanner = true
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "qrcode.viewfinder")
                                            .foregroundStyle(HousePalette.brass)
                                        Text("Scan QR")
                                    }
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 48)
                                }
                                .buttonStyle(FeltRaisedButtonStyle())

                                Button {
                                    dismiss()
                                    Task { @MainActor in
                                        try? await Task.sleep(for: .milliseconds(220))
                                        session.showJoinSheet = true
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "link")
                                            .foregroundStyle(HousePalette.brass)
                                        Text("Invite Link")
                                    }
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 48)
                                }
                                .buttonStyle(FeltRaisedButtonStyle())
                            }
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Houses")
            #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(HousePalette.brass)
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(HousePalette.brass)
    }
}
