import UIKit

final class MarkdownActionAttachment: NSTextAttachment {
    /// Updated in place while the button looks the same, so taps always run the latest closure.
    var action: MarkdownInlineAction

    /// The body text's font. Buttons keep its size in headings, as in the web client's chat.
    let bodyFont: UIFont
    let labelFont: UIFont

    init(action: MarkdownInlineAction, bodyFont: UIFont) {
        self.action = action
        self.bodyFont = bodyFont
        self.labelFont = bodyFont.withSize(bodyFont.pointSize * MarkdownActionParagraph.labelScale)
        super.init(data: nil, ofType: nil)
        allowsTextAttachmentView = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var usesTextAttachmentView: Bool { true }

    override func viewProvider(for parentView: UIView?, location: any NSTextLocation,
                               textContainer: NSTextContainer?) -> NSTextAttachmentViewProvider? {
        let provider = MarkdownActionAttachmentProvider(textAttachment: self, parentView: parentView,
                                                        textLayoutManager: textContainer?.textLayoutManager, location: location)
        provider.tracksTextAttachmentViewBounds = true
        return provider
    }
}
