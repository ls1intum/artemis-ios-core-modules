import XCTest
@testable import PushNotifications

/// A notification about an answer is sent by the author of the answer. Its name is the title of the notification and
/// gives the initials of the avatar, so it must not carry the author of the post that was answered.
final class AnswerSenderTests: XCTestCase {

    func testAnswerIsSentByTheAuthorOfTheAnswerAlone() throws {
        let body = """
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "newAnswerNotification", "notificationId": 1, "courseId": 3,
          "category": "COMMUNICATION", "status": "UNSEEN", "courseTitle": "Course",
          "payload": {"postId": 51, "replyId": 17, "channelId": 275,
                      "replyAuthorName": "Anna Answer", "postAuthorName": "Paul Post"}}}
        """
        let notification = try JSONDecoder().decode(PushNotification.self, from: Data(body.utf8))
        let info = try XCTUnwrap(XCTUnwrap(notification.courseNotificationDTO).communicationInfo)

        XCTAssertEqual(info.author, "Anna Answer")
    }
}
