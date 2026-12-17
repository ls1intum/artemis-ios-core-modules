//
//  AddedToChannelNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 27.04.25.
//

import Foundation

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
            String(localized: .artemisAppSingleUserNotificationTitleAddUserChannel)
        case .groupChat:
            String(localized: .artemisAppSingleUserNotificationTitleAddUserGroupChat)
        }
    }

    public var body: String? {
        switch MembershipConversation(name: channelName) {
        case .channel(let name):
            guard let moderator = channelModerator.nonBlank else {
                return String(localized: .artemisAppSingleUserNotificationTextAddUserChannelWithoutActor(name))
            }
            return String(localized: .artemisAppSingleUserNotificationTextAddUserChannel(name, moderator))
        case .groupChat:
            guard let course = courseTitle.nonBlank, let moderator = channelModerator.nonBlank else {
                return String(localized: .artemisAppSingleUserNotificationTextAddUserGroupChatWithoutDetails)
            }
            return String(localized: .artemisAppSingleUserNotificationTextAddUserGroupChat(course, moderator))
        }
    }
}

extension AddedToChannelNotification: NavigatableNotification {
    public var relativePath: String? {
        communicationPath(courseId: courseId, conversationId: channelId)
    }
}
