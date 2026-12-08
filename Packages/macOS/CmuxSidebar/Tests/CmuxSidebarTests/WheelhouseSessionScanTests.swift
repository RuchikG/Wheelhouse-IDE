import Foundation
import Testing
@testable import CmuxSidebar

@Suite struct WheelhouseSessionScanTests {
    private let workspaceInA = UUID()
    private let workspaceInB = UUID()
    private let tabA = UUID()
    private let tabB = UUID()

    private func session(_ id: String) -> WheelhouseSessionObservation {
        WheelhouseSessionObservation(id: id, kind: "claude", name: "Claude", sessionId: id)
    }

    private func seen(_ panel: UUID, pid: Int) -> WheelhouseSeenAgent {
        WheelhouseSeenAgent(panelId: panel, pid: pid, startedAt: 1, program: "custom", kind: "custom", name: "Custom")
    }

    @Test func aSessionInAnotherWindowStaysRunningWhileThatWindowIsNotActive() {
        var history = WheelhouseSessionHistory()
        let both = WheelhouseSessionScan([
            .init(id: workspaceInA, project: "p", sessions: [session("a")], panels: ["a": tabA]),
            .init(id: workspaceInB, project: "q", sessions: [session("b")], panels: ["b": tabB]),
        ])
        _ = history.observe(both.live["q"] ?? [], now: 100, complete: both.isComplete("q"))

        // Window A is now the active one; window B and its session are still there.
        let later = WheelhouseSessionScan([
            .init(id: workspaceInA, project: "p", sessions: []),
            .init(id: workspaceInB, project: "q", sessions: [session("b")], panels: ["b": tabB]),
        ])
        _ = history.observe(later.live["q"] ?? [], now: 103, complete: later.isComplete("q"))
        #expect(history.records.map(\.id) == ["b"])
        #expect(history.records[0].endedAt == nil)
        #expect(later.panels["q"] == ["b": tabB])

        // Only a scan that leaves window B out ends it.
        let activeOnly = WheelhouseSessionScan([.init(id: workspaceInA, project: "p", sessions: [])])
        _ = history.observe(activeOnly.live["q"] ?? [], now: 106, complete: activeOnly.isComplete("q"))
        #expect(history.records[0].endedAt == 106)
    }

    @Test func aProjectInTwoWindowsHasTheSessionsOfBoth() {
        let scan = WheelhouseSessionScan([
            .init(id: workspaceInA, project: "p", sessions: [session("a")], panels: ["a": tabA]),
            .init(id: workspaceInB, project: "p", sessions: [session("b")], panels: ["b": tabB]),
        ])
        #expect(scan.live["p"]?.map(\.id) == ["a", "b"])
        #expect(scan.panels["p"] == ["a": tabA, "b": tabB])
        #expect(scan.isComplete("p"))
    }

    @Test func aSessionFoundTwiceKeepsTheFirstSightingAndItsTab() {
        var first = session("a")
        first.title = "first"
        var second = session("a")
        second.title = "second"
        let scan = WheelhouseSessionScan([
            .init(id: workspaceInA, project: "p", sessions: [first], panels: ["a": tabA]),
            .init(id: workspaceInB, project: "p", sessions: [second], panels: ["a": tabB]),
        ])
        #expect(scan.live["p"]?.map(\.title) == ["first"])
        #expect(scan.panels["p"] == ["a": tabA])
    }

    @Test func aWorkspaceListedTwiceIsTakenOnce() {
        let scan = WheelhouseSessionScan([
            .init(id: workspaceInA, project: "p", sessions: [session("a")], seen: [seen(tabA, pid: 7)]),
            .init(id: workspaceInA, project: "p", sessions: [session("x")], isComplete: false),
        ])
        #expect(scan.live["p"]?.map(\.id) == ["a"])
        #expect(scan.isComplete("p"))
        #expect(scan.seen[workspaceInA]?.map(\.pid) == [7])
    }

    @Test func harnessAgentsOfEveryWindowAreKeptPerWorkspace() {
        let scan = WheelhouseSessionScan([
            .init(id: workspaceInA, project: "p", sessions: [], seen: [seen(tabA, pid: 7)]),
            .init(id: workspaceInB, project: "q", sessions: [], seen: [seen(tabB, pid: 8)]),
            .init(id: UUID(), project: "r", sessions: []),
        ])
        #expect(scan.seen.count == 2)
        #expect(scan.seen[workspaceInA]?.map(\.pid) == [7])
        #expect(scan.seen[workspaceInB]?.map(\.pid) == [8])
    }

    @Test func oneWorkspaceThatCannotTellKeepsTheWholeProjectRunning() {
        var history = WheelhouseSessionHistory()
        _ = history.observe([session("a"), session("b")], now: 100)
        let scan = WheelhouseSessionScan([
            .init(id: workspaceInA, project: "p", sessions: [session("a")]),
            .init(id: workspaceInB, project: "p", sessions: [], isComplete: false),
        ])
        #expect(!scan.isComplete("p"))
        _ = history.observe(scan.live["p"] ?? [], now: 103, complete: scan.isComplete("p"))
        #expect(history.records.allSatisfy { $0.endedAt == nil })
    }
}
