import XCTest
@testable import PushNotifications

/// An answer from a notification must go to the root post of its thread, and answers of one thread must share one
/// notification stack. Answer notifications used the answer's own id for both, so quick replies went to a post that
/// does not exist and every answer got its own stack.
final class ReplyThreadMetadataTests: XCTestCase {

    private func info(_ type: String, _ payload: String) throws -> PushNotificationCommunicationInfo {
        let body = """
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "\(type)", "notificationId": 1, "courseId": 3,
          "category": "COMMUNICATION", "status": "UNSEEN", "courseTitle": "Course",
          "payload": \(payload)}}
        """
        let notification = try JSONDecoder().decode(PushNotification.self, from: Data(body.utf8))
        return try XCTUnwrap(XCTUnwrap(notification.courseNotificationDTO).communicationInfo)
    }

    private func userInfo(_ info: Data, target: String? = nil) -> [AnyHashable: Any] {
        var userInfo: [AnyHashable: Any] = [PushNotificationUserInfoKeys.communicationInfo: info]
        userInfo[PushNotificationUserInfoKeys.target] = target
        return userInfo
    }

    // MARK: - Metadata

    func testAnswerKeepsAnswerAsMessageAndRootAsPost() throws {
        let answer = try info("newAnswerNotification", #"{"postId": 51, "replyId": 17, "channelId": 275}"#)
        XCTAssertEqual(answer.messageId, 17)
        XCTAssertEqual(answer.postId, 51)
        XCTAssertTrue(answer.isReply)
        XCTAssertEqual(answer.threadIdentifier, "thread-51")
    }

    func testReplyMentionGroupsByRootPost() throws {
        let mention = try info("newMentionNotification", #"{"postId": 51, "replyId": 18, "channelId": 275}"#)
        XCTAssertEqual(mention.messageId, 18)
        XCTAssertEqual(mention.postId, 51)
        XCTAssertEqual(mention.threadIdentifier, "thread-51")
    }

    func testTopLevelMentionGroupsByConversation() throws {
        let mention = try info("newMentionNotification", #"{"postId": 51, "channelId": 275}"#)
        XCTAssertFalse(mention.isReply)
        XCTAssertEqual(mention.messageId, 51)
        XCTAssertEqual(mention.threadIdentifier, "conversation-275")
    }

    func testPostGroupsByConversation() throws {
        let post = try info("newPostNotification", #"{"postId": 51, "channelId": 275}"#)
        XCTAssertEqual(post.postId, 51)
        XCTAssertEqual(post.threadIdentifier, "conversation-275")
    }

    func testConversationAndThreadWithSameIdDoNotShareAStack() throws {
        let post = try info("newPostNotification", #"{"postId": 9, "channelId": 51}"#)
        let answer = try info("newAnswerNotification", #"{"postId": 51, "replyId": 60, "channelId": 275}"#)
        XCTAssertNotEqual(post.threadIdentifier, answer.threadIdentifier)
    }

    // MARK: - Compatibility with already delivered notifications

    func testDecodesStoredInfoWithoutPostId() throws {
        let stored = Data(#"""
        {"author": "A", "channel": "c", "course": "C", "userId": 1, "courseId": 3, "channelId": 275,
         "messageId": 17, "messageContent": "x", "isReply": true}
        """#.utf8)
        let decoded = try PushNotificationCommunicationInfo(with: stored)
        XCTAssertNil(decoded.postId)
        XCTAssertEqual(decoded.threadIdentifier, "thread-17")
    }

    func testDecodesStoredInfoWithNullPostId() throws {
        let stored = Data(#"""
        {"author": "A", "channel": "c", "course": "C", "userId": 1, "courseId": 3, "channelId": 275,
         "messageId": 17, "postId": null, "messageContent": "x", "isReply": true}
        """#.utf8)
        XCTAssertNil(try PushNotificationCommunicationInfo(with: stored).postId)
    }

    // MARK: - Parent post

    func testParentIsRootPostWhenKnown() throws {
        let answer = try info("newAnswerNotification", #"{"postId": 51, "replyId": 17, "channelId": 275}"#)
        XCTAssertEqual(PushNotificationResponseHandler.parentPostId(info: answer, userInfo: userInfo(answer.asData)), 51)
    }

    func testParentOfOlderAnswerComesFromTarget() throws {
        let stored = try PushNotificationCommunicationInfo(with: Data(#"""
        {"author": "A", "channel": "c", "course": "C", "userId": 1, "courseId": 3, "channelId": 275,
         "messageId": 17, "messageContent": "x", "isReply": true}
        """#.utf8))
        let target = "courses/3/communication?conversationId=275&focusPostId=51&conversationName=c"
        XCTAssertEqual(PushNotificationResponseHandler.parentPostId(info: stored, userInfo: userInfo(stored.asData, target: target)), 51)
    }

    func testParentOfOlderAnswerWithoutTargetIsUnknown() throws {
        let stored = try PushNotificationCommunicationInfo(with: Data(#"""
        {"author": "A", "channel": "c", "course": "C", "userId": 1, "courseId": 3, "channelId": 275,
         "messageId": 17, "messageContent": "x", "isReply": true}
        """#.utf8))
        XCTAssertNil(PushNotificationResponseHandler.parentPostId(info: stored, userInfo: userInfo(stored.asData)))
        let malformed = userInfo(stored.asData, target: "courses/3/communication?focusPostId=abc")
        XCTAssertNil(PushNotificationResponseHandler.parentPostId(info: stored, userInfo: malformed))
        let negative = userInfo(stored.asData, target: "courses/3/communication?focusPostId=-4")
        XCTAssertNil(PushNotificationResponseHandler.parentPostId(info: stored, userInfo: negative))
    }

    func testParentOfOlderTopLevelMessageIsTheMessage() throws {
        let stored = try PushNotificationCommunicationInfo(with: Data(#"""
        {"author": "A", "channel": "c", "course": "C", "userId": 1, "courseId": 3, "channelId": 275,
         "messageId": 51, "messageContent": "x", "isReply": false}
        """#.utf8))
        XCTAssertEqual(PushNotificationResponseHandler.parentPostId(info: stored, userInfo: userInfo(stored.asData)), 51)
    }

    func testParentIsUnknownForZeroIds() throws {
        let post = try info("newPostNotification", #"{"channelId": 275}"#)
        XCTAssertNil(post.postId)
        XCTAssertEqual(post.messageId, 0)
        XCTAssertNil(PushNotificationResponseHandler.parentPostId(info: post, userInfo: userInfo(post.asData)))
        let zero = try info("newPostNotification", #"{"postId": 0, "channelId": 275}"#)
        XCTAssertNil(PushNotificationResponseHandler.parentPostId(info: zero, userInfo: userInfo(zero.asData)))
    }

    // MARK: - Local notifications

    func testPreparedContentIsGroupedWithoutIntent() async throws {
        let body = """
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "newAnswerNotification", "notificationId": 1, "courseId": 3,
          "category": "COMMUNICATION", "status": "UNSEEN", "courseTitle": "Course",
          "payload": {"postId": 51, "replyId": 17, "channelId": 275}}}
        """
        let notification = try JSONDecoder().decode(PushNotification.self, from: Data(body.utf8))
        let content = await PushNotificationHandler.prepareNotification(notification, sessionID: nil)
        XCTAssertEqual(content?.threadIdentifier, "thread-51")
    }

    // MARK: - Precedence and round trip

    func testRootPostWinsOverConflictingTarget() throws {
        let answer = try info("newAnswerNotification", #"{"postId": 51, "replyId": 17, "channelId": 275}"#)
        let target = "courses/3/communication?conversationId=275&focusPostId=99"
        XCTAssertEqual(PushNotificationResponseHandler.parentPostId(info: answer, userInfo: userInfo(answer.asData, target: target)), 51)
    }

    func testTopLevelMessageIgnoresConflictingTarget() throws {
        let stored = try PushNotificationCommunicationInfo(with: Data(#"""
        {"author": "A", "channel": "c", "course": "C", "userId": 1, "courseId": 3, "channelId": 275,
         "messageId": 51, "messageContent": "x", "isReply": false}
        """#.utf8))
        let target = "courses/3/communication?conversationId=275&focusPostId=99"
        XCTAssertEqual(PushNotificationResponseHandler.parentPostId(info: stored, userInfo: userInfo(stored.asData, target: target)), 51)
    }

    func testPostIdSurvivesEncodingRoundTrip() throws {
        let answer = try info("newAnswerNotification", #"{"postId": 51, "replyId": 17, "channelId": 275}"#)
        XCTAssertEqual(try PushNotificationCommunicationInfo(with: answer.asData).postId, 51)
    }
}
