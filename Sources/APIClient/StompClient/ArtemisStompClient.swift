//
//  ArtemisStompClient.swift
//  
//
//  Created by Sven Andabaka on 05.05.23.
//

import Foundation
import Gzip
import Network
import SwiftyBeaver
import Synchronization
import SwiftStomp
import UserStore
import Common

/// Every mutable member is behind a `Mutex`. `SwiftStomp` is not `Sendable`, so `@unchecked` records the threading this class has always
/// had: the instance is created and replaced under the lock, and its connect, subscribe, unsubscribe and disconnect calls are made from
/// whichever thread asks. The checker cannot verify that `SwiftStomp` tolerates this.
public final class ArtemisStompClient: @unchecked Sendable {

    /// Runs the action once after the delay in seconds, and returns what cancels it. It must not run the action before it returns,
    /// because it is called while the lock of `state` is held.
    typealias ReconnectScheduler = @Sendable (_ delay: TimeInterval, _ action: @escaping @Sendable () -> Void) -> @Sendable () -> Void

    /// Starts a new connection when a reconnect is due. Tests replace it, because `setup()` opens a real socket.
    typealias ConnectionStarter = @Sendable (ArtemisStompClient) -> Void

    private struct PendingReconnect {
        let id: UUID
        let cancel: @Sendable () -> Void
    }

    private struct State {
        /// The only connection whose delegate callbacks count. Callbacks of any other `SwiftStomp` come from a connection that was
        /// replaced or dropped and are ignored.
        var client: SwiftStomp?
        var subscriptions = StompSubscriptions()
        var backoff = ReconnectBackoff()
        var pendingReconnect: PendingReconnect?
    }

    /// The socket calls its delegate from its own threads and the app subscribes from the main actor, so every read and write goes through this lock.
    /// The lock is not reentrant: never call into `SwiftStomp` or release a continuation (its termination handler calls `unsubscribe`) while holding it.
    private let state = Mutex(State())

    /// The readers of `connectionEvents()` and `connectionStates()`.
    private let broadcast = StompConnectionBroadcast()

    private let scheduleReconnect: ReconnectScheduler
    private let startConnection: ConnectionStarter

    /// Whether the last network path was satisfied, nil before the first one arrived.
    private let networkPathSatisfied = Mutex<Bool?>(nil)
    private let pathMonitor: NWPathMonitor?

    public static let shared = ArtemisStompClient()

