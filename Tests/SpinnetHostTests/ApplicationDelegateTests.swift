import AppKit
import Carbon
import SpinnetCore
import SpinnetTestSupport
import XCTest
@testable import SpinnetHost

extension XCTestCase {
    func temporaryHostDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }
}

@MainActor
final class ApplicationDelegateTests: XCTestCase {
    private lazy var directory = temporaryHostDirectory()
    private let defaults = TestDefaults.open()
    private var configurationFile: URL { directory.appendingPathComponent("configuration.json") }

    private func makeDelegate() -> ApplicationDelegate {
        _ = NSApplication.shared
        return ApplicationDelegate(dataDirectory: directory, defaults: defaults, quit: HostQuit())
    }

    func testFirstLaunchLeavesTheMenuUnsavedAndTheFirstEditSurvivesRelaunch() throws {
        let delegate = makeDelegate()
        try delegate.restorePluginsAndClipboard()
        let initial = try delegate.loadConfiguration()
        XCTAssertEqual(initial.actions, [])
        XCTAssertEqual(initial.menu.slots, Array(repeating: .empty, count: 8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: configurationFile.path))

        let edited = try HostConfiguration(actions: [], menu: MenuConfiguration(slots: Array(repeating: .empty, count: 6)))
        delegate.configurationDidChange(edited)
        let saved = try Data(contentsOf: configurationFile)
        let relaunched = makeDelegate()
        try relaunched.restorePluginsAndClipboard()
        XCTAssertEqual(try relaunched.loadConfiguration(), edited)
        XCTAssertEqual(try Data(contentsOf: configurationFile), saved)
    }

    func testRestoringInstalledPluginsBeforeGrantsKeepsOnlyTheirConsent() throws {
        let delegate = makeDelegate()
        let files = HostPluginFiles(dataDirectory: directory)
        let store = files.installationStore(registry: PluginRegistry(), grants: PluginCapabilityGrantStore(),
                                            forgetHostPreferences: { _ in })
        let package = try OfficialPluginFixtures.named("Keep Awake")
        let manifest = try store.install(from: package.rootURL, agreedTo: store.review(package.rootURL))
        let installed = PluginConsent(to: manifest)
        let absent = PluginConsent(pluginID: PluginID("com.example.absent"), grants: [PluginCapabilityGrant(.keepAwake)])
        try files.saveConsents([installed, absent])

        try delegate.restorePluginsAndClipboard()

        XCTAssertEqual(try JSONDecoder().decode([PluginConsent].self, from: Data(contentsOf: files.consentsFile)), [installed])
    }

    func testCorruptConfigurationAndConsentCannotBeOverwrittenByFirstLaunchDefaults() throws {
        let delegate = makeDelegate()
        let files = HostPluginFiles(dataDirectory: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let damaged = Data("{".utf8)
        try damaged.write(to: files.consentsFile)
        try damaged.write(to: configurationFile)
        XCTAssertThrowsError(try delegate.restorePluginsAndClipboard())
        XCTAssertThrowsError(try delegate.loadConfiguration())
        XCTAssertEqual(try Data(contentsOf: files.consentsFile), damaged)
        XCTAssertEqual(try Data(contentsOf: configurationFile), damaged)
    }

    func testDisabledTriggersReloadTheSavedShortcutAndReleaseBothKeysOnQuit() throws {
        let delegate = makeDelegate()
        delegate.settings = SettingsWindowController(editor: try makeEditor(), defaults: defaults)
        defer { delegate.settings.close() }
        let shortcut = try XCTUnwrap(MenuKeyboardShortcut(manualText: "Ctrl + Opt + F19"))
        defaults.set(false, forKey: MenuTriggerModel.enabledKey)
        var registered: [UInt32] = [], released: [UInt32] = []
        let controller = GlobalTriggerController(
            accessibilityPermission: AccessibilityPermissionController(isTrusted: { false }, request: { XCTFail("Permission prompt") }),
            registerHotKey: { key, _, _ in
                registered.append(key)
                return { released.append(key) }
            })
        try delegate.installTriggers(controller)
        XCTAssertFalse(controller.isRunning)

        let saved = MenuTriggerConfiguration(mouseButton: 4, keyboardShortcut: shortcut)
        saved.save(to: defaults)
        delegate.setTriggersEnabled(true)
        XCTAssertEqual(controller.configuration, saved)
        XCTAssertTrue(controller.isRunning)
        XCTAssertTrue(controller.registerEscape())
        XCTAssertTrue(controller.registerEscape())
        XCTAssertEqual(registered, [shortcut.keyCode, UInt32(kVK_Escape)])
        var discarded = 0
        delegate.settings.undo.offer("Pending edit", HostUndoSteps(undo: { XCTFail("Quit cannot undo an edit") },
                                                                    discard: { discarded += 1 }))

        XCTAssertEqual(delegate.applicationShouldTerminate(NSApp), .terminateNow)
        XCTAssertFalse(controller.isRunning)
        XCTAssertEqual(released.sorted(), registered.sorted())
        delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        XCTAssertEqual(discarded, 1)
        XCTAssertFalse(delegate.settings.undo.isOffering)
    }

    func testUnavailableShortcutDoesNotDisableTheMouseTriggerOrRequestPermission() throws {
        let delegate = makeDelegate()
        delegate.settings = SettingsWindowController(editor: try makeEditor(), defaults: defaults)
        defer { delegate.settings.close() }
        let shortcut = try XCTUnwrap(MenuKeyboardShortcut(manualText: "Ctrl + Opt + F19"))
        MenuTriggerConfiguration(mouseButton: 4, keyboardShortcut: shortcut).save(to: defaults)
        let controller = GlobalTriggerController(
            accessibilityPermission: AccessibilityPermissionController(isTrusted: { false }, request: { XCTFail("Permission prompt") }),
            registerHotKey: { _, _, _ in nil })
        try delegate.installTriggers(controller)
        XCTAssertFalse(controller.keyboardShortcutRegistered)
        XCTAssertTrue(controller.isRunning)
        XCTAssertFalse(controller.handleMouseButton(3))
        XCTAssertTrue(controller.handleMouseButton(4))
        delegate.setTriggersEnabled(false)
        XCTAssertFalse(controller.isRunning)
    }
}
