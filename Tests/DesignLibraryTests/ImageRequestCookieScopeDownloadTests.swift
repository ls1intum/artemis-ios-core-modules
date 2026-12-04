import Kingfisher
import UIKit
import XCTest
@testable import DesignLibrary

/// Drives a real Kingfisher `ImageDownloader` against two local servers on different ports, i.e. two origins,
/// using the same request modifier and redirect handler as `ArtemisAsyncImage`.
final class ImageRequestCookieScopeDownloadTests: XCTestCase {

    private static let cookieValue = "jwt=test-jwt"

    private var server: TestHTTPServer!
    private var otherServer: TestHTTPServer!
    private var cookieStorage: HTTPCookieStorage!
    private var downloader: ImageDownloader!

    override func setUpWithError() throws {
        let png = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        server = try TestHTTPServer(body: png)
        try server.start()
        otherServer = try TestHTTPServer(body: png)
        try otherServer.start()

        // Isolated in-memory store, used both as the cookie source and as the downloader session's store.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        cookieStorage = try XCTUnwrap(configuration.httpCookieStorage)
        cookieStorage.cookieAcceptPolicy = .always
        let cookie = try XCTUnwrap(HTTPCookie(properties: [
            .name: "jwt",
            .value: "test-jwt",
            .domain: "127.0.0.1",
            .path: "/"
        ]))
        cookieStorage.setCookie(cookie)

        // Cookies are not isolated by port, so the store offers the cookie to the other origin as well.
        // Only the origin check may keep it from being sent there.
        XCTAssertEqual(cookieStorage.cookies(for: otherServer.baseURL.appending(path: "x.png"))?.count, 1)

        downloader = ImageDownloader(name: "DesignLibraryTests-\(UUID().uuidString)")
        downloader.sessionConfiguration = configuration
    }

    override func tearDown() {
        server?.stop()
        otherServer?.stop()
        super.tearDown()
    }

    func testRequestToServerCarriesCookie() async throws {
        try await download(server.baseURL.appending(path: "image.png"))

        XCTAssertEqual(server.cookies(forPath: "/image.png"), [Self.cookieValue])
    }

    func testRequestToOtherOriginCarriesNoCookie() async throws {
        try await download(otherServer.baseURL.appending(path: "image.png"))

        XCTAssertEqual(otherServer.cookies(forPath: "/image.png"), [nil])
    }

    func testRedirectToOtherOriginDropsCookie() async throws {
        server.redirect("/redirect.png", to: otherServer.baseURL.appending(path: "image.png"))

        try await download(server.baseURL.appending(path: "redirect.png"))

        XCTAssertEqual(server.cookies(forPath: "/redirect.png"), [Self.cookieValue])
        XCTAssertEqual(otherServer.cookies(forPath: "/image.png"), [nil])
    }

    func testRedirectBackToServerCarriesCookieAgain() async throws {
        server.redirect("/first.png", to: otherServer.baseURL.appending(path: "second.png"))
        otherServer.redirect("/second.png", to: server.baseURL.appending(path: "third.png"))

        try await download(server.baseURL.appending(path: "first.png"))

        XCTAssertEqual(server.cookies(forPath: "/first.png"), [Self.cookieValue])
        XCTAssertEqual(otherServer.cookies(forPath: "/second.png"), [nil])
        XCTAssertEqual(server.cookies(forPath: "/third.png"), [Self.cookieValue])
    }

    private func download(_ url: URL) async throws {
        let serverURL = server.baseURL
        _ = try await downloader.downloadImage(with: url, options: [
            .requestModifier(ImageRequestCookieScope.requestModifier(serverURL: serverURL, cookieStorage: cookieStorage)),
            .redirectHandler(ImageRequestCookieScope.redirectHandler(serverURL: serverURL, cookieStorage: cookieStorage))
        ])
    }
}
