import Common
import Observation
import XCTest
@testable import Login
@testable import UserStore

/// The login form follows the user session. An expired login is shown until the user acknowledges it.
@MainActor
final class LoginViewModelSessionTests: XCTestCase {
    private var originalKeychain: KeychainHelper!

    override func setUp() async throws {
        try await super.setUp()
        originalKeychain = KeychainHelper.shared
        KeychainHelper.shared = InMemoryKeychainHelper()
    }

    override func tearDown() async throws {
        UserSessionFactory.shared.setTokenExpired(expired: false)
        UserSessionFactory.shared.saveUsername(username: nil)
        UserSessionFactory.shared.savePassword(password: nil)
        KeychainHelper.shared = originalKeychain
        try await super.tearDown()
    }

    func testUserSessionReportsChangesWithObservation() {
        let session = UserSessionFactory.shared
        let changed = expectation(description: "token expiry change is reported")
        withObservationTracking {
            _ = session.tokenExpired
        } onChange: {
            changed.fulfill()
        }

        session.setTokenExpired(expired: true)

        wait(for: [changed], timeout: 5)
    }

    func testExpiredLoginIsShownAndCanBeAcknowledged() async {
        let model = LoginViewModel()
        XCTAssertFalse(model.loginExpired)

        UserSessionFactory.shared.setTokenExpired(expired: true)
        await wait(until: { model.loginExpired })

        model.resetLoginExpired()
        await wait(until: { !model.loginExpired })
    }

    /// A login without "Remember me" removes the stored values before it knows whether the server accepts the new ones.
    func testRemovedStoredLoginDoesNotEmptyTheForm() async {
        UserSessionFactory.shared.saveUsername(username: "stored")
        UserSessionFactory.shared.savePassword(password: "stored-password")
        let model = LoginViewModel()
        XCTAssertEqual(model.username, "stored")
        model.username = "typed"
        model.password = "typed-password"

        UserSessionFactory.shared.saveUsername(username: nil)
        UserSessionFactory.shared.savePassword(password: nil)
        UserSessionFactory.shared.setTokenExpired(expired: true)
        await wait(until: { model.loginExpired })

        XCTAssertEqual(model.username, "typed")
        XCTAssertEqual(model.password, "typed-password")
    }

    func testUsernameWarningDisappearsWithTheMistake() {
        let model = LoginViewModel()
        model.usernamePattern = "^[a-z]{2}[0-9]{2}[a-z]{3}$"

        model.username = "ab12xyz@tum.de"
        XCTAssertTrue(model.showUsernameWarning)

        model.username = "ab12xyz"
        XCTAssertFalse(model.showUsernameWarning)

        model.username = "ab12xyz1"
        XCTAssertTrue(model.showUsernameWarning)
        model.username = "ab"
        XCTAssertFalse(model.showUsernameWarning)
    }

    func testShortPasswordCannotBeSubmitted() {
        let model = LoginViewModel()

        model.password = "1234567"
        XCTAssertFalse(model.canSubmitPassword)

        model.password = "12345678"
        XCTAssertTrue(model.canSubmitPassword)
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
