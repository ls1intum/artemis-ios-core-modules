import XCTest
@testable import Login

/// Users type the address of their Artemis server the way the browser shows it, often without `https://`.
/// Without a scheme the text became a relative URL without host, every request failed and the login screen
/// claimed the server was no Artemis instance.
final class CustomInstanceURLTests: XCTestCase {

    func testAddsHttpsWhenSchemeIsMissing() {
        XCTAssertEqual(CustomInstanceURL.normalized("artemis-test3.artemis.cit.tum.de")?.absoluteString,
                       "https://artemis-test3.artemis.cit.tum.de")
    }

    func testKeepsExplicitHttps() {
        XCTAssertEqual(CustomInstanceURL.normalized("https://artemis.tum.de")?.absoluteString,
                       "https://artemis.tum.de")
    }

    func testKeepsExplicitHttp() {
        XCTAssertEqual(CustomInstanceURL.normalized("http://localhost:8080")?.absoluteString,
                       "http://localhost:8080")
    }

    func testLowercasesScheme() {
        XCTAssertEqual(CustomInstanceURL.normalized("HTTPS://artemis.tum.de")?.absoluteString,
                       "https://artemis.tum.de")
    }

    func testKeepsPortWithoutScheme() {
        XCTAssertEqual(CustomInstanceURL.normalized("artemis.example.org:8443")?.absoluteString,
                       "https://artemis.example.org:8443")
    }

    func testAcceptsIPv6Host() {
        XCTAssertEqual(CustomInstanceURL.normalized("[::1]:8080")?.absoluteString,
                       "https://[::1]:8080")
    }

    func testTrimsSurroundingWhitespace() {
        XCTAssertEqual(CustomInstanceURL.normalized("  artemis.tum.de \n")?.absoluteString,
                       "https://artemis.tum.de")
    }

    func testRemovesQueryAndFragment() {
        XCTAssertEqual(CustomInstanceURL.normalized("https://artemis.tum.de/?a=1#top")?.absoluteString,
                       "https://artemis.tum.de/")
    }

    func testKeepsBasePath() {
        XCTAssertEqual(CustomInstanceURL.normalized("example.org/artemis/")?.absoluteString,
                       "https://example.org/artemis/")
    }

    func testBasePathGetsTrailingSlash() {
        XCTAssertEqual(CustomInstanceURL.normalized("example.org/artemis")?.absoluteString,
                       "https://example.org/artemis/")
    }

    func testBasePathKeepsPercentEncoding() {
        XCTAssertEqual(CustomInstanceURL.normalized("example.org/my%20artemis")?.absoluteString,
                       "https://example.org/my%20artemis/")
    }

    func testUrlInQueryDoesNotCountAsScheme() {
        XCTAssertEqual(CustomInstanceURL.normalized("example.org/?next=https://other.example")?.absoluteString,
                       "https://example.org/")
    }

    func testUrlInFragmentDoesNotCountAsScheme() {
        XCTAssertEqual(CustomInstanceURL.normalized("example.org/#https://other.example")?.absoluteString,
                       "https://example.org/")
    }

    func testHostWithPortIsNotAScheme() {
        XCTAssertEqual(CustomInstanceURL.normalized("localhost:8080")?.absoluteString,
                       "https://localhost:8080")
    }

    func testRejectsFileSchemeWithoutSlashes() {
        XCTAssertNil(CustomInstanceURL.normalized("file:/artemis"))
    }

    func testRejectsUnsupportedScheme() {
        XCTAssertNil(CustomInstanceURL.normalized("ftp://artemis.tum.de"))
    }

    func testRejectsMailto() {
        XCTAssertNil(CustomInstanceURL.normalized("mailto:user@example.org"))
    }

    func testRejectsCredentials() {
        XCTAssertNil(CustomInstanceURL.normalized("https://user:secret@artemis.tum.de"))
    }

    func testRejectsEmptyInput() {
        XCTAssertNil(CustomInstanceURL.normalized("   "))
    }

    func testRejectsSchemeWithoutHost() {
        XCTAssertNil(CustomInstanceURL.normalized("https://"))
    }

    /// Requests are built with `URL(string:relativeTo:)` against the institution URL, as in `APIRequest`.
    func testResolvesApiPathAgainstHostOnlyUrl() throws {
        let base = try XCTUnwrap(CustomInstanceURL.normalized("artemis.tum.de"))
        XCTAssertEqual(URL(string: "api/core/public/profile-info", relativeTo: base)?.absoluteString,
                       "https://artemis.tum.de/api/core/public/profile-info")
    }

    func testResolvesApiPathAgainstBasePathUrl() throws {
        let base = try XCTUnwrap(CustomInstanceURL.normalized("example.org/artemis"))
        XCTAssertEqual(URL(string: "api/core/public/profile-info", relativeTo: base)?.absoluteString,
                       "https://example.org/artemis/api/core/public/profile-info")
    }
}
