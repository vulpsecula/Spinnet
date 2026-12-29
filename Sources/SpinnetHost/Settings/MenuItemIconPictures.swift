import AppKit
import CryptoKit
import ImageIO
import SpinnetCore
import UniformTypeIdentifiers

/// The pictures the user chose as Menu Item Icons, copied so an icon outlives
/// the file it came from.
struct MenuItemIconPictures {
    nonisolated(unsafe) static var current: MenuItemIconPictures?

    static let maximumSide = 256

    let directory: URL

    func url(of name: String) -> URL? {
        guard MenuItemOwnIcon.isPictureName(name) else { return nil }
        let url = directory.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func add(contentsOf file: URL) throws -> String {
        try add(Data(contentsOf: file), titled: file.deletingPathExtension().lastPathComponent)
    }

    func add(_ data: Data, titled title: String) throws -> String {
        guard let png = Self.icon(from: data) else { throw PictureError.unreadable }
        let name = SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined() + ".png"
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        try png.write(to: url, options: .atomic)
        setTitle(title, of: name)
        return name
    }

    func setTitle(_ title: String, of name: String) {
        guard let url = url(of: name) else { return }
        let title = Data(title.utf8.prefix(256))
        _ = title.withUnsafeBytes { setxattr(url.path, Self.titleAttribute, $0.baseAddress, $0.count, 0, 0) }
    }

    private static let titleAttribute = "com.spinnet.icon-title"

    /// The name of the file a picture was copied from; nil for one copied
    /// before names were kept.
    func title(of name: String) -> String? {
        guard let url = url(of: name) else { return nil }
        var bytes = [UInt8](repeating: 0, count: 256)
        let count = getxattr(url.path, Self.titleAttribute, &bytes, bytes.count, 0, 0)
        return count > 0 ? String(decoding: bytes.prefix(count), as: UTF8.self) : nil
    }

    /// Newest first.
    var names: [String] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.filter { MenuItemOwnIcon.isPictureName($0.lastPathComponent) }.map { file in
            (file.lastPathComponent, (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast)
        }.sorted { ($0.1, $0.0) > ($1.1, $1.0) }.map(\.0)
    }

    /// Only for launch: until then a picture no Slot uses may still come back
    /// through Undo.
    func removeAll(except used: Set<String>) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names where MenuItemOwnIcon.isPictureName(name) && !used.contains(name) {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    enum PictureError: LocalizedError {
        case unreadable

        var errorDescription: String? { localized("This image could not be read.") }
    }

    static func icon(from data: Data) -> Data? {
        guard let image = raster(from: data) ?? vector(from: data),
              let plain = bitmap(width: image.width, height: image.height, { $0.draw(image, in: $1) }) else { return nil }
        let isFilled = fillsItsCorners(plain)
        guard let drawn = isFilled ? bitmap(width: image.width, height: image.height, { context, bounds in
            let radius = min(bounds.width, bounds.height) * 0.225
            context.addPath(CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.clip()
            context.draw(image, in: bounds)
        }) : plain, let result = drawn.makeImage() else { return nil }
        let encoded = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(encoded, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, result, nil)
        return CGImageDestinationFinalize(destination) ? encoded as Data : nil
    }

    private static func raster(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }),
              !type.conforms(to: .pdf), !type.conforms(to: .svg) else { return nil }
        let widths = (0..<min(CGImageSourceGetCount(source), 32)).map { index -> (index: Int, width: Int) in
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            return (index, properties?[kCGImagePropertyPixelWidth] as? Int ?? 0)
        }
        guard let largest = widths.max(by: { $0.width < $1.width }) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, largest.index, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumSide
        ] as CFDictionary)
    }

    private static func vector(from data: Data) -> CGImage? {
        guard let image = NSImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        let scale = CGFloat(maximumSide) / max(image.size.width, image.size.height)
        return bitmap(width: max(1, Int((image.size.width * scale).rounded())),
                      height: max(1, Int((image.size.height * scale).rounded()))) { context, bounds in
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            image.draw(in: bounds)
            NSGraphicsContext.restoreGraphicsState()
        }?.makeImage()
    }

    private static func bitmap(width: Int, height: Int, _ draw: (CGContext, CGRect) -> Void) -> CGContext? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        draw(context, CGRect(x: 0, y: 0, width: width, height: height))
        return context
    }

    private static func fillsItsCorners(_ context: CGContext) -> Bool {
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return false }
        return [0, context.height - 1].allSatisfy { row in
            [0, context.width - 1].allSatisfy { bytes[row * context.bytesPerRow + $0 * 4 + 3] >= 250 }
        }
    }
}
