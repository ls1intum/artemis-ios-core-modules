import Foundation

/// What the app needs to act on the notification of a course update, such as a released exercise.
public struct PushNotificationCourseUpdateInfo: Codable, Sendable {
    public let courseId: Int
    /// When the notification stops being of use, such as after the due date of a released exercise.
    public let dueDate: Date?

    init?(_ notification: CourseBaseNotification) {
        guard let courseId = notification.courseId else {
            return nil
        }
        self.courseId = courseId
        dueDate = (notification as? NewExerciseNotification)?.dueDate.flatMap(Self.date)
    }

    /// The path that opens the course in the app.
    public var coursePath: String {
        "courses/\(courseId)"
    }

    public func isPastDue(at date: Date = .now) -> Bool {
        dueDate.map { $0 < date } ?? false
    }

    /// The server leaves out the fraction of a second if it is zero.
    private static func date(from string: String) -> Date? {
        (try? Date(string, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(string, strategy: .iso8601))
    }
}
