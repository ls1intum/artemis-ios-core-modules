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
}
