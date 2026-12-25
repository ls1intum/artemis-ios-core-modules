import SharedModels
import XCTest

final class FaqDecodingTests: XCTestCase {
    /// One FAQ without an answer must not hide all the others.
    func testFaqWithoutAnAnswerIsDecodedWithTheOthers() throws {
        let json = #"""
        [{"id": 1, "questionTitle": "When?", "questionAnswer": "Now", "faqState": "ACCEPTED"},
         {"id": 2, "questionTitle": "Where?", "faqState": "ACCEPTED"}]
        """#

        let faqs = try JSONDecoder().decode([FaqDTO].self, from: Data(json.utf8))

        XCTAssertEqual(faqs.map(\.questionTitle), ["When?", "Where?"])
        XCTAssertEqual(faqs.map(\.questionAnswer), ["Now", ""])
    }
}
