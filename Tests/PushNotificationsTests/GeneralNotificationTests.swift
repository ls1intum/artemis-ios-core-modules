import XCTest
@testable import PushNotifications

/// Six general notifications were never shown, so the extension delivered the server's undecrypted alert, and tapping an
/// attachment or tutorial group notification only opened the app. Exam exercises open the course, since the app has no
/// exam screen.
final class GeneralNotificationTests: XCTestCase {

    private func decode(_ type: String, _ payload: String, courseId: String = "3") throws -> CoursePushNotification {
        let body = """
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "\(type)", "notificationId": 1, "courseId": \(courseId),
          "category": "GENERAL", "status": "UNSEEN", "courseTitle": "Course A",
          "payload": \(payload)}}
        """
        let notification = try JSONDecoder().decode(PushNotification.self, from: Data(body.utf8))
        return try XCTUnwrap(notification.courseNotificationDTO)
    }

    private func displayed(_ notification: CoursePushNotification) throws -> (title: String, body: String?, path: String?) {
        let displayable = try XCTUnwrap(notification.displayable)
        return (displayable.title, displayable.body, (displayable as? NavigatableNotification)?.relativePath)
    }

    private let exercise = #""exerciseId": 7, "exerciseTitle": "Sorting", "exerciseType": "text""#

    // MARK: - Formerly hidden types

    func testPlagiarismCaseVerdict() throws {
        let shown = try displayed(decode("plagiarismCaseVerdictNotification", "{\(exercise), \"verdict\": \"WARNING\"}"))
        XCTAssertEqual(shown.title, String(localized: .plagiarismCaseVerdictTitle))
        XCTAssertEqual(shown.body, String(localized: .plagiarismCaseVerdictBody("text", "Sorting")))
        XCTAssertEqual(shown.path, "courses/3/exercises/7")
    }

    func testNewPlagiarismCase() throws {
        let shown = try displayed(decode("newPlagiarismCaseNotification", "{\(exercise), \"postMarkdownContent\": \"x\"}"))
        XCTAssertEqual(shown.title, String(localized: .newPlagiarismCaseTitle))
        XCTAssertEqual(shown.body, String(localized: .newPlagiarismCaseBody("text", "Sorting")))
        XCTAssertEqual(shown.path, "courses/3/exercises/7")
    }

    func testNewCpcPlagiarismCase() throws {
        let shown = try displayed(decode("newCpcPlagiarismCaseNotification", "{\(exercise), \"postMarkdownContent\": \"x\"}"))
        XCTAssertEqual(shown.title, String(localized: .newCpcPlagiarismCaseTitle))
        XCTAssertEqual(shown.body, String(localized: .newCpcPlagiarismCaseBody("text", "Sorting")))
        XCTAssertEqual(shown.path, "courses/3/exercises/7")
    }

