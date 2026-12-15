import Foundation
import Observation
import os
import XCTest
@testable import UserStore

/// A login used to end in several separate steps, partly on a later main-actor turn: a delayed cleanup could remove
/// the data of a newer login, the notification key outlived the session when the app was terminated in between, and
/// the session itself was not serialised with its keychain items.
final class LoginSessionTests: XCTestCase {

    private var originalKeychain: KeychainHelper!

    override func setUp() {
        super.setUp()
        originalKeychain = KeychainHelper.shared
        KeychainHelper.shared = InMemoryKeychainHelper()
        UserDefaults.standard.removeObject(forKey: UserSession.cachedAccountKey)
    }

    override func tearDown() {
        KeychainHelper.shared = originalKeychain
        UserDefaults.standard.removeObject(forKey: UserSession.cachedAccountKey)
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        super.tearDown()
    }

    // MARK: - Identity

    func testLoginBeginsSessionAndRepeatedLoginKeepsIt() throws {
        let session = UserSession()
        XCTAssertNil(session.sessionID)

        session.setUserLoggedIn(isLoggedIn: true)
        let sessionID = try XCTUnwrap(session.sessionID)
        session.setUserLoggedIn(isLoggedIn: true)

        XCTAssertEqual(session.sessionID, sessionID)
        XCTAssertTrue(session.isLoggedIn)
    }

    func testLoggingInAgainAfterLogoutBeginsNewSession() throws {
        let session = UserSession()
        session.setUserLoggedIn(isLoggedIn: true)
        let firstSessionID = try XCTUnwrap(session.sessionID)

        session.setUserLoggedIn(isLoggedIn: false)
        session.setUserLoggedIn(isLoggedIn: true)

        let secondSessionID = try XCTUnwrap(session.sessionID)
        XCTAssertNotEqual(firstSessionID, secondSessionID, "The same account logging in again must not continue the old session")
    }

    func testRestartKeepsTheSession() throws {
        let session = UserSession()
        session.setUserLoggedIn(isLoggedIn: true)
        let sessionID = try XCTUnwrap(session.sessionID)

        XCTAssertEqual(UserSession().sessionID, sessionID)
    }

    func testLoginOfAnOlderVersionGetsTheSameSessionInEveryProcess() {
        // Versions without sessions stored only the login status.
        KeychainHelper.shared.save(Data("true".utf8), service: "LoginStatus", account: "Artemis")

        // The notification extension starts first and may not write to the keychain.
        let notificationExtension = UserSession(readOnly: true)
        XCTAssertNil(KeychainHelper.shared.read(service: .sessionIDKey, account: "Artemis"))
        let app = UserSession()

        XCTAssertTrue(app.isLoggedIn)
        XCTAssertEqual(notificationExtension.sessionID, UserSession.legacySessionID)
        XCTAssertEqual(app.sessionID, UserSession.legacySessionID)
    }

    func testBeginThatWasInterruptedBeforeTheLoginStatusDidNotBeginASession() {
        KeychainHelper.shared.save(Data(UUID().uuidString.utf8), service: .sessionIDKey, account: "Artemis")

        let session = UserSession()

        XCTAssertFalse(session.isLoggedIn)
        XCTAssertNil(session.sessionID)
        XCTAssertNil(KeychainHelper.shared.read(service: .sessionIDKey, account: "Artemis"))
    }

    func testNotificationKeyLookupRefreshesTheInstitution() {
        let session = UserSession()
        session.saveInstitution(identifier: .tum)
        // The app selects another institution after the notification extension started.
        let other = InstitutionIdentifier.custom(URL(string: "https://artemis.example.org"))
        KeychainHelper.shared.save(Data(other.value.utf8), service: .institutionKey, account: "Artemis")

        XCTAssertNil(session.getCurrentNotificationEncryptionKey())

        XCTAssertEqual(session.institution, other)
    }

    // MARK: - End

