//
//  IrisResponseNeedsReviewNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 28.09.26.
//

public struct IrisResponseNeedsReviewNotification: CourseBaseNotification, Sendable {
    public var courseId: Int?
    public var courseTitle: String?
    public var courseIconUrl: String?

    public var postMarkdownContent: String?
    public var postCreationDate: String?
    public var postAuthorName: String?
    public var postId: Int?
    public var replyMarkdownContent: String?
    public var replyCreationDate: String?
    public var replyId: Int?
    public var replyConfidence: Double?
    public var channelName: String?
    public var channelId: Int?
}
