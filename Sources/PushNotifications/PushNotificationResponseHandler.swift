//
//  File.swift
//  
//
//  Created by Sven Andabaka on 12.03.23.
//

import Common
import Foundation
import UserStore

public class PushNotificationResponseHandler {

    public static func getConversationId(from userInfo: [AnyHashable: Any]) -> Int? {
        guard let infoData = userInfo[PushNotificationUserInfoKeys.communicationInfo] as? Data,
              let info = try? PushNotificationCommunicationInfo(with: infoData) else {
            return nil
        }
        return info.channelId
    }

    /// Whether a notification belongs to the current login session. A tap or an action on a notification of an
    /// ended session would otherwise act as the next account. A notification of a version without login sessions
    /// carries no session and belongs to the current one, if there is one; logging out removes such notifications.
    /// A session that cannot be read, and a missing current session, never count as current.
    public static func belongsToCurrentSession(userInfo: [AnyHashable: Any]) -> Bool {
        guard let currentSessionID = UserSessionFactory.shared.sessionID else {
            return false
        }
        guard let value = userInfo[PushNotificationUserInfoKeys.sessionID] else {
            return true
        }
        guard let string = value as? String, let sessionID = UUID(uuidString: string) else {
            return false
        }
        return sessionID == currentSessionID
    }

    /// Whether a notification belongs to the login session that is stored as current. Unlike `belongsToCurrentSession`,
    /// this also notices a logout in the app while the notification extension prepares the notification.
    public static func belongsToStoredSession(userInfo: [AnyHashable: Any]) -> Bool {
        guard let value = userInfo[PushNotificationUserInfoKeys.sessionID] else {
            return true
        }
        guard let string = value as? String, let sessionID = UUID(uuidString: string) else {
            return false
        }
        return UserSessionFactory.shared.isStoredAsCurrent(sessionID)
    }

    public static func getTarget(userInfo: [AnyHashable: Any]) -> String? {
        return userInfo[PushNotificationUserInfoKeys.target] as? String
    }

    public static func getCommunicationInfo(userInfo: [AnyHashable: Any]) -> PushNotificationCommunicationInfo? {
        guard let infoData = userInfo[PushNotificationUserInfoKeys.communicationInfo] as? Data else {
            return nil
        }
        return try? PushNotificationCommunicationInfo(with: infoData)
    }

    /// What the notification of a course update is about, or `nil` for other notifications and those of older versions.
    public static func getCourseUpdateInfo(userInfo: [AnyHashable: Any]) -> PushNotificationCourseUpdateInfo? {
        guard let infoData = userInfo[PushNotificationUserInfoKeys.courseUpdateInfo] as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(PushNotificationCourseUpdateInfo.self, from: infoData)
    }

    /// The post an answer from a notification belongs to, or `nil` if it cannot be determined.
    ///
    /// Uses the root post id if the notification carries it. Notifications delivered by older versions lack it;
    /// for replies their target still names the root post as `focusPostId`. Top-level messages are their own root.
    public static func parentPostId(info: PushNotificationCommunicationInfo, userInfo: [AnyHashable: Any]) -> Int? {
        if let postId = info.postId {
            return postId > 0 ? postId : nil
        }
        guard info.isReply else {
            return info.messageId > 0 ? info.messageId : nil
        }
        guard let target = getTarget(userInfo: userInfo),
              let focusPostId = URLComponents(string: target)?.queryItems?.first(where: { $0.name == "focusPostId" })?.value,
              let postId = Int(focusPostId), postId > 0 else {
            return nil
        }
        return postId
    }
}
