import SwiftUI
import UIKit
import XCTest
@testable import SharedModels

final class AttachmentIconTests: XCTestCase {
    func testAttachmentShowsTheIconOfItsFileType() throws {
        let icons = ["slides.pdf": "file-pdf-solid", "PHOTO.JPG": "file-image-solid", "data.csv": "file-csv-solid", "other.xyz": "file-solid"]
        for (file, icon) in icons {
            let json = #"{"id": 1, "attachment": {"id": 2, "link": "attachments/\#(file)"}}"#
            let unit = try JSONDecoder().decode(AttachmentVideoUnit.self, from: Data(json.utf8))

            XCTAssertEqual(unit.image, Image(icon, bundle: .module), file)
            XCTAssertNotNil(UIImage(named: icon, in: .module, with: nil), icon)
        }
    }
}
