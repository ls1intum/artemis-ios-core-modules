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

extension NotificationSettingsPreset {
    /// Leaves out the types that this version does not know. As keys of a dictionary, they would otherwise fail the decoding
    /// of the whole settings page.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        identifier = try container.decode(NotificationSettingsPresetIdentifier.self, forKey: .identifier)
        typeId = try container.decode(Int.self, forKey: .typeId)
        presetMap = try container.decode([String: [NotificationChannel: Bool]].self, forKey: .presetMap).reduce(into: [:]) { result, entry in
            if let type = CourseNotificationType(rawValue: entry.key) {
                result[type] = entry.value
            }
        }
    }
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
