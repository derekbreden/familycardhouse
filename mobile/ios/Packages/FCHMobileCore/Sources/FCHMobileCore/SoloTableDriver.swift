import Foundation
import Observation

// MARK: - Rust-Backed Solo AI Facade (All 6 Games)

/// Thin Swift facade delegating 100% of Solo AI reasoning across all six Family Card House
/// games to the single authoritative pure-Rust bot inside `FCHEngine.xcframework`.
public enum SoloGameBot {

    /// Stateless move picker for evaluating a strictly seat-filtered `SeatViewSnapshot`
    /// directly in Rust with fresh bot memory.
    ///
    /// Live solo sessions (`SoloTableSession`) call `RustGameSession.chooseBotAction(for:)`
    /// directly so Rust maintains isolated per-handle `BotMemory` automatically.
    public static func chooseAction(
        for seatID: String,
        kind: GameKind,
        seatView: SeatViewSnapshot,
        humanSeatID: String? = nil
    ) -> JSONValue? {
        _ = humanSeatID
        guard !seatView.finished else { return nil }
        let resolvedView: SeatViewSnapshot
        if seatView.seat == nil {
            resolvedView = SeatViewSnapshot(
                kind: seatView.kind,
                version: seatView.version,
                seat: seatID,
                phase: seatView.phase,
                activeSeats: seatView.activeSeats,
                finished: seatView.finished,
                scores: seatView.scores,
                state: seatView.state,
                legalActions: seatView.legalActions,
                summary: seatView.summary
            )
        } else {
            resolvedView = seatView
        }
        return RustGameSession.chooseBotAction(kind: kind, seatView: resolvedView)
    }

    /// Checks whether `word` passes Rust's family-safe Solo AI bot filter.
    public static func isFamilySafeBotWord(_ word: String) -> Bool {
        RustGameSession.isFamilySafeBotWord(word)
    }
}

// MARK: - Unified Observable Solo Table Session (All 6 Games)

/// `@MainActor` observable session driving any of the 6 pure-Rust engines offline against
/// Rust's authoritative Solo AI tablemates.
@MainActor
@Observable
public final class SoloTableSession {
    public let kind: GameKind
    public let seatIDs: [String]
    public let humanSeatID: String

    public private(set) var view: SeatViewSnapshot
    public private(set) var lastEvent: String
    public private(set) var lastError: String?
    public private(set) var isAIThinking: Bool = false

    private var engine: RustGameSession
    private let rules: JSONValue?

    public init(
        kind: GameKind,
        humanName: String = "You",
        seatIDs: [String]? = nil,
        humanSeatID: String? = nil,
        rules: JSONValue? = nil,
        seed: UInt64? = nil
    ) throws {
        let defaults = kind.defaultSoloSeats(humanName: humanName)
        let resolvedSeats = seatIDs ?? defaults.seatIDs
        let resolvedHuman = humanSeatID ?? (
            resolvedSeats.contains(defaults.humanSeatID)
                ? defaults.humanSeatID
                : (resolvedSeats.first ?? "You")
        )

        let session = try RustGameSession(kind: kind, seatIDs: resolvedSeats, rules: rules, seed: seed)
        let initialView = try session.view(for: resolvedHuman)

        self.kind = kind
        self.seatIDs = resolvedSeats
        self.humanSeatID = resolvedHuman
        self.rules = rules
        self.engine = session
        self.view = initialView
        self.lastEvent = initialView.summary
    }

    public var aiSeatIDs: [String] {
        seatIDs.filter { $0 != humanSeatID }
    }

    public var isHumanTurn: Bool {
        !view.finished && view.activeSeats.contains(humanSeatID)
    }

    public var isSummaryPhase: Bool {
        view.phase == "hand_summary" || view.phase == "round_summary"
    }

    /// Reads the strictly seat-filtered view for any seat (or spectator when `nil`).
    public func view(for seatID: String?) throws -> SeatViewSnapshot {
        try engine.view(for: seatID)
    }

    /// Submits an action on behalf of the human seat.
    @discardableResult
    public func submitHumanAction(_ action: JSONValue) -> Bool {
        lastError = nil
        do {
            let outcome = try engine.applyAction(seatID: humanSeatID, action: action)
            view = outcome.views[humanSeatID] ?? outcome.view
            lastEvent = outcome.result.event
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    /// Advances a single AI seat's move via Rust's per-handle `chooseBotAction(for:)`
    /// (maintaining isolated per-session `BotMemory` inside the Rust engine).
    @discardableResult
    public func stepSingleAIAction(preferredSeatID: String? = nil) -> Bool {
        guard !view.finished else { return false }

        let candidateSeat: String?
        if let preferred = preferredSeatID, preferred != humanSeatID, view.activeSeats.contains(preferred) {
            candidateSeat = preferred
        } else {
            candidateSeat = view.activeSeats.first { $0 != humanSeatID }
        }
        guard let aiSeat = candidateSeat else { return false }

        do {
            guard let action = try engine.chooseBotAction(for: aiSeat) else {
                return false
            }
            let outcome = try engine.applyAction(seatID: aiSeat, action: action)
            if let humanView = outcome.views[humanSeatID] {
                view = humanView
            } else {
                view = try engine.view(for: humanSeatID)
            }
            lastEvent = outcome.result.event
            lastError = nil
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    /// Steps turn-based AI moves until the human needs to act, a hand/round summary pauses for review,
    /// or the game finishes. Returns the number of AI actions applied.
    @discardableResult
    public func stepAIUntilHumanTurn(maxSteps: Int = 40, stopAtSummary: Bool = true) -> Int {
        guard !kind.isRealtime else { return 0 }
        isAIThinking = true
        defer { isAIThinking = false }

        var steps = 0
        while steps < maxSteps && !view.finished {
            if stopAtSummary && isSummaryPhase {
                break
            }
            let activeAISeats = view.activeSeats.filter { $0 != humanSeatID }
            if activeAISeats.isEmpty {
                break
            }
            if view.activeSeats.contains(humanSeatID)
                && view.phase != "exchange"
                && view.phase != "discard_to_crib"
                && view.phase != "cut_for_dealer"
            {
                break
            }
            guard stepSingleAIAction(preferredSeatID: activeAISeats[0]) else {
                break
            }
            steps += 1
        }
        return steps
    }

    /// Triggers one real-time AI tick for Nerts or Rolling Green Shuffle with round-robin
    /// anti-starvation so an idle/stuck bot never freezes active seats behind it.
    @discardableResult
    public func stepRealtimeAITick(seatIndexHint: Int? = nil) -> Bool {
        guard kind.isRealtime, !view.finished, !isSummaryPhase else { return false }
        let candidates = view.activeSeats.filter { $0 != humanSeatID }
        guard !candidates.isEmpty else { return false }
        let rawStart = seatIndexHint ?? Int(view.version % UInt64(candidates.count))
        let startIdx = ((rawStart % candidates.count) + candidates.count) % candidates.count
        for offset in 0..<candidates.count {
            let seat = candidates[(startIdx + offset) % candidates.count]
            if stepSingleAIAction(preferredSeatID: seat) {
                return true
            }
        }
        return false
    }

    /// Starts a fresh match with the same seats and rules, resetting Rust bot memory cleanly.
    public func reset(seed: UInt64? = nil) throws {
        engine.resetBotMemory()
        engine.destroy()
        let fresh = try RustGameSession(kind: kind, seatIDs: seatIDs, rules: rules, seed: seed)
        let freshView = try fresh.view(for: humanSeatID)
        engine = fresh
        view = freshView
        lastEvent = freshView.summary
        lastError = nil
    }
}
