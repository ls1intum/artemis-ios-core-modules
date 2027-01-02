import Foundation
import Common
import UserStore
import DesignLibrary
import SwiftUI

/**
 * Representation of a single course.
 */
public struct Course: Codable, Identifiable, Sendable {
    public var id: Int
    public var title: String? = ""
    public var description: String? = ""
    public var shortName: String? = ""
    public var courseIcon: String?
    public var color: String?
    public var semester: String? = ""
    public var registrationConfirmationMessage: String? = ""
    public var exercises: [Exercise]?
    public var exams: [Exam]?
    public var lectures: [Lecture]?
    public var accuracyOfScores: Int?
    public var courseInformationSharingConfiguration: CourseInformationSharingConfiguration
    public var courseInformationSharingMessagingCodeOfConduct: String? = ""
    public var instructorGroupName: String?
    public var editorGroupName: String?
    public var teachingAssistantGroupName: String?
    public var numberOfAcceptedFaqs: Int?

    // helper attributes, if DTO does not contain complete data
    public var numberOfLectures: Int?

    /// Enabled state of the Iris course chat, copied over from `CourseForDashboardDTO`.
    public var irisEnabledInCourse: Bool?

    public var courseIconURL: URL? {
        guard let courseIcon else { return nil }
        let baseUrl = UserSessionFactory.shared.institution?.baseURL?.appending(path: "api/core/files")
        return baseUrl?.appending(path: courseIcon)
    }

    public var courseColor: Color {
        guard let color else {
            return Color.Artemis.artemisBlue
        }
        return UIColor(hexString: color).suColor
    }

    /// Returns all exercises which have no due date or a due date in the future
    public var upcomingExercises: [Exercise] {
        return (exercises ?? [])
            .filter { exercise in
                guard let dueDate = exercise.baseExercise.dueDate else {
                    return true
                }
                return dueDate > Date.now
            }
            .sorted(by: Self.isDueBefore)
    }

    /// The nearest due date comes first and no due date last. The server returns the exercises in any order, so exercises
    /// with the same due date need an order of their own to stay in their place.
    private static func isDueBefore(_ lhs: Exercise, _ rhs: Exercise) -> Bool {
        let lhsDue = lhs.baseExercise.dueDate ?? .distantFuture
        let rhsDue = rhs.baseExercise.dueDate ?? .distantFuture
        if lhsDue != rhsDue {
            return lhsDue < rhsDue
        }
        let lhsTitle = lhs.baseExercise.title?.lowercased() ?? ""
        let rhsTitle = rhs.baseExercise.title?.lowercased() ?? ""
        if lhsTitle != rhsTitle {
            return lhsTitle < rhsTitle
        }
        return lhs.id < rhs.id
    }

    /**
     * Rounds the given value to the accuracy defined by the course.
     * @param value The value that should be rounded.
     * @returns The rounded value.
     */
    public static func roundValueSpecifiedByCourseSettings(value: Double, for course: Course?) -> Double {
        let accuracy = Double(course?.accuracyOfScores ?? 1)
        return round(value * pow(10.0, accuracy)) / pow(10.0, accuracy)
    }
}

public extension Course {
    init(id: Int,
         title: String? = "",
         description: String? = "",
         courseIcon: String? = nil,
         semester: String? = "",
         registrationConfirmationMessage: String? = "",
         exercises: [Exercise]? = nil,
         courseInformationSharingConfiguration: CourseInformationSharingConfiguration) {
        self.id = id
        self.title = title
        self.description = description
        self.courseIcon = courseIcon
        self.semester = semester
        self.registrationConfirmationMessage = registrationConfirmationMessage
        self.exercises = exercises
        self.courseInformationSharingConfiguration = courseInformationSharingConfiguration
    }

    static let mock = Course(
        id: 1,
        title: "Interactive Learning",
        exercises: [
            .programming(exercise: .mock),
            .programming(exercise: .mockPastDeadline),
            .text(exercise: .mock)
        ],
        courseInformationSharingConfiguration: .communicationAndMessaging,
        instructorGroupName: "tumuser"
    )
}

extension Course: Hashable {
    public static func == (lhs: Course, rhs: Course) -> Bool {
        lhs.id == rhs.id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

public enum CourseInformationSharingConfiguration: String, ConstantsEnum, Sendable {
    /**
     * Both Communication and Messaging are disabled VALUE = 0
     */
    case disabled = "DISABLED"

    /**
     * Both Communication and Messaging are enabled VALUE = 1
     */
    case communicationAndMessaging = "COMMUNICATION_AND_MESSAGING"
    /**
     * Only Communication is enabled VALUE = 2
     */
    case communicationOnly = "COMMUNICATION_ONLY"
    case unknown
}
