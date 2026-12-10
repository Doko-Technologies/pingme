import Foundation
import Testing
@testable import PingMeCore

struct MonitoringTests {
    private let interviewRule = AlertRule(id: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!,
                                          name: "Interview", condition: "Interview")
    @Test
    func testMonitoringRequiresConfiguredClassifierAndDeliveryChannel() {
        let noAI = ProviderSelection(aiConfigured: false, desktopEnabled: true,
                                     smsEnabled: false, hasSMSCredentials: true)
        #expect(!noAI.sms)
        #expect(!noAI.canMonitor)
    
        let noDelivery = ProviderSelection(aiConfigured: true, desktopEnabled: false,
                                           smsEnabled: true, hasSMSCredentials: false)
        #expect(!noDelivery.sms)
        #expect(!noDelivery.canMonitor)
    
        let smsOnly = ProviderSelection(aiConfigured: true, desktopEnabled: false,
                                        smsEnabled: true, hasSMSCredentials: true)
        #expect(smsOnly.sms)
        #expect(!smsOnly.desktop)
        #expect(smsOnly.canMonitor)
    }

    @MainActor
    @Test
    func failedClassificationCanBeRetriedByAnotherExplicitlySelectedProvider() async throws {
        let inbox = SyntheticInbox()
        let initial = SyntheticClassifier()
        initial.fail = true
        let replacement = SyntheticClassifier()
        let desktop = RecordingNotifier(channel: .desktop)
        let now = Date(timeIntervalSince1970: 10000)
        var state = ScanState(now: now)
        var checkpoint = Data()
        let save: (ScanState) throws -> Void = { checkpoint = try JSONEncoder().encode($0) }
        do {
            try await MonitoringEngine().scan(email: inbox, ai: initial, notifications: [desktop],
                                              rules: [interviewRule], state: &state, now: now, verify: {}, save: save)
            Issue.record("Expected classifier unavailability.")
        } catch is ClassifierUnavailable {
            #expect(initial.subjects == ["Interview"])
            #expect(replacement.subjects.isEmpty)
            #expect(desktop.submitted.isEmpty)
            #expect(state.processed.isEmpty)
            #expect(state.since == 9399)
        }
        state = try JSONDecoder().decode(ScanState.self, from: checkpoint)
        try await MonitoringEngine().scan(email: inbox, ai: replacement, notifications: [desktop],
                                          rules: [interviewRule], state: &state, now: now, verify: {}, save: save)
        #expect(replacement.subjects == ["Interview", "Newsletter"])
        #expect(desktop.submitted == ["match"])
    }

    @MainActor
    @Test
    func testPaginationMatchesAndDeduplicatesAcrossRestart() async throws {
        let email = SyntheticInbox()
        let ai = SyntheticClassifier()
        let desktop = RecordingNotifier(channel: .desktop)
        let sms = RecordingNotifier(channel: .sms)
        let now = Date(timeIntervalSince1970: 10_000)
        var state = ScanState(now: now)
        var checkpoint = Data()
        let save: (ScanState) throws -> Void = { checkpoint = try JSONEncoder().encode($0) }

        try await MonitoringEngine().scan(email: email, ai: ai, notifications: [desktop, sms],
                                          rules: [interviewRule], state: &state, now: now, verify: {}, save: save)
        #expect(email.fetched == ["match", "other", "deleted"])
        #expect(ai.subjects == ["Interview", "Newsletter"])
        #expect(desktop.submitted == ["match"])
        #expect(sms.submitted == ["match"])
        #expect(state.recent.map(\.subject) == ["Interview"])

        state = try JSONDecoder().decode(ScanState.self, from: checkpoint)
        try await MonitoringEngine().scan(email: email, ai: ai, notifications: [desktop, sms],
                                          rules: [interviewRule], state: &state, now: now.addingTimeInterval(60),
                                          verify: {}, save: save)
        #expect(email.fetched == ["match", "other", "deleted", "deleted"])
        #expect(ai.subjects.count == 2)
        #expect(desktop.submitted == ["match"])
        #expect(sms.submitted == ["match"])
    }

