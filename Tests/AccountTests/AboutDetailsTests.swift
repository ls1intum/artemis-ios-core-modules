import XCTest
@testable import Account

/// The about screen links to the privacy policy and the imprint, which every Artemis server serves below its own address,
/// and shows which build of the app the user runs, which a bug report needs.
final class AboutDetailsTests: XCTestCase {

    func testLegalDocumentsLiveBelowTheServerAddress() {
        let details = AboutDetails(serverURL: URL(string: "https://artemis.tum.de"), bundleInfo: [:])

        XCTAssertEqual(details.privacyURL?.absoluteString, "https://artemis.tum.de/privacy")
        XCTAssertEqual(details.imprintURL?.absoluteString, "https://artemis.tum.de/imprint")
    }

    func testAServerAddressWithPathAndTrailingSlashKeepsItsPath() {
        let details = AboutDetails(serverURL: URL(string: "https://example.org/artemis/"), bundleInfo: [:])

        XCTAssertEqual(details.privacyURL?.absoluteString, "https://example.org/artemis/privacy")
        XCTAssertEqual(details.imprintURL?.absoluteString, "https://example.org/artemis/imprint")
    }

    func testWithoutAServerThereAreNoLegalDocuments() {
        let details = AboutDetails(serverURL: nil, bundleInfo: [:])

        XCTAssertNil(details.privacyURL)
        XCTAssertNil(details.imprintURL)
    }

    func testVersionShowsTheBuildNumberInParentheses() {
        let details = AboutDetails(serverURL: nil, bundleInfo: ["CFBundleShortVersionString": "3.2.1", "CFBundleVersion": "42"])

        XCTAssertEqual(details.version, "3.2.1 (42)")
    }

    func testVersionWithoutBuildNumberShowsTheVersionOnly() {
        let details = AboutDetails(serverURL: nil, bundleInfo: ["CFBundleShortVersionString": "3.2.1"])

        XCTAssertEqual(details.version, "3.2.1")
    }

    func testVersionIsNilWhenTheBundleHasNone() {
        XCTAssertNil(AboutDetails(serverURL: nil, bundleInfo: [:]).version)
    }
}
