import PingMeCore
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    var stopMonitoring: (() -> Void)?

    func applicationWillTerminate(_ notification: Notification) { stopMonitoring?() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}

@main
struct PingMeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var watcher = Watcher()

    var body: some Scene {
        Window("PingMe", id: "pingme") {
            Dashboard(watcher: watcher)
                .frame(minWidth: 720, minHeight: 540)
                .onAppear { delegate.stopMonitoring = { [weak watcher = watcher] in watcher?.stopForQuit() } }
        }
        .defaultSize(width: 900, height: 640)

        MenuBarExtra("PingMe", systemImage: watcher.settings.monitoring ? "bell.badge" : "bell") {
            PingMeMenu(watcher: watcher)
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

    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: Binding<AppSection?>(
                get: { watcher.section }, set: { if let section = $0 { watcher.section = section } }
            )) { section in
                Label(section.rawValue, systemImage: section.icon).tag(section)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 150, ideal: 170)
        } detail: {
            switch watcher.section {
            case .overview: OverviewView(watcher: watcher)
            case .rules: rules
            case .activity: ActivityView(watcher: watcher)
            case .settings: setup
            }
        }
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
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Alert rules").font(.title2.weight(.semibold))
                Spacer()
                Button("Test rules") { form.testingRules = true }
                    .disabled(!watcher.settings.rules.contains(where: \.enabled))
                Button {
                    startEditing(nil)
                } label: { Label("Add rule", systemImage: "plus") }
            }
            if watcher.settings.rules.isEmpty {
                ContentUnavailableView("No rules yet", systemImage: "line.3.horizontal.decrease",
                                       description: Text("Add a rule describing an email you want to hear about."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(watcher.settings.rules) { rule in
                        HStack(alignment: .center, spacing: 10) {
                            Toggle("Enable \(rule.name)", isOn: Binding(get: { rule.enabled }, set: { enabled in
                                var updated = rule
                                updated.enabled = enabled
                                saveRule(updated)
                            }))
                            .labelsHidden()
                            VStack(alignment: .leading) {
                                Text(rule.name).font(.headline)
                                Text(rule.condition).foregroundStyle(.secondary).lineLimit(2)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Button { startEditing(rule) } label: { Image(systemName: "pencil") }
                                .accessibilityLabel("Edit \(rule.name)")
                                .help("Edit rule")
                            Button(role: .destructive) {
                                watcher.saveRules(watcher.settings.rules.filter { $0.id != rule.id })
                            } label: { Image(systemName: "trash") }
                                .accessibilityLabel("Delete \(rule.name)")
                                .help("Delete rule")
                        }
                        .buttonStyle(.borderless)
                        .padding(.vertical, 7)
                    }
                }

            }
        }
        .padding()
        .navigationTitle("Rules")
    }

    private var setup: some View {
        Form {
            Section("Gmail") {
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
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            DeliverySettings(watcher: watcher)
            Section("Privacy") {
                Toggle("Show email subjects in Mac notifications", isOn: Binding(
                    get: { watcher.settings.showNotificationSubject }, set: watcher.setShowNotificationSubject
                ))
                Toggle("Keep verified evidence and deadlines in Activity", isOn: Binding(
                    get: { watcher.settings.retainEvidence }, set: watcher.setRetainEvidence
                ))
                Text("Evidence can contain private email text. Turning this off removes saved excerpts and deadlines from PingMe’s local history.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Background monitoring") {
                Stepper("Polling interval: \(watcher.settings.pollingInterval) seconds", value: Binding(
                    get: { watcher.settings.pollingInterval }, set: watcher.setPollingInterval
                ), in: Configuration.pollingRange, step: 15)
                Toggle("Open PingMe at login", isOn: Binding(
                    get: { [.enabled, .requiresApproval].contains(watcher.loginStatus) },
                    set: { watcher.toggleLogin($0) }
                ))
                if watcher.loginStatus == .requiresApproval {
                    Text("Approve PingMe in System Settings → General → Login Items & Extensions.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("Monitoring continues after you close the window while your Mac is awake and signed in. Quitting PingMe stops monitoring.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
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
        VStack(alignment: .leading, spacing: 14) {
            Text(form.editedRule == nil ? "Add an alert rule" : "Edit alert rule")
                .font(.title2.weight(.semibold))
            Text("Describe the kind of email that should trigger an alert.")
                .foregroundStyle(.secondary)
            TextField("Rule name", text: $form.draft.name)
            TextEditor(text: $form.draft.condition)
                .font(.body)
                .accessibilityLabel("Alert rule")
                .frame(height: 105)
                .padding(5)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
            Toggle("Enabled", isOn: $form.draft.enabled)
            Toggle("Mac notifications", isOn: channelBinding(.desktop))
            Toggle("Twilio SMS", isOn: channelBinding(.sms))
            Text("Channels also need to be enabled in Settings.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { form.editing = false }.keyboardShortcut(.cancelAction)
                Button("Save rule") {
                    var rule = form.draft
                    rule.name = rule.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    rule.condition = rule.condition.trimmingCharacters(in: .whitespacesAndNewlines)
                    saveRule(rule)
                    form.editing = false
                }
                .keyboardShortcut(.defaultAction)
                .disabled(form.draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                          form.draft.condition.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 420)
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

    var body: some View {
        Group {
            Section("AI classification") {
                Picker("AI provider", selection: aiBinding(\.provider)) {
                    ForEach(AIChoice.allCases) { provider in
                        Text(provider.title).tag(provider)
                    }
                }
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
                    Text(connectionStatus).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Alerts") {
                Toggle("Mac notifications", isOn: Binding(get: { watcher.settings.desktop }, set: watcher.setDesktopNotifications))
                Toggle("Show rule names in Mac notifications", isOn: Binding(
                    get: { watcher.settings.showRuleNames }, set: watcher.setShowRuleNames
                ))
                if watcher.settings.desktop {
                    if watcher.notificationPermission == .denied {
                        Text("Allow PingMe in System Settings → Notifications to receive Mac alerts.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else if watcher.notificationPermission == .notDetermined {
                        Button("Allow Mac notifications") { Task { await watcher.requestNotifications() } }
                    }
                }
                Toggle("Send SMS with Twilio", isOn: Binding(
                    get: { watcher.settings.smsEnabled == true }, set: watcher.setSMSNotifications
                ))
                if watcher.settings.smsEnabled == true {
                    TextField("Twilio account SID", text: $form.sms.sid)
                    SecureField("Twilio auth token", text: $form.sms.token)
                    TextField("Twilio number", text: $form.sms.from, prompt: Text("+15551234567"))
                    TextField("Your phone number", text: $form.sms.to, prompt: Text("+15557654321"))
                }
                if !form.key.isEmpty || form.sms != SMSSettings() {
                    Button("Save credentials") {
                        if watcher.saveDeliveryCredentials(key: form.key, sms: form.sms) {
                            form.key = ""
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
            Picker("Ollama model", selection: aiBinding(\.ollamaModel)) {
                Text("Choose a model").tag("")
                if !watcher.settings.ai.ollamaModel.isEmpty, !form.models.contains(watcher.settings.ai.ollamaModel) {
                    Text(watcher.settings.ai.ollamaModel).tag(watcher.settings.ai.ollamaModel)
                }
                ForEach(form.models, id: \.self) { model in Text(model).tag(model) }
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
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var openAISettings: some View {
        Group {
            Toggle("Enable OpenAI cloud classification", isOn: aiBinding(\.cloudAIEnabled))
            TextField("OpenAI model", text: Binding(
                get: { form.openAIModelDraft ?? watcher.settings.ai.openAIModel },
                set: { model in
                    form.openAIModelDraft = model
                    let normalized = model.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard OpenAI.isValidModel(normalized) else { return }
                    aiBinding(\.openAIModel).wrappedValue = normalized
                }
            ))
            SecureField(watcher.hasOpenAIKey ? "Replace saved OpenAI API key" : "OpenAI API key", text: $form.key)
            if watcher.hasOpenAIKey {
                Button("Remove saved OpenAI key") { watcher.removeOpenAIKey() }
            }
            Text("When enabled, PingMe sends your rules, sender, subject, and a body excerpt to OpenAI.")
                .font(.caption).foregroundStyle(.secondary)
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
