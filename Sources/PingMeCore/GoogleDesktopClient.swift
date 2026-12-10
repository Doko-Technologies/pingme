import Foundation

public struct GoogleDesktopClient: Codable, Equatable {
    public struct Installed: Codable, Equatable {
        public let client_id: String
        public let client_secret: String
    }

    public let installed: Installed

    public static let maximumImportSize = 64 * 1024

    public static func validated(from data: Data) throws -> Self {
        guard data.count <= maximumImportSize,
              let client = try? JSONDecoder().decode(Self.self, from: data),
              client.isValid else { throw InvalidClient() }
        return client
    }

    public var isValid: Bool {
        let suffix = ".apps.googleusercontent.com"
        let id = installed.client_id
        guard id.hasSuffix(suffix), id.utf8.count <= 256 else { return false }
        let prefix = id.dropLast(suffix.count)
        return !prefix.isEmpty && Self.isIdentifier(prefix) &&
            !installed.client_secret.isEmpty && installed.client_secret.utf8.count <= 256 &&
            Self.isIdentifier(installed.client_secret)
    }

    private static func isIdentifier<S: StringProtocol>(_ value: S) -> Bool {
        value.utf8.allSatisfy { byte in
            (48...57).contains(byte) || (65...90).contains(byte) ||
                (97...122).contains(byte) || byte == 45 || byte == 95
        }
    }

    private struct InvalidClient: LocalizedError {
        var errorDescription: String? { "Choose a valid Google Desktop app OAuth JSON file." }
    }
}
