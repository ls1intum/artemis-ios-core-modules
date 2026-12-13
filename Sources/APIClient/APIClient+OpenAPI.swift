//
//  APIClient+OpenAPI.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 25.04.26.
//

import Common
import Foundation
import OpenAPIRuntime
import OpenAPIURLSession
import UserStore

extension APIClient {

    /// API Client generated from OpenAPI Spec, whose requests belong to `loginSession`
    func generated(for loginSession: RequiredLoginSession?) -> Client {
        var baseUrlString = baseUrl!.absoluteString
        if baseUrlString.hasSuffix("/") {
            // OpenAPI Client does not work if baseUrl ends with /
            baseUrlString.removeLast()
        }
        return Client(serverURL: URL(string: baseUrlString)!,
                      configuration: Configuration(dateTranscoder: CustomDateTranscoder()),
                      transport: URLSessionTransport(configuration: .init(session: Self.openAPISession)),
                      middlewares: [LoginSessionMiddleware(loginSession: loginSession)])
    }

    public func call<T>(caller name: String = #function,
                        _ operation: (Client) async throws -> T,
                        currentTry: Int = 1) async -> DataState<T> {
        await call(caller: name, operation, currentTry: currentTry, loginSession: UserSession.sessionOfNewRequest(in: UserSessionFactory.shared))
    }

    private func call<T>(caller name: String,
                         _ operation: (Client) async throws -> T,
                         currentTry: Int,
                         loginSession: RequiredLoginSession?) async -> DataState<T> {
        do {
            log.verbose(
                """
                ––––––––––––––––––––––––––––––––––––––––Request––––––––––––––––––––––––––––––––––––––––––
                \(name) using OpenAPI generated call
                –––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––
                """)
            let res = try await operation(generated(for: loginSession))
            return .done(response: res)
        } catch {
            // The runtime wraps an error of a middleware, such as a request of an ended login session.
            if let apiClientError = (error as? ClientError)?.underlyingError as? APIClientError {
                return DataState(error: apiClientError)
            }
            let string = String(describing: error)

            // Retry if unauthorized, same behavior as in APIClient.swift
            // We cannot access status code directly because errors are internal types
            if currentTry < 3 && string.contains("response: undocumented(statusCode: 401") {
                return await call(caller: name, operation, currentTry: currentTry + 1, loginSession: loginSession)
            }

            log.error(
                """
                \n––––––––––––––––––––––––––––––––––––––Error––––––––––––––––––––––––––––––––––––––––––––––
                Generated API call by \(name) failed!
                Error: \(error)
                –––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––\n
                """)
            return .failure(error: .init(title: error.localizedDescription))
        }
    }
}

private struct CustomDateTranscoder: DateTranscoder {
    func encode(_ date: Date) throws -> String {
        Formatter.iso8601.string(from: date)
    }

    func decode(_ string: String) throws -> Date {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .customISO8601
        return try decoder.decode(Date.self, from: Data("\"\(string)\"".utf8))
    }
}
