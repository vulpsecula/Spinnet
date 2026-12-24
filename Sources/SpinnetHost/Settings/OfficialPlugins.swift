import Combine
import Foundation
import SpinnetCore

/// An Official Plugin the Welcome Guide offers: maintained in SpinnetPlugins
/// and, once installed, updated and removed like any other Plugin.
struct OfficialPlugin: Identifiable, Equatable {
    let id: PluginID
    let name: String
    /// One line saying what it does, in English: its catalog key.
    let summaryKey: String
    let updateSource: PluginUpdateSource
    /// Checked when the Welcome Guide offers it.
    let isStarter: Bool
    /// Part of the Starter Menu, which only a Ready-to-Use Preset can be.
    let inStarterMenu: Bool

    /// The icon the Plugin declares, until it is installed and shows its own;
    /// nil when that is a picture from its package.
    let symbolName: String?
    /// The System Permission its Menu Item waits for, where the guide's
    /// stage shows it.
    let systemPermission: PluginSystemPermission?
    /// What it does in the Welcome Guide's practice, if it takes part.
    let practice: Practice?

    enum Practice { case copy, paste }

    /// Its name as the installed Plugin gives it in the interface language.
    var title: String { localized(key: name) }
    /// One line saying what it does, in the interface language.
    var summary: String { localized(key: summaryKey) }
}

extension OfficialPlugin {
    /// The repository that publishes every Official Plugin.
    static let repository = "vulpsecula/SpinnetPlugins"

    /// The fixed list the Host offers. Adding one is a Host release. Names
    /// are the Plugins' own.
    static let all: [OfficialPlugin] = {
        let source = try! PluginUpdateSource(github: repository)
        func plugin(_ id: String, _ name: String, _ summary: String, symbol: String? = nil,
                    starter: Bool = false, menu: Bool = false, needs: PluginSystemPermission? = nil,
                    practice: Practice? = nil) -> OfficialPlugin {
            OfficialPlugin(id: PluginID(id), name: name, summaryKey: summary, updateSource: source,
                           isStarter: starter, inStarterMenu: menu, symbolName: symbol, systemPermission: needs, practice: practice)
        }
        return [
            plugin("com.spinnet.builtin.copy-selected-text", "Copy Selected Text", "Copies the selected text.", symbol: "doc.on.doc", starter: true, menu: true, needs: .accessibility, practice: .copy), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.builtin.cut", "Cut", "Cuts the selection.", symbol: "scissors", starter: true, menu: true, needs: .accessibility), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.builtin.paste", "Paste", "Pastes what is on the clipboard.", symbol: "doc.on.clipboard", starter: true, menu: true, needs: .accessibility, practice: .paste), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.builtin.open-application", "Open Application", "Opens an App you choose.", symbol: "app.dashed", starter: true), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.builtin.open-url", "Open URL", "Opens a web address you choose.", symbol: "link", starter: true), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.builtin.screenshot", "Screenshot", "Captures an area, a window or the full screen.", symbol: "camera.viewfinder", starter: true, menu: true, needs: .screenRecording), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.probe.current-app", "Current App", "Closes the current window or quits the Current App.", symbol: "macwindow", starter: true, menu: true, needs: .accessibility), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.coffee", "Keep Awake", "Keeps the Mac awake until stopped, for a while or while an App runs.", symbol: "cup.and.saucer", starter: true, menu: true), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.bob", "Bob", "Translates the selection, typed text, the clipboard or a capture with Bob."), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.clipboard-history", "Clipboard History", "Browses what you copied earlier.", symbol: "list.clipboard"), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.finder", "Finder", "Copies paths, opens folders in Terminal and more in Finder."), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.go-to-directory", "Go to Directory", "Goes to a folder in Finder, or in an Open or Save panel.", symbol: "arrowshape.turn.up.right"), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.google-chrome", "Google Chrome", "Copies links and handles tabs in Google Chrome."), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.homebrew", "Homebrew", "Shows, searches and updates Homebrew packages."), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.music", "Music", "Plays, pauses and skips songs in Music."), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.builtin.open-file", "Open File", "Opens a file you choose.", symbol: "doc"), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.builtin.open-folder", "Open Folder", "Opens a folder you choose.", symbol: "folder"), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.builtin.keyboard-shortcut", "Run Keyboard Shortcut", "Presses a keyboard shortcut you choose.", symbol: "command"), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.builtin.service", "Run macOS Service", "Runs a macOS Service you choose.", symbol: "gearshape.2"), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.builtin.run-shortcut", "Run Shortcut", "Runs a shortcut from the Shortcuts App.", symbol: "square.2.layers.3d"), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.safari", "Safari", "Copies links and handles tabs in Safari."), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.shottr", "Shottr", "Captures the screen with Shottr."), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.smart-jump", "Smart Jump", "Opens the link, path or search in the selected text.", symbol: "arrow.up.forward.app"), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.external.spotify", "Spotify", "Plays, pauses and skips songs in Spotify."), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.system-monitor", "System Monitor", "Shows how busy the Mac is.", symbol: "gauge.with.dots.needle.33percent"), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.translator", "Translator", "Translates the selection, typed text or the clipboard.", symbol: "character.bubble"), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.window-position", "Window Position", "Centres, maximises or moves the front window to one half.", symbol: "rectangle.split.2x1"), // Not localized: identifiers; the name and summary are catalog keys
        ]
    }()
}

