//
//  AddedToChannelNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 27.04.25.
//

import RswiftResources

public struct AddedToChannelNotification: CourseBaseNotification, Sendable {
    public var courseId: Int?
    public var courseTitle: String?
    public var courseIconUrl: String?

    public var channelModerator: String?
    public var channelName: String?
    public var channelId: Int?
}

extension AddedToChannelNotification: DisplayableNotification {
    public var title: String {
        switch MembershipConversation(name: channelName) {
        case .channel:
            R.string.localizable.artemisAppSingleUserNotificationTitleAddUserChannel()
        case .groupChat:
            R.string.localizable.artemisAppSingleUserNotificationTitleAddUserGroupChat()
        }
    }

    public var body: String? {
        switch MembershipConversation(name: channelName) {
        case .channel(let name):
            guard let moderator = channelModerator.nonBlank else {
                return R.string.localizable.artemisAppSingleUserNotificationTextAddUserChannelWithoutActor(name)
            }
            return R.string.localizable.artemisAppSingleUserNotificationTextAddUserChannel(name, moderator)
        case .groupChat:
            guard let course = courseTitle.nonBlank, let moderator = channelModerator.nonBlank else {
                return R.string.localizable.artemisAppSingleUserNotificationTextAddUserGroupChatWithoutDetails()
            }
            return R.string.localizable.artemisAppSingleUserNotificationTextAddUserGroupChat(course, moderator)
        }
    }
}

extension AddedToChannelNotification: NavigatableNotification {
    public var relativePath: String? {
        communicationPath(courseId: courseId, conversationId: channelId)
    }
}
