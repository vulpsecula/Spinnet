import Foundation
import SpinnetCore

/// Runs off the main thread while Spinnet runs: every saved file is replaced
/// whole when it changes, so a copy of each is consistent.
struct ConfigurationExporter {
    let dataDirectory: URL
    let defaults: UserDefaults
    var spinnetVersion = SpinnetReleaseLabel.current()
    var now: () -> Date = Date.init
    var homeDirectory = FileManager.default.homeDirectoryForCurrentUser

    private struct PackageGone: Error {}
    private let files = FileManager.default

    init(dataDirectory: URL, defaults: UserDefaults) {
        self.dataDirectory = dataDirectory
        self.defaults = defaults
    }

    func export(to destination: URL) throws {
        // Beside the destination, so the finished file takes its place in one
        // step.
        let workspace = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: destination, create: true)
        defer { try? files.removeItem(at: workspace) }
        let copy = workspace.appendingPathComponent("Copy", isDirectory: true) // Not localized: a folder name
        do {
            try collect(into: copy, leavingOutLostPackages: false)
        } catch {
            // A Plugin that was updated or removed meanwhile takes its
            // package with it.
            try? files.removeItem(at: copy)
            try collect(into: copy, leavingOutLostPackages: true)
        }
        let archive = workspace.appendingPathComponent("Archive") // Not localized: a file name
        try writeArchive(of: copy, to: archive)
        if files.fileExists(atPath: destination.path) {
            _ = try files.replaceItemAt(destination, withItemAt: archive)
        } else {
            try files.moveItem(at: archive, to: destination)
        }
    }

    private func writeArchive(of copy: URL, to archive: URL) throws {
        let paths = try ConfigurationFile.files(in: copy)
        var checksums: [String: String] = [:]
        for path in paths {
            checksums[path] = ConfigurationFile.checksum(of: try Data(contentsOf: copy.appendingPathComponent(path)))
        }
        let manifest = ConfigurationFile.Manifest(spinnetVersion: spinnetVersion, exportedAt: now(), files: checksums)
        try ZipArchive.write(
            [.init(path: ConfigurationFile.Name.manifest, content: .data(ConfigurationFile.encoder.encode(manifest)))]
                + paths.map { .init(path: $0, content: .file(copy.appendingPathComponent($0))) },
            to: archive, limits: ConfigurationFile.limits
        )
    }

    private func collect(into copy: URL, leavingOutLostPackages: Bool) throws {
        let saved = SavedDataFiles(directory: dataDirectory)
        let copied = SavedDataFiles(directory: copy)
        try files.createDirectory(at: copy, withIntermediateDirectories: true)
        for name in [SavedDataFiles.configuration, SavedDataFiles.pluginSettings] where saved.exists(name) {
            try files.copyItem(at: saved.url(name), to: copied.url(name))
        }
        try collectPlugins(from: saved, into: copied, leavingOutLostPackages: leavingOutLostPackages)
        try collectStorage(from: saved.url(SavedDataFiles.pluginStorage), into: copied.url(SavedDataFiles.pluginStorage))
        try collectIcons(from: saved, into: copied)
        try SavedPreferences(defaults: defaults).fileContents(homeDirectory: homeDirectory)
            .write(to: copied.url(ConfigurationFile.Name.preferences))
        let clipboard = try ClipboardHistoryStore.savedSettings(at: saved.clipboardHistoryFile) ?? .initial
        try ConfigurationFile.encoder.encode(ConfigurationFile.ClipboardPolicy(clipboard))
            .write(to: copied.url(ConfigurationFile.Name.clipboardHistory))
    }

    private func collectPlugins(from saved: SavedDataFiles, into copied: SavedDataFiles, leavingOutLostPackages: Bool) throws {
        var index = try saved.installedIndex()
        try files.createDirectory(at: copied.pluginsDirectory, withIntermediateDirectories: true)
        for (id, name) in index {
            let package = saved.pluginsDirectory.appendingPathComponent(name)
            guard SavedDataFiles.isPackageName(name), files.fileExists(atPath: package.path) else {
                guard leavingOutLostPackages else { throw PackageGone() }
                index.removeValue(forKey: id)
                continue
            }
            try files.copyItem(at: package, to: copied.pluginsDirectory.appendingPathComponent(name))
        }
        try ConfigurationFile.encoder.encode(index).write(to: copied.pluginsDirectory.appendingPathComponent(SavedDataFiles.installedIndex))
        let records = saved.pluginsDirectory.appendingPathComponent(SavedDataFiles.pluginRecords)
        if files.fileExists(atPath: records.path) {
            try files.copyItem(at: records, to: copied.pluginsDirectory.appendingPathComponent(SavedDataFiles.pluginRecords))
        }
        try HostPluginFiles(dataDirectory: copied.directory).saveConsents(saved.loadPlugins().grants.allConsents)
    }

    private func collectStorage(from storage: URL, into copy: URL) throws {
        guard files.fileExists(atPath: storage.path) else { return }
        for folder in try files.contentsOfDirectory(atPath: storage.path) where PluginStorage.isDigest(folder) {
            let source = storage.appendingPathComponent(folder, isDirectory: true)
            let target = copy.appendingPathComponent(folder, isDirectory: true)
            for name in try files.contentsOfDirectory(atPath: source.path) where PluginStorage.isDigest(name) {
                try files.createDirectory(at: target, withIntermediateDirectories: true)
                try files.copyItem(at: source.appendingPathComponent(name), to: target.appendingPathComponent(name))
            }
        }
    }

    private func collectIcons(from saved: SavedDataFiles, into copied: SavedDataFiles) throws {
        guard let configuration = try HostConfigurationStore(fileURL: saved.url(SavedDataFiles.configuration)).load() else { return }
        let pictures = MenuItemIconPictures(directory: saved.url(SavedDataFiles.icons))
        var titles: [String: String] = [:]
        for name in Set(configuration.menu.allItems.compactMap { $0.icon?.pictureName }) {
            guard let picture = pictures.url(of: name) else { continue }
            let folder = copied.url(SavedDataFiles.icons)
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            try files.copyItem(at: picture, to: folder.appendingPathComponent(name))
            titles[name] = pictures.title(of: name)
        }
        guard !titles.isEmpty else { return }
        try ConfigurationFile.encoder.encode(titles).write(to: copied.url(ConfigurationFile.Name.iconTitles))
    }
}
