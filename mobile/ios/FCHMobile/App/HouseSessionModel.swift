import Foundation
import Observation
import FCHMobileCore
#if canImport(AVFoundation)
import AVFoundation
#endif
#if canImport(UIKit)
import UIKit
#endif

enum HouseLiveStatus: Equatable, Sendable {
    case checking
    case online
    case offline
}

struct HouseLivePresence: Equatable, Sendable {
    var status: HouseLiveStatus
    var activeGame: String? = nil
    var seatedNames: [String] = []
}

@MainActor
@Observable
final class HouseSessionModel {
    private let prefsStore: PersonalPrefsStore
    private let bookmarkStore: HouseBookmarkStore

    var personalPrefs: PersonalPrefs {
        didSet {
            let normalized = personalPrefs.normalized()
            if normalized != personalPrefs {
                personalPrefs = normalized
                return
            }
            prefsStore.save(normalized)
            #if canImport(UIKit)
            webController?.applyPersonalPrefs(normalized)
            #endif
        }
    }

    static let liveDemoURL = URL(string: "https://demo.familycardhouse.com/join/demo")!

    var savedHouses: [HouseBookmark]
    private(set) var activeBookmark: HouseBookmark?
    #if canImport(UIKit)
    private(set) var webController: HouseWebViewController?
    #endif
    private var skipNetworkProbing: Bool = false
    var houseLiveStatus: [String: HouseLiveStatus] = [:]
    var housePresence: [String: HouseLivePresence] = [:]
    var clipboardHasProbableURL: Bool = false
    var inviteInput: String = ""
    var inviteErrorMessage: String?
    var showPrefsSheet: Bool = false
    var showHousesSheet: Bool = false
    var showJoinSheet: Bool = false
    var showQRScanner: Bool = false

    init(
        prefsStore: PersonalPrefsStore = PersonalPrefsStore(),
        bookmarkStore: HouseBookmarkStore = HouseBookmarkStore()
    ) {
        self.prefsStore = prefsStore
        self.bookmarkStore = bookmarkStore
        self.personalPrefs = prefsStore.load()
        self.savedHouses = bookmarkStore.load()
        configureCallAudioSession()
    }

    /// Preview / snapshot initializer with explicit fixtures and zero disk or network side effects.
    static func snapshotFixture(
        savedHouses: [HouseBookmark] = [],
        liveStatus: [String: HouseLiveStatus] = [:],
        presence: [String: HouseLivePresence] = [:],
        clipboardHasURL: Bool = false,
        prefs: PersonalPrefs = .default,
        inviteInput: String = "",
        inviteError: String? = nil
    ) -> HouseSessionModel {
        let model = HouseSessionModel(
            prefsStore: PersonalPrefsStore(defaults: UserDefaults(suiteName: "fch.snapshot.ephemeral") ?? .standard),
            bookmarkStore: HouseBookmarkStore(defaults: UserDefaults(suiteName: "fch.snapshot.ephemeral") ?? .standard)
        )
        model.personalPrefs = prefs
        model.savedHouses = savedHouses
        model.skipNetworkProbing = true
        model.houseLiveStatus = liveStatus
        model.housePresence = presence
        model.clipboardHasProbableURL = clipboardHasURL
        model.inviteInput = inviteInput
        model.inviteErrorMessage = inviteError
        return model
    }

    /// Silently checks if the pasteboard holds a URL without triggering an iOS paste prompt.
    func checkClipboardSilently() {
        #if canImport(UIKit)
        UIPasteboard.general.detectPatterns(for: [.probableWebURL]) { [weak self] result in
            let hasURL = (try? result.get().contains(.probableWebURL)) ?? false
            Task { @MainActor [weak self] in
                self?.clipboardHasProbableURL = hasURL
            }
        }
        #endif
    }

