//
//  NewCpcPlagiarismCaseNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 27.04.25.
//

import RswiftResources

public struct NewCpcPlagiarismCaseNotification: CourseBaseNotification, Sendable {
    public var courseId: Int?
    public var courseTitle: String?
    public var courseIconUrl: String?

    public var exerciseId: Int?
    public var exerciseTitle: String?
    public var exerciseType: String?
    public var postMarkdownContent: String?
    public var examId: Int?
}

extension NewCpcPlagiarismCaseNotification: DisplayableNotification {
    public var title: String {
        R.string.localizable.newCpcPlagiarismCaseTitle()
    }

    public var body: String? {
        R.string.localizable.newCpcPlagiarismCaseBody(exerciseType ?? "", exerciseTitle ?? "")
    }
}

extension NewCpcPlagiarismCaseNotification: NavigatableNotification {
    public var relativePath: String? {
        exerciseOrCoursePath(courseId: courseId, exerciseId: exerciseId, examId: examId)
    }
}
