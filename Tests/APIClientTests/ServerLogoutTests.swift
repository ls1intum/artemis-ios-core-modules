import Common
import Foundation
import UserNotifications
import XCTest
@testable import APIClient
@testable import UserStore

/// Signing out only cleared the login on the device, so the session stayed valid on the server. The server logout ends
/// it there, as best effort: it must never keep the device from signing out, and a 401 on it must not end the login.
final class ServerLogoutTests: XCTestCase {

    private var originalKeychain: KeychainHelper!
    private let notificationCenter = NotificationCenterSpy()

    override func setUp() {
        super.setUp()
        originalKeychain = KeychainHelper.shared
        KeychainHelper.shared = InMemoryKeychainHelper()
        APIClient.notificationCenter = { [notificationCenter] in notificationCenter }
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        UserSessionFactory.shared.setTokenExpired(expired: false)
    }

    override func tearDown() {
        SessionSwitchingURLProtocol.uninstall()
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        UserSessionFactory.shared.setTokenExpired(expired: false)
        KeychainHelper.shared = originalKeychain
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        APIClient.notificationCenter = { UNUserNotificationCenter.current() }
        super.tearDown()
    }

    private func logIn(token: String? = "token-a") {
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)
        UserSessionFactory.shared.saveToken(token)
    }

    func testServerLogoutIsPostedWithTheTokenOfTheCurrentSession() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data()))
        logIn()
        // The cookie storage already holds the credentials of another login.
        let cookie = try XCTUnwrap(HTTPCookie(properties: [.name: "jwt", .value: "token-b", .domain: "artemis.tum.de", .path: "/"]))
        HTTPCookieStorage.shared.setCookie(cookie)

        await APIClient().endServerSession()

        XCTAssertEqual(SessionSwitchingURLProtocol.requests,
                       [.init(method: "POST", url: URL(string: "https://artemis.tum.de/api/core/public/logout"), timeout: 3)])
        XCTAssertEqual(SessionSwitchingURLProtocol.cookieHeaders, ["jwt=token-a"])
    }

    func testServerLogoutIsSentWhileTheLoginIsStillStored() async throws {
        let seen = Seen()
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data(), beforeResponse: {
            seen.set(loggedIn: UserSessionFactory.shared.isLoggedIn, token: UserSessionFactory.shared.getToken())
        }))
        logIn()

        await APIClient().endServerSession()
        APIClient().performLogout()

        XCTAssertTrue(try XCTUnwrap(seen.loggedIn), "The server logout comes before the local one")
        XCTAssertEqual(seen.token, "token-a")
        XCTAssertNil(UserSessionFactory.shared.sessionID)
        XCTAssertNil(UserSessionFactory.shared.getToken())
    }

    func testServerLogoutThatTheServerRejectsDoesNotEndTheLogin() async {
        SessionSwitchingURLProtocol.install(.init(statusCode: 401, body: Data()))
        logIn()

        await APIClient().endServerSession()

        XCTAssertEqual(SessionSwitchingURLProtocol.requestCount, 1, "A 401 on the logout is not retried")
        XCTAssertNotNil(UserSessionFactory.shared.sessionID, "A 401 only says that the server ended the session already")
        XCTAssertFalse(UserSessionFactory.shared.tokenExpired)
        XCTAssertEqual(notificationCenter.removedPending, 0)
    }

    func testServerLogoutThatFailsIsIgnored() async {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data(), failure: .timedOut))
        logIn()

        await APIClient().endServerSession()

        XCTAssertEqual(SessionSwitchingURLProtocol.requestCount, 1)
        XCTAssertNotNil(UserSessionFactory.shared.sessionID)
    }

    func testServerLogoutIsNotSentWithoutALogin() async {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data()))

        await APIClient().endServerSession()

        XCTAssertEqual(SessionSwitchingURLProtocol.requestCount, 0)
    }

    func testServerLogoutIsNotSentWithoutAToken() async {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data()))
        logIn(token: nil)

        await APIClient().endServerSession()

        XCTAssertEqual(SessionSwitchingURLProtocol.requestCount, 0)
    }

    func testServerLogoutOfAnEndedSessionIsNotSent() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data()))
        logIn()
        let endedSessionID = try XCTUnwrap(UserSessionFactory.shared.sessionID)
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        logIn(token: "token-b")

        await UserSession.withRequiredSession(endedSessionID) {
            await APIClient().endServerSession()
        }

        XCTAssertEqual(SessionSwitchingURLProtocol.requestCount, 0, "The next login's token must not end the session of an earlier one")
    }
}

private final class Seen: @unchecked Sendable {
    private let lock = NSLock()
    private var values: (loggedIn: Bool?, token: String?) = (nil, nil)

    var loggedIn: Bool? { lock.withLock { values.loggedIn } }
    var token: String? { lock.withLock { values.token } }

    func set(loggedIn: Bool, token: String?) {
        lock.withLock { values = (loggedIn, token) }
    }
}

private final class NotificationCenterSpy: PendingNotificationRemoving, @unchecked Sendable {
    private(set) var removedPending = 0

    func removeAllPendingNotificationRequests() {
        removedPending += 1
    }
}
