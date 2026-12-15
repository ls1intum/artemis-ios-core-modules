//
//  TutorialGroupUnassignedNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 27.04.25.
//

import RswiftResources

public struct TutorialGroupUnassignedNotification: CourseBaseNotification, Sendable {
    public var courseId: Int?
    public var courseTitle: String?
    public var courseIconUrl: String?

    public var groupTitle: String?
    public var groupId: Int?
    public var moderatorName: String?
}

extension TutorialGroupUnassignedNotification: DisplayableNotification {
    public var title: String {
        R.string.localizable.artemisAppSingleUserNotificationTitleTutorialGroupUnassigned()
    }

    public var body: String? {
        R.string.localizable.artemisAppSingleUserNotificationTextTutorialGroupUnassigned(groupTitle ?? "", moderatorName ?? "user")
    }
}

extension TutorialGroupUnassignedNotification: NavigatableNotification {
    public var relativePath: String? {
        coursePath(courseId: courseId)
    }
}