    func testEndingSessionRemovesItsDataBeforeReturning() throws {
        let session = loggedInSession(username: "a")
        session.saveToken("token")
        session.savePassword(password: "secret")
        UserDefaults.standard.set(Data("{}".utf8), forKey: UserSession.cachedAccountKey)
        let cookie = try XCTUnwrap(HTTPCookie(properties: [.name: "jwt", .value: "token", .domain: "example.org", .path: "/"]))
        HTTPCookieStorage.shared.setCookie(cookie)

        session.setUserLoggedIn(isLoggedIn: false)

        XCTAssertNil(session.sessionID)
        XCTAssertFalse(session.isLoggedIn)
        XCTAssertNil(session.getToken())
        XCTAssertNil(session.username)
        XCTAssertNil(session.password)
        XCTAssertNil(UserDefaults.standard.object(forKey: UserSession.cachedAccountKey), "The next account must not see the cached account")
        XCTAssertFalse(HTTPCookieStorage.shared.cookies?.contains { $0.name == "jwt" } ?? false,
                       "A request sent right after the end must not carry the ended session's credentials")
        XCTAssertNil(session.notificationDeviceConfigurations.first?.notificationsEncryptionKey,
                     "The next account must not decrypt pushes of the ended session")
        XCTAssertNil(session.getCurrentNotificationEncryptionKey())
        XCTAssertEqual(session.notificationDeviceConfigurations.first?.apnsDeviceToken, "device", "The device token is not a secret of the session")

        let restarted = UserSession()
        XCTAssertFalse(restarted.isLoggedIn)
        XCTAssertNil(restarted.username)
        XCTAssertNil(restarted.getToken())
    }

    func testLateEndOfAnEndedSessionKeepsTheNewerLogin() throws {
        let session = loggedInSession(username: "a")
        let endedSessionID = try XCTUnwrap(session.sessionID)
        session.setUserLoggedIn(isLoggedIn: false)
        session.saveUsername(username: "b")
        session.saveToken("token-b")
        session.setUserLoggedIn(isLoggedIn: true)
        session.saveNotificationDeviceConfiguration(token: "device", encryptionKey: "a2V5LWI=", skippedNotifications: false)
        let newerSessionID = try XCTUnwrap(session.sessionID)

        XCTAssertFalse(session.endSession(ifCurrent: endedSessionID))

        XCTAssertEqual(session.sessionID, newerSessionID)
        XCTAssertEqual(session.username, "b")
        XCTAssertEqual(session.getToken(), "token-b")
        XCTAssertEqual(session.getCurrentNotificationEncryptionKey(), Data("key-b".utf8))
    }

    func testEndOfTheCurrentSessionEndsIt() throws {
        let session = loggedInSession(username: "a")
        let sessionID = try XCTUnwrap(session.sessionID)

        XCTAssertTrue(session.endSession(ifCurrent: sessionID))

        XCTAssertNil(session.sessionID)
        XCTAssertNil(session.username)
    }

    func testEndInterruptedByTerminationIsCompletedAtTheNextStart() {
        let session = loggedInSession(username: "a")
        session.saveToken("token")
        // The app was terminated after it marked the end, before it removed anything.
        let sessionID = session.sessionID?.uuidString ?? ""
        KeychainHelper.shared.save(Data(sessionID.utf8), service: "EndingSessionID", account: "Artemis")

        XCTAssertNil(UserSession().getCurrentNotificationEncryptionKey(), "The key of an ending session must not decrypt")

        let restarted = UserSession()
        XCTAssertFalse(restarted.isLoggedIn, "The ended session must not be restored")
        XCTAssertNil(restarted.sessionID)
        XCTAssertNil(restarted.getToken())
        XCTAssertNil(restarted.username)
        XCTAssertEqual(restarted.notificationDeviceConfigurations.first?.apnsDeviceToken, "device")
        XCTAssertNil(restarted.notificationDeviceConfigurations.first?.notificationsEncryptionKey)
        XCTAssertNil(KeychainHelper.shared.read(service: "EndingSessionID", account: "Artemis"))
    }

