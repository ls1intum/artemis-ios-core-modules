import APIClient
import SharedModels
import XCTest

final class ChannelDecodingTests: XCTestCase {
    private func decode(_ json: String) throws -> [Channel] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .customISO8601
        return try decoder.decode([Conversation].self, from: Data(json.utf8)).compactMap { $0.baseConversation as? Channel }
    }

    /// The conversation list of a course in which an editor created a channel from the feedback analysis.
    func testFeedbackDiscussionChannelIsDecodedWithTheOthers() throws {
        let channels = try decode(#"""
        [{"type": "channel", "id": 11, "creationDate": "2026-10-12T08:00:00Z", "lastMessageDate": "2026-12-18T14:03:21.512Z",
          "unreadMessagesCount": 0, "isFavorite": false, "isHidden": false, "isMuted": false, "isCreator": false, "isMember": true,
          "numberOfMembers": 120, "name": "organization", "isPublic": true, "isAnnouncementChannel": false, "isArchived": false,
          "isCourseWide": true, "hasChannelModerationRights": true, "isChannelModerator": false, "subType": "general"},
         {"type": "channel", "id": 12, "creationDate": "2026-12-01T09:30:00Z", "lastMessageDate": "2026-12-01T09:30:00Z",
          "unreadMessagesCount": 0, "isFavorite": false, "isHidden": false, "isMuted": false, "isCreator": true, "isMember": true,
          "numberOfMembers": 9, "name": "sorting-null-input", "description": "Why does the test with an empty list fail?",
          "topic": "FeedbackDiscussion", "isPublic": false, "isAnnouncementChannel": false, "isArchived": false,
          "isCourseWide": false, "hasChannelModerationRights": true, "isChannelModerator": true, "subType": "feedbackDiscussion"}]
        """#)

        XCTAssertEqual(channels.map(\.name), ["organization", "sorting-null-input"])
        XCTAssertEqual(channels.map(\.subType?.rawValue), ["general", "feedbackDiscussion"])
    }

    /// A subtype of a later server must not hide all the other conversations.
    func testChannelWithASubTypeOfALaterServerIsDecodedWithTheOthers() throws {
        let channels = try decode(#"""
        [{"type": "channel", "id": 11, "name": "organization", "subType": "general"},
         {"type": "channel", "id": 13, "name": "from-a-later-server", "subType": "addedAfterThisRelease"}]
        """#)

        XCTAssertEqual(channels.map(\.name), ["organization", "from-a-later-server"])
        XCTAssertEqual(channels.map(\.subType?.rawValue), ["general", "unknown"])
    }
}
