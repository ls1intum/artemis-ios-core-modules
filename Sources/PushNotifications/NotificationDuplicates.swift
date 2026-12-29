import Foundation
import os
import UserNotifications

/// Shows a message once although the server pushes it twice, as it does for an announcement that mentions the user.
///
/// iOS does not let an app drop a push, so the later notification takes the place of the earlier one, without a sound.
/// Both pushes arrive at almost the same time. The earlier one may thus still be prepared when the later one looks for
/// it, which is why the messages this process has seen are remembered until their notification is delivered.
public final class NotificationDuplicates: Sendable {

    public static let shared = NotificationDuplicates()

    /// The notification to show and the delivered ones it takes the place of.
    public struct Merged {
        public let content: UNMutableNotificationContent
        public let replacedIdentifiers: Set<String>
    }

    private struct Message: Hashable {
        let sessionID: String?
        /// Posts and answers are numbered on their own.
        let isReply: Bool
        let messageId: Int

        init?(_ content: UNNotificationContent) {
            guard let info = PushNotificationResponseHandler.getCommunicationInfo(userInfo: content.userInfo),
                  info.messageId > 0 else {
                return nil
            }
            sessionID = content.userInfo[PushNotificationUserInfoKeys.sessionID] as? String
            isReply = info.isReply
            messageId = info.messageId
        }
    }

    private struct Seen {
        let message: Message
        let identifier: String
        var isDelivered = false
        var hasAlerted = false
    }

    /// The two pushes of a message follow each other closely, so only the latest messages matter.
    private static let maximumSeen = 50

    private let seen = OSAllocatedUnfairLock<[Seen]>(initialState: [])
    private let maximumWait: Duration
    private let pollInterval: Duration

    init(maximumWait: Duration = .seconds(10), pollInterval: Duration = .milliseconds(200)) {
        self.maximumWait = maximumWait
        self.pollInterval = pollInterval
    }

    /// Merges `content`, about to be shown as `identifier`, with the notification of the same message that `delivered`
    /// lists. The one of the higher priority class is shown. The caller removes the replaced notifications.
    ///
    /// Call this again right before the delivery if the preparation in between takes time, because the notification of
    /// the same message may have stopped waiting and appeared meanwhile.
    /// - Parameter waits: Whether to wait for a notification of the same message that is still prepared.
    public func merge(_ content: UNMutableNotificationContent,
                      identifier: String,
                      waits: Bool = true,
                      delivered: () async -> [UNNotificationRequest]) async -> Merged {
        guard let message = Message(content) else {
            return Merged(content: content, replacedIdentifiers: [])
        }
        let isAwaited = remember(message, identifier: identifier) && waits
        let earlier = await requests(of: message, except: identifier, isAwaited: isAwaited, delivered: delivered)
        // The user may have cleared the earlier notification, which alerted nevertheless.
        let hasAlerted = earlier.contains { !Self.isSilent($0.content) } || hasAlerted(message, except: identifier)
        guard !earlier.isEmpty || hasAlerted else {
            return Merged(content: content, replacedIdentifiers: [])
        }

        let highest = earlier.map(\.content).max { Self.priority(of: $0) < Self.priority(of: $1) }
        var merged = content
        if let highest, Self.priority(of: highest) > Self.priority(of: content) {
            merged = Self.copyWithoutAttachments(of: highest)
        }
        // One of them alerts the user, and only once.
        if hasAlerted {
            Self.silence(merged)
        } else {
            merged.sound = .default
            merged.interruptionLevel = .active
            merged.userInfo[PushNotificationUserInfoKeys.isSilent] = nil
        }
        return Merged(content: merged, replacedIdentifiers: Set(earlier.map(\.identifier)))
    }

    /// Returns `content` as it has to be delivered as `identifier`, now. It is silent if another notification of the same
    /// message alerted since the last merge. A later one neither waits for this one nor alerts again.
    public func deliver(_ content: UNNotificationContent, identifier: String) -> UNNotificationContent {
        guard let message = Message(content) else {
            return content
        }
        // The time may have run out before the first merge.
        _ = remember(message, identifier: identifier)
        let isSilent = Self.isSilent(content)
        let mustBeSilent = seen.withLock { seen in
            let hasAlerted = seen.contains { $0.message == message && $0.identifier != identifier && $0.hasAlerted }
            for index in seen.indices where seen[index].message == message && seen[index].identifier == identifier {
                seen[index].isDelivered = true
                seen[index].hasAlerted = !isSilent && !hasAlerted
            }
            return hasAlerted
        }
        guard mustBeSilent, !isSilent, let silent = content.mutableCopy() as? UNMutableNotificationContent else {
            return content
        }
        Self.silence(silent)
        return silent
    }

    private static func silence(_ content: UNMutableNotificationContent) {
        content.sound = nil
        content.interruptionLevel = .passive
        content.userInfo[PushNotificationUserInfoKeys.isSilent] = true
    }

    private func hasAlerted(_ message: Message, except identifier: String) -> Bool {
        seen.withLock { seen in
            seen.contains { $0.message == message && $0.identifier != identifier && $0.hasAlerted }
        }
    }

    /// Returns whether another notification of `message` was seen before and is still prepared.
    private func remember(_ message: Message, identifier: String) -> Bool {
        seen.withLock { seen in
            let isPrepared = seen.contains { $0.message == message && $0.identifier != identifier && !$0.isDelivered }
            if !seen.contains(where: { $0.message == message && $0.identifier == identifier }) {
                seen.append(Seen(message: message, identifier: identifier))
            }
            seen.removeFirst(max(0, seen.count - Self.maximumSeen))
            return isPrepared
        }
    }

    private func requests(of message: Message,
                          except identifier: String,
                          isAwaited: Bool,
                          delivered: () async -> [UNNotificationRequest]) async -> [UNNotificationRequest] {
        let end = ContinuousClock.now + maximumWait
        while true {
            let found = await delivered().filter { $0.identifier != identifier && Message($0.content) == message }
            // The user may have opened or cleared the earlier notification, so the wait has an end.
            guard found.isEmpty, isAwaited, ContinuousClock.now < end, !Task.isCancelled else {
                return found
            }
            do {
                try await Task.sleep(for: pollInterval)
            } catch {
                return found
            }
        }
    }

    private static func isSilent(_ content: UNNotificationContent) -> Bool {
        content.userInfo[PushNotificationUserInfoKeys.isSilent] as? Bool ?? false
    }

    /// A notification of an older version has no priority and gives way to the new one.
    private static func priority(of content: UNNotificationContent) -> Double {
        content.userInfo[PushNotificationUserInfoKeys.priority] as? Double ?? 0
    }

    /// The attachments of a delivered notification belong to the system and cannot be added to another one.
    private static func copyWithoutAttachments(of content: UNNotificationContent) -> UNMutableNotificationContent {
        let copy = UNMutableNotificationContent()
        copy.title = content.title
        copy.subtitle = content.subtitle
        copy.body = content.body
        copy.userInfo = content.userInfo
        copy.threadIdentifier = content.threadIdentifier
        copy.categoryIdentifier = content.categoryIdentifier
        copy.relevanceScore = content.relevanceScore
        return copy
    }
}
