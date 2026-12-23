//
//  PushNotification+Communication.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 11.12.24.
//

import ArtemisMarkdown
import Foundation

extension CoursePushNotification {
    var communicationInfo: PushNotificationCommunicationInfo? {
        switch self {
        case .newAnnouncement(let notification):
            return PushNotificationCommunicationInfo(author: notification.authorName ?? "",
                                                     channel: String(localized: .announcement),
                                                     course: notification.courseTitle ?? "",
                                                     kind: .announcement,
                                                     userId: notification.authorId ?? 0,
                                                     courseId: notification.courseId ?? 0,
                                                     channelId: notification.channelId ?? 0,
                                                     messageId: notification.postId ?? 0,
                                                     postId: notification.postId,
                                                     profilePicUrl: notification.authorImageUrl,
                                                     messageContent: notification.previewText,
                                                     attachment: NotificationAttachment(markdown: notification.postMarkdownContent),
                                                     isReply: false)
        case .newAnswer(let notification):
            return PushNotificationCommunicationInfo(author: notification.replyAuthorName ?? "",
                                                     channel: notification.channelName ?? "",
                                                     course: notification.courseTitle ?? "",
                                                     userId: notification.replyAuthorId ?? 0,
                                                     courseId: notification.courseId ?? 0,
                                                     channelId: notification.channelId ?? 0,
                                                     messageId: notification.replyId ?? 0,
                                                     postId: notification.postId,
                                                     profilePicUrl: notification.replyImageUrl,
                                                     messageContent: notification.replyMarkdownContent?.notificationPreviewText() ?? "",
                                                     attachment: NotificationAttachment(markdown: notification.replyMarkdownContent),
                                                     isReply: true)
        case .newMention(let notification):
            let isReply = notification.isInAnswer
            let authorName = notification.replyAuthorName ?? notification.postAuthorName
            let markdownContent = notification.replyMarkdownContent ?? notification.postMarkdownContent
            return PushNotificationCommunicationInfo(author: authorName ?? "",
                                                     channel: notification.channelName ?? "",
                                                     course: notification.courseTitle ?? "",
                                                     userId: notification.replyAuthorId ?? 0,
                                                     courseId: notification.courseId ?? 0,
                                                     channelId: notification.channelId ?? 0,
                                                     messageId: (isReply ? notification.replyId : notification.postId) ?? 0,
                                                     postId: notification.postId,
                                                     profilePicUrl: notification.replyImageUrl,
                                                     messageContent: markdownContent?.notificationPreviewText() ?? "",
                                                     attachment: NotificationAttachment(markdown: markdownContent),
                                                     isReply: isReply)
        case .newPost(let notification):
            return PushNotificationCommunicationInfo(author: notification.authorName ?? "",
                                                     channel: notification.conversationTitle,
                                                     course: notification.courseTitle ?? "",
                                                     kind: notification.channelType.flatMap(PushNotificationConversationKind.init(rawValue:)),
                                                     userId: notification.authorId ?? 0,
                                                     courseId: notification.courseId ?? 0,
                                                     channelId: notification.channelId ?? 0,
                                                     messageId: notification.postId ?? 0,
                                                     postId: notification.postId,
                                                     profilePicUrl: notification.authorImageUrl,
                                                     messageContent: notification.postMarkdownContent?.notificationPreviewText() ?? "",
                                                     attachment: NotificationAttachment(markdown: notification.postMarkdownContent),
                                                     isReply: false)
        default:
            return nil
        }
    }
}

/// What a message was posted in, as far as the push tells.
enum PushNotificationConversationKind: String, Codable {
    case announcement
    case channel
    case groupChat
    case oneToOneChat

    /// The same symbols as in the conversation list. A one-to-one chat shows the picture of its author instead.
    var systemImage: String? {
        switch self {
        case .announcement: "megaphone.fill"
        case .channel: "number"
        case .groupChat: "person.3.fill"
        case .oneToOneChat: nil
        }
    }
}

public struct PushNotificationCommunicationInfo: Codable, Sendable {
    let author: String
    let channel: String
    let course: String
    /// `nil` for answers and mentions, whose push does not say it, and for notifications delivered by older versions.
    var kind: PushNotificationConversationKind?
    let userId: Int
    public let courseId: Int
    public let channelId: Int
    /// The notified message: the post itself, or the answer for replies.
    public let messageId: Int
    /// The root post of the thread. Optional, because notifications delivered by older versions lack it.
    public let postId: Int?
    let profilePicUrl: String?
    let messageContent: String
    /// `nil` if the message has no file to show, and for notifications delivered by older versions.
    var attachment: NotificationAttachment?
    public let isReply: Bool
}

public extension PushNotificationCommunicationInfo {
    var asData: Data {
        (try? JSONEncoder().encode(self)) ?? Data()
    }

    init(with data: Data) throws {
        self = try JSONDecoder().decode(Self.self, from: data)
    }

    /// Whether the message is from a chat with only its author. A push without a kind names such a chat after its author.
    internal var isOneToOne: Bool {
        kind == .oneToOneChat || (kind == nil && channel == author)
    }

    /// The name of the conversation for a notification, or `nil` for a one-to-one chat, which the author stands for.
    /// It carries the course, because iOS has no line of its own for it.
    internal var groupName: String? {
        if isOneToOne {
            return nil
        }
        return course.isEmpty ? channel : "\(channel) (\(course))"
    }

    /// Groups answers by the thread they belong to and other messages by their conversation.
    /// The prefixes keep post ids and conversation ids apart.
    internal var threadIdentifier: String {
        isReply ? "thread-\(postId ?? messageId)" : "conversation-\(channelId)"
    }
}
