public import Foundation

/// A command the user wants run when an agent of a project reaches a state, from `on:` in
/// `config.yaml` (every project) or a project file, as `proj rules --json` lists it.
public struct WheelhouseEventRule: Decodable, Hashable, Sendable {
    public enum When: String, Decodable, Sendable {
        /// The agent started waiting on the user.
        case waiting
        /// The agent went from working, or from waiting on the user, to idle.
        case finished
        /// The agent's session ended.
        case ended
    }

    /// The project file's name without `.yaml`; empty for a rule of every project.
    public var project: String
    /// Where the rule is written, as `config.yaml` or `projects/<file>`, and its place there
    /// from 1. The app's log names a rule by these, never by its command.
    public var source: String
    public var index: Int
    public var when: When
    /// Seconds the agent must stay in the state before the command runs.
    public var after: TimeInterval
    public var run: String

    public init(project: String, source: String, index: Int, when: When, after: TimeInterval = 0, run: String) {
        self.project = project
        self.source = source
        self.index = index
        self.when = when
        self.after = after
        self.run = run
    }
}

/// Everything `proj rules --json` printed: the rules to run and a line for each rule it left out.
public struct WheelhouseEventRuleList: Decodable, Equatable, Sendable {
    public var rules: [WheelhouseEventRule]
    public var errors: [String]

    public init(rules: [WheelhouseEventRule] = [], errors: [String] = []) {
        self.rules = rules
        self.errors = errors
    }

    /// Nil when the output is not such a list. A rule of a kind this build does not know is
    /// left out, not the whole list.
    public static func parse(_ data: Data) -> WheelhouseEventRuleList? {
        struct Loose: Decodable {
            var rules: [Entry]
            var errors: [String]?
        }
        struct Entry: Decodable {
            var rule: WheelhouseEventRule?
            init(from decoder: any Decoder) throws {
                rule = try? WheelhouseEventRule(from: decoder)
            }
        }
        guard let loose = try? JSONDecoder().decode(Loose.self, from: data) else { return nil }
        return WheelhouseEventRuleList(rules: loose.rules.compactMap(\.rule), errors: loose.errors ?? [])
    }
}

/// One agent as the app lists it on one look.
public struct WheelhouseAgentSighting: Equatable, Sendable {
    public var sessionId: String
    public var kind: String
    public var workspaceId: UUID
    /// The terminal the agent runs in (`CMUX_SURFACE_ID` there).
    public var surfaceId: UUID?
    /// The project file's name without `.yaml`, when the workspace is a project's.
    public var project: String?
    /// "idle" | "working" | "needs_input" | "ended".
    public var state: String
    /// Why it waits, when known: "approval" | "question" | "plan".
    public var waitingOn: String?

    public init(
        sessionId: String, kind: String, workspaceId: UUID, surfaceId: UUID?, project: String?, state: String,
        waitingOn: String? = nil
    ) {
        self.sessionId = sessionId
        self.kind = kind
        self.workspaceId = workspaceId
        self.surfaceId = surfaceId
        self.project = project
        self.state = state
        self.waitingOn = waitingOn
    }
}

/// An agent's state changed: published as `agent.state.changed`.
public struct WheelhouseAgentStateChange: Equatable, Sendable {
    public var agent: WheelhouseAgentSighting
    public var from: String
    public var to: String

    /// The event's payload. No prompt text, titles or paths.
    public var payload: [String: String] {
        var payload = [
            "workspace_id": agent.workspaceId.uuidString,
            "session_id": agent.sessionId,
            "kind": agent.kind,
            "from": from,
            "to": to,
        ]
        if let surface = agent.surfaceId { payload["surface_id"] = surface.uuidString }
        if to == "needs_input", let waitingOn = agent.waitingOn, !waitingOn.isEmpty { payload["waiting_on"] = waitingOn }
        if let project = agent.project { payload["project"] = project }
        return payload
    }
}

/// A rule whose command is due, with the agent it is for.
public struct WheelhouseEventRuleRun: Equatable, Sendable {
    public var rule: WheelhouseEventRule
    public var agent: WheelhouseAgentSighting

    /// What the command is told, on top of the app's environment.
    public var environment: [String: String] {
        [
            "WHEELHOUSE_EVENT": rule.when.rawValue,
            "WHEELHOUSE_PROJECT": agent.project ?? "",
            "WHEELHOUSE_AGENT_KIND": agent.kind,
            "WHEELHOUSE_SESSION_ID": agent.sessionId,
            "WHEELHOUSE_SURFACE_ID": agent.surfaceId?.uuidString ?? "",
            "WHEELHOUSE_WAITING_ON": agent.state == "needs_input" ? agent.waitingOn ?? "" : "",
        ]
    }
}

/// Follows the agents from one look to the next: which states changed, and which rules are due.
///
/// A rule fires at most once per stay, and only for a stay that began while the tracker watched
/// with that rule in place: never for the state an agent is in when it is first seen, during
/// `quietUntil`, or when the rule is added. A stay shorter than `settle` fires nothing, so an
/// agent that is idle for a moment between two steps has not finished.
///
/// An idle agent that turns to needs input without a reason is the reminder a harness gives a
/// while after a finished turn, not a new wait: it fires no `waiting` rule, and the agent's
/// finished stay goes on through it.
public struct WheelhouseAgentEventTracker: Sendable {
    /// The shortest stay that counts, per kind of rule, in seconds.
    public static let settle: [WheelhouseEventRule.When: TimeInterval] = [.waiting: 2, .finished: 5, .ended: 0]
    /// How long an agent may be missing from the list before its session counts as ended.
    public static let goneAfter: TimeInterval = 5

