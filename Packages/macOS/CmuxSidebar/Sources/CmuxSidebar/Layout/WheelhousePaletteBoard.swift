import Foundation

/// What the command palette needs to know about the project board and the selected workspace
/// to offer the Wheelhouse entries that apply.
///
/// ```swift
/// let board = WheelhousePaletteBoard(
///     canRunProj: true,
///     projects: [.init(name: "Checkout", slug: "checkout", lane: "Dev", isOpen: true)],
///     lanes: [.init(key: "dev", title: "Dev"), .init(key: "review", title: "Review & Test")],
///     selection: nil,
///     agentsPanel: .unavailable)
/// let entries = board.entries()
/// ```
public struct WheelhousePaletteBoard: Equatable, Sendable {
    /// A project on the board.
    public struct Project: Equatable, Sendable {
        /// The name on its card, which is also its workspace's title.
        public var name: String
        /// Its project file's name without the extension; what `proj` calls it.
        public var slug: String
        /// The title of the lane its workspace is in; nil when it is in none or closed.
        public var lane: String?
        /// Whether it has a workspace in this window.
        public var isOpen: Bool

        /// Creates a project.
        public init(name: String, slug: String, lane: String?, isOpen: Bool) {
            self.name = name
            self.slug = slug
            self.lane = lane
            self.isOpen = isOpen
        }
    }

    /// A lane a project can be moved to.
    public struct Lane: Equatable, Sendable {
        /// The name `proj` writes into a project file.
        public var key: String
        /// The name of the lane's workspace group.
        public var title: String

        /// Creates a lane.
        public init(key: String, title: String) {
            self.key = key
            self.title = title
        }
    }

    /// The selected workspace, when it is a project's.
    public struct Selection: Equatable, Sendable {
        /// The project's slug.
        public var slug: String
        /// The title of the lane its workspace is in; nil when it is in none.
        public var lane: String?
        /// Whether its project agent runs in one of its tabs.
        public var projectAgentRunning: Bool
        /// The name of the harness its agents start on; nil when none can start them, or when
        /// its host cannot be reached yet.
        public var harness: String?

        /// Creates a selection.
        public init(slug: String, lane: String?, projectAgentRunning: Bool, harness: String?) {
            self.slug = slug
            self.lane = lane
            self.projectAgentRunning = projectAgentRunning
            self.harness = harness
        }
    }

    /// Where the Agents panel is for the selected project.
    public enum AgentsPanel: Equatable, Sendable {
        /// The right sidebar shows it.
        case showing
        /// It is collapsed to the title bar's Agents button.
        case collapsed
        /// Neither: no project is selected, or the right sidebar shows something else.
        case unavailable
    }

    /// Whether this build carries `proj`, which every Wheelhouse action runs.
    public var canRunProj: Bool
    /// Every project on the board, open or closed.
    public var projects: [Project]
    /// The lanes whose workspace group exists, in board order.
    public var lanes: [Lane]
    /// The selected workspace, when it is a project's.
    public var selection: Selection?
    /// Where the Agents panel is.
    public var agentsPanel: AgentsPanel

    /// Creates a board description.
    /// - Parameters:
    ///   - canRunProj: Whether this build carries `proj`; without it no entry is offered.
    ///   - projects: Every project on the board, in any order.
    ///   - lanes: The lanes whose workspace group exists, in board order.
    ///   - selection: The selected workspace, when it is a project's.
    ///   - agentsPanel: Where the Agents panel is.
    public init(canRunProj: Bool, projects: [Project], lanes: [Lane], selection: Selection?, agentsPanel: AgentsPanel) {
        self.canRunProj = canRunProj
        self.projects = projects
        self.lanes = lanes
        self.selection = selection
        self.agentsPanel = agentsPanel
    }

    /// The palette ids all start with this.
    public static let idPrefix = "palette.wheelhouse."

