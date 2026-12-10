import Foundation
import PingMeCore
import Testing
@testable import PingMe

struct CredentialTests {
    private let fixture = """
    {"installed":{"client_id":"synthetic.apps.googleusercontent.com","client_secret":"synthetic-fixture"}}
    """

    @Test
    func testValidatesInstalledClientAndRejectsOtherShapes() throws {
        #expect(try GoogleDesktopClient.validated(from: Data(fixture.utf8)).isValid)
        for invalid in [
            fixture.replacingOccurrences(of: "installed", with: "web"),
            fixture.replacingOccurrences(of: "apps.googleusercontent.com", with: "example.invalid"),
            fixture.replacingOccurrences(of: "synthetic-fixture", with: " "),
            fixture.replacingOccurrences(of: "synthetic-fixture", with: ""),
            "{}"
        ] {
            #expect(throws: (any Error).self) { try GoogleDesktopClient.validated(from: Data(invalid.utf8)) }
        }
        #expect(throws: (any Error).self) { try GoogleDesktopClient.validated(from: Data(repeating: 0, count: 65_537)) }
    }

    @Test
    func testMigrationVerifiesWriteBeforeReplacingLegacySettings() throws {
        var keychain = Secrets()
        keychain.openAIKey = "synthetic-openai-value"
        keychain.sms.enabled = true
        let legacy = try GoogleDesktopClient.validated(from: Data(fixture.utf8))
        let prefs = Configuration(rules: ["Keep this rule"])
        var events: [String] = []
        let result = try Storage.migrateSettings(existing: prefs, legacyClient: legacy, readCredentials: {
            events.append("read")
            return keychain
        }, writeCredentials: {
            events.append("keychain")
            keychain = $0
        }, writePreferences: {
            events.append("preferences")
            let clean = try JSONEncoder().encode($0)
            #expect(!(String(decoding: clean, as: UTF8.self).contains("google")))
        })

        #expect(events == ["read", "keychain", "read", "preferences"])
        #expect(result.preferences.rules == prefs.rules)
        #expect(!(result.preferences.ai.cloudAIEnabled))
        #expect(result.preferences.smsEnabled == true)
        #expect(result.secrets.google == legacy)
        #expect(result.secrets.openAIKey == "synthetic-openai-value")
    }

    @Test
    func testMigrationLeavesLegacyFileWhenVerificationFails() throws {
        let legacy = try GoogleDesktopClient.validated(from: Data(fixture.utf8))
        #expect(throws: (any Error).self) { try Storage.migrateSettings(existing: Configuration(rules: []), legacyClient: legacy,
                                                         readCredentials: { Secrets() }, writeCredentials: { _ in },
                                                         writePreferences: { _ in Issue.record("Must keep legacy settings") }) }
    }

    @Test
    func testMigrationCanResumeAfterPreferencesWriteFails() throws {
        enum SaveFailure: Error { case interrupted }
        let client = try GoogleDesktopClient.validated(from: Data(fixture.utf8))
        let prefs = Configuration(rules: ["Keep this too"])
        var keychain = Secrets()
        #expect(throws: (any Error).self) { try Storage.migrateSettings(existing: prefs, legacyClient: client,
                                                         readCredentials: { keychain }, writeCredentials: { keychain = $0 },
                                                         writePreferences: { _ in throw SaveFailure.interrupted }) }
        #expect(keychain.google == client)
        let retry = try Storage.migrateSettings(existing: prefs, legacyClient: client,
                                                readCredentials: { keychain },
                                                writeCredentials: { _ in Issue.record("Already written") },
                                                writePreferences: { _ in })
        #expect(retry.preferences.rules == prefs.rules)
    }
}
