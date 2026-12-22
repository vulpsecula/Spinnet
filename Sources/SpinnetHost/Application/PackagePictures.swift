import AppKit

/// Plugin Icon pictures read from Plugin packages, decoded once per file
/// version: views ask again on every appearance and environment change.
enum PackagePictures {
    private struct Key: Hashable {
        let path: String
        let modified: Date?
        let size: Int?
    }

    private struct FinderKey: Hashable {
        let path: String
        let revision: Date?
        let isDark: Bool
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var finderIcons: [FinderKey: NSImage] = [:]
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

    /// `picture` as the Host draws it in a Dark or Light appearance.
    static func image(of picture: MenuItemIcon.Picture, isDark: Bool) -> NSImage? {
        guard picture.isFinderIcon else { return image(at: (isDark ? picture.darkURL : nil) ?? picture.url) }
        let key = FinderKey(path: picture.url.path, revision: picture.revision, isDark: isDark)
        if let image = lock.withLock({ finderIcons[key] }) { return image.copy() as? NSImage }
        guard FileManager.default.fileExists(atPath: picture.url.path),
              let image = finderIcon(of: picture.url, isDark: isDark) else { return nil }
        lock.withLock {
            if finderIcons.count > 128 { finderIcons.removeAll() }
            finderIcons[key] = image
        }
        return image.copy() as? NSImage
    }

    /// Renders the Finder icons in `slots` ahead of the Menu's first draw.
    static func warm(_ slots: [MenuSlotPresentation]) {
        let pictures = Set(slots.compactMap(\.item).flatMap { [$0.icon] + $0.alternateActions.map(\.icon) }
            .compactMap(\.picture).filter(\.isFinderIcon))
        guard !pictures.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async {
            for picture in pictures { for isDark in [false, true] { _ = image(of: picture, isDark: isDark) } }
        }
    }

    /// Finder's icon for `url` without the margin and shadow around it, so
    /// it takes the same space as a package picture, which has none.
    private static func finderIcon(of url: URL, isDark: Bool) -> NSImage? {
        let side = 256
        var drawn: NSImage?
        NSAppearance(named: isDark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            drawn = CurrentAppIcons.bitmap(of: NSWorkspace.shared.icon(forFile: url.path), pixelSide: side)
        }
        guard let bitmap = drawn?.representations.first as? NSBitmapImageRep, let bytes = bitmap.bitmapData,
              let picture = bitmap.cgImage else { return drawn }
        var (left, right, top, bottom) = (side, -1, side, -1)
        for row in 0..<side {
            for column in 0..<side where bytes[row * bitmap.bytesPerRow + column * bitmap.samplesPerPixel + 3] >= 128 {
                (left, right) = (min(left, column), max(right, column))
                (top, bottom) = (min(top, row), max(bottom, row))
            }
        }
        guard right >= left, bottom >= top,
              let body = picture.cropping(to: CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1))
        else { return drawn }
        return NSImage(cgImage: body, size: NSSize(width: body.width, height: body.height))
    }

    /// Changes when an App is updated or a custom icon is given: the date of
    /// an App bundle, or of an item whose Finder flags say it has one. Any
    /// other item keeps the icon of its kind, whatever happens inside it.
    static func finderIconRevision(of url: URL) -> Date? {
        var information = [UInt8](repeating: 0, count: 32)
        let read = getxattr(url.path, "com.apple.FinderInfo", &information, information.count, 0, 0)
        guard url.pathExtension.lowercased() == "app" || (read >= 10 && information[8] & 0x04 != 0) else { return nil }
        return (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// Whether this macOS has the system symbol.
    static func hasSymbol(_ name: String) -> Bool {
        if let known = lock.withLock({ symbols[name] }) { return known }
        let known = NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
        lock.withLock { symbols[name] = known }
        return known
    }
}
