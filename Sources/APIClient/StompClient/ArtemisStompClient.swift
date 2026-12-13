//
//  ArtemisStompClient.swift
//  
//
//  Created by Sven Andabaka on 05.05.23.
//

import Foundation
import Gzip
import Synchronization
import SwiftStomp
import UserStore
import Common

public class ArtemisStompClient {

    private enum SubscribeStatus {
        case subscribed, pending
    }

    private struct State {
        var client: SwiftStomp?
        var topics: [String: SubscribeStatus] = [:]
        var continuations: [String: AsyncStream<Any?>.Continuation] = [:]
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
        state.withLock { $0.client = client }
        client.connect()
    }

    public func subscribe(to topic: String) -> AsyncStream<Any?> {
        if state.withLock({ $0.client }) == nil {
            setup()
        }

        subscribeWithoutStream(to: topic)

        return AsyncStream { continuation in
            continuation.onTermination = { [weak self] _ in
                self?.unsubscribe(from: topic)
            }

            setContinuation(topic, continuation: continuation)
        }
    }

    public func unsubscribe(from topic: String) {
        log.debug("Stomp Unsubscribe: \(topic)")
        state.withLock({ $0.client })?.unsubscribe(from: topic)
        let (removed, clientToDisconnect) = state.withLock { current -> (AsyncStream<Any?>.Continuation?, SwiftStomp?) in
            let removed = current.continuations.removeValue(forKey: topic)
            current.topics.removeValue(forKey: topic)
            return (removed, current.topics.isEmpty ? current.client : nil)
        }
        withExtendedLifetime(removed) {}
        clientToDisconnect?.disconnect()
    }

    public func didSubscribeTopic(_ topic: String) -> Bool {
        state.withLock { $0.topics.keys.contains(topic) }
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

    private func setTopic(_ topic: String, status: SubscribeStatus) {
        state.withLock { $0.topics[topic] = status }
    }

    private func setContinuation(_ topic: String, continuation: AsyncStream<Any?>.Continuation) {
        let replaced = state.withLock { $0.continuations.updateValue(continuation, forKey: topic) }
        withExtendedLifetime(replaced) {}
    }
}

extension ArtemisStompClient: SwiftStompDelegate {
    private func subscribeWithoutStream(to topic: String) {
        let client = state.withLock { $0.client }
        if client?.connectionStatus == .fullyConnected {
            client?.subscribe(to: topic)
            log.debug("Stomp Subscribe: \(topic)")
            setTopic(topic, status: .subscribed)
        } else {
            log.debug("Stomp Subscribe Pending: \(topic)")
            setTopic(topic, status: .pending)
        }
    }

    public func onConnect(swiftStomp: SwiftStomp, connectType: StompConnectType) {
        log.debug("Stomp: Connect")
        let topicKeys = state.withLock { Array($0.topics.keys) }
        topicKeys.forEach { subscribeWithoutStream(to: $0) }
        // Only the STOMP session can deliver messages, the socket alone cannot.
        if connectType == .toStomp {
            publish(.connected)
        }
    }

    public func onDisconnect(swiftStomp: SwiftStomp, disconnectType: StompDisconnectType) {
        log.debug("Stomp: Disconnect")
        let hasTopics = state.withLock { current -> Bool in
            current.client = nil
            return !current.topics.isEmpty
        }
        publish(.disconnected)
        if hasTopics {
            setup()
        }
    }

    public func onMessageReceived(swiftStomp: SwiftStomp, message: Any?, messageId: String, destination: String, headers: [String: String]) {
        log.debug("Stomp: MessageReceived")
        let continuation = state.withLock { $0.continuations[destination] }

        if headers["X-Compressed"] == "true" {
            if let message = message as? String,
               let unzipped = try? Data(base64Encoded: message)?.gunzipped() {
                continuation?.yield(unzipped)
            } else {
                log.warning("Stomp: Failed to gunzip compressed message")
            }
        } else {
            continuation?.yield(message)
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
        let client = state.withLock { $0.topics.isEmpty ? nil : $0.client }
        if let client, !client.isConnected {
            client.connect()
        }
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
