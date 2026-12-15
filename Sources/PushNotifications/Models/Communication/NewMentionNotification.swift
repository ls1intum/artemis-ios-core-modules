//
//  NewMentionNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 28.03.25.
//

import ArtemisMarkdown
import RswiftResources

public struct NewMentionNotification: CourseBaseNotification, Sendable {
    public var courseId: Int?
    public var courseTitle: String?
    public var courseIconUrl: String?

    public var postMarkdownContent: String?
    public var postCreationDate: String?
    public var postAuthorName: String?
    public var postId: Int?
    public var replyMarkdownContent: String?
    public var replyCreationDate: String?
    public var replyAuthorName: String?
    public var replyAuthorId: Int?
    public var replyImageUrl: String?
    public var replyId: Int?
    public var channelName: String?
    public var channelId: Int?
}

extension NewMentionNotification {
    /// Whether the mention is in an answer of a thread rather than in a message of the conversation.
    var isInAnswer: Bool {
        replyId != nil
    }
}

extension NewMentionNotification: DisplayableNotification {
    public var title: String {
        R.string.localizable.newMentionSettingsName()
    }

    public var body: String? {
        (replyMarkdownContent ?? postMarkdownContent)?.notificationPreviewText()
    }
}

extension NewMentionNotification: NavigatableNotification {
    public var relativePath: String? {
        // A focus post makes the app open the thread of that post.
        communicationPath(courseId: courseId, conversationId: channelId, threadId: isInAnswer ? postId : nil)
    }
}
