import Foundation
import os

/// Answers every request of `URLSession.shared` without a network. Before it answers, it runs `beforeResponse`, so
/// a test can end the login session and begin the next one exactly while a request is in flight.
final class SessionSwitchingURLProtocol: URLProtocol {
    struct Stub {
        var statusCode: Int
        var body: Data
        var beforeResponse: () -> Void = {}
    }

    private static let state = OSAllocatedUnfairLock<(stub: Stub?, requestCount: Int)>(uncheckedState: (nil, 0))

    static var requestCount: Int {
        state.withLockUnchecked { $0.requestCount }
    }

    static func install(_ stub: Stub) {
        state.withLockUnchecked { $0 = (stub, 0) }
        URLProtocol.registerClass(SessionSwitchingURLProtocol.self)
    }

    static func uninstall() {
        URLProtocol.unregisterClass(SessionSwitchingURLProtocol.self)
        state.withLockUnchecked { $0 = (nil, 0) }
    }

    override static func canInit(with request: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let stub = Self.state.withLockUnchecked { state -> Stub? in
            state.requestCount += 1
            return state.stub
        }
        guard let stub, let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: stub.statusCode, httpVersion: nil, headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        stub.beforeResponse()
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
