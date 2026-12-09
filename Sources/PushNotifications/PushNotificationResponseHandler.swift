//
//  File.swift
//  
//
//  Created by Sven Andabaka on 12.03.23.
//

import Foundation

public class PushNotificationResponseHandler {

    public static func getConversationId(from userInfo: [AnyHashable: Any]) -> Int? {
        guard let infoData = userInfo[PushNotificationUserInfoKeys.communicationInfo] as? Data,
              let info = try? PushNotificationCommunicationInfo(with: infoData) else {
            return nil
        }
        return info.channelId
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
