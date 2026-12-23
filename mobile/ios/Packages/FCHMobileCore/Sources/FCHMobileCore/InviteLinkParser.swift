import Foundation

public enum InviteSourceKind: String, Codable, Equatable, Hashable, Sendable {
    case universalLink
    case directHTTPS
    case localNetworkHTTP
    case loopbackHTTP
    case customScheme
}

public enum InviteLinkError: LocalizedError, Equatable, Sendable {
    case empty
    case invalidURL
    case untrustedScheme(String)
    case embeddedCredentialsForbidden
    case insecurePublicHTTP(String)
    case missingHost
    case invalidPort
    case missingInviteCode
    case invalidInviteCode
    case invalidHousePath

    public var errorDescription: String? {
        switch self {
        case .empty:
            return "Paste a Family Card House invite link."
        case .invalidURL:
            return "That does not look like a valid invite link."
        case .untrustedScheme(let scheme):
            return "Unsupported link scheme '\(scheme)'."
        case .embeddedCredentialsForbidden:
            return "Invite links must not include embedded usernames or passwords."
        case .insecurePublicHTTP(let host):
            return "Plain HTTP is only permitted for home Wi-Fi or loopback hosts. Use https:// for '\(host)'."
        case .missingHost:
            return "The invite link is missing a host address."
        case .invalidPort:
            return "The invite link port must be between 1 and 65535."
        case .missingInviteCode:
            return "The invite link does not include a join code."
        case .invalidInviteCode:
            return "The invite join code contains invalid characters."
        case .invalidHousePath:
            return "The invite link contains an invalid house path."
        }
    }
}

/// Validated house origin and invite join code parsed from an invitation link.
public struct ParsedInviteLink: Equatable, Hashable, Sendable {
    public let origin: HouseOrigin
    public let housePath: String
    public let inviteCode: String
    public let seatFragment: String?
    public let destinationURL: URL
    public let sourceKind: InviteSourceKind

    /// The host's “Help switch device” link carries a seat credential only in its fragment.
    public var privateSeatToken: String? {
        guard let fragment = seatFragment, fragment.hasPrefix("seat=") else { return nil }
        let token = fragment.dropFirst(5)
        guard token.count == 32, token.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        return String(token)
    }

    /// True when the link points directly to a house front door (e.g. `https://miller.familycardhouse.com`)
    /// rather than a game-specific `/join/<code>` link or private `#seat=...` link.
    public var isHouseDoorway: Bool {
        inviteCode.isEmpty && privateSeatToken == nil
    }

    public init(
        origin: HouseOrigin,
        housePath: String,
        inviteCode: String,
        seatFragment: String?,
        destinationURL: URL,
        sourceKind: InviteSourceKind
    ) {
        self.origin = origin
        self.housePath = housePath
        self.inviteCode = inviteCode
        self.seatFragment = seatFragment
        self.destinationURL = destinationURL
        self.sourceKind = sourceKind
    }
}

/// Parses Family Card House invite links from Universal Links, direct laptop HTTPS/LAN URLs,
/// and `familycardhouse://join?...` deep links while strictly rejecting untrusted schemes.
public enum InviteLinkParser {
    public static let defaultUniversalHost = "familycardhouse.com"
    public static let customScheme = "familycardhouse"

