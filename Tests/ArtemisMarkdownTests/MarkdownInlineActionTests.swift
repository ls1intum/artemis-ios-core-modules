import UIKit
import XCTest
@testable import ArtemisMarkdown

@MainActor
final class MarkdownInlineActionTests: XCTestCase {
    private let url = URL(string: "iris-source://reference/0")!

    private func action(title: String = "Project", summary: String = "Summary", open: (@MainActor () -> Void)? = nil,
                        group: MarkdownInlineAction.Group? = nil) -> MarkdownInlineAction {
        MarkdownInlineAction(title: title, systemImage: "doc.text", summary: summary, summaryActionTitle: "Show summary", open: open, group: group)
    }

    private func group(_ additional: [MarkdownInlineAction]) -> MarkdownInlineAction.Group {
        MarkdownInlineAction.Group(additionalActions: additional, badge: "+\(additional.count)", accessibilityLabel: "Project, plus \(additional.count) more",
                                   previousTitle: "Previous", nextTitle: "Next", openTitle: "Open") { "\($0) of \($1)" }
    }

    private func content(_ markdown: String) throws -> AttributedString {
        try AttributedString(markdown: markdown, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
    }

    private func attachments(in view: UITextView) -> [MarkdownActionAttachment] {
        var result: [MarkdownActionAttachment] = []
        view.attributedText.enumerateAttribute(.attachment, in: NSRange(location: 0, length: view.attributedText.length)) { value, _, _ in
            if let attachment = value as? MarkdownActionAttachment { result.append(attachment) }
        }
        return result
    }

    func testParagraphWithoutAnActionLinkKeepsTheMarkdownRendering() {
        XCTAssertNil(MarkdownActionParagraph(source: "Plain [link](https://example.org)", baseURL: nil, actions: [url: action()]))
        XCTAssertNotNil(MarkdownActionParagraph(source: "Read [Project](\(url.absoluteString))", baseURL: nil, actions: [url: action()]))
    }

    func testCitedParagraphUsesTheArtemisTheme() throws {
        let text = try content("Plain `code` ~~gone~~")
        let rendered = MarkdownActionParagraph.attributedText(text, linked: []).text
        let string = rendered.string as NSString

        let plainFont = try XCTUnwrap(rendered.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
        XCTAssertEqual(plainFont.pointSize, 16)
        let style = try XCTUnwrap(rendered.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        XCTAssertEqual(style.lineSpacing, 4)
        let code = string.range(of: "code").location
        let codeFont = try XCTUnwrap(rendered.attribute(.font, at: code, effectiveRange: nil) as? UIFont)
        XCTAssertEqual(codeFont.pointSize, 16 * 0.85, accuracy: 0.01)
        XCTAssertTrue(codeFont.fontDescriptor.symbolicTraits.contains(.traitMonoSpace))
        XCTAssertEqual(rendered.attribute(.foregroundColor, at: code, effectiveRange: nil) as? UIColor, .systemRed)
        let gone = string.range(of: "gone").location
        XCTAssertEqual(rendered.attribute(.strikethroughStyle, at: gone, effectiveRange: nil) as? Int, NSUnderlineStyle.single.rawValue)
    }

    func testLinkSplitByFormattingBecomesOneBubble() throws {
        let text = try content("Read [Lecture **1**](\(url.absoluteString)).")
        let linked = MarkdownActionParagraph.linkedActions(in: text, actions: [url: action()])
        let rendered = MarkdownActionParagraph.attributedText(text, linked: linked)

        XCTAssertEqual(linked.count, 1)
        XCTAssertEqual(rendered.attachments.count, 1)
        XCTAssertEqual(rendered.text.string, "Read \u{FFFC}.")
    }

    func testUpdateWithTheSameAppearanceKeepsTheButtonsAndUsesTheNewClosure() throws {
        let text = try content("Read [Project](\(url.absoluteString)).")
        let view = UITextView(usingTextLayoutManager: true)
        let coordinator = MarkdownActionParagraph.Coordinator()
        var opened = ""
        coordinator.render(text, actions: [url: action { opened = "first" }], in: view)
        let original = try XCTUnwrap(attachments(in: view).first)

        coordinator.render(text, actions: [url: action { opened = "second" }], in: view)
        XCTAssertIdentical(attachments(in: view).first, original)
        original.action.open?()
        XCTAssertEqual(opened, "second")

        coordinator.render(text, actions: [url: action(title: "Renamed") { opened = "third" }], in: view)
        XCTAssertNotIdentical(attachments(in: view).first, original)
    }

    func testSummaryPagesSkipSourcesWithoutSummary() {
        let grouped = action(summary: "", group: group([action(title: "Second", summary: ""), action(title: "Third", summary: "Details")]))

        XCTAssertEqual(grouped.summaryPages.map(\.title), ["Third"])
        XCTAssertTrue(grouped.appearance.hasSummary)
        XCTAssertFalse(action(summary: "").appearance.hasSummary)
    }

    func testGroupedBubbleReadsAsOneSentenceAndOnlyOffersTheSummaryWhenItAlsoOpens() throws {
        let opening = try button(for: action(open: {}, group: group([action(title: "Second")])))
        XCTAssertEqual(opening.accessibilityLabel, "Project, plus 1 more")
        XCTAssertEqual(opening.accessibilityCustomActions?.map(\.name), ["Show summary"])

        let summaryOnly = try button(for: action())
        XCTAssertEqual(summaryOnly.accessibilityLabel, "Project")
        XCTAssertNil(summaryOnly.accessibilityCustomActions)
        XCTAssertTrue(summaryOnly.isEnabled)
    }

    func testCountCapsuleSpansTheBubbleAndIsDarkerInBothAppearances() throws {
        let background = MarkdownActionGroupBackground(badge: "+2", font: .systemFont(ofSize: 13))
        background.frame = CGRect(x: 0, y: 0, width: 120, height: 20)
        background.layoutIfNeeded()

        XCTAssertEqual(background.badgeCapsule.frame, background.bounds)
        XCTAssertEqual(background.titleCapsule.frame.width, 120 - background.badgeWidth, accuracy: 0.5)
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            let title = try brightness(background.titleCapsule.backgroundColor, traits)
            let badge = try brightness(background.badgeCapsule.backgroundColor, traits)
            XCTAssertLessThan(badge, title, "\(style.rawValue)")
        }
    }

    private func button(for action: MarkdownInlineAction) throws -> UIButton {
        // The provider holds its attachment weakly, as TextKit owns it.
        let attachment = MarkdownActionAttachment(action: action, labelFont: .systemFont(ofSize: 13))
        let provider = MarkdownActionAttachmentProvider(textAttachment: attachment, parentView: nil, textLayoutManager: nil,
                                                        location: NSTextContentStorage().documentRange.location)
        provider.loadView()
        return try withExtendedLifetime(attachment) { try XCTUnwrap(provider.view as? UIButton) }
    }

    private func brightness(_ color: UIColor?, _ traits: UITraitCollection) throws -> CGFloat {
        var white: CGFloat = 0
        XCTAssertTrue(try XCTUnwrap(color).resolvedColor(with: traits).getWhite(&white, alpha: nil))
        return white
    }
}
