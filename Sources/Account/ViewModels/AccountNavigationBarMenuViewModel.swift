//
//  File.swift
//
//
//  Created by Sven Andabaka on 10.02.23.
//

import Foundation
import Common
import APIClient
import SharedModels
import SwiftyBeaver
import UserStore
import PushNotifications
import SharedServices

@MainActor
@Observable
class AccountNavigationBarMenuViewModel {
    var account: DataState<Account> = .loading
    var profilePicUrl: URL?
    var error: UserFacingError?
    var isLoading = false

    var recommendPasskey = false

    private let accountService: AccountService
    private let cachedAccount: () -> Account?
    private let signOutService: SignOutService
    /// The request that fetches the account while the app has none cached, so that a retry does not start a second one.
    private(set) var loadTask: Task<Void, Never>?

    init(accountService: AccountService = AccountServiceFactory.shared,
         cachedAccount: @escaping () -> Account? = { UserSessionFactory.shared.user },
         signOutService: SignOutService = .shared) {
        self.accountService = accountService
        self.cachedAccount = cachedAccount
        self.signOutService = signOutService
        getAccount()
    }

    /// Shows the account that the app keeps. The menu can appear before the app has stored the account (right after
    /// a login) or after it lost the stored one, so without one the account is loaded from the server.
    func getAccount() {
        if let user = cachedAccount() {
            account = .done(response: user)
            profilePicUrl = user.imagePath
        } else if loadTask == nil {
            account = .loading
            loadTask = Task { [weak self] in
                await self?.loadAccount()
            }
        }
    }

    private func loadAccount() async {
        let result = await accountService.getAccount()
        account = result
        profilePicUrl = result.value?.imagePath
        loadTask = nil
    }

    func checkPasskeyRecommendation() {
        guard Bundle.main.bundleIdentifier == "de.tum.cit.ase.artemis" else { return }
        // Wait for view re-renderings before checking
        // Re-renders change identity and interferes with showing the sheet
        Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return // Cancelled
            }
            guard let self, UserSessionFactory.shared.didLogInWithPassword else { return }
            // Recommend only if there are no passkeys for this user
            if let passkeys = await PasskeyServiceFactory.shared.getPasskeys().value,
               passkeys.isEmpty {
                recommendPasskey = true
            }
            UserSessionFactory.shared.didLogInWithPassword = false
        }
    }

    func logout() {
        isLoading = true
        // The session of the tap, so that a login that begins before the task runs is not signed out.
        let sessionID = UserSessionFactory.shared.sessionID
        Task {
            defer { isLoading = false }
            if case .failed(let error) = await signOutService.signOut(of: sessionID) {
                self.error = error
            }
        }
    }

    /// Updates the saved user with current profile pic url
    func updateProfilePicUrl() async {
        guard account.value != nil else { return }

        let result = await AccountServiceFactory.shared.getAccount()
        switch result {
        case .done(let account):
            self.account = .done(response: account)
            profilePicUrl = account.imagePath
        default:
            profilePicUrl = nil
        }
    }
}
