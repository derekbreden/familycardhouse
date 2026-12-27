import SwiftUI
import FCHMobileCore

/// First-Sight Cold Launch & Returning Family Home screen:
/// - Full-bleed green baize felt (`#0A4141` / `#08241D`), Ace-of-Hearts mark + cream wordmark
/// - Path A: Warm-gold `Play` button (`All 6 games · Free offline`)
/// - Bridge: `One host opens it · Everyone else plays free`
/// - Paths B & C figure-ground contrast at 100% opacity:
///   - Left: borderless `At your house` directly on felt (NOT a button, zero background/price/CTA)
///   - Right: elevated warm-cream `Always-on house` card button (`$20 / month` StoreKit 2)
/// - Path D: quiet bottom `Already invited? Join a table` link
/// - Returning live card appears ONLY when a saved family table or active Always-on house exists.
/// - Zero top-corner settings clutter on the front door.
struct WelcomeHomeView: View {
    @Bindable var session: HouseSessionModel
    var returnToPlay: (() -> Void)? = nil

    private var primarySavedHouse: HouseBookmark? {
        session.savedHouses.first(where: { session.houseLiveStatus[$0.id] == .online })
            ?? session.savedHouses.first
    }

    private var activeHostedHouse: HostedHouseRecord? {
        session.cloudSubscriptions.activeHostedHouse
    }

    private var hasReturningBanner: Bool {
        activeHostedHouse != nil || primarySavedHouse != nil
    }

    var body: some View {
        FullBleedTopContainer { fullSize, topInset in
            let safeHeight = max(360, fullSize.height - topInset)
            let isWideLandscape = fullSize.width > 820 && fullSize.width > fullSize.height
            let isTablet = fullSize.width >= 680
            let pageContent = VStack(spacing: 0) {
                if let returnToPlay {
                    familyLayout(
                        isTablet: isTablet,
                        narrow: fullSize.width < 360,
                        availableWidth: fullSize.width,
                        availableHeight: fullSize.height,
                        topInset: topInset,
                        back: returnToPlay
                    )
                } else if isWideLandscape {
                    landscapeLayout(
                        availableWidth: fullSize.width,
                        availableHeight: max(420, fullSize.height),
                        topInset: topInset
                    )
                } else {
                    portraitLayout(
                        isTablet: isTablet,
                        narrow: fullSize.width < 360,
                        availableWidth: fullSize.width,
                        availableHeight: fullSize.height,
                        safeHeight: safeHeight,
                        topInset: topInset
                    )
                }
            }
            .frame(minHeight: fullSize.height, alignment: .top)
            .frame(maxWidth: .infinity)

            ViewThatFits(in: .vertical) {
                pageContent
                ScrollView {
                    pageContent
                }
                .scrollBounceBehavior(.basedOnSize)
                .ignoresSafeArea(edges: .top)
            }
        }
        .background(FeltBackgroundView(style: .houseMelt))
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .task { await session.refreshHouseStatuses() }
    }

