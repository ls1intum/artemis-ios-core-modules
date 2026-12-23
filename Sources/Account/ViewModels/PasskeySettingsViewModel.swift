//
//  PasskeySettingsViewModel.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 02.05.25.
//

import AuthenticationServices
import Common
import os
import SwiftUI

@MainActor
@Observable
class PasskeySettingsViewModel: NSObject, ASAuthorizationControllerDelegate {
    private let service: PasskeyService

    var passkeys: DataState<[Passkey]> = .loading

    var error: UserFacingError? {
        didSet {
            showError = error != nil
        }
    }
    var showError = false
    var isLoading = false

    init(service: PasskeyService = PasskeyServiceFactory.shared) {
        self.service = service
    }

    func loadPasskeys() async {
        passkeys = await service.getPasskeys()
    }

    /// Initiates a request to iOS to generate a new passkey
    func registerPasskey(controller: AuthorizationController) async {
        isLoading = true
        defer {
            isLoading = false
        }

        do {
            let result = try await controller.performRequest(passkeyRegistrationRequest())
            switch result {
            case .passkeyRegistration(let registration):
                Logger.authorization.log("Passkey registration succeeded: \(registration)")
                await handlePasskeyRegistration(registration)
            default:
                break
            }
        } catch let error as ASAuthorizationError where error.code == .canceled {
            // The user cancelled the registration.
            Logger.authorization.log("The user cancelled passkey registration.")
        } catch {
            // Some other error occurred while handling the registration.
            Logger.authorization.error("""
            Passkey registration handling failed. \
            Caught an error during passkey registration: \(error.localizedDescription).
            """)
            self.error = .init(title: String(localized: .passkeyRegistrationFailed))
        }
    }

    /// Fetches required data (challenge, user info) from the server to create passkey from
    private func passkeyRegistrationRequest() async throws -> ASAuthorizationRequest {
        let challenge = await service.getPasskeyRegistrationChallenge()
        switch challenge {
        case .success(let data):
            return ASAuthorizationPlatformPublicKeyCredentialProvider(relyingPartyIdentifier: data.rp.id)
                .createCredentialRegistrationRequest(challenge: data.challengeData,
                                                     name: data.user.name,
                                                     userID: Data(data.user.id.utf8))
        case .failure(let error):
            throw error
        }
    }

    /// Registers the generated passkey on the server by sending signed challenge
    private func handlePasskeyRegistration(_ registration: ASAuthorizationPlatformPublicKeyCredentialRegistration) async {
        let credentialId = registration.credentialID.base64URLEncodedString()
        let attestationObject = registration.rawAttestationObject?.base64URLEncodedString() ?? ""
        let clientDataJSON = registration.rawClientDataJSON.base64URLEncodedString()

        let credResponse = CredentialResponse(attestationObject: attestationObject,
                                              clientDataJSON: clientDataJSON)
        let credential = PasskeyCredential(id: credentialId,
                                           rawId: credentialId,
                                           response: credResponse)

        await register(credential)
    }

    func register(_ credential: PasskeyCredential) async {
        let response = await service.registerPasskey(credential: credential)
        switch response {
        case .failure(let error):
            Logger.authorization.error("The server did not accept the passkey: \(String(describing: error), privacy: .public)")
            self.error = .init(title: String(localized: .passkeyRegistrationFailed))
        default:
            await loadPasskeys()
        }
    }

    func deletePasskey(_ passkey: Passkey) async {
        isLoading = true
        defer {
            isLoading = false
        }
        let result = await service.deletePasskey(passkey)
        switch result {
        case .failure(let error):
            Logger.authorization.error("The passkey could not be deleted: \(String(describing: error), privacy: .public)")
            self.error = .init(title: String(localized: .passkeyDeletionFailed))
        default:
            withAnimation {
                passkeys.value = passkeys.value?.filter {
                    $0.credentialId != passkey.credentialId
                }
            }
        }
    }
}
