//
//  RemovedFromChannelNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 27.04.25.
//

import RswiftResources

public struct RemovedFromChannelNotification: CourseBaseNotification, Sendable {
    public var courseId: Int?
    public var courseTitle: String?
    public var courseIconUrl: String?

    public var channelModerator: String?
    public var channelName: String?
    public var channelId: Int?
}

extension RemovedFromChannelNotification: DisplayableNotification {
    public var title: String {
        switch MembershipConversation(name: channelName) {
        case .channel:
            R.string.localizable.artemisAppSingleUserNotificationTitleRemoveUserChannel()
        case .groupChat:
            R.string.localizable.artemisAppSingleUserNotificationTitleRemoveUserGroupChat()
        }
    }

    public var body: String? {
        switch MembershipConversation(name: channelName) {
        case .channel(let name):
            guard let moderator = channelModerator.nonBlank else {
                return R.string.localizable.artemisAppSingleUserNotificationTextRemoveUserChannelWithoutActor(name)
            }
            return R.string.localizable.artemisAppSingleUserNotificationTextRemoveUserChannel(name, moderator)
        case .groupChat:
            guard let course = courseTitle.nonBlank, let moderator = channelModerator.nonBlank else {
                return R.string.localizable.artemisAppSingleUserNotificationTextRemoveUserGroupChatWithoutDetails()
            }
            return R.string.localizable.artemisAppSingleUserNotificationTextRemoveUserGroupChat(course, moderator)
        }
    }
}

extension RemovedFromChannelNotification: NavigatableNotification {
    /// The conversation is no longer accessible, so this opens the conversation list of the course.
    public var relativePath: String? {
        communicationPath(courseId: courseId)
    }
}
