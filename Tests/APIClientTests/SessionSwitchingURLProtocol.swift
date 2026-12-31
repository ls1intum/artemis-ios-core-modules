import Foundation
import os

/// Answers every request of `URLSession.shared` and of the generated client's session without a network. Before it answers, it runs `beforeResponse`, so
/// a test can end the login session and begin the next one exactly while a request is in flight.
final class SessionSwitchingURLProtocol: URLProtocol {
    struct Stub {
        var statusCode: Int
        /// The status codes of requests with these methods, instead of `statusCode`.
        var statusCodeOfMethod: [String: Int] = [:]
        var body: Data
        var headers: [String: String]?
        /// If set, the first request is redirected there.
        var redirect: URL?
        var beforeResponse: () -> Void = {}
        /// If set, the request fails with this error instead of being answered.
        var failure: URLError.Code?
    }

    struct RecordedRequest: Equatable {
        var method: String?
        var url: URL?
        var timeout: TimeInterval
    }

    private struct State {
        var stub: Stub?
        var cookies: [String?] = []
        var bodies: [Data?] = []
        var requests: [RecordedRequest] = []
    }

    private static let state = OSAllocatedUnfairLock(uncheckedState: State())

    static var requestCount: Int {
        state.withLockUnchecked { $0.requests.count }
    }

    /// The `Cookie` header of every request, in order.
    static var cookieHeaders: [String?] {
        state.withLockUnchecked { $0.cookies }
    }

    /// The body of every request, in order.
    static var bodies: [Data?] {
        state.withLockUnchecked { $0.bodies }
    }

    /// The method, URL and timeout of every request, in order.
    static var requests: [RecordedRequest] {
        state.withLockUnchecked { $0.requests }
    }

    static func install(_ stub: Stub) {
        state.withLockUnchecked { $0 = State(stub: stub) }
        URLProtocol.registerClass(SessionSwitchingURLProtocol.self)
    }

    static func uninstall() {
        URLProtocol.unregisterClass(SessionSwitchingURLProtocol.self)
        state.withLockUnchecked { $0 = State() }
    }

    override static func canInit(with request: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let cookie = request.value(forHTTPHeaderField: "Cookie")
        let body = Self.body(of: request)
        let stub = Self.state.withLockUnchecked { state -> Stub? in
            state.cookies.append(cookie)
            state.bodies.append(body)
            state.requests.append(RecordedRequest(method: request.httpMethod, url: request.url, timeout: request.timeoutInterval))
            return state.stub
        }
        if let code = stub?.failure {
            stub?.beforeResponse()
            client?.urlProtocol(self, didFailWithError: URLError(code))
            return
        }
        guard let stub, let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: stub.statusCodeOfMethod[request.httpMethod ?? ""] ?? stub.statusCode,
                                             httpVersion: nil, headerFields: stub.headers) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        if let redirect = stub.redirect, redirect != url {
            var redirected = request
            redirected.url = redirect
            let redirectResponse = HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil, headerFields: ["Location": redirect.absoluteString])
            client?.urlProtocol(self, wasRedirectedTo: redirected, redirectResponse: redirectResponse ?? response)
            // Ends the load if the redirect is not followed.
            client?.urlProtocol(self, didReceive: redirectResponse ?? response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        stub.beforeResponse()
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    /// `URLSession` hands the body to a protocol as a stream, whatever the request was created with.
    private static func body(of request: URLRequest) -> Data? {
        guard let stream = request.httpBodyStream else {
            return request.httpBody
        }
        stream.open()
        defer { stream.close() }
        var body = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
            body.append(contentsOf: buffer[..<count])
        }
        return body
    }
}
