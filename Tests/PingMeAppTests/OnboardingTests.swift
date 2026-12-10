import Foundation
import PingMeCore
import Testing
@testable import PingMe

@MainActor
struct OnboardingTests {
    @Test
    func freshInstallStaysPausedAndDoesNotWriteCredentials() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let watcher = Watcher(storage: Storage(directory: directory, credentials: { Secrets() }, saveCredentials: { _ in
            Issue.record("Onboarding must not write credentials.")
        }))
        watcher.setMonitoring(true)
        watcher.checkInboxNow()
        #expect(watcher.settings.needsOnboarding)
        #expect(!watcher.settings.monitoring)
        #expect(!watcher.canCheckNow)
        #expect(!watcher.canStart)
        #expect(!watcher.settings.desktop)
        #expect(watcher.settings.rules.isEmpty)
        #expect(watcher.scanReport == nil)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test
    func setupRequiresVerifiedAIAndAnAuthorizedChannelAssignedToARule() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = #"{"installed":{"client_id":"fixture.apps.googleusercontent.com","client_secret":"synthetic"}}"#
        var secrets = Secrets()
        secrets.google = try GoogleDesktopClient.validated(from: Data(input.utf8))
        secrets.refreshToken = "synthetic"
        secrets.email = "fixture@example.invalid"
        secrets.sms.sid = "AC" + String(repeating: "0", count: 32)
        secrets.sms.token = "synthetic"
        secrets.sms.from = "+12025550100"
        secrets.sms.to = "+12025550101"
        let storage = Storage(directory: directory, credentials: { secrets }, saveCredentials: { _ in
            Issue.record("This test must not write credentials.")
        })
        var prefs = Configuration(rules: [])
        prefs.ai.ollamaModel = "fixture:latest"
        prefs.desktop = false
        prefs.smsEnabled = true
        prefs.rules = [AlertRule(name: "Fixture", condition: "Fixture", channels: [.sms])]
        try storage.saveSettings(prefs)
        #expect(!Watcher(storage: storage).canStart)
        prefs.aiConnectionVerified = true
        try storage.saveSettings(prefs)
        let ready = Watcher(storage: storage)
        #expect(ready.canStart)
        #expect(!ready.settings.monitoring)

        prefs.rules[0].channels = [.desktop]
        try storage.saveSettings(prefs)
        #expect(!Watcher(storage: storage).canStart)
    }
}
