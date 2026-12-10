import Foundation
import PingMeCore
import PingMeEvaluation
import Testing

@MainActor
struct EvaluationStrategyTests {
    private let email = EmailExcerpt(subject: "Synthetic invitation", sender: "fixture@example.invalid",
                                     body: "Submit by Friday.")
    private let invitation = AlertRule(name: "Invitation", condition: "Notify about invitations.")
    private let deadline = AlertRule(name: "Deadline", condition: "Notify about submission deadlines.")
    private let disabled = AlertRule(name: "Disabled", condition: "Ignore this rule.", enabled: false)

    @Test
    func independentUsesOneEnabledRuleAtATimeAndCombinesMatches() async {
        let provider = RecordedProvider(responses: [
            .success(response(for: invitation, field: "subject", quote: email.subject)),
            .success(response(for: deadline, field: "body", quote: email.body, deadline: "Friday"))
        ])
        let result = await EvaluationStrategy.independent.evaluate(email, rules: [invitation, disabled, deadline],
                                                                    using: provider)
        #expect(provider.ruleGroups == [[invitation.id], [deadline.id]])
        #expect(provider.peakConcurrentRequests == 1)
        #expect(provider.instructions.allSatisfy { $0.contains("Never quote the rule ID or condition as evidence") })
        #expect(result.outcome.matches.map(\.id) == [invitation.id, deadline.id])
        #expect(result.outcome.matches.last?.deadline == "Submit by Friday.")
        #expect(result.outcome.issue == nil)
        #expect(result.completedRequests == 2)
    }

    @Test
    func rejectsRuleTextAndForeignIDsWithoutLosingVerifiedSiblings() async {
        for invalid in [
            response(for: invitation, field: "body", quote: invitation.condition),
            response(for: deadline, field: "subject", quote: email.subject)
        ] {
            let provider = RecordedProvider(responses: [
                .success(invalid),
                .success(response(for: deadline, field: "body", quote: email.body))
            ])
            let result = await EvaluationStrategy.independent.evaluate(email, rules: [invitation, deadline],
                                                                        using: provider)
            #expect(result.outcome.matches.map(\.id) == [deadline.id])
            #expect(result.outcome.unresolvedRuleIDs == [invitation.id])
            #expect(result.invalidResponses.first?.ruleIDs == [invitation.id])
            #expect(result.providerFailures.isEmpty)
        }
    }

    @Test
    func batchUsesOneRequestAndIndependentContinuesAfterProviderFailure() async {
        let batch = RecordedProvider(responses: [.success(#"{"matches":[]}"#)])
        let batchResult = await EvaluationStrategy.batch.evaluate(email, rules: [invitation, deadline, disabled],
                                                                  using: batch)
        #expect(batch.ruleGroups == [[invitation.id, deadline.id]])
        #expect(batchResult.completedRequests == 1)
        #expect(batchResult.outcome.matches.isEmpty)

        let independent = RecordedProvider(responses: [
            .failure(ClassificationFailure("Synthetic connection failure")),
            .success(response(for: deadline, field: "body", quote: email.body))
        ])
        let independentResult = await EvaluationStrategy.independent.evaluate(email, rules: [invitation, deadline],
                                                                              using: independent)
        #expect(independentResult.providerFailures.first?.ruleIDs == [invitation.id])
        #expect(independentResult.outcome.matches.map(\.id) == [deadline.id])
        #expect(independentResult.completedRequests == 1)
    }

    private func response(for rule: AlertRule, field: String, quote: String, deadline: String? = nil) -> String {
        let row: [String: Any] = [
            "rule_id": rule.id.uuidString, "evidence": [["field": field, "quote": quote]],
            "deadline": (deadline as Any?) ?? NSNull()
        ]
        return String(decoding: try! JSONSerialization.data(withJSONObject: ["matches": [row]]), as: UTF8.self)
    }
}

@MainActor
private final class RecordedProvider: AIProvider {
    var responses: [Result<String, ClassificationFailure>]
    var ruleGroups: [[UUID]] = []
    var instructions: [String] = []
    var peakConcurrentRequests = 0
    private var inFlight = 0

    init(responses: [Result<String, ClassificationFailure>]) { self.responses = responses }

    func complete(_ request: ClassificationRequest) async throws -> String {
        struct Input: Decodable {
            struct Rule: Decodable { let id: UUID }
            let rules: [Rule]
        }
        let input = try JSONDecoder().decode(Input.self, from: Data(request.input.utf8))
        ruleGroups.append(input.rules.map(\.id))
        instructions.append(request.systemInstructions)
        inFlight += 1
        peakConcurrentRequests = max(peakConcurrentRequests, inFlight)
        defer { inFlight -= 1 }
        await Task.yield()
        guard !responses.isEmpty else { throw ClassificationFailure("Unexpected inference request.") }
        return try responses.removeFirst().get()
    }
}
