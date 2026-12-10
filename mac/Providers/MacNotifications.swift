import PingMeCore
import UserNotifications

struct MacNotifications: NotificationProvider {
    var channel: AlertChannel { .desktop }

    func submit(messageID: String, subject: String) async throws {
        let center = UNUserNotificationCenter.current()
        let permission = await center.notificationSettings().authorizationStatus
        try Task.checkCancellation()
        guard permission == .authorized || permission == .provisional else {
            throw PingError("Enable PingMe in System Settings → Notifications to receive desktop alerts.")
        }
        let content = UNMutableNotificationContent()
        content.title = "Important email"
        content.body = subject.isEmpty ? "(No subject)" : subject
        content.sound = .default
        try await center.add(UNNotificationRequest(identifier: messageID, content: content, trigger: nil))
    }
}
