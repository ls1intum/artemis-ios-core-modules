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
        assertText(shown.title, .artemisAppSingleUserNotificationTitleAddUserChannel, english: "You have been added to a channel")
        assertText(shown.body, .artemisAppSingleUserNotificationTextAddUserChannel("random", "Mod"), english: "You have been added to channel random by Mod.")
        XCTAssertEqual(shown.path, "courses/3/communication?conversationId=9")
    }

    func testGermanTextsNameTheArgumentsInTheirOwnOrder() {
        assertText(.artemisAppSingleUserNotificationTextAddUserChannel("random", "Mod"), in: "de",
                   equals: "Du wurdest von Mod zum Kanal random hinzugefügt.")
        assertText(.artemisAppSingleUserNotificationTextDeleteGroupChat("Course", "Mod"), in: "de",
                   equals: "Ein Gruppenchat im Kurs Course wurde von Mod gelöscht.")
    }

    func testAddedToChannelWithoutModerator() throws {
        let shown = try displayed(decode("addedToChannelNotification", #"{"channelName": "random", "channelId": 9}"#))
        assertText(shown.body, .artemisAppSingleUserNotificationTextAddUserChannelWithoutActor("random"), english: "You have been added to channel random.")
    }

    func testAddedToUnnamedGroupChat() throws {
        let shown = try displayed(decode("addedToChannelNotification",
                                         #"{"channelName": "Group Chat", "channelModerator": "Mod", "channelId": 9}"#))
        assertText(shown.title, .artemisAppSingleUserNotificationTitleAddUserGroupChat, english: "You have been added to a group chat")
        assertText(shown.body, .artemisAppSingleUserNotificationTextAddUserGroupChat("Course", "Mod"), english: "You have been added to a group chat by Mod in course Course.")
    }

    func testAddedToGroupChatWithoutDetails() throws {
        let shown = try displayed(decode("addedToChannelNotification", #"{"channelName": "", "channelId": 9}"#))
        assertText(shown.title, .artemisAppSingleUserNotificationTitleAddUserGroupChat, english: "You have been added to a group chat")
        assertText(shown.body, .artemisAppSingleUserNotificationTextAddUserGroupChatWithoutDetails, english: "You have been added to a group chat.")
    }

    // MARK: - Removed

    func testRemovedFromChannelOpensCourseConversations() throws {
        let shown = try displayed(decode("removedFromChannelNotification",
                                         #"{"channelName": "random", "channelModerator": "Mod", "channelId": 9}"#))
        assertText(shown.title, .artemisAppSingleUserNotificationTitleRemoveUserChannel, english: "You have been removed from a channel")
        assertText(shown.body, .artemisAppSingleUserNotificationTextRemoveUserChannel("random", "Mod"), english: "You have been removed from channel random by Mod.")
        XCTAssertEqual(shown.path, "courses/3/communication")
    }

    func testRemovedFromChannelWithoutModerator() throws {
        let shown = try displayed(decode("removedFromChannelNotification", #"{"channelName": "random", "channelId": 9}"#))
        assertText(shown.body, .artemisAppSingleUserNotificationTextRemoveUserChannelWithoutActor("random"), english: "You have been removed from channel random.")
    }

    func testRemovedFromGroupChat() throws {
        let shown = try displayed(decode("removedFromChannelNotification",
                                         #"{"channelName": "Group Chat", "channelModerator": "Mod", "channelId": 9}"#))
        assertText(shown.title, .artemisAppSingleUserNotificationTitleRemoveUserGroupChat, english: "You have been removed from a group chat")
        assertText(shown.body, .artemisAppSingleUserNotificationTextRemoveUserGroupChat("Course", "Mod"), english: "You have been removed from a group chat by Mod in course Course.")
        XCTAssertEqual(shown.path, "courses/3/communication")
    }

    func testRemovedFromGroupChatWithoutModerator() throws {
        let shown = try displayed(decode("removedFromChannelNotification", #"{"channelName": "Group Chat", "channelId": 9}"#))
        assertText(shown.body, .artemisAppSingleUserNotificationTextRemoveUserGroupChatWithoutDetails, english: "You have been removed from a group chat.")
    }

    // MARK: - Deleted

    func testChannelDeletedOpensCourseConversations() throws {
        let shown = try displayed(decode("channelDeletedNotification", #"{"channelName": "random", "deletingUser": "Mod"}"#))
        assertText(shown.title, .artemisAppSingleUserNotificationTitleDeleteChannel, english: "Channel deleted")
        assertText(shown.body, .artemisAppSingleUserNotificationTextDeleteChannel("random", "Mod"), english: "random channel has been deleted by Mod.")
        XCTAssertEqual(shown.path, "courses/3/communication")
    }

    func testChannelDeletedWithoutDeletingUser() throws {
        let shown = try displayed(decode("channelDeletedNotification", #"{"channelName": "random"}"#))
        assertText(shown.body, .artemisAppSingleUserNotificationTextDeleteChannelWithoutActor("random"), english: "random channel has been deleted.")
    }

    func testGroupChatDeleted() throws {
        let shown = try displayed(decode("channelDeletedNotification", #"{"channelName": "Group Chat", "deletingUser": "Mod"}"#))
        assertText(shown.title, .artemisAppSingleUserNotificationTitleDeleteGroupChat, english: "Group chat deleted")
        assertText(shown.body, .artemisAppSingleUserNotificationTextDeleteGroupChat("Course", "Mod"), english: "A group chat has been deleted by Mod in course Course.")
    }

    func testGroupChatDeletedWithoutDetails() throws {
        let shown = try displayed(decode("channelDeletedNotification", #"{"channelName": "Group Chat"}"#, courseTitle: ""))
        assertText(shown.body, .artemisAppSingleUserNotificationTextDeleteGroupChatWithoutDetails, english: "A group chat you were part of has been deleted.")
    }

    // MARK: - Missing details

    func testGroupChatWithActorButWithoutCourseTitle() throws {
        let shown = try displayed(decode("addedToChannelNotification",
                                         #"{"channelName": "Group Chat", "channelModerator": "Mod", "channelId": 9}"#,
                                         courseTitle: ""))
        assertText(shown.body, .artemisAppSingleUserNotificationTextAddUserGroupChatWithoutDetails, english: "You have been added to a group chat.")
    }

    func testAbsentOrBlankNameIsAGroupChat() throws {
        for name in [#""channelId": 9"#, #""channelName": "   ", "channelId": 9"#] {
            let shown = try displayed(decode("removedFromChannelNotification", "{\(name), \"channelModerator\": \"Mod\"}"))
            XCTAssertEqual(shown.title, String(localized: .artemisAppSingleUserNotificationTitleRemoveUserGroupChat), name)
        }
    }

    func testBlankActorCountsAsMissing() throws {
        let shown = try displayed(decode("channelDeletedNotification", #"{"channelName": "random", "deletingUser": "  "}"#))
        assertText(shown.body, .artemisAppSingleUserNotificationTextDeleteChannelWithoutActor("random"), english: "random channel has been deleted.")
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
