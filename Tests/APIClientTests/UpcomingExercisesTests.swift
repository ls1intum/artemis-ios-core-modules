import Foundation
import SharedModels
import XCTest

/// The dashboard names the first upcoming exercise of a course, so the order must not depend on the order of the server.
final class UpcomingExercisesTests: XCTestCase {
    private let soon = Date.now.addingTimeInterval(3600)
    private let later = Date.now.addingTimeInterval(7200)

    private func exercise(id: Int, title: String, dueDate: Date?) -> Exercise {
        var exercise = TextExercise(id: id)
        exercise.title = title
        exercise.dueDate = dueDate
        return .text(exercise: exercise)
    }

    /// The ids of the upcoming exercises, for the given order of the server and for its reverse.
    private func upcomingIds(_ exercises: [Exercise]) -> [[Int]] {
        [exercises, exercises.reversed()].map { exercises in
            Course(id: 1, exercises: exercises, courseInformationSharingConfiguration: .disabled).upcomingExercises.map(\.id)
        }
    }

    func testNearestDueDateComesFirstAndNoDueDateLast() {
        let ids = upcomingIds([
            exercise(id: 1, title: "A", dueDate: nil),
            exercise(id: 2, title: "B", dueDate: later),
            exercise(id: 3, title: "C", dueDate: soon)
        ])

        XCTAssertEqual(ids, [[3, 2, 1], [3, 2, 1]])
    }

    func testTitleDecidesBetweenEqualDueDates() {
        let ids = upcomingIds([exercise(id: 1, title: "beta", dueDate: soon), exercise(id: 2, title: "Alpha", dueDate: soon)])

        XCTAssertEqual(ids, [[2, 1], [2, 1]])
    }

    func testTitleDecidesWithoutDueDates() {
        let ids = upcomingIds([exercise(id: 1, title: "beta", dueDate: nil), exercise(id: 2, title: "Alpha", dueDate: nil)])

        XCTAssertEqual(ids, [[2, 1], [2, 1]])
    }

    func testIdDecidesBetweenEqualTitles() {
        let ids = upcomingIds([exercise(id: 2, title: "Alpha", dueDate: nil), exercise(id: 1, title: "alpha", dueDate: nil)])

        XCTAssertEqual(ids, [[1, 2], [1, 2]])
    }
}
