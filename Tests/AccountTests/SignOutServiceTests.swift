import Common
import Foundation
import UserNotifications
import XCTest
@testable import Account
@testable import APIClient
@testable import UserStore

/// The sign-out is shared by the account menu and the launch screen of the app. It must finish when the server does
/// not answer or refuses to deregister the device, and never reach a newer login.
@MainActor
final class SignOutServiceTests: XCTestCase {

    /// Lets a stubbed request wait until the test releases it. The wait ignores cancellation, like the queued device
    /// deregistration does.
    private final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var isOpen = false
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func wait() async {
            await withCheckedContinuation { continuation in
                let resumeNow = lock.withLock {
                    if isOpen {
                        return true
                    }
                    waiting.append(continuation)
                    return false
                }
                if resumeNow {
                    continuation.resume()
                }
            }
        }

        func open() {
            let continuations = lock.withLock {
                isOpen = true
                defer { waiting = [] }
                return waiting
            }
            continuations.forEach { $0.resume() }
        }
    }

    private final class Recorder: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [String] = []

        var entries: [String] { lock.withLock { values } }

        func append(_ entry: String) {
            lock.withLock { values.append(entry) }
        }
    }

    private final class NotificationCenterSpy: PendingNotificationRemoving, @unchecked Sendable {
        let recorder: Recorder

        init(recorder: Recorder) {
            self.recorder = recorder
        }

        func removeAllPendingNotificationRequests() {
            recorder.append("removed notifications")
        }
    }

    /// The result of a sign-out that the test does not await, so that a sign-out that hangs cannot hang the test.
    @MainActor
    private final class Outcome {
        var result: SignOutResult?
    }

    private var originalKeychain: KeychainHelper!
    private let gate = Gate()
    private let recorder = Recorder()

    override func setUp() async throws {
        try await super.setUp()
        originalKeychain = KeychainHelper.shared
        KeychainHelper.shared = InMemoryKeychainHelper()
        let recorder = recorder
        APIClient.notificationCenter = { NotificationCenterSpy(recorder: recorder) }
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)
        UserSessionFactory.shared.saveToken("token-a")
    }

    override func tearDown() async throws {
        gate.open()
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        KeychainHelper.shared = originalKeychain
        APIClient.notificationCenter = { UNUserNotificationCenter.current() }
        try await super.tearDown()
    }

    /// The session that a request sent by the stub would belong to.
    nonisolated private static var sessionOfRequest: String {
        guard let sessionID = UserSession.sessionOfNewRequest(in: UserSessionFactory.shared)?.sessionID else {
            return "none"
        }
        return sessionID == UserSessionFactory.shared.sessionID ? "current" : "earlier"
    }

    func testUnregisterThatDoesNotAnswerDoesNotKeepTheUserSignedIn() async {
        let gate = gate
        let service = SignOutService(unregister: {
                                         await gate.wait()
                                         return .success
                                     },
                                     endServerSession: {},
                                     unregisterTimeLimit: .milliseconds(50))
        let finished = expectation(description: "The sign-out finishes while the deregistration still waits")
        let outcome = Outcome()

        Task {
            outcome.result = await service.signOut()
            finished.fulfill()
        }
        await fulfillment(of: [finished], timeout: 5)

        guard case .signedOut = outcome.result else {
            XCTFail("The sign-out must end the login, got \(String(describing: outcome.result))")
            return
        }
        XCTAssertNil(UserSessionFactory.shared.sessionID)
        XCTAssertNil(UserSessionFactory.shared.getToken())
    }

    func testEndedSessionCountsAsSignedOut() async {
        let recorder = recorder
        let service = SignOutService(unregister: {
                                         recorder.append("unregister")
                                         return .success
                                     },
                                     endServerSession: { recorder.append("server logout") })

        let result = await service.signOut(of: nil)

        guard case .signedOut = result else {
            XCTFail("Got \(result)")
            return
        }
        XCTAssertEqual(recorder.entries, [], "Without a session there is nothing to sign out of")
        XCTAssertNotNil(UserSessionFactory.shared.sessionID, "The current login is not touched")
    }

    func testOfflineDeregistrationStillSignsOut() async {
        let recorder = recorder
        let service = SignOutService(unregister: { .failure(error: APIClientError.networkError(error: URLError(.notConnectedToInternet))) },
                                     endServerSession: { recorder.append("server logout") })

        let result = await service.signOut()

        guard case .signedOut = result else {
            XCTFail("Got \(result)")
            return
        }
        XCTAssertEqual(recorder.entries, ["server logout", "removed notifications"])
        XCTAssertNil(UserSessionFactory.shared.sessionID)
    }

    func testRefusedDeregistrationStillSignsOut() async {
        await assertSignsOut(after: .httpURLResponseError(statusCode: .internalServerError, artemisError: nil))
    }

    func testDeregistrationRefusedWithAnErrorBodyStillSignsOut() async {
        await assertSignsOut(after: .jhipsterError(error: UserFacingError(title: "Internal Server Error")))
    }

    private func assertSignsOut(after error: APIClientError, file: StaticString = #filePath, line: UInt = #line) async {
        let recorder = recorder
        let service = SignOutService(unregister: { .failure(error: error) },
                                     endServerSession: { recorder.append("server logout") })

        let result = await service.signOut()

        guard case .signedOut = result else {
            XCTFail("Got \(result)", file: file, line: line)
            return
        }
        XCTAssertEqual(recorder.entries, ["server logout", "removed notifications"], file: file, line: line)
        XCTAssertNil(UserSessionFactory.shared.sessionID, file: file, line: line)
        XCTAssertNil(UserSessionFactory.shared.getToken(), file: file, line: line)
    }

    func testLateSignOutDoesNotReachTheNextLogin() async {
        let gate = gate
        let recorder = recorder
        let unregisterStarted = expectation(description: "The deregistration started")
        let service = SignOutService(unregister: {
                                         unregisterStarted.fulfill()
                                         await gate.wait()
                                         return .success
                                     },
                                     endServerSession: { recorder.append("server logout for \(Self.sessionOfRequest) session") })

        let signOut = Task { await service.signOut() }
        await fulfillment(of: [unregisterStarted], timeout: 5)
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)
        let newerSession = UserSessionFactory.shared.sessionID
        recorder.append("next login")
        gate.open()
        _ = await signOut.value

        XCTAssertEqual(recorder.entries, ["next login", "server logout for earlier session"],
                       "The server logout stays bound to the first login, and the notifications of the next stay")
        XCTAssertNotNil(newerSession)
        XCTAssertEqual(UserSessionFactory.shared.sessionID, newerSession, "The late sign-out must not end the next login")
    }

    func testSecondSignOutOfTheSameLoginJoinsTheFirst() async {
        let gate = gate
        let recorder = recorder
        let unregisterStarted = expectation(description: "The deregistration started")
        let service = SignOutService(unregister: {
                                         recorder.append("unregister")
                                         unregisterStarted.fulfill()
                                         await gate.wait()
                                         return .success
                                     },
                                     endServerSession: {})

        let first = Task { await service.signOut() }
        await fulfillment(of: [unregisterStarted], timeout: 5)
        let second = Task { await service.signOut() }
        for _ in 0..<500 where service.joinedCount == 0 {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(service.joinedCount, 1, "The second sign-out joins the first while it waits")
        gate.open()
        _ = await first.value
        _ = await second.value

        XCTAssertEqual(recorder.entries.filter { $0 == "unregister" }, ["unregister"])
        XCTAssertNil(UserSessionFactory.shared.sessionID)
    }
}
