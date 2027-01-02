import APIClient
import XCTest
@testable import PushNotifications

/// An install talks to whichever Artemis version its institution has deployed, so the values of a notification arrive
/// under one of two keys: the flat `parameters` map, which every deployed server still writes into the push body, or
/// the typed `payload` that replaces it once the server no longer has to serve app versions reading the flat one.
///
/// Both failure modes here are quiet rather than loud. Reading the key the server did not use throws and the push is
/// dropped with a log line, and a version the app rejects is dropped before it is even decoded.
final class CourseNotificationDecodingTests: XCTestCase {

    private enum Failure: Error {
        case unexpectedNotificationType
    }

    private func decode(_ body: String) throws -> CoursePushNotification {
        let notification = try JSONDecoder().decode(PushNotification.self, from: Data(body.utf8))
        return try XCTUnwrap(notification.courseNotificationDTO)
    }

    private func newPost(_ notification: CoursePushNotification,
                         file: StaticString = #filePath,
                         line: UInt = #line) throws -> NewPostNotification {
        guard case .newPost(let value) = notification else {
            XCTFail("Expected a newPostNotification, decoded \(notification)", file: file, line: line)
            throw Failure.unexpectedNotificationType
        }
        return value
    }

    // MARK: - Versions

    func testAcceptsTheVersionsItCanDecode() {
        XCTAssertTrue(PushNotificationVersion(version: 1).isValid)
        XCTAssertTrue(PushNotificationVersion(version: 2).isValid)
    }

    func testRejectsAVersionItCannotDecode() {
        // Discarding a shape this app has never seen is right. What would not be is discarding one it can read, which
        // is what an equality check did to every version raise the server might make.
        XCTAssertFalse(PushNotificationVersion(version: 3).isValid)
        XCTAssertFalse(PushNotificationVersion(version: 0).isValid)
    }

    // MARK: - Shapes

    func testReadsTheFlatParametersAnOlderServerSends() throws {
        let notification = try newPost(decode("""
        {"version": 1, "courseNotificationDTO": {
          "notificationType": "newPostNotification", "notificationId": 1, "courseId": 42,
          "category": "COMMUNICATION", "status": "UNSEEN",
          "parameters": {"postId": 90037, "channelName": "channel", "authorName": "Author",
                         "courseTitle": "Course Title", "courseIconUrl": "icon.url"}}}
        """))

        XCTAssertEqual(notification.postId, 90_037)
        XCTAssertEqual(notification.channelName, "channel")
        XCTAssertEqual(notification.authorName, "Author")
        XCTAssertEqual(notification.courseId, 42)
        XCTAssertEqual(notification.courseTitle, "Course Title")
        XCTAssertEqual(notification.courseIconUrl, "icon.url")
    }

    func testReadsTheTypedPayloadWithTheSharedValuesBesideIt() throws {
        let notification = try newPost(decode("""
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "newPostNotification", "notificationId": 1, "courseId": 42,
          "category": "COMMUNICATION", "status": "UNSEEN",
          "courseTitle": "Course Title", "courseIconUrl": "icon.url",
          "payload": {"postId": 90037, "channelName": "channel", "authorName": "Author"}}}
        """))

        XCTAssertEqual(notification.postId, 90_037)
        XCTAssertEqual(notification.channelName, "channel")
        XCTAssertEqual(notification.courseId, 42)
        // Not type specific, so this shape carries them beside the payload. `communicationInfo` reads them off the
        // notification, so losing them here would empty the course name out of every communication push.
        XCTAssertEqual(notification.courseTitle, "Course Title")
        XCTAssertEqual(notification.courseIconUrl, "icon.url")
    }

    func testPrefersTheTypedPayloadWhenTheServerSendsBoth() throws {
        // What a 10.0 server returns over REST and websocket: the typed payload, and the flat map beside it for app
        // versions that have not migrated.
        let notification = try newPost(decode("""
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "newPostNotification", "notificationId": 1, "courseId": 42,
          "category": "COMMUNICATION", "status": "UNSEEN", "courseTitle": "Course Title",
          "payload": {"postId": 90037, "channelName": "typed"},
          "parameters": {"postId": 90037, "channelName": "flat", "courseTitle": "Course Title"}}}
        """))

        XCTAssertEqual(notification.channelName, "typed")
    }

    func testTreatsANullPayloadAsAbsent() throws {
        let notification = try newPost(decode("""
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "newPostNotification", "notificationId": 1, "courseId": 42,
          "category": "COMMUNICATION", "status": "UNSEEN", "payload": null,
          "parameters": {"postId": 90037, "channelName": "channel", "courseTitle": "Course Title"}}}
        """))

        XCTAssertEqual(notification.postId, 90_037)
        XCTAssertEqual(notification.channelName, "channel")
    }

