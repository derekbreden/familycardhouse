import SwiftUI
import UIKit
import FCHMobileCore

/// 100% offline native SwiftUI 2-trick 5-handed Pitch practice hand.
/// Cards respond live to `PersonalPrefs` (handedness, index size, 4-color high contrast, and sort order).
struct PracticePitchView: View {
    @Bindable var session: HouseSessionModel
    @State private var gameState: PracticePitchState = .initial

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var playerName: String {
        PracticeSeat.you.displayName(playerName: session.personalPrefs.displayName)
    }

    private var orderedHand: [PracticeCard] {
        PracticeCard.orderedHand(
            gameState.yourHand,
            prefs: session.personalPrefs,
            trump: PracticePitchState.trumpSuit
        )
    }

    private var orderedStyleSample: [PracticeCard] {
        PracticeCard.orderedHand(
            PracticeCard.stylePreviewSample,
            prefs: session.personalPrefs,
            trump: PracticePitchState.trumpSuit
        )
    }

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(
                    colors: [HousePalette.feltGlow, HousePalette.felt],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 18) {
                        tableHeaderBar
                        feltTableSurface
                        setupPreviewPanel
                    }
                    .padding(.horizontal, horizontalSizeClass == .regular ? 32 : 16)
                    .padding(.top, 12)
                    .padding(.bottom, 28)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Practice Pitch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(HousePalette.felt, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dealAgain()
                    } label: {
                        Label("Deal Again", systemImage: "arrow.counterclockwise")
                    }
                    .accessibilityLabel("Deal practice hand again")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        session.showPrefsSheet = true
                    } label: {
                        Label("Try Your Setup", systemImage: "slider.horizontal.3")
                    }
                    .accessibilityLabel("Personal Preferences")
                }
            }
        }
    }

    private var tableHeaderBar: some View {
        HStack(spacing: 10) {
            Label("Hearts are trump", systemImage: "suit.heart.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(HousePalette.cream)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(HousePalette.feltDeep.opacity(0.9), in: Capsule())
                .overlay(Capsule().strokeBorder(HousePalette.gold.opacity(0.65), lineWidth: 1))
                .accessibilityLabel("Hearts are trump")

            Spacer(minLength: 8)

            Label("Offline Practice", systemImage: "checkmark.circle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(HousePalette.gold)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(HousePalette.feltDeep.opacity(0.75), in: Capsule())
        }
    }

    private var feltTableSurface: some View {
        VStack(spacing: 18) {
            // Opponents around the felt
            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(minimum: 72), spacing: 10),
                    count: horizontalSizeClass == .regular ? 4 : 2
                ),
                spacing: 14
            ) {
                ForEach(PracticeSeat.tableOpponents, id: \.self) { seat in
                    opponentSlot(for: seat)
                }
            }
            .padding(.top, 4)

            // Status & instruction callout
            VStack(spacing: 6) {
                Text(gameState.headline)
                    .font(.system(.title3, design: .serif, weight: .bold))
                    .foregroundStyle(HousePalette.cream)
                    .multilineTextAlignment(.center)

                Text(gameState.promptText)
                    .font(.subheadline)
                    .foregroundStyle(HousePalette.cream.opacity(0.9))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(HousePalette.feltDeep.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(HousePalette.gold.opacity(0.35), lineWidth: 1)
            )
            .accessibilityElement(children: .combine)

            // Completed trick recap rows
            if !gameState.completedTricks.isEmpty {
                VStack(spacing: 8) {
                    ForEach(gameState.completedTricks) { recap in
                        trickRecapRow(recap)
                    }
                }
            }

            // Your hand OR end-of-hand summary CTA
            if gameState.isFinished {
                outcomeSummaryArea
            } else {
                yourHandArea
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(
                    RadialGradient(
                        colors: [HousePalette.feltGlow, HousePalette.feltDeep],
                        center: .center,
                        startRadius: 20,
                        endRadius: 340
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(HousePalette.gold.opacity(0.55), lineWidth: 1.5)
        )
        .shadow(color: Color.black.opacity(0.28), radius: 14, y: 6)
    }

    private func opponentSlot(for seat: PracticeSeat) -> some View {
        let played = gameState.playedCard(for: seat)
        let isPartner = seat == .grandpa
        return VStack(spacing: 6) {
            HStack(spacing: 4) {
                Text(seat.defaultName)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HousePalette.cream)
                if isPartner {
                    Text("Partner")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(HousePalette.ink)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(HousePalette.gold, in: Capsule())
                }
            }

            if let card = played {
                NativePlayingCardView(
                    card: card,
                    prefs: session.personalPrefs,
                    compact: true,
                    isPlayable: false
                )
                .transition(.scale(scale: 0.85).combined(with: .opacity))
            } else {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                    .foregroundStyle(HousePalette.gold.opacity(0.45))
                    .frame(width: 64, height: 90)
                    .overlay {
                        Text("Waiting")
                            .font(.caption2)
                            .foregroundStyle(HousePalette.cream.opacity(0.65))
                    }
                    .accessibilityLabel("\(seat.defaultName) waiting for your lead")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .background(Color.black.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            played.map { "\(seat.defaultName)\(isPartner ? ", your partner," : "") played \($0.accessibleName)" }
                ?? "\(seat.defaultName) waiting for your lead"
        )
    }

    private func trickRecapRow(_ recap: PracticeTrickRecap) -> some View {
        let winnerName = recap.winner.displayName(playerName: playerName)
        let wonByTeam = recap.winner == .grandpa || recap.winner == .you
        let ranksText = recap.plays.map(\.card.shortLabel).joined(separator: "  ")

        return HStack(spacing: 8) {
            Text("Trick \(recap.trickNumber)")
                .font(.caption.weight(.bold))
                .foregroundStyle(HousePalette.gold)

            Text(ranksText)
                .font(.caption.monospacedDigit())
                .foregroundStyle(HousePalette.cream.opacity(0.9))
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Spacer(minLength: 4)

            Text("\(winnerName) won")
                .font(.caption.weight(.bold))
                .foregroundStyle(wonByTeam ? HousePalette.cream : HousePalette.gold)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    (wonByTeam ? HousePalette.feltGlow : HousePalette.red.opacity(0.85)),
                    in: Capsule()
                )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(HousePalette.feltDeep.opacity(0.82), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Trick \(recap.trickNumber): \(winnerName) won.")
    }

    private var yourHandArea: some View {
        VStack(spacing: 12) {
            HStack {
                Text("\(playerName)'s hand")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HousePalette.gold)
                Spacer()
                Text(session.personalPrefs.handedness == .left ? "Left-handed fan" : "Right-handed fan")
                    .font(.caption)
                    .foregroundStyle(HousePalette.cream.opacity(0.75))
            }

            HStack(spacing: 16) {
                ForEach(orderedHand) { card in
                    NativePlayingCardView(
                        card: card,
                        prefs: session.personalPrefs,
                        compact: false,
                        isPlayable: true,
                        isHighlighted: true
                    ) {
                        play(card)
                    }
                }
            }
            .padding(.vertical, 6)

            Text("Tap a card to play it to the trick.")
                .font(.caption)
                .foregroundStyle(HousePalette.cream.opacity(0.8))
        }
    }

    private var outcomeSummaryArea: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: gameState.partnershipWonBoth ? "checkmark.seal.fill" : "arrow.triangle.2.circlepath.circle.fill")
                    .font(.title2)
                    .foregroundStyle(gameState.partnershipWonBoth ? HousePalette.gold : HousePalette.cream)

                VStack(alignment: .leading, spacing: 2) {
                    Text(gameState.partnershipWonBoth ? "Partnership took 2 of 2 tricks" : "Tricks split 1–1")
                        .font(.headline)
                        .foregroundStyle(HousePalette.cream)
                    Text(gameState.partnershipWonBoth ? "Great teamwork with Grandpa's King." : "Try letting Grandpa's King take trick one.")
                        .font(.caption)
                        .foregroundStyle(HousePalette.cream.opacity(0.85))
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(
                (gameState.partnershipWonBoth ? HousePalette.feltGlow.opacity(0.9) : HousePalette.feltDeep.opacity(0.9)),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(HousePalette.gold.opacity(0.6), lineWidth: 1)
            )

            HStack(spacing: 12) {
                Button {
                    dealAgain()
                } label: {
                    Label(gameState.actionButtonTitle, systemImage: "arrow.counterclockwise")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .tint(HousePalette.gold)
                .foregroundStyle(HousePalette.ink)
            }
        }
    }

    /// Shows how all four personal preferences (handedness, card index size, 4-color high contrast, and sort)
    /// transform a real multi-suit hand offline, with a one-tap link into PersonalPrefsSheet.
    private var setupPreviewPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your card setup (live)")
                        .font(.headline)
                        .foregroundStyle(HousePalette.ink)
                    Text("\(session.personalPrefs.handedness.label) · \(session.personalPrefs.indexSize.label) · \(session.personalPrefs.cardSort.label)\(session.personalPrefs.highContrast ? " · 4-Color" : "")")
                        .font(.caption)
                        .foregroundStyle(HousePalette.ink.opacity(0.75))
                }
                Spacer(minLength: 8)
                Button {
                    let impact = UIImpactFeedbackGenerator(style: .light)
                    impact.impactOccurred()
                    session.showPrefsSheet = true
                } label: {
                    Label("Try Your Setup", systemImage: "slider.horizontal.3")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(HousePalette.felt)
                .foregroundStyle(HousePalette.cream)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(orderedStyleSample) { card in
                        NativePlayingCardView(
                            card: card,
                            prefs: session.personalPrefs,
                            compact: true,
                            isPlayable: false
                        )
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 4)
            }
            .padding(10)
            .background(HousePalette.felt, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                "Sample 5-card hand ordered for \(session.personalPrefs.handedness.label), \(session.personalPrefs.cardSort.label), \(session.personalPrefs.indexSize.label) indices\(session.personalPrefs.highContrast ? ", 4-color high contrast" : "")"
            )

            Text("Your personal setup stays on this device and follows you into every house you visit — without changing anyone else's screen or house rules.")
                .font(.caption)
                .foregroundStyle(HousePalette.ink.opacity(0.78))
        }
        .padding(16)
        .background(HousePalette.paper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func play(_ card: PracticeCard) {
        guard let next = gameState.playing(card) else { return }

        if next.isFinished {
            let notifier = UINotificationFeedbackGenerator()
            notifier.notificationOccurred(next.partnershipWonBoth ? .success : .warning)
        } else {
            let impact = UIImpactFeedbackGenerator(style: .medium)
            impact.impactOccurred()
        }

        withAnimation(.spring(response: 0.34, dampingFraction: 0.8)) {
            gameState = next
        }

        UIAccessibility.post(notification: .announcement, argument: "\(next.headline) \(next.promptText)")
    }

    private func dealAgain() {
        let impact = UIImpactFeedbackGenerator(style: .soft)
        impact.impactOccurred()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
            gameState = .initial
        }
        UIAccessibility.post(notification: .announcement, argument: "Fresh practice hand dealt. Grandpa called the Ace of Hearts.")
    }
}
