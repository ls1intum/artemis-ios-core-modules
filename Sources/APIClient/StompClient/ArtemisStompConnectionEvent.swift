import Foundation

/// A change of the websocket connection of `ArtemisStompClient`.
public enum ArtemisStompConnectionEvent: Sendable, Equatable {
    /// A STOMP session is established and the known topics are subscribed again.
    /// Messages sent while the socket was down were not delivered, so clients should reload what they show.
    case connected
    /// The socket or the STOMP session ended.
    case disconnected
}
