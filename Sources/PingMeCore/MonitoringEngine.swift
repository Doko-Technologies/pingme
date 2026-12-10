import Foundation

public struct ScanState: Codable {
    public struct Report: Codable, Equatable {
        public let checkedAt: Date
        public fileprivate(set) var listed = 0
        public fileprivate(set) var fetched = 0
        public fileprivate(set) var classified = 0
        public fileprivate(set) var matched = 0
    }

    public struct ActivityEntry: Identifiable {
        public let id: String
        public let alert: Alert
    }

    public struct Alert: Codable {
        public struct Match: Codable {
            public let id: UUID
            public let name: String
            public fileprivate(set) var evidence: [RuleMatch.Evidence]?
            public fileprivate(set) var deadline: String?
        }

        public enum Delivery: String, Codable {
            case pending, retryPending, submitted, skipped
        }
        public let subject: String
        public let date: Date
        // Preserve the on-disk format used by earlier native builds.
        private var ruleNames: [String: [String]]
        public fileprivate(set) var matches: [Match] = []
        public fileprivate(set) var delivery: [String: Delivery] = [:]
        private var pending: Set<AlertChannel>

        private enum CodingKeys: String, CodingKey { case subject, date, desktop, sms, channels, ruleNames, matches, delivery }

        init(subject: String, date: Date, ruleNames: [String: [String]]) {
            self.subject = subject
            self.date = date
            self.ruleNames = ruleNames
            pending = []
            queue(ruleNames)
        }

        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            subject = try values.decode(String.self, forKey: .subject)
            date = try values.decode(Date.self, forKey: .date)
            ruleNames = try values.decodeIfPresent([String: [String]].self, forKey: .ruleNames) ?? [:]
            matches = try values.decodeIfPresent([Match].self, forKey: .matches) ?? []
            if let channels = try values.decodeIfPresent(Set<AlertChannel>.self, forKey: .channels) {
                pending = channels
            } else {
                pending = []
                if try values.decode(Bool.self, forKey: .desktop) { pending.insert(.desktop) }
                if try values.decode(Bool.self, forKey: .sms) { pending.insert(.sms) }
            }
            delivery = try values.decodeIfPresent([String: Delivery].self, forKey: .delivery) ?? [:]
            for channel in pending where delivery[channel.rawValue] == nil {
                delivery[channel.rawValue] = .pending
            }
        }

        public func encode(to encoder: Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            try values.encode(subject, forKey: .subject)
            try values.encode(date, forKey: .date)
            try values.encode(pending, forKey: .channels)
            try values.encode(ruleNames, forKey: .ruleNames)
            try values.encode(matches, forKey: .matches)
            try values.encode(delivery, forKey: .delivery)
        }

        mutating func queue(_ names: [String: [String]]) {
            for (channel, rules) in names {
                ruleNames[channel] = rules
                delivery[channel] = .pending
                pending.insert(AlertChannel(rawValue: channel))
            }
        }

        func names(for channel: AlertChannel) -> [String] { ruleNames[channel.rawValue] ?? [] }
        func needs(_ channel: AlertChannel) -> Bool { pending.contains(channel) }
        public var matchedRuleNames: [String] {
            Set(matches.map(\.name) + ruleNames.values.flatMap { $0 }).sorted()
        }

        mutating func clear(_ channel: AlertChannel, as status: Delivery) {
            if pending.remove(channel) != nil { delivery[channel.rawValue] = status }
        }

        mutating func failed(_ channel: AlertChannel) {
            if pending.contains(channel) { delivery[channel.rawValue] = .retryPending }
        }
        var isDelivered: Bool { pending.isEmpty }
    }

    var since: Int
    var processed: [String: Int] = [:]
    var alerts: [String: Alert] = [:]
    struct Retry: Codable {
        let unresolved: Set<UUID>
        let queued: Set<AlertChannel>
    }
    var retries: [String: Retry]?
    public fileprivate(set) var lastSuccessfulCheck: Date?
    public fileprivate(set) var lastReport: Report?

    public init(now: Date = Date()) {
        since = Int(now.timeIntervalSince1970) - 601
    }

    public var recent: [Alert] {
        Array(alerts.values.sorted { $0.date > $1.date }.prefix(50))
    }

    public var activity: [ActivityEntry] {
        alerts.map { ActivityEntry(id: $0.key, alert: $0.value) }
            .sorted { $0.alert.date > $1.alert.date }.prefix(50).map { $0 }
    }

    @discardableResult
    public mutating func clearActivityDetails() -> Bool {
        var changed = false
        for id in Array(alerts.keys) {
            guard var alert = alerts[id] else { continue }
            for index in alert.matches.indices {
                guard alert.matches[index].evidence != nil || alert.matches[index].deadline != nil else { continue }
                alert.matches[index].evidence = nil
                alert.matches[index].deadline = nil
                changed = true
            }
            alerts[id] = alert
        }
        return changed
    }

    @discardableResult
    public mutating func confirmSubmission(messageID: String, channel: AlertChannel) -> Bool {
        guard alerts[messageID]?.needs(channel) == true else { return false }
        alerts[messageID]?.clear(channel, as: .submitted)
        return true
    }

    public mutating func clearPending(_ channel: AlertChannel) {
        for id in Array(alerts.keys) { alerts[id]?.clear(channel, as: .skipped) }
    }
}

