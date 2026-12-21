import Foundation

// MARK: - Live House HTTP & WebSocket Models

public enum HouseRoleWire: String, Codable, Equatable, Hashable, Sendable {
    case host
    case coHost = "co_host"
    case player
    case spectator

    public var canManageHouse: Bool {
        self == .host || self == .coHost
    }

    public var canPlay: Bool {
        self != .spectator
    }
}

public struct PublicSeatWire: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let role: HouseRoleWire

    public init(id: String, name: String, role: HouseRoleWire) {
        self.id = id
        self.name = name
        self.role = role
    }
}

public struct SeatedCredentials: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let role: HouseRoleWire
    public let sessionToken: String
    public let deviceGeneration: UInt64
    public let active: Bool
    public let joinedAtMs: UInt64

    public enum CodingKeys: String, CodingKey {
        case id, name, role, active
        case sessionToken = "session_token"
        case deviceGeneration = "device_generation"
        case joinedAtMs = "joined_at_ms"
    }
}

/// Response from `GET /api/status` or `GET /status` (supports both Rust host and demo relay).
public struct HouseStatusResponse: Codable, Equatable, Sendable {
    public let ok: Bool?
    public let online: Bool
    public let demo: Bool?
    public let service: String?
    public let version: String?
    public let houseID: String?
    public let houseName: String?
    public let connectionMode: String?
    public let seats: Int?
    public let activeGame: GameKind?
    public let seatedNames: [String]

    public enum CodingKeys: String, CodingKey {
        case ok, online, demo, service, version, seats
        case houseID = "house_id"
        case houseName = "house_name"
        case connectionMode = "connection_mode"
        case activeGame = "active_game"
        case seatedNames = "seated_names"
    }

    public init(
        ok: Bool? = true,
        online: Bool,
        demo: Bool? = nil,
        service: String? = nil,
        version: String? = nil,
        houseID: String? = nil,
        houseName: String? = nil,
        connectionMode: String? = nil,
        seats: Int? = nil,
        activeGame: GameKind? = nil,
        seatedNames: [String] = []
    ) {
        self.ok = ok
        self.online = online
        self.demo = demo
        self.service = service
        self.version = version
        self.houseID = houseID
        self.houseName = houseName
        self.connectionMode = connectionMode
        self.seats = seats
        self.activeGame = activeGame
        self.seatedNames = seatedNames
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let okVal = try c.decodeIfPresent(Bool.self, forKey: .ok)
        ok = okVal
        online = try c.decodeIfPresent(Bool.self, forKey: .online) ?? okVal ?? false
        demo = try c.decodeIfPresent(Bool.self, forKey: .demo)
        service = try c.decodeIfPresent(String.self, forKey: .service)
        version = try c.decodeIfPresent(String.self, forKey: .version)
        houseID = try c.decodeIfPresent(String.self, forKey: .houseID)
        houseName = try c.decodeIfPresent(String.self, forKey: .houseName)
        connectionMode = try c.decodeIfPresent(String.self, forKey: .connectionMode)
        seats = try c.decodeIfPresent(Int.self, forKey: .seats)
        activeGame = try c.decodeIfPresent(GameKind.self, forKey: .activeGame)
        seatedNames = try c.decodeIfPresent([String].self, forKey: .seatedNames) ?? []
    }
}

public struct GameInvitation: Codable, Equatable, Sendable {
    public let gameID: String?
    public let game: GameKind
    public let title: String?
    public let expectedPlayers: Int?
    public let rules: JSONValue?
    public let inProgress: Bool?
    public let full: Bool?

    public init(gameID: String, game: GameKind, title: String? = nil, expectedPlayers: Int? = nil,
                rules: JSONValue? = nil, inProgress: Bool = false, full: Bool = false) {
        self.gameID = gameID
        self.game = game
        self.title = title
        self.expectedPlayers = expectedPlayers
        self.rules = rules
        self.inProgress = inProgress
        self.full = full
    }

    enum CodingKeys: String, CodingKey {
        case gameID = "game_id"
        case game, title, rules, full
        case expectedPlayers = "expected_players"
        case inProgress = "in_progress"
    }
}

public struct InviteInfoResponse: Codable, Equatable, Sendable {
    public let houseName: String
    public let usable: Bool
    public let requireHostAdmission: Bool
    public let invitation: GameInvitation?

    public enum CodingKeys: String, CodingKey {
        case houseName = "house_name"
        case usable, invitation
        case requireHostAdmission = "require_host_admission"
    }
}

public enum JoinHouseOutcome: Equatable, Sendable {
    case seated(SeatedCredentials)
    case pending(admissionID: String, claimToken: String)
}

public struct AdmissionPollResponse: Codable, Equatable, Sendable {
    public let status: String
    public let sessionToken: String?

    public enum CodingKeys: String, CodingKey {
        case status
        case sessionToken = "session_token"
    }

    public var isAdmitted: Bool { status == "admitted" }
    public var isDenied: Bool { status == "denied" }
    public var isPending: Bool { status == "pending" }
}

