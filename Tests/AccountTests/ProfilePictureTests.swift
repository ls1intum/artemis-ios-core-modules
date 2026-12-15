import Common
import RswiftResources
import SharedModels
import UIKit
import XCTest
@testable import Account

/// A profile picture is the middle square of a picked photo, as a JPEG that the server accepts.
@MainActor
final class ProfilePictureTests: XCTestCase {
    private final class ServiceFake: ProfilePictureService, @unchecked Sendable {
        // The fake is only used from the main actor in these tests.
        var uploads = [Data]()
        var deletions = 0
        var result: DataState<Account> = .done(response: .mock)

        func uploadProfilePicture(jpegData: Data) async -> DataState<Account> {
            uploads.append(jpegData)
            return result
        }

        func deleteProfilePicture() async -> DataState<Account> {
            deletions += 1
            return result
        }
    }

    private func pngData(width: CGFloat, height: CGFloat) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        return image.pngData() ?? Data()
    }

    private func size(of jpeg: Data) -> CGSize? {
        UIImage(data: jpeg)?.size
    }

    // MARK: Image

    func testPictureIsTheMiddleSquareOfAWidePhoto() throws {
        let jpeg = try XCTUnwrap(ProfilePictureImage.jpegData(from: pngData(width: 2000, height: 1000)))

        XCTAssertEqual(size(of: jpeg), CGSize(width: 512, height: 512))
    }

    func testPictureIsTheMiddleSquareOfATallPhoto() throws {
        let jpeg = try XCTUnwrap(ProfilePictureImage.jpegData(from: pngData(width: 300, height: 900)))

        XCTAssertEqual(size(of: jpeg), CGSize(width: 300, height: 300))
    }

    func testSmallPhotoIsNotScaledUp() throws {
        let jpeg = try XCTUnwrap(ProfilePictureImage.jpegData(from: pngData(width: 100, height: 80)))

        XCTAssertEqual(size(of: jpeg), CGSize(width: 80, height: 80))
    }

    func testPictureIsNotLargerThanTheServerAccepts() throws {
        let jpeg = try XCTUnwrap(ProfilePictureImage.jpegData(from: pngData(width: 4000, height: 3000)))

        XCTAssertLessThanOrEqual(jpeg.count, ProfilePictureImage.maximumBytes)
    }

    func testPictureIsShrunkUntilItFitsTheLimit() throws {
        let noisy = noisyPNG(side: 1024)
        let limit = 20_000

        let jpeg = try XCTUnwrap(ProfilePictureImage.jpegData(from: noisy, maximumBytes: limit))

        XCTAssertLessThanOrEqual(jpeg.count, limit)
        XCTAssertLessThan(try XCTUnwrap(size(of: jpeg)).width, 512)
    }

    func testDataThatIsNoImageGivesNoPicture() {
        XCTAssertNil(ProfilePictureImage.jpegData(from: Data("not an image".utf8)))
    }

    private func noisyPNG(side: CGFloat) -> Data {
        var generator = SystemRandomNumberGenerator()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            for x in stride(from: 0, to: Int(side), by: 4) {
                for y in stride(from: 0, to: Int(side), by: 4) {
                    UIColor(red: .random(in: 0...1, using: &generator), green: .random(in: 0...1, using: &generator),
                            blue: .random(in: 0...1, using: &generator), alpha: 1).setFill()
                    context.fill(CGRect(x: x, y: y, width: 4, height: 4))
                }
            }
        }
        return image.pngData() ?? Data()
    }

    // MARK: View model

    func testUploadSendsAJPEGAndKeepsTheRefreshedAccount() async {
        let service = ServiceFake()
        let viewModel = ProfilePictureViewModel(account: .mock, service: service)

        await viewModel.upload(imageData: pngData(width: 200, height: 200))

        XCTAssertEqual(service.uploads.count, 1)
        XCTAssertEqual(viewModel.state, .idle)
        XCTAssertEqual(viewModel.account.id, Account.mock.id)
    }

    func testPhotoThatIsNoImageIsNotUploaded() async {
        let service = ServiceFake()
        let viewModel = ProfilePictureViewModel(account: .mock, service: service)

        await viewModel.upload(imageData: Data("nope".utf8))

        XCTAssertEqual(service.uploads.count, 0)
        XCTAssertEqual(viewModel.state, .failed(UserFacingError(title: R.string.localizable.profilePictureUnusable())))
    }

    func testFailedUploadShowsTheErrorOfTheServer() async {
        let service = ServiceFake()
        service.result = .failure(error: UserFacingError(title: "Too big"))
        let viewModel = ProfilePictureViewModel(account: .mock, service: service)

        await viewModel.upload(imageData: pngData(width: 200, height: 200))

        XCTAssertEqual(viewModel.state, .failed(UserFacingError(title: "Too big")))
    }

    func testErrorCanBeDismissed() async {
        let service = ServiceFake()
        service.result = .failure(error: UserFacingError(title: "Too big"))
        let viewModel = ProfilePictureViewModel(account: .mock, service: service)
        await viewModel.deletePicture()

        viewModel.dismissError()

        XCTAssertEqual(viewModel.state, .idle)
    }

    func testDeleteAsksTheServerOnce() async {
        let service = ServiceFake()
        let viewModel = ProfilePictureViewModel(account: .mock, service: service)

        await viewModel.deletePicture()

        XCTAssertEqual(service.deletions, 1)
        XCTAssertEqual(viewModel.state, .idle)
    }
}
