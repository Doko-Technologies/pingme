import OSLog
import PingMeCore
import UserNotifications

let macNotificationLog = Logger(subsystem: "com.pingme.mac", category: "Notifications")

struct MacNotificationSettings {
    let authorization: UNAuthorizationStatus
    let alerts: UNNotificationSetting
    let style: UNAlertStyle
    let notificationCenter: UNNotificationSetting

    init(authorization: UNAuthorizationStatus, alerts: UNNotificationSetting,
         style: UNAlertStyle, notificationCenter: UNNotificationSetting) {
        self.authorization = authorization
        self.alerts = alerts
        self.style = style
        self.notificationCenter = notificationCenter
    }

    static func read() async -> Self {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return Self(authorization: settings.authorizationStatus, alerts: settings.alertSetting,
                    style: settings.alertStyle, notificationCenter: settings.notificationCenterSetting)
    }

    var authorizationLabel: String {
        switch authorization {
        case .notDetermined: "Not requested"
        case .denied: "Denied"
        case .authorized: "Authorized"
        case .provisional: "Provisional (quiet delivery)"
        case .ephemeral: "Ephemeral"
        @unknown default: "Unknown"
        }
    }

    var presentationLabel: String {
        let presentation: String
        if alerts == .enabled {
            switch style {
            case .none: presentation = "None"
            case .banner: presentation = "Banners"
            case .alert: presentation = "Alerts"
            @unknown default: presentation = "Unknown"
            }
        } else {
            presentation = alerts == .disabled ? "Off" : "Unavailable"
        }
        let history = notificationCenter == .enabled ? "On" :
            (notificationCenter == .disabled ? "Off" : "Unavailable")
        return "Alert style: \(presentation) · Notification Center: \(history)"
    }
}

struct MacNotifications: NotificationProvider {
    var includeRuleNames = false
    var includeSubject = true
    var readSettings: () async -> MacNotificationSettings = MacNotificationSettings.read
    var addRequest: (UNNotificationRequest) async throws -> Void = {
        try await UNUserNotificationCenter.current().add($0)
    }
    var channel: AlertChannel { .desktop }

    func submit(messageID: String, subject: String, ruleNames: [String]) async throws {
        let content = UNMutableNotificationContent()
        content.title = "Important email"
        if includeSubject { content.body = subject.isEmpty ? "(No subject)" : subject }
        if includeRuleNames, !ruleNames.isEmpty {
            content.subtitle = String(ruleNames.joined(separator: ", ").prefix(180))
        }
        try await submit(identifier: messageID, content: content)
    }

    func submitTest() async throws -> String {
        let id = "pingme-test-\(UUID().uuidString)"
        let content = UNMutableNotificationContent()
        content.title = "PingMe test notification"
        content.body = "This is a test of macOS notification delivery."
        try await submit(identifier: id, content: content)
        return id
    }

    private func submit(identifier: String, content: UNMutableNotificationContent) async throws {
        let settings = await readSettings()
        try Task.checkCancellation()
        macNotificationLog.debug("Authorization: \(settings.authorizationLabel, privacy: .public). \(settings.presentationLabel, privacy: .public)")
        guard settings.authorization == .authorized || settings.authorization == .provisional else {
            throw PingError("Enable PingMe in System Settings → Notifications to submit Mac notifications.")
        }
        content.sound = .default
        do {
            try await addRequest(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
            macNotificationLog.info("macOS accepted a notification request.")
        } catch {
            try Task.checkCancellation()
            let failure = error as NSError
            macNotificationLog.error("Notification submission failed. Code: \(failure.code, privacy: .public)")
            throw PingError("macOS could not accept the notification request (code \(failure.code)).")
        }
    }
}
