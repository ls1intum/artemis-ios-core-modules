import Foundation
import os

/// Answers every request of `URLSession.shared` and of the generated client's session without a network. Before it answers, it runs `beforeResponse`, so
/// a test can end the login session and begin the next one exactly while a request is in flight.
final class SessionSwitchingURLProtocol: URLProtocol {
    struct Stub {
        var statusCode: Int
        var body: Data
        var headers: [String: String]?
        /// If set, the first request is redirected there.
        var redirect: URL?
        var beforeResponse: () -> Void = {}
    }

    private static let state = OSAllocatedUnfairLock<(stub: Stub?, requestCount: Int, cookies: [String?])>(uncheckedState: (nil, 0, []))

    static var requestCount: Int {
        state.withLockUnchecked { $0.requestCount }
    }

    /// The `Cookie` header of every request, in order.
    static var cookieHeaders: [String?] {
        state.withLockUnchecked { $0.cookies }
    }

    static func install(_ stub: Stub) {
        state.withLockUnchecked { $0 = (stub, 0, []) }
        URLProtocol.registerClass(SessionSwitchingURLProtocol.self)
    }

    static func uninstall() {
        URLProtocol.unregisterClass(SessionSwitchingURLProtocol.self)
        state.withLockUnchecked { $0 = (nil, 0, []) }
    }

    override static func canInit(with request: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let cookie = request.value(forHTTPHeaderField: "Cookie")
        let stub = Self.state.withLockUnchecked { state -> Stub? in
            state.requestCount += 1
            state.cookies.append(cookie)
            return state.stub
        }
        guard let stub, let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: stub.statusCode, httpVersion: nil, headerFields: stub.headers) else {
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
}
