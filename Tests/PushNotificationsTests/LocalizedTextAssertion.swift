import Foundation
import XCTest

extension XCTestCase {
    /// Checks a text in the language of the device, and what its key says in English whatever that language is. The
    /// literal catches swapped arguments, which a comparison with the key alone cannot see.
    func assertText(_ text: String?, _ resource: LocalizedStringResource, english: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(text, String(localized: resource), file: file, line: line)
        assertText(resource, in: "en", equals: english, file: file, line: line)
    }

    func assertText(_ resource: LocalizedStringResource, in language: String, equals text: String, file: StaticString = #filePath, line: UInt = #line) {
        var resource = resource
        resource.locale = Locale(identifier: language)
        XCTAssertEqual(String(localized: resource), text, file: file, line: line)
    }
}
