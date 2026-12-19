import Foundation
@testable import UserStore

/// Package tests have no keychain access, so the keychain items are kept in memory.
class InMemoryKeychainHelper: KeychainHelper, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: Data] = [:]

    override func save(_ data: Data, service: String, account: String) {
        lock.withLock { items[service + "|" + account] = data }
    }

    override func read(service: String, account: String) -> Data? {
        lock.withLock { items[service + "|" + account] }
    }

    override func delete(service: String, account: String) {
        lock.withLock { items[service + "|" + account] = nil }
    }
}
