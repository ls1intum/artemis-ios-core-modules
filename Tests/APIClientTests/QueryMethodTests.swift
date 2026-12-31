import Common
import Foundation
import os
import SharedModels
import XCTest
@testable import APIClient
@testable import UserStore

/// Requests that read data with a body are sent as QUERY. Servers before version 10.11 do not know the method and get
/// them as POST.
final class QueryMethodTests: XCTestCase {

    private struct SearchRequest: APIRequest {
        typealias Response = RawResponse

        var term = "graph"

        var method: HTTPMethod { .query }
        var resourceName: String { "api/core/search" }
    }

    private struct SearchOnOtherServerRequest: APIRequest {
        typealias Response = RawResponse

        var method: HTTPMethod { .query }
        var resourceName: String { "https://other-server.example/api/core/search" }
    }

    private var originalKeychain: KeychainHelper!
    private var originalOpenAPISession: URLSession!

    private var sentMethods: [String?] {
        SessionSwitchingURLProtocol.requests.map(\.method)
    }

    override func setUp() {
        super.setUp()
        originalKeychain = KeychainHelper.shared
        KeychainHelper.shared = InMemoryKeychainHelper()
        originalOpenAPISession = APIClient.openAPISession
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SessionSwitchingURLProtocol.self]
        APIClient.openAPISession = APIClient.makeOpenAPISession(configuration: configuration)
        QueryMethod.serversWithoutQuery.withLock { $0 = [] }
    }

    override func tearDown() {
        SessionSwitchingURLProtocol.uninstall()
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        QueryMethod.serversWithoutQuery.withLock { $0 = [] }
        KeychainHelper.shared = originalKeychain
        APIClient.openAPISession = originalOpenAPISession
        super.tearDown()
    }

    private func install(query: Int, post: Int, beforeResponse: @escaping () -> Void = {}) {
        SessionSwitchingURLProtocol.install(.init(statusCode: 500, statusCodeOfMethod: ["QUERY": query, "POST": post],
                                                  body: Data("[]".utf8),
                                                  headers: ["Content-Type": "application/json", "X-Has-Next": "false"],
                                                  beforeResponse: beforeResponse))
    }

    private func loadTrainingQuestions() async -> DataState<Int> {
        await APIClient().call { client in
            try await client.getQuizQuestionsForPractice(path: .init(courseId: 1), query: .init(isNewSession: true), body: .json([5]))
                .ok.body.json.count
        }
    }

    func testServerThatKnowsQueryGetsOneRequest() async throws {
        install(query: 200, post: 500)

        let response = try await APIClient().sendRequest(SearchRequest()).get()

        XCTAssertEqual(response.1, 200)
        XCTAssertEqual(sentMethods, ["QUERY"])
    }

    func testOlderServerGetsPostAndIsRemembered() async throws {
        for refusal in [400, 405, 501] {
            QueryMethod.serversWithoutQuery.withLock { $0 = [] }
            install(query: refusal, post: 200)

            let first = try await APIClient().sendRequest(SearchRequest()).get()
            let second = try await APIClient().sendRequest(SearchRequest()).get()

            XCTAssertEqual([first.1, second.1], [200, 200])
            XCTAssertEqual(sentMethods, ["QUERY", "POST", "POST"], "Refused with \(refusal)")
        }
    }

    func testOtherServerIsAskedWithQueryAgain() async throws {
        install(query: 405, post: 200)

        _ = try await APIClient().sendRequest(SearchRequest()).get()
        _ = try await APIClient().sendRequest(SearchOnOtherServerRequest()).get()

        XCTAssertEqual(sentMethods, ["QUERY", "POST", "QUERY", "POST"])
    }

    func testOlderServerGetsTheSameBodyAsPost() async throws {
        install(query: 400, post: 200)

        _ = try await APIClient().sendRequest(SearchRequest()).get()

        XCTAssertEqual(SessionSwitchingURLProtocol.bodies, Array(repeating: Data(#"{"term":"graph"}"#.utf8), count: 2))
    }

    func testNothingIsSentAgainAfterTheLoginChanged() async {
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)
        install(query: 400, post: 200) {
            UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
            UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: true)
        }

        let result = await APIClient().sendRequest(SearchRequest())

        XCTAssertEqual(sentMethods, ["QUERY"], "The request must not be sent with the next login's credentials")
        guard case .failure(.sessionEnded) = result else {
            XCTFail("Expected an ended session, got \(result)")
            return
        }
    }

    func testInvalidRequestDoesNotCountAsAnOlderServer() async {
        install(query: 400, post: 400)

        _ = await APIClient().sendRequest(SearchRequest())

        XCTAssertEqual(sentMethods, ["QUERY", "POST"])
        XCTAssertEqual(QueryMethod.serversWithoutQuery.withLock { $0 }, [])
    }

    func testOtherFailuresAreNotSentAgain() async {
        install(query: 403, post: 200)

        _ = await APIClient().sendRequest(SearchRequest())

        XCTAssertEqual(sentMethods, ["QUERY"])
    }

    func testTrainingQuestionsAreLoadedWithQuery() async {
        install(query: 200, post: 500)

        let questions = await loadTrainingQuestions()

        XCTAssertEqual(questions.value, 0)
        XCTAssertEqual(sentMethods, ["QUERY"])
    }

    func testTrainingQuestionsAreLoadedWithPostFromAnOlderServer() async throws {
        install(query: 400, post: 200)

        let first = await loadTrainingQuestions()
        let second = await loadTrainingQuestions()

        XCTAssertEqual([first.value, second.value], [0, 0])
        XCTAssertEqual(sentMethods, ["QUERY", "POST", "POST"])
        let bodies = try SessionSwitchingURLProtocol.bodies.map { try JSONDecoder().decode([Int].self, from: XCTUnwrap($0)) }
        XCTAssertEqual(bodies, [[5], [5], [5]])
    }

    func testOtherGeneratedOperationsKeepTheirMethod() async {
        install(query: 500, post: 200)

        _ = await APIClient().call { client in
            try await client.rotateCalendarEventSubscriptionToken().ok
        }

        XCTAssertEqual(sentMethods, ["POST"])
    }
}
