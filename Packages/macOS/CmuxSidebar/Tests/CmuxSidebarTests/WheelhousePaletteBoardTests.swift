import Testing
@testable import CmuxSidebar

@Suite struct WheelhousePaletteBoardTests {
    private let lanes: [WheelhousePaletteBoard.Lane] = [
        .init(key: "design", title: "Design"),
        .init(key: "dev", title: "Dev"),
        .init(key: "review", title: "Review & Test"),
        .init(key: "release", title: "Release"),
        .init(key: "done", title: "Done"),
    ]

    private func board(
        projects: [WheelhousePaletteBoard.Project] = [],
        selection: WheelhousePaletteBoard.Selection? = nil,
        agentsPanel: WheelhousePaletteBoard.AgentsPanel = .unavailable,
        canRunProj: Bool = true
    ) -> WheelhousePaletteBoard {
        WheelhousePaletteBoard(
            canRunProj: canRunProj, projects: projects, lanes: lanes, selection: selection, agentsPanel: agentsPanel)
    }

    private func ids(_ board: WheelhousePaletteBoard) -> [String] {
        board.entries().map { $0.id.replacingOccurrences(of: WheelhousePaletteBoard.idPrefix, with: "") }
    }

    private let selected = WheelhousePaletteBoard.Selection(
        slug: "checkout", lane: "Dev", projectAgentRunning: false, harness: "Claude Code")

    @Test func offersNothingWithoutProj() {
        #expect(board(projects: [.init(name: "A", slug: "a", lane: "Dev", isOpen: true)], selection: selected,
                      agentsPanel: .showing, canRunProj: false).entries().isEmpty)
    }

    @Test func anEmptyBoardOffersOnlyANewProject() {
        #expect(ids(board()) == ["newProject"])
    }

    @Test func listsEveryProjectLaneByLaneThenUnlanedThenClosed() {
        let projects: [WheelhousePaletteBoard.Project] = [
            .init(name: "Zeta", slug: "zeta", lane: nil, isOpen: false),
            .init(name: "beta", slug: "beta", lane: "Dev", isOpen: true),
            .init(name: "Alpha", slug: "alpha", lane: "Dev", isOpen: true),
            .init(name: "Loose", slug: "loose", lane: nil, isOpen: true),
            .init(name: "Draft", slug: "draft", lane: "Design", isOpen: true),
            .init(name: "Old", slug: "old", lane: nil, isOpen: false),
        ]
        #expect(ids(board(projects: projects)) == [
            "newProject", "goToProject",
            "goToProject.draft", "goToProject.alpha", "goToProject.beta", "goToProject.loose",
            "goToProject.old", "goToProject.zeta",
        ])
        let closed = board(projects: projects).entries().first { $0.id.hasSuffix(".old") }
        #expect(closed?.command == .goToProject(name: "Old", slug: "old", lane: nil, isOpen: false))
        #expect(closed?.keywords.contains("closed") == true)
    }

    @Test func projectEntriesOnlyWhileAProjectIsSelected() {
        let projects = [WheelhousePaletteBoard.Project(name: "Checkout", slug: "checkout", lane: "Dev", isOpen: true)]
        #expect(!ids(board(projects: projects)).contains("openMemory"))
        #expect(ids(board(projects: projects, selection: selected, agentsPanel: .showing)) == [
            "newProject", "goToProject", "goToProject.checkout",
            "newAgent", "projectAgent", "updateMemory", "openMemory",
            "moveToLane.design", "moveToLane.review", "moveToLane.release", "moveToLane.done",
            "agentsPanel",
        ])
    }

    @Test func movesOnlyToTheOtherLanes() {
        var selection = selected
        selection.lane = nil
        let lanes = board(selection: selection).entries().compactMap { entry -> String? in
            if case .moveToLane(_, let title) = entry.command { return title }
            return nil
        }
        #expect(lanes == ["Design", "Dev", "Review & Test", "Release", "Done"])
    }

    @Test func withoutAHarnessOnlyARunningProjectAgentAndTheMemoryRemain() {
        var selection = selected
        selection.harness = nil
        #expect(!ids(board(selection: selection)).contains("newAgent"))
        #expect(!ids(board(selection: selection)).contains("projectAgent"))
        #expect(!ids(board(selection: selection)).contains("updateMemory"))
        #expect(ids(board(selection: selection)).contains("openMemory"))
        selection.projectAgentRunning = true
        let agent = board(selection: selection).entries().first { $0.id.hasSuffix("projectAgent") }
        #expect(agent?.command == .projectAgent(isRunning: true, harness: nil))
    }

    @Test func theAgentsPanelEntryFollowsThePanel() {
        func panel(_ state: WheelhousePaletteBoard.AgentsPanel) -> WheelhousePaletteEntry.Command? {
            board(selection: selected, agentsPanel: state).entries().first { $0.id.hasSuffix("agentsPanel") }?.command
        }
        #expect(panel(.showing) == .agentsPanel(isShowing: true))
        #expect(panel(.collapsed) == .agentsPanel(isShowing: false))
        #expect(panel(.unavailable) == nil)
    }

    @Test func searchWordsFindEveryKindOfEntry() {
        let entries = board(
            projects: [.init(name: "Checkout", slug: "checkout", lane: "Dev", isOpen: true)],
            selection: selected, agentsPanel: .collapsed
        ).entries()
        func found(_ word: String) -> Set<String> {
            Set(entries.filter { $0.keywords.contains(word) }.map(\.id))
        }
        #expect(found("project").count == entries.count)
        #expect(found("board").count == entries.count)
        #expect(found("agent").isSuperset(of: [
            "palette.wheelhouse.newAgent", "palette.wheelhouse.projectAgent", "palette.wheelhouse.agentsPanel",
        ]))
        #expect(found("memory") == [
            "palette.wheelhouse.projectAgent", "palette.wheelhouse.updateMemory", "palette.wheelhouse.openMemory",
        ])
        #expect(found("lane").isSuperset(of: ["palette.wheelhouse.goToProject", "palette.wheelhouse.moveToLane.done"]))
        #expect(found("claude code") == ["palette.wheelhouse.newAgent"])
    }

    @Test func theContextValueChangesWithWhatIsOffered() {
        let projects = [WheelhousePaletteBoard.Project(name: "Checkout", slug: "checkout", lane: "Dev", isOpen: true)]
        let base = board(projects: projects, selection: selected, agentsPanel: .showing)
        var moved = base
        moved.selection?.lane = "Release"
        var hidden = base
        hidden.agentsPanel = .collapsed
        var closed = base
        closed.projects[0].isOpen = false
        let values = Set([base, moved, hidden, closed].map(\.contextValue))
        #expect(values.count == 4)
        #expect(base.contextValue == board(projects: projects, selection: selected, agentsPanel: .showing).contextValue)
    }
}
