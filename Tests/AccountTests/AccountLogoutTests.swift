import Common
import Foundation
import SharedModels
import UserNotifications
import XCTest
@testable import Account
@testable import APIClient
@testable import UserStore

/// Signing out ends the session on the server first, so that its token stops working there, and then on the device.
/// The server logout is best effort: a slow or failing server must never keep the user signed in.
@MainActor
final class AccountLogoutTests: XCTestCase {

    private final class Recorder: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [String] = []

        var entries: [String] { lock.withLock { values } }

        func append(_ entry: String) {
            lock.withLock { values.append(entry) }
        }
    }

    private final class NotificationCenterSpy: PendingNotificationRemoving, @unchecked Sendable {
        func removeAllPendingNotificationRequests() {}
    }

    private var originalKeychain: KeychainHelper!

    override func setUp() async throws {
        try await super.setUp()
        originalKeychain = KeychainHelper.shared
        KeychainHelper.shared = InMemoryKeychainHelper()
        APIClient.notificationCenter = { NotificationCenterSpy() }
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)
        UserSessionFactory.shared.saveToken("token-a")
    }

    override func tearDown() async throws {
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        KeychainHelper.shared = originalKeychain
        APIClient.notificationCenter = { UNUserNotificationCenter.current() }
        try await super.tearDown()
    }

    private func makeViewModel(timeLimit: Duration = .seconds(4),
                               endServerSession: @escaping @Sendable () async -> Void) -> AccountNavigationBarMenuViewModel {
        AccountNavigationBarMenuViewModel(cachedAccount: { .mock },
                                          signOutService: SignOutService(endServerSession: endServerSession,
                                                                         serverLogoutTimeLimit: timeLimit))
    }

    /// Waits until the view model has finished the sign-out, which it runs in a task of its own, without a fixed delay.
    /// The session ends slightly earlier than `isLoading`, so waiting for the session is not enough.
    private func waitForSignOut(of viewModel: AccountNavigationBarMenuViewModel) async {
        for _ in 0..<500 where viewModel.isLoading {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    func testServerLogoutRunsBeforeTheLocalSignOut() async {
        let recorder = Recorder()
        let viewModel = makeViewModel {
            recorder.append("server logout, logged in: \(UserSessionFactory.shared.isLoggedIn), token: \(UserSessionFactory.shared.getToken() ?? "none")")
        }

        viewModel.logout()
        await waitForSignOut(of: viewModel)

        XCTAssertEqual(recorder.entries, ["server logout, logged in: true, token: token-a"])
        XCTAssertNil(UserSessionFactory.shared.sessionID)
        XCTAssertNil(UserSessionFactory.shared.getToken())
    }

    func testLogoutDoesNotSignOutALoginThatBeganBeforeItRan() async {
        let viewModel = makeViewModel {}

        viewModel.logout()
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)
        let nextSession = UserSessionFactory.shared.sessionID
        await waitForSignOut(of: viewModel)

        XCTAssertFalse(viewModel.isLoading)
        XCTAssertNotNil(nextSession)
        XCTAssertEqual(UserSessionFactory.shared.sessionID, nextSession, "Only the login of the tap is signed out")
    }

    func testSlowServerLogoutDoesNotKeepTheUserSignedIn() async {
        let recorder = Recorder()
        let viewModel = makeViewModel(timeLimit: .milliseconds(50)) {
            recorder.append("started")
            try? await Task.sleep(for: .seconds(60))
        }

        viewModel.logout()
        await waitForSignOut(of: viewModel)

        XCTAssertEqual(recorder.entries, ["started"])
        XCTAssertNil(UserSessionFactory.shared.sessionID, "The sign-out must not wait for the server")
        XCTAssertNil(UserSessionFactory.shared.getToken())
        XCTAssertFalse(viewModel.isLoading)
    }
}
