import CoreGraphics
import Foundation
import ImageIO
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// Turns a loaded file into a small picture, because a notification extension that needs too much memory is ended and
/// its notification then appears without its text.
enum NotificationPicture {
    static let maximumAttachmentLength = 1024
    static let maximumIconLength = 256

    /// The image in `file`, scaled down and turned upright.
    static func image(in file: URL, maximumLength: Int) async -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }) else {
            return nil
        }
        return await thumbnail(of: file, type: type, maximumLength: maximumLength)
    }

    /// The first page of the PDF in `file`, or `nil` if it needs a password.
    static func firstPage(ofPDF file: URL, maximumLength: Int) async -> CGImage? {
        guard let document = CGPDFDocument(file as CFURL), document.isUnlocked, document.numberOfPages > 0 else {
            return nil
        }
        return await thumbnail(of: file, type: .pdf, maximumLength: maximumLength)
    }

    /// The system decodes the file in a process of its own. A small file can need any amount of memory for that.
    private static func thumbnail(of file: URL, type: UTType, maximumLength: Int) async -> CGImage? {
        let size = CGSize(width: maximumLength, height: maximumLength)
        let request = QLThumbnailGenerator.Request(fileAt: file, size: size, scale: 1, representationTypes: .thumbnail)
        request.contentType = type
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).cgImage
    }

    static func pngData(of image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
