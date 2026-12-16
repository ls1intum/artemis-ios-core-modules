//
//  NewExerciseNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 28.03.25.
//

import Foundation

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
        String(localized: .artemisAppGroupNotificationTitleExerciseReleased)
    }

    public var body: String? {
        String(localized: .artemisAppGroupNotificationTextExerciseReleased(exerciseTitle ?? ""))
    }
}

extension NewExerciseNotification: NavigatableNotification {
    public var relativePath: String? {
        exercisePath(courseId: courseId, exerciseId: exerciseId)
    }
}
