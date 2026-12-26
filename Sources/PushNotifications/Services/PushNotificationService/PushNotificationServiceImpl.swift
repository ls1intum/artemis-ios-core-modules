//
//  File.swift
//
//
//  Created by Sven Andabaka on 16.02.23.
//

import Foundation
import APIClient
import SwiftyBeaver
import UserStore
import Common

final class PushNotificationServiceImpl: PushNotificationService {

    let client = APIClient()

    private let session: UserSession
    private let registrationQueue: PushRegistrationQueue
    private let sendRegisterRequest: @Sendable (RegisterRequest) async -> Result<(RegisterResponse, Int), APIClientError>

    init(session: UserSession = UserSessionFactory.shared,
         registrationQueue: PushRegistrationQueue = .shared,
         sendRegisterRequest: @escaping @Sendable (RegisterRequest) async -> Result<(RegisterResponse, Int), APIClientError> = {
             await APIClient().sendRequest($0)
         }) {
        self.session = session
        self.registrationQueue = registrationQueue
        self.sendRegisterRequest = sendRegisterRequest
    }

    struct UnregisterRequest: APIRequest {
        typealias Response = RawResponse

        var token: String
        var deviceType = "APNS"

        var method: HTTPMethod {
            return .delete
        }

        var resourceName: String {
            return "api/notification/push_notification/unregister"
        }
    }

    func unregister() async -> NetworkResponse {
        // A task already bound to a session, for example by a notification action, keeps that session.
        guard let sessionID = UserSession.sessionOfNewRequest(in: session)?.sessionID else {
            return .failure(error: APIClientError.sessionEnded)
        }
        return await registrationQueue.run(.unregister(sessionID: sessionID)) {
            await UserSession.withRequiredSession(sessionID) {
                await self.sendUnregister()
            }
        }
    }

    private func sendUnregister() async -> NetworkResponse {
        guard let notificationConfiguration = session.getCurrentNotificationDeviceConfiguration(),
              !notificationConfiguration.skippedNotifications else {
            return .success
        }
        guard let deviceToken = notificationConfiguration.apnsDeviceToken else { return .failure(error: APIClientError.wrongParameters)}
        let result = await client.sendRequest(UnregisterRequest(token: deviceToken))

        switch result {
        case .success:
            return .success
        case .failure(let error):
            switch error {
            case .httpURLResponseError(statusCode: .notFound, _):
                return .success
            default:
                return .failure(error: error)
            }
        }
    }

    struct RegisterResponse: Codable {
        let secretKey: String
        let algorithm: String
    }

    struct RegisterRequest: APIRequest {
        typealias Response = RegisterResponse

        var token: String
        var deviceType = "APNS"
        var apiType = 1
        var versionCode = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String

        var method: HTTPMethod {
            return .post
        }

        var resourceName: String {
            return "api/notification/push_notification/register"
        }
    }

    func register(deviceToken: String) async -> NetworkResponse {
        // A task already bound to a session, for example by a notification action, keeps that session.
        guard let sessionID = UserSession.sessionOfNewRequest(in: session)?.sessionID else {
            return .failure(error: APIClientError.sessionEnded)
        }
        return await registrationQueue.run(.register(deviceToken: deviceToken, sessionID: sessionID)) {
            let result = await UserSession.withRequiredSession(sessionID) {
                await self.sendRegisterRequest(RegisterRequest(token: deviceToken))
            }
            return self.store(result, of: deviceToken, for: sessionID)
        }
    }

    /// Keeps the key or the error of a registration, but only for the session that asked for it, never for one that
    /// began while the request was running. No session begins or ends between the check and the update, and observers
    /// learn of the update afterwards. Runs on the queue, so the keychain write keeps the order of the registrations
    /// and does not block the main actor.
    func store(_ result: Result<(RegisterResponse, Int), APIClientError>,
               of deviceToken: String,
               for sessionID: UUID) -> NetworkResponse {
        let stored = session.performIfCurrent(sessionID) { () -> NetworkResponse in
            switch result {
            case .success(let registration):
                session.saveNotificationDeviceConfiguration(token: deviceToken,
                                                            encryptionKey: registration.0.secretKey,
                                                            skippedNotifications: false)
                // An earlier attempt may have failed, or the setup screen may have stopped waiting for this one.
                session.notificationSetupError = nil
                return .success
            case .failure(let error):
                session.notificationSetupError = UserFacingError(error: error)
                return .failure(error: error)
            }
        }
        return stored ?? .failure(error: APIClientError.sessionEnded)
    }

    struct GetNotificationSettingsInfoRequest: APIRequest {
        typealias Response = NotificationSettingsInfo

        var method: HTTPMethod { .get }

        var resourceName: String {
            return "api/notification/courses/info"
        }
    }

    func getNotificationSettingsInfo() async -> DataState<NotificationSettingsInfo> {
        let result = await client.sendRequest(GetNotificationSettingsInfoRequest())

        switch result {
        case .success(let (response, _)):
            return .done(response: response)
        case .failure(let error):
            log.error("Could not load Notification Settings Info: \(error)")
            return .failure(error: UserFacingError(error: error))
        }
    }

    struct GetNotificationSettingsRequest: APIRequest {
        typealias Response = NotificationSettings

        var method: HTTPMethod { .get }

        let courseId: Int

        var resourceName: String {
            return "api/notification/courses/\(courseId)/settings"
        }
    }

    func getNotificationSettings(for courseId: Int) async -> DataState<NotificationSettings> {
        let result = await client.sendRequest(GetNotificationSettingsRequest(courseId: courseId))

        switch result {
        case .success(let (response, _)):
            return .done(response: response)
        case .failure(let error):
            log.error("Could not load Notification Settings: \(error)")
            return .failure(error: UserFacingError(error: error))
        }
    }

    struct UpdateNotificationSettingRequest: APIRequest {
        typealias Response = RawResponse

        var method: HTTPMethod { .put }

        let courseId: Int
        let notificationTypeChannels: [String: [NotificationChannel: Bool]]

        var resourceName: String {
            return "api/notification/courses/\(courseId)/setting-specification"
        }
    }

    func updateSetting(in courseId: Int, for typeNumber: String, setting: [NotificationChannel: Bool]) async -> NetworkResponse {
        let result = await client.sendRequest(UpdateNotificationSettingRequest(courseId: courseId, notificationTypeChannels: [typeNumber: setting]))

        switch result {
        case .success:
            return .success
        case .failure(let error):
            log.error("Could not update Notification Setting: \(error)")
            return .failure(error: UserFacingError(error: error))
        }
    }

    struct SelectNotificationSettingPresetRequest: APIRequest {
        typealias Response = RawResponse

        var method: HTTPMethod { .put }

        let courseId: Int
        let preset: Int

        func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(preset)
        }

        var resourceName: String {
            return "api/notification/courses/\(courseId)/setting-preset"
        }
    }

    func selectPreset(in courseId: Int, with preset: Int) async -> NetworkResponse {
        let result = await client.sendRequest(SelectNotificationSettingPresetRequest(courseId: courseId, preset: preset))

        switch result {
        case .success:
            return .success
        case .failure(let error):
            log.error("Could not update Notification Preset: \(error)")
            return .failure(error: UserFacingError(error: error))
        }
    }
}
