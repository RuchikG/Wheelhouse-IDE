import Foundation
import Testing
@testable import CmuxSidebar

@Suite struct WheelhouseSessionExplainTests {
    typealias Explain = WheelhouseSessionExplain

    private let launch = Date(timeIntervalSince1970: 100)
    private let tab = UUID()

    private func agent(
        _ id: String, _ status: String, panel: UUID? = nil, pid: Int? = nil, at time: TimeInterval = 1_000
    ) -> CustomSidebarAgentSnapshot {
        CustomSidebarAgentSnapshot(
            sessionId: id, kind: "claude", name: "Claude", status: status, stateSince: nil,
            lastActivityAt: Date(timeIntervalSince1970: time), title: "a prompt", panelId: panel, surfaceId: panel,
            workingDirectory: "/work/secret", transcriptPath: "/work/secret.jsonl", pid: pid)
    }

    private func record(
        _ id: String, ended: Double? = nil, role: String? = nil, started: Double = 500
    ) -> WheelhouseSessionRecord {
        WheelhouseSessionRecord(
            id: id, kind: "claude", name: "Claude", sessionId: id, title: "a prompt", startedAt: started,
            lastSeenAt: ended ?? started, endedAt: ended, directory: "/work/secret", role: role)
    }

    private func input(
        _ agents: [CustomSidebarAgentSnapshot], limit: Int = 24, alive: Set<Int> = [], isProject: Bool = true,
        history: [WheelhouseSessionRecord] = [], earlierLimit: Int = 30
    ) -> Explain.Input {
        Explain.Input(
            agents: agents, agentLimit: limit, restoredBefore: launch, alivePids: alive,
            surfaceIdByPanelId: [tab: tab], isProject: isProject, history: history, earlierLimit: earlierLimit)
    }

    private func row(_ report: Explain.Report, _ id: String) -> Explain.Row? {
        report.rows.first { $0.id == id }
    }

    @Test func aLiveSessionIsOnTheBoardAndInThePanel() {
        let report = Explain.explain(input([agent("a", "working", panel: tab, pid: 7)], alive: [7]))
        let a = row(report, "a")
        #expect(a?.board == true)
        #expect(a?.boardReason == nil)
        #expect(a?.panel == .live)
        #expect(a?.rank == 1)
        #expect(report.totals.board == 1)
    }

    @Test func endedRecordsAheadOfALiveOnePushItPastTheLimit() {
        var agents = (0..<24).map { agent("e\($0)", "ended", panel: UUID(), at: 2_000 - Double($0)) }
        agents.append(agent("live", "idle", panel: tab, pid: 7, at: 900))
        let report = Explain.explain(input(agents, alive: [7], history: [record("live")]))
        let live = row(report, "live")
        #expect(live?.rank == 25)
        #expect(live?.board == false)
        #expect(live?.boardReason == .overLimit)
        #expect(live?.panelReason == .overLimit)
        #expect(row(report, "e0")?.boardReason == .ended)
        #expect(report.totals.registry == 25)
        #expect(report.totals.withinLimit == 24)
        #expect(report.totals.withinLimitEnded == 24)
        #expect(report.totals.board == 0)
    }

    @Test func anEndedSessionOverTheLimitIsReportedAsEnded() {
        let agents = [agent("a", "idle", pid: 7, at: 2_000), agent("b", "ended", at: 1_000)]
        let report = Explain.explain(input(agents, limit: 1, alive: [7]))
        #expect(row(report, "b")?.boardReason == .ended)
        #expect(row(report, "b")?.panelReason == .notInHistory)
    }

    @Test func anEndedSessionIsInEarlierSessionsOrPastTheirLimit() {
        let history = [record("old", ended: 600), record("new", ended: 700)]
        let report = Explain.explain(input(
            [agent("new", "ended", panel: tab), agent("old", "ended", panel: tab)], history: history, earlierLimit: 1))
        #expect(row(report, "new")?.boardReason == .ended)
        #expect(row(report, "new")?.panel == .earlier)
        #expect(row(report, "old")?.panelReason == .historyLimit)
        #expect(row(report, "old")?.sources == [.registry, .history])
        #expect(report.totals.earlier == 1)
        #expect(report.totals.historyEnded == 2)
    }

    @Test func anEndedRecordWhoseProcessStillRunsInItsTab() {
        let terminal = Explain.TerminalAgent(panelId: tab, pid: 7, process: "claude", kind: "claude", program: "claude", sessionId: "a")
        var given = input([agent("a", "ended", panel: tab, pid: 7)], alive: [7])
        given.terminals = [terminal]
        let a = row(Explain.explain(given), "a")
        #expect(a?.boardReason == .endedButRunning)
        #expect(a?.panelReason == .endedButRunning)
        #expect(a?.sources == [.registry, .terminal])
        #expect(a?.process == "claude")
    }

