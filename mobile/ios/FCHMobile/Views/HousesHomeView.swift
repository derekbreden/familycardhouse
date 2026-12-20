import SwiftUI
import FCHMobileCore

/// First screen of Family Card House — designed to feel like arriving at a warm family card table.
/// Surfaces family presence in live houses, keeps technical hostnames quiet, avoids repetitive metaphors,
/// and maintains generous Grandpa-readable typography throughout.
struct HousesHomeView: View {
    @Bindable var session: HouseSessionModel
    var onOpenDemo: () -> Void
    var onOpenSavedHouse: (HouseBookmark) -> Void

    private var openHouseHero: HouseBookmark? {
        session.savedHouses.first { session.houseLiveStatus[$0.id] == .online }
    }

    private var secondarySavedHouses: [HouseBookmark] {
        guard let hero = openHouseHero else { return session.savedHouses }
        return session.savedHouses.filter { $0.id != hero.id }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                FeltBackgroundView()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: openHouseHero == nil ? 22 : 16) {
                        heroHeader
                            .padding(.top, session.savedHouses.isEmpty ? 36 : 8)

                        if let hero = openHouseHero {
                            liveHouseHeroCard(hero)
                        }

                        if !secondarySavedHouses.isEmpty {
                            savedHousesList(secondarySavedHouses)
                        }

                        joinActionsSection(hasLiveHero: openHouseHero != nil)

                        sampleTableRow
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 108)
                    .frame(maxWidth: 480)
                    .frame(maxWidth: .infinity)
                }
            }
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .task {
                await session.refreshHouseStatuses()
                session.checkClipboardSilently()
            }
        }
    }

    // MARK: - Brand Crest (Matching AppIcon 1:1)

    private var heroHeader: some View {
        VStack(spacing: 14) {
            ZStack {
                PlayingCardBackView(style: .burgundy, width: 48)
                    .rotationEffect(.degrees(-17))
                    .offset(x: -17, y: 4)

                PlayingCardView(
                    card: .standard(suit: .hearts, rank: 14),
                    prefs: session.personalPrefs,
                    size: .crest
                )
                .rotationEffect(.degrees(11))
                .offset(x: 13, y: -2)
            }
            .frame(height: 80)
            .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text("Family Card House")
                    .font(.system(size: 32, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)
                    .multilineTextAlignment(.center)

                Text("Pull up a chair at your family’s table.")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(HousePalette.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    // MARK: - Live Open House Hero (Warm Family Presence First, Technical Hostnames Quiet)

    private func liveHouseHeroCard(_ bookmark: HouseBookmark) -> some View {
        let presence = session.housePresence[bookmark.id]
        let seated = presence?.seatedNames ?? []
        let gameName = presence?.activeGame

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Circle()
                    .fill(HousePalette.liveEmerald)
                    .frame(width: 9, height: 9)
                    .shadow(color: HousePalette.liveEmerald.opacity(0.70), radius: 5)

                Text("Open now")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HousePalette.liveEmerald)

                if let gameName, !gameName.isEmpty {
                    Text("·")
                        .foregroundStyle(HousePalette.textMuted)
                    Text(gameName)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(HousePalette.textSecondary)
                }

                Spacer()
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(bookmark.name)
                    .font(.system(size: 26, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.textPrimary)

                if !seated.isEmpty {
                    HStack(spacing: 10) {
                        HStack(spacing: -8) {
                            ForEach(Array(seated.prefix(4).enumerated()), id: \.offset) { idx, name in
                                Circle()
                                    .fill(seatMedallionColor(idx))
                                    .frame(width: 28, height: 28)
                                    .overlay(
                                        Text(String(name.prefix(1)).uppercased())
                                            .font(.system(size: 12.5, weight: .bold, design: .serif))
                                            .foregroundStyle(HousePalette.cardIvory)
                                    )
                                    .overlay(Circle().strokeBorder(HousePalette.well, lineWidth: 2))
                            }
                        }

                        Text(seatedSummary(seated))
                            .font(.subheadline)
                            .foregroundStyle(HousePalette.textSecondary)
                            .lineLimit(1)
                    }
                } else {
                    Text("The table is open and waiting.")
                        .font(.subheadline)
                        .foregroundStyle(HousePalette.textSecondary)
                }
            }

            Button {
                HouseHaptics.medium()
                onOpenSavedHouse(bookmark)
            } label: {
                HStack(spacing: 8) {
                    Text("Sit Down")
                    Image(systemName: "arrow.right")
                        .font(.subheadline.weight(.semibold))
                }
            }
            .buttonStyle(BrassPrimaryButtonStyle())
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: HousePalette.outerRadius, style: .continuous)
                .fill(HousePalette.well.opacity(0.84))
        )
        .overlay(
            RoundedRectangle(cornerRadius: HousePalette.outerRadius, style: .continuous)
                .strokeBorder(HousePalette.brass.opacity(0.45), lineWidth: 1.2)
        )
        .contextMenu {
            Button(role: .destructive) {
                session.removeBookmark(bookmark)
            } label: {
                Label("Forget House", systemImage: "trash")
            }
        }
    }

    private func seatMedallionColor(_ index: Int) -> Color {
        [HousePalette.backBurgundy, HousePalette.backMidnight, HousePalette.backPine, HousePalette.backOchre][index % 4]
    }

    private func seatedSummary(_ names: [String]) -> String {
        switch names.count {
        case 0: return ""
        case 1: return "\(names[0]) is at the table"
        case 2: return "\(names[0]) and \(names[1]) are seated"
        case 3: return "\(names[0]), \(names[1]) & \(names[2]) are seated"
        default: return "\(names[0]), \(names[1]) & \(names.count - 2) more seated"
        }
    }

    // MARK: - Other Saved Houses (Human Status, Zero Raw Hostname Clutter)

    private func savedHousesList(_ bookmarks: [HouseBookmark]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionCaption(openHouseHero == nil ? "YOUR HOUSES" : "OTHER HOUSES")

            VStack(spacing: 0) {
                ForEach(Array(bookmarks.enumerated()), id: \.element.id) { index, bookmark in
                    let liveStatus = session.houseLiveStatus[bookmark.id]
                    Button {
                        HouseHaptics.light()
                        onOpenSavedHouse(bookmark)
                    } label: {
                        HStack(spacing: 12) {
                            statusIndicator(liveStatus)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(bookmark.name)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(HousePalette.textPrimary)
                                    .lineLimit(1)
                                Text(statusSubtitle(for: bookmark, status: liveStatus))
                                    .font(.subheadline)
                                    .foregroundStyle(HousePalette.textMuted)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 8)

                            Image(systemName: "chevron.right")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(HousePalette.textMuted)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) {
                            session.removeBookmark(bookmark)
                        } label: {
                            Label("Forget House", systemImage: "trash")
                        }
                    }

                    if index < bookmarks.count - 1 {
                        Rectangle()
                            .fill(HousePalette.hairline)
                            .frame(height: 1)
                            .padding(.leading, 38)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: HousePalette.outerRadius, style: .continuous)
                    .fill(HousePalette.well.opacity(0.74))
            )
            .overlay(
                RoundedRectangle(cornerRadius: HousePalette.outerRadius, style: .continuous)
                    .strokeBorder(HousePalette.hairline, lineWidth: 1)
            )
        }
    }

    @ViewBuilder
    private func statusIndicator(_ status: HouseLiveStatus?) -> some View {
        switch status {
        case .online:
            Circle()
                .fill(HousePalette.liveEmerald)
                .frame(width: 9, height: 9)
        case .checking:
            Circle()
                .fill(HousePalette.brass.opacity(0.75))
                .frame(width: 9, height: 9)
        case .offline, .none:
            Circle()
                .strokeBorder(HousePalette.textMuted.opacity(0.65), lineWidth: 1.5)
                .frame(width: 9, height: 9)
        }
    }

    private func statusSubtitle(for bookmark: HouseBookmark, status: HouseLiveStatus?) -> String {
        switch status {
        case .online: return "Open now"
        case .checking: return "Checking table…"
        case .offline, .none: return "Not open right now"
        }
    }

    // MARK: - Join a Table Actions (Matched Icon Weight & Clear Hierarchy)

    private func joinActionsSection(hasLiveHero: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionCaption("JOIN A HOUSE")

            if hasLiveHero {
                HStack(spacing: 10) {
                    Button {
                        HouseHaptics.light()
                        session.showQRScanner = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "qrcode.viewfinder")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(HousePalette.brass)
                            Text("Scan QR")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(HousePalette.textPrimary)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                    }
                    .buttonStyle(FeltRaisedButtonStyle())

                    Button {
                        HouseHaptics.light()
                        session.inviteErrorMessage = nil
                        session.showJoinSheet = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "link")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(HousePalette.brass)
                            Text("Invite Link")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(HousePalette.textPrimary)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                    }
                    .buttonStyle(FeltRaisedButtonStyle())
                }
            } else {
                Button {
                    HouseHaptics.light()
                    session.showQRScanner = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "qrcode.viewfinder")
                            .font(.system(size: 18, weight: .semibold))
                        Text("Scan Table QR")
                    }
                }
                .buttonStyle(BrassPrimaryButtonStyle())

                Button {
                    HouseHaptics.light()
                    session.inviteErrorMessage = nil
                    session.showJoinSheet = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "link")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(HousePalette.brass)
                        Text("Enter Invite Link")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(HousePalette.textPrimary)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                }
                .buttonStyle(FeltRaisedButtonStyle())
            }

            if let error = session.inviteErrorMessage, !session.showJoinSheet {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.subheadline)
                    Text(error)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(HousePalette.alertCoral)
                .padding(.horizontal, 4)
            }
        }
    }

    // MARK: - Sample Table Card (Zero Misleading Live Dot, Distinctive 4-Suit Brass Emblem)

    private var sampleTableRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionCaption("EXPLORE SOLO")

            Button {
                HouseHaptics.light()
                onOpenDemo()
            } label: {
                HStack(spacing: 14) {
                    fourSuitMedallion

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Sample Table")
                            .font(.system(size: 19, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.textPrimary)
                        Text("Try all six family games anytime — no invite needed.")
                            .font(.subheadline)
                            .foregroundStyle(HousePalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 6)

                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HousePalette.textMuted)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 15)
                .background(
                    RoundedRectangle(cornerRadius: HousePalette.outerRadius, style: .continuous)
                        .fill(HousePalette.well.opacity(0.76))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: HousePalette.outerRadius, style: .continuous)
                        .strokeBorder(HousePalette.hairline, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var fourSuitMedallion: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(HousePalette.raised.opacity(0.75))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(HousePalette.brass.opacity(0.35), lineWidth: 1)
                )
            VStack(spacing: 3) {
                HStack(spacing: 5) {
                    Image(systemName: "suit.spade.fill")
                        .foregroundStyle(HousePalette.textPrimary)
                    Image(systemName: "suit.heart.fill")
                        .foregroundStyle(HousePalette.alertCoral)
                }
                HStack(spacing: 5) {
                    Image(systemName: "suit.diamond.fill")
                        .foregroundStyle(HousePalette.brass)
                    Image(systemName: "suit.club.fill")
                        .foregroundStyle(HousePalette.textPrimary)
                }
            }
            .font(.system(size: 12, weight: .semibold))
        }
        .frame(width: 46, height: 46)
        .accessibilityHidden(true)
    }

    private func sectionCaption(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .tracking(0.8)
            .foregroundStyle(HousePalette.textMuted)
            .padding(.horizontal, 4)
    }
}
