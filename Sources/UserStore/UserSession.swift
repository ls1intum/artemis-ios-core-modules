//
//  File.swift
//
//
//  Created by Sven Andabaka on 09.01.23.
//

import Foundation
import Common
import Observation
import SwiftyBeaver
import Synchronization

/// The login, institution and notification state of the signed-in user.
///
/// Any thread reads and writes it: requests ask for the institution, the notification extension reloads the keys, and views observe it.
/// So all mutable state sits in `state`, behind one lock, and every property reports to the observation registrar itself instead of
/// relying on `@Observable`, whose storage is not synchronized. The class is not `final` because tests substitute `UserSessionStub`,
/// which is why `Sendable` is `@unchecked`: subclasses must keep their own state behind a lock or not have any.
public class UserSession: Observable, @unchecked Sendable {

    private struct State {
        var isLoggedIn = false
        var username: String?
        var password: String?
        var tokenExpired = false
        var didLogInWithPassword = false
        var notificationDeviceConfigurations: [NotificationDeviceConfiguration] = []
        var notificationSetupError: UserFacingError?
        var institution: InstitutionIdentifier?
    }

    private let registrar = ObservationRegistrar()
    private let state = Mutex(State())

    // Login Data
    public internal(set) var isLoggedIn: Bool {
        get { read(\.isLoggedIn, of: \.isLoggedIn) }
        set { write(\.isLoggedIn, of: \.isLoggedIn, newValue) }
    }
    public internal(set) var username: String? {
        get { read(\.username, of: \.username) }
        set { write(\.username, of: \.username, newValue) }
    }
    public internal(set) var password: String? {
        get { read(\.password, of: \.password) }
        set { write(\.password, of: \.password, newValue) }
    }
    public internal(set) var tokenExpired: Bool {
        get { read(\.tokenExpired, of: \.tokenExpired) }
        set { write(\.tokenExpired, of: \.tokenExpired, newValue) }
    }
    /// Temporarily save login method to recommend passkeys
    public var didLogInWithPassword: Bool {
        get { read(\.didLogInWithPassword, of: \.didLogInWithPassword) }
        set { write(\.didLogInWithPassword, of: \.didLogInWithPassword, newValue) }
    }

    // Push Notifications
    internal var notificationDeviceConfigurations: [NotificationDeviceConfiguration] {
        get { read(\.notificationDeviceConfigurations, of: \.notificationDeviceConfigurations) }
        set { write(\.notificationDeviceConfigurations, of: \.notificationDeviceConfigurations, newValue) }
    }
    public var notificationSetupError: UserFacingError? {
        get { read(\.notificationSetupError, of: \.notificationSetupError) }
        set { write(\.notificationSetupError, of: \.notificationSetupError, newValue) }
    }

    // Institution Selection
    public internal(set) var institution: InstitutionIdentifier? {
        get { read(\.institution, of: \.institution) }
        set { write(\.institution, of: \.institution, newValue) }
    }

    internal init() {
        setupInstitutionSelection()
        setupNotificationData()
        setupLoginData()
    }

    private func read<Value: Sendable>(_ stored: KeyPath<State, Value>, of observed: KeyPath<UserSession, Value>) -> Value {
        registrar.access(self, keyPath: observed)
        return state.withLock { $0[keyPath: stored] }
    }

    private func write<Value: Sendable>(_ stored: WritableKeyPath<State, Value>, of observed: KeyPath<UserSession, Value>, _ newValue: Value) {
        registrar.withMutation(of: self, keyPath: observed) {
            state.withLock { $0[keyPath: stored] = newValue }
        }
    }

    private func setupInstitutionSelection() {
        if let institutionData = KeychainHelper.shared.read(service: .institutionKey, account: "Artemis") {
            institution = InstitutionIdentifier(value: String(bytes: institutionData, encoding: .utf8))
        } else {
            institution = .tum
            saveInstitution(identifier: .tum)
        }
    }

    private func setupNotificationData() {
        if let notificationDeviceConfigurationData = KeychainHelper.shared.read(service: .notificationConfigKey, account: "Artemis") {
            let decoder = JSONDecoder()
            do {
                notificationDeviceConfigurations = try decoder.decode([NotificationDeviceConfiguration].self, from: notificationDeviceConfigurationData)
            } catch {
                log.error("Could not decrypt notificationDeviceConfigurations")
                notificationDeviceConfigurations = []
            }
        }
    }

    private func setupLoginData() {
        if let username = KeychainHelper.shared.read(service: .usernameKey, account: "Artemis") {
            self.username = String(bytes: username, encoding: .utf8)
        }

        if let password = KeychainHelper.shared.read(service: .passwordKey, account: "Artemis") {
            self.password = String(bytes: password, encoding: .utf8)
        }

        // Set isLoggedIn last to prevent using any other data before it is loaded
        if let loggedInData = KeychainHelper.shared.read(service: .isLoggedInKey, account: "Artemis") {
            isLoggedIn = String(bytes: loggedInData, encoding: .utf8) == "true"
        }
    }

