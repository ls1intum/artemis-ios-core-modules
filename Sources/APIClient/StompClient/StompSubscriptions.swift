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
        var continuation: AsyncStream<Any?>.Continuation?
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

    /// Adds a subscriber of the topic and returns the key that identifies it.
    mutating func add(topic: String) -> Int {
        lastSubscriptionKey += 1
        subscriptions[lastSubscriptionKey] = Subscription(topic: topic)
        return lastSubscriptionKey
    }

    mutating func setContinuation(_ continuation: AsyncStream<Any?>.Continuation, for key: Int) {
        subscriptions[key]?.continuation = continuation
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

    /// The frames that subscribe every subscriber on a STOMP session that has just been established.
    ///
    /// The broker knows no subscription of a new session, so each subscriber is sent again, with a new id. A subscriber that was sent on the
    /// new session already, in the moment between the session being established and this call, gets a second subscription there, which
    /// cannot collide with the first; its messages are delivered once, because only the newest id is delivered.
    mutating func subscribeFramesForNewSession() -> [Frame] {
        subscriptions.keys.sorted().compactMap { key in
            subscriptions[key]?.frameId = nil
            return subscribeFrame(for: key)
        }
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
    func continuations(forMessageTo destination: String, subscriptionId: String?) -> [AsyncStream<Any?>.Continuation] {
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
