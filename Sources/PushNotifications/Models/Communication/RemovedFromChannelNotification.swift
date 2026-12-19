//
//  RemovedFromChannelNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 27.04.25.
//

import Foundation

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
            String(localized: .artemisAppSingleUserNotificationTitleRemoveUserChannel)
        case .groupChat:
            String(localized: .artemisAppSingleUserNotificationTitleRemoveUserGroupChat)
        }
    }

    public var body: String? {
        switch MembershipConversation(name: channelName) {
        case .channel(let name):
            guard let moderator = channelModerator.nonBlank else {
                return String(localized: .artemisAppSingleUserNotificationTextRemoveUserChannelWithoutActor(name))
            }
            return String(localized: .artemisAppSingleUserNotificationTextRemoveUserChannel(name, moderator))
        case .groupChat:
            guard let course = courseTitle.nonBlank, let moderator = channelModerator.nonBlank else {
                return String(localized: .artemisAppSingleUserNotificationTextRemoveUserGroupChatWithoutDetails)
            }
            return String(localized: .artemisAppSingleUserNotificationTextRemoveUserGroupChat(course, moderator))
        }
    }
}

extension RemovedFromChannelNotification: NavigatableNotification {
    /// The conversation is no longer accessible, so this opens the conversation list of the course.
    public var relativePath: String? {
        communicationPath(courseId: courseId)
    }
}
