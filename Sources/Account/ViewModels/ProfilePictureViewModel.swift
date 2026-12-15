import Common
import Foundation
import Observation
import RswiftResources
import SharedModels

/// Changing and removing the profile picture of the signed-in user.
@MainActor
@Observable
final class ProfilePictureViewModel {
    enum State: Equatable {
        case idle
        case saving
        case failed(UserFacingError)
    }

    private(set) var account: Account
    private(set) var state = State.idle

    private let service: ProfilePictureService

    init(account: Account, service: ProfilePictureService = ProfilePictureServiceFactory.shared) {
        self.account = account
        self.service = service
    }

    var hasPicture: Bool {
        account.imagePath != nil
    }

    var isSaving: Bool {
        state == .saving
    }

    /// Makes a square profile picture of the picked image and uploads it.
    func upload(imageData: Data) async {
        guard !isSaving else {
            return
        }
        guard let jpegData = ProfilePictureImage.jpegData(from: imageData) else {
            state = .failed(UserFacingError(title: R.string.localizable.profilePictureUnusable()))
            return
        }
        state = .saving
        apply(await service.uploadProfilePicture(jpegData: jpegData))
    }

    func deletePicture() async {
        guard !isSaving else {
            return
        }
        state = .saving
        apply(await service.deleteProfilePicture())
    }

    func failedToLoadImage() {
        state = .failed(UserFacingError(title: R.string.localizable.profilePictureUnusable()))
    }

    func dismissError() {
        if case .failed = state {
            state = .idle
        }
    }

    private func apply(_ result: DataState<Account>) {
        switch result {
        case let .done(response: refreshed):
            account = refreshed
            state = .idle
        case let .failure(error: error):
            state = .failed(error)
        case .loading:
            state = .idle
        }
    }
}
