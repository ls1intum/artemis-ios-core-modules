import Foundation

/// Decides which addresses a notification may load, because they come from a message and the request carries the login
/// of the user: only files of the server the user is logged in to.
enum NotificationFileAddress {
    private static let filesPath = "/api/core/files/"

    /// The address of a file of a message, which is written with its full path.
    static func messageFile(_ path: String, serverURL: URL) -> URL? {
        guard let url = URL(string: path, relativeTo: serverURL)?.absoluteURL,
              isAllowed(url, serverURL: serverURL) else {
            return nil
        }
        return url
    }

    /// The address of a picture of a person or a course, which the server sends relative to its files.
    static func picture(_ path: String, serverURL: URL) -> URL? {
        let relativePath = path.trimmingPrefix("/")
        guard !relativePath.isEmpty else {
            return nil
        }
        return messageFile(filesPath + relativePath, serverURL: serverURL)
    }

    /// Whether the link of a message has the form of an uploaded file. The server is checked before loading it.
    static func isUploadedFile(_ url: URL) -> Bool {
        url.path(percentEncoded: true).hasPrefix(filesPath)
    }

    static func isAllowed(_ url: URL, serverURL: URL) -> Bool {
        guard url.scheme?.lowercased() == serverURL.scheme?.lowercased(),
              let host = url.host()?.lowercased(),
              host == serverURL.host()?.lowercased(),
              url.port == serverURL.port,
              url.user() == nil,
              url.password() == nil,
              isUploadedFile(url) else {
            return false
        }
        // A server may decode a path before it resolves "..", so that it would leave the files.
        let path = url.path(percentEncoded: true).lowercased()
        return !path.contains("..") && !path.contains("%2e") && !path.contains("%2f") && !path.contains("%5c") && !path.contains("%25")
    }
}
