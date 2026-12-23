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
                isLoading = false
            }
        }
    }
    var showError = false

    @ObservationIgnored private var sessionTask: Task<Void, Never>?
    private let requestAuthorization: () async throws -> Bool
    private let registerForRemoteNotifications: () -> Void

    init(
        requestAuthorization: @escaping () async throws -> Bool = {
            try await UNUserNotificationCenter.current().requestAuthorization(options: [.sound, .badge, .alert])
        },
        registerForRemoteNotifications: @escaping () -> Void = {
            UIApplication.shared.registerForRemoteNotifications()
        }
    ) {
        self.requestAuthorization = requestAuthorization
        self.registerForRemoteNotifications = registerForRemoteNotifications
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
        } catch {
            log.error("Error registering for remote notification: \(error.localizedDescription)")
            report(String(localized: .notificationSetupFailed), in: sessionID)
        }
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

    func skip() {
        dismissError()
        UserSessionFactory.shared.saveNotificationDeviceConfiguration(token: nil, encryptionKey: nil, skippedNotifications: true)
    }
}
