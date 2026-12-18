import Foundation
import SharedModels

/// How much a push matters to its recipient, ranked the same way as in the Android app so that one notification is
/// equally prominent on both platforms.
enum NotificationPriorityClass: CaseIterable, Sendable {
    case announcement
    case directMessage
    case mention
    case chat
    case other

    /// Fed to `UNNotificationContent.relevanceScore`, which iOS uses to order notifications within a summary and stack.
    var relevanceScore: Double {
        switch self {
        case .announcement: 1.0
        case .directMessage: 0.8
        case .mention: 0.6
        case .chat: 0.4
        case .other: 0.2
        }
    }
}

extension CoursePushNotification {
    /// Switches over every case without a default, so a new notification type fails to compile until it is ranked.
    var priorityClass: NotificationPriorityClass {
        switch self {
        case .newAnnouncement:
            .announcement
        case .newPost(let post):
            // An unknown conversation type is treated as a channel, the common and less urgent case.
            switch post.channelType.flatMap(ConversationType.init(rawValue:)) {
            case .oneToOneChat, .groupChat: .directMessage
            case .channel, .unknown, nil: .chat
            }
        case .newMention:
            .mention
        case .newAnswer:
            .chat
        case .addedToChannel, .removedFromChannel, .channelDeleted,
             .attachmentChanged, .deregisteredFromTutorial, .duplicateTestCase, .exerciseAssessed,
             .exerciseOpenForPractice, .exerciseUpdated, .newCpcPlagiarismCase, .newExercise,
             .newManualFeedbackRequest, .newPlagiarismCase, .plagiarismCaseVerdict, .programmingBuildRunUpdate,
             .programmingTestCasesChanged, .quizStarted, .registeredToTutorial, .tutorialAssigned,
             .tutorialDeleted, .tutorialUnassigned, .irisResponse, .irisNeedsReview, .atlasCompetencyUpdate,
             .unknown:
            .other
        }
    }
}
