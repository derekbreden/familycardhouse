import AVFoundation
import Foundation
import Observation
import FCHMobileCore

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
            webController?.applyPersonalPrefs(normalized)
        }
    }

    static let liveDemoURL = URL(string: "https://demo.familycardhouse.com/join/demo")!

    private(set) var savedHouses: [HouseBookmark]
    private(set) var activeBookmark: HouseBookmark?
    private(set) var webController: HouseWebViewController?
    var inviteInput: String = ""
    var inviteErrorMessage: String?
    var showPrefsSheet: Bool = false
    var showHousesSheet: Bool = false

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

    /// Handles Universal Links (`https://familycardhouse.com/join/...`), direct HTTPS/LAN links,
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
            openParsedInvite(parsed, displayName: "Live Demo House")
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
        webController?.tearDown()
        webController = nil
        activeBookmark = nil
    }

    func removeBookmark(_ bookmark: HouseBookmark) {
        let removingActive = activeBookmark?.id == bookmark.id
        if removingActive {
            leaveCurrentHouse()
        }
        bookmarkStore.remove(id: bookmark.id)
        savedHouses = bookmarkStore.load()
        let identifier = bookmark.dataStoreIdentifier
        Task {
            await HouseWebViewController.purgePersistentDataStore(identifier: identifier)
        }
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
    }

    private func configureCallAudioSession() {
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
            // Audio session configuration can be deferred on Simulator or when restricted.
        }
    }
}
