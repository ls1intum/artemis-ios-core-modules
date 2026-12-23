import Common
import Foundation
import XCTest
@testable import Account

/// The passkey settings tell the user when the server refuses to delete or to register a passkey.
@MainActor
final class PasskeySettingsViewModelTests: XCTestCase {
    private struct RequestFailure: Error {}

    private struct FailingPasskeyService: PasskeyService {
        static let passkey = Passkey(credentialId: "id", label: "Phone", created: Date(timeIntervalSince1970: 0), lastUsed: Date(timeIntervalSince1970: 0))

        func getPasskeys() async -> DataState<[Passkey]> {
            .done(response: [Self.passkey])
        }

        func getPasskeyRegistrationChallenge() async -> Result<PasskeyRegistrationChallenge, UserFacingError> {
            .failure(UserFacingError(title: "Refused"))
        }

        func registerPasskey(credential: PasskeyCredential) async -> NetworkResponse {
            .failure(error: RequestFailure())
        }

        func deletePasskey(_ passkey: Passkey) async -> NetworkResponse {
            .failure(error: RequestFailure())
        }
    }

    func testFailedDeletionKeepsThePasskeyAndShowsAnError() async {
        let model = PasskeySettingsViewModel(service: FailingPasskeyService())
        await model.loadPasskeys()

        await model.deletePasskey(FailingPasskeyService.passkey)

        XCTAssertTrue(model.showError)
        XCTAssertEqual(model.error?.title, String(localized: .passkeyDeletionFailed))
        XCTAssertEqual(model.passkeys.value?.map(\.credentialId), ["id"])
        XCTAssertFalse(model.isLoading)
    }

    func testFailedRegistrationShowsAnError() async {
        let model = PasskeySettingsViewModel(service: FailingPasskeyService())

        await model.register(PasskeyCredential(id: "id",
                                               rawId: "id",
                                               response: CredentialResponse(attestationObject: "", clientDataJSON: "")))

        XCTAssertTrue(model.showError)
        XCTAssertEqual(model.error?.title, String(localized: .passkeyRegistrationFailed))
    }

    func testTheSameErrorIsShownAgainAfterItWasDismissed() async {
        let model = PasskeySettingsViewModel(service: FailingPasskeyService())
        await model.deletePasskey(FailingPasskeyService.passkey)
        model.showError = false

        await model.deletePasskey(FailingPasskeyService.passkey)

        XCTAssertTrue(model.showError)
    }
}