public struct PendingAdmissionItem: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let guestName: String

    public init(id: String, guestName: String) {
        self.id = id
        self.guestName = guestName
    }

    public enum CodingKeys: String, CodingKey {
        case id
        case guestName = "guest_name"
    }
}

public struct HouseMatch: Codable, Equatable, Identifiable, Sendable {
    public struct Result: Codable, Equatable, Sendable {
        public let names: [String]
        public let score: Int
        public let won: Bool?
    }

    public let results: [Result]?
    public let id: String
    public let game: GameKind
    public let finishedAt: UInt64
    public let participants: [String]
    public let scores: [String: Int]

    enum CodingKeys: String, CodingKey {
        case id, game, participants, scores, results
        case finishedAt = "finished_at_ms"
    }
}

public struct HouseSnapshotResponse: Codable, Equatable, Sendable {
    public let houseID: String
    public let houseName: String
    public let yourSeatID: String?
    public let isAdmin: Bool
    public let connectionMode: String
    public let networkDetail: String?
    public let inviteURL: String?
    public let requireHostAdmission: Bool
    public let seats: [PublicSeatWire]
    public let onlineSeatIDs: [String]
    public let pendingAdmissions: [PendingAdmissionItem]
    public let defaultGame: GameKind
    public let savedRules: [String: JSONValue]
    public let invitation: GameInvitation?
    public let invitationPlan: GameInvitation?
    public let gameID: String?
    public let playingSeatIDs: [String]
    public let history: [HouseMatch]
    public let catalog: [GameCatalogEntry]
    public let activeGame: SeatViewSnapshot?
    public let iceServers: [JSONValue]

    public enum CodingKeys: String, CodingKey {
        case seats, catalog, history
        case houseID = "house_id"
        case houseName = "house_name"
        case yourSeatID = "your_seat_id"
        case isAdmin = "is_admin"
        case connectionMode = "connection_mode"
        case networkDetail = "network_detail"
        case inviteURL = "invite_url"
        case requireHostAdmission = "require_host_admission"
        case onlineSeatIDs = "online_seat_ids"
        case pendingAdmissions = "pending_admissions"
        case defaultGame = "default_game"
        case savedRules = "saved_rules"
        case invitation
        case invitationPlan = "invitation_plan"
        case gameID = "game_id"
        case playingSeatIDs = "playing_seat_ids"
        case activeGame = "active_game"
        case iceServers = "ice_servers"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        houseID = try c.decode(String.self, forKey: .houseID)
        houseName = try c.decode(String.self, forKey: .houseName)
        yourSeatID = try c.decodeIfPresent(String.self, forKey: .yourSeatID)
        isAdmin = try c.decodeIfPresent(Bool.self, forKey: .isAdmin) ?? false
        connectionMode = try c.decodeIfPresent(String.self, forKey: .connectionMode) ?? "lan_local"
        networkDetail = try c.decodeIfPresent(String.self, forKey: .networkDetail)
        inviteURL = try c.decodeIfPresent(String.self, forKey: .inviteURL)
        requireHostAdmission = try c.decodeIfPresent(Bool.self, forKey: .requireHostAdmission) ?? false
        seats = try c.decodeIfPresent([PublicSeatWire].self, forKey: .seats) ?? []
        onlineSeatIDs = try c.decodeIfPresent([String].self, forKey: .onlineSeatIDs) ?? []
        pendingAdmissions = try c.decodeIfPresent([PendingAdmissionItem].self, forKey: .pendingAdmissions) ?? []
        defaultGame = try c.decodeIfPresent(GameKind.self, forKey: .defaultGame) ?? .pitch
        savedRules = try c.decodeIfPresent([String: JSONValue].self, forKey: .savedRules) ?? [:]
        invitation = try c.decodeIfPresent(GameInvitation.self, forKey: .invitation)
        invitationPlan = try c.decodeIfPresent(GameInvitation.self, forKey: .invitationPlan)
        gameID = try c.decodeIfPresent(String.self, forKey: .gameID)
        playingSeatIDs = try c.decodeIfPresent([String].self, forKey: .playingSeatIDs) ?? []
        history = try c.decodeIfPresent([HouseMatch].self, forKey: .history) ?? []
        catalog = try c.decodeIfPresent([GameCatalogEntry].self, forKey: .catalog) ?? []
        activeGame = try c.decodeIfPresent(SeatViewSnapshot.self, forKey: .activeGame)
        iceServers = try c.decodeIfPresent([JSONValue].self, forKey: .iceServers) ?? []
    }
}

// MARK: - WebSocket Protocol Messages (Exact Match to crates/fch-core/src/protocol.rs)

public enum LiveSignalPayload: Codable, Equatable, Sendable {
    case offer(sdp: String)
    case answer(sdp: String)
    case iceCandidate(candidate: JSONValue)
    case mediaState(audioEnabled: Bool, videoEnabled: Bool, inExternalCall: Bool, sharingMoment: Bool)

