import PingMeCore
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    var stopMonitoring: (() -> Void)?

    func applicationWillTerminate(_ notification: Notification) { stopMonitoring?() }

    func applicationWillFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        macNotificationLog.info("macOS requested foreground notification presentation.")
        return [.banner, .list, .sound]
    }
}

@main
struct PingMeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var watcher = Watcher()

    var body: some Scene {
        Window("PingMe", id: "pingme") {
            Dashboard(watcher: watcher)
                .frame(minWidth: 710, minHeight: 520)
                .onAppear { delegate.stopMonitoring = { [weak watcher = watcher] in watcher?.stopForQuit() } }
        }
        .defaultSize(width: 950, height: 690)

        MenuBarExtra {
            PingMeMenu(watcher: watcher)
        } label: {
            PingBrand.menuLabel(monitoring: watcher.settings.monitoring)
        }
    }
}

private final class DashboardForm: ObservableObject {
    @Published var importing = false
    @Published var draft = AlertRule(name: "", condition: "", channels: [.desktop])
    @Published var editedRule: UUID?
    @Published var testingRules = false
    @Published var editing = false
}

struct Dashboard: View {
    @ObservedObject var watcher: Watcher
    @StateObject private var form = DashboardForm()
    @AppStorage("pingme.appearance") private var appearance = PingAppearance.system
    @Environment(\.pingTheme) private var theme

    var body: some View {
        HStack(spacing: 0) {
            PingSidebar(watcher: watcher)
            Group {
                switch watcher.section {
                case .overview: OverviewView(watcher: watcher)
                case .rules: rules
                case .activity: ActivityView(watcher: watcher)
                case .settings: setup
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme.background)
        }
        .foregroundStyle(theme.text)
        .font(PingType.body)
        .tint(theme.controlAccent)
        .toggleStyle(PingToggleStyle())
        .background(PingWindowChrome(background: theme.background).allowsHitTesting(false))
        .preferredColorScheme(appearance.colorScheme)
        .disabled(!watcher.storageReady)
        .sheet(isPresented: $form.editing) { ruleEditor }
        .sheet(isPresented: $form.testingRules) { RuleTestView(watcher: watcher) }
        .fileImporter(isPresented: $form.importing, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                watcher.importClient(url)
            case .failure(let error): watcher.errorMessage = error.localizedDescription
            }
        }
        .alert("PingMe", isPresented: Binding(
            get: { watcher.errorMessage != nil },
            set: { if !$0 { watcher.errorMessage = nil } }
        )) {
            Button("OK") { watcher.errorMessage = nil }
        } message: {
            Text(watcher.errorMessage ?? "")
        }
        .task { await watcher.refreshNotificationPermission() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            watcher.refreshLoginStatus()
            Task { await watcher.refreshNotificationPermission() }
        }
    }

