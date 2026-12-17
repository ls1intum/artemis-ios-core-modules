import Foundation
import SwiftStomp
import XCTest
@testable import APIClient

final class ArtemisStompClientConnectionEventTests: XCTestCase {
    private let client = RecordingReconnectScheduler().makeClient()

    /// A connection that the client takes as its current one. The client ignores the callbacks of any other connection.
    private func stomp() throws -> SwiftStomp {
        let connection = SwiftStomp(host: try XCTUnwrap(URL(string: "wss://artemis.example.org/websocket/websocket")))
        client.adopt(connection)
        return connection
    }

    /// The first `count` events of `stream`. The client publishes in the delegate callbacks, so they are there as soon as
    /// those return. An event that is never published fails the test through the timeout instead of waiting forever.
    private func events(_ stream: AsyncStream<ArtemisStompConnectionEvent>, count: Int) async -> [ArtemisStompConnectionEvent] {
        let allReceived = expectation(description: "\(count) connection events")
        let reader = Task { () -> [ArtemisStompConnectionEvent] in
            var received: [ArtemisStompConnectionEvent] = []
            for await event in stream.prefix(count) {
                received.append(event)
            }
            allReceived.fulfill()
            return received
        }
        await fulfillment(of: [allReceived], timeout: 5)
        reader.cancel()
        return await reader.value
    }

    func testStompSessionEmitsConnected() async throws {
        let stream = client.connectionEvents()

        client.onConnect(swiftStomp: try stomp(), connectType: .toStomp)

        let received = await events(stream, count: 1)
        XCTAssertEqual(received, [.connected])
    }

    func testSocketConnectionAloneDoesNotEmitConnected() async throws {
        let stream = client.connectionEvents()

        let failed = try stomp()
        client.onConnect(swiftStomp: failed, connectType: .toSocketEndpoint)
        client.onDisconnect(swiftStomp: failed, disconnectType: .fromSocket)
        client.onConnect(swiftStomp: try stomp(), connectType: .toStomp)

        let received = await events(stream, count: 2)
        XCTAssertEqual(received, [.disconnected, .connected])
    }

    func testEveryStreamReceivesTheEvent() async throws {
        let first = client.connectionEvents()
        let second = client.connectionEvents()

        client.onConnect(swiftStomp: try stomp(), connectType: .toStomp)

        let firstReceived = await events(first, count: 1)
        let secondReceived = await events(second, count: 1)
        XCTAssertEqual(firstReceived, [.connected])
        XCTAssertEqual(secondReceived, [.connected])
    }

    func testCancellingTheReadingTaskReleasesItsStream() async {
        let before = client.connectionEventSubscriberCount
        let stream = client.connectionEvents()
        XCTAssertEqual(client.connectionEventSubscriberCount, before + 1)

        let task = Task {
            for await _ in stream {}
        }
        task.cancel()
        await task.value

        XCTAssertEqual(client.connectionEventSubscriberCount, before)
    }
}
