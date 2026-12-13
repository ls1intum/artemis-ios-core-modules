//
//  File.swift
//
//
//  Created by Sven Andabaka on 09.01.23.
//

import Foundation
import Common
import Observation

@Observable
public class UserSession {

    /// The user defaults key under which the account of the logged-in user is cached.
    package static let cachedAccountKey = "User"

    /// Identifies a login that was stored by a version without login session identifiers. Every process derives the
    /// same identifier for it, so the app and its extensions agree on it; every later login gets a random one.
    static let legacySessionID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))

    // Login Data
    /// Whether a login session is current. Readable from any thread.
    public var isLoggedIn: Bool {
        access(keyPath: \.isLoggedIn)
        return transaction { $0.sessionID != nil }
    }
    public var username: String? {
        access(keyPath: \.username)
        return transaction { $0.username }
    }
    public var password: String? {
        access(keyPath: \.password)
        return transaction { $0.password }
    }
    public internal(set) var tokenExpired = false
    /// Temporarily save login method to recommend passkeys
    public var didLogInWithPassword = false

    // Push Notifications
    internal var notificationDeviceConfigurations: [NotificationDeviceConfiguration] {
        get {
            access(keyPath: \.notificationDeviceConfigurations)
            return transaction { $0.notificationDeviceConfigurations }
        }
        set {
            transaction { state in
                state.notificationDeviceConfigurations = newValue
                state.afterTransaction.append { [weak self] in
                    self?.withMutation(keyPath: \.notificationDeviceConfigurations) {}
                }
            }
        }
    }
    public var notificationSetupError: UserFacingError?

    // Institution Selection
    public internal(set) var institution: InstitutionIdentifier?

    // Login Session
    /// Serialises every begin and end of a login session with its keychain items and with the operations that must
    /// only take effect while their session is current. Recursive, so that such an operation can read the session.
    @ObservationIgnored private let lock = NSRecursiveLock()
    /// Only accessed while holding `lock`.
    @ObservationIgnored private let state = LoginSessionState()

    /// Identifies the current login session, or `nil` while logged out. Every login creates a new identifier, also
    /// for the same account, so work started in an earlier session can tell that its session ended.
    /// Readable from any thread.
    public var sessionID: UUID? {
        access(keyPath: \.sessionID)
        return transaction { $0.sessionID }
    }

    internal init(readOnly: Bool = Bundle.main.bundlePath.hasSuffix(".appex")) {
        setupInstitutionSelection()
        restoreLoginSession(readOnly: readOnly)
    }

    private func setupInstitutionSelection() {
        if let institutionData = KeychainHelper.shared.read(service: .institutionKey, account: "Artemis") {
            institution = InstitutionIdentifier(value: String(bytes: institutionData, encoding: .utf8))
        } else {
            institution = .tum
            saveInstitution(identifier: .tum)
        }
    }

    /// Loads the login from the keychain. In the app, it completes the end of a session that the app could not
    /// finish, for example because it was terminated, so that the credentials and the notification key of that
    /// session do not outlive it. An app extension only reads, as the app may change the login at the same time.
    private func restoreLoginSession(readOnly: Bool) {
        transaction { state in
            state.notificationDeviceConfigurations = Self.readNotificationDeviceConfigurations()
            state.username = Self.readString(.usernameKey)
            state.password = Self.readString(.passwordKey)
            if !readOnly, Self.readString(.endingSessionKey) != nil {
                Self.persistEnd(of: state)
            }
            guard Self.readString(.isLoggedInKey) == "true", Self.readString(.endingSessionKey) == nil else {
                if !readOnly {
                    // A begin that was interrupted before it stored the login status did not begin a session.
                    KeychainHelper.shared.delete(service: .sessionIDKey, account: "Artemis")
                }
                return
            }
            if let sessionID = Self.readString(.sessionIDKey).flatMap(UUID.init(uuidString:)) {
                state.sessionID = sessionID
            } else {
                state.sessionID = Self.legacySessionID
                if !readOnly {
                    KeychainHelper.shared.save(Data(Self.legacySessionID.uuidString.utf8), service: .sessionIDKey, account: "Artemis")
                }
            }
        }
    }

    public func setTokenExpired(expired: Bool) {
        tokenExpired = expired
    }

    public func getToken() -> String? {
        transaction { _ in Self.readString(.jwtKey) }
    }

    public func saveToken(_ token: String?) {
        transaction { _ in
            if let token {
                KeychainHelper.shared.save(Data(token.utf8), service: .jwtKey, account: "Artemis")
            } else {
                KeychainHelper.shared.delete(service: .jwtKey, account: "Artemis")
            }
        }
    }

    /// Begins a login session, unless one is current, or ends the current one and removes its data.
    public func setUserLoggedIn(isLoggedIn: Bool) {
        if isLoggedIn {
            beginSession()
        } else {
            guard endSession(where: { _ in true }) == nil else { return }
            // Without a session, still removes credentials that a login stored before it began its session.
            transaction { state in
                guard state.sessionID == nil else { return }
                Self.persistEnd(of: state)
                notifyAfterTransaction(state)
            }
        }
    }

    private func beginSession() {
        transaction { state in
            guard state.sessionID == nil else {
                return
            }
            let sessionID = UUID()
            state.sessionID = sessionID
            KeychainHelper.shared.save(Data(sessionID.uuidString.utf8), service: .sessionIDKey, account: "Artemis")
            KeychainHelper.shared.save(Data(true.description.utf8), service: .isLoggedInKey, account: "Artemis")
            notifyAfterTransaction(state)
        }
    }

    /// Ends the login session `sessionID` and removes its data, but only if it is still the current one, so that work
    /// of an ended session, such as a late response, cannot end a newer login. Callable from any thread.
    /// Returns whether it ended the session.
    @discardableResult
    public func endSession(ifCurrent sessionID: UUID) -> Bool {
        endSession { $0 == sessionID } != nil
    }

    @discardableResult
    private func endSession(where shouldEnd: (UUID) -> Bool) -> UUID? {
        transaction { state in
            guard let sessionID = state.sessionID, shouldEnd(sessionID) else {
                return nil
            }
            precondition(state.conditionalOperationDepth == 0, "A login session must not begin or end inside performIfCurrent")
            // Marks the end in the keychain first, so that an end interrupted by termination is completed at the next start.
            KeychainHelper.shared.save(Data(sessionID.uuidString.utf8), service: .endingSessionKey, account: "Artemis")
            state.sessionID = nil
            Self.persistEnd(of: state)
            notifyAfterTransaction(state)
            let handlers = state.endHandlers
            state.afterTransaction.append {
                Self.run(handlers, for: sessionID)
            }
            return sessionID
        }
    }

    private static func run(_ handlers: [@MainActor @Sendable (UUID) -> Void], for sessionID: UUID) {
        guard !handlers.isEmpty else {
            return
        }
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                handlers.forEach { $0(sessionID) }
            }
        } else {
            Task { @MainActor in
                handlers.forEach { $0(sessionID) }
            }
        }
    }

    /// Registers work that removes the data of a login session when it ends, for example cached app data. The
    /// handler runs on the main actor after the session ended and gets the identifier of the ended session. A newer
    /// session may have begun by then, so it must only remove data that belongs to the ended one.
    public func addSessionEndHandler(_ handler: @escaping @MainActor @Sendable (UUID) -> Void) {
        transaction { $0.endHandlers.append(handler) }
    }

    /// Runs `body` only if `sessionID` is the current login session, and returns its result, or `nil` otherwise.
    /// No session begins or ends while `body` runs, so a write in `body` cannot land in another session. A missing
    /// session never counts as current. `body` must be short and synchronous, and must not begin or end a session.
    public func performIfCurrent<T>(_ sessionID: UUID?, _ body: () throws -> T) rethrows -> T? {
        try transaction { state in
            guard let sessionID, state.sessionID == sessionID else {
                return nil
            }
            state.conditionalOperationDepth += 1
            defer { state.conditionalOperationDepth -= 1 }
            return try body()
        }
    }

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
                self?.withMutation(keyPath: \.username) {}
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
                self?.withMutation(keyPath: \.password) {}
            }
        }
    }

    public func saveNotificationDeviceConfiguration(token: String?, encryptionKey: String?, skippedNotifications: Bool) {
        guard let institution else { return }
        transaction { state in
            let username = state.username
            let notificationDeviceConfiguration = NotificationDeviceConfiguration(institutionIdentifier: institution,
                                                                                  username: username,
                                                                                  skippedNotifications: skippedNotifications,
                                                                                  apnsDeviceToken: token,
                                                                                  notificationsEncryptionKey: encryptionKey,
                                                                                  sessionID: state.sessionID)

            if let index = state.notificationDeviceConfigurations.firstIndex(where: { $0.institutionIdentifier == institution && $0.username == username }) {
                state.notificationDeviceConfigurations[index] = notificationDeviceConfiguration
            } else {
                state.notificationDeviceConfigurations.append(notificationDeviceConfiguration)
            }

            let encoder = JSONEncoder()
            if let encodedData = try? encoder.encode(state.notificationDeviceConfigurations) {
                KeychainHelper.shared.save(encodedData, service: .notificationConfigKey, account: "Artemis")
            }
            state.afterTransaction.append { [weak self] in
                self?.withMutation(keyPath: \.notificationDeviceConfigurations) {}
            }
        }
    }

    public func getCurrentNotificationDeviceConfiguration() -> NotificationDeviceConfiguration? {
        let institution = institution
        access(keyPath: \.notificationDeviceConfigurations)
        access(keyPath: \.username)
        return transaction { state in
            state.notificationDeviceConfigurations.first(where: { $0.institutionIdentifier == institution && $0.username == state.username })
        }
    }

    /// Gets the currently active key for decrypting notifications.
    public func getCurrentNotificationEncryptionKey() -> Data? {
        getCurrentNotificationDecryptionKey()?.key
    }

    /// Gets the currently active key for decrypting notifications together with the login session that stored it,
    /// read in one go, so that a notification is attributed to the session whose key decrypted it and not to the
    /// session this process happens to hold. This reads the latest keychain data because the notification extension
    /// can outlive the app, thus the key may have changed while the UserSession is still in memory. It reads into a
    /// snapshot and leaves this session as it is. A key only decrypts while the session that stored it is stored as
    /// the current one, so the key of an ended session never decrypts.
    public func getCurrentNotificationDecryptionKey() -> (key: Data, sessionID: UUID)? {
        transaction { _ in
            guard Self.readString(.isLoggedInKey) == "true",
                  Self.readString(.endingSessionKey) == nil else {
                return nil
            }
            // Until the app migrated a login of a version without login sessions, it has no stored identifier.
            let storedSessionID = Self.readString(.sessionIDKey).flatMap(UUID.init(uuidString:)) ?? Self.legacySessionID
            let username = Self.readString(.usernameKey)
            let institution = KeychainHelper.shared.read(service: .institutionKey, account: "Artemis")
                .map { InstitutionIdentifier(value: String(bytes: $0, encoding: .utf8)) } ?? .tum
            guard let config = Self.readNotificationDeviceConfigurations()
                    .first(where: { $0.institutionIdentifier == institution && $0.username == username }),
                  let key = config.notificationsEncryptionKey,
                  let keyAsData = Data(base64Encoded: key) else {
                return nil
            }
            // A key stored by a version without login sessions belongs to the login that version stored.
            let keySessionID = config.sessionID ?? Self.legacySessionID
            guard keySessionID == storedSessionID else {
                return nil
            }
            return (keyAsData, keySessionID)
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

    // MARK: - Transactions

    /// Runs `body` while holding the session lock. Observers are notified and end handlers run only after the
    /// outermost transaction released the lock, so they see the committed state and cannot run inside a transaction.
    private func transaction<T>(_ body: (LoginSessionState) throws -> T) rethrows -> T {
        lock.lock()
        state.transactionDepth += 1
        defer {
            state.transactionDepth -= 1
            let afterTransaction = state.transactionDepth == 0 ? state.takeAfterTransaction() : []
            lock.unlock()
            afterTransaction.forEach { $0() }
        }
        return try body(state)
    }

    private func notifyAfterTransaction(_ state: LoginSessionState) {
        state.afterTransaction.append { [weak self] in
            self?.withMutation(keyPath: \.sessionID) {}
            self?.withMutation(keyPath: \.isLoggedIn) {}
            self?.withMutation(keyPath: \.username) {}
            self?.withMutation(keyPath: \.password) {}
            self?.withMutation(keyPath: \.notificationDeviceConfigurations) {}
        }
    }
}

public struct NotificationDeviceConfiguration: Codable {
    var institutionIdentifier: InstitutionIdentifier
    var username: String?
    public var skippedNotifications: Bool
    public var apnsDeviceToken: String?
    public var notificationsEncryptionKey: String?
    /// The login session that stored the key, `nil` for keys stored by versions without login sessions.
    var sessionID: UUID?
}