    @Test func aProcessThatWentOnAsANewSessionKeepsTheOldOneEnded() {
        var given = input([agent("new", "idle", panel: tab, pid: 7, at: 2_000), agent("old", "ended", panel: tab, pid: 7)], alive: [7])
        given.terminals = [
            Explain.TerminalAgent(panelId: tab, pid: 7, process: "claude", kind: "claude", program: "claude", sessionId: "old")
        ]
        let report = Explain.explain(given)
        #expect(row(report, "old")?.boardReason == .ended)
        #expect(row(report, "new")?.board == true)
    }

    @Test func aProcessWithoutASessionIdIsMatchedToItsRecordByPid() {
        var given = input([agent("a", "ended", panel: tab, pid: 7)], alive: [7])
        given.terminals = [
            Explain.TerminalAgent(panelId: tab, pid: 7, process: "claude", kind: "claude", program: "claude", sessionId: nil)
        ]
        let report = Explain.explain(given)
        #expect(row(report, "a")?.boardReason == .endedButRunning)
        #expect(report.rows.count == 1)
    }

    @Test func staleSessionsSayWhyTheyWereTakenOut() {
        let other = UUID()
        let agents = [
            agent("gone", "idle", panel: UUID(), pid: 8),
            agent("restored", "idle", panel: UUID(), pid: nil, at: 50),
            agent("newer", "working", panel: other, pid: 9, at: 2_000),
            agent("older", "idle", panel: other, pid: 10, at: 1_000),
        ]
        let report = Explain.explain(input(agents, alive: [9, 10]))
        #expect(row(report, "gone")?.boardReason == .staleProcessGone)
        #expect(row(report, "gone")?.pidAlive == false)
        #expect(row(report, "restored")?.boardReason == .staleSinceRestore)
        #expect(row(report, "older")?.boardReason == .replacedInTab)
        #expect(row(report, "older")?.panelReason == .replacedInTab)
        #expect(row(report, "newer")?.board == true)
    }

    @Test func aLaneAnchorIsLeftOffTheBoard() {
        var given = input([agent("a", "idle", panel: tab, pid: 7)], alive: [7], isProject: false)
        given.isLaneAnchor = true
        let a = row(Explain.explain(given), "a")
        #expect(a?.board == false)
        #expect(a?.boardReason == .laneAnchor)
        #expect(a?.panelReason == .noProject)
    }

    @Test func aWorkspaceWithoutAProjectHasNoPanel() {
        let report = Explain.explain(input([agent("a", "idle", panel: tab, pid: 7)], alive: [7], isProject: false))
        #expect(row(report, "a")?.board == true)
        #expect(row(report, "a")?.panel == nil)
        #expect(row(report, "a")?.panelReason == .noProject)
        #expect(report.totals.panelLive == 0)
    }

    @Test func anAgentTheScanHasNotListedIsOnlyInItsTabAndTheHistory() {
        var given = input([], history: [record("h")])
        given.terminals = [
            Explain.TerminalAgent(panelId: tab, pid: 7, process: "node", kind: "custom", program: "custom", sessionId: "h"),
            Explain.TerminalAgent(panelId: tab, pid: 8, process: "node", kind: "custom", program: "custom", sessionId: nil),
        ]
        let report = Explain.explain(given)
        #expect(row(report, "h")?.boardReason == .notScanned)
        #expect(row(report, "h")?.panelReason == .notScanned)
        #expect(row(report, "h")?.sources == [.terminal, .history])
        #expect(row(report, "h")?.historyState == "running")
        #expect(row(report, "pid:8")?.boardReason == .notScanned)
        #expect(report.totals.terminalAgents == 2)
    }

    private func seen(pid: Int, program: String = "custom", sessionId: String? = nil) -> WheelhouseSeenAgent {
        WheelhouseSeenAgent(
            panelId: tab, pid: pid, startedAt: 50, program: program, kind: program, name: "Custom", sessionId: sessionId,
            title: "a prompt", directory: "/work/secret")
    }

    private func process(pid: Int, program: String = "custom", sessionId: String? = nil) -> Explain.TerminalAgent {
        Explain.TerminalAgent(panelId: tab, pid: pid, process: "node", kind: program, program: program, sessionId: sessionId)
    }

    @Test func aHarnessAgentTheAppScannedIsShownOutsideTheLimit() {
        var agents = (0..<24).map { agent("e\($0)", "ended", panel: UUID(), at: 2_000 - Double($0)) }
        agents.append(agent("h", "idle", panel: tab, pid: 7, at: 900))
        var given = input(agents, alive: [7], history: [record("h")])
        given.seen = [seen(pid: 7, sessionId: "h"), seen(pid: 8)]
        given.terminals = [process(pid: 7, sessionId: "h"), process(pid: 8)]
        let report = Explain.explain(given)
        let h = row(report, "h")
        #expect(h?.board == true)
        #expect(h?.panel == .live)
        #expect(h?.sources == [.registry, .harness, .terminal, .history])
        let unnamed = row(report, "harness:\(tab.uuidString):8")
        #expect(unnamed?.board == true)
        #expect(unnamed?.sources == [.harness, .terminal])
        #expect(unnamed?.process == "node")
        #expect(report.totals.harnessRows == 2)
        #expect(report.totals.withinLimitEnded == 24)
    }

