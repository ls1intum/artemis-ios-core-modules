import UIKit

final class MarkdownActionAttachment: NSTextAttachment {
    /// Updated in place while the button looks the same, so taps always run the latest closure.
    var action: MarkdownInlineAction

    let labelFont: UIFont

    init(action: MarkdownInlineAction, labelFont: UIFont) {
        self.action = action
        self.labelFont = labelFont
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
