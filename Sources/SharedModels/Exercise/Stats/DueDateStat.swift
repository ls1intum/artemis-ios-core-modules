//
//  DueDateStat.swift
//  
//
//  Created by Tarlan Ismayilsoy on 21.05.23.
//

import Foundation

public struct DueDateStat: Codable, Hashable, Sendable {
    public let inTime: Int
    public let late: Int
}
