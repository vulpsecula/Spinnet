import AppKit
import SpinnetCore
import UniformTypeIdentifiers

/// Refuses to open a file a Plugin chose in an App that runs whatever it is
/// told to: a script opened in Terminal does anything, whatever the Plugin
/// declares (PluginAPI/reference/app-scripts.md).
struct PluginFileOpening {
    static let refusal = "Plugins cannot open files in Terminal and other Apps that run commands" // Not localized: a failure-record reason

    /// The bundle ID of the App that opens a file: the one named, or the
    /// default one.
    private let openingApp: (_ file: URL, _ application: String?) -> String?

    init(openingApp: @escaping (_ file: URL, _ application: String?) -> String? = { file, application in
        let app = application.map(AppKitHostCommandAdapter.applicationURL(for:))
            ?? NSWorkspace.shared.urlForApplication(toOpen: file)
        return app.flatMap { Bundle(url: $0)?.bundleIdentifier }
    }) {
        self.openingApp = openingApp
    }

    /// Why `url` is not opened, or nil when it may be. A folder opens
    /// anywhere, and an App on its own is only launched.
    func refusal(toOpen url: URL, in application: String?) -> String? {
        let target = Self.opened(by: url)
        let values = try? target.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        if values?.isDirectory == true, values?.isPackage != true { return nil }
        if application == nil, target.isApplication { return nil }
        guard let app = openingApp(target, application), RefusedApps.contains(app) else { return nil }
        return Self.refusal
    }

    /// What opens at `url`: what an alias or a symbolic link there points to.
    static func opened(by url: URL) -> URL {
        ((try? URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting])) ?? url).resolvingSymlinksInPath()
    }
}

extension URL {
    /// Whether an App is there, rather than another file or nothing.
    var isApplication: Bool {
        (try? resourceValues(forKeys: [.contentTypeKey]))?.contentType?.conforms(to: .application) == true
    }
}