    /// The entries that apply: the board's own always, a project's only while it is selected.
    /// Projects are listed lane by lane in board order, then those in no lane, then the closed
    /// ones, by name within each.
    public func entries() -> [WheelhousePaletteEntry] {
        guard canRunProj else { return [] }
        let prefix = Self.idPrefix
        var entries = [
            WheelhousePaletteEntry(
                id: prefix + "newProject", command: .newProject,
                keywords: ["wheelhouse", "board", "project", "new", "create", "add"]),
        ]
        if !projects.isEmpty {
            entries.append(WheelhousePaletteEntry(
                id: prefix + "goToProject", command: .goToProjectPicker,
                keywords: ["wheelhouse", "board", "project", "go", "switch", "open", "jump", "lane"]))
        }
        for project in orderedProjects() {
            entries.append(WheelhousePaletteEntry(
                id: prefix + "goToProject." + project.slug,
                command: .goToProject(name: project.name, slug: project.slug, lane: project.lane, isOpen: project.isOpen),
                keywords: ["board", "project", "go", "switch", "open", "jump", "lane"] + (project.isOpen ? [] : ["closed"])))
        }
        guard let selection else { return entries }
        if let harness = selection.harness {
            entries.append(WheelhousePaletteEntry(
                id: prefix + "newAgent", command: .newAgent(harness: harness),
                keywords: ["agent", "project", "new", "start", "harness", "board", harness.lowercased()]))
        }
        if selection.projectAgentRunning || selection.harness != nil {
            entries.append(WheelhousePaletteEntry(
                id: prefix + "projectAgent",
                command: .projectAgent(isRunning: selection.projectAgentRunning, harness: selection.harness),
                keywords: ["agent", "project", "start", "focus", "go", "memory", "board"]))
        }
        if selection.harness != nil {
            entries.append(WheelhousePaletteEntry(
                id: prefix + "updateMemory", command: .updateMemory,
                keywords: ["memory", "project", "agent", "update", "notes", "board"]))
        }
        entries.append(WheelhousePaletteEntry(
            id: prefix + "openMemory", command: .openMemory,
            keywords: ["memory", "project", "agent", "open", "notes", "board"]))
        for lane in lanes where lane.title != selection.lane {
            entries.append(WheelhousePaletteEntry(
                id: prefix + "moveToLane." + lane.key, command: .moveToLane(key: lane.key, title: lane.title),
                keywords: ["lane", "move", "project", "board", lane.title.lowercased()]))
        }
        switch agentsPanel {
        case .showing, .collapsed:
            entries.append(WheelhousePaletteEntry(
                id: prefix + "agentsPanel", command: .agentsPanel(isShowing: agentsPanel == .showing),
                keywords: ["agent", "agents", "panel", "project", "sidebar", "show", "hide", "toggle", "board"]))
        case .unavailable:
            break
        }
        return entries
    }

    /// A value that changes whenever ``entries()`` would, for the palette to know when to
    /// build its list again.
    public var contextValue: String {
        var parts = [canRunProj ? "proj" : "-"]
        parts += projects.map { "p:\($0.slug)|\($0.name)|\($0.lane ?? "")|\($0.isOpen)" }
        parts += lanes.map { "l:\($0.key)|\($0.title)" }
        if let selection {
            parts.append("s:\(selection.slug)|\(selection.lane ?? "")|\(selection.projectAgentRunning)|\(selection.harness ?? "")")
        }
        parts.append("a:\(agentsPanel)")
        return parts.joined(separator: "\n")
    }

    private func orderedProjects() -> [Project] {
        let laneOrder = Dictionary(lanes.enumerated().map { ($0.element.title, $0.offset) }, uniquingKeysWith: { first, _ in first })
        func group(_ project: Project) -> Int {
            guard project.isOpen else { return lanes.count + 1 }
            return project.lane.flatMap { laneOrder[$0] } ?? lanes.count
        }
        return projects.sorted { lhs, rhs in
            let (left, right) = (group(lhs), group(rhs))
            if left != right { return left < right }
            let byName = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            return byName == .orderedSame ? lhs.slug < rhs.slug : byName == .orderedAscending
        }
    }
}
