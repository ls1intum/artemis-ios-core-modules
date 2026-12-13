import Foundation
import Common
import UserNotifications
import UserStore

// swiftlint:disable force_cast
public final class APIClient {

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

    private func sendRequest<T: Decodable>(_ request: MultipartFormDataRequest,
                                           currentTry: Int,
                                           loginSession: RequiredLoginSession?) async -> Result<(T, Int), APIClientError> {
        let urlRequest = request.asURLRequest()
        printRequest(urlRequest: urlRequest)

        do {
            guard Self.maySend(for: loginSession) else { return .failure(.sessionEnded) }
            let (data, response) = try await session.data(for: urlRequest)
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
                logoutAndSetTokenExpired(for: loginSession)
            }

            if case 400..<600 = response.statusCode {
                do {
                    let decoder = JSONDecoder()
                    let error = try decoder.decode(UserFacingError.self, from: data)
                    return .failure(.jhipsterError(error: error))
                } catch {
                    let httpStatusCode = HTTPStatusCode(rawValue: response.statusCode)
                    log.error("request \(urlRequest) failed: \(httpStatusCode ?? .unknown)")
                    return .failure(.httpURLResponseError(statusCode: httpStatusCode,
                                                          artemisError: response.value(forHTTPHeaderField: "X-artemisApp-error")))
                }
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
            guard Self.maySend(for: loginSession) else { return .failure(.sessionEnded) }
            let (data, response) = try await session.data(for: urlRequest)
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
                logoutAndSetTokenExpired(for: loginSession)
            }

            if case 400..<600 = response.statusCode {
                do {
                    let decoder = JSONDecoder()
                    let error = try decoder.decode(UserFacingError.self, from: data)
                    return .failure(.jhipsterError(error: error))
                } catch {
                    let httpStatusCode = HTTPStatusCode(rawValue: response.statusCode)
                    log.error("request \(urlRequest) failed: \(httpStatusCode ?? .unknown)")
                    return .failure(.httpURLResponseError(statusCode: httpStatusCode, artemisError: response.value(forHTTPHeaderField: "X-artemisApp-error")))
                }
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

    /// Replaceable because package tests run without an app bundle, where `UNUserNotificationCenter.current()` raises.
    nonisolated(unsafe) static var notificationCenter: () -> PendingNotificationRemoving = { UNUserNotificationCenter.current() }

    /// Whether a request of `loginSession` may be sent now. Checked right before every dispatch, retries included, so
    /// a request of an ended login is never sent with the credentials of the next one. A request that is not bound
    /// to a login, such as a login request, may always be sent.
    static func maySend(for loginSession: RequiredLoginSession?) -> Bool {
        guard let loginSession else {
            return true
        }
        return UserSessionFactory.shared.performIfCurrent(loginSession.sessionID) { true } ?? false
    }

    /// Ends the login that a request was sent for after the server rejected its credentials, unless that login has
    /// ended already: a late 401 of an ended login must not end the next one.
    private func logoutAndSetTokenExpired(for loginSession: RequiredLoginSession?) {
        guard let sessionID = loginSession?.sessionID,
              UserSessionFactory.shared.endSession(ifCurrent: sessionID) else {
            return
        }
        log.debug("Token could not be refreshed")
        Self.notificationCenter().removeAllPendingNotificationRequests()
        UserSessionFactory.shared.setTokenExpired(expired: true)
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
