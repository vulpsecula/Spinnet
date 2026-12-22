import AppKit
import XCTest
import SpinnetWindowing
@testable import SpinnetCore
@testable import SpinnetHost

@MainActor
final class WelcomeGuideSheetTwinTests: XCTestCase {
    func testWelcomeStep() throws {
        for scale: CGFloat in [1, 1.5] {
            let fixture = try WelcomeGuideTwinFixture()
            try checkAppearance("WelcomeGuide-welcome-\(scale)", scale: scale) {
                fixture.appKitView()
            }
        }
    }

    func testSystemPermissionsStep() throws {
        for scale: CGFloat in [1, 1.5] {
            for variant in ["both-granted", "neither-granted", "awaiting-restart"] {
                let fixture = try WelcomeGuideTwinFixture(
                    accessibilityGranted: variant == "both-granted",
                    screenRecordingGranted: variant == "both-granted",
                    screenRecordingAwaitsRestart: variant == "awaiting-restart"
                )
                fixture.advance(to: .systemPermissions)
                try checkAppearance("WelcomeGuide-permissions-\(variant)-\(scale)", scale: scale) {
                    fixture.appKitView()
                }
            }
        }
    }

    func testMenuTriggerStep() throws {
        try withStillMotion {
            for scale: CGFloat in [1, 1.5] {
                let fixture = try WelcomeGuideTwinFixture()
                fixture.advance(to: .menuTrigger)
                try checkAppearance("WelcomeGuide-trigger-\(scale)", scale: scale) {
                    fixture.appKitView()
                }
            }
        }
    }

    func testOfficialPluginsStep() throws {
        for scale: CGFloat in [1, 1.5] {
            let steady = try WelcomeGuideTwinFixture(
                installedPluginIDs: [OfficialPlugin.all[0].id],
                selectedPluginIDs: [OfficialPlugin.all[1].id],
                failedPluginIDs: [OfficialPlugin.all[2].id]
            )
            steady.advance(to: .officialPlugins)
            try checkAppearance("WelcomeGuide-plugins-steady-\(scale)", scale: scale) {
                steady.appKitView()
            }

            let installing = try WelcomeGuideTwinFixture(
                installedPluginIDs: [OfficialPlugin.all[0].id],
                selectedPluginIDs: [OfficialPlugin.all[1].id, OfficialPlugin.all[3].id],
                downloadingPluginIDs: [OfficialPlugin.all[3].id],
                failedPluginIDs: [OfficialPlugin.all[2].id]
            )
            installing.advance(to: .officialPlugins)
            let view = installing.appKitView()
            let window = HostWindow(contentRect: NSRect(origin: .zero, size: view.fittingSize),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.contentView = view
            view.updateHostEnvironment { $0.textScale = scale }
            view.layoutSubtreeIfNeeded()
            func hasSpinner(_ view: NSView) -> Bool {
                !view.isHidden && ((view as? NSProgressIndicator)?.isIndeterminate == true
                    || view.subviews.contains(where: hasSpinner))
            }
            XCTAssertTrue(hasSpinner(view))
            XCTAssertTrue(accessibilityDump(of: view).contains("Install Plugins"))
        }
    }

    func testFinishStep() throws {
        for scale: CGFloat in [1, 1.5] {
            let starter = try WelcomeGuideTwinFixture(
                installedPluginIDs: [OfficialPlugin.all[0].id, OfficialPlugin.all[1].id],
                offersStarterMenu: true
            )
            starter.advance(to: .finish)
            starter.guide.menuStart = .starterMenu
            try checkAppearance("WelcomeGuide-finish-starter-\(scale)", scale: scale) {
                starter.appKitView()
            }

            let empty = try WelcomeGuideTwinFixture(
                installedPluginIDs: [OfficialPlugin.all[0].id, OfficialPlugin.all[1].id],
                offersStarterMenu: true
            )
            empty.advance(to: .finish)
            empty.guide.menuStart = .empty
            try checkAppearance("WelcomeGuide-finish-empty-\(scale)", scale: scale) {
                empty.appKitView()
            }

            let noStarter = try WelcomeGuideTwinFixture(offersStarterMenu: false)
            noStarter.advance(to: .finish)
            try checkAppearance("WelcomeGuide-finish-no-starter-\(scale)", scale: scale) {
                noStarter.appKitView()
            }

            let installing = try WelcomeGuideTwinFixture(
                installedPluginIDs: [OfficialPlugin.all[0].id],
                downloadingPluginIDs: [OfficialPlugin.all[1].id],
                offersStarterMenu: true
            )
            installing.advance(to: .finish)
            try checkAppearance("WelcomeGuide-finish-installing-\(scale)", scale: scale) {
                installing.appKitView()
            }
        }
    }

    private func withStillMotion(_ body: () throws -> Void) rethrows {
        let key = HostStyle.reduceMotionDefaultsKey
        let previous = UserDefaults.standard.object(forKey: key)
        UserDefaults.standard.set(true, forKey: key)
        defer { UserDefaults.standard.set(previous, forKey: key) }
        try body()
    }
}

@MainActor
private final class WelcomeGuideTwinFixture {
    let defaults: UserDefaults
    let suiteName: String
    let guide: WelcomeGuideModel
    let officialPlugins: OfficialPluginInstallModel
    let privacy: PrivacyPermissionsModel
    let trigger: MenuTriggerModel
    let offersStarterMenu: Bool

