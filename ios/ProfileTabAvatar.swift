import ImageIO
import UIKit

enum ProfileTabAvatar {
    static let maximumDownloadBytes = 2 * 1024 * 1024
    private static let storageHost = "storage.nurio.kr"

    static func allows(_ url: URL, appURL: URL) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host?.lowercased(),
              parts.user == nil, parts.password == nil else { return false }
        let defaultPort = scheme == "https" ? 443 : 80
        if host == appURL.host?.lowercased() {
            return parts.port == nil || parts.port == defaultPort || parts.port == appURL.port
        }
        return host == storageHost && (parts.port == nil || parts.port == defaultPort)
    }

    static func thumbnail(from data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 128,
                kCGImageSourceShouldCacheImmediately: true,
              ] as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    static func icon(from photo: UIImage, scale: CGFloat, size: CGFloat = 26, ringColor: UIColor? = nil) -> UIImage {
        let canvas = CGRect(x: 0, y: 0, width: size, height: size)
        let circle = canvas.insetBy(dx: 2.5, dy: 2.5)
        let fillScale = max(circle.width / photo.size.width, circle.height / photo.size.height)
        let photoSize = CGSize(width: photo.size.width * fillScale, height: photo.size.height * fillScale)
        let photoRect = CGRect(x: circle.midX - photoSize.width / 2, y: circle.midY - photoSize.height / 2,
                               width: photoSize.width, height: photoSize.height)
        let format = UIGraphicsImageRendererFormat()
        if scale > 0 { format.scale = scale }
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: canvas.size, format: format).image { context in
            context.cgContext.saveGState()
            UIBezierPath(ovalIn: circle).addClip()
            photo.draw(in: photoRect)
            context.cgContext.restoreGState()

            if let ringColor {
                let ring = UIBezierPath(ovalIn: canvas.insetBy(dx: 0.75, dy: 0.75))
                ring.lineWidth = 1.5
                ringColor.setStroke()
                ring.stroke()
            }
        }
        return image.withRenderingMode(.alwaysOriginal)
    }
}
