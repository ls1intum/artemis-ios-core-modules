import Foundation
import Network
import os

/// Minimal HTTP/1.1 server on 127.0.0.1 for tests.
///
/// Answers every request with `body`, unless a redirect is registered for the path, and records the `Cookie`
/// header of every request it receives.
final class TestHTTPServer: @unchecked Sendable {

    private let listener: NWListener
    private let queue = DispatchQueue(label: "DesignLibraryTests.TestHTTPServer")
    private let body: Data
    private var redirects: [String: String] = [:]
    private var receivedRequests: [(path: String, cookie: String?)] = []

    private(set) var port: UInt16 = 0

    var baseURL: URL {
        URL(string: "http://127.0.0.1:\(port)")!
    }

    init(body: Data) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        self.body = body
    }

    func start() throws {
        let ready = DispatchSemaphore(value: 0)
        let startError = OSAllocatedUnfairLock<Error?>(initialState: nil)
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready:
                ready.signal()
            case .failed(let error):
                startError.withLock { $0 = error }
                ready.signal()
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        listener.start(queue: queue)
        guard ready.wait(timeout: .now() + 5) == .success else {
            throw URLError(.cannotConnectToHost)
        }
        if let startError = startError.withLock({ $0 }) {
            throw startError
        }
        port = listener.port?.rawValue ?? 0
    }

    func stop() {
        listener.cancel()
    }

    func redirect(_ path: String, to location: URL) {
        queue.sync {
            redirects[path] = location.absoluteString
        }
    }

    /// The `Cookie` header of every request received for `path`, in order; `nil` for a request without one.
    func cookies(forPath path: String) -> [String?] {
        queue.sync {
            receivedRequests.filter { $0.path == path }.map(\.cookie)
        }
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else {
                return
            }
            var buffer = buffer
            if let data {
                buffer.append(data)
            }
            if let headerEnd = buffer.range(of: Data("\r\n\r\n".utf8)),
               let head = String(bytes: buffer[..<headerEnd.lowerBound], encoding: .utf8) {
                answer(head, on: connection)
            } else if isComplete || error != nil {
                connection.cancel()
            } else {
                receive(on: connection, buffer: buffer)
            }
        }
    }

    // Runs on `queue`.
    private func answer(_ head: String, on connection: NWConnection) {
        let lines = head.components(separatedBy: "\r\n")
        let path = lines.first?.split(separator: " ").dropFirst().first.map(String.init) ?? ""
        let cookie = lines.dropFirst()
            .first { $0.lowercased().hasPrefix("cookie:") }
            .map { String($0.dropFirst("cookie:".count)).trimmingCharacters(in: .whitespaces) }
        receivedRequests.append((path: path, cookie: cookie))

        var responseHead: String
        var responseBody = Data()
        if let location = redirects[path] {
            responseHead = "HTTP/1.1 302 Found\r\nLocation: \(location)\r\n"
        } else {
            responseHead = "HTTP/1.1 200 OK\r\nContent-Type: image/png\r\n"
            responseBody = body
        }
        responseHead += "Content-Length: \(responseBody.count)\r\nConnection: close\r\n\r\n"

        var response = Data(responseHead.utf8)
        response.append(responseBody)
        connection.send(content: response, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}