    public func setTokenExpired(expired: Bool) {
        tokenExpired = expired
    }

    public func getToken() -> String? {
        if let tokenData = KeychainHelper.shared.read(service: .jwtKey, account: "Artemis") {
            return String(bytes: tokenData, encoding: .utf8)
        } else {
            return nil
        }
    }

    public func saveToken(_ token: String?) {
        if let token {
            KeychainHelper.shared.save(Data(token.utf8), service: .jwtKey, account: "Artemis")
        } else {
            KeychainHelper.shared.delete(service: .jwtKey, account: "Artemis")
        }
    }

    public func setUserLoggedIn(isLoggedIn: Bool) {
        self.isLoggedIn = isLoggedIn
        let isLoggedInData = Data(isLoggedIn.description.utf8)
        KeychainHelper.shared.save(isLoggedInData, service: .isLoggedInKey, account: "Artemis")
    }

    public func saveUsername(username: String?) {
        self.username = username

        if let username {
            let usernameData = Data(username.description.utf8)
            KeychainHelper.shared.save(usernameData, service: .usernameKey, account: "Artemis")
        } else {
            KeychainHelper.shared.delete(service: .usernameKey, account: "Artemis")
        }
    }

    public func savePassword(password: String?) {
        self.password = password

        if let password {
            let passwordData = Data(password.description.utf8)
            KeychainHelper.shared.save(passwordData, service: .passwordKey, account: "Artemis")
        } else {
            KeychainHelper.shared.delete(service: .passwordKey, account: "Artemis")
        }
    }

    public func saveNotificationDeviceConfiguration(token: String?, encryptionKey: String?, skippedNotifications: Bool) {
        guard let institution else { return }
        let username = username
        let notificationDeviceConfiguration = NotificationDeviceConfiguration(institutionIdentifier: institution,
                                                                              username: username,
                                                                              skippedNotifications: skippedNotifications,
                                                                              apnsDeviceToken: token,
                                                                              notificationsEncryptionKey: encryptionKey)

        // One lock for the whole update, so that two saves cannot overwrite each other's configuration.
        let encodedData: Data? = registrar.withMutation(of: self, keyPath: \.notificationDeviceConfigurations) {
            state.withLock { current in
                if let index = current.notificationDeviceConfigurations.firstIndex(where: {
                    $0.institutionIdentifier == institution && $0.username == username
                }) {
                    current.notificationDeviceConfigurations[index] = notificationDeviceConfiguration
                } else {
                    current.notificationDeviceConfigurations.append(notificationDeviceConfiguration)
                }
                return try? JSONEncoder().encode(current.notificationDeviceConfigurations)
            }
        }

        if let encodedData {
            KeychainHelper.shared.save(encodedData, service: .notificationConfigKey, account: "Artemis")
        }
    }

    public func getCurrentNotificationDeviceConfiguration() -> NotificationDeviceConfiguration? {
        let institution = institution
        let username = username
        return notificationDeviceConfigurations.first(where: { $0.institutionIdentifier == institution && $0.username == username })
    }

    /// Gets the currently active key for decrypting notifications.
    /// This force-loads the latest keychain data because the notification extension can outlive the app,
    /// thus the key may have changed while the UserSession is still in memory
    public func getCurrentNotificationEncryptionKey() -> Data? {
        setupLoginData()
        setupInstitutionSelection()
        setupNotificationData()
        guard let config = getCurrentNotificationDeviceConfiguration(),
              let key = config.notificationsEncryptionKey,
              let keyAsData = Data(base64Encoded: key) else {
            return nil
        }
        return keyAsData
    }

    public func saveInstitution(identifier: InstitutionIdentifier?) {
        self.institution = identifier

        if let identifier {
            let identifierData = Data(identifier.value.utf8)
            KeychainHelper.shared.save(identifierData, service: .institutionKey, account: "Artemis")
        } else {
            KeychainHelper.shared.delete(service: .institutionKey, account: "Artemis")
        }
    }

    // only used for debugging
    public func wipeKeychain() {
        KeychainHelper.shared.delete(service: .usernameKey, account: "Artemis")
        KeychainHelper.shared.delete(service: .isLoggedInKey, account: "Artemis")
        KeychainHelper.shared.delete(service: .passwordKey, account: "Artemis")
        KeychainHelper.shared.delete(service: .institutionKey, account: "Artemis")
        KeychainHelper.shared.delete(service: .notificationConfigKey, account: "Artemis")
        KeychainHelper.shared.delete(service: .jwtKey, account: "Artemis")
    }
}

public struct NotificationDeviceConfiguration: Codable, Sendable {
    var institutionIdentifier: InstitutionIdentifier
    var username: String?
    public var skippedNotifications: Bool
    public var apnsDeviceToken: String?
    public var notificationsEncryptionKey: String?
}

fileprivate extension String {
    static let usernameKey = "Username"
    static let passwordKey = "Password"
    static let notificationConfigKey = "NotificationConfigurations"
    static let institutionKey = "Institution"
    static let isLoggedInKey = "LoginStatus"
    static let jwtKey = "jwt"
}
