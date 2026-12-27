import AppKit
import UniformTypeIdentifiers
import ImageIO
import SpinnetCore

/// Only the Host polls NSPasteboard. No Plugin process participates in collection.
final class ClipboardCollector {
    private let store: ClipboardHistoryStore
    private var timer: Timer?
    private var lastChangeCount: Int?
    private var reportedFailure = false
    private let worker = DispatchQueue(label: "com.spinnet.clipboard-collection", qos: .utility)
    private let stateLock = NSLock()
    private var inFlight = false
    private var resampleRequested = false
    private var baselineGeneration = 0
    private let changeCount: () -> Int
    private let readContents: () -> [ClipboardContent]
    private let sourceApplication: () -> (name: String, bundleID: String)
    private let observationGate: ClipboardObservationGate
    var onError: ((Error) -> Void)?
    var onCollect: (() -> Void)?

    init(store: ClipboardHistoryStore,
         changeCount: @escaping () -> Int = { NSPasteboard.general.changeCount },
         readContent: (() -> ClipboardContent?)? = nil,
         readContents: @escaping () -> [ClipboardContent] = { ClipboardCollector.readAll() },
         sourceApplication: @escaping () -> (name: String, bundleID: String) = {
             let app = NSWorkspace.shared.frontmostApplication
             return (app?.localizedName ?? "Unknown application", app?.bundleIdentifier ?? "") // Not localized: stored with the entry, which Plugins read
         },
         observationGate: ClipboardObservationGate = ClipboardObservationGate()) {
        self.store = store
        self.changeCount = changeCount
        self.readContents = readContent.map { read in { read().map { [$0] } ?? [] } } ?? readContents
        self.sourceApplication = sourceApplication
        self.observationGate = observationGate
    }
    deinit { timer?.invalidate() }

    func start() throws {
        try resetBaseline()
        followSettings()
    }

    var interval: TimeInterval? { timer?.timeInterval }

