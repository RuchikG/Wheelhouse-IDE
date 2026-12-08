import CmuxSwiftRender
import Foundation
import Testing
@testable import CmuxSidebar

@Suite struct WheelhouseAgentAttentionTests {
    private let start = Date(timeIntervalSince1970: 1_000)
    private let panel = UUID()

    private func agent(
        _ status: String, since: Date? = nil, id: String = "s1", hasTab: Bool = true
    ) -> CustomSidebarAgentSnapshot {
        CustomSidebarAgentSnapshot(
            sessionId: id, kind: "claude", name: "Claude", status: status, stateSince: since,
            lastActivityAt: start, title: nil, panelId: hasTab ? panel : nil, surfaceId: nil,
            workingDirectory: nil, transcriptPath: nil, pid: nil)
    }

    private func annotate(
        _ attention: inout WheelhouseAgentAttention, _ agent: CustomSidebarAgentSnapshot, lookedAt: Bool = false
    ) -> CustomSidebarAgentSnapshot? {
        attention.annotating([agent]) { _ in lookedAt }.first
    }

    @Test func eachHookEventGivesItsReason() {
        #expect(WheelhouseWaitingOn(hookEvent: "PermissionRequest", toolName: "Bash") == .approval)
        #expect(WheelhouseWaitingOn(hookEvent: "PermissionRequest", toolName: nil) == .approval)
        #expect(WheelhouseWaitingOn(hookEvent: "AskUserQuestion", toolName: nil) == .question)
        #expect(WheelhouseWaitingOn(hookEvent: "ExitPlanMode", toolName: nil) == .plan)
        #expect(WheelhouseWaitingOn(hookEvent: "PermissionRequest", toolName: "AskUserQuestion") == .question)
        #expect(WheelhouseWaitingOn(hookEvent: "PermissionRequest", toolName: "ExitPlanMode") == .plan)
        #expect(WheelhouseWaitingOn(hookEvent: "Notification", toolName: nil) == nil)
        #expect(WheelhouseWaitingOn(hookEvent: "Stop", toolName: nil) == nil)
    }

    @Test func aWaitShowsTheReasonItWasGiven() {
        var attention = WheelhouseAgentAttention()
        attention.note(sessionId: "s1", from: "working", to: "needs_input", since: start,
                       hookEvent: "PermissionRequest", toolName: "Bash", at: start)
        #expect(annotate(&attention, agent("needs_input", since: start))?.waitingOn == "approval")
        #expect(annotate(&attention, agent("needs_input", since: start, id: "s2"))?.waitingOn == nil)
    }

    @Test func aNotificationDuringAWaitKeepsItsReason() {
        var attention = WheelhouseAgentAttention()
        attention.note(sessionId: "s1", from: "working", to: "needs_input", since: start,
                       hookEvent: "ExitPlanMode", toolName: nil, at: start)
        attention.note(sessionId: "s1", from: "needs_input", to: "needs_input", since: start,
                       hookEvent: "Notification", toolName: nil, at: start.addingTimeInterval(5))
        #expect(annotate(&attention, agent("needs_input", since: start))?.waitingOn == "plan")
    }

    @Test func aWaitStartedByANotificationHasNoReason() {
        var attention = WheelhouseAgentAttention()
        attention.note(sessionId: "s1", from: "working", to: "needs_input", since: start,
                       hookEvent: "AskUserQuestion", toolName: nil, at: start)
        attention.note(sessionId: "s1", from: "needs_input", to: "working", since: nil,
                       hookEvent: "PostToolUse", toolName: nil, at: start.addingTimeInterval(10))
        let later = start.addingTimeInterval(20)
        attention.note(sessionId: "s1", from: "working", to: "needs_input", since: later,
                       hookEvent: "Notification", toolName: nil, at: later)
        #expect(annotate(&attention, agent("needs_input", since: later))?.waitingOn == nil)
    }

    @Test func aReasonGoesWithTheWait() {
        var attention = WheelhouseAgentAttention()
        attention.note(sessionId: "s1", from: "working", to: "needs_input", since: start,
                       hookEvent: "PermissionRequest", toolName: "Edit", at: start)
        // The state moved on without a hook event this table saw, then came back to a new wait.
        #expect(annotate(&attention, agent("working", since: start))?.waitingOn == nil)
        let later = start.addingTimeInterval(30)
        #expect(annotate(&attention, agent("needs_input", since: later))?.waitingOn == nil)
    }

