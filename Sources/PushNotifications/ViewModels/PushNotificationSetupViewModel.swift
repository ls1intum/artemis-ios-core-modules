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

    init() {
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
        UserSessionFactory.shared.notificationSetupError = nil
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.sound, .badge, .alert])

            guard granted else { return }
            // 2. Attempt registration for remote notifications on the main thread
            UIApplication.shared.registerForRemoteNotifications()
        } catch {
            log.error("Error registering for remote notification: \(error.localizedDescription)")
        }
    }

    func skip() {
        UserSessionFactory.shared.saveNotificationDeviceConfiguration(token: nil, encryptionKey: nil, skippedNotifications: true)
    }
}
