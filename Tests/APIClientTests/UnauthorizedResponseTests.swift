import Common
import Foundation
import UserNotifications
import XCTest
@testable import APIClient
import SharedModels
@testable import UserStore

/// A 401 of the server means that the session of the login is dead, wherever the request was sent from. The generated
/// client did not notice it, and a 401 of another host that a redirect led to was taken for one of the server.
final class UnauthorizedResponseTests: XCTestCase {

    private struct ProbeRequest: APIRequest {
        typealias Response = RawResponse

        var method: HTTPMethod { .get }
        var resourceName: String { "api/core/probe" }
    }

    private var originalKeychain: KeychainHelper!
    private var originalOpenAPISession: URLSession!
    private let notificationCenter = NotificationCenterSpy()
    private let foreignURL = URL(string: "https://sso.example/landing")!

    override func setUp() {
        super.setUp()
        originalKeychain = KeychainHelper.shared
        KeychainHelper.shared = InMemoryKeychainHelper()
        APIClient.notificationCenter = { [notificationCenter] in notificationCenter }
        originalOpenAPISession = APIClient.openAPISession
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SessionSwitchingURLProtocol.self]
        APIClient.openAPISession = APIClient.makeOpenAPISession(configuration: configuration)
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
        super.tearDown()
    }

    private func logIn() {
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)
        UserSessionFactory.shared.saveToken("token-a")
    }

    private func multipartRequest() -> MultipartFormDataRequest {
        var request = MultipartFormDataRequest(path: "api/account/profile-picture", method: .put)
        request.addDataField(named: "file", filename: "picture.jpg", data: Data([1]), mimeType: "image/jpeg")
        return request
    }

    private func assertLoginEnded(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNil(UserSessionFactory.shared.sessionID, file: file, line: line)
        XCTAssertTrue(UserSessionFactory.shared.tokenExpired, file: file, line: line)
        XCTAssertEqual(notificationCenter.removedPending, 1, "The session ends exactly once", file: file, line: line)
    }

    private func assertLoginKept(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNotNil(UserSessionFactory.shared.sessionID, file: file, line: line)
        XCTAssertFalse(UserSessionFactory.shared.tokenExpired, file: file, line: line)
        XCTAssertEqual(notificationCenter.removedPending, 0, file: file, line: line)
    }

    // MARK: - Generated client

    func testGeneratedCallEndsTheSessionOnceOnUnauthorized() async {
        SessionSwitchingURLProtocol.install(.init(statusCode: 401, body: Data()))
        logIn()

        let result = await APIClient().call { client in
            try await client.getCalendarEventSubscriptionToken().ok
        }

        XCTAssertEqual(SessionSwitchingURLProtocol.requestCount, 3)
        assertLoginEnded()
        guard case .failure(let error) = result else {
            XCTFail("Expected a failure, got \(result)")
            return
        }
        XCTAssertEqual(error.status, 401, "The failure keeps the status")
    }

    func testGeneratedCallOfAnEndedSessionDoesNotEndTheNextLoginOnALateUnauthorized() async {
        SessionSwitchingURLProtocol.install(.init(statusCode: 401, body: Data(), beforeResponse: {
            if SessionSwitchingURLProtocol.requestCount == 3 {
                UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
                UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)
            }
        }))
        logIn()

        _ = await APIClient().call { client in
            try await client.getCalendarEventSubscriptionToken().ok
        }

        XCTAssertNotNil(UserSessionFactory.shared.sessionID, "A late 401 of the ended session must not end the next login")
        XCTAssertFalse(UserSessionFactory.shared.tokenExpired)
    }

    func testGeneratedCallDoesNotEndTheSessionOnForbidden() async {
        SessionSwitchingURLProtocol.install(.init(statusCode: 403, body: Data()))
        logIn()

        let result = await APIClient().call { client in
            try await client.getCalendarEventSubscriptionToken().ok
        }

        XCTAssertEqual(SessionSwitchingURLProtocol.requestCount, 1)
        assertLoginKept()
        if case .failure(let error) = result {
            XCTAssertNil(error.status)
        } else {
            XCTFail("Expected a failure, got \(result)")
        }
    }

    // MARK: - Requests

    func testRequestDoesNotEndTheSessionOnForbidden() async {
        SessionSwitchingURLProtocol.install(.init(statusCode: 403, body: Data()))
        logIn()

        _ = await APIClient().sendRequest(ProbeRequest())

        assertLoginKept()
    }

    func testMultipartRequestDoesNotEndTheSessionOnForbidden() async {
        SessionSwitchingURLProtocol.install(.init(statusCode: 403, body: Data()))
        logIn()

        let result: Swift.Result<(RawResponse, Int), APIClientError> = await APIClient().sendRequest(multipartRequest())

        assertLoginKept()
        XCTAssertNotNil(result.failureValue)
    }

    func testRequestEndsTheSessionOnUnauthorizedOfTheServer() async {
        SessionSwitchingURLProtocol.install(.init(statusCode: 401, body: Data()))
        logIn()

        _ = await APIClient().sendRequest(ProbeRequest())

        assertLoginEnded()
    }

    func testMultipartRequestEndsTheSessionOnUnauthorizedOfTheServer() async {
        SessionSwitchingURLProtocol.install(.init(statusCode: 401, body: Data()))
        logIn()

        let _: Swift.Result<(RawResponse, Int), APIClientError> = await APIClient().sendRequest(multipartRequest())

        assertLoginEnded()
    }

    func testRequestDoesNotEndTheSessionOnUnauthorizedOfAnotherOrigin() async {
        SessionSwitchingURLProtocol.install(.init(statusCode: 401, body: Data(), redirect: foreignURL))
        logIn()

        let result = await APIClient().sendRequest(ProbeRequest())

        XCTAssertNotNil(result.failureValue)
        XCTAssertEqual(SessionSwitchingURLProtocol.requests.last?.url, foreignURL, "The 401 came from the other origin")
        assertLoginKept()
    }

    func testMultipartRequestDoesNotEndTheSessionOnUnauthorizedOfAnotherOrigin() async {
        SessionSwitchingURLProtocol.install(.init(statusCode: 401, body: Data(), redirect: foreignURL))
        logIn()

        let result: Swift.Result<(RawResponse, Int), APIClientError> = await APIClient().sendRequest(multipartRequest())

        XCTAssertNotNil(result.failureValue)
        XCTAssertEqual(SessionSwitchingURLProtocol.requests.last?.url, foreignURL, "The 401 came from the other origin")
        assertLoginKept()
    }
}

private extension Swift.Result where Failure == APIClientError {
    var failureValue: Failure? {
        if case .failure(let failure) = self {
            return failure
        }
        return nil
    }
}

private final class NotificationCenterSpy: PendingNotificationRemoving, @unchecked Sendable {
    private let lock = NSLock()
    private var removed = 0

    var removedPending: Int { lock.withLock { removed } }

    func removeAllPendingNotificationRequests() {
        lock.withLock { removed += 1 }
    }
}
