//
//  CustomInstanceURL.swift
//  ArtemisCore
//

import Foundation

/// Turns the address a user types for a custom Artemis instance into the base URL the app talks to.
enum CustomInstanceURL {

    private static let supportedSchemes: Set<String> = ["http", "https"]

    /// Normalises user input such as `artemis.example.org` or ` https://artemis.example.org/artemis `.
    ///
    /// Adds `https://` when no scheme is given, accepts only `http` and `https` with a host and without credentials,
    /// and removes query and fragment. A base path ends with `/`, so relative API requests resolve below it.
    static func normalized(_ input: String) -> URL? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }
        let withScheme = startsWithScheme(trimmed) ? trimmed : "https://" + trimmed
        guard var components = URLComponents(string: withScheme),
              let scheme = components.scheme?.lowercased(),
              supportedSchemes.contains(scheme),
              let host = components.host,
              !host.isEmpty,
              components.user == nil,
              components.password == nil else {
            return nil
        }
        components.scheme = scheme
        components.query = nil
        components.fragment = nil
        if !components.percentEncodedPath.isEmpty && !components.percentEncodedPath.hasSuffix("/") {
            components.percentEncodedPath += "/"
        }
        return components.url
    }

    /// Whether the input begins with a URL scheme such as `https:` or `file:`.
    /// `localhost:8080` is a host with a port, not a scheme.
    private static func startsWithScheme(_ input: String) -> Bool {
        guard input.prefixMatch(of: #/[A-Za-z][A-Za-z0-9+.\-]*:/#) != nil else {
            return false
        }
        return input.prefixMatch(of: #/[^/:?#]+:[0-9]+(?:[/?#]|$)/#) == nil
    }
}
