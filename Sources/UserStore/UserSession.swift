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
/// Every property reports to the observation registrar itself instead of relying on `@Observable`, whose storage is not synchronized.
/// The class is not `final` because tests substitute `UserSessionStub`, which is why `Sendable` is `@unchecked`: subclasses must keep
/// their own state behind a lock or not have any.
///
/// Locking: the login session (`sessionID`, `tokenExpired`, `notificationSetupError`, `username`, `password`,
/// `notificationDeviceConfigurations`, the end handlers) sits in `sessionState` behind the recursive `lock`, because a session
/// begins and ends together with its keychain items and an operation bound to a session may read the session again. Everything else
/// sits in `state` behind its mutex. The mutex is only ever taken last and never held while taking `lock`, so the two cannot
/// deadlock. Observers of the login session are notified after both locks are released. The other properties notify their observers
/// at once, so they must not be written inside a transaction or `performIfCurrent`.
public class UserSession: Observable, @unchecked Sendable {

    private struct State {
        var didLogInWithPassword = false
        var institution: InstitutionIdentifier?
    }

    let registrar = ObservationRegistrar()
    private let state = Mutex(State())

    /// The user defaults key under which the account of the logged-in user is cached.
    package static let cachedAccountKey = "User"

    /// Identifies a login that was stored by a version without login session identifiers. Every process derives the
    /// same identifier for it, so the app and its extensions agree on it; every later login gets a random one.
    static let legacySessionID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))

    // Login Data
    /// Whether a login session is current. Readable from any thread.
    public var isLoggedIn: Bool {
        registrar.access(self, keyPath: \.isLoggedIn)
        return transaction { $0.sessionID != nil }
    }
    public var username: String? {
        registrar.access(self, keyPath: \.username)
        return transaction { $0.username }
    }
    public var password: String? {
        registrar.access(self, keyPath: \.password)
        return transaction { $0.password }
    }
    /// Whether the last login ended because the server rejected its credentials.
    public var tokenExpired: Bool {
        registrar.access(self, keyPath: \.tokenExpired)
        return transaction { $0.tokenExpired }
    }
    /// Temporarily save login method to recommend passkeys
    public var didLogInWithPassword: Bool {
        get { read(\.didLogInWithPassword, of: \.didLogInWithPassword) }
        set { write(\.didLogInWithPassword, of: \.didLogInWithPassword, newValue) }
    }

    // Push Notifications
    internal var notificationDeviceConfigurations: [NotificationDeviceConfiguration] {
        get {
            registrar.access(self, keyPath: \.notificationDeviceConfigurations)
            return transaction { $0.notificationDeviceConfigurations }
        }
        set {
            transaction { state in
                state.notificationDeviceConfigurations = newValue
                state.afterTransaction.append { [weak self] in
                    self?.notifyObservers(of: \.notificationDeviceConfigurations)
                }
            }
        }
    }
    // Institution Selection
    public internal(set) var institution: InstitutionIdentifier? {
        get { read(\.institution, of: \.institution) }
        set { write(\.institution, of: \.institution, newValue) }
    }

    // Login Session
    /// Serialises every begin and end of a login session with its keychain items and with the operations that must
    /// only take effect while their session is current. Recursive, so that such an operation can read the session.
    private let lock = NSRecursiveLock()
    /// Only accessed while holding `lock`.
    private let sessionState = LoginSessionState()

    /// Identifies the current login session, or `nil` while logged out. Every login creates a new identifier, also
    /// for the same account, so work started in an earlier session can tell that its session ended.
    /// Readable from any thread.
    public var sessionID: UUID? {
        registrar.access(self, keyPath: \.sessionID)
        return transaction { $0.sessionID }
    }

    internal init(readOnly: Bool = Bundle.main.bundlePath.hasSuffix(".appex")) {
        setupInstitutionSelection()
        restoreLoginSession(readOnly: readOnly)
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

    /// Tells observers that a property of the login session changed. Only called after the transaction that changed it
    /// released `lock`, so that observers read the committed state.
    func notifyObservers<Value>(of keyPath: KeyPath<UserSession, Value>) {
        registrar.withMutation(of: self, keyPath: keyPath) {}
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
        transaction { state in
            state.tokenExpired = expired
            state.afterTransaction.append { [weak self] in
                self?.notifyObservers(of: \.tokenExpired)
            }
        }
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
            state.generation += 1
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

    /// Like `endSession(ifCurrent:)`, but runs `whileEnding` as part of the end, before a newer session can begin, for
    /// cleanup that must not reach the next login. Returns whether it ended the session.
    @discardableResult
    public func endSession(ifCurrent sessionID: UUID, whileEnding: () -> Void) -> Bool {
        endSession(where: { $0 == sessionID }, whileEnding: { _ in whileEnding() }) != nil
    }

    /// Like `endSession(ifCurrent:)`, but also runs `whileEnding` as part of the end, before a newer session can begin.
    @discardableResult
    func endSession(where shouldEnd: (UUID) -> Bool, whileEnding: (LoginSessionState) -> Void = { _ in }) -> UUID? {
        transaction { state in
            guard let sessionID = state.sessionID, shouldEnd(sessionID) else {
                return nil
            }
            precondition(state.conditionalOperationDepth == 0, "A login session must not begin or end inside performIfCurrent")
            whileEnding(state)
            // Marks the end in the keychain first, so that an end interrupted by termination is completed at the next start.
            KeychainHelper.shared.save(Data(sessionID.uuidString.utf8), service: .endingSessionKey, account: "Artemis")
            state.sessionID = nil
            state.generation += 1
            state.notificationSetupError = nil
            Self.persistEnd(of: state)
            notifyAfterTransaction(state)
            state.afterTransaction.append { [weak self] in
                self?.notifyObservers(of: \.tokenExpired)
                self?.notifyObservers(of: \.notificationSetupError)
            }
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
                self?.notifyObservers(of: \.notificationDeviceConfigurations)
            }
        }
    }

    public func getCurrentNotificationDeviceConfiguration() -> NotificationDeviceConfiguration? {
        let institution = institution
        registrar.access(self, keyPath: \.notificationDeviceConfigurations)
        registrar.access(self, keyPath: \.username)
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
    /// can outlive the app, thus the key may have changed while the UserSession is still in memory. A key only
    /// decrypts while the session that stored it is stored as the current one, so the key of an ended session never
    /// decrypts. The institution is refreshed as well, because the extension builds its requests from it.
    public func getCurrentNotificationDecryptionKey() -> (key: Data, sessionID: UUID)? {
        let (decryptionKey, storedInstitution) = transaction { _ -> ((key: Data, sessionID: UUID)?, InstitutionIdentifier) in
            let institution = KeychainHelper.shared.read(service: .institutionKey, account: "Artemis")
                .map { InstitutionIdentifier(value: String(bytes: $0, encoding: .utf8)) } ?? .tum
            guard Self.readString(.isLoggedInKey) == "true",
                  Self.readString(.endingSessionKey) == nil else {
                return (nil, institution)
            }
            // Until the app migrated a login of a version without login sessions, it has no stored identifier.
            let storedSessionID = Self.readString(.sessionIDKey).flatMap(UUID.init(uuidString:)) ?? Self.legacySessionID
            let username = Self.readString(.usernameKey)
            guard let config = Self.readNotificationDeviceConfigurations()
                    .first(where: { $0.institutionIdentifier == institution && $0.username == username }),
                  let key = config.notificationsEncryptionKey,
                  let keyAsData = Data(base64Encoded: key) else {
                return (nil, institution)
            }
            // A key stored by a version without login sessions belongs to the login that version stored.
            let keySessionID = config.sessionID ?? Self.legacySessionID
            guard keySessionID == storedSessionID else {
                return (nil, institution)
            }
            return ((keyAsData, keySessionID), institution)
        }
        if self.institution != storedInstitution {
            self.institution = storedInstitution
        }
        return decryptionKey
    }

    // MARK: - Transactions

    /// Runs `body` while holding the session lock. Observers are notified and end handlers run only after the
    /// outermost transaction released the lock, so they see the committed state and cannot run inside a transaction.
    func transaction<T>(_ body: (LoginSessionState) throws -> T) rethrows -> T {
        lock.lock()
        sessionState.transactionDepth += 1
        defer {
            sessionState.transactionDepth -= 1
            let afterTransaction = sessionState.transactionDepth == 0 ? sessionState.takeAfterTransaction() : []
            lock.unlock()
            afterTransaction.forEach { $0() }
        }
        return try body(sessionState)
    }

    func notifyAfterTransaction(_ state: LoginSessionState) {
        state.afterTransaction.append { [weak self] in
            self?.notifyObservers(of: \.sessionID)
            self?.notifyObservers(of: \.isLoggedIn)
            self?.notifyObservers(of: \.username)
            self?.notifyObservers(of: \.password)
            self?.notifyObservers(of: \.notificationDeviceConfigurations)
        }
    }
}
