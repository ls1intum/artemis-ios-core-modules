//
//  PushNotificationHandler.swift
//  Artemis
//
//  Created by Sven Andabaka on 19.02.23.
//  Copyright © 2023 orgName. All rights reserved.
//

import Foundation
import Common
import SwiftyBeaver
import UserNotifications
import UserStore

public class PushNotificationHandler {

    public static func extractNotification(from payload: String, iv: String) async -> UNMutableNotificationContent? {
        log.verbose("Notification received with payload: \(payload)")

        guard let decrypted = PushNotificationCipher.decrypt(payload: payload, iv: iv) else {
            log.verbose("Notification could not be decrypted.")
            return nil
        }

        return await prepareNotification(decrypted.notification, sessionID: decrypted.sessionID)
    }

    public static func handle(payload: String, iv: String) {
        log.verbose("Notification received with payload: \(payload)")

        guard let decrypted = PushNotificationCipher.decrypt(payload: payload, iv: iv) else {
            log.verbose("Notification could not be decrypted.")
            return
        }

        dispatchNotification(decrypted.notification, sessionID: decrypted.sessionID)

        // post local notification
        NotificationCenter.default.post(name: Notification.Name("receivedNewNotification"), object: nil)
    }

    private static func dispatchNotification(_ notification: PushNotification, sessionID: UUID) {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            if settings.authorizationStatus != .authorized {
                log.error("Notifications are not allowed")
                return
            }
        }

