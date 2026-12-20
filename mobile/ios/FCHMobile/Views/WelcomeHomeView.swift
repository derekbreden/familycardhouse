import SwiftUI
import FCHMobileCore

/// First-open & returning-guest Welcome Screen (locked Direct Living-Room Circuit direction).
/// Clean, uncrowded felt canvas with zero bottom tab bar and zero duplicate sample cards.
struct WelcomeHomeView: View {
    @Bindable var session: HouseSessionModel
    @State private var showHostGuideSheet = false

    private var primarySavedHouse: HouseBookmark? {
        session.savedHouses.first(where: { session.houseLiveStatus[$0.id] == .online })
            ?? session.savedHouses.first
    }

    var body: some View {
        ZStack {
            FeltBackgroundView()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 20) {
                    // Top bar with single clean My Deck capsule pill
                    HStack {
                        Spacer()
                        Button {
                            HouseHaptics.light()
                            session.showPrefsSheet = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "slider.horizontal.3")
                                Text("My Deck")
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(HousePalette.brass)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(HousePalette.well.opacity(0.76), in: Capsule())
                            .overlay(Capsule().strokeBorder(HousePalette.hairline, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("My Deck preferences")
                    }
                    .padding(.top, 8)

                    // Returning-guest live house promotion (ONLY for real saved family houses!)
                    if let house = primarySavedHouse {
                        returningHouseCard(house)
                    }

                    // Editorial wordmark + clear 2-line architectural promise
                    VStack(spacing: 7) {
                        Text("Family Card House")
                            .font(.system(size: 32, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)
                            .multilineTextAlignment(.center)

                        Text("A family Mac or Windows computer hosts the table.\nEvery phone and iPad joins free.")
                            .font(.body)
                            .foregroundStyle(HousePalette.textSecondary)
                            .multilineTextAlignment(.center)
                    }

                    // Locked programmatic Direct Living-Room Circuit illustration (tappable for host setup guide)
                    Button {
                        HouseHaptics.light()
                        showHostGuideSheet = true
                    } label: {
                        DirectCircuitMetaphorView()
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)

                    // Two unmistakable primary doors
                    VStack(spacing: 12) {
                        Button {
                            HouseHaptics.medium()
                            session.openGameShelf()
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "suit.spade.fill")
                                Text("Play Solo · All 6 Games")
                            }
                        }
                        .buttonStyle(BrassPrimaryButtonStyle())

                        Button {
                            HouseHaptics.light()
                            session.openJoinTable()
                        } label: {
                            HStack(spacing: 9) {
                                Image(systemName: "person.2.fill")
                                    .foregroundStyle(HousePalette.brass)
                                Text("Join a Family Table")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(HousePalette.textPrimary)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                        }
                        .buttonStyle(FeltRaisedButtonStyle())
                    }

                    VStack(spacing: 10) {
                        Text("Play all 6 games offline anytime — no computer needed for solo play.")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(HousePalette.textMuted)
                            .multilineTextAlignment(.center)

                        Button {
                            HouseHaptics.light()
                            showHostGuideSheet = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "desktopcomputer")
                                    .font(.caption.weight(.semibold))
                                Text("How to host a family table on Mac or Windows")
                                    .font(.footnote.weight(.semibold))
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.bold))
                            }
                            .foregroundStyle(HousePalette.brass)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(HousePalette.well.opacity(0.60), in: Capsule())
                            .overlay(Capsule().strokeBorder(HousePalette.brass.opacity(0.32), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 2)

                    Spacer(minLength: 24)
                }
                .padding(.horizontal, 22)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .task {
            await session.refreshHouseStatuses()
        }
        .sheet(isPresented: $showHostGuideSheet) {
            HostTableGuideSheet()
                .preferredColorScheme(.dark)
                .tint(HousePalette.brass)
        }
    }

    private func returningHouseCard(_ house: HouseBookmark) -> some View {
        let status = session.houseLiveStatus[house.id] ?? .checking
        let presence = session.housePresence[house.id]
        let isOnline = (status == .online)

        return Button {
            HouseHaptics.medium()
            session.openSavedBookmark(house)
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(isOnline ? HousePalette.liveEmerald : HousePalette.textMuted.opacity(0.55))
                    .frame(width: 9, height: 9)
                    .shadow(color: isOnline ? HousePalette.liveEmerald.opacity(0.6) : .clear, radius: 4)

                VStack(alignment: .leading, spacing: 2) {
                    Text(house.name)
                        .font(.system(size: 17, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)
                        .lineLimit(1)

                    Text(returningSubtitle(status: status, presence: presence))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(isOnline ? HousePalette.liveEmerald : HousePalette.textSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                HStack(spacing: 4) {
                    Text("Sit Down")
                        .font(.subheadline.weight(.semibold))
                    Image(systemName: "arrow.right")
                        .font(.footnote.weight(.bold))
                }
                .foregroundStyle(isOnline ? HousePalette.brassInk : HousePalette.textPrimary)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isOnline ? HousePalette.brass : HousePalette.raised)
                )
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(HousePalette.well.opacity(0.84))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isOnline ? HousePalette.brass.opacity(0.45) : HousePalette.hairline, lineWidth: 1.1)
            )
        }
        .buttonStyle(.plain)
    }

    private func returningSubtitle(status: HouseLiveStatus, presence: HouseLivePresence?) -> String {
        switch status {
        case .checking:
            return "Checking if table is open…"
        case .online:
            if let game = presence?.activeGame {
                let count = presence?.seatedNames.count ?? 0
                return count > 0 ? "Open now · \(game.shortTitle) · \(count) seated" : "Open now · Playing \(game.shortTitle)"
            }
            return "Open now · Ready to sit down"
        case .offline:
            return "Host laptop is closed"
        }
    }
}

/// Calm, Apple-compliant architectural guide answering "How do I start a family game night from scratch?"
private struct HostTableGuideSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackgroundView()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Host a Family Table")
                            .font(.system(size: 28, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)

                        Text("Family Card House puts one family computer in charge of the table so nobody needs accounts, ads, or a cloud server.")
                            .font(.subheadline)
                            .foregroundStyle(HousePalette.textSecondary)

                        stepCard(
                            num: "1",
                            title: "Open the host app on Mac or Windows",
                            body: "Any laptop or desktop computer in your family can host — it deals cards, tracks scores, and keeps the private room open."
                        )
                        stepCard(
                            num: "2",
                            title: "Share the QR code or invite link",
                            body: "At home on Wi-Fi, guests scan the QR code right off the computer screen. Playing across town? Send the invite link by text or email."
                        )
                        stepCard(
                            num: "3",
                            title: "Everyone joins free on phone, iPad, or browser",
                            body: "Tap Admit on the computer when family members knock, and play all six games together with built-in family video."
                        )

                        Text("No computer nearby right now? Tap Play Solo on the home screen to play all six games offline against computer tablemates.")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(HousePalette.textMuted)
                            .padding(.top, 4)
                    }
                    .padding(20)
                }
            }
            .navigationTitle("How Hosting Works")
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
    }

    private func stepCard(num: String, title: String, body: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(num)
                .font(.caption.weight(.bold))
                .foregroundStyle(HousePalette.brassInk)
                .frame(width: 24, height: 24)
                .background(HousePalette.brass, in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(HousePalette.textPrimary)
                Text(body)
                    .font(.subheadline)
                    .foregroundStyle(HousePalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HousePalette.well.opacity(0.80), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(HousePalette.hairline, lineWidth: 1))
    }
}
