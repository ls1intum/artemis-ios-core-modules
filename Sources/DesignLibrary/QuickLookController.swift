//
//  SwiftUIView.swift
//  
//
//  Created by Sven Andabaka on 30.04.23.
//

import SwiftUI
import QuickLook

public struct QuickLookController: UIViewControllerRepresentable {

    var url: URL
    let showsShareButton: Bool

    /// - Parameter showsShareButton: Pass `false` to leave out the share button of the system and offer one of your own,
    /// for example to ask the user first.
    public init(url: URL, showsShareButton: Bool = true) {
        self.url = url
        self.showsShareButton = showsShareButton
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    public func updateUIViewController(_ viewController: UINavigationController, context: UIViewControllerRepresentableContext<QuickLookController>) {
        let content = viewController.topViewController
        let controller = (content as? PreviewContainer)?.preview ?? content as? QLPreviewController
        controller?.reloadData()
    }

    public func makeUIViewController(context: Context) -> UINavigationController {
        let controller = QLPreviewController()

        controller.dataSource = context.coordinator
        controller.reloadData()
        return Self.navigationController(for: controller, showsShareButton: showsShareButton)
    }

    static func navigationController(for preview: QLPreviewController, showsShareButton: Bool) -> UINavigationController {
        guard !showsShareButton else {
            return UINavigationController(rootViewController: preview)
        }
        let navigationController = UINavigationController(rootViewController: PreviewContainer(preview: preview))
        // Without the title and the buttons of the preview the bar would be empty.
        navigationController.isNavigationBarHidden = true
        return navigationController
    }

    /// Shows a preview without its buttons. The preview adds them to its own navigation item, which the navigation bar
    /// only shows for the controller that it contains directly.
    private final class PreviewContainer: UIViewController {
        let preview: QLPreviewController

        init(preview: QLPreviewController) {
            self.preview = preview
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func viewDidLoad() {
            super.viewDidLoad()
            addChild(preview)
            preview.view.frame = view.bounds
            preview.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(preview.view)
            preview.didMove(toParent: self)
        }
    }

    public class Coordinator: NSObject, QLPreviewControllerDataSource {
        var parent: QuickLookController

        init(_ qlPreviewController: QuickLookController) {
            self.parent = qlPreviewController
            super.init()
        }
        public func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
            return 1
        }
        public func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            return self.parent.url as QLPreviewItem
        }
    }
}
