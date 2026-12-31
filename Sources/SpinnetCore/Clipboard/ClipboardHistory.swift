import Foundation
import Darwin
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

public struct ClipboardContent: Codable, Equatable {
    public static let unnamedImageText = "Image"

    public enum ContentType: String, Codable, CaseIterable {
        case text, url, image, binary, richText = "rich_text", fileReference = "file_reference"

        public static let allNames = allCases.map(\.rawValue)
    }
    /// Known UTI families cannot be downgraded to the unrestricted binary category.
    public static func contentType(forFormat format: String) -> ContentType {
        if format == ClipboardMarkdown.format || format == "public.markdown" { return .richText }
        guard let uti = UTType(format) else { return .binary }
        if uti.conforms(to: .fileURL) { return .fileReference }
        if uti.conforms(to: .url) { return .url }
        if uti.conforms(to: .image) { return .image }
        if uti.conforms(to: .rtf) || uti.conforms(to: .rtfd) || uti.conforms(to: .html) { return .richText }
        if uti.conforms(to: .text) { return .text }
        return .binary
    }

    func validate() throws {
        let valid: Bool
        switch type {
        case .text, .url:
            valid = data == nil && fileURL == nil && imagePreview == nil && format == nil
        case .fileReference:
            valid = fileURL?.isFileURL == true && data == nil && format == nil && imagePreview == nil
        case .image, .richText, .binary:
            valid = data != nil && fileURL == nil && format.map { Self.contentType(forFormat: $0) == type } == true
                && (type == .image || imagePreview == nil)
        }
        guard valid else { throw PluginHostServiceError.invalidInput("Clipboard content type does not match its payload") }
        if let preview = richTextPreview {
            guard type == .richText, preview.isBounded else {
                throw PluginHostServiceError.invalidInput("Clipboard rich text preview is invalid")
            }
        }
        if let preview = imagePreview {
            guard preview.pixelWidth > 0, preview.pixelHeight > 0,
                  (preview.thumbnail?.count ?? 0) <= ClipboardHistoryBudgets.maximumThumbnailBytes else {
                throw PluginHostServiceError.invalidInput("Clipboard image preview is invalid")
            }
        }
    }

    public let text: String
    public let type: ContentType
    public let data: Data?
    public let format: String?
    public let fileURL: URL?
    public let imagePreview: ClipboardImagePreview?
    public let itemIndex: Int?
    public let richTextPreview: ClipboardRichTextPreview?
    public init(text: String, type: ContentType, data: Data? = nil, format: String? = nil, fileURL: URL? = nil, imagePreview: ClipboardImagePreview? = nil, itemIndex: Int? = nil, richTextPreview: ClipboardRichTextPreview? = nil) {
        self.text = text; self.type = type; self.data = data; self.format = format; self.fileURL = fileURL; self.imagePreview = imagePreview
        self.itemIndex = itemIndex
        self.richTextPreview = richTextPreview
    }
}

public struct ClipboardHistoryEntry: Codable, Equatable, Identifiable {
    public let id: UUID
    public var text: String
    public var contentType: ClipboardContent.ContentType
    public var sourceApplicationName: String
    public var sourceBundleIdentifier: String
    public var copiedAt: Date
    /// Optional for compatibility with archives created before copy grouping.
    public var copyID: UUID? = nil
    public var itemIndex: Int? = nil
    public var byteCount: Int? = nil
    public var format: String? = nil
    public var fileReference: ClipboardFileReferenceMetadata? = nil
    public var imagePreview: ClipboardImagePreview? = nil
    public var richTextPreview: ClipboardRichTextPreview? = nil

    fileprivate var groupID: UUID { copyID ?? id }
}

public struct ClipboardImagePreview: Codable, Equatable {
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let thumbnail: Data?
    public init(pixelWidth: Int, pixelHeight: Int, thumbnail: Data?) {
        self.pixelWidth = pixelWidth; self.pixelHeight = pixelHeight; self.thumbnail = thumbnail
    }
}

public struct ClipboardFileReferenceMetadata: Codable, Equatable {
    public let name: String
    public let typeIdentifier: String
    public let byteCount: Int?
    public let previewIcon: String
    public var unavailableReason: String?
}

public struct ClipboardHistoryContentChunk: Codable, Equatable {
    public let data: Data
    public let offset: Int
    public let nextOffset: Int?
    public let totalBytes: Int
}

public struct ClipboardHistoryRestoredItem: Equatable {
    public struct Representation: Equatable {
        public let format: String
        public let data: Data
        public init(format: String, data: Data) { self.format = format; self.data = data }
    }
    public var representations: [Representation]
    public init(representations: [Representation]) { self.representations = representations }
}

public struct ClipboardHistoryCopy: Identifiable, Equatable {
    public let id: UUID
    public var representations: [ClipboardHistoryEntry]
    public var isPinned = false
}

public struct ClipboardHistorySnapshot: Codable, Equatable {
    // Only the Host sees which copies the user has pinned.
    private enum CodingKeys: CodingKey { case state, entries, nextOffset, expiresAt, continuingCopyID }
    public internal(set) var pinnedCopyIDs: Set<UUID> = []

    public var copies: [ClipboardHistoryCopy] {
        var result: [ClipboardHistoryCopy] = []
        var indices: [UUID: Int] = [:]
        for entry in entries {
            let id = entry.groupID
            if let index = indices[id] { result[index].representations.append(entry) }
            else {
                indices[id] = result.count
                result.append(.init(id: id, representations: [entry], isPinned: pinnedCopyIDs.contains(id)))
            }
        }
        return result
    }
    public enum State: String, Codable { case off, paused, collecting }
    public let state: State
    public let entries: [ClipboardHistoryEntry]
    public let nextOffset: Int?
    public let expiresAt: Date?
    public var continuingCopyID: UUID? = nil

    public func appending(_ next: ClipboardHistorySnapshot) -> ClipboardHistorySnapshot {
        ClipboardHistorySnapshot(pinnedCopyIDs: pinnedCopyIDs.union(next.pinnedCopyIDs),
                                 state: next.state, entries: entries + next.entries, nextOffset: next.nextOffset,
                                 expiresAt: [expiresAt, next.expiresAt].compactMap { $0 }.min(),
                                 continuingCopyID: next.continuingCopyID)
    }
}

public struct ClipboardHistorySettings: Codable, Equatable {
    public let enabled: Bool
    public let paused: Bool
    public let retentionDays: Int
    public let excludedApplications: [String]

    public init(enabled: Bool, paused: Bool, retentionDays: Int, excludedApplications: [String]) {
        self.enabled = enabled
        self.paused = paused
        self.retentionDays = retentionDays
        self.excludedApplications = excludedApplications
    }

