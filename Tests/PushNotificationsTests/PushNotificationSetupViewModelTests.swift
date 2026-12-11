import Common
import Observation
import UserStore
import XCTest
@testable import PushNotifications

/// The setup screen shows the error that the registration stores in the user session.
@MainActor
final class PushNotificationSetupViewModelTests: XCTestCase {
    override func tearDown() async throws {
        UserSessionFactory.shared.notificationSetupError = nil
    }

    func testErrorOfTheUserSessionIsShownAndCleared() async {
        let model = PushNotificationSetupViewModel()
        model.isLoading = true

        UserSessionFactory.shared.notificationSetupError = UserFacingError(title: "Registration failed")
        await wait(until: { model.showError })

        XCTAssertEqual(model.error?.title, "Registration failed")
        XCTAssertFalse(model.isLoading)

        UserSessionFactory.shared.notificationSetupError = nil
        await wait(until: { !model.showError })

        XCTAssertNil(model.error)
    }

    /// Returns when `condition` holds, which is checked again whenever an observed value that it reads changes.
    private func wait(until condition: @escaping @MainActor @Sendable () -> Bool) async {
        let reached = expectation(description: "condition holds")
        let watcher = Task {
            for await holds in Observations({ condition() }) where holds {
                reached.fulfill()
                return
            }
        }
        await fulfillment(of: [reached], timeout: 5)
        watcher.cancel()
    }
}
