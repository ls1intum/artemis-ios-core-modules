//
//  UserSessionStub.swift
//
//
//  Created by Anian Schleyer on 03.06.24.
//

import Foundation
import Common

class UserSessionStub: UserSession, @unchecked Sendable {
    init() {
        super.init(readOnly: false)
        notificationDeviceConfigurations.append(.init(institutionIdentifier: .tum, username: "artemis", skippedNotifications: false))
        setUserLoggedIn(isLoggedIn: true)
        saveUsername(username: "artemis")
        saveInstitution(identifier: .tum)
    }

    override func getCurrentNotificationDeviceConfiguration() -> NotificationDeviceConfiguration? {
        notificationDeviceConfigurations.first
    }

    override func setTokenExpired(expired: Bool) {
        return
    }

    override func setUserLoggedIn(isLoggedIn: Bool) {
        super.setUserLoggedIn(isLoggedIn: true)
    }

    /// The demo has no server to log in to, but the screens still send requests that the real server rejects with
    /// "unauthorized", which would end the session and show the login. The demo session therefore never ends.
    override func endSession(where shouldEnd: (UUID) -> Bool, whileEnding: (LoginSessionState) -> Void = { _ in }) -> UUID? {
        nil
    }
}
