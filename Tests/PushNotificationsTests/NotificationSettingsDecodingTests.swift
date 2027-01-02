import XCTest
@testable import PushNotifications

/// The server sends the presets with the names of the notification types as keys. A type that this version does not know
/// must not make the whole settings page unusable.
final class NotificationSettingsDecodingTests: XCTestCase {

    func testPresetIgnoresUnknownTypes() throws {
        let body = """
        {"notificationTypes": {"30": "tutorialGroupSessionCancelledNotification", "99": "typeOfANewerServerNotification"},
         "channels": ["WEBAPP", "PUSH", "EMAIL"],
         "presets": [{"identifier": "defaultUserCourseNotificationSettingPreset", "typeId": 1, "presetMap": {
           "tutorialGroupSessionCancelledNotification": {"WEBAPP": true, "PUSH": true, "EMAIL": false},
           "typeOfANewerServerNotification": {"WEBAPP": true, "PUSH": true, "EMAIL": true}}}]}
        """
        let info = try JSONDecoder().decode(NotificationSettingsInfo.self, from: Data(body.utf8))
        let preset = try XCTUnwrap(info.presets.first)
        XCTAssertEqual(preset.identifier, .defaultUserCourseNotificationSettingPreset)
        XCTAssertEqual(preset.typeId, 1)
        XCTAssertEqual(preset.presetMap, [.tutorialGroupSessionCancelledNotification: [.web: true, .push: true, .email: false]])
        XCTAssertEqual(info.notificationTypes["99"], .unknown)
    }
}
