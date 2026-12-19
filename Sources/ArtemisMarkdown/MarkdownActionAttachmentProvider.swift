import SwiftUI
import UIKit

// TextKit's override nonisolateds access UI state only after asserting main-actor isolation.
@MainActor
final class MarkdownActionAttachmentProvider: NSTextAttachmentViewProvider, UIContextMenuInteractionDelegate, @unchecked Sendable {
    override nonisolated func loadView() {
        // This provider is created only by the paragraph's main-thread UITextView.
        MainActor.assumeIsolated { installButton() }
    }

    private func installButton() {
        guard let attachment = textAttachment as? MarkdownActionAttachment else { return }
        let action = attachment.action
        var configuration = UIButton.Configuration.tinted()
        configuration.cornerStyle = .capsule
        configuration.attributedTitle = AttributedString(action.title, attributes: AttributeContainer().font(attachment.labelFont))
        configuration.image = UIImage(systemName: action.systemImage, withConfiguration: UIImage.SymbolConfiguration(font: attachment.labelFont))
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6)
        configuration.imagePadding = 4
        configuration.titleLineBreakMode = .byTruncatingTail
        let button = UIButton(configuration: configuration)
        button.accessibilityLabel = action.title
        button.isEnabled = action.open != nil || !action.summary.isEmpty
        button.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if let open = action.open { open() } else { self.showSummary() }
        }, for: .touchUpInside)
        if !action.summary.isEmpty {
            button.addInteraction(UIContextMenuInteraction(delegate: self))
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

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard let attachment = textAttachment as? MarkdownActionAttachment else { return nil }
        let action = attachment.action
        return UIContextMenuConfiguration(identifier: nil, previewProvider: { Self.summaryController(action) }) { [weak self] _ in
            UIMenu(children: [UIAction(title: action.summaryActionTitle, image: UIImage(systemName: "text.alignleft")) { [weak self] _ in
                self?.showSummary()
            }])
        }
    }

    private func showSummary() {
        guard let attachment = textAttachment as? MarkdownActionAttachment, !attachment.action.summary.isEmpty,
              let view, let responder = view.next, let controller = sequence(first: responder, next: { $0.next })
                .compactMap({ $0 as? UIViewController }).first else { return }
        let summary = Self.summaryController(attachment.action)
        summary.modalPresentationStyle = .popover
        summary.popoverPresentationController?.sourceView = view
        summary.popoverPresentationController?.sourceRect = view.bounds
        controller.present(summary, animated: true)
    }

    private static func summaryController(_ action: MarkdownInlineAction) -> UIViewController {
        let controller = UIHostingController(rootView: ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(action.title).font(.headline)
                Text(action.summary).font(.body)
            }
            .padding()
        })
        controller.preferredContentSize = CGSize(width: 300, height: 220)
        return controller
    }
}
