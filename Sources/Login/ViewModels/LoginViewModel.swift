import APIClient
import AuthenticationServices
import Common
import Foundation
import Observation
import ProfileInfo
import SharedModels
import UserStore

@Observable
@MainActor
open class LoginViewModel: NSObject {
    public var username: String = "" {
        didSet {
            usernameValidation()
        }
    }
    public var password: String = ""
    public var rememberMe = true

    public var error: UserFacingError? {
        didSet {
            showError = error != nil
        }
    }
    public var showError = false
    public var isLoading = false

    public var loginExpired = false
    public var captchaRequired = false

    public var saml2: Saml2?
    public var oidc: Oidc?
    public var externalUserManagementUrl: DataState<URL> = .loading
    public var externalUserManagementName: DataState<String> = .loading
    public var externalPasswordResetLink: DataState<URL> = .loading
    public var usernamePattern: String?
    public var showUsernameWarning = false
    public var activeProfiles: [String] = []

    /// Whether the password is long enough to be sent, for the button as well as for the return key.
    var canSubmitPassword: Bool {
        password.count >= 8
    }

    public var isPasswordLoginDisabled: Bool {
        saml2?.passwordLoginDisabled ?? false
    }

    public var hasSAML2: Bool {
        saml2 != nil || activeProfiles.contains("saml2")
    }

    public var hasOIDC: Bool {
        oidc != nil || activeProfiles.contains("oidc")
    }
    // checks if only one authentication option is enabled on instance
    public var singleSSOOption: LoginOptionsDTO? {
        guard isPasswordLoginDisabled else { return nil }

        if hasSAML2 && !hasOIDC {
            return LoginOptionsDTO(loginMethod: .saml2, idpName: saml2?.buttonLabel)
        } else if hasOIDC && !hasSAML2 {
            return LoginOptionsDTO(loginMethod: .oidc, idpName: oidc?.buttonLabel)
        }

        return nil
    }

    public var institution: InstitutionIdentifier = .tum

    /// A custom instance has no name besides its address, which would read like a link in the middle of the sentence.
    var usernamePrompt: LocalizedStringResource {
        if case .custom = institution {
            return .loginEnterUsernameToContinueCustomInstance
        }
        return .loginEnterUsernameToContinue(institution.shortName)
    }

    /// The host of the server that receives the credentials, with the port if the address has one.
    var serverAddress: String? {
        guard let baseURL = institution.baseURL, let host = baseURL.host() else {
            return nil
        }
        return baseURL.port.map { "\(host):\($0)" } ?? host
    }

    public enum AuthenticationPhase {
        case username
        case credentials
    }

    public var authenticationPhase: AuthenticationPhase = .username
    public var loginOptions: LoginOptionsDTO?

    @ObservationIgnored private var sessionTask: Task<Void, Never>?
    @ObservationIgnored private var shownState: SessionState?
    internal let service = LoginServiceFactory.shared

    /// The values of the user session that the login form shows.
    private struct SessionState: Sendable {
        let username: String
        let password: String
        let tokenExpired: Bool
        let institution: InstitutionIdentifier

        init() {
            let session = UserSessionFactory.shared
            username = session.username ?? ""
            password = session.password ?? ""
            tokenExpired = session.tokenExpired
            institution = session.institution ?? .tum
        }
    }

    override public init() {
        super.init()

        show(SessionState())
        let updates = Observations { SessionState() }
        sessionTask = Task { [weak self] in
            for await state in updates {
                guard let self else {
                    return
                }
                show(state)
            }
        }
    }

    deinit {
        sessionTask?.cancel()
    }

    /// Takes over a stored username or password only when it is new. The user session also changes while the user fills
    /// in the form, for example when a login without "Remember me" removes the stored values, and must not empty it.
    private func show(_ state: SessionState) {
        if state.username != shownState?.username, !state.username.isEmpty {
            username = state.username
        }
        if state.password != shownState?.password, !state.password.isEmpty {
            password = state.password
        }
        shownState = state
        loginExpired = state.tokenExpired
        institution = state.institution
    }

    public func fetchLoginOptions() async {
        isLoading = true
        defer {isLoading = false}
        let result = await service.getLoginOptions(usernameOrEmail: username)
        switch result {
        case .success(let options):
            self.loginOptions = options
            self.authenticationPhase = LoginViewModel.AuthenticationPhase.credentials
        case .failure(let apiClientError):
            if case let .httpURLResponseError(statusCode, _) = apiClientError, statusCode == .notFound {
                // on 404 error (login-option endpoint is not available on the instance) perform a traditional callback to ActiveProfiles
                if let saml2 = self.saml2, saml2.passwordLoginDisabled {
                    self.loginOptions = LoginOptionsDTO(loginMethod: .saml2, idpName: saml2.buttonLabel)
                } else {
                    self.loginOptions = LoginOptionsDTO(loginMethod: .password, idpName: nil)
                }
                self.authenticationPhase = .credentials
            } else {
                // else show an alert
                self.error = UserFacingError(error: apiClientError)
            }
        }
    }

