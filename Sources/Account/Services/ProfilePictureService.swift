import Common
import Foundation
import SharedModels

protocol ProfilePictureService: Sendable {
    /**
     * Perform a request to the server to replace the profile picture of the signed-in user by a JPEG image.
     * Answers the refreshed account.
     */
    func uploadProfilePicture(jpegData: Data) async -> DataState<Account>

    /**
     * Perform a request to the server to remove the profile picture of the signed-in user.
     * Answers the refreshed account.
     */
    func deleteProfilePicture() async -> DataState<Account>
}

enum ProfilePictureServiceFactory {
    static let shared: ProfilePictureService = ProfilePictureServiceImpl()
}
