import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum PageImageBudgets {
    public static let maximumImageBytes = 1_048_576
    public static let maximumSourcePixels = 4_194_304
    public static let maximumSourceEdge = 4_096
    public static let maximumImagesPerPage = 8
    public static let maximumConcurrentLoads = 4
    public static let maximumDecodedBytes = 16 * 1_048_576
    public static var loadDeadline: TimeInterval { ScriptedActionBudgets.hostFetchedSectionDeadline }
    public static let formats: [UTType] = [.png, .jpeg]
}

public enum PageImageState: Equatable {
    case loading
    case loaded(CGImage)
    case failed(String)
}

/// Scaled down as it is decoded, so the full-size bitmap is never held.
public enum PageImageDecoder {
    public static func decode(_ data: Data, maximumPixelSize: Int) throws -> CGImage {
        guard data.count <= PageImageBudgets.maximumImageBytes else { throw tooLarge }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source).map({ UTType($0 as String) }) ?? nil,
              PageImageBudgets.formats.contains(where: { type.conforms(to: $0) }) else {
            throw PluginHostServiceError.failed("The image is not a PNG or JPEG")
        }
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0 else {
            throw PluginHostServiceError.failed("The image cannot be read")
        }
        guard width <= PageImageBudgets.maximumSourceEdge, height <= PageImageBudgets.maximumSourceEdge,
              width * height <= PageImageBudgets.maximumSourcePixels else {
            throw PluginHostServiceError.failed("The image is larger than \(PageImageBudgets.maximumSourcePixels) pixels "
                + "or \(PageImageBudgets.maximumSourceEdge) pixels on a side")
        }
        let edge = max(1, min(maximumPixelSize, max(width, height)))
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: edge
        ] as CFDictionary) else {
            throw PluginHostServiceError.failed("The image cannot be read")
        }
        return image
    }

    static let tooLarge = PluginHostServiceError.failed("The image exceeds \(PageImageBudgets.maximumImageBytes) bytes")

    public static func cost(of image: CGImage) -> Int { image.bytesPerRow * image.height }
}

/// The file reached, links followed, must still be inside the package: an Image
/// Source never reads anywhere else.
public enum PluginPackageResource {
    public static func read(_ path: String, in root: URL, maximumBytes: Int = PageImageBudgets.maximumImageBytes) throws -> Data {
        guard PluginImageSource.isValidResourcePath(path) else {
            throw PluginHostServiceError.failed("The image resource \(path) is not a PNG or JPEG path inside the package")
        }
        return try readChecked(path, in: root, maximumBytes: maximumBytes)
    }

    static func readChecked(_ path: String, in root: URL, maximumBytes: Int) throws -> Data {
        let base = root.resolvingSymlinksInPath().standardizedFileURL
        let file = base.appendingPathComponent(path).resolvingSymlinksInPath().standardizedFileURL
        guard file.path.hasPrefix(base.path.hasSuffix("/") ? base.path : base.path + "/") else {
            throw PluginHostServiceError.failed("The image resource \(path) leads outside the package")
        }
        guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), values.isRegularFile == true else {
            throw PluginHostServiceError.failed("The image resource \(path) is not in the package")
        }
        let tooLarge = PluginHostServiceError.failed("The image exceeds \(maximumBytes) bytes")
        guard (values.fileSize ?? 0) <= maximumBytes else { throw tooLarge }
        // Read at most one byte past the budget, whatever size the file
        // claimed or has grown to since.
        let data: Data
        do {
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            data = try handle.read(upToCount: maximumBytes + 1) ?? Data()
        } catch {
            throw PluginHostServiceError.failed("The image resource \(path) cannot be read")
        }
        guard data.count <= maximumBytes else { throw tooLarge }
        return data
    }
}

public extension PluginManifest {
    func refusal(toLoad source: PluginImageSource, for command: CommandID, addedHosts: [String] = []) -> String? {
        guard let host = source.host else { return nil }
        guard declares(.contactHTTPS, for: command), scope(for: .contactHTTPS) != nil else {
            return "Network access is not granted to this Plugin"
        }
        return contactableHTTPSHosts(addedHosts: addedHosts).contains(host) ? nil : refusalToContact(host)
    }
}

