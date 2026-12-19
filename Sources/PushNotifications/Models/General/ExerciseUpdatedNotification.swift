//
//  ExerciseUpdatedNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 28.03.25.
//

import Foundation

public struct ExerciseUpdatedNotification: CourseBaseNotification, Sendable {
    public var courseId: Int?
    public var courseTitle: String?
    public var courseIconUrl: String?

    public var exerciseId: Int?
    public var exerciseTitle: String?
}

extension ExerciseUpdatedNotification: DisplayableNotification {
    public var title: String {
        String(localized: .artemisAppGroupNotificationTitleExerciseUpdated)
    }

    public var body: String? {
        String(localized: .exerciseUpdatedBody(exerciseTitle ?? ""))
    }
}

extension ExerciseUpdatedNotification: NavigatableNotification {
    public var relativePath: String? {
        exercisePath(courseId: courseId, exerciseId: exerciseId)
    }
}
