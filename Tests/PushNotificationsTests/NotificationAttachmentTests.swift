import os
import UIKit
import UserNotifications
import XCTest
@testable import PushNotifications

/// A notification loads files that a message names, with the login of the user. It may only ask the user's own server
/// for uploaded files, only while the login lasts, and must not load more than it can show.
final class NotificationAttachmentTests: XCTestCase {

    private let server = URL(string: "https://artemis.example.org")!

    override func tearDown() {
        StubProtocol.reset()
        super.tearDown()
    }

    private func loader(time: Duration = .seconds(30), token: @escaping @Sendable () -> String? = { "token" }) -> NotificationFileLoader {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return NotificationFileLoader(serverURL: server, configuration: configuration, time: time, token: token)
    }

    private func attachment(_ markdown: String) throws -> NotificationAttachment {
        try XCTUnwrap(NotificationAttachment(markdown: markdown))
    }

    private func image(width: Int, height: Int) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    /// A PDF whose first page is red and whose second page is blue.
    private func pdf(width: Int, height: Int) -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: width, height: height)).pdfData { context in
            for color in [UIColor.red, .blue] {
                context.beginPage()
                color.setFill()
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            }
        }
    }

    private func file(_ data: Data) throws -> TemporaryFile {
        let file = try XCTUnwrap(TemporaryFile())
        try data.write(to: file.url)
        return file
    }

    private func message(_ markdown: String) async throws -> UNMutableNotificationContent {
        let body = """
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "newPostNotification", "notificationId": 1, "courseId": 3,
          "category": "COMMUNICATION", "status": "UNSEEN", "courseTitle": "Course",
          "payload": {"postId": 1, "channelId": 2, "channelName": "random", "channelType": "channel", "postMarkdownContent": "\(markdown)"}}}
        """
        let notification = try JSONDecoder().decode(PushNotification.self, from: Data(body.utf8))
        let content = await PushNotificationHandler.prepareNotification(notification, sessionID: UUID())
        return try XCTUnwrap(content)
    }

    // MARK: - File of a message

    func testFirstImageWinsOverAPDF() throws {
        let attachment = try attachment("[a.pdf](/api/core/files/a.pdf) ![b](/api/core/files/b.png) ![c](/api/core/files/c.png)")
        XCTAssertEqual(attachment.kind, .image)
        XCTAssertEqual(attachment.path, "/api/core/files/b.png")
    }

    func testFirstPDFIsUsedWithoutAnImage() throws {
        let attachment = try attachment("Lorem [a.txt](/api/core/files/a.txt) [b.PDF](/api/core/files/b.PDF)")
        XCTAssertEqual(attachment.kind, .pdf)
        XCTAssertEqual(attachment.path, "/api/core/files/b.PDF")
    }

    func testOtherTextHasNoFile() {
        XCTAssertNil(NotificationAttachment(markdown: nil))
        XCTAssertNil(NotificationAttachment(markdown: "Lorem ipsum"))
        XCTAssertNil(NotificationAttachment(markdown: "`![b](/api/core/files/b.png)`"))
        XCTAssertNil(NotificationAttachment(markdown: "[a.pdf](https://example.com/a.pdf)"))
        XCTAssertNil(NotificationAttachment(markdown: "![a](https://example.com/a.png)"))
    }

    // MARK: - Addresses

    func testOnlyUploadedFilesOfTheServerAreAllowed() {
        XCTAssertEqual(NotificationFileAddress.messageFile("/api/core/files/a.png", serverURL: server)?.absoluteString,
                       "https://artemis.example.org/api/core/files/a.png")
        XCTAssertNotNil(NotificationFileAddress.messageFile("https://artemis.example.org/api/core/files/a.png", serverURL: server))
        XCTAssertEqual(NotificationFileAddress.picture("course/icons/3/a.png", serverURL: server)?.absoluteString,
                       "https://artemis.example.org/api/core/files/course/icons/3/a.png")

        let refused = [
            "https://example.com/api/core/files/a.png",
            "//example.com/api/core/files/a.png",
            "http://artemis.example.org/api/core/files/a.png",
            "https://artemis.example.org:8443/api/core/files/a.png",
            "https://user@artemis.example.org/api/core/files/a.png",
            "/api/core/public/account",
            "/api/core/files/../account",
            "/api/core/files/%2e%2e/account",
            "/api/core/files/..%2faccount",
            "/api/core/files/%252e%252e/account"
        ]
        for path in refused {
            XCTAssertNil(NotificationFileAddress.messageFile(path, serverURL: server), path)
        }
        XCTAssertNil(NotificationFileAddress.picture("../account", serverURL: server))
        XCTAssertNil(NotificationFileAddress.picture("", serverURL: server))
    }

    // MARK: - Loading

    func testLoadsAFileWithTheLogin() async throws {
        let data = image(width: 10, height: 10)
        StubProtocol.respond { _ in .success(data) }

        let file = await loader().file(of: try attachment("![a](/api/core/files/a.png)"))

        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(file).url), data)
        XCTAssertEqual(StubProtocol.requests.map { $0.value(forHTTPHeaderField: "Cookie") }, ["jwt=token"])
    }

    func testAsksForNothingAfterTheLoginEnded() async throws {
        StubProtocol.respond { _ in .success(Data([1])) }

        let file = await loader { nil }.file(of: try attachment("![a](/api/core/files/a.png)"))

        XCTAssertNil(file)
        XCTAssertTrue(StubProtocol.requests.isEmpty)
    }

    func testDropsAFileWhoseLoginEndedWhileItWasLoaded() async throws {
        StubProtocol.respond { _ in .success(Data([1])) }
        let token: @Sendable () -> String? = { StubProtocol.requests.isEmpty ? "token" : nil }

        let file = await loader(token: token).file(of: try attachment("![a](/api/core/files/a.png)"))

        XCTAssertNil(file)
    }

    func testFollowsARedirectOnlyToAFileOfTheServer() async throws {
        StubProtocol.respond { url in
            switch url.lastPathComponent {
            case "inside.png": .redirect(URL(string: "https://artemis.example.org/api/core/files/a.png")!)
            case "outside.png": .redirect(URL(string: "https://example.com/api/core/files/a.png")!)
            default: .success(Data([1]))
            }
        }

        let inside = await loader().file(of: try attachment("![a](/api/core/files/inside.png)"))
        let outside = await loader().file(of: try attachment("![a](/api/core/files/outside.png)"))

        XCTAssertNotNil(inside)
        XCTAssertNil(outside)
        XCTAssertFalse(StubProtocol.requests.contains { $0.url?.host() == "example.com" })
    }

    func testRefusesAnErrorAndAFileThatIsTooLarge() async throws {
        let tooLarge = Data(count: NotificationFileLoader.maximumPDFSize + 1)
        StubProtocol.respond { url in
            url.lastPathComponent == "missing.png" ? .failure(404) : .success(tooLarge)
        }

        let missing = await loader().file(of: try attachment("![a](/api/core/files/missing.png)"))
        let pdf = await loader().file(of: try attachment("[a.pdf](/api/core/files/a.pdf)"))
        let image = await loader().file(of: try attachment("![a](/api/core/files/a.png)"))

        XCTAssertNil(missing)
        XCTAssertNil(pdf)
        XCTAssertNotNil(image)
    }

    func testAsksForNothingAfterTheDeadline() async throws {
        StubProtocol.respond { _ in .success(Data([1])) }

        let file = await loader(time: .zero).file(of: try attachment("![a](/api/core/files/a.png)"))

        XCTAssertNil(file)
        XCTAssertTrue(StubProtocol.requests.isEmpty)
    }

    func testCancelledLoadingEnds() async throws {
        StubProtocol.respond { _ in .success(Data([1])) }
        let attachment = try attachment("![a](/api/core/files/a.png)")
        let loader = loader()

        for _ in 0..<50 {
            let loading = Task { await loader.file(of: attachment) }
            loading.cancel()
            _ = await loading.value
        }
    }

    func testDeletesTheFileOnceItIsNotNeeded() throws {
        var file: TemporaryFile? = try file(Data([1]))
        let url = try XCTUnwrap(file?.url)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path()))
        file = nil
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path()))
    }

    // MARK: - Pictures

    func testLargeImageIsScaledDown() async throws {
        let file = try file(image(width: 2000, height: 500))
        let scaled = await NotificationPicture.image(in: file.url, maximumLength: 1024)
        let picture = try XCTUnwrap(scaled)
        XCTAssertEqual(picture.width, 1024)
        XCTAssertEqual(picture.height, 256)
    }

    func testFirstPageOfAPDFFillsThePicture() async throws {
        let file = try file(pdf(width: 200, height: 400))
        let page = await NotificationPicture.firstPage(ofPDF: file.url, maximumLength: 1024)
        let picture = try XCTUnwrap(page)
        XCTAssertEqual(picture.width, 512)
        XCTAssertEqual(picture.height, 1024)
        for point in [(5, 5), (506, 5), (5, 1018), (506, 1018)] {
            let color = try XCTUnwrap(color(of: picture, x: point.0, y: point.1))
            XCTAssertGreaterThan(color.red, 200)
            XCTAssertLessThan(color.blue, 60)
        }
    }

    func testDamagedFilesHaveNoPicture() async throws {
        let file = try file(Data("no picture".utf8))
        let image = await NotificationPicture.image(in: file.url, maximumLength: 1024)
        let page = await NotificationPicture.firstPage(ofPDF: file.url, maximumLength: 1024)
        XCTAssertNil(image)
        XCTAssertNil(page)
    }

    private func color(of image: CGImage, x: Int, y: Int) -> (red: UInt8, blue: UInt8)? {
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        context?.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        return (pixel[0], pixel[2])
    }

    // MARK: - Notification

    func testMessageShowsItsImage() async throws {
        let data = image(width: 10, height: 10)
        StubProtocol.respond { _ in .success(data) }
        let content = try await message("Lorem ![a](/api/core/files/a.png)")

        await PushNotificationHandler.addAttachment(to: content, loader: loader())

        // iOS takes the file only when the notification is delivered.
        let file = try XCTUnwrap(content.attachments.first).url
        XCTAssertTrue(FileManager.default.isReadableFile(atPath: file.path()))
    }

    func testMessageShowsTheFirstPageOfItsPDF() async throws {
        let data = pdf(width: 100, height: 100)
        StubProtocol.respond { _ in .success(data) }
        let content = try await message("[a.pdf](/api/core/files/a.pdf)")

        await PushNotificationHandler.addAttachment(to: content, loader: loader())

        XCTAssertEqual(content.attachments.count, 1)
        XCTAssertEqual(content.body, "a.pdf")
    }

    func testMessageKeepsItsTextWithoutThePicture() async throws {
        StubProtocol.respond { _ in .failure(500) }
        let content = try await message("Lorem ![a](/api/core/files/a.png)")
        let body = content.body

        await PushNotificationHandler.addAttachment(to: content, loader: loader())

        XCTAssertTrue(content.attachments.isEmpty)
        XCTAssertEqual(content.body, body)
    }

    func testCourseUpdateShowsTheIconOfItsCourse() async throws {
        let data = image(width: 10, height: 10)
        StubProtocol.respond { _ in .success(data) }
        let body = """
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "newExerciseNotification", "notificationId": 1, "courseId": 3, "courseIconUrl": "course/icons/3/a.png",
          "category": "GENERAL", "status": "UNSEEN", "courseTitle": "Course",
          "payload": {"exerciseId": 7, "exerciseTitle": "Sorting"}}}
        """
        let notification = try JSONDecoder().decode(PushNotification.self, from: Data(body.utf8))
        let prepared = await PushNotificationHandler.prepareNotification(notification, sessionID: UUID())
        let content = try XCTUnwrap(prepared)

        await PushNotificationHandler.addAttachment(to: content, loader: loader())

        XCTAssertEqual(content.attachments.count, 1)
        XCTAssertEqual(StubProtocol.requests.compactMap { $0.url?.path() }, ["/api/core/files/course/icons/3/a.png"])
    }
}

/// Answers the requests of a test without a network.
private final class StubProtocol: URLProtocol {
    enum Response {
        case success(Data)
        case failure(Int)
        case redirect(URL)
    }

    private struct State {
        var requests: [URLRequest] = []
        var respond: @Sendable (URL) -> Response = { _ in .failure(500) }
    }

    private static let state = OSAllocatedUnfairLock(initialState: State())

    static var requests: [URLRequest] {
        state.withLock { $0.requests }
    }

    static func respond(_ respond: @escaping @Sendable (URL) -> Response) {
        state.withLock { $0.respond = respond }
    }

    static func reset() {
        state.withLock { $0 = State() }
    }

    override static func canInit(with request: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url else {
            return
        }
        let request = request
        let respond = Self.state.withLock { state in
            state.requests.append(request)
            return state.respond
        }
        switch respond(url) {
        case .success(let data):
            send(status: 200, url: url)
            client?.urlProtocol(self, didLoad: data)
        case .failure(let status):
            send(status: status, url: url)
        case .redirect(let target):
            if let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil, headerFields: ["Location": target.absoluteString]) {
                client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
            }
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private func send(status: Int, url: URL) {
        if let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
    }
}
