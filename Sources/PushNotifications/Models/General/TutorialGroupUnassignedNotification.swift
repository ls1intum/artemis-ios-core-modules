//
//  TutorialGroupUnassignedNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 27.04.25.
//

import Foundation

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
        String(localized: .artemisAppSingleUserNotificationTitleTutorialGroupUnassigned)
    }

    public var body: String? {
        String(localized: .artemisAppSingleUserNotificationTextTutorialGroupUnassigned(groupTitle ?? "", moderatorName ?? "user"))
    }
}

extension TutorialGroupUnassignedNotification: NavigatableNotification {
    public var relativePath: String? {
        coursePath(courseId: courseId)
    }
}
