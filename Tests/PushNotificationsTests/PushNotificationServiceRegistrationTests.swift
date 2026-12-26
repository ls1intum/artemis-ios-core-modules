import APIClient
import Common
import Foundation
import Observation
import XCTest
@testable import PushNotifications
@testable import UserStore

/// The registration keeps the key and the error of its response only for the login session that sent it. These tests
/// hold the response of the real registration, change the session and then let the response arrive.
final class PushNotificationServiceRegistrationTests: XCTestCase {

    private typealias Response = Result<(PushNotificationServiceImpl.RegisterResponse, Int), APIClientError>

    /// Records on which thread the notification configuration is written to the keychain.
    private final class RecordingKeychainHelper: InMemoryKeychainHelper, @unchecked Sendable {
        private let lock = NSLock()
        private var writesOnMainThread: [Bool] = []

        var configurationWritesOnMainThread: [Bool] {
            lock.withLock { writesOnMainThread }
        }

        override func save(_ data: Data, service: String, account: String) {
            if service == "NotificationConfigurations" {
                let isMainThread = Thread.isMainThread
                lock.withLock { writesOnMainThread.append(isMainThread) }
            }
            super.save(data, service: service, account: account)
        }
    }

    /// Stands in for the server: answers once it is released.
    private actor Server {
        private var release: CheckedContinuation<Void, Never>?
        private var isReleased = false

        func waitForRelease() async {
            if isReleased {
                return
            }
            await withCheckedContinuation { continuation in
                release = continuation
            }
        }

        func releaseResponse() {
            isReleased = true
            release?.resume()
            release = nil
        }
    }

    private final class SessionLog: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: [UUID?] = []

        var sessions: [UUID?] {
            lock.withLock { storage }
        }

