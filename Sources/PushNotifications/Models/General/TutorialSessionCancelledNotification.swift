//
//  TutorialSessionCancelledNotification.swift
//  ArtemisCore
//

import Foundation

public struct TutorialSessionCancelledNotification: CourseBaseNotification, Sendable {
    public var courseId: Int?
    public var courseTitle: String?
    public var courseIconUrl: String?

    public var groupTitle: String?
    public var groupId: Int?
    /// One or more dates that the server has already formatted in the time zone of the course.
    public var sessionDates: String?
    /// Why the sessions were cancelled.
    public var notificationText: String?
}

extension TutorialSessionCancelledNotification: DisplayableNotification {
    public var title: String {
        String(localized: .artemisAppTutorialGroupNotificationTitleTutorialGroupSessionCancelled)
    }

    public var body: String? {
        guard let groupTitle = groupTitle.nonBlank, let sessionDates = sessionDates.nonBlank else { return nil }
        guard let reason = notificationText.nonBlank else {
            return String(localized: .artemisAppTutorialGroupNotificationTextTutorialGroupSessionCancelled(groupTitle, sessionDates))
        }
        return String(localized: .artemisAppTutorialGroupNotificationTextTutorialGroupSessionCancelledWithReason(groupTitle, sessionDates, reason))
    }
}

extension TutorialSessionCancelledNotification: NavigatableNotification {
    /// The app has no screen for a tutorial group, so this opens the course.
    public var relativePath: String? {
        coursePath(courseId: courseId)
    }
}
