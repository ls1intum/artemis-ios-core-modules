//
//  DuplicateTestCaseNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 27.04.25.
//

import RswiftResources

public struct DuplicateTestCaseNotification: CourseBaseNotification, Sendable {
    public var courseId: Int?
    public var courseTitle: String?
    public var courseIconUrl: String?

    public var exerciseId: Int?
    public var exerciseTitle: String?
    public var releaseDate: String?
    public var dueDate: String?
    public var examId: Int?
}

extension DuplicateTestCaseNotification: DisplayableNotification {
    public var title: String {
        R.string.localizable.artemisAppGroupNotificationTitleDuplicateTestCase()
    }

    public var body: String? {
        R.string.localizable.duplicateTestCaseBody(exerciseTitle ?? "")
    }
}

extension DuplicateTestCaseNotification: NavigatableNotification {
    public var relativePath: String? {
        exerciseOrCoursePath(courseId: courseId, exerciseId: exerciseId, examId: examId)
    }
}
