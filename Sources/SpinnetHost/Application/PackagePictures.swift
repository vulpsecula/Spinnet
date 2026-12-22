import AppKit

/// Plugin Icon pictures read from Plugin packages, decoded once per file
/// version: views ask again on every appearance and environment change.
enum PackagePictures {
    private struct Key: Hashable {
        let path: String
        let modified: Date?
        let size: Int?
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var images: [Key: NSImage] = [:]
    nonisolated(unsafe) private static var symbols: [String: Bool] = [:]

    /// The picture at `url`, as a copy the caller may resize or mark as a
    /// template; nil when it cannot be read.
    static func image(at url: URL) -> NSImage? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let key = Key(path: url.standardizedFileURL.path, modified: attributes?[.modificationDate] as? Date,
                      size: (attributes?[.size] as? NSNumber)?.intValue)
        if let image = lock.withLock({ images[key] }) { return image.copy() as? NSImage }
        guard let image = NSImage(contentsOf: url) else { return nil }
        lock.withLock {
            if images.count > 256 { images.removeAll() }
            images[key] = image
        }
        return image.copy() as? NSImage
    }

    /// Whether this macOS has the system symbol.
    static func hasSymbol(_ name: String) -> Bool {
        if let known = lock.withLock({ symbols[name] }) { return known }
        let known = NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
        lock.withLock { symbols[name] = known }
        return known
    }
}
