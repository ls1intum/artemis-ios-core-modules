//
//  ComposedSchemas.swift
//  ArtemisCore
//

import Foundation

// The server describes these types as another schema with more properties, which the generator turns into `value1` and
// `value2`. These accessors keep that detail out of the apps.

public extension DTO.QuizExerciseWithSolution {
    var duration: Int32? { value1.duration }
    var quizBatches: [DTO.QuizBatch]? { value1.quizBatches }
    var quizQuestions: [DTO.QuizQuestionWithSolution]? { value2.quizQuestions }
}

public extension DTO.QuizExerciseWithQuestions {
    var duration: Int32? { value1.duration }
    var quizBatches: [DTO.QuizBatch]? { value1.quizBatches }
    var quizQuestions: [DTO.QuizQuestionWithoutSolution]? { value2.quizQuestions }
}

public extension DTO.AnswerOptionWithSolution {
    var id: Int64? { value1.id }
    var text: String? { value1.text }
    var hint: String? { value1.hint }
    var invalid: Bool? { value1.invalid }
    var explanation: String? {
        get { value2.explanation }
        set { value2.explanation = newValue }
    }
    var isCorrect: Bool? {
        get { value2.isCorrect }
        set { value2.isCorrect = newValue }
    }
}

public extension DTO.ResultAfterEvaluationWithSubmission {
    var submission: DTO.QuizSubmissionForResult? { value2.submission }
}

public extension DTO.QuizSubmissionForResult {
    var submittedAnswers: [DTO.SubmittedAnswerAfterEvaluation]? { value1.submittedAnswers }
}
