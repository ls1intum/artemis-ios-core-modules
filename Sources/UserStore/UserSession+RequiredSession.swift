import Foundation

/// The login session that the requests of a task are bound to. `sessionID` is `nil` when the task was bound while
/// logged out, which no session ever matches.
package struct RequiredLoginSession: Sendable {
    package let sessionID: UUID?
}

public extension UserSession {
    /// Runs `operation` so that `APIClient` only sends its requests while `sessionID` is the current login session.
    /// A request of an ended or missing session fails with `APIClientError.sessionEnded` without being sent, so work
    /// that started for one login, such as a notification action, can never send with the credentials of the next.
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
}
