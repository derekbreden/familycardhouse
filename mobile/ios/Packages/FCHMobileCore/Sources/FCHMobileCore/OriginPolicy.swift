import Foundation

public enum OriginNavigationDecision: Equatable, Sendable {
    case allow
    case block(reason: String)
}

/// Strict origin confinement policy for `WKWebView` navigations, redirects, subframes,
/// media capture permissions, and native JavaScript bridge messages.
public enum OriginPolicy {
    public static func isLoopbackHost(_ host: String) -> Bool {
        let normalized = stripBrackets(host)
        return normalized == "localhost"
            || normalized == "127.0.0.1"
            || normalized == "::1"
            || normalized == "0:0:0:0:0:0:0:1"
    }

    /// Returns `true` for RFC 1918 / RFC 3927 / CGNAT private IPv4 addresses, IPv6 ULA/link-local,
    /// and local mDNS suffixes (`.local`, `.lan`, `.home.arpa`).
    public static func isLocalNetworkHost(_ host: String) -> Bool {
        let normalized = stripBrackets(host)
        guard !normalized.isEmpty, !isLoopbackHost(normalized) else { return false }

        if let octets = parseIPv4Octets(normalized) {
            if octets == [0, 0, 0, 0] || octets == [255, 255, 255, 255] {
                return false
            }
            if octets[0] == 10 { return true }
            if octets[0] == 172 && (16...31).contains(octets[1]) { return true }
            if octets[0] == 192 && octets[1] == 168 { return true }
            if octets[0] == 169 && octets[1] == 254 { return true }
            if octets[0] == 100 && (64...127).contains(octets[1]) { return true }
            return false
        }

        if normalized.contains(":") {
            let first = normalized.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
                .first
                .map(String.init) ?? ""
            if let value = UInt16(first, radix: 16) {
                if (value & 0xFE00) == 0xFC00 { return true } // fc00::/7
                if (value & 0xFFC0) == 0xFE80 { return true } // fe80::/10
            }
            return false
        }

        let trimmedDot = normalized.hasSuffix(".") ? String(normalized.dropLast()) : normalized
        for suffix in [".local", ".lan", ".home.arpa"] {
            if trimmedDot.hasSuffix(suffix) {
                let prefix = String(trimmedDot.dropLast(suffix.count))
                if !prefix.isEmpty
                    && !prefix.hasPrefix(".")
                    && !prefix.hasSuffix(".")
                    && !prefix.contains("..")
                {
                    return true
                }
            }
        }
        return false
    }

    /// Validates a bare house origin string (such as `https://familycardhouse.com` or `http://192.168.1.40:8080`).
    public static func validateOrigin(_ raw: String) throws -> HouseOrigin {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw InviteLinkError.missingHost }
        guard !trimmed.contains(where: { $0.isWhitespace || $0.isNewline }) else {
            throw InviteLinkError.invalidURL
        }
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased()
        else {
            throw InviteLinkError.invalidURL
        }
        guard scheme == "https" || scheme == "http" else {
            throw InviteLinkError.untrustedScheme(scheme)
        }
        if components.user != nil
            || components.password != nil
            || components.percentEncodedUser != nil
            || components.percentEncodedPassword != nil
        {
            throw InviteLinkError.embeddedCredentialsForbidden
        }
        guard let host = components.host, !host.isEmpty else {
            throw InviteLinkError.missingHost
        }
        if let port = components.port, !(1...65535).contains(port) {
            throw InviteLinkError.invalidPort
        }
        let defaultPort = scheme == "https" ? 443 : 80
        let origin = HouseOrigin(scheme: scheme, host: host, port: components.port ?? defaultPort)
        if scheme == "http" && !origin.isLoopback && !origin.isLocalNetwork {
            throw InviteLinkError.insecurePublicHTTP(origin.host)
        }
        return origin
    }

    /// Returns `true` iff `candidate` has the exact scheme, host, and effective port as `allowedOrigin`.
    public static func isSameOrigin(_ candidate: URL, as allowedOrigin: HouseOrigin) -> Bool {
        guard let origin = HouseOrigin(url: candidate) else { return false }
        return origin == allowedOrigin
    }

    /// Origin verification for `WKSecurityOrigin` (which passes `port == 0` for default scheme ports).
    public static func isSameOrigin(
        scheme: String,
        host: String,
        port: Int,
        as allowedOrigin: HouseOrigin
    ) -> Bool {
        let lowerScheme = scheme.lowercased()
        guard lowerScheme == "https" || lowerScheme == "http" else { return false }
        let defaultPort = lowerScheme == "https" ? 443 : 80
        let effectivePort = port == 0 ? defaultPort : port
        return HouseOrigin(scheme: lowerScheme, host: host, port: effectivePort) == allowedOrigin
    }

    /// Decides whether a `WKWebView` navigation request stays strictly inside the active house origin.
    public static func decideNavigation(
        url: URL?,
        isMainFrame: Bool,
        allowedOrigin: HouseOrigin
    ) -> OriginNavigationDecision {
        guard let url else {
            return .block(reason: "Blocked empty navigation URL.")
        }

        if url.absoluteString == "about:blank" {
            return .allow
        }

        let scheme = url.scheme?.lowercased() ?? ""
        guard scheme == "https" || scheme == "http" else {
            return .block(reason: "Blocked unsupported navigation scheme '\(scheme)'.")
        }

        guard isSameOrigin(url, as: allowedOrigin) else {
            return .block(
                reason: "Blocked navigation outside \(allowedOrigin.displayString)."
            )
        }

        _ = isMainFrame
        return .allow
    }

    /// Ensures only main-frame scripts from the exact active house origin may call native handlers.
    public static func isTrustedScriptMessage(
        isMainFrame: Bool,
        scheme: String,
        host: String,
        port: Int,
        allowedOrigin: HouseOrigin
    ) -> Bool {
        guard isMainFrame else { return false }
        return isSameOrigin(scheme: scheme, host: host, port: port, as: allowedOrigin)
    }

    private static func stripBrackets(_ host: String) -> String {
        var cleaned = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if cleaned.hasPrefix("[") && cleaned.hasSuffix("]") {
            cleaned = String(cleaned.dropFirst().dropLast())
        }
        return cleaned
    }

    private static func parseIPv4Octets(_ host: String) -> [Int]? {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var octets: [Int] = []
        octets.reserveCapacity(4)
        for part in parts {
            guard !part.isEmpty, part.count <= 3, part.allSatisfy(\.isASCII), part.allSatisfy(\.isNumber) else {
                return nil
            }
            guard let val = Int(part), (0...255).contains(val) else { return nil }
            octets.append(val)
        }
        return octets
    }
}
