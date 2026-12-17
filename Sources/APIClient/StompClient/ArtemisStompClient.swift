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
        /// Whether `client` has reported its STOMP session, so that a new subscription can be sent on it at once.
        var hasSession = false
        /// Whether a new connection is being started and has not been adopted yet, so that no second one is started meanwhile.
        var isStartingConnection = false
    }

    /// The socket calls its delegate from its own threads and the app subscribes from the main actor, so every read and write goes through this lock.
    /// The lock is not reentrant: never call into `SwiftStomp` or release a continuation (its termination handler calls `unsubscribe`) while holding it.
    /// Every change of the connection is published to `broadcast` while this lock is held, so that its readers see the changes in the order
    /// they happen here. That is safe because the broadcast never takes this lock and yielding to its streams runs no termination handler.
    private let state = Mutex(State())

    /// The readers of `connectionEvents()` and `connectionStates()`.
    private let broadcast = StompConnectionBroadcast()

    private let scheduleReconnect: ReconnectScheduler
    private let startConnection: ConnectionStarter

    /// Whether the last network path was satisfied, nil before the first one arrived.
    private let networkPathSatisfied = Mutex<Bool?>(nil)
    private let pathMonitor: NWPathMonitor?

    public static let shared = ArtemisStompClient()

    deinit {
        pathMonitor?.cancel()
    }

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

    public func setup() {
        guard let baseURL = UserSessionFactory.shared.institution?.baseURL,
              let stompUrl = Self.webSocketURL(for: baseURL) else {
            state.withLock { $0.isStartingConnection = false }
            return
        }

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
            current.hasSession = false
            current.isStartingConnection = false
            // nothing has been sent on the new connection yet
            current.subscriptions.connectionLost()
            if previous != nil {
                broadcast.publish(ArtemisStompConnectionEvent.disconnected)
            }
            broadcast.publish(.connecting)
            return (previous, cancel)
        }
        cancelReconnect?()
        return previous
    }

    /// Connects at once if topics are subscribed and there is no connection, instead of waiting for the scheduled reconnect.
    ///
    /// Does nothing while a connection exists, whether it is still being established or already connected, so calling it never
    /// tears down a working connection. Call it when the app comes to the foreground.
    public func reconnectNow() {
        let (shouldConnect, cancelReconnect) = state.withLock { current -> (Bool, (@Sendable () -> Void)?) in
            guard !current.subscriptions.isEmpty, Self.claimConnectionStart(&current) else {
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
        // The stream is registered together with the subscriber, so that no message for it can arrive before there is a stream to receive it.
        // Whether a connection has to be started is decided in the same step, so that subscribers that come at once start only one.
        let (stream, continuation) = AsyncStream.makeStream(of: (any Sendable)?.self)
        let (key, needsConnection) = state.withLock { current in
            (current.subscriptions.add(topic: topic, continuation: continuation), Self.claimConnectionStart(&current))
        }
        continuation.onTermination = { [weak self] _ in
            self?.unsubscribe(key)
        }
        if needsConnection {
            // The new connection subscribes it in `onConnect`.
            startConnection(self)
        } else {
            subscribeIfConnected(key)
        }
        return stream
    }

    /// Claims the start of a new connection if there is none and none is being started.
    private static func claimConnectionStart(_ current: inout State) -> Bool {
        guard current.client == nil, !current.isStartingConnection else {
            return false
        }
        current.isStartingConnection = true
        return true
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
            current.hasSession = false
            current.pendingReconnect = nil
            current.backoff.reset()
            if client != nil {
                broadcast.publish(ArtemisStompConnectionEvent.disconnected)
            }
            return (client, cancel)
        }
        cancelReconnect?()
        if let clientToDisconnect {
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
            current.hasSession = false
            current.subscriptions.connectionLost()
            if !current.subscriptions.isEmpty {
                scheduleReconnectLocked(&current)
            }
            broadcast.publish(ArtemisStompConnectionEvent.disconnected)
            return true
        }
        guard wasCurrent else {
            return
        }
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
            return !current.subscriptions.isEmpty && Self.claimConnectionStart(&current)
        }
        if shouldConnect {
            startConnection(self)
        }
    }

    /// Sends the subscription unless the session is not established yet, in which case `onConnect` sends it.
    ///
    /// The frame is marked as sent in the same step that reads the client. If that client is replaced before the frame goes out,
    /// adopting the new one marks every frame unsent again, so its `onConnect` sends this one too.
    private func subscribeIfConnected(_ key: Int) {
        let sending = state.withLock { current -> (SwiftStomp, StompSubscriptions.Frame)? in
            guard let client = current.client, current.hasSession,
                  let frame = current.subscriptions.subscribeFrame(for: key) else {
                return nil
            }
            return (client, frame)
        }
        if let (client, frame) = sending {
            send(frame, with: client)
        }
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
            current.hasSession = true
            return current.subscriptions.unsentSubscribeFrames()
        }
        guard let frames else {
            return
        }
        frames.forEach { send($0, with: swiftStomp) }
        // Published after the subscriptions are sent, unless the connection was replaced or dropped meanwhile.
        state.withLock { current in
            if current.client === swiftStomp && current.hasSession {
                broadcast.publish(ArtemisStompConnectionEvent.connected)
            }
        }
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
