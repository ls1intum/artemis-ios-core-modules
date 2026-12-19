import Common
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
        let (data, response) = try await session.data(for: urlRequest, delegate: CrossOriginRedirectCookieRemover())
        if let response = response as? HTTPURLResponse,
           let responseURL = response.url,
           let fields = response.allHeaderFields as? [String: String] {
            Self.store(HTTPCookie.cookies(withResponseHeaderFields: fields, for: responseURL), from: responseURL, for: loginSession)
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
            guard isServer(of: userSession, url) else {
                return header(cookies.filter { $0.name != "jwt" })
            }
            let token = userSession.getToken() ?? cookies.first { $0.name == "jwt" }?.value
            let jwt = token.flatMap { HTTPCookie(properties: [.name: "jwt", .value: $0, .domain: url.host() ?? "", .path: "/"]) }
            return header(cookies.filter { $0.name != "jwt" } + [jwt].compactMap { $0 })
        }
    }

    /// Stores the cookies of a response from `url` to a request of `loginSession`, but only while that session is
    /// current, and keeps a token renewed by the server of the session as the session's token.
    static func store(_ cookies: [HTTPCookie], from url: URL, for loginSession: RequiredLoginSession?) {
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
            // A server removes the token with an empty value or one that is already expired.
            let renewed = cookies.first { $0.name == "jwt" && !$0.value.isEmpty && ($0.expiresDate ?? .distantFuture) > .now }
            if isServer(of: userSession, url), let token = renewed?.value {
                userSession.saveToken(token)
            }
        }
    }

    /// Whether `url` goes to the server of the login: same scheme, host and effective port as its institution.
    static func isServer(of userSession: UserSession, _ url: URL) -> Bool {
        let server = userSession.institution?.baseURL ?? InstitutionIdentifier.tum.baseURL
        return origin(of: url) != nil && origin(of: url) == server.flatMap(origin(of:))
    }

    static func origin(of url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), let host = url.host(percentEncoded: false)?.lowercased() else {
            return nil
        }
        return "\(scheme)://\(host):\(url.port ?? (scheme == "https" ? 443 : 80))"
    }

    /// The session of the generated client. It handles no cookies itself, `LoginSessionMiddleware` does.
    /// Replaceable so that tests can answer its requests.
    nonisolated(unsafe) static var openAPISession = makeOpenAPISession(configuration: .default)

    /// A session for the generated client. It does not follow a redirect to another origin, because the middleware
    /// only sees the URL it sent to, and would take cookies of the other origin as cookies of the server.
    static func makeOpenAPISession(configuration: URLSessionConfiguration) -> URLSession {
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration,
                          delegate: CrossOriginRedirectCookieRemover(followsCrossOriginRedirects: false),
                          delegateQueue: nil)
    }
}

/// Checks right before every request of the generated client, retries included, that its login session is current,
/// and adds the credentials of that session.
struct LoginSessionMiddleware: ClientMiddleware {
    let loginSession: RequiredLoginSession?

    // The protocol asks for concurrent functions, which differs from the default of this package.
    @concurrent
    func intercept(_ request: HTTPRequest,
                   body: HTTPBody?,
                   baseURL: URL,
                   operationID: String,
                   next: @concurrent @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)) async throws -> (HTTPResponse, HTTPBody?) {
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
        APIClient.store(cookiesOfResponse, from: url, for: loginSession)
        return (response, responseBody)
    }
}

/// Removes the `Cookie` header that `APIClient` added to a request when a redirect leads to another origin, so that
/// the credentials of a login session only go to the server they were added for, or does not follow such a redirect.
final class CrossOriginRedirectCookieRemover: NSObject, URLSessionTaskDelegate {
    private let followsCrossOriginRedirects: Bool

    init(followsCrossOriginRedirects: Bool = true) {
        self.followsCrossOriginRedirects = followsCrossOriginRedirects
    }

    // The delegate method is called by URLSession on its own queue, so it must not inherit the isolation of a caller.
    @concurrent
    func urlSession(_ session: URLSession,
                    task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        guard let from = task.originalRequest?.url, let to = request.url,
              APIClient.origin(of: from) != nil, APIClient.origin(of: from) == APIClient.origin(of: to) else {
            guard followsCrossOriginRedirects else {
                return nil
            }
            var request = request
            request.setValue(nil, forHTTPHeaderField: "Cookie")
            return request
        }
        return request
    }
}
