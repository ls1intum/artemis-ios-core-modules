//
//  NotificationSettingsPreset.swift
//  ArtemisCore
//
//  Created by Anian Schleyer on 11.05.25.
//

import Foundation
import SharedModels

struct NotificationSettingsPreset: Codable {
    let identifier: NotificationSettingsPresetIdentifier
    let typeId: Int
    let presetMap: [CourseNotificationType: [NotificationChannel: Bool]]
}

enum NotificationSettingsPresetIdentifier: String, ConstantsEnum {
    case defaultUserCourseNotificationSettingPreset
    case allActivityUserCourseNotificationSettingPreset
    case ignoreUserCourseNotificationSettingPreset
    case custom
    case unknown

    var title: String {
        switch self {
        case .custom:
            String(localized: .settingsPresetCustom)
        case .defaultUserCourseNotificationSettingPreset:
            String(localized: .settingsPresetDefault)
        case .allActivityUserCourseNotificationSettingPreset:
            String(localized: .settingsPresetAllActivity)
        case .ignoreUserCourseNotificationSettingPreset:
            String(localized: .settingsPresetIgnoreAll)
        case .unknown:
            ""
        }
    }

    var description: String {
        switch self {
        case .custom:
            String(localized: .settingsPresetDescriptionCustom)
        case .defaultUserCourseNotificationSettingPreset:
            String(localized: .settingsPresetDescriptionDefault)
        case .allActivityUserCourseNotificationSettingPreset:
            String(localized: .settingsPresetDescriptionAllActivity)
        case .ignoreUserCourseNotificationSettingPreset:
            String(localized: .settingsPresetDescriptionIgnoreAll)
        case .unknown:
            ""
        }
    }
}
