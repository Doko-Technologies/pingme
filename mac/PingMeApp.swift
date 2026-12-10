import AppKit
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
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
                .frame(minWidth: 620, minHeight: 530)
        }
        .defaultSize(width: 720, height: 600)
    }
}

private final class DashboardForm: ObservableObject {
    @Published var selected = "Rules"
    @Published var importing = false
    @Published var draft = ""
    @Published var editedRule: Int?
    @Published var editing = false
}

struct Dashboard: View {
    @ObservedObject var watcher: Watcher
    @StateObject private var form = DashboardForm()

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            TabView(selection: $form.selected) {
                rules.tabItem { Label("Rules", systemImage: "line.3.horizontal.decrease") }.tag("Rules")
                activity.tabItem { Label("Activity", systemImage: "tray") }.tag("Activity")
                setup.tabItem { Label("Settings", systemImage: "gearshape") }.tag("Settings")
            }
            .padding(20)
        }
        .background(.background)
        .disabled(!watcher.storageReady)
        .sheet(isPresented: $form.editing) { ruleEditor }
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
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            watcher.refreshLoginStatus()
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "bell.badge.fill")
                .font(.system(size: 25, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 53, height: 53)
                .background(Color.indigo.gradient, in: RoundedRectangle(cornerRadius: 14))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text("PingMe").font(.system(size: 26, weight: .semibold))
                Text(watcher.scanning ? "Checking Gmail…" : watcher.status)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Button(watcher.settings.monitoring ? "Pause" : "Start monitoring") {
                watcher.setMonitoring(!watcher.settings.monitoring)
            }
            .buttonStyle(.borderedProminent)
            .tint(.indigo)
            .disabled(!watcher.settings.monitoring && !watcher.canMonitor)
        }
        .padding(22)
    }

    private var rules: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Alert rules").font(.title2.weight(.semibold))
                Spacer()
                Button {
                    startEditing(nil)
                } label: { Label("Add rule", systemImage: "plus") }
            }
            if !watcher.canMonitor {
                HStack {
                    Text("Connect Gmail and configure alerts to start monitoring.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Open Settings") { form.selected = "Settings" }
                }
                .padding(12)
                .background(.indigo.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }
            if watcher.settings.rules.isEmpty {
                ContentUnavailableView("No rules yet", systemImage: "line.3.horizontal.decrease",
                                       description: Text("Add a rule describing an email you want to hear about."))
            } else {
                List {
                    ForEach(Array(watcher.settings.rules.enumerated()), id: \.offset) { index, rule in
                        HStack(alignment: .center, spacing: 10) {
                            Image(systemName: "bell").foregroundStyle(.indigo)
                                .accessibilityHidden(true)
                            Text(rule).frame(maxWidth: .infinity, alignment: .leading)
                            Button { startEditing(index) } label: { Image(systemName: "pencil") }
                                .accessibilityLabel("Edit rule \(index + 1)")
                                .help("Edit rule")
                            Button(role: .destructive) {
                                var rules = watcher.settings.rules
                                rules.remove(at: index)
                                watcher.saveRules(rules)
                            } label: { Image(systemName: "trash") }
                                .accessibilityLabel("Delete rule \(index + 1)")
                                .help("Delete rule")
                        }
                        .buttonStyle(.borderless)
                        .padding(.vertical, 7)
                    }
                }
                .scrollContentBackground(.hidden)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
            }
        }
        .padding()
    }

    private var activity: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Recent matches").font(.title2.weight(.semibold))
                    if let scan = watcher.lastScan {
                        Text("Last checked \(scan.formatted(date: .abbreviated, time: .shortened))")
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("Check now") { watcher.checkNow() }
                    .disabled(!watcher.settings.monitoring || !watcher.canMonitor || watcher.scanning)
            }
            if watcher.recent.isEmpty {
                ContentUnavailableView("No matches yet", systemImage: "tray",
                                       description: Text("Emails that match your rules will appear here."))
            } else {
                List(Array(watcher.recent.enumerated()), id: \.offset) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.element.subject.isEmpty ? "(No subject)" : entry.element.subject)
                        Text(entry.element.date.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                .scrollContentBackground(.hidden)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
            }
        }
        .padding()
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
    }

    private func startEditing(_ index: Int?) {
        form.editedRule = index
        form.draft = index.map { watcher.settings.rules[$0] } ?? ""
        form.editing = true
    }

    private var ruleEditor: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(form.editedRule == nil ? "Add an alert rule" : "Edit alert rule")
                .font(.title2.weight(.semibold))
            Text("Describe the kind of email that should trigger an alert.")
                .foregroundStyle(.secondary)
            TextEditor(text: $form.draft)
                .font(.body)
                .accessibilityLabel("Alert rule")
                .frame(height: 105)
                .padding(5)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
            HStack {
                Spacer()
                Button("Cancel") { form.editing = false }.keyboardShortcut(.cancelAction)
                Button("Save rule") {
                    let rule = form.draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    var rules = watcher.settings.rules
                    if let index = form.editedRule { rules[index] = rule } else { rules.append(rule) }
                    watcher.saveRules(rules)
                    form.editing = false
                }
                .keyboardShortcut(.defaultAction)
                .disabled(form.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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