    /// Probes `/status` on saved houses so open tables glow emerald before you tap.
    func refreshHouseStatuses() async {
        guard !skipNetworkProbing else { return }
        let houses = savedHouses
        guard !houses.isEmpty else { return }
        for bookmark in houses {
            if houseLiveStatus[bookmark.id] == nil {
                houseLiveStatus[bookmark.id] = .checking
            }
        }
        await withTaskGroup(of: (String, HouseLivePresence).self) { group in
            for bookmark in houses {
                guard let statusURL = URL(string: "\(bookmark.origin.displayString)/status") else { continue }
                let id = bookmark.id
                group.addTask {
                    var req = URLRequest(url: statusURL)
                    req.timeoutInterval = 3.0
                    req.cachePolicy = .reloadIgnoringLocalCacheData
                    do {
                        let (data, resp) = try await URLSession.shared.data(for: req)
                        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                            return (id, HouseLivePresence(status: .offline))
                        }
                        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                            let online = (obj["online"] as? Bool) ?? true
                            let game = obj["game"] as? String ?? obj["currentGame"] as? String
                            let players = (obj["players"] as? [String]) ?? (obj["seated"] as? [String]) ?? []
                            return (id, HouseLivePresence(status: online ? .online : .offline, activeGame: game, seatedNames: players))
                        }
                        return (id, HouseLivePresence(status: .online))
                    } catch {
                        return (id, HouseLivePresence(status: .offline))
                    }
                }
            }
            for await (id, presence) in group {
                houseLiveStatus[id] = presence.status
                housePresence[id] = presence
            }
        }
    }

    /// Handles Universal Links (`https://<house>.familycardhouse.com/join/...`), direct HTTPS/LAN links,
    /// and `familycardhouse://join?...` custom URLs, taking the guest straight back to their seat.
    func handleIncomingURL(_ url: URL) {
        do {
            let parsed = try InviteLinkParser.parse(url)
            openParsedInvite(parsed)
        } catch {
            inviteErrorMessage = error.localizedDescription
        }
    }

    func joinFromInput() {
        inviteErrorMessage = nil
        do {
            let parsed = try InviteLinkParser.parse(inviteInput)
            inviteInput = ""
            openParsedInvite(parsed)
        } catch {
            inviteErrorMessage = error.localizedDescription
        }
    }

    func openParsedInvite(_ parsed: ParsedInviteLink, displayName: String? = nil) {
        inviteErrorMessage = nil
        let bookmark = bookmarkStore.recordVisit(from: parsed, name: displayName)
        savedHouses = bookmarkStore.load()
        activate(bookmark: bookmark, targetURL: parsed.destinationURL)
    }

    func openDemoHouse() {
        inviteErrorMessage = nil
        do {
            let parsed = try InviteLinkParser.parse(Self.liveDemoURL)
            openParsedInvite(parsed, displayName: "Sample Table")
        } catch {
            inviteErrorMessage = error.localizedDescription
        }
    }

    func openBookmark(_ bookmark: HouseBookmark) {
        guard let targetURL = bookmark.entryURL else {
            inviteErrorMessage = "Could not build the saved house address."
            return
        }
        inviteErrorMessage = nil
        activate(bookmark: bookmark, targetURL: targetURL)
    }

    func leaveCurrentHouse() {
        #if canImport(UIKit)
        webController?.tearDown()
        webController = nil
        #endif
        activeBookmark = nil
    }

    func removeBookmark(_ bookmark: HouseBookmark) {
        let removingActive = activeBookmark?.id == bookmark.id
        if removingActive {
            leaveCurrentHouse()
        }
        bookmarkStore.remove(id: bookmark.id)
        savedHouses = bookmarkStore.load()
        houseLiveStatus.removeValue(forKey: bookmark.id)
        #if canImport(UIKit)
        let identifier = bookmark.dataStoreIdentifier
        Task {
            await HouseWebViewController.purgePersistentDataStore(identifier: identifier)
        }
        #endif
    }

    func renameBookmark(_ bookmark: HouseBookmark, to newName: String) {
        bookmarkStore.rename(id: bookmark.id, to: newName)
        savedHouses = bookmarkStore.load()
        if activeBookmark?.id == bookmark.id {
            activeBookmark = savedHouses.first(where: { $0.id == bookmark.id })
        }
    }

    func updatePrefsFromWeb(_ updated: PersonalPrefs) {
        personalPrefs = updated.normalized()
    }

    private func activate(bookmark: HouseBookmark, targetURL: URL) {
        configureCallAudioSession()
        #if canImport(UIKit)
        if activeBookmark?.id == bookmark.id, let existing = webController {
            existing.load(url: targetURL)
            activeBookmark = bookmark
            return
        }

        webController?.tearDown()
        let controller = HouseWebViewController(
            bookmark: bookmark,
            initialPrefs: personalPrefs
        )
        controller.onOpenPrefsRequested = { [weak self] in
            self?.showPrefsSheet = true
        }
        controller.onPrefsUpdatedFromWeb = { [weak self] prefs in
            self?.updatePrefsFromWeb(prefs)
        }
        controller.onSeatFragmentObserved = { [weak self] fragment in
            guard let self else { return }
            self.bookmarkStore.updateSeatFragment(forBookmarkID: bookmark.id, fragment: fragment)
            self.savedHouses = self.bookmarkStore.load()
        }
        webController = controller
        activeBookmark = bookmark
        controller.load(url: targetURL)
        #else
        activeBookmark = bookmark
        #endif
    }

    private func configureCallAudioSession() {
        #if canImport(UIKit) && canImport(AVFoundation)
        let session = AVAudioSession.sharedInstance()
        do {
            #if compiler(>=6.2)
            let bluetoothHFP: AVAudioSession.CategoryOptions = .allowBluetoothHFP
            #else
            let bluetoothHFP: AVAudioSession.CategoryOptions = .allowBluetooth
            #endif
            try session.setCategory(
                .playAndRecord,
                mode: .videoChat,
                options: [.defaultToSpeaker, bluetoothHFP, .allowBluetoothA2DP, .mixWithOthers]
            )
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            // Audio session configuration can be deferred when restricted.
        }
        #endif
    }
}
