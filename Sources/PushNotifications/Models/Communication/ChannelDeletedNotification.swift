//
//  ChannelDeletedNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 27.04.25.
//

import RswiftResources

public struct ChannelDeletedNotification: CourseBaseNotification, Sendable {
    public var courseId: Int?
    public var courseTitle: String?
    public var courseIconUrl: String?

    public var deletingUser: String?
    public var channelName: String?
}

extension ChannelDeletedNotification: DisplayableNotification {
    public var title: String {
        switch MembershipConversation(name: channelName) {
        case .channel:
            R.string.localizable.artemisAppSingleUserNotificationTitleDeleteChannel()
        case .groupChat:
            R.string.localizable.artemisAppSingleUserNotificationTitleDeleteGroupChat()
        }
    }

    public var body: String? {
        switch MembershipConversation(name: channelName) {
        case .channel(let name):
            guard let deletingUser = deletingUser.nonBlank else {
                return R.string.localizable.artemisAppSingleUserNotificationTextDeleteChannelWithoutActor(name)
            }
            return R.string.localizable.artemisAppSingleUserNotificationTextDeleteChannel(name, deletingUser)
        case .groupChat:
            guard let course = courseTitle.nonBlank, let deletingUser = deletingUser.nonBlank else {
                return R.string.localizable.artemisAppSingleUserNotificationTextDeleteGroupChatWithoutDetails()
            }
            return R.string.localizable.artemisAppSingleUserNotificationTextDeleteGroupChat(course, deletingUser)
        }
    }
}

extension ChannelDeletedNotification: NavigatableNotification {
    /// The conversation no longer exists, so this opens the conversation list of the course.
    public var relativePath: String? {
        communicationPath(courseId: courseId)
    }
}
