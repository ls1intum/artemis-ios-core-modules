//
//  File.swift
//
//
//  Created by Sven Andabaka on 09.01.23.
//

import Foundation

public enum HTTPMethod: String, CustomStringConvertible, Sendable {
    case connect
    case delete
    case get
    case head
    case options
    case patch
    case post
    case put
    /// Reads data with a body. `APIClient` sends POST instead to servers that do not know this method.
    case query

    public var description: String {
        return rawValue.uppercased()
    }
}
