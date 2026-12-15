import Foundation
import UserStore

public struct Message: BaseMessage, Sendable {
    public var id: Int64
    public var author: ConversationUser?
    public var creationDate: Date?
    public var updatedDate: Date?
    public var content: String?
    public var tokenizedContent: String?
    public var authorRole: UserRole?

    public var title: String?
    public var visibleForStudents: Bool?
    public var reactions: [Reaction]?
    public var answers: [AnswerMessage]?
    public var tags: [String]?
    public var exercise: Exercise?
    public var lecture: Lecture?
    public var course: Course?
    public var courseWideContext: CourseWideContext?
    public var conversation: Conversation?
    public var displayPriority: DisplayPriority?
//    var plagiarismCase: PlagiarismCase?
    public var resolved: Bool?
    public var answerCount: Int?
    public var voteCount: Int?
    public var isSaved: Bool?
    public var hasForwardedMessages: Bool?
}

public extension Message {
    init(id: Int64) {
        self.id = id
    }
}

// MARK: Equatable & Hashable

extension Message: Equatable, Hashable {
    public static func == (lhs: Message, rhs: Message) -> Bool {
        lhs.id == rhs.id &&
        lhs.answers?.count ?? 0 == rhs.answers?.count ?? 0 &&
        lhs.reactions?.count ?? 0 == rhs.reactions?.count ?? 0
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