    private func familyLayout(
        isTablet: Bool,
        narrow: Bool,
        availableWidth: CGFloat,
        availableHeight: CGFloat,
        topInset: CGFloat,
        back: @escaping () -> Void
    ) -> some View {
        let visibleHeight = max(
            availableWidth * 316 / 1440,
            min(198, availableWidth * 0.315, (availableHeight - topInset) * 0.25)
        )
        return VStack(spacing: 0) {
            HouseSceneHeader(.sunsetValley, topBleed: topInset)
                .frame(height: visibleHeight + topInset)
                .overlay(alignment: .topLeading) {
                    Button {
                        HouseHaptics.light()
                        back()
                    } label: {
                        Label("Play", systemImage: "chevron.backward")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(HousePalette.brandCreamText)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 36)
                            .background(HousePalette.brandFelt.opacity(0.90), in: Capsule(style: .circular))
                            .overlay(
                                Capsule(style: .circular)
                                    .strokeBorder(HousePalette.brandCreamText.opacity(0.22), lineWidth: 1)
                            )
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(FeltChromePressStyle(cornerRadius: 22))
                    .padding(.leading, 12)
                    .padding(.top, topInset + 4)
                }

            VStack(spacing: 0) {
                Text("Play together")
                    .font(.system(.largeTitle, design: .serif, weight: .semibold))
                    .foregroundStyle(HousePalette.brandCreamText)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 8)
                Text("Open a game and text its link. Guests join free on video in their browser or app.")
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(HousePalette.brandBridgeText)
                    .frame(maxWidth: 348)
                    .padding(.top, 8)
                    .padding(.bottom, 22)
                if hasReturningBanner {
                    returningBannerView.padding(.bottom, 16)
                }
                hostContrastRow(isTablet: isTablet, narrow: narrow)
                joinLinkFooter(isTablet: isTablet).padding(.top, 18)
                Spacer(minLength: 24)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: isTablet ? 480 : 390)
        }
        .frame(maxWidth: .infinity, minHeight: availableHeight, alignment: .top)
    }

    // MARK: - Portrait Composition (iPhone & iPad Portrait — Option C Sunset Crown)

    private func portraitLayout(
        isTablet: Bool,
        narrow: Bool,
        availableWidth: CGFloat,
        availableHeight: CGFloat,
        safeHeight: CGFloat,
        topInset: CGFloat
    ) -> some View {
        let contentMaxWidth: CGFloat = isTablet ? 480 : 390
        let visibleCrown = isTablet
            ? max(availableWidth * 316 / 1440, min(164, safeHeight * 0.17))
            : min(118, max(106, availableWidth * 0.285))
        return VStack(spacing: 0) {
            HouseSceneHeader(.sunsetValley, topBleed: topInset)
                .frame(height: visibleCrown + topInset)

            VStack(spacing: 0) {
                if hasReturningBanner {
                    returningBannerView
                        .padding(.top, 8)
                        .padding(.bottom, 10)
                }

                Spacer(minLength: hasReturningBanner ? 4 : 8)

                brandHeader(isTablet: isTablet)
                    .padding(.bottom, isTablet ? 20 : 14)

                playPrimaryButton(isTablet: isTablet)
                    .padding(.bottom, isTablet ? 18 : 14)

                bridgeLine(isTablet: isTablet)
                    .padding(.bottom, isTablet ? 16 : 12)

                hostContrastRow(isTablet: isTablet, narrow: narrow)

                joinLinkFooter(isTablet: isTablet)
                    .padding(.top, isTablet ? 16 : 12)
                    .padding(.bottom, 14)

                Spacer(minLength: 8)
            }
            .padding(.horizontal, isTablet ? 28 : 20)
            .frame(maxWidth: contentMaxWidth)
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: availableHeight, alignment: .top)
    }

    // MARK: - iPad Landscape Balanced Two-Column Composition

    private func landscapeLayout(availableWidth: CGFloat, availableHeight: CGFloat, topInset: CGFloat) -> some View {
        let visibleCrown = min(156, max(availableWidth * 316 / 1440 * 0.55, (availableHeight - topInset) * 0.20))
        return VStack(spacing: 0) {
            HouseSceneHeader(.sunsetValley, topBleed: topInset)
                .frame(height: visibleCrown + topInset)

            Spacer(minLength: 10)

            HStack(alignment: .center, spacing: 48) {
                VStack(spacing: 20) {
                    brandHeader(isTablet: true)
                    playPrimaryButton(isTablet: true)
                }
                .frame(maxWidth: 380)

                VStack(spacing: 16) {
                    if hasReturningBanner {
                        returningBannerView
                    }
                    bridgeLine(isTablet: true)
                    hostContrastRow(isTablet: true)
                    joinLinkFooter(isTablet: true)
                        .padding(.top, 4)
                }
                .frame(maxWidth: 460)
            }
            .padding(.horizontal, 40)
            .padding(.bottom, 20)
            .frame(maxWidth: 960)

            Spacer(minLength: 12)
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: availableHeight, alignment: .top)
    }

    // MARK: - Returning Organizer or Returning Guest Card (Absent on Cold Launch)

    @ViewBuilder
    private var returningBannerView: some View {
        if let hosted = activeHostedHouse {
            let expired = session.cloudSubscriptions.hasExpiredHostedHouse
            returningCard(
                title: hosted.houseName,
                subtitle: expired ? "Subscription ended" : (hosted.publicDoorDisplay ?? "Always open"),
                cta: expired ? "Manage" : "Open house",
                isLive: !expired,
                isOffline: expired
            ) {
                HouseHaptics.light()
                if expired {
                    session.openAlwaysOnDetail()
                } else {
                    session.openHostedCloudHouse()
                }
            }
        } else if let house = primarySavedHouse {
            let live = session.houseLiveStatus[house.id] ?? .checking
            returningCard(
                title: house.savedName,
                subtitle: returningStatusText(for: house, status: live),
                cta: "Sit down",
                isLive: live == .online,
                isOffline: live == .offline
            ) {
                HouseHaptics.light()
                session.openSavedBookmark(house)
            }
        }
    }

    private func returningCard(
        title: String,
        subtitle: String,
        cta: String,
        isLive: Bool,
        isOffline: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Circle()
                    .fill(
                        isLive
                            ? HousePalette.liveEmerald
                            : (isOffline ? HousePalette.textMuted.opacity(0.60) : HousePalette.brandWarmGold.opacity(0.65))
                    )
                    .frame(width: 9, height: 9)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(HousePalette.brandCreamText)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(HousePalette.brandSageText)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                HStack(spacing: 4) {
                    Text(cta)
                        .font(.system(size: 14, weight: .bold))
                    Image(systemName: "arrow.right")
                        .font(.system(size: 12.5, weight: .bold))
                }
                .foregroundStyle(isOffline ? HousePalette.brandCreamText.opacity(0.90) : HousePalette.brandInk)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    isOffline ? HousePalette.raised.opacity(0.88) : HousePalette.brandPlayGold,
                    in: Capsule(style: .circular)
                )
                .overlay {
                    if isOffline {
                        Capsule(style: .circular)
                            .strokeBorder(HousePalette.brandCreamText.opacity(0.24), lineWidth: 1)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(HousePalette.well.opacity(0.62), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(HousePalette.brandCreamText.opacity(0.18), lineWidth: 1)
            )
        }
        .buttonStyle(FirstSightPressButtonStyle())
    }

    private func returningStatusText(for house: HouseBookmark, status: HouseLiveStatus) -> String {
        switch status {
        case .checking:
            return "Checking the table…"
        case .online:
            if let game = session.housePresence[house.id]?.activeGame {
                return "\(game.shortTitle) in progress"
            }
            return "Open now"
        case .offline:
            return "Table closed"
        }
    }

    // MARK: - Brand Header (Ace-of-Hearts HouseMark + Cream Wordmark)

    private func brandHeader(isTablet: Bool) -> some View {
        VStack(spacing: isTablet ? 6 : 4) {
            HouseAceMarkView()
                .frame(width: isTablet ? 70 : 54, height: isTablet ? 70 : 54)

            HouseWordmarkView(color: HousePalette.brandCreamText)
                .frame(width: isTablet ? 236 : 196)
        }
    }

    // MARK: - Path A: Prominent Warm-Gold Play Button

    private func playPrimaryButton(isTablet: Bool) -> some View {
        Button {
            HouseHaptics.light()
            session.openGameShelf()
        } label: {
            VStack(spacing: 3) {
                Text("Play")
                    .font(.system(size: isTablet ? 26 : 23, weight: .heavy))
                    .foregroundStyle(HousePalette.brandInk)

                Text("All 6 games · Free offline")
                    .font(.system(size: isTablet ? 14.5 : 13.5, weight: .semibold))
                    .foregroundStyle(HousePalette.brandPlaySubInk)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, isTablet ? 18 : 15)
            .background(
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(HousePalette.brandPlayGold)
                    Rectangle()
                        .fill(HousePalette.brandPlayGoldEdge)
                        .frame(height: 5)
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: Color.black.opacity(0.24), radius: 10, y: 4)
            )
        }
        .buttonStyle(FirstSightPressButtonStyle())
    }

    // MARK: - Bridge Line

    private func bridgeLine(isTablet: Bool) -> some View {
        Text("One host opens it · Everyone else plays free")
            .font(.system(size: isTablet ? 15 : 13.5, weight: .semibold))
            .foregroundStyle(HousePalette.brandBridgeText)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.88)
    }

    // MARK: - Paths B & C: Side-by-Side Figure-Ground Contrast (100% Opacity)

    private func hostContrastRow(isTablet: Bool, narrow: Bool = false) -> some View {
        let artworkHeight: CGFloat = isTablet ? 72 : 58
        let titleSize: CGFloat = isTablet ? 17 : (narrow ? 13 : 15.5)
        let accentSize: CGFloat = isTablet ? 15 : 13.5
        let priceSize: CGFloat = isTablet ? 16 : 14.5
        let detailSize: CGFloat = isTablet ? 13.5 : (narrow ? 11.5 : 12)

        return HStack(alignment: .top, spacing: isTablet ? 16 : 10) {
            // LEFT (Path B): NOT A BUTTON — calm informational note directly on felt.
            // Zero card background, zero border, zero price, zero CTA button.
            VStack(spacing: 0) {
                HostOptionArtworkView(kind: .laptop, onDarkFelt: true)
                    .frame(height: artworkHeight)
                    .padding(.bottom, 12)

                Text("At your house")
                    .font(.system(size: titleSize, weight: .bold))
                    .foregroundStyle(HousePalette.brandCreamText.opacity(0.92))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Text("On your laptop")
                    .font(.system(size: accentSize, weight: .semibold))
                    .foregroundStyle(HousePalette.brandBridgeText)
                    .padding(.top, 5)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                VStack(spacing: 2) {
                    Text("Your computer runs the table")
                    Text("Keep it awake")
                }
                .font(.system(size: detailSize, weight: .medium))
                .foregroundStyle(HousePalette.brandSageText.opacity(0.92))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)

                Rectangle()
                    .fill(HousePalette.brandCreamText.opacity(0.16))
                    .frame(width: 44, height: 1)
                    .padding(.top, 9)

                Text("Join free from any host’s invite")
                    .foregroundStyle(HousePalette.brandSageText.opacity(0.92))
                    .font(.system(size: max(11, detailSize - 0.5), weight: .medium))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 7)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("At your house. On your laptop. Your computer runs the table. Keep it awake. Join free from any host’s invite.")

            // RIGHT (Path C): IS A BUTTON — elevated warm cream card at 100% opacity.
            Button {
                HouseHaptics.light()
                if session.cloudSubscriptions.isSubscribed {
                    session.openHostedCloudHouse()
                } else {
                    session.openAlwaysOnDetail()
                }
            } label: {
                VStack(spacing: 0) {
                    HostOptionArtworkView(kind: .cloud, onDarkFelt: false)
                        .frame(height: artworkHeight)
                        .padding(.bottom, 12)

                    Text("Always-on house")
                        .font(.system(size: titleSize, weight: .heavy))
                        .foregroundStyle(HousePalette.brandInk)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)

                    Text(session.cloudSubscriptions.cardPriceText)
                        .font(.system(size: priceSize, weight: .heavy))
                        .foregroundStyle(HousePalette.brandCrimson)
                        .padding(.top, 5)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    VStack(spacing: 2) {
                        Text("Play even when")
                        Text("your laptop is closed")
                    }
                    .font(.system(size: detailSize, weight: .medium))
                    .foregroundStyle(HousePalette.brandCardSubtle)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)

                    HStack(spacing: 3) {
                        Text(session.cloudSubscriptions.isSubscribed ? "Open house" : (session.cloudSubscriptions.hasExpiredHostedHouse ? "Manage" : "Details"))
                        Image(systemName: "chevron.forward")
                            .font(.system(size: max(10, detailSize - 1.5), weight: .bold))
                    }
                    .font(.system(size: max(11.5, detailSize), weight: .bold))
                    .foregroundStyle(HousePalette.brandFelt)
                    .padding(.top, 9)
                }
                .padding(.horizontal, narrow ? 5 : 10)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(HousePalette.brandCreamCard)
                        .shadow(color: Color.black.opacity(0.24), radius: 12, y: 4)
                )
            }
            .buttonStyle(FirstSightPressButtonStyle())
            .accessibilityHint("Opens Always-on house details and subscription")
        }
    }

    // MARK: - Path D: Subtle Join Link

    private func joinLinkFooter(isTablet: Bool) -> some View {
        Button {
            HouseHaptics.light()
            session.openJoinTable()
        } label: {
            (
                Text("Already invited? ")
                    .foregroundStyle(HousePalette.brandBridgeText)
                + Text("Join a table")
                    .fontWeight(.bold)
                    .underline()
                    .foregroundStyle(HousePalette.brandCreamText)
            )
            .font(.system(size: isTablet ? 16 : 14.5, weight: .medium))
            .frame(minHeight: 48)
            .padding(.horizontal, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(FeltChromePressStyle())
    }
}
