import XCTest
@testable import APIClient

final class ReconnectBackoffTests: XCTestCase {

    func testTheBaseDelayDoublesUpTo30Seconds() {
        var backoff = ReconnectBackoff()

        let longest = (0..<8).map { _ in backoff.nextDelay(randomFraction: 1) }

        XCTAssertEqual(longest, [1, 2, 4, 8, 16, 30, 30, 30])
    }

    func testTheJitterKeepsTheDelayBetweenHalfTheBaseAndTheBase() {
        var shortest = ReconnectBackoff()
        var middle = ReconnectBackoff()

        let shortestDelays = (0..<6).map { _ in shortest.nextDelay(randomFraction: 0) }
        let middleDelays = (0..<6).map { _ in middle.nextDelay(randomFraction: 0.5) }

        XCTAssertEqual(shortestDelays, [0.5, 1, 2, 4, 8, 15])
        XCTAssertEqual(middleDelays, [0.75, 1.5, 3, 6, 12, 22.5])
    }

    func testResetStartsAgainAtOneSecond() {
        var backoff = ReconnectBackoff()
        _ = backoff.nextDelay(randomFraction: 1)
        _ = backoff.nextDelay(randomFraction: 1)

        backoff.reset()

        XCTAssertEqual(backoff.nextDelay(randomFraction: 1), 1)
    }
}