    private var rules: some View {
        PingPage {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: PingSpace.small) {
                    rulesHeading
                    Spacer(minLength: PingSpace.medium)
                    ruleActions
                }
                VStack(alignment: .leading, spacing: PingSpace.small) {
                    rulesHeading
                    ruleActions
                }
            }
            if watcher.settings.rules.isEmpty {
                PingCard {
                    PingEmpty(title: "No rules yet", detail: "Add a rule describing the emails you want to hear about.", icon: "list.bullet")
                }
            } else {
                LazyVStack(spacing: PingSpace.small) {
                    ForEach(watcher.settings.rules) { rule in ruleCard(rule) }
                }
            }
        }
    }

    private var rulesHeading: some View {
        PingHeading(title: "Rules", detail: "Decide which emails are worth a notification.")
    }

    private var ruleActions: some View {
        HStack(spacing: PingSpace.small) {
            Button("Test rules") { form.testingRules = true }
                .buttonStyle(PingButtonStyle())
                .disabled(!watcher.settings.rules.contains(where: \.enabled))
            Button { startEditing(nil) } label: { Label("Add rule", systemImage: "plus") }
                .buttonStyle(PingButtonStyle(kind: .primary))
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func ruleCard(_ rule: AlertRule) -> some View {
        PingCard {
            VStack(alignment: .leading, spacing: PingSpace.small) {
                HStack(spacing: PingSpace.xs) {
                    Text(rule.name).font(PingType.section).layoutPriority(1)
                    Spacer(minLength: 0)
                    Toggle("Enable \(rule.name)", isOn: Binding(get: { rule.enabled }, set: { enabled in
                        var updated = rule
                        updated.enabled = enabled
                        saveRule(updated)
                    }))
                    .toggleStyle(PingToggleStyle(showsLabel: false))
                    .accessibilityLabel("Enable \(rule.name)")
                    Button { startEditing(rule) } label: { Image(systemName: "square.and.pencil") }
                        .accessibilityLabel("Edit \(rule.name)").help("Edit rule")
                        .buttonStyle(PingButtonStyle(kind: .quiet))
                    Button(role: .destructive) {
                        watcher.saveRules(watcher.settings.rules.filter { $0.id != rule.id })
                    } label: { Image(systemName: "trash").foregroundStyle(theme.danger) }
                        .accessibilityLabel("Delete \(rule.name)").help("Delete rule")
                        .buttonStyle(PingButtonStyle(kind: .quiet))
                }
                Text(rule.condition).foregroundStyle(theme.subdued).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: PingSpace.xs) {
                    if !rule.enabled { PingStatus(title: "Disabled") }
                    if rule.channels.contains(.desktop) { PingTag(title: "Mac", icon: "macwindow") }
                    if rule.channels.contains(.sms) { PingTag(title: "SMS", icon: "message") }
                    if rule.channels.isEmpty { Text("No channels").font(PingType.detail).foregroundStyle(theme.subdued) }
                }
            }
        }
    }

    private var setup: some View {
        PingPage(compact: true) {
            PingHeading(title: "Settings", detail: "Manage account access, providers, and how PingMe runs.")
            PingSettingsGroup(title: "Gmail", icon: "envelope") {
                if let email = watcher.connectedEmail {
                    LabeledContent("Connected account", value: email)
                    Button("Disconnect Gmail") { watcher.disconnect() }
                } else if watcher.signingIn {
                    HStack {
                        Text("Complete Gmail sign-in in your browser.")
                        Spacer()
                        Button("Cancel") { watcher.cancelSignIn() }
                    }
                } else {
                    Button("Connect Gmail") { watcher.connect() }
                        .disabled(!watcher.hasGoogleClient)
                    Button(!watcher.hasGoogleClient ? "Import Google OAuth file…" : "Change Google OAuth file…") {
                        form.importing = true
                    }
                    if !watcher.hasGoogleClient {
                        Text("Import the Desktop app credentials JSON from Google Cloud.")
                            .font(.caption).foregroundStyle(theme.subdued)
                    }
                }
            }
            DeliverySettings(watcher: watcher)
            PingSettingsGroup(title: "Appearance", icon: "circle.lefthalf.filled") {
                PingSegments(label: "Appearance", options: PingAppearance.allCases, selection: $appearance, title: \.rawValue)
            }
            PingSettingsGroup(title: "Privacy", icon: "lock") {
                Toggle("Show email subjects in Mac notifications", isOn: Binding(
                    get: { watcher.settings.showNotificationSubject }, set: watcher.setShowNotificationSubject
                ))
                Toggle("Keep verified evidence and deadlines in Activity", isOn: Binding(
                    get: { watcher.settings.retainEvidence }, set: watcher.setRetainEvidence
                ))
                Text("Evidence can contain private email text. Turning this off removes saved excerpts and deadlines from PingMe’s local history.")
                    .font(.caption).foregroundStyle(theme.subdued)
            }
            PingSettingsGroup(title: "Monitoring", icon: "clock") {
                Stepper("Polling interval: \(watcher.settings.pollingInterval) seconds", value: Binding(
                    get: { watcher.settings.pollingInterval }, set: watcher.setPollingInterval
                ), in: Configuration.pollingRange, step: 15)
                Toggle("Open PingMe at login", isOn: Binding(
                    get: { [.enabled, .requiresApproval].contains(watcher.loginStatus) },
                    set: { watcher.toggleLogin($0) }
                ))
                if watcher.loginStatus == .requiresApproval {
                    Text("Approve PingMe in System Settings → General → Login Items & Extensions.")
                        .font(.caption).foregroundStyle(theme.subdued)
                }
                Text("Monitoring continues after you close the window while your Mac is awake and signed in. Quitting PingMe stops monitoring.")
                    .font(.caption).foregroundStyle(theme.subdued)
            }
        }
        .buttonStyle(PingButtonStyle())
    }

    private func startEditing(_ rule: AlertRule?) {
        form.editedRule = rule?.id
        form.draft = rule ?? AlertRule(name: "", condition: "", channels: [.desktop])
        form.editing = true
    }

    private func saveRule(_ rule: AlertRule) {
        var rules = watcher.settings.rules
        if let index = rules.firstIndex(where: { $0.id == rule.id }) { rules[index] = rule }
        else { rules.append(rule) }
        watcher.saveRules(rules)
    }

    private func channelBinding(_ channel: AlertChannel) -> Binding<Bool> {
        Binding(get: { form.draft.channels.contains(channel) }, set: { enabled in
            if enabled { form.draft.channels.insert(channel) }
            else { form.draft.channels.remove(channel) }
        })
    }

    private var ruleEditor: some View {
        PingSheet(width: 480) {
            PingHeading(title: form.editedRule == nil ? "New rule" : "Edit rule",
                        detail: "Describe the emails that should trigger an alert.")
            PingInput(label: "Name") { focus in TextField("Rule name", text: $form.draft.name).focused(focus) }
            PingInput(label: "Condition") { focus in
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $form.draft.condition)
                        .accessibilityLabel("Rule condition")
                        .focused(focus)
                        .scrollContentBackground(.hidden)
                        .frame(height: 95)

                    if form.draft.condition.isEmpty {
                        Text("Notify me when I receive an interview invitation or a request to schedule an interview. Ignore promotional emails and newsletters.")
                            .font(PingType.body)
                            .foregroundStyle(theme.subdued)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 8)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            }
            VStack(alignment: .leading, spacing: PingSpace.small) {
                Toggle("Enabled", isOn: $form.draft.enabled)
                Toggle("Mac notifications", isOn: channelBinding(.desktop))
                Toggle("Twilio SMS", isOn: channelBinding(.sms))
            }
            .toggleStyle(PingToggleStyle(checkbox: true))
            Text("Channels also need to be enabled in Settings.").font(.caption).foregroundStyle(theme.subdued)
        } footer: {
            HStack {
                Spacer()
                Button("Cancel") { form.editing = false }.keyboardShortcut(.cancelAction).buttonStyle(PingButtonStyle())
                Button("Save rule") {
                    var rule = form.draft
                    rule.name = rule.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    rule.condition = rule.condition.trimmingCharacters(in: .whitespacesAndNewlines)
                    saveRule(rule)
                    form.editing = false
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(PingButtonStyle(kind: .primary))
                .disabled(form.draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                          form.draft.condition.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }

    }
}

private final class AlertForm: ObservableObject {
    @Published var key = ""
    @Published var sms = SMSSettings()
    @Published var ollamaAddressDraft: String?
    @Published var openAIModelDraft: String?
    @Published var models: [String] = []
    @Published var connectionStatus: String?
    @Published var connectionTask: Task<Void, Never>?
}

struct DeliverySettings: View {
    @ObservedObject var watcher: Watcher
    @StateObject private var form = AlertForm()
    @Environment(\.pingTheme) private var theme

    var body: some View {
        Group {
            PingSettingsGroup(title: "AI provider", icon: "cpu") {
                PingSegments(label: "AI provider", options: AIChoice.allCases, selection: aiBinding(\.provider), title: \.title)
                if watcher.settings.ai.provider == .ollama {
                    ollamaSettings
                } else {
                    openAISettings
                }
                Button("Test connection") {
                    var ai = watcher.settings.ai
                    ai.ollamaAddress = form.ollamaAddressDraft ?? ai.ollamaAddress
                    ai.openAIModel = form.openAIModelDraft ?? ai.openAIModel
                    let key = form.key
                    runConnectionTask { try await watcher.testClassifier(ai, key: key) }
                }
                .disabled(form.connectionTask != nil)
                if let connectionStatus = form.connectionStatus {
                    Text(connectionStatus).font(.caption).foregroundStyle(theme.subdued)
                }
            }
            PingSettingsGroup(title: "Notifications", icon: "bell") {
                Toggle("Mac notifications", isOn: Binding(get: { watcher.settings.desktop }, set: watcher.setDesktopNotifications))
                Toggle("Show rule names in Mac notifications", isOn: Binding(
                    get: { watcher.settings.showRuleNames }, set: watcher.setShowRuleNames
                ))
                if let status = watcher.macNotificationSettings {
                    Text("\(status.authorizationLabel) · \(status.presentationLabel)")
                        .font(.caption).foregroundStyle(theme.subdued)
                }
                if watcher.notificationPermission == .notDetermined {
                    Button("Allow Mac notifications") { Task { await watcher.requestNotifications() } }
                }
                if watcher.notificationPermission == .denied || watcher.macNotificationSettings?.alerts == .disabled ||
                    watcher.macNotificationSettings?.style == UNAlertStyle.none {
                    Text("To see banners, choose Banners or Alerts for PingMe in System Settings → Notifications.")
                        .font(.caption).foregroundStyle(theme.attention)
                }
                Button("Send Test Notification") { Task { await watcher.sendTestNotification() } }
                    .disabled(watcher.testingNotification)
                if let result = watcher.notificationTestResult {
                    Text(result).font(.caption).foregroundStyle(theme.subdued)
                }
                Toggle("Send SMS with Twilio", isOn: Binding(
                    get: { watcher.settings.smsEnabled == true }, set: watcher.setSMSNotifications
                ))
                if watcher.settings.smsEnabled == true {
                    PingInput(label: "Twilio account SID") { focus in TextField("Twilio account SID", text: $form.sms.sid).focused(focus) }
                    PingInput(label: "Twilio auth token") { focus in SecureField("Twilio auth token", text: $form.sms.token).focused(focus) }
                    PingInput(label: "Twilio number") { focus in TextField("Twilio number", text: $form.sms.from, prompt: Text("+15551234567")).focused(focus) }
                    PingInput(label: "Your phone number") { focus in TextField("Your phone number", text: $form.sms.to, prompt: Text("+15557654321")).focused(focus) }
                }
                if form.sms != SMSSettings() {
                    Button("Save SMS credentials") {
                        if watcher.saveDeliveryCredentials(key: "", sms: form.sms) {
                            form.sms = SMSSettings()
                        }
                    }
                }
            }
        }
        .onChange(of: watcher.settings.ai) { resetConnectionStatus() }
        .onChange(of: form.ollamaAddressDraft) { resetConnectionStatus() }
        .onChange(of: form.openAIModelDraft) { resetConnectionStatus() }
        .onChange(of: form.key) { resetConnectionStatus() }
        .onChange(of: watcher.hasOpenAIKey) { resetConnectionStatus() }
        .onDisappear { resetConnectionStatus() }
    }

    private var ollamaSettings: some View {
        Group {
            PingInput(label: "Ollama server address") { focus in
                TextField("Ollama server address", text: Binding(
                    get: { form.ollamaAddressDraft ?? watcher.settings.ai.ollamaAddress },
                    set: { address in
                        form.ollamaAddressDraft = address
                        guard (try? OllamaProvider.endpoint(for: address)) != nil else { return }
                        var ai = watcher.settings.ai
                        let normalized = address.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard normalized != ai.ollamaAddress else { return }
                        ai.ollamaAddress = normalized
                        ai.ollamaModel = ""
                        form.models = []
                        watcher.saveAI(ai)
                    }
            ))
            }
            PingInput(label: "Ollama model") { _ in
                Picker("Ollama model", selection: aiBinding(\.ollamaModel)) {
                    Text("Choose a model").tag("")
                    if !watcher.settings.ai.ollamaModel.isEmpty, !form.models.contains(watcher.settings.ai.ollamaModel) {
                        Text(watcher.settings.ai.ollamaModel).tag(watcher.settings.ai.ollamaModel)
                    }
                    ForEach(form.models, id: \.self) { model in Text(model).tag(model) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
            Button("Refresh installed models") {
                let address = form.ollamaAddressDraft ?? watcher.settings.ai.ollamaAddress
                runConnectionTask {
                    let installed = try await OllamaProvider(address: address).installedModels()
                    try Task.checkCancellation()
                    form.models = installed
                    return installed.isEmpty ? "No local models found. Install a model in Ollama, then refresh."
                        : "Local Ollama models are available."
                }
            }
            .disabled(form.connectionTask != nil)
            Text("PingMe sends rules and email excerpts to Ollama on this Mac. Use a trusted Ollama server with cloud features disabled.")
                .font(.caption).foregroundStyle(theme.subdued)
        }
    }

    private var openAISettings: some View {
        Group {
            Toggle("Enable OpenAI cloud classification", isOn: aiBinding(\.cloudAIEnabled))
            PingInput(label: "OpenAI model") { focus in
                TextField("OpenAI model", text: Binding(
                    get: { form.openAIModelDraft ?? watcher.settings.ai.openAIModel },
                    set: { model in
                        form.openAIModelDraft = model
                        let normalized = model.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard OpenAI.isValidModel(normalized) else { return }
                        aiBinding(\.openAIModel).wrappedValue = normalized
                    }
            ))
            }
            PingInput(label: "OpenAI API key") { focus in
                SecureField(watcher.hasOpenAIKey ? "Replace saved OpenAI API key" : "OpenAI API key", text: $form.key).focused(focus)
            }
            if !form.key.isEmpty {
                Button("Save API key") {
                    if watcher.saveDeliveryCredentials(key: form.key, sms: SMSSettings()) { form.key = "" }
                }
                .buttonStyle(PingButtonStyle(kind: .primary))
            }
            if watcher.hasOpenAIKey {
                Button("Remove saved OpenAI key") { watcher.removeOpenAIKey() }
            }
            Text("When enabled, PingMe sends your rules, sender, subject, and a body excerpt to OpenAI.")
                .font(.caption).foregroundStyle(theme.subdued)
        }
    }

    private func aiBinding<Value>(_ keyPath: WritableKeyPath<AISettings, Value>) -> Binding<Value> {
        Binding(get: { watcher.settings.ai[keyPath: keyPath] }, set: { value in
            var ai = watcher.settings.ai
            ai[keyPath: keyPath] = value
            watcher.saveAI(ai)
        })
    }

    private func runConnectionTask(_ operation: @escaping @MainActor () async throws -> String) {
        form.connectionTask?.cancel()
        form.connectionStatus = "Connecting…"
        form.connectionTask = Task { @MainActor in
            do {
                let status = try await operation()
                try Task.checkCancellation()
                form.connectionStatus = status
            } catch {
                if !Task.isCancelled { form.connectionStatus = error.localizedDescription }
            }
            if !Task.isCancelled { form.connectionTask = nil }
        }
    }

    private func resetConnectionStatus() {
        form.connectionTask?.cancel()
        form.connectionTask = nil
        form.connectionStatus = nil
    }
}
