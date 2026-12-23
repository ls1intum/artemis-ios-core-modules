//
//  File.swift
//
//
//  Created by Sven Andabaka on 26.01.23.
//

import Foundation

public struct UserFacingError: Codable, Sendable {
    public var title: String
    public var status: Int?
    public var detail: String?
    public var message: String?
    public var path: String?
    public var code: String?
    public var type: URL?

    public var description: String {
        return detail ?? readableMessage ?? title
    }

    public init(title: String) {
        self.title = title
    }
}

extension UserFacingError: LocalizedError {
    public var errorDescription: String? {
        [title, readableMessage, detail].compactMap(\.self).joined(separator: "\n")
    }

    /// The message, unless it is a translation key of the web client such as "error.http.500".
    public var readableMessage: String? {
        message?.wholeMatch(of: #/error\.\S+/#) == nil ? message : nil
    }
}

extension UserFacingError: Equatable { }
