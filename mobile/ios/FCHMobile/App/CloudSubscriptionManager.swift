import Foundation
import Observation
import StoreKit
import FCHMobileCore
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Hosted Cloud House Credentials (Keychain-backed)

/// Persisted credentials for an Apple-subscribed Always-on house so the organizer
/// stays admin across launches and can export their `.fchhouse` backup anytime.
struct HostedHouseRecord: Codable, Equatable, Sendable {
    let houseID: String
    var houseName: String
    var slug: String?
    var houseURL: String?
    var keepAlive: Bool?
    var setupCompleted: Bool?
    let adminToken: String
    let inviteLink: String?
    let wsURL: String
    let bundleURL: String
    let productID: String
    let originalTransactionID: String?
    let provisionedAt: Date

    init(
        houseID: String,
        houseName: String,
        slug: String? = nil,
        houseURL: String? = nil,
        keepAlive: Bool? = nil,
        setupCompleted: Bool? = nil,
        adminToken: String,
        inviteLink: String?,
        wsURL: String,
        bundleURL: String,
        productID: String,
        originalTransactionID: String?,
        provisionedAt: Date
    ) {
        self.houseID = houseID
        self.houseName = houseName
        self.slug = slug
        self.houseURL = houseURL
        self.keepAlive = keepAlive
        self.setupCompleted = setupCompleted
        self.adminToken = adminToken
        self.inviteLink = inviteLink
        self.wsURL = wsURL
        self.bundleURL = bundleURL
        self.productID = productID
        self.originalTransactionID = originalTransactionID
        self.provisionedAt = provisionedAt
    }

    var resolvedOrigin: HouseOrigin {
        if let url = URL(string: bundleURL), let origin = HouseOrigin(url: url) {
            return origin
        }
        if let inviteLink, let url = URL(string: inviteLink), let origin = HouseOrigin(url: url) {
            return origin
        }
        return HouseOrigin(scheme: "https", host: "relay.familycardhouse.com", port: 443)
    }

    var resolvedHousePath: String {
        "/v1/managed/\(houseID)"
    }

    var publicDoorURL: URL? {
        if let slug, !slug.isEmpty {
            return URL(string: "https://\(slug).familycardhouse.com")
        }
        if let houseURL, let url = URL(string: houseURL) {
            return url
        }
        return URL(string: "\(resolvedOrigin.displayString)\(resolvedHousePath)")
    }

    var publicDoorDisplay: String? {
        if let slug, !slug.isEmpty {
            return "\(slug).familycardhouse.com"
        }
        return nil
    }

    var inviteURLObject: URL? {
        inviteLink.flatMap(URL.init(string:))
    }

    var bundleURLObject: URL? {
        URL(string: bundleURL)
    }

    func makeBookmark() -> HouseBookmark {
        HouseBookmark(
            id: "managed|\(houseID)",
            name: houseName,
            origin: resolvedOrigin,
            housePath: resolvedHousePath,
            lastInviteCode: nil,
            seatFragment: nil,
            lastVisitedAt: provisionedAt
        )
    }
}

/// Keychain-backed persistence for the active Always-on house record.
/// Uses `TokenStoring` so production writes to Apple Keychain while tests/snapshots stay in memory.
final class HostedHouseKeychainStore: Sendable {
    static let defaultService = "com.familycardhouse.ios.hosted-house"
    static let storageKey = "active_always_on_house.v1"

    private let tokenStore: any TokenStoring

    init(tokenStore: any TokenStoring = KeychainTokenStore(service: HostedHouseKeychainStore.defaultService)) {
        self.tokenStore = tokenStore
    }

    func load() -> HostedHouseRecord? {
        guard let raw = tokenStore.token(forKey: Self.storageKey),
              let data = raw.data(using: .utf8)
        else { return nil }
        return try? JSONDecoder().decode(HostedHouseRecord.self, from: data)
    }

    func save(_ record: HostedHouseRecord) throws {
        let data = try JSONEncoder().encode(record)
        guard let raw = String(data: data, encoding: .utf8) else {
            throw KeychainTokenError.encodingFailed
        }
        try tokenStore.saveToken(raw, forKey: Self.storageKey)
    }

