import SwiftUI
import UserStore
import XCTest
@testable import Login

/// The rows of the universities must not change their height once a logo is loaded, as a tap would then hit another one.
@MainActor
final class InstitutionLogoTests: XCTestCase {
    func testALogoThatIsNotLoadedTakesTheSpaceOfTheArtemisLogo() {
        // Without a window nothing is loaded.
        let pending = size(of: InstitutionLogo(institution: .hochschuleMuenchen))
        let artemis = size(of: InstitutionLogo(institution: .custom(nil)))

        XCTAssertEqual(pending.width, 60, accuracy: 1)
        XCTAssertEqual(pending, artemis)
    }

    private func size(of logo: InstitutionLogo) -> CGSize {
        UIHostingController(rootView: logo.frame(width: 60)).sizeThatFits(in: CGSize(width: 60, height: 500))
    }
}
