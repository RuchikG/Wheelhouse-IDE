public import Foundation

/// Why each agent session a workspace knows of is, or is not, on the board and in the Agents
/// panel (`wheelhouse.sessions.explain`). It runs the sidebars' own steps on everything the app
/// knows, before any of them drops a session, and says which step dropped it.
public enum WheelhouseSessionExplain {
    /// Why a session is not shown. Codes are part of the socket contract.
    public enum Reason: String, Sendable, CaseIterable {
        /// Past the newest `agentLimit` registry records of the workspace, ended ones included.
        case overLimit = "over_limit"
        case ended
        /// The registry has ended it while its own process still runs in its tab.
        case endedButRunning = "ended_but_running"
        /// Taken out as no longer running: its process is gone.
        case staleProcessGone = "stale_process_gone"
        /// Taken out as no longer running: it has no process and was not heard from since launch.
        case staleSinceRestore = "stale_since_restore"
        /// Taken out because a newer session runs in the same tab.
        case replacedInTab = "replaced_in_tab"
        /// The workspace is a lane's own, which the board leaves out.
        case laneAnchor = "lane_anchor"
        /// The workspace's title names no project, so it has no Agents panel or session history.
        case noProject = "no_project"
        /// The app has no live record of it: a Claude Code or Codex process the records lack, or a
        /// session only the history knows.
        case noRecord = "no_record"
        /// An agent of a harness from the list that the app's own scan has not listed: the
        /// workspace is not a project, is in another window than the active one, or was not
        /// scanned yet.
        case notScanned = "not_scanned"
        /// Its harness reported `ended`, which hides it until the next report.
        case reportedEnded = "reported_ended"
        /// Reported by an SSH host for a tab the workspace no longer has.
        case noTab = "no_tab"
        /// Ended, and older than the earlier sessions the panel is given.
        case historyLimit = "history_limit"
        /// Ended, and never written to the project's session history.
        case notInHistory = "not_in_history"
    }

    /// Where the Agents panel shows a session.
    public enum PanelPlace: String, Sendable {
        case live
        case projectAgent = "project_agent"
        case earlier
    }

    /// An agent found among a terminal's processes.
    public struct TerminalAgent: Equatable, Sendable {
        public var panelId: UUID
        public var pid: Int
        public var process: String
        /// The harness the session counts as, and the harness of the process itself.
        public var kind: String
        public var program: String
        public var sessionId: String?

        public init(panelId: UUID, pid: Int, process: String, kind: String, program: String, sessionId: String?) {
            self.panelId = panelId
            self.pid = pid
            self.process = process
            self.kind = kind
            self.program = program
            self.sessionId = sessionId
        }
    }

    public struct Input: Sendable {
        /// Every registry record bound to the workspace, most recent activity first, before
        /// the limit.
        public var agents: [CustomSidebarAgentSnapshot]
        public var agentLimit: Int
        public var restoredBefore: Date
        public var alivePids: Set<Int>
        public var remote: [WheelhouseRemoteAgentState]
        public var surfaceIdByPanelId: [UUID: UUID]
        public var terminals: [TerminalAgent]
        public var isProject: Bool
        public var isLaneAnchor: Bool
        /// The project's session history, oldest first.
        public var history: [WheelhouseSessionRecord]
        /// The harness agents the app's own scan lists for the workspace, and their reports.
        public var seen: [WheelhouseSeenAgent]
        public var reports: WheelhouseAgentStatusReports
        public var now: Date
        public var earlierLimit: Int
        /// The tab each running history record is in, by record id.
        public var historyPanels: [String: UUID]
        /// The tab of the project agent's running session.
        public var projectAgentPanel: UUID?

        public init(
            agents: [CustomSidebarAgentSnapshot], agentLimit: Int, restoredBefore: Date, alivePids: Set<Int> = [],
            remote: [WheelhouseRemoteAgentState] = [], surfaceIdByPanelId: [UUID: UUID] = [:],
            terminals: [TerminalAgent] = [], isProject: Bool, isLaneAnchor: Bool = false,
            history: [WheelhouseSessionRecord] = [], seen: [WheelhouseSeenAgent] = [],
            reports: WheelhouseAgentStatusReports = WheelhouseAgentStatusReports(), now: Date = Date(),
            earlierLimit: Int, historyPanels: [String: UUID] = [:], projectAgentPanel: UUID? = nil
        ) {
            self.agents = agents
            self.agentLimit = agentLimit
            self.restoredBefore = restoredBefore
            self.alivePids = alivePids
            self.remote = remote
            self.surfaceIdByPanelId = surfaceIdByPanelId
            self.terminals = terminals
            self.isProject = isProject
            self.isLaneAnchor = isLaneAnchor
            self.history = history
            self.seen = seen
            self.reports = reports
            self.now = now
            self.earlierLimit = earlierLimit
            self.historyPanels = historyPanels
            self.projectAgentPanel = projectAgentPanel
        }
    }

