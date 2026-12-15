import Common
import XCTest

/// `Date.iso8601` is what the requests send, so it has to stay the string the old shared `ISO8601DateFormatter` produced.
///
/// The dates use fractions that a `Double` represents exactly. For others the format style truncates the milliseconds where the
/// formatter rounded them, which is a difference of one millisecond at most.
final class DateFormattingTests: XCTestCase {
    private func reference(_ date: Date) -> String {
        ISO8601DateFormatter([.withInternetDateTime, .withFractionalSeconds]).string(from: date)
    }

    func testMatchesTheFormatterWithFractionalSeconds() {
        let date = Date(timeIntervalSince1970: 1_767_225_600.125)
        XCTAssertEqual(date.iso8601, reference(date))
        XCTAssertEqual(date.iso8601, "2026-01-01T00:00:00.125Z")
    }

    func testMatchesTheFormatterAroundTheEpochAndForWholeSeconds() {
        for seconds in [0, 0.5, 86_399, 1_700_000_000.75] as [TimeInterval] {
            let date = Date(timeIntervalSince1970: seconds)
            XCTAssertEqual(date.iso8601, reference(date), "\(seconds)")
        }
    }
}
