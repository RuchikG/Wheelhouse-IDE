public import Foundation

/// One look at the project workspaces of every window, merged per project for the session
/// history and per workspace for the harness rows. A project's workspaces can be in several
/// windows, and any window can be the active one, so a scan that left one out would end the
/// sessions running there and drop its rows.
public struct WheelhouseSessionScan: Sendable {
    /// What was found in one workspace.
    public struct Found: Sendable {
        public var id: UUID
        /// The project file's name without its extension.
        public var project: String
        public var sessions: [WheelhouseSessionObservation]
        /// False while a session that is not listed may still be running there.
        public var isComplete: Bool
        /// The tab each session runs in, by the observation's id.
        public var panels: [String: UUID]
        public var seen: [WheelhouseSeenAgent]

        public init(
            id: UUID, project: String, sessions: [WheelhouseSessionObservation], isComplete: Bool = true,
            panels: [String: UUID] = [:], seen: [WheelhouseSeenAgent] = []
        ) {
            self.id = id
            self.project = project
            self.sessions = sessions
            self.isComplete = isComplete
            self.panels = panels
            self.seen = seen
        }
    }

    /// The sessions running in each project, each once.
    public private(set) var live: [String: [WheelhouseSessionObservation]] = [:]
    /// The tab each running session of a project is in.
    public private(set) var panels: [String: [String: UUID]] = [:]
    /// The harness agents seen in each workspace.
    public private(set) var seen: [UUID: [WheelhouseSeenAgent]] = [:]
    /// Projects where a workspace cannot tell yet which of its sessions are gone.
    public private(set) var unsettled: Set<String> = []

    /// `workspaces` in the order the windows are taken, the active one first: a session found
    /// in two workspaces keeps the first sighting and its tab.
    public init(_ workspaces: [Found]) {
        var scanned: Set<UUID> = []
        for workspace in workspaces where scanned.insert(workspace.id).inserted {
            var listed = Set((live[workspace.project] ?? []).map(\.id))
            for session in workspace.sessions where listed.insert(session.id).inserted {
                live[workspace.project, default: []].append(session)
            }
            panels[workspace.project, default: [:]].merge(workspace.panels) { first, _ in first }
            if !workspace.seen.isEmpty { seen[workspace.id] = workspace.seen }
            if !workspace.isComplete { unsettled.insert(workspace.project) }
        }
    }

    /// Whether the scan knows every session of the project that runs, so the history may end
    /// the ones it did not find.
    public func isComplete(_ project: String) -> Bool {
        !unsettled.contains(project)
    }
}
