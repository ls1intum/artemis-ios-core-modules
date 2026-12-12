import Foundation

// The models of the released student view of a result: the exercise with its participations, submissions, results and
// feedback. They are plain payload types. Presentation, grouping and navigation belong to the app that shows them.

/// Deliberately decodes only the released student fields. Never retain a rubric or assessment note.
public struct StudentFeedback: Decodable, Sendable {
    public let id: Int64?
    public let text: String?
    public var detailText: String?
    public let credits: Double?
    public let positive: Bool?
    public let type: String?
    public let reference: String?
    public var hasLongFeedbackText: Bool?
    public let staticCodeAnalysis: Bool?
    public let testCase: TestCase?
    /// The feedback of the grading instruction that the tutor applied.
    public let standardMessage: String?

    public struct TestCase: Decodable, Sendable {
        public let testName: String?
    }

    private struct PublicInstruction: Decodable { let feedback: String? }
    private enum CodingKeys: String, CodingKey {
        case id, text, detailText, credits, positive, type, reference, hasLongFeedbackText, staticCodeAnalysis, testCase, gradingInstruction
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decodeIfPresent(Int64.self, forKey: .id)
        text = try values.decodeIfPresent(String.self, forKey: .text)
        detailText = try values.decodeIfPresent(String.self, forKey: .detailText)
        credits = try values.decodeIfPresent(Double.self, forKey: .credits)
        positive = try values.decodeIfPresent(Bool.self, forKey: .positive)
        type = try values.decodeIfPresent(String.self, forKey: .type)
        reference = try values.decodeIfPresent(String.self, forKey: .reference)
        hasLongFeedbackText = try values.decodeIfPresent(Bool.self, forKey: .hasLongFeedbackText)
        staticCodeAnalysis = try values.decodeIfPresent(Bool.self, forKey: .staticCodeAnalysis)
        testCase = try values.decodeIfPresent(TestCase.self, forKey: .testCase)
        standardMessage = try values.decodeIfPresent(PublicInstruction.self, forKey: .gradingInstruction)?.feedback
    }
}

/// Identifies one result of one submission of one participation of an exercise.
public struct ReviewReference: Hashable, Identifiable, Sendable {
    public let courseID: Int
    public let exerciseID: Int
    public let participationID: Int
    public let submissionID: Int
    public let resultID: Int
    public var submissionDate: Date?
    public var completionDate: Date?
    public var rated: Bool?

    public var id: String { "\(participationID)/\(submissionID)/\(resultID)" }

    public init(courseID: Int, exerciseID: Int, participationID: Int, submissionID: Int, resultID: Int,
                submissionDate: Date? = nil, completionDate: Date? = nil, rated: Bool? = nil) {
        self.courseID = courseID
        self.exerciseID = exerciseID
        self.participationID = participationID
        self.submissionID = submissionID
        self.resultID = resultID
        self.submissionDate = submissionDate
        self.completionDate = completionDate
        self.rated = rated
    }
}

public struct ReviewResult: Decodable, Sendable {
    public let id: Int?
    public let score: Double?
    public let rated: Bool?
    public let completionDate: Date?
    public let assessmentType: String?
    public var successful: Bool?
    public let feedbacks: [StudentFeedback]?
    public let testCaseCount: Int?
    public let passedTestCaseCount: Int?
    public let codeIssueCount: Int?
}

public struct ReviewSubmission: Decodable, Sendable {
    public let id: Int?
    public let submissionDate: Date?
    public let text: String?
    public let blocks: [ReviewTextAnchor]?
    public let filePath: String?
    public let model: String?
    public let explanationText: String?
    public let commitHash: String?
    public let buildFailed: Bool?
    public let results: [ReviewResult?]?
}

public struct ReviewParticipation: Decodable, Sendable {
    public let id: Int?
    public let submissions: [ReviewSubmission]?
    public var individualDueDate: Date?
    public var testRun: Bool?

    public init(id: Int?, submissions: [ReviewSubmission]?, individualDueDate: Date? = nil, testRun: Bool? = nil) {
        self.id = id
        self.submissions = submissions
        self.individualDueDate = individualDueDate
        self.testRun = testRun
    }
}

/// A block of a text submission that feedback can refer to.
public struct ReviewTextAnchor: Decodable, Sendable {
    public let id: String?
    public let startIndex: Int?
    public let endIndex: Int?
}

public struct ReviewExercise: Decodable, Sendable {
    public struct Course: Decodable, Sendable {
        public let id: Int?
        public let accuracyOfScores: Int?
    }

    public struct ExamGroup: Decodable, Sendable { }

    public let id: Int
    public let type: String
    public let title: String?
    public let course: Course?
    public let exerciseGroup: ExamGroup?
    public let dueDate: Date?
    public let maxPoints: Double?
    public let bonusPoints: Double?
    public let assessmentType: String?
    public var assessmentDueDate: Date?
    public let buildAndTestStudentSubmissionsAfterDueDate: Date?
    public let diagramType: String?
    public let studentParticipations: [ReviewParticipation]?
    public let exampleSolutionPublicationDate: Date?
    public let exampleSolution: String?
    public let exampleSolutionModel: String?
    public let exampleSolutionExplanation: String?
}

public struct ReviewBuildLog: Decodable, Sendable {
    public let time: String?
    public let log: String?
}

public struct CourseScoreMetadata: Decodable, Sendable {
    public let id: Int
    public let accuracyOfScores: Int?
}

/// The participation of a quiz and the quiz with its evaluated answers share one response.
public struct ReviewQuizResult: Decodable, Sendable {
    public let participation: ReviewParticipation
    public let quiz: DTO.StudentQuizParticipation

    public init(from decoder: Decoder) throws {
        participation = try ReviewParticipation(from: decoder)
        quiz = try DTO.StudentQuizParticipation(from: decoder)
    }
}
