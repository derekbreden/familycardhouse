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

    private var subscriptions: CloudSubscriptionManager {
        session.cloudSubscriptions
    }

    private var priceText: String {
        subscriptions.displayPrice
    }

    var body: some View {
        GeometryReader { geo in
            let isWideLandscape = geo.size.width > 820 && geo.size.width > geo.size.height
            let pageContent = VStack(spacing: 0) {
                if showBackControl {
                    HStack {
                        Button {
                            HouseHaptics.light()
                            if let onDismiss {
                                onDismiss()
                            } else {
                                dismiss()
                            }
                        } label: {
                            Label("Back", systemImage: "chevron.backward")
                                .font(.body.weight(.medium))
                                .foregroundStyle(HousePalette.brandCreamText)
                                .padding(.horizontal, 8)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(FeltChromePressStyle())
                        Spacer()
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                }

                Spacer(minLength: showBackControl ? 14 : 28)

                creamDetailCard(isWideLandscape: isWideLandscape)
                    .padding(.horizontal, 20)

                footerLinks
                    .padding(.top, isWideLandscape ? 14 : 18)
                    .padding(.bottom, 22)

                Spacer(minLength: 24)
            }
            .frame(minHeight: geo.size.height)
            .frame(maxWidth: .infinity)

            ViewThatFits(in: .vertical) {
                pageContent
                ScrollView {
                    pageContent
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .background(FeltBackgroundView(style: .house))
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden()
        #endif
        .task {
            await subscriptions.loadProduct()
        }
    }

    private func creamDetailCard(isWideLandscape: Bool) -> some View {
        VStack(spacing: isWideLandscape ? 14 : 18) {
            HostOptionArtworkView(kind: .cloud, onDarkFelt: false)
                .frame(maxWidth: isWideLandscape ? 300 : 310)
                .padding(.top, 4)

            VStack(spacing: 5) {
                Text("Always-on house")
                    .font(.system(size: isWideLandscape ? 25 : 23, weight: .heavy))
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

            Text("Renews monthly until canceled · Cancel anytime in Apple Settings")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(HousePalette.brandDisclosure)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if let message = subscriptions.errorMessage ?? subscriptions.statusMessage {
                Text(message)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(subscriptions.errorMessage != nil ? HousePalette.brandCrimson : HousePalette.brandCardBody)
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
                Button {
                    HouseHaptics.medium()
                    Task { await session.subscribeToAlwaysOnHouse() }
                } label: {
                    HStack(spacing: 10) {
                        if subscriptions.isBusy {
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
                .disabled(subscriptions.isBusy)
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
        case .purchasing:
            return "Confirming with Apple…"
        case .provisioning:
            return "Opening your house…"
        case .restoring:
            return "Restoring…"
        default:
            return "Subscribe · \(priceText)"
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
        GeometryReader { geo in
            let isWideLandscape = geo.size.width > 820 && geo.size.width > geo.size.height
            VStack(spacing: 0) {
                Spacer(minLength: 28)

                VStack(spacing: isWideLandscape ? 14 : 18) {
                    HostOptionArtworkView(kind: .laptop, onDarkFelt: true)
                        .frame(maxWidth: isWideLandscape ? 300 : 310)
                        .padding(.top, 4)

                    VStack(spacing: 5) {
                        Text("At your house")
                            .font(.system(size: isWideLandscape ? 25 : 23, weight: .heavy))
                            .foregroundStyle(HousePalette.brandCreamText)
                            .accessibilityAddTraits(.isHeader)

                        Text("Mac or Windows")
                            .font(.system(size: isWideLandscape ? 20 : 18, weight: .bold))
                            .foregroundStyle(HousePalette.brandWarmGold)
                    }

                    VStack(alignment: .leading, spacing: 9) {
                        feltBullet("Mac or Windows laptop is the server")
                        feltBullet("Keep laptop awake while playing")
                        feltBullet("Guests join free in browser or app")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 6)

                    // Open felt counterbalance matching Shot 3's disclosure + CTA height (zero box, zero button)
                    VStack(spacing: 0) {
                        Text(verbatim: "Get the desktop app at familycardhouse.com")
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
                    .padding(.top, isWideLandscape ? 14 : 18)
                    .padding(.bottom, 22)
                    .accessibilityHidden(true)

                Spacer(minLength: 24)
            }
            .frame(minHeight: geo.size.height)
            .frame(maxWidth: .infinity)
        }
        .background(FeltBackgroundView(style: .house))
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
