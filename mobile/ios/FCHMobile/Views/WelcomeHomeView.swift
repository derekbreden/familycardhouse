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
        GeometryReader { geo in
            let isLandscapePad = geo.size.width >= 900 && geo.size.width > geo.size.height
            let titleWidth: CGFloat = geo.size.width >= 600 ? 242 : min(193, geo.size.width / 2)
            ZStack {
                FeltBackgroundView()

                VStack(spacing: 0) {
                    // Calm top-right My Deck entry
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
                    .padding(.horizontal, isLandscapePad ? 28 : 22)
                    .padding(.top, 10)

                    if isLandscapePad {
                        // Balanced two-column iPad Landscape composition
                        Spacer(minLength: 16)
                        HStack(alignment: .center, spacing: 56) {
                            VStack(spacing: 18) {
                                brandHeader(width: titleWidth)
                                Button {
                                    HouseHaptics.light()
                                    showHostGuideSheet = true
                                } label: {
                                    DirectCircuitMetaphorView()
                                        .padding(.vertical, 6)
                                }
                                .buttonStyle(.plain)
                            }
                            .frame(maxWidth: 460)

                            VStack(spacing: 16) {
                                if let house = primarySavedHouse {
                                    returningHouseCard(house)
                                }
                                primaryDoors
                                hostGuidePill
                            }
                            .frame(maxWidth: 400)
                        }
                        .padding(.horizontal, 48)
                        Spacer(minLength: 24)
                    } else {
                        ScrollView(showsIndicators: false) {
                            VStack(spacing: 22) {
                                if let house = primarySavedHouse {
                                    returningHouseCard(house)
                                }
                                brandHeader(width: titleWidth)
                                Button {
                                    HouseHaptics.light()
                                    showHostGuideSheet = true
                                } label: {
                                    DirectCircuitMetaphorView()
                                        .padding(.vertical, 6)
                                }
                                .buttonStyle(.plain)
                                primaryDoors
                                hostGuidePill
                                Spacer(minLength: 24)
                            }
                            .padding(.top, 10)
                            .padding(.horizontal, 22)
                            .frame(maxWidth: 480)
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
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

    private func brandHeader(width: CGFloat) -> some View {
        VStack(spacing: 7) {
            Group {
                if let wordmark = Image(houseAsset: "HouseWordmark") {
                    wordmark
                        .renderingMode(.original)
                        .resizable()
                        .scaledToFit()
                        .frame(width: width)
                        .accessibilityLabel("Family Card House")
                } else {
                    Text("Family Card House")
                        .font(.system(size: 32, weight: .bold, design: .serif))
                        .foregroundStyle(HousePalette.textPrimary)
                        .multilineTextAlignment(.center)
                }
            }
            .accessibilityAddTraits(.isHeader)

            Text("A family Mac or Windows computer hosts the table.\nEvery phone and iPad joins free.")
                .font(.body)
                .foregroundStyle(HousePalette.textSecondary)
                .multilineTextAlignment(.center)
        }
    }

    private var primaryDoors: some View {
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
    }

    private var hostGuidePill: some View {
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
        .padding(.top, 2)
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
            return "Host computer is closed"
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

                        Text("No computer nearby right now? Pick any of the six games from Play Solo to deal offline.")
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
