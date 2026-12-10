import Foundation
import PingMeCore

struct OllamaProvider: AIProvider {
    nonisolated static let defaultAddress = "http://127.0.0.1:11434"

    private let endpoint: URL
    let model: String
    private let transport: HTTPTransport

    init(address: String, model: String = "", transport: @escaping HTTPTransport = sendLocalRequest) throws {
        endpoint = try Self.endpoint(for: address)
        self.model = model
        self.transport = transport
    }

    nonisolated static func endpoint(for address: String) throws -> URL {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: address),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host?.lowercased(),
              ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host),
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.percentEncodedPath.isEmpty || parts.percentEncodedPath == "/",
              parts.port.map({ (1...65535).contains($0) }) ?? true else {
            throw ClassificationFailure("Enter a loopback Ollama address, such as http://127.0.0.1:11434.")
        }
        // Resolve the localhost spelling ourselves so it never goes through DNS.
        parts.host = host == "localhost" ? "127.0.0.1" : (host == "::1" ? "[::1]" : host)
        parts.path = ""
        guard let url = parts.url else { throw ClassificationFailure("The Ollama address is invalid.") }
        return url
    }

    func installedModels() async throws -> [String] {
        struct ModelList: Decodable {
            struct Entry: Decodable {
                let name: String
                let remote_model: String?
                let remote_host: String?
            }
            let models: [Entry]
        }
        let data = try await request("api/tags")
        guard let list = try? JSONDecoder().decode(ModelList.self, from: data) else {
            throw ClassificationFailure("Ollama returned an unreadable model list.")
        }
        return Set(list.models.filter {
            Self.isLocalModelName($0.name) && ($0.remote_model ?? "").isEmpty && ($0.remote_host ?? "").isEmpty
        }.map(\.name)).sorted()
    }

    nonisolated static func isLocalModelName(_ name: String) -> Bool {
        guard !name.isEmpty, name.utf8.count <= 256,
              name.range(of: #"^[A-Za-z0-9][A-Za-z0-9_./:-]*\z"#, options: .regularExpression) != nil else {
            return false
        }
        return !name.lowercased().split(separator: ":").contains { $0 == "cloud" || $0.hasSuffix("-cloud") }
    }

    func complete(_ classification: ClassificationRequest) async throws -> String {
        struct ModelDetails: Decodable {
            struct LocalMetadata: Decodable {}
            let model_info: LocalMetadata?
            let remote_model: String?
            let remote_host: String?
        }
        struct ChatResponse: Decodable {
            struct Message: Decodable { let role: String; let content: String }
            let message: Message
            let done: Bool
            let done_reason: String?
            let remote_model: String?
            let remote_host: String?
        }

        guard Self.isLocalModelName(model) else {
            throw ClassificationFailure("Choose an installed local Ollama model.")
        }
        // Check the current model before sending text. Aliases can hide a cloud model's name.
        let details = try await request("api/show", body: ["model": model])
        guard let modelDetails = try? JSONDecoder().decode(ModelDetails.self, from: details) else {
            throw ClassificationFailure("Ollama returned unreadable model details.")
        }
        guard (modelDetails.remote_model ?? "").isEmpty, (modelDetails.remote_host ?? "").isEmpty else {
            throw ClassificationFailure("Choose a local Ollama model. This model routes to a remote server.")
        }
        guard modelDetails.model_info != nil else {
            throw ClassificationFailure("Ollama did not provide local model metadata.")
        }

        var payload: [String: Any] = [
            "model": model, "stream": false, "truncate": false, "shift": false, "format": ClassificationRequest.schema,
            "messages": [
                ["role": "system", "content": classification.systemInstructions],
                ["role": "user", "content": classification.input]
            ]
        ]
        let data: Data
        do {
            data = try await request("api/chat", body: payload, timeout: 120)
        } catch let failure as HTTPFailure where failure.status == 400 {
            // Older local servers may only support JSON mode. Use the same model and validate the result.
            payload["format"] = "json"
            data = try await request("api/chat", body: payload, timeout: 120, explainBadRequest: true)
        }

        guard let response = try? JSONDecoder().decode(ChatResponse.self, from: data),
              response.done, response.done_reason == nil || response.done_reason == "stop",
              response.message.role == "assistant",
              (response.remote_model ?? "").isEmpty, (response.remote_host ?? "").isEmpty else {
            throw ClassificationFailure("Ollama returned an incomplete or invalid local classification.", isInvalidResponse: true)
        }
        return response.message.content
    }

    private func request(_ route: String, body: [String: Any]? = nil, timeout: TimeInterval = 10,
                         explainBadRequest: Bool = false) async throws -> Data {
        let data = try body.map { try JSONSerialization.data(withJSONObject: $0) }
        do {
            return try await fetch(endpoint.appendingPathComponent(route), service: "Ollama",
                                   body: data, timeout: timeout, transport: transport)
        } catch let failure as HTTPFailure {
            switch failure.status {
            case 400 where route == "api/chat" && !explainBadRequest: throw failure
            case 400: throw ClassificationFailure("Ollama rejected the request. Check that your model supports chat and JSON.")
            case 404 where route != "api/tags":
                throw ClassificationFailure("The selected Ollama model is unavailable. Refresh the list and choose an installed model.")
            case 413: throw ClassificationFailure("The email and enabled rules exceed this Ollama model’s context limit.")
            case 403: throw ClassificationFailure("Ollama refused access to the model. Check that it is local and available.")
            default: throw ClassificationFailure("Ollama returned HTTP \(failure.status). Check that the local server is available.")
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ClassificationFailure(error.localizedDescription)
        }
    }
}
