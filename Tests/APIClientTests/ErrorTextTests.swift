import Common
import XCTest
@testable import APIClient

/// A symbol that does not find its table or bundle would return the key instead of the text.
final class ErrorTextTests: XCTestCase {
    func testErrorTextsComeFromTheCatalogsAndKeepServerTextAndStatus() throws {
        let error = UserFacingError(error: .httpURLResponseError(statusCode: .notFound, artemisError: "Gone away"))
        let message = try XCTUnwrap(error.message)
        let description = try XCTUnwrap(error.errorDescription)

        XCTAssertNotEqual(error.title, "httpResponseError")
        XCTAssertTrue(message.hasPrefix("Gone away ("), message)
        XCTAssertTrue(message.contains("404"), message)
        XCTAssertTrue(description.hasPrefix(error.title + "\n"), description)
        XCTAssertTrue(description.hasSuffix(": " + message), description)
    }
}
