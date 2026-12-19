//
//  StompSubscriptions.swift
//

import Foundation

/// The subscriptions of the app and the ids of their SUBSCRIBE frames on the current connection.
///
/// Every SUBSCRIBE frame carries an id of its own. SwiftStomp uses the destination as the id, and the broker ends the whole session when a
/// SUBSCRIBE arrives with an id that is still in use on it. That happened when a subscription was sent while the connection was being
/// established and then sent again once it was, and when two parts of the app subscribed to the same topic.
struct StompSubscriptions {

    /// One subscriber of a topic. Two subscribers of the same topic each get messages of their own.
    struct Subscription {
        let topic: String
        var continuation: AsyncStream<(any Sendable)?>.Continuation?
        /// The id of the SUBSCRIBE frame sent on the current connection, nil while none was sent on it.
        var frameId: String?
    }

    /// A SUBSCRIBE or UNSUBSCRIBE frame for the caller to send.
    struct Frame: Equatable {
        let id: String
        let topic: String
    }

    private(set) var subscriptions: [Int: Subscription] = [:]
    private var lastSubscriptionKey = 0
    private var lastFrameId = 0

    var isEmpty: Bool {
        subscriptions.isEmpty
    }

    func contains(topic: String) -> Bool {
        subscriptions.values.contains { $0.topic == topic }
    }

    /// Adds a subscriber of the topic with the stream that receives its messages, and returns the key that identifies it.
    mutating func add(topic: String, continuation: AsyncStream<(any Sendable)?>.Continuation? = nil) -> Int {
        lastSubscriptionKey += 1
        subscriptions[lastSubscriptionKey] = Subscription(topic: topic, continuation: continuation)
        return lastSubscriptionKey
    }

    /// The frame that subscribes the subscriber on the current connection, or nil if it was already sent on it or the subscriber is gone.
    mutating func subscribeFrame(for key: Int) -> Frame? {
        guard let subscription = subscriptions[key], subscription.frameId == nil else {
            return nil
        }
        let id = nextFrameId()
        subscriptions[key]?.frameId = id
        return Frame(id: id, topic: subscription.topic)
    }

    /// The frames that subscribe every subscriber not yet sent on a STOMP session that has just been established.
    ///
    /// Whatever starts a new connection calls `connectionLost()` first, so on a new session no subscriber counts as sent. A subscriber that
    /// is sent anyway was sent on this session already, in the moment between SwiftStomp reporting the session as established and calling
    /// `onConnect`. Subscribing it a second time would leave the first subscription on the broker, which nothing unsubscribes, and would drop
    /// the messages that arrive for it until the second one is in place.
    mutating func unsentSubscribeFrames() -> [Frame] {
        subscriptions.keys.sorted().compactMap { subscribeFrame(for: $0) }
    }

    /// The connection is gone, and with it every subscription on the broker.
    mutating func connectionLost() {
        for key in subscriptions.keys {
            subscriptions[key]?.frameId = nil
        }
    }

    /// Removes the subscriber. Returns it, and the frame that unsubscribes it if it was sent on the current connection.
    mutating func remove(_ key: Int) -> (subscription: Subscription?, unsubscribeFrame: Frame?) {
        guard let subscription = subscriptions.removeValue(forKey: key) else {
            return (nil, nil)
        }
        return (subscription, subscription.frameId.map { Frame(id: $0, topic: subscription.topic) })
    }

    /// The keys of every subscriber of the topic.
    func keys(of topic: String) -> [Int] {
        subscriptions.filter { $0.value.topic == topic }.map(\.key).sorted()
    }

    /// The subscribers that a message belongs to. The broker names the subscription in the `subscription` header; without it, every
    /// subscriber of the destination gets the message.
    func continuations(forMessageTo destination: String, subscriptionId: String?) -> [AsyncStream<(any Sendable)?>.Continuation] {
        if let subscriptionId {
            return subscriptions.values.filter { $0.frameId == subscriptionId }.compactMap(\.continuation)
        }
        return subscriptions.values.filter { $0.topic == destination }.compactMap(\.continuation)
    }

    private mutating func nextFrameId() -> String {
        lastFrameId += 1
        return "sub-\(lastFrameId)"
    }
}
