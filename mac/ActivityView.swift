import PingMeCore
import SwiftUI

private final class ActivityFilter: ObservableObject {
    enum Delivery: String, CaseIterable {
        case all = "All"
        case pending = "Pending"
        case submitted = "Submitted"
        case skipped = "Skipped"
    }

    @Published var search = ""
    @Published var delivery: Delivery = .all
}

struct ActivityView: View {
    @ObservedObject var watcher: Watcher
    @StateObject private var filter = ActivityFilter()

    private var visibleEntries: [ScanState.ActivityEntry] {
        watcher.recent.filter { entry in
            let alert = entry.alert
            let text = [alert.subject] + alert.matchedRuleNames
            guard filter.search.isEmpty || text.contains(where: { $0.localizedStandardContains(filter.search) }) else {
                return false
            }
            switch filter.delivery {
            case .all: return true
            case .pending: return alert.delivery.values.contains { $0 == .pending || $0 == .retryPending }
            case .submitted: return alert.delivery.values.contains(.submitted)
            case .skipped: return alert.delivery.values.contains(.skipped)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Delivery", selection: $filter.delivery) {
                    ForEach(ActivityFilter.Delivery.allCases, id: \.self) { value in
                        Text(value.rawValue).tag(value)
                    }
                }
                Spacer()
            }
            .padding()
            if watcher.recent.isEmpty {
                ContentUnavailableView("No matches yet", systemImage: "tray",
                                       description: Text("Emails that match your rules appear here."))
            } else if visibleEntries.isEmpty {
                ContentUnavailableView("No matching activity", systemImage: "magnifyingglass",
                                       description: Text("Change the search text or delivery filter."))
            } else {
                List(visibleEntries) { entry in
                    DisclosureGroup {
                        detail(entry.alert)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.alert.subject.isEmpty ? "(No subject)" : entry.alert.subject).font(.headline)
                            Text(entry.alert.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                            if !entry.alert.matchedRuleNames.isEmpty {
                                Text(entry.alert.matchedRuleNames.joined(separator: ", ")).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .searchable(text: $filter.search, prompt: "Search subjects and rules")
        .navigationTitle("Activity")
    }

    private func detail(_ alert: ScanState.Alert) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if alert.delivery.isEmpty {
                Text("No delivery status recorded.").foregroundStyle(.secondary)
            }
            ForEach(alert.delivery.keys.sorted(), id: \.self) { channel in
                if let status = alert.delivery[channel] {
                    LabeledContent(channel == AlertChannel.desktop.rawValue ? "Mac notification" : "SMS",
                                   value: deliveryLabel(status))
                }
            }
            if watcher.settings.retainEvidence {
                ForEach(alert.matches, id: \.id) { match in
                    if let evidence = match.evidence {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(match.name).font(.headline)
                            ForEach(Array(evidence.enumerated()), id: \.offset) { _, quote in
                                Text("\(quote.field.rawValue.capitalized) — \(quote.quote)").textSelection(.enabled)
                            }
                            if let deadline = match.deadline { LabeledContent("Deadline", value: deadline) }
                        }
                    }
                }
                if !alert.matches.contains(where: { $0.evidence != nil }) {
                    Text("No evidence saved for this match.").foregroundStyle(.secondary)
                }
            } else {
                Text("Verified evidence and deadlines are off in Privacy settings.").foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
    }

    private func deliveryLabel(_ status: ScanState.Alert.Delivery) -> String {
        switch status {
        case .pending: return "Queued"
        case .retryPending: return "Retry pending"
        case .submitted: return "Submitted"
        case .skipped: return "Skipped"
        }
    }
}
