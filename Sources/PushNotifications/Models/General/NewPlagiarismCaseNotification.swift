//
//  NewPlagiarismCaseNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 27.04.25.
//

import Foundation

public struct NewPlagiarismCaseNotification: CourseBaseNotification, Sendable {
    public var courseId: Int?
    public var courseTitle: String?
    public var courseIconUrl: String?

    public var exerciseId: Int?
    public var exerciseTitle: String?
    public var exerciseType: String?
    public var postMarkdownContent: String?
    public var examId: Int?
}

extension NewPlagiarismCaseNotification: DisplayableNotification {
    public var title: String {
        String(localized: .newPlagiarismCaseTitle)
    }

    public var body: String? {
        String(localized: .newPlagiarismCaseBody(exerciseType ?? "", exerciseTitle ?? ""))
    }
}

extension NewPlagiarismCaseNotification: NavigatableNotification {
    public var relativePath: String? {
        exerciseOrCoursePath(courseId: courseId, exerciseId: exerciseId, examId: examId)
    }
}
