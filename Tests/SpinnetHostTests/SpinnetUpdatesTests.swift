import AppKit
import Sparkle
import XCTest
@testable import SpinnetHost

final class RecordedSpinnetUpdater: SpinnetUpdater {
    var onEvent: (SpinnetUpdaterEvent) -> Void = { _ in }
    var canCheck = true
    var lastCheck: Date?
    var checksAutomatically = true
    var installsAutomatically = false
    var allowsAutomaticInstallation: Bool { checksAutomatically }
    var receivesBetas = false
    private(set) var backgroundChecks = 0
    private(set) var starts = 0
    private(set) var checks = 0
    func start() { starts += 1 }
    func checkForUpdates() { checks += 1 }
    func checkInBackground() { backgroundChecks += 1 }
}

final class SpinnetUpdatesTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!
    private let update = SpinnetUpdate(version: "1.0.0-beta.4", build: "1200")

    override func setUpWithError() throws {
        suite = "SpinnetUpdates." + UUID().uuidString
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    private func launch(build: String = "1100", version: String = "1.0.0-beta.3") -> (SpinnetUpdatesModel, RecordedSpinnetUpdater) {
        let model = SpinnetUpdatesModel(defaults: defaults), updater = RecordedSpinnetUpdater()
        model.runningVersion = version
        model.start(updater, runningBuild: build)
        return (model, updater)
    }

    func testAFoundUpdateIsKeptAcrossLaunchesUntilItsBuildRuns() {
        let (model, updater) = launch()
        updater.onEvent(.found(update))
        XCTAssertEqual(model.available, update)

        XCTAssertEqual(launch().0.available, update, "Still shown after a relaunch")
        XCTAssertNil(launch(build: "1200").0.available, "Gone once that build runs, though both are 1.0.0")
        XCTAssertNil(launch().0.available, "And forgotten")
    }

    func testBuildsAreComparedAsNumbers() {
        let (model, updater) = launch(build: "999")
        updater.onEvent(.found(update))
        XCTAssertEqual(model.available, update)
        XCTAssertEqual(launch(build: "999").0.available, update)
    }

    func testAnUpdateGoesWhenItIsSkippedOrNoLongerOffered() {
        for event in [SpinnetUpdaterEvent.skipped, .upToDate] {
            let (model, updater) = launch()
            updater.onEvent(.found(update))
            updater.onEvent(event)
            XCTAssertNil(model.available)
            XCTAssertNil(launch().0.available)
        }
    }

    func testTheSummarySaysWhatTheLastCheckFound() {
        let (model, updater) = launch()
        XCTAssertEqual(model.summary, "Not checked yet.")
        updater.onEvent(.upToDate)
        XCTAssertEqual(model.summary, "Spinnet 1.0.0-beta.3 is up to date.")
        updater.onEvent(.found(update))
        XCTAssertEqual(model.summary, "Spinnet 1.0.0-beta.4 is available.")
    }

    func testTurningTheRetiredDailyCheckOffIsHonouredOnce() {
        defaults.set(false, forKey: SpinnetUpdatesModel.retiredChecksAutomaticallyKey)
        XCTAssertFalse(launch().1.checksAutomatically)
        XCTAssertTrue(launch().1.checksAutomatically, "Afterwards only the updater's own setting counts")
    }

    func testASourceBuildOnlyLinksToTheReleasesPage() throws {
        XCTAssertNil(SparkleUpdater(bundle: Bundle(for: Self.self)), "No feed, no updater")
        let model = SpinnetUpdatesModel(defaults: defaults)
        var opened: [URL] = []
        model.openURL = { opened.append($0) }
        model.start(nil)

        let section = SpinnetUpdatesSectionView(updates: model)
        XCTAssertEqual(section.updateDescendants(of: NSSwitch.self), [])
        let button = try XCTUnwrap(section.updateDescendants(of: PanelPillButton.self).first)
        XCTAssertEqual(button.title, "View Releases")
        button.performClick(nil)
        XCTAssertEqual(opened, [SpinnetUpdatesModel.releasesPage])
        XCTAssertFalse(model.accessibleNames.contains("Check for Spinnet updates automatically"))
    }

    func testAutomaticInstallationNeedsAutomaticChecks() throws {
        let (model, updater) = launch()
        let section = SpinnetUpdatesSectionView(updates: model)
        let switches = section.updateDescendants(of: NSSwitch.self)
        XCTAssertEqual(switches.map(\.state), [.on, .off, .on])
        XCTAssertTrue(switches[1].isEnabled)

        switches[0].state = .off
        XCTAssertTrue(switches[0].sendAction(switches[0].action, to: switches[0].target))
        section.applyModelState()

        XCTAssertFalse(updater.checksAutomatically)
        XCTAssertFalse(switches[1].isEnabled)
    }

    func testTheStatusItemListsAnUpdateFirstAndOpensIt() throws {
        _ = NSApplication.shared
        let (model, updater) = launch()
        let controller = StatusItemController(openSettings: {}, quit: {}, updates: model)
        let title = "Spinnet 1.0.0-beta.4 Is Available"
        XCTAssertFalse(controller.makeMenu().items.map(\.title).contains(title))

        updater.onEvent(.found(update))

        let item = try XCTUnwrap(controller.makeMenu().items.first)
        XCTAssertEqual(item.title, title)
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(item.action), to: item.target, from: item))
        XCTAssertEqual(updater.checks, 1)
    }

    func testBetasFollowTheRunningVersionUntilTheUserChooses() {
        XCTAssertTrue(launch().1.receivesBetas)
        XCTAssertFalse(launch(version: "1.0.0").1.receivesBetas)

        launch(version: "1.0.0").0.receivesBetas = true
        XCTAssertTrue(launch(version: "1.0.0").1.receivesBetas)
        launch().0.receivesBetas = false
        XCTAssertFalse(launch().1.receivesBetas)
    }

    func testTurningBetasOffWithdrawsABetaButNotARelease() throws {
        for (version, kept) in [("1.0.0-beta.4", false), ("1.0.0", true)] {
            defaults.removeObject(forKey: SpinnetUpdatesModel.receivesBetasKey)
            let (model, updater) = launch()
            updater.onEvent(.found(SpinnetUpdate(version: version, build: "1200")))
            let section = SpinnetUpdatesSectionView(updates: model)
            let betas = section.updateDescendants(of: NSSwitch.self)[2]
            betas.state = .off
            XCTAssertTrue(betas.sendAction(betas.action, to: betas.target))

            XCTAssertFalse(updater.receivesBetas)
            XCTAssertEqual(model.available != nil, kept, version)
            XCTAssertEqual(launch().0.available != nil, kept, version)
            XCTAssertEqual(updater.backgroundChecks, 1)
        }
    }

    func testChoosingBetasDoesNotCheckWhenAutomaticChecksAreOff() {
        let (model, updater) = launch(version: "1.0.0")
        updater.checksAutomatically = false
        model.receivesBetas = true
        XCTAssertTrue(updater.receivesBetas)
        XCTAssertEqual(updater.backgroundChecks, 0)
    }

    /// Sparkle's delegate methods are optional, so one whose Swift name is
    /// slightly wrong compiles and is never called.
    func testSparkleFindsEveryDelegateMethodSpinnetImplements() {
        for selector in ["allowedChannelsForUpdater:", "updater:didFindValidUpdate:", "updaterDidNotFindUpdate:error:",
                         "updater:userDidMakeChoice:forUpdate:state:",
                         "updater:didFinishUpdateCycleForUpdateCheck:error:",
                         "supportsGentleScheduledUpdateReminders",
                         "standardUserDriverShouldHandleShowingScheduledUpdate:andInImmediateFocus:",
                         "standardUserDriverRequestsVersionDisplayer",
                         "formatUpdateDisplayVersionFromUpdate:andBundleDisplayVersion:withBundleVersion:",
                         "formatBundleDisplayVersion:withBundleVersion:matchingUpdate:"] {
            XCTAssertTrue(SparkleUpdater.instancesRespond(to: NSSelectorFromString(selector)), selector)
        }
    }
}

extension NSView {
    fileprivate func updateDescendants<View: NSView>(of type: View.Type) -> [View] {
        ((self as? View).map { [$0] } ?? []) + subviews.flatMap { $0.updateDescendants(of: type) }
    }
}
