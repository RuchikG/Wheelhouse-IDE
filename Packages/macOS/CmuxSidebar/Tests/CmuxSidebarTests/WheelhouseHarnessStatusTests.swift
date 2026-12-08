import Foundation
import Testing
@testable import CmuxSidebar

@Suite struct WheelhouseHarnessStatusTests {
    private let panel = UUID()
    private let surface = UUID()
    private let now = Date(timeIntervalSince1970: 10_000)

    private func seen(
        program: String = "mycli", kind: String = "mycli", name: String = "My CLI", pid: Int = 42,
        startedAt: Double = 9_000, sessionId: String? = nil, panelId: UUID? = nil
    ) -> WheelhouseSeenAgent {
        WheelhouseSeenAgent(
            panelId: panelId ?? panel, pid: pid, startedAt: startedAt, program: program, kind: kind, name: name,
            sessionId: sessionId, title: "Fix the build", directory: "/work/api", transcript: nil)
    }

    private func record(
        _ status: String, kind: String = "claude", sessionId: String = "s-1", panelId: UUID?, pid: Int?
    ) -> CustomSidebarAgentSnapshot {
        CustomSidebarAgentSnapshot(
            sessionId: sessionId, kind: kind, name: "Claude", status: status, stateSince: nil,
            lastActivityAt: Date(timeIntervalSince1970: 9_500), title: nil, panelId: panelId, surfaceId: surface,
            workingDirectory: nil, transcriptPath: nil, pid: pid)
    }

    private func merge(
        _ agents: [CustomSidebarAgentSnapshot] = [], seen: [WheelhouseSeenAgent],
        reports: WheelhouseAgentStatusReports = WheelhouseAgentStatusReports(), at time: Date? = nil
    ) -> [CustomSidebarAgentSnapshot] {
        WheelhouseHarnessAgentMerge.merge(
            agents, seen: seen, reports: reports, surfaceIdByPanelId: [panel: surface], now: time ?? now)
    }

    @Test func anAgentWithoutHooksIsListedAsIdle() {
        let merged = merge(seen: [seen()])
        #expect(merged.count == 1)
        let row = merged.first
        #expect(row?.status == "idle")
        #expect(row?.stateSince == nil)
        #expect(row?.kind == "mycli")
        #expect(row?.name == "My CLI")
        #expect(row?.panelId == panel)
        #expect(row?.surfaceId == surface)
        #expect(row?.pid == 42)
        #expect(row?.title == "Fix the build")
        #expect(row?.workingDirectory == "/work/api")
        #expect(row?.lastActivityAt == Date(timeIntervalSince1970: 9_000))
        #expect(row?.sessionId == "harness:\(panel.uuidString):42")
    }

    @Test func aKnownSessionKeepsItsId() {
        #expect(merge(seen: [seen(sessionId: "abc-123")]).first?.sessionId == "abc-123")
    }

    @Test func builtInHarnessesAreLeftToTheApp() {
        #expect(merge(seen: [seen(program: "claude", kind: "claude", name: "Claude Code")]).isEmpty)
        #expect(merge(seen: [seen(program: "codex", kind: "codex", name: "Codex")]).isEmpty)
        // A launcher that wraps a built-in agent counts as that agent.
        #expect(merge(seen: [seen(program: "claude", kind: "kit", name: "Kit")]).isEmpty)
    }

    @Test func anAgentTheAppAlreadyListsIsNotListedTwice() {
        let byPid = record("working", panelId: panel, pid: 42)
        #expect(merge([byPid], seen: [seen()]) == [byPid])
        let withoutPid = record("idle", panelId: panel, pid: nil)
        #expect(merge([withoutPid], seen: [seen()]) == [withoutPid])
        let bySession = record("idle", sessionId: "abc-123", panelId: nil, pid: nil)
        #expect(merge([bySession], seen: [seen(sessionId: "abc-123")]) == [bySession])
    }

    @Test func anotherProcessInTheSameTerminalIsListedToo() {
        let other = record("working", panelId: panel, pid: 7)
        let merged = merge([other], seen: [seen()])
        #expect(merged.count == 2)
        #expect(merged.last?.kind == "mycli")
    }

    @Test func anEndedRecordDoesNotHideTheAgent() {
        let ended = record("ended", panelId: panel, pid: 42)
        #expect(merge([ended], seen: [seen()]).count == 2)
    }

    @Test func aTerminalOutsideTheWorkspaceIsSkipped() {
        #expect(merge(seen: [seen(panelId: UUID())]).isEmpty)
    }

    @Test func aReportSetsTheState() {
        var reports = WheelhouseAgentStatusReports()
        let at = now.addingTimeInterval(-60)
        reports.report(panelId: panel, state: "needs_input", waitingOn: "approval", now: at)
        reports.settle(seen: [seen()], now: at)
        let row = merge(seen: [seen()], reports: reports).first
        #expect(row?.status == "needs_input")
        #expect(row?.stateSince == at)
        #expect(row?.lastActivityAt == at)
        #expect(row?.waitingOn == "approval")
    }