    private struct Tracked: Sendable {
        var agent: WheelhouseAgentSighting
        /// When the agent's current stay of each kind began; none while it is not in one, or
        /// when the stay fires no rule.
        var stays: [WheelhouseEventRule.When: Date] = [:]
        /// The current needs-input stay is a reminder after a finished turn.
        var isReminder = false
        var fired: Set<WheelhouseEventRule> = []
        var missingSince: Date?
    }

    private let quietUntil: Date
    private var tracked: [String: Tracked] = [:]
    private var rules: [WheelhouseEventRule] = []

    public init(quietUntil: Date = .distantPast) {
        self.quietUntil = quietUntil
    }

    public var currentRules: [WheelhouseEventRule] { rules }

    /// Replaces the rules. A rule that is new, or changed, does not fire for the stay an agent
    /// is in now.
    public mutating func setRules(_ next: [WheelhouseEventRule]) {
        let added = Set(next).subtracting(rules)
        if !added.isEmpty {
            for key in tracked.keys { tracked[key]?.fired.formUnion(added) }
        }
        rules = next
    }

    /// Takes one look at the agents. `uncertain` are workspaces whose list may be missing agents
    /// that still run, such as one whose host is not connected: their agents are not taken for
    /// ended when they are missing.
    public mutating func observe(
        _ agents: [WheelhouseAgentSighting], uncertain: Set<UUID> = [], now: Date
    ) -> (changes: [WheelhouseAgentStateChange], runs: [WheelhouseEventRuleRun]) {
        let quiet = now < quietUntil
        var changes: [WheelhouseAgentStateChange] = []
        var seen: Set<String> = []
        for agent in agents where !agent.sessionId.hasPrefix("pending-") {
            guard seen.insert(agent.sessionId).inserted else { continue }
            guard var entry = tracked[agent.sessionId] else {
                tracked[agent.sessionId] = Tracked(agent: agent)
                continue
            }
            let from = entry.agent.state
            entry.agent = agent
            entry.missingSince = nil
            if agent.state != from {
                if !quiet { changes.append(WheelhouseAgentStateChange(agent: agent, from: from, to: agent.state)) }
                enter(&entry, from: from, now: now, quiet: quiet)
            }
            tracked[agent.sessionId] = entry
        }
        for key in tracked.keys.sorted() where !seen.contains(key) {
            guard var entry = tracked[key], !uncertain.contains(entry.agent.workspaceId) else { continue }
            let missingSince = entry.missingSince ?? now
            entry.missingSince = missingSince
            if now.timeIntervalSince(missingSince) >= Self.goneAfter, entry.agent.state != "ended" {
                let from = entry.agent.state
                entry.agent.state = "ended"
                if !quiet { changes.append(WheelhouseAgentStateChange(agent: entry.agent, from: from, to: "ended")) }
                enter(&entry, from: from, now: now, quiet: quiet)
            }
            tracked[key] = entry
        }

        var runs: [WheelhouseEventRuleRun] = []
        for key in tracked.keys.sorted() {
            guard var entry = tracked[key] else { continue }
            let pending = rules(for: entry.agent.project).filter {
                entry.stays[$0.when] != nil && !entry.fired.contains($0)
            }
            for rule in pending {
                guard let since = entry.stays[rule.when],
                      now.timeIntervalSince(since) >= max(rule.after, Self.settle[rule.when] ?? 0) else { continue }
                entry.fired.insert(rule)
                runs.append(WheelhouseEventRuleRun(rule: rule, agent: entry.agent))
            }
            // An agent that has left the list is forgotten once nothing is left to run for it.
            if entry.missingSince != nil, entry.agent.state == "ended",
               pending.allSatisfy({ entry.fired.contains($0) }) {
                tracked[key] = nil
            } else {
                tracked[key] = entry
            }
        }
        return (changes, runs)
    }

    /// The rules of a project: those of every project, then its own. None outside a project.
    public func rules(for project: String?) -> [WheelhouseEventRule] {
        guard let project else { return [] }
        return rules.filter { $0.project.isEmpty || $0.project == project }
    }

    /// Starts the stays the agent's new state begins, and ends the others.
    private func enter(_ entry: inout Tracked, from: String, now: Date, quiet: Bool) {
        let to = entry.agent.state
        let reminder = from == "idle" && to == "needs_input" && (entry.agent.waitingOn ?? "").isEmpty
        let finishedGoesOn = reminder || (entry.isReminder && from == "needs_input" && to == "idle")
        var stays: [WheelhouseEventRule.When: Date] = [:]
        if finishedGoesOn {
            stays[.finished] = entry.stays[.finished]
        }
        if !quiet {
            if to == "needs_input", !reminder { stays[.waiting] = now }
            // Claude Code goes from an answered approval straight to the end of the turn.
            if to == "idle", from == "working" || (from == "needs_input" && !entry.isReminder) {
                stays[.finished] = now
            }
            if to == "ended" { stays[.ended] = now }
        }
        for kind in [WheelhouseEventRule.When.waiting, .finished, .ended] where stays[kind] != entry.stays[kind] {
            entry.fired = entry.fired.filter { $0.when != kind }
        }
        entry.stays = stays
        entry.isReminder = reminder || (finishedGoesOn && to == "needs_input")
    }
}
