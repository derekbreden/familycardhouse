import SwiftUI
import FCHMobileCore

enum CompanionTab: Hashable {
    case table
    case practice
    case games
}

struct RootHouseView: View {
    @Bindable var session: HouseSessionModel
    @State private var selectedTab: CompanionTab = .table

    var body: some View {
        Group {
            if let bookmark = session.activeBookmark, let controller = session.webController {
                activeHouseView(bookmark: bookmark, controller: controller)
            } else {
                companionTabView
            }
        }
        .sheet(isPresented: $session.showPrefsSheet) {
            PersonalPrefsSheet(session: session)
        }
        .sheet(isPresented: $session.showHousesSheet) {
            SavedHousesSheet(session: session)
        }
    }

    private var companionTabView: some View {
        TabView(selection: $selectedTab) {
            joinTableTab
                .tabItem {
                    Label("Table", systemImage: "house.fill")
                }
                .tag(CompanionTab.table)

            PracticePitchView(session: session)
                .tabItem {
                    Label("Practice", systemImage: "suit.heart.fill")
                }
                .tag(CompanionTab.practice)

            SixGamesGuideSheet(session: session) {
                selectedTab = .practice
            }
            .tabItem {
                Label("Games", systemImage: "rectangle.grid.2x2.fill")
            }
            .tag(CompanionTab.games)
        }
        .tint(HousePalette.felt)
    }

    private var joinTableTab: some View {
        NavigationStack {
            ZStack {
                LinearGradient(
                    colors: [HousePalette.feltGlow, HousePalette.felt],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 20) {
                        VStack(spacing: 10) {
                            Image(systemName: "suit.heart.fill")
                                .font(.system(size: 38))
                                .foregroundStyle(HousePalette.red)
                                .padding(15)
                                .background(HousePalette.cream, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .accessibilityHidden(true)

                            Text("Family Card House")
                                .font(.system(.largeTitle, design: .serif, weight: .bold))
                                .foregroundStyle(HousePalette.cream)
                                .multilineTextAlignment(.center)

                            Text("Tap a family invitation link to sit right down — or explore all six games immediately in the Live Demo Table.")
                                .font(.subheadline)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(HousePalette.cream.opacity(0.9))
                                .frame(maxWidth: 440)
                        }
                        .padding(.top, 16)

                        // Prominent one-tap Live Demo Table card (works with zero login or host laptop)
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 8) {
                                Image(systemName: "sparkles")
                                    .foregroundStyle(HousePalette.felt)
                                Text("No invitation link handy?")
                                    .font(.headline)
                                    .foregroundStyle(HousePalette.ink)
                            }

                            Text("Sit down right now at our always-open sample table to try Pitch, Rolling Green Shuffle, Nerts, Cribbage, Bridge, and Tiles — with your card setup synced live.")
                                .font(.subheadline)
                                .foregroundStyle(HousePalette.ink.opacity(0.84))
                                .fixedSize(horizontal: false, vertical: true)

                            Button {
                                session.openDemoHouse()
                            } label: {
                                Label("Try Live Demo Table", systemImage: "play.circle.fill")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(HousePalette.felt)
                            .foregroundStyle(HousePalette.cream)

                            Button {
                                selectedTab = .practice
                            } label: {
                                Label("Or Practice 2-Trick Pitch Offline", systemImage: "suit.heart.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                            }
                            .buttonStyle(.bordered)
                            .tint(HousePalette.felt)
                        }
                        .padding(20)
                        .background(HousePalette.paper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(HousePalette.gold, lineWidth: 1.5)
                        )
                        .frame(maxWidth: 520)

                        // Join with an invite link card
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Join with an invite link")
                                .font(.headline)
                                .foregroundStyle(HousePalette.ink)

                            TextField("https://familycardhouse.com/join/...", text: $session.inviteInput)
                                .textFieldStyle(.roundedBorder)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .submitLabel(.go)
                                .onSubmit { session.joinFromInput() }

                            if let error = session.inviteErrorMessage {
                                Text(error)
                                    .font(.footnote)
                                    .foregroundStyle(HousePalette.red)
                            }

                            Button {
                                session.joinFromInput()
                            } label: {
                                Text("Sit Down at This House")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(HousePalette.felt)
                            .disabled(session.inviteInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        .padding(20)
                        .background(HousePalette.paper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .frame(maxWidth: 520)

                        if !session.savedHouses.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Saved houses")
                                    .font(.headline)
                                    .foregroundStyle(HousePalette.ink)

                                ForEach(session.savedHouses) { bookmark in
                                    Button {
                                        session.openBookmark(bookmark)
                                    } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(bookmark.name)
                                                    .font(.headline)
                                                    .foregroundStyle(HousePalette.ink)
                                                Text(bookmark.origin.displayString)
                                                    .font(.caption)
                                                    .foregroundStyle(HousePalette.ink.opacity(0.68))
                                            }
                                            Spacer()
                                            Image(systemName: "chevron.right")
                                                .foregroundStyle(HousePalette.ink.opacity(0.5))
                                        }
                                        .padding(14)
                                        .background(Color.white.opacity(0.86), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(20)
                            .background(HousePalette.paper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .frame(maxWidth: 520)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle("Table")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(HousePalette.felt, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        session.showPrefsSheet = true
                    } label: {
                        Label("Preferences", systemImage: "slider.horizontal.3")
                    }
                }
            }
        }
    }

    private func activeHouseView(
        bookmark: HouseBookmark,
        controller: HouseWebViewController
    ) -> some View {
        NavigationStack {
            VStack(spacing: 0) {
                if controller.isLoading {
                    ProgressView(value: max(0.05, controller.estimatedProgress))
                        .progressViewStyle(.linear)
                        .tint(HousePalette.gold)
                }

                if let blocked = controller.blockedNavigationNotice {
                    HStack {
                        Text(blocked)
                            .font(.caption)
                            .foregroundStyle(HousePalette.cream)
                        Spacer()
                        Button("Dismiss") { controller.dismissBlockedNotice() }
                            .font(.caption.bold())
                            .foregroundStyle(HousePalette.gold)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(HousePalette.red)
                }

                ZStack {
                    HouseWebView(controller: controller)
                        .ignoresSafeArea(edges: .bottom)

                    if let loadError = controller.lastLoadError {
                        VStack(spacing: 14) {
                            Text("Could not reach \(bookmark.name)")
                                .font(.headline)
                                .foregroundStyle(HousePalette.ink)
                            Text(loadError)
                                .font(.footnote)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(HousePalette.ink.opacity(0.8))
                            HStack(spacing: 12) {
                                Button("Try Again") { controller.reload() }
                                    .buttonStyle(.borderedProminent)
                                    .tint(HousePalette.felt)
                                Button("Back to Lobby") { session.leaveCurrentHouse() }
                                    .buttonStyle(.bordered)
                            }
                        }
                        .padding(24)
                        .background(HousePalette.paper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .padding(24)
                    }
                }
            }
            .navigationTitle(bookmark.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(HousePalette.felt, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button {
                        session.leaveCurrentHouse()
                    } label: {
                        Label("Home", systemImage: "chevron.backward")
                    }
                    Button {
                        session.showHousesSheet = true
                    } label: {
                        Label("Houses", systemImage: "house")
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
                        Label("Preferences", systemImage: "slider.horizontal.3")
                    }
                }
            }
        }
    }
}