    @Test func aStateReportedWithItsReasonShowsIt() {
        var attention = WheelhouseAgentAttention()
        attention.note(sessionId: "s1", from: "working", to: "needs_input", since: start, waitingOn: .question, at: start)
        #expect(annotate(&attention, agent("needs_input", since: start))?.waitingOn == "question")
        attention.note(sessionId: "s1", from: "needs_input", to: "working", since: nil, waitingOn: nil, at: start)
        #expect(annotate(&attention, agent("needs_input", since: start))?.waitingOn == nil)
    }

    @Test func aFinishedTurnIsUnseenUntilItsTabIsLookedAt() {
        var attention = WheelhouseAgentAttention()
        attention.note(sessionId: "s1", from: "working", to: "idle", since: nil,
                       hookEvent: "Stop", toolName: nil, at: start)
        #expect(annotate(&attention, agent("idle"))?.unseen == true)
        #expect(annotate(&attention, agent("idle"))?.unseen == true)
        #expect(annotate(&attention, agent("idle"), lookedAt: true)?.unseen == false)
        #expect(annotate(&attention, agent("idle"))?.unseen == false)
    }

    @Test func onlyATurnThatRanIsFinished() {
        var attention = WheelhouseAgentAttention()
        attention.note(sessionId: "s1", from: nil, to: "idle", since: nil,
                       hookEvent: "SessionStart", toolName: nil, at: start)
        #expect(annotate(&attention, agent("idle"))?.unseen == false)
    }

    @Test func aTurnThatWaitedForApprovalIsFinished() {
        var attention = WheelhouseAgentAttention()
        attention.note(sessionId: "s1", from: "working", to: "needs_input", since: start,
                       hookEvent: "PermissionRequest", toolName: "Bash", at: start)
        attention.note(sessionId: "s1", from: "needs_input", to: "idle", since: nil,
                       hookEvent: "Stop", toolName: nil, at: start.addingTimeInterval(5))
        #expect(annotate(&attention, agent("idle"))?.unseen == true)
    }

    @Test func theNextTurnClearsUnseen() {
        var attention = WheelhouseAgentAttention()
        attention.note(sessionId: "s1", from: "working", to: "idle", since: nil,
                       hookEvent: "Stop", toolName: nil, at: start)
        attention.note(sessionId: "s1", from: "idle", to: "working", since: start,
                       hookEvent: "UserPromptSubmit", toolName: nil, at: start.addingTimeInterval(1))
        #expect(annotate(&attention, agent("working", since: start))?.unseen == false)
        attention.note(sessionId: "s1", from: "working", to: "idle", since: nil,
                       hookEvent: "Stop", toolName: nil, at: start.addingTimeInterval(2))
        attention.note(sessionId: "s1", from: "idle", to: "ended", since: nil,
                       hookEvent: "SessionEnd", toolName: nil, at: start.addingTimeInterval(3))
        #expect(annotate(&attention, agent("idle"))?.unseen == false)
    }

    @Test func theIdleReminderLeavesAFinishedTurnUnseen() {
        var attention = WheelhouseAgentAttention()
        attention.note(sessionId: "s1", from: "working", to: "idle", since: nil,
                       hookEvent: "Stop", toolName: nil, at: start)
        let nag = start.addingTimeInterval(60)
        attention.note(sessionId: "s1", from: "idle", to: "needs_input", since: nag,
                       hookEvent: "Notification", toolName: nil, at: nag)
        let waiting = annotate(&attention, agent("needs_input", since: nag))
        #expect(waiting?.unseen == true)
        #expect(waiting?.waitingOn == nil)
        #expect(annotate(&attention, agent("needs_input", since: nag), lookedAt: true)?.unseen == false)
        #expect(annotate(&attention, agent("needs_input", since: nag))?.unseen == false)
    }