    init(
        scheduleReconnect: @escaping ReconnectScheduler = ArtemisStompClient.mainActorScheduler,
        startConnection: @escaping ConnectionStarter = { $0.setup() },
        monitorsNetworkPath: Bool = true
    ) {
        self.scheduleReconnect = scheduleReconnect
        self.startConnection = startConnection
        guard monitorsNetworkPath else {
            pathMonitor = nil
            return
        }
        let monitor = NWPathMonitor()
        pathMonitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            self?.networkPathChanged(isSatisfied: path.status == .satisfied)
        }
        // The socket calls its delegate on the main queue, so the reconnects it starts run there as well.
        monitor.start(queue: .main)
    }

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

    public func setup() {
        guard let baseURL = UserSessionFactory.shared.institution?.baseURL,
              let stompUrl = Self.webSocketURL(for: baseURL) else { return }

        // Every SwiftStomp creates a URLSession with itself as delegate and never invalidates it, so neither is ever released. This is
        // a limit of SwiftStomp; the backoff of the reconnects bounds how many accumulate. SwiftStomp's own reconnect stays off,
        // because this class reconnects with a new instance.
        let client = SwiftStomp(host: stompUrl, headers: Self.connectHeaders)
        client.delegate = self
        client.enableAutoPing()
        let previous = adopt(client)
        previous?.disconnect(force: true)
        client.connect()
    }

    /// Makes `client` the current connection, and returns the one it replaces.
    @discardableResult
    func adopt(_ client: SwiftStomp) -> SwiftStomp? {
        let (previous, cancelReconnect) = state.withLock { current in
            let previous = current.client
            let cancel = current.pendingReconnect?.cancel
            current.pendingReconnect = nil
            current.client = client
            // nothing has been sent on the new connection yet
            current.subscriptions.connectionLost()
            return (previous, cancel)
        }
        cancelReconnect?()
        if previous != nil {
            broadcast.publish(ArtemisStompConnectionEvent.disconnected)
        }
        broadcast.publish(.connecting)
        return previous
    }

    /// Connects at once if topics are subscribed and there is no connection, instead of waiting for the scheduled reconnect.
    ///
    /// Does nothing while a connection exists, whether it is still being established or already connected, so calling it never
    /// tears down a working connection. Call it when the app comes to the foreground.
    public func reconnectNow() {
        let (shouldConnect, cancelReconnect) = state.withLock { current -> (Bool, (@Sendable () -> Void)?) in
            guard current.client == nil, !current.subscriptions.isEmpty else {
                return (false, nil)
            }
            let cancel = current.pendingReconnect?.cancel
            current.pendingReconnect = nil
            return (true, cancel)
        }
        cancelReconnect?()
        if shouldConnect {
            startConnection(self)
        }
    }

    /// Reconnects at once when the network comes back, because the scheduled reconnect can still be up to 30 s away.
    /// The first path the monitor reports is the current one, not a change, so it does nothing.
    func networkPathChanged(isSatisfied: Bool) {
        let wasSatisfied = networkPathSatisfied.withLock { last in
            let previous = last
            last = isSatisfied
            return previous
        }
        if wasSatisfied == false && isSatisfied {
            reconnectNow()
        }
    }

    /// Subscribes to the topic. Every call is a subscription of its own, with a stream of its own; it ends when the stream is cancelled.
    public func subscribe(to topic: String) -> AsyncStream<(any Sendable)?> {
        if state.withLock({ $0.client }) == nil {
            setup()
        }

        // The stream is registered together with the subscriber, so that no message for it can arrive before there is a stream to receive it.
        let (stream, continuation) = AsyncStream.makeStream(of: (any Sendable)?.self)
        let key = state.withLock { $0.subscriptions.add(topic: topic, continuation: continuation) }
        continuation.onTermination = { [weak self] _ in
            self?.unsubscribe(key)
        }
        subscribeIfConnected(key)
        return stream
    }

    /// Ends every subscription to the topic.
    public func unsubscribe(from topic: String) {
        let keys = state.withLock { $0.subscriptions.keys(of: topic) }
        keys.forEach { unsubscribe($0) }
    }

    public func didSubscribeTopic(_ topic: String) -> Bool {
        state.withLock { $0.subscriptions.contains(topic: topic) }
    }

    private func unsubscribe(_ key: Int) {
        let (removed, frame, client) = state.withLock { current in
            let (removed, frame) = current.subscriptions.remove(key)
            return (removed, frame, current.client)
        }
        // Only a subscription sent on the current connection is known to the broker; an UNSUBSCRIBE with an id it does not know is an error.
        if let frame, let client {
            log.debug("Stomp Unsubscribe: \(frame.topic) as \(frame.id)")
            client.unsubscribe(from: frame.topic, headers: ["id": frame.id])
        }
        withExtendedLifetime(removed) {}
        // Without subscriptions the connection is closed and no reconnect is pending. The client is detached at once, so that a new
        // subscription starts a new connection instead of waiting for this one to end.
        let (clientToDisconnect, cancelReconnect) = state.withLock { current -> (SwiftStomp?, (@Sendable () -> Void)?) in
            guard current.subscriptions.isEmpty else {
                return (nil, nil)
            }
            let client = current.client
            let cancel = current.pendingReconnect?.cancel
            current.client = nil
            current.pendingReconnect = nil
            current.backoff.reset()
            return (client, cancel)
        }
        cancelReconnect?()
        if let clientToDisconnect {
            broadcast.publish(ArtemisStompConnectionEvent.disconnected)
            // SwiftStomp sends the DISCONNECT frame only on an established session and drops it otherwise, which would leave a socket
            // that is still connecting open; such a socket is closed at once.
            clientToDisconnect.disconnect(force: clientToDisconnect.connectionStatus != .fullyConnected)
        }
    }

    /// The connection events of the websocket. Every call returns a stream of its own.
    ///
    /// The stream is registered when this method returns, so no later event is missed.
    /// It is removed again when the task that reads it ends or is cancelled.
    public func connectionEvents() -> AsyncStream<ArtemisStompConnectionEvent> {
        broadcast.events()
    }

    /// The connection state of the websocket: the current one first, then every change. Every call returns a stream of its own.
    ///
    /// It is removed again when the task that reads it ends or is cancelled.
    public func connectionStates() -> AsyncStream<ArtemisStompConnectionState> {
        broadcast.states()
    }

    /// The number of connection event streams that are still registered.
    var connectionEventSubscriberCount: Int {
        broadcast.eventReaderCount
    }

    /// The connection of `client` ended or failed. If it is the current one, it is detached, a reconnect is scheduled if topics are still
    /// subscribed, and it is disconnected, so that a connection whose read failed stops; the callbacks that follow from that are ignored,
    /// because it is no longer current. Whatever detached any other connection has disconnected it already.
    private func connectionDropped(of client: SwiftStomp) {
        let wasCurrent = state.withLock { current -> Bool in
            guard current.client === client else {
                return false
            }
            current.client = nil
            current.subscriptions.connectionLost()
            if !current.subscriptions.isEmpty {
                scheduleReconnectLocked(&current)
            }
            return true
        }
        guard wasCurrent else {
            return
        }
        broadcast.publish(ArtemisStompConnectionEvent.disconnected)
        client.disconnect(force: true)
    }

    /// Schedules the next reconnect after the backoff delay. At most one is pending; a new one replaces it.
    private func scheduleReconnectLocked(_ current: inout State) {
        current.pendingReconnect?.cancel()
        let id = UUID()
        let delay = current.backoff.nextDelay()
        log.debug("Stomp: Reconnect in \(delay) s")
        let cancel = scheduleReconnect(delay) { [weak self] in
            self?.reconnectIsDue(id)
        }
        current.pendingReconnect = PendingReconnect(id: id, cancel: cancel)
    }

    private func reconnectIsDue(_ id: UUID) {
        let shouldConnect = state.withLock { current -> Bool in
            // A reconnect that was cancelled or replaced while it was already on its way does nothing.
            guard current.pendingReconnect?.id == id else {
                return false
            }
            current.pendingReconnect = nil
            return current.client == nil && !current.subscriptions.isEmpty
        }
        if shouldConnect {
            startConnection(self)
        }
    }

    /// Sends the subscription unless the connection is not established yet, in which case `onConnect` sends it.
    private func subscribeIfConnected(_ key: Int) {
        guard let client = state.withLock({ $0.client }), client.connectionStatus == .fullyConnected,
              let frame = state.withLock({ $0.subscriptions.subscribeFrame(for: key) }) else {
            return
        }
        send(frame, with: client)
    }

    private func send(_ frame: StompSubscriptions.Frame, with client: SwiftStomp) {
        log.debug("Stomp Subscribe: \(frame.topic) as \(frame.id)")
        client.subscribe(to: frame.topic, headers: ["id": frame.id])
    }
}

