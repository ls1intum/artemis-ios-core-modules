import Foundation
import UserNotifications
import XCTest
@testable import APIClient
import SharedModels
@testable import SharedServices
@testable import UserStore

/// Requests and responses were not bound to the login session they were made for: work of one login could send
/// with the credentials of the next, a 401 of an ended login was retried with the next login's credentials and then
/// logged that login out, and an account loaded for one login became the cached account of the next.
final class StaleSessionResponseTests: XCTestCase {

    private struct ProbeRequest: APIRequest {
        typealias Response = RawResponse

        var method: HTTPMethod { .get }
        var resourceName: String { "api/core/probe" }
    }

    private var originalKeychain: KeychainHelper!
    private let notificationCenter = NotificationCenterSpy()

    override func setUp() {
        super.setUp()
        originalKeychain = KeychainHelper.shared
        KeychainHelper.shared = InMemoryKeychainHelper()
        APIClient.notificationCenter = { [notificationCenter] in notificationCenter }
        UserDefaults.standard.removeObject(forKey: UserSession.cachedAccountKey)
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        UserSessionFactory.shared.setTokenExpired(expired: false)
    }

    override func tearDown() {
        SessionSwitchingURLProtocol.uninstall()
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        UserSessionFactory.shared.setTokenExpired(expired: false)
        KeychainHelper.shared = originalKeychain
        APIClient.notificationCenter = { UNUserNotificationCenter.current() }
        UserDefaults.standard.removeObject(forKey: UserSession.cachedAccountKey)
        super.tearDown()
    }

    private static func switchToNextLogin() {
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)
    }

    private func logIn() throws -> UUID {
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)
        return try XCTUnwrap(UserSessionFactory.shared.sessionID)
    }

    // MARK: - Dispatch

    func testRequestOfAnEndedSessionIsNotSent() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data()))
        let endedSessionID = try logIn()
        Self.switchToNextLogin()

        let result = await UserSession.withRequiredSession(endedSessionID) {
            await APIClient().sendRequest(ProbeRequest())
        }

        XCTAssertEqual(SessionSwitchingURLProtocol.requestCount, 0, "The request must not be sent with the next login's credentials")
        XCTAssertTrue(result.isSessionEnded)
    }

    func testRequestBoundToNoSessionIsNotSent() async {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data()))

        let result = await UserSession.withRequiredSession(nil) {
            await APIClient().sendRequest(ProbeRequest())
        }

        XCTAssertEqual(SessionSwitchingURLProtocol.requestCount, 0, "A missing session must not count as current")
        XCTAssertTrue(result.isSessionEnded)
    }

    func testRequestOfTheCurrentSessionIsSent() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data()))
        let sessionID = try logIn()

        let result = await UserSession.withRequiredSession(sessionID) {
            await APIClient().sendRequest(ProbeRequest())
        }

        XCTAssertEqual(SessionSwitchingURLProtocol.requestCount, 1)
        XCTAssertNil(result.failure)
    }

    func testOpenAPICallOfAnEndedSessionIsNotSent() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data()))
        let endedSessionID = try logIn()
        Self.switchToNextLogin()

        _ = await UserSession.withRequiredSession(endedSessionID) {
            await APIClient().call { client in
                try await client.getCalendarEventSubscriptionToken().ok
            }
        }

        XCTAssertEqual(SessionSwitchingURLProtocol.requestCount, 0)
    }

    // MARK: - Late responses

    func testUnauthorizedResponseOfAnEndedSessionDoesNotEndTheNextLogin() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 401, body: Data(), beforeResponse: Self.switchToNextLogin))
        _ = try logIn()

        let result = await APIClient().sendRequest(ProbeRequest())

        XCTAssertEqual(SessionSwitchingURLProtocol.requestCount, 1, "The request must not be sent again with the next login's credentials")
        XCTAssertNotNil(UserSessionFactory.shared.sessionID, "A late 401 of the ended session must not end the next login")
        XCTAssertFalse(UserSessionFactory.shared.tokenExpired)
        XCTAssertNotNil(result.failure)
    }

    func testLastUnauthorizedResponseOfAnEndedSessionDoesNotEndTheNextLogin() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 401, body: Data(), beforeResponse: {
            if SessionSwitchingURLProtocol.requestCount == 3 {
                Self.switchToNextLogin()
            }
        }))
        _ = try logIn()

        _ = await APIClient().sendRequest(ProbeRequest())

        XCTAssertEqual(SessionSwitchingURLProtocol.requestCount, 3)
        XCTAssertNotNil(UserSessionFactory.shared.sessionID, "A late 401 of the ended session must not end the next login")
        XCTAssertFalse(UserSessionFactory.shared.tokenExpired)
    }

    func testUnauthorizedResponseOfTheCurrentSessionEndsIt() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 401, body: Data()))
        _ = try logIn()

        _ = await APIClient().sendRequest(ProbeRequest())

        XCTAssertEqual(SessionSwitchingURLProtocol.requestCount, 3)
        XCTAssertNil(UserSessionFactory.shared.sessionID)
        XCTAssertTrue(UserSessionFactory.shared.tokenExpired)
    }

    func testUnauthorizedResponseOfARequestSentWhileLoggedOutDoesNotEndALogin() async {
        SessionSwitchingURLProtocol.install(.init(statusCode: 401, body: Data(), beforeResponse: {
            UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)
        }))

        _ = await APIClient().sendRequest(ProbeRequest())

        XCTAssertNotNil(UserSessionFactory.shared.sessionID)
    }

    func testOpenAPIRetryOfAnEndedSessionIsNotSent() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 401, body: Data(), beforeResponse: Self.switchToNextLogin))
        _ = try logIn()

        _ = await APIClient().call { client in
            try await client.getCalendarEventSubscriptionToken().ok
        }

        XCTAssertEqual(SessionSwitchingURLProtocol.requestCount, 1)
    }

    // MARK: - Account

    private static let accountJSON = Data(#"{"id": 1, "login": "a", "name": "A", "firstName": "A", "email": "a@example.org", "langKey": "en"}"#.utf8)

    func testAccountOfAnEndedSessionIsNotCachedForTheNextLogin() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Self.accountJSON, beforeResponse: Self.switchToNextLogin))
        _ = try logIn()

        let result = await AccountServiceImpl().getAccount()

        XCTAssertNotNil(result.value)
        XCTAssertNil(UserDefaults.standard.object(forKey: UserSession.cachedAccountKey), "The next login must not get the previous account")
    }

    func testAccountLoadedDuringLoginIsCached() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Self.accountJSON))

        _ = await AccountServiceImpl().getAccount()
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)

        XCTAssertEqual(UserSessionFactory.shared.user?.login, "a")
    }
}

private extension Swift.Result where Failure == APIClientError {
    var failure: Failure? {
        if case .failure(let failure) = self {
            return failure
        }
        return nil
    }

    var isSessionEnded: Bool {
        if case .failure(.sessionEnded) = self {
            return true
        }
        return false
    }
}

private final class NotificationCenterSpy: PendingNotificationRemoving, @unchecked Sendable {
    func removeAllPendingNotificationRequests() {}
}
