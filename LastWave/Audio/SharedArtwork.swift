import ImageIO
import UIKit

/// Square cover for the system Now Playing controls.
struct SharedArtwork: Codable {
    var trackID: String
    var jpeg: Data

    init(_ image: UIImage, for trackID: String) {
        self.trackID = trackID
        jpeg = Self.jpeg(image, side: 480, quality: 0.85)
    }

    private static func jpeg(_ image: UIImage, side: CGFloat, quality: CGFloat) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        // Wide covers are squeezed into the square, as in `Artwork`.
        return UIGraphicsImageRenderer(bounds: bounds, format: format).jpegData(withCompressionQuality: quality) { _ in image.draw(in: bounds) }
    }
}
