import Foundation
import PingMeCore

struct Configuration: Codable, Equatable {
    var rules: [String]
    var monitoring = false
    var desktop = true
    static let pollingRange = 15...3600
    var pollingInterval = 60
    var launchAtLogin: Bool?
    var ai = AISettings()
    var smsEnabled: Bool?

    enum CodingKeys: String, CodingKey { case rules, monitoring, desktop, ai, smsEnabled, pollingInterval, launchAtLogin }

    private enum LegacyKeys: String, CodingKey { case cloudAIEnabled }

    init(rules: [String]) { self.rules = rules }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        rules = try values.decode([String].self, forKey: .rules)
        monitoring = try values.decodeIfPresent(Bool.self, forKey: .monitoring) ?? false
        desktop = try values.decodeIfPresent(Bool.self, forKey: .desktop) ?? true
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
