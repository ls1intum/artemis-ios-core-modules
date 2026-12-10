import Foundation
import XCTest
@testable import APIClient

/// Answers every request of `URLSession.shared` with a canned response, so that no network is needed.
private final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var statusCode = 200
    nonisolated(unsafe) static var body = Data()

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: Self.statusCode, httpVersion: nil, headerFields: nil) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private struct FileRequest: APIRequest {
    typealias Response = DataResponse

    var method: HTTPMethod { .get }
    var resourceName: String { "api/core/files/example.bin" }
}

final class DataResponseTests: XCTestCase {
    override func setUp() {
        super.setUp()
        URLProtocol.registerClass(StubURLProtocol.self)
    }

    override func tearDown() {
        URLProtocol.unregisterClass(StubURLProtocol.self)
        super.tearDown()
    }

    func testBodyIsReturnedUnchangedEvenIfItIsNotUTF8() async throws {
        // A PDF or image header contains bytes that are not valid UTF-8 and would be replaced in a String.
        let bytes = Data([0x25, 0x50, 0x44, 0x46, 0xFF, 0xFE, 0x00, 0x80, 0xC3, 0x28])
        StubURLProtocol.statusCode = 200
        StubURLProtocol.body = bytes

        let result = await APIClient().sendRequest(FileRequest())

        let (response, statusCode) = try result.get()
        XCTAssertEqual(response.data, bytes)
        XCTAssertEqual(statusCode, 200)
    }

    func testErrorStatusStillFailsWithTheStatusCode() async {
        StubURLProtocol.statusCode = 404
        StubURLProtocol.body = Data([0xFF])

        let result = await APIClient().sendRequest(FileRequest())

        if case let .failure(.httpURLResponseError(statusCode, _)) = result {
            XCTAssertEqual(statusCode, .notFound)
        } else {
            XCTFail("Expected an HTTP error, got \(result)")
        }
    }
}
