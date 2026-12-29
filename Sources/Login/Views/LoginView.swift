import AuthenticationServices
import Common
import DesignLibrary
import Foundation
import ProfileInfo
import SwiftUI
import UserStore

public struct LoginView: View {
    enum FocusField {
        case username, password
    }

    @Environment(\.authorizationController) var authorizationController
    @State private var viewModel = LoginViewModel()

    @State private var isSAML2Presented = false
    @State private var isInstitutionSelectionPresented = false
    @FocusState private var focusedField: FocusField?

    public init() {}

    public var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.Artemis.loginBackgroundColor
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: .xl) {
                        header
                        // first, always ask for username
                        if viewModel.authenticationPhase == .username {
                            VStack(spacing: .s) {
                                Text(viewModel.usernamePrompt)
                                    .font(.customBody)
                                if let serverAddress = viewModel.serverAddress {
                                    Text(.loginServerAddress(serverAddress))
                                        .font(.callout)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 520)
                            VStack(spacing: .l) {
                                usernameInput
                            }.frame(maxWidth: 520)
                            Button(.loginContinueButtonText) {
                                Task {
                                    await viewModel.fetchLoginOptions()
                                }
                            }
                            .disabled(viewModel.username.isEmpty)
                            .buttonStyle(ArtemisButton())
                        } else if viewModel.authenticationPhase == .credentials, let options = viewModel.loginOptions {
                            VStack(spacing: .l) {
                                // don't show the username if only one SSO option is enabled (user hasn't entered eny username)
                                if viewModel.singleSSOOption == nil {
                                    usernameInput.disabled(true).foregroundColor(.secondary)
                                }

                                // Provide user with according authentication for given username
                                switch options.loginMethod {
                                case .password:
                                    passwordInput

                                    Toggle(.loginRememberMeLabel, isOn: $viewModel.rememberMe)
                                        .toggleStyle(.switch)
                                        .tint(Color.Artemis.toggleColor)

                                    Button(.loginPerformLoginButtonText) {
                                        Task { await viewModel.login() }
                                    }
                                    .disabled(!viewModel.canSubmitPassword)
                                    .buttonStyle(ArtemisButton())

                                    // note: this case is only possible if university artemis instance does not have /login-options ednpoint yet
                                    // otherwise options.loginMethod would be .saml2
                                    // so this case is used only for availability of old instances
                                    if let saml2 = viewModel.saml2 {
                                        orSplitter

                                        Button(saml2.buttonLabel) {
                                            isSAML2Presented = true
                                        }
                                        .buttonStyle(ArtemisButton())
                                    }

                                case .oidc:
                                    Toggle(.loginRememberMeLabel, isOn: $viewModel.rememberMe)
                                        .toggleStyle(.switch)
                                        .tint(Color.Artemis.toggleColor)

                                    let idpTitle = options.idpName ?? String(localized: .loginDefaultSsoName)
                                    Button(.loginSignInWithIdp(idpTitle)) {
                                        Task {
                                            await viewModel.loginWithOIDC()
                                        }
                                    }
                                    .buttonStyle(ArtemisButton())

                                case .saml2:
                                    Toggle(.loginRememberMeLabel, isOn: $viewModel.rememberMe)
                                        .toggleStyle(.switch)
                                        .tint(Color.Artemis.toggleColor)

                                    let samlTitle = options.idpName ?? String(localized: .loginSignInWithSaml2)
                                    Button(samlTitle) {
                                        isSAML2Presented = true
                                    }
                                    .buttonStyle(ArtemisButton())
                                }
                                // No need to return to username phase in case of single SSO option
                                if viewModel.singleSSOOption == nil {
                                    // Back button returns user to the username phase
                                    Button(.loginBackButtonText) {
                                        viewModel.resetToIdentifierPhase()
                                    }
                                }
                            }
                            .frame(maxWidth: 520)
                        }

                        // Passkey only supported for Artemis app itself
                        if Bundle.main.bundleIdentifier == "de.tum.cit.ase.artemis" {
                            orSplitter
                            Button(.signInPasskey) {
                                Task {
                                    await viewModel.loginWithPasskey(controller: authorizationController)
                                }
                            }
                            .buttonStyle(ArtemisButton())
                        }
                        Spacer()

                        footer
                    }
                    .frame(minHeight: geometry.size.height - 2 * .l)
                    .frame(maxWidth: .infinity)
                }
                .contentMargins(.l, for: .scrollContent)
            }
        }
        .onSubmit {
            if focusedField == .username {
                focusedField = nil
                Task {
                    await viewModel.fetchLoginOptions()
                }
            } else if focusedField == .password {
                guard viewModel.canSubmitPassword else {
                    // The return key ends the editing otherwise.
                    focusedField = .password
                    return
                }
                focusedField = nil
                Task {
                    await viewModel.login()
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .loadingIndicator(isLoading: $viewModel.isLoading)
        .alert(isPresented: $viewModel.showError, error: viewModel.error, actions: {})
        .alert(isPresented: $viewModel.loginExpired) {
            Alert(
                title: Text(.accountSessionExpiredError),
                dismissButton: .default(
                    Text(.ok),
                    action: {
                        viewModel.resetLoginExpired()
                    }
                )
            )
        }
        // open sheet if ssoType is not nil
        .sheet(isPresented: $isSAML2Presented) {
            SAML2LoginView()
        }
        .task {
            await viewModel.getProfileInfo()
        }
    }
}

private extension LoginView {
    var header: some View {
        VStack(spacing: .l) {
            Text(.accountScreenTitle)
                .font(.largeTitle)
                .bold()
                .multilineTextAlignment(.center)

            Text(.accountScreenSubtitle)
                .font(.customBody)
                .multilineTextAlignment(.center)
                .padding(.bottom, .xl)

            if viewModel.captchaRequired {
                DataStateView(data: $viewModel.externalUserManagementUrl, retryHandler: viewModel.getProfileInfo) { externalUserManagementURL in
                    DataStateView(data: $viewModel.externalUserManagementName, retryHandler: viewModel.getProfileInfo) { externalUserManagementName in
                        VStack {
                            Text(.accountCaptchaTitle)
                            Text(.init(String(localized: .accountCaptchaMessage(externalUserManagementName,
                                                                                externalUserManagementURL.absoluteString,
                                                                                externalUserManagementURL.absoluteString))))
                        }
                        .padding()
                        .border(.red)
                    }
                }
            }
        }
        .padding(.top)
    }

    var footer: some View {
        VStack(spacing: .l) {
            if let url = viewModel.externalPasswordResetLink.value {
                Button(.loginForgotPasswordLabel) {
                    UIApplication.shared.open(url)
                }
            }

            Button(.accountChangeArtemisInstanceLabel) {
                isInstitutionSelectionPresented = true
            }
            .sheet(isPresented: $isInstitutionSelectionPresented) {
                NavigationStack {
                    InstitutionSelectionView(
                        institution: $viewModel.institution,
                        handleProfileInfoCompletion: viewModel.handleInstitutionChanged
                    )
                    .navigationTitle(.accountSelectArtemisInstanceSelectTitle)
                    .navigationBarTitleDisplayMode(.inline)
                }
            }
        }
    }

    var usernameInput: some View {
        VStack(alignment: .leading, spacing: .xxs) {
            Text(.loginUsernameLabel)
            TextField(.loginYourUsernameLabel, text: $viewModel.username)
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .textFieldStyle(.roundedBorder)
                .focused($focusedField, equals: .username)
                .submitLabel(.next)
            if viewModel.showUsernameWarning {
                Text(.loginUsernameValidationTumInfoLabel)
                    .foregroundColor(Color.Artemis.infoLabel)
                    .font(.callout)
            }
        }
    }

    var passwordInput: some View {
        VStack(alignment: .leading, spacing: .xxs) {
            Text(.loginPasswordLabel)
            SecureField(.loginYourPasswordLabel, text: $viewModel.password)
                .textContentType(.password)
                .textInputAutocapitalization(.never)
                .textFieldStyle(.roundedBorder)
                .focused($focusedField, equals: .password)
                .submitLabel(.continue)
        }
    }

    var orSplitter: some View {
        HStack(spacing: .m) {
            Rectangle()
                .fill(Color.gray.opacity(0.3))
                .frame(height: 1)

            Text(.loginOrDivider)
                .font(.subheadline)
                .foregroundColor(.secondary)

            Rectangle()
                .fill(Color.gray.opacity(0.3))
                .frame(height: 1)
        }
        .frame(maxWidth: 520)
    }
}
