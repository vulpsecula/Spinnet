import Foundation

public struct RememberedWindowFrames<Window: Hashable> {
    private struct Entry {
        let window: Window
        let original: WindowRect
        let applied: WindowRect
    }

    public let capacity: Int
    private var entries: [Entry] = []

    public init(capacity: Int = 50) {
        self.capacity = max(1, capacity)
    }

    public var windows: [Window] { entries.map(\.window) }

    public mutating func recordMove(of window: Window, from previous: WindowRect, to applied: WindowRect) {
        let existing = entries.firstIndex { $0.window == window }.map { entries.remove(at: $0) }
        let original = existing.map { Self.isUnmoved(previous, since: $0.applied) ? $0.original : previous } ?? previous
        entries.append(Entry(window: window, original: original, applied: applied))
        if entries.count > capacity {
            entries.removeFirst(entries.count - capacity)
        }
    }

    /// Applications round or nudge a frame after it is set, so a window within
    /// this many points of where Spinnet put it has not been moved since.
    public static var unmovedTolerance: Double { 2 }

    private static func isUnmoved(_ frame: WindowRect, since applied: WindowRect) -> Bool {
        [frame.x - applied.x, frame.y - applied.y, frame.width - applied.width, frame.height - applied.height]
            .allSatisfy { abs($0) <= unmovedTolerance }
    }

    public func frameToRestore(for window: Window) -> WindowRect? {
        entries.last { $0.window == window }?.original
    }

    public mutating func forget(_ window: Window) {
        entries.removeAll { $0.window == window }
    }

    public mutating func forget(where isGone: (Window) -> Bool) {
        entries.removeAll { isGone($0.window) }
    }
}

extension PluginHostServiceError {
    public static let nothingToRestoreReason = "Spinnet has not moved the focused window, so there is nothing to restore"
    public static let nothingToRestore = PluginHostServiceError.unavailable(nothingToRestoreReason)
}
