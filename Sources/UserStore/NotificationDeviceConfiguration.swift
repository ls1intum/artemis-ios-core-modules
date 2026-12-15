import Foundation

public struct NotificationDeviceConfiguration: Codable, Sendable {
    var institutionIdentifier: InstitutionIdentifier
    var username: String?
    public var skippedNotifications: Bool
    public var apnsDeviceToken: String?
    public var notificationsEncryptionKey: String?
}
