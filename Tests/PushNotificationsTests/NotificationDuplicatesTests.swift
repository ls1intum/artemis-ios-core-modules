import os
import UserNotifications
import XCTest
@testable import PushNotifications

/// An announcement that mentions the user arrives as two pushes for the same post, in no fixed order. The user must see
/// it once, as an announcement, and hear it once.
final class NotificationDuplicatesTests: XCTestCase {

    private let session = UUID()

    private func content(_ type: String, _ payload: String, session: UUID? = nil) async throws -> UNMutableNotificationContent {
        let body = """
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "\(type)", "notificationId": 1, "courseId": 3,
          "category": "COMMUNICATION", "status": "UNSEEN", "courseTitle": "Course",
          "payload": \(payload)}}
        """
        let notification = try JSONDecoder().decode(PushNotification.self, from: Data(body.utf8))
        let content = await PushNotificationHandler.prepareNotification(notification, sessionID: session ?? self.session)
        return try XCTUnwrap(content)
    }

    private func announcement() async throws -> UNMutableNotificationContent {
        try await content("newAnnouncementNotification", """
        {"postId": 51, "channelId": 2, "authorName": "Test User", "postTitle": "Lorem", "postMarkdownContent": "ipsum"}
        """)
    }

    private func mention(_ ids: String = #""postId": 51"#, session: UUID? = nil) async throws -> UNMutableNotificationContent {
        try await content("newMentionNotification", """
        {\(ids), "channelId": 2, "channelName": "news", "replyAuthorName": "Test User", "postMarkdownContent": "ipsum"}
        """, session: session)
    }

    private func request(_ identifier: String, _ content: UNNotificationContent) -> UNNotificationRequest {
        UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
    }

    private func isAnnouncement(_ content: UNNotificationContent) -> Bool {
        content.categoryIdentifier == PushNotificationHandler.announcementCategory().identifier
            && PushNotificationResponseHandler.getCommunicationInfo(userInfo: content.userInfo)?.kind == .announcement
    }

    // MARK: - Order of the pushes

    func testAnnouncementTakesThePlaceOfTheMention() async throws {
        let delivered = [request("mention", try await mention())]
        let merged = await NotificationDuplicates().merge(try await announcement(), identifier: "announcement") { delivered }

        XCTAssertTrue(isAnnouncement(merged.content))
        XCTAssertEqual(merged.replacedIdentifiers, ["mention"])
        XCTAssertNil(merged.content.sound)
        XCTAssertEqual(merged.content.interruptionLevel, .passive)
    }

    func testMentionAfterTheAnnouncementStillShowsTheAnnouncement() async throws {
        let earlier = try await announcement()
        let merged = await NotificationDuplicates().merge(try await mention(), identifier: "mention") {
            [self.request("announcement", earlier)]
        }

        XCTAssertTrue(isAnnouncement(merged.content))
        XCTAssertEqual(merged.content.body, earlier.body)
        XCTAssertEqual(merged.content.threadIdentifier, earlier.threadIdentifier)
        XCTAssertEqual(PushNotificationResponseHandler.getTarget(userInfo: merged.content.userInfo),
                       PushNotificationResponseHandler.getTarget(userInfo: earlier.userInfo))
        XCTAssertEqual(merged.replacedIdentifiers, ["announcement"])
        XCTAssertNil(merged.content.sound)
    }

    func testWaitsForTheEarlierNotificationThatIsStillPrepared() async throws {
        let duplicates = NotificationDuplicates(maximumWait: .seconds(30), pollInterval: .milliseconds(1))
        let first = await duplicates.merge(try await announcement(), identifier: "announcement") { [] }
        XCTAssertNotNil(first.content.sound)

        let earlier = request("announcement", first.content)
        let queries = OSAllocatedUnfairLock(initialState: 0)
        let merged = await duplicates.merge(try await mention(), identifier: "mention") {
            let query = queries.withLock { count in
                count += 1
                return count
            }
            return query < 3 ? [] : [earlier]
        }

        XCTAssertTrue(isAnnouncement(merged.content))
        XCTAssertEqual(merged.replacedIdentifiers, ["announcement"])
    }

