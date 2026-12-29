import Intents
import UserNotifications
import XCTest
@testable import PushNotifications

/// A message notification names its conversation and tells its kind apart by a symbol. A direct message stands under
/// the name of its sender, so it must not look like a group.
final class ConversationTitleTests: XCTestCase {

    private let loader = NotificationFileLoader(serverURL: nil, time: .zero) { nil }

    private func notification(_ type: String, category: String = "COMMUNICATION", _ payload: String) throws -> PushNotification {
        let body = """
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "\(type)", "notificationId": 1, "courseId": 3,
          "category": "\(category)", "status": "UNSEEN", "courseTitle": "Course",
          "payload": \(payload)}}
        """
        return try JSONDecoder().decode(PushNotification.self, from: Data(body.utf8))
    }

    private func info(_ type: String, _ payload: String) throws -> PushNotificationCommunicationInfo {
        try XCTUnwrap(XCTUnwrap(notification(type, payload).courseNotificationDTO).communicationInfo)
    }

    private func post(channelType: String, channelName: String) throws -> PushNotificationCommunicationInfo {
        try info("newPostNotification", """
        {"postId": 1, "channelId": 2, "channelName": "\(channelName)", "channelType": "\(channelType)", "authorName": "Test User", "authorId": 5}
        """)
    }

    // MARK: - Group name

    func testChannelIsNamedWithItsCourse() throws {
        XCTAssertEqual(try post(channelType: "channel", channelName: "random").groupName, "random (Course)")
    }

    func testAnnouncementIsNamedAsSuch() throws {
        let info = try info("newAnnouncementNotification", #"{"postId": 1, "channelId": 2, "authorName": "Test User"}"#)
        XCTAssertEqual(info.groupName, "Announcement (Course)")
        XCTAssertEqual(info.kind, .announcement)
    }

    func testGroupChatIsNotNamedAfterItsMembers() throws {
        let info = try post(channelType: "groupChat", channelName: "Test User 1, Test User 2, Test User 3")
        XCTAssertEqual(info.groupName, "Group chat (Course)")
    }

    func testDirectMessageHasNoGroupName() throws {
        XCTAssertNil(try post(channelType: "oneToOneChat", channelName: "Test User").groupName)
    }

    func testAnswerInADirectMessageHasNoGroupName() throws {
        let info = try info("newAnswerNotification", """
        {"postId": 1, "replyId": 7, "channelId": 2, "channelName": "Test User", "replyAuthorName": "Test User"}
        """)
        XCTAssertNil(info.kind)
        XCTAssertNil(info.groupName)
    }

    func testUnknownConversationTypeKeepsTheChannelName() throws {
        let info = try post(channelType: "somethingNew", channelName: "random")
        XCTAssertNil(info.kind)
        XCTAssertEqual(info.groupName, "random (Course)")
    }

    func testInfoOfAnOlderVersionIsStillRead() throws {
        let stored = try PushNotificationCommunicationInfo(with: Data(#"""
        {"author": "Test User", "channel": "random", "course": "Course", "userId": 5, "courseId": 3, "channelId": 2,
         "messageId": 1, "messageContent": "Text", "isReply": false}
        """#.utf8))
        XCTAssertNil(stored.kind)
        XCTAssertEqual(stored.groupName, "random (Course)")
    }

    // MARK: - Intent

    func testDirectMessageGoesFromItsSenderToTheUser() async throws {
        let intent = await PushNotificationHandler.createIntent(info: try post(channelType: "oneToOneChat", channelName: "Test User"), loader: loader)
        XCTAssertNil(intent.speakableGroupName)
        XCTAssertEqual(intent.sender?.displayName, "Test User")
        XCTAssertNil(intent.recipients)
        XCTAssertNotNil(intent.sender?.image)
    }

    func testEveryKindOfGroupHasASymbolOfItsOwn() async throws {
        let infos = [
            try post(channelType: "channel", channelName: "random"),
            try post(channelType: "groupChat", channelName: "Test User 1, Test User 2"),
            try info("newAnnouncementNotification", #"{"postId": 1, "channelId": 2, "authorName": "Test User", "authorId": 5}"#)
        ]
        for info in infos {
            let intent = await PushNotificationHandler.createIntent(info: info, loader: loader)
            XCTAssertNotNil(intent.speakableGroupName)
            XCTAssertNotNil(intent.image(forParameterNamed: \.speakableGroupName))
            // With fewer recipients iOS shows the picture of the sender instead.
            XCTAssertEqual(intent.recipients?.count, 2)
        }
        XCTAssertEqual(Set(infos.compactMap(\.kind?.systemImage)).count, infos.count)
    }

    // MARK: - Stacks

    func testUpdatesOfACourseShareAStack() async throws {
        let first = try notification("newExerciseNotification", category: "GENERAL", #"{"exerciseId": 7, "exerciseTitle": "Sorting"}"#)
        let second = try notification("quizExerciseStartedNotification", category: "GENERAL", #"{"exerciseId": 8, "exerciseTitle": "Quiz"}"#)
        let firstContent = await PushNotificationHandler.prepareNotification(first, sessionID: nil)
        let secondContent = await PushNotificationHandler.prepareNotification(second, sessionID: nil)
        XCTAssertEqual(firstContent?.threadIdentifier, "course-3")
        XCTAssertEqual(secondContent?.threadIdentifier, "course-3")
    }
}
