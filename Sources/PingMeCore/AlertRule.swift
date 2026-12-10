import CryptoKit
import Foundation

public struct AlertRule: Codable, Equatable, Identifiable {
    public let id: UUID
    public var name: String
    public var condition: String
    public var enabled: Bool
    public var channels: Set<AlertChannel>

    public init(id: UUID = UUID(), name: String, condition: String, enabled: Bool = true,
                channels: Set<AlertChannel> = [.desktop, .sms]) {
        self.id = id
        self.name = name
        self.condition = condition
        self.enabled = enabled
        self.channels = channels
    }

    public static func migrate(_ conditions: [String]) -> [Self] {
        conditions.enumerated().map { index, condition in
            // Identical legacy strings are independent rules. IDs stay stable before the first write.
            let hash = Array(SHA256.hash(data: Data("\(index):\(condition)".utf8)))
            let id = UUID(uuid: (hash[0], hash[1], hash[2], hash[3], hash[4], hash[5], hash[6], hash[7],
                                 hash[8], hash[9], hash[10], hash[11], hash[12], hash[13], hash[14], hash[15]))
            return Self(id: id, name: "Rule \(index + 1)", condition: condition)
        }
    }
}
