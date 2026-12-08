import AppKit
import CmuxCommandPalette
import CmuxSidebar
import CmuxWorkspaces

/// The board's and the selected project's actions in the command palette and the File menu.
/// Each runs what the board's or the Agents panel's button runs.
@MainActor
enum WheelhouseCommandPalette {
    private static let contextKey = CommandPaletteContextKeys(rawValue: "wheelhouse.board")

    /// Puts what the entries depend on into the palette's context, so the palette builds its
    /// list again when it changes.
    static func addContext(to snapshot: inout CommandPaletteContextSnapshot, tabManager: TabManager) {
        snapshot.setString(contextKey, board(in: tabManager).contextValue)
    }

    static func contributions(tabManager: TabManager) -> [CommandPaletteCommandContribution] {
        board(in: tabManager).entries().map { entry in
            let titleText = title(of: entry.command)
            let subtitleText = subtitle(of: entry.command, in: tabManager)
            return CommandPaletteCommandContribution(
                commandId: entry.id,
                title: { _ in titleText },
                subtitle: { _ in subtitleText },
                keywords: entry.keywords,
                dismissOnRun: entry.command != .goToProjectPicker)
        }
    }

    /// `query` replaces the palette's command search text, which narrows the list to the
    /// entries that match it.
    static func registerHandlers(
        _ registry: inout CommandPaletteHandlerRegistry, tabManager: TabManager, query: @escaping (String) -> Void
    ) {
        for entry in board(in: tabManager).entries() {
            registry.register(commandId: entry.id) { [weak tabManager] in
                guard let tabManager else { return }
                perform(entry.command, in: tabManager, query: query)
            }
        }
    }

    // MARK: - Actions, shared with the File menu

    static func startAgent(role: WheelhouseProjectAgents.Role, update: Bool = false, in tabManager: TabManager?) {
        guard let workspace = selectedProject(in: tabManager) else { return }
        if let refusal = WheelhouseProjectAgents.start(in: workspace, role: role, update: update) {
            WheelhouseProjectAgents.show(failure: refusal)
        }
    }

    static func openMemory(in tabManager: TabManager?) {
        guard let workspace = selectedProject(in: tabManager) else { return }
        WheelhouseProjectAgents.openMemory(in: workspace)
    }

    static func moveSelectedProject(toLane key: String, in tabManager: TabManager?) {
        guard let tabManager, let workspace = selectedProject(in: tabManager) else { return }
        if !WheelhouseProjects.move(workspace, toLane: key, in: tabManager) { NSSound.beep() }
    }

    static func toggleAgentsPanel(in tabManager: TabManager?) {
        guard selectedProject(in: tabManager) != nil else { return }
        WheelhouseAgentsPanel.setCollapsed(WheelhouseAgentsPanel.isOpen)
    }

    /// The tab manager of the window the menu bar acts on.
    static var activeTabManager: TabManager? {
        AppDelegate.shared?.activeTabManagerForCommands(preferredWindow: NSApp.keyWindow ?? NSApp.mainWindow)
    }

    // MARK: - Private

    private static func selectedProject(in tabManager: TabManager?) -> Workspace? {
        guard let workspace = tabManager?.selectedWorkspace, WheelhouseSessions.project(of: workspace) != nil else {
            NSSound.beep()
            return nil
        }
        return workspace
    }

    private static func perform(
        _ command: WheelhousePaletteEntry.Command, in tabManager: TabManager, query: (String) -> Void
    ) {
        switch command {
        case .newProject:
            WheelhouseProjects.showNewProject()
        case .goToProjectPicker:
            query(goToProjectQuery)
        case .goToProject(_, let slug, _, _):
            WheelhouseProjects.goToProject(slug: slug, in: tabManager)
        case .newAgent:
            startAgent(role: .agent, in: tabManager)
        case .projectAgent:
            startAgent(role: .project, in: tabManager)
        case .updateMemory:
            startAgent(role: .project, update: true, in: tabManager)
        case .openMemory:
            openMemory(in: tabManager)
        case .moveToLane(let key, _):
            moveSelectedProject(toLane: key, in: tabManager)
        case .agentsPanel:
            toggleAgentsPanel(in: tabManager)
        }
    }

