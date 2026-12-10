import XCTest
@testable import ArtemisMarkdown

final class MarkdownImageTests: XCTestCase {
    func testInlineImageBecomesBlockImage() {
        let result = "Look ![alt](https://example.org/a.png) here".surroundingMarkdownImagesWithNewlines()
        XCTAssertEqual(result, "Look \n\n![alt](https://example.org/a.png)\n\n here")
    }

    func testImageInCodeBlockStaysUntouched() {
        let input = "```\n![alt](https://example.org/a.png)\n```"
        XCTAssertEqual(input.surroundingMarkdownImagesWithNewlines(), input)
    }

    func testImageInReferenceStaysUntouched() {
        let input = "> quoted ![alt](https://example.org/a.png)"
        XCTAssertEqual(input.surroundingMarkdownImagesWithNewlines(), input)
    }

    func testBoldImageStaysUntouched() {
        let input = "**![alt](https://example.org/a.png)**"
        XCTAssertEqual(input.surroundingMarkdownImagesWithNewlines(), input)
    }
}
