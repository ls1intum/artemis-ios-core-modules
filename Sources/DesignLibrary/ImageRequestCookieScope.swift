//
//  ImageRequestCookieScope.swift
//
//

import Foundation
import Kingfisher

/// Decides which cookies an image request carries.
///
/// Only requests to the Artemis server the user is logged in to get that server's cookies. Images from any other
/// origin are loaded without cookies. The decision is made again for every redirect hop.
enum ImageRequestCookieScope {

    /// Request modifier for Kingfisher that scopes the cookies of the initial request to `serverURL`.
    static func requestModifier(serverURL: URL?,
                                cookieStorage: HTTPCookieStorage = .shared) -> AnyModifier {
        AnyModifier { request in
            scoped(request, to: serverURL, cookieStorage: cookieStorage)
        }
    }

    /// Redirect handler for Kingfisher that scopes the cookies of every redirect hop to `serverURL`.
    static func redirectHandler(serverURL: URL?,
                                cookieStorage: HTTPCookieStorage = .shared) -> AnyRedirectHandler {
        AnyRedirectHandler { _, _, newRequest, completion in
            completion(scoped(newRequest, to: serverURL, cookieStorage: cookieStorage))
        }
    }

    /// Returns `request` without any cookie, plus the matching cookies from `cookieStorage` if the request
    /// targets the origin of `serverURL`. Automatic cookie handling is turned off, so URLSession adds no others.
    static func scoped(_ request: URLRequest,
                       to serverURL: URL?,
                       cookieStorage: HTTPCookieStorage) -> URLRequest {
        var scopedRequest = request
        scopedRequest.httpShouldHandleCookies = false
        scopedRequest.setValue(nil, forHTTPHeaderField: "Cookie")

        guard let url = request.url,
              isSameOrigin(url, as: serverURL),
              let cookies = cookieStorage.cookies(for: url),
              !cookies.isEmpty else {
            return scopedRequest
        }

        for (field, value) in HTTPCookie.requestHeaderFields(with: cookies) {
            scopedRequest.setValue(value, forHTTPHeaderField: field)
        }
        return scopedRequest
    }

    /// True if scheme, host and effective port of `url` and `serverURL` are equal. False if either is not a
    /// valid http(s) URL.
    static func isSameOrigin(_ url: URL, as serverURL: URL?) -> Bool {
        guard let serverURL,
              let origin = Origin(url: url),
              let serverOrigin = Origin(url: serverURL) else {
            return false
        }
        return origin == serverOrigin
    }

    private struct Origin: Equatable {
        let scheme: String
        let host: String
        let port: Int

        init?(url: URL) {
            guard let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let host = url.host(percentEncoded: false)?.lowercased(),
                  !host.isEmpty else {
                return nil
            }
            let port = url.port ?? (scheme == "https" ? 443 : 80)
            guard (1...65_535).contains(port) else {
                return nil
            }
            self.scheme = scheme
            self.host = host
            self.port = port
        }
    }
}
