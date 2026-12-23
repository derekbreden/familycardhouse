import AuthenticationServices
import CryptoKit
import Foundation
import FCHMobileCore
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum HouseAuthError: LocalizedError, Equatable, Sendable {
    case cancelled
    case missingAnchor
    case invalidCredential
    case invalidURL
    case server(String)

    var errorDescription: String? {
        switch self {
        case .cancelled:
            return nil
        case .missingAnchor:
            return "Couldn’t present the system sign-in sheet right now."
        case .invalidCredential:
            return "Apple didn’t return a valid sign-in credential. Please try again."
        case .invalidURL:
            return "Couldn’t build the sign-in address."
        case .server(let msg):
            return msg.isEmpty ? "Sign-in couldn’t be completed. Please try again." : msg
        }
    }
}

/// Native Apple HIG authentication coordinator:
/// - Primary: Passkeys (`ASAuthorizationPlatformPublicKeyCredentialProvider`, `rpId: "familycardhouse.com"`)
/// - Fallbacks: Sign in with Apple (`ASAuthorizationAppleIDProvider`) & Sign in with Google (`ASWebAuthenticationSession`)
@MainActor
final class HouseAuthManager: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding, ASWebAuthenticationPresentationContextProviding {
    private var authContinuation: CheckedContinuation<ASAuthorization, Error>?
    private var activeController: ASAuthorizationController?
    private var webAuthSession: ASWebAuthenticationSession?

    static var defaultPasskeyLabel: String {
        #if os(iOS)
        return UIDevice.current.userInterfaceIdiom == .pad ? "iPad Passkey" : "iPhone Passkey"
        #else
        return "Mac Passkey"
        #endif
    }

    // MARK: - Passkey Registration (Link Seat or Porch)

    func registerPasskey(
        client: LiveHouseClient,
        origin: HouseOrigin,
        housePath: String,
        token: String?,
        label: String = HouseAuthManager.defaultPasskeyLabel,
        guestName: String? = nil
    ) async throws -> AuthCompletionResponse {
        let opts = try await client.requestPasskeyRegisterOptions(
            origin: origin,
            housePath: housePath,
            token: token,
            label: label,
            guestName: guestName
        )
        guard let challengeData = Self.base64URLDecode(opts.challenge),
              let userIDData = Self.base64URLDecode(opts.user.id)
        else {
            throw HouseAuthError.invalidCredential
        }

        let provider = ASAuthorizationPlatformPublicKeyCredentialProvider(relyingPartyIdentifier: opts.rp.id)
        let request = provider.createCredentialRegistrationRequest(
            challenge: challengeData,
            name: opts.user.name,
            userID: userIDData
        )
        request.userVerificationPreference = .preferred

        let authorization = try await performAuthorization(requests: [request])
        guard let cred = authorization.credential as? ASAuthorizationPlatformPublicKeyCredentialRegistration,
              let attestation = cred.rawAttestationObject
        else {
            throw HouseAuthError.invalidCredential
        }

        return try await client.verifyPasskeyRegister(
            origin: origin,
            housePath: housePath,
            token: token,
            challenge: opts.challenge,
            label: label,
            credentialID: Self.base64URLEncode(cred.credentialID),
            clientDataJSON: Self.base64URLEncode(cred.rawClientDataJSON),
            attestationObject: Self.base64URLEncode(attestation)
        )
    }

    // MARK: - Passkey Sign-In

    func signInWithPasskey(
        client: LiveHouseClient,
        origin: HouseOrigin,
        housePath: String
    ) async throws -> AuthCompletionResponse {
        let opts = try await client.requestPasskeyLoginOptions(origin: origin, housePath: housePath)
        guard let challengeData = Self.base64URLDecode(opts.challenge) else {
            throw HouseAuthError.invalidCredential
        }

        let provider = ASAuthorizationPlatformPublicKeyCredentialProvider(relyingPartyIdentifier: opts.rpId)
        let request = provider.createCredentialAssertionRequest(challenge: challengeData)
        request.userVerificationPreference = .preferred

        let authorization = try await performAuthorization(requests: [request])
        guard let cred = authorization.credential as? ASAuthorizationPlatformPublicKeyCredentialAssertion,
              let authData = cred.rawAuthenticatorData,
              let signature = cred.signature
        else {
            throw HouseAuthError.invalidCredential
        }

        return try await client.verifyPasskeyLogin(
            origin: origin,
            housePath: housePath,
            challenge: opts.challenge,
            credentialID: Self.base64URLEncode(cred.credentialID),
            clientDataJSON: Self.base64URLEncode(cred.rawClientDataJSON),
            authenticatorData: Self.base64URLEncode(authData),
            signature: Self.base64URLEncode(signature),
            userHandle: cred.userID.map(Self.base64URLEncode)
        )
    }

    // MARK: - Native Sign in with Apple

    func signInWithApple(
        client: LiveHouseClient,
        origin: HouseOrigin,
        housePath: String,
        token: String?,
        mode: String
    ) async throws -> AuthCompletionResponse {
        let rawNonce = Self.randomHex(byteCount: 24)
        let hashedNonce = Self.sha256Hex(rawNonce)

        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce = hashedNonce

        let authorization = try await performAuthorization(requests: [request])
        guard let cred = authorization.credential as? ASAuthorizationAppleIDCredential,
              let idTokenData = cred.identityToken,
              let idToken = String(data: idTokenData, encoding: .utf8)
        else {
            throw HouseAuthError.invalidCredential
        }

        var suggestedName: String? = nil
        if let nameParts = cred.fullName {
            let formatted = PersonNameComponentsFormatter.localizedString(from: nameParts, style: .short)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !formatted.isEmpty {
                suggestedName = formatted
            }
        }

        return try await client.verifyAppleNative(
            origin: origin,
            housePath: housePath,
            token: token,
            identityToken: idToken,
            nonce: rawNonce,
            mode: mode,
            displayName: suggestedName
        )
    }

