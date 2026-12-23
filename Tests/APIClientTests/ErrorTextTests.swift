import Common
import Foundation
import XCTest
@testable import APIClient

/// Errors reach the user as `localizedDescription` or as a `UserFacingError`. Neither may contain technical text.
final class ErrorTextTests: XCTestCase {
    private struct Cause: Error {}

    private let errors: [APIClientError] = [
        .httpURLResponseError(statusCode: .internalServerError, artemisError: "error.internalServerError"),
        .httpURLResponseError(statusCode: nil, artemisError: nil),
        .networkError(error: URLError(.notConnectedToInternet)),
        .decodingError(error: Cause(), statusCode: 200),
        .encodingError(error: Cause()),
        .imageCompressionFailed,
        .invalidURL,
        .notHTTPResponse,
        .wrongParameters,
        .sessionEnded
    ]

    func testNoErrorShowsTechnicalText() {
        for error in errors {
            let shown = UserFacingError(error: error)
            for text in [error.localizedDescription, shown.title, shown.message ?? ""] {
                XCTAssertFalse(text.isEmpty, "\(error)")
                XCTAssertNil(text.firstMatch(of: #/APIClient|Status Code|HTTP|error\.|Error/#), text)
            }
        }
    }

    func testTheTextFitsTheCause() {
        XCTAssertEqual(APIClientError.httpURLResponseError(statusCode: .forbidden, artemisError: nil).localizedDescription,
                       "You are not allowed to do this.")
        XCTAssertEqual(APIClientError.networkError(error: URLError(.timedOut)).localizedDescription,
                       "The server could not be reached. Check your internet connection and try again.")
    }

    /// A sign-in with a passkey that the server does not know has no session that could have ended.
    func testRejectedSignInDoesNotClaimThatASessionEnded() {
        XCTAssertEqual(APIClientError.httpURLResponseError(statusCode: .unauthorized, artemisError: nil).localizedDescription,
                       "Your sign-in was not accepted. Please sign in again.")
    }

    func testMaintenanceIsAProblemOfTheServer() {
        for status in [500, 502, 503, 504] {
            XCTAssertEqual(APIClientError.httpURLResponseError(statusCode: HTTPStatusCode(rawValue: status), artemisError: nil).localizedDescription,
                           "The server has a problem right now. Please try again later.")
        }
    }

    func testCancelledRequestDoesNotBlameTheConnection() {
        let shown = UserFacingError(error: APIClientError.networkError(error: URLError(.cancelled)))

        XCTAssertEqual(shown.title, "Something went wrong")
        XCTAssertEqual(shown.message, "Your request could not be completed. Please try again.")
    }

    func testAnOwnMessageIsKept() {
        XCTAssertEqual(APIClientError.other(message: "Choose a file first.").localizedDescription, "Choose a file first.")
    }

    func testAServerErrorShowsItsTextWithoutTranslationKeys() {
        var error = UserFacingError(title: "Conflict")
        error.message = "error.http.409"
        error.detail = "The name is already in use."

        XCTAssertEqual(APIClientError.jhipsterError(error: error).localizedDescription, "Conflict\nThe name is already in use.")
        XCTAssertNil(error.readableMessage)
        error.detail = nil
        XCTAssertEqual(error.description, "Conflict")
    }

    func testAReadableServerMessageIsKept() {
        var error = UserFacingError(title: "Not allowed")
        error.message = "You cannot enroll"

        XCTAssertEqual(error.localizedDescription, "Not allowed\nYou cannot enroll")
        XCTAssertEqual(error.readableMessage, "You cannot enroll")
    }
}
