import XCTest
@testable import PushNotifications

/// The app opens the course of an update from its notification and removes the one of an exercise after its due date.
final class CourseUpdateInfoTests: XCTestCase {

    private func info(_ type: String, category: String = "GENERAL", _ payload: String) async throws -> PushNotificationCourseUpdateInfo? {
        let body = """
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "\(type)", "notificationId": 1, "courseId": 3,
          "category": "\(category)", "status": "UNSEEN", "courseTitle": "Course",
          "payload": \(payload)}}
        """
        let notification = try JSONDecoder().decode(PushNotification.self, from: Data(body.utf8))
        let content = await PushNotificationHandler.prepareNotification(notification, sessionID: nil)
        return PushNotificationResponseHandler.getCourseUpdateInfo(userInfo: try XCTUnwrap(content).userInfo)
    }

    func testReleasedExerciseIsOfNoUseAfterItsDueDate() async throws {
        for dueDate in ["2026-12-24T10:00:00Z", "2026-12-24T10:00:00.000Z", "2026-12-24T11:00:00+01:00"] {
            let released = try await info("newExerciseNotification", #"{"exerciseId": 7, "dueDate": "\#(dueDate)"}"#)
            let info = try XCTUnwrap(released)
            let due = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-24T10:00:00Z"))

            XCTAssertEqual(info.dueDate, due, dueDate)
            XCTAssertFalse(info.isPastDue(at: due.addingTimeInterval(-1)))
            XCTAssertTrue(info.isPastDue(at: due.addingTimeInterval(1)))
        }
    }

    func testUpdateWithoutAReadableDueDateStays() async throws {
        for payload in [#"{"exerciseId": 7}"#, #"{"exerciseId": 7, "dueDate": "soon"}"#] {
            let released = try await info("newExerciseNotification", payload)
            let info = try XCTUnwrap(released)
            XCTAssertNil(info.dueDate)
            XCTAssertFalse(info.isPastDue(at: .distantFuture))
        }
    }

    func testUpdateNamesItsCourse() async throws {
        let started = try await info("quizExerciseStartedNotification", #"{"exerciseId": 8}"#)
        XCTAssertEqual(started?.courseId, 3)
        XCTAssertEqual(started?.coursePath, "courses/3")
    }

    func testMessageIsNoCourseUpdate() async throws {
        let post = try await info("newPostNotification", category: "COMMUNICATION", #"{"postId": 1, "channelId": 2}"#)
        XCTAssertNil(post)
    }
}
