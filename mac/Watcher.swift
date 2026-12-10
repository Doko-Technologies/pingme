import CryptoKit
import Foundation
import PingMeCore
import ServiceManagement
import SwiftUI
import UserNotifications

@MainActor
final class Watcher: ObservableObject {
    @Published private(set) var settings: Configuration
    @Published private(set) var storageReady = false
    @Published private var secrets = Secrets()
    @Published private(set) var status = "Monitoring is paused."
    @Published private(set) var lastScan: Date?
    @Published private(set) var recent: [ScanState.Alert] = []
    @Published private(set) var signingIn = false
    @Published private(set) var scanning = false
    @Published private(set) var loginStatus = SMAppService.mainApp.status
    @Published var errorMessage: String?

    private let storage: Storage
    private var authorization: Task<Void, Never>?
    private var worker: Task<Void, Never>?
    private var access: (token: String, expires: Date)?
    private var revision = 0

    init(storage: Storage = Storage()) {
        self.storage = storage
        let bundledRules: [String] = Bundle.main.url(forResource: "rules", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []
        settings = Configuration(rules: bundledRules)
        do {
            let loaded = try storage.loadSettings(defaults: settings)
            settings = loaded.preferences
            secrets = loaded.secrets
            storageReady = true
            if let file = accountFile {
                recent = try (storage.load(ScanState.self, file: file) ?? ScanState()).recent
            }
            if settings.monitoring { checkNow() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var accountFile: String? {
        secrets.email.map {
            let hash = Data(SHA256.hash(data: Data($0.lowercased().utf8))).base64URL
            return "inbox-\(hash).json"
        }
    }

    var connectedEmail: String? { secrets.email }
    var hasGoogleClient: Bool { secrets.google != nil }
    var hasOpenAIKey: Bool { !secrets.openAIKey.isEmpty }

    private var selection: ProviderSelection {
        ProviderSelection(aiConfigured: (try? currentClassifier()) != nil,
                          desktopEnabled: settings.desktop, smsEnabled: settings.smsEnabled == true,
                          hasSMSCredentials: secrets.sms.isValid)
    }

    private func currentClassifier() throws -> any AIProvider {
        try settings.ai.makeProvider(openAIKey: secrets.openAIKey)
    }

    func testClassifier(_ ai: AISettings, key: String) async throws -> String {
        let suppliedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let provider = try ai.normalized().makeProvider(openAIKey: suppliedKey.isEmpty ? secrets.openAIKey : suppliedKey)
        if let openAI = provider as? OpenAI {
            try await openAI.testConnection()
            return "OpenAI can access this model. No inference was run."
        }
        let fixture = EmailExcerpt(subject: "Synthetic interview invitation",
                                   sender: "fixture@example.invalid",
                                   body: "Please choose a time for your interview.")
        _ = try await provider.matches(fixture, against: ["Notify me about interview invitations."])
        return "Ollama returned a valid classification for the sample email."
    }

    var canMonitor: Bool {
        hasGoogleClient && secrets.refreshToken != nil && connectedEmail != nil &&
            !settings.rules.isEmpty && selection.canMonitor
    }

    func importClient(_ url: URL) {
        do {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            let data = try file.read(upToCount: GoogleDesktopClient.maximumImportSize + 1) ?? Data()
            let client = try GoogleDesktopClient.validated(from: data)
            guard secrets.refreshToken == nil, authorization == nil else {
                throw PingError("Disconnect Gmail before changing the Google OAuth client.")
            }
            var edited = secrets
            edited.google = client
            try storage.saveCredentials(edited)
            secrets = edited
        } catch { errorMessage = error.localizedDescription }
    }

    func connect() {
        guard authorization == nil, let client = secrets.google else { return }
        signingIn = true
        authorization = Task {
            defer {
                authorization = nil
                signingIn = false
            }
            do {
                let token = try await GoogleSignIn().authorize(client: client)
                guard let refresh = token.refresh_token else {
                    throw PingError("Google did not return background access. Try connecting Gmail again.")
                }
                let profile: Gmail.Profile = try await Gmail(token: token.access_token).get("profile")
                try Task.checkCancellation()
                var edited = secrets
                edited.refreshToken = refresh
                edited.email = profile.emailAddress
                try storage.saveCredentials(edited)
                secrets = edited
                access = (token.access_token, Date().addingTimeInterval(Double(token.expires_in)))
                revision += 1
                if let file = accountFile {
                    recent = try (storage.load(ScanState.self, file: file) ?? ScanState()).recent
                }
                if settings.monitoring { checkNow() }
            } catch is CancellationError {
                return
            } catch { errorMessage = error.localizedDescription }
        }
    }

    func cancelSignIn() { authorization?.cancel() }

    func disconnect() {
        do {
            var edited = secrets
            edited.refreshToken = nil
            edited.email = nil
            try storage.saveCredentials(edited)
            secrets = edited
            access = nil
            revision += 1
            recent = []
            lastScan = nil
            status = "Gmail disconnected."
            setMonitoring(false)
        } catch { errorMessage = error.localizedDescription }
    }

    func saveRules(_ rules: [String]) {
        var edited = settings
        edited.rules = rules
        do {
            try update(edited)
            if settings.monitoring { checkNow() }
        } catch { errorMessage = error.localizedDescription }
    }

    func saveDeliveryCredentials(key: String, sms: SMSSettings) -> Bool {
        var edited = secrets
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKey.isEmpty { edited.openAIKey = trimmedKey }
        if !sms.sid.isEmpty { edited.sms.sid = sms.sid }
        if !sms.token.isEmpty { edited.sms.token = sms.token }
        if !sms.from.isEmpty { edited.sms.from = sms.from }
        if !sms.to.isEmpty { edited.sms.to = sms.to }
        edited.sms.enabled = nil
        if sms != SMSSettings() && !edited.sms.isValid {
            errorMessage = "Enter a Twilio account SID, auth token, and two international phone numbers."
            return false
        }
        do {
            var previousSMS = secrets.sms
            previousSMS.enabled = nil
            if edited.sms != previousSMS, let file = accountFile,
               var inbox = try storage.load(ScanState.self, file: file) {
                inbox.clearPending(.sms)
                try storage.save(inbox, file: file)
            }
            guard edited != secrets else { return true }
            try storage.saveCredentials(edited)
            secrets = edited
            revision += 1
            if settings.monitoring { checkNow() }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func saveAI(_ ai: AISettings) {
        do {
            var edited = settings
            edited.ai = try ai.normalized()
            try updateMonitoringPreferences(edited)
        } catch { errorMessage = error.localizedDescription }
    }

    func setPollingInterval(_ seconds: Int) {
        guard Configuration.pollingRange.contains(seconds) else { return }
        var edited = settings
        edited.pollingInterval = seconds
        do { try updateMonitoringPreferences(edited) }
        catch { errorMessage = error.localizedDescription }
    }

    func setDesktopNotifications(_ enabled: Bool) {
        var edited = settings
        edited.desktop = enabled
        do {
            try updateMonitoringPreferences(edited)
            if enabled { Task { await requestNotifications() } }
        } catch { errorMessage = error.localizedDescription }
    }

    func setSMSNotifications(_ enabled: Bool) {
        var edited = settings
        edited.smsEnabled = enabled
        do {
            if !enabled, let file = accountFile, var inbox = try storage.load(ScanState.self, file: file) {
                inbox.clearPending(.sms)
                try storage.save(inbox, file: file)
            }
            try updateMonitoringPreferences(edited)
        } catch { errorMessage = error.localizedDescription }
    }

    private func updateMonitoringPreferences(_ edited: Configuration) throws {
        guard edited != settings else { return }
        try update(edited)
        if settings.monitoring { checkNow() }
    }

    func removeOpenAIKey() {
        do {
            var edited = secrets
            edited.openAIKey = ""
            try storage.saveCredentials(edited)
            secrets = edited
            revision += 1
            if settings.monitoring { checkNow() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setMonitoring(_ enabled: Bool) {
        do {
            var edited = settings
            edited.monitoring = enabled
            try update(edited)
            if enabled {
                if settings.desktop { Task { await requestNotifications() } }
                checkNow()
            } else {
                worker?.cancel()
                status = "Monitoring is paused."
            }
        } catch { errorMessage = error.localizedDescription }
    }

    func toggleLogin(_ enabled: Bool) {
        setLaunchAtLogin(enabled) {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        }
        refreshLoginStatus()
    }
    
    func setLaunchAtLogin(_ enabled: Bool, changeRegistration: () throws -> Void) {
        do {
            try changeRegistration()
            var edited = settings
            edited.launchAtLogin = enabled
            // ServiceManagement owns registration and can change outside the app.
            try storage.saveSettings(edited)
            settings = edited
        } catch { errorMessage = error.localizedDescription }
    }

    func refreshLoginStatus() { loginStatus = SMAppService.mainApp.status }

    private func requestNotifications() async {
        do {
            let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            if !allowed { errorMessage = "Allow PingMe alerts in System Settings → Notifications." }
        } catch { errorMessage = error.localizedDescription }
    }

    private func update(_ configuration: Configuration) throws {
        try storage.saveSettings(configuration)
        settings = configuration
        revision += 1
    }

    func checkNow() {
        worker?.cancel()
        let previous = worker
        worker = Task {
            await previous?.value
            let interval = settings.pollingInterval
            var scanDelay = interval
            while !Task.isCancelled && settings.monitoring {
                if canMonitor {
                    scanning = true
                    let currentRevision = revision
                    defer { scanning = false }
                    do {
                        try await scan(revision: currentRevision)
                        scanDelay = interval
                        lastScan = Date()
                        status = "Monitoring Gmail."
                    } catch is CancellationError {
                        break
                    } catch {
                        if currentRevision == revision {
                            if error is ClassificationFailure {
                                scanDelay = min(scanDelay * 2, max(interval, 300))
                                status = "\(error.localizedDescription) Retrying in \(scanDelay) seconds."
                            } else {
                                scanDelay = interval
                                status = error.localizedDescription
                            }
                        }
                    }
                } else {
                    do {
                        _ = try currentClassifier()
                        status = "Connect Gmail, add a rule, and enable an alert channel."
                    } catch {
                        status = error.localizedDescription
                    }
                }
                do { try await Task.sleep(for: .seconds(scanDelay)) }
                catch { break }
            }
        }
    }

    private func verify(_ expected: Int) throws {
        try Task.checkCancellation()
        guard revision == expected else { throw CancellationError() }
    }

    private func scan(revision expected: Int) async throws {
        guard let client = secrets.google, let refresh = secrets.refreshToken,
              let file = accountFile else { return }

        let classifier = try currentClassifier()
        var inbox = try storage.load(ScanState.self, file: file) ?? ScanState()
        // Keep the initial cutoff even when refreshing the token fails.
        try storage.save(inbox, file: file)
        if (access?.expires.timeIntervalSinceNow ?? 0) <= 60 {
            let token = try await client.token(["refresh_token": refresh, "grant_type": "refresh_token"])
            try verify(expected)
            access = (token.access_token, Date().addingTimeInterval(Double(token.expires_in)))
        }
        guard let access else { return }
        let email = Gmail(token: access.token, invalidateToken: { [weak self] in
            guard let self, self.revision == expected else { return }
            self.access = nil
        })
        var notifications: [any NotificationProvider] = []
        if selection.desktop { notifications.append(MacNotifications()) }
        if selection.sms { notifications.append(Twilio(credentials: secrets.sms)) }

        defer {
            if revision == expected { recent = inbox.recent }
        }
        try await MonitoringEngine().scan(
            email: email, ai: classifier, notifications: notifications,
            rules: settings.rules, state: &inbox,
            verify: { try self.verify(expected) },
            save: { try storage.save($0, file: file) }
        )
    }
}
