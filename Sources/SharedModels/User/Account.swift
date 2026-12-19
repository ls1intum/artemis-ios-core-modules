import Common
import UserStore
import Foundation

public struct Account: Codable, Sendable {
    public let id: Int64
    public let login: String
    public let name: String
    public let firstName: String
    public let lastName: String?
    private let imageUrl: String?
    public let email: String
    public let langKey: String
    public let authorities: [Authority]?
    public let courseRoles: [CourseAccessRightsDTO]?
    public let lastNotificationRead: Date?
    public let visibleRegistrationNumber: String?
    public let createdDate: Date?
    public let selectedLLMUsage: AiSelectionDecision?
    public let selectedLLMUsageTimestamp: Date?

    public static func roles(in courseId: Int) -> [CourseAccessRightsDTO] {
        guard UserSessionFactory.shared.isLoggedIn,
              let user = UserSessionFactory.shared.user,
              let roles = user.courseRoles else {
            return []
        }
        return roles.filter { $0.courseId == courseId }
    }

    public static func hasAnyAuthorityDirect(authority: Authority) -> Bool {
        guard UserSessionFactory.shared.isLoggedIn,
              let user = UserSessionFactory.shared.user,
              let userAuthorities = user.authorities else {
            return false
        }

        return userAuthorities.contains(authority)
    }

    public var imagePath: URL? {
        guard let imageUrl else { return nil }
        return UserSessionFactory.shared.institution?.baseURL?
            .appending(path: "api/core/files")
            .appending(path: imageUrl)
    }
}

public extension Account {
    static let mock = Account(
        id: 1,
        login: "chloe_mitchell",
        name: "Chloe Mitchell",
        firstName: "Chloe",
        lastName: "Mitchell",
        imageUrl: nil,
        email: "chloe_mitchell@gmail.com",
        langKey: "en",
        authorities: [.user],
        courseRoles: [],
        lastNotificationRead: .yesterday,
        visibleRegistrationNumber: "04242424",
        createdDate: .distantPast,
        selectedLLMUsage: .cloudAI,
        selectedLLMUsageTimestamp: .distantPast
    )
}

public typealias User = Account

/// The user's AI usage consent. Mirrors the server `AiSelectionDecision`.
public enum AiSelectionDecision: String, Codable, Sendable {
    case noAI = "NO_AI"
    case localAI = "LOCAL_AI"
    case cloudAI = "CLOUD_AI"

    /// `true` if Iris/AI features may run for this choice (not opted out).
    public var isAIEnabled: Bool {
        self == .cloudAI || self == .localAI
    }
}

public enum Authority: String, RawRepresentable, Codable, Sendable {
    case admin = "ROLE_ADMIN"
    case superAdmin = "ROLE_SUPER_ADMIN"
    case instructor = "ROLE_INSTRUCTOR"
    case editor = "ROLE_EDITOR"
    case teachingAssistent = "ROLE_TA"
    case user = "ROLE_USER"
}

public extension UserSession {
    var user: User? {
        get {
            guard isLoggedIn,
                  let userData = UserDefaults.standard.object(forKey: UserSession.cachedAccountKey) as? Data else { return nil }
            return try? JSONDecoder().decode(Account.self, from: userData)
        }
        set(newValue) {
            if let encoded = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(encoded, forKey: UserSession.cachedAccountKey)
            }
        }
    }
}