extension OfficialPlugin {
    /// The Starter Menu's Plugins, in Slot order.
    static var starterMenu: [PluginID] { all.filter(\.inStarterMenu).map(\.id) }

    /// The two the Welcome Guide's practice runs.
    static let copySelectedText = plugin(for: .copy)
    static let paste = plugin(for: .paste)

    private static func plugin(for practice: Practice) -> PluginID {
        guard let plugin = all.first(where: { $0.practice == practice }) else {
            preconditionFailure("No Official Plugin for the practice") // Not localized: an internal invariant
        }
        return plugin.id
    }
}

/// The Welcome Guide's Official Plugins step: a checklist that installs each
/// checked Plugin's newest acceptable version from its Update Source with the
/// access it asks for, as allowing the Library's installation review would;
/// the step says access can be revoked in Plugin Settings. Each Plugin shows
/// its own progress and failure; placing the Starter Menu is the guide's.
final class OfficialPluginInstallModel: ObservableObject {
    enum State: Equatable {
        case notInstalled
        case downloading
        case installed
        case failed(String)
    }

    let plugins: [OfficialPlugin]
    @Published private var selection: Set<PluginID> = []
    @Published private var states: [PluginID: State] = [:]
    @Published private var reviews: [PendingPluginInstallation] = []

    var pendingReview: PendingPluginInstallation? { reviews.first }
    /// Every Plugin the user chose to install since the guide opened.
    private(set) var started: Set<PluginID> = []
    /// Every started install has installed, failed or been cancelled.
    var onInstallsDone: (() -> Void)?

    /// Finds the newest acceptable version at the Plugin's Update Source; it
    /// reaches the network.
    var lookUpRelease: ((OfficialPlugin) throws -> PluginReleaseLookup)?
    /// Where a lookup runs, off the main thread, and where its result lands.
    var runInBackground: (@escaping () -> Void) -> Void = { DispatchQueue.global(qos: .userInitiated).async(execute: $0) }
    var deliver: (@escaping () -> Void) -> Void = { DispatchQueue.main.async(execute: $0) }

    private let isInstalled: (PluginID) -> Bool
    /// The Library's installation review of a package.
    private let review: (URL) throws -> PluginInstallationReview
    /// The Library's install of a reviewed package, granting what it asked for.
    private let install: (PendingPluginInstallation) throws -> Void

    init(plugins: [OfficialPlugin] = OfficialPlugin.all, isInstalled: @escaping (PluginID) -> Bool,
         review: @escaping (URL) throws -> PluginInstallationReview,
         install: @escaping (PendingPluginInstallation) throws -> Void) {
        self.plugins = plugins
        self.isInstalled = isInstalled
        self.review = review
        self.install = install
        reset()
    }

    /// As the guide opens: the starter set that is not installed is checked.
    func reset() {
        guard !hasInstallsUnderWay else { return }
        states = [:]
        started = []
        selection = Set(plugins.filter { $0.isStarter && !isInstalled($0.id) }.map(\.id))
    }

    func state(for pluginID: PluginID) -> State {
        let state = states[pluginID]
        if state != .downloading, isInstalled(pluginID) { return .installed }
        return state == .installed ? .notInstalled : state ?? .notInstalled
    }

    /// Whether a started install is still preparing or awaiting review.
    var hasInstallsUnderWay: Bool {
        states.values.contains { $0 == .downloading }
    }

    func isSelected(_ pluginID: PluginID) -> Bool { selection.contains(pluginID) }