    @Test func aReportedWaitWithoutAReasonHasNone() {
        var reports = WheelhouseAgentStatusReports()
        reports.report(panelId: panel, state: "needs_input", waitingOn: nil, now: now)
        reports.settle(seen: [seen()], now: now)
        #expect(merge(seen: [seen()], reports: reports).first?.waitingOn == nil)
        #expect(merge(seen: [seen()]).first?.waitingOn == nil)
    }

    @Test func aReportBeforeTheScanFindsTheAgentStillCounts() {
        var reports = WheelhouseAgentStatusReports()
        reports.report(panelId: panel, state: "working", waitingOn: nil, now: now)
        #expect(merge(seen: [seen()], reports: reports).first?.status == "working")
        reports.settle(seen: [], now: now.addingTimeInterval(10))
        #expect(reports.reports[panel] != nil)
        reports.settle(seen: [], now: now.addingTimeInterval(31))
        #expect(reports.reports[panel] == nil)
    }

    @Test func aReportGoesWithItsProcess() {
        var reports = WheelhouseAgentStatusReports()
        reports.report(panelId: panel, state: "needs_input", waitingOn: nil, now: now)
        reports.settle(seen: [seen()], now: now)
        // The agent exits and another one starts in the same terminal.
        let next = seen(pid: 43, startedAt: 9_990)
        #expect(merge(seen: [next], reports: reports).first?.status == "idle")
        reports.settle(seen: [next], now: now)
        #expect(reports.reports[panel] == nil)
    }

    @Test func aReportForAReusedPidDoesNotCarryOver() {
        var reports = WheelhouseAgentStatusReports()
        reports.report(panelId: panel, state: "working", waitingOn: nil, now: now)
        reports.settle(seen: [seen()], now: now)
        #expect(merge(seen: [seen(startedAt: 9_500)], reports: reports).first?.status == "idle")
    }

    @Test func endedHidesTheAgentUntilTheNextReport() {
        var reports = WheelhouseAgentStatusReports()
        reports.report(panelId: panel, state: "ended", waitingOn: nil, now: now)
        #expect(merge(seen: [seen()], reports: reports).isEmpty)
        reports.report(panelId: panel, state: "working", waitingOn: nil, now: now)
        #expect(merge(seen: [seen()], reports: reports).count == 1)
    }

    @Test func workingLapsesWhenNotRenewed() {
        var reports = WheelhouseAgentStatusReports()
        reports.report(panelId: panel, state: "working", waitingOn: nil, now: now)
        reports.settle(seen: [seen()], now: now)
        #expect(merge(seen: [seen()], reports: reports, at: now.addingTimeInterval(29 * 60)).first?.status == "working")
        #expect(merge(seen: [seen()], reports: reports, at: now.addingTimeInterval(31 * 60)).first?.status == "idle")
        reports.report(panelId: panel, state: "working", waitingOn: nil, now: now.addingTimeInterval(30 * 60))
        let renewed = merge(seen: [seen()], reports: reports, at: now.addingTimeInterval(31 * 60)).first
        #expect(renewed?.status == "working")
        #expect(renewed?.stateSince == now)
    }

    @Test func aWaitDoesNotLapse() {
        var reports = WheelhouseAgentStatusReports()
        reports.report(panelId: panel, state: "needs_input", waitingOn: "question", now: now)
        reports.settle(seen: [seen()], now: now)
        #expect(merge(seen: [seen()], reports: reports, at: now.addingTimeInterval(8 * 3600)).first?.status == "needs_input")
    }

    @Test func reportsSayWhatChanged() {
        var reports = WheelhouseAgentStatusReports()
        #expect(reports.report(panelId: panel, state: "working", waitingOn: nil, now: now)
            == .init(panelId: panel, from: nil, to: "working", waitingOn: nil))
        #expect(reports.report(panelId: panel, state: "working", waitingOn: nil, now: now) == nil)
        #expect(reports.report(panelId: panel, state: "needs_input", waitingOn: "plan", now: now)
            == .init(panelId: panel, from: "working", to: "needs_input", waitingOn: "plan"))
        #expect(reports.report(panelId: panel, state: "needs_input", waitingOn: "approval", now: now)?.waitingOn == "approval")
        #expect(reports.reports[panel]?.waitingOn == "approval")
    }

    @Test func badReportsAreRefused() {
        #expect(WheelhouseAgentStatusReports.problem(state: "busy", waitingOn: nil) != nil)
        #expect(WheelhouseAgentStatusReports.problem(state: "needs_input", waitingOn: "money") != nil)
        #expect(WheelhouseAgentStatusReports.problem(state: "working", waitingOn: "approval") != nil)
        #expect(WheelhouseAgentStatusReports.problem(state: "needs_input", waitingOn: "approval") == nil)
        #expect(WheelhouseAgentStatusReports.problem(state: "ended", waitingOn: nil) == nil)
        var reports = WheelhouseAgentStatusReports()
        #expect(reports.report(panelId: panel, state: "busy", waitingOn: nil, now: now) == nil)
        #expect(reports.reports.isEmpty)
    }
}
