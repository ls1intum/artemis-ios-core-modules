//
//  NavigatableNotification.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 05.07.25.
//

public protocol NavigatableNotification: Sendable {
    var relativePath: String? { get }
}

extension NavigatableNotification {
    func communicationPath(courseId: Int?, conversationId: Int?, threadId: Int? = nil, conversationName: String? = nil) -> String? {
        guard let courseId, let conversationId else { return nil }
        var path = "courses/\(courseId)/communication?conversationId=\(conversationId)"
        if let threadId {
            path += "&focusPostId=\(threadId)"
        }
        if let conversationName {
            path += "&conversationName=\(conversationName.replacing(" ", with: ""))"
        }
        return path
    }

    func communicationPath(courseId: Int?) -> String? {
        guard let courseId else { return nil }
        return "courses/\(courseId)/communication"
    }

    func coursePath(courseId: Int?) -> String? {
        guard let courseId else { return nil }
        return "courses/\(courseId)"
    }

    func lecturePath(courseId: Int?, lectureId: Int?) -> String? {
        guard let courseId, let lectureId else { return coursePath(courseId: courseId) }
        return "courses/\(courseId)/lectures/\(lectureId)"
    }

    /// The exercise, or the course when there is no exercise or the exercise belongs to an exam, which the app cannot open.
    func exerciseOrCoursePath(courseId: Int?, exerciseId: Int?, examId: Int?) -> String? {
        guard exerciseId != nil, examId == nil else { return coursePath(courseId: courseId) }
        return exercisePath(courseId: courseId, exerciseId: exerciseId)
    }

    func exercisePath(courseId: Int?, exerciseId: Int?) -> String? {
        guard let courseId else { return nil }
        var path = "courses/\(courseId)/exercises"
        guard let exerciseId else { return path }
        path += "/\(exerciseId)"
        return path
    }
}