@MainActor
public struct MonitoringEngine {
    public init() {}

    static let pendingAlertLimit = 500

    public func scan(
        email: any EmailProvider, ai: any AIProvider, notifications: [any NotificationProvider],
        rules: [AlertRule], state: inout ScanState, now: Date = Date(), retainEvidence: Bool = false,
        verify: () throws -> Void, recordSubmission: ((String, AlertChannel) throws -> Void)? = nil,
        save: (ScanState) throws -> Void
    ) async throws {
        let timestamp = Int(now.timeIntervalSince1970)
        let channels = Set(notifications.map(\.channel))
        var issue: Error?
        var pageToken: String?
        var attempted: Set<String> = []
        var listed: Set<String> = []
        var report = ScanState.Report(checkedAt: now)
        func hasActiveDelivery(_ alert: ScanState.Alert?) -> Bool {
            guard let alert else { return false }
            return channels.contains(where: alert.needs)
        }
        var pendingCount = state.alerts.values.filter { hasActiveDelivery($0) }.count
        let backlog = ClassificationFailure("Pending notification backlog is full. Check notification settings. PingMe will resume classification as alerts are submitted.")
        try verify()
        try save(state)
        do {
            guard pendingCount < Self.pendingAlertLimit else { throw backlog }
            repeat {
                let page = try await email.messages(after: min(state.since, timestamp), pageToken: pageToken)
                try verify()
                listed.formUnion(page.ids)
                report.listed = listed.count
                for id in page.ids where state.processed[id] == nil && attempted.insert(id).inserted {
                    guard pendingCount < Self.pendingAlertLimit else { throw backlog }
                    do {
                        let excerpt = try await email.excerpt(for: id)
                        try verify()
                        guard let excerpt else {
                            if state.retries?[id] != nil {
                                var updated = state
                                updated.retries?.removeValue(forKey: id)
                                try save(updated)
                                state = updated
                            }
                            continue
                        }
                        report.fetched += 1
                        let retry = state.retries?[id]
                        let active = retry.map { pending in rules.filter { pending.unresolved.contains($0.id) } } ?? rules
                        let outcome = try await ai.classifyOutcome(excerpt, against: active)
                        try verify()
                        var updated = state
                        let ids = Set(outcome.matches.map(\.id))
                        let alreadyQueued = retry?.queued ?? []
                        var names: [String: [String]] = [:]
                        for rule in active where ids.contains(rule.id) {
                            for channel in rule.channels.intersection(channels).subtracting(alreadyQueued) {
                                names[channel.rawValue, default: []].append(rule.name)
                            }
                        }
                        if !outcome.matches.isEmpty {
                            report.matched += 1
                            var alert = updated.alerts[id] ?? ScanState.Alert(subject: excerpt.subject, date: now, ruleNames: [:])
                            alert.queue(names)
                            for match in outcome.matches {
                                guard let rule = active.first(where: { $0.id == match.id }),
                                      !alert.matches.contains(where: { $0.id == match.id }) else { continue }
                                alert.matches.append(ScanState.Alert.Match(id: rule.id, name: rule.name,
                                                                          evidence: retainEvidence ? match.evidence : nil,
                                                                          deadline: retainEvidence ? match.deadline : nil))
                            }
                            updated.alerts[id] = alert
                        }
                        if let error = outcome.issue {
                            var retries = updated.retries ?? [:]
                            let queued = alreadyQueued.union(names.keys.map(AlertChannel.init(rawValue:)))
                            retries[id] = ScanState.Retry(unresolved: outcome.unresolvedRuleIDs, queued: queued)
                            updated.retries = retries
                            issue = issue ?? error
                        } else {
                            updated.retries?.removeValue(forKey: id)
                            updated.processed[id] = timestamp
                            if active.contains(where: \.enabled) { report.classified += 1 }
                        }
                        try save(updated)
                        if !hasActiveDelivery(state.alerts[id]), hasActiveDelivery(updated.alerts[id]) {
                            pendingCount += 1
                        }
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
                state.lastSuccessfulCheck = now
                state.since = max(state.since, timestamp - 600)
                state.processed = state.processed.filter { $0.value >= state.since }
            }
        } catch {
            try verify()
            issue = (error as? ScanStoppingError)?.stopsScan == true ? error : (issue ?? error)
        }

        state.lastReport = report
        for id in Array(state.alerts.keys) {
            for provider in notifications {
                guard let alert = state.alerts[id], alert.needs(provider.channel) else { continue }
                do {
                    try verify()
                    try await provider.submit(messageID: id, subject: alert.subject, ruleNames: alert.names(for: provider.channel))
                    // A successful external submission cannot be canceled. Record it before checking for
                    // cancellation, using the caller's latest state when preferences can change during the await.
                    try recordSubmission?(id, provider.channel)
                    state.confirmSubmission(messageID: id, channel: provider.channel)
                    if recordSubmission == nil { try save(state) }
                    try verify()
                } catch {
                    try verify()
                    state.alerts[id]?.failed(provider.channel)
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