        Task {
            guard let notification = await prepareNotification(notification, sessionID: sessionID)  else {
                log.debug("NotificationType does not support displaying notifications.")
                return
            }

            let center = UNUserNotificationCenter.current()
            let identifier = UUID().uuidString
            let merged = await NotificationDuplicates.shared.merge(notification, identifier: identifier, waits: false) {
                await center.deliveredNotifications().map(\.request)
            }
            center.removeDeliveredNotifications(withIdentifiers: Array(merged.replacedIdentifiers))
            let request = UNNotificationRequest(identifier: identifier, content: merged.content, trigger: nil)

            do {
                try await center.add(request)
            } catch {
                log.error(error.localizedDescription)
            }
        }
    }

    /// Builds the content of a notification. It carries `sessionID`, the login session it belongs to, so that taps
    /// and actions on it can be ignored once that session ended.
    static func prepareNotification(_ notification: PushNotification, sessionID: UUID?) async -> UNMutableNotificationContent? {
        guard let notificationDto = notification.courseNotificationDTO,
              let displayable = notificationDto.displayable else { return nil }

        let content = UNMutableNotificationContent()
        // Without a sound iOS delivers the notification silently, with neither a tone nor a vibration.
        content.sound = .default
        content.relevanceScore = notificationDto.priorityClass.relevanceScore
        // Time sensitive would need an entitlement and break through Focus, which no course notification warrants.
        content.interruptionLevel = .active
        content.title = displayable.title
        if let subtitle = displayable.subtitle {
            content.subtitle = subtitle
        }
        if let body = displayable.body {
            content.body = body
        }

        if let target = (displayable as? NavigatableNotification)?.relativePath {
            content.userInfo[PushNotificationUserInfoKeys.target] = target
        }
        if let sessionID {
            content.userInfo[PushNotificationUserInfoKeys.sessionID] = sessionID.uuidString
        }
        if let communicationInfo = notificationDto.communicationInfo {
            content.userInfo[PushNotificationUserInfoKeys.communicationInfo] = communicationInfo.asData
            content.threadIdentifier = communicationInfo.threadIdentifier
            content.categoryIdentifier = communicationInfo.kind == .announcement
                ? PushNotificationActionIdentifiers.announcement
                : PushNotificationActionIdentifiers.communication
            content.userInfo[PushNotificationUserInfoKeys.priority] = notificationDto.priorityClass.relevanceScore
        } else if let courseUpdate = displayable as? CourseBaseNotification,
                  let courseUpdateInfo = PushNotificationCourseUpdateInfo(courseUpdate) {
            // The updates of a course share a stack, apart from the stacks of its conversations.
            content.threadIdentifier = "course-\(courseUpdateInfo.courseId)"
            content.categoryIdentifier = PushNotificationActionIdentifiers.courseUpdate
            content.userInfo[PushNotificationUserInfoKeys.courseIcon] = courseUpdate.courseIconUrl
            content.userInfo[PushNotificationUserInfoKeys.courseUpdateInfo] = try? JSONEncoder().encode(courseUpdateInfo)
        }

        return content
    }

    /// Registers supported notification actions to iOS.
    /// Call this upon application launch.
    /// - Parameter includingCourseActions: Whether the app handles `openCourse` and `markAsRead` for course updates.
    public static func registerNotificationCategories(includingCourseActions: Bool = false) {
        UNUserNotificationCenter.current().setNotificationCategories([
            communicationCategory(),
            announcementCategory(),
            courseUpdateCategory(includingActions: includingCourseActions)
        ])
        // At launch as well, so that every version of the app removes the suggestions of a login with it.
        Task { @MainActor in
            await MessageSuggestions().keepToCurrentLogin().value
        }
    }

    /// The category of message notifications with the actions the user can choose from the notification. While previews
    /// are hidden, for example on a locked device, the sender and the conversation are shown without the message.
    static func communicationCategory() -> UNNotificationCategory {
        let replyAction = UNTextInputNotificationAction(
            identifier: PushNotificationActionIdentifiers.reply,
            title: String(localized: .reply),
            icon: .init(systemImageName: "arrowshape.turn.up.left"),
            textInputButtonTitle: String(localized: .send),
            textInputPlaceholder: String(localized: .reply))

        return messageCategory(PushNotificationActionIdentifiers.communication, actions: [replyAction] + messageActions())
    }

    /// The category of announcements. It offers no reply, because announcements do not allow one.
    static func announcementCategory() -> UNNotificationCategory {
        messageCategory(PushNotificationActionIdentifiers.announcement, actions: messageActions())
    }

    /// The actions that every message notification offers.
    private static func messageActions() -> [UNNotificationAction] {

        let saveMessageAction = UNNotificationAction(
            identifier: PushNotificationActionIdentifiers.saveMessage,
            title: String(localized: .saveMessage),
            icon: .init(systemImageName: "bookmark"))

        let muteChannelAction = UNNotificationAction(
            identifier: PushNotificationActionIdentifiers.muteChannel,
            title: String(localized: .muteChannel),
            icon: .init(systemImageName: "speaker.slash"))

        return [markAsReadAction(), saveMessageAction, muteChannelAction]
    }

    private static func markAsReadAction() -> UNNotificationAction {
        UNNotificationAction(
            identifier: PushNotificationActionIdentifiers.markAsRead,
            title: String(localized: .markAsRead),
            icon: .init(systemImageName: "checkmark.message"))
    }

    private static func messageCategory(_ identifier: String, actions: [UNNotificationAction]) -> UNNotificationCategory {
        UNNotificationCategory(
            identifier: identifier,
            actions: actions,
            intentIdentifiers: [],
            hiddenPreviewsBodyPlaceholder: String(localized: .artemisAppConversationNotificationTitleNewMessage),
            options: [.hiddenPreviewsShowTitle, .hiddenPreviewsShowSubtitle])
    }

    /// The category of the updates of a course. While previews are hidden, only the title is shown, such as
    /// "Exercise released", and not which exercise it is.
    static func courseUpdateCategory(includingActions: Bool) -> UNNotificationCategory {
        let openCourseAction = UNNotificationAction(
            identifier: PushNotificationActionIdentifiers.openCourse,
            title: String(localized: .openCourse),
            options: .foreground,
            icon: .init(systemImageName: "book"))

        return UNNotificationCategory(
            identifier: PushNotificationActionIdentifiers.courseUpdate,
            actions: includingActions ? [openCourseAction, markAsReadAction()] : [],
            intentIdentifiers: [],
            hiddenPreviewsBodyPlaceholder: String(localized: .courseUpdate),
            options: .hiddenPreviewsShowTitle)
    }

    /// Schedules a local notification that will be sent to the user when the current
    /// login session, and thus the push notification token, is invalidated
    public static func scheduleNotificationForSessionExpired() {
        let userSession = UserSessionFactory.shared
        let sessionID = userSession.sessionID
        // The token is read and the reminder added while the session is current, so the reminder carries the session
        // of its token, and the end of that session, which removes pending reminders, comes after it.
        userSession.performIfCurrent(sessionID) {
            let jwtCookie = sessionCookies()?.first { $0.name == "jwt" }
            guard let sessionID, let expiryDate = jwtCookie?.expiresDate else {
                return
            }
            let triggerComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: expiryDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: triggerComponents,
                                                        repeats: false)

            let content = UNMutableNotificationContent()
            content.title = String(localized: .sessionExpiredTitle)
            content.body = String(localized: .sessionExpiredBody)
            content.userInfo[PushNotificationUserInfoKeys.sessionID] = sessionID.uuidString

            let notification = UNNotificationRequest(identifier: LocalNotificationIdentifiers.sessionExpired,
                                                     content: content,
                                                     trigger: trigger)
            addNotificationRequest(notification)
        }
    }

    /// The stored cookies, which hold the token of the current session. Replaceable for tests.
    nonisolated(unsafe) static var sessionCookies: () -> [HTTPCookie]? = {
        URLSession.shared.configuration.httpCookieStorage?.cookies
    }

    /// Adds a local notification. Replaceable for tests.
    nonisolated(unsafe) static var addNotificationRequest: (UNNotificationRequest) -> Void = {
        UNUserNotificationCenter.current().add($0)
    }
}

public class PushNotificationActionIdentifiers {
    public static let reply = "reply"
    public static let markAsRead = "markAsRead"
    public static let saveMessage = "saveMessage"
    public static let muteChannel = "muteChannel"
    public static let openCourse = "openCourse"
    static let communication = "communication"
    static let announcement = "announcement"
    static let courseUpdate = "courseUpdate"
}

public class PushNotificationUserInfoKeys {
    static let target = "target"
    static let communicationInfo = "communicationInfo"
    static let sessionID = "sessionID"
    static let priority = "priority"
    static let isSilent = "isSilent"
    static let courseIcon = "courseIcon"
    static let courseUpdateInfo = "courseUpdateInfo"
}

public class LocalNotificationIdentifiers {
    public static let sessionExpired = "sessionExpiredNotification"
}
