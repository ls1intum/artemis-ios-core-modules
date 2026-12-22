import SwiftUI
import UIKit
import XCTest
import MarkdownUI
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

    func testCitedParagraphScalesWithDynamicTypeLikeMarkdownUI() throws {
        XCTAssertEqual(MarkdownActionParagraph.Style(dynamicTypeSize: .large, isQuote: false).fontSize, 16)
        let style = MarkdownActionParagraph.Style(dynamicTypeSize: .accessibility3, isQuote: false)
        let traits = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraLarge)
        XCTAssertEqual(style.fontSize, UIFontMetrics(forTextStyle: .body).scaledValue(for: 16, compatibleWith: traits))
        XCTAssertGreaterThan(style.fontSize, 16)

        let text = try content("Plain `code` [Project](\(url.absoluteString))")
        let rendered = MarkdownActionParagraph.attributedText(text, linked: MarkdownActionParagraph.linkedActions(in: text, actions: [url: action()]), style: style)
        let font = try XCTUnwrap(rendered.text.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
        XCTAssertEqual(font.pointSize, style.fontSize)
        let paragraph = try XCTUnwrap(rendered.text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        XCTAssertEqual(paragraph.lineSpacing, style.fontSize * 0.25, accuracy: 0.01)
        let code = (rendered.text.string as NSString).range(of: "code").location
        let codeFont = try XCTUnwrap(rendered.text.attribute(.font, at: code, effectiveRange: nil) as? UIFont)
        XCTAssertEqual(codeFont.pointSize, style.fontSize * 0.85, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(rendered.attachments.first).labelFont.pointSize, style.fontSize * 13 / 16, accuracy: 0.01)
    }

    func testStrongTextIsSemiboldAndQuotedTextIsSecondaryLikeTheTheme() throws {
        var style = MarkdownActionParagraph.Style()
        style.isQuote = true
        let text = try content("**Strong** ***both*** plain")
        let rendered = MarkdownActionParagraph.attributedText(text, linked: [], style: style).text
        let string = rendered.string as NSString

        let strong = try XCTUnwrap(rendered.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
        XCTAssertEqual(weight(of: strong), UIFont.Weight.semibold.rawValue, accuracy: 0.01)
        let both = try XCTUnwrap(rendered.attribute(.font, at: string.range(of: "both").location, effectiveRange: nil) as? UIFont)
        XCTAssertTrue(both.fontDescriptor.symbolicTraits.contains(.traitItalic))
        XCTAssertGreaterThan(weight(of: both), UIFont.Weight.regular.rawValue)
        let plain = try XCTUnwrap(rendered.attribute(.foregroundColor, at: string.range(of: "plain").location, effectiveRange: nil) as? UIColor)
        XCTAssertEqual(plain.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)),
                       UIColor(Color.secondaryText).resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)))
        let unquoted = MarkdownActionParagraph.attributedText(text, linked: []).text
        XCTAssertEqual(unquoted.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor, .label)
    }

    func testCitedHeadingsAndTableHeadersUseTheThemeTypography() throws {
        let text = try content("Plain [Project](\(url.absoluteString))")
        let linked = MarkdownActionParagraph.linkedActions(in: text, actions: [url: action()])
        let heading = MarkdownActionParagraph.Style(dynamicTypeSize: .large, isQuote: false, typography: .heading(scale: 1.5))
        let rendered = MarkdownActionParagraph.attributedText(text, linked: linked, style: heading)

        let font = try XCTUnwrap(rendered.text.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
        XCTAssertEqual(font.pointSize, 24)
        XCTAssertEqual(weight(of: font), UIFont.Weight.semibold.rawValue, accuracy: 0.01)
        let paragraph = try XCTUnwrap(rendered.text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        XCTAssertEqual(paragraph.lineSpacing, 24 * 0.125, accuracy: 0.01)
        // Buttons keep the body text's size in headings.
        XCTAssertEqual(try XCTUnwrap(rendered.attachments.first).labelFont.pointSize, 13, accuracy: 0.01)

        let header = MarkdownActionParagraph.Style(dynamicTypeSize: .large, isQuote: false, typography: .tableHeader)
        let headerFont = try XCTUnwrap(MarkdownActionParagraph.attributedText(text, linked: [], style: header).text.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
        XCTAssertEqual(headerFont.pointSize, 16)
        XCTAssertEqual(weight(of: headerFont), UIFont.Weight.semibold.rawValue, accuracy: 0.01)

        let smallest = MarkdownActionParagraph.Style(dynamicTypeSize: .large, isQuote: false, typography: .heading(scale: 0.85, isTertiary: true))
        let color = try XCTUnwrap(MarkdownActionParagraph.attributedText(text, linked: [], style: smallest).text.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor)
        let dark = UITraitCollection(userInterfaceStyle: .dark)
        XCTAssertEqual(color.resolvedColor(with: dark), UIColor(Color.tertiaryText).resolvedColor(with: dark))
    }

    func testButtonKeepsTheBodyHeightCenteredInAHeadingLine() {
        let body = UIFont.systemFont(ofSize: 16)
        let attachment = MarkdownActionAttachment(action: action(), bodyFont: body)
        let provider = MarkdownActionAttachmentProvider(textAttachment: attachment, parentView: nil, textLayoutManager: nil,
                                                        location: NSTextContentStorage().documentRange.location)
        let line = CGRect(x: 0, y: 0, width: 300, height: 40)
        func bounds(in font: UIFont) -> CGRect {
            provider.attachmentBounds(for: [.font: font], location: NSTextContentStorage().documentRange.location,
                                      textContainer: nil, proposedLineFragment: line, position: .zero)
        }

        let heading = UIFont.systemFont(ofSize: 32)
        let inHeading = bounds(in: heading)
        XCTAssertEqual(inHeading.height, body.ascender - body.descender, accuracy: 0.01)
        XCTAssertEqual(inHeading.midY, (heading.ascender + heading.descender) / 2, accuracy: 0.01)
        XCTAssertEqual(bounds(in: body).height, body.ascender - body.descender, accuracy: 0.01)
        let small = UIFont.systemFont(ofSize: 13)
        XCTAssertEqual(bounds(in: small).height, small.ascender - small.descender, accuracy: 0.01)
        withExtendedLifetime(attachment) {}
    }

    func testCitedHeadingKeepsOnlyItsInlineText() throws {
        let source = MarkdownContent("## Threads [Project](\(url.absoluteString))").renderMarkdown()
        let text = MarkdownActionBlockStyles.headingText(source, level: 2)

        XCTAssertEqual(text, "Threads [Project](\(url.absoluteString))")
        XCTAssertNotNil(MarkdownActionParagraph(source: text, baseURL: nil, actions: [url: action()]))
        XCTAssertEqual(MarkdownActionBlockStyles.headingText("Threads", level: 2), "Threads")
    }

    func testBundledIconsStayInACitedParagraphAndRemoteImagesKeepTheMarkdownRendering() throws {
        let source = "See ![Message](local://fa-message) [#13](mention://message/13) and [Project](\(url.absoluteString))"
        XCTAssertNotNil(MarkdownActionParagraph(source: source, baseURL: nil, actions: [url: action()]))
        XCTAssertNil(MarkdownActionParagraph(source: "![Photo](https://example.org/a.png) [Project](\(url.absoluteString))", baseURL: nil, actions: [url: action()]))

        let text = try content(source)
        let rendered = MarkdownActionParagraph.attributedText(text, linked: MarkdownActionParagraph.linkedActions(in: text, actions: [url: action()]))
        XCTAssertEqual(rendered.text.string, "See \u{FFFC} #13 and \u{FFFC}")
        let icon = try XCTUnwrap(rendered.text.attribute(.attachment, at: 4, effectiveRange: nil) as? NSTextAttachment)
        XCTAssertNotNil(icon.image)
        XCTAssertEqual(icon.accessibilityLabel, "Message")
        XCTAssertEqual(rendered.attachments.count, 1)
    }

    func testDismantlingReleasesTheButtons() throws {
        let view = UITextView(usingTextLayoutManager: true)
        let coordinator = MarkdownActionParagraph.Coordinator()
        view.delegate = coordinator
        coordinator.render(try content("Read [Project](\(url.absoluteString))."), actions: [url: action()], in: view)

        MarkdownActionParagraph.dismantleUIView(view, coordinator: coordinator)
        XCTAssertNil(view.delegate)
        XCTAssertTrue(attachments(in: view).isEmpty)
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

    func testGroupKeepsTheSingleCitationFillAndMarksTheCountAtTheTrailingEnd() throws {
        let single = try button(for: action())
        let grouped = try button(for: action(group: group([action(title: "Second")])))
        XCTAssertEqual(grouped.configuration?.background.backgroundColor, single.configuration?.background.backgroundColor)

        let background = MarkdownActionGroupBackground(badge: "+2", font: .systemFont(ofSize: 13))
        background.frame = CGRect(x: 0, y: 0, width: 120, height: 20)
        background.layoutIfNeeded()

        XCTAssertEqual(background.badgeSegment.frame.maxX, 120)
        XCTAssertEqual(background.badgeSegment.frame.width, background.badgeWidth, accuracy: 0.5)
        XCTAssertEqual(background.badgeSegment.layer.cornerRadius, 0)
        XCTAssertTrue(background.clipsToBounds)
        XCTAssertEqual(background.layer.cornerRadius, 10)
    }

    private func weight(of font: UIFont) -> CGFloat {
        let traits = font.fontDescriptor.object(forKey: .traits) as? [UIFontDescriptor.TraitKey: Any]
        return traits?[.weight] as? CGFloat ?? 0
    }

    private func button(for action: MarkdownInlineAction) throws -> UIButton {
        // The provider holds its attachment weakly, as TextKit owns it.
        let attachment = MarkdownActionAttachment(action: action, bodyFont: .systemFont(ofSize: 16))
        let provider = MarkdownActionAttachmentProvider(textAttachment: attachment, parentView: nil, textLayoutManager: nil,
                                                        location: NSTextContentStorage().documentRange.location)
        provider.loadView()
        return try withExtendedLifetime(attachment) { try XCTUnwrap(provider.view as? UIButton) }
    }
}
