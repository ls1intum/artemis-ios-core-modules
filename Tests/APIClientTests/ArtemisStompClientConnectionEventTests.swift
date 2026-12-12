import Foundation
import SwiftStomp
import XCTest
@testable import APIClient

final class ArtemisStompClientConnectionEventTests: XCTestCase {
    private let client = ArtemisStompClient.shared

    private func stomp() throws -> SwiftStomp {
        SwiftStomp(host: try XCTUnwrap(URL(string: "wss://artemis.example.org/websocket/websocket")))
    }

    private func events(_ stream: AsyncStream<ArtemisStompConnectionEvent>, count: Int) async -> [ArtemisStompConnectionEvent] {
        var received: [ArtemisStompConnectionEvent] = []
        for await event in stream.prefix(count) {
            received.append(event)
        }
        return received
    }

    func testStompSessionEmitsConnected() async throws {
        let stream = client.connectionEvents()

        client.onConnect(swiftStomp: try stomp(), connectType: .toStomp)

        let received = await events(stream, count: 1)
        XCTAssertEqual(received, [.connected])
    }

    func testSocketConnectionAloneDoesNotEmitConnected() async throws {
        let stream = client.connectionEvents()

        client.onConnect(swiftStomp: try stomp(), connectType: .toSocketEndpoint)
        client.onDisconnect(swiftStomp: try stomp(), disconnectType: .fromSocket)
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