    func clear() throws {
        try tokenStore.deleteToken(forKey: Self.storageKey)
    }
}

// MARK: - Relay Provisioning Wire Contract

struct ManagedAppleProvisionPayload: Codable, Equatable, Sendable {
    let houseID: String
    let name: String?
    let slug: String?
    let houseURL: String?
    let keepAlive: Bool?
    let adminToken: String?
    let inviteCode: String?
    let inviteLink: String?
    let wsURL: String?
    let bundleURL: String?
    let alreadyExisted: Bool?

    enum CodingKeys: String, CodingKey {
        case name, slug
        case houseID = "house_id"
        case houseURL = "house_url"
        case keepAlive = "keep_alive"
        case adminToken = "admin_token"
        case inviteCode = "invite_code"
        case inviteLink = "invite_link"
        case wsURL = "ws_url"
        case bundleURL = "bundle_url"
        case alreadyExisted = "already_existed"
    }
}

private struct ManagedAppleProvisionEnvelope: Decodable {
    let ok: Bool?
    let error: String?
    let provisioned: ManagedAppleProvisionPayload?
    let houseID: String?
    let name: String?
    let slug: String?
    let houseURL: String?
    let keepAlive: Bool?
    let adminToken: String?
    let inviteCode: String?
    let inviteLink: String?
    let wsURL: String?
    let bundleURL: String?
    let alreadyExisted: Bool?

    enum CodingKeys: String, CodingKey {
        case ok, error, provisioned, name, slug
        case houseID = "house_id"
        case houseURL = "house_url"
        case keepAlive = "keep_alive"
        case adminToken = "admin_token"
        case inviteCode = "invite_code"
        case inviteLink = "invite_link"
        case wsURL = "ws_url"
        case bundleURL = "bundle_url"
        case alreadyExisted = "already_existed"
    }

    func extractPayload() -> ManagedAppleProvisionPayload? {
        if let provisioned { return provisioned }
        guard let houseID else { return nil }
        return ManagedAppleProvisionPayload(
            houseID: houseID,
            name: name,
            slug: slug,
            houseURL: houseURL,
            keepAlive: keepAlive,
            adminToken: adminToken,
            inviteCode: inviteCode,
            inviteLink: inviteLink,
            wsURL: wsURL,
            bundleURL: bundleURL,
            alreadyExisted: alreadyExisted
        )
    }
}

enum CloudSubscriptionError: LocalizedError, Equatable, Sendable {
    case productUnavailable
    case verificationFailed
    case provisioningFailed(String)
    case missingAdminToken
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .productUnavailable:
            return "Couldn’t load the Always-on house subscription from the App Store right now. Check your connection and try again."
        case .verificationFailed:
            return "Apple couldn’t verify this subscription receipt on this device."
        case .provisioningFailed(let message):
            return message.isEmpty ? "Couldn’t open your Always-on house right now. Tap Restore Purchases to try again." : message
        case .missingAdminToken:
            return "Your subscription is active, but the host key wasn’t returned. Try Restore Purchases from the original device."
        case .exportFailed(let message):
            return message.isEmpty ? "Couldn’t export the .fchhouse backup right now." : message
        }
    }
}

enum CloudSubscriptionState: Equatable, Sendable {
    case idle
    case loadingProduct
    case purchasing
    case provisioning
    case restoring
    case pendingApproval
    case active(HostedHouseRecord)
    case failed(String)
}

/// Safe Sendable cancellation handle so Swift 6 `@MainActor` deinit cancels listener tasks cleanly.
private final class SubscriptionTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<Void, Never>?

    func replace(with newTask: Task<Void, Never>?) {
        lock.withLock {
            task?.cancel()
            task = newTask
        }
    }

    deinit {
        lock.withLock {
            task?.cancel()
            task = nil
        }
    }
}

// MARK: - StoreKit 2 Subscription Manager

