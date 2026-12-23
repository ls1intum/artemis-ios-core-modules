//
//  SAML2LoginViewModel.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 23.02.26.
//

import Common
import UserStore
import WebKit

@Observable
@MainActor
class SAML2LoginViewModel {
    let page: WebPage
    let config: WebPage.Configuration
    var error: UserFacingError?

    init() {
        var config = WebPage.Configuration()
        config.websiteDataStore = .nonPersistent()
        let navDecider = NavDecider(config: config)

        self.page = WebPage(configuration: config, navigationDecider: navDecider)
        self.config = config

        navDecider.setLoginCallback(login: login)
        navDecider.pageFailed = { [weak self] in
            self?.error = .init(title: String(localized: .loginSamlPageFailed))
        }

        let baseURL = UserSessionFactory.shared.institution?.baseURL
        page.load(baseURL?.appending(path: "saml2/authenticate"))
    }

    func login(cookies: [HTTPCookie]) async {
        let result = await LoginServiceFactory.shared.loginSAML2(rememberMe: true, samlCookies: cookies)
        switch result {
        case .failure(let error):
            self.error = .init(title: error.localizedDescription)
        default:
            break
        }
    }
}

/// Allows all navigation, but intercepts redirect to base URL and calls `login()` instead
private class NavDecider: WebPage.NavigationDeciding {
    let config: WebPage.Configuration
    var login: (([HTTPCookie]) async -> Void)?
    var pageFailed: (() -> Void)?
    /// The page being opened. A response does not say whether it belongs to the page or to a part of it.
    private var pageURL: URL?

    init(config: WebPage.Configuration) {
        self.config = config
    }

    func setLoginCallback(login: @escaping ([HTTPCookie]) async -> Void) {
        self.login = login
    }

    func decidePolicy(for action: WebPage.NavigationAction, preferences: inout WebPage.NavigationPreferences) async -> WKNavigationActionPolicy {
        if action.target?.isMainFrame == true {
            pageURL = action.request.url
        }
        return .allow
    }

    func decidePolicy(for response: WebPage.NavigationResponse) async -> WKNavigationResponsePolicy {
        let url = response.response.url
        let baseUrl = UserSessionFactory.shared.institution?.baseURL?.absoluteString ?? "??"

        if url?.absoluteString.contains(baseUrl) == true && url?.lastPathComponent == "/" {
            let cookieStore = config.websiteDataStore.httpCookieStore
            let cookies = await cookieStore.allCookies()
            await login?(cookies)
            return .cancel
        }

        if let response = response.response as? HTTPURLResponse,
           SAML2PageFailure.isFailure(statusCode: response.statusCode,
                                      responseURL: response.url,
                                      pageURL: pageURL,
                                      baseURL: UserSessionFactory.shared.institution?.baseURL) {
            pageFailed?()
        }

        return .allow
    }
}

enum SAML2PageFailure {
    /// Whether Artemis itself failed to open the page. The status of an identity provider says nothing, because it may
    /// answer with 401 and still show a form to sign in.
    static func isFailure(statusCode: Int, responseURL: URL?, pageURL: URL?, baseURL: URL?) -> Bool {
        guard statusCode >= 400, let responseURL, let baseURL, responseURL == pageURL else {
            return false
        }
        return responseURL.scheme == baseURL.scheme && responseURL.host() == baseURL.host() && responseURL.port == baseURL.port
    }
}
