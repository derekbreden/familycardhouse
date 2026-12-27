import CryptoKit
import Foundation

/// Canonical web origin (`scheme://host[:port]`) for a Family Card House server.
public struct HouseOrigin: Codable, Equatable, Hashable, Sendable {
    public let scheme: String
    public let host: String
    public let port: Int

    public init(scheme: String, host: String, port: Int) {
        self.scheme = scheme.lowercased()
        self.host = Self.normalizeHost(host)
        self.port = port
    }

    public init?(url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
              let rawScheme = components.scheme?.lowercased(),
              rawScheme == "https" || rawScheme == "http",
              let rawHost = components.host, !rawHost.isEmpty
        else {
            return nil
        }
        let defaultPort = rawScheme == "https" ? 443 : 80
        let resolvedPort = components.port ?? defaultPort
        guard (1...65535).contains(resolvedPort) else { return nil }
        self.init(scheme: rawScheme, host: rawHost, port: resolvedPort)
    }

    public var isLoopback: Bool {
        OriginPolicy.isLoopbackHost(host)
    }

    public var isLocalNetwork: Bool {
        OriginPolicy.isLocalNetworkHost(host)
    }

    public var isHTTPS: Bool {
        scheme == "https"
    }

    public var displayString: String {
        let defaultPort = scheme == "https" ? 443 : 80
        let formattedHost = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        if port == defaultPort {
            return "\(scheme)://\(formattedHost)"
        }
        return "\(scheme)://\(formattedHost):\(port)"
    }

    /// Deterministic RFC 4122 v5 UUID so each visited house gets its own isolated
    /// local storage identifier (keeping seat tokens and per-house caches separate).
    public func persistentDataStoreIdentifier(housePath: String = "") -> UUID {
        let normalizedPath = housePath
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let seed = "familycardhouse.ios.datastore.v1|\(displayString)|\(normalizedPath)"
        let digest = Array(SHA256.hash(data: Data(seed.utf8)))
        var bytes = Array(digest.prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        let tuple: uuid_t = (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        )
        return UUID(uuid: tuple)
    }

    private static func normalizeHost(_ raw: String) -> String {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if cleaned.hasPrefix("[") && cleaned.hasSuffix("]") {
            cleaned = String(cleaned.dropFirst().dropLast())
        }
        return cleaned
    }
}

/// A saved house bookmark on this device so returning guests sit straight back down.
public struct HouseBookmark: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    /// Older bookmarks have one name and no record of who chose it.
    fileprivate enum NameSource: String, Codable, Sendable { case house, unconfirmed }
    fileprivate var nameSource: NameSource? = .house
    public var name: String
    public var reportedHouseName: String? { nameSource == .house ? name : nil }
    public fileprivate(set) var localName: String?
    public var savedName: String { localName ?? name }
    public let origin: HouseOrigin
    public let housePath: String
    public var lastInviteCode: String?
    public var seatFragment: String?
    public var lastVisitedAt: Date

    public init(
        id: String? = nil,
        name: String,
        origin: HouseOrigin,
        housePath: String = "",
        lastInviteCode: String? = nil,
        seatFragment: String? = nil,
        lastVisitedAt: Date = Date()
    ) {
        let cleanPath = Self.normalizeHousePath(housePath)
        self.id = id ?? "\(origin.displayString)\(cleanPath)"
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = trimmedName.isEmpty ? origin.host : String(trimmedName.prefix(64))
        self.origin = origin
        self.housePath = cleanPath
        self.lastInviteCode = lastInviteCode
        self.seatFragment = seatFragment
        self.lastVisitedAt = lastVisitedAt
    }

    /// URL used to reopen the house directly (preserving seat fragment or invite path).
    public var entryURL: URL? {
        var components = URLComponents(string: origin.displayString)
        if let code = lastInviteCode, !code.isEmpty {
            let prefix = housePath.isEmpty ? "" : housePath
            components?.path = "\(prefix)/join/\(code)"
        } else {
            components?.path = housePath.isEmpty ? "/" : "\(housePath)/"
        }
        if let fragment = seatFragment, !fragment.isEmpty {
            components?.fragment = fragment
        }
        return components?.url
    }

