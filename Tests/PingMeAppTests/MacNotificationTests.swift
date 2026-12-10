import Foundation
import Testing
import UserNotifications
@testable import PingMe

struct MacNotificationTests {
    @Test
    func deniedAuthorizationPreventsSubmission() async {
        let provider = MacNotifications(readSettings: {
            MacNotificationSettings(authorization: .denied, alerts: .disabled,
                                    style: .none, notificationCenter: .disabled)
        }, addRequest: { _ in
            Issue.record("A denied request should never be sent to macOS")
        })
        await #expect(throws: PingError.self) { try await provider.submitTest() }
    }

    @Test
    func testRequestsUseUniqueIdentifiersAndAllowQuietDelivery() async throws {
        let settings = MacNotificationSettings(authorization: .authorized, alerts: .disabled,
                                               style: .none, notificationCenter: .enabled)
        var requests: [UNNotificationRequest] = []
        let provider = MacNotifications(readSettings: { settings }, addRequest: { requests.append($0) })
        let first = try await provider.submitTest()
        let second = try await provider.submitTest()
        #expect(first != second)
        #expect(requests.map(\.identifier) == [first, second])
        #expect(requests.allSatisfy { $0.trigger == nil && $0.content.title == "PingMe test notification" })
        #expect(settings.presentationLabel == "Alert style: Off · Notification Center: On")
    }

    @Test
    func liveSubmissionPropagatesSystemFailureAndKeepsRetryIdentifier() async {
        let provider = MacNotifications(includeSubject: false, readSettings: {
            MacNotificationSettings(authorization: .authorized, alerts: .enabled,
                                    style: .banner, notificationCenter: .enabled)
        }, addRequest: { request in
            #expect(request.identifier == "synthetic-message-id")
            #expect(request.content.body.isEmpty)
            #expect(request.content.subtitle.isEmpty)
            throw NSError(domain: UNErrorDomain, code: 1, userInfo: [NSLocalizedDescriptionKey: "Synthetic private detail"])
        })
        do {
            try await provider.submit(messageID: "synthetic-message-id", subject: "Synthetic subject", ruleNames: ["Example"])
            Issue.record("System rejection should propagate to the monitoring engine")
        } catch {
            #expect(error.localizedDescription == "macOS could not accept the notification request (code 1).")
        }
    }
}
