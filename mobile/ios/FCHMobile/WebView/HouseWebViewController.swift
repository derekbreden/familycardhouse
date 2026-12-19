import Foundation
import Observation
import UIKit
import WebKit
import FCHMobileCore

/// Manages an origin-confined `WKWebView` with a persistent per-house `WKWebsiteDataStore`,
/// inline WebRTC video playback, Picture-in-Picture support, background audio continuity,
/// and live `window.__FCH_NATIVE_PREFS__` synchronization.
@MainActor
@Observable
final class HouseWebViewController: NSObject {
    let bookmark: HouseBookmark
    let dataStore: WKWebsiteDataStore

    private(set) var webView: WKWebView!
    private(set) var isLoading = false
    private(set) var estimatedProgress: Double = 0
    private(set) var lastLoadError: String?
    private(set) var blockedNavigationNotice: String?

    var onOpenPrefsRequested: (() -> Void)?
    var onPrefsUpdatedFromWeb: ((PersonalPrefs) -> Void)?
    var onSeatFragmentObserved: ((String?) -> Void)?

    private var progressObservation: NSKeyValueObservation?
    private var loadingObservation: NSKeyValueObservation?
    private var urlObservation: NSKeyValueObservation?

    static func makePersistentDataStore(identifier: UUID) -> WKWebsiteDataStore {
        WKWebsiteDataStore(forIdentifier: identifier)
    }

    static func purgePersistentDataStore(identifier: UUID) async {
        try? await WKWebsiteDataStore.remove(forIdentifier: identifier)
    }

    init(bookmark: HouseBookmark, initialPrefs: PersonalPrefs) {
        self.bookmark = bookmark
        self.dataStore = Self.makePersistentDataStore(identifier: bookmark.dataStoreIdentifier)
        super.init()

        let contentController = WKUserContentController()
        let bootstrapJS = NativePrefsInjection.bootstrapScript(
            prefs: initialPrefs,
            allowedOrigin: bookmark.origin
        )
        contentController.addUserScript(
            WKUserScript(
                source: bootstrapJS,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            )
        )
        contentController.add(
            WeakScriptMessageHandler(delegate: self),
            name: NativePrefsInjection.messageHandlerName
        )

        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore
        config.userContentController = contentController
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = false
        view.isOpaque = false
        view.backgroundColor = UIColor(red: 13.0 / 255.0, green: 73.0 / 255.0, blue: 63.0 / 255.0, alpha: 1.0)
        view.scrollView.contentInsetAdjustmentBehavior = .automatic
        self.webView = view

        observeWebView()
    }

    func tearDown() {
        webView?.stopLoading()
        webView?.configuration.userContentController.removeScriptMessageHandler(
            forName: NativePrefsInjection.messageHandlerName
        )
        webView?.navigationDelegate = nil
        webView?.uiDelegate = nil
        progressObservation = nil
        loadingObservation = nil
        urlObservation = nil
    }

    func load(url: URL) {
        blockedNavigationNotice = nil
        lastLoadError = nil
        guard OriginPolicy.isSameOrigin(url, as: bookmark.origin) else {
            blockedNavigationNotice = "Blocked load outside \(bookmark.origin.displayString)."
            return
        }
        var request = URLRequest(url: url)
        request.cachePolicy = .useProtocolCachePolicy
        webView.load(request)
    }

    func reload() {
        blockedNavigationNotice = nil
        lastLoadError = nil
        if webView.url == nil, let entry = bookmark.entryURL {
            load(url: entry)
        } else {
            webView.reload()
        }
    }

    func applyPersonalPrefs(_ prefs: PersonalPrefs) {
        let js = NativePrefsInjection.updateScript(prefs: prefs)
        webView.evaluateJavaScript(js) { _, _ in }
    }

    func dismissBlockedNotice() {
        blockedNavigationNotice = nil
    }

    private func observeWebView() {
        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] _, change in
            guard let progress = change.newValue else { return }
            Task { @MainActor in self?.estimatedProgress = progress }
        }
        loadingObservation = webView.observe(\.isLoading, options: [.new]) { [weak self] _, change in
            guard let loading = change.newValue else { return }
            Task { @MainActor in self?.isLoading = loading }
        }
        urlObservation = webView.observe(\.url, options: [.new]) { [weak self] _, change in
            guard let url = change.newValue ?? nil else { return }
            Task { @MainActor in
                guard let self, OriginPolicy.isSameOrigin(url, as: self.bookmark.origin) else { return }
                if let fragment = url.fragment, !fragment.isEmpty {
                    self.onSeatFragmentObserved?(fragment)
                }
            }
        }
    }
}

// MARK: - WKScriptMessageHandler

extension HouseWebViewController: WKScriptMessageHandler {
    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard message.name == NativePrefsInjection.messageHandlerName else { return }
        let origin = message.frameInfo.securityOrigin
        guard OriginPolicy.isTrustedScriptMessage(
            isMainFrame: message.frameInfo.isMainFrame,
            scheme: origin.`protocol`,
            host: origin.host,
            port: origin.port,
            allowedOrigin: bookmark.origin
        ) else {
            return
        }

        guard let body = message.body as? [String: Any],
              let action = body["action"] as? String
        else {
            return
        }

        switch action {
        case "open_prefs":
            onOpenPrefsRequested?()
        case "save_prefs":
            guard let prefsObj = body["prefs"],
                  JSONSerialization.isValidJSONObject(prefsObj),
                  let data = try? JSONSerialization.data(withJSONObject: prefsObj),
                  let decoded = try? JSONDecoder().decode(PersonalPrefs.self, from: data)
            else {
                return
            }
            onPrefsUpdatedFromWeb?(decoded)
        default:
            break
        }
    }
}

// MARK: - WKNavigationDelegate

extension HouseWebViewController: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
        let decision = OriginPolicy.decideNavigation(
            url: navigationAction.request.url,
            isMainFrame: isMainFrame,
            allowedOrigin: bookmark.origin
        )

        switch decision {
        case .allow:
            decisionHandler(.allow)
        case .block(let reason):
            if isMainFrame {
                blockedNavigationNotice = reason
            }
            decisionHandler(.cancel)
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void
    ) {
        if let responseURL = navigationResponse.response.url,
           responseURL.absoluteString != "about:blank",
           !OriginPolicy.isSameOrigin(responseURL, as: bookmark.origin)
        {
            blockedNavigationNotice = "Blocked response outside \(bookmark.origin.displayString)."
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        lastLoadError = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        handleLoadError(error)
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: any Error
    ) {
        handleLoadError(error)
    }

    private func handleLoadError(_ error: any Error) {
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled || (nsError.domain == "WebKitErrorDomain" && nsError.code == 102) {
            return
        }
        lastLoadError = error.localizedDescription
    }
}

// MARK: - WKUIDelegate

extension HouseWebViewController: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
    ) {
        let trusted = OriginPolicy.isTrustedScriptMessage(
            isMainFrame: frame.isMainFrame,
            scheme: origin.`protocol`,
            host: origin.host,
            port: origin.port,
            allowedOrigin: bookmark.origin
        )
        decisionHandler(trusted ? .grant : .deny)
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        let decision = OriginPolicy.decideNavigation(
            url: navigationAction.request.url,
            isMainFrame: true,
            allowedOrigin: bookmark.origin
        )
        switch decision {
        case .allow:
            webView.load(navigationAction.request)
        case .block(let reason):
            blockedNavigationNotice = reason
        }
        return nil
    }
}

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?

    init(delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}