@MainActor
@Observable
final class CloudSubscriptionManager {
    static let productID = "com.familycardhouse.ios.cloud_house.monthly"
    static let fallbackDisplayPrice = "$20 / month"
    static let defaultProvisionBaseURL = URL(string: "https://relay.familycardhouse.com")!
    static let termsURL = URL(string: "https://familycardhouse.com/app-terms.html")!
    static let privacyURL = URL(string: "https://familycardhouse.com/privacy.html")!

    private let keychainStore: HostedHouseKeychainStore
    private let provisionBaseURL: URL
    private let urlSession: URLSession
    private let skipStoreKit: Bool
    private let updatesTaskBox = SubscriptionTaskBox()
    private var inFlightProvisionTask: Task<HostedHouseRecord, Error>?

    private(set) var product: Product?
    private(set) var state: CloudSubscriptionState = .idle
    private(set) var activeHostedHouse: HostedHouseRecord?
    private(set) var isEntitlementExpired: Bool = false
    var displayPriceOverride: String?
    var statusMessage: String?

    var onHouseProvisioned: ((HostedHouseRecord) -> Void)?

    init(
        keychainStore: HostedHouseKeychainStore = HostedHouseKeychainStore(),
        provisionBaseURL: URL = CloudSubscriptionManager.defaultProvisionBaseURL,
        urlSession: URLSession = .shared,
        skipStoreKit: Bool = false,
        initialHostedHouse: HostedHouseRecord? = nil
    ) {
        self.keychainStore = keychainStore
        self.provisionBaseURL = provisionBaseURL
        self.urlSession = urlSession
        self.skipStoreKit = skipStoreKit
        let loaded = initialHostedHouse ?? keychainStore.load()
        self.activeHostedHouse = loaded
        if let loaded {
            self.state = .active(loaded)
        }
    }

    var isSubscribed: Bool {
        activeHostedHouse != nil && !isEntitlementExpired
    }

    var hasExpiredHostedHouse: Bool {
        activeHostedHouse != nil && isEntitlementExpired
    }

    var hasLoadedProduct: Bool {
        skipStoreKit || displayPriceOverride != nil || product != nil
    }

    var isProductLoading: Bool {
        if case .loadingProduct = state {
            return true
        }
        return false
    }

    var isBusy: Bool {
        switch state {
        case .purchasing, .provisioning, .restoring:
            return true
        case .idle, .loadingProduct, .pendingApproval, .active, .failed:
            return false
        }
    }

    /// Localized StoreKit 2 recurring price (e.g. `"$20.00 / month"`, `"€22.00 / month"`, `"¥3,000 / month"`),
    /// with optional snapshot override for deterministic localized Store screenshot rendering.
    var displayPrice: String {
        if let displayPriceOverride { return displayPriceOverride }
        guard let product else { return Self.fallbackDisplayPrice }
        return "\(product.displayPrice) / \(Self.periodUnitLabel(for: product))"
    }

    /// Price text shown on cards in live mode: avoids presenting hardcoded USD before StoreKit loads.
    var cardPriceText: String {
        if hasLoadedProduct { return displayPrice }
        return isProductLoading ? "Loading…" : "Monthly subscription"
    }

    private static func periodUnitLabel(for product: Product) -> String {
        guard let period = product.subscription?.subscriptionPeriod else { return "month" }
        let unit: String = switch period.unit {
        case .day: period.value == 1 ? "day" : "\(period.value) days"
        case .week: period.value == 1 ? "week" : "\(period.value) weeks"
        case .month: period.value == 1 ? "month" : "\(period.value) months"
        case .year: period.value == 1 ? "year" : "\(period.value) years"
        @unknown default: "month"
        }
        return unit
    }

    var errorMessage: String? {
        if case .failed(let message) = state {
            return message
        }
        return nil
    }

    func start() {
        guard !skipStoreKit else { return }
        startTransactionUpdatesListener()
        Task { [weak self] in
            await self?.loadProduct()
            await self?.syncCurrentEntitlementsSilently()
        }
    }

    func refreshEntitlementsOnForeground() {
        guard !skipStoreKit else { return }
        Task { [weak self] in
            await self?.syncCurrentEntitlementsSilently()
        }
    }

