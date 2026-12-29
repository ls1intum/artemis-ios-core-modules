import Intents
import os
import XCTest
@testable import PushNotifications
@testable import UserStore

/// Siri and the share sheet suggested people from the messages of an account that had logged out. The suggestions of
/// a login must go with it, also when the notification extension outlives the logout.
final class MessageSuggestionsTests: XCTestCase {

    private struct Failure: Error {}

    private struct Recorded {
        var donatedGroups: [String?] = []
        var deletedGroups: [String] = []
        var deleteAllCalls = 0
    }

    private var originalKeychain: KeychainHelper!
    private let recorded = OSAllocatedUnfairLock(initialState: Recorded())
    private let intent = INSendMessageIntent(recipients: nil, outgoingMessageType: .outgoingMessageText, content: "Lorem ipsum",
                                             speakableGroupName: nil, conversationIdentifier: "2", serviceName: nil, sender: nil,
                                             attachments: nil)

    override func setUp() {
        super.setUp()
        originalKeychain = KeychainHelper.shared
        KeychainHelper.shared = InMemoryKeychainHelper()
    }

    override func tearDown() {
        KeychainHelper.shared = originalKeychain
        super.tearDown()
    }

    private func suggestions(session: UserSession,
                             whileDonating: @escaping @Sendable () -> Void = {},
                             deleteGroup: @escaping @Sendable () throws -> Void = {},
                             deleteAll: @escaping @Sendable () async throws -> Void = {}) -> MessageSuggestions {
        let recorded = recorded
        let store = MessageSuggestions.Store(
            donate: { interaction in
                let group = interaction.groupIdentifier
                recorded.withLock { $0.donatedGroups.append(group) }
                whileDonating()
            },
            deleteGroup: { group in
                recorded.withLock { $0.deletedGroups.append(group) }
                try deleteGroup()
            },
            deleteAll: {
                recorded.withLock { $0.deleteAllCalls += 1 }
                try await deleteAll()
            })
        return MessageSuggestions(store: store, session: session)
    }

    /// The app with a login, and the extension that started during that login.
    private func login() throws -> (app: UserSession, notificationExtension: UserSession, sessionID: UUID) {
        let app = UserSession(readOnly: false)
        app.setUserLoggedIn(isLoggedIn: true)
        return (app, UserSession(readOnly: true), try XCTUnwrap(app.sessionID))
    }

    // MARK: - Login session

    func testMessageBelongsToTheGroupOfItsLogin() async throws {
        let (app, notificationExtension, sessionID) = try login()
        app.saveHasOnlyCurrentSuggestions(since: app.suggestionsGeneration)

        await suggestions(session: notificationExtension).donate(intent, sessionID: sessionID)

        XCTAssertEqual(recorded.withLock(\.donatedGroups), [sessionID.uuidString])
        XCTAssertTrue(recorded.withLock(\.deletedGroups).isEmpty)
    }

    func testExtensionThatOutlivesTheLogoutLearnsNothing() async throws {
        let (app, notificationExtension, sessionID) = try login()
        app.saveHasOnlyCurrentSuggestions(since: app.suggestionsGeneration)

        app.setUserLoggedIn(isLoggedIn: false)
        await suggestions(session: notificationExtension).donate(intent, sessionID: sessionID)
        app.setUserLoggedIn(isLoggedIn: true)
        await suggestions(session: notificationExtension).donate(intent, sessionID: sessionID)

        XCTAssertTrue(recorded.withLock(\.donatedGroups).isEmpty)
    }

    func testMessageIsRemovedIfTheLoginEndsMeanwhile() async throws {
        let (app, notificationExtension, sessionID) = try login()
        app.saveHasOnlyCurrentSuggestions(since: app.suggestionsGeneration)

        await suggestions(session: notificationExtension, whileDonating: { app.setUserLoggedIn(isLoggedIn: false) })
            .donate(intent, sessionID: sessionID)

        XCTAssertEqual(recorded.withLock(\.deletedGroups), [sessionID.uuidString])
    }

