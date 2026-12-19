import SwiftUI
import UIKit

/// TextKit lays out interactive attachments in the same line fragments as the paragraph.
@MainActor
struct MarkdownActionParagraph: UIViewRepresentable {
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let content: AttributedString
    private let actions: [URL: MarkdownInlineAction]

    init?(source: String, baseURL: URL?, actions: [URL: MarkdownInlineAction]) {
        guard actions.keys.contains(where: { source.contains($0.absoluteString) }) else { return nil }
        // MarkdownUI has already parsed the containing block. Foundation preserves its inline formatting.
        guard let content = try? AttributedString(
            markdown: source.trimmingCharacters(in: .newlines),
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace),
            baseURL: baseURL
        ), content.runs.contains(where: { $0.link.flatMap { actions[$0] } != nil }) else { return nil }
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
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        _ = dynamicTypeSize
        context.coordinator.openURL = openURL
        let result = NSMutableAttributedString(attributedString: NSAttributedString(content))
        let font = UIFont.preferredFont(forTextStyle: .body, compatibleWith: view.traitCollection)
        let labelFont = UIFont.preferredFont(forTextStyle: .footnote, compatibleWith: view.traitCollection)
        var location = 0
        var attachments: [(NSRange, MarkdownInlineAction)] = []
        for run in content.runs {
            let length = String(content[run.range].characters).utf16.count
            let range = NSRange(location: location, length: length)
            location += length
            if let action = run.link.flatMap({ actions[$0] }) {
                attachments.append((range, action))
            }
            result.addAttributes([.font: inlineFont(font, intent: run.inlinePresentationIntent), .foregroundColor: UIColor.label], range: range)
        }
        for (range, action) in attachments.reversed() {
            var attributes = result.attributes(at: range.location, effectiveRange: nil)
            attributes.removeValue(forKey: .link)
            let attachment = NSAttributedString(attachment: MarkdownActionAttachment(action: action, labelFont: labelFont), attributes: attributes)
            result.replaceCharacters(in: range, with: attachment)
        }
        view.attributedText = result
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0 else { return nil }
        return CGSize(width: width, height: ceil(uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height))
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    private func inlineFont(_ body: UIFont, intent: InlinePresentationIntent?) -> UIFont {
        guard let intent else { return body }
        let font = intent.contains(.code) ? UIFont.monospacedSystemFont(ofSize: body.pointSize, weight: .regular) : body
        var traits = font.fontDescriptor.symbolicTraits
        if intent.contains(.stronglyEmphasized) { traits.insert(.traitBold) }
        if intent.contains(.emphasized) { traits.insert(.traitItalic) }
        return font.fontDescriptor.withSymbolicTraits(traits).map { UIFont(descriptor: $0, size: font.pointSize) } ?? font
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var openURL: OpenURLAction?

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
