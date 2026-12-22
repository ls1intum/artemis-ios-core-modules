//
//  SignOutService.swift
//  ArtemisCore
//

import APIClient
import Common
import Foundation
import PushNotifications
import SwiftyBeaver
import UserStore

/// The outcome of a sign-out.
public enum SignOutResult: Sendable {
    /// The login ended on this device, or had ended already.
    case signedOut
    /// The device could not be deregistered, so the login was kept. The error says why, if there is one to show.
    case failed(UserFacingError?)
}

/// Signs the user out: deregisters the device for push notifications, ends the session on the server and then on this
/// device. Every screen that offers a sign-out uses it, so that all of them follow the same rules.
///
/// Every step belongs to the login session that was current when the sign-out began: a sign-out that finishes late
/// neither sends requests for, nor ends, nor clears the notifications of a newer login.
@MainActor
public final class SignOutService {
    public static let shared = SignOutService()

    private let unregister: @Sendable () async -> NetworkResponse
    private let endServerSession: @Sendable () async -> Void
    private let unregisterTimeLimit: Duration
    private let serverLogoutTimeLimit: Duration
    /// The sign-out that is running and the session it is for, so that a second request for that session joins it.
    private var running: (sessionID: UUID, task: Task<SignOutResult, Never>)?
    /// How many requests joined a running sign-out instead of starting one.
    private(set) var joinedCount = 0

    init(unregister: @escaping @Sendable () async -> NetworkResponse = { await PushNotificationServiceFactory.shared.unregister() },
         endServerSession: @escaping @Sendable () async -> Void = { await APIClient().endServerSession() },
         unregisterTimeLimit: Duration = .seconds(10),
         serverLogoutTimeLimit: Duration = .seconds(4)) {
        self.unregister = unregister
        self.endServerSession = endServerSession
        self.unregisterTimeLimit = unregisterTimeLimit
        self.serverLogoutTimeLimit = serverLogoutTimeLimit
    }

    /// Signs out of the current login session.
    public func signOut() async -> SignOutResult {
        await signOut(of: UserSessionFactory.shared.sessionID)
    }

    /// Signs out of the login session `sessionID`, which the caller read when the user asked to sign out. A session that
    /// has ended already counts as signed out, and nothing of a newer session is touched.
    public func signOut(of sessionID: UUID?) async -> SignOutResult {
        guard let sessionID else {
            return .signedOut
        }
        if let running, running.sessionID == sessionID {
            joinedCount += 1
            return await running.task.value
        }
        let task = Task { await self.run(signOutOf: sessionID) }
        running = (sessionID, task)
        let result = await task.value
        if running?.task == task {
            running = nil
        }
        return result
    }

    private func run(signOutOf sessionID: UUID) async -> SignOutResult {
        let response = await Self.value(of: unregister, in: sessionID, within: unregisterTimeLimit)
        switch response {
        case .success:
            removeEncryptionKey(of: sessionID)
        case .failure(let error):
            log.error(error.localizedDescription)
            guard Self.allowsLocalSignOut(after: error) else {
                return .failed(UserFacingError(title: error.localizedDescription))
            }
        case nil:
            // The deregistration did not answer in time, which counts like a deregistration while offline.
            log.error("Device deregistration did not answer in time")
        case .notStarted, .loading:
            return .failed(nil)
        }
        _ = await Self.value(of: endServerSession, in: sessionID, within: serverLogoutTimeLimit)
        APIClient().performLogout(ifCurrent: sessionID)
        return .signedOut
    }

    /// Keeps the local sign-out available when the server cannot deregister the device or cannot be reached. Retry
    /// limitations are documented in docs/known-limitations.md. A session that ended meanwhile has nothing left to keep.
    private static func allowsLocalSignOut(after error: Error) -> Bool {
        switch error as? APIClientError {
        case .httpURLResponseError(statusCode: .methodNotAllowed, _), .networkError, .sessionEnded:
            true
        default:
            false
        }
    }

    private func removeEncryptionKey(of sessionID: UUID) {
        let session = UserSessionFactory.shared
        session.performIfCurrent(sessionID) {
            guard let configuration = session.getCurrentNotificationDeviceConfiguration() else {
                return
            }
            session.saveNotificationDeviceConfiguration(token: configuration.apnsDeviceToken,
                                                        encryptionKey: nil,
                                                        skippedNotifications: configuration.skippedNotifications)
        }
    }

    /// Runs `operation` for `sessionID` and returns its value, or `nil` once `timeLimit` has passed. After the deadline
    /// the operation is cancelled but not awaited, because some work, such as the queued device deregistration, keeps
    /// running when it is cancelled; it then finishes on its own and its value is dropped.
    nonisolated private static func value<T: Sendable>(of operation: @escaping @Sendable () async -> T,
                                                       in sessionID: UUID,
                                                       within timeLimit: Duration) async -> T? {
        await withCheckedContinuation { continuation in
            let first = FirstValue(continuation)
            let operationTask = Task {
                await UserSession.withRequiredSession(sessionID) {
                    await operation()
                }
            }
            let deadline = Task {
                guard (try? await Task.sleep(for: timeLimit)) != nil else {
                    return
                }
                first.resume(returning: nil)
                operationTask.cancel()
            }
            Task {
                let value = await operationTask.value
                deadline.cancel()
                first.resume(returning: value)
            }
        }
    }
}

/// Resumes a continuation with the first value it gets and ignores every later one.
private final class FirstValue<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T?, Never>?

    init(_ continuation: CheckedContinuation<T?, Never>) {
        self.continuation = continuation
    }

    func resume(returning value: T?) {
        let continuation = lock.withLock {
            defer { self.continuation = nil }
            return self.continuation
        }
        continuation?.resume(returning: value)
    }
}
