import Foundation
import XCTest
@testable import SharedModels

final class IndividualDueDateTests: XCTestCase {
    private let started = Date(timeIntervalSinceNow: -7200)
    private let past = Date(timeIntervalSinceNow: -60)
    private let future = Date(timeIntervalSinceNow: 3600)

    func testIndividualDueDateReplacesTheOneOfTheExercise() throws {
        let exercise = try exercise(dueDate: past)

        XCTAssertEqual(exercise.getDueDate(for: try participation(individualDueDate: future)), future)
        XCTAssertEqual(exercise.getDueDate(for: try participation(individualDueDate: nil)), past)
    }

    func testExerciseWithoutADueDateHasNone() throws {
        XCTAssertNil(try exercise(dueDate: nil).getDueDate(for: participation(individualDueDate: future)))
    }

    func testSubmissionDoesNotWaitForGradingBeforeTheDueDate() throws {
        var participation = try participation(individualDueDate: nil)
        let submission = #"{"submissionExerciseType": "text", "id": 3, "submissionDate": \#(past.timeIntervalSinceReferenceDate)}"#
        participation.submissions = [try JSONDecoder().decode(Submission.self, from: Data(submission.utf8))]
        let result = try JSONDecoder().decode(Result.self, from: Data("{}".utf8))

        let status = result.getTemplateStatus(for: try exercise(dueDate: future), and: participation, isBuilding: false)

        XCTAssertEqual(status, .submitted)
    }

    private func exercise(dueDate: Date?) throws -> Exercise {
        let due = dueDate.map { #", "dueDate": \#($0.timeIntervalSinceReferenceDate)"# } ?? ""
        let json = #"{"type": "text", "id": 1, "mode": "INDIVIDUAL", "includedInOverallScore": "INCLUDED_COMPLETELY"\#(due)}"#
        return try JSONDecoder().decode(Exercise.self, from: Data(json.utf8))
    }

    private func participation(individualDueDate: Date?) throws -> StudentParticipationImpl {
        var participation = try JSONDecoder().decode(StudentParticipationImpl.self, from: Data(#"{"id": 2}"#.utf8))
        participation.initializationDate = started
        participation.individualDueDate = individualDueDate
        return participation
    }
}
