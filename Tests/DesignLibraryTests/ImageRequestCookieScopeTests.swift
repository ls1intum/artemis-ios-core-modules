import XCTest
@testable import DesignLibrary

final class ImageRequestCookieScopeTests: XCTestCase {

    private let server = URL(string: "https://artemis.tum.de")!

    // MARK: isSameOrigin

    func testSameOriginWithPath() {
        XCTAssertTrue(isSameOrigin("https://artemis.tum.de/api/core/files/a.png"))
    }

    func testExplicitDefaultPortIsSameOrigin() {
        XCTAssertTrue(isSameOrigin("https://artemis.tum.de:443/a.png"))
        XCTAssertTrue(ImageRequestCookieScope.isSameOrigin(server, as: URL(string: "https://artemis.tum.de:443/")))
    }

    func testHostAndSchemeCaseIsIgnored() {
        XCTAssertTrue(isSameOrigin("HTTPS://ARTEMIS.TUM.DE/a.png"))
    }

    func testDifferentPortIsRejected() {
        XCTAssertFalse(isSameOrigin("https://artemis.tum.de:8443/a.png"))
    }

    func testDifferentSchemeIsRejected() {
        XCTAssertFalse(isSameOrigin("http://artemis.tum.de/a.png"))
    }

    func testSubdomainIsRejected() {
        XCTAssertFalse(isSameOrigin("https://images.artemis.tum.de/a.png"))
    }

    func testParentDomainIsRejected() {
        XCTAssertFalse(isSameOrigin("https://tum.de/a.png"))
    }

    func testOtherHostIsRejected() {
        XCTAssertFalse(isSameOrigin("https://example.org/a.png"))
    }

    func testUserInfoDoesNotChangeTheHost() {
        XCTAssertFalse(isSameOrigin("https://artemis.tum.de@example.org/a.png"))
        XCTAssertTrue(isSameOrigin("https://user@artemis.tum.de/a.png"))
    }

    func testHostWithSuffixIsRejected() {
        XCTAssertFalse(isSameOrigin("https://artemis.tum.de.example.org/a.png"))
    }

    func testPercentEncodedHostIsComparedDecoded() {
        XCTAssertTrue(isSameOrigin("https://artemis%2Etum%2Ede/a.png"))
    }

    func testIPv6Host() {
        let ipv6Server = URL(string: "http://[::1]:8080")
        XCTAssertTrue(ImageRequestCookieScope.isSameOrigin(URL(string: "http://[::1]:8080/a.png")!, as: ipv6Server))
        XCTAssertFalse(ImageRequestCookieScope.isSameOrigin(URL(string: "http://[::1]:8081/a.png")!, as: ipv6Server))
    }

    func testNonHTTPSchemesAreRejected() {
        XCTAssertFalse(isSameOrigin("file:///etc/passwd"))
        XCTAssertFalse(isSameOrigin("data:image/png;base64,AAAA"))
        XCTAssertFalse(isSameOrigin("local://image"))
    }

    func testMissingHostIsRejected() {
        XCTAssertFalse(isSameOrigin("https:///a.png"))
    }

    func testMissingServerURLIsRejected() {
        XCTAssertFalse(ImageRequestCookieScope.isSameOrigin(server, as: nil))
    }

    // MARK: scoped

    func testSameOriginRequestGetsCookieFromStore() throws {
        let storage = try makeStorage(with: cookie(secure: true))
        let request = URLRequest(url: server.appending(path: "a.png"))

        let scoped = ImageRequestCookieScope.scoped(request, to: server, cookieStorage: storage)

        XCTAssertEqual(scoped.value(forHTTPHeaderField: "Cookie"), "jwt=test-jwt")
        XCTAssertFalse(scoped.httpShouldHandleCookies)
    }

    func testForeignRequestLosesIncomingCookie() throws {
        let storage = try makeStorage(with: cookie(secure: true))
        var request = URLRequest(url: URL(string: "https://example.org/a.png")!)
        request.setValue("jwt=test-jwt", forHTTPHeaderField: "Cookie")

        let scoped = ImageRequestCookieScope.scoped(request, to: server, cookieStorage: storage)

        XCTAssertNil(scoped.value(forHTTPHeaderField: "Cookie"))
        XCTAssertFalse(scoped.httpShouldHandleCookies)
    }

    func testSameOriginRequestWithEmptyStoreLosesIncomingCookie() throws {
        let storage = try makeStorage(with: nil)
        var request = URLRequest(url: server.appending(path: "a.png"))
        request.setValue("jwt=stale", forHTTPHeaderField: "Cookie")

        let scoped = ImageRequestCookieScope.scoped(request, to: server, cookieStorage: storage)

        XCTAssertNil(scoped.value(forHTTPHeaderField: "Cookie"))
    }

    func testCookieWithOtherPathIsNotSent() throws {
        let storage = try makeStorage(with: cookie(secure: true, path: "/api/other"))
        let request = URLRequest(url: server.appending(path: "api/core/files/a.png"))

        let scoped = ImageRequestCookieScope.scoped(request, to: server, cookieStorage: storage)

        XCTAssertNil(scoped.value(forHTTPHeaderField: "Cookie"))
    }

    func testSecureCookieIsNotSentOverHTTP() throws {
        let httpServer = URL(string: "http://artemis.tum.de")!
        let storage = try makeStorage(with: cookie(secure: true))
        let request = URLRequest(url: httpServer.appending(path: "a.png"))

        let scoped = ImageRequestCookieScope.scoped(request, to: httpServer, cookieStorage: storage)

        XCTAssertNil(scoped.value(forHTTPHeaderField: "Cookie"))
    }

    func testUnrelatedHeadersArePreserved() throws {
        let storage = try makeStorage(with: cookie(secure: true))
        var request = URLRequest(url: URL(string: "https://example.org/a.png")!)
        request.setValue("image/png", forHTTPHeaderField: "Accept")
        request.setValue("jwt=test-jwt", forHTTPHeaderField: "Cookie")

        let scoped = ImageRequestCookieScope.scoped(request, to: server, cookieStorage: storage)

        XCTAssertEqual(scoped.value(forHTTPHeaderField: "Accept"), "image/png")
    }

    // MARK: Helpers

    private func isSameOrigin(_ urlString: String) -> Bool {
        guard let url = URL(string: urlString) else {
            return false
        }
        return ImageRequestCookieScope.isSameOrigin(url, as: server)
    }

    private func cookie(secure: Bool, path: String = "/") -> HTTPCookie? {
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: "jwt",
            .value: "test-jwt",
            .domain: "artemis.tum.de",
            .path: path
        ]
        if secure {
            properties[.secure] = "TRUE"
        }
        return HTTPCookie(properties: properties)
    }

    private func makeStorage(with cookie: HTTPCookie?) throws -> HTTPCookieStorage {
        let storage = try XCTUnwrap(URLSessionConfiguration.ephemeral.httpCookieStorage)
        storage.cookieAcceptPolicy = .always
        if let cookie {
            storage.setCookie(cookie)
        }
        return storage
    }
}