    /// The announcement took longer than the mention waits, so both would stay and ring.
    func testLateNotificationReplacesTheOneThatStoppedWaiting() async throws {
        let duplicates = NotificationDuplicates(maximumWait: .zero, pollInterval: .milliseconds(1))
        let slow = await duplicates.merge(try await announcement(), identifier: "announcement") { [] }
        let impatient = await duplicates.merge(try await mention(), identifier: "mention") { [] }
        XCTAssertNotNil(impatient.content.sound)

        let delivered = [request("mention", impatient.content)]
        let merged = await duplicates.merge(slow.content, identifier: "announcement", waits: false) { delivered }

        XCTAssertIdentical(merged.content, slow.content)
        XCTAssertEqual(merged.replacedIdentifiers, ["mention"])
        XCTAssertNil(merged.content.sound)
    }

    func testSecondPushIsSilentAfterTheUserClearedTheFirst() async throws {
        let duplicates = NotificationDuplicates(maximumWait: .seconds(60), pollInterval: .seconds(60))
        let first = await duplicates.merge(try await announcement(), identifier: "announcement") { [] }
        _ = duplicates.deliver(first.content, identifier: "announcement")

        let second = await duplicates.merge(try await mention(), identifier: "mention") { [] }

        XCTAssertNil(second.content.sound)
        XCTAssertTrue(second.replacedIdentifiers.isEmpty)
    }

    func testOnlyOneAlertsWhenBothAreDeliveredAtTheSameTime() async throws {
        let duplicates = NotificationDuplicates(maximumWait: .zero, pollInterval: .milliseconds(1))
        let first = await duplicates.merge(try await announcement(), identifier: "announcement") { [] }
        let second = await duplicates.merge(try await mention(), identifier: "mention") { [] }

        XCTAssertNotNil(duplicates.deliver(first.content, identifier: "announcement").sound)
        let silent = duplicates.deliver(second.content, identifier: "mention")

        XCTAssertNil(silent.sound)
        XCTAssertEqual(silent.interruptionLevel, .passive)
    }

    func testOnlyOneAlertsWhenTheTimeRunsOutBeforeTheFirstMerge() async throws {
        let duplicates = NotificationDuplicates()
        let first = try await announcement()
        let second = try await mention()

        XCTAssertNotNil(duplicates.deliver(first, identifier: "announcement").sound)
        XCTAssertNil(duplicates.deliver(second, identifier: "mention").sound)
    }

    func testOneOfTwoNotificationsAlerts() async throws {
        let loud = try await mention()
        let first = [request("loud", loud)]
        let silent = await NotificationDuplicates().merge(try await mention(), identifier: "silent") { first }
        XCTAssertNil(silent.content.sound)

        let second = [request("silent", silent.content)]
        let merged = await NotificationDuplicates().merge(try await announcement(), identifier: "announcement") { second }

        XCTAssertNotNil(merged.content.sound)
        XCTAssertEqual(merged.content.interruptionLevel, .active)
    }

    // MARK: - Different messages

    func testOtherMessagesStayAndKeepTheirSound() async throws {
        let others = [
            request("otherPost", try await mention(#""postId": 52"#)),
            // An answer with the number of the post.
            request("answer", try await mention(#""postId": 40, "replyId": 51"#)),
            request("otherSession", try await mention(session: UUID()))
        ]
        let merged = await NotificationDuplicates().merge(try await announcement(), identifier: "announcement") { others }

        XCTAssertTrue(merged.replacedIdentifiers.isEmpty)
        XCTAssertNotNil(merged.content.sound)
    }

    func testMessagesWithoutAnIdentityAreNeverTheSame() async throws {
        let delivered = [request("first", try await mention(#""postId": 0"#))]
        let merged = await NotificationDuplicates().merge(try await mention(#""postId": 0"#), identifier: "second") { delivered }

        XCTAssertTrue(merged.replacedIdentifiers.isEmpty)
        XCTAssertNotNil(merged.content.sound)
    }

    func testTheSameNotificationIsNoDuplicateOfItself() async throws {
        let content = try await announcement()
        let delivered = [request("announcement", content)]
        let merged = await NotificationDuplicates().merge(content, identifier: "announcement") { delivered }

        XCTAssertTrue(merged.replacedIdentifiers.isEmpty)
        XCTAssertNotNil(merged.content.sound)
    }
}
