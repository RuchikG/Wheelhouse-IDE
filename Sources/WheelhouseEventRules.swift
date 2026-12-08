import CmuxSidebar
import Foundation

/// Agent state changes, as `agent.state.changed` on the event stream and as the user's event
/// rules (`on:` in `config.yaml` and the project files, listed by `proj rules`). Each look takes
/// the agents the sidebars list, so agents on SSH hosts are covered whenever their host
/// reports their state, as are agents whose harness reports its own (`proj status`). Rule commands run on this Mac; each run is written to
/// `<home>/rules.log`.
@MainActor
enum WheelhouseEventRules {
    /// Sessions restored at launch take a moment to show up again.
    private static var tracker = WheelhouseAgentEventTracker(quietUntil: Date().addingTimeInterval(20))
    private static var ticks = 0
    /// The rule files' names, sizes and dates when the rules were last read.
    private static var readFrom: [String]?
    private static var isReading = false
    private static var lastErrors: [String] = []
    private static var running = 0
    private static let maximumRunning = 8
    private static let timeout: UInt64 = 30_000_000_000

    static var logFile: URL { WheelhouseSessions.home.appendingPathComponent("rules.log") }

    /// One look, every second.
    static func tick() {
        ticks += 1
        if ticks % 5 == 1 { readRulesIfChanged() }
        guard AppDelegate.shared != nil else { return }
        let managers = WheelhouseWindows.all.map { $0.manager }
        var sightings: [WheelhouseAgentSighting] = []
        var uncertain: Set<UUID> = []
        for workspace in managers.flatMap(\.tabs) {
            if workspace.remoteDisplayTarget != nil, workspace.remoteConnectionState != .connected {
                uncertain.insert(workspace.id)
            }
            let project = WheelhouseSessions.project(of: workspace)
            let agents = workspace.customSidebarWorkspaceSnapshot(index: 0, selectedId: nil, unreadCount: 0).agents
            for agent in agents {
                sightings.append(WheelhouseAgentSighting(
                    sessionId: agent.sessionId, kind: agent.kind, workspaceId: workspace.id, surfaceId: agent.panelId,
                    project: project, state: agent.status, waitingOn: agent.waitingOn))
            }
        }
        let (changes, runs) = tracker.observe(sightings, uncertain: uncertain, now: Date())
        for change in changes {
            CmuxEventBus.shared.publish(
                name: "agent.state.changed", category: "agent", source: "wheelhouse",
                workspaceId: change.agent.workspaceId.uuidString, surfaceId: change.agent.surfaceId?.uuidString,
                payload: change.payload)
        }
        for run in runs { execute(run) }
    }

    private static func readRulesIfChanged() {
        let home = WheelhouseSessions.home
        let folder = home.appendingPathComponent("projects", isDirectory: true)
        guard !isReading, FileManager.default.fileExists(atPath: folder.path) else { return }
        let files = [home.appendingPathComponent("config.yaml")]
            + ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == "yaml" && !$0.lastPathComponent.hasPrefix("_") }
                .sorted { $0.path < $1.path }
        let stamp = files.compactMap { file -> String? in
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: file.path) else { return nil }
            let date = (attributes[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            return "\(file.lastPathComponent) \(attributes[.size] as? Int ?? 0) \(date)"
        }
        guard stamp != readFrom else { return }
        isReading = true
        Task { @MainActor in
            defer { isReading = false }
            let outcome = await WheelhouseProjects.run(["rules", "--json"], home: home.path)
            readFrom = stamp
            guard outcome.succeeded, let list = WheelhouseEventRuleList.parse(Data(outcome.output.utf8)) else {
                // The rules read last stay in place until the files can be read again.
                write("rules not read: \(outcome.message)")
                return
            }
            tracker.setRules(list.rules)
            if list.errors != lastErrors {
                for error in list.errors { write("rule left out: \(error)") }
                lastErrors = list.errors
            }
        }
    }

    private static func execute(_ run: WheelhouseEventRuleRun) {
        let name = "\(run.rule.source) rule \(run.rule.index) (\(run.rule.when.rawValue), session \(run.agent.sessionId))"
        guard running < maximumRunning else {
            write("\(name): not run, \(maximumRunning) rule commands are still running")
            return
        }
        running += 1
        var environment = ProcessInfo.processInfo.environment
        // The app may itself have been started from a terminal of another cmux.
        for key in ["CMUX_SOCKET", "CMUX_WORKSPACE_ID", "CMUX_SURFACE_ID", "CMUX_TAB_ID", "CMUX_PANEL_ID"] {
            environment.removeValue(forKey: key)
        }
        environment["CMUX_SOCKET_PATH"] = WheelhouseProjects.socketPath
        // proj and cmux in the command must drive this app, not one that started it.
        if let cli = Bundle.main.resourceURL?.appendingPathComponent("bin/cmux").path {
            environment["CMUX_BUNDLED_CLI_PATH"] = cli
            environment["CMUX_BIN"] = cli
        } else {
            environment.removeValue(forKey: "CMUX_BUNDLED_CLI_PATH")
            environment.removeValue(forKey: "CMUX_BIN")
        }
        environment.merge(run.environment) { _, new in new }
        let shell = environment["SHELL"].flatMap { FileManager.default.isExecutableFile(atPath: $0) ? $0 : nil }
            ?? "/bin/zsh"
        let runner = NotificationSoundProcessRunner(
            executableURL: URL(fileURLWithPath: shell), timeoutNanoseconds: timeout, capturesErrorOutput: true)
        let command = run.rule.run
        let finalEnvironment = environment
        Task.detached(priority: .utility) {
            let outcome: String
            do {
                let result = try await runner.run(arguments: ["-l", "-c", command], environment: finalEnvironment)
                if result.terminationStatus == 0 {
                    outcome = "ran"
                } else {
                    let said = result.errorOutput.map { ": " + String($0.prefix(500)).replacingOccurrences(of: "\n", with: " | ") } ?? ""
                    outcome = "failed with exit status \(result.terminationStatus)\(said)"
                }
            } catch is CancellationError {
                outcome = "stopped after 30 seconds"
            } catch {
                outcome = "could not be started: \(error.localizedDescription)"
            }
            await MainActor.run {
                running -= 1
                write("\(name): \(outcome)")
            }
        }
    }

    /// Appends a line to the log, which is started afresh past 512 KB with the old one kept
    /// as `rules.log.old`.
    private static func write(_ message: String) {
        let url = logFile
        let line = ISO8601DateFormatter().string(from: Date()) + " " + message + "\n"
        let manager = FileManager.default
        if let size = (try? manager.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 512 * 1024 {
            let old = url.appendingPathExtension("old")
            try? manager.removeItem(at: old)
            try? manager.moveItem(at: url, to: old)
        }
        guard let handle = try? FileHandle(forWritingTo: url) else {
            try? manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(line.utf8).write(to: url)
            return
        }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(line.utf8))
    }
}
