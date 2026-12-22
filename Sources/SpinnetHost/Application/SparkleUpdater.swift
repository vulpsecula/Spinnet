import AppKit
import Sparkle
import SpinnetCore

/// Sparkle behind `SpinnetUpdater`: it reads Spinnet's signed feed, and
/// downloads, verifies and installs an update with its own windows. A
/// scheduled check never opens one: the update is shown in the Status Item
/// and on About until the user asks for it.
final class SparkleUpdater: NSObject, SpinnetUpdater {
    var onEvent: (SpinnetUpdaterEvent) -> Void = { _ in }

    private let releaseLabel: String
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: self
    )
    private var updater: SPUUpdater { controller.updater }
    private var observations: [NSKeyValueObservation] = []

    /// Nil unless `bundle` names a feed, which only a released Official
    /// Build does: a source build must not be replaced by an Official one.
    init?(bundle: Bundle = .main) {
        guard bundle.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return nil } // Not localized: an Info.plist key
        releaseLabel = SpinnetReleaseLabel.current(in: bundle)
        super.init()
    }

    func start() {
        observations = [
            updater.observe(\.canCheckForUpdates) { [weak self] _, _ in self?.onEvent(.settingsChanged) },
            updater.observe(\.automaticallyChecksForUpdates) { [weak self] _, _ in self?.onEvent(.settingsChanged) },
            updater.observe(\.automaticallyDownloadsUpdates) { [weak self] _, _ in self?.onEvent(.settingsChanged) }
        ]
        do { try updater.start() } catch {
            HostLog.lifecycle.error("Spinnet updates could not start: \(error.localizedDescription, privacy: .public)")
        }
        onEvent(.settingsChanged)
    }

    var canCheck: Bool { updater.canCheckForUpdates }
    var lastCheck: Date? { updater.lastUpdateCheckDate }
    var checksAutomatically: Bool {
        get { updater.automaticallyChecksForUpdates }
        set { updater.automaticallyChecksForUpdates = newValue }
    }
    var installsAutomatically: Bool {
        get { updater.automaticallyDownloadsUpdates }
        set { updater.automaticallyDownloadsUpdates = newValue }
    }
    var allowsAutomaticInstallation: Bool { updater.allowsAutomaticUpdates }

    var receivesBetas = false

    func checkForUpdates() { updater.checkForUpdates() }
    func checkInBackground() { updater.checkForUpdatesInBackground() }
}

extension SparkleUpdater: SPUUpdaterDelegate {
    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        receivesBetas ? [SpinnetReleaseLabel.betaChannel] : []
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        onEvent(.found(SpinnetUpdate(version: item.displayVersionString, build: item.versionString)))
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        onEvent(.upToDate)
    }

    func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice, forUpdate updateItem: SUAppcastItem,
                 state: SPUUserUpdateState) {
        if choice == .skip { onEvent(.skipped) }
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        onEvent(.settingsChanged)
    }
}

extension SparkleUpdater: SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        update.isCriticalUpdate
    }

    func standardUserDriverRequestsVersionDisplayer() -> SUVersionDisplay? { self }
}

/// Betas of one Host version differ only in their release label, which the
/// feed carries as the update's version.
extension SparkleUpdater: SUVersionDisplay {
    func formatUpdateVersion(fromUpdate update: SUAppcastItem,
                             andBundleDisplayVersion inOutBundleDisplayVersion: AutoreleasingUnsafeMutablePointer<NSString>,
                             withBundleVersion bundleVersion: String) -> String {
        inOutBundleDisplayVersion.pointee = releaseLabel as NSString
        return update.displayVersionString
    }

    func formatBundleDisplayVersion(_ bundleDisplayVersion: String, withBundleVersion bundleVersion: String,
                                    matchingUpdate: SUAppcastItem?) -> String {
        releaseLabel
    }
}
