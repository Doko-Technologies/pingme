import Foundation
import PingMeCore

struct OpenAI: AIProvider {
    nonisolated static let defaultModel = "gpt-5-mini"

    private struct Response: Decodable {
        struct Output: Decodable {
            struct Content: Decodable { let type: String; let text: String? }
            let content: [Content]?
        }
        let status: String
        let output: [Output]
    }

    let key: String
    var model = Self.defaultModel
    var transport: HTTPTransport = sendRequest

    nonisolated static func isValidModel(_ model: String) -> Bool {
        model.utf8.count <= 256 &&
            model.range(of: #"^[A-Za-z0-9][A-Za-z0-9_.:-]*\z"#, options: .regularExpression) != nil
    }

    func testConnection() async throws {
        struct Model: Decodable { let id: String }
        guard Self.isValidModel(model) else { throw ClassificationFailure("Enter a valid OpenAI model ID.") }
        let data = try await request("models/" + model)
        guard let response = try? JSONDecoder().decode(Model.self, from: data), response.id == model else {
            throw ClassificationFailure("OpenAI returned an unreadable model response.")
        }
    }

    func complete(_ classification: ClassificationRequest) async throws -> String {
        let body: [String: Any] = [
            "model": model, "store": false, "truncation": "disabled", "input": classification.input,
            "instructions": ClassificationRequest.instructions,
            "text": ["format": ["type": "json_schema", "name": "alert_match", "strict": true,
                                "schema": ClassificationRequest.schema]]
        ]
        let data = try await request("responses", body: JSONSerialization.data(withJSONObject: body))
        guard let response = try? JSONDecoder().decode(Response.self, from: data),
              response.status == "completed",
              let text = response.output.compactMap(\.content).joined().first(where: { $0.type == "output_text" })?.text
        else { throw ClassificationFailure("OpenAI returned no complete classification.") }
        return text
    }

    private func request(_ route: String, body: Data? = nil) async throws -> Data {
        let url = URL(string: "https://api.openai.com/v1/")!.appendingPathComponent(route)
        do {
            return try await fetch(url, service: "OpenAI", authorization: "Bearer " + key,
                                   body: body, transport: transport)
        } catch let failure as HTTPFailure {
            switch failure.status {
            case 401: throw ClassificationFailure("OpenAI rejected the API key. Check the key in Settings.")
            case 429: throw ClassificationFailure("OpenAI rate or quota limit reached. Check your usage or retry later.")
            case 403, 404: throw ClassificationFailure("The OpenAI model is unavailable to this API key.")
            case 400 where failure.code == "context_length_exceeded":
                throw ClassificationFailure("The email and enabled rules exceed this OpenAI model's context limit.")
            case 400 where failure.code == "model_not_found":
                throw ClassificationFailure("The selected OpenAI model is unavailable.")
            case 400: throw ClassificationFailure("OpenAI rejected the request. Choose a model that supports Structured Outputs.")
            default: throw ClassificationFailure("OpenAI returned HTTP \(failure.status).")
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ClassificationFailure(error.localizedDescription)
        }
    }
}