    public func resetToIdentifierPhase() {
        self.authenticationPhase = LoginViewModel.AuthenticationPhase.username
        self.loginOptions = nil
        self.password = ""
    }
    // On change of institution also set the authentication phase to username
    public func handleInstitutionChanged(profileInfo: ProfileInfo?) {
        resetToIdentifierPhase()
        handleProfileInfoReceived(profileInfo: profileInfo)
    }

    public func login() async {
        isLoading = true
        defer { isLoading = false }
        let response = await service.login(username: username, password: password, rememberMe: rememberMe)

        switch response {
        case .failure(let error):
            if let loginError = error as? LoginError {
                switch loginError {
                case .captchaRequired:
                    await getProfileInfo()
                    captchaRequired = true
                    self.error = UserFacingError(title: String(localized: .accountCaptchaAlertMessage))
                }
            } else if let apiClientError = error as? APIClientError {
                if case let .httpURLResponseError(statusCode, _) = apiClientError, statusCode == .unauthorized {
                    self.error = UserFacingError(title: String(localized: .loginWrongCredentials))
                } else {
                    self.error = UserFacingError(error: apiClientError)
                }
            } else {
                self.error = UserFacingError(title: error.localizedDescription)
            }
        default:
            let isTumUrl = UserSessionFactory.shared.institution?.baseURL?.absoluteString.contains(".tum.") ?? false
            if UserSessionFactory.shared.isLoggedIn && isTumUrl {
                UserSessionFactory.shared.didLogInWithPassword = true
            }
            return
        }
    }

    public func loginWithOIDC() async {
        guard let baseURL = UserSessionFactory.shared.institution?.baseURL else {
            self.error = UserFacingError(title: String(localized: .loginBaseURLMissing))
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            let authService = OIDCAuthenticationService()
            // start OIDC authentication flow and get the data needed to get jwt Token
            let (code, verifier) = try await authService.authenticate(baseURL: baseURL, rememberMe: rememberMe)
            // get jwt Token from code
            let response = await service.loginOIDC(code: code, codeVerifier: verifier)
            if case .failure(let error) = response {
                self.error = UserFacingError(title: error.localizedDescription)
            }
        } catch {
            if let authError = error as? ASWebAuthenticationSessionError, authError.code == .canceledLogin {
                return
            }
            self.error = UserFacingError(title: error.localizedDescription)
        }
    }

    public func resetLoginExpired() {
        UserSessionFactory.shared.setTokenExpired(expired: false)
    }

    public func getProfileInfo() async {
        isLoading = true
        let response = await ProfileInfoServiceFactory.shared.getProfileInfo()
        isLoading = false

        switch response {
        case .loading:
            return
        case .failure(let error):
            self.error = error
        case .done(let response):
            handleProfileInfoReceived(profileInfo: response)
        }
    }

    public func handleProfileInfoReceived(profileInfo: ProfileInfo?) {
        if let externalUserManagementURL = profileInfo?.externalUserManagementURL {
            self.externalUserManagementUrl = .done(response: externalUserManagementURL)
        } else {
            self.externalUserManagementUrl = .loading
        }
        if let externalUserManagementName = profileInfo?.externalUserManagementName {
            self.externalUserManagementName = .done(response: externalUserManagementName)
        } else {
            self.externalUserManagementName = .loading
        }
        if let allowedLdapUsernamePattern = profileInfo?.allowedLdapUsernamePattern,
           profileInfo?.accountName == "TUM" {
            self.usernamePattern = allowedLdapUsernamePattern
        } else {
            self.usernamePattern = nil
        }
        if let externalPasswordResetLinkMap = profileInfo?.externalPasswordResetLinkMap,
           let url = URL(string: externalPasswordResetLinkMap[Language.currentLanguage.rawValue] ?? "") {
            self.externalPasswordResetLink = .done(response: url)
        } else {
            self.externalPasswordResetLink = .loading
        }
        self.activeProfiles = profileInfo?.activeProfiles ?? []
        saml2 = profileInfo?.saml2
        oidc = profileInfo?.oidc
        usernameValidation()
        // if based on loaded profiles only one login option is enabled, display it immediately
        if let singleSSO = singleSSOOption {
            self.loginOptions = singleSSO
            // skip the username part
            self.authenticationPhase = .credentials
        }
    }

    private func usernameValidation() {
        guard username.count > 6, let usernamePattern else {
            showUsernameWarning = false
            return
        }
        showUsernameWarning = username.range(of: usernamePattern, options: .regularExpression) == nil
    }
}
