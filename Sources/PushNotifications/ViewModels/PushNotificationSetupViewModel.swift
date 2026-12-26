//
//  File.swift
//  
//
//  Created by Sven Andabaka on 11.03.23.
//

import Foundation
import Common
import SwiftyBeaver
import UserStore
import Observation
import UIKit

@Observable
@MainActor
class PushNotificationSetupViewModel {

    var isLoading = false
    var error: UserFacingError? {
        didSet {
            showError = error != nil
            if showError {
                registrationTimeout?.cancel()
                isLoading = false
            }
        }
    }
    var showError = false

    @ObservationIgnored private var sessionTask: Task<Void, Never>?
    /// Ends the wait for the device token. The system may answer a registration late or never.
    @ObservationIgnored private(set) var registrationTimeout: Task<Void, Never>?
    @ObservationIgnored private var hasUnansweredRegistration = false
    private let requestAuthorization: () async throws -> Bool
    private let registerForRemoteNotifications: () -> Void
    private let unregisterForRemoteNotifications: () -> Void
    private let waitForTimeout: () async throws -> Void
    private let registrationQueue: PushRegistrationQueue

    init(
        requestAuthorization: @escaping () async throws -> Bool = {
            try await UNUserNotificationCenter.current().requestAuthorization(options: [.sound, .badge, .alert])
        },
        registerForRemoteNotifications: @escaping () -> Void = {
            UIApplication.shared.registerForRemoteNotifications()
        },
        unregisterForRemoteNotifications: @escaping () -> Void = {
            UIApplication.shared.unregisterForRemoteNotifications()
        },
        waitForTimeout: @escaping () async throws -> Void = {
            try await Task.sleep(for: .seconds(20))
        },
        registrationQueue: PushRegistrationQueue = .shared
    ) {
        self.requestAuthorization = requestAuthorization
        self.registerForRemoteNotifications = registerForRemoteNotifications
        self.unregisterForRemoteNotifications = unregisterForRemoteNotifications
        self.waitForTimeout = waitForTimeout
        self.registrationQueue = registrationQueue
        updateFromUserSession()
        let updates = Observations { UserSessionFactory.shared.notificationSetupError }
        sessionTask = Task { [weak self] in
            for await error in updates {
                guard let self else {
                    return
                }
                self.error = error
            }
        }
    }

    deinit {
        sessionTask?.cancel()
        registrationTimeout?.cancel()
    }

    private func updateFromUserSession() {
        error = UserSessionFactory.shared.notificationSetupError
    }

    func register() async {
        // The session can end while the system asks for the permission.
        let sessionID = UserSessionFactory.shared.sessionID
        UserSessionFactory.shared.notificationSetupError = nil
        do {
            guard try await requestAuthorization() else {
                report(String(localized: .notificationSetupDenied), in: sessionID)
                return
            }
            registerForRemoteNotifications()
            startTimeout(in: sessionID)
        } catch {
            log.error("Error registering for remote notification: \(error.localizedDescription)")
            report(String(localized: .notificationSetupFailed), in: sessionID)
        }
    }

    private func startTimeout(in sessionID: UUID?) {
        registrationTimeout?.cancel()
        registrationTimeout = Task { [weak self, waitForTimeout] in
            do {
                try await waitForTimeout()
            } catch {
                // The wait only ends early when it is cancelled, because the registration was answered or repeated.
                return
            }
            guard !Task.isCancelled else {
                return
            }
            self?.registrationTimedOut(in: sessionID)
        }
    }

    private func registrationTimedOut(in sessionID: UUID?) {
        isLoading = false
        let isRegistered = UserSessionFactory.shared.getCurrentNotificationDeviceConfiguration()?.skippedNotifications == false
        guard !isRegistered else {
            return
        }
        log.error("The system did not answer the registration for remote notifications in time")
        hasUnansweredRegistration = true
        report(String(localized: .notificationSetupTimedOut), in: sessionID)
    }

    /// Goes through the user session like the errors of the registration itself, whose observer ends the loading state.
    private func report(_ title: String, in sessionID: UUID?) {
        let session = UserSessionFactory.shared
        session.performIfCurrent(sessionID) {
            session.notificationSetupError = UserFacingError(title: title)
        }
    }

    /// Also forgets the error in the user session, or the next setup screen would show it again.
    func dismissError() {
        error = nil
        UserSessionFactory.shared.notificationSetupError = nil
    }

    /// Withdraws a registration that is still unanswered by the system or by the server, or its late answer would undo
    /// the choice of the user.
    func skip() {
        registrationTimeout?.cancel()
        if hasUnansweredRegistration {
            hasUnansweredRegistration = false
            unregisterForRemoteNotifications()
        }
        dismissError()
        let session = UserSessionFactory.shared
        // The answer is stored in the same way, so it comes either before both changes or after them.
        session.performIfCurrent(session.sessionID) {
            registrationQueue.withdrawRegistrations()
            session.saveNotificationDeviceConfiguration(token: nil, encryptionKey: nil, skippedNotifications: true)
        }
    }
}
