import Combine
import Foundation
import SpinnetCore

struct OfficialPlugin: Identifiable, Equatable {
    let id: PluginID
    let name: String
    let summaryKey: String
    let updateSource: PluginUpdateSource
    let isStarter: Bool
    let inStarterMenu: Bool

    let symbolName: String?
    let systemPermission: PluginSystemPermission?
    let practice: Practice?

    enum Practice { case copy, paste, openLink }

    let isForOneApp: Bool

    var title: String { localized(key: name) }
    var summary: String { localized(key: summaryKey) }
}

extension OfficialPlugin {
    static let repository = "vulpsecula/SpinnetPlugins"

    static let all: [OfficialPlugin] = {
        let source = try! PluginUpdateSource(github: repository)
        func plugin(_ id: String, _ name: String, _ summary: String, symbol: String? = nil,
                    starter: Bool = false, menu: Bool = false, needs: PluginSystemPermission? = nil,
                    practice: Practice? = nil, oneApp: Bool = false) -> OfficialPlugin {
            OfficialPlugin(id: PluginID(id), name: name, summaryKey: summary, updateSource: source,
                           isStarter: starter, inStarterMenu: menu, symbolName: symbol, systemPermission: needs, practice: practice, isForOneApp: oneApp)
        }
        return [
            plugin("com.spinnet.builtin.open-application", "Open Application", "Opens an App you choose.", symbol: "app.dashed", starter: true), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.builtin.open-url", "Open URL", "Opens a web address you choose.", symbol: "link", starter: true), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.builtin.screenshot", "Screenshot", "Captures an area, a window or the full screen.", symbol: "camera.viewfinder", starter: true, menu: true, needs: .screenRecording), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.clipboard-history", "Clipboard History", "Browses what you copied earlier.", symbol: "list.clipboard", starter: true, menu: true), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.finder", "Finder", "Copies paths, opens folders in Terminal and more in Finder.", starter: true, oneApp: true), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.go-to-directory", "Go to Directory", "Goes to a folder in Finder, or in an Open or Save panel.", symbol: "arrowshape.turn.up.right", starter: true), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.smart-jump", "Smart Jump", "Opens the link, path or search in the selected text.", symbol: "arrow.up.forward.app", starter: true, needs: .accessibility, practice: .openLink), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.window-position", "Window Position", "Centres, maximises or moves the front window to one half.", symbol: "rectangle.split.2x1", starter: true, menu: true, needs: .accessibility), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.bob", "Bob", "Translates the selection, typed text, the clipboard or a capture with Bob."), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.builtin.copy-selected-text", "Copy Selected Text", "Copies the selected text.", symbol: "doc.on.doc", needs: .accessibility, practice: .copy), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.probe.current-app", "Current App", "Closes the current window or quits the Current App.", symbol: "macwindow", needs: .accessibility), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.builtin.cut", "Cut", "Cuts the selection.", symbol: "scissors", needs: .accessibility), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.google-chrome", "Google Chrome", "Copies links and handles tabs in Google Chrome.", oneApp: true), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.homebrew", "Homebrew", "Shows, searches and updates Homebrew packages."), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.coffee", "Keep Awake", "Keeps the Mac awake until stopped, for a while or while an App runs.", symbol: "cup.and.saucer"), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.music", "Music", "Plays, pauses and skips songs in Music."), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.builtin.open-file", "Open File", "Opens a file you choose.", symbol: "doc"), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.builtin.open-folder", "Open Folder", "Opens a folder you choose.", symbol: "folder"), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.builtin.paste", "Paste", "Pastes what is on the clipboard.", symbol: "doc.on.clipboard", needs: .accessibility, practice: .paste), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.builtin.keyboard-shortcut", "Run Keyboard Shortcut", "Presses a keyboard shortcut you choose.", symbol: "command"), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.builtin.run-shortcut", "Run Shortcut", "Runs a shortcut from the Shortcuts App.", symbol: "square.2.layers.3d"), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.builtin.service", "Run macOS Service", "Runs a macOS Service you choose.", symbol: "gearshape.2"), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.safari", "Safari", "Copies links and handles tabs in Safari.", oneApp: true), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.shottr", "Shottr", "Captures the screen with Shottr."), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.external.spotify", "Spotify", "Plays, pauses and skips songs in Spotify."), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.system-monitor", "System Monitor", "Shows how busy the Mac is.", symbol: "gauge.with.dots.needle.33percent"), // Not localized: identifiers; the name and summary are catalog keys
            plugin("com.spinnet.translator", "Translator", "Translates the selection, typed text or the clipboard.", symbol: "character.bubble"), // Not localized: identifiers; the name and summary are catalog keys
        ]
    }()
}

extension OfficialPlugin {
    static var starterMenu: [PluginID] { all.filter(\.inStarterMenu).map(\.id) }

    static let copySelectedText = plugin(for: .copy)
    static let paste = plugin(for: .paste)
    static let smartJump = plugin(for: .openLink)

