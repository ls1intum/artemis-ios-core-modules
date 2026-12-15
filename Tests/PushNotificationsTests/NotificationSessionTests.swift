import Common
import CryptoSwift
import Foundation
import UserNotifications
import XCTest
@testable import PushNotifications
@testable import UserStore

/// Notifications carried no login session, so a tap or a Reply, Mute or Save on a notification of an ended session
/// acted as the next account.
final class NotificationSessionTests: XCTestCase {

    private let key = Array(repeating: UInt8(7), count: 32)
    private let initVector = Array(repeating: UInt8(3), count: 16)
    private var originalKeychain: KeychainHelper!

    override func setUp() {
        super.setUp()
        originalKeychain = KeychainHelper.shared
        KeychainHelper.shared = InMemoryKeychainHelper()
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        UserSessionFactory.shared.notificationDeviceConfigurations = []
        UserSessionFactory.shared.saveInstitution(identifier: .tum)
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)
    }

    override func tearDown() {
        PushNotificationHandler.sessionCookies = { URLSession.shared.configuration.httpCookieStorage?.cookies }
        PushNotificationHandler.addNotificationRequest = { UNUserNotificationCenter.current().add($0) }
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        UserSessionFactory.shared.notificationDeviceConfigurations = []
        KeychainHelper.shared = originalKeychain
        super.tearDown()
    }

    func testDecryptedNotificationCarriesTheSessionOfItsKey() async throws {
        UserSessionFactory.shared.saveNotificationDeviceConfiguration(token: "device", encryptionKey: Data(key).base64EncodedString(),
                                                                      skippedNotifications: false)
        let sessionID = try XCTUnwrap(UserSessionFactory.shared.sessionID)

        let content = await PushNotificationHandler.extractNotification(from: try encryptedPayload(key: key),
                                                                        iv: Data(initVector).base64EncodedString())

        let userInfo = try XCTUnwrap(content?.userInfo)
        XCTAssertEqual(userInfo["sessionID"] as? String, sessionID.uuidString)
        XCTAssertTrue(PushNotificationResponseHandler.belongsToCurrentSession(userInfo: userInfo))
    }

    func testNotificationIsAttributedToTheSessionThatStoredTheKeyNotToTheOneInMemory() async throws {
        // This process, like the notification extension, still holds the previous session in memory, while the app
        // ended it, began the next one and stored the next key.
        let sessionInMemory = try XCTUnwrap(UserSessionFactory.shared.sessionID)
        let app = UserSession(readOnly: false)
        app.setUserLoggedIn(isLoggedIn: false)
        app.setUserLoggedIn(isLoggedIn: true)
        let nextSessionID = try XCTUnwrap(app.sessionID)
        let nextKey = Array(repeating: UInt8(9), count: 32)
        app.saveNotificationDeviceConfiguration(token: "device", encryptionKey: Data(nextKey).base64EncodedString(), skippedNotifications: false)

        let content = await PushNotificationHandler.extractNotification(from: try encryptedPayload(key: nextKey),
                                                                        iv: Data(initVector).base64EncodedString())

        let userInfo = try XCTUnwrap(content?.userInfo)
        XCTAssertEqual(userInfo["sessionID"] as? String, nextSessionID.uuidString)
        XCTAssertNotEqual(userInfo["sessionID"] as? String, sessionInMemory.uuidString)
        XCTAssertFalse(PushNotificationResponseHandler.belongsToCurrentSession(userInfo: userInfo),
                       "The notification belongs to the next login, not to the session this process still holds")
    }

    func testKeyOfAnotherSessionDoesNotDecrypt() {
        UserSessionFactory.shared.saveNotificationDeviceConfiguration(token: "device", encryptionKey: Data(key).base64EncodedString(),
                                                                      skippedNotifications: false)
        // Another session is stored, but the key of the previous one stayed, for example after an interrupted end.
        KeychainHelper.shared.save(Data(UUID().uuidString.utf8), service: "SessionID", account: "Artemis")

        XCTAssertNil(UserSessionFactory.shared.getCurrentNotificationDecryptionKey())
    }

    func testKeyOfAnOlderVersionDecryptsForTheLoginOfThatVersion() throws {
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        // An older version stored the login status and a key without sessions.
        KeychainHelper.shared.save(Data("true".utf8), service: "LoginStatus", account: "Artemis")
        let configuration = NotificationDeviceConfiguration(institutionIdentifier: .tum, username: nil, skippedNotifications: false,
                                                            apnsDeviceToken: "device", notificationsEncryptionKey: Data(key).base64EncodedString())
        KeychainHelper.shared.save(try JSONEncoder().encode([configuration]), service: "NotificationConfigurations", account: "Artemis")

        let decryptionKey = UserSession(readOnly: true).getCurrentNotificationDecryptionKey()

        XCTAssertEqual(decryptionKey?.key, Data(key))
        XCTAssertEqual(decryptionKey?.sessionID, UserSession.legacySessionID)
        XCTAssertEqual(UserSession(readOnly: false).sessionID, UserSession.legacySessionID)
    }

    func testNotificationOfAnEndedSessionDoesNotBelongToTheNextLogin() throws {
        let sessionID = try XCTUnwrap(UserSessionFactory.shared.sessionID)
        let userInfo: [AnyHashable: Any] = ["sessionID": sessionID.uuidString]

        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)

        XCTAssertFalse(PushNotificationResponseHandler.belongsToCurrentSession(userInfo: userInfo))
    }

    func testMalformedSessionDoesNotBelongToTheCurrentSession() {
        XCTAssertFalse(PushNotificationResponseHandler.belongsToCurrentSession(userInfo: ["sessionID": "not a session"]))
    }

    func testMalformedSessionDoesNotBelongToALoggedOutState() {
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)

        XCTAssertFalse(PushNotificationResponseHandler.belongsToCurrentSession(userInfo: ["sessionID": "not a session"]))
    }

    func testSessionOfWrongTypeDoesNotBelongToTheCurrentSession() throws {
        let sessionID = try XCTUnwrap(UserSessionFactory.shared.sessionID)

        XCTAssertFalse(PushNotificationResponseHandler.belongsToCurrentSession(userInfo: ["sessionID": 42]))
        XCTAssertFalse(PushNotificationResponseHandler.belongsToCurrentSession(userInfo: ["sessionID": sessionID]))
    }

    func testNoNotificationBelongsToALoggedOutState() {
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)

        XCTAssertFalse(PushNotificationResponseHandler.belongsToCurrentSession(userInfo: ["sessionID": UUID().uuidString]))
        XCTAssertFalse(PushNotificationResponseHandler.belongsToCurrentSession(userInfo: ["target": "courses/3"]))
    }

    func testNotificationOfAnOlderVersionBelongsToTheCurrentSession() {
        XCTAssertTrue(PushNotificationResponseHandler.belongsToCurrentSession(userInfo: ["target": "courses/3"]))
    }

    func testSessionExpiredReminderCarriesTheSessionOfTheTokenItWasScheduledFor() throws {
        let sessionID = try XCTUnwrap(UserSessionFactory.shared.sessionID)
        let cookie = try XCTUnwrap(HTTPCookie(properties: [.name: "jwt", .value: "token-a", .domain: "artemis.tum.de", .path: "/",
                                                           .expires: Date().addingTimeInterval(3600)]))
        let added = RequestLog()
        let nextLogin = DispatchGroup()
        PushNotificationHandler.addNotificationRequest = { added.append($0) }
        PushNotificationHandler.sessionCookies = {
            // The next login tries to begin while the token of the current one is read.
            nextLogin.enter()
            DispatchQueue.global().async {
                UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
                UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)
                nextLogin.leave()
            }
            _ = nextLogin.wait(timeout: .now() + 0.3)
            return [cookie]
        }

        PushNotificationHandler.scheduleNotificationForSessionExpired()
        _ = nextLogin.wait(timeout: .now() + 5)

        let stamped = added.requests.map { $0.content.userInfo[PushNotificationUserInfoKeys.sessionID] as? String }
        XCTAssertEqual(stamped, [sessionID.uuidString], "The reminder for the token of one login must not carry the next login")
    }

    func testNoSessionExpiredReminderWhileLoggedOut() throws {
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        let cookie = try XCTUnwrap(HTTPCookie(properties: [.name: "jwt", .value: "token-a", .domain: "artemis.tum.de", .path: "/",
                                                           .expires: Date().addingTimeInterval(3600)]))
        let added = RequestLog()
        PushNotificationHandler.addNotificationRequest = { added.append($0) }
        PushNotificationHandler.sessionCookies = { [cookie] }

        PushNotificationHandler.scheduleNotificationForSessionExpired()

        XCTAssertTrue(added.requests.isEmpty, "A reminder without a session would count as one of every later login")
    }

    private func encryptedPayload(key: [UInt8]) throws -> String {
        let body = """
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "newAnswerNotification", "notificationId": 1, "courseId": 3,
          "category": "COMMUNICATION", "status": "UNSEEN", "courseTitle": "Course",
          "payload": {"postId": 51, "replyId": 17, "channelId": 275}}}
        """
        let encrypted = try AES(key: key, blockMode: CBC(iv: initVector), padding: .pkcs7).encrypt(Array(body.utf8))
        return Data(encrypted).base64EncodedString()
    }
}

private final class RequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [UNNotificationRequest] = []

    var requests: [UNNotificationRequest] {
        lock.withLock { storage }
    }

    func append(_ request: UNNotificationRequest) {
        lock.withLock { storage.append(request) }
    }
}
