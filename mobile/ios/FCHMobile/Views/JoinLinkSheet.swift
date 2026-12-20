import SwiftUI
import FCHMobileCore

/// Clean, reassuring sheet for pasting a family invite link.
/// Human-readable destination confirmation (no duplicated raw URLs), warm error recovery copy,
/// locked CTA height across all states, and unmistakable Paste affordance.
struct JoinLinkSheet: View {
    @Bindable var session: HouseSessionModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var fieldFocused: Bool

    private var trimmedInput: String {
        session.inviteInput.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var parsedPreview: ParsedInviteLink? {
        guard !trimmedInput.isEmpty else { return nil }
        return try? InviteLinkParser.parse(trimmedInput)
    }

    private var hasError: Bool {
        session.inviteErrorMessage != nil && parsedPreview == nil
    }

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackgroundView()

                VStack(alignment: .leading, spacing: 18) {
                    Text("Paste the invite link from Messages or Mail.")
                        .font(.body)
                        .foregroundStyle(HousePalette.textSecondary)

                    // Recessed URL input field with explicit high-contrast placeholder
                    HStack(spacing: 10) {
                        Image(systemName: "link")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(iconColor)

                        ZStack(alignment: .leading) {
                            if session.inviteInput.isEmpty {
                                Text("Paste your family’s invite link")
                                    .font(.body)
                                    .foregroundStyle(HousePalette.textMuted)
                                    .allowsHitTesting(false)
                            }

                            TextField("", text: $session.inviteInput)
                                .font(.body)
                                .foregroundStyle(HousePalette.textPrimary)
                                .tint(HousePalette.brass)
                                .textFieldStyle(.plain)
                                #if canImport(UIKit)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                #endif
                                .autocorrectionDisabled()
                                .submitLabel(.go)
                                .focused($fieldFocused)
                                .onSubmit { submit() }
                        }

                        if !session.inviteInput.isEmpty {
                            Button {
                                session.inviteInput = ""
                                session.inviteErrorMessage = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(HousePalette.textSecondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear link")
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 15)
                    .background(
                        RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous)
                            .fill(HousePalette.well.opacity(0.90))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous)
                            .strokeBorder(inputBorderColor, lineWidth: 1.3)
                    )

                    // Fixed-height destination / status slot so Sit Down never shifts vertically
                    statusRegion
                        .frame(maxWidth: .infinity, minHeight: 54, alignment: .topLeading)

                    // Primary Sit Down CTA + prominent Paste from Clipboard control
                    VStack(spacing: 12) {
                        Button {
                            submit()
                        } label: {
                            Text(parsedPreview != nil ? "Sit Down at \(friendlyName(for: parsedPreview!))" : "Sit Down")
                        }
                        .buttonStyle(BrassPrimaryButtonStyle())
                        .disabled(parsedPreview == nil)

                        pasteFromClipboardControl
                    }

                    Spacer(minLength: 0)
                }
                .padding(20)
            }
            .navigationTitle("Invite Link")
            #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(HousePalette.textSecondary)
                }
            }
            .onAppear {
                fieldFocused = true
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private var statusRegion: some View {
        if let parsed = parsedPreview {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(HousePalette.liveEmerald)
                VStack(alignment: .leading, spacing: 2) {
                    Text(friendlyName(for: parsed))
                        .font(.system(size: 17, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)
                    Text("Invite verified · Code \(parsed.inviteCode)")
                        .font(.subheadline)
                        .foregroundStyle(HousePalette.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous)
                    .fill(HousePalette.well.opacity(0.68))
            )
            .overlay(
                RoundedRectangle(cornerRadius: HousePalette.innerRadius, style: .continuous)
                    .strokeBorder(HousePalette.hairline, lineWidth: 1)
            )
        } else if hasError {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.body)
                    .foregroundStyle(HousePalette.alertCoral)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text("This link can’t be used.")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HousePalette.alertCoral)
                    Text("Ask your host to send a fresh invite from their table.")
                        .font(.subheadline)
                        .foregroundStyle(HousePalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
        } else {
            Text("Works from anywhere or on home Wi\u{2011}Fi.")
                .font(.subheadline)
                .foregroundStyle(HousePalette.textMuted)
                .padding(.top, 4)
        }
    }

    @ViewBuilder
    private var pasteFromClipboardControl: some View {
        #if canImport(UIKit)
        // Native zero-prompt iOS PasteButton styled cleanly on dark felt
        HStack {
            Spacer()
            PasteButton(payloadType: String.self) { items in
                if let pasted = items.first {
                    HouseHaptics.light()
                    session.inviteInput = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
                    session.inviteErrorMessage = nil
                }
            }
            .controlSize(.large)
            .buttonBorderShape(.capsule)
            .tint(HousePalette.raised)
            Spacer()
        }
        #else
        // Crisp high-contrast Paste button for macOS snapshot parity
        Button {} label: {
            HStack(spacing: 8) {
                Image(systemName: "doc.on.clipboard")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HousePalette.brass)
                Text("Paste from Clipboard")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HousePalette.textPrimary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 46)
        }
        .buttonStyle(FeltRaisedButtonStyle())
        #endif
    }

    private var iconColor: Color {
        if parsedPreview != nil { return HousePalette.liveEmerald }
        if hasError { return HousePalette.alertCoral }
        return HousePalette.brass
    }

    private var inputBorderColor: Color {
        if parsedPreview != nil { return HousePalette.brass.opacity(0.65) }
        if hasError { return HousePalette.alertCoral.opacity(0.85) }
        return fieldFocused ? HousePalette.brass.opacity(0.80) : HousePalette.hairlineStrong
    }

    private func friendlyName(for parsed: ParsedInviteLink) -> String {
        let host = parsed.origin.host.lowercased()
        if host == "demo.familycardhouse.com" { return "Sample Table" }
        if host.hasSuffix(".familycardhouse.com") {
            let sub = host.replacingOccurrences(of: ".familycardhouse.com", with: "")
            let words = sub.split(whereSeparator: { $0 == "-" || $0 == "_" })
                .map { $0.capitalized }
                .joined(separator: " ")
            if !words.isEmpty {
                return words.lowercased().contains("house") || words.lowercased().contains("table")
                    ? words
                    : "\(words) Table"
            }
        }
        if parsed.origin.isLocalNetwork || parsed.origin.isLoopback {
            return "Home Wi\u{2011}Fi Table"
        }
        return parsed.origin.host
    }

    private func submit() {
        session.joinFromInput()
        if session.inviteErrorMessage == nil {
            HouseHaptics.success()
            dismiss()
        } else {
            HouseHaptics.warning()
        }
    }
}
