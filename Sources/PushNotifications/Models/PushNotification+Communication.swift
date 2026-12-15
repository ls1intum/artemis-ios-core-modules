//
//  PushNotification+Communication.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 11.12.24.
//

import ArtemisMarkdown
import Foundation
import RswiftResources

extension CoursePushNotification {
    var communicationInfo: PushNotificationCommunicationInfo? {
        switch self {
        case .newAnnouncement(let notification):
            return PushNotificationCommunicationInfo(author: notification.authorName ?? "",
                                                     channel: R.string.localizable.artemisAppGroupNotificationTitleNewAnnouncementPost(),
                                                     course: notification.courseTitle ?? "",
                                                     userId: notification.authorId ?? 0,
                                                     courseId: notification.courseId ?? 0,
                                                     channelId: notification.channelId ?? 0,
                                                     messageId: notification.postId ?? 0,
                                                     postId: notification.postId,
                                                     profilePicUrl: notification.authorImageUrl,
                                                     messageContent: notification.previewText,
                                                     isReply: false)
        case .newAnswer(let notification):
            return PushNotificationCommunicationInfo(author: R.string.localizable.repliedTo(notification.replyAuthorName ?? "", notification.postAuthorName ?? ""),
                                                     channel: notification.channelName ?? "",
                                                     course: notification.courseTitle ?? "",
                                                     userId: notification.replyAuthorId ?? 0,
                                                     courseId: notification.courseId ?? 0,
                                                     channelId: notification.channelId ?? 0,
                                                     messageId: notification.replyId ?? 0,
                                                     postId: notification.postId,
                                                     profilePicUrl: notification.replyImageUrl,
                                                     messageContent: notification.replyMarkdownContent?.notificationPreviewText() ?? "",
                                                     isReply: true)
        case .newMention(let notification):
            let isReply = notification.replyId != nil
            let authorName = notification.replyAuthorName ?? notification.postAuthorName
            return PushNotificationCommunicationInfo(author: authorName ?? "",
                                                     channel: notification.channelName ?? "",
                                                     course: notification.courseTitle ?? "",
                                                     userId: notification.replyAuthorId ?? 0,
                                                     courseId: notification.courseId ?? 0,
                                                     channelId: notification.channelId ?? 0,
                                                     messageId: (isReply ? notification.replyId : notification.postId) ?? 0,
                                                     postId: notification.postId,
                                                     profilePicUrl: notification.replyImageUrl,
                                                     messageContent: (notification.replyMarkdownContent ?? notification.postMarkdownContent)?.notificationPreviewText() ?? "",
                                                     isReply: isReply)
        case .newPost(let notification):
            return PushNotificationCommunicationInfo(author: notification.authorName ?? "",
                                                     channel: notification.channelName ?? "",
                                                     course: notification.courseTitle ?? "",
                                                     userId: notification.authorId ?? 0,
                                                     courseId: notification.courseId ?? 0,
                                                     channelId: notification.channelId ?? 0,
                                                     messageId: notification.postId ?? 0,
                                                     postId: notification.postId,
                                                     profilePicUrl: notification.authorImageUrl,
                                                     messageContent: notification.postMarkdownContent?.notificationPreviewText() ?? "",
                                                     isReply: false)
        default:
            return nil
        }
    }
}

public struct PushNotificationCommunicationInfo: Codable, Sendable {
    let author: String
    let channel: String
    let course: String
    let userId: Int
    public let courseId: Int
    public let channelId: Int
    /// The notified message: the post itself, or the answer for replies.
    public let messageId: Int
    /// The root post of the thread. Optional, because notifications delivered by older versions lack it.
    public let postId: Int?
    let profilePicUrl: String?
    let messageContent: String
    public let isReply: Bool
}

public extension PushNotificationCommunicationInfo {
    var asData: Data {
        (try? JSONEncoder().encode(self)) ?? Data()
    }

    init(with data: Data) throws {
        self = try JSONDecoder().decode(Self.self, from: data)
    }

    /// Groups answers by the thread they belong to and other messages by their conversation.
    /// The prefixes keep post ids and conversation ids apart.
    internal var threadIdentifier: String {
        isReply ? "thread-\(postId ?? messageId)" : "conversation-\(channelId)"
    }
}
