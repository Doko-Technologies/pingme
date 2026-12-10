import AppKit
import CryptoKit
import Foundation
import Network
import PingMeCore
import Security

extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    init?(base64URL: String) {
        let value = base64URL.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        self.init(base64Encoded: value + String(repeating: "=", count: (4 - value.count % 4) % 4))
    }
}

extension GoogleDesktopClient {
    func token(_ parameters: [String: String]) async throws -> GoogleToken {
        var values = parameters
        values["client_id"] = installed.client_id
        values["client_secret"] = installed.client_secret
        let data = try await fetch(URL(string: "https://oauth2.googleapis.com/token")!, service: "Google",
                                   body: formData(values), contentType: "application/x-www-form-urlencoded")
        return try JSONDecoder().decode(GoogleToken.self, from: data)
    }
}

struct GoogleToken: Decodable {
    let access_token: String
    let expires_in: Int
    let refresh_token: String?
}

@MainActor
final class GoogleSignIn {
    private var listener: NWListener?
    private var result: CheckedContinuation<String, Error>?
    private var timeout: Task<Void, Never>?

    func authorize(client: GoogleDesktopClient) async throws -> GoogleToken {
        let state = try randomString()
        let verifier = try randomString()
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        defer { finish(.failure(CancellationError())) }

        let callback = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                result = continuation
                listener.stateUpdateHandler = { [weak self] status in
                    Task { @MainActor in
                        guard let self, self.result != nil else { return }
                        switch status {
                        case .ready:
                            guard let port = listener.port else {
                                self.finish(.failure(PingError("Could not open the Gmail sign-in callback.")))
                                return
                            }
                            let url = urlWithQuery("https://accounts.google.com/o/oauth2/v2/auth", [
                                "client_id": client.installed.client_id,
                                "redirect_uri": "http://127.0.0.1:\(port.rawValue)/",
                                "response_type": "code",
                                "scope": "https://www.googleapis.com/auth/gmail.readonly",
                                "access_type": "offline", "prompt": "consent",
                                "state": state, "code_challenge": challenge, "code_challenge_method": "S256"
                            ])
                            if !NSWorkspace.shared.open(url) {
                                self.finish(.failure(PingError("Could not open your browser.")))
                            }
                        case .failed(let error): self.finish(.failure(error))
                        default: break
                        }
                    }
                }
                listener.newConnectionHandler = { [weak self] connection in
                    connection.start(queue: .main)
                    Task { @MainActor in
                        guard let self else { connection.cancel(); return }
                        self.receive(connection, state: state)
                    }
                }
                listener.start(queue: .main)
                timeout = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(180))
                    guard !Task.isCancelled else { return }
                    self?.finish(.failure(PingError("Gmail sign-in timed out. Try again.")))
                }
            }
        } onCancel: {
            Task { @MainActor in self.finish(.failure(CancellationError())) }
        }
        let items = URLComponents(string: callback)?.queryItems ?? []
        guard let code = items.first(where: { $0.name == "code" })?.value,
              let port = URLComponents(string: callback)?.port else {
            throw PingError("Gmail sign-in was declined.")
        }
        return try await client.token([
            "code": code, "code_verifier": verifier, "grant_type": "authorization_code",
            "redirect_uri": "http://127.0.0.1:\(port)/"
        ])
    }

    private func receive(_ connection: NWConnection, state: String, buffered: Data = Data()) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, ended, error in
            Task { @MainActor in
                guard let self, let port = self.listener?.port,
                      self.result != nil, error == nil, let data else { connection.cancel(); return }
                let bytes = buffered + data
                guard bytes.count <= 16384 else { connection.cancel(); return }
                let request = String(decoding: bytes, as: UTF8.self)
                guard let firstLine = request.components(separatedBy: "\r\n").dropLast().first else {
                    if ended { connection.cancel() } else { self.receive(connection, state: state, buffered: bytes) }
                    return
                }
                let fields = firstLine.split(separator: " ")
                let target = fields.count == 3 ? String(fields[1]) : ""
                let callback = "http://127.0.0.1:\(port.rawValue)" + target
                let parts = URLComponents(string: callback)
                let states = parts?.queryItems?.filter { $0.name == "state" }
                let valid = fields.first == "GET" && parts?.path == "/" &&
                    states?.count == 1 && states?.first?.value == state
                let body = valid ? "You can close this tab and return to PingMe." : "Invalid sign-in callback."
                let status = valid ? "200 OK" : "400 Bad Request"
                let response = "HTTP/1.1 \(status)\r\nContent-Type: text/plain; charset=utf-8\r\n"
                    + "Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
                if valid { self.finish(.success(callback)) }
            }
        }
    }

    private func finish(_ value: Result<String, Error>) {
        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil
        timeout?.cancel()
        timeout = nil
        result?.resume(with: value)
        result = nil
    }

    private func randomString() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw PingError("Could not start a secure Gmail sign-in.")
        }
        return Data(bytes).base64URL
    }
}

