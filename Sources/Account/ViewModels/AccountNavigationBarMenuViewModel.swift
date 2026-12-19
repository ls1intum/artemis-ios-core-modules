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
    private let endServerSession: @Sendable () async -> Void
    private let serverLogoutTimeLimit: Duration
    /// The request that fetches the account while the app has none cached, so that a retry does not start a second one.
    private(set) var loadTask: Task<Void, Never>?

    init(accountService: AccountService = AccountServiceFactory.shared,
         cachedAccount: @escaping () -> Account? = { UserSessionFactory.shared.user },
         endServerSession: @escaping @Sendable () async -> Void = { await APIClient().endServerSession() },
         serverLogoutTimeLimit: Duration = .seconds(4)) {
        self.accountService = accountService
        self.cachedAccount = cachedAccount
        self.endServerSession = endServerSession
        self.serverLogoutTimeLimit = serverLogoutTimeLimit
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

    /// Ends the session on the server, but never waits longer than `serverLogoutTimeLimit` for it, so that a slow or
    /// unreachable server cannot hold up the local sign-out.
    private func endServerSessionWithinTimeLimit() async {
        let endServerSession = endServerSession
        let timeLimit = serverLogoutTimeLimit
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await endServerSession() }
            group.addTask { try? await Task.sleep(for: timeLimit) }
            await group.next()
            // Cancels the request or the timer that is still running.
            group.cancelAll()
        }
    }

    /// Signs out on the server, which needs the token and so comes after the device was deregistered, and then on this
    /// device, whatever the server answered.
    private func signOut() async {
        await endServerSessionWithinTimeLimit()
        APIClient().performLogout()
    }

    func logout() {
        isLoading = true
        Task {
            let result = await PushNotificationServiceFactory.shared.unregister()
            defer { isLoading = false }

            switch result {
            case .success:
                if let notificationDeviceConfiguration = UserSessionFactory.shared.getCurrentNotificationDeviceConfiguration() {
                    UserSessionFactory.shared.saveNotificationDeviceConfiguration(
                        token: notificationDeviceConfiguration.apnsDeviceToken,
                        encryptionKey: nil,
                        skippedNotifications: notificationDeviceConfiguration.skippedNotifications)
                }
                await signOut()
            case .failure(let error):
                if let error = error as? APIClientError {
                    switch error {
                    case .httpURLResponseError(let statusCode, _):
                        if statusCode == .methodNotAllowed {
                            // Keep local logout available when the server cannot deregister the device.
                            // Retry limitations are documented in docs/known-limitations.md.
                            await signOut()
                        }
                    case .networkError:
                        // Keep local logout available while device deregistration is offline.
                        // Retry limitations are documented in docs/known-limitations.md.
                        await signOut()
                    default:
                        // do nothing
                        break
                    }
                }
                log.error(error.localizedDescription)
                self.error = UserFacingError(title: error.localizedDescription)
            default:
                return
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
