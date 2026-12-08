/// One Wheelhouse entry of the command palette: what it does, the id the palette knows it by,
/// and the words that find it besides its title.
///
/// The app turns ``command`` into the entry's title and subtitle and into the action it runs,
/// so the words a user reads stay with the app's other strings.
public struct WheelhousePaletteEntry: Equatable, Sendable {
    /// What an entry does when it is chosen.
    public enum Command: Equatable, Sendable {
        /// Opens the New Project form.
        case newProject
        /// Narrows the palette to the ``goToProject(name:slug:lane:isOpen:)`` entries.
        case goToProjectPicker
        /// Selects a project's workspace, opening the project first when it is closed.
        /// `lane` is the title of the lane its workspace is in; nil when it is in none or closed.
        case goToProject(name: String, slug: String, lane: String?, isOpen: Bool)
        /// Starts another agent in the selected project on the harness named `harness`.
        case newAgent(harness: String)
        /// Goes to the selected project's agent while it runs, else starts it on `harness`.
        case projectAgent(isRunning: Bool, harness: String?)
        /// Has the project agent bring the selected project's memory up to date.
        case updateMemory
        /// Opens the selected project's memory as a tab.
        case openMemory
        /// Moves the selected project to the lane with this key and title.
        case moveToLane(key: String, title: String)
        /// Shows the Agents panel, or hides it while `isShowing`.
        case agentsPanel(isShowing: Bool)
    }

    /// The palette's id for the entry; stable for the same project or lane.
    public let id: String
    /// What the entry does.
    public let command: Command
    /// Words that find the entry besides its title and subtitle.
    public let keywords: [String]

    /// Creates an entry.
    /// - Parameters:
    ///   - id: The palette's id for the entry.
    ///   - command: What the entry does.
    ///   - keywords: Words that find the entry besides its title and subtitle.
    public init(id: String, command: Command, keywords: [String]) {
        self.id = id
        self.command = command
        self.keywords = keywords
    }
}
