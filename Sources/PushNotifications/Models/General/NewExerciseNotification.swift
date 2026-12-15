//
//  NewExerciseNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 28.03.25.
//

import RswiftResources

public struct NewExerciseNotification: CourseBaseNotification, Sendable {
    public var courseId: Int?
    public var courseTitle: String?
    public var courseIconUrl: String?

    public var exerciseId: Int?
    public var exerciseTitle: String?
    public var difficulty: String?
    public var releaseDate: String?
    public var dueDate: String?
    public var numberOfPoints: Int?
}

extension NewExerciseNotification: DisplayableNotification {
    public var title: String {
        R.string.localizable.artemisAppGroupNotificationTitleExerciseReleased()
    }

    public var body: String? {
        R.string.localizable.artemisAppGroupNotificationTextExerciseReleased(exerciseTitle ?? "")
    }
}

extension NewExerciseNotification: NavigatableNotification {
    public var relativePath: String? {
        exercisePath(courseId: courseId, exerciseId: exerciseId)
    }
}
