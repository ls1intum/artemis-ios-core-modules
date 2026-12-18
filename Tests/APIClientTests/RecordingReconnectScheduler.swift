import Foundation
import Synchronization
@testable import APIClient

/// Records the reconnects that `ArtemisStompClient` schedules instead of waiting for them, and lets a test run them.
final class RecordingReconnectScheduler: Sendable {

    struct Scheduled: Sendable {
        let delay: TimeInterval
        let action: @Sendable () -> Void
        var isCancelled: Bool
    }

    private let scheduled = Mutex<[Scheduled]>([])
    private let connectionStarts = Mutex(0)
    private let elapsed = Mutex<Duration>(.zero)
    private let origin = ContinuousClock.now

    var all: [Scheduled] {
        scheduled.withLock { $0 }
    }

    var pending: [Scheduled] {
        all.filter { !$0.isCancelled }
    }

    /// How often the client started a new connection.
    var startedConnections: Int {
        connectionStarts.withLock { $0 }
    }

    /// A client that schedules through this recorder, counts its connection starts instead of opening a socket, and does not watch the
    /// network path.
    func makeClient() -> ArtemisStompClient {
        ArtemisStompClient(
            scheduleReconnect: { [self] delay, action in schedule(delay, action) },
            startConnection: { [self] _ in connectionStarts.withLock { $0 += 1 } },
            now: { [self] in origin.advanced(by: elapsed.withLock { $0 }) },
            monitorsNetworkPath: false
        )
    }

    /// Lets the clock of the clients made by `makeClient()` run on by `duration`.
    func advanceClock(by duration: Duration) {
        elapsed.withLock { $0 += duration }
    }

    /// Runs the reconnect at `index` as the timer would, whether or not it was cancelled.
    func fire(_ index: Int) {
        let action = scheduled.withLock { $0[index].action }
        action()
    }

    private func schedule(_ delay: TimeInterval, _ action: @escaping @Sendable () -> Void) -> @Sendable () -> Void {
        let index = scheduled.withLock { entries in
            entries.append(Scheduled(delay: delay, action: action, isCancelled: false))
            return entries.count - 1
        }
        return { [self] in
            scheduled.withLock { $0[index].isCancelled = true }
        }
    }
}
