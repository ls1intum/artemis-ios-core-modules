import Common
import Foundation
import os
import UserStore

/// Loads the pictures and files of notifications from the server.
///
/// A notification must appear in time and its extension gets little memory. A file is thus streamed to disk, may have
/// only a limited size and is given up at a deadline that all files of a notification share.
struct NotificationFileLoader: Sendable {
    static let maximumImageSize = 5 * 1024 * 1024
    static let maximumPDFSize = 2 * 1024 * 1024

    private let serverURL: URL?
    private let configuration: URLSessionConfiguration
    private let deadline: ContinuousClock.Instant
    /// The token of the login the notification belongs to, or `nil` once that login ended.
    private let token: @Sendable () -> String?

    /// - Parameter sessionID: The login session of the notification.
    init(sessionID: UUID?, time: Duration = .seconds(12)) {
        let serverURL = sessionID.flatMap { UserSessionFactory.shared.getStoredServerURL(ofSession: $0) }
        self.init(serverURL: serverURL, time: time) {
            sessionID.flatMap { UserSessionFactory.shared.getStoredToken(ofSession: $0) }
        }
    }

    init(serverURL: URL?,
         configuration: URLSessionConfiguration = .default,
         time: Duration,
         token: @escaping @Sendable () -> String?) {
        self.serverURL = serverURL
        self.configuration = configuration
        self.deadline = .now + time
        self.token = token
    }

    /// Loads a picture of a person or a course. It rarely changes, so it is kept for a day.
    func picture(_ path: String) async -> TemporaryFile? {
        guard let serverURL, let url = NotificationFileAddress.picture(path, serverURL: serverURL) else {
            return nil
        }
        return await load(url, serverURL: serverURL, maximumSize: Self.maximumImageSize, isCached: true)
    }

    func file(of attachment: NotificationAttachment) async -> TemporaryFile? {
        guard let serverURL, let url = NotificationFileAddress.messageFile(attachment.path, serverURL: serverURL) else {
            return nil
        }
        let maximumSize = switch attachment.kind {
        case .image: Self.maximumImageSize
        case .pdf: Self.maximumPDFSize
        }
        return await load(url, serverURL: serverURL, maximumSize: maximumSize, isCached: false)
    }

    private func load(_ url: URL, serverURL: URL, maximumSize: Int, isCached: Bool) async -> TemporaryFile? {
        let remaining = deadline - .now
        guard remaining > .zero, !Task.isCancelled, let file = TemporaryFile() else {
            return nil
        }
        let download = NotificationFileDownload(file: file, serverURL: serverURL, maximumSize: maximumSize, isCached: isCached, token: token)
        guard let request = download.authenticated(URLRequest(url: url)) else {
            return nil
        }

        let configuration = configuration.copy() as? URLSessionConfiguration ?? .default
        configuration.timeoutIntervalForResource = remaining / .seconds(1)
        // The token of the notification's login is added to each request instead.
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        if !isCached {
            configuration.urlCache = nil
        }
        let session = URLSession(configuration: configuration, delegate: download, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.dataTask(with: request)
        let isLoaded = await withTaskCancellationHandler {
            task.resume()
            return await download.isLoaded()
        } onCancel: {
            task.cancel()
        }
        // The login may have ended while the file was loaded.
        guard isLoaded, token() != nil else {
            return nil
        }
        return file
    }
}

/// A file that is deleted once nothing refers to it any more.
final class TemporaryFile: Sendable {
    let url: URL

    init?() {
        url = FileManager.default.temporaryDirectory.appending(path: "notification-\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: url.path(), contents: nil) else {
            return nil
        }
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }
}

/// The state of a single download.
///
/// `@unchecked Sendable` because `URLSession` calls its delegate serially, and the outcome is only accessed under its lock.
private final class NotificationFileDownload: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private static let cacheDuration = 60 * 60 * 24

    private let file: TemporaryFile
    private let serverURL: URL
    private let maximumSize: Int
    private let isCached: Bool
    private let token: @Sendable () -> String?
    private let handle: FileHandle?
    private var size = 0
    private let outcome = OSAllocatedUnfairLock(initialState: Outcome.pending)

    /// The download may end, for example by its cancellation, before anyone waits for it.
    private enum Outcome {
        case pending
        case awaited(CheckedContinuation<Bool, Never>)
        case ended(isLoaded: Bool)
    }

    init(file: TemporaryFile, serverURL: URL, maximumSize: Int, isCached: Bool, token: @escaping @Sendable () -> String?) {
        self.file = file
        self.serverURL = serverURL
        self.maximumSize = maximumSize
        self.isCached = isCached
        self.token = token
        handle = try? FileHandle(forWritingTo: file.url)
    }

    /// Waits for the end of the download. Call this once.
    func isLoaded() async -> Bool {
        await withCheckedContinuation { continuation in
            let ended: Bool? = outcome.withLock { outcome in
                if case .ended(let isLoaded) = outcome {
                    return isLoaded
                }
                outcome = .awaited(continuation)
                return nil
            }
            if let ended {
                continuation.resume(returning: ended)
            }
        }
    }

    /// The request with the login of the notification, or `nil` if it may not be sent. Asked before every request.
    func authenticated(_ request: URLRequest) -> URLRequest? {
        guard let url = request.url, NotificationFileAddress.isAllowed(url, serverURL: serverURL), let token = token() else {
            return nil
        }
        var request = request
        request.httpShouldHandleCookies = false
        request.setValue("jwt=\(token)", forHTTPHeaderField: "Cookie")
        return request
    }

    func urlSession(_ session: URLSession,
                    task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        // Without a request the redirect itself is the response, which is no success.
        completionHandler(authenticated(request))
    }

    func urlSession(_ session: URLSession,
                    dataTask: URLSessionDataTask,
                    didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let isSuccess = (response as? HTTPURLResponse)?.statusCode == 200
        completionHandler(isSuccess && response.expectedContentLength <= Int64(maximumSize) ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        size += data.count
        guard size <= maximumSize, let handle else {
            dataTask.cancel()
            return
        }
        do {
            try handle.write(contentsOf: data)
        } catch {
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession,
                    dataTask: URLSessionDataTask,
                    willCacheResponse proposedResponse: CachedURLResponse,
                    completionHandler: @escaping (CachedURLResponse?) -> Void) {
        guard isCached,
              let response = proposedResponse.response as? HTTPURLResponse,
              let url = response.url,
              var headers = response.allHeaderFields as? [String: String] else {
            completionHandler(nil)
            return
        }
        headers["Cache-Control"] = "max-age=\(Self.cacheDuration)"
        headers.removeValue(forKey: "Expires")
        headers.removeValue(forKey: "s-maxage")
        let cached = HTTPURLResponse(url: url, statusCode: response.statusCode, httpVersion: "HTTP/1.1", headerFields: headers)
        completionHandler(cached.map { CachedURLResponse(response: $0, data: proposedResponse.data) })
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        try? handle?.close()
        let isLoaded = error == nil && size > 0
        let continuation: CheckedContinuation<Bool, Never>? = outcome.withLock { outcome in
            defer { outcome = .ended(isLoaded: isLoaded) }
            if case .awaited(let continuation) = outcome {
                return continuation
            }
            return nil
        }
        continuation?.resume(returning: isLoaded)
    }
}
