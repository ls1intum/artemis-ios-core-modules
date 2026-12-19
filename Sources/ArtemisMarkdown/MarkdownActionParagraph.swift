import DesignLibrary
import SwiftUI
import UIKit

/// TextKit lays out interactive attachments in the same line fragments as the paragraph.
@MainActor
struct MarkdownActionParagraph: UIViewRepresentable {
    // Mirrors `Theme.artemis`, whose text has a fixed size, so cited and uncited paragraphs look the same.
    nonisolated static let fontSize: CGFloat = 16
    nonisolated static let lineSpacing: CGFloat = 4
    nonisolated static let codeScale: CGFloat = 0.85
    nonisolated static let labelFontSize: CGFloat = 13

    @Environment(\.openURL) private var openURL
    private let content: AttributedString
    private let actions: [URL: MarkdownInlineAction]

    init?(source: String, baseURL: URL?, actions: [URL: MarkdownInlineAction]) {
        guard actions.keys.contains(where: { source.contains($0.absoluteString) }) else { return nil }
        // MarkdownUI has already parsed the containing block. Foundation preserves its inline formatting.
        // A paragraph Foundation cannot parse keeps MarkdownUI's own rendering, so the error needs no handling.
        guard let content = try? AttributedString(
            markdown: source.trimmingCharacters(in: .newlines),
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace),
            baseURL: baseURL
        ), !Self.linkedActions(in: content, actions: actions).isEmpty else { return nil }
        self.content = content
        self.actions = actions
    }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView(usingTextLayoutManager: true)
        view.isEditable = false
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.linkTextAttributes = [.foregroundColor: UIColor(Color.Artemis.artemisBlue)]
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.openURL = openURL
        context.coordinator.render(content, actions: actions, in: view)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return CGSize(width: width, height: ceil(uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height))
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// Contiguous runs with the same destination form one link, even when formatting splits its label.
    static func linkedActions(in content: AttributedString, actions: [URL: MarkdownInlineAction]) -> [(range: NSRange, action: MarkdownInlineAction)] {
        content.runs[\.link].compactMap { link, range in
            link.flatMap { actions[$0] }.map { (NSRange(range, in: content), $0) }
        }
    }

    static func attributedText(_ content: AttributedString, linked: [(range: NSRange, action: MarkdownInlineAction)])
        -> (text: NSAttributedString, attachments: [MarkdownActionAttachment]) {
        let result = NSMutableAttributedString(attributedString: NSAttributedString(content))
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        for run in content.runs {
            result.addAttributes(attributes(for: run.inlinePresentationIntent, paragraph: paragraph), range: NSRange(run.range, in: content))
        }
        let labelFont = UIFont.systemFont(ofSize: labelFontSize)
        var attachments: [MarkdownActionAttachment] = []
        for (range, action) in linked.reversed() {
            var attributes = result.attributes(at: range.location, effectiveRange: nil)
            attributes.removeValue(forKey: .link)
            let attachment = MarkdownActionAttachment(action: action, labelFont: labelFont)
            result.replaceCharacters(in: range, with: NSAttributedString(attachment: attachment, attributes: attributes))
            attachments.insert(attachment, at: 0)
        }
        return (result, attachments)
    }

    private static func attributes(for intent: InlinePresentationIntent?, paragraph: NSParagraphStyle) -> [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [.paragraphStyle: paragraph, .foregroundColor: UIColor.label]
        let intent = intent ?? []
        var font = UIFont.systemFont(ofSize: fontSize)
        if intent.contains(.code) {
            font = .monospacedSystemFont(ofSize: fontSize * codeScale, weight: .regular)
            attributes[.foregroundColor] = UIColor.systemRed
        }
        var traits = font.fontDescriptor.symbolicTraits
        if intent.contains(.stronglyEmphasized) { traits.insert(.traitBold) }
        if intent.contains(.emphasized) { traits.insert(.traitItalic) }
        attributes[.font] = font.fontDescriptor.withSymbolicTraits(traits).map { UIFont(descriptor: $0, size: font.pointSize) } ?? font
        if intent.contains(.strikethrough) {
            attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        return attributes
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var openURL: OpenURLAction?
        private var renderedContent: AttributedString?
        private var renderedAppearances: [MarkdownInlineAction.Appearance] = []
        private var attachments: [MarkdownActionAttachment] = []

        /// Replacing the text would recreate every button, which cancels touches and detaches an open summary.
        func render(_ content: AttributedString, actions: [URL: MarkdownInlineAction], in view: UITextView) {
            let linked = MarkdownActionParagraph.linkedActions(in: content, actions: actions)
            let appearances = linked.map(\.action.appearance)
            if content == renderedContent, appearances == renderedAppearances {
                for (attachment, link) in zip(attachments, linked) {
                    attachment.action = link.action
                }
                return
            }
            let rendered = MarkdownActionParagraph.attributedText(content, linked: linked)
            view.attributedText = rendered.text
            attachments = rendered.attachments
            renderedContent = content
            renderedAppearances = appearances
        }

        func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
            guard case .link(let url) = textItem.content else { return defaultAction }
            return UIAction { [weak self] _ in self?.openURL?(url) }
        }

        func textView(_ textView: UITextView, menuConfigurationFor textItem: UITextItem, defaultMenu: UIMenu) -> UITextItem.MenuConfiguration? {
            // Inline buttons present their own summaries. TextKit's attachment preview would appear over them.
            if case .textAttachment(let attachment) = textItem.content, attachment is MarkdownActionAttachment {
                return nil
            }
            return UITextItem.MenuConfiguration(menu: defaultMenu)
        }
    }
}
