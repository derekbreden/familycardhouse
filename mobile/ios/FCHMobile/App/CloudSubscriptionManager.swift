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
    let adminToken: String
    let inviteLink: String
    let wsURL: String
    let bundleURL: String
    let productID: String
    let originalTransactionID: String?
    let provisionedAt: Date

    var resolvedOrigin: HouseOrigin {
        if let url = URL(string: bundleURL), let origin = HouseOrigin(url: url) {
            return origin
        }
        if let url = URL(string: inviteLink), let origin = HouseOrigin(url: url) {
            return origin
        }
        return HouseOrigin(scheme: "https", host: "relay.familycardhouse.com", port: 443)
    }

    var resolvedHousePath: String {
        "/v1/managed/\(houseID)"
    }

    var inviteURLObject: URL? {
        URL(string: inviteLink)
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
    let adminToken: String?
    let inviteCode: String?
    let inviteLink: String?
    let wsURL: String?
    let bundleURL: String?
    let alreadyExisted: Bool?

    enum CodingKeys: String, CodingKey {
        case name
        case houseID = "house_id"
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
    let adminToken: String?
    let inviteCode: String?
    let inviteLink: String?
    let wsURL: String?
    let bundleURL: String?
    let alreadyExisted: Bool?

    enum CodingKeys: String, CodingKey {
        case ok, error, provisioned, name
        case houseID = "house_id"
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
    static let termsURL = URL(string: "https://familycardhouse.com/terms.html")!
    static let privacyURL = URL(string: "https://familycardhouse.com/-/privacy")!

    private let keychainStore: HostedHouseKeychainStore
    private let provisionBaseURL: URL
    private let urlSession: URLSession
    private let skipStoreKit: Bool
    private let updatesTaskBox = SubscriptionTaskBox()

    private(set) var product: Product?
    private(set) var state: CloudSubscriptionState = .idle
    private(set) var activeHostedHouse: HostedHouseRecord?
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
        activeHostedHouse != nil
    }

    var isBusy: Bool {
        switch state {
        case .purchasing, .provisioning, .restoring:
            return true
        case .idle, .loadingProduct, .pendingApproval, .active, .failed:
            return false
        }
    }

    /// Localized StoreKit 2 monthly price (e.g. `"$20.00 / month"`, `"€22.00 / month"`, `"¥3,000 / month"`),
    /// with optional snapshot override for deterministic localized Store screenshot rendering.
    var displayPrice: String {
        if let displayPriceOverride { return displayPriceOverride }
        guard let product else { return Self.fallbackDisplayPrice }
        return "\(product.displayPrice) / month"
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
                state = activeHostedHouse.map(CloudSubscriptionState.active) ?? .idle
            }
        } catch {
            if case .loadingProduct = state {
                state = activeHostedHouse.map(CloudSubscriptionState.active) ?? .idle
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
                let record = try await provisionHouse(
                    jwsRepresentation: jws,
                    originalTransactionID: String(transaction.originalID),
                    houseName: houseName,
                    hostName: hostName
                )
                await transaction.finish()
                return record
            case .userCancelled:
                state = activeHostedHouse.map(CloudSubscriptionState.active) ?? .idle
                return nil
            case .pending:
                state = .pendingApproval
                statusMessage = "Waiting for Apple approval. Your Always-on house will open as soon as it completes."
                return nil
            @unknown default:
                state = activeHostedHouse.map(CloudSubscriptionState.active) ?? .idle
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
            for await verification in Transaction.currentEntitlements {
                guard case .verified(let transaction) = verification,
                      transaction.productID == Self.productID,
                      transaction.revocationDate == nil
                else { continue }

                if let existing = activeHostedHouse,
                   existing.originalTransactionID == String(transaction.originalID)
                {
                    state = .active(existing)
                    statusMessage = "Your Always-on house is ready."
                    return existing
                }

                let record = try await provisionHouse(
                    jwsRepresentation: verification.jwsRepresentation,
                    originalTransactionID: String(transaction.originalID),
                    houseName: houseName,
                    hostName: hostName
                )
                statusMessage = "Your Always-on house has been restored."
                return record
            }

            if let existing = activeHostedHouse {
                state = .active(existing)
                return existing
            }
            state = .failed("No active Always-on house subscription was found for this Apple Account.")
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
        } catch {
            statusMessage = "Open Apple Settings → Subscriptions to manage or cancel anytime."
        }
        #elseif canImport(AppKit)
        if let url = URL(string: "https://apps.apple.com/account/subscriptions") {
            NSWorkspace.shared.open(url)
        }
        #endif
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
        if let cleanHost = hostName?.trimmingCharacters(in: .whitespacesAndNewlines), !cleanHost.isEmpty {
            payload["host_name"] = String(cleanHost.prefix(32))
        }
        request.httpBody = try JSONEncoder().encode(payload)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw CloudSubscriptionError.provisioningFailed(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw CloudSubscriptionError.provisioningFailed("Unexpected response while creating your Always-on house.")
        }

        let envelope = try? JSONDecoder().decode(ManagedAppleProvisionEnvelope.self, from: data)
        guard (200..<300).contains(http.statusCode),
              let provisioned = envelope?.extractPayload()
        else {
            let reason = envelope?.error ?? "HTTP \(http.statusCode)"
            throw CloudSubscriptionError.provisioningFailed(reason)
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

        let resolvedInviteLink = provisioned.inviteLink
            ?? existing?.inviteLink
            ?? "https://familycardhouse.com/h/\(provisioned.houseID)"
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

        let record = HostedHouseRecord(
            houseID: provisioned.houseID,
            houseName: finalName,
            adminToken: resolvedAdminToken,
            inviteLink: resolvedInviteLink,
            wsURL: resolvedWS,
            bundleURL: resolvedBundle,
            productID: Self.productID,
            originalTransactionID: originalTransactionID ?? existing?.originalTransactionID,
            provisionedAt: existing?.provisionedAt ?? Date()
        )

        try keychainStore.save(record)
        activeHostedHouse = record
        state = .active(record)
        onHouseProvisioned?(record)
        return record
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

    func clearStoredHouse() {
        try? keychainStore.clear()
        activeHostedHouse = nil
        state = .idle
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
        if transaction.revocationDate == nil, activeHostedHouse == nil {
            _ = try? await provisionHouse(
                jwsRepresentation: verification.jwsRepresentation,
                originalTransactionID: String(transaction.originalID)
            )
        }
        await transaction.finish()
    }

    private func syncCurrentEntitlementsSilently() async {
        guard activeHostedHouse == nil else { return }
        for await verification in Transaction.currentEntitlements {
            guard case .verified(let transaction) = verification,
                  transaction.productID == Self.productID,
                  transaction.revocationDate == nil
            else { continue }
            _ = try? await provisionHouse(
                jwsRepresentation: verification.jwsRepresentation,
                originalTransactionID: String(transaction.originalID)
            )
            break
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
