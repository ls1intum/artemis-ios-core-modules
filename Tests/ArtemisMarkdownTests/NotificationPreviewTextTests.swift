import XCTest
@testable import ArtemisMarkdown

/// Notifications are read at a glance, so they show what a message says rather than its Markdown source.
final class NotificationPreviewTextTests: XCTestCase {
    private let placeholder = String(localized: .notificationPreviewImage)

    private func preview(_ source: String) -> String {
        source.notificationPreviewText()
    }

    // MARK: - Inline formatting

    func testRemovesEmphasisMarkers() {
        XCTAssertEqual(preview("**fett** _kursiv_ ~~weg~~"), "fett kursiv weg")
    }

    func testKeepsLinkTextOnly() {
        XCTAssertEqual(preview("[Link](https://www.tum.de) danach"), "Link danach")
    }

    func testRemovesBackslashEscapes() {
        XCTAssertEqual(preview(#"a\-b 1\.5 C\+\+ \*stern\*"#), "a-b 1.5 C++ *stern*")
    }

    func testKeepsInlineCodeContent() {
        XCTAssertEqual(preview("call `foo()` now"), "call foo() now")
    }

    func testRemovesUnderlineTags() {
        XCTAssertEqual(preview("<ins>wichtig</ins>"), "wichtig")
    }

    func testEmphasisSpanningLines() {
        XCTAssertEqual(preview("**hello\nworld**"), "hello\nworld")
    }

    /// Foundation drops the soft line break inside link text, so only the absence of link syntax is checked.
    func testLinkTextSpanningLinesHidesLinkSyntax() {
        let text = preview("[the\nlink](https://example.org)")
        XCTAssertTrue(text.hasPrefix("the"))
        XCTAssertTrue(text.hasSuffix("link"))
        XCTAssertFalse(text.contains("]("))
        XCTAssertFalse(text.contains("https://"))
    }

    // MARK: - References

    func testUserMentionShowsName() {
        XCTAssertEqual(preview("Hallo [user]Markus Paulsen(ga96yen)[/user] bitte"), "Hallo @Markus Paulsen bitte")
    }

    func testUserMentionKeepsParenthesisedName() {
        XCTAssertEqual(preview("[user]Ada (Teaching Assistant)(ada42)[/user]"), "@Ada (Teaching Assistant)")
    }

    func testUserMentionKeepsMarkdownPunctuationInName() {
        XCTAssertEqual(preview("[user]*Star* _Name_(star)[/user]"), "@*Star* _Name_")
    }

    func testEscapedParenthesisInPayloadIsNotItsStart() {
        XCTAssertEqual(preview(#"[attachment]File(lecture/3/a\(b.pdf)[/attachment]"#), "File")
    }

    func testChannelReferenceShowsHashName() {
        XCTAssertEqual(preview("siehe [channel]random(11)[/channel]"), "siehe #random")
    }

    func testExerciseReferenceShowsName() {
        XCTAssertEqual(preview("[programming]Sorting(/courses/1/exercises/2)[/programming]"), "Sorting")
    }

    func testAttachmentPathWithParentheses() {
        let source = "[lecture-unit]Inheritance (part 1)(attachment-unit/7/Inheritance_(part_1).pdf)[/lecture-unit]"
        XCTAssertEqual(preview(source), "Inheritance (part 1)")
    }

    func testCurrentAndLegacySlideReferences() {
        XCTAssertEqual(preview("[slide]Slide 1(#42)[/slide]"), "Slide 1")
        XCTAssertEqual(preview("[slide]Slide 2(attachment-unit/3/slide/2)[/slide]"), "Slide 2")
    }

    func testEscapedReferenceStaysLiteral() {
        XCTAssertEqual(preview(#"\[user]Name(login)[/user]"#), "[user]Name(login)[/user]")
    }

    func testEvenBackslashesDoNotEscapeReference() {
        XCTAssertEqual(preview(#"\\[user]Name(login)[/user]"#), #"\@Name"#)
    }

    func testReferenceInsideCodeStaysLiteral() {
        XCTAssertEqual(preview("`[user]Name(login)[/user]`"), "[user]Name(login)[/user]")
    }

    func testUnderlineInsideCodeStaysLiteral() {
        XCTAssertEqual(preview("`<ins>x</ins>`"), "<ins>x</ins>")
    }

    func testImageFollowedByParenthesesKeepsThem() {
        XCTAssertEqual(preview("![a](https://example.org/a.png)(caption)"), "\(placeholder)(caption)")
    }

    func testImageBecomesPlaceholder() {
        XCTAssertEqual(preview("Bild ![check](https://example.org/a.png) da"), "Bild \(placeholder) da")
    }

    // MARK: - Blocks

    func testHeadingMarkerIsRemoved() {
        XCTAssertEqual(preview("## Titel ##\nText"), "Titel\nText")
    }

    func testHeadingInsideQuote() {
        XCTAssertEqual(preview("> ## title\n> text"), "title\ntext")
    }

    func testSetextHeadingUnderlineIsRemoved() {
        XCTAssertEqual(preview("Title\n===\nbody"), "Title\nbody")
    }

    func testFencedCodeInsideQuote() {
        XCTAssertEqual(preview("> ```swift\n> let a = 1\n> ```"), "let a = 1")
    }

    func testFencedCodeKeepsIndentationAndBlankLines() {
        XCTAssertEqual(preview("```\n  indented\n\n\nx\n```"), "  indented\n\n\nx")
    }

    func testQuoteMarkerIsRemoved() {
        XCTAssertEqual(preview("> zitiert"), "zitiert")
    }

    func testListMarkersBecomeBullets() {
        XCTAssertEqual(preview("- eins\n* zwei\n1. drei"), "• eins\n• zwei\n1. drei")
    }

    func testFencedCodeKeepsContentAndDropsFences() {
        XCTAssertEqual(preview("vorher\n```swift\nlet a = **b**\n```\nnachher"), "vorher\nlet a = **b**\nnachher")
    }

    func testLongerFenceContainsShorterBacktickRun() {
        XCTAssertEqual(preview("````\n```\ninner\n```\n````"), "```\ninner\n```")
    }

    func testParagraphsAreSeparatedByOneLineBreak() {
        XCTAssertEqual(preview("eins\n\n\n\nzwei"), "eins\nzwei")
    }

    func testThematicBreakIsDropped() {
        XCTAssertEqual(preview("oben\n\n---\n\nunten"), "oben\nunten")
    }

    // MARK: - Robustness

    func testUnclosedEmphasisStaysReadable() {
        XCTAssertEqual(preview("**offen"), "**offen")
    }

    func testIncompleteReferenceStaysLiteral() {
        XCTAssertEqual(preview("[user]kein Ende"), "[user]kein Ende")
    }

    func testManyUnclosedTagsStayFast() {
        let source = String(repeating: "[user]", count: 20_000) + String(repeating: "[", count: 20_000)
            + String(repeating: "[/user]", count: 2)
        let start = Date()
        _ = preview(source)
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
    }

    func testAdjacentUnderlineTagsAreRemoved() {
        XCTAssertEqual(preview("<ins>one</ins><ins>two</ins>"), "onetwo")
    }

    func testMultilineUnderlineIsRemoved() {
        XCTAssertEqual(preview("<ins>one\ntwo</ins>"), "one\ntwo")
    }

    func testRepeatedImagesWithSameUrlEachGetAPlaceholder() {
        let image = "![a](https://example.org/a.png)"
        XCTAssertEqual(preview("\(image)\n\n\(image)"), "\(placeholder)\n\(placeholder)")
        XCTAssertEqual(preview(image + image), "\(placeholder)\(placeholder)")
    }

    func testImageWithParenthesesInUrl() {
        let image = "![a](https://example.org/Screenshot_(1).png)"
        XCTAssertEqual(preview(image + image), "\(placeholder)\(placeholder)")
    }

    func testImageWithEscapedParenthesisInUrl() {
        XCTAssertEqual(preview(#"![a](https://example.org/a\).png) x"#), "\(placeholder) x")
    }

    func testImageWithNestedBracketsInAltText() {
        XCTAssertEqual(preview("![a [b] c](https://example.org/a.png) x"), "\(placeholder) x")
    }

    func testImageWithAngleBracketDestinationAndTitle() {
        XCTAssertEqual(preview(#"![a](<https://example.org/a b.png> "Title") x"#), "\(placeholder) x")
    }

    func testParenthesesInImageTitleDoNotAffectDestination() {
        XCTAssertEqual(preview(#"![a](https://example.org/a.png "Title (") Important)"#), "\(placeholder) Important)")
        XCTAssertEqual(preview(#"![a](https://example.org/a.png "Title )") x"#), "\(placeholder) x")
        XCTAssertEqual(preview("![a](https://example.org/a.png 'T') x"), "\(placeholder) x")
        XCTAssertEqual(preview("![a](https://example.org/a.png (T)) x"), "\(placeholder) x")
    }

    func testEncodedMarkerCharactersAreNotMistakenForMarkers() {
        XCTAssertEqual(preview("&#xE000;0&#xE001; [user]N(l)[/user]"), "\u{E000}0\u{E001} @N")
    }

    func testImageInsideCodeStaysLiteral() {
        XCTAssertEqual(preview("`![a](https://example.org/a.png)`"), "![a](https://example.org/a.png)")
    }

    func testNestedListContinuationGetsNoSecondMarker() {
        XCTAssertEqual(preview("- parent\n  - child\n\n  continuation"), "• parent\n• child\ncontinuation")
    }

    func testLiteralPrivateUseCharactersAreKept() {
        XCTAssertEqual(preview("a\u{E000}0\u{E001}b [user]N(l)[/user] \u{E000}c"), "a\u{E000}0\u{E001}b @N \u{E000}c")
    }

    func testEmptyInput() {
        XCTAssertEqual(preview(""), "")
    }
}
