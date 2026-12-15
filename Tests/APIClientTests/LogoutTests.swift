import Common
import Foundation
import UserNotifications
import XCTest
@testable import APIClient
@testable import UserStore

/// Logout used to end the session and remove its credentials on a later main-actor turn, so a request sent right
/// after it still carried them, and the delayed removal could hit the next login instead.
final class LogoutTests: XCTestCase {

    private var originalKeychain: KeychainHelper!
    private let notificationCenter = NotificationCenterSpy()

    override func setUp() {
        super.setUp()
        originalKeychain = KeychainHelper.shared
        KeychainHelper.shared = InMemoryKeychainHelper()
        APIClient.notificationCenter = { [notificationCenter] in notificationCenter }
    }

    override func tearDown() {
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        KeychainHelper.shared = originalKeychain
        APIClient.notificationCenter = { UNUserNotificationCenter.current() }
        super.tearDown()
    }

    func testLogoutEndsTheSessionBeforeReturning() throws {
        let session = UserSessionFactory.shared
        session.setUserLoggedIn(isLoggedIn: true)
        session.saveToken("token")
        session.saveUsername(username: "a")
        let cookie = try XCTUnwrap(HTTPCookie(properties: [.name: "jwt", .value: "token", .domain: "example.org", .path: "/"]))
        HTTPCookieStorage.shared.setCookie(cookie)

        APIClient().performLogout()

        XCTAssertNil(session.sessionID)
        XCTAssertNil(session.getToken())
        XCTAssertNil(session.username)
        XCTAssertFalse(HTTPCookieStorage.shared.cookies?.contains { $0.name == "jwt" } ?? false)
        XCTAssertEqual(notificationCenter.removedPending, 1)
    }

    func testDelayedWorkOfTheLogoutCannotEndTheNextLogin() async throws {
        let session = UserSessionFactory.shared
        session.setUserLoggedIn(isLoggedIn: true)
        APIClient().performLogout()
        session.saveUsername(username: "b")
        session.setUserLoggedIn(isLoggedIn: true)
        let newerSessionID = try XCTUnwrap(session.sessionID)

        // Give anything the logout deferred to the main actor the chance to run.
        for _ in 0..<100 {
            await Task.yield()
        }
        await MainActor.run {}

        XCTAssertEqual(session.sessionID, newerSessionID)
        XCTAssertEqual(session.username, "b")
    }
}

private final class NotificationCenterSpy: PendingNotificationRemoving, @unchecked Sendable {
    private(set) var removedPending = 0

    func removeAllPendingNotificationRequests() {
        removedPending += 1
    }
}
