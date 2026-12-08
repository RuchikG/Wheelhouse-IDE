import Foundation
import Testing
@testable import CmuxSidebar

@Suite struct WheelhouseEventRulesTests {
    private let workspace = UUID()
    private let surface = UUID()
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func agent(_ state: String, id: String = "s1", project: String? = "refunds", waitingOn: String? = nil)
        -> WheelhouseAgentSighting {
        WheelhouseAgentSighting(
            sessionId: id, kind: "claude", workspaceId: workspace, surfaceId: surface, project: project, state: state,
            waitingOn: waitingOn)
    }

    private func rule(_ when: WheelhouseEventRule.When, after: TimeInterval = 0, project: String = "", index: Int = 1)
        -> WheelhouseEventRule {
        WheelhouseEventRule(
            project: project, source: project.isEmpty ? "config.yaml" : "projects/\(project).yaml", index: index,
            when: when, after: after, run: "echo \(when.rawValue)")
    }

    private func tracker(_ rules: [WheelhouseEventRule]) -> WheelhouseAgentEventTracker {
        var tracker = WheelhouseAgentEventTracker()
        tracker.setRules(rules)
        return tracker
    }

    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    @Test func theStateAnAgentIsInWhenFirstSeenFiresNothing() {
        var tracker = tracker([rule(.waiting), rule(.finished)])
        let first = tracker.observe([agent("needs_input")], now: at(0))
        #expect(first.changes.isEmpty && first.runs.isEmpty)
        #expect(tracker.observe([agent("needs_input")], now: at(60)).runs.isEmpty)
    }

    @Test func waitingFiresOnceAfterItSettles() {
        var tracker = tracker([rule(.waiting)])
        _ = tracker.observe([agent("working")], now: at(0))
        let entered = tracker.observe([agent("needs_input", waitingOn: "approval")], now: at(1))
        #expect(entered.changes.map(\.to) == ["needs_input"])
        #expect(entered.runs.isEmpty)
        #expect(tracker.observe([agent("needs_input")], now: at(2)).runs.isEmpty)
        let due = tracker.observe([agent("needs_input", waitingOn: "approval")], now: at(3))
        #expect(due.runs.map(\.rule.when) == [.waiting])
        #expect(due.runs.first?.environment["WHEELHOUSE_WAITING_ON"] == "approval")
        #expect(tracker.observe([agent("needs_input")], now: at(30)).runs.isEmpty)
    }

    @Test func anApprovalAnsweredQuicklyFiresNothing() {
        var tracker = tracker([rule(.waiting)])
        _ = tracker.observe([agent("working")], now: at(0))
        _ = tracker.observe([agent("needs_input")], now: at(1))
        let answered = tracker.observe([agent("working")], now: at(2))
        #expect(answered.changes.map(\.to) == ["working"])
        #expect(tracker.observe([agent("working")], now: at(10)).runs.isEmpty)
    }

    @Test func afterWaitsForAnUnansweredAgent() {
        var tracker = tracker([rule(.waiting, after: 60)])
        _ = tracker.observe([agent("working")], now: at(0))
        _ = tracker.observe([agent("needs_input")], now: at(1))
        #expect(tracker.observe([agent("needs_input")], now: at(60)).runs.isEmpty)
        #expect(tracker.observe([agent("needs_input")], now: at(61)).runs.count == 1)

        _ = tracker.observe([agent("working")], now: at(62))
        _ = tracker.observe([agent("needs_input")], now: at(63))
        _ = tracker.observe([agent("working")], now: at(100))
        #expect(tracker.observe([agent("working")], now: at(200)).runs.isEmpty)
    }

    @Test func aMomentOfIdleBetweenStepsIsNotFinished() {
        var tracker = tracker([rule(.finished)])
        _ = tracker.observe([agent("working")], now: at(0))
        let flicker = tracker.observe([agent("idle")], now: at(1))
        #expect(flicker.changes.map { "\($0.from)>\($0.to)" } == ["working>idle"])
        _ = tracker.observe([agent("working")], now: at(3))
        #expect(tracker.observe([agent("working")], now: at(20)).runs.isEmpty)

        _ = tracker.observe([agent("idle")], now: at(21))
        #expect(tracker.observe([agent("idle")], now: at(25)).runs.isEmpty)
        let done = tracker.observe([agent("idle")], now: at(26))
        #expect(done.runs.map(\.rule.when) == [.finished])
        #expect(done.runs.first?.environment["WHEELHOUSE_EVENT"] == "finished")
        #expect(tracker.observe([agent("idle")], now: at(90)).runs.isEmpty)
    }

    @Test func idleAfterAnAnsweredWaitIsFinished() {
        var tracker = tracker([rule(.finished)])
        _ = tracker.observe([agent("working")], now: at(0))
        _ = tracker.observe([agent("needs_input", waitingOn: "approval")], now: at(1))
        _ = tracker.observe([agent("idle")], now: at(10))
        #expect(tracker.observe([agent("idle")], now: at(14)).runs.isEmpty)
        #expect(tracker.observe([agent("idle")], now: at(15)).runs.map(\.rule.when) == [.finished])
    }

