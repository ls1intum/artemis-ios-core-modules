import XCTest
@testable import PushNotifications

/// The push priority table is shared with the Android app, so a type ranked differently here would make the same
/// notification more or less prominent depending on the platform.
final class NotificationPriorityClassTests: XCTestCase {

    private func decode(_ type: String, _ payload: String = "{}") throws -> CoursePushNotification {
        let notification = try prepared(type, payload)
        return try XCTUnwrap(notification.courseNotificationDTO)
    }

    private func prepared(_ type: String, _ payload: String) throws -> PushNotification {
        let body = """
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "\(type)", "notificationId": 1, "courseId": 3,
          "category": "GENERAL", "status": "UNSEEN", "courseTitle": "Course A",
          "payload": \(payload)}}
        """
        return try JSONDecoder().decode(PushNotification.self, from: Data(body.utf8))
    }

    private func post(channelType: String?) throws -> CoursePushNotification {
        let channel = channelType.map { #", "channelType": "\#($0)""# } ?? ""
        return try decode("newPostNotification", #"{"postId": 5, "channelId": 9\#(channel)}"#)
    }

    private let generalPayload = #"""
    {"exerciseId": 7, "exerciseTitle": "Sorting", "exerciseType": "text", "groupTitle": "G1", "groupId": 2,
     "attachmentName": "Slides", "postMarkdownContent": "x", "verdict": "WARNING", "moderatorName": "Mod",
     "exerciseCount": 1, "unassignedCount": 1, "omittedCount": 1, "editedCount": 1, "deletedCount": 1,
     "createdCount": 1, "assignedCount": 1, "appliedCount": 1}
    """#

    func testClassifiesEveryTypeAsInTheSharedTable() throws {
        XCTAssertEqual(try decode("newAnnouncementNotification").priorityClass, .announcement)
        XCTAssertEqual(try post(channelType: "oneToOneChat").priorityClass, .directMessage)
        XCTAssertEqual(try post(channelType: "groupChat").priorityClass, .directMessage)
        XCTAssertEqual(try post(channelType: "channel").priorityClass, .chat)
        XCTAssertEqual(try post(channelType: nil).priorityClass, .chat)
        XCTAssertEqual(try decode("newMentionNotification").priorityClass, .mention)
        XCTAssertEqual(try decode("newAnswerNotification").priorityClass, .chat)
        XCTAssertEqual(try decode("addedToChannelNotification").priorityClass, .other)
        XCTAssertEqual(try decode("removedFromChannelNotification").priorityClass, .other)
        XCTAssertEqual(try decode("channelDeletedNotification").priorityClass, .other)
    }

    func testEveryGeneralTypeIsOther() throws {
        let types = [
            "attachmentChangedNotification", "deregisteredFromTutorialGroupNotification",
            "duplicateTestCaseNotification", "exerciseAssessedNotification", "exerciseOpenForPracticeNotification",
            "exerciseUpdatedNotification", "newCpcPlagiarismCaseNotification", "newExerciseNotification",
            "newManualFeedbackRequestNotification", "newPlagiarismCaseNotification",
            "plagiarismCaseVerdictNotification", "programmingBuildRunUpdateNotification",
            "programmingTestCasesChangedNotification", "quizExerciseStartedNotification",
            "registeredToTutorialGroupNotification", "tutorialGroupAssignedNotification",
            "tutorialGroupDeletedNotification", "tutorialGroupUnassignedNotification", "irisResponseNotification",
            "irisResponseNeedsReviewNotification", "atlasCompetencyUpdateNotification"
        ]
        XCTAssertEqual(types.count, 21)
        for type in types {
            XCTAssertEqual(try decode(type, generalPayload).priorityClass, .other, type)
        }
    }

    func testUnknownChannelTypeIsChat() throws {
        XCTAssertEqual(try post(channelType: "somethingNew").priorityClass, .chat)
    }

    func testUnknownNotificationIsOther() {
        XCTAssertEqual(CoursePushNotification.unknown.priorityClass, .other)
    }

    func testUnknownNotificationIsNotPrepared() async throws {
        let notification = try prepared("someFutureNotification", "{}")
        let content = await PushNotificationHandler.prepareNotification(notification, sessionID: nil)
        XCTAssertNil(content)
    }

    func testRelevanceScores() {
        XCTAssertEqual(NotificationPriorityClass.announcement.relevanceScore, 1.0)
        XCTAssertEqual(NotificationPriorityClass.directMessage.relevanceScore, 0.8)
        XCTAssertEqual(NotificationPriorityClass.mention.relevanceScore, 0.6)
        XCTAssertEqual(NotificationPriorityClass.chat.relevanceScore, 0.4)
        XCTAssertEqual(NotificationPriorityClass.other.relevanceScore, 0.2)
    }

    func testPreparedNotificationCarriesThePriority() async throws {
        let cases: [(String, String, Double)] = [
            ("newAnnouncementNotification", #"{"postId": 5, "channelId": 9}"#, 1.0),
            ("newPostNotification", #"{"postId": 5, "channelId": 9, "channelType": "groupChat"}"#, 0.8),
            ("newMentionNotification", #"{"postId": 5, "channelId": 9}"#, 0.6),
            ("newPostNotification", #"{"postId": 5, "channelId": 9, "channelType": "channel"}"#, 0.4),
            ("quizExerciseStartedNotification", generalPayload, 0.2)
        ]
        for (type, payload, score) in cases {
            let notification = try prepared(type, payload)
            let content = await PushNotificationHandler.prepareNotification(notification, sessionID: nil)
            XCTAssertEqual(content?.relevanceScore, score, type)
            XCTAssertEqual(content?.interruptionLevel, .active, type)
        }
    }
}