    public static let initial = ClipboardHistorySettings(
        enabled: false, paused: false, retentionDays: ClipboardHistoryBudgets.defaultRetentionDays,
        excludedApplications: ClipboardHistoryStore.defaultExcludedApplications)

    public func validate() throws {
        guard ClipboardHistoryBudgets.retentionDayOptions.contains(retentionDays) else {
            throw PluginHostServiceError.invalidInput("Retention must be 1, 7, or 30 days")
        }
        guard excludedApplications.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 256 && !$0.contains(where: \.isWhitespace) }) else {
            throw PluginHostServiceError.invalidInput("Enter an application bundle identifier")
        }
    }
}

public enum ClipboardHistoryControl {
    case configure(enabled: Bool, paused: Bool, retentionDays: Int)
    case clear
    case restoreCleared
    case discardCleared
    case delete(copyIDs: Set<UUID>)
    case setPinned(Bool, copyIDs: Set<UUID>, allowUndo: Bool = false)
    case turnOff(deleteEntries: Bool)
    case excludeApplications([String])
    case replaceText(copyID: UUID, text: String)
    case addText(String, editedFrom: UUID)
}

public final class ClipboardHistoryStore {
    public struct ObservationSession {
        fileprivate let generation: UUID
    }
    private let lifecycleLock = NSLock()
    private var collectionGeneration = UUID()
    private var historyReady = true
    private var historyPreparationFailed = false

    private func requirePreparedHistory() throws {
        lifecycleLock.lock(); defer { lifecycleLock.unlock() }
        guard historyReady else {
            throw PluginHostServiceError.unavailable(historyPreparationFailed
                ? "Clipboard History could not prepare retained entries. Restart to retry, or clear history in Settings."
                : "Clipboard History is preparing retained entries. Try again shortly.")
        }
    }
    private var committedSettings = ClipboardHistorySettings.initial

    public var observationSession: ObservationSession {
        lifecycleLock.lock(); defer { lifecycleLock.unlock() }
        return ObservationSession(generation: collectionGeneration)
    }

    private let transactions = DispatchQueue(label: "com.spinnet.clipboard-history-persistence", qos: .utility)

    /// Invalidation is synchronous and short; persistence is ordered off-main.
    /// Completion runs on the persistence queue with the resulting durable state.
    public func submitControl(_ control: ClipboardHistoryControl,
                              completion: @escaping (ClipboardHistorySettings, Error?) -> Void) {
        _ = enqueueControl(control, completion: completion)
    }

    private func enqueueControl(_ control: ClipboardHistoryControl,
                                completion: @escaping (ClipboardHistorySettings, Error?) -> Void) -> DispatchWorkItem {
        let work = DispatchWorkItem { [self] in
            var failure: Error?
            do {
                switch control {
                case .configure(let enabled, let paused, let retentionDays):
                    try performConfigure(enabled: enabled, paused: paused, retentionDays: retentionDays)
                case .clear: try performClear()
                case .restoreCleared: try performRestoreCleared()
                case .discardCleared: try performDiscardCleared()
                case .delete(let copyIDs): try performDelete(copyIDs)
                case .setPinned(let pinned, let copyIDs, let allowUndo):
                    try performSetPinned(pinned, copyIDs: copyIDs, allowUndo: allowUndo)
                case .turnOff(let deleteEntries): try performTurnOff(deleteEntries: deleteEntries)
                case .excludeApplications(let bundleIDs): try performExclusions(bundleIDs)
                case .replaceText(let copyID, let text): try performReplaceText(copyID: copyID, text: text)
                case .addText(let text, let copyID): try performAddText(text, editedFrom: copyID)
                }
            } catch { failure = error }
            let value = settings
            completion(ClipboardHistorySettings(enabled: value.enabled, paused: value.paused,
                retentionDays: value.retentionDays, excludedApplications: excludedApplications), failure)
        }
        // No observation may acquire a new session between invalidation and enqueue.
        lifecycleLock.lock(); defer { lifecycleLock.unlock() }
        switch control {
        case .restoreCleared, .discardCleared, .setPinned: break
        default: collectionGeneration = UUID()
        }
        transactions.async(execute: work)
        return work
    }

    /// Never call this on the main thread: it waits on the persistence queue
    /// for as long as encoding the archive takes. UI uses `submitControl`.
    public func applyControl(_ control: ClipboardHistoryControl) throws {
        var failure: Error?
        // Waiting on the actual work lets Dispatch carry the caller's priority.
        let work = enqueueControl(control) { _, error in failure = error }
        work.wait()
        if let failure { throw failure }
    }

    private func isCurrent(_ session: ObservationSession) -> Bool {
        lifecycleLock.lock(); defer { lifecycleLock.unlock() }
        return session.generation == collectionGeneration
    }

    private struct FileReference: Codable {
        let url: URL
        let fileNumber: UInt64?
        let volumeNumber: UInt64?
        let createdAt: Date?
        let modifiedAt: Date?

        init(url: URL) {
            self.url = url
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
            fileNumber = (attributes?[.systemFileNumber] as? NSNumber)?.uint64Value
            volumeNumber = (attributes?[.systemNumber] as? NSNumber)?.uint64Value
            createdAt = attributes?[.creationDate] as? Date
            modifiedAt = attributes?[.modificationDate] as? Date
        }