    private enum CodingKeys: String, CodingKey {
        case signal
        case sdp
        case candidate
        case audioEnabled = "audio_enabled"
        case videoEnabled = "video_enabled"
        case inExternalCall = "in_external_call"
        case sharingMoment = "sharing_moment"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decode(String.self, forKey: .signal)
        switch kind {
        case "offer":
            self = .offer(sdp: try c.decode(String.self, forKey: .sdp))
        case "answer":
            self = .answer(sdp: try c.decode(String.self, forKey: .sdp))
        case "ice_candidate":
            self = .iceCandidate(candidate: try c.decode(JSONValue.self, forKey: .candidate))
        case "media_state":
            self = .mediaState(
                audioEnabled: try c.decode(Bool.self, forKey: .audioEnabled),
                videoEnabled: try c.decode(Bool.self, forKey: .videoEnabled),
                inExternalCall: try c.decode(Bool.self, forKey: .inExternalCall),
                sharingMoment: try c.decodeIfPresent(Bool.self, forKey: .sharingMoment) ?? false
            )
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .signal,
                in: c,
                debugDescription: "Unknown SignalPayload type '\(kind)'"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .offer(let sdp):
            try c.encode("offer", forKey: .signal)
            try c.encode(sdp, forKey: .sdp)
        case .answer(let sdp):
            try c.encode("answer", forKey: .signal)
            try c.encode(sdp, forKey: .sdp)
        case .iceCandidate(let candidate):
            try c.encode("ice_candidate", forKey: .signal)
            try c.encode(candidate, forKey: .candidate)
        case let .mediaState(audio, video, external, sharing):
            try c.encode("media_state", forKey: .signal)
            try c.encode(audio, forKey: .audioEnabled)
            try c.encode(video, forKey: .videoEnabled)
            try c.encode(external, forKey: .inExternalCall)
            try c.encode(sharing, forKey: .sharingMoment)
        }
    }
}

public struct LiveHouseStatePayload: Codable, Equatable, Sendable {
    public let houseID: String
    public let houseName: String
    public let yourSeatID: String?
    public let connectionMode: String
    public let seats: [PublicSeatWire]
    public let onlineSeatIDs: [String]
    public let defaultGame: GameKind
    public let savedRules: [String: JSONValue]
    public let invitation: GameInvitation?
    public let invitationPlan: GameInvitation?
    public let gameID: String?
    public let playingSeatIDs: [String]
    public let activeGame: SeatViewSnapshot?
    public let iceServers: [JSONValue]

    public enum CodingKeys: String, CodingKey {
        case seats
        case houseID = "house_id"
        case houseName = "house_name"
        case yourSeatID = "your_seat_id"
        case connectionMode = "connection_mode"
        case onlineSeatIDs = "online_seat_ids"
        case defaultGame = "default_game"
        case savedRules = "saved_rules"
        case invitation
        case invitationPlan = "invitation_plan"
        case gameID = "game_id"
        case playingSeatIDs = "playing_seat_ids"
        case activeGame = "active_game"
        case iceServers = "ice_servers"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        houseID = try c.decode(String.self, forKey: .houseID)
        houseName = try c.decode(String.self, forKey: .houseName)
        yourSeatID = try c.decodeIfPresent(String.self, forKey: .yourSeatID)
        connectionMode = try c.decodeIfPresent(String.self, forKey: .connectionMode) ?? "lan_local"
        seats = try c.decodeIfPresent([PublicSeatWire].self, forKey: .seats) ?? []
        onlineSeatIDs = try c.decodeIfPresent([String].self, forKey: .onlineSeatIDs) ?? []
        defaultGame = try c.decodeIfPresent(GameKind.self, forKey: .defaultGame) ?? .pitch
        savedRules = try c.decodeIfPresent([String: JSONValue].self, forKey: .savedRules) ?? [:]
        invitation = try c.decodeIfPresent(GameInvitation.self, forKey: .invitation)
        invitationPlan = try c.decodeIfPresent(GameInvitation.self, forKey: .invitationPlan)
        gameID = try c.decodeIfPresent(String.self, forKey: .gameID)
        playingSeatIDs = try c.decodeIfPresent([String].self, forKey: .playingSeatIDs) ?? []
        activeGame = try c.decodeIfPresent(SeatViewSnapshot.self, forKey: .activeGame)
        iceServers = try c.decodeIfPresent([JSONValue].self, forKey: .iceServers) ?? []
    }
}

public struct LiveChatNotePayload: Codable, Equatable, Identifiable, Sendable {
    public let fromSeat: String
    public let fromName: String
    public let text: String
    public let ts: UInt64

    public var id: String { "\(ts)_\(fromSeat)" }

    public enum CodingKeys: String, CodingKey {
        case text, ts
        case fromSeat = "from_seat"
        case fromName = "from_name"
    }
}

/// Incoming WebSocket frame decoded from Rust `fch_core::ServerMessage`.
public enum LiveServerMessage: Decodable, Equatable, Sendable {
    case pong(ts: UInt64)
    case adminChanged
    case houseState(LiveHouseStatePayload)
    case gameView(SeatViewSnapshot)
    case actionRejected(code: String, message: String)
    case signal(fromSeat: String, payload: LiveSignalPayload)
    case peerPresence(onlineSeatIDs: [String])
    case chatNote(LiveChatNotePayload)

