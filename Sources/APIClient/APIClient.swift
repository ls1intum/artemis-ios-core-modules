import Foundation
import Common
import SwiftyBeaver
import UserNotifications
import UserStore

// swiftlint:disable force_cast
public final class APIClient: Sendable {

    internal let session = URLSession.shared

    internal var baseUrl: URL? {
        UserSessionFactory.shared.institution?.baseURL ?? InstitutionIdentifier.tum.baseURL
    }

    /// Instantiate WebClient for Artemis server from Configuration.swift
    public init() { }

    /// Send an Multipath/Form-Data request to remote server
    ///
    /// - Parameters:
    ///   - request: A MultipartFormDataRequest object that provides HTTPmethod, path, data to send and type of response.
    ///   - currentTry: A counter which try the current is, used for retry mechanism
    public func sendRequest<T: Decodable>(_ request: MultipartFormDataRequest, currentTry: Int = 1) async -> Result<(T, Int), APIClientError> {
        await sendRequest(request, currentTry: currentTry, loginSession: UserSession.sessionOfNewRequest(in: UserSessionFactory.shared))
    }

    /// The error for a refused request. The user reads a general text, so the cause is logged here.
    private func refusal(of request: URLRequest, response: HTTPURLResponse, data: Data) -> APIClientError {
        let artemisError = response.value(forHTTPHeaderField: "X-artemisApp-error")
        let error = try? JSONDecoder().decode(UserFacingError.self, from: data)
        log.error("request \(request) failed: \(response.statusCode), \(artemisError ?? "no header"), \(error?.message ?? "no message"), \(error?.detail ?? "no detail")")
        if let error {
            return .jhipsterError(error: error)
        }
        return .httpURLResponseError(statusCode: HTTPStatusCode(rawValue: response.statusCode), artemisError: artemisError)
    }

    private func sendRequest<T: Decodable>(_ request: MultipartFormDataRequest,
                                           currentTry: Int,
                                           loginSession: RequiredLoginSession?) async -> Result<(T, Int), APIClientError> {
        let urlRequest = request.asURLRequest()
        printRequest(urlRequest: urlRequest)

        do {
            guard case let (data, response)? = try await send(urlRequest, for: loginSession) else { return .failure(.sessionEnded) }
            self.printResponse(for: urlRequest, data: data, response: response, error: nil)

            guard let response = response as? HTTPURLResponse else {
                return .failure(.notHTTPResponse)
            }

            // retry if not authorized
            if currentTry <= 3 && response.statusCode == 401 {
                return await sendRequest(request, currentTry: currentTry + 1, loginSession: loginSession)
            }

            // logout
            if response.statusCode == 401 {
                logoutAndSetTokenExpired(for: loginSession, after: response, of: urlRequest)
            }

            if case 400..<600 = response.statusCode {
                return .failure(refusal(of: urlRequest, response: response, data: data))
            }

            /*
             If the response from the endpoint is not decodable and this is the expected behaviour
             (by specifying RawResponse as ResponseType in Request) return the raw response
             */
            if T.self is RawResponse.Type {
                // Preserve replacement characters for malformed UTF-8 in raw responses.
                // swiftlint:disable:next optional_data_string_conversion
                let rawData = String(decoding: data, as: UTF8.self)
                return .success((RawResponse(rawData: rawData) as! T, response.statusCode))
            }
            do {
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                let returnValue = try decoder.decode(T.self, from: data)
                return .success((returnValue, response.statusCode))
            } catch {
                log.error(error)
                return .failure(.decodingError(error: error, statusCode: response.statusCode))
            }
        } catch {
            self.printResponse(for: urlRequest, data: nil, response: nil, error: error)
            log.error("datatask error: \(error)")
            return .failure(.networkError(error: error))
        }
    }

    /// Send normal http request to remote server
    ///
    /// - Parameters:
    ///   - request: A APIRequest object that provides HTTPmethod, path, data to send and type of response.
    ///   - currentTry: A counter which try the current is, used for retry mechanism
    public func sendRequest<T: APIRequest>(_ request: T, currentTry: Int = 1) async -> Result<(T.Response, Int), APIClientError> {
        await sendRequest(request, currentTry: currentTry, loginSession: UserSession.sessionOfNewRequest(in: UserSessionFactory.shared))
    }

