import Foundation
import PingMeCore
import Testing

@MainActor
struct ActivityTests {
    @Test
    func scanPersistsRealCountsAndRetriedDeliveryStatus() async throws {
        let rule = AlertRule(name: "Fixture", condition: "Match an explicit deadline.", channels: [.desktop])
        let email = EmailExcerpt(subject: "Fixture", sender: "fixture@example.invalid", body: "Submit by Friday.")
        let classifier = ActivityClassifier(id: rule.id)
        let notifier = ActivityNotifier()
        let now = Date()
        var state = ScanState(now: now)
        var snapshot = Data()
        let save: (ScanState) throws -> Void = { snapshot = try JSONEncoder().encode($0) }
        do {
            try await MonitoringEngine().scan(email: ActivityInbox(email: email), ai: classifier,
                                              notifications: [notifier], rules: [rule], state: &state,
                                              now: now, retainEvidence: true, verify: {}, save: save)
            Issue.record("Expected the channel to request a retry.")
        } catch is ActivityNotifier.Unavailable {
            #expect(state.lastSuccessfulCheck == now)
        }
        state = try JSONDecoder().decode(ScanState.self, from: snapshot)
        #expect(state.lastReport?.listed == 2)
        #expect(state.lastReport?.fetched == 1)
        #expect(state.lastReport?.classified == 1)
        #expect(state.lastReport?.matched == 1)
        let alert = try #require(state.activity.first?.alert)
        #expect(alert.delivery["desktop"] == .retryPending)
        #expect(alert.matches.first?.evidence?.first?.quote == "Submit by Friday.")
        #expect(alert.matches.first?.deadline == "Submit by Friday.")

        notifier.shouldFail = false
        try await MonitoringEngine().scan(email: ActivityInbox(email: email), ai: classifier,
                                          notifications: [notifier], rules: [rule], state: &state,
                                          now: now, retainEvidence: true, verify: {}, save: save)
        #expect(state.lastReport?.listed == 2)
        #expect(state.lastReport?.classified == 0)
        #expect(state.activity.first?.alert.delivery["desktop"] == .submitted)
        #expect(notifier.confirmed == 1)

        state.clearActivityDetails()
        let redacted = try JSONDecoder().decode(ScanState.self, from: JSONEncoder().encode(state))
        #expect(redacted.activity.first?.alert.matchedRuleNames == ["Fixture"])
        #expect(redacted.activity.first?.alert.matches.first?.evidence == nil)
        #expect(redacted.activity.first?.alert.matches.first?.deadline == nil)
        #expect(redacted.activity.first?.alert.delivery["desktop"] == .submitted)
    }

    @Test
    func evidenceRetentionIsOptInAndLegacyRowsHaveHonestStatus() async throws {
        let rule = AlertRule(name: "Fixture", condition: "Match an explicit deadline.", channels: [.desktop])
        let email = EmailExcerpt(subject: "Fixture", sender: "", body: "Submit by Friday.")
        var state = ScanState()
        try await MonitoringEngine().scan(email: ActivityInbox(email: email), ai: ActivityClassifier(id: rule.id),
                                          notifications: [], rules: [rule], state: &state, verify: {}, save: { _ in })
        #expect(state.activity.first?.alert.matches.first?.evidence == nil)
        #expect(state.activity.first?.alert.matches.first?.deadline == nil)
        #expect(state.activity.first?.alert.delivery.isEmpty == true)

        let old = Data(#"{"since":0,"processed":{},"alerts":{"legacy":{"subject":"Fixture","date":0,"desktop":true,"sms":false}}}"#.utf8)
        var legacy = try JSONDecoder().decode(ScanState.self, from: old)
        #expect(legacy.lastReport == nil)
        #expect(legacy.activity.first?.alert.delivery["desktop"] == .pending)
        #expect(legacy.activity.first?.alert.delivery["sms"] == nil)
        legacy.clearPending(.desktop)
        #expect(legacy.activity.first?.alert.delivery["desktop"] == .skipped)
    }
}

private struct ActivityInbox: EmailProvider {
    let email: EmailExcerpt
    func messages(after cutoff: Int, pageToken: String?) async throws -> MessagePage {
        MessagePage(ids: ["match", "match", "gone"])
    }
    func excerpt(for id: String) async throws -> EmailExcerpt? { id == "match" ? email : nil }
}

private struct ActivityClassifier: AIProvider {
    let id: UUID
    func complete(_ request: ClassificationRequest) async throws -> String {
        """
        {"matches":[{"rule_id":"\(id)","evidence":[{"field":"body","quote":"Submit by Friday."}],"deadline":"Friday"}]}
        """
    }
}

@MainActor
private final class ActivityNotifier: NotificationProvider {
    struct Unavailable: Error {}
    let channel = AlertChannel.desktop
    var shouldFail = true
    var confirmed = 0

    func submit(messageID: String, subject: String, ruleNames: [String]) async throws {
        if shouldFail { throw Unavailable() }
        confirmed += 1
    }
}
