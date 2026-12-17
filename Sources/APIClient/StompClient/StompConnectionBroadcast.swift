import Foundation
import Synchronization

/// Hands the connection events and states of `ArtemisStompClient` to every reader.
///
/// It has locks of its own, apart from the one of the client's state, so that a stream that ends while a topic changes cannot meet that lock.
final class StompConnectionBroadcast: Sendable {

    private struct StateReaders {
        var current = ArtemisStompConnectionState.disconnected
        var continuations: [UUID: AsyncStream<ArtemisStompConnectionState>.Continuation] = [:]
    }

    private let eventContinuations = Mutex([UUID: AsyncStream<ArtemisStompConnectionEvent>.Continuation]())
    private let stateReaders = Mutex(StateReaders())

    /// The number of event streams that are still registered.
    var eventReaderCount: Int {
        eventContinuations.withLock { $0.count }
    }

    /// A new stream of the events. It is registered when this method returns, and removed when its reader ends or is cancelled.
    func events() -> AsyncStream<ArtemisStompConnectionEvent> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: ArtemisStompConnectionEvent.self)
        continuation.onTermination = { [weak self] _ in
            self?.eventContinuations.withLock { $0[id] = nil }
        }
        eventContinuations.withLock { $0[id] = continuation }
        return stream
    }

    /// A new stream of the states, starting with the current one. It is removed when its reader ends or is cancelled.
    func states() -> AsyncStream<ArtemisStompConnectionState> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: ArtemisStompConnectionState.self)
        continuation.onTermination = { [weak self] _ in
            self?.stateReaders.withLock { $0.continuations[id] = nil }
        }
        stateReaders.withLock { readers in
            readers.continuations[id] = continuation
            // Yielded under the lock, so that no change can reach the stream before the state it changes. The stream is new, so
            // nothing can have ended it, and yielding does not run its termination handler.
            continuation.yield(readers.current)
        }
        return stream
    }

    /// Sends the event, and the state it leads to.
    func publish(_ event: ArtemisStompConnectionEvent) {
        // Yield outside of the lock, because a continuation can run its termination handler while it yields.
        let receivers = eventContinuations.withLock { Array($0.values) }
        receivers.forEach { $0.yield(event) }
        publish(event == .connected ? ArtemisStompConnectionState.connected : .disconnected)
    }

    /// Sends the state if it differs from the current one.
    func publish(_ state: ArtemisStompConnectionState) {
        let receivers = stateReaders.withLock { readers -> [AsyncStream<ArtemisStompConnectionState>.Continuation] in
            guard readers.current != state else {
                return []
            }
            readers.current = state
            return Array(readers.continuations.values)
        }
        receivers.forEach { $0.yield(state) }
    }
}
