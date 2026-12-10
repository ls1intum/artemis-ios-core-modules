import XCTest
@testable import PushNotifications

/// The banner (`communicationInfo.messageContent`) and the in-app notification list (`displayable.body`) both show
/// the message text, and both must show it as plain text rather than Markdown source.
final class CommunicationNotificationTextTests: XCTestCase {

    private func decode(_ type: String, _ payload: String) throws -> CoursePushNotification {
        let body = """
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "\(type)", "notificationId": 1, "courseId": 3,
          "category": "COMMUNICATION", "status": "UNSEEN", "courseTitle": "Course",
          "payload": \(payload)}}
        """
        let notification = try JSONDecoder().decode(PushNotification.self, from: Data(body.utf8))
        return try XCTUnwrap(notification.courseNotificationDTO)
    }

    private func texts(_ notification: CoursePushNotification) -> (body: String?, banner: String?) {
        (notification.displayable?.body, notification.communicationInfo?.messageContent)
    }

    func testNewPostShowsPlainText() throws {
        let notification = try decode("newPostNotification", """
        {"postId": 1, "channelId": 2, "channelName": "random", "authorName": "A", "authorId": 5,
         "postMarkdownContent": "**fett** [Link](https://www.tum.de)"}
        """)
        let (body, banner) = texts(notification)
        XCTAssertEqual(body, "fett Link")
        XCTAssertEqual(banner, "fett Link")
    }

    func testNewAnswerShowsPlainReply() throws {
        let notification = try decode("newAnswerNotification", """
        {"postId": 1, "replyId": 7, "channelId": 2, "channelName": "random", "replyAuthorName": "A",
         "replyMarkdownContent": "_kursiv_ antwort"}
        """)
        let (body, banner) = texts(notification)
        XCTAssertEqual(body, "kursiv antwort")
        XCTAssertEqual(banner, "kursiv antwort")
    }

    func testMentionShowsName() throws {
        let notification = try decode("newMentionNotification", """
        {"postId": 1, "channelId": 2, "channelName": "random", "replyAuthorName": "A",
         "postMarkdownContent": "Hallo [user]Markus Paulsen(ga96yen)[/user]"}
        """)
        let (body, banner) = texts(notification)
        XCTAssertEqual(body, "Hallo @Markus Paulsen")
        XCTAssertEqual(banner, "Hallo @Markus Paulsen")
    }

    func testAnnouncementShowsTitleAndText() throws {
        let notification = try decode("newAnnouncementNotification", """
        {"postId": 1, "channelId": 2, "authorName": "A", "postTitle": "Klausur", "postMarkdownContent": "**Raum** 101"}
        """)
        let (body, banner) = texts(notification)
        XCTAssertEqual(body, "Klausur\nRaum 101")
        XCTAssertEqual(banner, "Klausur\nRaum 101")
    }

    func testAnnouncementWithoutTitleHasNoEmptyFirstLine() throws {
        for title in ["null", "\"\"", "\"   \""] {
            let notification = try decode("newAnnouncementNotification", """
            {"postId": 1, "channelId": 2, "postTitle": \(title), "postMarkdownContent": "Text"}
            """)
            XCTAssertEqual(texts(notification).body, "Text", "title \(title)")
            XCTAssertEqual(texts(notification).banner, "Text", "title \(title)")
        }
    }

    func testAnnouncementWithTitleOnly() throws {
        let notification = try decode("newAnnouncementNotification", """
        {"postId": 1, "channelId": 2, "postTitle": "Nur Titel", "postMarkdownContent": ""}
        """)
        XCTAssertEqual(texts(notification).body, "Nur Titel")
        XCTAssertEqual(texts(notification).banner, "Nur Titel")
    }

    func testAnnouncementKeepsCodeIndentation() throws {
        let notification = try decode("newAnnouncementNotification", """
        {"postId": 1, "channelId": 2, "postTitle": " Titel ", "postMarkdownContent": "```\\n  x\\n  y\\n```"}
        """)
        XCTAssertEqual(texts(notification).body, "Titel\n  x\n  y")
        XCTAssertEqual(texts(notification).banner, "Titel\n  x\n  y")
    }
}
