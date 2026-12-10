import Combine
import Foundation
import SpinnetCore

/// How much one Plugin keeps in Plugin Storage, and Clear Stored Data. It is
/// the Library's view of the store (ADR 0015): the Plugin keeps its data
/// without a Capability, so the user sees it here instead.
final class PluginStorageModel: ObservableObject {
    let pluginID: PluginID
    private let storage: PluginStorage
    @Published private(set) var usage: Int
    /// Why the last Clear Stored Data did not finish, if it did not.
    @Published private(set) var failure: String?

    init(pluginID: PluginID, storage: PluginStorage) {
        self.pluginID = pluginID
        self.storage = storage
        usage = storage.usage(of: pluginID)
    }

    var usageDescription: String {
        usage == 0 ? localized("Nothing stored") : ByteCountFormatter.string(fromByteCount: Int64(usage), countStyle: .file)
    }

    var canClear: Bool { usage > 0 }

    /// Reads the size again; the Plugin may have written since the sheet opened.
    func refresh() {
        usage = storage.usage(of: pluginID)
    }

    func clear() {
        do {
            try storage.clear(pluginID)
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
        refresh()
    }
}

/// The Stored Data section of a Plugin's Plugin Settings sheet.
