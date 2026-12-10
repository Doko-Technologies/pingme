import Foundation
import PingMeCore
import Security

struct Storage {
    let directory: URL
    let credentials: () throws -> Secrets
    let saveCredentials: (Secrets) throws -> Void

    init(directory: URL = Self.defaultDirectory,
         credentials: @escaping () throws -> Secrets = Self.readKeychain,
         saveCredentials: @escaping (Secrets) throws -> Void = Self.writeKeychain) {
        self.directory = directory
        self.credentials = credentials
        self.saveCredentials = saveCredentials
    }
    private struct LegacyOAuth: Decodable { let google: GoogleDesktopClient? }

    func loadSettings(defaults: Configuration) throws -> (preferences: Configuration, secrets: Secrets) {
        let data = try read(file: "settings.json")
        let decoder = JSONDecoder()
        return try Self.migrateSettings(
            existing: data.map { try decoder.decode(Configuration.self, from: $0) } ?? defaults,
            legacyClient: data.flatMap { try decoder.decode(LegacyOAuth.self, from: $0).google },
            missingPreferences: data == nil,
            readCredentials: credentials,
            writeCredentials: saveCredentials,
            writePreferences: saveSettings
        )
    }

    static func migrateSettings(
        existing: Configuration, legacyClient: GoogleDesktopClient?, missingPreferences: Bool = false,
        readCredentials: () throws -> Secrets, writeCredentials: (Secrets) throws -> Void,
        writePreferences: (Configuration) throws -> Void
    ) throws -> (preferences: Configuration, secrets: Secrets) {
        var preferences = existing
        var secrets = try readCredentials()
        if missingPreferences, !secrets.openAIKey.isEmpty {
            // A prior key can exist even if its preferences were lost. Require consent again.
            preferences.ai.provider = .openAI
            preferences.ai.cloudAIEnabled = false
        }
        if let legacyClient {
            if secrets.google == nil {
                guard legacyClient.isValid else { throw PingError("The saved Google Desktop OAuth configuration is invalid.") }
                secrets.google = legacyClient
                try writeCredentials(secrets)
            }
            // Re-read before replacing settings. This also handles a retry after a crash or failed file write.
            guard secrets.google == legacyClient, try readCredentials() == secrets else {
                throw PingError("Could not verify the migrated Google OAuth configuration in Keychain.")
            }
        }
        if preferences.smsEnabled == nil { preferences.smsEnabled = secrets.sms.enabled == true }
        if legacyClient != nil || (existing.smsEnabled == nil && secrets.sms.enabled != nil) {
            try writePreferences(preferences)
        }
        return (preferences, secrets)
    }
    static let defaultDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PingMe", isDirectory: true)

    func clearActivityDetails() throws {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        var hadFailure = false
        for file in files.sorted() where file.hasPrefix("inbox-") && file.hasSuffix(".json") {
            do {
                guard var state = try load(ScanState.self, file: file), state.clearActivityDetails() else { continue }
                try save(state, file: file)
            } catch {
                hadFailure = true
            }
        }
        if hadFailure { throw PingError("Could not remove saved evidence from all inbox history files. PingMe will retry on launch.") }
    }

    func saveSettings(_ settings: Configuration) throws {
        try save(settings, file: "settings.json")
    }

    func load<T: Decodable>(_ type: T.Type, file: String) throws -> T? {
        try read(file: file).map { try JSONDecoder().decode(type, from: $0) }
    }

    private func read(file: String) throws -> Data? {
        do {
            return try Data(contentsOf: directory.appendingPathComponent(file))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    func save<T: Encodable>(_ value: T, file: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(value).write(to: directory.appendingPathComponent(file), options: .atomic)
    }

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.pingme.mac.credentials", kSecAttrAccount as String: "default"]
    }

    static func readKeychain() throws -> Secrets {
        var search = query
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(search as CFDictionary, &item)
        if status == errSecItemNotFound { return Secrets() }
        guard status == errSecSuccess, let data = item as? Data else {
            throw PingError("Could not read PingMe credentials from Keychain (\(status)).")
        }
        return try JSONDecoder().decode(Secrets.self, from: data)
    }

    static func writeKeychain(_ credentials: Secrets) throws {
        let data = try JSONEncoder().encode(credentials)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else { throw PingError("Could not save credentials to Keychain (\(added)).") }
        } else if status != errSecSuccess {
            throw PingError("Could not update Keychain credentials (\(status)).")
        }
    }
}

