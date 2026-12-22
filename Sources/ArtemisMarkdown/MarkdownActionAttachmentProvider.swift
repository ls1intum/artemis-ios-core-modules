import DesignLibrary
import SwiftUI
import UIKit

// TextKit's override nonisolateds access UI state only after asserting main-actor isolation.
@MainActor
final class MarkdownActionAttachmentProvider: NSTextAttachmentViewProvider, UIPopoverPresentationControllerDelegate, UIGestureRecognizerDelegate, @unchecked Sendable {
    override nonisolated func loadView() {
        // This provider is created only by the paragraph's main-thread UITextView.
        // Wrapped, because a release build rejects sending a plain `self` to the main actor, although the class is Sendable.
        let sendable = SendableProvider(provider: self)
        MainActor.assumeIsolated { sendable.provider.installButton() }
    }

    private struct SendableProvider: @unchecked Sendable {
        let provider: MarkdownActionAttachmentProvider
    }

    private var action: MarkdownInlineAction? {
        (textAttachment as? MarkdownActionAttachment)?.action
    }

    private func installButton() {
        guard let attachment = textAttachment as? MarkdownActionAttachment else { return }
        let appearance = attachment.action.appearance
        var configuration = UIButton.Configuration.tinted()
        configuration.cornerStyle = .capsule
        let font = AttributeContainer().font(attachment.labelFont)
        configuration.attributedTitle = AttributedString(appearance.title, attributes: font)
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: .xs + .s, bottom: 0, trailing: .xs + .s)
        if let badge = appearance.badge {
            let background = MarkdownActionGroupBackground(badge: badge, font: attachment.labelFont)
            configuration.background.customView = background
            configuration.contentInsets.trailing += background.badgeWidth
        }
        configuration.image = UIImage(systemName: appearance.systemImage, withConfiguration: UIImage.SymbolConfiguration(font: attachment.labelFont))
        configuration.imagePadding = .s
        configuration.titleLineBreakMode = .byTruncatingTail
        let button = UIButton(configuration: configuration)
        button.accessibilityLabel = appearance.accessibilityLabel
        button.isEnabled = appearance.canOpen || appearance.hasSummary
        button.addAction(UIAction { [weak self] _ in self?.performPrimaryAction() }, for: .touchUpInside)
        // Installed even without a summary: it keeps the text view's selection loupe off the bubble.
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        longPress.delegate = self
        button.addGestureRecognizer(longPress)
        if appearance.canOpen && appearance.hasSummary {
            button.accessibilityCustomActions = [UIAccessibilityCustomAction(name: attachment.action.summaryActionTitle) { [weak self] _ in
                self?.showSummary()
                return self != nil
            }]
        }
        view = button
    }

    private func performPrimaryAction() {
        if let open = action?.open { open() } else { showSummary() }
    }

    override nonisolated func attachmentBounds(for attributes: [NSAttributedString.Key: Any], location: any NSTextLocation,
                                               textContainer: NSTextContainer?, proposedLineFragment: CGRect, position: CGPoint) -> CGRect {
        // `view` itself is nonisolated in UIKit. Only the button's size is UI state.
        let button = view
        let size = MainActor.assumeIsolated { button?.intrinsicContentSize ?? .zero }
        let available = max(.buttonMinSize, proposedLineFragment.width)
        let text = attributes[.font] as? UIFont ?? .systemFont(ofSize: MarkdownActionParagraph.baseFontSize)
        let body = (textAttachment as? MarkdownActionAttachment)?.bodyFont ?? text
        let textHeight = text.ascender - text.descender
        // The button keeps the body text's height, centered in a heading's line. Staying inside the text's ascent and descent
        // keeps TextKit from expanding the line.
        let height = min(textHeight, body.ascender - body.descender)
        return CGRect(x: 0, y: text.descender + (textHeight - height) / 2, width: min(available, max(.buttonMinSize, size.width)), height: height)
    }

    func adaptivePresentationStyle(for controller: UIPresentationController) -> UIModalPresentationStyle {
        .none
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        guard otherGestureRecognizer is UILongPressGestureRecognizer,
              let button = gestureRecognizer.view, let ancestor = otherGestureRecognizer.view,
              button !== ancestor, button.isDescendant(of: ancestor) else { return false }
        // Selection gestures on TextKit's enclosing views must wait for the citation's long press.
        return sequence(first: ancestor, next: \.superview).contains { $0 is UITextView }
    }

    @objc
    private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
        if gesture.state == .began { showSummary() }
    }

    private func showSummary() {
        guard let action, !action.summaryPages.isEmpty,
              let view, let window = view.window, let responder = view.next,
              let controller = sequence(first: responder, next: { $0.next }).compactMap({ $0 as? UIViewController }).first,
              controller.presentedViewController == nil else { return }

        let available = window.safeAreaLayoutGuide.layoutFrame.size
        let width = min(320, available.width - 2 * .l)
        let maxHeight = min(360, available.height * 0.6)
        let content = MarkdownActionSummaryView(action: action) { [weak controller] height in
            guard height > 0, let presented = controller?.presentedViewController else { return }
            presented.preferredContentSize = CGSize(width: width, height: min(maxHeight, ceil(height)))
        } open: { [weak controller] open in
            controller?.dismiss(animated: true, completion: open)
        }
        let summary = UIHostingController(rootView: content)
        summary.preferredContentSize = CGSize(width: width, height: min(maxHeight, 160))
        summary.modalPresentationStyle = .popover
        summary.popoverPresentationController?.delegate = self
        summary.popoverPresentationController?.sourceView = view
        summary.popoverPresentationController?.sourceRect = view.bounds
        controller.present(summary, animated: true)
    }
}
