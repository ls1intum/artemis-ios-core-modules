import DesignLibrary
import SwiftUI
import UIKit

extension EnvironmentValues {
    /// Set by the theme's blockquote, whose text MarkdownUI styles out of reach of a UIKit paragraph.
    @Entry var isMarkdownQuote = false
}

/// TextKit lays out interactive attachments in the same line fragments as the paragraph.
@MainActor
struct MarkdownActionParagraph: UIViewRepresentable {
    // Mirrors `Theme.artemis`, so cited and uncited paragraphs look the same.
    nonisolated static let baseFontSize: CGFloat = 16
    nonisolated static let lineSpacing: CGFloat = 0.25
    nonisolated static let codeScale: CGFloat = 0.85
    nonisolated static let labelScale: CGFloat = 13 / 16

    /// How the containing block sets its text in `Theme.gitHub`, relative to the body text.
    struct Typography: Equatable {
        var scale: CGFloat = 1
        var isStrong = false
        var lineSpacing = MarkdownActionParagraph.lineSpacing
        var isTertiary = false

        static let body = Typography()
        static let tableHeader = Typography(isStrong: true)

        static func heading(scale: CGFloat, isTertiary: Bool = false) -> Typography {
            Typography(scale: scale, isStrong: true, lineSpacing: 0.125, isTertiary: isTertiary)
        }
    }

    /// What the paragraph takes from its surroundings, so a change re-renders it.
    struct Style: Equatable {
        var bodyFontSize = MarkdownActionParagraph.baseFontSize
        var typography = Typography.body
        var isQuote = false

        var fontSize: CGFloat { bodyFontSize * typography.scale }

        /// MarkdownUI scales the theme's text size relative to the body style.
        init(dynamicTypeSize: DynamicTypeSize, isQuote: Bool, typography: Typography = .body) {
            let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
            self.bodyFontSize = UIFontMetrics(forTextStyle: .body).scaledValue(for: MarkdownActionParagraph.baseFontSize, compatibleWith: traits)
            self.typography = typography
            self.isQuote = isQuote
        }