    public enum Source: String, Sendable {
        case registry
        case history
        case terminal
        /// A row the app adds from its own scan of a project's terminals, after the limit.
        case harness
        case sshHost = "ssh_host"
    }

    /// One session, from every source that knows it.
    public struct Row: Equatable, Sendable {
        public var id: String
        public var kind: String
        public var sources: [Source] = []
        /// The state the sidebars are given, or the registry's for a record they are not.
        public var state: String?
        /// `running` or `ended` in the project's session history.
        public var historyState: String?
        /// Position among the workspace's registry records, 1 for the most recent.
        public var rank: Int?
        public var panelId: UUID?
        public var pid: Int?
        public var pidAlive: Bool?
        public var process: String?
        public var lastActivityAt: Date?
        public var startedAt: Double?
        public var endedAt: Double?
        public var onHost = false
        public var role: String?
        /// The session the sidebars show in its place: another record of the same tab and kind.
        public var shownAs: String?
        public var board = false
        public var boardReason: Reason?
        public var panel: PanelPlace?
        public var panelReason: Reason?

        public init(id: String, kind: String) {
            self.id = id
            self.kind = kind
        }
    }

    public struct Totals: Equatable, Sendable {
        public var registry = 0
        public var registryEnded = 0
        public var withinLimit = 0
        public var withinLimitEnded = 0
        public var board = 0
        public var panelLive = 0
        public var earlier = 0
        public var history = 0
        public var historyEnded = 0
        public var terminalAgents = 0
        /// Rows added from the app's own scan, which the limit does not apply to.
        public var harnessRows = 0
        public var sshAgents = 0
    }

    public struct Report: Equatable, Sendable {
        public var rows: [Row]
        public var totals: Totals
    }

    private static let shownStates: Set<String> = ["idle", "working", "needs_input"]

