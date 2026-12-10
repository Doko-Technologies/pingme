import Foundation
import PingMeCore
import Testing
@testable import PingMe

private struct LiveRuleDataset: Decodable {
    struct Example: Decodable {
        let name: String
        let expected: Set<UUID>
        let email: EmailExcerpt
    }

    let rules: [AlertRule]
    let cases: [Example]
}

private struct RuleDataset: Decodable {
    struct Example: Decodable {
        let name: String
        let email: EmailExcerpt
        let expected: Set<UUID>
        let mockResponse: String
        let modelEvaluation: Bool
        let invalid: Bool?
    }

    let rules: [AlertRule]
    let cases: [Example]

    static func load() throws -> Self {
        let url = try #require(Bundle.module.url(forResource: "rule-evaluation", withExtension: "json",
                                                  subdirectory: "Fixtures"))
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }
}

@MainActor
struct RuleEvaluationTests {
    @Test
    func syntheticDatasetValidatesDecisionsAndRejectsInvalidResponses() async throws {
        let dataset = try RuleDataset.load()
        for example in dataset.cases {
            let provider = FixtureClassifier(response: example.mockResponse)
            if example.invalid == true {
                await #expect(throws: ClassificationFailure.self, Comment(rawValue: example.name)) {
                    try await provider.classify(example.email, against: dataset.rules)
                }
            } else {
                let matches = try await provider.classify(example.email, against: dataset.rules)
                #expect(Set(matches.map(\.id)) == example.expected, Comment(rawValue: example.name))
                #expect(matches.allSatisfy { !$0.explanation.isEmpty && !$0.evidence.isEmpty })
                if example.name == "explicit-deadline" {
                    #expect(matches.first?.deadline == "Submit by 2030-05-17 at 17:00 UTC.")
                }
                if example.name == "missing-deadline" {
                    #expect(matches.first?.deadline == nil)
                }
            }
        }
    }

    @Test
    func excludesDisabledRulesAndPrivateRoutingFromClassifierInput() throws {
        let dataset = try RuleDataset.load()
        let request = try ClassificationRequest(email: try #require(dataset.cases.first).email, rules: dataset.rules)
        let json = try #require(JSONSerialization.jsonObject(with: Data(request.input.utf8)) as? [String: Any])
        let rules = try #require(json["rules"] as? [[String: String]])
        #expect(rules.count == 2)
        #expect(rules.allSatisfy { Set($0.keys) == ["id", "condition"] })
        #expect(!request.input.contains(dataset.rules[2].id.uuidString))
    }

    @Test
    func contextLimitFailsBeforeCallingModel() async throws {
        let provider = FixtureClassifier(response: #"{"matches":[]}"#)
        let longRule = AlertRule(name: "Large fixture", condition: String(repeating: "a", count: 25_000))
        let email = EmailExcerpt(subject: "Fixture", sender: "", body: "")
        await #expect(throws: ClassificationFailure.self) {
            try await provider.classify(email, against: [longRule])
        }
        #expect(provider.requests == 0)
        #expect(try await provider.classify(email, against: []).isEmpty)
        #expect(provider.requests == 0)
    }

    @Test
    func multipleMatchesAggregateByChannelAcrossRestart() async throws {
        let dataset = try RuleDataset.load()
        let example = try #require(dataset.cases.first { $0.name == "multiple-with-deadline" })
        let inbox = FixtureInbox(email: example.email)
        let provider = FixtureClassifier(response: example.mockResponse)
        let desktop = FixtureNotifier(channel: .desktop)
        let sms = FixtureNotifier(channel: .sms)
        let now = Date()
        var state = ScanState(now: now)
        var checkpoint = Data()
        let save: (ScanState) throws -> Void = { checkpoint = try JSONEncoder().encode($0) }
        try await MonitoringEngine().scan(email: inbox, ai: provider, notifications: [desktop, sms],
                                          rules: dataset.rules, state: &state, now: now, verify: {}, save: save)
        #expect(desktop.batches == [["Workshop invitations", "Application deadlines"]])
        #expect(sms.batches == [["Workshop invitations"]])
        state = try JSONDecoder().decode(ScanState.self, from: checkpoint)
        try await MonitoringEngine().scan(email: inbox, ai: provider, notifications: [desktop, sms],
                                          rules: dataset.rules, state: &state, now: now, verify: {}, save: save)
        #expect(provider.requests == 1)
        #expect(desktop.batches.count == 1)
        #expect(sms.batches.count == 1)
    }

    @Test
    func normalizedOrShortenedDeadlineUsesVerbatimSource() throws {
        let dataset = try RuleDataset.load()
        let example = try #require(dataset.cases.first { $0.name == "explicit-deadline" })
        let request = try ClassificationRequest(email: example.email, rules: dataset.rules)
        let id = try #require(example.expected.first)
        let response = """
            {"matches":[{"rule_id":"\(id)","evidence":[{"field":"body","quote":"2030-05-17 at 17:00 UTC"}],
            "deadline":"2030-05-17T17:00:00Z"}]}
            """
        #expect(try request.validate(response).first?.deadline == "Submit by 2030-05-17 at 17:00 UTC.")
        let conflict = response.replacingOccurrences(of: "T17:00:00Z", with: "T18:00:00Z")
        #expect(throws: ClassificationFailure.self) { try request.validate(conflict) }
    }

    @Test
    func relativeDeadlineNeverAcquiresAnInventedZone() throws {
        let rule = AlertRule(name: "Deadline", condition: "Match a required application cutoff.")
        let email = EmailExcerpt(subject: "Application", sender: "", body: "Please submit by tomorrow at noon.")
        let request = try ClassificationRequest(email: email, rules: [rule])
        let response = """
            {"matches":[{"rule_id":"\(rule.id)","evidence":[{"field":"body","quote":"tomorrow at noon"}],
            "deadline":"tomorrow at noon UTC"}]}
            """
        #expect(throws: ClassificationFailure.self) { try request.validate(response) }
        let literal = response.replacingOccurrences(of: "tomorrow at noon UTC", with: "tomorrow at noon")
        #expect(try request.validate(literal).first?.deadline == "submit by tomorrow at noon.")
        let foreign = EmailExcerpt(subject: "Application", sender: "", body: "Please submit by tomorrow at noon CET.")
        let foreignRequest = try ClassificationRequest(email: foreign, rules: [rule])
        #expect(throws: ClassificationFailure.self) { try foreignRequest.validate(literal) }
    }

    @Test
    func uncertainDeadlineLeavesItsRuleUnresolvedWithoutDiscardingAnotherRule() throws {
        let regular = AlertRule(name: "Invitation", condition: "Invitations")
        let timed = AlertRule(name: "Deadline", condition: "Confirmed deadlines")
        let email = EmailExcerpt(subject: "You are invited", sender: "", body: "Submit by tomorrow or Friday.")
        let request = try ClassificationRequest(email: email, rules: [regular, timed])
        let response = """
            {"matches":[
              {"rule_id":"\(regular.id)","evidence":[{"field":"subject","quote":"You are invited"}],"deadline":null},
              {"rule_id":"\(timed.id)","evidence":[{"field":"body","quote":"Submit by tomorrow"}],"deadline":"Submit by tomorrow"}
            ]}
            """
        let result = try request.assess(response)
        #expect(result.matches.map(\.id) == [regular.id])
        #expect(result.unresolvedRuleIDs == [timed.id])
        #expect(result.issue?.isInvalidResponse == true)
    }

    @Test
    func unresolvedRuleRetriesAcrossRestartWithoutResubmittingAConfirmedChannel() async throws {
        let regular = AlertRule(name: "Invitation", condition: "Invitations", channels: [.desktop])
        let timed = AlertRule(name: "Deadline", condition: "Application deadlines", channels: [.desktop, .sms])
        let email = EmailExcerpt(subject: "You are invited", sender: "", body: "Submit by Friday.")
        let inbox = FixtureInbox(email: email)
        let desktop = FixtureNotifier(channel: .desktop)
        let sms = FixtureNotifier(channel: .sms)
        let first = FixtureClassifier(response: """
            {"matches":[
              {"rule_id":"\(regular.id)","evidence":[{"field":"subject","quote":"You are invited"}],"deadline":null},
              {"rule_id":"\(timed.id)","evidence":[{"field":"body","quote":"Submit by Monday"}],"deadline":"Submit by Monday"}
            ]}
            """)
        let now = Date()
        var state = ScanState(now: now)
        var checkpoint = Data()
        let save: (ScanState) throws -> Void = { checkpoint = try JSONEncoder().encode($0) }
        await #expect(throws: ClassificationFailure.self) {
            try await MonitoringEngine().scan(email: inbox, ai: first, notifications: [desktop, sms],
                                              rules: [regular, timed], state: &state, now: now, verify: {}, save: save)
        }
        #expect(desktop.batches == [["Invitation"]])
        #expect(sms.batches.isEmpty)
        state = try JSONDecoder().decode(ScanState.self, from: checkpoint)
        let second = FixtureClassifier(response: """
            {"matches":[{"rule_id":"\(timed.id)","evidence":[{"field":"body","quote":"Submit by Friday."}],"deadline":"Friday"}]}
            """)
        try await MonitoringEngine().scan(email: inbox, ai: second, notifications: [desktop, sms],
                                          rules: [regular, timed], state: &state, now: now, verify: {}, save: save)
        #expect(second.inputs.count == 1)
        #expect(second.inputs.first?.contains(regular.id.uuidString) == false)
        #expect(desktop.batches == [["Invitation"]])
        #expect(sms.batches == [["Deadline"]])
        state = try JSONDecoder().decode(ScanState.self, from: checkpoint)
        try await MonitoringEngine().scan(email: inbox, ai: second, notifications: [desktop, sms],
                                          rules: [regular, timed], state: &state, now: now, verify: {}, save: save)
        #expect(second.requests == 1)
    }

    @Test
    func evaluationSuitesHaveDistinctCasesAndOnlyExpectEnabledRules() throws {
        let baseline = try RuleDataset.load()
        var identities = Set(baseline.cases.map { $0.email.subject + "\n" + $0.email.body })
        for (fixture, count) in [("rule-expanded", 50), ("rule-holdout", 15)] {
            let url = try #require(Bundle.module.url(forResource: fixture, withExtension: "json", subdirectory: "Fixtures"))
            let dataset = try JSONDecoder().decode(LiveRuleDataset.self, from: Data(contentsOf: url))
            #expect(dataset.cases.count == count)
            let active = Set(dataset.rules.filter(\.enabled).map(\.id))
            for example in dataset.cases {
                #expect(identities.insert(example.email.subject + "\n" + example.email.body).inserted)
                #expect(example.expected.isSubset(of: active))
            }
        }
    }

    @Test
    func legacyRulesKeepIdentityAndChannelsAcrossSettingsWrites() throws {
        let original = Data(#"{"rules":["Same text","Same text"]}"#.utf8)
        let first = try JSONDecoder().decode(Configuration.self, from: original)
        let legacy = try JSONDecoder().decode(Configuration.self, from: original)
        #expect(first.rules.map(\.id) == legacy.rules.map(\.id))
        #expect(Set(first.rules.map(\.id)).count == 2)
        #expect(first.rules.allSatisfy { $0.enabled && $0.channels == [.desktop, .sms] })

        var edited = first
        edited.rules[0].name = "Edited fixture"
        edited.rules[0].condition = "New condition"
        edited.rules[0].enabled = false
        edited.rules[0].channels = [.desktop]
        let restored = try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(edited))
        #expect(restored.rules == edited.rules)
        #expect(restored.rules[0].id == first.rules[0].id)
    }

}

@MainActor
private final class FixtureClassifier: AIProvider {
    let response: String
    var requests = 0
    var inputs: [String] = []

    init(response: String) { self.response = response }

    func complete(_ request: ClassificationRequest) async throws -> String {
        requests += 1
        inputs.append(request.input)
        return response
    }
}

private struct FixtureInbox: EmailProvider {
    let email: EmailExcerpt

    func messages(after cutoff: Int, pageToken: String?) async throws -> MessagePage {
        MessagePage(ids: ["synthetic-email"])
    }

    func excerpt(for id: String) async throws -> EmailExcerpt? { email }
}

@MainActor
private final class FixtureNotifier: NotificationProvider {
    let channel: AlertChannel
    var batches: [[String]] = []

    init(channel: AlertChannel) { self.channel = channel }

    func submit(messageID: String, subject: String, ruleNames: [String]) async throws {
        batches.append(ruleNames)
    }
}
