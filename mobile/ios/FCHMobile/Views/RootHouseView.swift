import SwiftUI
import FCHMobileCore

struct RootHouseView: View {
    @Bindable var session: HouseSessionModel

    var body: some View {
        Group {
            if let bookmark = session.activeBookmark, let controller = session.webController {
                activeHouseView(bookmark: bookmark, controller: controller)
            } else {
                welcomeLobbyView
            }
        }
        .sheet(isPresented: $session.showPrefsSheet) {
            PersonalPrefsSheet(session: session)
        }
        .sheet(isPresented: $session.showHousesSheet) {
            SavedHousesSheet(session: session)
        }
    }

    private var welcomeLobbyView: some View {
        NavigationStack {
            ZStack {
                LinearGradient(
                    colors: [HousePalette.feltGlow, HousePalette.felt],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 24) {
                        VStack(spacing: 10) {
                            Image(systemName: "suit.heart.fill")
                                .font(.system(size: 40))
                                .foregroundStyle(HousePalette.red)
                                .padding(16)
                                .background(HousePalette.cream, in: RoundedRectangle(cornerRadius: 18))

                            Text("Family Card House")
                                .font(.system(.largeTitle, design: .serif, weight: .bold))
                                .foregroundStyle(HousePalette.cream)

                            Text("Tap a family invitation link to sit right down. Your card preferences stay with you across every house.")
                                .font(.subheadline)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(HousePalette.cream.opacity(0.88))
                                .frame(maxWidth: 420)
                        }
                        .padding(.top, 24)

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
                        .background(HousePalette.paper, in: RoundedRectangle(cornerRadius: 20))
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
                                        .background(Color.white.opacity(0.82), in: RoundedRectangle(cornerRadius: 14))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(20)
                            .background(HousePalette.paper, in: RoundedRectangle(cornerRadius: 20))
                            .frame(maxWidth: 520)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 32)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        session.showPrefsSheet = true
                    } label: {
                        Label("Preferences", systemImage: "slider.horizontal.3")
                            .foregroundStyle(HousePalette.cream)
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
                                Button("Switch House") { session.showHousesSheet = true }
                                    .buttonStyle(.bordered)
                            }
                        }
                        .padding(24)
                        .background(HousePalette.paper, in: RoundedRectangle(cornerRadius: 20))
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
                ToolbarItem(placement: .topBarLeading) {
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
