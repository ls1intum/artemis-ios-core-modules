//
//  AboutInformation.swift
//  ArtemisCore
//

import Foundation

/// What the about screen of an app shows besides what every Artemis app has in common: where to report a bug,
/// and the third-party libraries the app contains, which only the app itself knows.
public struct AboutInformation: Sendable {
    public let bugReportURL: URL
    public let libraries: [OpenSourceLibrary]

    public init(bugReportURL: URL, libraries: [OpenSourceLibrary]) {
        self.bugReportURL = bugReportURL
        self.libraries = libraries
    }
}

/// A third-party library of an app together with its license.
public struct OpenSourceLibrary: Sendable, Identifiable, Equatable {
    public let name: String
    /// The name of the license, for example "MIT".
    public let license: String
    /// The page of the license text.
    public let licenseURL: URL

    public var id: String {
        name
    }

    public init(name: String, license: String, licenseURL: URL) {
        self.name = name
        self.license = license
        self.licenseURL = licenseURL
    }
}