    @MainActor
    @Test
    func testRetriesOnlyTheFailedChannel() async throws {
        let email = SyntheticInbox()
        let ai = SyntheticClassifier()
        let desktop = RecordingNotifier(channel: .desktop)
        let sms = RecordingNotifier(channel: .sms)
        sms.fail = true
        var state = ScanState()
        do {
            try await MonitoringEngine().scan(email: email, ai: ai, notifications: [desktop, sms],
                                              rules: [interviewRule], state: &state, verify: {}, save: { _ in })
            Issue.record("Expected a submission failure")
        } catch is SyntheticFailure {
            #expect(desktop.submitted == ["match"])
            #expect(sms.submitted.isEmpty)
        }
        sms.fail = false
        try await MonitoringEngine().scan(email: email, ai: ai, notifications: [desktop, sms],
                                          rules: [interviewRule], state: &state, verify: {}, save: { _ in })
        #expect(desktop.submitted == ["match"])
        #expect(sms.submitted == ["match"])
        #expect(ai.subjects.count == 2)
    }

    @MainActor
    @Test
    func testLoadsLegacyPendingFlagsAndSendsOnlyThePendingChannel() async throws {
        let contents = """
        {"since":100,"processed":{"match":100,"other":100},"alerts":{
            "match":{"subject":"Interview","date":0,"desktop":false,"sms":true}
        }}
        """
        var state = try JSONDecoder().decode(ScanState.self, from: Data(contents.utf8))
        let desktop = RecordingNotifier(channel: .desktop)
        let sms = RecordingNotifier(channel: .sms)
        try await MonitoringEngine().scan(email: SyntheticInbox(), ai: SyntheticClassifier(),
                                          notifications: [desktop, sms], rules: [interviewRule],
                                          state: &state, now: Date(timeIntervalSince1970: 100),
                                          verify: {}, save: { _ in })
        #expect(desktop.submitted.isEmpty)
        #expect(sms.submitted == ["match"])
    }
}

@MainActor
private final class SyntheticInbox: EmailProvider {
    var fetched: [String] = []

    func messages(after cutoff: Int, pageToken: String?) async throws -> MessagePage {
        pageToken == nil ? MessagePage(ids: ["match", "other"], nextPageToken: "second")
            : MessagePage(ids: ["match", "deleted"])
    }

    func excerpt(for id: String) async throws -> EmailExcerpt? {
        fetched.append(id)
        if id == "deleted" { return nil }
        return EmailExcerpt(subject: id == "match" ? "Interview" : "Newsletter",
                            sender: "fixture@example.invalid", body: "Synthetic email text.")
    }
}

@MainActor
private final class SyntheticClassifier: AIProvider {
    var subjects: [String] = []
    var fail = false

    func complete(_ request: ClassificationRequest) async throws -> String {
        struct Input: Decodable {
            struct Rule: Decodable { let id: UUID; let condition: String }
            let email: EmailExcerpt
            let rules: [Rule]
        }
        let input = try JSONDecoder().decode(Input.self, from: Data(request.input.utf8))
        subjects.append(input.email.subject)
        if fail { throw ClassifierUnavailable() }
        let rows: [[String: Any]] = input.rules.filter { $0.condition == input.email.subject }.map {
            ["rule_id": $0.id.uuidString,
             "evidence": [["field": "subject", "quote": input.email.subject]], "deadline": NSNull()]
        }
        return String(decoding: try JSONSerialization.data(withJSONObject: ["matches": rows]), as: UTF8.self)
    }
}

private struct SyntheticFailure: Error {}

private struct ClassifierUnavailable: ScanStoppingError {
    let stopsScan = true
}

@MainActor
private final class RecordingNotifier: NotificationProvider {
    let channel: AlertChannel
    var submitted: [String] = []
    var fail = false

    init(channel: AlertChannel) { self.channel = channel }

    func submit(messageID: String, subject: String, ruleNames: [String]) async throws {
        if fail { throw SyntheticFailure() }
        submitted.append(messageID)
    }
}
