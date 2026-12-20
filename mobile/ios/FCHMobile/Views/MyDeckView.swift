import SwiftUI
import FCHMobileCore

/// Tab 3: Personal Deck & Table Setup — live fanned deck stage with restrained borderless surfaces,
/// Grandpa-readable typography, and zero component-kit clutter.
struct MyDeckView: View {
    @Bindable var session: HouseSessionModel
    var isPresentedAsSheet: Bool = false
    @Environment(\.dismiss) private var dismiss

    private static let sampleCards: [PitchCard] = [
        .standard(suit: .clubs, rank: 11),
        .standard(suit: .hearts, rank: 14),
        .standard(suit: .diamonds, rank: 13),
        .standard(suit: .spades, rank: 10),
        .standard(suit: .hearts, rank: 3),
    ]

    private var previewHand: [PitchCard] {
        PitchCard.orderedHand(Self.sampleCards, prefs: session.personalPrefs, trump: .hearts)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackgroundView()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 24) {
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("My Deck")
                                    .font(.system(size: 30, weight: .bold, design: .serif))
                                    .foregroundStyle(HousePalette.textPrimary)
                                Text("Your cards and camera — carried to every table.")
                                    .font(.subheadline)
                                    .foregroundStyle(HousePalette.textSecondary)
                            }
                            Spacer(minLength: 12)
                            Button {
                                HouseHaptics.light()
                                dismiss()
                            } label: {
                                Text("Done")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(HousePalette.brassInk)
                                    .padding(.horizontal, 16)
                                    .frame(minHeight: 36)
                                    .background(HousePalette.brass, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 10)

                        liveDeckStage
                        cardFeelSection
                        tableIdentitySection
                        videoAudioSection

                        if !isPresentedAsSheet {
                            gamesReferenceRow
                        }

                        resetRow
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 108)
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity)
                }
            }
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
        }
    }

    // MARK: - Live Fanned Card Preview Stage (Direct on Subtle Dark Felt Pool)

    private var liveDeckStage: some View {
        VStack(spacing: 12) {
            ZStack {
                ForEach(Array(previewHand.enumerated()), id: \.element.id) { idx, card in
                    let mid = Double(previewHand.count - 1) / 2.0
                    let delta = Double(idx) - mid
                    PlayingCardView(
                        card: card,
                        prefs: session.personalPrefs,
                        size: .preview
                    )
                    .rotationEffect(.degrees(delta * 4.2))
                    .offset(x: CGFloat(delta) * 48, y: CGFloat(delta * delta) * 2.4)
                    .zIndex(Double(idx))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 126)
            .animation(.spring(response: 0.30, dampingFraction: 0.80), value: previewHand)
            .animation(.spring(response: 0.26, dampingFraction: 0.82), value: session.personalPrefs.indexSize)
            .animation(.easeInOut(duration: 0.2), value: session.personalPrefs.highContrast)

            Text("\(session.personalPrefs.handedness == .left ? "Left-handed" : "Right-handed") · \(session.personalPrefs.highContrast ? "4-color" : "Classic") · \(session.personalPrefs.indexSize == .extraLarge ? "Extra Large" : session.personalPrefs.indexSize.label)")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(HousePalette.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: HousePalette.outerRadius, style: .continuous)
                .fill(HousePalette.well.opacity(0.68))
        )
    }

    // MARK: - Card Feel Controls (Clean Recessed Tracks, Zero Competing Outlines)

    private var cardFeelSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("CARDS & HAND")

            VStack(spacing: 16) {
                segmentedControlRow(
                    label: "Handedness",
                    options: Handedness.allCases,
                    selection: $session.personalPrefs.handedness,
                    title: \.label
                )

                segmentedControlRow(
                    label: "Suit Colors",
                    options: [false, true],
                    selection: $session.personalPrefs.highContrast,
                    title: { $0 ? "4-Color" : "Classic" }
                )

                segmentedControlRow(
                    label: "Card Size",
                    options: IndexSize.allCases,
                    selection: $session.personalPrefs.indexSize,
                    title: { $0 == .extraLarge ? "Extra Large" : $0.label }
                )

                dividerLine

                HStack {
                    Text("Sort Order")
                        .font(.body)
                        .foregroundStyle(HousePalette.textPrimary)
                    Spacer()
                    menuPickerPill(
                        selectedTitle: session.personalPrefs.cardSort.label,
                        options: CardSortPref.allCases,
                        title: \.label,
                        onSelect: { pref in
                            HouseHaptics.selection()
                            session.personalPrefs.cardSort = pref
                        }
                    )
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: HousePalette.outerRadius, style: .continuous)
                    .fill(HousePalette.well.opacity(0.72))
            )
        }
    }

    // MARK: - Table Identity

    private var tableIdentitySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("AT THE TABLE")

            HStack(spacing: 12) {
                Text("Your Name")
                    .font(.body)
                    .foregroundStyle(HousePalette.textPrimary)
                Spacer(minLength: 12)
                ZStack(alignment: .trailing) {
                    if session.personalPrefs.displayName.isEmpty {
                        Text("Shown on your chair")
                            .font(.body)
                            .foregroundStyle(HousePalette.textMuted)
                            .allowsHitTesting(false)
                    }
                    TextField("", text: $session.personalPrefs.displayName)
                        .font(.body.weight(.medium))
                        .foregroundStyle(HousePalette.textPrimary)
                        .tint(HousePalette.brass)
                        .textFieldStyle(.plain)
                        #if canImport(UIKit)
                        .textContentType(.name)
                        #endif
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.trailing)
                }

                Image(systemName: "pencil")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(HousePalette.brass.opacity(0.85))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: HousePalette.outerRadius, style: .continuous)
                    .fill(HousePalette.well.opacity(0.72))
            )
        }
    }

    // MARK: - Video & Audio

    private var videoAudioSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("FAMILY VIDEO & AUDIO")

            VStack(spacing: 12) {
                HStack {
                    Text("Video Layout")
                        .font(.body)
                        .foregroundStyle(HousePalette.textPrimary)
                    Spacer()
                    menuPickerPill(
                        selectedTitle: session.personalPrefs.videoLayout.label,
                        options: VideoLayoutPref.mobileCases,
                        title: \.label,
                        onSelect: { option in
                            HouseHaptics.selection()
                            session.personalPrefs.videoLayout = option
                        }
                    )
                }

                dividerLine
                toggleRow("Join with microphone on", isOn: $session.personalPrefs.autoJoinAudio)
                dividerLine
                toggleRow("Join with camera on", isOn: $session.personalPrefs.autoJoinCamera)
                dividerLine
                toggleRow("Lower video bandwidth", isOn: $session.personalPrefs.preferLowBandwidth)
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: HousePalette.outerRadius, style: .continuous)
                    .fill(HousePalette.well.opacity(0.72))
            )
        }
    }

    // MARK: - Six House Games Guide Link

    private var gamesReferenceRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("HOUSE RULES")

            NavigationLink {
                HouseGamesGuideView()
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "book.pages.fill")
                        .font(.title3)
                        .foregroundStyle(HousePalette.brass)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("All Six Games")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(HousePalette.textPrimary)
                        Text("Pitch, Rolling Green, Nerts, Cribbage, Bridge, Tiles")
                            .font(.footnote)
                            .foregroundStyle(HousePalette.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(HousePalette.textMuted)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: HousePalette.outerRadius, style: .continuous)
                        .fill(HousePalette.well.opacity(0.72))
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var resetRow: some View {
        Button {
            HouseHaptics.warning()
            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                session.personalPrefs = .default
            }
        } label: {
            Text("Reset Deck Defaults")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(HousePalette.alertCoral)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Helpers

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .tracking(0.8)
            .foregroundStyle(HousePalette.textMuted)
            .padding(.horizontal, 4)
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(HousePalette.hairline)
            .frame(height: 1)
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
                .font(.body)
                .foregroundStyle(HousePalette.textPrimary)
        }
        .tint(HousePalette.brass)
    }

    private func segmentedControlRow<T: Hashable>(
        label: String,
        options: [T],
        selection: Binding<T>,
        title: @escaping (T) -> String
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(HousePalette.textSecondary)

            HStack(spacing: 4) {
                ForEach(options, id: \.self) { option in
                    let active = selection.wrappedValue == option
                    Button {
                        guard !active else { return }
                        HouseHaptics.selection()
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            selection.wrappedValue = option
                        }
                    } label: {
                        Text(title(option))
                            .font(.subheadline.weight(active ? .semibold : .medium))
                            .foregroundStyle(active ? HousePalette.brass : HousePalette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background {
                                if active {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(HousePalette.raised)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                .strokeBorder(HousePalette.brass.opacity(0.75), lineWidth: 1.2)
                                        )
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.black.opacity(0.30))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(HousePalette.hairline, lineWidth: 1)
            )
        }
    }

    private func menuPickerPill<T: Hashable>(
        selectedTitle: String,
        options: [T],
        title: @escaping (T) -> String,
        onSelect: @escaping (T) -> Void
    ) -> some View {
        Menu {
            ForEach(options, id: \.self) { option in
                Button(title(option)) {
                    onSelect(option)
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(selectedTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HousePalette.brass)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(HousePalette.textMuted)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(HousePalette.raised.opacity(0.70))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(HousePalette.hairlineStrong, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        #if os(macOS)
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        #endif
        .fixedSize()
    }
}
