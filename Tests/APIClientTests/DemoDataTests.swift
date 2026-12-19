import Common
import XCTest
@testable import SharedModels
@testable import SharedServices

/// The demo mode shows this data instead of a server, so the app must find what it asks for.
final class DemoDataTests: XCTestCase {
    func testExercisesOfTheDemoHaveDifferentIds() {
        let ids = DemoData.exercises.map(\.id)

        XCTAssertEqual(Set(ids).count, ids.count)
    }

    func testDashboardOffersSeveralCoursesWithTheirOwnColors() throws {
        let courses = try XCTUnwrap(DemoData.courses.courses)

        XCTAssertGreaterThan(courses.count, 1)
        XCTAssertEqual(Set(courses.map(\.id)).count, courses.count)
        XCTAssertEqual(Set(courses.compactMap(\.course.color)).count, courses.count)
    }

    func testExerciseServiceFindsEachExerciseOfTheDemo() async throws {
        let service = ExerciseServiceFactory.testValue

        for exercise in DemoData.exercises {
            let state = await service.getExercise(exerciseId: exercise.id)
            let response = try XCTUnwrap(state.value)
            XCTAssertEqual(response.id, exercise.id)
            XCTAssertEqual(response.baseExercise.title, exercise.baseExercise.title)
        }
    }

    func testCourseServiceListsTheExercisesAndLecturesOfTheDemo() async throws {
        let service = CourseServiceFactory.testValue

        let exercisesState = await service.getExerciseOverview(courseId: 1)
        let lecturesState = await service.getLectureOverview(courseId: 1)
        let exercises = try XCTUnwrap(exercisesState.value)
        let lectures = try XCTUnwrap(lecturesState.value)

        XCTAssertEqual(exercises.exercises?.count, DemoData.exercises.count)
        XCTAssertEqual(lectures.count, DemoData.lectures.count)
    }
}
