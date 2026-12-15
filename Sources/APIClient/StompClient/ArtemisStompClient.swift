//
//  ArtemisStompClient.swift
//  
//
//  Created by Sven Andabaka on 05.05.23.
//

import Foundation
import Gzip
import SwiftyBeaver
import Synchronization
import SwiftStomp
import UserStore
import Common

/// Every mutable member is behind a `Mutex`. `SwiftStomp` is not `Sendable`, so `@unchecked` records the threading this class has always
/// had: the instance is created and replaced under the lock, and its connect, subscribe, unsubscribe and disconnect calls are made from
/// whichever thread asks. The checker cannot verify that `SwiftStomp` tolerates this.
public final class ArtemisStompClient: @unchecked Sendable {

    private struct State {
        var client: SwiftStomp?
        var subscriptions = StompSubscriptions()
    }

    /// The socket calls its delegate from its own threads and the app subscribes from the main actor, so every read and write goes through this lock.
    /// The lock is not reentrant: never call into `SwiftStomp` or release a continuation (its termination handler calls `unsubscribe`) while holding it.
    private let state = Mutex(State())

    /// The readers of `connectionEvents()`. A separate lock, so that a continuation that ends while a topic changes cannot meet the lock of `state`.
    private let connectionContinuations = Mutex([UUID: AsyncStream<ArtemisStompConnectionEvent>.Continuation]())

    public static let shared = ArtemisStompClient()

    private init() {}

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

    public func setup() {
        guard let baseURL = UserSessionFactory.shared.institution?.baseURL,
              let stompUrl = Self.webSocketURL(for: baseURL) else { return }

        let headers = [
            "heartbeat": "{ outgoing: 10000, incoming: 10000 }",
            "debug": "false",
            "protocols": "['v12.stomp']"
        ]

        let client = SwiftStomp(host: stompUrl, headers: headers)
        client.delegate = self
        client.enableAutoPing()
        client.autoReconnect = true
        state.withLock { current in
            current.client = client
            // nothing has been sent on the new connection yet
            current.subscriptions.connectionLost()
        }
        client.connect()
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
        let clientToDisconnect = state.withLock { $0.subscriptions.isEmpty ? $0.client : nil }
        clientToDisconnect?.disconnect()
    }

    /// The connection events of the websocket. Every call returns a stream of its own.
    ///
    /// The stream is registered when this method returns, so no later event is missed.
    /// It is removed again when the task that reads it ends or is cancelled.
    public func connectionEvents() -> AsyncStream<ArtemisStompConnectionEvent> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: ArtemisStompConnectionEvent.self)
        continuation.onTermination = { [weak self] _ in
            self?.connectionContinuations.withLock { $0[id] = nil }
        }
        connectionContinuations.withLock { $0[id] = continuation }
        return stream
    }

    /// The number of connection event streams that are still registered.
    var connectionEventSubscriberCount: Int {
        connectionContinuations.withLock { $0.count }
    }

    /// Called from the delegate callbacks, which the socket makes in the order of its events.
    private func publish(_ event: ArtemisStompConnectionEvent) {
        // Yield outside of the lock, because a continuation can run its termination handler while it yields.
        let receivers = connectionContinuations.withLock { Array($0.values) }
        receivers.forEach { $0.yield(event) }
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
        let frames = state.withLock { $0.subscriptions.unsentSubscribeFrames() }
        frames.forEach { send($0, with: swiftStomp) }
        publish(.connected)
    }

    public func onDisconnect(swiftStomp: SwiftStomp, disconnectType: StompDisconnectType) {
        log.debug("Stomp: Disconnect")
        let hasSubscriptions = state.withLock { current -> Bool in
            current.client = nil
            current.subscriptions.connectionLost()
            return !current.subscriptions.isEmpty
        }
        publish(.disconnected)
        if hasSubscriptions {
            setup()
        }
    }

    public func onMessageReceived(swiftStomp: SwiftStomp, message: Any?, messageId: String, destination: String, headers: [String: String]) {
        log.debug("Stomp: MessageReceived")
        let continuations = state.withLock {
            $0.subscriptions.continuations(forMessageTo: destination, subscriptionId: headers["subscription"])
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
    }

    public func onSocketEvent(eventName: String, description: String) {
        log.debug("Event Name: \(eventName), Description: \(description)")
        guard eventName == "cancelled" else { return }
        let client = state.withLock { current -> SwiftStomp? in
            guard !current.subscriptions.isEmpty, let client = current.client, !client.isConnected else {
                return nil
            }
            // the new session knows none of the subscriptions, so onConnect sends every one of them again
            current.subscriptions.connectionLost()
            return client
        }
        client?.connect()
    }
}

public extension JSONDecoder {
    static func getTypeFromSocketMessage<T: Decodable>(type: T.Type, message: Any?) -> T? {
        guard let messageString = message as? String,
              let messsageData = messageString.data(using: .utf8) else {
            log.error("Could not decode message as \(T.self)")
            return nil
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .customISO8601
        do {
            return try decoder.decode(T.self, from: messsageData)
        } catch {
            log.error(error)
            return nil
        }
    }
}
