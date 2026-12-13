import Foundation
import HTTPTypes
import OpenAPIRuntime
import UserStore

/// Binds the requests of `APIClient` to the login session they belong to.
///
/// A request of a login session carries that session's credentials, which are read in one step with the check that
/// the session is still current. The URL loading system must not add cookies on its own, because by the time it
/// sends the request, the cookie storage may already hold the credentials of the next login.
extension APIClient {

    /// Sends `urlRequest` for `loginSession`, or returns `nil` without sending it if that session has ended.
    func send(_ urlRequest: URLRequest, for loginSession: RequiredLoginSession?) async throws -> (Data, URLResponse)? {
        guard let loginSession else {
            return try await session.data(for: urlRequest)
        }
        var urlRequest = urlRequest
        guard let url = urlRequest.url, let cookies = Self.cookieHeader(for: url, loginSession: loginSession) else {
            return nil
        }
        urlRequest.httpShouldHandleCookies = false
        urlRequest.setValue(cookies.isEmpty ? nil : cookies, forHTTPHeaderField: "Cookie")
        let (data, response) = try await session.data(for: urlRequest)
        if let response = response as? HTTPURLResponse, let fields = response.allHeaderFields as? [String: String] {
            Self.store(HTTPCookie.cookies(withResponseHeaderFields: fields, for: url), for: loginSession)
        }
        return (data, response)
    }

    /// The `Cookie` header of a request to `url` for `loginSession`, or `nil` if that session has ended. A request of
    /// no session gets the stored cookies; one of a session gets the session's token as its `jwt` cookie, but only
    /// if it goes to the server of the session.
    static func cookieHeader(for url: URL, loginSession: RequiredLoginSession?) -> String? {
        let storage = HTTPCookieStorage.shared
        let header = { (cookies: [HTTPCookie]) in cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ") }
        guard let loginSession else {
            return header(storage.cookies(for: url) ?? [])
        }
        let userSession = UserSessionFactory.shared
        return userSession.performIfCurrent(loginSession.sessionID) {
            let cookies = storage.cookies(for: url) ?? []
            let server = userSession.institution?.baseURL
            guard url.scheme == server?.scheme, url.host() == server?.host(), url.port == server?.port else {
                return header(cookies.filter { $0.name != "jwt" })
            }
            let token = userSession.getToken() ?? cookies.first { $0.name == "jwt" }?.value
            let jwt = token.flatMap { HTTPCookie(properties: [.name: "jwt", .value: $0, .domain: url.host() ?? "", .path: "/"]) }
            return header(cookies.filter { $0.name != "jwt" } + [jwt].compactMap { $0 })
        }
    }

    /// Stores the cookies of a response to a request of `loginSession`, but only while that session is current, and
    /// keeps a renewed token as the session's token.
    static func store(_ cookies: [HTTPCookie], for loginSession: RequiredLoginSession?) {
        guard !cookies.isEmpty else {
            return
        }
        guard let loginSession else {
            cookies.forEach { HTTPCookieStorage.shared.setCookie($0) }
            return
        }
        let userSession = UserSessionFactory.shared
        userSession.performIfCurrent(loginSession.sessionID) {
            cookies.forEach { HTTPCookieStorage.shared.setCookie($0) }
            if let token = cookies.first(where: { $0.name == "jwt" })?.value {
                userSession.saveToken(token)
            }
        }
    }

    /// The session of the generated client. It handles no cookies itself, `LoginSessionMiddleware` does.
    /// Replaceable so that tests can answer its requests.
    nonisolated(unsafe) static var openAPISession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration)
    }()
}

/// Checks right before every request of the generated client, retries included, that its login session is current,
/// and adds the credentials of that session.
struct LoginSessionMiddleware: ClientMiddleware {
    let loginSession: RequiredLoginSession?

    func intercept(_ request: HTTPRequest,
                   body: HTTPBody?,
                   baseURL: URL,
                   operationID: String,
                   next: (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)) async throws -> (HTTPResponse, HTTPBody?) {
        // The URL the transport sends to, so that cookies scoped to a path below the base URL apply.
        let url = URL(string: baseURL.absoluteString + (request.path ?? "")) ?? baseURL
        guard let cookies = APIClient.cookieHeader(for: url, loginSession: loginSession) else {
            throw APIClientError.sessionEnded
        }
        var request = request
        request.headerFields[.cookie] = cookies.isEmpty ? nil : cookies
        let (response, responseBody) = try await next(request, body, baseURL)
        let cookiesOfResponse = response.headerFields[values: .setCookie].flatMap {
            HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": $0], for: url)
        }
        APIClient.store(cookiesOfResponse, for: loginSession)
        return (response, responseBody)
    }
}
