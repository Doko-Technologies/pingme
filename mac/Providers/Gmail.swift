import Foundation
import PingMeCore

struct Gmail: EmailProvider {
    struct Profile: Decodable { let emailAddress: String }
    struct Page: Decodable {
        struct Reference: Decodable { let id: String }
        let messages: [Reference]?
        let nextPageToken: String?
    }
    struct Message: Decodable {
        let payload: Part

        var excerpt: EmailExcerpt {
            let plain = payload.text(mime: "text/plain")
            let html = payload.text(mime: "text/html")
            let body = plain ?? html?.replacingOccurrences(
                of: "(?is)<(script|style|head)\\b[^>]*>.*?</\\1\\s*>|<[^>]+>",
                with: " ", options: .regularExpression
            ) ?? ""
            return EmailExcerpt(subject: String(payload.header("Subject").prefix(500)),
                    sender: String(payload.header("From").prefix(500)),
                    body: String(body.prefix(12000)))
        }
    }
    struct Part: Decodable {
        struct Header: Decodable { let name: String; let value: String }
        struct Body: Decodable { let data: String? }
        let mimeType: String
        let filename: String?
        let headers: [Header]?
        let body: Body?
        let parts: [Part]?

        func header(_ name: String) -> String {
            headers?.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value ?? ""
        }

        func text(mime: String) -> String? {
            guard filename?.isEmpty != false,
                  !header("Content-Disposition").lowercased().trimmingCharacters(in: .whitespaces).hasPrefix("attachment")
            else { return nil }
            if mimeType == mime, let encoded = body?.data, let bytes = Data(base64URL: encoded) {
                let contentType = header("Content-Type").lowercased()
                let encoding: String.Encoding = contentType.contains("iso-8859-1") ? .isoLatin1 :
                    contentType.contains("windows-1252") ? .windowsCP1252 : .utf8
                let decoded = String(data: bytes, encoding: encoding) ?? String(decoding: bytes, as: UTF8.self)
                return decoded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : decoded
            }
            guard mimeType.hasPrefix("multipart/") else { return nil }
            return parts?.lazy.compactMap { $0.text(mime: mime) }.first
        }
    }

    let token: String
    var invalidateToken: () -> Void = {}

    func messages(after cutoff: Int, pageToken: String?) async throws -> MessagePage {
        var query = ["q": "in:inbox after:\(cutoff)", "maxResults": "50"]
        query["pageToken"] = pageToken
        let page: Page = try await get("messages", query: query)
        return MessagePage(ids: (page.messages ?? []).map(\.id), nextPageToken: page.nextPageToken)
    }

    func excerpt(for id: String) async throws -> EmailExcerpt? {
        do {
            let message: Message = try await get("messages/" + id, query: ["format": "full"])
            return message.excerpt
        } catch let error as HTTPFailure where error.status == 404 {
            return nil
        }
    }

    func get<T: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> T {
        let url = urlWithQuery("https://gmail.googleapis.com/gmail/v1/users/me/" + path, query)
        do {
            let data = try await fetch(url, service: "Gmail", authorization: "Bearer " + token)
            return try JSONDecoder().decode(T.self, from: data)
        } catch let error as HTTPFailure where error.status == 401 {
            invalidateToken()
            throw error
        }
    }
}

