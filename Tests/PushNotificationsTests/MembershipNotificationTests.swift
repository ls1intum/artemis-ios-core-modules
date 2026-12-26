import XCTest
@testable import PushNotifications

/// Users are told when they are added to, removed from, or lose a conversation. Tapping "removed" or "deleted" did
/// nothing, group chats were called channels, and a missing moderator left the notification without text.
final class MembershipNotificationTests: XCTestCase {

    private func decode(_ type: String, _ payload: String, courseTitle: String = "Course") throws -> CoursePushNotification {
        let body = """
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "\(type)", "notificationId": 1, "courseId": 3,
          "category": "COMMUNICATION", "status": "UNSEEN", "courseTitle": "\(courseTitle)",
          "payload": \(payload)}}
        """
        let notification = try JSONDecoder().decode(PushNotification.self, from: Data(body.utf8))
        return try XCTUnwrap(notification.courseNotificationDTO)
    }

    private func displayed(_ notification: CoursePushNotification) throws -> (title: String, body: String?, path: String?) {
        let displayable = try XCTUnwrap(notification.displayable)
        return (displayable.title, displayable.body, (displayable as? NavigatableNotification)?.relativePath)
    }

    // MARK: - Added

    func testAddedToChannel() throws {
        let shown = try displayed(decode("addedToChannelNotification",
                                         #"{"channelName": "random", "channelModerator": "Mod", "channelId": 9}"#))
        XCTAssertEqual(shown.title, String(localized: .artemisAppSingleUserNotificationTitleAddUserChannel))
        XCTAssertEqual(shown.body, String(localized: .artemisAppSingleUserNotificationTextAddUserChannel("random", "Mod")))
        XCTAssertEqual(shown.path, "courses/3/communication?conversationId=9")
    }

    func testAddedToChannelWithoutModerator() throws {
        let shown = try displayed(decode("addedToChannelNotification", #"{"channelName": "random", "channelId": 9}"#))
        XCTAssertEqual(shown.body, String(localized: .artemisAppSingleUserNotificationTextAddUserChannelWithoutActor("random")))
    }

    func testAddedToUnnamedGroupChat() throws {
        let shown = try displayed(decode("addedToChannelNotification",
                                         #"{"channelName": "Group Chat", "channelModerator": "Mod", "channelId": 9}"#))
        XCTAssertEqual(shown.title, String(localized: .artemisAppSingleUserNotificationTitleAddUserGroupChat))
        XCTAssertEqual(shown.body, String(localized: .artemisAppSingleUserNotificationTextAddUserGroupChat("Course", "Mod")))
    }

    func testAddedToGroupChatWithoutDetails() throws {
        let shown = try displayed(decode("addedToChannelNotification", #"{"channelName": "", "channelId": 9}"#))
        XCTAssertEqual(shown.title, String(localized: .artemisAppSingleUserNotificationTitleAddUserGroupChat))
        XCTAssertEqual(shown.body, String(localized: .artemisAppSingleUserNotificationTextAddUserGroupChatWithoutDetails))
    }

    // MARK: - Removed

    func testRemovedFromChannelOpensCourseConversations() throws {
        let shown = try displayed(decode("removedFromChannelNotification",
                                         #"{"channelName": "random", "channelModerator": "Mod", "channelId": 9}"#))
        XCTAssertEqual(shown.title, String(localized: .artemisAppSingleUserNotificationTitleRemoveUserChannel))
        XCTAssertEqual(shown.body, String(localized: .artemisAppSingleUserNotificationTextRemoveUserChannel("random", "Mod")))
        XCTAssertEqual(shown.path, "courses/3/communication")
    }

    func testRemovedFromChannelWithoutModerator() throws {
        let shown = try displayed(decode("removedFromChannelNotification", #"{"channelName": "random", "channelId": 9}"#))
        XCTAssertEqual(shown.body, String(localized: .artemisAppSingleUserNotificationTextRemoveUserChannelWithoutActor("random")))
    }

    func testRemovedFromGroupChat() throws {
        let shown = try displayed(decode("removedFromChannelNotification",
                                         #"{"channelName": "Group Chat", "channelModerator": "Mod", "channelId": 9}"#))
        XCTAssertEqual(shown.title, String(localized: .artemisAppSingleUserNotificationTitleRemoveUserGroupChat))
        XCTAssertEqual(shown.body, String(localized: .artemisAppSingleUserNotificationTextRemoveUserGroupChat("Course", "Mod")))
        XCTAssertEqual(shown.path, "courses/3/communication")
    }

    func testRemovedFromGroupChatWithoutModerator() throws {
        let shown = try displayed(decode("removedFromChannelNotification", #"{"channelName": "Group Chat", "channelId": 9}"#))
        XCTAssertEqual(shown.body, String(localized: .artemisAppSingleUserNotificationTextRemoveUserGroupChatWithoutDetails))
    }

    // MARK: - Deleted

    func testChannelDeletedOpensCourseConversations() throws {
        let shown = try displayed(decode("channelDeletedNotification", #"{"channelName": "random", "deletingUser": "Mod"}"#))
        XCTAssertEqual(shown.title, String(localized: .artemisAppSingleUserNotificationTitleDeleteChannel))
        XCTAssertEqual(shown.body, String(localized: .artemisAppSingleUserNotificationTextDeleteChannel("random", "Mod")))
        XCTAssertEqual(shown.path, "courses/3/communication")
    }

    func testChannelDeletedWithoutDeletingUser() throws {
        let shown = try displayed(decode("channelDeletedNotification", #"{"channelName": "random"}"#))
        XCTAssertEqual(shown.body, String(localized: .artemisAppSingleUserNotificationTextDeleteChannelWithoutActor("random")))
    }

    func testGroupChatDeleted() throws {
        let shown = try displayed(decode("channelDeletedNotification", #"{"channelName": "Group Chat", "deletingUser": "Mod"}"#))
        XCTAssertEqual(shown.title, String(localized: .artemisAppSingleUserNotificationTitleDeleteGroupChat))
        XCTAssertEqual(shown.body, String(localized: .artemisAppSingleUserNotificationTextDeleteGroupChat("Course", "Mod")))
    }

    func testGroupChatDeletedWithoutDetails() throws {
        let shown = try displayed(decode("channelDeletedNotification", #"{"channelName": "Group Chat"}"#, courseTitle: ""))
        XCTAssertEqual(shown.body, String(localized: .artemisAppSingleUserNotificationTextDeleteGroupChatWithoutDetails))
    }

    // MARK: - Missing details

    func testGroupChatWithActorButWithoutCourseTitle() throws {
        let shown = try displayed(decode("addedToChannelNotification",
                                         #"{"channelName": "Group Chat", "channelModerator": "Mod", "channelId": 9}"#,
                                         courseTitle: ""))
        XCTAssertEqual(shown.body, String(localized: .artemisAppSingleUserNotificationTextAddUserGroupChatWithoutDetails))
    }

    func testAbsentOrBlankNameIsAGroupChat() throws {
        for name in [#""channelId": 9"#, #""channelName": "   ", "channelId": 9"#] {
            let shown = try displayed(decode("removedFromChannelNotification", "{\(name), \"channelModerator\": \"Mod\"}"))
            XCTAssertEqual(shown.title, String(localized: .artemisAppSingleUserNotificationTitleRemoveUserGroupChat), name)
        }
    }

    func testBlankActorCountsAsMissing() throws {
        let shown = try displayed(decode("channelDeletedNotification", #"{"channelName": "random", "deletingUser": "  "}"#))
        XCTAssertEqual(shown.body, String(localized: .artemisAppSingleUserNotificationTextDeleteChannelWithoutActor("random")))
    }

    func testMissingCourseIdHasNoTarget() throws {
        let body = """
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "removedFromChannelNotification", "notificationId": 1,
          "category": "COMMUNICATION", "status": "UNSEEN",
          "payload": {"channelName": "random", "channelId": 9}}}
        """
        let notification = try JSONDecoder().decode(PushNotification.self, from: Data(body.utf8))
        XCTAssertNil(try displayed(XCTUnwrap(notification.courseNotificationDTO)).path)
    }
}
