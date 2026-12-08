public import Foundation

/// An agent that Wheelhouse IDE's own process scan found in a terminal of a project
/// (`WheelhouseHarnessMatch`), with what it knows of its session.
public struct WheelhouseSeenAgent: Sendable, Equatable {
    public var panelId: UUID
    public var pid: Int
    public var startedAt: Double
    /// The harness of the agent's own program.
    public var program: String
    /// The harness the session counts as, a launcher's when one started the agent, and its name.
    public var kind: String
    public var name: String
    public var sessionId: String?
    public var title: String?
    public var directory: String?
    public var transcript: String?

    public init(
        panelId: UUID, pid: Int, startedAt: Double, program: String, kind: String, name: String,
        sessionId: String? = nil, title: String? = nil, directory: String? = nil, transcript: String? = nil
    ) {
        self.panelId = panelId
        self.pid = pid
        self.startedAt = startedAt
        self.program = program
        self.kind = kind
        self.name = name
        self.sessionId = sessionId
        self.title = title
        self.directory = directory
        self.transcript = transcript
    }

    /// One run of the agent's process: a pid is used again once the process is gone.
    public var key: String { "\(pid)@\(Int(startedAt))" }
}

/// The states harnesses report for the agent in a terminal (`wheelhouse.agent.status`). A
/// report belongs to the agent process found in that terminal and goes with it.
public struct WheelhouseAgentStatusReports: Sendable, Equatable {
    public static let states: Set<String> = ["working", "idle", "needs_input", "ended"]
    public static let waitingReasons: Set<String> = ["approval", "question", "plan"]
    /// How long a report waits for the scan to find an agent in its terminal.
    static let unclaimedLimit: TimeInterval = 30
    /// A `working` report not renewed for this long has likely missed its end (an interrupted
    /// turn often reports nothing) and no longer counts. A wait on the user does not lapse.
    static let workingLimit: TimeInterval = 30 * 60

    public struct Report: Sendable, Equatable {
        public var state: String
        public var waitingOn: String?
        /// When the terminal's agent entered `state`.
        public var since: Date
        public var reportedAt: Date
        /// The `WheelhouseSeenAgent.key` the report was matched to; nil until the scan finds it.
        public var agent: String?
    }

    /// A report that changed what the terminal's agent is reported to be doing.
    public struct Change: Sendable, Equatable {
        public var panelId: UUID
        /// nil when nothing was reported before.
        public var from: String?
        public var to: String
        public var waitingOn: String?
    }

    public private(set) var reports: [UUID: Report] = [:]

    public init() {}

    /// Why a report cannot be taken, in the caller's terms; nil when it can.
    public static func problem(state: String, waitingOn: String?) -> String? {
        guard states.contains(state) else { return "state must be working, idle, needs_input or ended" }
        guard let waitingOn else { return nil }
        guard waitingReasons.contains(waitingOn) else { return "waiting_on must be approval, question or plan" }
        return state == "needs_input" ? nil : "waiting_on goes with needs_input only"
    }

    /// Takes a report for the agent in terminal `panelId`. Returns the change it makes; nil
    /// when the terminal was already reported in that state, or for a report `problem` refuses.
    @discardableResult
    public mutating func report(panelId: UUID, state: String, waitingOn: String?, now: Date) -> Change? {
        guard Self.problem(state: state, waitingOn: waitingOn) == nil else { return nil }
        let old = reports[panelId]
        let same = old?.state == state
        // Matched again on the next pass: the terminal may run another agent by now.
        reports[panelId] = Report(
            state: state, waitingOn: waitingOn, since: same ? old?.since ?? now : now, reportedAt: now, agent: nil)
        guard !same || old?.waitingOn != waitingOn else { return nil }
        return Change(panelId: panelId, from: old?.state, to: state, waitingOn: waitingOn)
    }

    /// Matches reports to the agents the scan sees now. A report whose agent is gone is
    /// dropped, as is one that found no agent in its terminal in time.
    public mutating func settle(seen: [WheelhouseSeenAgent], now: Date) {
        var byPanel: [UUID: [String]] = [:]
        for agent in seen { byPanel[agent.panelId, default: []].append(agent.key) }
        for (panel, report) in reports {
            let keys = byPanel[panel] ?? []
            if let agent = report.agent {
                if !keys.contains(agent) { reports[panel] = nil }
            } else if let first = keys.first {
                reports[panel]?.agent = first
            } else if now.timeIntervalSince(report.reportedAt) > Self.unclaimedLimit {
                reports[panel] = nil
            }
        }
    }

    /// The report that holds for `agent` now, if any.
    public func report(for agent: WheelhouseSeenAgent, now: Date) -> Report? {
        guard let report = reports[agent.panelId], report.agent == nil || report.agent == agent.key else { return nil }
        if report.state == "working", now.timeIntervalSince(report.reportedAt) > Self.workingLimit { return nil }
        return report
    }
}

/// Puts the agents of harnesses without hook integration into a workspace's `agents`: each
/// agent the scan sees that the app does not already list is added, `idle` until its harness
/// reports otherwise.
public enum WheelhouseHarnessAgentMerge {
    /// The id of a listed agent whose harness gave no session id.
    public static let sessionPrefix = "harness:"
    /// Harnesses whose agents the app lists itself, by process and by hooks.
    static let listedByTheApp = Set(WheelhouseHarness.builtIn.map(\.id))

    public static func merge(
        _ agents: [CustomSidebarAgentSnapshot],
        seen: [WheelhouseSeenAgent],
        reports: WheelhouseAgentStatusReports,
        surfaceIdByPanelId: [UUID: UUID],
        now: Date
    ) -> [CustomSidebarAgentSnapshot] {
        let live = agents.filter { $0.status != "ended" }
        var merged = agents
        for agent in seen where !listedByTheApp.contains(agent.program) {
            guard let surfaceId = surfaceIdByPanelId[agent.panelId] else { continue }
            // A record in the same terminal is this agent unless it names another process:
            // a launcher's agent the app lists, or one the app found some other way.
            let listed = live.contains { record in
                (agent.sessionId != nil && record.sessionId == agent.sessionId)
                    || (record.panelId == agent.panelId && (record.pid == nil || record.pid == agent.pid))
            }
            guard !listed else { continue }
            let report = reports.report(for: agent, now: now)
            guard report?.state != "ended" else { continue }
            merged.append(snapshot(agent, report: report, surfaceId: surfaceId))
        }
        return merged
    }

    private static func snapshot(
        _ agent: WheelhouseSeenAgent, report: WheelhouseAgentStatusReports.Report?, surfaceId: UUID
    ) -> CustomSidebarAgentSnapshot {
        let status = report?.state ?? "idle"
        var snapshot = CustomSidebarAgentSnapshot(
            sessionId: agent.sessionId ?? "\(sessionPrefix)\(agent.panelId.uuidString):\(agent.pid)",
            kind: agent.kind,
            name: agent.name,
            status: status,
            stateSince: status == "idle" ? nil : report?.since,
            lastActivityAt: report?.reportedAt ?? Date(timeIntervalSince1970: agent.startedAt),
            title: agent.title,
            panelId: agent.panelId,
            surfaceId: surfaceId,
            workingDirectory: agent.directory,
            transcriptPath: agent.transcript,
            pid: agent.pid
        )
        snapshot.waitingOn = status == "needs_input" ? report?.waitingOn : nil
        return snapshot
    }
}