extension ArtemisStompClient: SwiftStompDelegate {
    public func onConnect(swiftStomp: SwiftStomp, connectType: StompConnectType) {
        log.debug("Stomp: Connect")
        // Only a STOMP session has subscriptions and can deliver messages; the socket alone cannot.
        guard connectType == .toStomp else {
            return
        }
        let frames = state.withLock { current -> [StompSubscriptions.Frame]? in
            guard current.client === swiftStomp else {
                return nil
            }
            current.backoff.reset()
            return current.subscriptions.unsentSubscribeFrames()
        }
        guard let frames else {
            return
        }
        frames.forEach { send($0, with: swiftStomp) }
        broadcast.publish(ArtemisStompConnectionEvent.connected)
    }

    public func onDisconnect(swiftStomp: SwiftStomp, disconnectType: StompDisconnectType) {
        log.debug("Stomp: Disconnect")
        connectionDropped(of: swiftStomp)
    }

    public func onMessageReceived(swiftStomp: SwiftStomp, message: Any?, messageId: String, destination: String, headers: [String: String]) {
        log.debug("Stomp: MessageReceived")
        let continuations = state.withLock { current -> [AsyncStream<(any Sendable)?>.Continuation] in
            // The subscription ids of a replaced connection can match those of the current one.
            guard current.client === swiftStomp else {
                return []
            }
            return current.subscriptions.continuations(forMessageTo: destination, subscriptionId: headers["subscription"])
        }

        if headers["X-Compressed"] == "true" {
            if let message = message as? String,
               let unzipped = try? Data(base64Encoded: message)?.gunzipped() {
                continuations.forEach { $0.yield(unzipped) }
            } else {
                log.warning("Stomp: Failed to gunzip compressed message")
            }
        } else {
            // The socket delivers text or binary frames, which are the only payloads that can cross to the readers of the streams.
            let payload: (any Sendable)? = switch message {
            case let text as String: text
            case let data as Data: data
            default: nil
            }
            continuations.forEach { $0.yield(payload) }
        }
    }

    public func onReceipt(swiftStomp: SwiftStomp, receiptId: String) {
        log.debug("Stomp: Receipt")
    }

    public func onError(swiftStomp: SwiftStomp, briefDescription: String, fullDescription: String?, receiptId: String?, type: StompErrorType) {
        log.error(fullDescription ?? "Stomp Error")
        // SwiftStomp reports a failed read of the socket and an ERROR frame of the broker as `.fromStomp`. After either, it stops reading
        // but keeps the connection as it is, so nothing else would end it. A `.fromSocket` error comes after SwiftStomp has already
        // reported the disconnect, which ended the connection.
        guard type == .fromStomp else {
            return
        }
        connectionDropped(of: swiftStomp)
    }
}
