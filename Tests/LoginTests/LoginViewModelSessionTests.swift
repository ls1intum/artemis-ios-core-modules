import Common
import Observation
import UserStore
import XCTest
@testable import Login

/// The login form follows the user session. An expired login is shown until the user acknowledges it.
@MainActor
final class LoginViewModelSessionTests: XCTestCase {
    override func tearDown() async throws {
        UserSessionFactory.shared.setTokenExpired(expired: false)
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
