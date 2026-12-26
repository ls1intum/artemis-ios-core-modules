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
        UserSessionFactory.shared.notificationDeviceConfigurations = []
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)
    }

    override func tearDown() async throws {
        UserSessionFactory.shared.notificationSetupError = nil
        UserSessionFactory.shared.notificationDeviceConfigurations = []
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

    func testUnansweredRegistrationShowsAnErrorAndEndsLoading() async {
        let model = PushNotificationSetupViewModel(requestAuthorization: { true },
                                                   registerForRemoteNotifications: {},
                                                   waitForTimeout: {})
        model.isLoading = true

        await model.register()
        await wait(until: { model.showError })

        XCTAssertEqual(model.error?.title, String(localized: .notificationSetupTimedOut))
        XCTAssertFalse(model.isLoading, "Register and Skip must be usable again")
    }

    func testTimeoutAfterTheSessionEndedDoesNotReachTheNextLogin() async {
        let model = PushNotificationSetupViewModel(requestAuthorization: { true }, registerForRemoteNotifications: {}, waitForTimeout: {
            await MainActor.run {
                UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
                UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)
            }
        })
        model.isLoading = true

        await model.register()
        await wait(until: { !model.isLoading })

        XCTAssertNil(UserSessionFactory.shared.notificationSetupError)
    }

    func testTimeoutAfterTheDeviceWasRegisteredShowsNoError() async {
        let model = PushNotificationSetupViewModel(requestAuthorization: { true }, registerForRemoteNotifications: {
            UserSessionFactory.shared.saveNotificationDeviceConfiguration(token: "token", encryptionKey: "key", skippedNotifications: false)
        }, waitForTimeout: {})
        model.isLoading = true

        await model.register()
        await wait(until: { !model.isLoading })

        XCTAssertNil(UserSessionFactory.shared.notificationSetupError)
    }

    func testRepeatedRegistrationReplacesTheEarlierTimeout() async throws {
        let first = AsyncStream<Void>.makeStream()
        let second = AsyncStream<Void>.makeStream()
        var timeouts = [second.stream, first.stream]
        let model = PushNotificationSetupViewModel(requestAuthorization: { true }, registerForRemoteNotifications: {}, waitForTimeout: {
            for await _ in timeouts.removeLast() {}
        })
        model.isLoading = true
        await model.register()
        let firstTimeout = try XCTUnwrap(model.registrationTimeout)
        await model.register()

        first.continuation.finish()
        await firstTimeout.value
        XCTAssertTrue(model.isLoading, "The second registration still has time")

        second.continuation.finish()
        await wait(until: { model.showError })
        XCTAssertFalse(model.isLoading)
    }

    func testTimeoutDoesNotReplaceTheErrorOfTheRegistration() async {
        let timeout = AsyncStream<Void>.makeStream()
        let model = PushNotificationSetupViewModel(requestAuthorization: { true }, registerForRemoteNotifications: {}, waitForTimeout: {
            for await _ in timeout.stream {}
        })
        await model.register()
        UserSessionFactory.shared.notificationSetupError = UserFacingError(title: "Registration failed")
        await wait(until: { model.showError })

        timeout.continuation.finish()
        await model.registrationTimeout?.value

        XCTAssertEqual(UserSessionFactory.shared.notificationSetupError?.title, "Registration failed")
    }

    func testSkippingWithdrawsOnlyAnUnansweredRegistration() async {
        var withdrawals = 0
        let model = PushNotificationSetupViewModel(requestAuthorization: { true },
                                                   registerForRemoteNotifications: {},
                                                   unregisterForRemoteNotifications: { withdrawals += 1 },
                                                   waitForTimeout: {})
        model.skip()
        XCTAssertEqual(withdrawals, 0)

        await model.register()
        await wait(until: { model.showError })
        model.skip()

        XCTAssertEqual(withdrawals, 1)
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