    func testFailsOneNotificationRatherThanGuessingWhenNeitherKeyIsPresent() throws {
        let body = """
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "newPostNotification", "notificationId": 1, "courseId": 42,
          "category": "COMMUNICATION", "status": "UNSEEN"}}
        """

        XCTAssertThrowsError(try decode(body)) { error in
            guard case DecodingError.keyNotFound = error else {
                XCTFail("Expected a keyNotFound naming the keys that were tried, got \(error)")
                return
            }
        }
    }

    func testReadsANotificationTypeItDoesNotKnow() throws {
        // The server gains notification types regularly, and one it does not know should cost this app the one push
        // rather than throwing out of the decode.
        let notification = try decode("""
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "somethingAddedAfterThisRelease", "notificationId": 1, "courseId": 42,
          "category": "GENERAL", "status": "UNSEEN", "payload": {}}}
        """)

        guard case .unknown = notification else {
            XCTFail("Expected the unknown case, decoded \(notification)")
            return
        }
    }

    // MARK: - Iris response that needs a review

    private func irisNeedsReview(_ notification: CoursePushNotification,
                                 file: StaticString = #filePath,
                                 line: UInt = #line) throws -> IrisResponseNeedsReviewNotification {
        guard case .irisNeedsReview(let value) = notification else {
            XCTFail("Expected an irisResponseNeedsReviewNotification, decoded \(notification)", file: file, line: line)
            throw Failure.unexpectedNotificationType
        }
        return value
    }

    /// The server writes the two dates with `ZonedDateTime.toString()`, which can end with the name of the time zone.
    private let irisNeedsReviewValues = """
        "postMarkdownContent": "When is the exam review?", "postCreationDate": "2026-12-18T09:15:30.123Z",
        "postAuthorName": "Alex Example", "postId": 90037,
        "replyMarkdownContent": "The review is in January.",
        "replyCreationDate": "2026-12-18T10:15:42.518204+01:00[Europe/Berlin]", "replyId": 4711, "replyConfidence": 0.62,
        "channelName": "organization", "channelId": 12
        """

    private func assertIrisNeedsReviewValues(_ notification: IrisResponseNeedsReviewNotification,
                                             file: StaticString = #filePath,
                                             line: UInt = #line) {
        XCTAssertEqual(notification.channelId, 12, file: file, line: line)
        XCTAssertEqual(notification.channelName, "organization", file: file, line: line)
        XCTAssertEqual(notification.postId, 90_037, file: file, line: line)
        XCTAssertEqual(notification.postCreationDate, "2026-12-18T09:15:30.123Z", file: file, line: line)
        XCTAssertEqual(notification.replyId, 4711, file: file, line: line)
        XCTAssertEqual(notification.replyCreationDate, "2026-12-18T10:15:42.518204+01:00[Europe/Berlin]", file: file, line: line)
        XCTAssertEqual(notification.replyConfidence, 0.62, file: file, line: line)
        XCTAssertEqual(notification.courseId, 42, file: file, line: line)
        XCTAssertEqual(notification.courseTitle, "Course Title", file: file, line: line)
    }

    func testReadsAnIrisResponseThatNeedsReviewFromAPushMessage() throws {
        let notification = try irisNeedsReview(decode("""
        {"version": 1, "courseNotificationDTO": {
          "notificationType": "irisResponseNeedsReviewNotification", "notificationId": 1, "courseId": 42,
          "creationDate": "2026-12-18T10:15:43.001+01:00[Europe/Berlin]", "category": "IRIS_REVIEW", "status": "UNSEEN",
          "parameters": {\(irisNeedsReviewValues), "courseTitle": "Course Title", "courseIconUrl": "icon.url"}}}
        """))

        assertIrisNeedsReviewValues(notification)
    }

    func testReadsAnIrisResponseThatNeedsReviewFromTheNotificationList() throws {
        // The list is decoded with a strategy for dates, which the two creation dates do not follow.
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .customISO8601
        let notifications = try decoder.decode([CoursePushNotification].self, from: Data("""
        [{"notificationType": "irisResponseNeedsReviewNotification", "notificationId": 1, "courseId": 42,
          "creationDate": "2026-12-18T09:15:43.001Z", "category": "IRIS_REVIEW", "status": "UNSEEN",
          "courseTitle": "Course Title", "courseIconUrl": "icon.url",
          "payload": {\(irisNeedsReviewValues)},
          "parameters": {\(irisNeedsReviewValues), "courseTitle": "Course Title", "courseIconUrl": "icon.url"},
          "relativeWebAppUrl": "/courses/42/communication?conversationId=12&focusPostId=90037&openThreadOnFocus=1&messageId=90037&focusReplyId=4711"}]
        """.utf8))

        assertIrisNeedsReviewValues(try irisNeedsReview(XCTUnwrap(notifications.first)))
    }
}
