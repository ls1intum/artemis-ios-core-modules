//
//  NewAnnouncementNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 28.03.25.
//

import ArtemisMarkdown
import Foundation
import RswiftResources

public struct NewAnnouncementNotification: CourseBaseNotification, Sendable {
    public var courseId: Int?
    public var courseTitle: String?
    public var courseIconUrl: String?

    public var postId: Int?
    public var postTitle: String?
    public var postMarkdownContent: String?
    public var authorName: String?
    public var authorImageUrl: String?
    public var authorId: Int?
    public var channelId: Int?
}

extension NewAnnouncementNotification {
    /// Title and text of the announcement as plain text, without an empty first line when there is no title.
    var previewText: String {
        let title = postTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        // The body keeps its whitespace, e.g. the indentation of code.
        let body = postMarkdownContent?.notificationPreviewText()
        return [title, body]
            .compactMap { $0 }
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n")
    }
}

extension NewAnnouncementNotification: DisplayableNotification {
    public var title: String {
        R.string.localizable.newAnnouncementSettingsName()
    }

    public var body: String? {
        previewText
    }
}

extension NewAnnouncementNotification: NavigatableNotification {
    public var relativePath: String? {
        communicationPath(courseId: courseId, conversationId: channelId)
    }
}