    public static func explain(_ input: Input) -> Report {
        let capped = Array(input.agents.prefix(input.agentLimit))
        let kept = WheelhouseAgentListCleanup.removingStale(capped, restoredBefore: input.restoredBefore) {
            input.alivePids.contains($0)
        }
        let withHarness = WheelhouseHarnessAgentMerge.merge(
            kept, seen: input.seen, reports: input.reports, surfaceIdByPanelId: input.surfaceIdByPanelId, now: input.now)
        let given = WheelhouseRemoteAgentMerge.merge(
            withHarness, remote: input.remote, surfaceIdByPanelId: input.surfaceIdByPanelId)
        let shown = given.filter { shownStates.contains($0.status) }
        let shownById = Dictionary(shown.map { ($0.sessionId, $0) }, uniquingKeysWith: { first, _ in first })
        let keptIds = Set(kept.map(\.sessionId))
        let harnessIds = Set(withHarness.dropFirst(kept.count).map(\.sessionId))

        var rows: [Row] = []
        var position: [String: Int] = [:]
        // What hides a row that the sidebars are not given, by row index.
        var hidden: [Int: Reason] = [:]
        // A row the sidebars show through another one, by row index.
        var stand: [Int: String] = [:]

        func add(_ row: Row) -> Int {
            position[row.id] = rows.count
            rows.append(row)
            return rows.count - 1
        }

        for (index, agent) in input.agents.enumerated() {
            var row = Row(id: agent.sessionId, kind: agent.kind)
            row.sources = [.registry]
            row.rank = index + 1
            row.state = agent.status
            row.panelId = agent.panelId
            row.pid = agent.pid
            row.pidAlive = agent.pid.map { input.alivePids.contains($0) }
            row.lastActivityAt = agent.lastActivityAt
            let at = add(row)
            if index >= input.agentLimit {
                hidden[at] = agent.status == "ended" ? .ended : .overLimit
            } else if agent.status == "ended" {
                hidden[at] = .ended
            } else if !keptIds.contains(agent.sessionId) {
                hidden[at] = staleReason(agent, input: input)
            }
            if harnessIds.contains(agent.sessionId) {
                // The app's own scan lists the session again, past the limit and the cleanup.
                rows[at].sources.append(.harness)
                hidden[at] = nil
            }
            if let shown = shownById[agent.sessionId], hidden[at] == nil {
                if shown.status != agent.status, !harnessIds.contains(agent.sessionId) {
                    rows[at].sources.append(.sshHost)
                }
                rows[at].state = shown.status
                rows[at].lastActivityAt = shown.lastActivityAt
            }
        }

        for agent in given where position[agent.sessionId] == nil {
            var row = Row(id: agent.sessionId, kind: agent.kind)
            row.sources = [harnessIds.contains(agent.sessionId) ? .harness : .sshHost]
            row.pid = agent.pid
            // The scan lists only agents whose process runs.
            if agent.pid != nil, harnessIds.contains(agent.sessionId) { row.pidAlive = true }
            row.state = agent.status
            row.panelId = agent.panelId
            row.lastActivityAt = agent.lastActivityAt
            _ = add(row)
        }
        for state in input.remote where input.surfaceIdByPanelId[state.panelId] == nil {
            var row = Row(id: "remote:\(state.panelId.uuidString):\(state.kind)", kind: state.kind)
            row.sources = [.sshHost]
            row.state = state.status
            row.panelId = state.panelId
            row.lastActivityAt = state.since
            hidden[add(row)] = .noTab
        }

        func liveInTab(_ panel: UUID?, kinds: Set<String>?) -> CustomSidebarAgentSnapshot? {
            guard let panel else { return nil }
            return shown.first { $0.panelId == panel && kinds?.contains($0.kind) != false }
        }

        for agent in input.terminals {
            let match: Int?
            if let id = agent.sessionId {
                match = position[id]
            } else {
                match = position[WheelhouseHarnessAgentMerge.sessionPrefix + "\(agent.panelId.uuidString):\(agent.pid)"]
                    ?? rows.firstIndex { $0.sources.contains(.registry) && $0.pid == agent.pid && $0.panelId == agent.panelId }
            }
            let liveHere = liveInTab(agent.panelId, kinds: [agent.kind, agent.program])
            if let at = match {
                rows[at].sources.append(.terminal)
                rows[at].process = agent.process
                if rows[at].pid == nil { rows[at].pid = agent.pid }
                rows[at].pidAlive = true
                // A process that went on as a new session the tab shows is not this one running.
                if hidden[at] == .ended, liveHere == nil { hidden[at] = .endedButRunning }
                continue
            }
            var row = Row(id: agent.sessionId ?? "pid:\(agent.pid)", kind: agent.kind)
            row.sources = [.terminal]
            row.panelId = agent.panelId
            row.pid = agent.pid
            row.pidAlive = true
            row.process = agent.process
            let at = add(row)
            if let live = liveHere {
                stand[at] = live.sessionId
            } else {
                switch missingHarnessRow(agent, input: input, kept: kept, shown: shown) {
                case .shownAs(let id): stand[at] = id
                case .hidden(let reason): hidden[at] = reason
                }
            }
        }

        let earlier = Set(WheelhouseSessionHistory(records: input.history).earlier(limit: input.earlierLimit).map(\.id))
        let runningProjectAgent = WheelhouseSessionHistory(records: input.history).projectAgent.running?.id
        // Where the panel puts a history record, when the history alone decides it.
        var historyPlace: [Int: PanelPlace] = [:]
        var historyReason: [Int: Reason] = [:]
        for record in input.history {
            let key = record.sessionId ?? record.id
            let at: Int
            if let existing = position[key] {
                at = existing
                rows[at].sources.append(.history)
            } else {
                var row = Row(id: key, kind: record.kind)
                row.sources = [.history]
                row.panelId = record.endedAt == nil ? input.historyPanels[record.id] : nil
                at = add(row)
                if record.endedAt != nil {
                    hidden[at] = .ended
                } else if let live = liveInTab(input.historyPanels[record.id], kinds: nil) {
                    stand[at] = live.sessionId
                } else {
                    hidden[at] = .noRecord
                }
            }
            rows[at].historyState = record.endedAt == nil ? "running" : "ended"
            rows[at].startedAt = record.startedAt
            rows[at].endedAt = record.endedAt
            rows[at].onHost = record.host != nil
            rows[at].role = record.role
            if record.endedAt != nil {
                if earlier.contains(record.id) {
                    historyPlace[at] = .earlier
                } else {
                    historyReason[at] = .historyLimit
                }
            } else if record.id == runningProjectAgent {
                historyPlace[at] = .projectAgent
            }
        }

        // The sidebars' own verdict for a row they are given.
        func place(of agent: CustomSidebarAgentSnapshot) -> PanelPlace {
            agent.panelId != nil && agent.panelId == input.projectAgentPanel ? .projectAgent : .live
        }

        for at in rows.indices {
            let reason = hidden[at]
            let standIn = stand[at].flatMap { id in shown.first { $0.sessionId == id } }
            let own = reason == nil && stand[at] == nil ? shown.first { $0.sessionId == rows[at].id } : nil
            let visible = own ?? standIn
            rows[at].shownAs = standIn?.sessionId

            if let visible {
                rows[at].board = !input.isLaneAnchor
                rows[at].boardReason = input.isLaneAnchor ? .laneAnchor : nil
            } else {
                rows[at].boardReason = reason ?? .ended
            }

            guard input.isProject else {
                rows[at].panelReason = .noProject
                continue
            }
            if let visible {
                rows[at].panel = place(of: visible)
            } else if let spot = historyPlace[at] {
                rows[at].panel = spot
            } else if let why = historyReason[at], reason == .ended || reason == nil {
                rows[at].panelReason = why
            } else if reason == .ended, !rows[at].sources.contains(.history) {
                rows[at].panelReason = .notInHistory
            } else {
                rows[at].panelReason = reason ?? .ended
            }
        }

        var totals = Totals()
        totals.registry = input.agents.count
        totals.registryEnded = input.agents.filter { $0.status == "ended" }.count
        totals.withinLimit = capped.count
        totals.withinLimitEnded = capped.filter { $0.status == "ended" }.count
        totals.board = input.isLaneAnchor ? 0 : shown.count
        totals.panelLive = input.isProject ? shown.count : 0
        totals.earlier = input.isProject ? earlier.count : 0
        totals.history = input.history.count
        totals.historyEnded = input.history.filter { $0.endedAt != nil }.count
        totals.terminalAgents = input.terminals.count
        totals.harnessRows = harnessIds.count
        totals.sshAgents = input.remote.count
        return Report(rows: rows, totals: totals)
    }