    private enum CodingKeys: String, CodingKey {
        case type
        case ts
        case code
        case message
        case fromSeat = "from_seat"
        case payload
        case onlineSeatIDs = "online_seat_ids"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "pong":
            self = .pong(ts: try c.decode(UInt64.self, forKey: .ts))
        case "admin_changed":
            self = .adminChanged
        case "house_state":
            self = .houseState(try LiveHouseStatePayload(from: decoder))
        case "game_view":
            // Rust `#[serde(tag = "type")] ServerMessage::GameView(SeatView)` flattens SeatView fields.
            self = .gameView(try SeatViewSnapshot(from: decoder))
        case "action_rejected":
            self = .actionRejected(
                code: try c.decode(String.self, forKey: .code),
                message: try c.decode(String.self, forKey: .message)
            )
        case "signal":
            self = .signal(
                fromSeat: try c.decode(String.self, forKey: .fromSeat),
                payload: try c.decode(LiveSignalPayload.self, forKey: .payload)
            )
        case "peer_presence":
            self = .peerPresence(
                onlineSeatIDs: try c.decode([String].self, forKey: .onlineSeatIDs)
            )
        case "chat_note":
            self = .chatNote(try LiveChatNotePayload(from: decoder))
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: c,
                debugDescription: "Unknown ServerMessage type '\(type)'"
            )
        }
    }
}

/// Outgoing WebSocket frame encoded to Rust `fch_core::ClientMessage`.
public enum LiveClientMessage: Encodable, Equatable, Sendable {
    case ping(ts: UInt64)
    case startGame(gameID: String, game: GameKind, rules: JSONValue?, seatIDs: [String])
    case gameAction(gameID: String, actionID: String? = nil, expectedVersion: UInt64? = nil, action: JSONValue)
    case signal(toSeat: String, payload: LiveSignalPayload)
    case updateMediaState(audioEnabled: Bool, videoEnabled: Bool, inExternalCall: Bool)
    case chatNote(text: String)

    private enum CodingKeys: String, CodingKey {
        case type
        case ts
        case game
        case rules
        case gameID = "game_id"
        case seatIDs = "seat_ids"
        case actionID = "action_id"
        case expectedVersion = "expected_version"
        case action
        case toSeat = "to_seat"
        case payload
        case audioEnabled = "audio_enabled"
        case videoEnabled = "video_enabled"
        case inExternalCall = "in_external_call"
        case text
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .ping(let ts):
            try c.encode("ping", forKey: .type)
            try c.encode(ts, forKey: .ts)
        case let .startGame(gameID, game, rules, seatIDs):
            try c.encode(gameID, forKey: .gameID)
            try c.encode("start_game", forKey: .type)
            try c.encode(game, forKey: .game)
            if let rules { try c.encode(rules, forKey: .rules) }
            try c.encode(seatIDs, forKey: .seatIDs)
        case let .gameAction(gameID, actionID, expectedVersion, action):
            try c.encode(gameID, forKey: .gameID)
            try c.encode("game_action", forKey: .type)
            try c.encode(actionID, forKey: .actionID)
            try c.encode(expectedVersion, forKey: .expectedVersion)
            try c.encode(action, forKey: .action)
        case let .signal(toSeat, payload):
            try c.encode("signal", forKey: .type)
            try c.encode(toSeat, forKey: .toSeat)
            try c.encode(payload, forKey: .payload)
        case let .updateMediaState(audio, video, external):
            try c.encode("update_media_state", forKey: .type)
            try c.encode(audio, forKey: .audioEnabled)
            try c.encode(video, forKey: .videoEnabled)
            try c.encode(external, forKey: .inExternalCall)
        case .chatNote(let text):
            try c.encode("chat_note", forKey: .type)
            try c.encode(text, forKey: .text)
        }
    }
}

public enum LiveHouseError: LocalizedError, Equatable, Sendable {
    case invalidURL
    case unauthorized
    case httpError(statusCode: Int, message: String)
    case networkError(String)
    case decodingError(String)
    case notConnected

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Could not construct a valid Family Card House URL."
        case .unauthorized:
            return "Your seat session token was rejected. Rejoin with a fresh invite link."
        case let .httpError(code, message):
            return message.isEmpty ? "House server returned HTTP \(code)." : message
        case .networkError(let detail):
            return detail
        case .decodingError(let detail):
            return "Unexpected response from house server: \(detail)"
        case .notConnected:
            return "Not connected to the house room."
        }
    }
}

// MARK: - Native Async HTTP House Client

/// Native HTTP client speaking directly to a Family Card House server (`crates/fch-host` or Cloudflare relay)
/// with automatic Keychain seat-token persistence and zero WebView dependency.
public final class LiveHouseClient: @unchecked Sendable {
    public let session: URLSession
    public let tokenStore: any TokenStoring
    public let requestTimeout: TimeInterval

