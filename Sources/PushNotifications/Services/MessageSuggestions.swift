import Foundation
import Intents
import SwiftyBeaver
import Common
import UserStore

/// The messages that Siri and the share sheet learn from, so that they can suggest the people and conversations the
/// user hears from. They belong to a login and are removed with it.
struct MessageSuggestions: Sendable {

    /// Where the messages are kept. Replaceable so that tests do not change what the system learned.
    struct Store: Sendable {
        var donate: @Sendable (INInteraction) async throws -> Void = { try await $0.donate() }
        var deleteGroup: @Sendable (String) async throws -> Void = { try await INInteraction.delete(with: $0) }
        var deleteAll: @Sendable () async throws -> Void = { try await INInteraction.deleteAll() }
    }

    private static let removals = SerialRemovals()

    private let store: Store
    private let session: UserSession

    init(store: Store = Store(), session: UserSession = UserSessionFactory.shared) {
        self.store = store
        self.session = session
    }

    /// Lets the system learn from the message of `intent`, which arrived in the login session `sessionID`.
    ///
    /// The extension that receives messages can outlive a logout, so the session is checked again afterwards.
    func donate(_ intent: INSendMessageIntent, sessionID: UUID?) async {
        guard let sessionID, isCurrent(sessionID) else {
            return
        }
        let interaction = INInteraction(intent: intent, response: nil)
        interaction.direction = .incoming
        interaction.groupIdentifier = sessionID.uuidString
        try? await store.donate(interaction)
        if !isCurrent(sessionID) {
            do {
                try await store.deleteGroup(sessionID.uuidString)
            } catch {
                session.setMayHaveEarlierSuggestions()
                log.error("Could not remove the message suggestion of an ended login: \(error)")
            }
        }
    }

    /// Whether the system may learn from messages of the login session `sessionID`. It may not while the suggestions of an
    /// earlier login remain, because their removal takes everything.
    private func isCurrent(_ sessionID: UUID) -> Bool {
        session.hasOnlyCurrentSuggestions && session.isStoredAsCurrent(sessionID)
    }

    /// Removes the suggestions of earlier logins now and whenever a login ends. Only the app calls this, once per launch,
    /// which also completes a removal that failed or that the end of the app interrupted.
    @MainActor
    func keepToCurrentLogin() -> Task<Void, Never> {
        session.addSessionEndHandler { _ in
            Task { await removeEarlier() }
        }
        return Task { await removeEarlier() }
    }

    /// The removals run one after the other. Otherwise the first to finish would let the system learn again, and the
    /// second would remove what it learned from the next login.
    func removeEarlier() async {
        await Self.removals.run { await removeEarlierNow() }
    }

    private func removeEarlierNow() async {
        guard !session.hasOnlyCurrentSuggestions else {
            return
        }
        let generation = session.suggestionsGeneration
        do {
            // Nothing is learned meanwhile, so this never takes a suggestion of the current login.
            try await store.deleteAll()
            session.saveHasOnlyCurrentSuggestions(since: generation)
        } catch {
            log.error("Could not remove the message suggestions of earlier logins: \(error)")
        }
    }
}

private actor SerialRemovals {
    private var last: Task<Void, Never>?

    func run(_ removal: @escaping @Sendable () async -> Void) async {
        let previous = last
        let task = Task {
            await previous?.value
            await removal()
        }
        last = task
        await task.value
    }
}
