import Foundation
import PingMeCore

enum AIChoice: String, Codable, CaseIterable, Identifiable {
    case ollama, openAI

    var id: Self { self }
    var title: String { self == .ollama ? "Ollama" : "OpenAI" }
}

struct AISettings: Codable, Equatable {
    var provider: AIChoice = .ollama
    var ollamaAddress = OllamaProvider.defaultAddress
    var ollamaModel = ""
    var openAIModel = OpenAI.defaultModel
    var cloudAIEnabled = false

    func normalized() throws -> Self {
        var settings = self
        settings.ollamaAddress = ollamaAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        settings.openAIModel = openAIModel.trimmingCharacters(in: .whitespacesAndNewlines)
        switch provider {
        case .ollama:
            _ = try OllamaProvider.endpoint(for: settings.ollamaAddress)
            guard ollamaModel.isEmpty || OllamaProvider.isLocalModelName(ollamaModel) else {
                throw ClassificationFailure("Choose an installed local Ollama model.")
            }
        case .openAI:
            guard OpenAI.isValidModel(settings.openAIModel) else {
                throw ClassificationFailure("Enter a valid OpenAI model ID.")
            }
        }
        return settings
    }

    @MainActor
    func makeProvider(openAIKey: String, transport: HTTPTransport? = nil) throws -> any AIProvider {
        switch provider {
        case .ollama:
            guard OllamaProvider.isLocalModelName(ollamaModel) else {
                throw ClassificationFailure("Choose an installed local Ollama model in Settings.")
            }
            return try OllamaProvider(address: ollamaAddress, model: ollamaModel, transport: transport ?? sendLocalRequest)
        case .openAI:
            guard cloudAIEnabled else {
                throw ClassificationFailure("Enable OpenAI cloud classification in Settings.")
            }
            guard !openAIKey.isEmpty else {
                throw ClassificationFailure("Save an OpenAI API key in Settings.")
            }
            guard OpenAI.isValidModel(openAIModel) else {
                throw ClassificationFailure("Enter a valid OpenAI model ID.")
            }
            return OpenAI(key: openAIKey, model: openAIModel, transport: transport ?? sendRequest)
        }
    }
}
