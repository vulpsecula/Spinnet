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
            XCTAssertTrue(accessibilityDump(of: view).contains("Install & Continue"))
        }
    }

    func testTryItStep() throws {
        for scale: CGFloat in [1, 1.5] {
            for variant in ["practice", "without-accessibility", "empty-menu"] {
                let fixture = try WelcomeGuideTwinFixture(accessibilityGranted: variant != "without-accessibility")
                if variant == "empty-menu" { fixture.practiceMenu = WelcomeGuideMenu() }
                fixture.advance(to: .tryIt)
                let view = fixture.appKitView()
                let window = HostWindow(contentRect: NSRect(origin: .zero, size: view.fittingSize),
                                        styleMask: [.borderless], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                defer { window.close() }
                window.contentView = view
                view.updateHostEnvironment { $0.textScale = scale }
                view.layoutSubtreeIfNeeded()
                let spoken = accessibilityDump(of: view)
                XCTAssertTrue(spoken.contains("Open the Menu"), variant)
                XCTAssertEqual(spoken.contains("Choose Copy Selected Text"), !["without-accessibility", "empty-menu"].contains(variant), variant)
            }
        }
    }

    func testAddAPluginStep() throws {
        for scale: CGFloat in [1, 1.5] {
            for failed in [false, true] {
                let fixture = try WelcomeGuideTwinFixture(failedPluginIDs: failed ? [OfficialPlugin.all[1].id] : [])
                fixture.advance(to: .addPlugin)
                let view = fixture.appKitView()
                let window = HostWindow(contentRect: NSRect(origin: .zero, size: view.fittingSize),
                                        styleMask: [.borderless], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                defer { window.close() }
                window.contentView = view
                view.updateHostEnvironment { $0.textScale = scale }
                view.layoutSubtreeIfNeeded()
                let spoken = accessibilityDump(of: view)
                XCTAssertTrue(spoken.contains("Install Smart Jump"))
                XCTAssertEqual(spoken.contains("Go back to try again."), failed)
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
    var practiceMenu = WelcomeGuideMenu(copySlot: 0, pasteSlot: 2, isEmpty: false)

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
        if !failedPluginIDs.isEmpty || !downloadingPluginIDs.isEmpty {
            for plugin in officialPlugins.plugins {
                officialPlugins.setSelected(failedPluginIDs.contains(plugin.id), for: plugin.id)
            }
            officialPlugins.installSelected()
            officialPlugins.runInBackground = { _ in }
            for plugin in officialPlugins.plugins {
                officialPlugins.setSelected(selectedPluginIDs?.contains(plugin.id) == true || downloadingPluginIDs.contains(plugin.id),
                                            for: plugin.id)
            }
            if !downloadingPluginIDs.isEmpty { officialPlugins.installSelected() }
        }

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
            menu: WelcomeGuideMenuSource(
                offersStarterMenu: { [offersStarterMenu] in offersStarterMenu },
                stageSlots: { (0..<8).map { _ in EditorMenuSlot(id: UUID(), presentation: .empty) } },
                practiceMenu: { [practiceMenu] in practiceMenu }
            ),
            continueGuide: {}
        ).view
    }

}