    @Test func aReminderThatKeepsTheStateLeavesAFinishedTurnUnseen() {
        var attention = WheelhouseAgentAttention()
        attention.note(sessionId: "s1", from: "working", to: "idle", since: nil,
                       hookEvent: "Stop", toolName: nil, at: start)
        attention.note(sessionId: "s1", from: "idle", to: "idle", since: nil,
                       hookEvent: "Notification", toolName: nil, at: start.addingTimeInterval(60))
        #expect(annotate(&attention, agent("idle"))?.unseen == true)
    }

    @Test func aWaitWithAReasonIsNotAFinishedTurn() {
        var attention = WheelhouseAgentAttention()
        attention.note(sessionId: "s1", from: "working", to: "idle", since: nil,
                       hookEvent: "Stop", toolName: nil, at: start)
        let asked = start.addingTimeInterval(5)
        attention.note(sessionId: "s1", from: "idle", to: "needs_input", since: asked,
                       hookEvent: "PermissionRequest", toolName: "Bash", at: asked)
        let waiting = annotate(&attention, agent("needs_input", since: asked))
        #expect(waiting?.waitingOn == "approval")
        #expect(waiting?.unseen == false)
    }

    @Test func aReportedTurnFinishesOnlyFromAReportedWorkingState() {
        var attention = WheelhouseAgentAttention()
        let report = "report:\(panel.uuidString)"
        let harnessRow = agent("idle", id: "harness:\(panel.uuidString):42")
        let byReport: (CustomSidebarAgentSnapshot) -> String = { _ in report }
        // Idle because nothing was reported, or as the first report: not a finished turn.
        #expect(attention.annotating([harnessRow], key: byReport) { _ in false }.first?.unseen == false)
        attention.note(sessionId: report, from: nil, to: "idle", since: nil, waitingOn: nil, at: start)
        #expect(attention.annotating([harnessRow], key: byReport) { _ in false }.first?.unseen == false)
        attention.note(sessionId: report, from: "idle", to: "working", since: nil, waitingOn: nil, at: start)
        attention.note(sessionId: report, from: "working", to: "idle", since: nil, waitingOn: nil, at: start)
        #expect(attention.annotating([harnessRow], key: byReport) { _ in false }.first?.unseen == true)
        #expect(annotate(&attention, harnessRow)?.unseen == false)
    }

    @Test func aNewAgentsFirstReportForgetsTheLastOnesTurn() {
        var attention = WheelhouseAgentAttention()
        attention.note(sessionId: "r", from: "working", to: "idle", since: nil, waitingOn: nil, at: start)
        attention.note(sessionId: "r", from: nil, to: "idle", since: nil, waitingOn: nil, at: start)
        #expect(attention.annotating([agent("idle")], key: { _ in "r" }) { _ in false }.first?.unseen == false)
    }

    @Test func unseenNeedsAnIdleAgentWithATab() {
        var attention = WheelhouseAgentAttention()
        attention.note(sessionId: "s1", from: "working", to: "idle", since: nil,
                       hookEvent: "Stop", toolName: nil, at: start)
        // The record went on to end by another way than a hook event.
        #expect(annotate(&attention, agent("ended"))?.unseen == false)
        #expect(annotate(&attention, agent("idle", hasTab: false))?.unseen == false)
        #expect(annotate(&attention, agent("idle"))?.unseen == true)
    }

    @Test func oldEntriesAreDropped() {
        var attention = WheelhouseAgentAttention(capacity: 2)
        for i in 0..<3 {
            attention.note(sessionId: "s\(i)", from: "working", to: "idle", since: nil,
                           hookEvent: "Stop", toolName: nil, at: start.addingTimeInterval(Double(i)))
        }
        let shown = attention.annotating((0..<3).map { agent("idle", id: "s\($0)") }) { _ in false }
        #expect(shown.map(\.unseen) == [false, true, true])
    }

    @Test func theSidebarDataCarriesTheFieldsOnlyWhenSet() {
        let builder = CustomSidebarDataContextBuilder()
        var waiting = agent("needs_input", since: start)
        #expect(builder.agentValue(waiting).member("waitingOn") == nil)
        #expect(builder.agentValue(waiting).member("unseen") == nil)
        waiting.waitingOn = "question"
        #expect(builder.agentValue(waiting).member("waitingOn") == .string("question"))
        var finished = agent("idle")
        finished.unseen = true
        #expect(builder.agentValue(finished).member("unseen") == .bool(true))
    }
}
