//
//  PushRegistrationQueue.swift
//  ArtemisCore
//

import APIClient
import Common
import Foundation
import Synchronization
import UserStore

/// Runs the push registration requests of this device one after another.
///
/// The server creates a new encryption key for every registration and keeps the one it stored last, while the app keeps
/// the key of the response it received last. Overlapping requests can finish in another order than the server stored
/// them, and every push would then be encrypted with a key the app no longer has. Several callers ask for a device
/// token independently, so the order has to be kept here rather than by them.
actor PushRegistrationQueue {

    /// An operation of the login session it was made for. The device token stays the same across logins, so a request
    /// is only the same request, and its result only valid, for the session it was made for.
    enum Operation: Equatable {
        case register(deviceToken: String, sessionID: UUID, withdrawals: Int = 0)
        case unregister(sessionID: UUID)

        var sessionID: UUID {
            switch self {
            case .register(_, let sessionID, _):
                sessionID
            case .unregister(let sessionID):
                sessionID
            }
        }
    }

    /// Runs an operation. A result that arrives after the session of the operation ended is for the operation to drop.
    typealias Body = @Sendable () async -> NetworkResponse

    static let shared = PushRegistrationQueue()

    private let currentSessionID: @Sendable () -> UUID?

    /// How often the user withdrew the registration by skipping the setup. A registration keeps the number it was made
    /// with, so a request that is already on its way is recognised as withdrawn, while a later attempt is a new one.
    private let withdrawalCount = Mutex(0)

    nonisolated var withdrawals: Int {
        withdrawalCount.withLock { $0 }
    }

    /// The session whose device was unregistered. The logout ends that session right after, so a registration that was
    /// still waiting must not put the device back for the user who is leaving.
    private var unregisteredSessionID: UUID?
    private var lastOperation: Operation?
    private var lastTask: Task<NetworkResponse, Never>?
    private var lastIdentifier = 0

    init(currentSessionID: @escaping @Sendable () -> UUID? = { UserSessionFactory.shared.sessionID }) {
        self.currentSessionID = currentSessionID
    }

    nonisolated func withdrawRegistrations() {
        withdrawalCount.withLock { $0 += 1 }
    }

    func run(_ operation: Operation, _ body: @escaping Body) async -> NetworkResponse {
        await enqueue(operation, body).value
    }

    /// Queues `body` behind every earlier operation and returns the task that runs it. An operation equal to the one
    /// still waiting or running at the end of the queue gets that task instead, because a second request would only
    /// create another key. An operation whose session has ended by the time it is due is not run.
    func enqueue(_ operation: Operation, _ body: @escaping Body) -> Task<NetworkResponse, Never> {
        if let lastTask, lastOperation == operation {
            return lastTask
        }

        lastIdentifier += 1
        let identifier = lastIdentifier
        let previousTask = lastTask
        let currentSessionID = currentSessionID
        // Not a child task: a caller that is cancelled must not end a request whose result the next one depends on.
        let task = Task {
            _ = await previousTask?.value
            let result: NetworkResponse
            if currentSessionID() == operation.sessionID, !isRegistrationAfterUnregistration(operation) {
                result = await body()
                if case .unregister = operation, case .success = result {
                    unregisteredSessionID = operation.sessionID
                }
            } else {
                result = .failure(error: APIClientError.sessionEnded)
            }
            if lastIdentifier == identifier {
                lastOperation = nil
                lastTask = nil
            }
            return result
        }
        lastOperation = operation
        lastTask = task
        return task
    }

    private func isRegistrationAfterUnregistration(_ operation: Operation) -> Bool {
        if case .register = operation {
            return unregisteredSessionID == operation.sessionID
        }
        return false
    }
}
