import Common
import ProfileInfo
import XCTest
@testable import Login

/// The login screen links to the external user management of an instance. Without a name for it, the link to it was lost.
@MainActor
final class LoginProfileInfoTests: XCTestCase {
    private func profileInfo(externalUserManagement: String) throws -> ProfileInfo {
        let json = """
        {"contact": "support@example.org", "build": {"name": "Artemis", "version": "1.0.0"},
         "features": [], "registrationEnabled": false, "needsToAcceptTerms": false, "accountName": "Example",
         "useExternal": true, "activeProfiles": []\(externalUserManagement)}
        """
        return try JSONDecoder().decode(ProfileInfo.self, from: Data(json.utf8))
    }

    func testLinkToTheExternalUserManagementSurvivesAMissingName() throws {
        let model = LoginViewModel()

        model.handleProfileInfoReceived(profileInfo: try profileInfo(externalUserManagement: #", "externalUserManagementURL": "https://users.example.org""#))

        XCTAssertEqual(model.externalUserManagementUrl.value?.absoluteString, "https://users.example.org")
        XCTAssertNil(model.externalUserManagementName.value)
    }

    func testNameAndLinkOfTheExternalUserManagementAreShown() throws {
        let model = LoginViewModel()

        model.handleProfileInfoReceived(profileInfo: try profileInfo(
            externalUserManagement: #", "externalUserManagementURL": "https://users.example.org", "externalUserManagementName": "Users""#))

        XCTAssertEqual(model.externalUserManagementUrl.value?.absoluteString, "https://users.example.org")
        XCTAssertEqual(model.externalUserManagementName.value, "Users")
    }
}
