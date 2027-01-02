//
//  NotificationSettings.swift
//
//
//  Created by Anian Schleyer on 03.05.23.
//

import Foundation
import SharedModels

public struct NotificationSettingsInfo: Codable, Sendable {
    let notificationTypes: [String: CourseNotificationType]
    let channels: [NotificationChannel]
    let presets: [NotificationSettingsPreset]
}

public struct NotificationSettings: Codable, Sendable {
    var selectedPreset: Int
    var notificationTypeChannels: [String: [NotificationChannel: Bool]]
}

public enum NotificationChannel: String, CodingKeyRepresentable, ConstantsEnum, Sendable {
    case web = "WEBAPP"
    case push = "PUSH"
    case email = "EMAIL"
    case unknown
}

extension CourseNotificationType {
    var settingsTitle: String {
        switch self {
        case .addedToChannelNotification:
            String(localized: .addChannelSettingsName)
        case .channelDeletedNotification:
            String(localized: .deleteChannelSettingsName)
        case .newAnnouncementNotification:
            String(localized: .newAnnouncementSettingsName)
        case .newAnswerNotification:
            String(localized: .newReplySettingsName)
        case .newMentionNotification:
            String(localized: .newMentionSettingsName)
        case .newPostNotification:
            String(localized: .newMessageSettingsName)
        case .removedFromChannelNotification:
            String(localized: .removeChannelSettingsName)
        case .attachmentChangedNotification:
            String(localized: .attachmentChangedSettingsName)
        case .deregisteredFromTutorialGroupNotification:
            String(localized: .tutorialDeregisteredSettingsName)
        case .duplicateTestCaseNotification:
            String(localized: .duplicateTestSettingsName)
        case .exerciseAssessedNotification:
            String(localized: .exerciseAssessedSettingsName)
        case .exerciseOpenForPracticeNotification:
            String(localized: .exerciseOpenForPracticeSettingsName)
        case .exerciseUpdatedNotification:
            String(localized: .exerciseUpdatedSettingsName)
        case .newCpcPlagiarismCaseNotification:
            String(localized: .newSimilaritySettingsName)
        case .newExerciseNotification:
            String(localized: .exerciseReleasedSettingsName)
        case .newManualFeedbackRequestNotification:
            String(localized: .feedbackRequestSettingsName)
        case .newPlagiarismCaseNotification:
            String(localized: .newPlagiarismSettingsName)
        case .plagiarismCaseVerdictNotification:
            String(localized: .plagiarismVerdictSettingsName)
        case .programmingBuildRunUpdateNotification:
            String(localized: .buildUpdateSettingsName)
        case .programmingTestCasesChangedNotification:
            String(localized: .testCaseChangedSettingsName)
        case .quizExerciseStartedNotification:
            String(localized: .quizStartedSettingsName)
        case .registeredToTutorialGroupNotification:
            String(localized: .tutorialRegisteredSettingsName)
        case .tutorialGroupAssignedNotification:
            String(localized: .tutorialAssignedSettingsName)
        case .tutorialGroupDeletedNotification:
            String(localized: .tutorialDeletedSettingsName)
        case .tutorialGroupSessionCancelledNotification:
            String(localized: .tutorialSessionCancelledSettingsName)
        case .tutorialGroupSessionReactivatedNotification:
            String(localized: .tutorialSessionReactivatedSettingsName)
        case .tutorialGroupUnassignedNotification:
            String(localized: .tutorialUnassignedSettingsName)
        case .irisResponseNotification:
            "Iris"
        // The following types are not displayed in Settings (e.g. not available for push)
        case .unknown, .irisResponseNeedsReviewNotification, .atlasCompetencyUpdateNotification:
            ""
        }
    }

    var settingsSubtitle: String? {
        switch self {
        case .addedToChannelNotification:
            String(localized: .addChannelSettingsSubtitle)
        case .channelDeletedNotification:
            String(localized: .deleteChannelSettingsSubtitle)
        case .newAnswerNotification:
            String(localized: .newReplySettingsSubtitle)
        case .newMentionNotification:
            String(localized: .newMentionSettingsSubtitle)
        case .newPostNotification:
            String(localized: .newMessageSettingsSubtitle)
        case .removedFromChannelNotification:
            String(localized: .removeChannelSettingsSubtitle)
        case .attachmentChangedNotification:
            String(localized: .attachmentChangedSettingsSubtitle)
        case .deregisteredFromTutorialGroupNotification:
            String(localized: .tutorialDeregisteredSettingsSubtitle)
        case .duplicateTestCaseNotification:
            String(localized: .duplicateTestSettingsSubtitle)
        case .newExerciseNotification:
            String(localized: .exerciseReleasedSettingsSubtitle)
        case .newManualFeedbackRequestNotification:
            String(localized: .feedbackRequestSettingsSubtitle)
        case .registeredToTutorialGroupNotification:
            String(localized: .tutorialRegisteredSettingsSubtitle)
        case .tutorialGroupAssignedNotification:
            String(localized: .tutorialAssignedSettingsSubtitle)
        case .tutorialGroupUnassignedNotification:
            String(localized: .tutorialUnassignedSettingsSubtitle)
        default:
            nil
        }
    }
}
