import Foundation
import PingMeCore

struct PingError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

struct HTTPFailure: LocalizedError, ScanStoppingError {
    let service: String
    let status: Int
    let code: String?
    var stopsScan: Bool { [401, 403, 429].contains(status) }
    var errorDescription: String? {
        if code == "invalid_grant" || (service == "Gmail" && status == 401) {
            return "Gmail authorization expired or was rejected. Disconnect and reconnect Gmail in Settings."
        }
        if service == "Gmail" && status == 403 {
            return "Gmail denied access. Check your account permissions and that the Gmail API is enabled."
        }
        if service == "Google" && (code == "invalid_client" || code == "unauthorized_client") {
            return "Google rejected the OAuth client. Import a valid Desktop app credentials file in Settings."
        }
        return "\(service) returned HTTP \(status)."
    }
}

func urlWithQuery(_ url: String, _ values: [String: String]) -> URL {
    var parts = URLComponents(string: url)!
    parts.queryItems = values.sorted(by: { $0.key < $1.key }).map(URLQueryItem.init)
    return parts.url!
}

func formData(_ values: [String: String]) -> Data {
    let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    return Data(values.map { key, value in
        key + "=" + value.addingPercentEncoding(withAllowedCharacters: allowed)!
    }.joined(separator: "&").utf8)
}

typealias HTTPTransport = (URLRequest) async throws -> (Data, URLResponse)

private let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForResource = 60
    return URLSession(configuration: configuration, delegate: ProviderSessionDelegate(), delegateQueue: nil)
}()

func sendRequest(_ request: URLRequest) async throws -> (Data, URLResponse) {
    try await session.data(for: request)
}

final class ProviderSessionDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private let localSession: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForResource = 150
    configuration.connectionProxyDictionary = ["HTTPEnable": 0, "HTTPSEnable": 0, "SOCKSEnable": 0,
                                                "ProxyAutoConfigEnable": 0, "ProxyAutoDiscoveryEnable": 0]
    return URLSession(configuration: configuration, delegate: ProviderSessionDelegate(), delegateQueue: nil)
}()

func sendLocalRequest(_ request: URLRequest) async throws -> (Data, URLResponse) {
    try await localSession.data(for: request)
}

func fetch(_ url: URL, service: String, authorization: String? = nil,
           body: Data? = nil, contentType: String = "application/json",
           timeout: TimeInterval = 30, transport: HTTPTransport = sendRequest) async throws -> Data {
    var request = URLRequest(url: url, timeoutInterval: timeout)
    if let authorization { request.setValue(authorization, forHTTPHeaderField: "Authorization") }
    if let body {
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
    }
    let data: Data
    let response: URLResponse
    do {
        try Task.checkCancellation()
        (data, response) = try await transport(request)
    } catch {
        try Task.checkCancellation()
        if error is CancellationError { throw error }
        if (error as? URLError)?.code == .timedOut {
            throw PingError("\(service) timed out.")
        }
        if service == "Ollama" { throw PingError("Could not connect to Ollama. Start Ollama on this Mac and retry.") }
        throw PingError("Could not connect to \(service).")
    }
    guard let http = response as? HTTPURLResponse else { throw PingError("No response from \(service).") }
    guard (200..<300).contains(http.statusCode) else {
        let decoder = JSONDecoder()
        let code = (try? decoder.decode(OAuthFailure.self, from: data))?.error
            ?? (try? decoder.decode(ServiceFailure.self, from: data))?.error.code
        throw HTTPFailure(service: service, status: http.statusCode, code: code)
    }
    return data
}

private struct OAuthFailure: Decodable { let error: String }


private struct ServiceFailure: Decodable {
    struct Detail: Decodable { let code: String? }
    let error: Detail
}
