import Foundation
import SwiftStomp
import Synchronization
import XCTest
@testable import APIClient

final class ArtemisStompClientReconnectTests: XCTestCase {
    private let topic = "/topic/communication/courses/1"
    private let scheduler = RecordingReconnectScheduler()
    private lazy var client = scheduler.makeClient()
    /// The stream of the subscription. A stream that is released ends its subscription, so the test keeps it.
    private var messages: AsyncStream<(any Sendable)?>?

    private func stomp() throws -> SwiftStomp {
        SwiftStomp(host: try XCTUnwrap(URL(string: "wss://artemis.example.org/websocket/websocket")))
    }

    /// A connection that is current, with a subscription to `topic`. The client exists before the subscription, so subscribing opens no socket.
    @discardableResult
    private func subscribedConnection() throws -> SwiftStomp {
        let connection = try stomp()
        client.adopt(connection)
        messages = client.subscribe(to: topic)
        return connection
    }

    /// The first `count` elements of `stream`, or a failure through the timeout if fewer arrive.
    private func first<Element: Sendable>(_ count: Int, of stream: AsyncStream<Element>) async -> [Element] {
        let allReceived = expectation(description: "\(count) elements")
        let reader = Task { () -> [Element] in
            var received: [Element] = []
            for await element in stream.prefix(count) {
                received.append(element)
            }
            allReceived.fulfill()
            return received
        }
        await fulfillment(of: [allReceived], timeout: 5)
        reader.cancel()
        return await reader.value
    }

    func testReadFailureOfTheConnectionDisconnectsItAndSchedulesOneReconnect() async throws {
        let connection = try subscribedConnection()
        let events = client.connectionEvents()

        // SwiftStomp reports a failed read as an error of type `.fromStomp`, and nothing else.
        client.onError(swiftStomp: connection, briefDescription: "Stomp Error", fullDescription: "The network connection was lost.",
                       receiptId: nil, type: .fromStomp)

        let received = await first(1, of: events)
        XCTAssertEqual(received, [.disconnected])
        XCTAssertEqual(scheduler.pending.count, 1)
        let delay = try XCTUnwrap(scheduler.pending.first?.delay)
        XCTAssert((0.5...1).contains(delay), "first delay \(delay)")
    }

    func testDueReconnectStartsANewConnection() throws {
        let connection = try subscribedConnection()
        client.onDisconnect(swiftStomp: connection, disconnectType: .fromSocket)
        XCTAssertEqual(scheduler.startedConnections, 0)

        scheduler.fire(0)

        XCTAssertEqual(scheduler.startedConnections, 1)
    }

    func testSocketErrorAfterTheDisconnectAddsNothing() async throws {
        let connection = try subscribedConnection()
        let events = client.connectionEvents()

        // A socket error: SwiftStomp reports the disconnect, then the error, and the failed read of the cancelled socket.
        client.onDisconnect(swiftStomp: connection, disconnectType: .fromSocket)
        client.onError(swiftStomp: connection, briefDescription: "Socket Error", fullDescription: nil, receiptId: nil, type: .fromSocket)
        client.onError(swiftStomp: connection, briefDescription: "Stomp Error", fullDescription: nil, receiptId: nil, type: .fromStomp)
        let next = try stomp()
        client.adopt(next)
        client.onConnect(swiftStomp: next, connectType: .toStomp)

        let received = await first(2, of: events)
        XCTAssertEqual(received, [.disconnected, .connected])
        XCTAssertEqual(scheduler.all.count, 1)
    }

    func testCallbacksOfAReplacedConnectionAreIgnored() async throws {
        let replaced = try subscribedConnection()
        let current = try stomp()
        client.adopt(current)
        let events = client.connectionEvents()

        client.onMessageReceived(swiftStomp: replaced, message: "stale", messageId: "1", destination: topic, headers: [:])
        client.onConnect(swiftStomp: replaced, connectType: .toStomp)
        client.onError(swiftStomp: replaced, briefDescription: "Stomp Error", fullDescription: nil, receiptId: nil, type: .fromStomp)
        client.onDisconnect(swiftStomp: replaced, disconnectType: .fromSocket)
        client.onMessageReceived(swiftStomp: current, message: "current", messageId: "2", destination: topic, headers: [:])
        client.onConnect(swiftStomp: current, connectType: .toStomp)

        let receivedEvents = await first(1, of: events)
        let receivedMessages = await first(1, of: try XCTUnwrap(messages))
        XCTAssertEqual(receivedEvents, [.connected])
        XCTAssertEqual(receivedMessages.first as? String, "current")
        XCTAssert(scheduler.all.isEmpty)
    }