    func markSubscriptionInactiveFromServer(message: String? = nil) {
        if activeHostedHouse != nil {
            isEntitlementExpired = true
        }
        state = .idle
        statusMessage = message ?? "Your Always-on house subscription is no longer active. Re-subscribe, restore purchases, or save a backup copy."
    }

    func loadProduct() async {
        guard !skipStoreKit else { return }
        if product != nil { return }
        if case .idle = state {
            state = .loadingProduct
        }
        do {
            let products = try await Product.products(for: [Self.productID])
            product = products.first(where: { $0.id == Self.productID })
            if case .loadingProduct = state {
                state = (isSubscribed ? activeHostedHouse.map(CloudSubscriptionState.active) : nil) ?? .idle
            }
        } catch {
            if case .loadingProduct = state {
                state = (isSubscribed ? activeHostedHouse.map(CloudSubscriptionState.active) : nil) ?? .idle
            }
        }
    }

    @discardableResult
    func purchase(houseName: String? = nil, hostName: String? = nil) async -> HostedHouseRecord? {
        statusMessage = nil
        if skipStoreKit {
            return activeHostedHouse
        }
        if product == nil {
            await loadProduct()
        }
        guard let product else {
            state = .failed(CloudSubscriptionError.productUnavailable.localizedDescription)
            return nil
        }

        state = .purchasing
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                let transaction = try verifyTransaction(verification)
                let jws = verification.jwsRepresentation
                let record = try await provisionHouseCoalesced(
                    jwsRepresentation: jws,
                    originalTransactionID: String(transaction.originalID),
                    houseName: houseName,
                    hostName: hostName
                )
                await transaction.finish()
                return record
            case .userCancelled:
                state = (isSubscribed ? activeHostedHouse.map(CloudSubscriptionState.active) : nil) ?? .idle
                return nil
            case .pending:
                state = .pendingApproval
                statusMessage = "Waiting for Apple approval. Your Always-on house will open as soon as it completes."
                return nil
            @unknown default:
                state = (isSubscribed ? activeHostedHouse.map(CloudSubscriptionState.active) : nil) ?? .idle
                return nil
            }
        } catch {
            state = .failed(error.localizedDescription)
            return nil
        }
    }

    @discardableResult
    func restorePurchases(houseName: String? = nil, hostName: String? = nil) async -> HostedHouseRecord? {
        statusMessage = nil
        if skipStoreKit {
            return activeHostedHouse
        }
        state = .restoring
        do {
            try await AppStore.sync()
            let now = Date()
            for await verification in Transaction.currentEntitlements {
                guard case .verified(let transaction) = verification,
                      transaction.productID == Self.productID,
                      transaction.revocationDate == nil,
                      transaction.expirationDate.map({ $0 > now }) ?? true
                else { continue }

                let record = try await provisionHouseCoalesced(
                    jwsRepresentation: verification.jwsRepresentation,
                    originalTransactionID: String(transaction.originalID),
                    houseName: houseName,
                    hostName: hostName
                )
                statusMessage = "Your Always-on house has been restored."
                return record
            }

            if let latest = await Transaction.latest(for: Self.productID),
               case .verified(let transaction) = latest,
               transaction.revocationDate == nil,
               transaction.environment == .sandbox
            {
                if let record = try? await provisionHouseCoalesced(
                    jwsRepresentation: latest.jwsRepresentation,
                    originalTransactionID: String(transaction.originalID),
                    houseName: houseName,
                    hostName: hostName
                ) {
                    statusMessage = "Your Always-on house has been restored."
                    return record
                }
            }

            if activeHostedHouse != nil {
                isEntitlementExpired = true
            }
            state = .failed("No active Always-on house subscription was found for this Apple Account.")
            return nil
        } catch StoreKitError.userCancelled {
            state = (isSubscribed ? activeHostedHouse.map(CloudSubscriptionState.active) : nil) ?? .idle
            return nil
        } catch {
            state = .failed(error.localizedDescription)
            return nil
        }
    }

    func showManageSubscriptions() async {
        guard !skipStoreKit else { return }
        #if os(iOS)
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        guard let scene else { return }
        do {
            try await AppStore.showManageSubscriptions(in: scene)
            await syncCurrentEntitlementsSilently()
        } catch {
            statusMessage = "Open Settings → Apple Account → Subscriptions to manage or cancel anytime."
        }
        #elseif canImport(AppKit)
        if let url = URL(string: "https://apps.apple.com/account/subscriptions") {
            NSWorkspace.shared.open(url)
        }
        #endif
    }

    private func provisionHouseCoalesced(
        jwsRepresentation: String,
        originalTransactionID: String?,
        houseName: String? = nil,
        hostName: String? = nil
    ) async throws -> HostedHouseRecord {
        if let existingTask = inFlightProvisionTask {
            return try await existingTask.value
        }
        let task = Task<HostedHouseRecord, Error> { @MainActor in
            try await self.provisionHouse(
                jwsRepresentation: jwsRepresentation,
                originalTransactionID: originalTransactionID,
                houseName: houseName,
                hostName: hostName
            )
        }
        inFlightProvisionTask = task
        defer { inFlightProvisionTask = nil }
        return try await task.value
    }

    /// Calls `POST <provisionBaseURL>/v1/managed/apple/provision` with the StoreKit 2 JWS
    /// transaction and persists the returned credentials securely in Keychain.
    func provisionHouse(
        jwsRepresentation: String,
        originalTransactionID: String?,
        houseName: String? = nil,
        hostName: String? = nil
    ) async throws -> HostedHouseRecord {
        state = .provisioning
        let endpoint = provisionBaseURL.appendingPathComponent("v1/managed/apple/provision")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 18
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")

        var payload: [String: String] = [
            "signed_transaction": jwsRepresentation,
            "product_id": Self.productID,
        ]
        if let cleanHouse = houseName?.trimmingCharacters(in: .whitespacesAndNewlines), !cleanHouse.isEmpty {
            payload["name"] = String(cleanHouse.prefix(64))
        }
        if let hostName {
            let cleanHost = PlayerName.sanitize(hostName)
            if !cleanHost.isEmpty {
                payload["host_name"] = cleanHost
            }
        }
        request.httpBody = try JSONEncoder().encode(payload)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw CloudSubscriptionError.provisioningFailed("Couldn’t reach the card house server. Check your connection and try again.")
        }

        guard let http = response as? HTTPURLResponse else {
            throw CloudSubscriptionError.provisioningFailed("Unexpected response while creating your Always-on house.")
        }

        let envelope = try? JSONDecoder().decode(ManagedAppleProvisionEnvelope.self, from: data)
        guard (200..<300).contains(http.statusCode),
              let provisioned = envelope?.extractPayload()
        else {
            let rawCode = envelope?.error ?? "HTTP \(http.statusCode)"
            throw CloudSubscriptionError.provisioningFailed(Self.friendlyRelayError(rawCode))
        }

        let existing = keychainStore.load()
        let resolvedAdminToken: String
        if let token = provisioned.adminToken, !token.isEmpty {
            resolvedAdminToken = token
        } else if let existing, existing.houseID == provisioned.houseID, !existing.adminToken.isEmpty {
            resolvedAdminToken = existing.adminToken
        } else {
            throw CloudSubscriptionError.missingAdminToken
        }

        let resolvedWS = provisioned.wsURL
            ?? existing?.wsURL
            ?? "wss://relay.familycardhouse.com/v1/managed/\(provisioned.houseID)/ws"
        let resolvedBundle = provisioned.bundleURL
            ?? existing?.bundleURL
            ?? "https://relay.familycardhouse.com/v1/managed/\(provisioned.houseID)/bundle"
        let resolvedName = provisioned.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = (resolvedName?.isEmpty == false ? resolvedName! : nil)
            ?? existing?.houseName
            ?? "Sunday House"

        let resolvedSlug = provisioned.slug ?? (existing?.houseID == provisioned.houseID ? existing?.slug : nil)
        let resolvedHouseURL = provisioned.houseURL ?? (existing?.houseID == provisioned.houseID ? existing?.houseURL : nil)
        let resolvedKeepAlive = provisioned.keepAlive ?? (existing?.houseID == provisioned.houseID ? existing?.keepAlive : nil)
        let resolvedSetupDone = existing?.houseID == provisioned.houseID
            ? (existing?.setupCompleted ?? (resolvedSlug != nil))
            : (resolvedSlug != nil)

        let record = HostedHouseRecord(
            houseID: provisioned.houseID,
            houseName: finalName,
            slug: resolvedSlug,
            houseURL: resolvedHouseURL,
            keepAlive: resolvedKeepAlive,
            setupCompleted: resolvedSetupDone,
            adminToken: resolvedAdminToken,
            inviteLink: provisioned.inviteLink,
            wsURL: resolvedWS,
            bundleURL: resolvedBundle,
            productID: Self.productID,
            originalTransactionID: originalTransactionID ?? existing?.originalTransactionID,
            provisionedAt: existing?.provisionedAt ?? Date()
        )

        try keychainStore.save(record)
        activeHostedHouse = record
        isEntitlementExpired = false
        state = .active(record)
        onHouseProvisioned?(record)
        return record
    }

    private static func friendlyRelayError(_ raw: String) -> String {
        switch raw {
        case "subscription_expired", "house_inactive":
            return "This Always-on house subscription has expired. Re-subscribe or check Apple Account Subscriptions."
        case "sandbox_not_allowed":
            return "Sandbox subscription verification isn’t enabled on this server."
        case "invalid_signed_transaction", "untrusted_root_certificate", "expired_certificate",
             "bundle_id_mismatch", "product_id_mismatch":
            return "Couldn’t verify your App Store receipt right now. Tap Restore Purchases to try again."
        default:
            return "Couldn’t open your Always-on house right now. Tap Restore Purchases to try again."
        }
    }

    /// Downloads the live `.fchhouse` backup bundle from `bundle_url` using the stored admin token.
    func fetchHouseBackupBundle(for record: HostedHouseRecord) async throws -> Data {
        guard let url = record.bundleURLObject else {
            throw CloudSubscriptionError.exportFailed("Invalid backup link.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 18
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(record.adminToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw CloudSubscriptionError.exportFailed("Couldn’t download backup (HTTP \(code)).")
        }
        return data
    }

    /// Generates a deterministic offline `.fchhouse` JSON fallback when running in snapshot fixtures.
    func exportBackupFileURL(for houseName: String, fallbackHouseID: String?) async throws -> URL {
        let data: Data
        if !skipStoreKit, let record = activeHostedHouse {
            data = try await fetchHouseBackupBundle(for: record)
        } else {
            let stub: [String: Any] = [
                "format": "fchhouse.v1",
                "house_id": fallbackHouseID ?? activeHostedHouse?.houseID ?? "fch_sunday",
                "name": houseName,
                "exported_at_ms": Int(Date().timeIntervalSince1970 * 1000),
            ]
            data = try JSONSerialization.data(withJSONObject: stub, options: [.prettyPrinted, .sortedKeys])
        }

        let safeSlug = houseName
            .lowercased()
            .map { $0.isLetter || $0.isNumber ? $0 : "-" }
        let fileName = String(safeSlug).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let resolvedName = fileName.isEmpty ? "family-card-house" : fileName
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(resolvedName).fchhouse")
        try data.write(to: fileURL, options: .atomic)
        return fileURL
    }

    func updateHostedHouseMetadata(
        name: String? = nil,
        slug: String?? = nil,
        houseURL: String?? = nil,
        keepAlive: Bool? = nil,
        setupCompleted: Bool? = nil
    ) {
        guard var current = activeHostedHouse else { return }
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            current.houseName = name
        }
        if let slugOpt = slug {
            current.slug = slugOpt
        }
        if let urlOpt = houseURL {
            current.houseURL = urlOpt
        }
        if let keepAlive {
            current.keepAlive = keepAlive
        }
        if let setupCompleted {
            current.setupCompleted = setupCompleted
        }
        try? keychainStore.save(current)
        activeHostedHouse = current
        if !isEntitlementExpired, case .active = state {
            state = .active(current)
        }
    }

    func clearStoredHouse() {
        try? keychainStore.clear()
        activeHostedHouse = nil
        isEntitlementExpired = false
        statusMessage = nil
        state = .idle
    }

    private func verifyHouseStillActiveOnServer(_ record: HostedHouseRecord) async -> Bool? {
        guard let url = LiveHouseClient.endpointURL(
            origin: record.resolvedOrigin,
            housePath: record.resolvedHousePath,
            path: "/api/house"
        ) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 8
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Bearer \(record.adminToken)", forHTTPHeaderField: "Authorization")
        do {
            let (data, response) = try await urlSession.data(for: req)
            guard let http = response as? HTTPURLResponse else { return nil }
            if (200..<300).contains(http.statusCode) {
                if let snap = try? JSONDecoder().decode(HouseSnapshotResponse.self, from: data) {
                    updateHostedHouseMetadata(
                        name: snap.houseName,
                        slug: .some(snap.slug),
                        houseURL: .some(snap.houseURL),
                        keepAlive: snap.keepAlive
                    )
                }
                return true
            }
            if http.statusCode == 401 || http.statusCode == 403 || http.statusCode == 404 {
                return false
            }
            return nil
        } catch {
            return nil
        }
    }

    // MARK: - Private StoreKit 2 Helpers

    private func startTransactionUpdatesListener() {
        let task = Task { [weak self] in
            for await verification in Transaction.updates {
                guard !Task.isCancelled else { break }
                await self?.handleTransactionUpdate(verification)
            }
        }
        updatesTaskBox.replace(with: task)
    }

    private func handleTransactionUpdate(_ verification: VerificationResult<Transaction>) async {
        guard case .verified(let transaction) = verification,
              transaction.productID == Self.productID
        else { return }

        let now = Date()
        let isRevoked = transaction.revocationDate != nil
        let isExpired = transaction.expirationDate.map { $0 <= now } ?? false
        if isRevoked || isExpired {
            if let existing = activeHostedHouse,
               existing.originalTransactionID == nil || existing.originalTransactionID == String(transaction.originalID)
            {
                if !isRevoked && transaction.environment == .sandbox && existing.keepAlive == true {
                    if await verifyHouseStillActiveOnServer(existing) == true {
                        await transaction.finish()
                        return
                    }
                }
                isEntitlementExpired = true
                state = .idle
            }
            await transaction.finish()
            return
        }

        if activeHostedHouse == nil || isEntitlementExpired {
            do {
                _ = try await provisionHouseCoalesced(
                    jwsRepresentation: verification.jwsRepresentation,
                    originalTransactionID: String(transaction.originalID)
                )
                await transaction.finish()
            } catch {
                // Keep transaction unfinished on transient network errors so StoreKit retries.
            }
        } else {
            await transaction.finish()
        }
    }

    private func syncCurrentEntitlementsSilently() async {
        guard !skipStoreKit else { return }
        let now = Date()
        var foundActive = false
        for await verification in Transaction.currentEntitlements {
            guard case .verified(let transaction) = verification,
                  transaction.productID == Self.productID,
                  transaction.revocationDate == nil,
                  transaction.expirationDate.map({ $0 > now }) ?? true
            else { continue }

            foundActive = true
            isEntitlementExpired = false
            if let existing = activeHostedHouse,
               existing.originalTransactionID == String(transaction.originalID)
            {
                if !isBusy {
                    state = .active(existing)
                }
            } else {
                _ = try? await provisionHouseCoalesced(
                    jwsRepresentation: verification.jwsRepresentation,
                    originalTransactionID: String(transaction.originalID)
                )
            }
            break
        }

        if !foundActive, let existing = activeHostedHouse, !isBusy {
            if let serverActive = await verifyHouseStillActiveOnServer(existing) {
                if serverActive {
                    isEntitlementExpired = false
                    state = .active(existing)
                } else {
                    isEntitlementExpired = true
                    state = .idle
                }
            } else if existing.keepAlive != true {
                isEntitlementExpired = true
                state = .idle
            }
        }
    }

    private func verifyTransaction(_ result: VerificationResult<Transaction>) throws -> Transaction {
        switch result {
        case .verified(let transaction):
            return transaction
        case .unverified:
            throw CloudSubscriptionError.verificationFailed
        }
    }
}
