//
//  AttachmentChangedNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 28.03.25.
//

import RswiftResources

public struct AttachmentChangedNotification: CourseBaseNotification, Sendable {
    public var courseId: Int?
    public var courseTitle: String?
    public var courseIconUrl: String?

    public var attachmentName: String?
    public var exerciseOrLectureName: String?
    public var exerciseId: Int?
    public var lectureId: Int?
}

extension AttachmentChangedNotification: DisplayableNotification {
    public var title: String {
        R.string.localizable.artemisAppGroupNotificationTitleAttachmentChange()
    }

    public var subtitle: String? {
        exerciseOrLectureName
    }

    public var body: String? {
        R.string.localizable.attatchmentChangedBody(attachmentName ?? "attachment")
    }
}

extension AttachmentChangedNotification: NavigatableNotification {
    /// The same precedence as the server: the exercise, else the lecture, else the course.
    public var relativePath: String? {
        if exerciseId != nil {
            return exercisePath(courseId: courseId, exerciseId: exerciseId)
        }
        return lecturePath(courseId: courseId, lectureId: lectureId)
    }
}
