import Foundation
import XCTest
@testable import UserStore

/// The demo mode runs against the real server, which rejects the requests of the demo user.
final class UserSessionStubTests: XCTestCase {
    private var originalKeychain: KeychainHelper!

    override func setUp() {
        super.setUp()
        originalKeychain = KeychainHelper.shared
        KeychainHelper.shared = InMemoryKeychainHelper()
    }

    override func tearDown() {
        KeychainHelper.shared = originalKeychain
        super.tearDown()
    }

    func testRejectedRequestDoesNotEndTheDemoSession() throws {
        let session = UserSessionStub()
        let sessionID = try XCTUnwrap(session.sessionID)

        XCTAssertFalse(session.endExpiredSession(ifCurrent: sessionID) {})
        XCTAssertFalse(session.endSession(ifCurrent: sessionID))

        XCTAssertTrue(session.isLoggedIn)
        XCTAssertEqual(session.sessionID, sessionID)
    }
}
