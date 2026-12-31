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
import SwiftyBeaver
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
                      middlewares: [QueryMethodMiddleware(), LoginSessionMiddleware(loginSession: loginSession)])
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

            // The status code is not accessible because the errors are internal types, so the description is checked.
            // The generated client never follows a redirect to another origin, so a 401 is the server's own.
            let isUnauthorized = string.contains("response: undocumented(statusCode: 401")

            // Retry if unauthorized, same behavior as in APIClient.swift
            if currentTry < 3 && isUnauthorized {
                return await call(caller: name, operation, currentTry: currentTry + 1, loginSession: loginSession)
            }

            // The server rejected the credentials of the login, same behavior as in APIClient.swift
            if isUnauthorized {
                logoutAndSetTokenExpired(for: loginSession)
            }

            log.error(
                """
                \n––––––––––––––––––––––––––––––––––––––Error––––––––––––––––––––––––––––––––––––––––––––––
                Generated API call by \(name) failed!
                Error: \(error)
                –––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––\n
                """)
            if isUnauthorized {
                // Keeps the status, so that callers can tell that the session ended.
                var unauthorized = UserFacingError(error: .httpURLResponseError(statusCode: .unauthorized, artemisError: nil))
                unauthorized.status = HTTPStatusCode.unauthorized.rawValue
                return .failure(error: unauthorized)
            }
            let cause = (error as? ClientError)?.underlyingError ?? error
            return DataState(error: cause is URLError ? .networkError(error: cause) : .other(message: String(localized: .errorUnexpected)))
        }
    }
}

private struct CustomDateTranscoder: DateTranscoder {
    func encode(_ date: Date) throws -> String {
        date.iso8601
    }

    func decode(_ string: String) throws -> Date {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .customISO8601
        return try decoder.decode(Date.self, from: Data("\"\(string)\"".utf8))
    }
}
