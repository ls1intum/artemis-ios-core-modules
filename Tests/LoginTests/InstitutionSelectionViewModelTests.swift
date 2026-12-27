import Common
import ProfileInfo
import XCTest
@testable import Login
@testable import UserStore

/// A university is only selected once its server answered. Otherwise the one selected before stays.
@MainActor
final class InstitutionSelectionViewModelTests: XCTestCase {
    /// Answers a request when the test says so.
    @MainActor
    private final class Server {
        private var requests: [CheckedContinuation<DataState<ProfileInfo>, Never>] = []
        private(set) var requestCount = 0
        var requestArrived: XCTestExpectation?

        func load() async -> DataState<ProfileInfo> {
            await withCheckedContinuation { continuation in
                requestCount += 1
                requests.append(continuation)
                requestArrived?.fulfill()
            }
        }

        func answer(_ result: DataState<ProfileInfo>) {
            requests.removeFirst().resume(returning: result)
        }
    }

    private var originalKeychain: KeychainHelper!
    private var originalInstitution: InstitutionIdentifier?
    private let server = Server()
    private let failure = DataState<ProfileInfo>.failure(error: UserFacingError(title: "Offline"))

    override func setUp() async throws {
        try await super.setUp()
        originalKeychain = KeychainHelper.shared
        KeychainHelper.shared = InMemoryKeychainHelper()
        originalInstitution = UserSessionFactory.shared.institution
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        UserSessionFactory.shared.saveInstitution(identifier: .kit)
    }

    override func tearDown() async throws {
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        UserSessionFactory.shared.saveInstitution(identifier: originalInstitution)
        KeychainHelper.shared = originalKeychain
        try await super.tearDown()
    }

    private func profileInfo() throws -> ProfileInfo {
        try JSONDecoder().decode(ProfileInfo.self, from: Data("""
        {"contact": "support@example.org", "build": {"name": "Artemis", "version": "1.0.0"},
         "features": [], "registrationEnabled": false, "needsToAcceptTerms": false, "accountName": "Example",
         "useExternal": true, "activeProfiles": []}
        """.utf8))
    }

    /// Starts a selection and returns once its request waits for the answer.
    private func startSelection(of institution: InstitutionIdentifier,
                                in model: InstitutionSelectionViewModel) async -> Task<Bool, Never> {
        let arrived = expectation(description: "request arrived")
        server.requestArrived = arrived
        let selection = Task { await model.select(institution) != nil }
        await fulfillment(of: [arrived], timeout: 5)
        return selection
    }

    func testFailedSelectionKeepsThePreviousUniversity() async {
        let model = InstitutionSelectionViewModel(loadProfileInfo: server.load)
        let selection = await startSelection(of: .hochschuleMuenchen, in: model)
        XCTAssertTrue(model.isSelecting(.hochschuleMuenchen))

        server.answer(failure)
        let isSelected = await selection.value

        XCTAssertFalse(isSelected)
        XCTAssertTrue(model.showError)
        XCTAssertFalse(model.isSelecting)
        XCTAssertEqual(UserSessionFactory.shared.institution, .kit)
    }

    func testSuccessfulSelectionStaysWhenTheScreenDisappears() async throws {
        let model = InstitutionSelectionViewModel(loadProfileInfo: server.load)
        let selection = await startSelection(of: .hochschuleMuenchen, in: model)

        server.answer(.done(response: try profileInfo()))
        let isSelected = await selection.value
        model.cancel()

        XCTAssertTrue(isSelected)
        XCTAssertFalse(model.showError)
        XCTAssertEqual(UserSessionFactory.shared.institution, .hochschuleMuenchen)
    }

    func testSecondSelectionIsIgnoredWhileTheFirstRuns() async {
        let model = InstitutionSelectionViewModel(loadProfileInfo: server.load)
        let selection = await startSelection(of: .hochschuleMuenchen, in: model)

        let second = await model.select(.codeability)

        XCTAssertNil(second)
        XCTAssertEqual(server.requestCount, 1)
        XCTAssertEqual(UserSessionFactory.shared.institution, .hochschuleMuenchen)
        server.answer(failure)
        _ = await selection.value
    }

    func testCancelledSelectionRestoresAtOnceAndIgnoresTheAnswer() async throws {
        for answer in [failure, .done(response: try profileInfo())] {
            let model = InstitutionSelectionViewModel(loadProfileInfo: server.load)
            let selection = await startSelection(of: .hochschuleMuenchen, in: model)

            model.cancel()
            XCTAssertEqual(UserSessionFactory.shared.institution, .kit)
            UserSessionFactory.shared.saveInstitution(identifier: .codeability)
            server.answer(answer)
            let isSelected = await selection.value

            XCTAssertFalse(isSelected)
            XCTAssertFalse(model.showError)
            XCTAssertEqual(UserSessionFactory.shared.institution, .codeability, "The late answer must not change a newer selection")
            UserSessionFactory.shared.saveInstitution(identifier: .kit)
        }
    }

    func testFailureAfterALoginKeepsTheUniversityOfTheLogin() async {
        let model = InstitutionSelectionViewModel(loadProfileInfo: server.load)
        let selection = await startSelection(of: .hochschuleMuenchen, in: model)

        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)
        server.answer(failure)
        _ = await selection.value

        XCTAssertEqual(UserSessionFactory.shared.institution, .hochschuleMuenchen)
    }

    func testCustomInstanceWithoutAnAddressHasNoLogo() {
        XCTAssertNil(InstitutionIdentifier.custom(nil).logo)
        XCTAssertNotNil(InstitutionIdentifier.tum.logo)
    }
}
