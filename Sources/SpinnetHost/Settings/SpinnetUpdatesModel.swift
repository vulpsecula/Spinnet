import AppKit
import Combine
import Foundation

/// A Spinnet newer than the running one, offered by Spinnet's feed.
struct SpinnetUpdate: Equatable {
    /// The release label shown to the user, such as 1.1.0 or 1.1.0-beta.2.
    let version: String
    /// The build number updates are compared by.
    let build: String
}

enum SpinnetUpdaterEvent {
    case found(SpinnetUpdate)
    case upToDate
    /// The user chose never to be offered the update found.
    case skipped
    /// Something the model reads from the updater changed.
    case settingsChanged
}

/// What finds and installs Spinnet updates; Sparkle, except in tests. It
/// keeps the automatic choices itself and calls back on the main thread.
protocol SpinnetUpdater: AnyObject {
    var onEvent: (SpinnetUpdaterEvent) -> Void { get set }
    var canCheck: Bool { get }
    var lastCheck: Date? { get }
    var checksAutomatically: Bool { get set }
    var installsAutomatically: Bool { get set }
    var allowsAutomaticInstallation: Bool { get }
    /// Whether pre-releases are offered too. The model keeps this choice.
    var receivesBetas: Bool { get set }
    func start()
    /// Checks at once, or brings forward the update already found.
    func checkForUpdates()
    /// Checks at once without opening a window.
    func checkInBackground()
}

/// Spinnet updates as About and the Status Item show them. A build without
/// an updater, which is every source build, only links to the releases page.
final class SpinnetUpdatesModel: ObservableObject {
    static let availableVersionKey = "spinnet-updates.available-version"
    static let availableBuildKey = "spinnet-updates.available-build"
    static let receivesBetasKey = "spinnet-updates.receives-betas"
    /// Kept by the release checks 1.0.0-beta.2 made instead of updating.
    static let retiredChecksAutomaticallyKey = "spinnet-releases.check-automatically"
    static let retiredKeys = [retiredChecksAutomaticallyKey, "spinnet-releases.last-check",
                              "spinnet-releases.available-version", "spinnet-releases.available-page"]
    static let releasesPage = URL(string: "https://github.com/vulpsecula/Spinnet/releases")!

    /// Shown until it is installed or skipped, also after a relaunch.
    @Published private(set) var available: SpinnetUpdate?
    @Published private(set) var isUpToDate = false

    var runningVersion = SpinnetReleaseLabel.current()
    var now: () -> Date = Date.init
    var openURL: (URL) -> Void = { NSWorkspace.shared.open($0) }

    private(set) var updater: SpinnetUpdater?
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    var updatesItself: Bool { updater != nil }

    /// Called once at launch, with nil for a source build.
    func start(_ updater: SpinnetUpdater?,
               runningBuild: String = SpinnetReleaseLabel.build() ?? "0") {
        guard let updater else { return }
        self.updater = updater
        if let version = defaults.string(forKey: Self.availableVersionKey),
           let build = defaults.string(forKey: Self.availableBuildKey),
           build.compare(runningBuild, options: .numeric) == .orderedDescending {
            available = SpinnetUpdate(version: version, build: build)
        } else {
            keep(nil)
        }
        updater.receivesBetas = receivesBetas
        updater.onEvent = { [weak self] in self?.handle($0) }
        updater.start()
        adoptRetiredChoice(updater)
    }

    /// Someone who had turned the daily check off keeps it off.
    private func adoptRetiredChoice(_ updater: SpinnetUpdater) {
        if defaults.object(forKey: Self.retiredChecksAutomaticallyKey) as? Bool == false {
            updater.checksAutomatically = false
        }
        Self.retiredKeys.forEach(defaults.removeObject(forKey:))
    }

    private func handle(_ event: SpinnetUpdaterEvent) {
        switch event {
        case .found(let update):
            isUpToDate = false
            keep(update)
        case .upToDate:
            isUpToDate = true
            keep(nil)
        case .skipped:
            keep(nil)
        case .settingsChanged:
            objectWillChange.send()
        }
    }

    private func keep(_ update: SpinnetUpdate?) {
        if available != update { available = update }
        defaults.set(update?.version, forKey: Self.availableVersionKey)
        defaults.set(update?.build, forKey: Self.availableBuildKey)
    }

    var canCheck: Bool { updater?.canCheck ?? false }

    var checksAutomatically: Bool {
        get { updater?.checksAutomatically ?? false }
        set { updater?.checksAutomatically = newValue; objectWillChange.send() }
    }

    var installsAutomatically: Bool {
        get { updater?.installsAutomatically ?? false }
        set { updater?.installsAutomatically = newValue; objectWillChange.send() }
    }

    /// Until the user chooses, a pre-release receives betas and a release
    /// does not.
    var receivesBetas: Bool {
        get {
            defaults.object(forKey: Self.receivesBetasKey) as? Bool ?? SpinnetReleaseLabel.isPreRelease(runningVersion)
        }
        set {
            guard let updater, newValue != receivesBetas else { return }
            defaults.set(newValue, forKey: Self.receivesBetasKey)
            updater.receivesBetas = newValue
            // What the last check found no longer answers for this choice.
            isUpToDate = false
            if !newValue, let available, SpinnetReleaseLabel.isPreRelease(available.version) { keep(nil) }
            objectWillChange.send()
            if updater.checksAutomatically { updater.checkInBackground() }
        }
    }

    var allowsAutomaticInstallation: Bool { updater?.allowsAutomaticInstallation ?? false }

    /// Check Now, and Update… for the update already found.
    func checkForUpdates() { updater?.checkForUpdates() }

    func openReleases() { openURL(Self.releasesPage) }

    var summary: String {
        guard updatesItself else { return localized("This source build does not update itself.") }
        if let available { return localized("Spinnet \(available.version) is available.") }
        if isUpToDate { return localized("Spinnet \(runningVersion) is up to date.") }
        return lastCheckText == nil ? localized("Not checked yet.") : localized("Spinnet \(runningVersion)")
    }

    var lastCheckText: String? {
        guard let last = updater?.lastCheck else { return nil }
        let relative = min(last, now()).formatted(.relative(presentation: .named).locale(HostLocalization.locale))
        return localized("Last checked \(relative)")
    }

    var accessibleNames: [String] {
        guard updatesItself else { return [summary, localized("View Releases")] }
        return [localized("Check for Spinnet updates automatically"),
                localized("Download and install Spinnet updates automatically"),
                localized("Receive beta updates"), summary,
                available == nil ? localized("Check Now for Spinnet updates") : localized("Update Spinnet…")]
    }
}