    @Test func theReminderAfterAFinishedTurnIsNotAWait() {
        var tracker = tracker([rule(.waiting), rule(.finished)])
        _ = tracker.observe([agent("working")], now: at(0))
        _ = tracker.observe([agent("idle")], now: at(1))
        #expect(tracker.observe([agent("idle")], now: at(6)).runs.map(\.rule.when) == [.finished])
        let reminder = tracker.observe([agent("needs_input")], now: at(60))
        #expect(reminder.changes.map { "\($0.from)>\($0.to)" } == ["idle>needs_input"])
        #expect(tracker.observe([agent("needs_input")], now: at(120)).runs.isEmpty)
        _ = tracker.observe([agent("idle")], now: at(121))
        #expect(tracker.observe([agent("idle")], now: at(200)).runs.isEmpty)
    }

    @Test func anIdleAgentAskingWithAReasonIsAWait() {
        var tracker = tracker([rule(.waiting)])
        _ = tracker.observe([agent("idle")], now: at(0))
        _ = tracker.observe([agent("needs_input", waitingOn: "question")], now: at(1))
        let runs = tracker.observe([agent("needs_input", waitingOn: "question")], now: at(3)).runs
        #expect(runs.map(\.rule.when) == [.waiting])
        #expect(runs.first?.environment["WHEELHOUSE_WAITING_ON"] == "question")
    }

    @Test func theReminderNeitherCancelsNorRepeatsFinished() {
        var tracker = tracker([rule(.finished, after: 120)])
        _ = tracker.observe([agent("working")], now: at(0))
        _ = tracker.observe([agent("idle")], now: at(1))
        _ = tracker.observe([agent("needs_input")], now: at(61))
        #expect(tracker.observe([agent("needs_input")], now: at(120)).runs.isEmpty)
        #expect(tracker.observe([agent("needs_input")], now: at(121)).runs.map(\.rule.when) == [.finished])
        _ = tracker.observe([agent("idle")], now: at(130))
        _ = tracker.observe([agent("needs_input")], now: at(190))
        #expect(tracker.observe([agent("needs_input")], now: at(400)).runs.isEmpty)
    }

    @Test func workingAgainAfterTheReminderCancelsAPendingFinished() {
        var tracker = tracker([rule(.finished, after: 120), rule(.waiting)])
        _ = tracker.observe([agent("working")], now: at(0))
        _ = tracker.observe([agent("idle")], now: at(1))
        _ = tracker.observe([agent("needs_input")], now: at(61))
        _ = tracker.observe([agent("working")], now: at(70))
        #expect(tracker.observe([agent("working")], now: at(300)).runs.isEmpty)
        _ = tracker.observe([agent("needs_input")], now: at(301))
        #expect(tracker.observe([agent("needs_input")], now: at(303)).runs.map(\.rule.when) == [.waiting])
    }

    @Test func endedFiresWhenTheSessionEndsOrLeavesTheList() {
        var tracker = tracker([rule(.ended)])
        _ = tracker.observe([agent("idle"), agent("working", id: "s2")], now: at(0))
        let ended = tracker.observe([agent("ended"), agent("working", id: "s2")], now: at(1))
        #expect(ended.runs.map(\.agent.sessionId) == ["s1"])

        #expect(tracker.observe([agent("ended")], now: at(2)).changes.isEmpty)
        #expect(tracker.observe([agent("ended")], now: at(6)).changes.isEmpty)
        let gone = tracker.observe([agent("ended")], now: at(7))
        #expect(gone.changes.map { "\($0.agent.sessionId):\($0.from)>\($0.to)" } == ["s2:working>ended"])
        #expect(gone.runs.map(\.agent.sessionId) == ["s2"])
        #expect(tracker.observe([], now: at(30)).changes.isEmpty)
    }

    @Test func agentsOfAnUncertainWorkspaceAreNotTakenForEnded() {
        var tracker = tracker([rule(.ended)])
        _ = tracker.observe([agent("working")], now: at(0))
        #expect(tracker.observe([], uncertain: [workspace], now: at(1)).changes.isEmpty)
        #expect(tracker.observe([], uncertain: [workspace], now: at(60)).changes.isEmpty)
        let back = tracker.observe([agent("idle")], now: at(61))
        #expect(back.changes.map(\.to) == ["idle"])
    }

    @Test func aRuleAddedLaterDoesNotFireForTheCurrentState() {
        var tracker = tracker([])
        _ = tracker.observe([agent("working")], now: at(0))
        _ = tracker.observe([agent("needs_input")], now: at(1))
        tracker.setRules([rule(.waiting)])
        #expect(tracker.observe([agent("needs_input")], now: at(10)).runs.isEmpty)

        _ = tracker.observe([agent("working")], now: at(11))
        _ = tracker.observe([agent("needs_input")], now: at(12))
        #expect(tracker.observe([agent("needs_input")], now: at(14)).runs.count == 1)
    }

