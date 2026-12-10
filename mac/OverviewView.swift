import AppKit
import PingMeCore
import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case rules = "Rules"
    case activity = "Activity"
    case settings = "Settings"

    var id: Self { self }

    var icon: String {
        switch self {
        case .overview: return "house"
        case .rules: return "list.bullet"
        case .activity: return "tray"
        case .settings: return "gearshape"
        }
    }
}

struct PingMeMenu: View {
    @ObservedObject var watcher: Watcher
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(watcher.monitoringStatus)
        if let lastCheck = watcher.lastScan {
            Text("Last inbox check: \(lastCheck.formatted(date: .abbreviated, time: .shortened))")
        } else {
            Text("No successful inbox check yet")
        }
        Divider()
        Button("Open PingMe") { showWindow() }
        Button("Check inbox now", action: watcher.checkInboxNow).disabled(!watcher.canCheckNow)
        Button(watcher.monitoringTitle, action: watcher.toggleMonitoring)
            .disabled(!watcher.settings.monitoring && !watcher.canStart)
        Button("Settings…") { showWindow(.settings) }
            .keyboardShortcut(",", modifiers: .command)
        Divider()
        Button("Quit PingMe") { NSApp.terminate(nil) }
    }

    private func showWindow(_ section: AppSection? = nil) {
        if let section { watcher.section = section }
        openWindow(id: "pingme")
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct OverviewView: View {
    @ObservedObject var watcher: Watcher

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("PingMe").font(.largeTitle).fontWeight(.semibold)
                    Text("Your inbox. Your AI. Your rules.").foregroundStyle(.secondary)
                }
                LabeledContent("Monitoring", value: watcher.monitoringStatus)
                LabeledContent("Gmail", value: watcher.gmailReady ? (watcher.connectedEmail ?? "Connected") : "Disconnected")
                LabeledContent("AI provider", value: watcher.settings.ai.provider.title)
                LabeledContent("Model", value: watcher.modelName.isEmpty ? "Choose a model in Settings" : watcher.modelName)
                LabeledContent("Last successful inbox check", value: watcher.lastScan?.formatted(date: .abbreviated, time: .shortened) ?? "None yet")
                HStack {
                    Button(watcher.monitoringTitle, action: watcher.toggleMonitoring)
                        .buttonStyle(.borderedProminent)
                        .disabled(!watcher.settings.monitoring && !watcher.canStart)
                    Button("Check inbox now", action: watcher.checkInboxNow).disabled(!watcher.canCheckNow)
                }
            }
            if watcher.settings.needsOnboarding || !watcher.canMonitor {
                Section("Get started") {
                    step("Connect Gmail", done: watcher.gmailReady, section: .settings)
                    step("Select an AI provider and model", done: watcher.aiReady, section: .settings)
                    step("Test the AI connection", done: watcher.settings.aiConnectionVerified, section: .settings)
                    step("Create and enable a rule", done: watcher.hasEnabledRule, section: .rules)
                    step("Enable a notification channel", done: watcher.notificationReady, section: .settings)
                    if !watcher.canStart {
                        Text("Assign an enabled notification channel to a rule before starting.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section("Most recent scan") {
                if let report = watcher.scanReport {
                    LabeledContent("Inbox messages listed", value: report.listed, format: .number)
                    LabeledContent("Emails fetched", value: report.fetched, format: .number)
                    LabeledContent("Emails classified", value: report.classified, format: .number)
                    LabeledContent("Emails with a verified match", value: report.matched, format: .number)
                    Text(report.checkedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Statistics appear after PingMe checks the inbox.").foregroundStyle(.secondary)
                }
            }
            Section("Recent matches") {
                if watcher.recent.isEmpty {
                    Text("No matched emails yet.").foregroundStyle(.secondary)
                } else {
                    ForEach(watcher.recent.prefix(5)) { entry in
                        LabeledContent(entry.alert.subject.isEmpty ? "(No subject)" : entry.alert.subject,
                                       value: entry.alert.date.formatted(date: .abbreviated, time: .shortened))
                    }
                    Button("View activity") { watcher.section = .activity }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Overview")
    }

    private func step(_ text: String, done: Bool, section: AppSection) -> some View {
        HStack {
            Label(text, systemImage: done ? "checkmark.circle" : "circle")
            Spacer()
            if done {
                Text("Done").foregroundStyle(.secondary)
            } else {
                Button("Open \(section.rawValue)") { watcher.section = section }
            }
        }
    }
}
