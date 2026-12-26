import Foundation

/// The key holds a credential's reference, never its secret, and nothing is
/// written to disk. Ask the cache only after checking the Plugin's authority
/// afresh.
public final class FetchedResponseCache {
    public static let lifetime: TimeInterval = 10 * 60

    public static let maximumAnswers = 50

    private struct Entry {
        let response: JSONValue
        let storedAt: TimeInterval
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private var order: [String] = []
    private let lifetime: TimeInterval
    private let limit: Int
    private let now: () -> TimeInterval

    public init(lifetime: TimeInterval = FetchedResponseCache.lifetime,
                limit: Int = FetchedResponseCache.maximumAnswers,
                now: @escaping () -> TimeInterval = { Date().timeIntervalSinceReferenceDate }) {
        self.lifetime = lifetime
        self.limit = limit
        self.now = now
    }

    static func key(pluginID: PluginID, request: JSONValue) -> String? {
        let encoder = JSONEncoder()
        // A dictionary has no order of its own, so the same request has to
        // encode the same way twice or nothing would ever be found again.
        encoder.outputFormatting = [.sortedKeys]
        guard let encoded = try? encoder.encode(request) else { return nil }
        return pluginID.rawValue + "\u{0}" + String(decoding: encoded, as: UTF8.self)
    }

    func response(for key: String) -> JSONValue? {
        lock.withLock {
            guard let entry = entries[key] else { return nil }
            guard now() - entry.storedAt < lifetime else {
                entries[key] = nil
                order.removeAll { $0 == key }
                return nil
            }
            return entry.response
        }
    }

    func store(_ response: JSONValue, for key: String) {
        lock.withLock {
            if entries[key] == nil { order.append(key) }
            entries[key] = Entry(response: response, storedAt: now())
            while order.count > limit, let oldest = order.first {
                order.removeFirst()
                entries[oldest] = nil
            }
        }
    }

    public func clear() {
        lock.withLock {
            entries = [:]
            order = []
        }
    }
}