    func testAppExtensionDoesNotChangeTheLogin() {
        let session = loggedInSession(username: "a")
        session.saveToken("token")
        KeychainHelper.shared.save(Data((session.sessionID?.uuidString ?? "").utf8), service: "EndingSessionID", account: "Artemis")

        let notificationExtension = UserSession(readOnly: true)

        XCTAssertFalse(notificationExtension.isLoggedIn)
        XCTAssertNil(notificationExtension.getCurrentNotificationEncryptionKey())
        XCTAssertEqual(KeychainHelper.shared.read(service: "jwt", account: "Artemis"), Data("token".utf8),
                       "Only the app completes an interrupted end, as it may begin another login meanwhile")
    }

    func testLogoutWithoutSessionRemovesCredentials() {
        let session = UserSession()
        // A login stores its credentials before it begins its session.
        session.saveUsername(username: "a")
        session.savePassword(password: "secret")
        session.saveToken("token")

        session.setUserLoggedIn(isLoggedIn: false)

        XCTAssertNil(session.username)
        XCTAssertNil(session.password)
        XCTAssertNil(session.getToken())
    }

    func testKeyDoesNotDecryptWhileLoggedOut() {
        let session = loggedInSession(username: "a")
        // A key that stayed stored while the login status says logged out, for example written by an older version.
        KeychainHelper.shared.save(Data("false".utf8), service: "LoginStatus", account: "Artemis")

        XCTAssertNil(session.getCurrentNotificationEncryptionKey())
    }

    func testEndHandlersGetTheEndedSessionOnTheMainActor() throws {
        let session = loggedInSession(username: "a")
        let sessionID = try XCTUnwrap(session.sessionID)
        let ended = expectation(description: "end handler ran")
        session.addSessionEndHandler { endedSessionID in
            MainActor.assertIsolated()
            XCTAssertEqual(endedSessionID, sessionID)
            ended.fulfill()
        }

        DispatchQueue.global().async {
            session.setUserLoggedIn(isLoggedIn: false)
        }

        wait(for: [ended], timeout: 5)
    }

    // MARK: - Serialisation

    func testBeginAndEndKeepMemoryAndKeychainInLine() throws {
        let keychain = BlockingKeychainHelper(blockedService: "SessionID")
        KeychainHelper.shared = keychain
        let session = UserSession()
        let begun = expectation(description: "begin finished")
        let ended = DispatchSemaphore(value: 0)

        DispatchQueue.global().async {
            session.setUserLoggedIn(isLoggedIn: true)
            begun.fulfill()
        }
        keychain.waitUntilBlocked()
        DispatchQueue.global().async {
            session.setUserLoggedIn(isLoggedIn: false)
            ended.signal()
        }
        // The end must wait for the begin to store its session, or it would clear the session in memory while the
        // begin still writes it to the keychain.
        XCTAssertEqual(ended.wait(timeout: .now() + 0.5), .timedOut, "The end ran while the begin was storing its session")
        keychain.release()
        wait(for: [begun], timeout: 5)
        XCTAssertEqual(ended.wait(timeout: .now() + 5), .success)

        let restarted = UserSession()
        XCTAssertEqual(session.isLoggedIn, restarted.isLoggedIn, "Memory and keychain disagree about the login")
        XCTAssertEqual(session.sessionID, restarted.sessionID)
    }

    func testPerformIfCurrentRunsOnlyForTheCurrentSession() throws {
        let session = loggedInSession(username: "a")
        let sessionID = try XCTUnwrap(session.sessionID)

        XCTAssertEqual(session.performIfCurrent(sessionID) { 1 }, 1)
        XCTAssertNil(session.performIfCurrent(UUID()) { 1 })
        XCTAssertNil(session.performIfCurrent(nil) { 1 }, "A missing session must not count as current")
        session.setUserLoggedIn(isLoggedIn: false)
        XCTAssertNil(session.performIfCurrent(sessionID) { 1 })
        XCTAssertNil(session.performIfCurrent(nil) { 1 }, "A missing session must not count as current while logged out")
    }

