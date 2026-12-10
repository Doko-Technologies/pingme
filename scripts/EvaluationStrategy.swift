import Foundation
import PingMeCore

public enum EvaluationStrategy: String {
    case batch
    case independent

    public struct Failure {
        public let ruleIDs: Set<UUID>
        public let message: String
    }

    public struct Result {
        public let outcome: ClassificationOutcome
        public let invalidResponses: [Failure]
        public let providerFailures: [Failure]
        public let completedRequests: Int
        public let completedLatency: Duration
    }

    private static let evidenceInstructions = """

        Evidence comes only from the email object in the input JSON. The rules array contains
        instructions for deciding what matches. Never quote the rule ID or condition as evidence.
        Copy evidence verbatim from the corresponding email sender, subject, or body field.
        """

    @MainActor
    public func evaluate(_ email: EmailExcerpt, rules: [AlertRule], using provider: any AIProvider,
                         trace: ((Set<UUID>, String) -> Void)? = nil) async -> Result {
        let active = rules.filter(\.enabled)
        let groups = self == .batch ? (active.isEmpty ? [] : [active]) : active.map { [$0] }
        var matches: [RuleMatch] = []
        var unresolved: Set<UUID> = []
        var invalid: [Failure] = []
        var failures: [Failure] = []
        var firstIssue: ClassificationFailure?
        var completed = 0
        var latency: Duration = .zero
        let clock = ContinuousClock()

        // Await each group before starting the next request.
        for group in groups {
            let ids = Set(group.map(\.id))
            let started = clock.now
            do {
                let instructions = ClassificationRequest.instructions + Self.evidenceInstructions
                let request = try ClassificationRequest(email: email, rules: group, systemInstructions: instructions)
                let response = try await provider.complete(request)
                trace?(ids, response)
                let result = try request.assess(response)
                completed += 1
                latency += started.duration(to: clock.now)
                matches.append(contentsOf: result.matches)
                unresolved.formUnion(result.unresolvedRuleIDs)
                if let issue = result.issue {
                    firstIssue = firstIssue ?? issue
                    invalid.append(Failure(ruleIDs: result.unresolvedRuleIDs, message: issue.localizedDescription))
                }
            } catch let error as ClassificationFailure where error.isInvalidResponse {
                completed += 1
                latency += started.duration(to: clock.now)
                unresolved.formUnion(ids)
                firstIssue = firstIssue ?? error
                invalid.append(Failure(ruleIDs: ids, message: error.localizedDescription))
            } catch {
                unresolved.formUnion(ids)
                firstIssue = firstIssue ?? ClassificationFailure(error.localizedDescription)
                failures.append(Failure(ruleIDs: ids, message: error.localizedDescription))
            }
        }
        return Result(outcome: ClassificationOutcome(matches: matches, unresolvedRuleIDs: unresolved, issue: firstIssue),
                      invalidResponses: invalid, providerFailures: failures,
                      completedRequests: completed, completedLatency: latency)
    }
}
