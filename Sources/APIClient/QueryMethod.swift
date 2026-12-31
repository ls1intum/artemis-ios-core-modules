import Foundation
import HTTPTypes
import OpenAPIRuntime
import os
import SharedModels

/// Sends requests that read data with a body. Servers from version 10.11 on expect the HTTP method QUERY for them,
/// older ones only know POST.
enum QueryMethod {

    /// The origins of the servers that turned out not to know QUERY, kept until the app ends.
    static let serversWithoutQuery = OSAllocatedUnfairLock(initialState: Set<String>())

    /// The answers of a server that does not know QUERY: 405 or 501, or 400 if the firewall of Spring Security rejects
    /// the method before a controller sees it. A server that knows QUERY also answers 400 to an invalid request.
    private static let possibleRefusals = [400, 405, 501]

    /// Calls `attempt` with QUERY and, if the server may not know it, again with POST. If only POST succeeds, later
    /// requests to the server use POST at once.
    static func send<Answer>(to url: URL,
                             statusCode: (Answer) -> Int?,
                             attempt: (HTTPMethod) async throws -> Answer) async throws -> Answer {
        let server = APIClient.origin(of: url) ?? url.absoluteString
        guard !serversWithoutQuery.withLock({ $0.contains(server) }) else {
            return try await attempt(.post)
        }
        let answer = try await attempt(.query)
        guard let status = statusCode(answer), possibleRefusals.contains(status) else {
            return answer
        }
        let answerToPost = try await attempt(.post)
        if let status = statusCode(answerToPost), 200..<300 ~= status {
            serversWithoutQuery.withLock { _ = $0.insert(server) }
        }
        return answerToPost
    }
}

/// Sends the operations of the generated client that the server maps to QUERY. The OpenAPI specification cannot
/// describe this method and lists them as POST.
struct QueryMethodMiddleware: ClientMiddleware {
    private static let operationIDs: Set<String> = [Operations.GetQuizQuestionsForPractice.id]

    // The protocol asks for concurrent functions, which differs from the default of this package.
    @concurrent
    func intercept(_ request: HTTPRequest,
                   body: HTTPBody?,
                   baseURL: URL,
                   operationID: String,
                   next: @concurrent @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)) async throws -> (HTTPResponse, HTTPBody?) {
        guard Self.operationIDs.contains(operationID) else {
            return try await next(request, body, baseURL)
        }
        return try await QueryMethod.send(to: baseURL, statusCode: { $0.0.status.code }, attempt: { method in
            var request = request
            request.method = HTTPRequest.Method(rawValue: method.description) ?? request.method
            return try await next(request, body, baseURL)
        })
    }
}
