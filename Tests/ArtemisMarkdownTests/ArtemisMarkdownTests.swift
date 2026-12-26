import XCTest
@testable import ArtemisMarkdown

final class ArtemisMarkdownTests: XCTestCase {
    func testAttachmentsRegex() throws {
        let inputString = "[attachment]uml-blue(lecture/3/LectureAttachment_2024-05-24T21-05-08-351_d37182b7.png)[/attachment]"
        let match = try XCTUnwrap(RegexReplacementVisitors.attachments.regex.wholeMatch(in: inputString))
        XCTAssertEqual(match.name, "uml-blue")
        XCTAssertEqual(match.path, "lecture/3/LectureAttachment_2024-05-24T21-05-08-351_d37182b7.png")
    }

    func testAttachmentUnitsRegex() throws {
        let inputString = "[lecture-unit]Inheritance (part 1)(attachment-unit/7/AttachmentUnit_2024-05-24T21-12-25-915_Inheritance__part_1_.pdf)[/lecture-unit]"
        let match = try XCTUnwrap(RegexReplacementVisitors.attachmentUnits.regex.wholeMatch(in: inputString))
        XCTAssertEqual(match.name, "Inheritance (part 1)")
        XCTAssertEqual(match.path, "attachment-unit/7/AttachmentUnit_2024-05-24T21-12-25-915_Inheritance__part_1_.pdf")
    }

    func testExercisesRegex() throws {
        let inputString = "[file-upload]An Exercise(/courses/1/exercises/2)[/file-upload]"
        let match = try XCTUnwrap(RegexReplacementVisitors.exercises.regex.wholeMatch(in: inputString))
        XCTAssertEqual(match.name, "An Exercise")
        XCTAssertEqual(match.path, "/courses/1/exercises/2")
    }

    func testInsRegex() throws {
        let inputString = "<ins>Hello</ins>"
        let match = try XCTUnwrap(RegexReplacementVisitors.ins.regex.wholeMatch(in: inputString))
        XCTAssertEqual(match.ins, "Hello")
    }

    func testLecturesRegex() throws {
        let inputString = "[lecture]A Lecture(/courses/1/lectures/2)[/lecture]"
        let match = try XCTUnwrap(RegexReplacementVisitors.lectures.regex.wholeMatch(in: inputString))
        XCTAssertEqual(match.name, "A Lecture")
        XCTAssertEqual(match.path, "/courses/1/lectures/2")
    }

    func testMembersRegex() throws {
        let inputString = "[user]Full Name(login)[/user]"
        let match = try XCTUnwrap(RegexReplacementVisitors.members.regex.wholeMatch(in: inputString))
        XCTAssertEqual(match.name, "Full Name")
        XCTAssertEqual(match.login, "login")
    }

    func testMessagesRegex() throws {
        let inputString = "#13"
        let match = try XCTUnwrap(RegexReplacementVisitors.messages.regex.wholeMatch(in: inputString))
        XCTAssertEqual(match.id, "13")
    }

    func testEscapedNumberSignIsNoMessageReference() {
        var rendered = "[Lecture \\#1](iris-source://reference/0) and #13"
        RegexReplacementVisitors.visitAll(input: &rendered)
        XCTAssertEqual(rendered, "[Lecture \\#1](iris-source://reference/0) and ![\(String(localized: .markdownMessage))](local://fa-message) [#13](mention://message/13)")
    }

    func testSlidesRegex() throws {
        let inputString = "[slide]Polymorphism Slide 1(#42)[/slide]"
        let match = try XCTUnwrap(RegexReplacementVisitors.slides.regex.wholeMatch(in: inputString))
        XCTAssertEqual(match.name, "Polymorphism Slide 1")
        XCTAssertEqual(match.path, "42")
        var rendered = inputString
        RegexReplacementVisitors.visitAll(input: &rendered)
        XCTAssertEqual(rendered, "![Polymorphism Slide 1](/api/core/files/slides/42)")
    }