    @Test func aHarnessAgentItsHarnessReportedEndedIsHidden() {
        var reports = WheelhouseAgentStatusReports()
        reports.report(panelId: tab, state: "ended", waitingOn: nil, now: launch)
        reports.settle(seen: [seen(pid: 7)], now: launch)
        var given = input([])
        given.seen = [seen(pid: 7)]
        given.reports = reports
        given.now = launch
        given.terminals = [process(pid: 7)]
        let report = Explain.explain(given)
        #expect(row(report, "pid:7")?.boardReason == .reportedEnded)
        #expect(row(report, "pid:7")?.panelReason == .reportedEnded)
    }

    @Test func aHarnessAgentInARecordsTabIsShownThroughTheRecord() {
        var given = input([agent("rec", "working", panel: tab, pid: nil, at: 2_000)])
        given.seen = [seen(pid: 7)]
        given.terminals = [process(pid: 7)]
        let p = row(Explain.explain(given), "pid:7")
        #expect(p?.board == true)
        #expect(p?.shownAs == "rec")
    }

    @Test func anAgentTheScanHasNotListedOrABuiltInWithoutARecord() {
        var given = input([])
        given.terminals = [process(pid: 7), process(pid: 8, program: "claude", sessionId: "c")]
        given.seen = [seen(pid: 8, program: "claude", sessionId: "c")]
        let report = Explain.explain(given)
        #expect(row(report, "pid:7")?.boardReason == .notScanned)
        #expect(row(report, "c")?.boardReason == .noRecord)
    }

    @Test func aRunningHistoryRecordWithNothingLiveHasNoRecord() {
        let report = Explain.explain(input([], history: [record("h")]))
        #expect(row(report, "h")?.boardReason == .noRecord)
        #expect(row(report, "h")?.panelReason == .noRecord)
    }

    @Test func aProcessShownThroughAnotherRecordOfItsTab() {
        var given = input([agent("pending-1", "working", panel: tab, pid: 7)], alive: [7])
        given.terminals = [
            Explain.TerminalAgent(panelId: tab, pid: 70, process: "claude", kind: "claude", program: "claude", sessionId: "real")
        ]
        let real = row(Explain.explain(given), "real")
        #expect(real?.board == true)
        #expect(real?.shownAs == "pending-1")
        #expect(real?.panel == .live)
    }

    @Test func theProjectAgentHasItsOwnPlaceInThePanel() {
        var given = input([agent("own", "idle", panel: tab, pid: 7)], alive: [7], history: [record("own", role: "project")])
        given.projectAgentPanel = tab
        #expect(row(Explain.explain(given), "own")?.panel == .projectAgent)

        let hidden = Explain.explain(input(
            [agent("own", "idle", panel: tab, pid: 7, at: 50)], limit: 0, history: [record("own", role: "project")]))
        #expect(row(hidden, "own")?.boardReason == .overLimit)
        #expect(row(hidden, "own")?.panel == .projectAgent)
    }

    @Test func aHostAgentInATabThatIsGone() {
        let gone = UUID()
        var given = input([])
        given.remote = [
            WheelhouseRemoteAgentState(panelId: tab, kind: "claude", name: "Claude", status: "working", since: launch),
            WheelhouseRemoteAgentState(panelId: gone, kind: "codex", name: "Codex", status: "idle", since: launch),
        ]
        let report = Explain.explain(given)
        let shown = row(report, "remote:\(tab.uuidString):claude")
        #expect(shown?.board == true)
        #expect(shown?.sources == [.sshHost])
        #expect(row(report, "remote:\(gone.uuidString):codex")?.boardReason == .noTab)
        #expect(report.totals.sshAgents == 2)
    }

    @Test func everyReasonCodeIsCovered() {
        #expect(Set(Explain.Reason.allCases.map(\.rawValue)) == [
            "over_limit", "ended", "ended_but_running", "stale_process_gone", "stale_since_restore",
            "replaced_in_tab", "lane_anchor", "no_project", "no_record", "not_scanned", "reported_ended", "no_tab",
            "history_limit", "not_in_history",
        ])
    }

    @Test func theJSONCarriesNoTitlesOrFolders() throws {
        let report = Explain.explain(input([agent("a", "idle", panel: tab, pid: 7)], alive: [7], history: [record("a")]))
        let data = try JSONSerialization.data(withJSONObject: Explain.json(report), options: [.sortedKeys])
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("secret"))
        #expect(!text.contains("a prompt"))
        #expect(text.contains("\"panel\":\"live\""))
    }

    @Test func aProjectTagIsStableAndShort() {
        #expect(Explain.projectTag("alpha") == Explain.projectTag("alpha"))
        #expect(Explain.projectTag("alpha") != Explain.projectTag("beta"))
        #expect(Explain.projectTag("") == "p-811c9dc5")
        #expect(Explain.projectTag("alpha").count == 10)
    }
}