    public var dataStoreIdentifier: UUID {
        origin.persistentDataStoreIdentifier(housePath: housePath)
    }

    static func normalizeHousePath(_ raw: String) -> String {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.contains("//") {
            cleaned = cleaned.replacingOccurrences(of: "//", with: "/")
        }
        while cleaned.count > 1 && cleaned.hasSuffix("/") {
            cleaned.removeLast()
        }
        if cleaned == "/" || cleaned.isEmpty {
            return ""
        }
        return cleaned.hasPrefix("/") ? cleaned : "/\(cleaned)"
    }
}

/// Persists recently visited houses locally on the device.
public final class HouseBookmarkStore: @unchecked Sendable {
    public static let defaultKey = "com.familycardhouse.ios.saved_houses.v1"

    private let defaults: UserDefaults
    private let storageKey: String

    public init(defaults: UserDefaults = .standard, storageKey: String = HouseBookmarkStore.defaultKey) {
        self.defaults = defaults
        self.storageKey = storageKey
    }

    public func load() -> [HouseBookmark] {
        guard let data = defaults.data(forKey: storageKey),
              var decoded = try? JSONDecoder().decode([HouseBookmark].self, from: data)
        else {
            return []
        }
        // Keep the label someone could see before upgrading. A generated address
        // placeholder can still give way to the first real name from the house.
        for i in decoded.indices where decoded[i].nameSource == nil {
            let old = decoded[i]
            let fallback = addressLabel(origin: old.origin, housePath: old.housePath)
            if old.localName == nil, old.name != old.origin.host, old.name != fallback {
                decoded[i].localName = old.name
            }
            decoded[i].nameSource = .unconfirmed
        }
        return decoded.sorted { $0.lastVisitedAt > $1.lastVisitedAt }
    }

    @discardableResult
    public func recordVisit(
        from invite: ParsedInviteLink,
        name: String? = nil,
        visitedAt: Date = Date()
    ) -> HouseBookmark {
        var items = load()
        let key = "\(invite.origin.displayString)\(invite.housePath)"
        let previous = items.first(where: { $0.id == key })
        let explicit = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedName = explicit.isEmpty
            ? previous?.name ?? addressLabel(origin: invite.origin, housePath: invite.housePath) ?? "Family Card House"
            : explicit

        var updated = HouseBookmark(
            id: key,
            name: resolvedName,
            origin: invite.origin,
            housePath: invite.housePath,
            lastInviteCode: invite.inviteCode.isEmpty ? previous?.lastInviteCode : invite.inviteCode,
            seatFragment: invite.privateSeatToken == nil ? (invite.seatFragment ?? previous?.seatFragment) : nil,
            lastVisitedAt: visitedAt
        )
        if explicit.isEmpty { updated.nameSource = previous?.nameSource ?? .unconfirmed }
        updated.localName = previous?.localName

        items.removeAll { $0.id == key }
        items.insert(updated, at: 0)
        persist(items)
        return updated
    }

    public func updateSeatFragment(forBookmarkID id: String, fragment: String?) {
        var items = load()
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].seatFragment = fragment
        persist(items)
    }

    /// Clearing the label is a separate choice, even when the two names happen to match.
    public func rename(id: String, to newName: String?) {
        let label = newName.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64)) }
        guard label != "" else { return }
        var items = load()
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].localName = label
        persist(items)
    }

    public func updateHouseName(id: String, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var items = load()
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].name = String(trimmed.prefix(64))
        items[idx].nameSource = .house
        persist(items)
    }

    public func remove(id: String) {
        var items = load()
        items.removeAll { $0.id == id }
        persist(items)
    }

    public func clearAll() {
        defaults.removeObject(forKey: storageKey)
    }

    private func persist(_ items: [HouseBookmark]) {
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: storageKey)
        }
    }

    private func addressLabel(origin: HouseOrigin, housePath: String) -> String? {
        if origin.host == "demo.familycardhouse.com" {
            return "Live Demo House"
        }
        guard origin.host == "familycardhouse.com" else { return origin.host }
        return housePath.split(separator: "/").last.map { "House \($0)" }
    }
}
