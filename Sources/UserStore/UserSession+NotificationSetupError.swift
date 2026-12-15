import Common
import Foundation

public extension UserSession {
    /// The error of the last push registration of the current login session. Cleared when the session ends.
    var notificationSetupError: UserFacingError? {
        get {
            registrar.access(self, keyPath: \.notificationSetupError)
            return transaction { $0.notificationSetupError }
        }
        set {
            transaction { state in
                state.notificationSetupError = newValue
                // Observers learn of the change once the lock is released, so they can begin or end a session.
                state.afterTransaction.append { [weak self] in
                    self?.notifyObservers(of: \.notificationSetupError)
                }
            }
        }
    }
}
