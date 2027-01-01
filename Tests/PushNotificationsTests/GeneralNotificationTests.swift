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
        assertText(shown.title, .plagiarismCaseVerdictTitle, english: "Verdict for your plagiarism case")
        assertText(shown.body, .plagiarismCaseVerdictBody("text", "Sorting"), english: "Your plagiarism case concerning the text exercise \"Sorting\" has a verdict.")
        XCTAssertEqual(shown.path, "courses/3/exercises/7")
    }

    func testNewPlagiarismCase() throws {
        let shown = try displayed(decode("newPlagiarismCaseNotification", "{\(exercise), \"postMarkdownContent\": \"x\"}"))
        assertText(shown.title, .newPlagiarismCaseTitle, english: "New plagiarism case")
        assertText(shown.body, .newPlagiarismCaseBody("text", "Sorting"), english: "New plagiarism case concerning the text exercise \"Sorting\".")
        XCTAssertEqual(shown.path, "courses/3/exercises/7")
    }

    func testNewCpcPlagiarismCase() throws {
        let shown = try displayed(decode("newCpcPlagiarismCaseNotification", "{\(exercise), \"postMarkdownContent\": \"x\"}"))
        assertText(shown.title, .newCpcPlagiarismCaseTitle, english: "New similarity")
        assertText(shown.body, .newCpcPlagiarismCaseBody("text", "Sorting"), english: "New similarity concerning the text exercise \"Sorting\".")
        XCTAssertEqual(shown.path, "courses/3/exercises/7")
    }

    func testProgrammingBuildRunUpdate() throws {
        let shown = try displayed(decode("programmingBuildRunUpdateNotification", #"{"exerciseId": 7, "exerciseTitle": "Sorting"}"#))
        assertText(shown.title, .programmingBuildRunUpdateTitle, english: "Build update")
        assertText(shown.body, .programmingBuildRunUpdateBody("Sorting"), english: "There is a new update in a build in Sorting.")
        XCTAssertEqual(shown.path, "courses/3/exercises/7")
    }

    func testProgrammingTestCasesChangedNamesCourseAndExercise() throws {
        let shown = try displayed(decode("programmingTestCasesChangedNotification", #"{"exerciseId": 7, "exerciseTitle": "Sorting"}"#))
        assertText(shown.title, .artemisAppGroupNotificationTitleProgrammingTestCasesChanged, english: "Test cases for programming exercise changed")
        assertText(shown.body, .artemisAppGroupNotificationTextProgrammingTestCasesChanged("Course A", "Sorting"),
                   english: "The test cases of the programming exercise \"Sorting\" in the course \"Course A\" were updated. "
                       + "The students' submissions should be rebuilt and tested in order to create new results.")
        XCTAssertEqual(shown.path, "courses/3/exercises/7")
    }

    func testGermanTextsNameTheArgumentsInTheirOwnOrder() {
        assertText(.artemisAppGroupNotificationTextProgrammingTestCasesChanged("Course A", "Sorting"), in: "de",
                   equals: "Die Testfälle der Programmieraufgabe „Sorting“ im Kurs „Course A“ wurden aktualisiert. "
                       + "Die Abgaben der Studierenden sollten erneut gebaut und getestet werden, um neue Ergebnisse zu erstellen.")
        assertText(.plagiarismCaseVerdictBody("text", "Sorting"), in: "de",
                   equals: "Zu deinem Plagiatsfall bei der Aufgabe „Sorting“ (text) gibt es ein Urteil.")
    }

    func testDuplicateTestCase() throws {
        let shown = try displayed(decode("duplicateTestCaseNotification", #"{"exerciseId": 7, "exerciseTitle": "Sorting"}"#))
        assertText(shown.title, .artemisAppGroupNotificationTitleDuplicateTestCase, english: "Duplicate test case was found.")
        assertText(shown.body, .duplicateTestCaseBody("Sorting"), english: "There is a duplicate test in Sorting.")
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
        assertText(shown.body, .newCpcPlagiarismCaseBody("modeling", "Sorting"), english: "New similarity concerning the modeling exercise \"Sorting\".")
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
                     "tutorialGroupDeletedNotification", "tutorialGroupSessionCancelledNotification",
                     "tutorialGroupSessionReactivatedNotification"]
        for type in types {
            let shown = try displayed(decode(type, #"{"groupTitle": "G1", "groupId": 2, "moderatorName": "Mod"}"#))
            XCTAssertEqual(shown.path, "courses/3", type)
        }
    }

    func testTutorialSessionCancelled() throws {
        let shown = try displayed(decode("tutorialGroupSessionCancelledNotification",
                                         #"{"groupTitle": "G1", "groupId": 2, "sessionDates": "24.12.2027 10:00 CET"}"#))
        assertText(shown.title, .artemisAppTutorialGroupNotificationTitleTutorialGroupSessionCancelled, english: "Tutorial session cancelled")
        assertText(shown.body, .artemisAppTutorialGroupNotificationTextTutorialGroupSessionCancelled("G1", "24.12.2027 10:00 CET"),
                   english: "Tutorial group G1 does not take place on 24.12.2027 10:00 CET.")
    }

    func testTutorialSessionsCancelledWithReason() throws {
        let dates = "24.12.2027 10:00 CET, 31.12.2027 10:00 CET"
        let shown = try displayed(decode("tutorialGroupSessionCancelledNotification",
                                         "{\"groupTitle\": \"G1\", \"groupId\": 2, \"sessionDates\": \"\(dates)\", \"notificationText\": \"Holidays\"}"))
        assertText(shown.body, .artemisAppTutorialGroupNotificationTextTutorialGroupSessionCancelledWithReason("G1", dates, "Holidays"),
                   english: "Tutorial group G1 does not take place on 24.12.2027 10:00 CET, 31.12.2027 10:00 CET: Holidays")
    }

    func testTutorialSessionReactivated() throws {
        let shown = try displayed(decode("tutorialGroupSessionReactivatedNotification",
                                         #"{"groupTitle": "G1", "groupId": 2, "sessionDates": "24.12.2027 10:00 CET"}"#))
        assertText(shown.title, .artemisAppTutorialGroupNotificationTitleTutorialGroupSessionReactivated, english: "Tutorial session takes place")
        assertText(shown.body, .artemisAppTutorialGroupNotificationTextTutorialGroupSessionReactivated("G1", "24.12.2027 10:00 CET"),
                   english: "Tutorial group G1 takes place after all on 24.12.2027 10:00 CET.")
    }

    func testGermanTutorialSessionTexts() {
        assertText(.artemisAppTutorialGroupNotificationTitleTutorialGroupSessionCancelled, in: "de", equals: "Übungstermin abgesagt")
        assertText(.artemisAppTutorialGroupNotificationTextTutorialGroupSessionCancelled("G1", "24.12.2027 10:00 CET"), in: "de",
                   equals: "Die Übungsgruppe G1 findet am 24.12.2027 10:00 CET nicht statt.")
        assertText(.artemisAppTutorialGroupNotificationTextTutorialGroupSessionCancelledWithReason("G1", "24.12.2027 10:00 CET", "Ferien"), in: "de",
                   equals: "Die Übungsgruppe G1 findet am 24.12.2027 10:00 CET nicht statt: Ferien")
        assertText(.artemisAppTutorialGroupNotificationTitleTutorialGroupSessionReactivated, in: "de", equals: "Übungstermin findet statt")
        assertText(.artemisAppTutorialGroupNotificationTextTutorialGroupSessionReactivated("G1", "24.12.2027 10:00 CET"), in: "de",
                   equals: "Die Übungsgruppe G1 findet am 24.12.2027 10:00 CET doch statt.")
    }

    func testTutorialSessionWithoutDetailsShowsOnlyTheTitle() throws {
        for type in ["tutorialGroupSessionCancelledNotification", "tutorialGroupSessionReactivatedNotification"] {
            let shown = try displayed(decode(type, "{}"))
            XCTAssertFalse(shown.title.isEmpty, type)
            XCTAssertNil(shown.body, type)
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
        assertText(content?.title, .plagiarismCaseVerdictTitle, english: "Verdict for your plagiarism case")
        assertText(content?.body, .plagiarismCaseVerdictBody("text", "Sorting"), english: "Your plagiarism case concerning the text exercise \"Sorting\" has a verdict.")
        XCTAssertEqual(content?.userInfo[PushNotificationUserInfoKeys.target] as? String, "courses/3/exercises/7")
        XCTAssertEqual(content?.sound, .default, "A notification without a sound arrives with neither a tone nor a vibration")
    }
}
