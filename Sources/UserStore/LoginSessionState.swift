import Common
import Foundation

/// The state of the login session of a `UserSession`. Only accessed while holding its session lock. A class, so that
/// an operation that runs inside a transaction can read the session without overlapping access to it.
final class LoginSessionState {
    var sessionID: UUID?
    /// Changes whenever a session begins or ends, so that it also tells apart two logged-out phases.
    var generation = 0
    var tokenExpired = false
    var notificationSetupError: UserFacingError?
    var username: String?
    var password: String?
    var notificationDeviceConfigurations: [NotificationDeviceConfiguration] = []
    var endHandlers: [@MainActor @Sendable (UUID) -> Void] = []
    var transactionDepth = 0
    var conditionalOperationDepth = 0
    /// Work to run once the outermost transaction released the lock.
    var afterTransaction: [() -> Void] = []

    func takeAfterTransaction() -> [() -> Void] {
        defer { afterTransaction = [] }
        return afterTransaction
    }
}
