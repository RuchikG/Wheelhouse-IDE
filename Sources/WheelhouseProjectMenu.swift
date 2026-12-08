import SwiftUI

/// The File menu's New Project… item and its Project submenu. Being menu items, they can be
/// given a shortcut in System Settings > Keyboard > Keyboard Shortcuts > App Shortcuts.
struct WheelhouseProjectMenu: View {
    var body: some View {
        Button(String(localized: "wheelhouse.newProject.menu", defaultValue: "New Project…")) {
            WheelhouseProjects.showNewProject()
        }

        Menu(String(localized: "wheelhouse.menu.project", defaultValue: "Project")) {
            Button(String(localized: "wheelhouse.menu.projectAgent", defaultValue: "Project Agent")) {
                WheelhouseCommandPalette.startAgent(role: .project, in: WheelhouseCommandPalette.activeTabManager)
            }
            Button(String(localized: "wheelhouse.menu.newAgent", defaultValue: "New Agent in Project")) {
                WheelhouseCommandPalette.startAgent(role: .agent, in: WheelhouseCommandPalette.activeTabManager)
            }
            Divider()
            Button(String(localized: "wheelhouse.palette.updateMemory", defaultValue: "Update Project Memory")) {
                WheelhouseCommandPalette.startAgent(
                    role: .project, update: true, in: WheelhouseCommandPalette.activeTabManager)
            }
            Button(String(localized: "wheelhouse.palette.openMemory", defaultValue: "Open Project Memory")) {
                WheelhouseCommandPalette.openMemory(in: WheelhouseCommandPalette.activeTabManager)
            }
            Divider()
            Menu(String(localized: "wheelhouse.menu.moveToLane", defaultValue: "Move Project to Lane")) {
                ForEach(WheelhouseProjects.lanes) { lane in
                    Button(lane.title) {
                        WheelhouseCommandPalette.moveSelectedProject(
                            toLane: lane.key, in: WheelhouseCommandPalette.activeTabManager)
                    }
                }
            }
            Button(String(localized: "wheelhouse.menu.agentsPanel", defaultValue: "Show or Hide Agents Panel")) {
                WheelhouseCommandPalette.toggleAgentsPanel(in: WheelhouseCommandPalette.activeTabManager)
            }
        }
    }
}
