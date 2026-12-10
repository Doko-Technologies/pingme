import Foundation
@testable import PingMeCore
import Testing

@MainActor
struct DeliveryReliabilityTests {
    @Test
    func acceptedDeliverySurvivesCancellationWithoutRestoringPurgedEvidence() async throws {
        let rule = AlertRule(name: "Fixture", condition: "Deadline", channels: [.desktop])
        let email = InboxFixture()
        let provider = ClassifierFixture(rule: rule)
        let notifier = NotifierFixture()
        let now = Date()
        var state = ScanState(now: now)
        var disk = state
        var cancelled = false
        notifier.didSubmit = {
            disk.clearActivityDetails()
            cancelled = true
        }
        await #expect(throws: CancellationError.self) {
            try await MonitoringEngine().scan(
                email: email, ai: provider, notifications: [notifier], rules: [rule], state: &state, now: now,
                retainEvidence: true, verify: { if cancelled { throw CancellationError() } },
                recordSubmission: { id, channel in disk.confirmSubmission(messageID: id, channel: channel) },
                save: { disk = $0 }
            )
        }
        #expect(disk.activity.first?.alert.delivery["desktop"] == .submitted)
        #expect(disk.activity.first?.alert.matches.first?.evidence == nil)
        state = try JSONDecoder().decode(ScanState.self, from: JSONEncoder().encode(disk))
        notifier.didSubmit = {}
        try await MonitoringEngine().scan(email: email, ai: provider, notifications: [notifier], rules: [rule],
                                          state: &state, now: now, verify: {}, save: { _ in })
        #expect(notifier.submissions.count == 1)
    }

    @Test
    func fullBacklogDrainsWithoutMarkingNewMailProcessed() async throws {
        let rule = AlertRule(name: "Fixture", condition: "Deadline", channels: [.desktop])
        let now = Date()
        var state = ScanState(now: now)
        let cutoff = state.since
        for id in 0..<MonitoringEngine.pendingAlertLimit {
            state.alerts[String(id)] = ScanState.Alert(subject: "Pending fixture", date: now,
                                                      ruleNames: ["desktop": ["Fixture"]])
        }
        let notifier = NotifierFixture()
        let provider = ClassifierFixture(rule: rule)
        await #expect(throws: ClassificationFailure.self) {
            try await MonitoringEngine().scan(email: InboxFixture(), ai: provider, notifications: [notifier],
                                              rules: [rule], state: &state, now: now, verify: {}, save: { _ in })
        }
        #expect(state.since == cutoff)
        #expect(state.processed.isEmpty)
        #expect(notifier.submissions.count == MonitoringEngine.pendingAlertLimit)
        try await MonitoringEngine().scan(email: InboxFixture(), ai: provider, notifications: [notifier],
                                          rules: [rule], state: &state, now: now, verify: {}, save: { _ in })
        #expect(state.processed["new-fixture"] != nil)
        #expect(notifier.submissions.last == "new-fixture")
    }
}

private struct InboxFixture: EmailProvider {
    func messages(after cutoff: Int, pageToken: String?) async throws -> MessagePage { MessagePage(ids: ["new-fixture"]) }

    func excerpt(for id: String) async throws -> EmailExcerpt? {
        EmailExcerpt(subject: "Fixture", sender: "fixture@example.invalid", body: "Submit by Friday.")
    }
}

private struct ClassifierFixture: AIProvider {
    let rule: AlertRule

    func complete(_ request: ClassificationRequest) async throws -> String {
        """
        {"matches":[{"rule_id":"\(rule.id)","evidence":[{"field":"body","quote":"Submit by Friday."}],"deadline":"Friday"}]}
        """
    }
}

@MainActor
private final class NotifierFixture: NotificationProvider {
    let channel = AlertChannel.desktop
    var submissions: [String] = []
    var didSubmit: () -> Void = {}

    func submit(messageID: String, subject: String, ruleNames: [String]) async throws {
        submissions.append(messageID)
        didSubmit()
    }
}
