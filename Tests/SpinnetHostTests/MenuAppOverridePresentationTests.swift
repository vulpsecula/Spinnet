import AppKit
import XCTest
@testable import SpinnetCore
@testable import SpinnetHost

final class MenuAppOverridePresentationTests: XCTestCase {
    override class func setUp() {
        super.setUp()
        _ = NSApplication.shared
    }

    private static func app(_ bundleIdentifier: String?, _ name: String) -> CurrentApp {
        CurrentApp(
            identity: RunningAppIdentity(processIdentifier: 40, bundleIdentifier: bundleIdentifier,
                                         launchDate: Date(timeIntervalSince1970: 1), name: name),
            bundleURL: nil)
    }

    func testOpeningTheMenuPresentsTheCurrentAppsOverridesAndTheDefaultMenuOtherwise() throws {
        let command = CommandDeclaration(id: CommandID("copy"), title: "Copy", execution: .javascript,
                                         isConfigurable: false, script: "run.js")
        let registry = PluginRegistry()
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/fixture.spinnetplugin"), manifest: PluginManifest(
            id: PluginID("fixture"), name: "Fixture", version: "1.0.0", commands: [command],
            preset: MenuItemPresetDeclaration(readiness: .readyToUse, isConfigurable: false))))
        let plugins = InstalledPlugins(registry: registry)
        let actions = try ["open", "safari"].map {
            try ActionConfiguration(id: ActionID($0), pluginID: PluginID("fixture"), command: command, input: .null)
        }
        let configuration = try HostConfiguration(actions: actions, menu: MenuConfiguration(slots: [
            MenuSlotConfiguration(
                item: try MenuItemConfiguration(primaryActionID: ActionID("open")),
                appOverrides: [AppBundleIdentifier(validating: "com.apple.Safari")!: .item(
                    try MenuItemConfiguration(primaryActionID: ActionID("safari")))]
            ),
            MenuSlotConfiguration(item: nil, appOverrides: [AppBundleIdentifier(validating: "com.apple.finder")!: .empty])
        ]))
        let safari = try XCTUnwrap(AppBundleIdentifier(validating: "com.apple.Safari"))
        let finder = try XCTUnwrap(AppBundleIdentifier(validating: "com.apple.finder"))
        let editor = HostConfigurationEditor(registry: registry, configuration: configuration)
        try editor.duplicateSlot(at: 0, for: safari)
        try editor.removeSlot(at: 1, for: finder)
        let saved = try JSONDecoder().decode(HostConfiguration.self, from: JSONEncoder().encode(editor.configuration))
        let duplicate = try XCTUnwrap(saved.menu.slots(for: safari)[1].item?.primaryActionID)
        let menu = MenuPresentationController(
            items: MenuPresentationFactory.makeSlots(configuration: configuration, plugins: plugins)
        )
        menu.onRefresh = { app in
            MenuPresentationFactory.makeSlots(configuration: saved, app: app?.appBundleIdentifier, plugins: plugins)
        }
        defer { menu.dismiss() }
        let screen = try XCTUnwrap(NSScreen.main)
        let pointer = CGPoint(x: screen.frame.midX, y: screen.frame.midY)
        func primaryAction(inSlot index: Int) -> String? {
            menu.makeActionMenu(for: index)?.items.first?.representedObject as? String
        }

        menu.open(at: pointer, currentApp: Self.app("com.apple.Safari", "Safari"))
        XCTAssertEqual(menu.geometrySnapshot.layout.itemCount, 3)
        XCTAssertEqual(primaryAction(inSlot: 0), "safari")
        XCTAssertEqual(primaryAction(inSlot: 1), duplicate.rawValue)
        var triggered: ActionID?
        menu.onPrimaryAction = { triggered = $0 }
        menu.activateSlot(at: 1)
        XCTAssertEqual(triggered, duplicate)

        for other in [Self.app("com.apple.finder", "Finder"), Self.app(nil, "Unbundled"), nil] {
            menu.open(at: pointer, currentApp: other)
            XCTAssertEqual(menu.geometrySnapshot.layout.itemCount, other?.appBundleIdentifier == finder ? 1 : 2)
            XCTAssertEqual(primaryAction(inSlot: 0), "open")
            XCTAssertNil(primaryAction(inSlot: 1))
            menu.dismiss()
        }
    }

    func testAnOverrideMenuItemWhosePluginIsMissingIsUnavailable() throws {
        let safari = try XCTUnwrap(AppBundleIdentifier(validating: "com.apple.Safari"))
        let command = CommandDeclaration(id: CommandID("copy"), title: "Copy", hostServiceID: "open.url")
        let gone = try ActionConfiguration(id: ActionID("gone"), pluginID: PluginID("com.spinnet.gone"),
                                           command: command, input: .null)
        let configuration = try HostConfiguration(actions: [gone], menu: MenuConfiguration(slots: [
            MenuSlotConfiguration(item: nil, appOverrides: [safari: .item(
                try MenuItemConfiguration(primaryActionID: gone.id))])
        ]))
        let editor = HostConfigurationEditor(registry: PluginRegistry(), configuration: configuration)

        let slots = MenuPresentationFactory.makeSlots(configuration: configuration, app: safari,
                                                      plugins: editor.installedPlugins)

        let action = try XCTUnwrap(slots[0].item?.primaryAction)
        XCTAssertEqual(action.actionID, gone.id)
        XCTAssertFalse(action.isAvailable)
    }
}
