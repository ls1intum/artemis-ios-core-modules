//
//  PlagiarismCaseVerdictNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 27.04.25.
//

import Foundation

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
        String(localized: .plagiarismCaseVerdictTitle)
    }

    public var body: String? {
        String(localized: .plagiarismCaseVerdictBody(exerciseType ?? "", exerciseTitle ?? ""))
    }
}

extension PlagiarismCaseVerdictNotification: NavigatableNotification {
    public var relativePath: String? {
        exerciseOrCoursePath(courseId: courseId, exerciseId: exerciseId, examId: examId)
    }
}
