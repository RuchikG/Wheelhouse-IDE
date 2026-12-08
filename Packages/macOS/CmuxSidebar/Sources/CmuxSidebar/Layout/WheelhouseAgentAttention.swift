public import Foundation

/// Why an agent waits on the user: `agents[j].waitingOn` in the sidebars, `waiting_on` elsewhere.
public enum WheelhouseWaitingOn: String, Sendable, Equatable, CaseIterable {
    case approval
    case question
    case plan

    /// The reason the hook event that made an agent wait gives, or `nil` for one that does not
    /// say, such as a notification.
    public init?(hookEvent: String, toolName: String?) {
        switch hookEvent {
        case "AskUserQuestion":
            self = .question
        case "ExitPlanMode":
            self = .plan
        case "PermissionRequest":
            switch toolName {
            case "AskUserQuestion": self = .question
            case "ExitPlanMode": self = .plan
            default: self = .approval
            }
        default:
            return nil
        }
    }
}

/// What the sidebars show of an agent beyond its state: why it waits, and whether it finished a
/// turn the user has not looked at since. Hook events that change a session's state are noted
/// here; the agent list is annotated when the sidebars' data is built.
///
/// A finished turn stays unseen through the wait a later notification without a reason starts,
/// such as an idle reminder that a hook payload without a notification type cannot tell apart.
public struct WheelhouseAgentAttention: Sendable {
    private struct Wait: Sendable {
        let since: Date
        let on: WheelhouseWaitingOn
    }

    private var waits: [String: Wait] = [:]
    private var finished: [String: Date] = [:]
    private let capacity: Int

    public init(capacity: Int = 256) {
        self.capacity = capacity
    }

    /// Notes a state change a hook event made. States are the sidebars' status names; `since` is
    /// when the current needs-input state began.
    public mutating func note(
        sessionId: String,
        from: String?,
        to: String,
        since: Date?,
        hookEvent: String,
        toolName: String?,
        at: Date
    ) {
        note(sessionId: sessionId, from: from, to: to, since: since,
             waitingOn: WheelhouseWaitingOn(hookEvent: hookEvent, toolName: toolName), at: at)
    }

    /// Notes a state change whose reason to wait, if any, is already known.
    public mutating func note(
        sessionId: String,
        from: String?,
        to: String,
        since: Date?,
        waitingOn reason: WheelhouseWaitingOn?,
        at: Date
    ) {
        if to == "needs_input", let since {
            if let reason {
                waits[sessionId] = Wait(since: since, on: reason)
                waits = Self.trimmed(waits, to: capacity) { $0.since }
            } else if waits[sessionId]?.since != since {
                // A plain notification keeps the reason of the wait it joins, and gives none to a new one.
                waits[sessionId] = nil
            }
        } else {
            waits[sessionId] = nil
        }
        switch to {
        case "idle":
            // Claude Code sends no hook between an answered approval and the end of the turn.
            if from == "working" || from == "needs_input" {
                finished[sessionId] = at
                finished = Self.trimmed(finished, to: capacity) { $0 }
            } else if from == nil {
                finished[sessionId] = nil
            }
        case "needs_input" where reason == nil:
            break
        default:
            finished[sessionId] = nil
        }
    }

    /// `agents` with `waitingOn` and `unseen` filled in. A reason applies only to the wait it was
    /// given for, so one left from an earlier wait never shows. `key` names the entry an agent's
    /// changes were noted under. `isLookedAt` tells whether the user is looking at an agent's tab
    /// now; a finished agent looked at once is seen.
    public mutating func annotating(
        _ agents: [CustomSidebarAgentSnapshot],
        key: (CustomSidebarAgentSnapshot) -> String = { $0.sessionId },
        isLookedAt: (CustomSidebarAgentSnapshot) -> Bool
    ) -> [CustomSidebarAgentSnapshot] {
        agents.map { agent in
            var agent = agent
            let id = key(agent)
            if agent.status == "needs_input", let wait = waits[id], wait.since == agent.stateSince {
                agent.waitingOn = wait.on.rawValue
            }
            let finishable = agent.status == "idle" || (agent.status == "needs_input" && agent.waitingOn == nil)
            if finishable, finished[id] != nil, agent.panelId != nil {
                if isLookedAt(agent) {
                    finished[id] = nil
                } else {
                    agent.unseen = true
                }
            }
            return agent
        }
    }

    /// Keeps the newest `capacity` entries, so sessions that are gone do not pile up.
    private static func trimmed<Value>(
        _ entries: [String: Value], to capacity: Int, by date: (Value) -> Date
    ) -> [String: Value] {
        guard entries.count > capacity else { return entries }
        let kept = entries.sorted { date($0.value) > date($1.value) }.prefix(capacity)
        return Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
    }
}