    func testLegacySlidesRegex() throws {
        let inputString = "[slide]Polymorphism Slide 1(attachment-unit/10/slide/1)[/slide]"
        let match = try XCTUnwrap(RegexReplacementVisitors.slidesLegacy.regex.wholeMatch(in: inputString))
        XCTAssertEqual(match.name, "Polymorphism Slide 1")
        XCTAssertEqual(match.path, "attachment-unit/10/slide/1")
        var rendered = inputString
        RegexReplacementVisitors.visitAll(input: &rendered)
        XCTAssertEqual(rendered, "![\(String(localized: .markdownSlide))](local://fa-file) [Polymorphism Slide 1](mention://slide/attachment-unit/10/slide/1)")
    }

    func testValidReferencesOnSeveralLinesRender() {
        var rendered = "[user]Full Name(login)[/user] in [channel]general(12)[/channel] and [user]B(b)[/user]\r\n"
            + "<ins>new</ins> see #13\n"
            + "[attachment]uml(lecture/3/a.png)[/attachment] [lecture-unit]Part (1)(attachment-unit/7/b.pdf)[/lecture-unit]"
        RegexReplacementVisitors.visitAll(input: &rendered)
        XCTAssertEqual(rendered, "[@Full Name](mention://member/login) in [#general](mention://channel/12) and [@B](mention://member/b)\r\n"
            + "new see ![\(String(localized: .markdownMessage))](local://fa-message) [#13](mention://message/13)\n"
            + "![\(String(localized: .markdownAttachment))](local://fa-file) [uml](mention://attachment/lecture/3/a.png) "
            + "![\(String(localized: .markdownLectureUnit))](local://fa-file) [Part (1)](mention://lecture-unit/attachment-unit/7/b.pdf)")
    }

    func testCourseReferencesRender() {
        var rendered = "[quiz]Q(/courses/1/exercises/3)[/quiz] [lecture]L(/courses/1/lectures/2)[/lecture] [faq]F(/courses/1/faq?faqId=5)[/faq]"
        RegexReplacementVisitors.$baseURLOverride.withValue(URL(string: "https://artemis.example.org")) {
            RegexReplacementVisitors.visitAll(input: &rendered)
        }
        XCTAssertEqual(rendered, "![\(String(localized: .markdownQuizExercise))](local://fa-check-double) [Q](mention://exercise/3) "
            + "![\(String(localized: .markdownLecture))](local://fa-chalkboard-user) [L](mention://lecture/2) "
            + "![\(String(localized: .markdownFAQ))](local://fa-question) [F](mention://faq/faqId=5)")
    }

    func testExerciseReferenceAfterMarkdownLinkRenders() {
        var rendered = "See [docs](https://example.org) and [programming]Sorting(/courses/1/exercises/2)[/programming]"
        RegexReplacementVisitors.$baseURLOverride.withValue(URL(string: "https://artemis.example.org")) {
            RegexReplacementVisitors.visitAll(input: &rendered)
        }
        XCTAssertEqual(rendered, "See [docs](https://example.org) and ![\(String(localized: .markdownProgrammingExercise))](local://fa-keyboard) [Sorting](mention://exercise/2)")
    }

    func testSlideAfterMalformedSlideOnSameLineRenders() {
        var rendered = "[slide]a(b)[/slide] [slide]Intro(#42)[/slide]"
        RegexReplacementVisitors.visitAll(input: &rendered)
        XCTAssertEqual(rendered, "[slide]a(b)[/slide] ![Intro](/api/core/files/slides/42)")
    }

    func testAttachmentAfterMalformedAttachmentOnSameLineRenders() {
        var rendered = "[attachment]a(b)[/attachment] [attachment]uml(lecture/3/a.png)[/attachment]"
        RegexReplacementVisitors.visitAll(input: &rendered)
        XCTAssertEqual(rendered, "[attachment]a(b)[/attachment] ![\(String(localized: .markdownAttachment))](local://fa-file) [uml](mention://attachment/lecture/3/a.png)")
    }
}
