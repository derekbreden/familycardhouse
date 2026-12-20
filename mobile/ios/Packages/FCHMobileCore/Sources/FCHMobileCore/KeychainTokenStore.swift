import Foundation
#if canImport(Security)
import Security
#endif

/// Errors thrown while persisting or deleting a seat session token.
public enum KeychainTokenError: LocalizedError, Equatable, Sendable {
    case encodingFailed
    case unhandledStatus(Int32)

    public var errorDescription: String? {
        switch self {
        case .encodingFailed:
            return "Could not encode seat session token as UTF-8."
        case .unhandledStatus(let status):
            return "Keychain operation failed with status \(status)."
        }
    }
}

/// Abstract token storage so production uses the Apple Keychain while unit tests
/// and SwiftUI previews can substitute an in-memory store.
public protocol TokenStoring: Sendable {
    func token(forKey key: String) -> String?
    func saveToken(_ token: String, forKey key: String) throws
    func deleteToken(forKey key: String) throws
}

public extension TokenStoring {
    static func storageKey(for origin: HouseOrigin, housePath: String = "") -> String {
        let normalized = HouseBookmark.normalizeHousePath(housePath)
        return "seat_token|\(origin.displayString)\(normalized)"
    }

    func token(for origin: HouseOrigin, housePath: String = "") -> String? {
        token(forKey: Self.storageKey(for: origin, housePath: housePath))
    }

    func saveToken(_ token: String, for origin: HouseOrigin, housePath: String = "") throws {
        try saveToken(token, forKey: Self.storageKey(for: origin, housePath: housePath))
    }

    func deleteToken(for origin: HouseOrigin, housePath: String = "") throws {
        try deleteToken(forKey: Self.storageKey(for: origin, housePath: housePath))
    }
}

/// Keychain-backed per-house seat session token store (isolated per origin and house path).
public final class KeychainTokenStore: TokenStoring, @unchecked Sendable {
    public let service: String
    public let accessGroup: String?

    public init(
        service: String = "com.familycardhouse.ios.seat-tokens",
        accessGroup: String? = nil
    ) {
        self.service = service
        self.accessGroup = accessGroup
    }

    public func token(forKey key: String) -> String? {
        #if canImport(Security)
        var query = baseQuery(forKey: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
        #else
        return nil
        #endif
    }

    public func saveToken(_ token: String, forKey key: String) throws {
        guard let data = token.data(using: .utf8) else {
            throw KeychainTokenError.encodingFailed
        }
        #if canImport(Security)
        let query = baseQuery(forKey: key)
        let update: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        if updateStatus != errSecItemNotFound {
            throw KeychainTokenError.unhandledStatus(updateStatus)
        }

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw KeychainTokenError.unhandledStatus(addStatus)
        }
        #else
        _ = data
        #endif
    }

    public func deleteToken(forKey key: String) throws {
        #if canImport(Security)
        let status = SecItemDelete(baseQuery(forKey: key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainTokenError.unhandledStatus(status)
        }
        #endif
    }

    #if canImport(Security)
    private func baseQuery(forKey key: String) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        if let accessGroup {
            q[kSecAttrAccessGroup as String] = accessGroup
        }
        return q
    }
    #endif
}

/// Thread-safe in-memory token store for unit tests, offline previews, and ephemeral sessions.
public final class InMemoryTokenStore: TokenStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: String] = [:]

    public init(initial: [String: String] = [:]) {
        self.storage = initial
    }

    public func token(forKey key: String) -> String? {
        lock.withLock { storage[key] }
    }

    public func saveToken(_ token: String, forKey key: String) throws {
        lock.withLock { storage[key] = token }
    }

    public func deleteToken(forKey key: String) throws {
        lock.withLock { _ = storage.removeValue(forKey: key) }
    }

    public func allKeys() -> [String] {
        lock.withLock { Array(storage.keys).sorted() }
    }
}
