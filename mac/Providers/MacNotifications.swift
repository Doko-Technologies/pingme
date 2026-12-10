import PingMeCore
import UserNotifications

struct MacNotifications: NotificationProvider {
    var includeRuleNames = false
    var includeSubject = true
    var channel: AlertChannel { .desktop }

    func submit(messageID: String, subject: String, ruleNames: [String]) async throws {
        let center = UNUserNotificationCenter.current()
        let permission = await center.notificationSettings().authorizationStatus
        try Task.checkCancellation()
        guard permission == .authorized || permission == .provisional else {
            throw PingError("Enable PingMe in System Settings → Notifications to receive desktop alerts.")
        }
        let content = UNMutableNotificationContent()
        content.title = "Important email"
        if includeSubject { content.body = subject.isEmpty ? "(No subject)" : subject }
        if includeRuleNames, !ruleNames.isEmpty {
            content.subtitle = String(ruleNames.joined(separator: ", ").prefix(180))
        }
        content.sound = .default
        try await center.add(UNNotificationRequest(identifier: messageID, content: content, trigger: nil))
    }
}
