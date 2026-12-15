import Common
import XCTest
@testable import APIClient
@testable import UserStore

/// Most endpoints that take a form are posted to, but the profile picture is put.
final class MultipartFormDataRequestTests: XCTestCase {
    private var previousInstitution: InstitutionIdentifier?

    override func setUp() {
        super.setUp()
        previousInstitution = UserSessionFactory.shared.institution
        UserSessionFactory.shared.institution = .custom(URL(string: "https://artemis.example.org"))
    }

    override func tearDown() {
        UserSessionFactory.shared.institution = previousInstitution
        super.tearDown()
    }

    func testFormIsPostedByDefault() {
        let request = MultipartFormDataRequest(path: "api/core/upload").asURLRequest()

        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://artemis.example.org/api/core/upload")
    }

    func testFormCanBePut() throws {
        var request = MultipartFormDataRequest(path: "api/account/profile-picture", method: .put)
        request.addDataField(named: "file", filename: "profile-picture.jpg", data: Data([1, 2, 3]), mimeType: "image/jpeg")

        let urlRequest = request.asURLRequest()

        XCTAssertEqual(urlRequest.httpMethod, "PUT")
        let body = try XCTUnwrap(String(bytes: urlRequest.httpBody ?? Data(), encoding: .utf8))
        XCTAssertTrue(body.contains("name=\"file\"; filename=\"profile-picture.jpg\""))
        XCTAssertTrue(body.contains("Content-Type: image/jpeg"))
    }
}
