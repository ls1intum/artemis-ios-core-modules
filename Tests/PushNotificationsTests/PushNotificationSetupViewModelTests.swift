import Common
import Observation
import XCTest
@testable import PushNotifications
@testable import UserStore

/// The setup screen shows the error that the registration stores in the user session.
@MainActor
final class PushNotificationSetupViewModelTests: XCTestCase {
    private struct RequestFailure: Error {}

    private var originalKeychain: KeychainHelper!

    override func setUp() async throws {
        try await super.setUp()
        originalKeychain = KeychainHelper.shared
        KeychainHelper.shared = InMemoryKeychainHelper()
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)
    }

    override func tearDown() async throws {
        UserSessionFactory.shared.notificationSetupError = nil
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        KeychainHelper.shared = originalKeychain
        try await super.tearDown()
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

    func testDeniedPermissionShowsAnErrorAndEndsLoading() async {
        let model = PushNotificationSetupViewModel(requestAuthorization: { false },
                                                   registerForRemoteNotifications: { XCTFail("Must not register without permission") })
        model.isLoading = true

        await model.register()
        await wait(until: { model.showError })

        XCTAssertEqual(model.error?.title, String(localized: .notificationSetupDenied))
        XCTAssertFalse(model.isLoading)
    }

    func testFailedPermissionRequestShowsAnErrorAndEndsLoading() async {
        let model = PushNotificationSetupViewModel(requestAuthorization: { throw RequestFailure() },
                                                   registerForRemoteNotifications: { XCTFail("Must not register without permission") })
        model.isLoading = true

        await model.register()
        await wait(until: { model.showError })

        XCTAssertEqual(model.error?.title, String(localized: .notificationSetupFailed))
        XCTAssertFalse(model.isLoading)
    }

    func testGrantedPermissionRegistersAndKeepsLoading() async {
        var registrations = 0
        let model = PushNotificationSetupViewModel(requestAuthorization: { true },
                                                   registerForRemoteNotifications: { registrations += 1 })
        model.isLoading = true

        await model.register()

        XCTAssertEqual(registrations, 1)
        XCTAssertTrue(model.isLoading, "The device token is still to come")
        XCTAssertNil(UserSessionFactory.shared.notificationSetupError)
    }

    func testDismissedErrorIsNotShownByTheNextSetupScreen() async {
        let model = PushNotificationSetupViewModel(requestAuthorization: { false }, registerForRemoteNotifications: {})
        await model.register()
        await wait(until: { model.showError })

        model.dismissError()

        XCTAssertFalse(model.showError)
        XCTAssertFalse(PushNotificationSetupViewModel().showError)
    }

    func testSkippingForgetsTheError() async {
        let model = PushNotificationSetupViewModel(requestAuthorization: { false }, registerForRemoteNotifications: {})
        await model.register()

        model.skip()

        XCTAssertFalse(PushNotificationSetupViewModel().showError)
    }

    func testDenialAfterTheSessionEndedDoesNotReachTheNextLogin() async {
        let model = PushNotificationSetupViewModel(requestAuthorization: {
            UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
            UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)
            return false
        }, registerForRemoteNotifications: {})

        await model.register()

        XCTAssertNil(UserSessionFactory.shared.notificationSetupError)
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
