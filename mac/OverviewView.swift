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
    @Environment(\.pingTheme) private var theme

    var body: some View {
        PingPage(compact: true) {
            PingHeading(title: "Overview", detail: "Your inbox. Your AI. Your rules.")
            hero
            connections
            if watcher.settings.needsOnboarding || !watcher.canMonitor { setup }
            statistics
            recent
        }
    }

    private var hero: some View {
        PingCard(padding: PingSpace.compactSection) {
            VStack(alignment: .leading, spacing: PingSpace.compactCard) {
                PingStatus(title: "Inbox monitoring",
                           tone: watcher.scanning ? .accent : watcher.settings.monitoring ? .positive : .neutral)
                Text(watcher.monitoringStatus)
                    .font(.system(size: 23, weight: .semibold)).tracking(-0.4)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Last successful check · \(watcher.lastScan?.formatted(date: .abbreviated, time: .shortened) ?? "None yet")")
                    .font(PingType.detail).foregroundStyle(theme.subdued)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: PingSpace.small) { monitoringActions }
                    VStack(alignment: .leading, spacing: PingSpace.small) { monitoringActions }
                }
            }
        }
        .overlay(alignment: .leading) {
            Capsule().fill(PingTheme.violet).frame(width: 3, height: 36)
                .padding(.leading, 1).accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var monitoringActions: some View {
        Button(action: watcher.toggleMonitoring) {
            Label(watcher.monitoringTitle, systemImage: watcher.settings.monitoring ? "pause.fill" : "play.fill")
        }
        .buttonStyle(PingButtonStyle(kind: .primary))
        .disabled(!watcher.settings.monitoring && !watcher.canStart)
        Button(action: watcher.checkInboxNow) { Label("Check inbox now", systemImage: "arrow.clockwise") }
            .buttonStyle(PingButtonStyle()).disabled(!watcher.canCheckNow)
    }

    private var connections: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 215), spacing: PingSpace.small)],
                  spacing: PingSpace.small) {
            connection("Gmail", icon: "envelope", detail: watcher.gmailReady ? (watcher.connectedEmail ?? "Connected") : "Disconnected",
                       ready: watcher.gmailReady)
            connection(watcher.settings.ai.provider.title, icon: "cpu",
                       detail: watcher.modelName.isEmpty ? "Choose a model" : watcher.modelName,
                       ready: watcher.aiReady)
        }
    }

    private func connection(_ title: String, icon: String, detail: String, ready: Bool) -> some View {
        PingCard(padding: PingSpace.compactCard) {
            HStack(spacing: PingSpace.small) {
                Image(systemName: icon).foregroundStyle(theme.accent).frame(width: 24).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    PingStatus(title: title, tone: ready ? .positive : .neutral)
                    Text(detail).foregroundStyle(theme.subdued).font(PingType.detail)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
        }
    }

    private var setup: some View {
        PingSettingsGroup(title: "Finish setup", icon: "checklist") {
            step("Connect Gmail", done: watcher.gmailReady, section: .settings)
            step("Select an AI provider and model", done: watcher.aiReady, section: .settings)
            step("Test the AI connection", done: watcher.settings.aiConnectionVerified, section: .settings)
            step("Create and enable a rule", done: watcher.hasEnabledRule, section: .rules)
            step("Enable a notification channel", done: watcher.notificationReady, section: .settings)
            if !watcher.canStart {
                Text("Assign an enabled notification channel to a rule before starting.")
                    .font(PingType.detail).foregroundStyle(theme.subdued)
            }
        }
    }

    private var statistics: some View {
        VStack(alignment: .leading, spacing: PingSpace.small) {
            HStack {
                Text("Most recent scan").font(PingType.section).accessibilityAddTraits(.isHeader)
                Spacer()
                if let report = watcher.scanReport {
                    Text(report.checkedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(PingType.detail).foregroundStyle(theme.subdued)
                }
            }
            if let report = watcher.scanReport {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: PingSpace.small)],
                          spacing: PingSpace.small) {
                    statistic("Listed", value: report.listed)
                    statistic("Fetched", value: report.fetched)
                    statistic("Classified", value: report.classified)
                    statistic("Matched", value: report.matched)
                }
            } else {
                PingCard(padding: PingSpace.compactCard) {
                    Text("Statistics appear after PingMe checks the inbox.")
                        .font(PingType.body).foregroundStyle(theme.subdued)
                }
            }
        }
    }

    private func statistic(_ label: String, value: Int) -> some View {
        PingCard(padding: PingSpace.compactCard) {
            VStack(alignment: .leading, spacing: 4) {
                Text(value, format: .number).font(.system(size: 23, weight: .semibold, design: .monospaced))
                Text(label).font(PingType.detail).foregroundStyle(theme.subdued)
            }
        }
    }

    private var recent: some View {
        VStack(alignment: .leading, spacing: PingSpace.xs) {
            HStack {
                Text("Recent matches").font(PingType.section).accessibilityAddTraits(.isHeader)
                Spacer()
                if !watcher.recent.isEmpty {
                    Button("View activity") { watcher.section = .activity }.buttonStyle(PingButtonStyle(kind: .quiet))
                }
            }
            if watcher.recent.isEmpty {
                PingCard(padding: PingSpace.compactCard) { PingEmpty(title: "No matches yet", detail: "Emails that match an enabled rule will appear here.", icon: "tray") }
            } else {
                PingCard(padding: PingSpace.compactCard) {
                    VStack(alignment: .leading, spacing: PingSpace.compactCard) {
                        ForEach(watcher.recent.prefix(5)) { entry in
                            HStack(alignment: .firstTextBaseline, spacing: PingSpace.small) {
                                Image(systemName: "envelope").foregroundStyle(theme.accent).accessibilityHidden(true)
                                Text(entry.alert.subject.isEmpty ? "(No subject)" : entry.alert.subject).lineLimit(1)
                                Spacer()
                                Text(entry.alert.date.formatted(date: .abbreviated, time: .shortened))
                                    .font(PingType.detail).foregroundStyle(theme.subdued).fixedSize()
                            }
                        }
                    }
                }
            }
        }
    }

    private func step(_ text: String, done: Bool, section: AppSection) -> some View {
        HStack(spacing: PingSpace.small) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(done ? theme.positive : theme.subdued).accessibilityHidden(true)
            Text(text)
            Spacer()
            if done {
                Text("Done").font(PingType.detail).foregroundStyle(theme.subdued)
            } else {
                Button("Open \(section.rawValue)") { watcher.section = section }
                    .buttonStyle(PingButtonStyle(kind: .quiet))
            }
        }
    }
}
