import Foundation

public struct NotificationDeviceConfiguration: Codable, Sendable {
    var institutionIdentifier: InstitutionIdentifier
    var username: String?
    public var skippedNotifications: Bool
    public var apnsDeviceToken: String?
    public var notificationsEncryptionKey: String?
    /// The login session that stored the key, `nil` for keys stored by versions without login sessions.
    var sessionID: UUID?
}
