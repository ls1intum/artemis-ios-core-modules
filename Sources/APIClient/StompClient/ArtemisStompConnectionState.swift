import Foundation

/// The state of the websocket connection of `ArtemisStompClient`.
public enum ArtemisStompConnectionState: Sendable, Equatable {
    /// A connection is being established and has no STOMP session yet.
    case connecting
    /// A STOMP session is established and the known topics are subscribed.
    case connected
    /// There is no connection. If topics are still subscribed, a reconnect is scheduled.
    case disconnected
}
