import AppKit
import ImageIO
import UniformTypeIdentifiers

/// A picture of a question, ready to send to a model.
///
/// Pictures are kept to a size that the services accept and that does not take long to upload:
/// a PNG, JPEG, GIF or WebP under 4.5 MB and 2048 pixels on its longest side goes as it is.
/// Anything else is turned into a JPEG or PNG of that size.
struct QuestionImage: Equatable, Sendable {
    var data: Data
    var mediaType: String

    static let maxPixels = 2048
    static let maxBytes = 4_500_000

    var preview: NSImage? { NSImage(data: data) }

    static func load(from url: URL) -> QuestionImage? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count <= 64 * 1024 * 1024 else { return nil }
        return normalized(from: data)
    }

    /// Takes an image out of a pasteboard, whether it is a file, image data or an `NSImage`.
    static func from(pasteboard: NSPasteboard) -> QuestionImage? {
        // A file comes before other forms: a file dragged from Finder can carry its icon as image data too.
        if let objects = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) {
            for object in objects {
                if let url = object as? NSURL, let image = load(from: url as URL) { return image }
            }
        }
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = pasteboard.data(forType: type), let image = normalized(from: data) { return image }
        }
        if let images = pasteboard.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage] {
            for image in images {
                if let tiff = image.tiffRepresentation, let picture = normalized(from: tiff) { return picture }
            }
        }
        return nil
    }

    /// Keeps a picture as it is when a service takes it as it is, and otherwise makes one it takes.
    static func normalized(from data: Data) -> QuestionImage? {
        guard !data.isEmpty, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let uti = CGImageSourceGetType(source) as String?
        let mediaType = uti.flatMap(supportedMediaType(for:))
        let size = pixelSize(of: source)
        if let mediaType, data.count <= maxBytes, max(size.width, size.height) <= maxPixels {
            return QuestionImage(data: data, mediaType: mediaType)
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let hasAlpha = ![CGImageAlphaInfo.none, .noneSkipFirst, .noneSkipLast].contains(thumbnail.alphaInfo)
        if hasAlpha, let png = encode(thumbnail, type: .png, mediaType: "image/png"), png.data.count <= maxBytes {
            return png
        }
        // PNG has no quality setting. A picture with transparency that is too large is put on white and sent as JPEG.
        let opaque = hasAlpha ? flattened(thumbnail) : thumbnail
        guard let opaque else { return nil }
        for quality in [0.85, 0.72, 0.6, 0.5, 0.4] {
            if let image = encode(opaque, type: .jpeg, mediaType: "image/jpeg", quality: quality), image.data.count <= maxBytes {
                return image
            }
        }
        return encode(opaque, type: .jpeg, mediaType: "image/jpeg", quality: 0.4)
    }

    /// Draws a picture that has transparency onto white, so it can go as a JPEG.
    private static func flattened(_ image: CGImage) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(rect)
        context.draw(image, in: rect)
        return context.makeImage()
    }

    private static func supportedMediaType(for uti: String) -> String? {
        guard let type = UTType(uti) else { return nil }
        if type.conforms(to: .png) { return "image/png" }
        if type.conforms(to: .jpeg) { return "image/jpeg" }
        if type.conforms(to: .gif) { return "image/gif" }
        if type.conforms(to: .webP) { return "image/webp" }
        return nil
    }

    private static func pixelSize(of source: CGImageSource) -> (width: Int, height: Int) {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return (0, 0) }
        let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        return (width, height)
    }

    private static func encode(_ image: CGImage, type: UTType, mediaType: String, quality: Double? = nil) -> QuestionImage? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        var properties: [CFString: Any] = [:]
        if let quality { properties[kCGImageDestinationLossyCompressionQuality] = quality }
        CGImageDestinationAddImage(destination, image, properties.isEmpty ? nil : properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return QuestionImage(data: data as Data, mediaType: mediaType)
    }
}
