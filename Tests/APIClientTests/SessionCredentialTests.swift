import Common
import Foundation
import SharedModels
import XCTest
@testable import APIClient
@testable import UserStore

/// A request of one login session could carry the credentials of the next one, because the URL loading system added
/// whatever token the cookie storage held when it sent the request. Its token could also go to another server.
final class SessionCredentialTests: XCTestCase {

    private struct ForeignServerRequest: APIRequest {
        typealias Response = RawResponse

        var method: HTTPMethod { .get }
        var resourceName: String { "https://other-server.example/api/core/probe" }
    }

    private struct DefaultPortRequest: APIRequest {
        typealias Response = RawResponse

        var method: HTTPMethod { .get }
        var resourceName: String { "https://artemis.tum.de:443/api/core/probe" }
    }

    private struct ProbeRequest: APIRequest {
        typealias Response = RawResponse

        var method: HTTPMethod { .get }
        var resourceName: String { "api/core/probe" }
    }

    private var originalKeychain: KeychainHelper!
    private var originalOpenAPISession: URLSession!

    override func setUp() {
        super.setUp()
        originalKeychain = KeychainHelper.shared
        KeychainHelper.shared = InMemoryKeychainHelper()
        originalOpenAPISession = APIClient.openAPISession
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SessionSwitchingURLProtocol.self]
        APIClient.openAPISession = APIClient.makeOpenAPISession(configuration: configuration)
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

    func testRenewedTokenOfTheCurrentSessionIsKept() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data(), headers: ["Set-Cookie": "jwt=token-renewed; Path=/"]))
        let sessionID = try logIn()
        UserSessionFactory.shared.saveToken("token-a")

        _ = await UserSession.withRequiredSession(sessionID) {
            await APIClient().sendRequest(ProbeRequest())
        }

        XCTAssertEqual(UserSessionFactory.shared.getToken(), "token-renewed")
    }

    func testCookieThatRemovesTheTokenDoesNotReplaceIt() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data(), headers: ["Set-Cookie": "jwt=; Max-Age=0; Path=/"]))
        let sessionID = try logIn()
        UserSessionFactory.shared.saveToken("token-a")

        _ = await UserSession.withRequiredSession(sessionID) {
            await APIClient().sendRequest(ProbeRequest())
        }

        XCTAssertEqual(UserSessionFactory.shared.getToken(), "token-a", "An empty or expired token is no token")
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

    func testTokenFromAnotherServerDoesNotReplaceTheTokenOfTheSession() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data(), headers: ["Set-Cookie": "jwt=foreign; Path=/"]))
        let sessionID = try logIn()
        UserSessionFactory.shared.saveToken("token-a")

        _ = await UserSession.withRequiredSession(sessionID) {
            await APIClient().sendRequest(ForeignServerRequest())
        }

        XCTAssertEqual(UserSessionFactory.shared.getToken(), "token-a")
    }

    func testRequestWithTheExplicitDefaultPortOfTheServerCarriesTheToken() async throws {
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data()))
        XCTAssertEqual(UserSessionFactory.shared.institution?.baseURL?.host(), "artemis.tum.de")
        let sessionID = try logIn()
        UserSessionFactory.shared.saveToken("token-a")

        _ = await UserSession.withRequiredSession(sessionID) {
            await APIClient().sendRequest(DefaultPortRequest())
        }

        XCTAssertEqual(SessionSwitchingURLProtocol.cookieHeaders, ["jwt=token-a"])
    }

    func testTokenDoesNotFollowARedirectToAnotherServer() async throws {
        let foreignURL = try XCTUnwrap(URL(string: "https://other-server.example/landing"))
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data(), redirect: foreignURL))
        let sessionID = try logIn()
        UserSessionFactory.shared.saveToken("token-a")

        _ = await UserSession.withRequiredSession(sessionID) {
            await APIClient().sendRequest(ProbeRequest())
        }

        XCTAssertEqual(SessionSwitchingURLProtocol.cookieHeaders, ["jwt=token-a", nil])
    }

    func testOpenAPICallDoesNotTakeCookiesOfAnotherServerAsThoseOfItsServer() async throws {
        let foreignURL = try XCTUnwrap(URL(string: "https://other-server.example/landing"))
        SessionSwitchingURLProtocol.install(.init(statusCode: 200, body: Data(), headers: ["Set-Cookie": "jwt=foreign; Path=/"], redirect: foreignURL))
        _ = try logIn()
        UserSessionFactory.shared.saveToken("token-a")

        _ = await APIClient().call { client in
            try await client.getCalendarEventSubscriptionToken().ok
        }

        XCTAssertEqual(UserSessionFactory.shared.getToken(), "token-a")
        XCTAssertEqual(SessionSwitchingURLProtocol.cookieHeaders, ["jwt=token-a"], "The redirect to another server must not be followed")
    }
}
