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

    /// Whether the login session `sessionID` is the one stored as current. This reads the latest keychain data, because
    /// the notification extension can outlive a logout in the app.
    public func isStoredAsCurrent(_ sessionID: UUID) -> Bool {
        transaction { _ in
            guard Self.readString(.isLoggedInKey) == "true",
                  Self.readString(.endingSessionKey) == nil else {
                return false
            }
            let storedSessionID = Self.readString(.sessionIDKey).flatMap(UUID.init(uuidString:)) ?? Self.legacySessionID
            return storedSessionID == sessionID
        }
    }

    /// The token of the login session `sessionID`, or `nil` if it is not the one stored as current.
    public func getStoredToken(ofSession sessionID: UUID) -> String? {
        readStored(.jwtKey, ofSession: sessionID)
    }

    /// The server of the login session `sessionID`, or `nil` if it is not the one stored as current.
    public func getStoredServerURL(ofSession sessionID: UUID) -> URL? {
        readStored(.institutionKey, ofSession: sessionID).flatMap { InstitutionIdentifier(value: $0).baseURL }
    }

    private func readStored(_ service: String, ofSession sessionID: UUID) -> String? {
        transaction { _ in
            // The app may end the login at any time. Checked after the read, the value cannot be the one of the next login.
            let value = Self.readString(service)
            return isStoredAsCurrent(sessionID) ? value : nil
        }
    }

    /// Whether the message suggestions of the system can only come from the current login. The app and the notification
    /// extension share it. It is false after an update from a version that did not keep track of them.
    public var hasOnlyCurrentSuggestions: Bool {
        transaction { _ in
            Self.readString(.cleanSuggestionsGenerationKey) == suggestionsGeneration
        }
    }

    /// Changes whenever suggestions of an earlier login may remain: at the end of a login, also an end that the app
    /// completes at its next start, and when a late suggestion could not be removed.
    public var suggestionsGeneration: String {
        Self.readString(.suggestionsGenerationKey) ?? "0"
    }

    /// Notes that the suggestions of every earlier login are removed.
    /// - Parameter generation: The generation when the removal began. If it changed since, suggestions may remain.
    public func saveHasOnlyCurrentSuggestions(since generation: String) {
        KeychainHelper.shared.save(Data(generation.utf8), service: .cleanSuggestionsGenerationKey, account: "Artemis")
    }

    /// Notes that a suggestion of an earlier login may remain, so that the next start of the app removes it.
    public func setMayHaveEarlierSuggestions() {
        Self.startSuggestionsGeneration()
    }

    private static func startSuggestionsGeneration() {
        KeychainHelper.shared.save(Data(UUID().uuidString.utf8), service: .suggestionsGenerationKey, account: "Artemis")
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
        startSuggestionsGeneration()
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
    static let suggestionsGenerationKey = "SuggestionsGeneration"
    static let cleanSuggestionsGenerationKey = "CleanSuggestionsGeneration"
}
