import UIKit

/// Turns a picked image into a profile picture: a square JPEG that is small enough for the server.
enum ProfilePictureImage {
    /// The server rejects pictures of more than 0.1 MB.
    static let maximumBytes = 104_857

    /// Edge lengths to try, largest first. A profile picture is shown small, so 512 pixels are plenty.
    private static let edgeLengths: [CGFloat] = [512, 384, 256, 128]
    private static let qualities: [CGFloat] = [0.9, 0.8, 0.7, 0.6, 0.5, 0.4]

    /// The middle square of the image as a JPEG of at most `maximumBytes`, or `nil` if the data is no image
    /// or cannot be made that small.
    static func jpegData(from imageData: Data, maximumBytes: Int = Self.maximumBytes) -> Data? {
        guard let image = UIImage(data: imageData), image.size.width > 0, image.size.height > 0 else {
            return nil
        }
        let side = min(image.size.width, image.size.height)
        for edgeLength in edgeLengths {
            // Never scale up, a small picture stays as sharp as it is.
            let renderedEdge = min(edgeLength, side)
            let square = squareImage(of: image, side: side, renderedEdge: renderedEdge)
            for quality in qualities {
                if let data = square.jpegData(compressionQuality: quality), data.count <= maximumBytes {
                    return data
                }
            }
        }
        return nil
    }

    private static func squareImage(of image: UIImage, side: CGFloat, renderedEdge: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: renderedEdge, height: renderedEdge), format: format)
        let factor = renderedEdge / side
        let drawnSize = CGSize(width: image.size.width * factor, height: image.size.height * factor)
        let origin = CGPoint(x: (renderedEdge - drawnSize.width) / 2, y: (renderedEdge - drawnSize.height) / 2)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: origin, size: drawnSize))
        }
    }
}
