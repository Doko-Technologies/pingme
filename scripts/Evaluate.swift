import Foundation
import PingMeCore

struct EvaluationDataset: Decodable {
    struct Example: Decodable {
        let name: String
        let email: EmailExcerpt
        let expected: Set<UUID>
        let modelEvaluation: Bool
    }

    let rules: [AlertRule]
    let cases: [Example]
}

private actor InferenceCounter {
    private(set) var total = 0
    func record() { total += 1 }
}

@main
enum Evaluate {
    @MainActor
    static func main() async {
        do {
            guard CommandLine.arguments.count == 3 else {
                throw ClassificationFailure("Usage: pingme-eval MODEL FIXTURES_PATH")
            }
            let model = CommandLine.arguments[1]
            guard OllamaProvider.isLocalModelName(model) else {
                throw ClassificationFailure("Choose an installed local Ollama model.")
            }
            let url = URL(fileURLWithPath: CommandLine.arguments[2])
            let dataset = try JSONDecoder().decode(EvaluationDataset.self, from: Data(contentsOf: url))
            let environment = ProcessInfo.processInfo.environment
            guard let strategy = EvaluationStrategy(rawValue: environment["PINGME_EVAL_STRATEGY"] ?? "batch") else {
                throw ClassificationFailure("Use batch or independent for PINGME_EVAL_STRATEGY.")
            }
            let address = environment["PINGME_EVAL_OLLAMA_ADDRESS"] ?? OllamaProvider.defaultAddress
            let counter = InferenceCounter()
            let provider = try OllamaProvider(address: address, model: model) { request in
                if request.url?.path == "/api/chat" { await counter.record() }
                return try await sendLocalRequest(request)
            }
            await run(dataset, provider: provider, strategy: strategy, counter: counter,
                      trace: environment["PINGME_EVAL_TRACE"] == "1")
        } catch {
            FileHandle.standardError.write(Data("Evaluation could not start. \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    @MainActor
    private static func run(_ dataset: EvaluationDataset, provider: any AIProvider, strategy: EvaluationStrategy,
                            counter: InferenceCounter, trace: Bool) async {
        let cases = dataset.cases.filter(\.modelEvaluation)
        let enabledIDs = Set(dataset.rules.filter(\.enabled).map(\.id))
        let names = Dictionary(uniqueKeysWithValues: dataset.rules.map { ($0.id, $0.name) })
        var truePositives = 0
        var trueNegatives = 0
        var falsePositives = 0
        var falseNegatives = 0
        var invalidResponses = 0
        var providerFailures = 0
        var completedRequests = 0
        var latency: Duration = .zero
        var emailLatency: Duration = .zero
        let clock = ContinuousClock()
        let started = clock.now

        func description(_ ids: Set<UUID>) -> String {
            ids.isEmpty ? "no match" : ids.map { names[$0] ?? $0.uuidString }.sorted().joined(separator: ", ")
        }

        func reportFailure(_ example: EvaluationDataset.Example, actual: String) {
            print("FAIL \(example.name)")
            print("  Expected: \(description(example.expected))")
            print("  Actual:   \(actual)")
        }

        for example in cases {
            let requestStart = clock.now
            let printTrace: ((Set<UUID>, String) -> Void)? = trace ? { ids, response in
                if let quoted = try? JSONEncoder().encode(response) {
                    print("RAW \(example.name) [\(description(ids))]: \(String(decoding: quoted, as: UTF8.self))")
                }
            } : nil
            let result = await strategy.evaluate(example.email, rules: dataset.rules, using: provider, trace: printTrace)
            emailLatency += requestStart.duration(to: clock.now)
            completedRequests += result.completedRequests
            latency += result.completedLatency
            invalidResponses += result.invalidResponses.count
            providerFailures += result.providerFailures.count

            let outcome = result.outcome
            let predicted = Set(outcome.matches.map(\.id))
            truePositives += predicted.intersection(example.expected).count
            trueNegatives += enabledIDs.subtracting(predicted.union(example.expected).union(outcome.unresolvedRuleIDs)).count
            falsePositives += predicted.subtracting(example.expected).count
            falseNegatives += example.expected.subtracting(predicted).count
            if predicted != example.expected || outcome.issue != nil {
                reportFailure(example, actual: description(predicted))
                for failure in result.invalidResponses {
                    print("  Invalid [\(description(failure.ruleIDs))]: \(failure.message)")
                }
                for failure in result.providerFailures {
                    print("  Provider failure [\(description(failure.ruleIDs))]: \(failure.message)")
                }
            }
        }

        let duration = started.duration(to: clock.now)
        print("Strategy: \(strategy.rawValue)")
        print("Total inference requests: \(await counter.total)")
        print("Total evaluation cases: \(cases.count)")
        print("True positives: \(truePositives)")
        print("True negatives: \(trueNegatives)")
        print("False positives: \(falsePositives)")
        print("False negatives: \(falseNegatives)")
        print("Precision: \(ratio(truePositives, truePositives + falsePositives))")
        print("Recall: \(ratio(truePositives, truePositives + falseNegatives))")
        print("F1 score: \(ratio(2 * truePositives, 2 * truePositives + falsePositives + falseNegatives))")
        print("Invalid responses: \(invalidResponses)")
        print("Provider failures: \(providerFailures)")
        let average = completedRequests == 0 ? "n/a" : milliseconds(latency, dividedBy: completedRequests)
        print("Average inference latency: \(average)")
        let ruleCount = cases.count * enabledIDs.count
        print("Average latency per email: \(cases.isEmpty ? "n/a" : milliseconds(emailLatency, dividedBy: cases.count))")
        print("Average latency per rule: \(ruleCount == 0 ? "n/a" : milliseconds(emailLatency, dividedBy: ruleCount))")
        print("Total evaluation duration: \(milliseconds(duration))")
    }

    private static func ratio(_ numerator: Int, _ denominator: Int) -> String {
        denominator == 0 ? "n/a" : String(format: "%.3f", Double(numerator) / Double(denominator))
    }

    private static func milliseconds(_ duration: Duration, dividedBy count: Int = 1) -> String {
        let parts = duration.components
        let milliseconds = Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1e15
        return String(format: "%.1f ms", milliseconds / Double(count))
    }
}