    private func sendRequest<T: APIRequest>(_ request: T,
                                            currentTry: Int,
                                            loginSession: RequiredLoginSession?) async -> Result<(T.Response, Int), APIClientError> {
        let endpoint = self.endpoint(for: request)
        var urlRequest = URLRequest(url: endpoint)

        urlRequest.httpMethod = request.method.description
        urlRequest.url?.append(queryItems: request.params)
        // urlRequests are not forcing to ignore cached data. That's why it might be possible to see older data. Also the statusCode 304 (send on server-side) will be changed to a 200. For more information see (https://stackoverflow.com/q/46696624)

        // NOTE: GET requests with body are never sent
        // thus, add body only for non-GET requests
        if request.method != .get {
            urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
            urlRequest.httpBody = body(for: request)
        }
        printRequest(urlRequest: urlRequest)

        do {
            guard case let (data, response)? = try await send(urlRequest, method: request.method, for: loginSession) else { return .failure(.sessionEnded) }
            self.printResponse(for: urlRequest, data: data, response: response, error: nil)

            guard let response = response as? HTTPURLResponse else {
                return .failure(.notHTTPResponse)
            }

            // retry if not authorized
            if currentTry < 3 && response.statusCode == 401 {
                return await sendRequest(request, currentTry: currentTry + 1, loginSession: loginSession)
            }

            // logout
            if response.statusCode == 401 {
                let decoder = JSONDecoder()
                if let error = try? decoder.decode(UserFacingError.self, from: data),
                   error.detail == "Bad credentials" {
                    return .failure(.jhipsterError(error: error))
                }
                logoutAndSetTokenExpired(for: loginSession, after: response, of: urlRequest)
            }

            if case 400..<600 = response.statusCode {
                return .failure(refusal(of: urlRequest, response: response, data: data))
            }

            /*
             If the response from the endpoint is not decodable and this is the expected behaviour
             (by specifying RawResponse as ResponseType in Request) return the raw response
             */
            if T.Response.self is RawResponse.Type {
                // Preserve replacement characters for malformed UTF-8 in raw responses.
                // swiftlint:disable:next optional_data_string_conversion
                let rawData = String(decoding: data, as: UTF8.self)
                return .success((RawResponse(rawData: rawData) as! T.Response, response.statusCode))
            }
            // Binary payloads such as files must not pass through a String.
            if T.Response.self is DataResponse.Type {
                return .success((DataResponse(data: data) as! T.Response, response.statusCode))
            }
            do {
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .customISO8601
                let body = try decoder.decode(T.Response.self, from: data)
                return .success((body, response.statusCode))
            } catch {
                log.error(error)
                return .failure(.decodingError(error: error, statusCode: response.statusCode))
            }
        } catch {
            self.printResponse(for: urlRequest, data: nil, response: nil, error: error)
            log.error("datatask error: \(error)")
            return .failure(.networkError(error: error))
        }
    }

    // MARK: - Helpers

    /// Sends `urlRequest`, and sends it as POST if its method is QUERY and the server does not know that.
    private func send(_ urlRequest: URLRequest, method: HTTPMethod, for loginSession: RequiredLoginSession?) async throws -> (Data, URLResponse)? {
        guard method == .query, let url = urlRequest.url else {
            return try await send(urlRequest, for: loginSession)
        }
        return try await QueryMethod.send(to: url, statusCode: { ($0?.1 as? HTTPURLResponse)?.statusCode }, attempt: { method in
            var urlRequest = urlRequest
            urlRequest.httpMethod = method.description
            return try await send(urlRequest, for: loginSession)
        })
    }

    /// Create finalURL
    private func endpoint<T: APIRequest>(for request: T) -> URL {
        guard let baseUrl = URL(string: request.resourceName, relativeTo: baseUrl) else {
            fatalError("Bad resourceName: \(request.resourceName)")
        }
        return baseUrl
    }

    /// Create urlencoded body
    private func body<T: APIRequest>(for request: T) -> Data? {
        var bodyData: Data
        let encoder = JSONEncoder()
        let dataToBeEncoded = request.body ?? request // if no .body is specified, encode the whole request

        do {
            bodyData = try encoder.encode(dataToBeEncoded)
        } catch {
            log.error("Couldn't encode HTTPRequest.body. Body is nil for non-GET request")
            return nil
        }
        return bodyData
    }

    /// Ends the login session and removes its data before it returns, so that no later request carries its
    /// credentials and a newer login cannot be affected by a cleanup that runs late.
    public func performLogout() {
        log.debug("Logging user out")
        UserSessionFactory.shared.setUserLoggedIn(isLoggedIn: false)
        // Remove notification about being logged out
        Self.notificationCenter().removeAllPendingNotificationRequests()
    }

    /// Logs out like `performLogout()`, but only while `sessionID` is the current login session, so that a late
    /// sign-out can neither end a newer login nor remove its pending notifications. Returns whether it logged out.
    @discardableResult
    public func performLogout(ifCurrent sessionID: UUID) -> Bool {
        log.debug("Logging user out")
        return UserSessionFactory.shared.endSession(ifCurrent: sessionID) {
            Self.notificationCenter().removeAllPendingNotificationRequests()
        }
    }

    /// Replaceable because package tests run without an app bundle, where `UNUserNotificationCenter.current()` raises.
    nonisolated(unsafe) static var notificationCenter: () -> PendingNotificationRemoving = { UNUserNotificationCenter.current() }

    /// Ends the login that a request was sent for after the server rejected its credentials, unless that login has
    /// ended already: a late 401 of an ended login must not end the next one.
    func logoutAndSetTokenExpired(for loginSession: RequiredLoginSession?) {
        guard let sessionID = loginSession?.sessionID else {
            return
        }
        // The session-expired reminder of a newer login has the same identifier, so it is removed within the end.
        let ended = UserSessionFactory.shared.endExpiredSession(ifCurrent: sessionID) {
            Self.notificationCenter().removeAllPendingNotificationRequests()
        }
        if ended {
            log.debug("Token could not be refreshed")
        }
    }

