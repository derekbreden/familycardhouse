import SwiftUI
import FCHMobileCore

/// Full-screen StoreKit 2 subscription destination matching App Store Shot 3:
/// poster-scale cloud artwork on a warm cream card over deep green felt,
/// three plain bullets, explicit Apple disclosure, `Subscribe · $20 / month` pill CTA,
/// and quiet `Restore Purchases · Terms · Privacy` links below.
struct AlwaysOnHouseDetailView: View {
    @Bindable var session: HouseSessionModel
    var showBackControl: Bool = true
    var onDismiss: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var exportingBackup = false
    @State private var exportedBackupURL: URL?
    @State private var backupError: String?

    private var subscriptions: CloudSubscriptionManager {
        session.cloudSubscriptions
    }

    private var priceText: String {
        subscriptions.cardPriceText
    }

    static func headerHeight(for size: CGSize) -> CGFloat {
        let isWideLandscape = size.width > 820 && size.width > size.height
        if isWideLandscape {
            return min(150, max(size.width * 316 / 1440 * 0.55, size.height * 0.21))
        }
        return max(
            size.width * 316 / 1440,
            min(176, size.width * 0.36, size.height * 0.205)
        )
    }

    var body: some View {
        FullBleedTopContainer { fullSize, topInset in
            let safeSize = CGSize(width: fullSize.width, height: max(360, fullSize.height - topInset))
            let isWideLandscape = safeSize.width > 820 && safeSize.width > safeSize.height
            let visibleHeight = Self.headerHeight(for: safeSize)
            let pageContent = VStack(spacing: 0) {
                HouseSceneHeader(.porchNight, topBleed: topInset)
                    .frame(height: visibleHeight + topInset)
                    .overlay(alignment: .topLeading) {
                        if showBackControl {
                            Button {
                                HouseHaptics.light()
                                if let onDismiss {
                                    onDismiss()
                                } else {
                                    dismiss()
                                }
                            } label: {
                                Label("Back", systemImage: "chevron.backward")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(HousePalette.brandCreamText)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 36)
                                    .background(HousePalette.brandFelt.opacity(0.88), in: Capsule(style: .circular))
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
                    }

                Spacer(minLength: 6)

                creamDetailCard(isWideLandscape: isWideLandscape)
                    .padding(.horizontal, 20)

                footerLinks
                    .padding(.top, isWideLandscape ? 12 : 16)
                    .padding(.bottom, 20)

                Spacer(minLength: 16)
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
        .navigationBarBackButtonHidden()
        #endif
        .task {
            await subscriptions.loadProduct()
        }
    }

    private func creamDetailCard(isWideLandscape: Bool) -> some View {
        VStack(spacing: isWideLandscape ? 14 : 16) {
            HostOptionArtworkView(kind: .cloud, onDarkFelt: false)
                .frame(maxWidth: isWideLandscape ? 290 : 296)
                .padding(.top, 2)

            VStack(spacing: 5) {
                Text("Always-on house")
                    .font(.system(size: isWideLandscape ? 26 : 24, weight: .bold, design: .serif))
                    .foregroundStyle(HousePalette.brandInk)

                Text(priceText)
                    .font(.system(size: isWideLandscape ? 22 : 20, weight: .heavy))
                    .foregroundStyle(HousePalette.brandCrimson)
            }

            VStack(alignment: .leading, spacing: 9) {
                bullet("Play even when your laptop is closed")
                bullet("Always open for Sunday games")
                bullet("Guests still play free")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)

            Text("Payment is charged to your Apple Account at confirmation of purchase. Subscription renews automatically each month unless canceled at least 24 hours before the end of the current period. Manage or cancel anytime in App Store Account Settings.")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(HousePalette.brandDisclosure)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if let message = subscriptions.errorMessage ?? subscriptions.statusMessage ?? backupError {
                Text(message)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle((subscriptions.errorMessage != nil || backupError != nil) ? HousePalette.brandCrimson : HousePalette.brandCardBody)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 6)
            }

            if subscriptions.isSubscribed {
                VStack(spacing: 10) {
                    Button {
                        HouseHaptics.medium()
                        session.openHostedCloudHouse()
                    } label: {
                        Text("Open always-on house")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(HousePalette.brandCreamText)
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .background(HousePalette.brandFelt, in: Capsule(style: .circular))
                    }
                    .buttonStyle(FirstSightPressButtonStyle())

                    Button {
                        HouseHaptics.light()
                        Task { await subscriptions.showManageSubscriptions() }
                    } label: {
                        Text("Manage subscription")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(HousePalette.brandFelt)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(RoomRowPressStyle())
                }
            } else {
                VStack(spacing: 10) {
                    Button {
                        HouseHaptics.medium()
                        Task {
                            if subscriptions.hasLoadedProduct {
                                await session.subscribeToAlwaysOnHouse()
                            } else {
                                await subscriptions.loadProduct()
                                if subscriptions.hasLoadedProduct {
                                    await session.subscribeToAlwaysOnHouse()
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 10) {
                            if subscriptions.isBusy || subscriptions.isProductLoading {
                                ProgressView()
                                    .tint(HousePalette.brandCreamText)
                            }
                            Text(subscribeButtonTitle)
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(HousePalette.brandCreamText)
                        }
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(HousePalette.brandFelt, in: Capsule(style: .circular))
                    }
                    .buttonStyle(FirstSightPressButtonStyle())
                    .disabled(subscriptions.isBusy || subscriptions.isProductLoading)

                    if subscriptions.hasExpiredHostedHouse, let hosted = subscriptions.activeHostedHouse {
                        if let exportedBackupURL {
                            ShareLink(item: exportedBackupURL) {
                                Text("Share \(exportedBackupURL.lastPathComponent)")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(HousePalette.brandFelt)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 44)
                            }
                        } else {
                            Button {
                                HouseHaptics.light()
                                exportingBackup = true
                                backupError = nil
                                Task {
                                    defer { exportingBackup = false }
                                    do {
                                        exportedBackupURL = try await subscriptions.exportBackupFileURL(
                                            for: hosted.houseName,
                                            fallbackHouseID: hosted.houseID
                                        )
                                    } catch {
                                        backupError = error.localizedDescription
                                    }
                                }
                            } label: {
                                Text(exportingBackup ? "Preparing backup…" : "Download .fchhouse backup")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(HousePalette.brandFelt)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(RoomRowPressStyle())
                            .disabled(exportingBackup)
                        }

                        HStack(spacing: 14) {
                            Button {
                                HouseHaptics.light()
                                Task { await subscriptions.showManageSubscriptions() }
                            } label: {
                                Text("Manage subscription")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(HousePalette.brandFelt)
                                    .frame(minHeight: 40)
                            }
                            .buttonStyle(RoomRowPressStyle())

                            Button {
                                HouseHaptics.light()
                                exportedBackupURL = nil
                                backupError = nil
                                subscriptions.clearStoredHouse()
                            } label: {
                                Text("Remove from device")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(HousePalette.brandCrimson)
                                    .frame(minHeight: 40)
                            }
                            .buttonStyle(RoomRowPressStyle())
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, isWideLandscape ? 20 : 24)
        .frame(maxWidth: 440)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(HousePalette.brandCreamCard)
                .shadow(color: Color.black.opacity(0.28), radius: 16, y: 6)
        )
    }

    private var subscribeButtonTitle: String {
        switch subscriptions.state {
        case .loadingProduct:
            return "Loading App Store price…"
        case .purchasing:
            return "Confirming with Apple…"
        case .provisioning:
            return "Opening your house…"
        case .restoring:
            return "Restoring…"
        default:
            guard subscriptions.hasLoadedProduct else {
                return "Check App Store availability"
            }
            let verb = subscriptions.hasExpiredHostedHouse ? "Re-subscribe" : "Subscribe"
            return "\(verb) · \(subscriptions.displayPrice)"
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("•")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(HousePalette.brandCardBody)
            Text(text)
                .font(.system(size: 15.5, weight: .medium))
                .foregroundStyle(HousePalette.brandCardBody)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footerLinks: some View {
        let restore = Button {
            HouseHaptics.light()
            Task { await session.restoreAlwaysOnHouse() }
        } label: {
            Text("Restore Purchases")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(HousePalette.brandCreamText.opacity(0.90))
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(FeltChromePressStyle())
        .disabled(subscriptions.isBusy)

        let terms = Button {
            openURL(CloudSubscriptionManager.termsURL)
        } label: {
            Text("Terms")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(HousePalette.brandCreamText.opacity(0.90))
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(FeltChromePressStyle())
        .accessibilityAddTraits(.isLink)

        let privacy = Button {
            openURL(CloudSubscriptionManager.privacyURL)
        } label: {
            Text("Privacy")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(HousePalette.brandCreamText.opacity(0.90))
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(FeltChromePressStyle())
        .accessibilityAddTraits(.isLink)

        let dot = Text("·")
            .foregroundStyle(HousePalette.brandBridgeText.opacity(0.6))
            .accessibilityHidden(true)

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                restore
                dot
                terms
                dot
                privacy
            }
            .fixedSize(horizontal: true, vertical: false)

            VStack(spacing: 4) {
                restore
                HStack(spacing: 14) {
                    terms
                    dot
                    privacy
                }
            }

            VStack(spacing: 2) {
                restore
                terms
                privacy
            }
        }
        .padding(.horizontal, 20)
    }
}

/// Deterministic App Store Shot 2 canvas: borderless, full-opacity `At your house`
/// directly on deep green felt with ZERO card background, ZERO border, ZERO price,
/// and ZERO CTA button — locked to the exact vertical grid of `AlwaysOnHouseDetailView`
/// so Shot 2 and Shot 3 align cleanly side-by-side in App Store search results.
struct AtYourHouseContrastCanvasView: View {
    var body: some View {
        FullBleedTopContainer { fullSize, topInset in
            let safeSize = CGSize(width: fullSize.width, height: max(360, fullSize.height - topInset))
            let isWideLandscape = safeSize.width > 820 && safeSize.width > safeSize.height
            let visibleHeight = AlwaysOnHouseDetailView.headerHeight(for: safeSize)
            VStack(spacing: 0) {
                HouseSceneHeader(.sunsetValley, topBleed: topInset)
                    .frame(height: visibleHeight + topInset)

                Spacer(minLength: 6)

                VStack(spacing: isWideLandscape ? 14 : 16) {
                    HostOptionArtworkView(kind: .laptop, onDarkFelt: true)
                        .frame(maxWidth: isWideLandscape ? 290 : 296)
                        .padding(.top, 2)

                    VStack(spacing: 5) {
                        Text("At your house")
                            .font(.system(size: isWideLandscape ? 26 : 24, weight: .bold, design: .serif))
                            .foregroundStyle(HousePalette.brandCreamText)
                            .accessibilityAddTraits(.isHeader)

                        Text("On your laptop")
                            .font(.system(size: isWideLandscape ? 20 : 18, weight: .bold))
                            .foregroundStyle(HousePalette.brandWarmGold)
                    }

                    VStack(alignment: .leading, spacing: 9) {
                        feltBullet("Your computer runs the table")
                        feltBullet("Keep laptop awake while playing")
                        feltBullet("Guests join free in browser or app")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 6)

                    // Open felt counterbalance matching Shot 3's disclosure + CTA height (zero box, zero button)
                    VStack(spacing: 0) {
                        Text("Join free from any host’s invite")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(HousePalette.brandSageText)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .frame(height: isWideLandscape ? 104 : 112)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, isWideLandscape ? 20 : 24)
                .frame(maxWidth: 440)
                .padding(.horizontal, 20)

                // Balance footerLinks height from Shot 3 so artwork + headings lock onto the exact same horizontal rail
                Color.clear
                    .frame(height: isWideLandscape ? 58 : 62)
                    .padding(.top, isWideLandscape ? 12 : 16)
                    .padding(.bottom, 20)
                    .accessibilityHidden(true)

                Spacer(minLength: 16)
            }
            .frame(minHeight: fullSize.height, alignment: .top)
            .frame(maxWidth: .infinity)
        }
        .background(FeltBackgroundView(style: .houseMelt))
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private func feltBullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("•")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(HousePalette.brandBridgeText)
            Text(text)
                .font(.system(size: 15.5, weight: .medium))
                .foregroundStyle(HousePalette.brandBridgeText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Subtle tactile press feedback for elevated First-Sight buttons (Gold Play, Cream Always-on card, Deep-felt Subscribe pill).
struct FirstSightPressButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && isEnabled && !reduceMotion ? 0.98 : 1.0)
            .opacity(isEnabled ? (configuration.isPressed ? 0.93 : 1.0) : 0.72)
            .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 0.8), value: configuration.isPressed)
    }
}
