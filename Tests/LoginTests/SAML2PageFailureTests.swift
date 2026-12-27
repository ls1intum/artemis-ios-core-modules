import XCTest
@testable import Login

/// The sign-in sheet reports a page that Artemis could not open, but nothing that an identity provider answers.
final class SAML2PageFailureTests: XCTestCase {
    private let baseURL = URL(string: "https://artemis.example.org/")

    private func isFailure(_ statusCode: Int, _ response: String, page: String) -> Bool {
        SAML2PageFailure.isFailure(statusCode: statusCode, responseURL: URL(string: response), pageURL: URL(string: page), baseURL: baseURL)
    }

    func testMissingPageOfArtemisIsAFailure() {
        let page = "https://artemis.example.org/saml2/authenticate"
        XCTAssertTrue(isFailure(404, page, page: page))
        XCTAssertTrue(isFailure(500, page, page: page))
        XCTAssertFalse(isFailure(200, page, page: page))
    }

    func testAnswerOfTheIdentityProviderIsNoFailure() {
        let page = "https://idp.example.org/login"
        XCTAssertFalse(isFailure(401, page, page: page))
    }

    func testMissingPartOfAPageIsNoFailure() {
        XCTAssertFalse(isFailure(404, "https://artemis.example.org/logo.png", page: "https://artemis.example.org/saml2/authenticate"))
    }
}