        func append(_ sessionID: UUID?) {
            lock.withLock { storage.append(sessionID) }
        }
    }

    private let keyResponse: Response = .success((PushNotificationServiceImpl.RegisterResponse(secretKey: "key", algorithm: "AES"), 200))
    private let errorResponse: Response = .failure(.other(message: "Registration failed"))

    private var originalKeychain: KeychainHelper!
    private let keychain = RecordingKeychainHelper()
    private var session: UserSession!

    override func setUp() {
        super.setUp()
        originalKeychain = KeychainHelper.shared
        KeychainHelper.shared = keychain
        session = UserSession(readOnly: false)
        session.saveInstitution(identifier: .tum)
        session.setUserLoggedIn(isLoggedIn: true)
    }

    override func tearDown() {
        session = nil
        KeychainHelper.shared = originalKeychain
        super.tearDown()
    }

    private func logOutAndIn() {
        session.setUserLoggedIn(isLoggedIn: false)
        session.setUserLoggedIn(isLoggedIn: true)
    }

    /// Registers, changes the session with `changeSession` while the response is held, then lets the response arrive.
    private func registerAcrossSessionChange(response: Response,
                                             sentFor: SessionLog = SessionLog(),
                                             changeSession: () -> Void) async -> NetworkResponse {
        let server = Server()
        let sent = expectation(description: "registration sent")
        let session = session!
        let service = PushNotificationServiceImpl(session: session,
                                                  registrationQueue: PushRegistrationQueue { session.sessionID },
                                                  sendRegisterRequest: { _ in
                                                      sentFor.append(UserSession.requiredSession?.sessionID)
                                                      sent.fulfill()
                                                      await server.waitForRelease()
                                                      return response
                                                  })

        let registration = Task { await service.register(deviceToken: "token") }
        await fulfillment(of: [sent], timeout: 5)
        changeSession()
        await server.releaseResponse()
        return await registration.value
    }

    private func assertSessionEnded(_ result: NetworkResponse, file: StaticString = #filePath, line: UInt = #line) {
        guard case .failure(let error) = result else {
            XCTFail("Expected the registration of the ended session to be dropped, got \(result)", file: file, line: line)
            return
        }
        XCTAssertEqual(error as? APIClientError, .sessionEnded, "Unexpected error \(error)", file: file, line: line)
    }

    func testKeyOfTheCurrentSessionIsStored() async {
        let result = await registerAcrossSessionChange(response: keyResponse) {}

        guard case .success = result else {
            XCTFail("Expected the registration to succeed, got \(result)")
            return
        }
        XCTAssertEqual(session.getCurrentNotificationDeviceConfiguration()?.notificationsEncryptionKey, "key")
    }

    func testLateKeyReplacesTheErrorOfTheSetup() async {
        _ = await registerAcrossSessionChange(response: keyResponse) { [session] in
            session?.notificationSetupError = UserFacingError(title: "Taking too long")
        }

        XCTAssertEqual(session.getCurrentNotificationDeviceConfiguration()?.notificationsEncryptionKey, "key")
        XCTAssertNil(session.notificationSetupError)
    }

    func testErrorOfTheCurrentSessionIsShown() async {
        _ = await registerAcrossSessionChange(response: errorResponse) {}

        XCTAssertNotNil(session.notificationSetupError)
    }

    func testKeyIsNotStoredForTheNextSession() async {
        let result = await registerAcrossSessionChange(response: keyResponse) {
            logOutAndIn()
        }

        assertSessionEnded(result)
        XCTAssertNil(session.getCurrentNotificationDeviceConfiguration(), "The key of the previous session must not be kept for the next one")
        XCTAssertNil(session.notificationSetupError)
    }

    func testErrorIsNotShownToTheNextSession() async {
        let result = await registerAcrossSessionChange(response: errorResponse) {
            logOutAndIn()
        }

        assertSessionEnded(result)
        XCTAssertNil(session.notificationSetupError, "The error of the previous session must not be shown to the next one")
    }

    func testRequestIsBoundToItsSession() async throws {
        let sessionID = try XCTUnwrap(session.sessionID)
        let sentFor = SessionLog()

        _ = await registerAcrossSessionChange(response: keyResponse, sentFor: sentFor) {}

        XCTAssertEqual(sentFor.sessions, [sessionID], "APIClient must refuse to send the request once its session ended")
    }

    func testNoRegistrationWithoutASession() async {
        session.setUserLoggedIn(isLoggedIn: false)
        let session = session!
        let service = PushNotificationServiceImpl(session: session,
                                                  registrationQueue: PushRegistrationQueue { session.sessionID },
                                                  sendRegisterRequest: { _ in
                                                      XCTFail("A registration without a session must not be sent")
                                                      return .failure(.other(message: "unexpected"))
                                                  })

        let result = await service.register(deviceToken: "token")

        assertSessionEnded(result)
    }

    func testRegistrationOfWorkBoundToAnEndedSessionIsNotSent() async throws {
        let endedSessionID = try XCTUnwrap(session.sessionID)
        logOutAndIn()
        let session = session!
        let service = PushNotificationServiceImpl(session: session,
                                                  registrationQueue: PushRegistrationQueue { session.sessionID },
                                                  sendRegisterRequest: { [keyResponse] _ in
                                                      XCTFail("Work of an ended session must not register for the next one")
                                                      return keyResponse
                                                  })

        let result = await UserSession.withRequiredSession(endedSessionID) {
            await service.register(deviceToken: "token")
        }

        assertSessionEnded(result)
        XCTAssertNil(session.getCurrentNotificationDeviceConfiguration())
        XCTAssertNil(session.notificationSetupError)
    }

    func testKeyIsWrittenOffTheMainThread() async {
        _ = await registerAcrossSessionChange(response: keyResponse) {}

        XCTAssertEqual(keychain.configurationWritesOnMainThread, [false])
    }

    func testObserverOfTheErrorCanEndTheSession() async throws {
        let firstSessionID = try XCTUnwrap(session.sessionID)
        let session = session!
        withObservationTracking {
            _ = session.notificationSetupError
        } onChange: {
            // An observer, such as a view, reacts to the error by logging out and in again.
            session.setUserLoggedIn(isLoggedIn: false)
            session.setUserLoggedIn(isLoggedIn: true)
        }

        _ = await registerAcrossSessionChange(response: errorResponse) {}

        XCTAssertNotEqual(session.sessionID, firstSessionID)
        XCTAssertNil(session.notificationSetupError, "The error of the ended session must not be shown to the next one")
    }
}
