import Foundation

/// The fixed parts of the connection: where it goes, what it announces, and how reconnects and new connections are started.
extension ArtemisStompClient {

    /// Runs the action once after the delay in seconds, and returns what cancels it. It must not run the action before it returns,
    /// because the client calls it while holding the lock of its state.
    typealias ReconnectScheduler = @Sendable (_ delay: TimeInterval, _ action: @escaping @Sendable () -> Void) -> @Sendable () -> Void

    /// Starts a new connection when a reconnect is due. Tests replace it, because `setup()` opens a real socket.
    typealias ConnectionStarter = @Sendable (ArtemisStompClient) -> Void

    /// Runs the reconnects on the main actor, where SwiftStomp calls its delegate as well.
    static let mainActorScheduler: ReconnectScheduler = { delay, action in
        let task = Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            action()
        }
        return { task.cancel() }
    }

    static func webSocketURL(for baseURL: URL) -> URL? {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false),
              let host = components.host, !host.isEmpty else { return nil }

        switch components.scheme?.lowercased() {
        case "http":
            components.scheme = "ws"
        case "https":
            components.scheme = "wss"
        default:
            return nil
        }

        if components.percentEncodedPath.hasSuffix("/") {
            components.percentEncodedPath.removeLast()
        }
        components.percentEncodedPath += "/websocket/websocket"
        components.user = nil
        components.password = nil
        components.query = nil
        components.fragment = nil
        return components.url
    }

    /// The headers of the STOMP CONNECT frame.
    static let connectHeaders = [
        // The client sends no heartbeats, because SwiftStomp has none to send; announcing some would make the server close the
        // connection. The server sends one every 10 s, which keeps idle connections open through NATs and proxies.
        "heart-beat": "0,10000",
        "debug": "false",
        "protocols": "['v12.stomp']"
    ]
}
