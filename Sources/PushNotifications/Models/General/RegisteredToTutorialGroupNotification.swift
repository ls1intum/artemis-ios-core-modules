//
//  RegisteredToTutorialGroupNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 27.04.25.
//

import Foundation

public struct RegisteredToTutorialGroupNotification: CourseBaseNotification, Sendable {
    public var courseId: Int?
    public var courseTitle: String?
    public var courseIconUrl: String?

    public var groupTitle: String?
    public var groupId: Int?
    public var moderatorName: String?
}

extension RegisteredToTutorialGroupNotification: DisplayableNotification {
    public var title: String {
        String(localized: .artemisAppSingleUserNotificationTitleTutorialGroupRegistrationStudent)
    }

    public var body: String? {
        String(localized: .artemisAppSingleUserNotificationTextTutorialGroupRegistrationStudent(groupTitle ?? "", moderatorName ?? "user"))
    }
}

extension RegisteredToTutorialGroupNotification: NavigatableNotification {
    public var relativePath: String? {
        coursePath(courseId: courseId)
    }
}
