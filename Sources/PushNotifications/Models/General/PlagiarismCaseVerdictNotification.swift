//
//  PlagiarismCaseVerdictNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 27.04.25.
//

import RswiftResources

public struct PlagiarismCaseVerdictNotification: CourseBaseNotification, Sendable {
    public var courseId: Int?
    public var courseTitle: String?
    public var courseIconUrl: String?

    public var exerciseId: Int?
    public var exerciseTitle: String?
    public var exerciseType: String?
    public var verdict: String?
    public var examId: Int?
}

extension PlagiarismCaseVerdictNotification: DisplayableNotification {
    public var title: String {
        R.string.localizable.plagiarismCaseVerdictTitle()
    }

    public var body: String? {
        R.string.localizable.plagiarismCaseVerdictBody(exerciseType ?? "", exerciseTitle ?? "")
    }
}

extension PlagiarismCaseVerdictNotification: NavigatableNotification {
    public var relativePath: String? {
        exerciseOrCoursePath(courseId: courseId, exerciseId: exerciseId, examId: examId)
    }
}