    init(
        accessibilityGranted: Bool = false,
        screenRecordingGranted: Bool = false,
        screenRecordingAwaitsRestart: Bool = false,
        installedPluginIDs: Set<PluginID> = [],
        selectedPluginIDs: Set<PluginID>? = nil,
        downloadingPluginIDs: Set<PluginID> = [],
        failedPluginIDs: Set<PluginID> = [],
        offersStarterMenu: Bool = true
    ) throws {
        suiteName = "WelcomeGuideTwin.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        self.offersStarterMenu = offersStarterMenu

        guide = WelcomeGuideModel(defaults: defaults, hasInstalledPlugins: { !installedPluginIDs.isEmpty })
        guide.open()

        officialPlugins = OfficialPluginInstallModel(
            isInstalled: { installedPluginIDs.contains($0) },
            review: { _ in preconditionFailure("Not used in twin fixture") },
            install: { _ in preconditionFailure("Not used in twin fixture") }
        )
        if let selectedPluginIDs {
            for plugin in officialPlugins.plugins {
                officialPlugins.setSelected(selectedPluginIDs.contains(plugin.id), for: plugin.id)
            }
        }
        officialPlugins.runInBackground = { $0() }
        officialPlugins.deliver = { $0() }
        officialPlugins.lookUpRelease = { _ in PluginReleaseLookup(offer: nil, refusals: []) }
        for id in failedPluginIDs {
            officialPlugins.retry(id)
        }
        officialPlugins.runInBackground = { _ in }
        for id in downloadingPluginIDs {
            officialPlugins.retry(id)
        }
        guide.hasInstallsUnderWay = { [weak officialPlugins] in officialPlugins?.hasInstallsUnderWay ?? false }

        privacy = PrivacyPermissionsModel(
            grantStore: PluginCapabilityGrantStore(),
            manifests: { [] },
            accessibilityPermissionCheck: { accessibilityGranted },
            accessibilityPermissionRequest: {},
            defaults: defaults,
            screenRecordingPermissionCheck: { screenRecordingGranted },
            screenRecordingPermissionRequest: { false },
            backgroundOperationsCheck: { .notEnabled }
        )
        if screenRecordingAwaitsRestart {
            privacy.canRelaunch = true
            privacy.requestScreenRecordingPermission()
        }

        trigger = MenuTriggerModel(defaults: defaults, conflictCheck: { _, _ in [] },
                                   trackpadConflictCheck: { _ in [] })
    }

    deinit {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func advance(to step: WelcomeGuideStep) {
        while guide.step != step { guide.next() }
    }

    func appKitView() -> NSView {
        WelcomeGuideSheetViewController(
            guide: guide, officialPlugins: officialPlugins, privacy: privacy, trigger: trigger,
            openURL: { _ in false }, openAccessibilitySettings: {},
            offersStarterMenu: { [offersStarterMenu] in offersStarterMenu },
            continueGuide: {}
        ).view
    }

}
