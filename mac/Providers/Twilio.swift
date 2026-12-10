import Foundation
import PingMeCore

struct SMSSettings: Codable, Equatable {
    var sid = ""
    var token = ""
    var enabled: Bool? // Decodes the legacy Keychain consent flag.

    var from = ""
    var to = ""

    var isValid: Bool {
        sid.range(of: "^AC[0-9a-fA-F]{32}$", options: .regularExpression) != nil
            && !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && [from, to].allSatisfy { $0.range(of: "^\\+[1-9][0-9]{1,14}$", options: .regularExpression) != nil }
    }

}

struct Twilio: NotificationProvider {
    let credentials: SMSSettings
    var transport: HTTPTransport = sendRequest
    var channel: AlertChannel { .sms }

    func submit(messageID: String, subject: String, ruleNames: [String]) async throws {
        let (sid, token, from, to) = (credentials.sid, credentials.token, credentials.from, credentials.to)
        let url = URL(string: "https://api.twilio.com/2010-04-01/Accounts/\(sid)/Messages.json")!
        let basic = Data("\(sid):\(token)".utf8).base64EncodedString()
        _ = try await fetch(url, service: "Twilio", authorization: "Basic " + basic,
                            body: formData(["From": from, "To": to,
                                            "Body": "PingMe: Important email. Check your Gmail."]),
                            contentType: "application/x-www-form-urlencoded", transport: transport)
    }
}