public protocol PluginPageImageProvider: AnyObject {
    var onChange: ((PluginID) -> Void)? { get set }
    func imagesPresented(_ requests: [PageImageRequest], in session: PluginViewSession)
    func state(of request: PageImageRequest, in session: PluginViewSession) -> PageImageState
    func retry(_ request: PageImageRequest, in session: PluginViewSession)
    func sessionEnded(_ session: PluginViewSession)
}

/// Confined to the main thread, like the sessions: only `load` and the decoding
/// run on `background`.
public final class PluginPageImages {
    public typealias Load = (ActionConfiguration, PluginImageSource, HostFetchedSections.Cancellation) throws -> Data
    public typealias Decode = (Data, Int) throws -> CGImage

    private enum Phase {
        case queued
        case loading
        case loaded(CGImage)
        case failed(String)
    }

    private final class Record {
        let token: Int
        var action: ActionConfiguration
        var phase: Phase
        let cancellation = HostFetchedSections.Cancellation()

        init(token: Int, action: ActionConfiguration, phase: Phase) {
            self.token = token
            self.action = action
            self.phase = phase
        }

        var state: PageImageState {
            switch phase {
            case .queued, .loading: return .loading
            case .loaded(let image): return .loaded(image)
            case .failed(let message): return .failed(message)
            }
        }
    }

    /// A kept picture belongs to the Command whose authority loaded it, so
    /// a handler of another Command never shows it without loading it
    /// under its own.
    private struct CacheKey: Hashable {
        let plugin: PluginID
        let command: CommandID
        let request: PageImageRequest
    }

    private let load: Load
    private let decode: Decode
    private let background: (@escaping () -> Void) -> Void
    private let executor: (@escaping () -> Void) -> Void
    private let maximumConcurrentLoads: Int
    private let maximumDecodedBytes: Int
    private var records: [PluginID: [PageImageRequest: Record]] = [:]
    private var queue: [(plugin: PluginID, request: PageImageRequest, token: Int)] = []
    private var cache: [CacheKey: (image: CGImage, cost: Int)] = [:]
    private var recency: [CacheKey] = []
    private var nextToken = 0
    public private(set) var runningLoads = 0
    public private(set) var mostLoadsAtOnce = 0
    public var onChange: ((PluginID) -> Void)?

    public init(load: @escaping Load, decode: @escaping Decode = PageImageDecoder.decode,
                background: @escaping (@escaping () -> Void) -> Void = {
                    DispatchQueue.global(qos: .userInitiated).async(execute: $0)
                },
                executor: @escaping (@escaping () -> Void) -> Void,
                maximumConcurrentLoads: Int = PageImageBudgets.maximumConcurrentLoads,
                maximumDecodedBytes: Int = PageImageBudgets.maximumDecodedBytes) {
        self.load = load
        self.decode = decode
        self.background = background
        self.executor = executor
        self.maximumConcurrentLoads = maximumConcurrentLoads
        self.maximumDecodedBytes = maximumDecodedBytes
    }

    public static let noRoom = "The open pages already show as many pictures as Spinnet holds; "
        + "close one and try again"

    public var decodedBytes: Int { cache.values.reduce(0) { $0 + $1.cost } }

    public func state(of request: PageImageRequest, for plugin: PluginID) -> PageImageState? {
        records[plugin]?[request]?.state
    }

    public func present(_ requests: [PageImageRequest], for plugin: PluginID, as action: ActionConfiguration) {
        var previous = records[plugin] ?? [:]
        var current: [PageImageRequest: Record] = [:]
        for request in requests where current[request] == nil {
            if let kept = previous[request], kept.action.commandID == action.commandID {
                previous.removeValue(forKey: request)
                kept.action = action
                current[request] = kept
                if case .loaded = kept.phase { touch(CacheKey(plugin: plugin, command: action.commandID, request: request)) }
                continue
            }
            nextToken += 1
            let key = CacheKey(plugin: plugin, command: action.commandID, request: request)
            if let cached = cache[key] {
                current[request] = Record(token: nextToken, action: action, phase: .loaded(cached.image))
                touch(key)
            } else {
                current[request] = Record(token: nextToken, action: action, phase: .queued)
                queue.append((plugin, request, nextToken))
            }
        }
        for dropped in previous.values { dropped.cancellation.cancel() }
        records[plugin] = current
        pump()
        onChange?(plugin)
    }