    private enum Missing {
        case shownAs(String)
        case hidden(Reason)
    }

    /// Why `WheelhouseHarnessAgentMerge.merge` added no row for an agent in a terminal, in the
    /// order it checks.
    private static func missingHarnessRow(
        _ agent: TerminalAgent, input: Input, kept: [CustomSidebarAgentSnapshot], shown: [CustomSidebarAgentSnapshot]
    ) -> Missing {
        if WheelhouseHarnessAgentMerge.listedByTheApp.contains(agent.program) { return .hidden(.noRecord) }
        guard let seen = input.seen.first(where: { $0.panelId == agent.panelId && $0.pid == agent.pid }) else {
            return .hidden(.notScanned)
        }
        guard input.surfaceIdByPanelId[seen.panelId] != nil else { return .hidden(.noTab) }
        let listed = kept.first { record in
            record.status != "ended"
                && ((seen.sessionId != nil && record.sessionId == seen.sessionId)
                    || (record.panelId == seen.panelId && (record.pid == nil || record.pid == seen.pid)))
        }
        if let listed, shown.contains(where: { $0.sessionId == listed.sessionId }) { return .shownAs(listed.sessionId) }
        if input.reports.report(for: seen, now: input.now)?.state == "ended" { return .hidden(.reportedEnded) }
        return .hidden(.noRecord)
    }

    /// Why `WheelhouseAgentListCleanup.removingStale` took a session out.
    private static func staleReason(_ agent: CustomSidebarAgentSnapshot, input: Input) -> Reason {
        if let pid = agent.pid {
            return input.alivePids.contains(pid) ? .replacedInTab : .staleProcessGone
        }
        return agent.lastActivityAt > input.restoredBefore ? .replacedInTab : .staleSinceRestore
    }

    /// A short tag that names a project the same way every time without giving its name away.
    public static func projectTag(_ project: String) -> String {
        var hash: UInt32 = 2_166_136_261
        for byte in project.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return "p-" + String(format: "%08x", hash)
    }

    /// The report as socket JSON: ids, states, times, pids, process names, kinds, counts and
    /// reason codes; never a title, folder, host or command line.
    public static func json(_ report: Report) -> [String: Any] {
        let t = report.totals
        return [
            "totals": [
                "registry": t.registry, "registry_ended": t.registryEnded,
                "within_limit": t.withinLimit, "within_limit_ended": t.withinLimitEnded,
                "board": t.board, "panel_live": t.panelLive, "earlier": t.earlier,
                "history": t.history, "history_ended": t.historyEnded,
                "terminal_agents": t.terminalAgents, "harness_rows": t.harnessRows, "ssh_agents": t.sshAgents,
            ],
            "sessions": report.rows.map(json),
        ]
    }

    static func json(_ row: Row) -> [String: Any] {
        var out: [String: Any] = [
            "id": row.id, "kind": row.kind, "sources": row.sources.map(\.rawValue), "board": row.board,
        ]
        out["state"] = row.state
        out["history_state"] = row.historyState
        out["rank"] = row.rank
        out["panel_id"] = row.panelId?.uuidString
        out["pid"] = row.pid
        out["pid_alive"] = row.pidAlive
        out["process"] = row.process
        out["last_activity"] = row.lastActivityAt.map { Int($0.timeIntervalSince1970) }
        out["started_at"] = row.startedAt.map { Int($0) }
        out["ended_at"] = row.endedAt.map { Int($0) }
        if row.onHost { out["on_host"] = true }
        out["role"] = row.role
        out["shown_as"] = row.shownAs
        out["board_reason"] = row.boardReason?.rawValue
        out["panel"] = row.panel?.rawValue
        out["panel_reason"] = row.panelReason?.rawValue
        return out
    }
}
