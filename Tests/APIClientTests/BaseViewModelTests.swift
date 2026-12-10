import Observation
import os
import XCTest
@testable import Common

@MainActor
@Observable
private final class ExampleViewModel: BaseViewModel {
    var title = ""
}

@MainActor
final class BaseViewModelTests: XCTestCase {
    func testPresentingAnErrorShowsIt() {
        let viewModel = ExampleViewModel()

        viewModel.presentError(userFacingError: UserFacingError(title: "Failed"))

        XCTAssertEqual(viewModel.error?.title, "Failed")
        XCTAssertTrue(viewModel.showError)
    }

    func testDismissingTheAlertKeepsTheErrorUntilTheNextOne() {
        let viewModel = ExampleViewModel()
        viewModel.presentError(userFacingError: UserFacingError(title: "Failed"))

        viewModel.showError = false

        XCTAssertFalse(viewModel.showError)
        XCTAssertEqual(viewModel.error?.title, "Failed")
    }

    func testViewsAreToldAboutChangesOfTheBaseAndTheSubclass() {
        let viewModel = ExampleViewModel()
        let changes = OSAllocatedUnfairLock(initialState: 0)

        func track(_ read: @escaping () -> Void) {
            withObservationTracking(read) { changes.withLock { $0 += 1 } }
        }
        track { _ = viewModel.isLoading }
        track { _ = viewModel.showError }
        track { _ = viewModel.title }

        viewModel.isLoading = true
        viewModel.presentError(userFacingError: UserFacingError(title: "Failed"))
        viewModel.title = "Changed"

        XCTAssertEqual(changes.withLock { $0 }, 3)
    }
}
