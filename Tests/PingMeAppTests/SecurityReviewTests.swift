import Foundation
import PingMeCore
import Testing
@testable import PingMe

struct SecurityReviewTests {
    @Test
    func cleanupPurgesOtherAccountsWhenOneFileCannotBeRead() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = Storage(directory: directory, credentials: { Secrets() })
        let fixture = Data("""
            {"since":0,"processed":{},"alerts":{"fixture":{"subject":"Fixture","date":0,"channels":[],
            "matches":[{"id":"00000000-0000-0000-0000-000000000001","name":"Fixture",
            "evidence":[{"field":"body","quote":"Submit by Friday."}],"deadline":"Submit by Friday."}]}}}
            """.utf8)
        let state = try JSONDecoder().decode(ScanState.self, from: fixture)
        try store.save(state, file: "inbox-z-fixture.json")
        try Data("Unreadable fixture".utf8).write(to: directory.appendingPathComponent("inbox-a-invalid.json"))
        #expect(throws: PingError.self) { try store.clearActivityDetails() }
        let restored = try #require(try store.load(ScanState.self, file: "inbox-z-fixture.json"))
        let details = try #require(restored.activity.first?.alert.matches.first)
        #expect(details.evidence == nil)
        #expect(details.deadline == nil)
    }

    @Test
    func providerDelegateRejectsRedirectsWithoutSendingRequests() async throws {
        let original = try #require(URL(string: "https://api.openai.com/v1/responses"))
        let redirected = try #require(URL(string: "https://example.invalid/redirect"))
        let response = try #require(HTTPURLResponse(url: original, statusCode: 307, httpVersion: nil, headerFields: nil))
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: original)
        let approved: URLRequest? = await withCheckedContinuation { continuation in
            ProviderSessionDelegate().urlSession(session, task: task, willPerformHTTPRedirection: response,
                                                 newRequest: URLRequest(url: redirected)) {
                continuation.resume(returning: $0)
            }
        }
        #expect(approved == nil)
    }
}
