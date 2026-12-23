import QuickLook
import XCTest
@testable import DesignLibrary

/// An app that asks before it shares a file must not have the share button of the system next to its own.
@MainActor
final class QuickLookControllerTests: XCTestCase {

    func testPreviewIsAtTheTopByDefault() {
        let controller = QuickLookController.navigationController(for: QLPreviewController(), showsShareButton: true)
        XCTAssertTrue(controller.topViewController is QLPreviewController)
    }

    func testPreviewCannotAddItsButtonsWithoutTheShareButton() throws {
        let controller = QuickLookController.navigationController(for: QLPreviewController(), showsShareButton: false)
        let content = try XCTUnwrap(controller.topViewController)
        content.loadViewIfNeeded()

        XCTAssertFalse(content is QLPreviewController)
        XCTAssertTrue(content.children.first is QLPreviewController)
        XCTAssertTrue(controller.isNavigationBarHidden)
        XCTAssertTrue((content.navigationItem.rightBarButtonItems ?? []).isEmpty)
        XCTAssertTrue((content.toolbarItems ?? []).isEmpty)
        XCTAssertEqual(content.children.first?.view.frame, content.view.bounds)
    }
}
