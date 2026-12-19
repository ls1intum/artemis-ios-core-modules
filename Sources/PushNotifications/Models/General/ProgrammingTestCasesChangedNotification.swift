//
//  ProgrammingTestCasesChangedNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 27.04.25.
//

import Foundation

public struct ProgrammingTestCasesChangedNotification: CourseBaseNotification, Sendable {
    public var courseId: Int?
    public var courseTitle: String?
    public var courseIconUrl: String?

    public var exerciseId: Int?
    public var exerciseTitle: String?
    public var examId: Int?
}

extension ProgrammingTestCasesChangedNotification: DisplayableNotification {
    public var title: String {
        String(localized: .artemisAppGroupNotificationTitleProgrammingTestCasesChanged)
    }

    public var body: String? {
        String(localized: .artemisAppGroupNotificationTextProgrammingTestCasesChanged(courseTitle ?? "", exerciseTitle ?? ""))
    }
}

extension ProgrammingTestCasesChangedNotification: NavigatableNotification {
    public var relativePath: String? {
        exerciseOrCoursePath(courseId: courseId, exerciseId: exerciseId, examId: examId)
    }
}
