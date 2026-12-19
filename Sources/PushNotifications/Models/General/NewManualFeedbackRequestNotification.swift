//
//  NewManualFeedbackRequestNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 28.03.25.
//

import Foundation

public struct NewManualFeedbackRequestNotification: CourseBaseNotification, Sendable {
    public var courseId: Int?
    public var courseTitle: String?
    public var courseIconUrl: String?

    public var exerciseId: Int?
    public var exerciseTitle: String?
}

extension NewManualFeedbackRequestNotification: DisplayableNotification {
    public var title: String {
        String(localized: .newManualFeedbackRequest)
    }

    public var body: String? {
        String(localized: .manualFeedbackRequestBody(exerciseTitle ?? ""))
    }
}

extension NewManualFeedbackRequestNotification: NavigatableNotification {
    public var relativePath: String? {
        exercisePath(courseId: courseId, exerciseId: exerciseId)
    }
}