    /// Ends the login of a request after `response` answered it with 401, but only if the answer came from the server
    /// of the login. A 401 of another host that a redirect led to, such as a single sign-on page, says nothing about
    /// the session, and neither does one of a request that went to another host to begin with.
    private func logoutAndSetTokenExpired(for loginSession: RequiredLoginSession?, after response: HTTPURLResponse, of urlRequest: URLRequest) {
        guard let url = response.url ?? urlRequest.url, Self.isServer(of: UserSessionFactory.shared, url) else {
            log.debug("Ignored a 401 that did not come from the server")
            return
        }
        logoutAndSetTokenExpired(for: loginSession)
    }

    /// Tells the server to end the session of the current login, so that its token stops working there. Best effort:
    /// it waits three seconds at most, ignores every failure, and does nothing without a login or its token. It does
    /// not end the session on a 401, because that only says that the server has ended it already. The caller still has
    /// to end the login locally, with `performLogout()`, and must do so after the requests that still need the token.
    public func endServerSession() async {
        guard let loginSession = UserSession.sessionOfNewRequest(in: UserSessionFactory.shared),
              loginSession.sessionID != nil,
              UserSessionFactory.shared.getToken() != nil else {
            return
        }
        let request = LogoutRequest()
        var urlRequest = URLRequest(url: endpoint(for: request), timeoutInterval: Self.endServerSessionTimeout)
        urlRequest.httpMethod = request.method.description
        printRequest(urlRequest: urlRequest)
        do {
            if let (_, response) = try await send(urlRequest, for: loginSession), let response = response as? HTTPURLResponse {
                log.debug("Server logout answered with \(response.statusCode)")
            }
        } catch {
            log.debug("Server logout failed: \(error)")
        }
    }

    static let endServerSessionTimeout: TimeInterval = 3

    private struct LogoutRequest: APIRequest {
        typealias Response = RawResponse

        var resourceName: String { "api/core/public/logout" }
        var method: HTTPMethod { .post }
    }
}

/// The part of the notification center that logging out uses.
protocol PendingNotificationRemoving {
    func removeAllPendingNotificationRequests()
}

extension UNUserNotificationCenter: PendingNotificationRemoving {}

// MARK: - Logging
extension APIClient {
    private func printRequest(urlRequest: URLRequest) {
        // Log the body even when it contains bytes that are not valid UTF-8.
        // swiftlint:disable optional_data_string_conversion
        log.verbose(
            """
            \n––––––––––––––––––––––––––––––––––––––––Request––––––––––––––––––––––––––––––––––––––––––
            \(urlRequest.httpMethod ?? "empty") \(urlRequest.url?.absoluteString ?? "empty")
            Body: \(String(decoding: urlRequest.httpBody ?? Data(), as: UTF8.self))
            Length: \(urlRequest.httpBody?.debugDescription ?? "0")
            Content-Type: \(urlRequest.value(forHTTPHeaderField: "Content-Type") ?? "unknown")
            –––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––\n
            """)
        // swiftlint:enable optional_data_string_conversion
    }

    private func printResponse(for urlRequest: URLRequest, data: Data?, response: URLResponse?, error: Error?) {
        let urlString = urlRequest.url?.absoluteString ?? "empty"
        if let error {
            log.error(
                """
                \n––––––––––––––––––––––––––––––––––––––Error––––––––––––––––––––––––––––––––––––––––––––––
                Call to \(urlString) failed!
                Error: \(error)
                –––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––\n
                """)
        }
        // Disabled debugging because app get's unresponsive in debug mode due to huge debug output
//        if let response = response as? HTTPURLResponse {
//            log.verbose(
//                """
//                \n––––––––––––––––––––––––––––––––––––––––Response–––––––––––––––––––––––––––––––––––––––––
//                \(response.statusCode) \(urlString)
//                Body: \(String(data: data ?? Data(), encoding: .utf8) ?? "empty")
//                –––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––\n
//                """)
//        }
    }
}

public extension APIClient {
    static func setupCurrentJWT() {
        if let token = UserSessionFactory.shared.getToken() {
            let properties: [HTTPCookiePropertyKey: Any] = [
                .name: "jwt",
                .value: token,
                .secure: true,
                .domain: UserSessionFactory.shared.institution?.baseURL?.host() ?? "",
                .path: "/",
                .version: 0
            ]
            if let cookie = HTTPCookie(properties: properties) {
                URLSession.shared.configuration.httpCookieStorage?.setCookie(cookie)
            }
        }
    }
}

private extension Formatter {
    static let iso8601withFractionalSeconds: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .iso8601)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX"
        return formatter
    }()
    static let iso8601: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .iso8601)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ssXXXXX"
        return formatter
    }()
}

public extension JSONDecoder.DateDecodingStrategy {
    static let customISO8601 = custom {
        let container = try $0.singleValueContainer()
        let string = try container.decode(String.self)
        if let date = Formatter.iso8601withFractionalSeconds.date(from: string) ?? Formatter.iso8601.date(from: string) {
            return date
        }
        throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid date: \(string)")
    }
}
