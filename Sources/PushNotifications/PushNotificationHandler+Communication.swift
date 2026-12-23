//
//  PushNotificationHandler+Communication.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 12.12.24.
//

import DesignLibrary
import Foundation
import Intents
import SwiftUI
import UserNotifications

public extension PushNotificationHandler {
    /// Prepares an intent for showing a communication notification
    /// Use this to update the `UNNotificationContent` in the NotificationExtension
    static func getCommunicationIntent(for content: UNMutableNotificationContent?) async -> INSendMessageIntent? {
        guard let content,
              let infoData = content.userInfo[PushNotificationUserInfoKeys.communicationInfo] as? Data,
              let info = try? PushNotificationCommunicationInfo(with: infoData) else {
            return nil
        }

        let sessionID = (content.userInfo[PushNotificationUserInfoKeys.sessionID] as? String).flatMap(UUID.init(uuidString:))
        let intent = await createIntent(info: info, loader: NotificationFileLoader(sessionID: sessionID))
        let interaction = INInteraction(intent: intent, response: nil)
        interaction.direction = .incoming
        try? await interaction.donate()

        // Will be read out by Siri, subtitle shown on Apple Watch in Notification Center
        content.title = info.author
        content.subtitle = info.groupName ?? info.course
        content.body = info.messageContent

        content.threadIdentifier = info.threadIdentifier

        return intent
    }

    internal static func createIntent(info: PushNotificationCommunicationInfo, loader: NotificationFileLoader) async -> INSendMessageIntent {
        let senderImage = await userImage(for: info, loader: loader)
        let sender = INPerson(personHandle: .init(value: "\(info.userId)", type: .unknown),
                              nameComponents: try? .init(info.author),
                              displayName: info.author,
                              image: senderImage,
                              contactIdentifier: "\(info.userId)",
                              customIdentifier: "\(info.userId)")

        guard let groupName = info.groupName else {
            // Without recipients and a group name iOS shows a direct message of its sender. It adds the user itself.
            return sendMessageIntent(info: info, sender: sender, recipients: nil, groupName: nil)
        }

        // iOS shows the picture of a group only if the group has at least two recipients.
        let user = INPerson(personHandle: .init(value: nil, type: .unknown),
                            nameComponents: nil,
                            displayName: nil,
                            image: nil,
                            contactIdentifier: nil,
                            customIdentifier: nil,
                            isMe: true,
                            suggestionType: .none)
        let intent = sendMessageIntent(info: info, sender: sender, recipients: [sender, user], groupName: .init(spokenPhrase: groupName))
        let groupImage = await conversationSymbol(for: info.kind).map(INImage.init(imageData:)) ?? senderImage
        intent.setImage(groupImage, forParameterNamed: \.speakableGroupName)
        return intent
    }

    private static func sendMessageIntent(info: PushNotificationCommunicationInfo,
                                          sender: INPerson,
                                          recipients: [INPerson]?,
                                          groupName: INSpeakableString?) -> INSendMessageIntent {
        INSendMessageIntent(recipients: recipients,
                            outgoingMessageType: .outgoingMessageText,
                            content: info.messageContent,
                            speakableGroupName: groupName,
                            conversationIdentifier: "\(info.channelId)",
                            serviceName: nil,
                            sender: sender,
                            attachments: nil)
    }

    /// The symbol of a conversation, which tells an announcement, a channel and a group chat apart at a glance.
    /// `nil` if the push does not say what the conversation is.
    @MainActor
    private static func conversationSymbol(for kind: PushNotificationConversationKind?) -> Data? {
        guard let systemImage = kind?.systemImage else {
            return nil
        }
        let symbol = ConversationSymbolView(systemImage: systemImage, size: 100)
        return ImageRenderer(content: symbol).uiImage?.pngData()
    }

    /// The profile picture of the author of a message, or a picture of the initials if there is none.
    private static func userImage(for info: PushNotificationCommunicationInfo, loader: NotificationFileLoader) async -> INImage? {
        if let path = info.profilePicUrl,
           let file = await loader.picture(path),
           let picture = await NotificationPicture.image(in: file.url, maximumLength: NotificationPicture.maximumIconLength),
           let data = NotificationPicture.pngData(of: picture) {
            return INImage(imageData: data)
        }
        let initials = await MainActor.run {
            let pictureView = ProfilePictureInitialsView(name: info.author, userId: "\(info.userId)", size: 100)
            return ImageRenderer(content: pictureView).uiImage?.pngData()
        }
        return initials.map(INImage.init(imageData:))
    }
}
