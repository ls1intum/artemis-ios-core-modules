//
//  ArtemisStompClient.swift
//  
//
//  Created by Sven Andabaka on 05.05.23.
//

import Foundation
import Gzip
import os
import SwiftStomp
import UserStore
import Common

public class ArtemisStompClient {

    private enum SubscribeStatus {
        case subscribed, pending
    }

    private var stompClient: SwiftStomp?
    private var topics: [String: SubscribeStatus] = [:]
    private var continuations: [String: AsyncStream<Any?>.Continuation] = [:]
    private let connectionContinuations = OSAllocatedUnfairLock(initialState: [UUID: AsyncStream<ArtemisStompConnectionEvent>.Continuation]())

    private let queue = DispatchQueue(label: "thread-safe-socket")

    public static let shared = ArtemisStompClient()

    private init() {
        stompClient = nil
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

    public func setup() {
        guard let baseURL = UserSessionFactory.shared.institution?.baseURL,
              let stompUrl = Self.webSocketURL(for: baseURL) else { return }

        let headers = [
            "heartbeat": "{ outgoing: 10000, incoming: 10000 }",
            "debug": "false",
            "protocols": "['v12.stomp']"
        ]

        stompClient = SwiftStomp(host: stompUrl, headers: headers)
        stompClient?.delegate = self
        stompClient?.enableAutoPing()
        stompClient?.autoReconnect = true
        stompClient?.connect()
    }

    public func subscribe(to topic: String) -> AsyncStream<Any?> {
        if stompClient == nil {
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
        stompClient?.unsubscribe(from: topic)
        queue.async { [weak self] in
            self?.continuations.removeValue(forKey: topic)
            self?.topics.removeValue(forKey: topic)
            if self?.topics.isEmpty ?? false {
                self?.stompClient?.disconnect()
            }
        }
    }

    public func didSubscribeTopic(_ topic: String) -> Bool {
        topics.keys.contains(topic)
    }

    /// The connection events of the websocket. Every call returns a stream of its own.
    ///
    /// The stream is registered when this method returns, so no later event is missed.
    /// It is removed again when the task that reads it ends or is cancelled.
    public func connectionEvents() -> AsyncStream<ArtemisStompConnectionEvent> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: ArtemisStompConnectionEvent.self)
        continuation.onTermination = { [connectionContinuations] _ in
            connectionContinuations.withLock { $0[id] = nil }
        }
        connectionContinuations.withLock { $0[id] = continuation }
        return stream
    }

    /// The number of connection event streams that are still registered.
    var connectionEventSubscriberCount: Int {
        connectionContinuations.withLock { $0.count }
    }

    /// Call on `queue`, which keeps the events in order.
    private func publish(_ event: ArtemisStompConnectionEvent) {
        // Yield outside of the lock, because a continuation can run its termination handler while it yields.
        let receivers = connectionContinuations.withLock { Array($0.values) }
        receivers.forEach { $0.yield(event) }
    }

    private func setTopic(_ topic: String, status: SubscribeStatus) {
        queue.async { [weak self] in
            self?.topics[topic] = status
        }
    }

    private func setContinuation(_ topic: String, continuation: AsyncStream<Any?>.Continuation) {
        queue.async { [weak self] in
            self?.continuations[topic] = continuation
        }
    }
}

extension ArtemisStompClient: SwiftStompDelegate {
    private func subscribeWithoutStream(to topic: String) {
        if stompClient?.connectionStatus == .fullyConnected {
            stompClient?.subscribe(to: topic)
            log.debug("Stomp Subscribe: \(topic)")
            setTopic(topic, status: .subscribed)
        } else {
            log.debug("Stomp Subscribe Pending: \(topic)")
            setTopic(topic, status: .pending)
        }
    }

    public func onConnect(swiftStomp: SwiftStomp, connectType: StompConnectType) {
        log.debug("Stomp: Connect")
        queue.async { [weak self] in
            let topicKeys = self?.topics.keys
            topicKeys?.forEach { topic in
                self?.subscribeWithoutStream(to: topic)
            }
            // Only the STOMP session can deliver messages, the socket alone cannot.
            if connectType == .toStomp {
                self?.publish(.connected)
            }
        }
    }

    public func onDisconnect(swiftStomp: SwiftStomp, disconnectType: StompDisconnectType) {
        log.debug("Stomp: Disconnect")
        stompClient = nil
        queue.async { [weak self] in
            self?.publish(.disconnected)
            if self?.topics.isEmpty == false {
                self?.setup()
            }
        }
    }

    public func onMessageReceived(swiftStomp: SwiftStomp, message: Any?, messageId: String, destination: String, headers: [String: String]) {
        log.debug("Stomp: MessageReceived")
        let continuation = continuations[destination]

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
        if eventName == "cancelled",
           !topics.isEmpty,
           !(stompClient?.isConnected ?? false) {
            stompClient?.connect()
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
