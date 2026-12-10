import Foundation

public struct EmailExcerpt: Codable {
    public let subject: String
    public let sender: String
    public let body: String

    public init(subject: String, sender: String, body: String) {
        self.subject = subject
        self.sender = sender
        self.body = body
    }
}

public struct MessagePage {
    public let ids: [String]
    public let nextPageToken: String?

    public init(ids: [String], nextPageToken: String? = nil) {
        self.ids = ids
        self.nextPageToken = nextPageToken
    }
}

public struct AlertChannel: RawRepresentable, Codable, Hashable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let desktop = Self(rawValue: "desktop")
    public static let sms = Self(rawValue: "sms")
}

@MainActor
public protocol EmailProvider {
    func messages(after cutoff: Int, pageToken: String?) async throws -> MessagePage
    /// Nil means the message disappeared after it was listed.
    func excerpt(for id: String) async throws -> EmailExcerpt?
}

@MainActor
public protocol AIProvider {
    func complete(_ request: ClassificationRequest) async throws -> String
}

@MainActor
public protocol NotificationProvider {
    var channel: AlertChannel { get }
    func submit(messageID: String, subject: String, ruleNames: [String]) async throws
}

public protocol ScanStoppingError: Error {
    var stopsScan: Bool { get }
}

public struct ProviderSelection {
    public let aiConfigured: Bool
    public let desktop: Bool
    public let sms: Bool

    public init(aiConfigured: Bool, desktopEnabled: Bool,
                smsEnabled: Bool, hasSMSCredentials: Bool) {
        self.aiConfigured = aiConfigured
        desktop = desktopEnabled
        sms = smsEnabled && hasSMSCredentials
    }

    public var canMonitor: Bool { aiConfigured && (desktop || sms) }
}
