import Foundation
import PingMeCore
import Testing
@testable import PingMe

@MainActor
struct SettingsPersistenceTests {
    @Test
    func watcherChangesSurviveRecreationWithoutAKeychainWrite() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        func makeWatcher() -> Watcher {
            Watcher(storage: Storage(directory: directory, credentials: { Secrets() }, saveCredentials: { _ in
                Issue.record("Saving preferences must not write to Keychain.")
            }))
        }

        var first: Watcher? = makeWatcher()
        #expect(first?.storageReady == true)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
        let ai = AISettings(provider: .openAI, ollamaAddress: "http://127.0.0.1:12345",
                            ollamaModel: "fixture:latest", openAIModel: "fixture-cloud-model",
                            cloudAIEnabled: true)
        first?.saveAI(ai)
        first?.setDesktopNotifications(false)
        first?.setSMSNotifications(true)
        first?.setPollingInterval(135)
        first?.setLaunchAtLogin(true, changeRegistration: {})
        first?.saveRules(AlertRule.migrate(["Synthetic rule"]))
        #expect(first?.errorMessage == nil)
        first = nil

        let second = makeWatcher()
        #expect(second.settings.ai == ai)
        #expect(second.settings.pollingInterval == 135)
        #expect(second.settings.desktop == false)
        #expect(second.settings.smsEnabled == true)
        #expect(second.settings.launchAtLogin == true)
        #expect(second.settings.rules.map(\.condition) == ["Synthetic rule"])

        var local = ai
        local.provider = .ollama
        second.saveAI(local)
        let third = makeWatcher()
        #expect(third.settings.ai == local)
        #expect(third.settings.pollingInterval == 135)
    }

    @Test
    func legacySettingsLoadWithoutAWriteAndSurviveNextUpdate() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("settings.json")
        let old = Data(#"{"rules":["Keep legacy rules"],"cloudAIEnabled":true,"desktop":false}"#.utf8)
        try old.write(to: file)
        func makeWatcher() -> Watcher {
            Watcher(storage: Storage(directory: directory, credentials: { Secrets() }, saveCredentials: { _ in
                Issue.record("Loading legacy preferences must not write to Keychain.")
            }))
        }
        let first = makeWatcher()
        #expect(first.settings.ai.provider == .openAI)
        #expect(first.settings.ai.cloudAIEnabled)
        #expect(first.settings.pollingInterval == 60)
        #expect(first.settings.launchAtLogin == nil)
        #expect(try Data(contentsOf: file) == old)

        first.setPollingInterval(90)
        let second = makeWatcher()
        #expect(second.settings.ai == first.settings.ai)
        #expect(second.settings.rules.map(\.condition) == ["Keep legacy rules"])
        #expect(!second.settings.desktop)
        #expect(second.settings.pollingInterval == 90)
    }

    @Test
    func failedLoginRegistrationDoesNotPersistAChange() throws {
        struct RegistrationError: Error {}
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let watcher = Watcher(storage: Storage(directory: directory, credentials: { Secrets() }))
        watcher.setLaunchAtLogin(true) { throw RegistrationError() }
        #expect(watcher.settings.launchAtLogin == nil)
        #expect(watcher.errorMessage != nil)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}
