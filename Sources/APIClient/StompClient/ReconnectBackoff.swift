import Foundation

/// The waiting times between the reconnects of `ArtemisStompClient`.
///
/// The base delay doubles with every attempt from 1 s up to 30 s. The delay is drawn between half the base and the base ("equal jitter"),
/// so that the apps of a whole lecture hall do not all reconnect in the same second after the server comes back, and the cap is never exceeded.
struct ReconnectBackoff {
    static let baseDelays: [TimeInterval] = [1, 2, 4, 8, 16, 30]

    /// The number of reconnects scheduled since the last STOMP session that lasted long enough to count as stable.
    private(set) var attempt = 0

    /// The delay of the next reconnect. `randomFraction` is in `0...1`; it is a parameter so that tests can choose it.
    mutating func nextDelay(randomFraction: Double = .random(in: 0...1)) -> TimeInterval {
        let base = Self.baseDelays[min(attempt, Self.baseDelays.count - 1)]
        attempt += 1
        let fraction = min(max(randomFraction, 0), 1)
        return base / 2 + base / 2 * fraction
    }

    mutating func reset() {
        attempt = 0
    }
}