    public init(
        session: URLSession = .shared,
        tokenStore: any TokenStoring = KeychainTokenStore(),
        requestTimeout: TimeInterval = 12.0
    ) {
        self.session = session
        self.tokenStore = tokenStore
        self.requestTimeout = requestTimeout
    }

    // MARK: URL Builders

    public static func endpointURL(
        origin: HouseOrigin,
        housePath: String = "",
        path: String,
        queryItems: [URLQueryItem] = []
    ) -> URL? {
        guard var components = URLComponents(string: origin.displayString) else {
            return nil
        }
        let prefix = HouseBookmark.normalizeHousePath(housePath)
        let cleanPath = path.hasPrefix("/") ? path : "/\(path)"
        components.path = "\(prefix)\(cleanPath)"
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        return components.url
    }

    public static func webSocketURL(
        origin: HouseOrigin,
        housePath: String = "",
        token: String
    ) -> URL? {
        guard var components = URLComponents(string: origin.displayString) else {
            return nil
        }
        components.scheme = origin.isHTTPS ? "wss" : "ws"
        let prefix = HouseBookmark.normalizeHousePath(housePath)
        components.path = "\(prefix)/ws"
        components.queryItems = [URLQueryItem(name: "token", value: token)]
        return components.url
    }

    // MARK: Token Persistence Helpers

    public func savedToken(for origin: HouseOrigin, housePath: String = "") -> String? {
        tokenStore.token(for: origin, housePath: housePath)
    }

    public func saveToken(_ token: String, for origin: HouseOrigin, housePath: String = "") throws {
        try tokenStore.saveToken(token, for: origin, housePath: housePath)
    }

    public func clearToken(for origin: HouseOrigin, housePath: String = "") throws {
        try tokenStore.deleteToken(for: origin, housePath: housePath)
    }

    public struct Knock: Codable, Sendable {
        public let id: String
        public let claim: String
        public let name: String
        fileprivate let code: String
    }

    private func knockKey(_ origin: HouseOrigin, _ housePath: String) -> String {
        "pending|\(origin.displayString)\(HouseBookmark.normalizeHousePath(housePath))"
    }

    public func savedKnock(for invite: ParsedInviteLink) -> Knock? {
        guard invite.privateSeatToken == nil, !invite.inviteCode.isEmpty,
              let value = tokenStore.token(forKey: knockKey(invite.origin, invite.housePath)),
              let knock = try? JSONDecoder().decode(Knock.self, from: Data(value.utf8)),
              knock.code == invite.inviteCode else { return nil }
        return knock
    }

    public func clearKnock(for origin: HouseOrigin, housePath: String) {
        try? tokenStore.deleteToken(forKey: knockKey(origin, housePath))
    }

    // MARK: API Endpoints

