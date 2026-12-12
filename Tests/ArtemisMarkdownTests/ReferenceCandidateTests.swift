import XCTest
@testable import ArtemisMarkdown

/// The reference patterns backtrack, so they only run in linear time on a candidate that holds its closing tag once, at
/// its end. These tests pin that shape instead of measuring time. Their inputs stay below about 1000 characters, so
/// even matching whole messages again would finish in about a second instead of hanging the suite.
final class ReferenceCandidateTests: XCTestCase {
    private let adversarialInputs = [
        String(repeating: "[user]a", count: 50) + String(repeating: "(", count: 350),
        String(repeating: "[user]a", count: 50) + String(repeating: "(", count: 350) + ")[/user]",
        String(repeating: "[channel]a", count: 40) + String(repeating: "(", count: 300),
        String(repeating: "[attachment]a", count: 30) + String(repeating: "(lecture/1/", count: 50),
        String(repeating: "[lecture-unit]a", count: 30) + String(repeating: "(attachment-unit/1/", count: 30),
        String(repeating: "[]", count: 250) + String(repeating: "a", count: 400),
        String(repeating: "[a]", count: 300),
        String(repeating: "[programming]", count: 40) + String(repeating: "(/courses/1/exercises/", count: 20),
        String(repeating: "<ins>", count: 200),
        String(repeating: "[faq]", count: 100) + String(repeating: "(", count: 400),
        String(repeating: "[slide]a", count: 60) + String(repeating: "(#a", count: 150),
        "[user]" + String(repeating: "(", count: 900) + "x[/user]"
    ]

    func testCandidatesEndAtTheirFirstClosingTag() {
        let input = "[user]A(a)[/user] and [user]B(b)[/user]"
        XCTAssertEqual(candidates(in: input, of: RegexReplacementVisitors.members), ["[user]A(a)[/user]", "[user]B(b)[/user]"])
    }

    func testOpeningInsideACandidateIsIgnored() {
        let input = "[user]a [user]B(b)[/user]"
        XCTAssertEqual(candidates(in: input, of: RegexReplacementVisitors.members), [input])
    }

    func testNewlineDropsAnOpenReference() {
        XCTAssertEqual(candidates(in: "[user]a\n(b)[/user]", of: RegexReplacementVisitors.members), [])
        XCTAssertEqual(candidates(in: "[user]a\r\n[user]C(c)[/user]", of: RegexReplacementVisitors.members), ["[user]C(c)[/user]"])
    }

    func testClosingTagWithoutParenthesisEndsNoCandidate() {
        let input = "[user]" + String(repeating: "(", count: 900) + "x[/user]"
        XCTAssertEqual(candidates(in: input, of: RegexReplacementVisitors.members), [])
    }

    func testExerciseCandidatesOpenOnlyAtExerciseTags() {
        let input = "See [docs](https://example.org) and [quiz]Q(/courses/1/exercises/3)[/quiz]"
        XCTAssertEqual(candidates(in: input, of: RegexReplacementVisitors.exercises), ["[quiz]Q(/courses/1/exercises/3)[/quiz]"])
    }

    func testCandidatesOfAdversarialInputsAreDisjointAndHoldOneClosingTag() {
        let delimiterSets = [
            RegexReplacementVisitors.attachments.delimiters,
            RegexReplacementVisitors.attachmentUnits.delimiters,
            RegexReplacementVisitors.channels.delimiters,
            RegexReplacementVisitors.exercises.delimiters,
            RegexReplacementVisitors.ins.delimiters,
            RegexReplacementVisitors.lectures.delimiters,
            RegexReplacementVisitors.members.delimiters,
            RegexReplacementVisitors.slides.delimiters,
            RegexReplacementVisitors.slidesLegacy.delimiters,
            RegexReplacementVisitors.faqs.delimiters
        ]
        for input in adversarialInputs {
            for delimiters in delimiterSets {
                XCTAssertFalse(delimiters.isEmpty)
                assertDisjointSingleClosingCandidates(in: input, delimiters: delimiters)
            }
        }
    }

    func testAdversarialMessagesWithoutClosingTagStayPlainText() {
        for input in adversarialInputs where !input.hasSuffix(")[/user]") {
            var rendered = input
            RegexReplacementVisitors.visitAll(input: &rendered)
            XCTAssertEqual(rendered, input)
        }
    }

    private func candidates<Output>(in input: String, of visitor: RegexReplacementVisitor<Output>) -> [String] {
        ReferenceDelimiters.candidates(in: input, delimiters: visitor.delimiters).map { String(input[$0]) }
    }

    private func assertDisjointSingleClosingCandidates(in input: String, delimiters: [ReferenceDelimiters],
                                                       file: StaticString = #filePath, line: UInt = #line) {
        var previousEnd = input.startIndex
        var totalLength = 0
        for range in ReferenceDelimiters.candidates(in: input, delimiters: delimiters) {
            XCTAssertGreaterThanOrEqual(range.lowerBound, previousEnd, file: file, line: line)
            previousEnd = range.upperBound
            let candidate = input[range]
            totalLength += candidate.count
            XCTAssertFalse(candidate.contains(where: \.isNewline), file: file, line: line)
            let matching = delimiters.first { candidate.hasPrefix($0.opening) }
            XCTAssertNotNil(matching, file: file, line: line)
            if let matching {
                XCTAssertTrue(candidate.hasSuffix(matching.closing), file: file, line: line)
                XCTAssertEqual(candidate.ranges(of: matching.closing).count, 1, file: file, line: line)
            }
        }
        XCTAssertLessThanOrEqual(totalLength, input.count, file: file, line: line)
    }
}
