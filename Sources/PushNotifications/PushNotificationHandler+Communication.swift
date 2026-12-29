//
//  PushNotificationHandler+Communication.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 12.12.24.
//

import Common
import CryptoKit
import DesignLibrary
import Foundation
import Intents
import SwiftUI
import UserNotifications
import UserStore

public extension PushNotificationHandler {
    /// Prepares an intent for showing a communication notification
    /// Use this to update the `UNNotificationContent` in the NotificationExtension
    static func getCommunicationIntent(for content: UNMutableNotificationContent?) async -> INSendMessageIntent? {
        guard let content,
              let infoData = content.userInfo[PushNotificationUserInfoKeys.communicationInfo] as? Data,
              let info = try? PushNotificationCommunicationInfo(with: infoData) else {
            return nil
        }

        let intent = await createIntent(info: info)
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

    static func createIntent(info: PushNotificationCommunicationInfo) async -> INSendMessageIntent {
        let senderImage = try? await getUserImage(for: info.author, with: "\(info.userId)", from: info.profilePicUrl)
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

    private static func getUserImage(for user: String,
                                     with id: String,
                                     from urlString: String?) async throws -> INImage? {
        let baseUrl = UserSessionFactory.shared.institution?.baseURL?.appending(path: "api/core/files")
        guard let urlString, let url = baseUrl?.appending(path: urlString) else {
            // Default profile picture fallback
            let imageData = await MainActor.run {
                let pictureView = ProfilePictureInitialsView(name: user, userId: id, size: 100)
                return ImageRenderer(content: pictureView).uiImage?.pngData()
            }
            if let imageData {
                return INImage(imageData: imageData)
            }
            return nil
        }

        var request = URLRequest(url: url, timeoutInterval: 15)
        let session = URLSession(configuration: URLSession.shared.configuration,
                                 delegate: URLImageCacheDelegate(),
                                 delegateQueue: URLSession.shared.delegateQueue)
        if let token = UserSessionFactory.shared.getToken() {
            let properties: [HTTPCookiePropertyKey: Any] = [
                .name: "jwt",
                .value: token,
                .secure: true,
                .domain: UserSessionFactory.shared.institution?.baseURL?.host() ?? "",
                .path: "/",
                .version: 0
            ]
            if let cookie = HTTPCookie(properties: properties) {
                request.allHTTPHeaderFields = HTTPCookie.requestHeaderFields(with: [cookie])
            }
        }

        let (data, _) = try await session.data(for: request)

        return INImage(imageData: data)
    }
}

// MARK: Custom Cache
// https://stackoverflow.com/a/46158561
private extension CachedURLResponse {
    func response(withExpirationDuration duration: Int) -> CachedURLResponse {
        var cachedResponse = self
        if let httpResponse = cachedResponse.response as? HTTPURLResponse,
           var headers = httpResponse.allHeaderFields as? [String: String],
           let url = httpResponse.url {
            if httpResponse.statusCode == 401 {
                return cachedResponse
            }

            headers["Cache-Control"] = "max-age=\(duration)"
            headers.removeValue(forKey: "Expires")
            headers.removeValue(forKey: "s-maxage")

            if let newResponse = HTTPURLResponse(url: url,
                                                 statusCode: httpResponse.statusCode,
                                                 httpVersion: "HTTP/1.1",
                                                 headerFields: headers) {
                cachedResponse = CachedURLResponse(response: newResponse,
                                                   data: cachedResponse.data,
                                                   userInfo: headers,
                                                   storagePolicy: cachedResponse.storagePolicy)
            }
        }
        return cachedResponse
    }
}

private final class URLImageCacheDelegate: NSObject, URLSessionDataDelegate {
    func urlSession(_ session: URLSession,
                    dataTask: URLSessionDataTask,
                    willCacheResponse proposedResponse: CachedURLResponse,
                    completionHandler: @escaping (CachedURLResponse?) -> Void) {
        // Store images for 24 hours in cache
        let newResponse = proposedResponse.response(withExpirationDuration: 60 * 60 * 24)
        completionHandler(newResponse)
    }
}