    func testNoReconnectWithoutSubscriptions() async throws {
        let connection = try stomp()
        client.adopt(connection)
        let events = client.connectionEvents()

        client.onDisconnect(swiftStomp: connection, disconnectType: .fromSocket)

        let received = await first(1, of: events)
        XCTAssertEqual(received, [.disconnected])
        XCTAssert(scheduler.all.isEmpty)
    }

    func testBackoffGrowsUpTo30SecondsAndRestartsAfterASession() throws {
        try subscribedConnection()
        let ranges: [ClosedRange<TimeInterval>] = [0.5...1, 1...2, 2...4, 4...8, 8...16, 15...30, 15...30]

        for _ in ranges {
            // The reconnect creates a new connection, which fails again before its session is established.
            let connection = try stomp()
            client.adopt(connection)
            client.onDisconnect(swiftStomp: connection, disconnectType: .fromSocket)
        }
        let connected = try stomp()
        client.adopt(connected)
        client.onConnect(swiftStomp: connected, connectType: .toStomp)
        scheduler.advanceClock(by: ArtemisStompClient.stableSessionDuration)
        client.onDisconnect(swiftStomp: connected, disconnectType: .fromSocket)

        let delays = scheduler.all.map(\.delay)
        XCTAssertEqual(delays.count, ranges.count + 1)
        for (delay, range) in zip(delays, ranges + [0.5...1]) {
            XCTAssert(range.contains(delay), "delay \(delay) outside \(range)")
        }
    }

    /// A broker that answers every new session with an ERROR frame, for example to a SUBSCRIBE the user may not make, must not be asked
    /// again every second: a session that ends at once does not start the backoff over.
    func testSessionsThatEndAtOnceKeepTheBackoffGrowing() throws {
        try subscribedConnection()
        let ranges: [ClosedRange<TimeInterval>] = [0.5...1, 1...2, 2...4, 4...8, 8...16, 15...30, 15...30]

        for _ in ranges {
            let connection = try stomp()
            client.adopt(connection)
            client.onConnect(swiftStomp: connection, connectType: .toStomp)
            client.onError(swiftStomp: connection, briefDescription: "ERROR", fullDescription: "Access denied", receiptId: nil, type: .fromStomp)
        }

        let delays = scheduler.all.map(\.delay)
        XCTAssertEqual(delays.count, ranges.count)
        for (delay, range) in zip(delays, ranges) {
            XCTAssert(range.contains(delay), "delay \(delay) outside \(range)")
        }
    }

    func testOnlyASessionOfTheStableDurationStartsTheBackoffOver() throws {
        try subscribedConnection()
        let longEnough = ArtemisStompClient.stableSessionDuration
        // Two failed attempts, so that the next delay would be 2 to 4 s.
        for _ in 0..<2 {
            let connection = try stomp()
            client.adopt(connection)
            client.onDisconnect(swiftStomp: connection, disconnectType: .fromSocket)
        }

        let tooShort = try stomp()
        client.adopt(tooShort)
        client.onConnect(swiftStomp: tooShort, connectType: .toStomp)
        scheduler.advanceClock(by: longEnough - .milliseconds(1))
        client.onDisconnect(swiftStomp: tooShort, disconnectType: .fromSocket)

        let stable = try stomp()
        client.adopt(stable)
        client.onConnect(swiftStomp: stable, connectType: .toStomp)
        scheduler.advanceClock(by: longEnough)
        client.onDisconnect(swiftStomp: stable, disconnectType: .fromSocket)

        let delays = scheduler.all.map(\.delay)
        XCTAssertEqual(delays.count, 4)
        XCTAssert((2...4).contains(delays[2]), "after a session that was too short: \(delays[2])")
        XCTAssert((0.5...1).contains(delays[3]), "after a stable session: \(delays[3])")
    }