        /// Only small, regular, local raster files are eligible. No Quick Look
        /// generators, file promises, cloud downloads or source-file cloning.
        var thumbnail: ClipboardImagePreview? {
            guard unavailableReason == nil,
                  let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .isUbiquitousItemKey, .volumeIsLocalKey, .fileSizeKey, .contentTypeKey]),
                  values.isRegularFile == true, values.isSymbolicLink != true,
                  values.isUbiquitousItem != true, values.volumeIsLocal == true,
                  let size = values.fileSize, size <= ClipboardHistoryBudgets.maximumThumbnailSourceBytes,
                  let type = values.contentType,
                  [UTType.png, .jpeg, .tiff, .gif, .heic].contains(where: { type.conforms(to: $0) }),
                  let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int,
                  width > 0, height > 0,
                  width <= ClipboardHistoryBudgets.maximumThumbnailSourceEdge,
                  height <= ClipboardHistoryBudgets.maximumThumbnailSourceEdge,
                  height <= ClipboardHistoryBudgets.maximumThumbnailSourcePixels / width,
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: ClipboardHistoryBudgets.thumbnailMaxPixelSize
                  ] as CFDictionary) else { return nil }
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.65] as CFDictionary)
            guard CGImageDestinationFinalize(destination),
                  output.length <= ClipboardHistoryBudgets.maximumThumbnailBytes,
                  unavailableReason == nil, FileReference(url: url).modifiedAt == modifiedAt else { return nil }
            return ClipboardImagePreview(pixelWidth: width, pixelHeight: height, thumbnail: output as Data)
        }

        var unavailableReason: String? {
            let current = FileReference(url: url)
            guard let fileNumber, let volumeNumber,
                  current.fileNumber == fileNumber, current.volumeNumber == volumeNumber, current.createdAt == createdAt,
                  FileManager.default.isReadableFile(atPath: url.path) else {
                return "Referenced file was moved, deleted, replaced, or is inaccessible. Copy it again to create a new reference."
            }
            return nil
        }
    }

    private struct Archive: Codable {
        var enabled = false
        var paused = false
        var retentionDays = ClipboardHistoryBudgets.defaultRetentionDays
        var entries: [ClipboardHistoryEntry] = []
        var clearedEntries: [ClipboardHistoryEntry]? = nil
        var pinnedCopyIDs: Set<UUID>? = nil
        var references: [String: FileReference]? = nil
        var copyFingerprints: [String: String]? = nil
        var excludedApplications: [String]? = nil
        var markdownClassificationVersion: Int? = nil
        var plainPreviewVersion: Int? = nil
        var lastImageNumber: Int? = nil
        var imageNumberingVersion: Int? = nil

        static let empty = Archive(markdownClassificationVersion: 1, plainPreviewVersion: 1, imageNumberingVersion: 1)
    }
    public static let defaultExcludedApplications = ["com.apple.Passwords", "com.apple.keychainaccess"]

    public var excludedApplications: [String] {
        lifecycleLock.lock(); defer { lifecycleLock.unlock() }
        return committedSettings.excludedApplications
    }

    private static func addedExclusions(_ bundleIDs: [String]) -> [String] {
        Array(Set(bundleIDs.filter { id in !defaultExcludedApplications.contains { $0.caseInsensitiveCompare(id) == .orderedSame } })).sorted()
    }

    /// The settings saved at `fileURL`, without opening a store, which would
    /// expire entries. Nil when nothing is saved there.
    public static func savedSettings(at fileURL: URL) throws -> ClipboardHistorySettings? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        return settingsSnapshot(try JSONDecoder().decode(Archive.self, from: Data(contentsOf: fileURL)))
    }

    /// Replaces the settings saved at `fileURL` and keeps the entries. Only
    /// while no store is open: an open one would write its own back.
    public static func saveSettings(_ settings: ClipboardHistorySettings, at fileURL: URL) throws {
        try settings.validate()
        var archive = FileManager.default.fileExists(atPath: fileURL.path)
            ? try JSONDecoder().decode(Archive.self, from: Data(contentsOf: fileURL)) : .empty
        archive.enabled = settings.enabled
        archive.paused = settings.paused
        archive.retentionDays = settings.retentionDays
        archive.excludedApplications = addedExclusions(settings.excludedApplications)
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let staged = fileURL.appendingPathExtension("pending-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: staged) }
        guard FileManager.default.createFile(atPath: staged.path, contents: try JSONEncoder().encode(archive),
                                             attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        guard rename(staged.path, fileURL.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    private func performExclusions(_ bundleIDs: [String]) throws {
        lock.lock(); defer { lock.unlock() }
        guard bundleIDs.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 256 && !$0.contains(where: \.isWhitespace) }) else {
            throw PluginHostServiceError.invalidInput("Enter an application bundle identifier")
        }
        var next = archive
        next.excludedApplications = Self.addedExclusions(bundleIDs)
        try persist(next)
    }

    public func isApplicationExcluded(_ bundleID: String) -> Bool {
        excludedApplications.contains { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
    }

    private func applicationExcluded(_ bundleID: String) -> Bool {
        (Self.defaultExcludedApplications + (archive.excludedApplications ?? [])).contains { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
    }

    private let lock = NSLock()
    private let fileURL: URL
    private let directory: URL
    private let payloadDirectory: URL
    private let now: () -> Date
    private let writeFile: (Data, URL) throws -> Void
    private var archive: Archive {
        didSet { encodedSizesFromEnd.removeAll() }
    }
    private var encodedSizesFromEnd: [Int: Int] = [:]
    private var lastChangeCount: Int?
    /// Set before anything can leave a file behind, and cleared only by a completed cleanup.
    private var cleanupPending = true
    private var cleanDirectory: DirectoryVersion?
    private var cleanPayloadDirectory: DirectoryVersion?
    private var oldestUnpinnedCopy: Date?
    private var windowOrder: [Int]?

    public init(fileURL: URL, now: @escaping () -> Date = Date.init,
                writeFile: @escaping (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }) throws {
        self.fileURL = fileURL
        directory = fileURL.deletingLastPathComponent()
        payloadDirectory = directory.appendingPathComponent("clipboard-payloads", isDirectory: true)
        self.now = now
        self.writeFile = writeFile
        archive = FileManager.default.fileExists(atPath: fileURL.path)
            ? try JSONDecoder().decode(Archive.self, from: Data(contentsOf: fileURL))
            : .empty
        committedSettings = Self.settingsSnapshot(archive)
        try performDiscardCleared()
        try expire(on: .opening)
        if archive.imageNumberingVersion != 1 { try numberKeptImages() }
        if archive.markdownClassificationVersion != 1 || archive.plainPreviewVersion != 1 {
            historyReady = false
            transactions.async { [self] in
                do {
                    if archive.markdownClassificationVersion != 1 { try migrateMarkdown() }
                    try refreshPlainPreviews()
                    lifecycleLock.lock(); historyReady = true; lifecycleLock.unlock()
                } catch {
                    // Fail closed, including content chunks. Restart retries the
                    // atomic migration; never publish an unclassified text alias.
                    lifecycleLock.lock(); historyPreparationFailed = true; lifecycleLock.unlock()
                }
            }
        }
    }

    private func numberKeptImages() throws {
        lock.lock(); defer { lock.unlock() }
        var next = archive
        var numbers: [String: Int] = [:]
        var last = next.lastImageNumber ?? 0
        let unnamed = next.entries.indices
            .filter { next.entries[$0].contentType == .image && next.entries[$0].text == ClipboardContent.unnamedImageText }
            .sorted { next.entries[$0].copiedAt < next.entries[$1].copiedAt }
        for index in unnamed {
            let entry = next.entries[index]
            let image = "\(entry.groupID.uuidString)#\(entry.itemIndex ?? 0)"
            let number = numbers[image] ?? { last += 1; return last }()
            numbers[image] = number
            next.entries[index].text = "\(ClipboardContent.unnamedImageText) \(number)"
        }
        next.lastImageNumber = last
        next.imageNumberingVersion = 1
        try persist(next)
    }

    /// Runs on the transaction queue; queries never synchronously read rich payloads.
    private func refreshPlainPreviews() throws {
        lock.lock(); defer { lock.unlock() }
        guard archive.plainPreviewVersion != 1 else { return }
        var next = archive
        for index in next.entries.indices {
            let entry = next.entries[index]
            // Legacy inline text is also the original chunk payload. Do not rewrite it.
            guard entry.contentType == .richText, entry.byteCount != nil else { continue }
            let data: Data?
            if let handle = try? FileHandle(forReadingFrom: payloadURL(entry.id)) {
                // One lookahead byte distinguishes a capped prefix from a corrupt original tail.
                data = try? handle.read(upToCount: ClipboardHistoryBudgets.contentChunkLookaheadBytes)
                try? handle.close()
            } else { data = nil }
            next.entries[index].text = data.flatMap { OfflineClipboardPreview.text($0, format: entry.format ?? "") } ?? "Rich text"
            next.entries[index].richTextPreview = nil
        }
        next.plainPreviewVersion = 1
        try persist(next)
    }

    private func migrateMarkdown() throws {
        lock.lock(); defer { lock.unlock() }
        var next = archive
        var reclassifiedCopies = Set<String>()
        for index in next.entries.indices {
            let entry = next.entries[index]
            let markdown = [ClipboardMarkdown.format, "public.markdown"].contains(entry.format ?? "")
            let rich = entry.contentType == .richText && ["public.rtf", "public.html"].contains(entry.format ?? "")
            guard entry.contentType == .text || rich || markdown else { continue }
            let prefix: Data
            if entry.byteCount != nil {
                let handle = try FileHandle(forReadingFrom: payloadURL(entry.id))
                defer { try? handle.close() }
                prefix = try handle.read(upToCount: rich ? ClipboardHistoryBudgets.contentChunkLookaheadBytes
                                                         : ClipboardMarkdown.prefixBytes) ?? Data()
            } else {
                prefix = Data(entry.text.utf8.prefix(ClipboardMarkdown.prefixBytes))
            }
            if markdown {
                // Explicit Markdown UTIs may have been unknown (binary) on an
                // older OS. Known rich formats cannot retain that old alias.
                next.entries[index].contentType = .richText
                if entry.byteCount != nil {
                    next.entries[index].text = String(decoding: prefix.prefix(ClipboardHistoryBudgets.plainTextPreviewBytes), as: UTF8.self)
                }
            } else if rich {
                if entry.byteCount != nil {
                    next.entries[index].text = OfflineClipboardPreview.text(prefix, format: entry.format ?? "") ?? "Rich text"
                    next.entries[index].richTextPreview = nil
                }
            } else if ClipboardMarkdown.recognizes(prefix) {
                next.entries[index].contentType = .richText
                next.entries[index].format = ClipboardMarkdown.format
            }
            if next.entries[index].contentType != entry.contentType, let copyID = entry.copyID {
                reclassifiedCopies.insert(copyID.uuidString)
            }
        }
        // Only reclassified copies have stale type fingerprints. Keep unrelated
        // deduplication intact; do not reread full payloads merely to rehash.
        // A reclassified legacy copy can appear again on its first fresh recopy.
        next.copyFingerprints = next.copyFingerprints?.filter { !reclassifiedCopies.contains($0.key) }
        next.markdownClassificationVersion = 1
        try persist(next)
    }

    /// A small committed snapshot, independent of the archive's bulk-I/O lock.
    public var settings: (enabled: Bool, paused: Bool, retentionDays: Int) {
        lifecycleLock.lock(); defer { lifecycleLock.unlock() }
        return (committedSettings.enabled, committedSettings.paused, committedSettings.retentionDays)
    }

    public var copyCount: Int {
        let entries = lifecycleLock.withLock { archive.entries }
        return Set(entries.lazy.map(\.groupID)).count
    }

    public var clearedCopyCount: Int {
        let entries = lifecycleLock.withLock { archive.clearedEntries ?? [] }
        return Set(entries.lazy.map(\.groupID)).count
    }

    private static func settingsSnapshot(_ archive: Archive) -> ClipboardHistorySettings {
        ClipboardHistorySettings(enabled: archive.enabled, paused: archive.paused, retentionDays: archive.retentionDays,
            excludedApplications: defaultExcludedApplications + (archive.excludedApplications ?? []))
    }

    private func performConfigure(enabled: Bool, paused: Bool, retentionDays: Int) throws {
        lock.lock(); defer { lock.unlock() }
        guard ClipboardHistoryBudgets.retentionDayOptions.contains(retentionDays) else {
            throw PluginHostServiceError.invalidInput("Retention must be 1, 7, or 30 days")
        }
        var next = archive
        next.enabled = enabled
        next.paused = paused
        next.retentionDays = retentionDays
        try persist(next)
        try expire()
    }

    /// Nil/empty content still advances the watermark while collection is off.
    public func observe(changeCount: Int, content: ClipboardContent?, sourceName: String, sourceBundleID: String) throws {
        try observe(changeCount: changeCount, contents: content.map { [$0] } ?? [], sourceName: sourceName, sourceBundleID: sourceBundleID)
    }

    public func observe(changeCount: Int, contents: [ClipboardContent], sourceName: String, sourceBundleID: String,
                        session: ObservationSession? = nil) throws {
        try requirePreparedHistory()
        let session = session ?? observationSession
        try transactions.sync {
            try performObservation(changeCount: changeCount, contents: contents, sourceName: sourceName, sourceBundleID: sourceBundleID, session: session)
        }
    }

    private func performObservation(changeCount: Int, contents: [ClipboardContent], sourceName: String,
                                    sourceBundleID: String, session: ObservationSession) throws {
        lock.lock(); defer { lock.unlock() }
        guard isCurrent(session) else { return }
        try expire(on: .observation)
        guard lastChangeCount != changeCount else { return }
        guard archive.enabled, !archive.paused, !applicationExcluded(sourceBundleID), !contents.isEmpty else {
            lastChangeCount = changeCount
            return
        }
        try contents.forEach { try $0.validate() }
        let contents = contents.map(ClipboardMarkdown.classify)
        // Copy time belongs to the observation, never to individual payload writes.
        let copiedAt = now()
        var next = archive
        let fingerprint = try copyFingerprint(contents)
        let retainedSizes: [Int: Int]
        if let existing = next.copyFingerprints?.first(where: { $0.value == fingerprint })?.key,
           let copyID = UUID(uuidString: existing), next.entries.contains(where: { $0.copyID == copyID }) {
            var repeated = next.entries.filter { $0.copyID == copyID }
            next.entries.removeAll { $0.copyID == copyID }
            if repeated.count == contents.filter({ $0.data != nil || !$0.text.isEmpty }).count {
                for index in repeated.indices {
                    repeated[index].copiedAt = copiedAt
                    repeated[index].sourceApplicationName = sourceName
                    repeated[index].sourceBundleIdentifier = sourceBundleID
                }
                next.entries.insert(contentsOf: repeated, at: 0)
                if try persist(next, session: session) { lastChangeCount = changeCount }
                return
            }
            // A prior version may already have expired only part of this group
            // while retaining the complete fingerprint. Rebuild from this copy's
            // supplied payloads instead of permanently reusing the incomplete set.
            retainedSizes = [:]
        } else {
            // Only a pure prepend leaves every old entry at the same distance from the end.
            retainedSizes = encodedSizesFromEnd
        }
        let copyID = UUID()
        if next.copyFingerprints == nil { next.copyFingerprints = [:] }
        next.copyFingerprints?[copyID.uuidString] = fingerprint
        var createdPayloads: [URL] = []
        var newEntries: [ClipboardHistoryEntry] = []
        newEntries.reserveCapacity(contents.count)
        var imageNumbers: [Int: Int] = [:]
        var committed = false
        defer {
            if !committed {
                let retained = Set(archive.entries.map { $0.id.uuidString })
                for url in createdPayloads where !retained.contains(url.lastPathComponent) { try? FileManager.default.removeItem(at: url) }
            }
        }
        for content in contents {
            guard content.data != nil || !content.text.isEmpty else { continue }
            var preview = OfflineClipboardPreview.boundedPrefix(content.text, bytes: ClipboardHistoryBudgets.previewBytes(for: content.type))
            if content.type == .image, content.text == ClipboardContent.unnamedImageText {
                let item = content.itemIndex ?? 0
                let number = imageNumbers[item] ?? (next.lastImageNumber ?? 0) + 1
                imageNumbers[item] = number
                next.lastImageNumber = max(next.lastImageNumber ?? 0, number)
                preview = "\(ClipboardContent.unnamedImageText) \(number)"
            }
            var entry = ClipboardHistoryEntry(id: UUID(), text: preview, contentType: content.type,
                sourceApplicationName: sourceName, sourceBundleIdentifier: sourceBundleID, copiedAt: copiedAt)
            if content.type == .fileReference, let url = content.fileURL, url.isFileURL {
                let reference = FileReference(url: url)
                let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey, .isDirectoryKey])
                entry.fileReference = ClipboardFileReferenceMetadata(name: url.lastPathComponent,
                    typeIdentifier: values?.contentType?.identifier ?? UTType(filenameExtension: url.pathExtension)?.identifier ?? "public.data",
                    byteCount: values?.fileSize, previewIcon: values?.isDirectory == true ? "folder" : "doc", unavailableReason: reference.unavailableReason)
                if next.references == nil { next.references = [:] }
                next.references?[entry.id.uuidString] = reference
                entry.imagePreview = reference.thumbnail
            } else {
                let data = content.data ?? Data(content.text.utf8)
                createdPayloads.append(payloadURL(entry.id))
                try writePayload(data, for: entry.id)
                entry.byteCount = data.count
                entry.format = content.format ?? "public.utf8-plain-text"
            }
            entry.richTextPreview = content.richTextPreview
            entry.copyID = copyID
            entry.itemIndex = content.itemIndex
            if content.type != .fileReference { entry.imagePreview = content.imagePreview }
            newEntries.append(entry)
        }
        next.entries.insert(contentsOf: newEntries.reversed(), at: 0)
        guard try persist(next, session: session) else { return }
        encodedSizesFromEnd = retainedSizes
        committed = true
        lastChangeCount = changeCount
    }

    /// Hash full bytes with length-delimited fields, not truncated display text.
    /// Sorting representations ignores pasteboard format enumeration order while
    /// retaining item boundaries, multiplicity, types, formats and file identity.
    private func copyFingerprint(_ contents: [ClipboardContent]) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let digests = try contents.map { content -> String in
            var hash = SHA256()
            func field(_ data: Data) {
                var length = UInt64(data.count).bigEndian
                withUnsafeBytes(of: &length) { hash.update(data: Data($0)) }
                hash.update(data: data)
            }
            field(Data(String(content.itemIndex ?? 0).utf8))
            field(Data(content.type.rawValue.utf8))
            field(Data((content.format ?? "").utf8))
            field(content.data ?? Data(content.text.utf8))
            if let url = content.fileURL { field(try encoder.encode(FileReference(url: url))) }
            return hash.finalize().map { String(format: "%02x", $0) }.joined()
        }.sorted()
        return SHA256.hash(data: Data(digests.joined(separator: ":").utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func writePayload(_ data: Data, for id: UUID) throws {
        cleanupPending = true
        try FileManager.default.createDirectory(at: payloadDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: payloadDirectory.path)
        try writeFile(data, payloadURL(id))
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: payloadURL(id).path)
    }

    private func performReplaceText(copyID: UUID, text: String) throws {
        lock.lock(); defer { lock.unlock() }
        try expire()
        let content = try editedContent(text)
        guard let position = archive.entries.firstIndex(where: { $0.groupID == copyID }) else {
            throw PluginHostServiceError.unavailable("Clipboard entry is unavailable")
        }
        let original = archive.entries[position]
        var next = archive
        next.entries.removeAll { $0.groupID == copyID }
        let entry = try plainTextEntry(content, copyID: copyID, sourceName: original.sourceApplicationName,
                                       sourceBundleID: original.sourceBundleIdentifier, copiedAt: original.copiedAt)
        next.entries.insert(entry, at: position)
        next.copyFingerprints = (next.copyFingerprints ?? [:]).merging([copyID.uuidString: try copyFingerprint([content])]) { $1 }
        try persistRemovingPayloadOnFailure(next, of: entry)
    }

    private func performAddText(_ text: String, editedFrom copyID: UUID) throws {
        lock.lock(); defer { lock.unlock() }
        try expire()
        let content = try editedContent(text)
        guard let original = archive.entries.first(where: { $0.groupID == copyID }) else {
            throw PluginHostServiceError.unavailable("Clipboard entry is unavailable")
        }
        let copiedAt = now()
        var next = archive
        let fingerprint = try copyFingerprint([content])
        if let existing = next.copyFingerprints?.first(where: { $0.value == fingerprint })?.key,
           let heldID = UUID(uuidString: existing), next.entries.contains(where: { $0.copyID == heldID }) {
            var held = next.entries.filter { $0.copyID == heldID }
            next.entries.removeAll { $0.copyID == heldID }
            for index in held.indices { held[index].copiedAt = copiedAt }
            next.entries.insert(contentsOf: held, at: 0)
            try persist(next)
            return
        }
        let newID = UUID()
        let entry = try plainTextEntry(content, copyID: newID, sourceName: original.sourceApplicationName,
                                       sourceBundleID: original.sourceBundleIdentifier, copiedAt: copiedAt)
        next.entries.insert(entry, at: 0)
        next.copyFingerprints = (next.copyFingerprints ?? [:]).merging([newID.uuidString: fingerprint]) { $1 }
        try persistRemovingPayloadOnFailure(next, of: entry)
    }

    private func editedContent(_ text: String) throws -> ClipboardContent {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw PluginHostServiceError.invalidInput("Enter some text to save")
        }
        return ClipboardContent(text: text, type: .text, itemIndex: 0)
    }

    private func plainTextEntry(_ content: ClipboardContent, copyID: UUID, sourceName: String,
                                sourceBundleID: String, copiedAt: Date) throws -> ClipboardHistoryEntry {
        var entry = ClipboardHistoryEntry(
            id: UUID(), text: OfflineClipboardPreview.boundedPrefix(content.text, bytes: ClipboardHistoryBudgets.previewBytes(for: .text)),
            contentType: .text, sourceApplicationName: sourceName, sourceBundleIdentifier: sourceBundleID, copiedAt: copiedAt)
        let data = Data(content.text.utf8)
        try writePayload(data, for: entry.id)
        entry.byteCount = data.count
        entry.format = "public.utf8-plain-text"
        entry.copyID = copyID
        entry.itemIndex = content.itemIndex
        return entry
    }

    private func persistRemovingPayloadOnFailure(_ next: Archive, of entry: ClipboardHistoryEntry) throws {
        do { try persist(next) } catch {
            try? FileManager.default.removeItem(at: payloadURL(entry.id))
            throw error
        }
    }

    private func payloadURL(_ id: UUID) -> URL { payloadDirectory.appendingPathComponent(id.uuidString) }

    public func readContent(entryID: UUID, dataTypes: [String], offset: Int, length: Int) throws -> ClipboardHistoryContentChunk {
        try requirePreparedHistory()
        return try transactions.sync { try performReadContent(entryID: entryID, dataTypes: dataTypes, offset: offset, length: length) }
    }

    private func performReadContent(entryID: UUID, dataTypes: [String], offset: Int, length: Int) throws -> ClipboardHistoryContentChunk {
        lock.lock(); defer { lock.unlock() }
        let cutoff = try expire()
        guard offset >= 0, length > 0, length <= ClipboardHistoryBudgets.maximumContentChunkBytes else {
            throw PluginHostServiceError.invalidInput("Chunk length must be 1…196608 bytes and offset nonnegative")
        }
        guard let index = archive.entries.indices.first(where: {
            archive.entries[$0].id == entryID && archive.entries[$0].copiedAt > cutoff
                && dataTypes.contains(archive.entries[$0].contentType.rawValue)
        }) else {
            throw PluginHostServiceError.unavailable("Clipboard entry is unavailable")
        }
        let entry = archive.entries[index]
        guard entry.contentType != .fileReference else {
            throw PluginHostServiceError.unavailable("File references retain metadata only; source file contents are not copied")
        }
        let total = entry.byteCount ?? entry.text.utf8.count
        guard offset <= total else { throw PluginHostServiceError.invalidInput("Offset exceeds content size") }
        let data: Data
        if entry.byteCount != nil {
            let handle: FileHandle
            do { handle = try FileHandle(forReadingFrom: payloadURL(entry.id)) }
            catch { throw PluginHostServiceError.unavailable("Clipboard content is unavailable") }
            defer { try? handle.close() }
            try handle.seek(toOffset: UInt64(offset))
            data = try handle.read(upToCount: min(length, total - offset)) ?? Data()
        } else {
            data = Data(entry.text.utf8).subdata(in: offset..<min(total, offset + length))
        }
        let end = offset + data.count
        return ClipboardHistoryContentChunk(data: data, offset: offset, nextOffset: end < total ? end : nil, totalBytes: total)
    }

    public func restoration(copyID: UUID,
                            dataTypes: [String] = ClipboardContent.ContentType.allNames) throws -> [ClipboardHistoryRestoredItem] {
        try requirePreparedHistory()
        return try transactions.sync { try performRestoration(copyID: copyID, dataTypes: dataTypes) }
    }

    private func performRestoration(copyID: UUID, dataTypes: [String]) throws -> [ClipboardHistoryRestoredItem] {
        lock.lock(); defer { lock.unlock() }
        try expire()
        var items: [Int: ClipboardHistoryRestoredItem] = [:]
        for entry in archive.entries where entry.groupID == copyID && dataTypes.contains(entry.contentType.rawValue) {
            var item = items[entry.itemIndex ?? 0] ?? ClipboardHistoryRestoredItem(representations: [])
            if entry.contentType == .fileReference {
                guard let reference = archive.references?[entry.id.uuidString], reference.unavailableReason == nil else { continue }
                item.representations.append(.init(format: "public.file-url", data: Data(reference.url.absoluteString.utf8)))
            } else {
                let data: Data
                if entry.byteCount != nil {
                    guard let payload = try? Data(contentsOf: payloadURL(entry.id)) else { continue }
                    data = payload
                } else {
                    data = Data(entry.text.utf8)
                }
                // Text flavors were all retained as UTF-8, so keep only the first.
                let format = entry.format ?? "public.utf8-plain-text"
                for format in entry.contentType == .url ? [format, "public.url"] : [format]
                    where !item.representations.contains(where: { $0.format == format }) {
                    item.representations.append(.init(format: format, data: data))
                }
            }
            items[entry.itemIndex ?? 0] = item
        }
        let restored = items.sorted { $0.key < $1.key }.map(\.value).filter { !$0.representations.isEmpty }
        guard !restored.isEmpty else { throw PluginHostServiceError.unavailable("Clipboard entry is unavailable") }
        return restored
    }

    public func query(dataTypes: [String] = ClipboardContent.ContentType.allNames, offset: Int = 0) throws -> ClipboardHistorySnapshot {
        try requirePreparedHistory()
        return try transactions.sync { try performQuery(dataTypes: dataTypes, offset: offset, forWindow: false) }
    }

    public func queryForWindow(offset: Int = 0) throws -> ClipboardHistorySnapshot {
        try requirePreparedHistory()
        return try transactions.sync {
            try performQuery(dataTypes: ClipboardContent.ContentType.allNames, offset: offset, forWindow: true)
        }
    }

    private func performQuery(dataTypes: [String], offset: Int, forWindow: Bool) throws -> ClipboardHistorySnapshot {
        lock.lock(); defer { lock.unlock() }
        let cutoff = try expire()
        let start = max(0, offset)
        let types = dataTypes == ClipboardContent.ContentType.allNames
            ? nil : Set(dataTypes.compactMap(ClipboardContent.ContentType.init(rawValue:)))
        let order = forWindow ? windowOrder : nil
        // A personal pin never extends a Plugin's access, even at a known offset.
        let hideExpired = !forWindow && archive.pinnedCopyIDs != nil
        let filtered = types != nil || hideExpired
        var skip = filtered ? start : 0
        let encoder = JSONEncoder()
        var entries: [ClipboardHistoryEntry] = []
        var bytes = 0
        var copyCount = 0
        var currentCopyID: UUID?
        var groupStart = 0
        var nextOffset: Int?
        var continuingCopyID: UUID?
        for position in archive.entries.indices.dropFirst(filtered ? 0 : start) {
            let index = order?[position] ?? position
            if hideExpired, archive.entries[index].copiedAt <= cutoff { continue }
            if let types, !types.contains(archive.entries[index].contentType) { continue }
            if skip > 0 { skip -= 1; continue }
            var entry = archive.entries[index]
            let copyID = entry.groupID
            if copyID != currentCopyID {
                guard copyCount < ClipboardHistoryBudgets.maximumCopiesPerPage else {
                    nextOffset = start + entries.count
                    break
                }
                copyCount += 1
                currentCopyID = copyID
                groupStart = entries.count
            }
            if entry.byteCount == nil, entry.contentType != .fileReference {
                entry.byteCount = entry.text.utf8.count
                entry.format = entry.format ?? "public.utf8-plain-text"
                if entry.contentType == .richText {
                    entry.text = OfflineClipboardPreview.text(Data(entry.text.utf8.prefix(ClipboardHistoryBudgets.contentChunkLookaheadBytes)), format: entry.format ?? "") ?? "Rich text"
                }
            }
            entry.text = OfflineClipboardPreview.boundedPrefix(entry.text, bytes: ClipboardHistoryBudgets.previewBytes(for: entry.contentType))
            if var metadata = entry.fileReference {
                if let reference = archive.references?[entry.id.uuidString] {
                    metadata.unavailableReason = reference.unavailableReason
                    if metadata.unavailableReason != nil || FileReference(url: reference.url).modifiedAt != reference.modifiedAt {
                        entry.imagePreview = nil
                    }
                } else {
                    metadata.unavailableReason = "Reference metadata is unavailable. Copy the file again."
                    entry.imagePreview = nil
                }
                entry.fileReference = metadata
            }
            // A file can move or change between queries without an archive commit.
            let distance = archive.entries.endIndex - index
            let size: Int
            if let known = encodedSizesFromEnd[distance] {
                size = known
            } else {
                size = try encoder.encode(entry).count
                if entry.fileReference == nil { encodedSizesFromEnd[distance] = size }
            }
            if bytes + size > ClipboardHistoryBudgets.maximumPageBytes {
                // Defer the whole group unless it alone exceeds the wire budget.
                if groupStart > 0 {
                    entries.removeSubrange(groupStart...)
                } else if entries.last?.copyID == entry.copyID {
                    continuingCopyID = entry.copyID
                }
                nextOffset = start + entries.count
                break
            }
            entries.append(entry)
            bytes += size
        }
        let pins = forWindow ? archive.pinnedCopyIDs?.intersection(entries.lazy.map(\.groupID)) ?? [] : []
        let oldest = pins.isEmpty ? entries.lazy.map(\.copiedAt).min()
            : entries.lazy.filter { !pins.contains($0.groupID) }.map(\.copiedAt).min()
        return ClipboardHistorySnapshot(pinnedCopyIDs: pins,
            state: !archive.enabled ? .off : archive.paused ? .paused : .collecting,
            entries: entries, nextOffset: nextOffset,
            expiresAt: oldest?.addingTimeInterval(Double(archive.retentionDays) * 86_400),
            continuingCopyID: continuingCopyID)
    }

    private func performTurnOff(deleteEntries: Bool) throws {
        lock.lock(); defer { lock.unlock() }
        var next = archive
        next.enabled = false
        next.paused = false
        if deleteEntries { next.entries = []; next.clearedEntries = nil }
        try persist(next)
    }

    private func performClear() throws {
        lock.lock(); defer { lock.unlock() }
        var next = archive
        next.clearedEntries = archive.entries.isEmpty ? nil : archive.entries
        next.entries = []
        try persist(next)
    }

    private func performRestoreCleared() throws {
        lock.lock(); defer { lock.unlock() }
        guard let cleared = archive.clearedEntries else { return }
        var next = archive
        let fingerprints = next.copyFingerprints ?? [:]
        var current: [String: UUID] = [:]
        for entry in next.entries {
            if let copyID = entry.copyID, let fingerprint = fingerprints[copyID.uuidString] {
                current[fingerprint] = copyID
            }
        }
        next.entries += cleared.filter { entry in
            guard let fingerprint = entry.copyID.flatMap({ fingerprints[$0.uuidString] }),
                  let replacement = current[fingerprint] else { return true }
            if archive.pinnedCopyIDs?.contains(entry.groupID) == true {
                next.pinnedCopyIDs?.insert(replacement)
            }
            return false
        }
        next.clearedEntries = nil
        try persist(next)
    }

    private func performDiscardCleared() throws {
        lock.lock(); defer { lock.unlock() }
        guard archive.clearedEntries != nil else { return }
        var next = archive
        next.clearedEntries = nil
        try persist(next)
    }

    private func performDelete(_ copyIDs: Set<UUID>) throws {
        lock.lock(); defer { lock.unlock() }
        var next = archive
        next.entries.removeAll { copyIDs.contains($0.groupID) }
        guard next.entries.count != archive.entries.count else { return }
        try persist(next)
    }

    private func performSetPinned(_ pinned: Bool, copyIDs: Set<UUID>, allowUndo: Bool) throws {
        lock.lock(); defer { lock.unlock() }
        let cutoff = try expire()
        guard copyIDs.isSubset(of: archive.entries.lazy.map(\.groupID)) else {
            throw PluginHostServiceError.unavailable("Clipboard entry is unavailable")
        }
        let previous = archive.pinnedCopyIDs ?? []
        var pins = pinned ? previous.union(copyIDs) : previous.subtracting(copyIDs)
        guard pins != previous else { return }
        var next = archive
        if !pinned {
            // An overdue item cannot return to the ordinary list. Keep its original
            // pin with the cleared copy until Undo restores or discards the group.
            var expired: [ClipboardHistoryEntry] = []
            next.entries.removeAll { entry in
                guard entry.copiedAt <= cutoff, copyIDs.contains(entry.groupID) else { return false }
                if allowUndo {
                    expired.append(entry)
                    pins.insert(entry.groupID)
                }
                return true
            }
            if !expired.isEmpty { next.clearedEntries = expired }
        }
        next.pinnedCopyIDs = pins.isEmpty ? nil : pins
        // Pin metadata never changes a representation's encoded size or storage order.
        let retainedSizes = next.entries.count == archive.entries.count ? encodedSizesFromEnd : [:]
        try persist(next)
        encodedSizesFromEnd = retainedSizes
    }

    private var retentionCutoff: Date { now().addingTimeInterval(-Double(archive.retentionDays) * 86_400) }

    private struct DirectoryVersion: Equatable {
        let inode: ino_t
        let seconds: time_t
        let nanoseconds: Int

        init?(_ directory: URL) {
            var info = stat()
            guard stat(directory.path, &info) == 0 else { return nil }
            inode = info.st_ino
            seconds = info.st_mtimespec.tv_sec
            nanoseconds = info.st_mtimespec.tv_nsec
        }
    }

    private enum Access { case opening, observation, read }

    @discardableResult
    private func expire(on access: Access = .read) throws -> Date {
        let cutoff = retentionCutoff
        guard access == .opening || cleanupPending || oldestUnpinnedCopy.map({ $0 <= cutoff }) == true else {
            // Idle pasteboard observations must not poll the filesystem.
            if access == .read, DirectoryVersion(directory) != cleanDirectory
                || DirectoryVersion(payloadDirectory) != cleanPayloadDirectory {
                try removeUnreferencedPayloads()
            }
            return cutoff
        }
        // Older grouped archives could timestamp each representation separately.
        // Use the earliest member: never extend retention, even for a query whose
        // type scope hides that member. Persist normalization before publication.
        var copyTimes: [UUID: Date] = [:]
        for entry in archive.entries {
            if let id = entry.copyID {
                copyTimes[id] = min(copyTimes[id] ?? entry.copiedAt, entry.copiedAt)
            }
        }
        var next = archive
        var changed = false
        next.entries = archive.entries.compactMap { entry in
            let copiedAt = entry.copyID.flatMap { copyTimes[$0] } ?? entry.copiedAt
            guard copiedAt > cutoff || archive.pinnedCopyIDs?.contains(entry.groupID) == true else {
                changed = true
                return nil
            }
            var entry = entry
            if entry.copiedAt != copiedAt {
                entry.copiedAt = copiedAt
                changed = true
            }
            return entry
        }
        if changed {
            try persist(next)
        } else {
            // Retry filesystem cleanup even when an earlier index already committed.
            try removeUnreferencedPayloads()
        }
        return cutoff
    }

    @discardableResult
    private func persist(_ next: Archive, session: ObservationSession? = nil) throws -> Bool {
        cleanupPending = true
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        var next = next
        if next.entries.isEmpty { next.markdownClassificationVersion = 1; next.plainPreviewVersion = 1; next.imageNumberingVersion = 1 }
        let kept = next.entries + (next.clearedEntries ?? [])
        if let pins = next.pinnedCopyIDs {
            let keptPins = pins.intersection(kept.lazy.map(\.groupID))
            next.pinnedCopyIDs = keptPins.isEmpty ? nil : keptPins
        }
        if let references = next.references, !references.isEmpty {
            let retainedIDs = Set(kept.lazy.map { $0.id.uuidString })
            next.references = references.filter { retainedIDs.contains($0.key) }
        }
        if let fingerprints = next.copyFingerprints, !fingerprints.isEmpty {
            let retainedCopies = Set(kept.lazy.compactMap { $0.copyID?.uuidString })
            next.copyFingerprints = fingerprints.filter { retainedCopies.contains($0.key) }
        }
        let stagedURL = fileURL.appendingPathExtension("pending-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: stagedURL) }
        try writeFile(JSONEncoder().encode(next), stagedURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stagedURL.path)
        // Encoding and writing can be arbitrarily slow. Only the final rename and
        // publication share the lifecycle lock with invalidation, closing the
        // check/commit gap without holding that lock during bulk I/O.
        lifecycleLock.lock()
        if let session, session.generation != collectionGeneration {
            lifecycleLock.unlock()
            return false
        }
        guard rename(stagedURL.path, fileURL.path) == 0 else {
            let code = errno
            lifecycleLock.unlock()
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        archive = next
        if next.entries.isEmpty { historyReady = true; historyPreparationFailed = false }
        committedSettings = Self.settingsSnapshot(next)
        lifecycleLock.unlock()
        try removeUnreferencedPayloads()
        return true
    }

    private func removeUnreferencedPayloads() throws {
        cleanupPending = true
        // Take versions before listing. A file added during the scan must
        // invalidate it, even when the scan itself removed other files.
        let directoryVersion = DirectoryVersion(directory)
        let payloadVersion = DirectoryVersion(payloadDirectory)
        // Staged indexes contain sensitive previews too. A process can exit
        // between staging and rename; reclaim those independently of payloads.
        if FileManager.default.fileExists(atPath: directory.path) {
            let prefix = fileURL.lastPathComponent + ".pending-"
            for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) where name.hasPrefix(prefix) {
                try FileManager.default.removeItem(at: directory.appendingPathComponent(name))
            }
        }
        if FileManager.default.fileExists(atPath: payloadDirectory.path) {
            let kept = archive.entries + (archive.clearedEntries ?? [])
            let retained = Set(kept.lazy.filter { $0.byteCount != nil }.map { $0.id.uuidString })
            for name in try FileManager.default.contentsOfDirectory(atPath: payloadDirectory.path) where !retained.contains(name) {
                try FileManager.default.removeItem(at: payloadDirectory.appendingPathComponent(name))
            }
        }
        updateWindowOrderAndExpiry()
        cleanDirectory = directoryVersion
        cleanPayloadDirectory = payloadVersion
        cleanupPending = false
    }

    private func updateWindowOrderAndExpiry() {
        guard let pins = archive.pinnedCopyIDs else {
            windowOrder = nil
            oldestUnpinnedCopy = archive.entries.lazy.map(\.copiedAt).min()
            return
        }
        // Partition once per archive change, before paging. The archive stays newest first.
        var pinned: [Int] = []
        var unpinned: [Int] = []
        var oldest: Date?
        for (index, entry) in archive.entries.enumerated() {
            if pins.contains(entry.groupID) {
                pinned.append(index)
            } else {
                unpinned.append(index)
                oldest = min(oldest ?? entry.copiedAt, entry.copiedAt)
            }
        }
        windowOrder = pinned + unpinned
        oldestUnpinnedCopy = oldest
    }
}
