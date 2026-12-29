//
//  NewPostNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 23.03.25.
//

import ArtemisMarkdown
import Foundation

public struct NewPostNotification: CourseBaseNotification {
    public var courseId: Int?
    public var courseTitle: String?
    public var courseIconUrl: String?

    public let postId: Int?
    public let postMarkdownContent: String?
    public let channelId: Int?
    public let channelName: String?
    public let channelType: String?
    public let authorName: String?
    public let authorImageUrl: String?
    public let authorId: Int?
}

extension NewPostNotification {
    /// The name of the conversation. The server names a group chat after its members, which is long and says little.
    var conversationTitle: String {
        if channelType == PushNotificationConversationKind.groupChat.rawValue {
            return String(localized: .groupChat)
        }
        return channelName ?? ""
    }
}

extension NewPostNotification: DisplayableNotification {
    public var title: String {
        String(localized: .artemisAppConversationNotificationTitleNewMessage)
    }

    public var subtitle: String? {
        authorName
    }

    public var body: String? {
        postMarkdownContent?.notificationPreviewText()
    }
}

extension NewPostNotification: NavigatableNotification {
    public var relativePath: String? {
        communicationPath(courseId: courseId, conversationId: channelId)
    }
}