    func testAtMostOneReconnectIsPending() throws {
        try subscribedConnection()

        for _ in 0..<3 {
            let connection = try stomp()
            client.adopt(connection)
            client.onDisconnect(swiftStomp: connection, disconnectType: .fromSocket)
        }

        XCTAssertEqual(scheduler.all.count, 3)
        XCTAssertEqual(scheduler.pending.count, 1)
    }

    func testEndingTheLastSubscriptionCancelsThePendingReconnect() throws {
        let connection = try subscribedConnection()
        client.onDisconnect(swiftStomp: connection, disconnectType: .fromSocket)
        XCTAssertEqual(scheduler.pending.count, 1)

        client.unsubscribe(from: topic)
        scheduler.fire(0)

        XCTAssert(scheduler.pending.isEmpty)
        XCTAssertEqual(scheduler.startedConnections, 0)
    }

    func testReconnectNowConnectsAtOnceAndCancelsTheWait() throws {
        let connection = try subscribedConnection()
        client.onDisconnect(swiftStomp: connection, disconnectType: .fromSocket)

        client.reconnectNow()
        scheduler.fire(0)

        XCTAssertEqual(scheduler.startedConnections, 1)
        XCTAssert(scheduler.pending.isEmpty)
    }

    func testReconnectNowKeepsAnExistingConnection() async throws {
        let connection = try subscribedConnection()
        let events = client.connectionEvents()

        client.reconnectNow()
        client.onConnect(swiftStomp: connection, connectType: .toStomp)
        client.reconnectNow()

        let received = await first(1, of: events)
        XCTAssertEqual(received, [.connected])
        XCTAssertEqual(scheduler.startedConnections, 0)
    }

    func testReconnectNowWithoutSubscriptionsDoesNothing() {
        client.reconnectNow()

        XCTAssertEqual(scheduler.startedConnections, 0)
    }

    func testReturningNetworkReconnectsAtOnce() throws {
        let connection = try subscribedConnection()
        client.onDisconnect(swiftStomp: connection, disconnectType: .fromSocket)

        // The first path is the current one, not a change.
        client.networkPathChanged(isSatisfied: true)
        XCTAssertEqual(scheduler.startedConnections, 0)
        client.networkPathChanged(isSatisfied: false)
        client.networkPathChanged(isSatisfied: true)
        XCTAssertEqual(scheduler.startedConnections, 1)
        // Another satisfied path, for example a switch from Wi-Fi to cellular, is no return of the network.
        client.networkPathChanged(isSatisfied: true)
        XCTAssertEqual(scheduler.startedConnections, 1)
    }

    func testSubscriptionOnAnEstablishedSessionIsSentAtOnce() async throws {
        let connection = try stomp()
        client.adopt(connection)
        client.onConnect(swiftStomp: connection, connectType: .toStomp)

        let messages = client.subscribe(to: topic)
        // The broker names the subscription by the id of its SUBSCRIBE frame, which only exists once the frame was sent.
        client.onMessageReceived(swiftStomp: connection, message: "sent", messageId: "1", destination: topic, headers: ["subscription": "sub-1"])

        let received = await first(1, of: messages)
        XCTAssertEqual(received.first as? String, "sent")
    }

    func testSubscriptionsWithoutAConnectionStartOnlyOne() {
        let first = client.subscribe(to: topic)
        let second = client.subscribe(to: "/topic/other")

        XCTAssertEqual(scheduler.startedConnections, 1)
        withExtendedLifetime((first, second)) {}
    }

    func testConcurrentSubscriptionsWithoutAConnectionStartOnlyOne() {
        let streams = Mutex<[AsyncStream<(any Sendable)?>]>([])
        // Read once here: a lazy property that the threads initialise at the same time would make a client for each of them.
        let client = client

        DispatchQueue.concurrentPerform(iterations: 8) { index in
            let stream = client.subscribe(to: "/topic/\(index)")
            streams.withLock { $0.append(stream) }
        }

        XCTAssertEqual(scheduler.startedConnections, 1)
    }

    func testConnectHeadersRequestHeartbeatsOnlyFromTheServer() {
        XCTAssertEqual(ArtemisStompClient.connectHeaders["heart-beat"], "0,10000")
        XCTAssertNil(ArtemisStompClient.connectHeaders["heartbeat"])
    }
}