    /// Probes `/api/status` first, then falls back to `/status`, decoding live presence and active game.
    public func probeStatus(
        origin: HouseOrigin,
        housePath: String = "",
        timeout: TimeInterval = 4.0
    ) async throws -> HouseStatusResponse {
        var lastError: Error = LiveHouseError.invalidURL
        for path in ["/api/status", "/status"] {
            guard let url = Self.endpointURL(origin: origin, housePath: housePath, path: path) else {
                continue
            }
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.timeoutInterval = timeout
            req.cachePolicy = .reloadIgnoringLocalCacheData
            do {
                let (data, http) = try await perform(req)
                if (200..<300).contains(http.statusCode) {
                    do {
                        return try JSONDecoder().decode(HouseStatusResponse.self, from: data)
                    } catch {
                        lastError = LiveHouseError.decodingError(error.localizedDescription)
                        continue
                    }
                }
                lastError = LiveHouseError.httpError(
                    statusCode: http.statusCode,
                    message: extractErrorMessage(from: data)
                )
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    /// Reads public invite metadata (`GET /api/invite-info?code=...`) without consuming the invite.
    public func fetchInviteInfo(
        origin: HouseOrigin,
        housePath: String = "",
        code: String
    ) async throws -> InviteInfoResponse {
        guard let url = Self.endpointURL(
            origin: origin,
            housePath: housePath,
            path: "/api/invite-info",
            queryItems: [URLQueryItem(name: "code", value: code)]
        ) else {
            throw LiveHouseError.invalidURL
        }
        let data = try await sendJSONRequest(url: url, method: "GET", bearerToken: nil, body: nil)
        return try decode(InviteInfoResponse.self, from: data)
    }

    /// Joins a house via an invite code (`POST /api/join`), persisting the seat token when seated immediately.
    public func joinHouse(
        origin: HouseOrigin,
        housePath: String = "",
        code: String,
        guestName: String,
        playing: Bool
    ) async throws -> JoinHouseOutcome {
        guard let url = Self.endpointURL(origin: origin, housePath: housePath, path: "/api/join") else {
            throw LiveHouseError.invalidURL
        }
        let body: JSONValue = [
            "code": .string(code),
            "guest_name": .string(PersonalPrefs.sanitizeDisplayName(guestName)),
            "playing": .bool(playing),
        ]
        let data = try await sendJSONRequest(url: url, method: "POST", bearerToken: nil, body: body)
        let raw = try decode(JoinRawResponse.self, from: data)
        switch raw.outcome {
        case "seated":
            guard let seat = raw.seat else {
                throw LiveHouseError.decodingError("Missing 'seat' object in join response.")
            }
            try? tokenStore.saveToken(seat.sessionToken, for: origin, housePath: housePath)
            clearKnock(for: origin, housePath: housePath)
            return .seated(seat)
        case "pending":
            guard let admissionID = raw.admissionID, let claimToken = raw.claimToken else {
                throw LiveHouseError.decodingError("Missing admission_id or claim_token in pending response.")
            }
            let knock = Knock(id: admissionID, claim: claimToken, name: guestName, code: code)
            let value = String(decoding: try JSONEncoder().encode(knock), as: UTF8.self)
            try? tokenStore.saveToken(value, forKey: knockKey(origin, housePath))
            return .pending(admissionID: admissionID, claimToken: claimToken)
        default:
            throw LiveHouseError.decodingError("Unknown join outcome '\(raw.outcome)'.")
        }
    }

    /// Polls a pending host-admission request (`GET /api/admission?id=...&claim=...`).
    public func pollAdmission(
        origin: HouseOrigin,
        housePath: String = "",
        admissionID: String,
        claimToken: String
    ) async throws -> AdmissionPollResponse {
        guard let url = Self.endpointURL(
            origin: origin,
            housePath: housePath,
            path: "/api/admission",
            queryItems: [
                URLQueryItem(name: "id", value: admissionID),
                URLQueryItem(name: "claim", value: claimToken),
            ]
        ) else {
            throw LiveHouseError.invalidURL
        }
        let data = try await sendJSONRequest(url: url, method: "GET", bearerToken: nil, body: nil)
        let response = try decode(AdmissionPollResponse.self, from: data)
        if response.isAdmitted, let token = response.sessionToken, !token.isEmpty {
            try? tokenStore.saveToken(token, for: origin, housePath: housePath)
        }
        if response.isAdmitted || response.isDenied { clearKnock(for: origin, housePath: housePath) }
        return response
    }

    /// Loads full authenticated house state (`GET /api/house`).
    public func fetchHouse(
        origin: HouseOrigin,
        housePath: String = "",
        token: String
    ) async throws -> HouseSnapshotResponse {
        guard let url = Self.endpointURL(origin: origin, housePath: housePath, path: "/api/house") else {
            throw LiveHouseError.invalidURL
        }
        let data = try await sendJSONRequest(url: url, method: "GET", bearerToken: token, body: nil)
        return try decode(HouseSnapshotResponse.self, from: data)
    }

    public enum SeatUpdate: Sendable {
        case name(String)
        case askFirst(Bool)
        case invitation(game: GameKind, title: String? = nil, expectedPlayers: Int? = nil)
        case participation(gameID: String, playing: Bool)
        case endGame(gameID: String)
        case answerKnock(id: String, admit: Bool)
    }

    public func updateSeat(
        origin: HouseOrigin, housePath: String = "", token: String, update: SeatUpdate
    ) async throws {
        let path: String
        let method: String
        let body: JSONValue
        switch update {
        case .name(let name):
            (path, method, body) = ("/api/seat/name", "POST", ["name": .string(name)])
        case .askFirst(let value):
            (path, method, body) = ("/api/admin/admission", "PUT", ["require_host_admission": .bool(value)])
        case let .invitation(game, title, count):
            path = "/api/admin/invitation"
            method = "PUT"
            body = [
                "game": .string(game.rawValue),
                "title": title.map { .string($0) } ?? .null,
                "expected_players": count.map { .from($0) } ?? .null
            ]
        case let .participation(gameID, playing):
            (path, method, body) = ("/api/game/join", "POST", ["game_id": .string(gameID), "playing": .bool(playing)])
        case let .endGame(gameID):
            (path, method, body) = ("/api/game/end", "POST", ["game_id": .string(gameID)])
        case let .answerKnock(id, admit):
            guard !id.isEmpty, id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" })
            else { throw LiveHouseError.invalidURL }
            path = "/api/admin/\(admit ? "admit" : "deny")/\(id)"
            (method, body) = ("POST", .object([:]))
        }
        guard let url = Self.endpointURL(origin: origin, housePath: housePath, path: path)
        else { throw LiveHouseError.invalidURL }
        _ = try await sendJSONRequest(url: url, method: method, bearerToken: token, body: body)
    }

    public func saveHouseRules(
        origin: HouseOrigin, housePath: String = "", token: String,
        game: GameKind, rules: JSONValue
    ) async throws {
        guard let url = Self.endpointURL(
            origin: origin, housePath: housePath, path: "/api/admin/rules/\(game.rawValue)"
        ) else { throw LiveHouseError.invalidURL }
        _ = try await sendJSONRequest(url: url, method: "PUT", bearerToken: token, body: rules)
    }

    /// Starts a new game at the live table (`POST /api/game/start`).
    public func startGame(
        origin: HouseOrigin,
        housePath: String = "",
        token: String,
        gameID: String,
        game: GameKind,
        rules: JSONValue? = nil,
        seatIDs: [String]
    ) async throws -> SeatViewSnapshot? {
        guard let url = Self.endpointURL(origin: origin, housePath: housePath, path: "/api/game/start") else {
            throw LiveHouseError.invalidURL
        }
        var body: [String: JSONValue] = [
            "game_id": .string(gameID), "game": .string(game.rawValue), "seat_ids": .array(seatIDs.map(JSONValue.string))
        ]
        if let rules { body["rules"] = rules }
        let data = try await sendJSONRequest(url: url, method: "POST", bearerToken: token, body: .object(body))
        return try decode(ViewWrapperResponse.self, from: data).view
    }

    /// Submits a game action over HTTP (`POST /api/game/action`) as fallback or standalone REST path.
    public func sendHttpAction(
        origin: HouseOrigin,
        housePath: String = "",
        token: String,
        gameID: String,
        action: JSONValue,
        actionID: String? = UUID().uuidString,
        expectedVersion: UInt64? = nil
    ) async throws -> SeatViewSnapshot {
        guard let url = Self.endpointURL(origin: origin, housePath: housePath, path: "/api/game/action") else {
            throw LiveHouseError.invalidURL
        }
        var body: [String: JSONValue] = ["game_id": .string(gameID), "action": action]
        if let actionID { body["action_id"] = .string(actionID) }
        if let expectedVersion { body["expected_version"] = .from(expectedVersion) }
        let data = try await sendJSONRequest(url: url, method: "POST", bearerToken: token, body: .object(body))
        guard let view = try decode(ViewWrapperResponse.self, from: data).view else {
            throw LiveHouseError.decodingError("This seat is no longer in the game.")
        }
        return view
    }

    // MARK: Private HTTP Helpers

    private struct JoinRawResponse: Decodable {
        let outcome: String
        let seat: SeatedCredentials?
        let admissionID: String?
        let claimToken: String?

        enum CodingKeys: String, CodingKey {
            case outcome, seat
            case admissionID = "admission_id"
            case claimToken = "claim_token"
        }
    }

    private struct ViewWrapperResponse: Decodable {
        let view: SeatViewSnapshot?
    }

    private func sendJSONRequest(
        url: URL,
        method: String,
        bearerToken: String?,
        body: JSONValue?
    ) async throws -> Data {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = requestTimeout
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let bearerToken {
            req.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            req.httpBody = try body.jsonData()
        }
        let (data, http) = try await perform(req)
        if http.statusCode == 401 {
            throw LiveHouseError.unauthorized
        }
        guard (200..<300).contains(http.statusCode) else {
            throw LiveHouseError.httpError(
                statusCode: http.statusCode,
                message: extractErrorMessage(from: data)
            )
        }
        return data
    }

    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw LiveHouseError.networkError(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw LiveHouseError.networkError("Received non-HTTP response.")
        }
        return (data, http)
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw LiveHouseError.decodingError(error.localizedDescription)
        }
    }

    private func extractErrorMessage(from data: Data) -> String {
        if let json = try? JSONValue.parse(data) {
            if let msg = json["error"]?.stringValue, !msg.isEmpty { return msg }
            if let msg = json["message"]?.stringValue, !msg.isEmpty { return msg }
        }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}

// MARK: - Live WebSocket Room Connection

public enum LiveConnectionState: Equatable, Sendable {
    case disconnected
    case connecting
    case connected
    case failed(String)
}

public enum LiveHouseEvent: Equatable, Sendable {
    case stateChanged(LiveConnectionState)
    case message(LiveServerMessage)
}

/// Native `URLSessionWebSocketTask` live house connection (`ws(s)://<origin>/ws?token=...`)
/// with automatic keepalive pings and full typed encoding/decoding of the `fch-core` protocol.
public actor LiveHouseConnection {
    private let session: URLSession
    private let pingIntervalNanoseconds: UInt64

    private var socketTask: URLSessionWebSocketTask?
    private var receiveLoopTask: Task<Void, Never>?
    private var pingLoopTask: Task<Void, Never>?
    private var continuation: AsyncStream<LiveHouseEvent>.Continuation?
    private var connectionState: LiveConnectionState = .disconnected

    public init(
        session: URLSession = .shared,
        pingIntervalSeconds: TimeInterval = 20.0
    ) {
        self.session = session
        let clamped = max(1.0, pingIntervalSeconds)
        self.pingIntervalNanoseconds = UInt64(clamped * 1_000_000_000)
    }

    public var state: LiveConnectionState {
        connectionState
    }

    /// Connects to `ws(s)://<origin><housePath>/ws?token=<token>` and yields state transitions
    /// plus decoded `LiveServerMessage` frames until disconnected.
    public func connect(
        origin: HouseOrigin,
        housePath: String = "",
        token: String
    ) -> AsyncStream<LiveHouseEvent> {
        disconnect()

        return AsyncStream<LiveHouseEvent> { continuation in
            self.continuation = continuation

            guard let wsURL = LiveHouseClient.webSocketURL(origin: origin, housePath: housePath, token: token) else {
                self.emitState(.failed("Invalid WebSocket URL."))
                continuation.finish()
                return
            }

            var request = URLRequest(url: wsURL)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

            let task = self.session.webSocketTask(with: request)
            self.socketTask = task
            self.emitState(.connecting)
            task.resume()

            let intervalNs = self.pingIntervalNanoseconds
            self.receiveLoopTask = Task { [weak self] in
                await self?.runReceiveLoop(task: task)
            }
            self.pingLoopTask = Task { [weak self] in
                await self?.runPingLoop(task: task, intervalNanoseconds: intervalNs)
            }

            continuation.onTermination = { [weak self, weak task] _ in
                guard let task else { return }
                Task { await self?.disconnectIfCurrent(task) }
            }
        }
    }

    private func disconnectIfCurrent(_ task: URLSessionWebSocketTask) {
        guard socketTask === task else { return }
        disconnect()
    }

    /// Gracefully closes the active WebSocket connection and stops ping/receive loops.
    public func disconnect() {
        receiveLoopTask?.cancel()
        receiveLoopTask = nil
        pingLoopTask?.cancel()
        pingLoopTask = nil

        if let task = socketTask {
            socketTask = nil
            task.cancel(with: .normalClosure, reason: nil)
        }

        if connectionState != .disconnected {
            emitState(.disconnected)
        }
        continuation?.finish()
        continuation = nil
    }

    // MARK: Outgoing Protocol Actions

    public func send(_ message: LiveClientMessage) async throws {
        guard let task = socketTask else {
            throw LiveHouseError.notConnected
        }
        let data = try JSONEncoder().encode(message)
        guard let text = String(data: data, encoding: .utf8) else {
            throw LiveHouseError.decodingError("Could not encode WebSocket frame as UTF-8.")
        }
        do {
            try await task.send(.string(text))
        } catch {
            throw LiveHouseError.networkError(error.localizedDescription)
        }
    }

    public func sendPing(ts: UInt64 = UInt64(Date().timeIntervalSince1970 * 1000)) async throws {
        try await send(.ping(ts: ts))
    }

    public func sendStartGame(
        gameID: String,
        game: GameKind,
        rules: JSONValue? = nil,
        seatIDs: [String]
    ) async throws {
        try await send(.startGame(gameID: gameID, game: game, rules: rules, seatIDs: seatIDs))
    }

    public func sendGameAction(
        _ action: JSONValue,
        gameID: String,
        actionID: String? = UUID().uuidString,
        expectedVersion: UInt64? = nil
    ) async throws {
        try await send(.gameAction(gameID: gameID, actionID: actionID, expectedVersion: expectedVersion, action: action))
    }

    public func sendSignal(toSeat: String, payload: LiveSignalPayload) async throws {
        try await send(.signal(toSeat: toSeat, payload: payload))
    }

    public func sendMediaState(
        audioEnabled: Bool,
        videoEnabled: Bool,
        inExternalCall: Bool
    ) async throws {
        try await send(.updateMediaState(
            audioEnabled: audioEnabled,
            videoEnabled: videoEnabled,
            inExternalCall: inExternalCall
        ))
    }

    public func sendChatNote(_ text: String) async throws {
        try await send(.chatNote(text: text))
    }

    // MARK: Private Loops

    private func emitState(_ newState: LiveConnectionState) {
        connectionState = newState
        continuation?.yield(.stateChanged(newState))
    }

    private func runReceiveLoop(task: URLSessionWebSocketTask) async {
        let decoder = JSONDecoder()
        while !Task.isCancelled {
            do {
                let frame = try await task.receive()
                let data: Data
                switch frame {
                case .string(let text):
                    data = Data(text.utf8)
                case .data(let raw):
                    data = raw
                @unknown default:
                    continue
                }
                guard socketTask === task else { return }
                if connectionState == .connecting { emitState(.connected) }
                if let decoded = try? decoder.decode(LiveServerMessage.self, from: data) {
                    continuation?.yield(.message(decoded))
                }
            } catch {
                if !Task.isCancelled && socketTask === task {
                    emitState(.failed(error.localizedDescription))
                    continuation?.finish()
                    continuation = nil
                    socketTask = nil
                    pingLoopTask?.cancel()
                    pingLoopTask = nil
                }
                return
            }
        }
    }

    private func runPingLoop(task: URLSessionWebSocketTask, intervalNanoseconds: UInt64) async {
        while !Task.isCancelled {
            do {
                try await Task.sleep(nanoseconds: intervalNanoseconds)
            } catch {
                return
            }
            guard !Task.isCancelled, socketTask === task else { return }
            let ts = UInt64(Date().timeIntervalSince1970 * 1000)
            _ = try? await send(.ping(ts: ts))
        }
    }
}
