import XCTest
@testable import APIClient

final class StompSubscriptionsTests: XCTestCase {
    private let topic = "/topic/communication/courses/589"

    func testEverySubscribeFrameHasAnIdOfItsOwn() throws {
        var subscriptions = StompSubscriptions()
        let first = subscriptions.add(topic: topic)
        let second = subscriptions.add(topic: topic)

        let firstFrame = try XCTUnwrap(subscriptions.subscribeFrame(for: first))
        let secondFrame = try XCTUnwrap(subscriptions.subscribeFrame(for: second))

        // the broker ends the session for a second SUBSCRIBE with an id in use, which the destination as id produced for two subscribers of a topic
        XCTAssertNotEqual(firstFrame.id, secondFrame.id)
        XCTAssertNotEqual(firstFrame.id, topic)
        XCTAssertEqual(secondFrame.topic, topic)
    }

    func testASubscriptionIsSentOnlyOncePerConnection() throws {
        var subscriptions = StompSubscriptions()
        let key = subscriptions.add(topic: topic)

        XCTAssertNotNil(subscriptions.subscribeFrame(for: key))
        XCTAssertNil(subscriptions.subscribeFrame(for: key))
    }

    func testASubscriptionSentWhileTheSessionWasEstablishedIsNotSentAgain() throws {
        var subscriptions = StompSubscriptions()
        let (_, continuation) = AsyncStream<(any Sendable)?>.makeStream()
        let sentEarly = subscriptions.add(topic: topic, continuation: continuation)
        let waiting = subscriptions.add(topic: "/user/topic/notifications")
        subscriptions.connectionLost()
        // SwiftStomp reports the connection as established before it calls onConnect, so a subscription can be sent in between
        let early = try XCTUnwrap(subscriptions.subscribeFrame(for: sentEarly))

        let sentOnConnect = subscriptions.unsentSubscribeFrames()

        // only the waiting subscriber is sent; the early one keeps its id, so its messages arrive and it can be unsubscribed
        XCTAssertEqual(sentOnConnect.map(\.topic), ["/user/topic/notifications"])
        XCTAssertEqual(subscriptions.continuations(forMessageTo: topic, subscriptionId: early.id).count, 1)
        XCTAssertEqual(subscriptions.remove(sentEarly).unsubscribeFrame, early)
        XCTAssertNotNil(subscriptions.remove(waiting).unsubscribeFrame)
    }

    func testANewSessionSubscribesEverySubscriberAgainWithNewIds() throws {
        var subscriptions = StompSubscriptions()
        let first = subscriptions.add(topic: topic)
        let second = subscriptions.add(topic: "/user/topic/notifications")
        let before = [subscriptions.subscribeFrame(for: first), subscriptions.subscribeFrame(for: second)].compactMap(\.self)

        subscriptions.connectionLost()
        let after = subscriptions.unsentSubscribeFrames()

        XCTAssertEqual(after.map(\.topic), [topic, "/user/topic/notifications"])
        XCTAssertTrue(Set(after.map(\.id)).isDisjoint(with: before.map(\.id)))
    }

    func testOnlyASubscriptionSentOnTheCurrentConnectionIsUnsubscribed() throws {
        var subscriptions = StompSubscriptions()
        let sent = subscriptions.add(topic: topic)
        let pending = subscriptions.add(topic: topic)
        let frame = try XCTUnwrap(subscriptions.subscribeFrame(for: sent))

        XCTAssertEqual(subscriptions.remove(sent).unsubscribeFrame, frame)
        // the broker answers an UNSUBSCRIBE with an id it does not know with an error
        XCTAssertNil(subscriptions.remove(pending).unsubscribeFrame)
        XCTAssertTrue(subscriptions.isEmpty)
    }

    func testNothingIsUnsubscribedAfterTheConnectionWasLost() throws {
        var subscriptions = StompSubscriptions()
        let key = subscriptions.add(topic: topic)
        _ = subscriptions.subscribeFrame(for: key)

        subscriptions.connectionLost()

        XCTAssertNil(subscriptions.remove(key).unsubscribeFrame)
    }

    func testAMessageReachesOnlyTheSubscriptionItWasSentFor() async throws {
        var subscriptions = StompSubscriptions()
        let (firstStream, firstContinuation) = AsyncStream<(any Sendable)?>.makeStream()
        let (secondStream, secondContinuation) = AsyncStream<(any Sendable)?>.makeStream()
        let first = subscriptions.add(topic: topic, continuation: firstContinuation)
        let second = subscriptions.add(topic: topic, continuation: secondContinuation)
        let firstFrame = try XCTUnwrap(subscriptions.subscribeFrame(for: first))
        let secondFrame = try XCTUnwrap(subscriptions.subscribeFrame(for: second))

        subscriptions.continuations(forMessageTo: topic, subscriptionId: firstFrame.id).forEach { $0.yield("for the first") }
        subscriptions.continuations(forMessageTo: topic, subscriptionId: secondFrame.id).forEach { $0.yield("for the second") }
        firstContinuation.finish()
        secondContinuation.finish()

        let firstMessages = await firstStream.reduce(into: [String]()) { $0.append($1 as? String ?? "") }
        let secondMessages = await secondStream.reduce(into: [String]()) { $0.append($1 as? String ?? "") }
        XCTAssertEqual(firstMessages, ["for the first"])
        XCTAssertEqual(secondMessages, ["for the second"])
    }

    func testAMessageForAReplacedIdIsNotDeliveredTwice() throws {
        var subscriptions = StompSubscriptions()
        let (_, continuation) = AsyncStream<(any Sendable)?>.makeStream()
        let key = subscriptions.add(topic: topic, continuation: continuation)
        let early = try XCTUnwrap(subscriptions.subscribeFrame(for: key))
        subscriptions.connectionLost()
        let current = try XCTUnwrap(subscriptions.unsentSubscribeFrames().first)

        XCTAssertTrue(subscriptions.continuations(forMessageTo: topic, subscriptionId: early.id).isEmpty)
        XCTAssertEqual(subscriptions.continuations(forMessageTo: topic, subscriptionId: current.id).count, 1)
    }

    func testAMessageWithoutSubscriptionHeaderReachesEverySubscriberOfTheDestination() {
        var subscriptions = StompSubscriptions()
        for subscribedTopic in [topic, topic, "/topic/other"] {
            _ = subscriptions.add(topic: subscribedTopic, continuation: AsyncStream<(any Sendable)?>.makeStream().continuation)
        }

        XCTAssertEqual(subscriptions.continuations(forMessageTo: topic, subscriptionId: nil).count, 2)
    }

    func testTheTopicsAreKnownUntilTheirLastSubscriberLeaves() {
        var subscriptions = StompSubscriptions()
        let first = subscriptions.add(topic: topic)
        let second = subscriptions.add(topic: topic)

        XCTAssertEqual(subscriptions.keys(of: topic), [first, second])
        _ = subscriptions.remove(first)
        XCTAssertTrue(subscriptions.contains(topic: topic))
        _ = subscriptions.remove(second)
        XCTAssertFalse(subscriptions.contains(topic: topic))
    }
}
