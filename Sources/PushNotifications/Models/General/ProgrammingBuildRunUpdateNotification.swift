//
//  ProgrammingBuildRunUpdateNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 27.04.25.
//

import RswiftResources

public struct ProgrammingBuildRunUpdateNotification: CourseBaseNotification, Sendable {
    public var courseId: Int?
    public var courseTitle: String?
    public var courseIconUrl: String?

    public var exerciseId: Int?
    public var exerciseTitle: String?
    public var examId: Int?
}

extension ProgrammingBuildRunUpdateNotification: DisplayableNotification {
    public var title: String {
        R.string.localizable.programmingBuildRunUpdateTitle()
    }

    public var body: String? {
        R.string.localizable.programmingBuildRunUpdateBody(exerciseTitle ?? "")
    }
}

extension ProgrammingBuildRunUpdateNotification: NavigatableNotification {
    public var relativePath: String? {
        exerciseOrCoursePath(courseId: courseId, exerciseId: exerciseId, examId: examId)
    }
}
