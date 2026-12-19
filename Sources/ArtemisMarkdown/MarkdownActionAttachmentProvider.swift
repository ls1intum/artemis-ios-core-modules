import DesignLibrary
import SwiftUI
import UIKit

// TextKit's override nonisolateds access UI state only after asserting main-actor isolation.
@MainActor
final class MarkdownActionAttachmentProvider: NSTextAttachmentViewProvider, UIPopoverPresentationControllerDelegate, UIGestureRecognizerDelegate, @unchecked Sendable {
    override nonisolated func loadView() {
        // This provider is created only by the paragraph's main-thread UITextView.
        MainActor.assumeIsolated { installButton() }
    }

    private func installButton() {
        guard let attachment = textAttachment as? MarkdownActionAttachment else { return }
        let action = attachment.action
        var configuration = UIButton.Configuration.tinted()
        configuration.cornerStyle = .capsule
        let font = AttributeContainer().font(attachment.labelFont)
        configuration.attributedTitle = AttributedString(action.title, attributes: font)
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: .xs + .s, bottom: 0, trailing: .xs + .s)
        if let group = action.group {
            let background = MarkdownActionGroupBackground(badge: group.badge, font: attachment.labelFont)
            configuration.background.backgroundColor = .clear
            configuration.background.customView = background
            configuration.contentInsets.trailing += background.badgeWidth
        }
        configuration.image = UIImage(systemName: action.systemImage, withConfiguration: UIImage.SymbolConfiguration(font: attachment.labelFont))
        configuration.imagePadding = .s
        configuration.titleLineBreakMode = .byTruncatingTail
        let button = UIButton(configuration: configuration)
        button.accessibilityLabel = action.group.map { action.title + " " + $0.badge } ?? action.title
        let hasSummary = !action.summary.isEmpty || action.group != nil
        button.isEnabled = action.open != nil || hasSummary
        button.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if let open = action.open { open() } else { self.showSummary() }
        }, for: .touchUpInside)
        if hasSummary {
            let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
            longPress.delegate = self
            button.addGestureRecognizer(longPress)
            button.accessibilityCustomActions = [UIAccessibilityCustomAction(name: action.summaryActionTitle) { [weak self] _ in
                self?.showSummary()
                return self != nil
            }]
        }
        view = button
    }

    override nonisolated func attachmentBounds(for attributes: [NSAttributedString.Key: Any], location: any NSTextLocation,
                                               textContainer: NSTextContainer?, proposedLineFragment: CGRect, position: CGPoint) -> CGRect {
        let button = view
        let size = MainActor.assumeIsolated { button?.intrinsicContentSize ?? .zero }
        let available = max(44, proposedLineFragment.width)
        let font = attributes[.font] as? UIFont ?? .preferredFont(forTextStyle: .body)
        // Keep the attachment inside the text's ascent and descent so TextKit does not expand the line.
        return CGRect(x: 0, y: font.descender, width: min(available, max(44, size.width)), height: font.ascender - font.descender)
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
        guard let attachment = textAttachment as? MarkdownActionAttachment,
              let view, let window = view.window, let responder = view.next,
              let controller = sequence(first: responder, next: { $0.next }).compactMap({ $0 as? UIViewController }).first,
              controller.presentedViewController == nil else { return }

        let available = window.safeAreaLayoutGuide.layoutFrame.size
        let width = min(320, available.width - 32)
        let maxHeight = min(360, available.height * 0.6)
        let content = MarkdownActionSummaryView(action: attachment.action) { [weak controller] height in
            guard let presented = controller?.presentedViewController else { return }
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