    func testSessionCannotEndWhileAnOperationOfItRuns() throws {
        let session = loggedInSession(username: "a")
        let sessionID = try XCTUnwrap(session.sessionID)
        let entered = DispatchSemaphore(value: 0)
        let finish = DispatchSemaphore(value: 0)
        let ended = DispatchSemaphore(value: 0)
        let sessionIDAtEndOfOperation = OSAllocatedUnfairLock<UUID?>(initialState: nil)

        DispatchQueue.global().async {
            session.performIfCurrent(sessionID) {
                entered.signal()
                finish.wait()
                let current = session.sessionID
                sessionIDAtEndOfOperation.withLock { $0 = current }
            }
        }
        entered.wait()
        DispatchQueue.global().async {
            session.setUserLoggedIn(isLoggedIn: false)
            ended.signal()
        }
        XCTAssertEqual(ended.wait(timeout: .now() + 0.5), .timedOut, "The session ended while an operation of it ran")
        finish.signal()
        XCTAssertEqual(ended.wait(timeout: .now() + 5), .success)

        XCTAssertEqual(sessionIDAtEndOfOperation.withLock { $0 }, sessionID)
        XCTAssertNil(session.sessionID)
    }

    func testObserversSeeTheCommittedLogin() {
        let session = UserSession()
        let notified = expectation(description: "observer notified")
        withObservationTracking {
            _ = session.isLoggedIn
        } onChange: {
            XCTAssertTrue(session.isLoggedIn, "Observers must be notified after the login is committed")
            XCTAssertNotNil(session.sessionID)
            XCTAssertEqual(KeychainHelper.shared.read(service: "LoginStatus", account: "Artemis"), Data("true".utf8))
            notified.fulfill()
        }

        session.setUserLoggedIn(isLoggedIn: true)

        wait(for: [notified], timeout: 1)
    }

    func testObserversSeeANewNotificationConfiguration() {
        let session = loggedInSession(username: "observer")
        let notified = expectation(description: "observer notified")
        withObservationTracking {
            _ = session.getCurrentNotificationDeviceConfiguration()
        } onChange: {
            notified.fulfill()
        }

        session.saveNotificationDeviceConfiguration(token: nil, encryptionKey: nil, skippedNotifications: true)

        wait(for: [notified], timeout: 1)
    }

    func testObserversSeeTheKeysRemovedWhenTheSessionEnds() throws {
        let session = loggedInSession(username: "observer")
        let sessionID = try XCTUnwrap(session.sessionID)
        let notified = expectation(description: "observer notified")
        withObservationTracking {
            _ = session.notificationDeviceConfigurations
        } onChange: {
            notified.fulfill()
        }

        session.endSession(ifCurrent: sessionID)

        wait(for: [notified], timeout: 1)
        XCTAssertNil(session.notificationDeviceConfigurations.first?.notificationsEncryptionKey)
    }

    // MARK: - Helpers

    private func loggedInSession(username: String) -> UserSession {
        let session = UserSession()
        session.saveUsername(username: username)
        session.setUserLoggedIn(isLoggedIn: true)
        session.saveNotificationDeviceConfiguration(token: "device", encryptionKey: "a2V5", skippedNotifications: false)
        return session
    }
}

/// Holds the first write of `blockedService` until it is released.
private final class BlockingKeychainHelper: InMemoryKeychainHelper, @unchecked Sendable {
    private let blockedService: String
    private let blocked = DispatchSemaphore(value: 0)
    private let released = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var hasBlocked = false

    init(blockedService: String) {
        self.blockedService = blockedService
        super.init()
    }

    override func save(_ data: Data, service: String, account: String) {
        let shouldBlock = lock.withLock {
            guard service == blockedService, !hasBlocked else {
                return false
            }
            hasBlocked = true
            return true
        }
        if shouldBlock {
            blocked.signal()
            released.wait()
        }
        super.save(data, service: service, account: account)
    }

    func waitUntilBlocked() {
        blocked.wait()
    }

    func release() {
        released.signal()
    }
}
