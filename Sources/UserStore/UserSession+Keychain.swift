import Foundation
import Common
import SwiftyBeaver

/// How a `UserSession` reads and writes its login in the keychain.
extension UserSession {

    public func saveUsername(username: String?) {
        transaction { state in
            state.username = username
            if let username {
                let usernameData = Data(username.description.utf8)
                KeychainHelper.shared.save(usernameData, service: .usernameKey, account: "Artemis")
            } else {
                KeychainHelper.shared.delete(service: .usernameKey, account: "Artemis")
            }
            state.afterTransaction.append { [weak self] in
                self?.notifyObservers(of: \.username)
            }
        }
    }

    public func savePassword(password: String?) {
        transaction { state in
            state.password = password
            if let password {
                let passwordData = Data(password.description.utf8)
                KeychainHelper.shared.save(passwordData, service: .passwordKey, account: "Artemis")
            } else {
                KeychainHelper.shared.delete(service: .passwordKey, account: "Artemis")
            }
            state.afterTransaction.append { [weak self] in
                self?.notifyObservers(of: \.password)
            }
        }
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
        KeychainHelper.shared.delete(service: .sessionIDKey, account: "Artemis")
        KeychainHelper.shared.delete(service: .endingSessionKey, account: "Artemis")
    }

    static func readNotificationDeviceConfigurations() -> [NotificationDeviceConfiguration] {
        guard let notificationDeviceConfigurationData = KeychainHelper.shared.read(service: .notificationConfigKey, account: "Artemis") else {
            return []
        }
        do {
            return try JSONDecoder().decode([NotificationDeviceConfiguration].self, from: notificationDeviceConfigurationData)
        } catch {
            log.error("Could not decrypt notificationDeviceConfigurations")
            return []
        }
    }

    static func readString(_ service: String) -> String? {
        KeychainHelper.shared.read(service: service, account: "Artemis").flatMap { String(bytes: $0, encoding: .utf8) }
    }

    /// Stores that no session is current and removes everything of the ended session that the next login must not
    /// see or use: the credentials, the notification key, the cached account and the cookies and responses of the
    /// URL loading system. Clears the end marker last.
    static func persistEnd(of state: LoginSessionState) {
        KeychainHelper.shared.save(Data(false.description.utf8), service: .isLoggedInKey, account: "Artemis")
        KeychainHelper.shared.delete(service: .sessionIDKey, account: "Artemis")
        for index in state.notificationDeviceConfigurations.indices {
            state.notificationDeviceConfigurations[index].notificationsEncryptionKey = nil
        }
        if let encodedData = try? JSONEncoder().encode(state.notificationDeviceConfigurations) {
            KeychainHelper.shared.save(encodedData, service: .notificationConfigKey, account: "Artemis")
        }
        KeychainHelper.shared.delete(service: .jwtKey, account: "Artemis")
        state.password = nil
        KeychainHelper.shared.delete(service: .passwordKey, account: "Artemis")
        state.username = nil
        KeychainHelper.shared.delete(service: .usernameKey, account: "Artemis")
        UserDefaults.standard.removeObject(forKey: cachedAccountKey)
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        URLCache.shared.removeAllCachedResponses()
        KeychainHelper.shared.delete(service: .endingSessionKey, account: "Artemis")
    }
}

extension String {
    static let usernameKey = "Username"
    static let passwordKey = "Password"
    static let notificationConfigKey = "NotificationConfigurations"
    static let institutionKey = "Institution"
    static let isLoggedInKey = "LoginStatus"
    static let jwtKey = "jwt"
    static let sessionIDKey = "SessionID"
    static let endingSessionKey = "EndingSessionID"
}
