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
    @Published private(set) var recent: [ScanState.ActivityEntry] = []
    @Published private(set) var scanReport: ScanState.Report?
    @Published private(set) var macNotificationSettings: MacNotificationSettings?
    @Published private(set) var testingNotification = false
    @Published private(set) var notificationTestResult: String?
    @Published var section: AppSection = .overview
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
        settings = Configuration(rules: [])
        settings.desktop = false
        do {
            let loaded = try storage.loadSettings(defaults: settings)
            settings = loaded.preferences
            secrets = loaded.secrets
            storageReady = true
            if !settings.retainEvidence {
                do { try storage.clearActivityDetails() }
                catch { errorMessage = error.localizedDescription }
            }
            if let file = accountFile {
                applyScanState(try storage.load(ScanState.self, file: file) ?? ScanState())
            }
            if settings.monitoring { checkNow() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func applyScanState(_ state: ScanState) {
        recent = state.activity
        lastScan = state.lastSuccessfulCheck
        scanReport = state.lastReport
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

    var gmailReady: Bool { hasGoogleClient && secrets.refreshToken != nil && connectedEmail != nil }
    var aiReady: Bool { selection.aiConfigured }
    var activeChannels: Set<AlertChannel> {
        var channels: Set<AlertChannel> = []
        if selection.desktop { channels.insert(.desktop) }
        if selection.sms { channels.insert(.sms) }
        return channels
    }
    var authorizedChannels: Set<AlertChannel> {
        var channels = activeChannels
        if notificationPermission != .authorized && notificationPermission != .provisional {
            channels.remove(.desktop)
        }
        return channels
    }
    var modelName: String {
        settings.ai.provider == .ollama ? settings.ai.ollamaModel : settings.ai.openAIModel
    }
    var notificationReady: Bool { !authorizedChannels.isEmpty }
    var hasEnabledRule: Bool { settings.rules.contains(where: \.enabled) }
    var canStart: Bool {
        canMonitor && (!settings.needsOnboarding ||
                       (settings.aiConnectionVerified && hasRule(for: authorizedChannels)))
    }
    var canCheckNow: Bool { !scanning && (settings.monitoring ? canMonitor : canStart) }
    var monitoringTitle: String { settings.monitoring ? "Pause monitoring" : "Start monitoring" }
    var monitoringStatus: String { scanning ? "Checking Gmail…" : status }

    private func hasRule(for channels: Set<AlertChannel>) -> Bool {
        settings.rules.contains { $0.enabled && !$0.channels.isDisjoint(with: channels) }
    }

    private func currentClassifier() throws -> any AIProvider {
        try settings.ai.makeProvider(openAIKey: secrets.openAIKey)
    }

    func testClassifier(_ ai: AISettings, key: String) async throws -> String {
        let suppliedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = try ai.normalized()
        let effectiveKey = suppliedKey.isEmpty ? secrets.openAIKey : suppliedKey
        let provider = try normalized.makeProvider(openAIKey: effectiveKey)
        if let openAI = provider as? OpenAI {
            try await openAI.testConnection()
            try rememberConnectionTest(for: normalized, key: effectiveKey)
            return "OpenAI can access this model. No inference was run."
        }
        let fixture = EmailExcerpt(subject: "Synthetic interview invitation",
                                   sender: "fixture@example.invalid",
                                   body: "Please choose a time for your interview.")
        _ = try await provider.classify(fixture, against: [AlertRule(name: "Fixture", condition: "Match interview invitations.")])
        try rememberConnectionTest(for: normalized, key: "")
        return "Ollama returned a valid classification for the sample email."
    }

    private func rememberConnectionTest(for ai: AISettings, key: String) throws {
        try Task.checkCancellation()
                guard ai == settings.ai, ai.provider != .openAI || key == secrets.openAIKey,
              !settings.aiConnectionVerified else { return }
        var edited = settings
        edited.aiConnectionVerified = true
        try storage.saveSettings(edited)
        settings = edited
    }

    var canMonitor: Bool {
        storageReady && gmailReady && aiReady && hasRule(for: activeChannels)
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
                    applyScanState(try storage.load(ScanState.self, file: file) ?? ScanState())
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
            scanReport = nil
            status = "Gmail disconnected."
            setMonitoring(false)
        } catch { errorMessage = error.localizedDescription }
    }

    func testRules(_ email: EmailExcerpt, rules: [AlertRule]) async throws -> [RuleMatch] {
        try await currentClassifier().classify(email, against: rules)
    }

    func setShowRuleNames(_ enabled: Bool) {
        var edited = settings
        edited.showRuleNames = enabled
        do { try updateMonitoringPreferences(edited) }
        catch { errorMessage = error.localizedDescription }
    }

    func setShowNotificationSubject(_ enabled: Bool) {
        var edited = settings
        edited.showNotificationSubject = enabled
        do { try updateMonitoringPreferences(edited) }
        catch { errorMessage = error.localizedDescription }
    }

    func setRetainEvidence(_ enabled: Bool) {
        var edited = settings
        edited.retainEvidence = enabled
        do {
            try updateMonitoringPreferences(edited)
            if !enabled {
                try storage.clearActivityDetails()
                if let file = accountFile { applyScanState(try storage.load(ScanState.self, file: file) ?? ScanState()) }
            }
        } catch { errorMessage = error.localizedDescription }
    }

    func saveRules(_ rules: [AlertRule]) {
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
            if edited.openAIKey != secrets.openAIKey { try invalidateOpenAIConnectionTest() }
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
            if edited.ai != settings.ai { edited.aiConnectionVerified = false }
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
            if !enabled, let file = accountFile, var inbox = try storage.load(ScanState.self, file: file) {
                inbox.clearPending(.desktop)
                try storage.save(inbox, file: file)
            }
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
        else { worker?.cancel() }
    }

    private func invalidateOpenAIConnectionTest() throws {
        guard settings.ai.provider == .openAI, settings.aiConnectionVerified else { return }
        var edited = settings
        edited.aiConnectionVerified = false
        try update(edited)
    }

    func removeOpenAIKey() {
        do {
            var edited = secrets
            edited.openAIKey = ""
            try invalidateOpenAIConnectionTest()
            try storage.saveCredentials(edited)
            secrets = edited
            revision += 1
            if settings.monitoring { checkNow() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func toggleMonitoring() { setMonitoring(!settings.monitoring) }

    func stopForQuit() {
        worker?.cancel()
        authorization?.cancel()
    }

    func setMonitoring(_ enabled: Bool) {
        guard !enabled || canStart else { return }
        do {
            var edited = settings
            edited.monitoring = enabled
            if enabled { edited.needsOnboarding = false }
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

    func refreshNotificationPermission() async {
        macNotificationSettings = await MacNotificationSettings.read()
    }

    var notificationPermission: UNAuthorizationStatus? { macNotificationSettings?.authorization }

    func requestNotifications() async {
        do {
            let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            await refreshNotificationPermission()
            if !allowed { errorMessage = "Allow PingMe alerts in System Settings → Notifications." }
        } catch {
            await refreshNotificationPermission()
            errorMessage = "macOS could not update notification authorization (code \((error as NSError).code))."
        }
    }

    func sendTestNotification() async {
        guard !testingNotification else { return }
        testingNotification = true
        notificationTestResult = nil
        defer { testingNotification = false }

        let center = UNUserNotificationCenter.current()
        let delegateRegistered = center.delegate is AppDelegate
        let bundleID = Bundle.main.bundleIdentifier ?? "missing"
        let appBundle = Bundle.main.bundleURL.pathExtension == "app"
        macNotificationLog.info("Test started. Bundle ID: \(bundleID, privacy: .public). App bundle: \(appBundle). Delegate registered: \(delegateRegistered).")
        await refreshNotificationPermission()
        do {
            let id = try await MacNotifications().submitTest()
            // Give the immediate request a moment to reach Notification Center.
            try await Task.sleep(for: .seconds(1))
            let pending = await center.pendingNotificationRequests().contains { $0.identifier == id }
            let delivered = await center.deliveredNotifications().contains { $0.request.identifier == id }
            macNotificationLog.info("Test request observed. Pending: \(pending). Listed as delivered: \(delivered).")
            let observation = delivered ? "Listed as delivered by Notification Center."
                : pending ? "Still queued by macOS." : "Absent from pending and delivered lists at the time of the check."
            notificationTestResult = "Request accepted. \(observation) Check whether a banner actually appeared."
        } catch {
            notificationTestResult = "Test could not finish. \(error.localizedDescription)"
        }
        if !delegateRegistered { notificationTestResult?.append(" The foreground delegate was missing.") }
        if !appBundle { notificationTestResult?.append(" Launch the built PingMe.app from Finder.") }
    }

    private func update(_ configuration: Configuration) throws {
        try storage.saveSettings(configuration)
        settings = configuration
        revision += 1
    }

    func checkInboxNow() {
        guard canCheckNow else { return }
        checkNow(once: !settings.monitoring)
    }

    private func checkNow(once: Bool = false) {
        worker?.cancel()
        let previous = worker
        worker = Task {
            await previous?.value
            let interval = settings.pollingInterval
            var scanDelay = interval
            while !Task.isCancelled && (settings.monitoring || once) {
                if canMonitor {
                    scanning = true
                    let currentRevision = revision
                    defer { scanning = false }
                    do {
                        try await scan(revision: currentRevision)
                        scanDelay = interval
                        status = once ? "Inbox checked. Monitoring is paused." : "Monitoring Gmail."
                    } catch is CancellationError {
                        break
                    } catch {
                        if currentRevision == revision {
                            if error is ClassificationFailure {
                                scanDelay = min(scanDelay * 2, max(interval, 300))
                                status = once ? error.localizedDescription : "\(error.localizedDescription) Retrying in \(scanDelay) seconds."
                            } else {
                                scanDelay = interval
                                status = error.localizedDescription
                            }
                        }
                    }
                } else {
                    do {
                        _ = try currentClassifier()
                        status = "Connect Gmail and assign an enabled notification channel to an active rule."
                    } catch {
                        status = error.localizedDescription
                    }
                }
                if once { break }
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
        if selection.desktop { notifications.append(MacNotifications(includeRuleNames: settings.showRuleNames, includeSubject: settings.showNotificationSubject)) }
        if selection.sms { notifications.append(Twilio(credentials: secrets.sms)) }

        defer {
            if revision == expected { applyScanState(inbox) }
        }
        try await MonitoringEngine().scan(
            email: email, ai: classifier, notifications: notifications,
            rules: settings.rules, state: &inbox, retainEvidence: settings.retainEvidence,
            verify: { try self.verify(expected) },
            recordSubmission: { [storage] id, channel in
                guard var latest = try storage.load(ScanState.self, file: file),
                      latest.confirmSubmission(messageID: id, channel: channel) else { return }
                try storage.save(latest, file: file)
            },
            save: { try storage.save($0, file: file) }
        )
    }
}
