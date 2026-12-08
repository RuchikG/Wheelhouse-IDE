import Testing
@testable import CmuxSidebar

@Suite struct WheelhouseIdleReminderTests {
    private func keepsState(_ extra: String?, hookEvent: String = "Notification", source: String = "claude") -> Bool {
        WheelhouseIdleReminder.keepsState(hookEvent: hookEvent, source: source, extraFieldsJSON: extra)
    }

    @Test func claudeIdleReminderKeepsTheState() {
        #expect(keepsState(#"{"notification_type":"idle_prompt"}"#))
        #expect(keepsState(#"{"agent_id":"a1","notification_type":"idle_prompt","_hook_sent_at_ms":1}"#))
    }

    @Test func otherNotificationsStillWait() {
        #expect(!keepsState(#"{"notification_type":"permission_prompt"}"#))
        #expect(!keepsState(#"{"notification_type":"elicitation_dialog"}"#))
        #expect(!keepsState(#"{"notification_type":"IDLE_PROMPT"}"#))
    }

    @Test func notificationWithoutATypeStillWaits() {
        #expect(!keepsState(nil))
        #expect(!keepsState(#"{"_hook_sent_at_ms":1}"#))
        #expect(!keepsState(#"{"notification_type":7}"#))
        #expect(!keepsState("not json"))
        #expect(!keepsState(#"["idle_prompt"]"#))
    }

    @Test func onlyClaudeCodeNotifications() {
        #expect(!keepsState(#"{"notification_type":"idle_prompt"}"#, source: "codex"))
        #expect(!keepsState(#"{"notification_type":"idle_prompt"}"#, source: "kimi"))
        #expect(!keepsState(#"{"notification_type":"idle_prompt"}"#, hookEvent: "Stop"))
        #expect(!keepsState(#"{"notification_type":"idle_prompt"}"#, hookEvent: "PermissionRequest"))
    }
}
