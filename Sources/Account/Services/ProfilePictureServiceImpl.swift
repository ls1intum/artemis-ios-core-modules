import APIClient
import Common
import Foundation
import SharedModels
import SharedServices

struct ProfilePictureServiceImpl: ProfilePictureService {
    private let client = APIClient()

    struct DeleteProfilePictureRequest: APIRequest {
        typealias Response = RawResponse

        var method: HTTPMethod { .delete }

        var resourceName: String {
            "api/account/profile-picture"
        }
    }

    func uploadProfilePicture(jpegData: Data) async -> DataState<Account> {
        var request = MultipartFormDataRequest(path: "api/account/profile-picture", method: .put)
        request.addDataField(named: "file", filename: "profile-picture.jpg", data: jpegData, mimeType: "image/jpeg")
        // SharedModels has a type of its own named Result.
        let result: Swift.Result<(RawResponse, Int), APIClientError> = await client.sendRequest(request)
        switch result {
        case .success:
            return await refreshedAccount()
        case let .failure(error):
            return .failure(error: UserFacingError(error: error))
        }
    }

    func deleteProfilePicture() async -> DataState<Account> {
        let result = await client.sendRequest(DeleteProfilePictureRequest())
        switch result {
        case .success:
            return await refreshedAccount()
        case let .failure(error):
            return .failure(error: UserFacingError(error: error))
        }
    }

    /// The picture is part of the account that the app keeps, so the account is loaded again after a change.
    private func refreshedAccount() async -> DataState<Account> {
        await AccountServiceFactory.shared.getAccount()
    }
}
