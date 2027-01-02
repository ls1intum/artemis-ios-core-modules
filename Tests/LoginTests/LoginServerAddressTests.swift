import UserStore
import XCTest
@testable import Login

/// The login screen names the server that receives the credentials on a line of its own.
@MainActor
final class LoginServerAddressTests: XCTestCase {
    private func model(_ institution: InstitutionIdentifier) -> LoginViewModel {
        let model = LoginViewModel()
        model.institution = institution
        return model
    }

    func testAddressIsTheHostWithoutSchemeAndPath() {
        XCTAssertEqual(model(.custom(URL(string: "https://artemis.example.org/path"))).serverAddress, "artemis.example.org")
    }

    func testAddressKeepsThePort() {
        XCTAssertEqual(model(.custom(URL(string: "http://localhost:8080"))).serverAddress, "localhost:8080")
    }

    func testThereIsNoAddressWithoutAURL() {
        XCTAssertNil(model(.custom(nil)).serverAddress)
    }

    func testSentenceDoesNotContainTheAddressOfACustomInstance() {
        let prompt = String(localized: model(.custom(URL(string: "https://artemis.example.org"))).usernamePrompt)

        XCTAssertFalse(prompt.contains("artemis.example.org"), prompt)
    }

    func testSentenceNamesAKnownUniversity() {
        XCTAssertTrue(String(localized: model(.tum).usernamePrompt).contains(InstitutionIdentifier.tum.shortName))
    }
}