    /// The pasteboard is sampled only while copies are collected. Otherwise the
    /// timer just expires old copies.
    func followSettings() {
        let settings = store.settings
        let interval = settings.enabled && !settings.paused
            ? ClipboardHistoryBudgets.samplingInterval : ClipboardHistoryBudgets.expiryInterval
        guard interval != timer?.timeInterval else { return }
        timer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.schedulePoll()
        }
        timer.tolerance = interval / 10
        self.timer = timer
    }

    /// At most one read/thumbnail/persistence operation is in flight. Busy timer
    /// ticks coalesce into a resample of the latest pasteboard after it completes.
    /// Completion belongs only to an accepted request and is delivered on main.
    @discardableResult
    func schedulePoll(completion: ((Result<Void, Error>) -> Void)? = nil) -> Bool {
        stateLock.lock()
        guard !inFlight else {
            resampleRequested = true
            stateLock.unlock()
            return false
        }
        inFlight = true
        stateLock.unlock()
        worker.async { [self] in
            let result = Result { try poll() }
            stateLock.lock()
            let resample = resampleRequested
            resampleRequested = false
            inFlight = false
            stateLock.unlock()
            DispatchQueue.main.async { [self] in
                switch result {
                case .success(let collected):
                    reportedFailure = false
                    if collected { onCollect?() }
                case .failure(let error):
                    if !reportedFailure { reportedFailure = true; onError?(error) }
                }
                completion?(result.map { _ in })
            }
            if resample { schedulePoll() }
        }
        return true
    }

    func resetBaseline() throws {
        let count = changeCount()
        stateLock.lock(); defer { stateLock.unlock() }
        baselineGeneration += 1
        lastChangeCount = count
    }

    private func sampleSourceApplication() -> (name: String, bundleID: String) {
        if Thread.isMainThread { return sourceApplication() }
        return DispatchQueue.main.sync(execute: sourceApplication)
    }

    @discardableResult
    func poll() throws -> Bool {
        let session = store.observationSession
        let pasteboardSample = observationGate.beginSample()
        stateLock.lock()
        let generation = baselineGeneration
        let previousCount = lastChangeCount
        stateLock.unlock()
        let count = changeCount()
        switch observationGate.disposition(for: pasteboardSample, changeCount: count) {
        case .discard:
            return false
        case .suppressed:
            recordSuppressedChangeCount(count, generation: generation)
            return false
        case .accept:
            break
        }
        guard count != previousCount else {
            // The store still expires old copies and retries a failed cleanup.
            try store.observe(changeCount: count, contents: [], sourceName: "", sourceBundleID: "", session: session)
            return false
        }
        let settings = store.settings
        let app = sampleSourceApplication()
        let shouldRead = settings.enabled && !settings.paused && !store.isApplicationExcluded(app.bundleID)
        let contents = shouldRead ? readContents() : []
        guard changeCount() == count else { return false }
        switch observationGate.disposition(for: pasteboardSample, changeCount: count) {
        case .discard:
            return false
        case .suppressed:
            recordSuppressedChangeCount(count, generation: generation)
            return false
        case .accept:
            break
        }
        let sourceIsStable = sampleSourceApplication().bundleID == app.bundleID
        stateLock.lock()
        let baselineIsStable = generation == baselineGeneration
        stateLock.unlock()
        guard baselineIsStable else { return false }
        try store.observe(changeCount: count,
            contents: sourceIsStable ? contents : [],
            sourceName: app.name,
            sourceBundleID: app.bundleID, session: session)
        stateLock.lock()
        if generation == baselineGeneration { lastChangeCount = count }
        stateLock.unlock()
        return sourceIsStable && !contents.isEmpty
    }

    private func recordSuppressedChangeCount(_ count: Int, generation: Int) {
        stateLock.lock(); defer { stateLock.unlock() }
        if generation == baselineGeneration { lastChangeCount = count }
    }

    static func readAll(from board: NSPasteboard = .general) -> [ClipboardContent] {
        guard !isPrivate(board) else { return [] }
        var contents: [ClipboardContent] = []
        for (itemIndex, item) in (board.pasteboardItems ?? []).enumerated() {
            let referenceURL = fileReferenceURL(in: item)
            if let url = referenceURL, url.isFileURL {
                contents.append(ClipboardContent(text: url.lastPathComponent, type: .fileReference, fileURL: url, itemIndex: itemIndex))
                // Finder's other representations can contain paths and promises,
                // not embedded file contents. Never fulfill a file promise.
                continue
            }
            guard !item.types.contains(.fileURL) else { continue }
            for format in item.types {
                guard !["org.chromium.source-url", "org.chromium.source-rfh-token"].contains(format.rawValue) else { continue }
                let type = ClipboardContent.contentType(forFormat: format.rawValue)
                if type == .text || type == .url {
                    if let content = textContent(item, format: format, itemIndex: itemIndex) { contents.append(content) }
                    continue
                }
                guard format != .fileURL,
                      !["public.url-name", "CorePasteboardFlavorType 0x75726C6E"].contains(format.rawValue), // Not localized: pasteboard types
                      !format.rawValue.hasPrefix("org.nspasteboard."),
                      !format.rawValue.hasPrefix("com.apple.pasteboard."),
                      let data = item.data(forType: format), !data.isEmpty else { continue }
                contents.append(ClipboardContent(text: type == .image ? imageName(in: item) : type == .richText ? (OfflineClipboardPreview.text(data, format: format.rawValue) ?? "Rich text") : "Binary content", type: type, data: data, format: format.rawValue, // Not localized: stored with the entry, which Plugins read
                    imagePreview: type == .image ? imagePreview(data) : nil, itemIndex: itemIndex))
            }
        }
        return contents
    }

    private static func imageName(in item: NSPasteboardItem) -> String {
        if let html = item.string(forType: .html), let name = ClipboardHistoryImageName.name(inHTML: html) { return name }
        if let name = item.string(forType: NSPasteboard.PasteboardType("public.url-name"))?
            .trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty { return name }
        return ClipboardContent.unnamedImageText
    }

    private static func imagePreview(_ data: Data) -> ClipboardImagePreview? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        var thumbnail: Data?
        if let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: ClipboardHistoryBudgets.thumbnailMaxPixelSize
        ] as CFDictionary) {
            let output = NSMutableData()
            if let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) {
                CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.65] as CFDictionary)
                if CGImageDestinationFinalize(destination),
                   output.length <= ClipboardHistoryBudgets.maximumThumbnailBytes { thumbnail = output as Data }
            }
        }
        return ClipboardImagePreview(pixelWidth: width, pixelHeight: height, thumbnail: thumbnail)
    }

    private static func isPrivate(_ board: NSPasteboard) -> Bool {
        let excluded = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType"]
        let types = (board.types ?? []) + (board.pasteboardItems ?? []).flatMap(\.types)
        return excluded.contains { types.contains(NSPasteboard.PasteboardType($0)) }
    }

    private static func fileReferenceURL(in item: NSPasteboardItem) -> URL? {
        for format in item.types where [ClipboardContent.ContentType.fileReference, .url].contains(ClipboardContent.contentType(forFormat: format.rawValue)) {
            if let value = item.string(forType: format), let url = URL(string: value), url.isFileURL { return url }
        }
        return nil
    }

    private static func textContent(_ item: NSPasteboardItem, format: NSPasteboard.PasteboardType, itemIndex: Int? = nil) -> ClipboardContent? {
        let type: ClipboardContent.ContentType = [ClipboardMarkdown.format, "public.markdown"].contains(format.rawValue)
            ? .text : ClipboardContent.contentType(forFormat: format.rawValue)
        guard type == .text || type == .url else { return nil }
        guard let text = PasteboardText.string(in: item, format: format) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = URL(string: trimmed)
        guard !(type == .url && url?.isFileURL == true) else { return nil }
        let isWebURL = url.map { ["http", "https"].contains($0.scheme?.lowercased() ?? "") && $0.host != nil && !trimmed.contains(where: \.isWhitespace) } ?? false
        return ClipboardContent(text: text, type: type == .url || isWebURL ? .url : .text, itemIndex: itemIndex)
    }

    static func readCurrent(from board: NSPasteboard = .general) -> ClipboardContent? {
        guard !isPrivate(board) else { return nil }
        for item in board.pasteboardItems ?? [] {
            guard fileReferenceURL(in: item) == nil, !item.types.contains(.fileURL) else { continue }
            for format in item.types {
                if let content = textContent(item, format: format) { return content }
            }
        }
        return nil
    }
}
