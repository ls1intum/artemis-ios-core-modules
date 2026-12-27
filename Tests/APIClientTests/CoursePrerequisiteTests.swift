import SharedModels
import XCTest

/// The app lists the prerequisites of a course, so it has to be able to read them.
final class CoursePrerequisiteTests: XCTestCase {
    func testPrerequisitesOfACourseCanBeRead() throws {
        let json = """
        {"id": 1, "title": "Course", "prerequisites": [
            {"id": 7, "title": "Recursion", "description": "Write recursive methods", "masteryThreshold": 80, "optional": true, "type": "prerequisite"},
            {"id": 8, "masteryThreshold": 100, "optional": false}
        ]}
        """

        let course = try JSONDecoder().decode(CourseForEnrollmentDTO.self, from: Data(json.utf8))
        let prerequisites = try XCTUnwrap(course.prerequisites)

        XCTAssertEqual(prerequisites.map(\.id), [7, 8])
        XCTAssertEqual(prerequisites.map(\.title), ["Recursion", nil])
        XCTAssertEqual(prerequisites.map(\.description), ["Write recursive methods", nil])
        XCTAssertEqual(prerequisites.map(\.optional), [true, false])
    }
}
