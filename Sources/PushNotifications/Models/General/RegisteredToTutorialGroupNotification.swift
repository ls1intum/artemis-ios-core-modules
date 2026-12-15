//
//  RegisteredToTutorialGroupNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 27.04.25.
//

import RswiftResources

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
        R.string.localizable.artemisAppSingleUserNotificationTitleTutorialGroupRegistrationStudent()
    }

    public var body: String? {
        R.string.localizable.artemisAppSingleUserNotificationTextTutorialGroupRegistrationStudent(groupTitle ?? "", moderatorName ?? "user")
    }
}

extension RegisteredToTutorialGroupNotification: NavigatableNotification {
    public var relativePath: String? {
        coursePath(courseId: courseId)
    }
}
