import UserNotifications
import XCTest
@testable import PushNotifications

/// The actions a message notification offers are fixed by the category the app registers at launch. The app handles each
/// of them by its identifier, so an action that is missing from the category can never be chosen.
final class NotificationCategoryTests: XCTestCase {

    func testMessageNotificationsOfferTheirActionsInOrder() {
        let category = PushNotificationHandler.communicationCategory()

        XCTAssertEqual(category.identifier, "communication")
        XCTAssertEqual(category.actions.map(\.identifier), [
            PushNotificationActionIdentifiers.reply,
            PushNotificationActionIdentifiers.markAsRead,
            PushNotificationActionIdentifiers.saveMessage,
            PushNotificationActionIdentifiers.muteChannel
        ])
    }

    func testMarkAsReadHasAnIdentifierOfItsOwn() {
        XCTAssertEqual(PushNotificationActionIdentifiers.markAsRead, "markAsRead")
    }

    func testOnlyTheReplyTakesText() {
        let category = PushNotificationHandler.communicationCategory()

        XCTAssertEqual(category.actions.filter { $0 is UNTextInputNotificationAction }.map(\.identifier),
                       [PushNotificationActionIdentifiers.reply])
    }

    func testAnnouncementsOfferEverythingButAReply() {
        let announcement = PushNotificationHandler.announcementCategory()

        XCTAssertNotEqual(announcement.identifier, PushNotificationHandler.communicationCategory().identifier)
        XCTAssertEqual(announcement.actions.map(\.identifier), [
            PushNotificationActionIdentifiers.markAsRead,
            PushNotificationActionIdentifiers.saveMessage,
            PushNotificationActionIdentifiers.muteChannel
        ])
    }

    // MARK: - Hidden previews

    func testHiddenPreviewOfAMessageShowsSenderAndConversation() {
        let category = PushNotificationHandler.communicationCategory()

        XCTAssertEqual(category.options, [.hiddenPreviewsShowTitle, .hiddenPreviewsShowSubtitle])
        XCTAssertEqual(category.hiddenPreviewsBodyPlaceholder, "New message")
    }

    func testHiddenPreviewOfACourseUpdateShowsOnlyItsTitle() {
        let category = PushNotificationHandler.courseUpdateCategory()

        XCTAssertEqual(category.options, .hiddenPreviewsShowTitle)
        XCTAssertEqual(category.hiddenPreviewsBodyPlaceholder, "Course update")
        XCTAssertTrue(category.actions.isEmpty)
    }

    func testCourseUpdateUsesItsCategory() async throws {
        let body = """
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "newExerciseNotification", "notificationId": 1, "courseId": 3,
          "category": "GENERAL", "status": "UNSEEN", "courseTitle": "Course",
          "payload": {"exerciseId": 7, "exerciseTitle": "Sorting"}}}
        """
        let notification = try JSONDecoder().decode(PushNotification.self, from: Data(body.utf8))
        let content = await PushNotificationHandler.prepareNotification(notification, sessionID: nil)

        XCTAssertEqual(content?.categoryIdentifier, PushNotificationHandler.courseUpdateCategory().identifier)
    }
}
