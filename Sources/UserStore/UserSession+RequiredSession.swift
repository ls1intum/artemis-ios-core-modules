import Foundation

/// The login session that the requests of a task are bound to. `sessionID` is `nil` when the task was bound while
/// logged out, which no session ever matches.
package struct RequiredLoginSession: Sendable {
    package let sessionID: UUID?
}

/// The state of the login at one moment. Two snapshots are equal only if no session began or ended in between, also
/// when both were taken while logged out.
package struct LoginSessionSnapshot: Equatable, Sendable {
    let sessionID: UUID?
    let generation: Int
}

public extension UserSession {
    /// Runs `operation` so that `APIClient` only sends its requests while `sessionID` is the current login session.
    /// A request of an ended or missing session fails with `APIClientError.sessionEnded` without being sent, so work
    /// that started for one login, such as a notification action, can never send with the credentials of the next.
    /// A response that arrives after the session ended still reaches the caller, only its cookies and its token are
    /// dropped, so the caller must not store what it got for the session without checking that session again.
    nonisolated(nonsending) static func withRequiredSession<T>(_ sessionID: UUID?,
                                                               operation: nonisolated(nonsending) () async throws -> T) async rethrows -> T {
        try await $requiredSession.withValue(RequiredLoginSession(sessionID: sessionID), operation: operation)
    }
}

package extension UserSession {
    /// The login session that requests of the current task must belong to, or `nil` if the task is not bound.
    @TaskLocal static var requiredSession: RequiredLoginSession?

    /// The login session that a request started now belongs to: the one the task is bound to, or else the current
    /// one. `nil` for a request that is not bound and started while logged out, such as a login request.
    static func sessionOfNewRequest(in session: UserSession) -> RequiredLoginSession? {
        requiredSession ?? session.sessionID.map { RequiredLoginSession(sessionID: $0) }
    }

    var snapshot: LoginSessionSnapshot {
        transaction { LoginSessionSnapshot(sessionID: $0.sessionID, generation: $0.generation) }
    }

    /// Runs `body` only if no session began or ended since `snapshot`, with the guarantees of `performIfCurrent`. For
    /// writes of work that may have started while logged out, such as the account loaded during a login, which
    /// belongs to the login that follows.
    func performIfUnchanged<T>(since snapshot: LoginSessionSnapshot, _ body: () throws -> T) rethrows -> T? {
        try transaction { state in
            guard LoginSessionSnapshot(sessionID: state.sessionID, generation: state.generation) == snapshot else {
                return nil
            }
            state.conditionalOperationDepth += 1
            defer { state.conditionalOperationDepth -= 1 }
            return try body()
        }
    }

    /// Ends `sessionID` because the server rejected its credentials, if it is still current. Marking the token as
    /// expired and `whileEnding` are part of the end, so they cannot affect a newer login. Returns whether it ended.
    @discardableResult
    func endExpiredSession(ifCurrent sessionID: UUID, whileEnding: () -> Void) -> Bool {
        let ended = endSession(where: { $0 == sessionID }, whileEnding: { state in
            state.tokenExpired = true
            whileEnding()
        })
        return ended != nil
    }
}