    func testProgrammingBuildRunUpdate() throws {
        let shown = try displayed(decode("programmingBuildRunUpdateNotification", #"{"exerciseId": 7, "exerciseTitle": "Sorting"}"#))
        XCTAssertEqual(shown.title, String(localized: .programmingBuildRunUpdateTitle))
        XCTAssertEqual(shown.body, String(localized: .programmingBuildRunUpdateBody("Sorting")))
        XCTAssertEqual(shown.path, "courses/3/exercises/7")
    }

    func testProgrammingTestCasesChangedNamesCourseAndExercise() throws {
        let shown = try displayed(decode("programmingTestCasesChangedNotification", #"{"exerciseId": 7, "exerciseTitle": "Sorting"}"#))
        XCTAssertEqual(shown.title, String(localized: .artemisAppGroupNotificationTitleProgrammingTestCasesChanged))
        XCTAssertEqual(shown.body, String(localized: .artemisAppGroupNotificationTextProgrammingTestCasesChanged("Course A", "Sorting")))
        XCTAssertEqual(shown.path, "courses/3/exercises/7")
    }

    func testDuplicateTestCase() throws {
        let shown = try displayed(decode("duplicateTestCaseNotification", #"{"exerciseId": 7, "exerciseTitle": "Sorting"}"#))
        XCTAssertEqual(shown.title, String(localized: .artemisAppGroupNotificationTitleDuplicateTestCase))
        XCTAssertEqual(shown.body, String(localized: .duplicateTestCaseBody("Sorting")))
        XCTAssertEqual(shown.path, "courses/3/exercises/7")
    }

    // MARK: - Targets of the formerly hidden types

    func testExamExerciseOpensTheCourse() throws {
        let types = ["plagiarismCaseVerdictNotification", "newPlagiarismCaseNotification", "newCpcPlagiarismCaseNotification",
                     "programmingBuildRunUpdateNotification", "programmingTestCasesChangedNotification",
                     "duplicateTestCaseNotification"]
        for type in types {
            let shown = try displayed(decode(type, "{\(exercise), \"examId\": 11, \"exerciseGroupId\": 4}"))
            XCTAssertEqual(shown.path, "courses/3", type)
        }
    }

    func testNullExamIdOpensTheExercise() throws {
        let shown = try displayed(decode("newPlagiarismCaseNotification", "{\(exercise), \"examId\": null}"))
        XCTAssertEqual(shown.path, "courses/3/exercises/7")
    }

    func testMissingExerciseOpensTheCourse() throws {
        let shown = try displayed(decode("programmingTestCasesChangedNotification", #"{"exerciseTitle": "Sorting"}"#))
        XCTAssertEqual(shown.path, "courses/3")
    }

    func testMissingCourseHasNoTarget() throws {
        let shown = try displayed(decode("duplicateTestCaseNotification", #"{"exerciseId": 7}"#, courseId: "null"))
        XCTAssertNil(shown.path)
    }

    func testFlatParametersWithExam() throws {
        let body = """
        {"version": 1, "courseNotificationDTO": {
          "notificationType": "newCpcPlagiarismCaseNotification", "notificationId": 1, "courseId": 3,
          "category": "GENERAL", "status": "UNSEEN",
          "parameters": {"courseTitle": "Course A", "exerciseId": 7, "exerciseTitle": "Sorting",
                         "exerciseType": "modeling", "examId": 11}}}
        """
        let notification = try XCTUnwrap(JSONDecoder().decode(PushNotification.self, from: Data(body.utf8)).courseNotificationDTO)
        let shown = try displayed(notification)
        XCTAssertEqual(shown.body, String(localized: .newCpcPlagiarismCaseBody("modeling", "Sorting")))
        XCTAssertEqual(shown.path, "courses/3")
    }

    // MARK: - Attachment and tutorial groups

    func testAttachmentPrefersTheExercise() throws {
        let shown = try displayed(decode("attachmentChangedNotification",
                                         #"{"attachmentName": "Slides", "exerciseId": 7, "lectureId": 5}"#))
        XCTAssertEqual(shown.path, "courses/3/exercises/7")
    }

    func testAttachmentOpensTheLecture() throws {
        let shown = try displayed(decode("attachmentChangedNotification", #"{"attachmentName": "Slides", "lectureId": 5}"#))
        XCTAssertEqual(shown.path, "courses/3/lectures/5")
    }

    func testAttachmentWithoutExerciseOrLectureOpensTheCourse() throws {
        let shown = try displayed(decode("attachmentChangedNotification", #"{"attachmentName": "Slides"}"#))
        XCTAssertEqual(shown.path, "courses/3")
    }

    func testTutorialGroupNotificationsOpenTheCourse() throws {
        let types = ["registeredToTutorialGroupNotification", "deregisteredFromTutorialGroupNotification",
                     "tutorialGroupAssignedNotification", "tutorialGroupUnassignedNotification",
                     "tutorialGroupDeletedNotification"]
        for type in types {
            let shown = try displayed(decode(type, #"{"groupTitle": "G1", "groupId": 2, "moderatorName": "Mod"}"#))
            XCTAssertEqual(shown.path, "courses/3", type)
        }
    }

    // MARK: - Still not shown

    func testIrisReviewAndUnknownTypesStayHidden() throws {
        XCTAssertNil(try decode("irisResponseNeedsReviewNotification", #"{"postMarkdownContent": "x"}"#).displayable)
        XCTAssertNil(try decode("someFutureNotification", "{}").displayable)
    }

    // MARK: - Delivered content

    func testPreparedContentCarriesTextAndTarget() async throws {
        let body = """
        {"version": 2, "courseNotificationDTO": {
          "notificationType": "plagiarismCaseVerdictNotification", "notificationId": 1, "courseId": 3,
          "category": "GENERAL", "status": "UNSEEN", "courseTitle": "Course A",
          "payload": {"exerciseId": 7, "exerciseTitle": "Sorting", "exerciseType": "text", "verdict": "WARNING"}}}
        """
        let notification = try JSONDecoder().decode(PushNotification.self, from: Data(body.utf8))
        let content = await PushNotificationHandler.prepareNotification(notification, sessionID: nil)
        XCTAssertEqual(content?.title, String(localized: .plagiarismCaseVerdictTitle))
        XCTAssertEqual(content?.body, String(localized: .plagiarismCaseVerdictBody("text", "Sorting")))
        XCTAssertEqual(content?.userInfo[PushNotificationUserInfoKeys.target] as? String, "courses/3/exercises/7")
        XCTAssertEqual(content?.sound, .default, "A notification without a sound arrives with neither a tone nor a vibration")
    }
}
