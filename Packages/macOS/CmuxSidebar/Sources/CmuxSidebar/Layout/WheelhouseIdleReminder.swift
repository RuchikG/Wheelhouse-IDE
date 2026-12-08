import Foundation

/// Claude Code's idle reminder: the Notification hook it sends about a minute after a turn ends,
/// typed `idle_prompt`. It says nothing new about the agent, so the agent keeps its state: one
/// that finished its turn stays idle. A Notification of another type, or of none, still makes
/// the agent wait on the user.
public enum WheelhouseIdleReminder {
    /// Whether a hook event leaves the agent's state as it is. `extraFieldsJSON` holds the
    /// event's fields beyond the common ones, as the app's hook event keeps them.
    public static func keepsState(hookEvent: String, source: String, extraFieldsJSON: String?) -> Bool {
        guard hookEvent == "Notification", source == "claude",
              let data = extraFieldsJSON?.data(using: .utf8),
              let fields = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        return fields["notification_type"] as? String == "idle_prompt"
    }
}
