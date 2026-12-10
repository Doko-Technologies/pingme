import Foundation

public struct ScanState: Codable {
    public struct Alert: Codable {
        public let subject: String
        public let date: Date
        // Preserve the on-disk format used by earlier native builds.
        private var pending: Set<AlertChannel>

        private enum CodingKeys: String, CodingKey { case subject, date, desktop, sms, channels }

        init(subject: String, date: Date, pending: Set<AlertChannel>) {
            self.subject = subject
            self.date = date
            self.pending = pending
        }

        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            subject = try values.decode(String.self, forKey: .subject)
            date = try values.decode(Date.self, forKey: .date)
            if let channels = try values.decodeIfPresent(Set<AlertChannel>.self, forKey: .channels) {
                pending = channels
            } else {
                pending = []
                if try values.decode(Bool.self, forKey: .desktop) { pending.insert(.desktop) }
                if try values.decode(Bool.self, forKey: .sms) { pending.insert(.sms) }
            }
        }

        public func encode(to encoder: Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            try values.encode(subject, forKey: .subject)
            try values.encode(date, forKey: .date)
            try values.encode(pending, forKey: .channels)
        }

        func needs(_ channel: AlertChannel) -> Bool { pending.contains(channel) }
        mutating func clear(_ channel: AlertChannel) { pending.remove(channel) }
        var isDelivered: Bool { pending.isEmpty }
    }

    var since: Int
    var processed: [String: Int] = [:]
    var alerts: [String: Alert] = [:]

    public init(now: Date = Date()) {
        since = Int(now.timeIntervalSince1970) - 601
    }

    public var recent: [Alert] {
        Array(alerts.values.sorted { $0.date > $1.date }.prefix(50))
    }

    public mutating func clearPending(_ channel: AlertChannel) {
        for id in Array(alerts.keys) { alerts[id]?.clear(channel) }
    }
}

@MainActor
public struct MonitoringEngine {
    public init() {}

    public func scan(
        email: any EmailProvider, ai: any AIProvider, notifications: [any NotificationProvider],
        rules: [String], state: inout ScanState, now: Date = Date(),
        verify: () throws -> Void, save: (ScanState) throws -> Void
    ) async throws {
        let timestamp = Int(now.timeIntervalSince1970)
        let channels = Set(notifications.map(\.channel))
        var issue: Error?
        var pageToken: String?
        try verify()
        try save(state)
        do {
            repeat {
                let page = try await email.messages(after: min(state.since, timestamp), pageToken: pageToken)
                try verify()
                for id in page.ids where state.processed[id] == nil {
                    do {
                        let excerpt = try await email.excerpt(for: id)
                        try verify()
                        guard let excerpt else { continue }
                        let matched = try await ai.matches(excerpt, against: rules)
                        try verify()
                        var updated = state
                        if matched {
                            updated.alerts[id] = ScanState.Alert(subject: excerpt.subject, date: now, pending: channels)
                        }
                        updated.processed[id] = timestamp
                        try save(updated)
                        state = updated
                    } catch {
                        try verify()
                        if (error as? ScanStoppingError)?.stopsScan == true { throw error }
                        issue = issue ?? error
                    }
                }
                pageToken = page.nextPageToken
            } while pageToken != nil
            if issue == nil {
                state.since = max(state.since, timestamp - 600)
                state.processed = state.processed.filter { $0.value >= state.since }
            }
        } catch {
            try verify()
            issue = (error as? ScanStoppingError)?.stopsScan == true ? error : (issue ?? error)
        }

        for id in Array(state.alerts.keys) {
            for provider in notifications {
                guard let alert = state.alerts[id], alert.needs(provider.channel) else { continue }
                do {
                    try verify()
                    try await provider.submit(messageID: id, subject: alert.subject)
                    try verify()
                    state.alerts[id]?.clear(provider.channel)
                    try save(state)
                } catch {
                    try verify()
                    issue = issue ?? error
                }
            }
        }
        let ordered = state.alerts.sorted { $0.value.date > $1.value.date }
        for (id, alert) in ordered.dropFirst(100) where alert.isDelivered {
            state.alerts.removeValue(forKey: id)
        }
        try save(state)
        if let issue { throw issue }
    }
}
