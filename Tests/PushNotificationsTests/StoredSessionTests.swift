import XCTest
@testable import UserStore

/// The notification extension can outlive a logout in the app. What it holds in memory then belongs to an ended login,
/// so it must not use the token that is stored for the next one.
final class StoredSessionTests: XCTestCase {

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

    func testExtensionGetsTheTokenOnlyOfTheStoredLogin() throws {
        let app = UserSession(readOnly: false)
        app.setUserLoggedIn(isLoggedIn: true)
        app.saveToken("first")
        let notificationExtension = UserSession(readOnly: true)
        let sessionID = try XCTUnwrap(app.sessionID)
        XCTAssertEqual(notificationExtension.getStoredToken(ofSession: sessionID), "first")

        app.setUserLoggedIn(isLoggedIn: false)
        XCTAssertNil(notificationExtension.getStoredToken(ofSession: sessionID))

        app.setUserLoggedIn(isLoggedIn: true)
        app.saveToken("second")
        XCTAssertNil(notificationExtension.getStoredToken(ofSession: sessionID))
        XCTAssertEqual(notificationExtension.getStoredToken(ofSession: try XCTUnwrap(app.sessionID)), "second")
    }

    func testExtensionGetsTheServerOnlyOfTheStoredLogin() throws {
        let app = UserSession(readOnly: false)
        app.saveInstitution(identifier: .tum)
        app.setUserLoggedIn(isLoggedIn: true)
        let notificationExtension = UserSession(readOnly: true)
        let sessionID = try XCTUnwrap(app.sessionID)
        XCTAssertEqual(notificationExtension.getStoredServerURL(ofSession: sessionID), InstitutionIdentifier.tum.baseURL)

        app.setUserLoggedIn(isLoggedIn: false)
        app.setUserLoggedIn(isLoggedIn: true)

        XCTAssertNil(notificationExtension.getStoredServerURL(ofSession: sessionID))
    }

    func testNoTokenWhileTheLoginIsEnding() throws {
        let app = UserSession(readOnly: false)
        app.setUserLoggedIn(isLoggedIn: true)
        app.saveToken("token")
        let sessionID = try XCTUnwrap(app.sessionID)

        KeychainHelper.shared.save(Data(sessionID.uuidString.utf8), service: .endingSessionKey, account: "Artemis")

        XCTAssertNil(UserSession(readOnly: true).getStoredToken(ofSession: sessionID))
    }
}
