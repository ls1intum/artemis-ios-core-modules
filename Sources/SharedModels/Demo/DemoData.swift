import Common
import Foundation

/// The courses, exercises and lectures that the app shows in the demo mode (`-ARTEMIS_SCREENSHOTS`), for example in the
/// screenshots of the App Store. The data is made up and relative to now, so that deadlines are always upcoming or just past.
public enum DemoData {
    private static func days(_ count: Double) -> Date {
        Date.now.addingTimeInterval(count * 24 * 60 * 60)
    }

    private struct CourseDefinition {
        let id: Int
        let title: String
        let color: String
        let score: Double
        let maxPoints: Double
    }

    public static let courses: CoursesForDashboardDTO = {
        let definitions = [
            CourseDefinition(id: 1, title: "Interactive Learning", color: "#3E8ACC", score: 10, maxPoints: 15),
            CourseDefinition(id: 2, title: "Introduction to Software Engineering", color: "#6C4DC2", score: 34, maxPoints: 40),
            CourseDefinition(id: 3, title: "Applied Machine Learning", color: "#2C9C7A", score: 12, maxPoints: 30)
        ]
        let courses = definitions.map { definition -> CourseForDashboardDTO in
            var course = Course(id: definition.id, title: definition.title,
                                exercises: definition.id == 1 ? exercises : nil,
                                courseInformationSharingConfiguration: .communicationAndMessaging)
            course.color = definition.color
            course.instructorGroupName = "tumuser"
            let relative = definition.score / definition.maxPoints
            return CourseForDashboardDTO(
                course: course,
                totalScores: CourseScore(
                    maxPoints: definition.maxPoints,
                    reachablePoints: definition.maxPoints,
                    studentScores: StudentScore(
                        absoluteScore: definition.score,
                        relativeScore: relative,
                        currentRelativeScore: relative,
                        presentationScore: 1
                    )
                )
            )
        }
        return CoursesForDashboardDTO(courses: courses, activeExams: nil)
    }()

    /// The exercises of the first course, by due date: one is open, two are due soon, and the others are over.
    public static let exercises: [Exercise] = {
        var visibleProgramming = ProgrammingExercise.mock
        visibleProgramming.id = 101
        visibleProgramming.title = "Using the Mock Object Pattern"
        visibleProgramming.dueDate = days(2)

        var text = TextExercise(id: 102)
        text.title = "Spaceship Design"
        text.maxPoints = 10
        text.releaseDate = days(-3)
        text.dueDate = days(5)
        text.difficulty = .MEDIUM
        text.visibleToStudents = true

        var quiz = QuizExercise(id: 103)
        quiz.title = "Design Patterns Quiz"
        quiz.maxPoints = 8
        quiz.releaseDate = days(-1)
        quiz.dueDate = days(7)
        quiz.difficulty = .EASY
        quiz.visibleToStudents = true

        var modeling = ModelingExercise(id: 104)
        modeling.title = "Class Diagram of a Library"
        modeling.maxPoints = 12
        modeling.releaseDate = days(-10)
        modeling.dueDate = days(-2)
        modeling.difficulty = .HARD
        modeling.visibleToStudents = true

        var upload = FileUploadExercise(id: 105)
        upload.title = "Project Report"
        upload.maxPoints = 5
        upload.releaseDate = days(-14)
        upload.dueDate = days(-6)
        upload.difficulty = .EASY
        upload.visibleToStudents = true

        return [
            .programming(exercise: visibleProgramming),
            .text(exercise: text),
            .quiz(exercise: quiz),
            .modeling(exercise: modeling),
            .fileUpload(exercise: upload)
        ]
    }()

    public static let lectures: [Lecture] = [
        Lecture(id: 201, title: "Introduction and Organization", description: nil, startDate: days(-14), endDate: days(-14), lectureUnits: []),
        Lecture(id: 202, title: "Object-Oriented Design", description: nil, startDate: days(-7), endDate: days(-7), lectureUnits: []),
        Lecture(id: 203, title: "Design Patterns", description: nil, startDate: days(1), endDate: days(1), lectureUnits: [])
    ]

    /// The course of the overview screens with the id, or the first one for an unknown id.
    public static func overview(ofCourse id: Int) -> CourseForOverviewDTO {
        let course = (courses.courses?.first { $0.course.id == id } ?? courses.courses?.first)?.course
        return CourseForOverviewDTO(
            id: course?.id ?? id,
            title: course?.title,
            color: course?.color,
            courseIcon: nil,
            testCourse: nil,
            onlineCourse: nil,
            enrollmentEnabled: nil,
            unenrollmentEnabled: nil,
            courseInformationSharingConfiguration: .communicationAndMessaging,
            courseInformationSharingMessagingCodeOfConduct: nil
        )
    }

    public static let exerciseOverview = CourseExercisesForOverviewDTO(
        exercises: exercises,
        totalScores: nil,
        textScores: nil,
        programmingScores: nil,
        modelingScores: nil,
        fileUploadScores: nil,
        quizScores: nil,
        participationResults: nil
    )

    /// The exercise with the id, or the first one for an unknown id.
    public static func exercise(withId id: Int) -> Exercise {
        exercises.first { $0.id == id } ?? exercises[0]
    }
}
