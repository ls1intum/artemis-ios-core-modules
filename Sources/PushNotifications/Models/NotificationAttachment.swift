import Foundation

/// The file of a message that its notification shows.
struct NotificationAttachment: Codable, Equatable {
    enum Kind: String, Codable {
        case image
        case pdf
    }

    let kind: Kind
    /// The path or address of the file as it is written in the message.
    let path: String

    /// The first image of the message, or its first PDF if it has no image. Only files uploaded to the server count.
    init?(markdown: String?) {
        guard let markdown,
              let message = try? AttributedString(markdown: markdown, options: .init(failurePolicy: .returnPartiallyParsedIfPossible)) else {
            return nil
        }
        var firstPDF: String?
        // The parser leaves out what only looks like an image or a link, such as in code.
        for run in message.runs {
            if let image = run.imageURL, NotificationFileAddress.isUploadedFile(image) {
                self.init(kind: .image, path: image.relativeString)
                return
            }
            if firstPDF == nil, let link = run.link, NotificationFileAddress.isUploadedFile(link), link.pathExtension.lowercased() == "pdf" {
                firstPDF = link.relativeString
            }
        }
        guard let firstPDF else {
            return nil
        }
        self.init(kind: .pdf, path: firstPDF)
    }

    private init(kind: Kind, path: String) {
        self.kind = kind
        self.path = path
    }
}
