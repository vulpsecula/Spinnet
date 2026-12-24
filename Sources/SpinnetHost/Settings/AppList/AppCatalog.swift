import AppKit
import SpinnetCore

/// An App the App list can offer: its name, and what identifies it.
struct ListedApp: Hashable, Identifiable {
    var name: String
    var bundleID: String?
    var url: URL?

    var id: String { bundleID?.lowercased() ?? url?.path ?? name }

    static func == (lhs: ListedApp, rhs: ListedApp) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// The App bundle at `url`.
    init(at url: URL) {
        let name = FileManager.default.displayName(atPath: url.path)
        self.init(name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name,
                  bundleID: Bundle(url: url)?.bundleIdentifier, url: url)
    }

    init(name: String, bundleID: String?, url: URL?) {
        self.name = name
        self.bundleID = bundleID
        self.url = url
    }

    /// The App with `bundleID` where it is installed, else its identifier
    /// alone.
    init(bundleID: String) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            self.init(at: url)
            self.bundleID = bundleID
        } else {
            self.init(name: bundleID, bundleID: bundleID, url: nil)
        }
    }

    var icon: NSImage? { url.map { NSWorkspace.shared.icon(forFile: $0.path) } }
}

/// The Apps on this Mac, for the App list: those running, those in the
/// Applications folders, and those the user chose in Finder from elsewhere.
final class AppCatalog {
    static let shared = AppCatalog()

    private static let chosenKey = "app-list.chosen-in-finder"
    private static let chosenLimit = 8

    private let defaults: UserDefaults
    private let readRunning: () -> [ListedApp]
    private let readInstalled: () -> [ListedApp]
    private let runInBackground: (@escaping () -> Void) -> Void
    private let deliver: (@escaping () -> Void) -> Void
    private(set) var installed: [ListedApp] = []

    init(defaults: UserDefaults = .standard, running: @escaping () -> [ListedApp] = AppCatalog.runningApps,
         installed: @escaping () -> [ListedApp] = AppCatalog.installedApps,
         runInBackground: @escaping (@escaping () -> Void) -> Void = { DispatchQueue.global(qos: .userInitiated).async(execute: $0) },
         deliver: @escaping (@escaping () -> Void) -> Void = { DispatchQueue.main.async(execute: $0) }) {
        self.defaults = defaults
        readRunning = running
        readInstalled = installed
        self.runInBackground = runInBackground
        self.deliver = deliver
    }

    var running: [ListedApp] { readRunning() }

    /// Reads the Applications folders again; the Apps read last time stay
    /// listed meanwhile.
    func refresh(completion: @escaping () -> Void) {
        runInBackground { [weak self, readInstalled] in
            let apps = readInstalled()
            self?.deliver {
                self?.installed = apps
                completion()
            }
        }
    }

    /// Apps chosen in Finder that are not in an Applications folder, newest
    /// first.
    var chosenInFinder: [ListedApp] {
        (defaults.stringArray(forKey: Self.chosenKey) ?? [])
            .filter { FileManager.default.fileExists(atPath: $0) }
            .map { ListedApp(at: URL(fileURLWithPath: $0)) }
            .filter { !installed.contains($0) }
    }

    func remember(_ app: ListedApp) {
        guard let path = app.url?.path else { return }
        let others = (defaults.stringArray(forKey: Self.chosenKey) ?? []).filter { $0 != path }
        defaults.set(Array(([path] + others).prefix(Self.chosenLimit)), forKey: Self.chosenKey)
    }

    /// Apps with a Dock icon, other than Spinnet, by name.
    static func runningApps() -> [ListedApp] {
        sorted(NSWorkspace.shared.runningApplications.compactMap { running in
            guard running.activationPolicy == .regular,
                  running.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                  let url = running.bundleURL else { return nil }
            return ListedApp(name: running.localizedName ?? url.deletingPathExtension().lastPathComponent,
                             bundleID: running.bundleIdentifier, url: url)
        })
    }

    /// Every App in the system's, the Mac's and the user's Applications
    /// folders and the folders right inside them.
    static func installedApps() -> [ListedApp] {
        let files = FileManager.default
        func contents(_ folder: URL) -> [URL] {
            (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
        }
        let roots = files.urls(for: .applicationDirectory, in: [.localDomainMask, .systemDomainMask, .userDomainMask])
        var apps: [ListedApp] = []
        for entry in roots.flatMap(contents) {
            if entry.pathExtension == "app" {
                apps.append(ListedApp(at: entry))
            } else if (try? entry.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                apps += contents(entry).filter { $0.pathExtension == "app" }.map(ListedApp.init(at:))
            }
        }
        return sorted(apps)
    }

    private static func sorted(_ apps: [ListedApp]) -> [ListedApp] {
        var seen = Set<ListedApp>()
        return apps.filter { seen.insert($0).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
