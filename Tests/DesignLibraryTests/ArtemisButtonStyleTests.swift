import SwiftUI
import XCTest
@testable import DesignLibrary

/// The text of a button shrinks to fit a narrow button, but it keeps its size where only the height is short.
@MainActor
final class ArtemisButtonStyleTests: XCTestCase {
    private func size(width: CGFloat, height: CGFloat) -> CGSize {
        let button = Button("Sign in") {}
            .buttonStyle(ArtemisButton())
        return UIHostingController(rootView: button).sizeThatFits(in: CGSize(width: width, height: height))
    }

    func testShortHeightDoesNotShrinkTheText() {
        XCTAssertEqual(size(width: 300, height: 20), size(width: 300, height: 1000))
    }
}
