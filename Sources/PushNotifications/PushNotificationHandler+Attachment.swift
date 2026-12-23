import CoreGraphics
import Foundation
import UserNotifications

/// Far longer than an extension may prepare a notification, in seconds.
private let abandonedFileAge: TimeInterval = 60 * 60

public extension PushNotificationHandler {
    /// Adds the picture of a notification to `content`: the image or the first page of the PDF of a message, or the
    /// icon of the course of an update. Without one, or if it cannot be loaded in time, `content` stays as it is.
    ///
    /// Call this last, because the notification has to wait for it.
    static func addAttachment(to content: UNMutableNotificationContent) async {
        let sessionID = (content.userInfo[PushNotificationUserInfoKeys.sessionID] as? String).flatMap(UUID.init(uuidString:))
        await addAttachment(to: content, loader: NotificationFileLoader(sessionID: sessionID))
    }

    internal static func addAttachment(to content: UNMutableNotificationContent, loader: NotificationFileLoader) async {
        guard let image = await attachmentImage(for: content.userInfo, loader: loader),
              !Task.isCancelled,
              let data = NotificationPicture.pngData(of: image),
              let file = attachmentFile(with: data),
              let attachment = try? UNNotificationAttachment(identifier: "", url: file) else {
            return
        }
        content.attachments = [attachment]
    }

    /// Writes the picture to a file that iOS moves away once the notification is delivered. The files of notifications
    /// that never were are deleted later.
    private static func attachmentFile(with data: Data) -> URL? {
        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory.appending(path: "notification-attachments", directoryHint: .isDirectory)
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let files = (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.creationDateKey])) ?? []
        for file in files {
            let created = (try? file.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
            if created < .now.addingTimeInterval(-abandonedFileAge) {
                try? fileManager.removeItem(at: file)
            }
        }
        // iOS takes the type of the attachment from the extension of its file.
        let file = directory.appending(path: "\(UUID().uuidString).png")
        return (try? data.write(to: file)) != nil ? file : nil
    }

    private static func attachmentImage(for userInfo: [AnyHashable: Any], loader: NotificationFileLoader) async -> CGImage? {
        if let info = PushNotificationResponseHandler.getCommunicationInfo(userInfo: userInfo) {
            guard let attachment = info.attachment, let file = await loader.file(of: attachment) else {
                return nil
            }
            return switch attachment.kind {
            case .image: await NotificationPicture.image(in: file.url, maximumLength: NotificationPicture.maximumAttachmentLength)
            case .pdf: await NotificationPicture.firstPage(ofPDF: file.url, maximumLength: NotificationPicture.maximumAttachmentLength)
            }
        }
        guard let courseIcon = userInfo[PushNotificationUserInfoKeys.courseIcon] as? String,
              let file = await loader.picture(courseIcon) else {
            return nil
        }
        return await NotificationPicture.image(in: file.url, maximumLength: NotificationPicture.maximumIconLength)
    }
}
