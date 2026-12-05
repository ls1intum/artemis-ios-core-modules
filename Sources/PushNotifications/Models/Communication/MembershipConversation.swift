//
//  MembershipConversation.swift
//  ArtemisCore
//

import Foundation

/// The conversation a membership notification (added, removed, deleted) is about.
///
/// The payload carries no conversation type. The server sends `Group Chat` instead of a name for group chats
/// without a name, so that value (or no name at all) is read as a group chat and every other name as a channel.
enum MembershipConversation {
    case channel(name: String)
    case groupChat

    private static let unnamedGroupChat = "Group Chat"

    init(name: String?) {
        guard let name = name.nonBlank, name != Self.unnamedGroupChat else {
            self = .groupChat
            return
        }
        self = .channel(name: name)
    }
}

extension Optional where Wrapped == String {
    /// The trimmed value, or `nil` when it is missing or blank.
    var nonBlank: String? {
        guard let trimmed = self?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
