import SwiftUI
import FCHMobileCore

enum CompanionTab: Hashable {
    case houses
    case play
    case deck
}

struct RootHouseView: View {
    @Bindable var session: HouseSessionModel
    @State private var selectedTab: CompanionTab = .houses

    var body: some View {
        Group {
            #if canImport(UIKit)
            if let bookmark = session.activeBookmark, let controller = session.webController {
                activeHouseView(bookmark: bookmark, controller: controller)
            } else {
                companionTabView
            }
            #else
            companionTabView
            #endif
        }
        .preferredColorScheme(.dark)
        .tint(HousePalette.brass)
        .sheet(isPresented: $session.showJoinSheet) {
            JoinLinkSheet(session: session)
        }
        .sheet(isPresented: $session.showQRScanner) {
            QRScannerSheet(session: session)
        }
        .sheet(isPresented: $session.showPrefsSheet) {
            MyDeckView(session: session, isPresentedAsSheet: true)
                .preferredColorScheme(.dark)
                .tint(HousePalette.brass)
        }
        .sheet(isPresented: $session.showHousesSheet) {
            SavedHousesSheet(session: session)
        }
    }

    private var companionTabView: some View {
        TabView(selection: $selectedTab) {
            HousesHomeView(
                session: session,
                onOpenDemo: { session.openDemoHouse() },
                onOpenSavedHouse: { session.openBookmark($0) }
            )
            .tabItem {
                Label("Houses", systemImage: "house.fill")
            }
            .tag(CompanionTab.houses)

            PlayTableView(session: session)
                .tabItem {
                    Label("Play", systemImage: "suit.spade.fill")
                }
                .tag(CompanionTab.play)

            MyDeckView(session: session)
                .tabItem {
                    Label("My Deck", systemImage: "slider.horizontal.3")
                }
                .tag(CompanionTab.deck)
        }
        .tint(HousePalette.brass)
    }

    #if canImport(UIKit)
    private func activeHouseView(
        bookmark: HouseBookmark,
        controller: HouseWebViewController
    ) -> some View {
        NavigationStack {
            VStack(spacing: 0) {
                if controller.isLoading {
                    ProgressView(value: max(0.05, controller.estimatedProgress))
                        .progressViewStyle(.linear)
                        .tint(HousePalette.brass)
                }

                if let blocked = controller.blockedNavigationNotice {
                    HStack(spacing: 8) {
                        Image(systemName: "hand.raised.fill")
                            .font(.caption)
                        Text(blocked)
                            .font(.caption)
                        Spacer()
                        Button("Dismiss") { controller.dismissBlockedNotice() }
                            .font(.caption.bold())
                            .foregroundStyle(HousePalette.brass)
                    }
                    .foregroundStyle(HousePalette.textPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(HousePalette.backBurgundy)
                }

                ZStack {
                    HouseWebView(controller: controller)
                        .ignoresSafeArea(edges: .bottom)

                    if let loadError = controller.lastLoadError {
                        ZStack {
                            FeltBackgroundView()

                            FeltWell(padding: 22) {
                                VStack(spacing: 14) {
                                    Image(systemName: "wifi.slash")
                                        .font(.system(size: 32, weight: .light))
                                        .foregroundStyle(HousePalette.brass)

                                    Text("\(bookmark.name) is offline")
                                        .font(.system(.title3, design: .serif, weight: .bold))
                                        .foregroundStyle(HousePalette.textPrimary)

                                    Text(loadError)
                                        .font(.subheadline)
                                        .multilineTextAlignment(.center)
                                        .foregroundStyle(HousePalette.textSecondary)

                                    VStack(spacing: 10) {
                                        Button("Try Again") {
                                            HouseHaptics.light()
                                            controller.reload()
                                        }
                                        .buttonStyle(BrassPrimaryButtonStyle())

                                        Button("Back to Houses") {
                                            HouseHaptics.light()
                                            session.leaveCurrentHouse()
                                        }
                                        .buttonStyle(FeltRaisedButtonStyle())
                                        .frame(height: 46)
                                    }
                                    .padding(.top, 4)
                                }
                            }
                            .padding(24)
                        }
                    }
                }
            }
            .navigationTitle(bookmark.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(HousePalette.baizeEdge, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button {
                        HouseHaptics.light()
                        session.leaveCurrentHouse()
                    } label: {
                        Label("Houses", systemImage: "chevron.backward")
                    }
                    Button {
                        session.showHousesSheet = true
                    } label: {
                        Label("Switch House", systemImage: "house")
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        controller.reload()
                    } label: {
                        Label("Reload", systemImage: "arrow.clockwise")
                    }
                    Button {
                        session.showPrefsSheet = true
                    } label: {
                        Label("My Deck", systemImage: "slider.horizontal.3")
                    }
                }
            }
        }
    }
    #endif
}