    // MARK: - Sign in with Google (ASWebAuthenticationSession)

    func signInWithGoogle(
        client: LiveHouseClient,
        origin: HouseOrigin,
        housePath: String,
        authOrigin: String?,
        houseTarget: String,
        token: String?,
        mode: String
    ) async throws -> AuthCompletionResponse {
        var linkTicket: String? = nil
        if mode == "link" {
            guard let token else { throw LiveHouseError.unauthorized }
            linkTicket = try await client.createLinkIntent(origin: origin, housePath: housePath, token: token)
        }

        let base = (authOrigin ?? "https://relay.familycardhouse.com").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard var components = URLComponents(string: "\(base)/v1/auth/google/start") else {
            throw HouseAuthError.invalidURL
        }
        var items = [
            URLQueryItem(name: "house", value: houseTarget),
            URLQueryItem(name: "mode", value: mode),
            URLQueryItem(name: "platform", value: "ios"),
        ]
        if let linkTicket {
            items.append(URLQueryItem(name: "link_ticket", value: linkTicket))
        }
        components.queryItems = items
        guard let startURL = components.url else {
            throw HouseAuthError.invalidURL
        }

        let callbackURL = try await performWebAuth(url: startURL, callbackScheme: "familycardhouse")
        let cbComponents = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)
        let query = Dictionary(uniqueKeysWithValues: (cbComponents?.queryItems ?? []).compactMap { item -> (String, String)? in
            guard let v = item.value else { return nil }
            return (item.name, v)
        })
        if let err = query["error"], !err.isEmpty {
            if err == "cancelled" { throw HouseAuthError.cancelled }
            throw HouseAuthError.server("Google sign-in couldn’t be completed. Please try again.")
        }
        guard let code = query["code"], !code.isEmpty else {
            throw HouseAuthError.invalidCredential
        }

        return try await client.completeAuthCode(origin: origin, housePath: housePath, code: code)
    }

    // MARK: - ASAuthorizationController & ASWebAuthenticationSession Internals

    private func performAuthorization(requests: [ASAuthorizationRequest]) async throws -> ASAuthorization {
        try await withCheckedThrowingContinuation { continuation in
            self.authContinuation = continuation
            let controller = ASAuthorizationController(authorizationRequests: requests)
            controller.delegate = self
            controller.presentationContextProvider = self
            self.activeController = controller
            controller.performRequests()
        }
    }

    private func performWebAuth(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { [weak self] callbackURL, error in
                Task { @MainActor in
                    self?.webAuthSession = nil
                    if let error {
                        let ns = error as NSError
                        if ns.domain == ASWebAuthenticationSessionErrorDomain,
                           ns.code == ASWebAuthenticationSessionError.canceledLogin.rawValue
                        {
                            continuation.resume(throwing: HouseAuthError.cancelled)
                        } else {
                            continuation.resume(throwing: HouseAuthError.server(error.localizedDescription))
                        }
                        return
                    }
                    guard let callbackURL else {
                        continuation.resume(throwing: HouseAuthError.cancelled)
                        return
                    }
                    continuation.resume(returning: callbackURL)
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.webAuthSession = session
            if !session.start() {
                self.webAuthSession = nil
                continuation.resume(throwing: HouseAuthError.missingAnchor)
            }
        }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        Task { @MainActor in
            let cont = self.authContinuation
            self.authContinuation = nil
            self.activeController = nil
            cont?.resume(returning: authorization)
        }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        Task { @MainActor in
            let cont = self.authContinuation
            self.authContinuation = nil
            self.activeController = nil
            if let authErr = error as? ASAuthorizationError,
               authErr.code == .canceled || authErr.code == .unknown
            {
                cont?.resume(throwing: HouseAuthError.cancelled)
            } else {
                cont?.resume(throwing: HouseAuthError.server(error.localizedDescription))
            }
        }
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        Self.currentPresentationAnchor()
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        Self.currentPresentationAnchor()
    }

    private static func currentPresentationAnchor() -> ASPresentationAnchor {
        #if canImport(UIKit)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let active = scenes.first(where: { $0.activationState == .foregroundActive }),
           let keyWindow = active.windows.first(where: \.isKeyWindow) ?? active.windows.first
        {
            return keyWindow
        }
        if let anyWindow = scenes.flatMap(\.windows).first {
            return anyWindow
        }
        return ASPresentationAnchor()
        #elseif canImport(AppKit)
        return NSApplication.shared.keyWindow ?? NSApplication.shared.windows.first ?? ASPresentationAnchor()
        #endif
    }

    // MARK: - Encoding & Nonce Helpers

    static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func base64URLDecode(_ raw: String) -> Data? {
        var b64 = raw
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let pad = (4 - (b64.count % 4)) % 4
        if pad == 3 { return nil }
        b64 += String(repeating: "=", count: pad)
        return Data(base64Encoded: b64)
    }

    private static func randomHex(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    private static func sha256Hex(_ value: String) -> String {
        let digest = SHA256.hash(data: Data(value.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
