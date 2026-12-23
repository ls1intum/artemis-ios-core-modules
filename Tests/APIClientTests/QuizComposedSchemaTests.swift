import SharedModels
import XCTest

/// The spec describes a quiz with questions as a quiz without questions plus the questions, so both parts must decode
/// from the same object.
final class QuizComposedSchemaTests: XCTestCase {
    private func question(_ answerOption: String) -> String {
        #"{"id": 5, "type": "multiple-choice", "scoringType": "ALL_OR_NOTHING", "answerOptions": [\#(answerOption)]}"#
    }

    private func exercise(_ question: String) -> Data {
        Data(#"{"id": 1, "duration": 90, "quizBatches": [{"id": 3, "started": true}], "quizQuestions": [\#(question)]}"#.utf8)
    }

    func testQuizWithSolutionDecodesBothParts() throws {
        let data = exercise(question(#"{"id": 7, "text": "A", "isCorrect": true, "explanation": "Because"}"#))
        let quiz = try JSONDecoder().decode(DTO.QuizExerciseWithSolution.self, from: data)

        XCTAssertEqual(quiz.duration, 90)
        XCTAssertEqual(quiz.quizBatches?.map(\.id), [3])
        guard case .multipleChoice(let decoded)? = quiz.quizQuestions?.first else {
            XCTFail("The question is missing")
            return
        }
        XCTAssertEqual(decoded.scoringType, .allOrNothing)
        var option = try XCTUnwrap(decoded.answerOptions?.first)
        XCTAssertEqual(option.id, 7)
        XCTAssertEqual(option.text, "A")
        XCTAssertTrue(try XCTUnwrap(option.isCorrect))
        XCTAssertEqual(option.explanation, "Because")

        // The training quiz removes the solution before it shows the question.
        option.isCorrect = nil
        option.explanation = nil
        XCTAssertNil(option.value2.isCorrect)
        XCTAssertNil(option.value2.explanation)
    }

    func testLiveQuestionKeepsItsContentWithoutSolution() throws {
        let quiz = try JSONDecoder().decode(DTO.QuizExerciseWithQuestions.self, from: exercise(question(#"{"id": 7, "text": "A"}"#)))

        XCTAssertEqual(quiz.duration, 90)
        XCTAssertEqual(quiz.quizBatches?.map(\.id), [3])
        guard case .multipleChoice(let converted)? = quiz.quizQuestions?.first?.asQuestionWithSolution() else {
            XCTFail("The question is missing")
            return
        }
        XCTAssertEqual(converted.scoringType, .allOrNothing)
        XCTAssertEqual(converted.answerOptions?.first?.text, "A")
        XCTAssertNil(converted.answerOptions?.first?.isCorrect)
    }

    func testPracticeResultDecodesItsSubmittedAnswers() throws {
        let data = Data(#"{"id": 1, "submission": {"id": 2, "submittedAnswers": [{"id": 4, "type": "multiple-choice", "scoreInPoints": 1.5}]}}"#.utf8)
        let result = try JSONDecoder().decode(DTO.ResultAfterEvaluationWithSubmission.self, from: data)

        guard case .multipleChoice(let answer)? = result.submission?.submittedAnswers?.first else {
            XCTFail("The submitted answer is missing")
            return
        }
        XCTAssertEqual(answer.id, 4)
        XCTAssertEqual(answer.scoreInPoints, 1.5)
    }
}