    // MARK: - Removal

    func testNothingIsLearnedUntilTheSuggestionsOfEarlierLoginsAreRemoved() async throws {
        let (app, notificationExtension, sessionID) = try login()

        await suggestions(session: notificationExtension).donate(intent, sessionID: sessionID)
        await suggestions(session: app, deleteAll: { throw Failure() }).removeEarlier()
        await suggestions(session: notificationExtension).donate(intent, sessionID: sessionID)
        XCTAssertTrue(recorded.withLock(\.donatedGroups).isEmpty)

        await suggestions(session: app).removeEarlier()
        await suggestions(session: notificationExtension).donate(intent, sessionID: sessionID)
        await suggestions(session: app).removeEarlier()

        XCTAssertEqual(recorded.withLock(\.donatedGroups).count, 1)
        XCTAssertEqual(recorded.withLock(\.deleteAllCalls), 2)
    }

    @MainActor
    func testSuggestionsAreRemovedWhenTheLoginEnds() async throws {
        let (app, _, _) = try login()
        let removed = expectation(description: "removed at launch and at the end of the login")
        removed.expectedFulfillmentCount = 2

        await suggestions(session: app, deleteAll: { removed.fulfill() }).keepToCurrentLogin().value
        XCTAssertTrue(app.hasOnlyCurrentSuggestions)
        app.setUserLoggedIn(isLoggedIn: false)

        await fulfillment(of: [removed], timeout: 10)
    }

    /// The first removal let the next login learn while the second one was about to remove everything.
    func testOverlappingRemovalsRemoveOnce() async throws {
        let (app, _, _) = try login()
        let slow = suggestions(session: app, deleteAll: { try await Task.sleep(for: .milliseconds(200)) })

        async let first: Void = slow.removeEarlier()
        async let second: Void = slow.removeEarlier()
        _ = await (first, second)

        XCTAssertEqual(recorded.withLock(\.deleteAllCalls), 1)
        XCTAssertTrue(app.hasOnlyCurrentSuggestions)
    }

    func testLateSuggestionThatCannotBeRemovedIsRemovedAtTheNextLaunch() async throws {
        let (app, notificationExtension, sessionID) = try login()
        app.saveHasOnlyCurrentSuggestions(since: app.suggestionsGeneration)
        let late = suggestions(session: notificationExtension, whileDonating: {
            // The app removes the suggestions of the login before this one is stored.
            app.setUserLoggedIn(isLoggedIn: false)
            app.saveHasOnlyCurrentSuggestions(since: app.suggestionsGeneration)
        }, deleteGroup: { throw Failure() })

        await late.donate(intent, sessionID: sessionID)

        XCTAssertFalse(app.hasOnlyCurrentSuggestions)
    }

    func testSuggestionThatRemainsWhileTheOthersAreRemovedIsRemovedAtTheNextLaunch() async throws {
        let (app, notificationExtension, _) = try login()

        await suggestions(session: app, deleteAll: { notificationExtension.setMayHaveEarlierSuggestions() }).removeEarlier()
        XCTAssertFalse(app.hasOnlyCurrentSuggestions)

        await suggestions(session: app).removeEarlier()
        XCTAssertTrue(app.hasOnlyCurrentSuggestions)
    }

    func testRemovalThatDidNotHappenIsDoneAtTheNextLaunch() async throws {
        let (app, _, _) = try login()
        await suggestions(session: app).removeEarlier()

        // The app is ended right after the logout, and the next account logs in.
        app.setUserLoggedIn(isLoggedIn: false)
        let nextLaunch = UserSession(readOnly: false)
        nextLaunch.setUserLoggedIn(isLoggedIn: true)
        await suggestions(session: nextLaunch).removeEarlier()

        XCTAssertEqual(recorded.withLock(\.deleteAllCalls), 2)
    }
}