    private static func plugin(for practice: Practice) -> PluginID {
        guard let plugin = all.first(where: { $0.practice == practice }) else {
            preconditionFailure("No Official Plugin for the practice") // Not localized: an internal invariant
        }
        return plugin.id
    }
}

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
    @Published private(set) var pendingReview: [PendingPluginInstallation] = []
    private var downloaded: [PluginID: PendingPluginInstallation] = [:]
    private var goesOn = false
    private var generation = 0
    var onInstalled: (() -> Void)?

    var lookUpRelease: ((OfficialPlugin) throws -> PluginReleaseLookup)?
    var runInBackground: (@escaping () -> Void) -> Void = { DispatchQueue.global(qos: .userInitiated).async(execute: $0) }
    var deliver: (@escaping () -> Void) -> Void = { DispatchQueue.main.async(execute: $0) }

    private let installer: PluginInstaller

    init(plugins: [OfficialPlugin] = OfficialPlugin.all, installer: PluginInstaller) {
        self.plugins = plugins
        self.installer = installer
        reset()
    }

    func reset() {
        cancel()
        states = [:]
        selection = Set(plugins.filter { $0.isStarter && !installer.isInstalled($0.id) }.map(\.id))
    }

    func cancel() {
        generation += 1
        endInstalls { _ in .notInstalled }
        goesOn = false
    }

    func state(for pluginID: PluginID) -> State {
        let state = states[pluginID]
        if state != .downloading, installer.isInstalled(pluginID) { return .installed }
        return state == .installed ? .notInstalled : state ?? .notInstalled
    }

    var hasInstallsUnderWay: Bool {
        states.values.contains { $0 == .downloading }
    }

    func isSelected(_ pluginID: PluginID) -> Bool { selection.contains(pluginID) }

    func setSelected(_ selected: Bool, for pluginID: PluginID) {
        if selected { selection.insert(pluginID) } else { selection.remove(pluginID) }
    }

    var hasEveryStarter: Bool {
        plugins.allSatisfy { !$0.isStarter || state(for: $0.id) == .installed }
    }

    var canInstallSelected: Bool { !startable.isEmpty }

    private var startable: [OfficialPlugin] {
        plugins.filter { isSelected($0.id) && state(for: $0.id) == .notInstalled }
    }

    var continueTitle: String {
        canInstallSelected || hasInstallsUnderWay ? localized("Install & Continue") : localized("Continue")
    }

    func installSelected() {
        goesOn = true
        start(startable)
    }

    func retry(_ pluginID: PluginID) {
        guard case .failed = state(for: pluginID) else { return }
        start(plugins.filter { $0.id == pluginID })
    }

    func install(_ pluginID: PluginID) {
        switch state(for: pluginID) {
        case .notInstalled, .failed: start(plugins.filter { $0.id == pluginID })
        case .downloading, .installed: break
        }
    }

    private func start(_ chosen: [OfficialPlugin]) {
        guard let lookUpRelease else { return }
        let request = generation
        // All of them are under way before the first can end.
        for plugin in chosen { states[plugin.id] = .downloading }
        for plugin in chosen {
            runInBackground { [weak self] in
                let result = Result { try lookUpRelease(plugin) }
                self?.deliver {
                    guard let self, self.generation == request else { return }
                    self.finishLookup(of: plugin, result)
                }
            }
        }
    }

    private func finishLookup(of plugin: OfficialPlugin, _ result: Result<PluginReleaseLookup, Error>) {
        do {
            let lookup = try result.get()
            if let offer = lookup.offer {
                let pending = PendingPluginInstallation(source: offer.packageURL, review: try installer.review(offer.packageURL),
                                                        installationSource: .github(plugin.updateSource))
                guard pending.review.manifest.id == plugin.id else {
                    throw PluginInstaller.packageChanged
                }
                downloaded[plugin.id] = pending
            } else {
                let reason = lookup.refusals.first.map { localized("\($0.version) was refused: \($0.localizedReason)") }
                states[plugin.id] = .failed(HostLocalization.joiningSentences(
                    [localized("SpinnetPlugins has no release of \(plugin.title) that Spinnet can install.")] + [reason].compactMap { $0 }))
            }
        } catch {
            states[plugin.id] = .failed(localizedFailure(error))
        }
        reviewDownloads()
    }

    private func reviewDownloads() {
        guard plugins.allSatisfy({ states[$0.id] != .downloading || downloaded[$0.id] != nil }) else { return }
        guard !downloaded.isEmpty else {
            goesOn = false
            return
        }
        // Choosing a recommended Plugin in the guide agrees to its access.
        let asked = plugins.filter { !$0.isStarter }.compactMap { downloaded[$0.id] }
        if asked.contains(where: \.review.needsConfirmation) { pendingReview = asked } else { installDownloads() }
    }

    func confirmReview() {
        guard !pendingReview.isEmpty else { return }
        installDownloads()
    }

    private func installDownloads() {
        install(plugins.compactMap { downloaded[$0.id]?.agreed() })
    }

    func cancelReview() {
        guard !pendingReview.isEmpty else { return }
        endInstalls { _ in .notInstalled }
        goesOn = false
    }

    private func install(_ pending: [PendingPluginInstallation]) {
        var results: [PluginID: State] = [:]
        for candidate in pending {
            let id = candidate.review.manifest.id
            do {
                if !installer.isInstalled(id) { try installer.installDownloaded(candidate) }
                results[id] = .installed
            } catch {
                results[id] = .failed(localizedFailure(error))
            }
        }
        endInstalls { results[$0] ?? .notInstalled }
        guard goesOn else { return }
        goesOn = false
        if results.values.contains(.installed) { onInstalled?() }
    }

    private func endInstalls(_ result: (PluginID) -> State) {
        for (id, state) in states where state == .downloading { states[id] = result(id) }
        downloaded = [:]
        pendingReview = []
    }

    var failedNames: [String] {
        plugins.filter { if case .failed = state(for: $0.id) { return true } else { return false } }.map(\.title)
    }

    func isWanted(_ pluginID: PluginID) -> Bool {
        switch state(for: pluginID) {
        case .installed, .downloading: return true
        case .notInstalled, .failed: return isSelected(pluginID)
        }
    }
}
