import XCTest
@testable import PushNotifications

/// A mention in a new message belongs to its conversation, a mention in an answer to its thread. The app opens a thread
/// for every target that names a `focusPostId`, so a top-level mention must not carry one.
final class MentionTargetTests: XCTestCase {

    private func notification(_ payload: String) throws -> PushNotification {
        let body = """
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "newMentionNotification", "notificationId": 1, "courseId": 3,
          "category": "COMMUNICATION", "status": "UNSEEN", "courseTitle": "Course",
          "payload": \(payload)}}
        """
        return try JSONDecoder().decode(PushNotification.self, from: Data(body.utf8))
    }

    private func target(_ payload: String) throws -> String? {
        let dto = try XCTUnwrap(notification(payload).courseNotificationDTO)
        return (dto.displayable as? NavigatableNotification)?.relativePath
    }

    func testTopLevelMentionTargetsTheConversation() throws {
        XCTAssertEqual(try target(#"{"postId": 51, "channelId": 462}"#), "courses/3/communication?conversationId=462")
    }

    func testMentionInAnAnswerTargetsTheThread() throws {
        XCTAssertEqual(try target(#"{"postId": 51, "replyId": 18, "channelId": 462}"#),
                       "courses/3/communication?conversationId=462&focusPostId=51")
    }

    func testPreparedTopLevelMentionOpensTheConversation() async throws {
        let mention = try notification(#"{"postId": 51, "channelId": 462}"#)
        let content = await PushNotificationHandler.prepareNotification(mention, sessionID: nil)
        let storedTarget = content?.userInfo[PushNotificationUserInfoKeys.target] as? String
        XCTAssertEqual(storedTarget, "courses/3/communication?conversationId=462")
    }
}
