//
//  File.swift
//
//
//  Created by Sven Andabaka on 09.01.23.
//

import Foundation
import Common

public enum APIClientError: Error, Sendable {
    case jhipsterError(error: UserFacingError)
    case httpURLResponseError(statusCode: HTTPStatusCode?, artemisError: String?)
    case networkError(error: Error)
    case decodingError(error: Error, statusCode: Int)
    case encodingError(error: Error)
    case imageCompressionFailed
    case invalidURL
    case notHTTPResponse
    case wrongParameters
    case other(message: String)
    /// The request was not sent because the login session it belongs to has ended.
    case sessionEnded

    var title: String {
        switch self {
        case .networkError(let error) where !Self.isCancellation(error):
            String(localized: .errorTitleConnection)
        default:
            String(localized: .errorTitle)
        }
    }

    /// What the user reads. The technical cause belongs into the log.
    var message: String {
        switch self {
        case .other(let message):
            message
        case .jhipsterError(let error):
            error.localizedDescription
        case .httpURLResponseError(let statusCode, _):
            Self.message(for: statusCode)
        case .networkError(let error) where Self.isCancellation(error):
            String(localized: .errorUnexpected)
        case .networkError:
            String(localized: .errorNoConnection)
        case .decodingError:
            String(localized: .errorUnreadableResponse)
        case .imageCompressionFailed:
            String(localized: .errorImageUnusable)
        case .sessionEnded:
            String(localized: .errorSessionEnded)
        case .encodingError, .invalidURL, .notHTTPResponse, .wrongParameters:
            String(localized: .errorUnexpected)
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    private static func message(for statusCode: HTTPStatusCode?) -> String {
        switch statusCode {
        case .unauthorized:
            // Also the answer to a rejected sign-in, for example with a passkey.
            String(localized: .errorSignInRejected)
        case .forbidden:
            String(localized: .errorNotAllowed)
        case .notFound:
            String(localized: .errorContentNotFound)
        case .internalServerError, .badGateway, .serviceUnavailable, .gatewayTimeout:
            String(localized: .errorServerProblem)
        default:
            String(localized: .errorUnexpected)
        }
    }
}

/// Without this, `localizedDescription` would be a text such as "APIClient.APIClientError error 1".
extension APIClientError: LocalizedError {
    public var errorDescription: String? {
        message
    }
}

extension APIClientError: Equatable {
    public static func == (lhs: APIClientError, rhs: APIClientError) -> Bool {
        switch (lhs, rhs) {
        case let (.httpURLResponseError(statusCode, artemisError), .httpURLResponseError(statusCode2, artemisError2)):
            return statusCode?.rawValue == statusCode2?.rawValue && artemisError == artemisError2
        case (.sessionEnded, .sessionEnded):
            return true
        default:
            return false
        }
    }
}

public extension DataState {
    init(error: APIClientError) {
        switch error {
        case .jhipsterError(let userFacingError):
            self = .failure(error: userFacingError)
        default:
            self = .failure(error: UserFacingError(error: error))
        }
    }
}

public extension NetworkResponse {
    init(error: APIClientError) {
        self = .failure(error: error)
    }
}

public extension UserFacingError {
    init(error: APIClientError) {
        switch error {
        case .jhipsterError(let error):
            self = error
        default:
            self.init(title: error.title)
            self.message = error.message
        }
    }
}
