//
//  AboutDetails.swift
//  ArtemisCore
//

import Foundation

/// What the about screen derives from the server the user is signed in to and from the bundle of the app.
struct AboutDetails {
    let serverURL: URL?
    let bundleInfo: [String: Any]

    /// Every Artemis server serves the privacy policy and the imprint as pages of its web client.
    var privacyURL: URL? {
        serverURL?.appending(path: "privacy")
    }

    var imprintURL: URL? {
        serverURL?.appending(path: "imprint")
    }

    /// The version with its build number, as a bug report needs it to name the build.
    var version: String? {
        guard let version = bundleInfo["CFBundleShortVersionString"] as? String else {
            return nil
        }
        guard let build = bundleInfo["CFBundleVersion"] as? String else {
            return version
        }
        return "\(version) (\(build))"
    }
}
