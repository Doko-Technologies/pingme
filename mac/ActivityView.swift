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
    @Environment(\.pingTheme) private var theme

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
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: PingSpace.medium) {
                PingHeading(title: "Activity", detail: "Matched emails and notification delivery.")
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: PingSpace.small) {
                        searchField
                        deliveryFilter.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: PingSpace.small) {
                        searchField
                        deliveryFilter
                    }
                }
            }
            .frame(maxWidth: 1040, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding([.top, .horizontal], PingSpace.page)
            .padding(.bottom, PingSpace.medium)

            ScrollView {
                LazyVStack(spacing: PingSpace.small) {
                    if watcher.recent.isEmpty {
                        PingCard { PingEmpty(title: "No matches yet", detail: "Emails that match an enabled rule will appear here.", icon: "tray") }
                    } else if visibleEntries.isEmpty {
                        PingCard { PingEmpty(title: "No matching activity", detail: "Try a different search or delivery filter.", icon: "magnifyingglass") }
                    } else {
                        ForEach(visibleEntries) { entry in
                            PingCard {
                                DisclosureGroup {
                                    detail(entry.alert)
                                } label: {
                                    activityLabel(entry.alert)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: 1040)
                .frame(maxWidth: .infinity)
                .padding([.horizontal, .bottom], PingSpace.page)
            }
        }
    }

    private var searchField: some View {
        PingInput { focus in
            HStack(spacing: PingSpace.small) {
                Image(systemName: "magnifyingglass").foregroundStyle(theme.subdued).accessibilityHidden(true)
                TextField("Search subjects and rules", text: $filter.search).focused(focus)
            }
        }
    }

    private var deliveryFilter: some View {
        PingInput { _ in
            Picker("Delivery", selection: $filter.delivery) {
                ForEach(ActivityFilter.Delivery.allCases, id: \.self) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            .pickerStyle(.menu)
        }
    }

    private func activityLabel(_ alert: ScanState.Alert) -> some View {
        HStack(alignment: .top, spacing: PingSpace.small) {
            Image(systemName: "envelope")
                .foregroundStyle(theme.accent)
                .frame(width: 29, height: 29)
                .background(theme.selection, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(alert.subject.isEmpty ? "(No subject)" : alert.subject).font(PingType.label)
                Text(alert.date.formatted(date: .abbreviated, time: .shortened))
                    .font(PingType.detail).foregroundStyle(theme.subdued)
                if !alert.matchedRuleNames.isEmpty {
                    Text(alert.matchedRuleNames.joined(separator: " · "))
                        .font(PingType.detail).foregroundStyle(theme.accent)
                }
                if !alert.delivery.isEmpty {
                    Text(alert.delivery.keys.sorted().compactMap { channel in
                        alert.delivery[channel].map { "\(channel == AlertChannel.desktop.rawValue ? "Mac" : "SMS") · \(deliveryLabel($0))" }
                    }.joined(separator: "  •  "))
                    .font(PingType.detail).foregroundStyle(theme.subdued)
                }
            }
        }
    }

    private func detail(_ alert: ScanState.Alert) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if alert.delivery.isEmpty {
                Text("No delivery status recorded.").foregroundStyle(theme.subdued)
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
                    Text("No evidence saved for this match.").foregroundStyle(theme.subdued)
                }
            } else {
                Text("Verified evidence and deadlines are off in Privacy settings.").foregroundStyle(theme.subdued)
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