    public func retry(_ request: PageImageRequest, for plugin: PluginID, as action: ActionConfiguration) {
        guard let record = records[plugin]?[request], case .failed = record.phase else { return }
        nextToken += 1
        records[plugin]?[request] = Record(token: nextToken, action: action, phase: .queued)
        queue.append((plugin, request, nextToken))
        pump()
        onChange?(plugin)
    }

    public func end(plugin: PluginID) {
        for record in (records.removeValue(forKey: plugin) ?? [:]).values { record.cancellation.cancel() }
        queue.removeAll { $0.plugin == plugin }
        for key in cache.keys where key.plugin == plugin { cache.removeValue(forKey: key) }
        recency.removeAll { $0.plugin == plugin }
        onChange?(plugin)
    }

    private func pump() {
        while runningLoads < maximumConcurrentLoads, !queue.isEmpty {
            let next = queue.removeFirst()
            guard let record = records[next.plugin]?[next.request], record.token == next.token,
                  case .queued = record.phase else { continue }
            record.phase = .loading
            runningLoads += 1
            mostLoadsAtOnce = max(mostLoadsAtOnce, runningLoads)
            let action = record.action, cancellation = record.cancellation, request = next.request
            background { [weak self, load, decode, executor] in
                guard self != nil else { return }
                let result: Result<CGImage, Error>
                if cancellation.isCancelled {
                    result = .failure(PluginHostServiceError.failed("The image was cancelled"))
                } else {
                    result = Result { try decode(try load(action, request.source, cancellation), request.maximumPixelSize) }
                }
                executor { [weak self] in self?.finish(result, of: request, for: next.plugin, token: next.token) }
            }
        }
    }

    private func finish(_ result: Result<CGImage, Error>, of request: PageImageRequest, for plugin: PluginID, token: Int) {
        runningLoads -= 1
        defer { pump() }
        guard let record = records[plugin]?[request], record.token == token, case .loading = record.phase,
              !record.cancellation.isCancelled else { return }
        switch result {
        case .success(let image):
            if store(image, for: CacheKey(plugin: plugin, command: record.action.commandID, request: request)) {
                record.phase = .loaded(image)
            } else {
                record.phase = .failed(Self.noRoom)
            }
        case .failure(let error):
            record.phase = .failed(FetchedAnswer.message(for: error))
        }
        onChange?(plugin)
    }

    private func touch(_ key: CacheKey) {
        recency.removeAll { $0 == key }
        recency.append(key)
    }

    private var shownKeys: Set<CacheKey> {
        var keys = Set<CacheKey>()
        for (plugin, shown) in records {
            for (request, record) in shown {
                if case .loaded = record.phase {
                    keys.insert(CacheKey(plugin: plugin, command: record.action.commandID, request: request))
                }
            }
        }
        return keys
    }

    private func store(_ image: CGImage, for key: CacheKey) -> Bool {
        let cost = PageImageDecoder.cost(of: image)
        let shown = shownKeys
        let shownBytes = cache.filter { shown.contains($0.key) && $0.key != key }.reduce(0) { $0 + $1.value.cost }
        guard shownBytes + cost <= maximumDecodedBytes else { return false }
        cache[key] = (image, cost)
        touch(key)
        var total = decodedBytes
        for oldest in recency where total > maximumDecodedBytes && oldest != key && !shown.contains(oldest) {
            total -= cache.removeValue(forKey: oldest)?.cost ?? 0
        }
        recency.removeAll { cache[$0] == nil }
        return true
    }
}

extension PluginPageImages: PluginPageImageProvider {
    public func imagesPresented(_ requests: [PageImageRequest], in session: PluginViewSession) {
        present(requests, for: session.pluginID, as: session.action)
    }

    public func state(of request: PageImageRequest, in session: PluginViewSession) -> PageImageState {
        state(of: request, for: session.pluginID) ?? .loading
    }

    public func retry(_ request: PageImageRequest, in session: PluginViewSession) {
        retry(request, for: session.pluginID, as: session.action)
    }

    public func sessionEnded(_ session: PluginViewSession) {
        end(plugin: session.pluginID)
    }
}