    private static func board(in tabManager: TabManager) -> WheelhousePaletteBoard {
        var openSlugs: [String: Workspace] = [:]
        for workspace in tabManager.tabs {
            if let slug = WheelhouseSessions.project(of: workspace), openSlugs[slug] == nil { openSlugs[slug] = workspace }
        }
        let projects = WheelhouseSessions.boardProjects.map { project in
            let workspace = openSlugs[project.slug]
            return WheelhousePaletteBoard.Project(
                name: project.name, slug: project.slug,
                lane: workspace.flatMap { WheelhouseProjects.lane(of: $0, in: tabManager)?.title },
                isOpen: workspace != nil)
        }
        var selection: WheelhousePaletteBoard.Selection?
        var panel = WheelhousePaletteBoard.AgentsPanel.unavailable
        if let workspace = tabManager.selectedWorkspace, let slug = WheelhouseSessions.project(of: workspace) {
            let running = WheelhouseSessions.projectAgentSessions(of: slug).running
                .flatMap { WheelhouseSessions.panel(of: $0, project: slug, in: workspace) } != nil
            let canStart = WheelhouseProjectAgents.hostRefusal(in: workspace) == nil
            selection = WheelhousePaletteBoard.Selection(
                slug: slug, lane: WheelhouseProjects.lane(of: workspace, in: tabManager)?.title,
                projectAgentRunning: running,
                harness: canStart ? WheelhouseSessions.harnessToStart(for: slug)?.name : nil)
            if WheelhouseAgentsPanel.isOpen {
                panel = .showing
            } else if WheelhouseAgentsButtonModel.shared.isVisible {
                panel = .collapsed
            }
        }
        return WheelhousePaletteBoard(
            canRunProj: WheelhouseProjects.isAvailable,
            projects: projects,
            lanes: WheelhouseProjects.existingLanes(in: tabManager).map { .init(key: $0.key, title: $0.title) },
            selection: selection,
            agentsPanel: panel)
    }

    private static let goToProjectFormat = String(
        localized: "wheelhouse.palette.goToProject.named", defaultValue: "Go to Project: %@")

    /// The text the per-project entries' titles start with.
    private static var goToProjectQuery: String {
        String(format: goToProjectFormat, "")
    }

    private static func title(of command: WheelhousePaletteEntry.Command) -> String {
        switch command {
        case .newProject:
            return String(localized: "wheelhouse.newProject.menu", defaultValue: "New Project…")
        case .goToProjectPicker:
            return String(localized: "wheelhouse.palette.goToProject", defaultValue: "Go to Project…")
        case .goToProject(let name, _, _, _):
            return String(format: goToProjectFormat, name)
        case .newAgent(let harness):
            return String(format: String(
                localized: "wheelhouse.palette.newAgent", defaultValue: "New Agent on %@"), harness)
        case .projectAgent(let isRunning, let harness):
            guard !isRunning, let harness else {
                return String(localized: "wheelhouse.palette.projectAgent.goTo", defaultValue: "Go to Project Agent")
            }
            return String(format: String(
                localized: "wheelhouse.palette.projectAgent.start", defaultValue: "Start Project Agent on %@"), harness)
        case .updateMemory:
            return String(localized: "wheelhouse.palette.updateMemory", defaultValue: "Update Project Memory")
        case .openMemory:
            return String(localized: "wheelhouse.palette.openMemory", defaultValue: "Open Project Memory")
        case .moveToLane(_, let lane):
            return String(format: String(
                localized: "wheelhouse.palette.moveToLane", defaultValue: "Move Project to Lane: %@"), lane)
        case .agentsPanel(let isShowing):
            return isShowing
                ? String(localized: "wheelhouse.palette.agentsPanel.hide", defaultValue: "Hide Agents Panel")
                : String(localized: "wheelhouse.palette.agentsPanel.show", defaultValue: "Show Agents Panel")
        }
    }

    private static func subtitle(of command: WheelhousePaletteEntry.Command, in tabManager: TabManager) -> String {
        switch command {
        case .newProject, .goToProjectPicker:
            return String(localized: "wheelhouse.palette.subtitle.board", defaultValue: "Board")
        case .goToProject(_, _, let lane, let isOpen):
            let place = isOpen
                ? lane ?? String(localized: "wheelhouse.palette.subtitle.noLane", defaultValue: "No lane")
                : String(localized: "wheelhouse.palette.subtitle.closed", defaultValue: "Closed")
            return String(format: String(
                localized: "wheelhouse.palette.subtitle.boardWithPlace", defaultValue: "Board • %@"), place)
        case .newAgent, .projectAgent, .updateMemory, .openMemory, .moveToLane, .agentsPanel:
            let name = tabManager.selectedWorkspace.map { $0.customTitle ?? $0.title } ?? ""
            return String(format: String(
                localized: "wheelhouse.palette.subtitle.project", defaultValue: "Project • %@"), name)
        }
    }
}