        init() {}
    }

    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.isMarkdownQuote) private var isQuote
    private let content: AttributedString
    private let actions: [URL: MarkdownInlineAction]
    private let typography: Typography

    init?(source: String, baseURL: URL?, actions: [URL: MarkdownInlineAction], typography: Typography = .body) {
        guard actions.keys.contains(where: { source.contains($0.absoluteString) }) else { return nil }
        // MarkdownUI has already parsed the containing block. Foundation preserves its inline formatting.
        // A paragraph Foundation cannot parse keeps MarkdownUI's own rendering, so the error needs no handling.
        guard let content = try? AttributedString(
            markdown: source.trimmingCharacters(in: .newlines),
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace),
            baseURL: baseURL
        ), !Self.linkedActions(in: content, actions: actions).isEmpty,
              // MarkdownUI loads remote images. Such a paragraph keeps its rendering, with the actions as links.
              !content.runs.contains(where: { $0.imageURL.map { Self.inlineImage(at: $0) == nil } ?? false }) else { return nil }
        self.content = content
        self.actions = actions
        self.typography = typography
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
        context.coordinator.render(content, actions: actions, style: Style(dynamicTypeSize: dynamicTypeSize, isQuote: isQuote, typography: typography), in: view)
    }

    static func dismantleUIView(_ view: UITextView, coordinator: Coordinator) {
        // Ends delegate calls and releases the buttons with the view, not whenever UIKit frees the text view.
        view.delegate = nil
        view.attributedText = nil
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

    /// The bundled icons that the reference visitors insert, as `ArtemisInlineImageProvider` resolves them.
    static func inlineImage(at url: URL) -> UIImage? {
        guard url.scheme == "local", let name = url.host(percentEncoded: false) else { return nil }
        return UIImage(named: name, in: .module, with: nil)
    }

    static func attributedText(_ content: AttributedString, linked: [(range: NSRange, action: MarkdownInlineAction)], style: Style = Style())
        -> (text: NSAttributedString, attachments: [MarkdownActionAttachment]) {
        let result = NSMutableAttributedString(attributedString: NSAttributedString(content))
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = style.fontSize * style.typography.lineSpacing
        for run in content.runs {
            result.addAttributes(attributes(for: run.inlinePresentationIntent, style: style, paragraph: paragraph), range: NSRange(run.range, in: content))
        }
        let bodyFont = UIFont.systemFont(ofSize: style.bodyFontSize)
        let actions: [(range: NSRange, attachment: NSTextAttachment)] = linked.map {
            ($0.range, MarkdownActionAttachment(action: $0.action, bodyFont: bodyFont))
        }
        let images: [(range: NSRange, attachment: NSTextAttachment)] = content.runs.compactMap { run in
            let range = NSRange(run.range, in: content)
            // An image inside an action's label becomes part of that action's bubble.
            guard let image = run.imageURL.flatMap(inlineImage(at:)),
                  !linked.contains(where: { NSIntersectionRange($0.range, range).length > 0 }) else { return nil }
            let attachment = NSTextAttachment(image: image)
            attachment.accessibilityLabel = String(content[run.range].characters)
            return (range, attachment)
        }
        // Replacing from the end keeps the earlier ranges valid.
        for (range, attachment) in (actions + images).sorted(by: { $0.range.location > $1.range.location }) {
            var attributes = result.attributes(at: range.location, effectiveRange: nil)
            attributes.removeValue(forKey: .link)
            result.replaceCharacters(in: range, with: NSAttributedString(attachment: attachment, attributes: attributes))
        }
        return (result, actions.compactMap { $0.attachment as? MarkdownActionAttachment })
    }

    private static func attributes(for intent: InlinePresentationIntent?, style: Style, paragraph: NSParagraphStyle) -> [NSAttributedString.Key: Any] {
        let intent = intent ?? []
        let isCode = intent.contains(.code)
        let size = isCode ? style.fontSize * codeScale : style.fontSize
        // `Theme.gitHub` sets strong text, headings and table headers in semibold.
        let weight: UIFont.Weight = intent.contains(.stronglyEmphasized) || style.typography.isStrong ? .semibold : .regular
        var font = isCode ? UIFont.monospacedSystemFont(ofSize: size, weight: weight) : .systemFont(ofSize: size, weight: weight)
        if intent.contains(.emphasized), let italic = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.traitItalic)) {
            font = UIFont(descriptor: italic, size: size)
        }
        let color: UIColor = if isCode {
            .systemRed
        } else if style.isQuote {
            UIColor(Color.secondaryText)
        } else if style.typography.isTertiary {
            UIColor(Color.tertiaryText)
        } else {
            .label
        }
        var attributes: [NSAttributedString.Key: Any] = [.paragraphStyle: paragraph, .font: font, .foregroundColor: color]
        if intent.contains(.strikethrough) {
            attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        return attributes
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var openURL: OpenURLAction?
        private var renderedContent: AttributedString?
        private var renderedStyle: Style?
        private var renderedAppearances: [MarkdownInlineAction.Appearance] = []
        private var attachments: [MarkdownActionAttachment] = []

        /// Replacing the text would recreate every button, which cancels touches and detaches an open summary.
        func render(_ content: AttributedString, actions: [URL: MarkdownInlineAction], style: Style = Style(), in view: UITextView) {
            let linked = MarkdownActionParagraph.linkedActions(in: content, actions: actions)
            let appearances = linked.map(\.action.appearance)
            if content == renderedContent, style == renderedStyle, appearances == renderedAppearances {
                for (attachment, link) in zip(attachments, linked) {
                    attachment.action = link.action
                }
                return
            }
            let rendered = MarkdownActionParagraph.attributedText(content, linked: linked, style: style)
            view.attributedText = rendered.text
            attachments = rendered.attachments
            renderedContent = content
            renderedStyle = style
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
