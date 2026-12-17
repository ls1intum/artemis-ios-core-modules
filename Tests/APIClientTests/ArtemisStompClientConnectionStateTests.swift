import Foundation
import SwiftStomp
import XCTest
@testable import APIClient

final class ArtemisStompClientConnectionStateTests: XCTestCase {
    private let scheduler = RecordingReconnectScheduler()

    private func stomp() throws -> SwiftStomp {
        SwiftStomp(host: try XCTUnwrap(URL(string: "wss://artemis.example.org/websocket/websocket")))
    }

    private func first(_ count: Int, of stream: AsyncStream<ArtemisStompConnectionState>) async -> [ArtemisStompConnectionState] {
        let allReceived = expectation(description: "\(count) states")
        let reader = Task { () -> [ArtemisStompConnectionState] in
            var received: [ArtemisStompConnectionState] = []
            for await state in stream.prefix(count) {
                received.append(state)
            }
            allReceived.fulfill()
            return received
        }
        await fulfillment(of: [allReceived], timeout: 5)
        reader.cancel()
        return await reader.value
    }

    func testStatesStartWithTheCurrentStateAndFollowEveryChange() async throws {
        let client = scheduler.makeClient()
        let states = client.connectionStates()
        let connection = try stomp()

        client.adopt(connection)
        client.onConnect(swiftStomp: connection, connectType: .toSocketEndpoint)
        client.onConnect(swiftStomp: connection, connectType: .toStomp)
        client.onDisconnect(swiftStomp: connection, disconnectType: .fromSocket)

        let received = await first(4, of: states)
        XCTAssertEqual(received, [.disconnected, .connecting, .connected, .disconnected])
    }

    func testANewReaderGetsTheCurrentStateFirst() async throws {
        let client = scheduler.makeClient()
        let connection = try stomp()
        client.adopt(connection)
        client.onConnect(swiftStomp: connection, connectType: .toStomp)

        let received = await first(1, of: client.connectionStates())

        XCTAssertEqual(received, [.connected])
    }

    /// Connections replaced from several threads at once. The last one adopted is current and its session is established, so that is
    /// the state every reader must see last, whatever order the threads ran in.
    func testConcurrentReplacementsEndInTheStateOfTheCurrentConnection() async throws {
        for _ in 0..<200 {
            let client = scheduler.makeClient()
            let connections = try (0..<4).map { _ in try stomp() }

            DispatchQueue.concurrentPerform(iterations: connections.count) { index in
                client.adopt(connections[index])
                client.onConnect(swiftStomp: connections[index], connectType: .toStomp)
            }

            var states = client.connectionStates().makeAsyncIterator()
            let current = await states.next()
            XCTAssertEqual(current, .connected)
        }
    }
}
