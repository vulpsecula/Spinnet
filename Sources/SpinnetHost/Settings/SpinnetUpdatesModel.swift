import AppKit
import Combine
import Foundation

struct SpinnetUpdate: Equatable {
    let version: String
    let build: String
}

enum SpinnetUpdaterEvent {
    case found(SpinnetUpdate)
    case upToDate
    case skipped
    case settingsChanged
}

protocol SpinnetUpdater: AnyObject {
    var onEvent: (SpinnetUpdaterEvent) -> Void { get set }
    var canCheck: Bool { get }
    var lastCheck: Date? { get }
    var checksAutomatically: Bool { get set }
    var installsAutomatically: Bool { get set }
    var allowsAutomaticInstallation: Bool { get }
    var receivesBetas: Bool { get set }
    func start()
    func checkForUpdates()
    func checkInBackground()
}

final class SpinnetUpdatesModel: ObservableObject {
    static let availableVersionKey = "spinnet-updates.available-version"
    static let availableBuildKey = "spinnet-updates.available-build"
    static let receivesBetasKey = "spinnet-updates.receives-betas"
    static let releasesPage = URL(string: "https://github.com/vulpsecula/Spinnet/releases")!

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

    var receivesBetas: Bool {
        get {
            defaults.object(forKey: Self.receivesBetasKey) as? Bool ?? SpinnetReleaseLabel.isPreRelease(runningVersion)
        }
        set {
            guard let updater, newValue != receivesBetas else { return }
            defaults.set(newValue, forKey: Self.receivesBetasKey)
            updater.receivesBetas = newValue
            isUpToDate = false
            if !newValue, let available, SpinnetReleaseLabel.isPreRelease(available.version) { keep(nil) }
            objectWillChange.send()
            if updater.checksAutomatically { updater.checkInBackground() }
        }
    }

    var allowsAutomaticInstallation: Bool { updater?.allowsAutomaticInstallation ?? false }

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
}
