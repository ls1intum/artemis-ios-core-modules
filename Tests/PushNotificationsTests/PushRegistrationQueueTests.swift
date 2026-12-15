import APIClient
import Common
import Foundation
import XCTest
@testable import PushNotifications

/// The server keeps the key of the registration it stored last, the app the key of the response it received last.
/// These tests hold the first request open and check that a later one neither overtakes it nor sends a duplicate, and
/// that a request of a login session that has ended is neither shared with nor sent for the next one. That a response
/// of an ended session is not stored is the registration's part, see `PushNotificationServiceRegistrationTests`.
final class PushRegistrationQueueTests: XCTestCase {

    private let loginA = UUID()
    private let loginB = UUID()

    /// How long a request that must not start is given to start anyway. The tests do not depend on it: a correct queue
    /// never starts the request, so this only bounds how quickly a broken one is caught.
    private let mustNotHappenWindow: TimeInterval = 0.3

    /// Stands in for the server and the stored configuration: records the order of events and the key kept last.
    private actor Device {
        private(set) var events: [String] = []
        private(set) var storedKey: String?
        private var gate: CheckedContinuation<Void, Never>?
        private var isGateOpen = false

        func record(_ event: String) {
            events.append(event)
        }

        func store(_ key: String) {
            storedKey = key
            events.append("stored \(key)")
        }

        func waitForGate() async {
            if isGateOpen {
                return
            }
            await withCheckedContinuation { continuation in
                gate = continuation
            }
        }

        func openGate() {
            isGateOpen = true
            gate?.resume()
            gate = nil
        }
    }

    /// The login the queue sees as current. The test switches it while a request is held.
    private final class CurrentLogin: @unchecked Sendable {
        private let lock = NSLock()
        private var login: UUID

        init(_ login: UUID) {
            self.login = login
        }

        var value: UUID {
            lock.withLock { login }
        }

        func switchTo(_ login: UUID) {
            lock.withLock { self.login = login }
        }
    }

    /// A registration that reports when it was sent and, if `held`, waits for the gate before its response arrives.
    private func registration(on device: Device,
                              key: String,
                              held: Bool = false,
                              sent: XCTestExpectation? = nil) -> PushRegistrationQueue.Body {
        {
            await device.record("sent \(key)")
            sent?.fulfill()
            if held {
                await device.waitForGate()
            }
            await device.store(key)
            return .success
        }
    }

    // MARK: - Order

    func testLaterRegistrationWaitsForTheResponseOfTheEarlierOne() async {
        let queue = PushRegistrationQueue { [loginA] in loginA }
        let device = Device()
        let firstSent = expectation(description: "first registration sent")
        let secondSentEarly = expectation(description: "second registration sent while the first is open")
        secondSentEarly.isInverted = true

        let first = await queue.enqueue(.register(deviceToken: "token-a", sessionID: loginA),
                                        registration(on: device, key: "key-1", held: true, sent: firstSent))
        await fulfillment(of: [firstSent], timeout: 5)
        let second = await queue.enqueue(.register(deviceToken: "token-b", sessionID: loginA),
                                         registration(on: device, key: "key-2", sent: secondSentEarly))
        await fulfillment(of: [secondSentEarly], timeout: mustNotHappenWindow)
        await device.openGate()
        _ = await first.value
        _ = await second.value

        let events = await device.events
        XCTAssertEqual(events, ["sent key-1", "stored key-1", "sent key-2", "stored key-2"])
    }

    func testStoredKeyIsTheKeyOfTheLastRequestSent() async {
        let queue = PushRegistrationQueue { [loginA] in loginA }
        let device = Device()
        let firstSent = expectation(description: "first registration sent")

        let first = await queue.enqueue(.register(deviceToken: "token-a", sessionID: loginA),
                                        registration(on: device, key: "key-1", held: true, sent: firstSent))
        await fulfillment(of: [firstSent], timeout: 5)
        let second = await queue.enqueue(.register(deviceToken: "token-b", sessionID: loginA),
                                         registration(on: device, key: "key-2"))
        let secondDone = Task { await second.value }
        // A queue that let the second request run would have finished it while the first is still held.
        let secondFinishedEarly = expectation(description: "second registration finished while the first is open")
        secondFinishedEarly.isInverted = true
        Task {
            _ = await secondDone.value
            secondFinishedEarly.fulfill()
        }
        await fulfillment(of: [secondFinishedEarly], timeout: mustNotHappenWindow)
        await device.openGate()
        _ = await first.value
        _ = await secondDone.value

        let storedKey = await device.storedKey
        XCTAssertEqual(storedKey, "key-2", "A response that arrives late must not replace the key of a newer request")
    }

    // MARK: - Sharing