    func setSelected(_ selected: Bool, for pluginID: PluginID) {
        if selected { selection.insert(pluginID) } else { selection.remove(pluginID) }
    }

    /// Whether leaving the step has a checked Plugin to install.
    var canInstallSelected: Bool { plugins.contains { isSelected($0.id) && canStart($0.id) } }

    /// The guide's Continue on this step, which installs what is checked.
    var continueTitle: String {
        canInstallSelected ? localized("Install & Continue") : localized("Continue")
    }

    private func canStart(_ pluginID: PluginID) -> Bool {
        switch state(for: pluginID) {
        case .notInstalled, .failed: return true
        case .downloading, .installed: return false
        }
    }

    func installSelected() {
        for plugin in plugins where isSelected(plugin.id) { start(plugin) }
    }

    func retry(_ pluginID: PluginID) {
        guard let plugin = plugins.first(where: { $0.id == pluginID }) else { return }
        start(plugin)
    }

    private func start(_ plugin: OfficialPlugin) {
        guard canStart(plugin.id), let lookUpRelease else { return }
        started.insert(plugin.id)
        states[plugin.id] = .downloading
        runInBackground { [weak self] in
            let result = Result { try lookUpRelease(plugin) }
            self?.deliver { self?.finishLookup(of: plugin, result) }
        }
    }

    private func installEnded() {
        if !hasInstallsUnderWay { onInstallsDone?() }
    }

    private func finishLookup(of plugin: OfficialPlugin, _ result: Result<PluginReleaseLookup, Error>) {
        defer { installEnded() }
        do {
            let lookup = try result.get()
            guard let offer = lookup.offer else {
                let reason = lookup.refusals.first.map { localized("\($0.version) was refused: \($0.localizedReason)") }
                states[plugin.id] = .failed(HostLocalization.joiningSentences(
                    [localized("SpinnetPlugins has no release of \(plugin.title) that Spinnet can install.")] + [reason].compactMap { $0 }))
                return
            }
            let pending = PendingPluginInstallation(source: offer.packageURL, review: try review(offer.packageURL),
                                                    installationSource: .github(plugin.updateSource))
            guard pending.review.manifest.id == plugin.id else {
                throw PluginUpdateError.changedSinceCheck(HostText("The downloaded package changed.")) // Not localized: HostText is localized by localizedFailure
            }
            if pending.review.unmetPrerequisites.isEmpty {
                try finishInstall(pending)
            } else {
                reviews.append(pending)
            }
        } catch {
            states[plugin.id] = .failed(localizedFailure(error))
        }
    }

    func confirmReview(declining declined: Set<PluginCapability> = []) {
        guard let pending = pendingReview?.declining(declined) else { return }
        defer { installEnded() }
        let id = pending.review.manifest.id
        do {
            if isInstalled(id) {
                states[id] = .installed
            } else {
                guard try review(pending.source).matchesAccessReview(pending.review) else {
                    throw PluginUpdateError.changedSinceCheck(HostText("The downloaded package changed.")) // Not localized: HostText is localized by localizedFailure
                }
                try finishInstall(pending)
            }
        } catch {
            states[id] = .failed(localizedFailure(error))
        }
        reviews.removeFirst()
    }

    private func finishInstall(_ pending: PendingPluginInstallation) throws {
        try install(pending)
        states[pending.review.manifest.id] = .installed
    }

    func cancelReview() {
        guard let pending = pendingReview else { return }
        let id = pending.review.manifest.id
        states[id] = .notInstalled
        selection.remove(id)
        started.remove(id)
        reviews.removeFirst()
        installEnded()
    }

    /// The Plugins whose install failed, by name.
    var failedNames: [String] {
        plugins.filter { if case .failed = state(for: $0.id) { return true } else { return false } }.map(\.title)
    }

    /// Whether the Plugin is, or is about to be, there for the Menu.
    func isWanted(_ pluginID: PluginID) -> Bool {
        switch state(for: pluginID) {
        case .installed, .downloading: return true
        case .notInstalled, .failed: return isSelected(pluginID)
        }
    }

    /// What the step presents, for the Settings seam.
    var accessibleNames: [String] {
        var names: [String] = []
        for plugin in plugins {
            names.append(plugin.title)
            if case .failed = state(for: plugin.id) { names.append(localized("Retry \(plugin.title)")) }
        }
        names.append(localized("You can revoke access later in Plugin Settings."))
        return names
    }
}
