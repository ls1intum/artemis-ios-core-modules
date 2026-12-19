//
//  ExerciseOpenForPracticeNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 28.03.25.
//

import Foundation

public struct ExerciseOpenForPracticeNotification: CourseBaseNotification, Sendable {
    public var courseId: Int?
    public var courseTitle: String?
    public var courseIconUrl: String?

    public var exerciseId: Int?
    public var exerciseTitle: String?
}

extension ExerciseOpenForPracticeNotification: DisplayableNotification {
    public var title: String {
        String(localized: .artemisAppGroupNotificationTitleExercisePractice)
    }

    public var body: String? {
        String(localized: .artemisAppGroupNotificationTextExercisePractice(exerciseTitle ?? ""))
    }
}

extension ExerciseOpenForPracticeNotification: NavigatableNotification {
    public var relativePath: String? {
        exercisePath(courseId: courseId, exerciseId: exerciseId)
    }
}
