import AppKit

/// The pixels of the system symbols the icon panel offers. AppKit keeps every
/// symbol a process has drawn, some 80 KB each, until the process ends, so a
/// second, short-lived copy of the Host draws them into a file and the Host
/// only reads their pixels.
enum SymbolGlyphs {
    struct Glyph {
        fileprivate static let scale: CGFloat = 2
        fileprivate let width: Int
        fileprivate let height: Int
        fileprivate let coverage: Data

        var size: NSSize { NSSize(width: CGFloat(width) / Self.scale, height: CGFloat(height) / Self.scale) }

        func draw(in rect: NSRect, color: NSColor, in context: CGContext, isFlipped: Bool) {
            guard let provider = CGDataProvider(data: coverage as CFData),
                  let mask = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                                     space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: provider,
                                     decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return }
            context.saveGState()
            defer { context.restoreGState() }
            if isFlipped {
                context.translateBy(x: 0, y: rect.minY + rect.maxY)
                context.scaleBy(x: 1, y: -1)
            }
            context.clip(to: rect, mask: mask)
            context.setFillColor(color.cgColor)
            context.fill(rect)
        }
    }

    static let pointSize: CGFloat = 16
    static let widest: CGFloat = 34
    private static let argument = "--draw-symbol-glyphs"

    /// What a file starts with, after the header's own length. The coverage of
    /// every glyph follows it, unpacked, so the Host can map the file rather
    /// than hold it.
    private struct Header: Codable {
        struct Entry: Codable {
            let name: String
            let width: Int
            let height: Int
        }

        let system: String
        let names: [String]
        let entries: [Entry]
    }

    private static var system: String { ProcessInfo.processInfo.operatingSystemVersionString }

    // MARK: Drawing, in the copy

    /// Call it before anything reads or moves saved data.
    static func drawIfRequested(arguments: [String]) {
        guard let index = arguments.firstIndex(of: argument), index + 1 < arguments.count else { return }
        exit(write(to: URL(fileURLWithPath: arguments[index + 1])) ? 0 : 1)
    }

    static func write(to file: URL, names: [String] = MenuItemIconPicker.catalog.map(\.name)) -> Bool {
        var entries: [Header.Entry] = [], coverage = Data()
        for name in names {
            guard let glyph = autoreleasepool(invoking: { draw(name) }) else { continue }
            entries.append(.init(name: name, width: glyph.width, height: glyph.height))
            coverage += glyph.coverage
        }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let header = try? encoder.encode(Header(system: system, names: names, entries: entries)) else { return false }
        let length = withUnsafeBytes(of: UInt32(header.count).littleEndian) { Data($0) }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? (length + header + coverage).write(to: file, options: .atomic)) != nil
    }

    static func image(of name: String, color: NSColor) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: pointSize, weight: .regular).applying(.init(paletteColors: [color])))
    }

    static func fitted(_ size: NSSize) -> NSSize {
        let fit = min(1, widest / size.width, widest / size.height)
        return NSSize(width: size.width * fit, height: size.height * fit)
    }

    private static func draw(_ name: String) -> Glyph? {
        guard let image = image(of: name, color: .black) else { return nil }
        let size = fitted(image.size)
        let width = Int((size.width * Glyph.scale).rounded(.up)), height = Int((size.height * Glyph.scale).rounded(.up))
        guard width > 0, height > 0, let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: width * 4, bitsPerPixel: 32),
              let context = NSGraphicsContext(bitmapImageRep: bitmap), let pixels = bitmap.bitmapData else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
        context.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        return Glyph(width: width, height: height, coverage: Data((0..<width * height).map { pixels[$0 * 4 + 3] }))
    }

    // MARK: Reading, in the Host

    enum Offer {
        case ready([String: Glyph])
        case drawing
        /// Nothing can draw them apart, so whoever shows them draws them itself.
        case unavailable
    }

    @MainActor final class Store {
        static var shared = Store(
            file: (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory)
                .appendingPathComponent(Bundle.main.bundleIdentifier ?? "SpinnetHost", isDirectory: true) // Not localized: a folder name
                .appendingPathComponent("Symbol Glyphs"), // Not localized: a file name
            program: Bundle.main.executableURL.flatMap { $0.lastPathComponent == "SpinnetHost" ? $0 : nil } // Not localized: this program's name
        )

        private let file: URL
        private let program: URL?
        private var drawing: Process?
        private var hasFailed = false
        private var isCurrent = false
        private var waiting: [() -> Void] = []

        init(file: URL, program: URL?) {
            self.file = file
            self.program = program
        }

        /// Has the glyphs drawn if this macOS or this Host has none yet.
        func prepare() {
            guard !isCurrent, program != nil, !hasFailed, drawing == nil else { return }
            isCurrent = read() != nil
            if !isCurrent { draw() }
        }

        /// `onChange` runs once the glyphs being drawn are ready or have failed.
        func glyphs(onChange: @escaping () -> Void) -> Offer {
            guard program != nil, !hasFailed else { return .unavailable }
            if drawing == nil {
                if let glyphs = read() { return .ready(glyphs) }
                isCurrent = false
                draw()
            }
            guard drawing != nil else { return .unavailable }
            waiting.append(onChange)
            return .drawing
        }

        private func read() -> [String: Glyph]? {
            guard let data = try? Data(contentsOf: file, options: .alwaysMapped), data.count > 4 else { return nil }
            let start = 4 + data.prefix(4).reversed().reduce(0) { $0 << 8 | Int($1) }
            guard start <= data.count, let header = try? PropertyListDecoder().decode(Header.self, from: data[4..<start]),
                  header.system == SymbolGlyphs.system, header.names == MenuItemIconPicker.catalog.map(\.name) else { return nil }
            var glyphs: [String: Glyph] = [:], offset = start
            for entry in header.entries {
                let end = offset + entry.width * entry.height
                guard entry.width > 0, entry.height > 0, end <= data.count else { return nil }
                glyphs[entry.name] = Glyph(width: entry.width, height: entry.height, coverage: data[offset..<end])
                offset = end
            }
            return glyphs
        }

        private func draw() {
            let process = Process()
            process.executableURL = program
            process.arguments = [SymbolGlyphs.argument, file.path]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { process in
                let succeeded = process.terminationReason == .exit && process.terminationStatus == 0
                DispatchQueue.main.async { self.finish(succeeded) }
            }
            do { try process.run() } catch { return finish(false) }
            drawing = process
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { if process.isRunning { process.terminate() } }
        }

        private func finish(_ succeeded: Bool) {
            drawing = nil
            hasFailed = !succeeded || read() == nil
            isCurrent = !hasFailed
            let waiting = self.waiting
            self.waiting = []
            waiting.forEach { $0() }
        }
    }
}