    @Test func reloadingTheSameRulesKeepsWhatIsDue() {
        var tracker = tracker([rule(.waiting, after: 30)])
        _ = tracker.observe([agent("working")], now: at(0))
        _ = tracker.observe([agent("needs_input")], now: at(1))
        tracker.setRules([rule(.waiting, after: 30)])
        #expect(tracker.observe([agent("needs_input")], now: at(31)).runs.count == 1)
    }

    @Test func nothingFiresWhileQuiet() {
        var tracker = WheelhouseAgentEventTracker(quietUntil: at(20))
        tracker.setRules([rule(.waiting), rule(.ended)])
        _ = tracker.observe([agent("working")], now: at(0))
        let quiet = tracker.observe([agent("needs_input")], now: at(1))
        #expect(quiet.changes.isEmpty)
        #expect(tracker.observe([agent("needs_input")], now: at(25)).runs.isEmpty)
        let later = tracker.observe([agent("working")], now: at(26))
        #expect(later.changes.map(\.to) == ["working"])
    }

    @Test func aProjectsRulesAddToThoseOfEveryProject() {
        var tracker = tracker([
            rule(.waiting), rule(.waiting, project: "refunds"), rule(.waiting, project: "other"),
        ])
        let agents = [agent("working"), agent("working", id: "s2", project: nil), agent("working", id: "s3", project: "x")]
        _ = tracker.observe(agents, now: at(0))
        _ = tracker.observe(agents.map { var a = $0; a.state = "needs_input"; return a }, now: at(1))
        let runs = tracker.observe(agents.map { var a = $0; a.state = "needs_input"; return a }, now: at(5)).runs
        #expect(runs.map { "\($0.agent.sessionId):\($0.rule.source)" } == [
            "s1:config.yaml", "s1:projects/refunds.yaml", "s3:config.yaml",
        ])
    }

    @Test func pendingSessionsAreSkipped() {
        var tracker = tracker([])
        _ = tracker.observe([agent("working", id: "pending-1")], now: at(0))
        #expect(tracker.observe([agent("idle", id: "pending-1")], now: at(1)).changes.isEmpty)
    }

    @Test func thePayloadCarriesIdsAndStatesOnly() {
        let change = WheelhouseAgentStateChange(agent: agent("needs_input", waitingOn: "plan"), from: "working", to: "needs_input")
        #expect(change.payload == [
            "workspace_id": workspace.uuidString, "surface_id": surface.uuidString, "session_id": "s1",
            "kind": "claude", "from": "working", "to": "needs_input", "waiting_on": "plan", "project": "refunds",
        ])
        let bare = WheelhouseAgentStateChange(
            agent: WheelhouseAgentSighting(
                sessionId: "s1", kind: "codex", workspaceId: workspace, surfaceId: nil, project: nil, state: "idle"),
            from: "working", to: "idle")
        #expect(Set(bare.payload.keys) == ["workspace_id", "session_id", "kind", "from", "to"])
    }

    @Test func theEnvironmentHasEveryVariableEvenWhenUnknown() {
        let run = WheelhouseEventRuleRun(
            rule: rule(.finished),
            agent: WheelhouseAgentSighting(
                sessionId: "s1", kind: "codex", workspaceId: workspace, surfaceId: nil, project: "refunds", state: "idle"))
        #expect(run.environment == [
            "WHEELHOUSE_EVENT": "finished", "WHEELHOUSE_PROJECT": "refunds", "WHEELHOUSE_AGENT_KIND": "codex",
            "WHEELHOUSE_SESSION_ID": "s1", "WHEELHOUSE_SURFACE_ID": "", "WHEELHOUSE_WAITING_ON": "",
        ])
    }

    @Test func parsesTheListProjPrints() throws {
        let json = Data("""
        {"rules":[{"project":"","source":"config.yaml","index":1,"when":"waiting","after":60,"run":"say hi"},
                  {"project":"refunds","source":"projects/refunds.yaml","index":1,"when":"someday","after":0,"run":"x"},
                  {"project":"refunds","source":"projects/refunds.yaml","index":2,"when":"ended","after":0,"run":"y"}],
         "errors":["projects/refunds.yaml: on: rule 3: run is required"]}
        """.utf8)
        let list = try #require(WheelhouseEventRuleList.parse(json))
        #expect(list.rules == [
            WheelhouseEventRule(project: "", source: "config.yaml", index: 1, when: .waiting, after: 60, run: "say hi"),
            WheelhouseEventRule(project: "refunds", source: "projects/refunds.yaml", index: 2, when: .ended, run: "y"),
        ])
        #expect(list.errors == ["projects/refunds.yaml: on: rule 3: run is required"])
        #expect(WheelhouseEventRuleList.parse(Data("proj: no projects/ directory".utf8)) == nil)
    }
}
