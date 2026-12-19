import Foundation
import SwiftStomp

/// The state of `ArtemisStompClient`, which the client keeps behind a lock.
extension ArtemisStompClient {

    struct PendingReconnect {
        let id: UUID
        let cancel: @Sendable () -> Void
    }

    struct State {
        /// The only connection whose delegate callbacks count. Callbacks of any other `SwiftStomp` come from a connection that was
        /// replaced or dropped and are ignored.
        var client: SwiftStomp?
        var subscriptions = StompSubscriptions()
        var backoff = ReconnectBackoff()
        var pendingReconnect: PendingReconnect?
        /// Whether `client` has reported its STOMP session, so that a new subscription can be sent on it at once.
        var hasSession = false
        /// Whether a new connection is being started and has not been adopted yet, so that no second one is started meanwhile.
        var isStartingConnection = false
        /// When `client` reported its STOMP session, nil while it has none. The backoff starts again only after a session that lasted
        /// `stableSessionDuration`, because a broker that answers every new session with an ERROR would otherwise be asked again every second.
        var sessionStart: ContinuousClock.Instant?
    }

    /// How long a STOMP session has to last before the next reconnect starts again with the shortest delay.
    static let stableSessionDuration: Duration = .seconds(30)
}