    public static func parse(_ rawInput: String) throws -> ParsedInviteLink {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw InviteLinkError.empty
        }
        guard !trimmed.contains(where: { $0.isWhitespace || $0.isNewline || $0.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) }) else {
            throw InviteLinkError.invalidURL
        }
        let candidate: String
        if !trimmed.contains("://") && trimmed.lowercased().hasSuffix(".\(defaultUniversalHost)") {
            candidate = "https://\(trimmed)"
        } else {
            candidate = trimmed
        }
        guard let url = URL(string: candidate) else {
            throw InviteLinkError.invalidURL
        }
        return try parse(url)
    }

    public static func parse(_ url: URL) throws -> ParsedInviteLink {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
              let rawScheme = components.scheme?.lowercased(),
              !rawScheme.isEmpty
        else {
            throw InviteLinkError.invalidURL
        }

        if components.user != nil
            || components.password != nil
            || components.percentEncodedUser != nil
            || components.percentEncodedPassword != nil
        {
            throw InviteLinkError.embeddedCredentialsForbidden
        }

        switch rawScheme {
        case customScheme:
            return try parseCustomScheme(components)
        case "https", "http":
            return try parseWebInvite(components, scheme: rawScheme)
        default:
            throw InviteLinkError.untrustedScheme(rawScheme)
        }
    }

    private static func parseCustomScheme(_ components: URLComponents) throws -> ParsedInviteLink {
        let hostToken = components.host?.lowercased() ?? ""
        let pathSegments = components.path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)
        let query = queryDictionary(from: components)

        // Supported custom-scheme forms:
        // - familycardhouse://join?code=<CODE>&host=https://familycardhouse.com
        // - familycardhouse://join?url=https://192.168.1.25:8443/join/<CODE>
        // - familycardhouse://join/<CODE>?host=https://...
        if let wrappedURL = query["url"], !wrappedURL.isEmpty {
            let parsed = try parse(wrappedURL)
            return ParsedInviteLink(
                origin: parsed.origin,
                housePath: parsed.housePath,
                inviteCode: parsed.inviteCode,
                seatFragment: sanitizeFragment(components.fragment) ?? parsed.seatFragment,
                destinationURL: parsed.destinationURL,
                sourceKind: .customScheme
            )
        }

        guard hostToken == "join" || pathSegments.first?.lowercased() == "join" else {
            throw InviteLinkError.invalidURL
        }

        let codeFromPath: String?
        if hostToken == "join" {
            codeFromPath = pathSegments.first
        } else if pathSegments.count >= 2 {
            codeFromPath = pathSegments[1]
        } else {
            codeFromPath = nil
        }

        let rawCode = query["code"] ?? codeFromPath ?? ""
        let code = try validateInviteCode(rawCode)

        let rawOrigin = query["host"] ?? query["origin"] ?? "https://\(defaultUniversalHost)"
        let origin = try OriginPolicy.validateOrigin(rawOrigin)
        let housePath = try validateHousePath(query["house"] ?? "")
        let fragment = sanitizeFragment(components.fragment)
        let destination = try buildDestinationURL(
            origin: origin,
            housePath: housePath,
            inviteCode: code,
            seatFragment: fragment
        )

        return ParsedInviteLink(
            origin: origin,
            housePath: housePath,
            inviteCode: code,
            seatFragment: fragment,
            destinationURL: destination,
            sourceKind: .customScheme
        )
    }

    private static func parseWebInvite(_ components: URLComponents, scheme: String) throws -> ParsedInviteLink {
        guard let rawHost = components.host, !rawHost.isEmpty else {
            throw InviteLinkError.missingHost
        }

        if let port = components.port, !(1...65535).contains(port) {
            throw InviteLinkError.invalidPort
        }

        let defaultPort = scheme == "https" ? 443 : 80
        let port = components.port ?? defaultPort
        let origin = HouseOrigin(scheme: scheme, host: rawHost, port: port)

        let sourceKind: InviteSourceKind
        if scheme == "https" {
            if origin.host == defaultUniversalHost || origin.host.hasSuffix(".\(defaultUniversalHost)") {
                sourceKind = .universalLink
            } else {
                sourceKind = .directHTTPS
            }
        } else if origin.isLoopback {
            sourceKind = .loopbackHTTP
        } else if origin.isLocalNetwork {
            sourceKind = .localNetworkHTTP
        } else {
            throw InviteLinkError.insecurePublicHTTP(origin.host)
        }

        let segments = components.path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)
        let query = queryDictionary(from: components)

        let managed = segments.count == 3 && segments.prefix(2).elementsEqual(["v1", "managed"])
        if segments.isEmpty || managed, let fragment = sanitizeFragment(components.fragment) {
            let housePath = try validateHousePath(segments.joined(separator: "/"))
            let seat = ParsedInviteLink(
                origin: origin, housePath: housePath, inviteCode: "", seatFragment: fragment,
                destinationURL: try buildDestinationURL(origin: origin, housePath: housePath, inviteCode: "", seatFragment: fragment),
                sourceKind: sourceKind
            )
            guard seat.privateSeatToken != nil else { throw InviteLinkError.missingInviteCode }
            return seat
        }

        // Bare claimed house doorway: https://<slug>.familycardhouse.com (or /v1/managed/<id>)
        let reservedDoorwayHosts: Set<String> = ["www", "relay", "api", "status", "mail", "docs", "cdn", "demo", "downloads"]
        let hostLower = origin.host.lowercased()
        let isClaimedSubdomain: Bool = {
            guard scheme == "https",
                  hostLower.hasSuffix(".\(defaultUniversalHost)")
            else { return false }
            let label = String(hostLower.dropLast(".\(defaultUniversalHost)".count))
            return !label.isEmpty && !label.contains(".") && !reservedDoorwayHosts.contains(label)
        }()
        if (segments.isEmpty && isClaimedSubdomain) || managed {
            let housePath = try validateHousePath(segments.joined(separator: "/"))
            return ParsedInviteLink(
                origin: origin,
                housePath: housePath,
                inviteCode: "",
                seatFragment: nil,
                destinationURL: try buildDestinationURL(origin: origin, housePath: housePath, inviteCode: "", seatFragment: nil),
                sourceKind: sourceKind
            )
        }

        // Match:
        // - /join/<CODE>
        // - /join?code=<CODE>
        // - /h/<HOUSE>/join/<CODE>
        // - /<prefix>/join/<CODE>
        guard let joinIndex = segments.firstIndex(where: { $0.lowercased() == "join" }) else {
            throw InviteLinkError.missingInviteCode
        }

        let prefixSegments = Array(segments[..<joinIndex])
        let housePathRaw = prefixSegments.isEmpty ? "" : "/" + prefixSegments.joined(separator: "/")
        let housePath = try validateHousePath(housePathRaw)

        let trailing = Array(segments[(joinIndex + 1)...])
        if trailing.count > 1 {
            throw InviteLinkError.invalidInviteCode
        }

        let rawCode = query["invite"] ?? trailing.first ?? query["code"] ?? ""
        let code = try validateInviteCode(rawCode)
        let fragment = sanitizeFragment(components.fragment)
        let destination = try buildDestinationURL(
            origin: origin,
            housePath: housePath,
            inviteCode: code,
            seatFragment: fragment
        )

        return ParsedInviteLink(
            origin: origin,
            housePath: housePath,
            inviteCode: code,
            seatFragment: fragment,
            destinationURL: destination,
            sourceKind: sourceKind
        )
    }

    private static func validateInviteCode(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw InviteLinkError.missingInviteCode
        }
        guard (4...128).contains(trimmed.count) else {
            throw InviteLinkError.invalidInviteCode
        }
        let valid = trimmed.unicodeScalars.allSatisfy { scalar in
            let v = scalar.value
            return (v >= 0x30 && v <= 0x39) // 0-9
                || (v >= 0x41 && v <= 0x5A) // A-Z
                || (v >= 0x61 && v <= 0x7A) // a-z
                || v == 0x2D // -
                || v == 0x5F // _
        }
        guard valid else {
            throw InviteLinkError.invalidInviteCode
        }
        return trimmed
    }

    private static func validateHousePath(_ raw: String) throws -> String {
        let normalized = HouseBookmark.normalizeHousePath(raw)
        if normalized.isEmpty {
            return ""
        }
        let segments = normalized.split(separator: "/").map(String.init)
        for seg in segments {
            if seg == "." || seg == ".." || seg.contains("..") {
                throw InviteLinkError.invalidHousePath
            }
            let safe = seg.unicodeScalars.allSatisfy { scalar in
                let v = scalar.value
                return (v >= 0x30 && v <= 0x39)
                    || (v >= 0x41 && v <= 0x5A)
                    || (v >= 0x61 && v <= 0x7A)
                    || v == 0x2D
                    || v == 0x5F
            }
            if !safe {
                throw InviteLinkError.invalidHousePath
            }
        }
        return normalized
    }

    private static func sanitizeFragment(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 512 else { return nil }
        if trimmed.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) {
            return nil
        }
        return trimmed
    }

    private static func buildDestinationURL(
        origin: HouseOrigin,
        housePath: String,
        inviteCode: String,
        seatFragment: String?
    ) throws -> URL {
        guard var components = URLComponents(string: origin.displayString) else {
            throw InviteLinkError.invalidURL
        }
        components.path = inviteCode.isEmpty ? "\(housePath)/" : "\(housePath)/join/\(inviteCode)"
        components.fragment = seatFragment
        guard let url = components.url, OriginPolicy.isSameOrigin(url, as: origin) else {
            throw InviteLinkError.invalidURL
        }
        return url
    }

    private static func queryDictionary(from components: URLComponents) -> [String: String] {
        var result: [String: String] = [:]
        for item in components.queryItems ?? [] {
            if let value = item.value, !value.isEmpty {
                result[item.name.lowercased()] = value
            }
        }
        return result
    }
}