    func testRegistrationOfTheTokenInFlightSharesItsRequest() async {
        let queue = PushRegistrationQueue { [loginA] in loginA }
        let device = Device()

        let first = await queue.enqueue(.register(deviceToken: "token-a", sessionID: loginA),
                                        registration(on: device, key: "key-1", held: true))
        let second = await queue.enqueue(.register(deviceToken: "token-a", sessionID: loginA),
                                         registration(on: device, key: "key-2"))
        await device.openGate()
        _ = await first.value
        _ = await second.value

        XCTAssertEqual(first, second)
        let events = await device.events
        XCTAssertEqual(events, ["sent key-1", "stored key-1"])
    }

    func testRegistrationAfterTheLastOneFinishedIsSentAgain() async {
        let queue = PushRegistrationQueue { [loginA] in loginA }
        let device = Device()

        _ = await queue.run(.register(deviceToken: "token-a", sessionID: loginA), registration(on: device, key: "key-1"))
        _ = await queue.run(.register(deviceToken: "token-a", sessionID: loginA), registration(on: device, key: "key-2"))

        let events = await device.events
        XCTAssertEqual(events, ["sent key-1", "stored key-1", "sent key-2", "stored key-2"])
    }

    func testRegistrationWaitingBehindTheUnregistrationOfItsSessionIsNotSent() async {
        let queue = PushRegistrationQueue { [loginA] in loginA }
        let device = Device()

        let first = await queue.enqueue(.register(deviceToken: "token-a", sessionID: loginA),
                                        registration(on: device, key: "key-1", held: true))
        let unregistration = await queue.enqueue(.unregister(sessionID: loginA)) {
            await device.record("unregistered")
            return .success
        }
        // The logout is under way, but the session ends only after the unregistration returned.
        let second = await queue.enqueue(.register(deviceToken: "token-a", sessionID: loginA),
                                         registration(on: device, key: "key-2"))
        await device.openGate()
        _ = await first.value
        _ = await unregistration.value
        let result = await second.value

        guard case .failure(let error) = result else {
            XCTFail("Expected the registration behind the unregistration to fail, got \(result)")
            return
        }
        XCTAssertEqual(error as? APIClientError, .sessionEnded)
        let events = await device.events
        XCTAssertEqual(events, ["sent key-1", "stored key-1", "unregistered"], "The device must not be registered again for the user who logs out")
    }

    func testRegistrationAfterAnUnregistrationThatFailedIsSent() async {
        let queue = PushRegistrationQueue { [loginA] in loginA }
        let device = Device()

        _ = await queue.run(.unregister(sessionID: loginA)) { .failure(error: APIClientError.networkError(error: URLError(.notConnectedToInternet))) }
        _ = await queue.run(.register(deviceToken: "token-a", sessionID: loginA), registration(on: device, key: "key-1"))

        let events = await device.events
        XCTAssertEqual(events, ["sent key-1", "stored key-1"], "The user stays logged in when the unregistration failed")
    }

    // MARK: - Change of login

    func testRegistrationOfTheNextLoginSendsItsOwnRequest() async {
        let currentLogin = CurrentLogin(loginA)
        let queue = PushRegistrationQueue { currentLogin.value }
        let device = Device()
        let firstSent = expectation(description: "registration of the first login sent")

        let first = await queue.enqueue(.register(deviceToken: "token-a", sessionID: loginA),
                                        registration(on: device, key: "key-a", held: true, sent: firstSent))
        await fulfillment(of: [firstSent], timeout: 5)
        currentLogin.switchTo(loginB)
        let second = await queue.enqueue(.register(deviceToken: "token-a", sessionID: loginB),
                                         registration(on: device, key: "key-b"))
        await device.openGate()
        _ = await first.value
        _ = await second.value

        XCTAssertNotEqual(first, second, "The same device token of another login is another registration")
        let events = await device.events
        XCTAssertEqual(events, ["sent key-a", "stored key-a", "sent key-b", "stored key-b"])
    }

    func testOperationOfAnEndedLoginIsNotSent() async {
        let currentLogin = CurrentLogin(loginA)
        let queue = PushRegistrationQueue { currentLogin.value }
        let device = Device()
        let firstSent = expectation(description: "first registration sent")

        let first = await queue.enqueue(.register(deviceToken: "token-a", sessionID: loginA),
                                        registration(on: device, key: "key-1", held: true, sent: firstSent))
        await fulfillment(of: [firstSent], timeout: 5)
        let queued = await queue.enqueue(.register(deviceToken: "token-b", sessionID: loginA),
                                         registration(on: device, key: "key-2"))
        currentLogin.switchTo(loginB)
        await device.openGate()
        _ = await first.value
        let result = await queued.value

        let events = await device.events
        XCTAssertEqual(events, ["sent key-1", "stored key-1"], "The registration of the ended login must not be sent")
        guard case .failure(let error) = result else {
            XCTFail("Expected the queued registration of the ended login to fail, got \(result)")
            return
        }
        XCTAssertEqual(error as? APIClientError, .sessionEnded, "Unexpected error \(error)")
    }
}
