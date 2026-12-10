import Foundation
import PingMeCore

struct Configuration: Codable, Equatable {
    var rules: [AlertRule]
    var monitoring = false
    var desktop = true
    var showRuleNames = false
    var showNotificationSubject = true
    var retainEvidence = false
    var needsOnboarding = true
    var aiConnectionVerified = false
    static let pollingRange = 15...3600
    var pollingInterval = 60
    var launchAtLogin: Bool?
    var ai = AISettings()
    var smsEnabled: Bool?

    enum CodingKeys: String, CodingKey { case rules, monitoring, desktop, showRuleNames, showNotificationSubject, retainEvidence, needsOnboarding, aiConnectionVerified, ai, smsEnabled, pollingInterval, launchAtLogin }

    private enum LegacyKeys: String, CodingKey { case cloudAIEnabled }

    init(rules: [String]) { self.rules = AlertRule.migrate(rules) }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let legacy = try? values.decode([String].self, forKey: .rules) {
            rules = AlertRule.migrate(legacy)
        } else {
            rules = try values.decode([AlertRule].self, forKey: .rules)
        }
        monitoring = try values.decodeIfPresent(Bool.self, forKey: .monitoring) ?? false
        desktop = try values.decodeIfPresent(Bool.self, forKey: .desktop) ?? true
        showRuleNames = try values.decodeIfPresent(Bool.self, forKey: .showRuleNames) ?? false
        showNotificationSubject = try values.decodeIfPresent(Bool.self, forKey: .showNotificationSubject) ?? true
        retainEvidence = try values.decodeIfPresent(Bool.self, forKey: .retainEvidence) ?? false
        needsOnboarding = try values.decodeIfPresent(Bool.self, forKey: .needsOnboarding) ?? false
        aiConnectionVerified = try values.decodeIfPresent(Bool.self, forKey: .aiConnectionVerified) ?? false
        if let saved = try values.decodeIfPresent(AISettings.self, forKey: .ai) {
            ai = saved
        } else {
            // Earlier releases only offered OpenAI. Keep that choice and its explicit consent.
            let legacy = try decoder.container(keyedBy: LegacyKeys.self)
            ai = AISettings(provider: .openAI,
                            cloudAIEnabled: try legacy.decodeIfPresent(Bool.self, forKey: .cloudAIEnabled) ?? false)
        }
        let savedInterval = try values.decodeIfPresent(Int.self, forKey: .pollingInterval) ?? 60
        pollingInterval = min(max(savedInterval, Self.pollingRange.lowerBound), Self.pollingRange.upperBound)
        launchAtLogin = try values.decodeIfPresent(Bool.self, forKey: .launchAtLogin)
        smsEnabled = try values.decodeIfPresent(Bool.self, forKey: .smsEnabled)
    }
}

struct Secrets: Codable, Equatable {
    var google: GoogleDesktopClient?
    var refreshToken: String?
    var email: String?
    var openAIKey = ""
    var sms = SMSSettings()
}
