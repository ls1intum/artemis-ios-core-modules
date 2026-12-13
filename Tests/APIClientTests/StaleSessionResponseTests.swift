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

    private struct ForeignServerRequest: APIRequest {
        typealias Response = RawResponse

        var method: HTTPMethod { .get }
        var resourceName: String { "https://other-server.example/api/core/probe" }
    }

    private var originalKeychain: KeychainHelper!
    private var originalOpenAPISession: URLSession!
    private let notificationCenter = NotificationCenterSpy()

    override func setUp() {
        super.setUp()
        originalKeychain = KeychainHelper.shared
        KeychainHelper.shared = InMemoryKeychainHelper()
        APIClient.notificationCenter = { [notificationCenter] in notificationCenter }
        originalOpenAPISession = APIClient.openAPISession
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SessionSwitchingURLProtocol.self]
        configuration.httpCookieStorage = nil
        APIClient.openAPISession = URLSession(configuration: configuration)
        UserDefaults.standard.removeObject(forKey: UserSession.cachedAccountKey)
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        UserSessionFactory.shared.setTokenExpired(expired: false)
    }

    override func tearDown() {
        SessionSwitchingURLProtocol.uninstall()
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        UserSessionFactory.shared.setTokenExpired(expired: false)
        KeychainHelper.shared = originalKeychain
        APIClient.openAPISession = originalOpenAPISession
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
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

    func testRequestCarriesTheCredentialsOfItsSessionNotThoseInTheCookieStorage() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data()))
        let sessionID = try logIn()
        UserSessionFactory.shared.saveToken("token-a")
        // The cookie storage already holds the credentials of another login.
        let cookie = try XCTUnwrap(HTTPCookie(properties: [.name: "jwt", .value: "token-b", .domain: "artemis.tum.de", .path: "/"]))
        HTTPCookieStorage.shared.setCookie(cookie)

        _ = await UserSession.withRequiredSession(sessionID) {
            await APIClient().sendRequest(ProbeRequest())
        }

        XCTAssertEqual(SessionSwitchingURLProtocol.cookieHeaders, ["jwt=token-a"])
    }

    func testOpenAPIRequestAfterASwitchInsideTheOperationIsNotSent() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data()))
        _ = try logIn()

        _ = await APIClient().call { client in
            // The operation can suspend before it sends, and the login can change meanwhile.
            Self.switchToNextLogin()
            return try await client.getCalendarEventSubscriptionToken().ok
        }

        XCTAssertEqual(SessionSwitchingURLProtocol.requestCount, 0)
    }

    func testOpenAPIRequestCarriesTheCredentialsOfItsSession() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data()))
        _ = try logIn()
        UserSessionFactory.shared.saveToken("token-a")

        _ = await APIClient().call { client in
            try await client.getCalendarEventSubscriptionToken().ok
        }

        XCTAssertEqual(SessionSwitchingURLProtocol.cookieHeaders, ["jwt=token-a"])
    }

    func testTokenOfTheSessionIsNotSentToAnotherServer() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data()))
        let sessionID = try logIn()
        UserSessionFactory.shared.saveToken("token-a")

        _ = await UserSession.withRequiredSession(sessionID) {
            await APIClient().sendRequest(ForeignServerRequest())
        }

        XCTAssertEqual(SessionSwitchingURLProtocol.cookieHeaders, [nil])
    }

    func testOpenAPIRequestCarriesCookiesScopedToItsPath() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data()))
        _ = try logIn()
        let host = try XCTUnwrap(UserSessionFactory.shared.institution?.baseURL?.host())
        let cookie = try XCTUnwrap(HTTPCookie(properties: [.name: "scoped", .value: "1", .domain: host, .path: "/api"]))
        HTTPCookieStorage.shared.setCookie(cookie)

        _ = await APIClient().call { client in
            try await client.getCalendarEventSubscriptionToken().ok
        }

        XCTAssertEqual(SessionSwitchingURLProtocol.cookieHeaders, ["scoped=1"])
    }

    func testOpenAPICallOfAnEndedSessionFailsAsEnded() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data()))
        let endedSessionID = try logIn()
        Self.switchToNextLogin()

        let result = await UserSession.withRequiredSession(endedSessionID) {
            await APIClient().call { client in
                try await client.getCalendarEventSubscriptionToken().ok
            }
        }

        guard case .failure(let error) = result else {
            XCTFail("Expected a failure, got \(result)")
            return
        }
        XCTAssertEqual(error.title, APIClientError.sessionEnded.title)
    }

    func testRenewedTokenOfTheCurrentSessionIsKept() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data(), headers: ["Set-Cookie": "jwt=token-renewed; Path=/"]))
        let sessionID = try logIn()
        UserSessionFactory.shared.saveToken("token-a")

        _ = await UserSession.withRequiredSession(sessionID) {
            await APIClient().sendRequest(ProbeRequest())
        }

        XCTAssertEqual(UserSessionFactory.shared.getToken(), "token-renewed")
    }

    func testCookiesOfAResponseOfAnEndedSessionAreNotStored() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200,
                                                  body: Data(),
                                                  headers: ["Set-Cookie": "jwt=token-old; Path=/"],
                                                  beforeResponse: Self.switchToNextLogin))
        let sessionID = try logIn()

        _ = await UserSession.withRequiredSession(sessionID) {
            await APIClient().sendRequest(ProbeRequest())
        }

        XCTAssertNil(UserSessionFactory.shared.getToken())
        XCTAssertFalse((HTTPCookieStorage.shared.cookies ?? []).contains { $0.name == "jwt" }, "The next login must not get the old token")
    }

    func testSessionEndedErrorsAreEqual() {
        XCTAssertEqual(APIClientError.sessionEnded, APIClientError.sessionEnded)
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

    func testNextLoginCannotBeginWhileTheExpiredSessionEnds() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 401, body: Data()))
        _ = try logIn()
        let events = EventLog()
        notificationCenter.onRemove = {
            let began = DispatchSemaphore(value: 0)
            DispatchQueue.global().async {
                UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)
                events.append("began")
                began.signal()
            }
            // Gives the next login the chance to begin in the middle of the end of the expired one.
            _ = began.wait(timeout: .now() + 0.3)
            events.append("removed")
        }

        _ = await APIClient().sendRequest(ProbeRequest())
        for _ in 0..<200 where events.entries.count < 2 {
            try await Task.sleep(for: .milliseconds(10))
        }

        XCTAssertEqual(events.entries, ["removed", "began"], "The reminder of the next login must not be removed")
        XCTAssertNotNil(UserSessionFactory.shared.sessionID)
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

    func testAccountRequestedWhileLoggedOutIsNotCachedAfterALoginEndedMeanwhile() async {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Self.accountJSON, beforeResponse: {
            UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)
            UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        }))

        _ = await AccountServiceImpl().getAccount()

        XCTAssertNil(UserDefaults.standard.object(forKey: UserSession.cachedAccountKey), "The cleared account must not come back")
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
    var onRemove: () -> Void = {}

    func removeAllPendingNotificationRequests() {
        onRemove()
    }
}

private final class EventLog: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []

    var entries: [String] {
        lock.withLock { storage }
    }

    func append(_ entry: String) {
        lock.withLock { storage.append(entry) }
    }
}
